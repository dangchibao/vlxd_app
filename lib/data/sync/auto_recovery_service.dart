import 'package:drift/drift.dart';

import '../local/app_database.dart';
import 'outbox_reconciler.dart';
import 'outbox_repository.dart';
import 'server_check_schedule.dart';

/// Foreground-only, verification-only recovery for interrupted checkouts.
///
/// An authoritative server confirmation may mark a local item as synced.
/// notFound/uncertain NEVER cause a retry, pending reset, dispatch or deletion.
/// The authenticated actor must be checked by the caller before calling sweep.
class AutoRecoveryService {
  final OutboxRepository outbox;
  final OutboxReconciler reconciler;
  final int batchSize;

  /// Spacing and limit of repeated checks. Without it every sweep checks.
  final ServerCheckSchedule? schedule;

  /// Records still being sent: reading them now would only spend their checks.
  final bool Function(String id)? isSending;

  /// Rows the last sweep asked about and the server did not hold.
  List<PendingOperation> lastAbsent = const [];

  int _cursor = 0;
  bool _running = false;

  AutoRecoveryService({
    required this.outbox,
    required this.reconciler,
    this.batchSize = 20,
    this.schedule,
    this.isSending,
  }) : assert(batchSize > 0);

  /// Only checkout commands created by this account may be verified.
  /// This method is deliberately read-only with respect to Firebase.
  Future<int> sweep({required String actorId}) async {
    if (_running || actorId.trim().isEmpty) return 0;
    _running = true;
    try {
      final absent = <PendingOperation>[];
      lastAbsent = absent;
      final table = outbox.db.pendingOperations;
      final rows =
          await (outbox.db.select(table)
                ..where(
                  (t) =>
                      t.status.equals('failed') |
                      (t.status.equals('pending') &
                          t.attempts.isBiggerThanValue(0)),
                )
                ..orderBy([
                  (t) => OrderingTerm.asc(t.createdAt),
                  (t) => OrderingTerm.asc(t.id),
                ]))
              .get();

      final eligible = rows
          .where(
            (row) =>
                offlineOperationOwner(row) == actorId &&
                // Conflicts need a person; rechecking them only costs reads.
                !OutboxRepository.isConflict(row) &&
                !(isSending?.call(row.id) ?? false) &&
                (schedule?.isDue(row.id) ?? true),
          )
          .toList(growable: false);

      if (eligible.isEmpty) {
        _cursor = 0;
        return 0;
      }

      // Round-robin batches avoid starving newer orders when old ones remain
      // unconfirmed over many polling cycles.
      final start = _cursor % eligible.length;
      final take = batchSize < eligible.length ? batchSize : eligible.length;
      _cursor = (start + take) % eligible.length;
      var confirmed = 0;
      for (var i = 0; i < take; i++) {
        final row = eligible[(start + i) % eligible.length];
        try {
          final result = await reconciler.reconcile(row.id);
          switch (result) {
            case ReconcileResult.confirmed:
              confirmed++;
              schedule?.forget(row.id);
            case ReconcileResult.conflict:
              schedule?.forget(row.id);
            case ReconcileResult.notFound:
              absent.add(row);
              schedule?.answered(row.id);
            case ReconcileResult.uncertain:
            case ReconcileResult.unsupported:
              schedule?.unreachable(row.id);
          }
        } catch (_) {
          // Keep the operation untouched. A later sweep may verify again.
          schedule?.unreachable(row.id);
        }
      }
      return confirmed;
    } finally {
      _running = false;
    }
  }
}
