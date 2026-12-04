import '../local/app_database.dart';
import 'outbox_repository.dart';
import 'sync_failure.dart';

enum SyncAttemptResult { idle, busy, synced, failed }

typedef SyncDispatcher = Future<void> Function(PendingOperation operation);

class SyncEngine {
  final OutboxRepository outbox;
  final SyncDispatcher dispatcher;

  bool _running = false;

  SyncEngine({required this.outbox, required this.dispatcher});

  Future<SyncAttemptResult> processNext({String? expectedId}) =>
      _send(() => outbox.claimNext(expectedId: expectedId));

  /// Sends exactly the record a person reviewed, and nothing else.
  Future<SyncAttemptResult> sendReviewed(PendingOperation expected) =>
      _send(() => outbox.claimReviewed(expected), reviewed: expected);

  /// A refused resend says nothing about an earlier send whose result is still
  /// unknown, so it must never turn such a record into one that can be dropped.
  static SyncFailureKind _kindAfter(
    PendingOperation? reviewed,
    SyncFailureKind kind,
  ) {
    final earlier = reviewed?.lastError;
    if (reviewed == null ||
        reviewed.attempts == 0 ||
        earlier?.startsWith('permanent:') == true ||
        (kind == SyncFailureKind.temporary &&
            earlier?.startsWith('temporary:') == true)) {
      return kind;
    }
    return SyncFailureKind.uncertain;
  }

  Future<SyncAttemptResult> _send(
    Future<PendingOperation?> Function() claim, {
    PendingOperation? reviewed,
  }) async {
    if (_running) {
      return SyncAttemptResult.busy;
    }

    _running = true;

    try {
      final operation = await claim();

      if (operation == null) {
        return SyncAttemptResult.idle;
      }

      try {
        await dispatcher(operation);

        // Chỉ đánh dấu khi bộ xử lý xác nhận thành công.
        final completed = await outbox.completeClaimed(
          id: operation.id,
          attempts: operation.attempts,
        );
        // An external state change won the race. Never report success.
        return completed ? SyncAttemptResult.synced : SyncAttemptResult.failed;
      } catch (error) {
        final kind = _kindAfter(
          reviewed,
          SyncFailureClassifier.classify(error),
        );

        await outbox.failClaimed(
          id: operation.id,
          attempts: operation.attempts,
          error: '${kind.name}: $error',
        );
        return SyncAttemptResult.failed;
      }
    } finally {
      // Luôn mở khóa sau khi xử lý hoặc xảy ra lỗi.
      _running = false;
    }
  }
}
