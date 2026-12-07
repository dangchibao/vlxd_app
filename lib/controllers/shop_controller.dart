import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../data/demo_repository.dart';
import '../data/firestore_repository.dart';
import '../data/store_connection.dart';
import '../data/local/cart_draft_repository.dart';
import '../data/local/shop_snapshot_cache.dart';
import '../data/sync/checkout_content.dart';
import '../data/sync/offline_checkout_command.dart';
import '../data/sync/offline_book_operation.dart';
import '../data/sync/outbox_repository.dart';
import '../domain/shop.dart';
import '../domain/business_ledger.dart';
import '../domain/unit_rules.dart';
import '../domain/purchase_history.dart';
import '../domain/product_discovery.dart';

/// A checkout request ID already became a saved order whose contents differ
/// from the cart being submitted. The cart is kept under a new request ID.
class CheckoutAlreadySaved extends StateError {
  CheckoutAlreadySaved(this.orderId, super.message);
  final String orderId;
}

/// An online checkout whose result is unknown. Its content is kept in the
/// Outbox and the cart is locked under the same request ID.
class CheckoutUnverified extends StateError {
  CheckoutUnverified(this.requestId)
    : super(
        'Chưa xác minh được đơn này trên máy chủ, có thể đã lưu. Nội dung đã '
        'gửi được giữ trong "Giao dịch chưa đồng bộ" và giỏ được khóa. Không bán '
        'lại đơn này khi chưa kiểm tra; có thể bấm "Tạo đơn mới" để bán cho '
        'khách tiếp theo.',
      );
  final String requestId;
}

/// A record kept in the Outbox may have been saved. It stays on the device
/// under the same ID and must be checked, not entered again.
class OperationUnverified extends StateError {
  OperationUnverified(this.operationId, super.message);
  final String operationId;
}

class ReceiptUnverified extends OperationUnverified {
  ReceiptUnverified(String operationId)
    : super(
        operationId,
        'Chưa xác minh được phiếu nhập trên máy chủ, có thể đã lưu. Phiếu được '
        'giữ trong "Giao dịch chưa đồng bộ". Không nhập lại; hãy kiểm tra ở đó.',
      );
}

class MoneyUnverified extends OperationUnverified {
  MoneyUnverified(String operationId)
    : super(
        operationId,
        'Chưa xác minh được kết quả, có thể đã lưu. Chứng từ được giữ trong '
        '"Giao dịch chưa đồng bộ". Không lập lại; hãy kiểm tra ở đó.',
      );
}

class ReturnUnverified extends OperationUnverified {
  ReturnUnverified(String operationId)
    : super(
        operationId,
        'Chưa xác minh được phiếu trả trên máy chủ, có thể đã lưu. Phiếu được '
        'giữ trong "Giao dịch chưa đồng bộ". Không lập lại và không hoàn tiền hay '
        'xuất hàng lần nữa; hãy kiểm tra ở đó.',
      );
}

/// The commit succeeded but another session is active by now.
class SessionChangedAfterCommit extends StateError {
  SessionChangedAfterCommit()
    : super('Phiên đăng nhập đã thay đổi. Hãy kiểm tra lại lịch sử giao dịch.');
}

String _groupDigits(Object? value) => '$value'.replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => '.',
);

class ShopController extends GetxController {
  final ShopRepository repository;

  ShopData data;
  Actor? actor;

  bool busy = false;
  bool syncing = false;
  String? syncError;
  StoreReadFailure? readFailure;
  Future<void> Function(String uid, bool force)? confirmReadToken;

  StreamSubscription<Object?>? _subscription;
  Future<void>? _serverRefresh;
  bool _refreshAgain = false;
  bool get refreshing => _serverRefresh != null;
  DateTime? lastServerSyncAt;
  int _session = 0;
  Timer? _catalogSupplierTimer;
  bool _catalogSupplierRunning = false;
  String? _catalogSupplierFailedPlan;
  String? catalogSupplierAutoError;

  // Metadata only: never infer a bill, payment or historical receipt link.
  // Wait for a server snapshot and use the existing revision-checked transaction.
  void _scheduleCatalogSupplierCodes() {
    if (repository is! FirestoreRepository || actor?.canAdmin != true ||
        syncing || showingOfflineSnapshot || syncError != null ||
        _catalogSupplierRunning || _catalogSupplierTimer != null) {
      return;
    }
    final plan = BusinessLedger.catalogSupplierPlan(data).create;
    if (plan.isEmpty || jsonEncode(plan) == _catalogSupplierFailedPlan) return;
    final generation = _session;
    _catalogSupplierTimer = Timer(const Duration(milliseconds: 600), () {
      _catalogSupplierTimer = null;
      if (generation == _session) unawaited(_createMissingCatalogSuppliers());
    });
  }

  Future<void> _createMissingCatalogSuppliers() async {
    if (_catalogSupplierRunning || actor?.canAdmin != true || syncing ||
        showingOfflineSnapshot || syncError != null) {
      return;
    }
    if (busy || cartEditingLocked) return; // next navigation/commit retries
    final generation = _session;
    final current = actor;
    final epoch = data.adminEpoch;
    final names = BusinessLedger.catalogSupplierPlan(data).create;
    if (names.isEmpty) return;
    _catalogSupplierRunning = true;
    var progressed = false;
    try {
      final outbox = _checkoutOutbox;
      if (outbox == null || await outbox.hasUnsettledOperations()) return;
      if (generation != _session || actor != current || data.adminEpoch != epoch ||
          busy || syncing || showingOfflineSnapshot || syncError != null || cartEditingLocked) {
        return;
      }
      final batch = {for (final name in names.take(5)) name: const Uuid().v4()};
      final count = await change((d, a) => BusinessLedger.createCatalogSuppliers(d, a, batch));
      if (generation != _session) return;
      catalogSupplierAutoError = null;
      _catalogSupplierFailedPlan = null;
      progressed = count > 0;
    } catch (_) {
      if (generation == _session) {
        _catalogSupplierFailedPlan = jsonEncode(names);
        catalogSupplierAutoError = 'Chưa tự tạo được mã NCC. Có thể thử lại trong Thao tác danh mục.';
      }
    } finally {
      _catalogSupplierRunning = false;
      if (generation == _session) {
        update();
        if (progressed) _scheduleCatalogSupplierCodes();
      }
    }
  }


  OutboxRepository? _checkoutOutbox;
  ShopSnapshotCache? _snapshotCache;
  bool showingOfflineSnapshot = false;
  DateTime? snapshotAt;
  CartDraftRepository? _drafts;
  String? draftSaveError;

  // Thông tin nhập dở chỉ lưu cục bộ, không có giá trị giao dịch.
  String draftCustomerId = '';
  String draftShippingText = '0';
  String draftPaidText = '';
  String draftDiscountText = '';
  String draftNegativeReason = '';
  bool draftHold = false;
  int draftFormRevision = 0;

  void updateDraftForm({
    required String customerId,
    required String shippingText,
    required String paidText,
    String discountText = '',
    required bool hold,
    required String negativeReason,
  }) {
    if (cartEditingLocked) return;
    draftCustomerId = customerId;
    draftShippingText = shippingText;
    draftPaidText = paidText;
    draftDiscountText = discountText;
    draftHold = hold;
    draftNegativeReason = negativeReason;
    _cartChanged();
  }

  void _resetDraftForm() {
    draftCustomerId = '';
    draftShippingText = '0';
    draftPaidText = '';
    draftDiscountText = '';
    draftHold = false;
    draftNegativeReason = '';
    draftFormRevision++;
  }

  void attachShopSnapshotCache(ShopSnapshotCache cache) {
    _snapshotCache = cache;
  }

  void attachCartDrafts(CartDraftRepository drafts) {
    _drafts = drafts;
  }

  void _cartChanged() {
    if (!_internalCartMutation && !cartEditingLocked &&
        cart.isEmpty && _requestId.startsWith('quote-')) {
      _requestId = const Uuid().v4();
      _resetDraftForm();
    }
    if (_internalCartMutation ||
        !isLive ||
        actor == null ||
        cartEditingLocked) {
      return;
    }
    final drafts = _drafts;
    if (drafts == null) return;
    final owner = actor!.id;
    final id = requestId;
    final lines = cart
        .map(
          (l) => <String, Object?>{
            'productId': l.productId,
            'area': l.area,
            'note': l.note,
            if (l.saleUnit.isNotEmpty) 'saleUnit': l.saleUnit,
            if (l.saleQuantity != null) 'saleQuantity': l.saleQuantity,
          },
        )
        .toList();
    final task = lines.isEmpty
        ? drafts.delete(owner)
        : drafts.save(
            actorId: owner,
            requestId: id,
            lines: lines,
            customerId: draftCustomerId,
            shippingText: draftShippingText,
            paidText: draftPaidText,
            discountText: draftDiscountText,
            hold: draftHold,
            negativeReason: draftNegativeReason,
          );
    task.then(
      (_) {
        draftSaveError = null;
      },
      onError: (Object error) {
        draftSaveError = 'Không lưu được giỏ nháp trên máy: $error';
        update();
      },
    );
  }

  /// Khôi phục thủ công để không tự chèn hàng vào giỏ đã bắt đầu bán.
  /// Không phục hồi nháp nếu requestId đó đã nằm trong Outbox.
  Future<bool> restoreLocalDraft() async {
    final drafts = _drafts;
    final owner = actor?.id;
    if (!isLive || drafts == null || owner == null) return false;
    if (cart.isNotEmpty || busy || cartEditingLocked) return false;
    final generation = _session;
    final raw = await drafts.read(owner);
    if (raw == null) return false;
    final id = raw['requestId'];
    final storedLines = raw['lines'];
    if (id is! String ||
        id.isEmpty ||
        storedLines is! List ||
        storedLines.isEmpty) {
      throw const FormatException('Giỏ nháp không có dữ liệu hợp lệ.');
    }
    if (await _checkoutOutbox?.getById(id) != null) {
      // Đã nằm trong Outbox: không được phục hồi như một giỏ chưa bán.
      return false;
    }
    // Máy chủ đã có đơn cùng mã. Khôi phục không bao giờ xóa nháp.
    final saved = data.orders.where((o) => o['requestId'] == id).firstOrNull;
    final recovered = <CartLine>[];
    for (final entry in storedLines) {
      if (entry is! Map ||
          entry['productId'] is! String ||
          entry['area'] is! int ||
          entry['area'] <= 0 ||
          entry['note'] is! String) {
        throw const FormatException('Dữ liệu sản phẩm trong nháp bị lỗi.');
      }
      final productId = entry['productId'] as String;
      if (!data.products.any((p) => p.id == productId && p.active)) {
        throw StateError(
          'Sản phẩm trong giỏ nháp không còn khả dụng: $productId',
        );
      }
      recovered.add(
        CartLine(
          productId,
          entry['area'] as int,
          note: entry['note'] as String,
          saleQuantity: entry['saleQuantity'] as String?,
          saleUnit: entry['saleUnit'] is String
              ? entry['saleUnit'] as String
              : '',
        ),
      );
    }
    if (generation != _session ||
        actor?.id != owner ||
        cart.isNotEmpty ||
        cartEditingLocked) {
      return false;
    }
    // Nháp v1 cũ không có các trường này; lấy giá trị mặc định.
    final customerId = raw['customerId'];
    final shippingText = raw['shippingText'];
    final paidText = raw['paidText'];
    final discountText = raw['discountText'];
    final hold = raw['hold'];
    final negativeReason = raw['negativeReason'];
    if ((customerId != null && customerId is! String) ||
        (shippingText != null && shippingText is! String) ||
        (paidText != null && paidText is! String) ||
        (discountText != null && discountText is! String) ||
        (hold != null && hold is! bool) ||
        (negativeReason != null && negativeReason is! String)) {
      throw const FormatException('Thông tin thanh toán trong nháp bị lỗi.');
    }
    final recoveredCustomer = customerId is String ? customerId : '';
    if (recoveredCustomer.isNotEmpty &&
        !data.customers.any(
          (customer) => customer['id'] == recoveredCustomer,
        )) {
      throw StateError('Khách hàng trong giỏ nháp không còn trong danh sách.');
    }
    if (saved != null &&
        saved['customerId'] == recoveredCustomer &&
        ShopData.sameLines(saved, recovered)) {
      throw StateError(
        'Giỏ nháp này trùng đơn ${saved['id']} đã lưu. Kiểm tra đơn trong '
        'Hóa đơn; không khôi phục để tránh bán trùng. Nháp vẫn được giữ.',
      );
    }
    _internalCartMutation = true;
    try {
      // Nháp khác đơn đã lưu: giữ nội dung dưới mã giao dịch mới.
      _requestId = saved == null ? id : const Uuid().v4();
      cart.addAll(recovered);
      draftCustomerId = recoveredCustomer;
      draftShippingText = shippingText is String ? shippingText : '0';
      draftPaidText = paidText is String ? paidText : '';
      draftDiscountText = discountText is String ? discountText : '';
      draftHold = hold is bool ? hold : false;
      draftNegativeReason = negativeReason is String ? negativeReason : '';
      draftFormRevision++;
    } finally {
      _internalCartMutation = false;
    }
    if (saved != null) {
      _cartChanged();
      update();
      throw StateError(
        'Đã khôi phục giỏ nháp, nhưng lần chốt trước của giỏ này đã lưu đơn '
        '${saved['id']} với nội dung khác. Đối chiếu ${saved['id']} trong Hóa '
        'đơn và bỏ phần đã bán trước khi chốt.',
      );
    }
    update();
    return true;
  }

  /// Owners of the checkout guard and of [busy]. Only the owner may release
  /// them, so a call left over from an earlier session cannot unlock this one.
  Object? _checkoutGuard;
  Object? _busyOwner;
  bool get _checkoutGuardRunning => _checkoutGuard != null;
  bool _cartWriteLocked = false;
  bool _internalCartMutation = false;
  final _sending = <String>{};

  /// Whether this request ID is being sent online right now. Survives logout:
  /// the request is still travelling.
  bool isSendingCheckout(String id) => _sending.contains(id);

  Object _takeBusy() {
    busy = true;
    return _busyOwner = Object();
  }

  void _releaseBusy(Object owner) {
    if (!identical(_busyOwner, owner)) return;
    _busyOwner = null;
    busy = false;
  }

  void _releaseCheckoutGuard(Object owner) {
    if (identical(_checkoutGuard, owner)) _checkoutGuard = null;
  }

  /// Bumped when the Outbox record of a cart changes, to refresh cached reads.
  int outboxStamp = 0;

  void noteOutboxChanged() {
    outboxStamp++;
    update();
  }

  bool get cartEditingLocked =>
      isLive && (_cartWriteLocked || _checkoutGuardRunning);

  void _ensureCartEditable() {
    if (_internalCartMutation) return;
    if (cartEditingLocked) {
      throw StateError(
        'Giỏ hàng đang được xử lý hoặc đã lưu vào Outbox. '
        'Không được chỉnh sửa hay gửi lại mã giao dịch này.',
      );
    }
  }

  void _clearCartInternally() {
    _internalCartMutation = true;
    try {
      cart.clear();
    } finally {
      _internalCartMutation = false;
    }
  }

  /// Kết nối Outbox dùng để bảo vệ checkout online.
  void attachCheckoutOutbox(OutboxRepository outbox) {
    _checkoutOutbox = outbox;
  }

  bool get isLive => repository is TransactionalShopRepository;

  int page = 0;
  final _productFilters = <int, ({String query, String group, String category})>{};
  String query = '';
  String group = 'Tất cả';
  String catalogCategory = 'Tất cả';

  String _requestId = const Uuid().v4();
  String get requestId => _requestId;
  set requestId(String value) {
    if (value != _requestId && cartEditingLocked && !_internalCartMutation) {
      throw StateError('Không thể thay requestId của giỏ hàng đang khóa.');
    }
    _requestId = value;
  }

  late final List<CartLine> cart = _ProtectedCart(
    _ensureCartEditable,
    _cartChanged,
  );

  ShopController(this.repository, this.data);

  // ============================================================
  // SESSION / FIREBASE CONNECTION
  // ============================================================

  Future<void> connect(Actor user) async {
    final generation = ++_session;
    _catalogSupplierTimer?.cancel();
    _catalogSupplierTimer = null;
    _catalogSupplierFailedPlan = null;
    catalogSupplierAutoError = null;
    await _subscription?.cancel();
    if (generation != _session) return;
    _subscription = null;

    if (actor?.id != user.id) _clearProductFilters();
    actor = user;
    _serverRefresh = null;
    _refreshStartedAt = null;
    serverRevision = null;
    _appliedSnapshot = null;
    _refreshAgain = false;
    lastServerSyncAt = null;
    snapshotAt = null;
    data = ShopData.empty();
    showingOfflineSnapshot = false;
    syncing = true;
    syncError = null;
    readFailure = null;
    update();

    // SessionController has already approved this actor from the user profile.
    // A cached snapshot never grants login rights by itself.
    try {
      final cached = await _snapshotCache?.load(user.id);
      if (generation != _session) return;
      if (cached != null) {
        data = cached.data;
        snapshotAt = cached.at;
        showingOfflineSnapshot = true;
        syncing = false;
        syncError = 'Đang kết nối…';
        update();
      }
    } catch (_) {
      // Local storage failure should not prevent loading from Firebase.
    }

    if (generation != _session) return;
    final live = repository;
    if (live is FirestoreRepository) {
      unawaited(refreshFromServer());
    } else {
      _subscription = (live as TransactionalShopRepository).watch().listen(
        (next) {
          if (generation == _session) _applyServerSnapshot(user, next);
        },
        onError: (Object _) {
          if (generation == _session) markServerUnconfirmed();
        },
      );
    }
  }

  void markServerUnconfirmed([StoreReadFailure? failure]) {
    if (actor == null) return;
    if (failure != null) readFailure = failure;
    showingOfflineSnapshot = snapshotAt != null &&
        !StoreReadFailure.accessDenied(readFailure?.code ?? '');
    syncing = false;
    syncError = showingOfflineSnapshot
        ? 'Kết nối chậm. Đang dùng dữ liệu lần cuối.'
        : 'Không thể kết nối. Thử lại.';
    update();
  }

  /// Revision of the store data last confirmed by the server.
  int? serverRevision;
  int _confirmations = 0;
  DateTime? _refreshStartedAt;
  (String, int, int)? _appliedSnapshot;

  /// How long the running server check has waited.
  Duration get refreshingFor => _refreshStartedAt == null
      ? Duration.zero
      : DateTime.now().difference(_refreshStartedAt!);

  /// [unlessConfirmedWithin] skips a check right after one that succeeded.
  Future<void> refreshFromServer({
    bool recheckIfRunning = false,
    Duration? unlessConfirmedWithin,
  }) {
    final user = actor;
    if (user == null || repository is! TransactionalShopRepository) {
      return Future<void>.value();
    }
    if (busy || _serverRefresh != null) {
      _refreshAgain = _refreshAgain || busy || recheckIfRunning;
      return _serverRefresh ?? Future<void>.value();
    }
    final last = lastServerSyncAt;
    if (unlessConfirmedWithin != null &&
        last != null &&
        !showingOfflineSnapshot &&
        DateTime.now().difference(last) < unlessConfirmedWithin) {
      return Future<void>.value();
    }
    final generation = _session;
    final task = _pullFromServer(user, generation);
    _serverRefresh = task;
    _refreshStartedAt = DateTime.now();
    update();
    return task;
  }

  /// Reopens the server connection, never while this device is writing.
  /// [afterAbsence]: the app was in the background long enough for a download
  /// in progress to be dead.
  Future<bool> reconnectServer({bool afterAbsence = false}) async {
    final live = repository;
    if (live is! FirestoreRepository ||
        busy ||
        _sending.isNotEmpty ||
        (!afterAbsence && live.downloadingEverything)) {
      return false;
    }
    return live.reconnect();
  }

  void reopenConnection() => unawaited(
    reconnectServer().then<void>((_) {}).catchError((Object _) {}),
  );

  /// The sync button. Joins a check already running and answers within
  /// [limit]; reports success only once the server has confirmed the data.
  Future<String> syncNow({Duration limit = const Duration(seconds: 15)}) async {
    if (actor == null) return 'Không thể kết nối. Thử lại.';
    final confirmations = _confirmations;
    final before = serverRevision;
    // A check waiting this long is stuck on a dropped connection. Not awaited:
    // the answer below must arrive within [limit] whatever happens.
    if (refreshingFor > const Duration(seconds: 12)) reopenConnection();
    try {
      await refreshFromServer().timeout(limit);
    } on TimeoutException {
      // Keeps running; the banner shows the outcome.
    }
    if (_confirmations != confirmations) {
      return before != null && before == serverRevision
          ? 'Dữ liệu đã mới nhất.'
          : 'Đã cập nhật dữ liệu.';
    }
    return refreshing && snapshotAt != null
        ? 'Kết nối chậm. Đang dùng dữ liệu lần cuối.'
        : 'Không thể kết nối. Thử lại.';
  }

  Future<void> _pullFromServer(Actor user, int generation) async {
    try {
      final live = repository;
      final token = confirmReadToken;
      final confirmed = live is FirestoreRepository
          ? token == null
              ? await live.loadConfirmed()
              : await readStoreWithRetry(
                  token: (force) => token(user.id, force),
                  // The repository limits each step itself: 10 s for the
                  // small revision document, longer for downloading it all.
                  read: (_) => live.loadConfirmed(
                    timeout: const Duration(seconds: 20),
                    fullTimeout: const Duration(seconds: 120),
                  ),
                  firstTimeout: const Duration(seconds: 135),
                  retryTimeout: const Duration(seconds: 135),
                  step: 'Tải dữ liệu cửa hàng',
                  isCurrent: () => generation == _session,
                  onFailure: StoreConnectionLog.add,
                  reconnect: reconnectServer,
                )
          : (data: await live.load(), revision: null);
      if (generation != _session) return;
      if (busy) {
        _refreshAgain = true;
      } else {
        _applyServerSnapshot(user, confirmed.data, revision: confirmed.revision);
      }
      if (live is FirestoreRepository) _watchConfirmed(live, generation);
    } catch (error) {
      if (generation == _session) {
        markServerUnconfirmed(error is StoreReadFailure
            ? error
            : StoreReadFailure('Tải dữ liệu cửa hàng', StoreReadFailure.codeOf(error)));
      }
    } finally {
      if (generation == _session) {
        _serverRefresh = null;
        _refreshStartedAt = null;
        update();
        _drainServerRefresh();
      }
    }
  }

  void _watchConfirmed(FirestoreRepository live, int generation) {
    if (_subscription != null) return;
    var first = true;
    _subscription = live.watchServer().listen((confirmed) {
      if (generation != _session) return;
      // Recheck the first event too, to catch writes between load and listen.
      if (confirmed) {
        unawaited(refreshFromServer(recheckIfRunning: true));
      } else if (!first && snapshotAt != null) {
        markServerUnconfirmed();
      }
      first = false;
    }, onError: (Object error) {
      if (generation != _session) return;
      final failure = StoreReadFailure('Theo dõi dữ liệu cửa hàng', StoreReadFailure.codeOf(error));
      StoreConnectionLog.add(failure);
      if (!StoreReadFailure.accessDenied(failure.code)) markServerUnconfirmed(failure);
      unawaited(refreshFromServer());
    }, onDone: () {
      if (generation == _session) _subscription = null;
    }, cancelOnError: false);
  }

  void _drainServerRefresh() {
    if (!_refreshAgain || busy || refreshing) return;
    _refreshAgain = false;
    unawaited(refreshFromServer());
  }

  void _applyServerSnapshot(Actor user, ShopData next, {int? revision}) {
    data = next;
    serverRevision = revision;
    _confirmations++;
    snapshotAt = lastServerSyncAt = DateTime.now();
    showingOfflineSnapshot = false;
    syncing = false;
    syncError = null;
    readFailure = null;
    update();
    // The same revision is the same data: nothing to look through or rewrite.
    final key = revision == null ? null : (user.id, revision, next.adminEpoch);
    final unchanged = key != null && key == _appliedSnapshot;
    _appliedSnapshot = key;
    if (!unchanged) _scheduleCatalogSupplierCodes();
    // Server data only. Outbox and drafts are stored independently.
    final cache = _snapshotCache;
    if (cache != null) {
      unawaited(() async {
        try {
          if (unchanged && await cache.confirm(user.id)) return;
          await cache.save(user.id, next, revision: revision);
        } catch (_) {
          _appliedSnapshot = null;
        }
      }());
    }
  }

  Future<void> clearSession() async {
    ++_session;
    _serverRefresh = null;
    _refreshStartedAt = null;
    serverRevision = null;
    _appliedSnapshot = null;
    _refreshAgain = false;
    _catalogSupplierTimer?.cancel();
    _catalogSupplierTimer = null;
    _catalogSupplierFailedPlan = null;
    catalogSupplierAutoError = null;

    await _subscription?.cancel();
    _subscription = null;

    _clearProductFilters();
    actor = null;
    data = ShopData.empty();
    showingOfflineSnapshot = false;
    snapshotAt = null;
    lastServerSyncAt = null;
    // A write still travelling keeps its own Outbox record under the account
    // that sent it; it no longer holds anything of this controller.
    _checkoutGuard = null;
    _busyOwner = null;
    busy = false;
    _clearCartInternally();
    _cartWriteLocked = false;
    _resetDraftForm();

    page = 0;
    _requestId = const Uuid().v4();

    syncing = false;
    syncError = null;
    readFailure = null;

    update();
  }

  // ============================================================
  // PRODUCT / SHOP DATA
  // ============================================================

  String catalogStatus = 'Đang bán';

  // Automatically derived filters: no SKU-code convention and no Firestore
  // schema change. Suggestions are not saved as authoritative categories.
  List<String> get catalogCategories {
    final values =
        data.products.map(ProductDiscovery.suggestedCategory).toSet().toList()
          ..sort();
    return ['Tất cả', ...values];
  }

  List<String> get catalogSpecifications {
    final values =
        data.products
            .where(
              (p) =>
                  catalogCategory == 'Tất cả' ||
                  ProductDiscovery.suggestedCategory(p) == catalogCategory,
            )
            .map((p) => ProductDiscovery.displaySpecification(p.size))
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return ['Tất cả', ...values];
  }

  bool _matchesCatalogSpecification(Product p) =>
      group == 'Tất cả' || ProductDiscovery.sameSpecification(p.size, group);

  List<Product> get catalogProducts => data.products.where((p) {
    final statusMatches = switch (catalogStatus) {
      'Ngừng bán' => !p.active && !p.deleted && !p.archivedFromLists,
      'Đã ẩn' => p.archivedFromLists && !p.deleted,
      'Xóa nhầm' => p.deleted,
      'Tất cả' => true,
      _ => p.active && !p.deleted && !p.archivedFromLists,
    };
    return statusMatches &&
        (catalogCategory == 'Tất cả' ||
            ProductDiscovery.suggestedCategory(p) == catalogCategory) &&
        _matchesCatalogSpecification(p) &&
        (ProductDiscovery.hasText(p, query) || _catalogSupplierMatches(p));
  }).toList();

  bool _catalogSupplierMatches(Product p) {
    final needle = ShopData.normalizeProductText(query);
    if (needle.isEmpty) return false;
    final row = BusinessLedger.catalogSupplier(data, p);
    if (row == null) return false;
    final value = ShopData.normalizeProductText('${row['code']} ${row['label']}');
    return needle.split(' ').every(value.contains);
  }

  List<Product> get visibleProducts => data.products
      .where(
        (p) =>
            p.active &&
            !p.deleted &&
            !p.archivedFromLists &&
            _matchesCatalogSpecification(p) &&
            ProductDiscovery.hasText(p, query),
      )
      .toList();

  /// Guard one-time unit correction against unsettled work on THIS device.
  /// Caller must ensure other devices have also finished syncing.
  Future<void> verifyUnitCorrectionReady() async {
    if (isLive) {
      if (showingOfflineSnapshot || syncing || syncError != null) {
        throw StateError(
          'Phải tải dữ liệu Firebase mới nhất trước khi sửa đơn vị.',
        );
      }
      final outbox = _checkoutOutbox;
      if (outbox == null || await outbox.hasUnsettledOperations()) {
        throw StateError(
          'Thiết bị đang có đơn/phiếu offline chưa đồng bộ hoặc cần đối chiếu.',
        );
      }
    }
  }

  Future<T> change<T>(T Function(ShopData d, Actor actor) operation) =>
      _change(operation);

  Future<T> _change<T>(
    T Function(ShopData d, Actor actor) operation, {
    bool receipt = false,
  }) async {
    if (busy) {
      throw StateError('Đang lưu dữ liệu, vui lòng chờ.');
    }

    final current = actor;

    if (current == null) {
      throw StateError('Bạn chưa đăng nhập.');
    }

    current.requireAccess();

    // Giữ nguyên cơ chế bảo vệ giao dịch online.
    if (syncing || (syncError != null && !(receipt && showingOfflineSnapshot))) {
      throw StateError('Chờ đồng bộ thành công trước khi ghi giao dịch.');
    }

    final generation = _session;

    final writing = _takeBusy();
    update();

    try {
      if (repository case final TransactionalShopRepository live) {
        final commit = live is FirestoreRepository
            ? await live.transact(operation, current, expectedAdminEpoch: data.adminEpoch)
            : await live.transact(operation, current);

        if (generation != _session) {
          throw SessionChangedAfterCommit();
        }

        data = commit.data;
        return commit.result;
      } else {
        final next = data.copy();
        final result = operation(next, current);

        await repository.save(next);
        data = next;

        return result;
      }
    } finally {
      _releaseBusy(writing);
      update();
      _scheduleCatalogSupplierCodes();
      _drainServerRefresh();
    }
  }

  // ============================================================
  // NAVIGATION / DEMO
  // ============================================================

  void navigate(int index) {
    if (page == 1 || page == 2) {
      _productFilters[page] = (query: query, group: group, category: catalogCategory);
    }
    page = index;
    final saved = _productFilters[index];
    query = saved?.query ?? '';
    group = saved?.group ?? 'Tất cả';
    catalogCategory = saved?.category ?? 'Tất cả';
    update();
    _scheduleCatalogSupplierCodes();
  }

  void _clearProductFilters() {
    _productFilters.clear();
    query = '';
    group = catalogCategory = 'Tất cả';
    catalogStatus = 'Đang bán';
  }

  void enterDemo(Role role) {
    if (isLive) {
      throw StateError('Không chọn vai trò giả lập trên dữ liệu thật.');
    }

    actor = Actor(role == Role.owner ? 'admin' : 'Nhân viên mẫu', role);

    update();
  }

  void logout() {
    if (isLive) {
      throw StateError('Đăng xuất qua Firebase Authentication.');
    }

    _clearProductFilters();
    actor = null;
    _clearCartInternally();
    _cartWriteLocked = false;
    requestId = const Uuid().v4();

    update();
  }

  // ============================================================
  // CART
  // ============================================================

  static String quoteRequestId(String originalQuoteId) {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(originalQuoteId)) {
      throw ArgumentError('Mã báo giá không hợp lệ.');
    }
    return 'quote-$originalQuoteId';
  }

  Future<void> loadQuoteCart(
    List<CartLine> Function(ShopData data) readLines, {
    required String quoteId,
    required String customerId,
    required int shipping,
    required int discount,
  }) async {
    _ensureCartEditable();
    final activeActor = actor;
    if (activeActor == null) throw StateError('Cần đăng nhập.');
    activeActor.requireAccess();
    final generation = _session;
    final id = quoteRequestId(quoteId);
    if (isLive) {
      final outbox = _checkoutOutbox;
      if (outbox == null) throw StateError('Chưa kết nối Outbox của cửa hàng.');
      if (await outbox.getById(id) != null) {
        throw StateError('Báo giá đã có đơn trong hàng đợi đồng bộ.');
      }
    }
    if (generation != _session || actor != activeActor) {
      throw StateError('Phiên đăng nhập đã thay đổi.');
    }
    _ensureCartEditable();
    final lines = readLines(data);
    if (cart.isNotEmpty || lines.isEmpty) {
      throw StateError('Cần giỏ trống và báo giá có hàng.');
    }
    if (data.orders.any((order) => order['requestId'] == id)) {
      throw StateError('Báo giá đã chuyển thành đơn bán.');
    }
    _requestId = id;
    draftCustomerId = customerId;
    draftShippingText = '$shipping';
    draftDiscountText = discount == 0 ? '' : '$discount';
    draftPaidText = '';
    draftHold = false;
    draftNegativeReason = '';
    draftFormRevision++;
    cart.addAll(lines);
    update();
  }

  /// Load a new purchase draft from live catalog values. Never writes an order.
  Future<void> loadPurchaseCart({
    required String customerId,
    List<CartLine> Function(ShopData data)? readLines,
    required bool merge,
  }) async {
    _ensureCartEditable();
    final activeActor = actor;
    if (activeActor == null) throw StateError('Cần đăng nhập.');
    activeActor.requireAccess();
    if (busy) throw StateError('Giỏ đang được xử lý.');
    final generation = _session;
    final id = requestId;
    final previous = cart.toList();
    final previousCustomer = draftCustomerId;
    if (isLive) {
      final outbox = _checkoutOutbox;
      if (outbox == null) throw StateError('Chưa kết nối Outbox.');
      if (await outbox.getById(id) != null) {
        throw StateError('Giỏ đã lưu offline. Mở đơn mới trước.');
      }
    }
    if (generation != _session || actor != activeActor || id != requestId ||
        previousCustomer != draftCustomerId ||
        previous.length != cart.length ||
        Iterable<int>.generate(previous.length).any((i) => previous[i] != cart[i])) {
      throw StateError('Giỏ hoặc phiên đã đổi. Thử lại.');
    }
    _ensureCartEditable();
    if (busy || (cart.isNotEmpty && !merge)) {
      throw StateError('Giỏ đang có hàng. Kiểm tra trước khi tiếp tục.');
    }
    if (cart.isNotEmpty && draftCustomerId.isNotEmpty && draftCustomerId != customerId) {
      throw StateError('Giỏ đang thuộc khách khác.');
    }
    if (!data.customers.any((row) => row['id'] == customerId && row['active'] != false)) {
      throw StateError('Khách không còn khả dụng.');
    }
    final lines = readLines?.call(data) ?? const <CartLine>[];
    if (readLines != null && lines.isEmpty) throw StateError('Chọn ít nhất một mặt hàng.');
    checkReorderStock(data, cart, lines);
    if (cart.isEmpty) _resetDraftForm();
    draftCustomerId = customerId;
    draftFormRevision++;
    if (lines.isNotEmpty) {
      cart.addAll(lines);
    } else {
      _cartChanged();
    }
    navigate(2);
  }

  void addCart(
    Product p,
    int area, {
    String? note,
    String? saleUnit,
    String? saleQuantity,
  }) {
    _ensureCartEditable();
    if (area <= 0) {
      throw ArgumentError('Số lượng phải lớn hơn 0.');
    }

    final nextNote = (note ?? p.note).trim();

    if (nextNote.length > 1000) {
      throw ArgumentError('Lưu ý tối đa 1.000 ký tự.');
    }

    final chosenUnit = saleUnit?.isNotEmpty == true ? saleUnit! : p.packUnit;
    if (chosenUnit != p.unit && !p.isSecondaryUnit(chosenUnit)) {
      throw ArgumentError('Đơn vị bán không phù hợp với sản phẩm.');
    }
    final quantity = saleQuantity == null ? null : saleDecimal(saleQuantity);
    if (quantity == '0') throw ArgumentError('Số lượng phải lớn hơn 0.');
    final index = cart.indexWhere(
      (line) =>
          line.productId == p.id &&
          (line.saleUnit.isEmpty ? p.packUnit : line.saleUnit) == chosenUnit,
    );

    if (index < 0) {
      cart.add(
        CartLine(
          p.id,
          area,
          note: nextNote,
          saleUnit: chosenUnit,
          saleQuantity: quantity,
        ),
      );
    } else {
      final merged = mergeLineNotes([cart[index].note, nextNote]);

      if (merged.length > 1000) {
        throw ArgumentError('Lưu ý tối đa 1.000 ký tự.');
      }

      cart[index] = CartLine(
        p.id,
        cart[index].area + area,
        note: merged,
        saleUnit: chosenUnit,
        saleQuantity: cart[index].saleQuantity != null && quantity != null
            ? addSaleQuantities(cart[index].saleQuantity!, quantity)
            : null,
      );
    }

    update();
  }

  int get subtotal => cartSubtotal(data, cart);

  // ============================================================
  // OFFLINE CHECKOUT - PREPARE
  // ============================================================

  /// Chuẩn bị lệnh checkout offline.
  ///
  /// Chỉ tạo dữ liệu, chưa lưu Drift hay gửi Firebase.
  /// Không xóa giỏ hàng hoặc thay đổi requestId.
  Future<void> queueBookOperation(OfflineBookOperation command) async {
    final current = actor;
    final outbox = _checkoutOutbox;
    if (!isLive ||
        current == null ||
        outbox == null ||
        current.id != command.actorId) {
      throw StateError('Không có phiên hợp lệ để lưu giao dịch.');
    }
    current.requireAccess();
    // Validate against the local view without modifying confirmed balances.
    command.apply(data.copy(), current);
    final payload = command.encode();
    try {
      await outbox.enqueue(
        id: command.id,
        operationType: command.type,
        payloadJson: payload,
      );
    } catch (_) {
      final existing = await outbox.getById(command.id);
      if (existing?.operationType != command.type ||
          existing?.payloadJson != payload) {
        rethrow;
      }
    }
  }

  /// Whether this device still holds anything the server has not confirmed.
  Future<bool> hasUnsettledOperations() async =>
      isLive && (await _checkoutOutbox?.hasUnsettledOperations() ?? false);

  /// Whether a stock receipt with settlement or a money document is unresolved.
  Future<bool> hasUnsettledMoney() async =>
      isLive &&
      ((await _checkoutOutbox?.unsettledOperations())?.any(
            (row) => OfflineBookOperation.lockable(row.operationType),
          ) ??
          false);

  /// [false] means the receipt is safely stored locally and still needs sending.
  Future<bool> submitStockReceipt(OfflineBookOperation command) {
    if (!command.isReceipt) throw ArgumentError('Cần giao dịch nhập kho.');
    return _submitStored(
      command,
      type: command.type,
      ready: null,
      journal: (outbox, payload) => outbox.journalBeforeSend(
        id: command.id,
        operationType: command.type,
        payloadJson: payload,
        onlyWhenSettled: command.type == OfflineBookOperation.paidReceipt,
      ),
      unverified: ReceiptUnverified.new,
    );
  }

  Future<bool> submitPaidReceipt(OfflineBookOperation command) {
    if (command.type != OfflineBookOperation.paidReceipt) {
      throw ArgumentError('Cần phiếu mua có hình thức thanh toán.');
    }
    return submitStockReceipt(command);
  }

  /// Saves a money document of the shared ledger dialog the same way. It waits
  /// only for unresolved records about the same money; a transfer between funds
  /// still waits for every unresolved record.
  Future<void> submitMoneyEntry(OfflineBookOperation command) {
    final slip = command.entry;
    final transfer = slip?.kind == 'fundTransfer';
    return _submitStored(
      command,
      type: OfflineBookOperation.money,
      ready: transfer ? verifyUnitCorrectionReady : null,
      journal: (outbox, payload) => transfer
          ? outbox.journalBeforeSend(
              id: command.id,
              operationType: command.type,
              payloadJson: payload,
              onlyWhenSettled: true,
            )
          : outbox.journalWhenClear(
              id: command.id,
              operationType: command.type,
              payloadJson: payload,
              refusal: (rows) => OfflineBookOperation.moneyBlock(slip!, rows),
            ),
      unverified: MoneyUnverified.new,
    );
  }

  /// A return to a supplier: stored before it is sent, and like before it waits
  /// for every unresolved record on this device.
  Future<void> submitSupplierReturn(OfflineBookOperation command) =>
      _submitStored(
        command,
        type: OfflineBookOperation.supplierReturn,
        ready: verifyUnitCorrectionReady,
        journal: (outbox, payload) => outbox.journalBeforeSend(
          id: command.id,
          operationType: command.type,
          payloadJson: payload,
          onlyWhenSettled: true,
        ),
        unverified: ReturnUnverified.new,
      );

  /// A partial return of a sold order. It waits only for unresolved records of
  /// the same order, so offline sales still waiting do not stop it.
  Future<void> submitPartialReturn(OfflineBookOperation command) =>
      _submitStored(
        command,
        type: OfflineBookOperation.partialReturn,
        ready: null,
        journal: (outbox, payload) => outbox.journalWhenClear(
          id: command.id,
          operationType: command.type,
          payloadJson: payload,
          refusal: (rows) =>
              OfflineBookOperation.orderBlock(command.target, rows),
        ),
        unverified: ReturnUnverified.new,
      );

  /// Refuses while this device holds an unresolved return or payment of
  /// [orderId]: the money may already have been handed back.
  Future<void> requireNoPendingReturn(String orderId) async {
    if (!isLive) return;
    final rows = await _checkoutOutbox?.unsettledOperations();
    final reason = rows == null
        ? null
        : OfflineBookOperation.orderBlock(orderId, rows);
    if (reason != null) throw StateError(reason);
  }

  /// Refuses a direct salary edit while this device holds an unresolved salary
  /// payment of [payrollId]: it may already be counted in the paid total.
  Future<void> requireNoPendingSalary(String payrollId) async {
    if (!isLive) return;
    final rows = await _checkoutOutbox?.unsettledOperations();
    final reason = rows == null
        ? null
        : OfflineBookOperation.salaryBlock(payrollId, rows);
    if (reason != null) throw StateError(reason);
  }

  /// Store, send once, then forget the record only when the outcome is certain.
  Future<bool> _submitStored(
    OfflineBookOperation command, {
    required String type,
    required Future<void> Function()? ready,
    required Future<void> Function(OutboxRepository outbox, String payload)
    journal,
    required OperationUnverified Function(String id) unverified,
  }) async {
    final current = actor;
    final noun = command.noun;
    if (command.type != type ||
        current == null ||
        current.id != command.actorId) {
      throw StateError('Không có phiên hợp lệ để lưu $noun.');
    }
    if (command.isReceipt && type != OfflineBookOperation.paidReceipt) {
      current.requireAccess();
    } else {
      current.requireAdmin();
    }
    if (!isLive) {
      await change(command.apply);
      return true;
    }
    final outbox = _checkoutOutbox;
    await ready?.call();
    // Refuse bad input before anything is stored or sent.
    command.apply(data.copy(), current);
    final payload = command.encode();
    final generation = _session;
    if (outbox == null) {
      throw StateError(
        'Thiết bị chưa sẵn sàng lưu $noun trước khi gửi. Chưa gửi.',
      );
    }
    if (!_sending.add(command.id)) {
      throw StateError(
        '${command.isMoney ? 'Chứng từ' : 'Phiếu'} này đang được gửi.',
      );
    }
    try {
      await journal(outbox, payload);
      try {
        if (generation != _session) {
          throw StateError('Phiên đăng nhập đã thay đổi. Chưa gửi $noun.');
        }
        await _change(command.apply, receipt: command.isReceipt);
      } catch (error) {
        final code = StoreReadFailure.codeOf(error);
        if (command.isReceipt &&
            generation == _session &&
            (code == 'unavailable' || code == 'deadline-exceeded')) {
          // FirestoreRepository reports an ambiguous write as UnconfirmedCommit.
          // Only a known unsent receipt can become a fresh pending record.
          try {
            if (await outbox.deferUnsentReceipt(command.id, payload)) {
              return false;
            }
          } catch (_) {
            // Keep the original journal if its state could not be changed.
          }
          throw unverified(command.id);
        }
        // Như chốt đơn: chỉ hai trường hợp này máy chủ có thể đã ghi.
        final maybeSaved =
            error is UnconfirmedCommit || error is SessionChangedAfterCommit;
        var kept = maybeSaved;
        if (!kept) {
          try {
            kept = !await outbox.discardBeforeSend(command.id, payload);
          } catch (_) {
            kept = true;
          }
        }
        if (kept && error is UnconfirmedCommit) {
          throw unverified(command.id);
        }
        rethrow;
      }
      try {
        await outbox.discardBeforeSend(command.id, payload);
      } catch (_) {
        try {
          await outbox.markSynced(command.id);
        } catch (_) {}
      }
      return true;
    } finally {
      _sending.remove(command.id);
      noteOutboxChanged();
    }
  }

  OfflineCheckoutCommand prepareOfflineCheckout({
    required String customerId,
    required int paid,
    String? paymentMethod,
    required int ship,
    int discount = 0,
    bool hold = false,
    String negativeReason = '',
  }) {
    if (!isLive) {
      throw StateError('Lệnh offline chỉ dành cho tài khoản Firebase.');
    }

    if (busy) {
      throw StateError('Đang xử lý giao dịch khác. Vui lòng chờ.');
    }

    final current = actor;

    if (current == null) {
      throw StateError('Bạn chưa đăng nhập.');
    }

    current.requireAccess();

    if (cart.isEmpty) {
      throw StateError('Giỏ hàng đang trống.');
    }

    if (paid < 0 || ship < 0) {
      throw ArgumentError('Tiền thanh toán và phí giao hàng không được âm.');
    }
    if (discount < 0 ||
        discount > subtotal ||
        paid > subtotal - discount + ship) {
      throw ArgumentError('Giảm giá hoặc số tiền đã thu không hợp lệ.');
    }
    if (customerId.isEmpty && (hold || paid < subtotal - discount + ship)) {
      throw ArgumentError('Chọn khách hàng khi giữ đơn hoặc còn phải thu.');
    }
    if (customerId.isNotEmpty) {
      final matches = data.customers.where((row) => row['id'] == customerId);
      if (matches.isEmpty || matches.first['active'] == false) {
        throw StateError('Khách không còn khả dụng. Chọn lại khách.');
      }
    }

    if (data.shortages(cart).isNotEmpty) {
      if (hold) {
        throw StateError('Không thể giữ hàng vượt tồn khả dụng.');
      }
      if (negativeReason.trim().length < 5) {
        throw StateError('Bán vượt tồn cần lý do ít nhất 5 ký tự.');
      }
    }

    final lines = <OfflineCheckoutLine>[];

    for (final line in cart) {
      if (line.area <= 0) {
        throw StateError('Số lượng sản phẩm phải lớn hơn 0.');
      }

      final product = data.product(line.productId);

      lines.add(
        OfflineCheckoutLine(
          productId: line.productId,
          area: line.area,
          note: line.note,
          saleUnit: line.saleUnit,
          saleQuantity: line.saleQuantity,
          quotedPrice: product.price,
          quotedRatio: product.ratio,
        ),
      );
    }

    return OfflineCheckoutCommand(
      adminEpoch: data.adminEpoch,
      requestId: requestId,
      actorId: current.id,
      customerId: customerId,
      lines: lines,
      paid: paid,
      paymentMethod: paymentMethod,
      ship: ship,
      discount: discount,
      hold: hold,
      negativeReason: negativeReason,
      createdAt: DateTime.now().toUtc(),
    );
  }

  // ============================================================
  // OFFLINE CHECKOUT - SAVE TO OUTBOX
  // ============================================================

  /// Lưu lệnh bán hàng vào Drift Outbox.
  ///
  /// Chưa gửi Firebase.
  /// Chưa xác nhận đơn hàng đã được chốt.
  /// Không tự động retry khi kết quả chưa rõ ràng.
  ///
  /// Hàm này chưa được nối với nút Chốt đơn.
  Future<String> queueOfflineCheckout({
    required OutboxRepository outbox,
    required String customerId,
    required int paid,
    String? paymentMethod,
    required int ship,
    int discount = 0,
    bool hold = false,
    String negativeReason = '',
    OfflineCheckoutCommand? expectedCommand,
  }) async {
    if (busy || _checkoutGuardRunning || _cartWriteLocked) {
      throw StateError('Đang xử lý hoặc đã lưu giao dịch này vào Outbox.');
    }

    final currentCommand = prepareOfflineCheckout(
      customerId: customerId,
      paid: paid,
      paymentMethod: paymentMethod,
      ship: ship,
      discount: discount,
      hold: hold,
      negativeReason: negativeReason,
    );

    if (expectedCommand != null) {
      String identity(OfflineCheckoutCommand value) =>
          jsonEncode(value.toJson()..remove('createdAt'));
      if (identity(currentCommand) != identity(expectedCommand)) {
        throw StateError('Giỏ hoặc dữ liệu đã thay đổi; không tự gửi lại giao dịch.');
      }
    }
    final command = expectedCommand ?? currentCommand;

    final generation = _session;
    final currentActorId = actor!.id;
    _cartWriteLocked = true;
    final writing = _takeBusy();
    update();

    try {
      // Chỉ lưu vào Drift. Không tự động gửi Firebase.
      await outbox.enqueueCheckout(command);

      if (generation != _session) {
        throw StateError(
          'Phiên đăng nhập đã thay đổi sau khi lưu Outbox. '
          'Cần kiểm tra giao dịch đã lưu trước khi tiếp tục.',
        );
      }

      // Đã lưu thành Outbox: nháp không còn là đơn đang nhập dở.
      // Lỗi xóa nháp không được coi là lỗi ghi Outbox để tránh gửi trùng.
      try {
        await _drafts?.deleteIfRequest(currentActorId, command.requestId);
      } catch (_) {}
      return command.requestId;
    } catch (_) {
      // Lỗi khi ghi Drift có thể xảy ra sau khi bản ghi đã được tạo.
      // Chỉ mở khóa nếu chắc chắn requestId chưa nằm trong Outbox.
      // Nếu DB không thể kiểm tra, giữ khóa theo nguyên tắc fail-closed.
      if (generation == _session) {
        try {
          final existing = await outbox.getById(command.requestId);
          if (existing == null) _cartWriteLocked = false;
        } catch (_) {
          // Trạng thái không rõ: không tự ý mở khóa.
        }
      }
      rethrow;
    } finally {
      _releaseBusy(writing);
      update();
    }
  }

  // ============================================================
  // START A FRESH CART AFTER THE PREVIOUS ORDER WAS SAVED
  // ============================================================

  /// Tạo giỏ hàng mới CHỈ khi đơn trước đã tồn tại trong SQLite Outbox.
  /// Không đồng bộ, không xóa/sửa bản ghi Outbox và không đánh dấu đã bán.
  ///
  /// Đọc và kiểm tra bản ghi trước khi bỏ giỏ cũ. Nếu việc đọc thất bại,
  /// giỏ hiện tại vẫn khóa để tránh mất thông tin giao dịch.
  Future<void> startNewCartAfterOfflineSave({
    required OutboxRepository outbox,
  }) async {
    if (!isLive || actor == null) {
      throw StateError('Cần đăng nhập tài khoản cửa hàng để tạo đơn mới.');
    }
    if (busy || _checkoutGuardRunning) {
      throw StateError('Đang xử lý giao dịch. Chưa thể tạo đơn mới.');
    }
    if (!_cartWriteLocked || cart.isEmpty) {
      throw StateError('Giỏ hiện tại chưa có đơn offline được lưu.');
    }

    final oldRequestId = requestId;
    final oldActorId = actor!.id;
    final generation = _session;
    final guard = _checkoutGuard = Object();
    final writing = _takeBusy();
    update();
    try {
      final saved = await outbox.getById(oldRequestId);
      if (saved == null || saved.operationType != 'checkout.v1') {
        throw StateError(
          'Không tìm thấy đơn đã lưu trong SQLite. Giỏ vẫn được khóa.',
        );
      }
      final OfflineCheckoutCommand command;
      try {
        command = OfflineCheckoutCommand.decode(saved.payloadJson);
      } catch (_) {
        throw StateError('Đơn đã lưu không đọc được. Giỏ vẫn được khóa.');
      }
      if (command.requestId != oldRequestId ||
          command.actorId != oldActorId ||
          command.lines.length != cart.length ||
          generation != _session ||
          actor?.id != oldActorId ||
          requestId != oldRequestId) {
        throw StateError('Đơn đã lưu không khớp phiên hoặc giỏ hàng hiện tại.');
      }
      for (var i = 0; i < cart.length; i++) {
        final savedLine = command.lines[i];
        final currentLine = cart[i];
        if (savedLine.productId != currentLine.productId ||
            savedLine.area != currentLine.area ||
            savedLine.note != currentLine.note ||
            savedLine.saleUnit != currentLine.saleUnit ||
            savedLine.saleQuantity != currentLine.saleQuantity) {
          throw StateError(
            'Sản phẩm trong giỏ khác đơn đã lưu. Giỏ vẫn được khóa.',
          );
        }
      }

      // Khi đã xác nhận bản ghi gốc, chỉ xóa giỏ trong bộ nhớ.
      // Đơn cũ vẫn tồn tại trong Outbox với requestId cũ để đồng bộ sau.
      _clearCartInternally();
      _requestId = const Uuid().v4();
      _cartWriteLocked = false;
      _resetDraftForm();
      try {
        await _drafts?.deleteIfRequest(oldActorId, oldRequestId);
      } catch (_) {}
    } finally {
      _releaseCheckoutGuard(guard);
      _releaseBusy(writing);
      update();
    }
  }

  // ============================================================
  // ONLINE CHECKOUT - KEEP EXISTING BEHAVIOR
  // ============================================================

  Future<Json> checkout({
    required String customerId,
    required int paid,
    String? paymentMethod,
    required int ship,
    int discount = 0,
    bool hold = false,
    String negativeReason = '',
  }) async {
    if (busy || _checkoutGuardRunning || _cartWriteLocked) {
      throw StateError('Giao dịch đang xử lý hoặc đã được lưu vào Outbox.');
    }

    final guard = _checkoutGuard = Object();
    try {
      final id = requestId;
      final generation = _session;

      // Không cho lệnh đã được ghi vào Outbox đi qua checkout online.
      // Với Live phải có Outbox để xác minh; Demo không cần.
      if (isLive) {
        final outbox = _checkoutOutbox;
        if (outbox == null) {
          throw StateError(
            'Chưa kết nối Outbox. Không thể xác minh giao dịch trước khi chốt.',
          );
        }

        final existing = await outbox.getById(id);
        if (existing != null) {
          throw StateError(
            'Giao dịch $id đã nằm trong Outbox '
            '(trạng thái: ${existing.status}). '
            'Hãy kiểm tra lịch sử và trạng thái đồng bộ trước khi tiếp tục.',
          );
        }
      }

      final current = actor;
      if (current == null || generation != _session) {
        throw StateError('Bạn chưa đăng nhập.');
      }
      final lines = List<CartLine>.from(cart);
      final sent = OfflineCheckoutCommand(
        adminEpoch: data.adminEpoch,
        requestId: id,
        actorId: current.id,
        customerId: customerId,
        lines: [
          for (final line in lines)
            OfflineCheckoutLine(
              productId: line.productId,
              area: line.area,
              note: line.note,
              saleUnit: line.saleUnit,
              saleQuantity: line.saleQuantity,
              quotedPrice: data.product(line.productId).price,
              quotedRatio: data.product(line.productId).ratio,
            ),
        ],
        paid: paid,
        paymentMethod: paymentMethod,
        ship: ship,
        discount: discount,
        hold: hold,
        negativeReason: negativeReason,
        createdAt: DateTime.now().toUtc(),
      );

      // Ghi bền nội dung TRƯỚC khi gửi: ứng dụng tắt hoặc mất phản hồi ở bất
      // kỳ bước nào cũng còn bản để đối chiếu, và mã này không được dùng lại.
      final journal = isLive ? _checkoutOutbox : null;
      if (journal != null) _sending.add(id);

      final Json result;
      try {
        await journal?.journalOnlineCheckout(sent);
        if (generation != _session) {
          throw StateError('Phiên đăng nhập đã thay đổi. Chưa gửi đơn.');
        }
        result = await change((d, a) {
          final earlier =
              d.orders.where((order) => order['requestId'] == id).firstOrNull;
          if (earlier != null && matchesSentCheckout(sent, earlier) != true) {
            throw CheckoutAlreadySaved(
              '${earlier['id']}',
              'Lần bấm trước đã lưu đơn ${earlier['id']} '
              '(tổng ${_groupDigits(earlier['total'])} đ) nhưng giỏ hiện tại khác đơn đó, '
              'nên chưa chốt giỏ này. Kiểm tra ${earlier['id']} trong Hóa đơn; '
              'nếu vẫn cần bán giỏ này, bấm Chốt đơn lại để tạo đơn mới.',
            );
          }
          if (earlier == null) {
            for (final line in sent.lines) {
              final product = d.product(line.productId);
              if (product.price != line.quotedPrice ||
                  product.ratio != line.quotedRatio) {
                throw StateError(
                  'Giá hoặc quy đổi vừa thay đổi. '
                  'Kiểm tra lại giỏ hàng trước khi xác nhận.',
                );
              }
            }
          }
          return d.checkout(
            requestId: id,
            lines: lines,
            customerId: customerId,
            paid: paid,
            paymentMethod: paymentMethod,
            ship: ship,
            discount: discount,
            hold: hold,
            actor: a,
            negativeReason: negativeReason,
          );
        });
      } catch (error) {
        // Chỉ hai trường hợp này máy chủ có thể đã ghi. Mọi lỗi khác, kho dữ
        // liệu bảo đảm chưa ghi, nên bỏ bản ghi trước khi gửi.
        final maybeSaved =
            error is UnconfirmedCommit || error is SessionChangedAfterCommit;
        var kept = false;
        if (journal != null) {
          kept = maybeSaved || !await _discardCheckoutJournal(journal, sent);
          outboxStamp++;
        }
        // After a logout the cart has another ID and is not touched.
        final sameCart = actor?.id == current.id && requestId == id;
        if (kept && sameCart) {
          _cartWriteLocked = true;
        }
        if (!kept && error is CheckoutAlreadySaved && sameCart) {
          // The old request ID is spent on the saved order. Keep the cart under
          // a new ID; the user decides whether to submit it again.
          _requestId = const Uuid().v4();
          _releaseCheckoutGuard(guard);
          _cartChanged();
        }
        update();
        if (kept && error is UnconfirmedCommit) {
          throw CheckoutUnverified(id);
        }
        rethrow;
      } finally {
        _sending.remove(id);
      }

      if (actor?.id == current.id && requestId == id) {
        _clearCartInternally();
        _requestId = const Uuid().v4();
        _resetDraftForm();
      }
      try {
        await _drafts?.deleteIfRequest(current.id, id);
        await journal?.discardOnlineCheckout(sent);
      } catch (_) {
        // Không xóa được nháp: giữ bản đã xác nhận để nháp không bị bán lại.
        try {
          await journal?.markSynced(id);
        } catch (_) {}
      }
      if (journal != null) outboxStamp++;
      update();
      return result;
    } finally {
      _releaseCheckoutGuard(guard);
    }
  }

  Future<bool> _discardCheckoutJournal(
    OutboxRepository journal,
    OfflineCheckoutCommand sent,
  ) async {
    try {
      return await journal.discardOnlineCheckout(sent);
    } catch (_) {
      return false;
    }
  }

  // ============================================================
  // CLEANUP
  // ============================================================

  @override
  void onClose() {
    ++_session;
    _serverRefresh = null;
    _refreshAgain = false;
    _catalogSupplierTimer?.cancel();
    _subscription?.cancel();
    super.onClose();
  }
}

/// Danh sách giỏ hàng có chặn ghi ở tầng controller.
/// Các thao tác thông qua c.cart (kể cả removeWhere/clear/[]=) đi qua guard.
class _ProtectedCart extends ListBase<CartLine> {
  _ProtectedCart(this._check, this._changed);

  final void Function() _check;
  final void Function() _changed;
  final List<CartLine> _items = <CartLine>[];

  @override
  int get length => _items.length;

  @override
  set length(int value) {
    _check();
    _items.length = value;
    _changed();
  }

  @override
  CartLine operator [](int index) => _items[index];

  @override
  void operator []=(int index, CartLine value) {
    _check();
    _items[index] = value;
    _changed();
  }

  @override
  void add(CartLine value) {
    _check();
    _items.add(value);
    _changed();
  }

  @override
  void addAll(Iterable<CartLine> values) {
    _check();
    _items.addAll(values);
    _changed();
  }

  @override
  void clear() {
    _check();
    _items.clear();
    _changed();
  }

  @override
  CartLine removeAt(int index) {
    _check();
    final result = _items.removeAt(index);
    _changed();
    return result;
  }

  @override
  void removeWhere(bool Function(CartLine) test) {
    _check();
    _items.removeWhere(test);
    _changed();
  }

  @override
  bool remove(Object? value) {
    _check();
    final didRemove = _items.remove(value);
    if (didRemove) _changed();
    return didRemove;
  }

  @override
  void retainWhere(bool Function(CartLine) test) {
    _check();
    _items.retainWhere(test);
    _changed();
  }

  @override
  void insert(int index, CartLine element) {
    _check();
    _items.insert(index, element);
    _changed();
  }

  @override
  void insertAll(int index, Iterable<CartLine> iterable) {
    _check();
    _items.insertAll(index, iterable);
    _changed();
  }

  @override
  void sort([int Function(CartLine, CartLine)? compare]) {
    _check();
    _items.sort(compare);
    _changed();
  }
}
