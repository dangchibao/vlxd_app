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
  FirestoreRepository(this.firestore, {this.storeId = 'bay-hai'});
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
  _read({Duration timeout = const Duration(seconds: 12)}) async {
    // Queries are outside the transaction; the double-read detects intervening
    // commits. The transaction below compares the same revision before writes.
    for (var retry = 0; retry < 5; retry++) {
      final before = await _serverMeta(timeout: timeout);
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
      final snapshots = await Future.wait(
        collections.map((name) {
          final query = incremental
              ? rows(name).where('revision', isGreaterThan: checkpoint.revision)
              : rows(name);
          return readServerSnapshot(
            query.get(const GetOptions(source: Source.server)),
            (s) => s.metadata,
            timeout: timeout,
          );
        }),
      );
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
  }) async {
    final result = await _read(timeout: timeout);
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
      try {
        await firestore.runTransaction((tx) async {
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
        continue;
      } on FirebaseException catch (error) {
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
        rethrow;
      }
    }
    throw StateError(
      'Máy khác vừa cập nhật. Vui lòng thử lại, giỏ hàng vẫn được giữ.',
    );
  }
}

class RevisionConflict implements Exception {
  const RevisionConflict();
}
