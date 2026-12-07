import 'dart:async';
import 'dart:convert';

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

class _NetworkFirestore implements FirebaseFirestore {
  final toggles = <String>[];
  Future<void> disabling = Future.value();
  Future<void> transaction = Future.value();

  @override
  Future<void> disableNetwork() {
    toggles.add('disable');
    return disabling;
  }

  @override
  Future<void> enableNetwork() async => toggles.add('enable');

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) => transaction.then((_) => null as T);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

  test('a stuck read reopens the connection before the next attempt', () async {
    final calls = <String>[];
    var reads = 0;
    final result = await readStoreWithRetry<String>(
      token: (_) async {},
      read: (timeout) async {
        calls.add('read:${timeout.inSeconds}');
        if (++reads == 1) {
          throw FirebaseException(
            plugin: 'cloud_firestore',
            code: 'deadline-exceeded',
          );
        }
        return 'ok';
      },
      step: 'profile',
      isCurrent: () => true,
      onFailure: (_) {},
      wait: (delay) async => calls.add('wait:${delay.inSeconds}'),
      firstTimeout: const Duration(seconds: 10),
      reconnect: () async => calls.add('reconnect'),
    );
    expect(result, 'ok');
    expect(calls, ['read:10', 'reconnect', 'wait:2', 'read:12']);
  });

  test('reopening waits for no write and happens at most every 20 s', () async {
    final firestore = _NetworkFirestore();
    var now = DateTime(2026, 12, 7, 8);
    final reconnect = FirestoreReconnector(firestore, now: () => now);

    final gate = Completer<void>();
    firestore.transaction = gate.future;
    final writing = runGuardedTransaction(
      firestore,
      TransactionAttempt(),
      (_) async {},
    );
    expect(FirestoreReconnector.writing, isTrue);
    expect(await reconnect(), isFalse);
    expect(firestore.toggles, isEmpty);
    gate.complete();
    await writing;
    expect(FirestoreReconnector.writing, isFalse);

    expect(await reconnect(), isTrue);
    expect(firestore.toggles, ['disable', 'enable']);
    now = now.add(const Duration(seconds: 5));
    expect(await reconnect(), isFalse);
    now = now.add(const Duration(seconds: 20));
    expect(await reconnect(), isTrue);
    expect(firestore.toggles, hasLength(4));
  });

  test('a long download keeps its time on every attempt', () async {
    final timeouts = <int>[];
    var reads = 0;
    await readStoreWithRetry<void>(
      token: (_) async {},
      read: (timeout) async {
        timeouts.add(timeout.inSeconds);
        if (++reads == 1) {
          throw FirebaseException(
            plugin: 'cloud_firestore',
            code: 'deadline-exceeded',
          );
        }
      },
      step: 'store',
      isCurrent: () => true,
      onFailure: (_) {},
      wait: (_) async {},
      firstTimeout: const Duration(seconds: 135),
      retryTimeout: const Duration(seconds: 135),
    );
    expect(timeouts, [135, 135]);
  });

  test('reopening never hangs and always turns the network back on', () async {
    final firestore = _NetworkFirestore()..disabling = Completer<void>().future;
    final reconnect = FirestoreReconnector(
      firestore,
      limit: const Duration(milliseconds: 20),
    );
    await expectLater(reconnect(), throwsA(isA<TimeoutException>()));
    expect(firestore.toggles, ['disable', 'enable']);
  });

  test('the sync button joins a running check and answers in time', () async {
    final repository = _ServerRepository();
    addTearDown(repository.events.close);
    final shop = ShopController(repository, ShopData.empty());
    await shop.connect(const Actor('uid', Role.sales));

    final first = shop.syncNow(limit: const Duration(seconds: 5));
    final second = shop.syncNow(limit: const Duration(seconds: 5));
    await Future<void>.delayed(Duration.zero);
    expect(repository.pulls, hasLength(1));
    repository.pulls.single.complete(ShopData.sample());
    expect(await first, 'Đã cập nhật dữ liệu.');
    expect(await second, 'Đã cập nhật dữ liệu.');

    // Right after a confirmed check, the access check does not repeat it.
    await shop.refreshFromServer(
      unlessConfirmedWithin: const Duration(seconds: 10),
    );
    expect(repository.pulls, hasLength(1));

    // No answer from the server: say so, keep the last data, claim nothing.
    final slow = await shop.syncNow(limit: const Duration(milliseconds: 50));
    expect(slow, 'Kết nối chậm. Đang dùng dữ liệu lần cuối.');
    expect(shop.data.customers, isNotEmpty);
    repository.pulls.last.completeError(TimeoutException('lost'));
    await Future<void>.delayed(Duration.zero);
    expect(shop.syncError, 'Kết nối chậm. Đang dùng dữ liệu lần cuối.');

    final failed = shop.syncNow(limit: const Duration(seconds: 5));
    await Future<void>.delayed(Duration.zero);
    repository.pulls.last.completeError(StateError('refused'));
    expect(await failed, 'Không thể kết nối. Thử lại.');
    await shop.clearSession();
  });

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

  test('a copy equals a JSON round trip and shares nothing', () {
    const actor = Actor('uid', Role.owner);
    final data = ShopData.sample();
    final product = data.products.firstWhere((p) => p.lots.isNotEmpty);
    data.checkout(
      requestId: 'copy',
      lines: [CartLine(product.id, product.quantityStep)],
      customerId: data.customers.first['id'] as String,
      paid: 1000,
      ship: 0,
      hold: false,
      actor: actor,
      negativeReason: 'test',
    );
    final original = jsonEncode(data.toJson());
    final copy = data.copy();
    expect(jsonEncode(copy.toJson()), original);

    copy.product(product.id).lots.first['area'] = -1;
    copy.product(product.id).images.add('x');
    (copy.orders.first['lines'] as List).clear();
    (copy.orders.first['payments'] as List).clear();
    copy.audit.first['action'] = 'changed';
    expect(jsonEncode(data.toJson()), original);
  });

  test('confirming unchanged data only moves its time', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final cache = ShopSnapshotCache(db);
    expect(await cache.confirm('uid'), isFalse);
    await cache.save('uid', ShopData.sample(), revision: 3);
    final saved = (await cache.load('uid'))!;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await cache.confirm('uid'), isTrue);
    final confirmed = (await cache.load('uid'))!;
    expect(confirmed.at.isAfter(saved.at), isTrue);
    expect(
      jsonEncode(confirmed.data.toJson()),
      jsonEncode(saved.data.toJson()),
    );
  });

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
