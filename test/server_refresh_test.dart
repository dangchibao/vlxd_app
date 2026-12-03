import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/data/demo_repository.dart';
import 'package:vlxd_app/data/firestore_repository.dart';
import 'package:vlxd_app/data/store_connection.dart';
import 'package:vlxd_app/data/local/app_database.dart';
import 'package:vlxd_app/data/local/shop_snapshot_cache.dart';
import 'package:vlxd_app/domain/shop.dart';

class _Metadata implements SnapshotMetadata {
  @override
  final bool isFromCache;
  @override
  final bool hasPendingWrites;
  _Metadata(this.isFromCache, this.hasPendingWrites);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ServerRepository implements TransactionalShopRepository {
  final events = StreamController<ShopData>.broadcast();
  final pulls = <Completer<ShopData>>[];

  @override
  Future<ShopData> load() {
    final pull = Completer<ShopData>();
    pulls.add(pull);
    return pull.future;
  }

  @override
  Stream<ShopData> watch() => events.stream;

  @override
  Future<void> save(ShopData data) => throw UnimplementedError();

  @override
  Future<({ShopData data, T result})> transact<T>(
    T Function(ShopData data, Actor actor) operation,
    Actor actor,
  ) => throw UnimplementedError();
}

void main() {
  test(
    'temporarily unavailable waits for token and retries with bounded delays',
    () async {
      final calls = <String>[];
      final delays = <int>[];
      final failures = <String>[];
      await expectLater(
        readStoreWithRetry<void>(
          token: (force) async => calls.add('token:$force'),
          read: (timeout) async {
            calls.add('read:${timeout.inSeconds}');
            throw FirebaseException(
              plugin: 'cloud_firestore',
              code: 'unavailable',
            );
          },
          step: 'store',
          isCurrent: () => true,
          onFailure: (failure) => failures.add(failure.code),
          wait: (delay) async => delays.add(delay.inSeconds),
        ),
        throwsA(isA<StoreReadFailure>().having((e) => e.step, 'step', 'store')),
      );
      expect(calls, [
        'token:false',
        'read:25',
        'token:false',
        'read:12',
        'token:false',
        'read:12',
        'token:false',
        'read:12',
      ]);
      expect(delays, [2, 5, 10]);
      expect(failures, List.filled(4, 'unavailable'));
      for (final code in [
        'deadline-exceeded',
        'aborted',
        'resource-exhausted',
        'internal',
      ]) {
        expect(StoreReadFailure.temporary(code), isTrue);
      }
      expect(StoreReadFailure.temporary('invalid-argument'), isFalse);
    },
  );

  for (final code in ['permission-denied', 'unauthenticated']) {
    test(
      '$code forces the token once and makes only one more attempt',
      () async {
        final tokens = <bool>[];
        var reads = 0;
        await expectLater(
          readStoreWithRetry<void>(
            token: (force) async => tokens.add(force),
            read: (_) async {
              reads++;
              throw FirebaseException(
                plugin: 'cloud_firestore',
                code: reads == 1 ? code : 'unavailable',
              );
            },
            step: 'profile',
            isCurrent: () => true,
            onFailure: (_) {},
            wait: (_) async => fail('No retry delay after forced refresh'),
          ),
          throwsA(
            isA<StoreReadFailure>().having(
              (e) => e.code,
              'code',
              'unavailable',
            ),
          ),
        );
        expect(tokens, [false, true]);
        expect(reads, 2);
      },
    );
  }

  test(
    'switching session while waiting for a token prevents a Firestore read',
    () async {
      final ready = Completer<void>();
      var current = true;
      final result = readStoreWithRetry<void>(
        token: (_) => ready.future,
        read: (_) async => fail('Old UID must not read'),
        step: 'store',
        isCurrent: () => current,
        onFailure: (_) => fail('Cancellation is silent'),
      );
      current = false;
      ready.complete();
      await expectLater(
        result,
        throwsA(
          isA<StoreReadFailure>().having(
            (failure) => failure.code,
            'code',
            'cancelled',
          ),
        ),
      );
    },
  );

  test('requires both server metadata and acknowledgement', () {
    for (final cache in [true, false]) {
      for (final pending in [true, false]) {
        final metadata = _Metadata(cache, pending);
        void check() => FirestoreRepository.requireServerSnapshot(metadata);
        if (cache || pending) {
          expect(check, throwsA(isA<FirebaseException>()));
        } else {
          expect(check, returnsNormally);
        }
      }
    }
  });

  test(
    'retry succeeds without a new listener event and ignores old sessions',
    () async {
      final repository = _ServerRepository();
      addTearDown(repository.events.close);
      final shop = ShopController(repository, ShopData.empty());
      const user = Actor('first', Role.sales);
      await shop.connect(user);

      final initial = shop.refreshFromServer();
      expect(shop.refreshFromServer(), same(initial));
      repository.pulls.single.complete(ShopData.sample());
      await initial;
      final confirmedAt = shop.lastServerSyncAt;
      expect(confirmedAt, isNotNull);
      expect(shop.data.customers, isNotEmpty);

      final offline = shop.refreshFromServer();
      repository.pulls.last.completeError(
        TimeoutException('Synthetic connection loss'),
      );
      await offline;
      expect(shop.showingOfflineSnapshot, isTrue);
      expect(shop.lastServerSyncAt, confirmedAt);
      expect(shop.data.customers, isNotEmpty);

      final reconnect = shop.refreshFromServer();
      repository.pulls.last.complete(ShopData.empty()..adminEpoch = 1);
      await reconnect;
      expect(shop.showingOfflineSnapshot, isFalse);
      expect(shop.data.customers, isEmpty);
      expect(shop.data.adminEpoch, 1);

      final priorLogin = shop.refreshFromServer();
      final oldPull = repository.pulls.last;
      await shop.clearSession();
      await shop.connect(const Actor('second', Role.sales));
      oldPull.complete(ShopData.sample());
      await priorLogin;
      expect(shop.data.customers, isEmpty);
      expect(shop.lastServerSyncAt, isNull);
      await shop.clearSession();
    },
  );

  test(
    'late tabs cannot overwrite a newer snapshot in the same local database',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final cache = ShopSnapshotCache(db);
      final old = ShopData.sample();
      await cache.save('uid', old);
      expect((await cache.load('uid'))!.data.customers, isNotEmpty);
      await cache.save('uid', ShopData.empty()..adminEpoch = 1, revision: 11);
      await cache.save('uid', old, revision: 10);
      await cache.save('uid', old..adminEpoch = 1, revision: 9);
      expect((await cache.load('uid'))!.data.customers, isEmpty);
      await cache.save('uid', ShopData.sample()..adminEpoch = 1, revision: 12);
      expect((await cache.load('uid'))!.data.customers, isNotEmpty);
    },
  );
}
