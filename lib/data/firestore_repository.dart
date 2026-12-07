import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

import '../domain/shop.dart';
import '../domain/admin_epoch.dart';
import 'demo_repository.dart';
import 'data_generation.dart';

/// Rows live in separate collections. A single revision serializes transactions
/// affecting inventory, reservations and money. No last-writer-wins snapshots.
class FirestoreRepository implements TransactionalShopRepository {
  final FirebaseFirestore firestore;
  final String storeId;
  ({ShopData data, int revision, String? generation, int adminEpoch})?
  _checkpoint;

  /// Rows downloaded by this repository, excluding metadata and empty queries.
  /// Diagnostic count, not a Firestore billing estimate.
  int rowDocumentsRead = 0;
  FirestoreRepository(this.firestore, {this.storeId = 'bay-hai'})
    : reconnect = FirestoreReconnector(firestore);

  final FirestoreReconnector reconnect;
  static const _metaTimeout = Duration(seconds: 10);
  int _fullDownloads = 0;

  /// Reopening the connection now would throw away a long download.
  bool get downloadingEverything => _fullDownloads > 0;
  static const collections = [
    'products',
    'orders',
    'customers',
    'deliveries',
    'payroll',
    'audit',
    'notifications',
    'stockMoves',
    'businessEntries',
  ];
  DocumentReference<Json> get meta =>
      firestore.doc('stores/$storeId/meta/state');
  CollectionReference<Json> rows(String name) =>
      firestore.collection('stores/$storeId/$name');
  static Map<String, Json> indexed(ShopData data, String name) {
    final result = <String, Json>{};
    for (final value in (data.toJson()[name] ?? const []) as List) {
      final row = Json.from(value);
      // Legacy local demo rows have no IDs; assign only when importing explicitly.
      row['id'] ??= const Uuid().v4();
      result[row['id'] as String] = row;
    }
    return result;
  }

  static void requireServerSnapshot(SnapshotMetadata metadata) {
    if (metadata.isFromCache || metadata.hasPendingWrites) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
        message: 'Chưa nhận được dữ liệu xác nhận từ Firebase.',
      );
    }
  }

  static Future<T> readServerSnapshot<T>(
    Future<T> read,
    SnapshotMetadata Function(T) metadata, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    try {
      final snapshot = await read.timeout(timeout);
      requireServerSnapshot(metadata(snapshot));
      return snapshot;
    } on TimeoutException {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'deadline-exceeded',
        message: 'Firebase chưa xác nhận dữ liệu trong thời gian chờ.',
      );
    }
  }

  Future<DocumentSnapshot<Json>> _serverMeta({
    Duration timeout = const Duration(seconds: 12),
  }) => readServerSnapshot(
    meta.get(const GetOptions(source: Source.server)),
    (s) => s.metadata,
    timeout: timeout,
  );

  Future<({ShopData data, int revision, String? generation, int adminEpoch})>
  _read({
    Duration timeout = const Duration(seconds: 12),
    // Allowed for downloading every document, which takes long on a slow line.
    Duration? fullTimeout,
  }) async {
    // Queries are outside the transaction; the double-read detects intervening
    // commits. The transaction below compares the same revision before writes.
    for (var retry = 0; retry < 5; retry++) {
      // One small document: waiting longer means the connection is stuck,
      // and the caller can reopen it sooner.
      final before = await _serverMeta(
        timeout: timeout < _metaTimeout ? timeout : _metaTimeout,
      );
      final revision = (before.data()?['revision'] as int?) ?? 0;
      final generation = before.data()?['generation'] as String?;
      final adminEpoch = parseAdminEpoch(before.data()?['adminEpoch']);
      if (generation != null && generation != storeDataGeneration) {
        throw StateError(
          'Dữ liệu cửa hàng đã được làm mới. Hãy cập nhật ứng dụng.',
        );
      }
      final checkpoint = _checkpoint;
      final incremental =
          checkpoint != null &&
          checkpoint.generation == generation &&
          canUseIncrementalAdminEpoch(checkpoint.adminEpoch, adminEpoch) &&
          checkpoint.revision <= revision;
      if (incremental && checkpoint.revision == revision) {
        return (
          data: checkpoint.data.copy(),
          revision: revision,
          generation: generation,
          adminEpoch: adminEpoch,
        );
      }
      if (!incremental) _fullDownloads++;
      final List<QuerySnapshot<Json>> snapshots;
      try {
        snapshots = await Future.wait(
          collections.map((name) {
            final query = incremental
                ? rows(
                    name,
                  ).where('revision', isGreaterThan: checkpoint.revision)
                : rows(name);
            return readServerSnapshot(
              query.get(const GetOptions(source: Source.server)),
              (s) => s.metadata,
              timeout: incremental ? timeout : fullTimeout ?? timeout,
            );
          }),
        );
      } finally {
        if (!incremental) _fullDownloads--;
      }
      rowDocumentsRead += snapshots.fold(
        0,
        (totalRows, snapshot) => totalRows + snapshot.docs.length,
      );
      final after = await _serverMeta(timeout: timeout);
      if (revision != ((after.data()?['revision'] as int?) ?? 0) ||
          generation != after.data()?['generation'] ||
          adminEpoch != parseAdminEpoch(after.data()?['adminEpoch'])) {
        continue;
      }
      // A privileged correction must advance adminEpoch in the same commit.
      // An epoch change invalidates incremental checkpoints, including deletions.
      // Keep this checkpoint only in memory; a new repository starts with a full read.
      final json = incremental
          ? checkpoint.data.copy().toJson()
          : <String, dynamic>{'schema': 1};
      for (var i = 0; i < snapshots.length; i++) {
        final changed = snapshots[i].docs.map((doc) {
          final value = Json.from(doc.data()['value'] as Map);
          if (value['id'] != doc.id) {
            throw StateError('Sai mã chứng từ ${doc.reference.path}.');
          }
          return value;
        }).toList();
        json[collections[i]] = incremental
            ? <String, Json>{
                for (final row in (json[collections[i]] ?? const []) as List)
                  (row as Json)['id'] as String: row,
                for (final row in changed) row['id'] as String: row,
              }.values.toList()
            : changed;
      }
      json['adminEpoch'] = adminEpoch;
      final data = ShopData.fromJson(json);
      for (final list in [
        data.orders,
        data.audit,
        data.stockMoves,
        data.notifications,
      ]) {
        list.sort((a, b) => '${b['at'] ?? ''}'.compareTo('${a['at'] ?? ''}'));
      }
      final latest = _checkpoint;
      if (latest != null &&
          latest.generation == generation &&
          latest.revision > revision) {
        continue;
      }
      _checkpoint = (
        data: data.copy(),
        revision: revision,
        generation: generation,
        adminEpoch: adminEpoch,
      );
      return (
        data: data,
        revision: revision,
        generation: generation,
        adminEpoch: adminEpoch,
      );
    }
    throw StateError('Dữ liệu đang thay đổi liên tục. Vui lòng tải lại.');
  }

  @override
  Future<ShopData> load() async => (await loadConfirmed()).data;

  Future<({ShopData data, int revision})> loadConfirmed({
    Duration timeout = const Duration(seconds: 12),
    Duration? fullTimeout,
  }) async {
    final result = await _read(timeout: timeout, fullTimeout: fullTimeout);
    return (data: result.data, revision: result.revision);
  }

  // Cache events mark the view stale. Server events, including a same-revision
  // reconnect, can retry a previous unsuccessful fetch.
  Stream<bool> watchServer() => meta
      .snapshots(includeMetadataChanges: true)
      .map((s) => !s.metadata.isFromCache && !s.metadata.hasPendingWrites);

  @override
  Stream<ShopData> watch() =>
      watchServer().where((confirmed) => confirmed).asyncMap((_) => load());

  @override
  Future<void> save(ShopData data) =>
      throw UnsupportedError('Dữ liệu thật chỉ được ghi qua giao dịch.');

  @override
  Future<({ShopData data, T result})> transact<T>(
    T Function(ShopData data, Actor actor) operation,
    Actor actor, {
    int? expectedAdminEpoch,
  }) async {
    actor.requireAccess();
    for (var retry = 0; retry < 5; retry++) {
      final snapshot = await _read();
      final expected = expectedAdminEpoch ??= snapshot.adminEpoch;
      requireAdminEpoch(expected, snapshot.adminEpoch);
      final next = snapshot.data.copy();
      final result = operation(next, actor);
      // Assign stable IDs before diffing and persisting new ledger entries.
      for (final list in [next.stockMoves, next.notifications]) {
        for (final row in list) {
          row['id'] ??= const Uuid().v4();
        }
      }
      final changes = <({String name, String id, Json value})>[];
      for (final name in collections) {
        final before = indexed(snapshot.data, name),
            after = indexed(next, name);
        if (before.keys.any((id) => !after.containsKey(id))) {
          throw StateError(
            'Không xóa chứng từ thật. Hãy ngừng sử dụng hoặc lập điều chỉnh.',
          );
        }
        for (final entry in after.entries) {
          if (jsonEncode(before[entry.key]) != jsonEncode(entry.value)) {
            if (utf8.encode(jsonEncode(entry.value)).length > 700000) {
              throw StateError(
                'Chứng từ/ảnh quá lớn. Hãy giảm ảnh hoặc cấu hình lưu ảnh Cloudinary.',
              );
            }
            changes.add((name: name, id: entry.key, value: entry.value));
          }
        }
      }
      if (changes.isEmpty) return (data: next, result: result);
      if (changes.length > 200) {
        throw StateError('Thao tác quá lớn; chia thành nhiều phiếu nhỏ.');
      }
      final mutationId = const Uuid().v4();
      // One immutable audit envelope per commit, required by Security Rules.
      final auditId = 'commit-$mutationId';
      final revision = snapshot.revision + 1;
      final attempt = TransactionAttempt();
      try {
        await runGuardedTransaction(firestore, attempt, (tx) async {
          final current = await tx.get(meta);
          if (((current.data()?['revision'] as int?) ?? 0) !=
                  snapshot.revision ||
              current.data()?['generation'] != snapshot.generation ||
              parseAdminEpoch(current.data()?['adminEpoch']) !=
                  snapshot.adminEpoch) {
            throw const RevisionConflict();
          }
          final envelope = <String, dynamic>{
            'revision': revision,
            'mutationId': mutationId,
            'updatedBy': actor.id,
            'updatedAt': FieldValue.serverTimestamp(),
          };
          tx.set(meta, {
            ...envelope,
            'auditId': auditId,
            if (snapshot.generation != null) 'generation': storeDataGeneration,
            if (snapshot.adminEpoch != 0) 'adminEpoch': snapshot.adminEpoch,
          });
          tx.set(rows('audit').doc(auditId), {
            ...envelope,
            'value': {
              'id': auditId,
              'actor': actor.id,
              'action': 'Giao dịch đồng bộ',
              if (actor.displayName?.trim().isNotEmpty == true)
                'actorName': actor.displayName!.trim(),
              'target': mutationId,
              'at': DateTime.now().toUtc().toIso8601String(),
              'detail': changes.map((c) => '${c.name}/${c.id}').join(', '),
            },
          });
          for (final change in changes) {
            tx.set(rows(change.name).doc(change.id), {
              ...envelope,
              'value': change.value,
            });
            if (change.name == 'orders' &&
                !snapshot.data.orders.any((o) => o['id'] == change.id)) {
              final key = change.value['requestId'] as String;
              tx.set(rows('requests').doc(key), {
                ...envelope,
                'value': {'id': key, 'orderId': change.id},
              });
            }
          }
        });
        return (data: next, result: result);
      } on RevisionConflict {
        // A lost acknowledgement is retried by the SDK and then looks like a
        // conflict caused by our own commit. The receipt tells them apart.
        if (attempt.commitSent && await _commitApplied(auditId)) {
          return (data: next, result: result);
        }
        continue;
      } on TimeoutException {
        if (!attempt.commitSent) {
          // The handler refuses to write from now on, so nothing was saved.
          throw FirebaseException(
            plugin: 'cloud_firestore',
            code: 'deadline-exceeded',
            message: 'Firebase chưa phản hồi trong thời gian chờ.',
          );
        }
        if (await _commitApplied(auditId)) return (data: next, result: result);
        // Absence is not final: the commit may still be in flight.
        throw const UnconfirmedCommit();
      } on FirebaseException catch (error) {
        if (attempt.commitSent && await _commitApplied(auditId)) {
          return (data: next, result: result);
        }
        final rejected = _rejectedCodes.contains(error.code);
        // Rules may reject a stale revision before the native SDK reports an
        // ABORTED conflict. Only retry when a server read proves another commit
        // actually advanced it. Permission failures at the same revision stay errors.
        if ([
          'permission-denied',
          'aborted',
          'failed-precondition',
        ].contains(error.code)) {
          final current = await _serverMeta();
          if (((current.data()?['revision'] as int?) ?? 0) !=
              snapshot.revision) {
            continue;
          }
        }
        if (!attempt.commitSent || rejected) rethrow;
        // No answer for a commit that may still be in flight: a missing receipt
        // is not final. Only a newer revision proves it can no longer apply.
        if (!await _revisionAdvanced(snapshot.revision)) {
          throw const UnconfirmedCommit();
        }
        if (await _commitApplied(auditId)) return (data: next, result: result);
        continue;
      } catch (_) {
        if (!attempt.commitSent) rethrow;
        if (await _commitApplied(auditId)) return (data: next, result: result);
        throw const UnconfirmedCommit();
      }
    }
    throw StateError(
      'Máy khác vừa cập nhật. Vui lòng thử lại, giỏ hàng vẫn được giữ.',
    );
  }

  /// Errors with which the server refuses a commit outright.
  static const _rejectedCodes = {
    'permission-denied',
    'unauthenticated',
    'invalid-argument',
    'aborted',
    'failed-precondition',
  };

  Future<bool> _revisionAdvanced(int revision) async {
    try {
      final current = await _serverMeta();
      return ((current.data()?['revision'] as int?) ?? 0) > revision;
    } catch (_) {
      throw const UnconfirmedCommit();
    }
  }

  /// Reads the commit receipt written with every commit. Returns false only
  /// when the server confirms that it does not exist.
  Future<bool> _commitApplied(String auditId) async {
    try {
      final receipt = await readServerSnapshot(
        rows('audit').doc(auditId).get(const GetOptions(source: Source.server)),
        (s) => s.metadata,
      );
      return receipt.exists;
    } catch (_) {
      throw const UnconfirmedCommit();
    }
  }
}

class RevisionConflict implements Exception {
  const RevisionConflict();
}

/// The commit may have been applied, but the server could not confirm it.
/// Not a [FirebaseException]: callers must not queue the work offline.
class UnconfirmedCommit implements Exception {
  const UnconfirmedCommit();
  @override
  String toString() =>
      'Chưa xác minh được kết quả với máy chủ, có thể đã lưu. Giữ nguyên '
      'màn hình đang nhập; khi có mạng hãy kiểm tra lịch sử chứng từ. Không '
      'đóng rồi nhập lại phiếu mới khi chưa kiểm tra.';
}

class _AbandonedTransaction implements Exception {
  const _AbandonedTransaction();
}

/// Tracks one `runTransaction` call. On Web, FlutterFire turns an error thrown
/// by the handler into a JavaScript `Error("Dart exception: …")`, so typed
/// catches never match. [guard] rethrows the original error instead; on
/// native platforms the error is already the original and nothing changes.
class TransactionAttempt {
  Object? _error;
  StackTrace? _stack;
  bool _abandoned = false;

  /// True once a handler has completed, so the SDK may have sent a commit.
  bool commitSent = false;

  /// Wraps the transaction handler; the SDK may call it several times.
  Future<R> run<R>(Future<R> Function() body) async {
    _error = null;
    _stack = null;
    try {
      if (_abandoned) throw const _AbandonedTransaction();
      final value = await body();
      // After the caller gave up (Web timeout), never let a late run commit.
      if (_abandoned) throw const _AbandonedTransaction();
      commitSent = true;
      return value;
    } catch (error, stack) {
      _error = error;
      _stack = stack;
      rethrow;
    }
  }

  /// Wraps the `runTransaction` call.
  Future<T> guard<T>(Future<T> Function() transaction) async {
    try {
      return await transaction();
    } catch (error) {
      _abandoned = true;
      final original = _error;
      if (original != null && !identical(original, error)) {
        Error.throwWithStackTrace(original, _stack ?? StackTrace.current);
      }
      rethrow;
    }
  }
}

/// Store transactions still running on this device.
int _transactionsRunning = 0;

Future<void> runGuardedTransaction(
  FirebaseFirestore firestore,
  TransactionAttempt attempt,
  Future<void> Function(Transaction tx) handler,
) async {
  _transactionsRunning++;
  try {
    await attempt.guard(
      () => firestore.runTransaction((tx) => attempt.run(() => handler(tx))),
    );
  } finally {
    _transactionsRunning--;
  }
}

/// Reopens the Firestore connection, as reloading the app would. A browser can
/// drop it while the app is in the background without Firestore noticing, and
/// every server read then waits until it times out. Only reads are affected:
/// it is skipped while a store transaction runs, and at most once in [every].
class FirestoreReconnector {
  FirestoreReconnector(
    this.firestore, {
    this.every = const Duration(seconds: 20),
    this.limit = const Duration(seconds: 3),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final FirebaseFirestore firestore;
  final Duration every;
  final Duration limit;
  final DateTime Function() _now;
  DateTime? _last;
  Future<bool>? _running;

  static bool get writing => _transactionsRunning > 0;

  Future<bool> call() => _running ??= _reconnect().whenComplete(() {
    _running = null;
  });

  Future<bool> _reconnect() async {
    final last = _last;
    if (writing || (last != null && _now().difference(last) < every)) {
      return false;
    }
    _last = _now();
    // Callers wait on this, so neither step may hang. The SDK runs them in
    // order: a late "off" is still followed by "on".
    try {
      await firestore.disableNetwork().timeout(limit);
    } finally {
      await firestore.enableNetwork().timeout(limit);
    }
    return true;
  }
}
