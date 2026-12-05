import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';

import 'package:vlxd_app/controllers/session_controller.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/data/firestore_repository.dart';
import 'package:drift/native.dart';

import 'package:vlxd_app/data/local/app_database.dart';
import 'package:vlxd_app/data/sync/firebase_checkout_dispatcher.dart';
import 'package:vlxd_app/data/sync/firebase_request_verifier.dart';
import 'package:vlxd_app/data/sync/offline_checkout_command.dart';
import 'package:vlxd_app/data/sync/offline_book_operation.dart';
import 'package:vlxd_app/data/sync/outbox_repository.dart';
import 'package:vlxd_app/data/sync/sync_engine.dart';
import 'package:vlxd_app/domain/admin_epoch.dart';
import 'package:vlxd_app/domain/shop.dart';

// Chỉ sử dụng Firebase Emulator.
// Tuyệt đối không import FirebaseOptions production.
const emulatorFirestorePort = int.fromEnvironment(
  'TEST_FIRESTORE_PORT',
  defaultValue: 8080,
);
const emulatorAuthPort = int.fromEnvironment('TEST_AUTH_PORT', defaultValue: 9099);

const options = FirebaseOptions(
  apiKey: 'emulator-only-api-key',
  appId: '1:123:web:emulator',
  messagingSenderId: '123',
  projectId: 'demo-vlxd-tests',
);

// Tạo hồ sơ nhân viên thử nghiệm trong Firestore Emulator.
Future<void> provision(String uid, String role) async {
  final client = HttpClient();

  try {
    final request = await client.patchUrl(
      Uri.parse(
        'http://127.0.0.1:$emulatorFirestorePort/v1/projects/'
        'demo-vlxd-tests/databases/(default)/documents/users/$uid',
      ),
    );

    request.headers.set('Authorization', 'Bearer owner');
    request.headers.contentType = ContentType.json;

    request.write(
      jsonEncode({
        'fields': {
          'role': {'stringValue': role},
          'active': {'booleanValue': true},
          'displayName': {'stringValue': uid},
          'mustChangePassword': {'booleanValue': false},
        },
      }),
    );

    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();

    if (response.statusCode != 200) {
      throw StateError(
        'Emulator fixture failed: '
        '${response.statusCode} $body',
      );
    }
  } finally {
    client.close();
  }
}

Future<void> adminDeleteCustomer(String id, Json meta) async {
  const database = 'projects/demo-vlxd-tests/databases/(default)';
  final client = HttpClient();
  try {
    final request = await client.postUrl(
      Uri.parse('http://127.0.0.1:$emulatorFirestorePort/v1/$database/documents:commit'),
    );
    request.headers.set('Authorization', 'Bearer owner');
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({
      'writes': [
        {
          'delete': '$database/documents/stores/bay-hai/customers/$id',
          'currentDocument': {'exists': true},
        },
        {
          'update': {
            'name': '$database/documents/stores/bay-hai/meta/state',
            'fields': {
              'revision': {'integerValue': '${(meta['revision'] as int) + 1}'},
              'adminEpoch': {
                'integerValue': '${((meta['adminEpoch'] as int?) ?? 0) + 1}',
              },
            },
          },
          'updateMask': {'fieldPaths': ['revision', 'adminEpoch']},
        },
      ],
    }));
    final response = await request.close();
    await response.drain<void>();
    expect(response.statusCode, 200);
  } finally {
    client.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('two Firebase clients sync, retry checkout once, '
      'and allow staff payroll writes', (tester) async {
    // 1. Khởi tạo hai Firebase client thử nghiệm.
    final first = await Firebase.initializeApp(options: options);

    // A fixed name would reuse the local cache of an earlier emulator run.
    final second = await Firebase.initializeApp(
      name: 'emulator-second-${DateTime.now().microsecondsSinceEpoch}',
      options: options,
    );

    final authA = FirebaseAuth.instanceFor(app: first);
    final authB = FirebaseAuth.instanceFor(app: second);

    await authA.useAuthEmulator('127.0.0.1', emulatorAuthPort);
    await authB.useAuthEmulator('127.0.0.1', emulatorAuthPort);

    // 2. Tạo tài khoản thử nghiệm.
    final suffix = DateTime.now().microsecondsSinceEpoch;
    // Mỗi lần chạy dùng mã riêng, không phụ thuộc dữ liệu Emulator cũ.
    final checkoutRequestId = 'same-request-$suffix';
    final productId = 'IT-P-$suffix';
    final lot1 = 'IT-L1-$suffix';
    final lot2 = 'IT-L2-$suffix';
    final lot3 = 'IT-L3-$suffix';
    final payrollId = 'IT-N-$suffix';

    final userA = (await authA.createUserWithEmailAndPassword(
      email: 'owner-$suffix@example.test',
      password: 'Emulator-only-12345',
    )).user!;

    final userB = (await authB.createUserWithEmailAndPassword(
      email: 'sales-$suffix@example.test',
      password: 'Emulator-only-12345',
    )).user!;

    await provision(userA.uid, 'owner');
    await provision(userB.uid, 'sales');

    // 3. Kết nối Firestore Emulator.
    final dbA = FirebaseFirestore.instanceFor(app: first);
    final dbB = FirebaseFirestore.instanceFor(app: second);

    dbA.useFirestoreEmulator('127.0.0.1', emulatorFirestorePort);
    dbB.useFirestoreEmulator('127.0.0.1', emulatorFirestorePort);
    // The default app keeps a disk cache between runs, including writes still
    // queued for an emulator that is gone. It belongs to the demo project only.
    await dbA.clearPersistence();

    final repoA = FirestoreRepository(dbA);
    final repoB = FirestoreRepository(dbB);

    final a = Actor(userA.uid, Role.owner);
    final b = Actor(userB.uid, Role.sales);

    // 4. Tạo sản phẩm và nhập tồn kho.
    await repoA.transact((d, actor) {
      d.saveProduct(
        Product(
          id: productId,
          code: productId,
          name: 'Gạch test $suffix',
          size: '60×60',
          supplier: 'Prime',
          price: 240000,
          ratio: 14400,
        ),
        actor,
      );

      d.receive(productId, 1440000, 150000, DateTime.now(), actor, lot1);
      for (var i = 0; i < 40; i++) {
        d.saveProduct(
          Product(
            id: 'CACHE-$suffix-$i',
            code: 'CACHE-$suffix-$i',
            name: 'Hàng đo đồng bộ $suffix $i',
            size: '',
            supplier: '',
            price: 1000,
            ratio: 0,
          ),
          actor,
        );
      }
    }, a);

    // Both clients establish an independent server-verified checkpoint.
    final initialB = await repoB.load();
    final firstReadB = repoB.rowDocumentsRead;
    initialB.product(productId).price = 1;
    expect((await repoB.load()).product(productId).price, 240000);
    expect(repoB.rowDocumentsRead, firstReadB);
    await repoA.transact((d, actor) {
      final opened = d.copy().product(productId);
      final edited = d.copy().product(productId)..note = 'Kiểm tra delta';
      d.saveProduct(edited, actor, expected: opened);
    }, a);
    final deltaB = await repoB.load();
    final changedReadB = repoB.rowDocumentsRead - firstReadB;
    expect(deltaB.product(productId).note, 'Kiểm tra delta');
    expect(changedReadB, greaterThan(0));
    expect(changedReadB, lessThan(firstReadB ~/ 2));
    debugPrint(
      'DELTA row documents: initial=$firstReadB, update=$changedReadB; metadata/empty queries excluded',
    );

    // 5. Lấy mốc so sánh, không giả định Emulator không có hóa đơn cũ.
    final beforeCheckout = await repoA.load();
    final ordersBeforeFirstCheckout = beforeCheckout.orders.length;
    expect(beforeCheckout.product(productId).stock, 1440000);
    expect(
      beforeCheckout.orders.where((o) => o['requestId'] == checkoutRequestId),
      isEmpty,
    );

    debugPrint(
      'BEFORE CHECKOUT orders: '
      '${beforeCheckout.orders.length}',
    );

    debugPrint(
      'BEFORE CHECKOUT stock: '
      '${beforeCheckout.product(productId).stock}',
    );

    debugPrint(
      'BEFORE CHECKOUT requestIds: '
      '${beforeCheckout.orders.where((o) => o['requestId'] == checkoutRequestId).map((o) => o['requestId']).toList()}',
    );

    // 6. Theo dõi đồng bộ hóa đơn.
    final broadcast = repoB
        .watch()
        .firstWhere(
          (d) =>
              d.orders.any((order) => order['requestId'] == checkoutRequestId),
        )
        .timeout(const Duration(seconds: 30));

    // Giữ cùng requestId để kiểm tra chống tạo đơn trùng.
    Json sell(ShopData d, Actor actor) => d.checkout(
      requestId: checkoutRequestId,
      lines: [CartLine(productId, 144000)],
      customerId: '',
      paid: 3456000,
      ship: 0,
      hold: false,
      actor: actor,
    );

    // Hai client đồng thời thực hiện cùng một giao dịch.
    await Future.wait([repoA.transact(sell, a), repoB.transact(sell, b)]);

    final afterCheckout = await repoA.load();

    debugPrint(
      'AFTER CHECKOUT orders: '
      '${afterCheckout.orders.length}',
    );

    debugPrint(
      'AFTER CHECKOUT stock: '
      '${afterCheckout.product(productId).stock}',
    );

    // 7. Kiểm tra dữ liệu đồng bộ và server.
    final synced = await broadcast;
    final serverData = await repoA.load();

    debugPrint('WATCH orders: ${synced.orders.length}');

    debugPrint('WATCH stock: ${synced.product(productId).stock}');

    debugPrint('SERVER orders: ${serverData.orders.length}');

    debugPrint('SERVER stock: ${serverData.product(productId).stock}');

    final newOrders = synced.orders
        .where((o) => o['requestId'] == checkoutRequestId)
        .toList();
    expect(newOrders, hasLength(1));
    expect(afterCheckout.orders.length, ordersBeforeFirstCheckout + 1);
    expect(afterCheckout.product(productId).stock, 1296000);
    expect(synced.product(productId).stock, 1296000);
    expect(serverData.product(productId).stock, 1296000);
    expect(ShopData.collected(newOrders.single), 3456000);

    // 8. Xác minh requestId qua FirebaseRequestVerifier.
    final verifier = FirebaseRequestVerifier(dbB);

    final confirmed = await verifier.verify(checkoutRequestId);

    expect(confirmed.status, RequestVerificationStatus.confirmed);

    expect(confirmed.orderId, newOrders.single['id']);

    // Request không tồn tại phải trả về notFound.
    final missing = await verifier.verify('missing-request-$suffix');

    expect(missing.status, RequestVerificationStatus.notFound);

    // 9. Kiểm tra hai client nhập kho đồng thời.
    await Future.wait([
      repoA.transact(
        (d, actor) =>
            d.receive(productId, 14400, 150000, DateTime.now(), actor, lot2),
        a,
      ),
      repoB.transact(
        (d, actor) =>
            d.receive(productId, 28800, 150000, DateTime.now(), actor, lot3),
        b,
      ),
    ]);

    final finalData = await repoA.load();

    expect(finalData.product(productId).stock, 1339200);

    expect(finalData.product(productId).lots, hasLength(3));

    // Kiểm thử Outbox SQLite -> Firebase Checkout Dispatcher.
    final localDb = AppDatabase.forTesting(NativeDatabase.memory());

    try {
      final outbox = OutboxRepository(localDb);
      final requestId = 'offline-checkout-$suffix';
      final customerId = 'KH-$suffix';
      await repoA.transact((data, actor) {
        data.customers.add({
          'id': customerId,
          'name': 'Khách thử',
          'phone': '',
        });
        data.log(actor, 'Tạo khách thử', customerId, 'Firebase Emulator');
      }, a);

      final stockBefore = (await repoA.load()).product(productId).stock;

      final ordersBefore = (await repoA.load()).orders.length;
      final checkoutProduct = (await repoA.load()).product(productId);
      final checkoutTotal = lineMoney(14400, checkoutProduct.price);
      const discount = 25000;
      const ship = 50000;
      final command = OfflineCheckoutCommand(
        adminEpoch: (await repoB.load()).adminEpoch,
        requestId: requestId,
        actorId: userB.uid,
        customerId: customerId,
        lines: [
          OfflineCheckoutLine(
            productId: productId,
            area: 14400,
            note: 'Kiểm thử đồng bộ offline',
            quotedPrice: 240000,
            quotedRatio: 14400,
          ),
        ],
        paid: checkoutTotal - discount,
        ship: ship,
        discount: discount,
        hold: false,
        negativeReason: '',
        createdAt: DateTime.now(),
      );

      // Lưu yêu cầu bán hàng vào SQLite Outbox.
      await outbox.enqueue(
        id: requestId,
        operationType: 'checkout.v1',
        payloadJson: command.encode(),
      );

      final dispatcher = FirebaseCheckoutDispatcher(
        auth: authB,
        repository: repoB,
        verifier: FirebaseRequestVerifier(dbB),
      );

      final engine = SyncEngine(
        outbox: outbox,
        dispatcher: dispatcher.dispatch,
      );

      // Sync Engine lấy thao tác từ Outbox và gửi Firebase.
      final result = await engine.processNext();

      final debugOperations = await localDb
          .select(localDb.pendingOperations)
          .get();

      for (final operation in debugOperations) {
        debugPrint('DISPATCH STATUS: ${operation.status}');
        debugPrint('DISPATCH ERROR: ${operation.lastError}');
        debugPrint('DISPATCH ATTEMPTS: ${operation.attempts}');
      }

      expect(result, SyncAttemptResult.synced);

      final localOperations = await localDb
          .select(localDb.pendingOperations)
          .get();

      expect(localOperations, hasLength(1));
      expect(localOperations.single.status, 'synced');

      // Kiểm tra Firebase đã lưu đúng một hóa đơn mới.
      final verified = await FirebaseRequestVerifier(dbB).verify(requestId);

      expect(verified.status, RequestVerificationStatus.confirmed);

      final updatedData = await repoA.load();

      expect(updatedData.orders.length, ordersBefore + 1);

      expect(updatedData.product(productId).stock, stockBefore - 14400);
      final order = updatedData.orders.singleWhere(
        (o) => o['requestId'] == requestId,
      );
      expect(order['discount'], discount);
      expect(order['total'], checkoutTotal - discount + ship);
      expect(updatedData.debt(customerId), ship);
      final payment = OfflineBookOperation(
        adminEpoch: (await repoB.load()).adminEpoch,
        type: OfflineBookOperation.payment,
        id: 'pay-$suffix',
        actorId: userB.uid,
        target: order['id'],
        amount: ship,
        expectedCollected: checkoutTotal - discount,
      );
      final receipt = OfflineBookOperation(
        adminEpoch: (await repoB.load()).adminEpoch,
        type: OfflineBookOperation.receipt,
        id: 'receive-$suffix',
        actorId: userB.uid,
        target: productId,
        amount: 14400,
        cost: 150000,
        ratio: 14400,
        unit: 'm²',
        date: DateTime.now(),
      );
      for (final command in [payment, receipt]) {
        await outbox.enqueue(
          id: command.id,
          operationType: command.type,
          payloadJson: command.encode(),
        );
        expect(
          await engine.processNext(expectedId: command.id),
          SyncAttemptResult.synced,
        );
        await repoB.transact((data, actor) => command.apply(data, actor), b);
        expect(
          (await FirebaseRequestVerifier(dbB).verifyBook(command)).status,
          RequestVerificationStatus.confirmed,
        );
      }
      expect((await repoA.load()).debt(customerId), 0);
      expect((await repoA.load()).product(productId).stock, stockBefore);

      // Bản ghi đã đồng bộ không được gửi lần nữa.
      expect(await engine.processNext(), SyncAttemptResult.idle);
      expect(
        updatedData.orders.where((o) => o['requestId'] == requestId),
        hasLength(1),
      );

      debugPrint('DISPATCHER TEST PASSED');
    } finally {
      await localDb.close();
    }

    // Hai máy cùng bán khi chỉ đủ tồn cho một đơn.
    final lastProduct = 'LAST-$suffix';
    await repoA.transact((data, actor) {
      data.saveProduct(
        Product(
          id: lastProduct,
          code: lastProduct,
          name: 'Hàng tồn cuối $suffix',
          size: 'm³',
          supplier: 'Emulator',
          price: 100000,
          ratio: 0,
        ),
        actor,
      );
      data.receive(
        lastProduct,
        10000,
        50000,
        DateTime.now(),
        actor,
        'LAST-LOT-$suffix',
      );
    }, a);
    Future<bool> sellLast(
      FirestoreRepository repo,
      Actor actor,
      String id,
    ) async {
      try {
        await repo.transact(
          (data, current) => data.checkout(
            requestId: id,
            lines: [CartLine(lastProduct, 10000)],
            customerId: '',
            paid: 100000,
            ship: 0,
            hold: false,
            actor: current,
          ),
          actor,
        );
        return true;
      } on StateError catch (error) {
        if (!error.message.contains('vượt tồn')) rethrow;
        return false;
      }
    }

    final competing = await Future.wait([
      sellLast(repoA, a, 'last-a-$suffix'),
      sellLast(repoB, b, 'last-b-$suffix'),
    ]);
    expect(competing.where((sold) => sold), hasLength(1));
    expect((await repoA.load()).product(lastProduct).stock, 0);

    // 10. Kiểm tra ghi dữ liệu lương.
    await repoB.transact((d, actor) {
      d.payroll.add({
        'id': payrollId,
        'name': 'Nhân viên',
        'salary': 9999999,
        'advance': 0,
      });

      d.log(
        actor,
        'Tạo kỳ lương',
        payrollId,
        'Nhân viên được phép chỉnh lương',
      );
    }, b);

    final savedPayroll = (await repoA.load()).payroll
        .where((row) => row['id'] == payrollId)
        .toList();
    expect(savedPayroll, hasLength(1));
    expect(savedPayroll.single['salary'], 9999999);

    // 11. Kiểm tra quyền truy cập và phiên đăng nhập.
    Get.testMode = true;

    await authB.signOut();

    final shop = Get.put(ShopController(repoB, ShopData.empty()));

    final session = Get.put(SessionController(authB, dbB, shop));

    Future<void> waitUntil(bool Function() done) async {
      final deadline = DateTime.now().add(const Duration(seconds: 20));

      while (!done()) {
        if (DateTime.now().isAfter(deadline)) {
          throw StateError(
            'Session did not reach expected state: '
            '${session.error} / ${shop.syncError}',
          );
        }

        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }

    // Đăng nhập với vai trò sales.
    await session.signIn(userB.email!, 'Emulator-only-12345');

    await waitUntil(() => shop.actor?.id == userB.uid && shop.lastServerSyncAt != null);

    expect(shop.actor!.role, Role.sales);

    shop.addCart(shop.data.product(productId), 14400);

    // 12. Thu hồi quyền nhân viên.
    await dbA.doc('users/${userB.uid}').update({'active': false});

    await waitUntil(() => shop.actor == null);

    expect(shop.data.products, isEmpty);
    expect(shop.cart, isEmpty);

    // 13. Kích hoạt lại và yêu cầu đổi mật khẩu.
    await dbA.doc('users/${userB.uid}').update({
      'active': true,
      'mustChangePassword': true,
    });

    await waitUntil(() => session.mustChangePassword);

    expect(shop.actor, isNull);

    await session.changePassword('Emulator-only-12345', 'Emulator-New-54321');

    await waitUntil(
      () =>
          !session.mustChangePassword &&
          shop.actor?.id == userB.uid &&
          shop.lastServerSyncAt != null,
    );

    // 14. Đăng xuất và dọn tài nguyên.
    await session.signOut();

    await waitUntil(() => shop.actor == null);

    await Get.delete<SessionController>(force: true);

    await Get.delete<ShopController>(force: true);

    await authA.signOut();
    await authB.signOut();

    await second.delete();
  });

  testWidgets('administrative deletion survives offline reconnect and reload', (tester) async {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: options);
    final app = await Firebase.initializeApp(
      name: 'admin-reconnect-${DateTime.now().microsecondsSinceEpoch}',
      options: options,
    );
    final auth = FirebaseAuth.instanceFor(app: app);
    final firestore = FirebaseFirestore.instanceFor(app: app);
    final repository = FirestoreRepository(firestore);
    await auth.useAuthEmulator('127.0.0.1', emulatorAuthPort);
    firestore.useFirestoreEmulator('127.0.0.1', emulatorFirestorePort);
    Get.testMode = true;

    try {
      const password = 'Emulator-only-12345';
      final suffix = DateTime.now().microsecondsSinceEpoch;
      final user = (await auth.createUserWithEmailAndPassword(
        email: 'admin-reconnect-$suffix@example.test', password: password,
      )).user!;
      await provision(user.uid, 'owner');
      final actor = Actor(user.uid, Role.owner);
      final id = 'IT-C-$suffix';
      await repository.transact((data, _) {
        data.customers.add({'id': id, 'name': 'Khách kiểm thử', 'phone': ''});
      }, actor);

      final shop = Get.put(ShopController(repository, ShopData.empty()));
      final session = Get.put(SessionController(auth, firestore, shop));
      bool containsCustomer(ShopData data) => data.customers.any((row) => row['id'] == id);
      Future<void> waitFor(bool Function() ready) async {
        final until = DateTime.now().add(const Duration(seconds: 30));
        while (!ready()) {
          if (DateTime.now().isAfter(until)) {
            throw StateError('Không đạt trạng thái: ${session.error} / ${shop.syncError}');
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
      await waitFor(() => shop.lastServerSyncAt != null && containsCustomer(shop.data));
      final beforeDelete = (await repository.meta.get(const GetOptions(source: Source.server))).data()!;
      await firestore.disableNetwork();
      await session.refreshFromServer();
      await waitFor(() => shop.showingOfflineSnapshot);
      final verifiedAt = shop.lastServerSyncAt;
      await adminDeleteCustomer(id, beforeDelete);
      expect(shop.lastServerSyncAt, verifiedAt);
      expect(containsCustomer(shop.data), isTrue);
      await firestore.enableNetwork();
      await session.refreshFromServer();
      await waitFor(() => !shop.showingOfflineSnapshot && !containsCustomer(shop.data));
      expect(containsCustomer(await FirestoreRepository(firestore).load()), isFalse);
      await expectLater(
        repository.transact((data, _) => data.customers.add({
          'id': id, 'name': 'Stale client', 'phone': '',
        }), actor, expectedAdminEpoch: (beforeDelete['adminEpoch'] as int?) ?? 0),
        throwsA(isA<AdminEpochChanged>()),
      );
    } finally {
      await firestore.enableNetwork();
      if (Get.isRegistered<SessionController>()) {
        await Get.find<SessionController>().shutdown();
        await Get.delete<SessionController>(force:true);
      }
      if (Get.isRegistered<ShopController>()) await Get.delete<ShopController>(force:true);
      await auth.signOut();
      await app.delete();
    }
  });

}
