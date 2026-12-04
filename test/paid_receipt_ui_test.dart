import 'package:drift/native.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/data/local/app_database.dart';
import 'package:vlxd_app/data/sync/firebase_request_verifier.dart';
import 'package:vlxd_app/data/sync/manual_outbox.dart';
import 'package:vlxd_app/data/sync/offline_book_operation.dart';
import 'package:vlxd_app/data/sync/outbox_reconciler.dart';
import 'package:vlxd_app/data/sync/outbox_repository.dart';
import 'package:vlxd_app/data/sync/sync_engine.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'paid_receipt_unverified_test.dart' show ReceiptNet, ReceiptServer;
import 'v91_initial_stock_test.dart' show receiptPayment, tapVisible, type;

const _product = 'PR6060VD';

/// The receipt dialog and the sync page in a build that never sends on its own.
void main() {
  late AppDatabase db;
  late OutboxRepository outbox;
  late ReceiptServer server;
  late ShopController shop;

  setUp(() {
    Get.testMode = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    outbox = Get.put(OutboxRepository(db));
    server = ReceiptServer();
    server.state.product(_product).supplier = 'NCC thử N4';
    shop = Get.put(ShopController(server, server.state.copy()))
      ..attachCheckoutOutbox(outbox)
      ..actor = const Actor('employee-001', Role.owner);
    final reconciler = Get.put(
      OutboxReconciler(
        outbox: outbox,
        verifyRequest: (_) async => const RequestVerification(
          status: RequestVerificationStatus.uncertain,
        ),
        verifyBook: server.verifyBook,
      ),
    );
    Get.put(
      ManualOutbox(
        shop: shop,
        outbox: outbox,
        reconciler: reconciler,
        engine: SyncEngine(
          outbox: outbox,
          dispatcher: (row) async {
            await server.transact(
              OfflineBookOperation.decode(row).apply,
              shop.actor!,
            );
          },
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

  Future<void> mount(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  receiveStock(context, shop.data.product(_product)),
              child: const Text('Mở Kho'),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> buy(WidgetTester tester) async {
    final product = shop.data.product(_product);
    await tapVisible(tester, find.text('Mở Kho'));
    await type(tester, 'Số lượng (${product.packUnit})', '3');
    await type(tester, 'Giá nhập (đ/${product.packUnit})', '70000');
    await tapVisible(tester, receiptPayment());
    await tester.tap(find.text('Mua mới · Ghi nợ toàn bộ').last);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Nhập hàng'));
  }

  Future<PendingOperation> record() async =>
      (await db.select(db.pendingOperations).get()).single;

  Future<void> openRecord(WidgetTester tester) async {
    final row = await record();
    await tapVisible(tester, find.byKey(ValueKey('offline-receipt-${row.id}')));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 8));
  }

  int bills() => BusinessLedger.of(server.state, 'supplierBill').length;

  for (final size in const [Size(1100, 900), Size(390, 844)]) {
    testWidgets('Mất phản hồi: đóng phiếu, không nhập lại, kiểm tra được (${size.width})', (
      tester,
    ) async {
      await mount(tester, size);
      server.net = ReceiptNet.appliedNoReply;
      await buy(tester);
      server.net = ReceiptNet.ok;

      expect(find.text('Nhập hàng theo lô'), findsNothing);
      expect(find.textContaining('chưa xác minh'), findsWidgets);
      expect(bills(), 1);
      await tapVisible(tester, find.text('Đóng'));

      // Mở lại hộp thoại: có cảnh báo, và nhập mã mới bị chặn.
      await buy(tester);
      expect(find.textContaining('Máy này còn giao dịch chưa xác nhận'), findsOneWidget);
      expect(find.textContaining('Chưa lưu. Thiết bị đang có'), findsOneWidget);
      expect(server.calls, 1);
      expect(bills(), 1);

      await tapVisible(tester, find.byKey(const ValueKey('receipt-open-sync-status')));
      await openRecord(tester);
      expect(find.textContaining('Còn nợ nhà cung cấp'), findsOneWidget);
      expect(find.text('Nhà cung cấp: NCC thử N4'), findsOneWidget);
      expect(find.textContaining('CHƯA XÁC MINH'), findsOneWidget);
      expect(find.text('Bỏ giao dịch'), findsNothing);
      await tapVisible(tester, find.byKey(const ValueKey('check-offline-receipt')));

      expect((await record()).status, 'synced');
      expect(find.byKey(const ValueKey('check-offline-receipt')), findsNothing);
      expect(server.calls, 1);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('Máy chủ chưa ghi: xác nhận rồi mới gửi lại một lần (${size.width})', (
      tester,
    ) async {
      await mount(tester, size);
      server.net = ReceiptNet.lostNoReply;
      await buy(tester);
      server.net = ReceiptNet.ok;
      await tapVisible(tester, find.byKey(const ValueKey('open-sync-status')));
      await openRecord(tester);

      await tapVisible(tester, find.byKey(const ValueKey('send-offline-receipt')));
      expect(find.textContaining('giữ mã, ngày nhập'), findsOneWidget);
      expect(find.textContaining('kiểm kho'), findsOneWidget);
      expect(bills(), 0);
      await tapVisible(tester, find.byKey(const ValueKey('confirm-offline-send')));

      expect((await record()).status, 'synced');
      expect(bills(), 1);
      expect(server.calls, 2);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('Chủ khóa mã phiếu, bắt buộc lý do (${size.width})', (tester) async {
      await mount(tester, size);
      server.net = ReceiptNet.lostNoReply;
      await buy(tester);
      server.net = ReceiptNet.ok;
      await tapVisible(tester, find.byKey(const ValueKey('open-sync-status')));
      await openRecord(tester);

      await tapVisible(tester, find.byKey(const ValueKey('lock-offline-receipt')));
      final confirm = find.byKey(const ValueKey('confirm-offline-lock'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('lock-offline-reason')),
        'Hàng không về, hủy phiếu',
      );
      await tester.pump();
      await tapVisible(tester, confirm);

      expect(OutboxRepository.isLocked(await record()), isTrue);
      expect(bills(), 0);
      expect(server.state.audit.first['operationType'], OfflineBookOperation.lockedReceipt);
      await tapVisible(tester, find.byKey(const ValueKey('offline-filter-cancelled')));
      expect(find.textContaining('Đã khóa mã và đóng'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('Tài khoản mất quyền chủ chỉ kiểm tra, không khóa (${size.width})', (
      tester,
    ) async {
      await mount(tester, size);
      server.net = ReceiptNet.lostNoReply;
      await buy(tester);
      server.net = ReceiptNet.ok;
      shop.actor = const Actor('employee-001', Role.sales);
      await tapVisible(tester, find.byKey(const ValueKey('open-sync-status')));
      await openRecord(tester);

      expect(find.byKey(const ValueKey('lock-offline-receipt')), findsNothing);
      expect(find.text('Chỉ chủ cửa hàng được khóa mã phiếu.'), findsOneWidget);
      expect(find.byKey(const ValueKey('check-offline-receipt')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }
}
