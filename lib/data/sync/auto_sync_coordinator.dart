import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

import '../../controllers/shop_controller.dart';
import 'firebase_request_verifier.dart';
import 'auto_recovery_service.dart';
import 'offline_checkout_command.dart';
import 'offline_checkout_preflight.dart';
import 'offline_book_operation.dart';
import 'outbox_reconciler.dart';
import 'outbox_repository.dart';
import 'server_check_schedule.dart';
import 'sync_engine.dart';
import 'sync_runtime.dart';

/// A conservative foreground-only synchronizer for checkout.v1.
///
/// - May retry a confirmed-absent temporary failure, with bounded backoff while the app is open.
/// - Never retries uncertain/permanent results or without server verification.
/// - Never automatically approves an order flagged for negative stock.
/// - Requires the same logged-in user AND loaded shop session as the creator.
/// - Requires an authoritative server read saying requestId is absent.
/// - Never converts failed -> pending.
/// - Stops on any unverified response or failed dispatch.
///
/// Enable only after emulator / integration testing with
/// --dart-define=AUTO_SYNC_OUTBOX=true.
class AutoSyncCoordinator {
  final FirebaseAuth auth;
  final ShopController shop;
  final OutboxRepository outbox;
  final FirebaseRequestVerifier verifier;
  final OutboxReconciler reconciler;
  final SyncEngine engine;
  final SyncRuntime runtime;

  Timer? _timer;
  /// Repeated checks of unresolved records: spaced out, then stopped.
  final _checks = ServerCheckSchedule();
  /// Unsent records are only spaced out: they must go once the server answers.
  final _sendChecks = ServerCheckSchedule(
    maxDelay: const Duration(minutes: 1),
    maxAnswers: null,
    maxTries: null,
  );
  bool _wasConnected = true;
  final bool Function()? canSync;
  final Map<String, DateTime> _retryAfter = {};
  bool get _sessionReady => canSync?.call() ?? true;

  static Duration retryDelay(int attempts) {
    final step = attempts.clamp(1, 5).toInt();
    return Duration(seconds: 5 * (1 << step));
  }
  StreamSubscription<User?>? _authSubscription;
  bool _running = false;
  bool _stopped = false;
  Completer<void>? _idle;
  bool _initialized = false;
  late final AutoRecoveryService _recovery = AutoRecoveryService(
    outbox: outbox,
    reconciler: reconciler,
    schedule: _checks,
    isSending: shop.isSendingCheckout,
  );

  AutoSyncCoordinator({
    required this.auth,
    required this.shop,
    required this.outbox,
    required this.verifier,
    required this.reconciler,
    required this.engine,
    required this.runtime,
    this.canSync,
  });

  static bool canRetryTemporary({
    required OfflineCheckoutCommand command,
    required String operationId,
    required String status,
    required String? lastError,
    required int attempts,
    required String actorId,
  }) {
    return status == 'failed' &&
        attempts >= 1 &&
        (lastError?.startsWith('temporary:') ?? false) &&
        command.requestId == operationId &&
        command.actorId == actorId &&
        OfflineCheckoutPreflight.isValid(command) &&
        command.negativeReason.trim().isEmpty;
  }

  static bool canAttempt({
    required OfflineCheckoutCommand command,
    required String operationId,
    required String status,
    required int attempts,
    required String actorId,
    String? lastError,
  }) {
    return status == 'pending' &&
        (attempts == 0 ||
            lastError == 'manual-retry-verified' ||
            (attempts >= 1 && lastError == 'auto-retry-verified')) &&
        command.requestId == operationId &&
        command.actorId == actorId &&
        OfflineCheckoutPreflight.isValid(command) &&
        command.negativeReason.trim().isEmpty;
  }

  void start() {
    _stopped = false;
    if (_timer != null) return;
    _authSubscription = auth.authStateChanges().listen((_) {
      unawaited(checkNow());
    });
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(checkNow());
    });
    unawaited(checkNow());
  }

  /// [manual]: a person asked, so earlier spacing and limits no longer apply.
  Future<void> checkNow({bool manual = false}) async {
    if (manual) {
      _checks.reset();
      _sendChecks.reset();
      _retryAfter.clear();
    }
    final connected =
        shop.syncError == null && !shop.syncing && !shop.showingOfflineSnapshot;
    if (connected && !_wasConnected) {
      _checks.connectionRestored();
      _sendChecks.connectionRestored();
    }
    _wasConnected = connected;
    if (_running || _stopped || !_sessionReady) return;
    final user = auth.currentUser;
    if (user == null || !shop.isLive || shop.actor?.id != user.uid) return;

    _running = true;
    _idle = Completer<void>();
    try {
      // Initialize once per app process. Interrupted 'syncing' becomes
      // quarantined 'failed', never pending.
      if (!_initialized) {
        await runtime.initialize(
          actorId: user.uid,
          staleAfter: const Duration(minutes: 3),
        );
        _initialized = true;
      } else {
        await outbox.quarantineInterrupted(
          staleAfter: const Duration(minutes: 3),
        );
      }

      // Read-only automatic recovery for interrupted and uncertain checkouts.
      // Does not dispatch, retry or approve any order.
      await _recovery.sweep(actorId: user.uid);

      // Bound a single sweep to avoid monopolizing the app.
      for (var count = 0; count < 20; count++) {
        final current = auth.currentUser;
        if (_stopped || !_sessionReady ||
            current == null ||
            current.uid != user.uid ||
            shop.actor?.id != user.uid) {
          return;
        }

        final pending = (await outbox.getPending()).where((row) {
          if (offlineOperationOwner(row) != user.uid) return false;
          if (OfflineBookOperation.supports(row.operationType)) {
            return row.attempts == 0 ||
                row.lastError == 'auto-retry-verified' ||
                row.lastError == 'manual-retry-verified';
          }
          return canAttempt(
            command: OfflineCheckoutCommand.decode(row.payloadJson),
            operationId: row.id,
            status: row.status,
            attempts: row.attempts,
            actorId: user.uid,
            lastError: row.lastError,
          );
        }).firstOrNull;
        if (pending == null) {
          // Chỉ xử lý bản ghi failed do LỖI MẠNG tạm thời.
          // Đọc server trước khi thay đổi trạng thái. Mỗi nhịp tối đa
          // một lần khôi phục; uncertain/permanent không bao giờ retry.
          await _requeueAbsentTemporary(user.uid);
          return;
        }
        final next = pending;
        if (!_sendChecks.isDue(next.id)) return;

        // Don't auto-send if the server cannot AUTHORITATIVELY confirm
        // that this request doesn't exist. Firebase cache is not enough.
        final verification = await reconciler.verifyOperation(next);
        if (verification.status == RequestVerificationStatus.confirmed ||
            verification.status == RequestVerificationStatus.conflict) {
          // Xung đột chỉ cách ly đúng đơn đó, các đơn khác vẫn đi tiếp.
          await reconciler.reconcile(next.id);
          continue;
        }
        if (verification.status != RequestVerificationStatus.notFound) {
          _sendChecks.unreachable(next.id);
          return;
        }
        _sendChecks.forget(next.id);

        // The dispatcher checks identity, price, permissions and server
        // requestId again within its own protected transaction path.
        if (_stopped || !_sessionReady || auth.currentUser?.uid != user.uid || shop.actor?.id != user.uid) {
          return;
        }
        final result = await engine.processNext(expectedId: next.id);
        if (result != SyncAttemptResult.synced) {
          _retryAfter[next.id] = DateTime.now().add(retryDelay(next.attempts + 1));
          return;
        }
        _retryAfter.remove(next.id);
      }
    } catch (_) {
      // Never retry within this tick after a local/server error.
      // Pending orders stay pending; next poll must verify on server first.
    } finally {
      _running = false;
      _idle?.complete();
    }
  }

  /// Chỉ xử lý bản ghi failed do LỖI MẠNG tạm thời mà lượt quét vừa rồi đã
  /// đọc máy chủ và không thấy. Nhịp kiểm tra và giới hạn do [_checks] quyết
  /// định; uncertain/permanent không bao giờ tự gửi lại.
  Future<void> _requeueAbsentTemporary(String actorId) async {
    for (final row in _recovery.lastAbsent) {
      final error = row.lastError;
      if (row.status != 'failed' ||
          error == null ||
          !error.startsWith('temporary:') ||
          offlineOperationOwner(row) != actorId ||
          row.attempts < 1 ||
          (_retryAfter[row.id]?.isAfter(DateTime.now()) ?? false)) {
        continue;
      }
      if (row.operationType == 'checkout.v1' &&
          !canRetryTemporary(
            command: OfflineCheckoutCommand.decode(row.payloadJson),
            operationId: row.id,
            status: row.status,
            lastError: error,
            attempts: row.attempts,
            actorId: actorId,
          )) {
        continue;
      }
      if (_stopped || !_sessionReady || auth.currentUser?.uid != actorId ||
          shop.actor?.id != actorId ||
          !shop.isLive) {
        return;
      }
      await outbox.requeueVerifiedTemporary(
        id: row.id,
        expectedAttempts: row.attempts,
        expectedError: error,
        maxAttempts: null,
      );
    }
  }

  Future<void> stop() async {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
    await _authSubscription?.cancel();
    _authSubscription = null;
    await _idle?.future;
  }
}
