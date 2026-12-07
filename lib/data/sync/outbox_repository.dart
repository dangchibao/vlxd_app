import 'package:drift/drift.dart';

import '../local/app_database.dart';

import 'offline_checkout_command.dart';
import 'offline_checkout_preflight.dart';
import 'offline_book_operation.dart';

String? offlineOperationOwner(PendingOperation row) {
  try {
    if (OfflineBookOperation.supports(row.operationType)) {
      return OfflineBookOperation.decode(row).actorId;
    }
    if (row.operationType == 'checkout.v1') {
      final command = OfflineCheckoutCommand.decode(row.payloadJson);
      if (command.requestId == row.id) return command.actorId;
    }
  } catch (_) {
    // Corrupt entries must not be dispatched or exposed to another user.
  }
  return null;
}

class OutboxRepository {
  final AppDatabase db;

  OutboxRepository(this.db);

  /// An online checkout that was sent, or was about to be, without a verified
  /// result.
  static const unverifiedPrefix = 'unverified:';
  static const _journalError =
      '$unverifiedPrefix đã gửi trực tuyến, chưa xác nhận kết quả';

  /// The server holds different content under this request ID.
  static const conflictPrefix = 'conflict:';

  static bool isConflict(PendingOperation row) =>
      row.status == 'failed' &&
      row.lastError?.startsWith(conflictPrefix) == true;

  /// A record a person closed after comparing it with the server.
  static const reconciledPrefix = 'reconciled:';

  static bool isReconciled(PendingOperation row) =>
      row.status == 'cancelled' &&
      row.lastError?.startsWith(reconciledPrefix) == true;

  /// A sale a person closed while the server held nothing for it.
  static const abandonedPrefix = 'abandoned:';

  static bool isAbandoned(PendingOperation row) =>
      row.status == 'cancelled' &&
      row.lastError?.startsWith(abandonedPrefix) == true;

  /// Records the exact checkout BEFORE it is sent online, so that it survives a
  /// crash or a lost reply. Stored as `failed`: never dispatched on its own and
  /// never cancellable; only a server check or a reviewed resend changes it.
  /// Throws if the request ID is already in the Outbox.
  Future<void> journalOnlineCheckout(OfflineCheckoutCommand command) =>
      journalBeforeSend(
        id: command.requestId,
        operationType: 'checkout.v1',
        payloadJson: command.encode(),
      );

  /// The same record for any transaction sent online. With [onlyWhenSettled]
  /// the check that nothing else is unresolved and the insert are one local
  /// transaction, so two tabs cannot both pass.
  Future<void> journalBeforeSend({
    required String id,
    required String operationType,
    required String payloadJson,
    bool onlyWhenSettled = false,
  }) => db.transaction(() async {
    if (onlyWhenSettled && await hasUnsettledOperations()) {
      throw StateError(
        'Thiết bị đang có đơn/phiếu offline chưa đồng bộ hoặc cần đối chiếu.',
      );
    }
    await db
        .into(db.pendingOperations)
        .insert(
          PendingOperationsCompanion.insert(
            id: id,
            operationType: operationType,
            payloadJson: payloadJson,
            status: const Value('failed'),
            attempts: const Value(1),
            lastError: const Value(_journalError),
          ),
        );
  });

  /// [journalBeforeSend] only while [refusal] finds nothing against it among the
  /// unresolved records. Check and insert are one local transaction, so two
  /// tabs cannot both pass.
  Future<void> journalWhenClear({
    required String id,
    required String operationType,
    required String payloadJson,
    required String? Function(List<PendingOperation> unsettled) refusal,
  }) => db.transaction(() async {
    final reason = refusal(await unsettledOperations());
    if (reason != null) throw StateError(reason);
    await journalBeforeSend(
      id: id,
      operationType: operationType,
      payloadJson: payloadJson,
    );
  });

  /// Removes the pre-send record once its outcome is certain (saved and
  /// verified, or never applied). Leaves it alone if anything else touched it.
  /// Returns true when no record remains for the request ID.
  Future<bool> discardOnlineCheckout(OfflineCheckoutCommand command) =>
      discardBeforeSend(command.requestId, command.encode());

  Future<bool> discardBeforeSend(String id, String payloadJson) async {
    await (db.delete(db.pendingOperations)..where(
          (t) =>
              t.id.equals(id) &
              t.payloadJson.equals(payloadJson) &
              t.attempts.equals(1) &
              t.status.isIn(['failed', 'synced']),
        ))
        .go();
    return await getById(id) == null;
  }

  /// Used only when the repository can rule out a write. A changed row stays
  /// untouched because a different tab may already be checking or sending it.
  Future<bool> deferUnsentReceipt(String id, String payloadJson) async {
    final updated = await (db.update(db.pendingOperations)..where(
      (t) =>
          t.id.equals(id) &
          t.payloadJson.equals(payloadJson) &
          t.attempts.equals(1) &
          t.status.equals('failed') &
          t.lastError.equals(_journalError),
    )).write(const PendingOperationsCompanion(
      status: Value('pending'),
      attempts: Value(0),
      lastError: Value(null),
    ));
    return updated == 1;
  }

  /// A record whose ID a person locked on the server.
  static const lockedPrefix = 'locked:';

  static bool isLocked(PendingOperation row) =>
      row.status == 'cancelled' &&
      row.lastError?.startsWith(lockedPrefix) == true;

  /// Closes a record after the server has locked its ID. The content stays on
  /// the device; it is never reported as synced.
  Future<bool> closeLocked(PendingOperation expected, String note) async {
    if (expected.status != 'failed' ||
        !OfflineBookOperation.lockable(expected.operationType)) {
      return false;
    }
    final changed =
        await (db.update(db.pendingOperations)..where(
              (t) =>
                  t.id.equals(expected.id) &
                  t.status.equals('failed') &
                  t.attempts.equals(expected.attempts) &
                  t.payloadJson.equals(expected.payloadJson),
            ))
            .write(
              PendingOperationsCompanion(
                status: const Value('cancelled'),
                lastError: Value('$lockedPrefix $note'),
              ),
            );
    return changed == 1;
  }

  /// Tìm giao dịch theo requestId.
  ///
  /// Trả về null nếu giao dịch chưa có trong Outbox.
  /// Không thay đổi trạng thái hoặc gửi Firebase.
  Future<PendingOperation?> getById(String requestId) async {
    if (requestId.trim().isEmpty) {
      throw ArgumentError('requestId không được để trống.');
    }

    return (db.select(
      db.pendingOperations,
    )..where((t) => t.id.equals(requestId))).getSingleOrNull();
  }

  /// Takes a record a person asked to send straight to `syncing`, only while it
  /// is exactly as they reviewed it. It never waits in `pending`, where it could
  /// be sent later without being asked again. Payload and ID are not changed.
  Future<PendingOperation?> claimReviewed(PendingOperation expected) async {
    if (!['pending', 'failed'].contains(expected.status) ||
        isConflict(expected)) {
      return null;
    }
    return db.transaction(() async {
      final error = expected.lastError;
      final changed =
          await (db.update(db.pendingOperations)..where(
                (t) =>
                    t.id.equals(expected.id) &
                    t.status.equals(expected.status) &
                    t.attempts.equals(expected.attempts) &
                    t.payloadJson.equals(expected.payloadJson) &
                    (error == null
                        ? t.lastError.isNull()
                        : t.lastError.equals(error)),
              ))
              .write(
                PendingOperationsCompanion(
                  status: const Value('syncing'),
                  attempts: Value(expected.attempts + 1),
                  lastError: Value(
                    'claim:${DateTime.now().millisecondsSinceEpoch}',
                  ),
                ),
              );
      return changed == 1 ? await getById(expected.id) : null;
    });
  }

  /// Closes a sale after the server has accepted that its ID is closed. The
  /// content stays on the device; it is never reported as synced.
  Future<bool> closeAbandoned(PendingOperation expected, String note) async {
    if (expected.status != 'failed' ||
        expected.operationType != 'checkout.v1' ||
        isConflict(expected)) {
      return false;
    }
    final changed =
        await (db.update(db.pendingOperations)..where(
              (t) =>
                  t.id.equals(expected.id) &
                  t.status.equals('failed') &
                  t.attempts.equals(expected.attempts) &
                  t.payloadJson.equals(expected.payloadJson),
            ))
            .write(
              PendingOperationsCompanion(
                status: const Value('cancelled'),
                lastError: Value('$abandonedPrefix $note'),
              ),
            );
    return changed == 1;
  }

  /// Closes a reviewed record that must not be sent. The record and its payload
  /// stay on the device; it is never reported as synced.
  Future<bool> closeReconciled(PendingOperation expected, String note) async {
    if (!isConflict(expected)) return false;
    final changed =
        await (db.update(db.pendingOperations)..where(
              (t) =>
                  t.id.equals(expected.id) &
                  t.status.equals('failed') &
                  t.attempts.equals(expected.attempts) &
                  t.payloadJson.equals(expected.payloadJson),
            ))
            .write(
              PendingOperationsCompanion(
                status: const Value('cancelled'),
                lastError: Value('$reconciledPrefix $note'),
              ),
            );
    return changed == 1;
  }

  static bool canCancel(PendingOperation row) =>
      (row.status == 'pending' && row.attempts == 0) ||
      (row.status == 'failed' &&
          row.lastError?.startsWith('permanent:') == true);

  Future<bool> cancelReviewed(PendingOperation expected) async {
    if (!canCancel(expected)) return false;
    final count =
        await (db.update(db.pendingOperations)..where(
              (t) =>
                  t.id.equals(expected.id) &
                  t.status.equals(expected.status) &
                  t.attempts.equals(expected.attempts) &
                  t.payloadJson.equals(expected.payloadJson),
            ))
            .write(
              const PendingOperationsCompanion(status: Value('cancelled')),
            );
    return count == 1;
  }

  /// Lưu lệnh checkout vào Outbox.
  /// Không tự gửi Firebase ở bước này.
  Future<void> enqueueCheckout(OfflineCheckoutCommand command) async {
    final invalid = OfflineCheckoutPreflight.invalidReason(command);
    if (invalid != null) throw ArgumentError(invalid);

    await enqueue(
      id: command.requestId,
      operationType: 'checkout.v1',
      payloadJson: command.encode(),
    );
  }

  // Thêm một thao tác mới vào hàng đợi.
  Future<void> enqueue({
    required String id,
    required String operationType,
    required String payloadJson,
  }) async {
    await db
        .into(db.pendingOperations)
        .insert(
          PendingOperationsCompanion.insert(
            id: id,
            operationType: operationType,
            payloadJson: payloadJson,
          ),
        );
  }

  // Lấy các thao tác đang chờ đồng bộ.
  Future<List<PendingOperation>> getPending() {
    return (db.select(db.pendingOperations)
          ..where((t) => t.status.equals('pending'))
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
  }

  /// Never change base units while this device has any unresolved offline
  /// receipt/sale/payment. Other devices must also be checked by the operator.
  Future<bool> hasUnsettledOperations() async =>
      (await unsettledOperations()).isNotEmpty;

  /// Everything the server has not confirmed and no person has closed.
  Future<List<PendingOperation>> unsettledOperations() => (db.select(
    db.pendingOperations,
  )..where((t) => t.status.isIn(['pending', 'syncing', 'failed']))).get();

  // Đánh dấu thao tác đã được máy chủ xác nhận.
  Future<void> markSynced(String id) async {
    await (db.update(
      db.pendingOperations,
    )..where((t) => t.id.equals(id))).write(
      const PendingOperationsCompanion(
        status: Value('synced'),
        lastError: Value(null),
      ),
    );
  }

  // Ghi nhận thao tác bị lỗi.
  Future<void> markFailed(String id, String error) async {
    await (db.update(
      db.pendingOperations,
    )..where((t) => t.id.equals(id))).write(
      PendingOperationsCompanion(
        status: const Value('failed'),
        lastError: Value(error),
      ),
    );
  }

  // Đưa thao tác lỗi trở lại hàng chờ.
  Future<void> retryFailed(String id) async {
    await (db.update(
      db.pendingOperations,
    )..where((t) => t.id.equals(id) & t.status.equals('failed'))).write(
      const PendingOperationsCompanion(
        status: Value('pending'),
        lastError: Value(null),
      ),
    );
  }

  /// Chỉ mở lại một lần gửi lỗi tạm thời ĐÃ được máy chủ kiểm tra là
  /// chưa tồn tại. Caller phải tự xác minh requestId bằng Source.server.
  /// Không chạm vào đơn uncertain / permanent và không xóa dữ liệu.
  Future<bool> requeueVerifiedTemporary({
    required String id,
    required int expectedAttempts,
    required String expectedError,
    int? maxAttempts = 3,
  }) async {
    if (!expectedError.startsWith('temporary:') ||
        expectedAttempts < 1 ||
        (maxAttempts != null && expectedAttempts >= maxAttempts)) {
      return false;
    }
    final changed =
        await (db.update(db.pendingOperations)..where(
              (t) =>
                  t.id.equals(id) &
                  t.status.equals('failed') &
                  t.attempts.equals(expectedAttempts) &
                  t.lastError.equals(expectedError),
            ))
            .write(
              const PendingOperationsCompanion(
                status: Value('pending'),
                lastError: Value('auto-retry-verified'),
              ),
            );
    return changed == 1;
  }

  // Lấy một thao tác chờ và chuyển sang trạng thái đang đồng bộ.
  Future<PendingOperation?> claimNext({String? expectedId}) async {
    return db.transaction(() async {
      final items =
          await (db.select(db.pendingOperations)
                ..where(
                  (t) =>
                      t.status.equals('pending') &
                      (expectedId == null
                          ? const Constant(true)
                          : t.id.equals(expectedId)),
                )
                ..orderBy([
                  (t) => OrderingTerm.asc(t.createdAt),
                  (t) => OrderingTerm.asc(t.id),
                ])
                ..limit(1))
              .get();

      if (items.isEmpty) return null;

      final item = items.first;

      final changed =
          await (db.update(db.pendingOperations)..where(
                (t) => t.id.equals(item.id) & t.status.equals('pending'),
              ))
              .write(
                PendingOperationsCompanion(
                  status: const Value('syncing'),
                  attempts: Value(item.attempts + 1),
                  lastError: Value(
                    'claim:${DateTime.now().millisecondsSinceEpoch}',
                  ),
                ),
              );

      if (changed != 1) return null;

      return (db.select(
        db.pendingOperations,
      )..where((t) => t.id.equals(item.id))).getSingle();
    });
  }

  /// Complete only the exact worker claim that performed the dispatch.
  /// A late response must never overwrite a newer reconciliation outcome.
  Future<bool> completeClaimed({
    required String id,
    required int attempts,
  }) async {
    final updated =
        await (db.update(db.pendingOperations)..where(
              (t) =>
                  t.id.equals(id) &
                  t.status.equals('syncing') &
                  t.attempts.equals(attempts),
            ))
            .write(
              const PendingOperationsCompanion(
                status: Value('synced'),
                lastError: Value(null),
              ),
            );
    return updated == 1;
  }

  /// Quarantine only the exact worker claim that failed.
  /// A verified synced order can never be demoted back to failed.
  Future<bool> failClaimed({
    required String id,
    required int attempts,
    required String error,
  }) async {
    final updated =
        await (db.update(db.pendingOperations)..where(
              (t) =>
                  t.id.equals(id) &
                  t.status.equals('syncing') &
                  t.attempts.equals(attempts),
            ))
            .write(
              PendingOperationsCompanion(
                status: const Value('failed'),
                lastError: Value(error),
              ),
            );
    return updated == 1;
  }

  // Khôi phục thao tác đang đồng bộ nhưng bị gián đoạn.
  // Chỉ gọi khi không còn worker đồng bộ cũ đang hoạt động.
  Future<int> recoverInterrupted() async {
    return (db.update(db.pendingOperations)
          ..where((t) => t.status.equals('syncing')))
        .write(const PendingOperationsCompanion(status: Value('pending')));
  }

  /// Cách ly các thao tác bị gián đoạn.
  /// Không tự động gửi lại khi chưa xác minh Firebase.
  Future<int> quarantineInterrupted({Duration? staleAfter}) async {
    final table = db.pendingOperations;
    final replacement = const PendingOperationsCompanion(
      status: Value('failed'),
      lastError: Value(
        'Giao dịch bị gián đoạn. Cần xác minh server trước khi gửi lại.',
      ),
    );
    if (staleAfter == null) {
      return (db.update(
        table,
      )..where((t) => t.status.equals('syncing'))).write(replacement);
    }
    final cutoff = DateTime.now().subtract(staleAfter).millisecondsSinceEpoch;
    final rows = await (db.select(
      table,
    )..where((t) => t.status.equals('syncing'))).get();
    var changed = 0;
    for (final row in rows) {
      final claim = row.lastError;
      final timestamp = claim?.startsWith('claim:') == true
          ? int.tryParse(claim!.substring(6))
          : null;
      if (timestamp != null && timestamp > cutoff) continue;
      changed +=
          await (db.update(table)..where(
                (t) =>
                    t.id.equals(row.id) &
                    t.status.equals('syncing') &
                    t.attempts.equals(row.attempts),
              ))
              .write(replacement);
    }
    return changed;
  }
}
