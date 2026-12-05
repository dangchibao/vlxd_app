import '../../controllers/shop_controller.dart';
import '../../domain/shop.dart';
import '../local/app_database.dart';
import 'checkout_content.dart';
import 'firebase_request_verifier.dart';
import 'offline_book_operation.dart';
import 'offline_checkout_command.dart';
import 'offline_checkout_preflight.dart';
import 'outbox_reconciler.dart';
import 'outbox_repository.dart';
import 'sync_engine.dart';

/// What the server holds for a record that cannot simply be sent again.
typedef ReconciliationReview = ({
  RequestVerification verification,
  List<String> differences,
});

/// The actions a person takes on one Outbox record. Registered in every build,
/// including those that never send on their own: nothing here runs unless the
/// person asked for that record.
class ManualOutbox {
  ManualOutbox({
    required this.shop,
    required this.outbox,
    required this.reconciler,
    required this.engine,
    required this.currentUid,
    required this.readServerActor,
    this.canSync,
  });

  final ShopController shop;
  final OutboxRepository outbox;
  final OutboxReconciler reconciler;
  final SyncEngine engine;
  final String? Function() currentUid;

  /// The account's profile as the server holds it now.
  final Future<Actor> Function(String uid) readServerActor;
  final bool Function()? canSync;

  static const minimumReason = 10;

  /// Closing needs evidence: the server was found holding a different invoice
  /// under this request ID. Absence alone is never enough.
  static bool canClose(PendingOperation row) =>
      row.operationType == 'checkout.v1' && OutboxRepository.isConflict(row);

  /// Only a stock receipt with settlement, a money document or a goods return
  /// still unresolved.
  static bool canLock(PendingOperation row) =>
      OfflineBookOperation.lockable(row.operationType) &&
      row.status == 'failed';

  /// A sale that has no other way out: its result was never confirmed and it
  /// cannot be dropped, for instance a refused resend or a negative-stock sale.
  static bool canAbandon(PendingOperation row) =>
      row.operationType == 'checkout.v1' &&
      row.status == 'failed' &&
      !OutboxRepository.isConflict(row) &&
      !OutboxRepository.canCancel(row);

  static void _requireOwner(
    Actor? actor, [
    String message = 'Chỉ chủ cửa hàng được kết thúc đối chiếu.',
  ]) {
    if (actor?.canAdmin != true) throw StateError(message);
  }

  /// Rows left `syncing` by a closed app or tab become reviewable again. Recent
  /// claims are left alone: another tab may still be sending them.
  Future<void> recoverInterrupted() async {
    await outbox.quarantineInterrupted(staleAfter: const Duration(minutes: 3));
  }

  /// Sends the stored content under its original request ID, after the server
  /// has answered that it holds nothing for it.
  Future<String> send(String id) async {
    final uid = _session();
    final row = await _owned(id, uid);
    if (!['pending', 'failed'].contains(row.status)) {
      throw StateError('Giao dịch đã thay đổi. Hãy mở lại danh sách.');
    }
    try {
      final found = await reconciler.reconcile(id);
      switch (found) {
        case ReconcileResult.confirmed:
          return 'Máy chủ đã có giao dịch này. Không gửi thêm.';
        case ReconcileResult.conflict:
          throw StateError(
            'Máy chủ có đơn cùng mã nhưng nội dung khác. '
            'Giữ nguyên bản ghi, không gửi; cần đối chiếu.',
          );
        case ReconcileResult.notFound:
          break;
        case ReconcileResult.uncertain:
        case ReconcileResult.unsupported:
          throw StateError(
            'Chưa xác minh được trên máy chủ. Hãy thử lại khi có mạng.',
          );
      }

      final current = await _owned(id, uid);
      _checkSendable(current);
      _session(expected: uid);
      switch (await engine.sendReviewed(current)) {
        case SyncAttemptResult.synced:
          return 'Đã gửi và máy chủ đã xác nhận.';
        case SyncAttemptResult.busy:
          throw StateError('Đang gửi giao dịch khác. Thử lại sau ít giây.');
        case SyncAttemptResult.idle:
          throw StateError('Giao dịch đã thay đổi. Hãy mở lại danh sách.');
        case SyncAttemptResult.failed:
          final after = await outbox.getById(id);
          if (after?.status == 'synced') return 'Máy chủ đã xác nhận.';
          throw StateError(
            'Chưa gửi được, bản ghi được giữ nguyên. '
            '${_detail(after?.lastError)}',
          );
      }
    } finally {
      shop.noteOutboxChanged();
    }
  }

  /// Drops a record that was never sent, or that the server refused and does not
  /// hold. It stays in the device history.
  Future<void> cancel(String id) async {
    final uid = _session();
    final row = await _owned(id, uid);
    if (!OutboxRepository.canCancel(row)) {
      throw StateError('Giao dịch đã thay đổi hoặc chưa thể bỏ an toàn.');
    }
    if (row.attempts > 0 &&
        await reconciler.reconcile(id) != ReconcileResult.notFound) {
      throw StateError('Chưa xác minh được giao dịch vắng mặt trên máy chủ.');
    }
    _session(expected: uid);
    if (!await outbox.cancelReviewed(row)) {
      throw StateError('Giao dịch hoặc phiên đăng nhập đã thay đổi.');
    }
    shop.noteOutboxChanged();
  }

  /// Reads the server for one unresolved record and records a confirmation.
  /// Sends nothing and cancels nothing.
  Future<String> check(String id) async {
    final uid = _session();
    final row = await _owned(id, uid);
    try {
      switch (await reconciler.reconcile(id)) {
        case ReconcileResult.confirmed:
          return 'Máy chủ đã có giao dịch này. Đã xác nhận.';
        case ReconcileResult.notFound:
          return 'Máy chủ chưa có giao dịch này. Bản ghi được giữ nguyên; '
              'không tự gửi.';
        case ReconcileResult.conflict:
          return 'Máy chủ có dữ liệu cùng mã nhưng nội dung khác. Cần đối chiếu.';
        case ReconcileResult.uncertain:
        case ReconcileResult.unsupported:
          if ((await reconciler.verifyOperation(row)).locked) {
            final noun = OfflineBookOperation.decode(row).noun;
            return 'Mã $noun đã được khóa trên máy chủ. Chủ cửa hàng bấm '
                '"Khóa mã $noun" để đóng bản ghi trên máy.';
          }
          return 'Chưa xác minh được trên máy chủ. Bản ghi được giữ nguyên.';
      }
    } finally {
      shop.noteOutboxChanged();
    }
  }

  /// Owner only. Makes the server refuse this record (a stock receipt or a money
  /// document) for good, then closes the local record, so that it can be entered
  /// again deliberately.
  ///
  /// The lock takes the marker every send of this record must create, in a
  /// commit that advances the store revision. A send still travelling was built
  /// on an older revision, which Security Rules refuse; a later send reads the
  /// marker first. If the record arrives before the lock, the lock is refused.
  Future<String> lockReceipt(String id, String reason) async {
    final uid = _session();
    final held = await outbox.getById(id);
    final noun = held != null && OfflineBookOperation.lockable(held.operationType)
        ? OfflineBookOperation.decode(held).noun
        : 'phiếu';
    final ownerOnly = 'Chỉ chủ cửa hàng được khóa mã $noun.';
    _requireOwner(shop.actor, ownerOnly);
    final note = reason.trim();
    if (note.length < minimumReason) {
      throw ArgumentError('Ghi rõ lý do (ít nhất $minimumReason ký tự).');
    }
    final row = await _owned(id, uid);
    if (!canLock(row)) {
      throw StateError('Giao dịch này không được khóa mã.');
    }
    final command = OfflineBookOperation.decode(row);
    try {
      final found = await reconciler.verifyOperation(row);
      if (found.status == RequestVerificationStatus.confirmed) {
        if (await reconciler.reconcile(id) != ReconcileResult.confirmed) {
          throw StateError('Giao dịch đã thay đổi. Hãy mở lại danh sách.');
        }
        return 'Máy chủ đã ghi $noun này. Đã xác nhận, không khóa mã.';
      }
      if (found.status != RequestVerificationStatus.notFound && !found.locked) {
        throw StateError(
          'Chưa đọc được dữ liệu trên máy chủ. Hãy thử lại khi có mạng.',
        );
      }
      _requireOwner(await readServerActor(uid), ownerOnly);
      _session(expected: uid);
      await shop.change((data, actor) => command.lock(data, actor, note));
      if (!await outbox.closeLocked(
        row,
        '${DateTime.now().toUtc().toIso8601String()} $note',
      )) {
        throw StateError(
          'Máy chủ đã khóa mã nhưng bản trên máy vừa đổi. Mở lại và kiểm tra.',
        );
      }
      return 'Đã khóa mã $noun trên máy chủ. '
          '${command.isMoney ? 'Chứng từ' : 'Phiếu'} này không còn ghi được; '
          'nội dung vẫn lưu trên máy.';
    } finally {
      shop.noteOutboxChanged();
    }
  }

  /// Owner only. Closes a sale the server does not hold. The server first
  /// accepts a marker under this sale's ID, in the same transaction that finds
  /// no invoice for it; every later or still travelling send is then refused.
  /// The local cart can start again under a new ID.
  Future<String> abandon(String id, String reason) async {
    final uid = _session();
    const ownerOnly = 'Chỉ chủ cửa hàng được đóng đơn chưa có trên máy chủ.';
    _requireOwner(shop.actor, ownerOnly);
    final note = reason.trim();
    if (note.length < minimumReason) {
      throw ArgumentError('Ghi rõ đã xử lý thế nào (ít nhất $minimumReason ký tự).');
    }
    final row = await _owned(id, uid);
    if (!canAbandon(row)) {
      throw StateError('Giao dịch này không được đóng theo cách này.');
    }
    final command = OfflineCheckoutCommand.decode(row.payloadJson);
    try {
      switch (await reconciler.reconcile(id)) {
        case ReconcileResult.confirmed:
          return 'Máy chủ đã có đơn này. Đã xác nhận, không đóng.';
        case ReconcileResult.conflict:
          throw StateError(
            'Máy chủ có đơn cùng mã nhưng nội dung khác. Dùng "Kết thúc đối chiếu".',
          );
        case ReconcileResult.notFound:
          break;
        case ReconcileResult.uncertain:
        case ReconcileResult.unsupported:
          throw StateError(
            'Chưa đọc được dữ liệu trên máy chủ. Hãy thử lại khi có mạng.',
          );
      }
      final current = await _owned(id, uid);
      if (!canAbandon(current)) {
        throw StateError('Giao dịch đã thay đổi. Hãy mở lại danh sách.');
      }
      _requireOwner(await readServerActor(uid), ownerOnly);
      _session(expected: uid);
      await shop.change(
        (data, actor) => recordAbandonment(data, actor, command, reason: note),
      );
      if (!await outbox.closeAbandoned(
        current,
        '${DateTime.now().toUtc().toIso8601String()} $note',
      )) {
        throw StateError(
          'Máy chủ đã đóng mã đơn nhưng bản trên máy vừa đổi. Mở lại và kiểm tra.',
        );
      }
      return 'Đã đóng đơn chưa có trên máy chủ. Mã này không còn ghi được; nội '
          'dung vẫn lưu trên máy. Nếu hàng đã giao hoặc tiền đã thu, hãy lập '
          'đơn mới.';
    } finally {
      shop.noteOutboxChanged();
    }
  }

  /// Adds the closing marker for [command] once, only while the server holds no
  /// invoice for it. Changes no money, stock or invoice.
  static void recordAbandonment(
    ShopData data,
    Actor actor,
    OfflineCheckoutCommand command, {
    required String reason,
  }) {
    _requireOwner(actor, 'Chỉ chủ cửa hàng được đóng đơn chưa có trên máy chủ.');
    if (actor.id != command.actorId) {
      throw StateError('Tài khoản đăng nhập không khớp người tạo đơn.');
    }
    if (data.orders.any((o) => o['requestId'] == command.requestId)) {
      throw StateError('Máy chủ vừa có đơn này. Kiểm tra lại.');
    }
    final marker = 'abandon-${command.requestId}';
    if (data.audit.any((row) => row['id'] == marker)) return;
    data.audit.insert(0, {
      'id': marker,
      'actor': actor.id,
      if (actor.displayName?.trim().isNotEmpty == true)
        'actorName': actor.displayName!.trim(),
      'action': 'Đóng đơn chưa có trên máy chủ',
      'target': command.requestId,
      'detail': 'Lý do: $reason. Bản trên máy (không ghi vào sổ): '
          '${command.encode()}',
      'at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Reads the server for the comparison shown before closing a record.
  Future<ReconciliationReview> review(String id) async {
    final row = await _owned(id, _session());
    final verification = await reconciler.verifyOperation(row);
    final order = verification.order;
    return (
      verification: verification,
      differences: order == null
          ? const <String>[]
          : checkoutDifferences(
                  OfflineCheckoutCommand.decode(row.payloadJson),
                  order,
                ) ??
                const <String>[],
    );
  }

  /// Closes a conflicting record after the owner compared it with the server.
  /// The server must first accept an audit entry with the reason and the device content. That
  /// commit also advances the store revision, so an earlier send of this record
  /// that is still travelling can no longer be applied.
  Future<String> close(String id, String reason) async {
    final uid = _session();
    _requireOwner(shop.actor);
    final note = reason.trim();
    if (note.length < minimumReason) {
      throw ArgumentError('Ghi rõ đã xử lý thế nào (ít nhất $minimumReason ký tự).');
    }
    final row = await _owned(id, uid);
    if (!canClose(row)) {
      throw StateError('Giao dịch này không được đóng bằng đối chiếu.');
    }
    final command = OfflineCheckoutCommand.decode(row.payloadJson);
    final found = await reconciler.verifyOperation(row);
    switch (found.status) {
      case RequestVerificationStatus.confirmed:
        if (await reconciler.reconcile(id) != ReconcileResult.confirmed) {
          throw StateError('Giao dịch đã thay đổi. Hãy mở lại danh sách.');
        }
        shop.noteOutboxChanged();
        return 'Nội dung khớp với máy chủ. Đã xác nhận, không cần đóng.';
      case RequestVerificationStatus.conflict:
        break;
      case RequestVerificationStatus.notFound:
        throw StateError(
          'Máy chủ chưa có đơn này. Chưa đủ căn cứ để đóng, bản ghi được giữ nguyên.',
        );
      case RequestVerificationStatus.uncertain:
        throw StateError(
          'Chưa đọc được dữ liệu trên máy chủ. Hãy thử lại khi có mạng.',
        );
    }
    _requireOwner(await readServerActor(uid));
    _session(expected: uid);
    await shop.change(
      (data, actor) => recordReconciliation(data, actor, command, reason: note),
    );
    if (!await outbox.closeReconciled(
      row,
      '${DateTime.now().toUtc().toIso8601String()} $note',
    )) {
      throw StateError(
        'Máy chủ đã ghi nhật ký nhưng bản trên máy vừa đổi. Mở lại và kiểm tra.',
      );
    }
    shop.noteOutboxChanged();
    return 'Đã ghi nhật ký đối chiếu và đóng bản ghi. Nội dung vẫn lưu trên máy.';
  }

  /// Adds the audit entry for [command] once. Changes no money, stock or invoice.
  static void recordReconciliation(
    ShopData data,
    Actor actor,
    OfflineCheckoutCommand command, {
    required String reason,
  }) {
    _requireOwner(actor);
    if (actor.id != command.actorId) {
      throw StateError('Tài khoản đăng nhập không khớp người tạo đơn.');
    }
    final marker = 'reconcile-${command.requestId}';
    if (data.audit.any((row) => row['id'] == marker)) return;
    final order = data.orders
        .where((o) => o['requestId'] == command.requestId)
        .firstOrNull;
    if (order == null) {
      throw StateError('Hóa đơn trên máy chủ vừa thay đổi. Kiểm tra lại.');
    }
    data.audit.insert(0, {
      'id': marker,
      'actor': actor.id,
      if (actor.displayName?.trim().isNotEmpty == true)
        'actorName': actor.displayName!.trim(),
      'action': 'Đối chiếu đơn offline',
      'target': '${order['id']}',
      'detail': 'Lý do: $reason. Bản trên máy (không ghi vào sổ): '
          '${command.encode()}',
      'at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  String _session({String? expected}) {
    final uid = currentUid();
    if (uid == null ||
        shop.actor?.id != uid ||
        (expected != null && expected != uid) ||
        !(canSync?.call() ?? true)) {
      throw StateError('Phiên đăng nhập chưa sẵn sàng hoặc đã thay đổi.');
    }
    return uid;
  }

  Future<PendingOperation> _owned(String id, String uid) async {
    if (shop.isSendingCheckout(id)) {
      throw StateError('Đơn đang được gửi. Chờ kết quả rồi kiểm tra lại.');
    }
    final row = await outbox.getById(id);
    if (row == null || offlineOperationOwner(row) != uid) {
      throw StateError('Giao dịch đã thay đổi. Hãy mở lại danh sách.');
    }
    return row;
  }

  void _checkSendable(PendingOperation row) {
    if (OfflineBookOperation.supports(row.operationType)) {
      final command = OfflineBookOperation.decode(row);
      if (!command.resendable) {
        throw StateError(
          'Đặt số dư và kiểm quỹ không gửi lại. Hãy kiểm tra trên máy chủ; nếu '
          'chưa có, chủ cửa hàng khóa mã rồi đếm tiền và lập lại.',
        );
      }
      if (command.isMoney || command.isReturn) {
        _requireOwner(
          shop.actor,
          'Chỉ chủ cửa hàng được gửi lại ${command.noun} này.',
        );
      }
      return;
    }
    if (row.operationType != 'checkout.v1') {
      throw StateError('Loại giao dịch chưa được hỗ trợ.');
    }
    final command = OfflineCheckoutCommand.decode(row.payloadJson);
    if (command.negativeReason.trim().isNotEmpty) {
      throw StateError('Đơn có yêu cầu bán âm cần đối chiếu với chủ cửa hàng.');
    }
    final invalid = OfflineCheckoutPreflight.invalidReason(command);
    if (invalid != null) throw StateError('Không gửi được đơn này: $invalid');
  }

  static String _detail(String? lastError) {
    if (lastError == null) return '';
    final split = lastError.indexOf(': ');
    return split < 0 ? lastError : lastError.substring(split + 2);
  }
}
