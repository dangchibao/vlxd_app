import 'package:drift/native.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/data/local/app_database.dart';
import 'package:vlxd_app/data/sync/firebase_request_verifier.dart';
import 'package:vlxd_app/data/sync/manual_outbox.dart';
import 'package:vlxd_app/data/sync/offline_checkout_command.dart';
import 'package:vlxd_app/data/sync/outbox_reconciler.dart';
import 'package:vlxd_app/data/sync/outbox_repository.dart';
import 'package:vlxd_app/data/sync/sync_engine.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/offline_orders.dart';

import 'confirmed_order.dart';
import 'shop_test.dart' show MemoryRepository;

/// The sync page in a build that never sends on its own.
void main() {
  late AppDatabase db;
  late OutboxRepository outbox;
  late ShopController shop;
  late List<String> sent;
  late RequestVerification Function() server;

  setUp(() {
    Get.testMode = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    outbox = Get.put(OutboxRepository(db));
    shop = Get.put(ShopController(MemoryRepository(), ShopData.sample()));
    shop.actor = const Actor('employee-001', Role.owner);
    sent = [];
    server = () => const RequestVerification(
      status: RequestVerificationStatus.notFound,
    );
    final reconciler = Get.put(
      OutboxReconciler(outbox: outbox, verifyRequest: (_) async => server()),
    );
    Get.put(
      ManualOutbox(
        shop: shop,
        outbox: outbox,
        reconciler: reconciler,
        engine: SyncEngine(
          outbox: outbox,
          dispatcher: (row) async => sent.add(row.id),
        ),
        currentUid: () => shop.actor?.id,
        readServerActor: (_) async => shop.actor!,
      ),
    );
  });

  tearDown(() async {
    Get.reset();
    await db.close();
  });

  Future<void> add(
    String id, {
    String negativeReason = '',
    int area = 14400,
  }) => outbox.enqueueCheckout(
    OfflineCheckoutCommand(
      requestId: id,
      actorId: 'employee-001',
      customerId: 'KH001',
      lines: [
        OfflineCheckoutLine(
          productId: 'PR6060VD',
          area: area,
          note: '',
          quotedPrice: 180000,
          quotedRatio: 14400,
        ),
      ],
      paid: 0,
      ship: 0,
      hold: false,
      negativeReason: negativeReason,
      createdAt: DateTime.utc(2026, 11, 8),
    ),
  );

  Future<void> open(WidgetTester tester, Size size, String id) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const GetMaterialApp(home: OfflineOrdersPage()));
    await tester.pumpAndSettle();
    final tile = find.byKey(ValueKey('offline-order-$id'));
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 7));
  }

  for (final size in const [Size(1100, 900), Size(390, 844)]) {
    testWidgets('Đơn chờ chỉ được gửi sau khi bấm và xác nhận (${size.width})', (
      tester,
    ) async {
      await add('m1');
      await open(tester, size, 'm1');
      expect(find.textContaining('Bản này không tự gửi'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('send-offline-order')));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(find.byKey(const ValueKey('confirm-offline-send')));
      await tester.pumpAndSettle();

      expect(sent, ['m1']);
      expect((await outbox.getById('m1'))!.status, 'synced');
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('Cần đối chiếu: không gửi, không bỏ, đóng phải ghi lý do (${size.width})', (
      tester,
    ) async {
      await add('m2');
      await outbox.markFailed('m2', 'conflict: khác');
      final found = await confirmedFor(outbox, 'm2', orderId: 'DH-9');
      server = () => RequestVerification(
        status: RequestVerificationStatus.confirmed,
        orderId: 'DH-9',
        order: {...found.order!, 'ship': 5000, 'total': 185000},
      );
      // The store data holds the invoice the server answered with.
      shop.data.orders.insert(0, {...server().order!, 'payments': <Json>[]});
      await open(tester, size, 'm2');

      expect(find.byKey(const ValueKey('send-offline-order')), findsNothing);
      expect(find.text('Bỏ giao dịch'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('close-offline-order')));
      await tester.pumpAndSettle();
      expect(find.textContaining('DH-9'), findsOneWidget);
      expect(find.text('• Phí giao hàng'), findsOneWidget);
      final confirm = find.byKey(const ValueKey('confirm-offline-close'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

      await tester.enterText(
        find.byKey(const ValueKey('close-offline-reason')),
        'Đã bù phí giao hàng bằng phiếu riêng',
      );
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect((await outbox.getById('m2'))!.status, 'cancelled');
      expect(
        shop.data.audit.any((row) => row['id'] == 'reconcile-m2'),
        isTrue,
      );
      expect(sent, isEmpty);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('Nhân viên bán hàng không có nút kết thúc đối chiếu (${size.width})', (
      tester,
    ) async {
      shop.actor = const Actor('employee-001', Role.sales);
      await add('m3');
      await outbox.markFailed('m3', 'conflict: khác');
      await open(tester, size, 'm3');

      expect(find.byKey(const ValueKey('close-offline-order')), findsNothing);
      expect(find.byKey(const ValueKey('send-offline-order')), findsNothing);
      expect(find.text('Bỏ giao dịch'), findsNothing);
      expect(find.textContaining('Chỉ chủ cửa hàng'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('Nhân viên gửi đơn vượt tồn: cảnh báo thiếu rồi mới gửi (${size.width})', (
      tester,
    ) async {
      shop.actor = const Actor('employee-001', Role.sales);
      final over = shop.data.product('PR6060VD').available + 25000;
      await add('m5', negativeReason: 'Hàng về mai', area: over);
      await open(tester, size, 'm5');

      await tester.tap(find.byKey(const ValueKey('send-offline-order')));
      await tester.pumpAndSettle();
      expect(find.text('Không đủ tồn kho. Bạn có muốn tiếp tục bán?'), findsOneWidget);
      expect(find.textContaining('thiếu 2,5'), findsOneWidget);
      expect(find.textContaining('Lý do bán vượt tồn: Hàng về mai\n\n'), findsOneWidget);
      expect(sent, isEmpty);
      await tester.tap(find.byKey(const ValueKey('confirm-offline-send')));
      await tester.pumpAndSettle();

      expect(sent, ['m5']);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('Đơn vượt tồn chưa xác minh: gửi lại được, không bỏ, chủ đóng được (${size.width})', (
      tester,
    ) async {
      await add('m4', negativeReason: 'Hàng về mai');
      await outbox.markFailed('m4', 'unverified: x');
      await open(tester, size, 'm4');

      expect(find.byKey(const ValueKey('close-offline-order')), findsNothing);
      expect(find.byKey(const ValueKey('send-offline-order')), findsOneWidget);
      expect(find.text('Bỏ giao dịch'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('abandon-offline-order')));
      await tester.pumpAndSettle();
      final confirm = find.byKey(const ValueKey('confirm-offline-abandon'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('abandon-offline-reason')),
        'Khách đã hủy, hàng chưa giao',
      );
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(OutboxRepository.isAbandoned((await outbox.getById('m4'))!), isTrue);
      expect(shop.data.audit.any((row) => row['id'] == 'abandon-m4'), isTrue);
      expect(sent, isEmpty);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }
}
