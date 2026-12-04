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
import 'v91_initial_stock_test.dart' show tapVisible, type;

/// The shared ledger dialog and the sync page in a build that never sends on
/// its own.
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
    final p = server.state.product('PR6060VD');
    BusinessLedger.receiveWithSettlement(
      server.state,
      const Actor('employee-001', Role.owner),
      id: 'nhap-no',
      productId: p.id,
      quantity: 14400,
      unitCost: 100000,
      receiptDate: DateTime.now(),
      supplierId: 'ncc-n4',
      paid: 0,
      method: 'cash',
      paymentDate: BusinessLedger.today(),
      expectedRatio: p.ratio,
      expectedUnit: p.unit,
      expectedSecondaryUnit: p.hasPackConversion ? p.secondaryUnit : '',
    );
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
            final command = OfflineBookOperation.decode(row);
            await server.transact(
              (data, actor) => command.apply(data, actor, fromOutbox: true),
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

  Future<void> mount(
    WidgetTester tester,
    Size size,
    BusinessLedgerSection section,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BusinessLedgerPanel(controller: shop, section: section),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> spend(WidgetTester tester) async {
    await tapVisible(tester, find.text('Ghi chi phí').first);
    await type(tester, 'Nội dung', 'Tiền điện kho');
    await type(tester, 'Số tiền', '120000');
    await tapVisible(tester, find.text('Lưu chi phí'));
  }

  Future<PendingOperation> record() async =>
      (await db.select(db.pendingOperations).get()).single;

  Future<void> openRecord(WidgetTester tester) async {
    final row = await record();
    await tapVisible(tester, find.byKey(ValueKey('offline-money-${row.id}')));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 8));
  }

  int count(String kind) => BusinessLedger.of(server.state, kind).length;

  for (final size in const [Size(1100, 900), Size(390, 844)]) {
    testWidgets(
      'Chi phí mất phản hồi: đóng chứng từ, không lập lại, kiểm tra được (${size.width})',
      (tester) async {
        await mount(tester, size, BusinessLedgerSection.cash);
        server.net = ReceiptNet.appliedNoReply;
        await spend(tester);
        server.net = ReceiptNet.ok;

        expect(find.text('Chứng từ chưa xác minh'), findsOneWidget);
        expect(find.textContaining('có thể đã lưu'), findsOneWidget);
        expect(find.textContaining('Chưa lưu'), findsNothing);
        expect(find.text('Lưu chi phí'), findsNothing);
        expect(count('expense'), 1);
        await tapVisible(tester, find.text('Đóng'));

        // Mở lại chứng từ: có cảnh báo, và lập mã mới bị chặn.
        await spend(tester);
        expect(
          find.textContaining('Máy này còn chứng từ tiền chưa xác minh'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Chưa lưu. Máy này còn chứng từ cùng nhóm'),
          findsOneWidget,
        );
        expect(server.calls, 1);
        expect(count('expense'), 1);

        await tapVisible(
          tester,
          find.byKey(const ValueKey('money-open-sync-status')),
        );
        await openRecord(tester);
        expect(find.textContaining('CHƯA XÁC MINH'), findsOneWidget);
        expect(find.text('Nội dung: Tiền điện kho'), findsOneWidget);
        expect(find.textContaining('Số tiền: 120.000'), findsOneWidget);
        expect(find.text('Quỹ: Tiền mặt'), findsOneWidget);
        expect(find.text('Bỏ giao dịch'), findsNothing);
        await tapVisible(
          tester,
          find.byKey(const ValueKey('check-offline-receipt')),
        );

        expect((await record()).status, 'synced');
        expect(server.calls, 1);
        expect(count('expense'), 1);
        expect(tester.takeException(), isNull);
        await close(tester);
      },
    );

    testWidgets(
      'Trả NCC máy chủ chưa ghi: xác nhận rồi gửi lại một lần (${size.width})',
      (tester) async {
        await mount(tester, size, BusinessLedgerSection.supplier);
        server.net = ReceiptNet.lostNoReply;
        await tapVisible(tester, find.text('NCC thử N4').first);
        await tapVisible(tester, find.text('Trả nhà cung cấp').first);
        await type(tester, 'Số tiền', '20000');
        await tapVisible(tester, find.text('Lưu'));
        server.net = ReceiptNet.ok;
        expect(find.text('Chứng từ chưa xác minh'), findsOneWidget);
        expect(count('supplierPay'), 0);

        await tapVisible(
          tester,
          find.byKey(const ValueKey('open-sync-status')),
        );
        await openRecord(tester);
        expect(
          find.textContaining('Còn phải trả lúc lập: 144.000'),
          findsOneWidget,
        );
        await tapVisible(
          tester,
          find.byKey(const ValueKey('send-offline-receipt')),
        );
        expect(
          find.textContaining('giữ mã, số tiền, quỹ và ngày'),
          findsOneWidget,
        );
        expect(count('supplierPay'), 0);
        await tapVisible(
          tester,
          find.byKey(const ValueKey('confirm-offline-send')),
        );

        expect((await record()).status, 'synced');
        expect(count('supplierPay'), 1);
        expect(server.calls, 2);
        expect(tester.takeException(), isNull);
        await close(tester);
      },
    );

    testWidgets(
      'Đặt số dư treo: không có nút gửi lại, chủ khóa mã kèm lý do (${size.width})',
      (tester) async {
        await mount(tester, size, BusinessLedgerSection.cash);
        server.net = ReceiptNet.lostNoReply;
        await tapVisible(tester, find.text('Thiết lập số dư').first);
        await type(tester, 'Số dư thực tế xác nhận', '500000');
        await tapVisible(tester, find.text('Lưu'));
        server.net = ReceiptNet.ok;
        await tapVisible(
          tester,
          find.byKey(const ValueKey('open-sync-status')),
        );
        await openRecord(tester);

        expect(find.textContaining('loại này không gửi lại'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('send-offline-receipt')),
          findsNothing,
        );
        expect(find.text('Bỏ giao dịch'), findsNothing);
        await tapVisible(
          tester,
          find.byKey(const ValueKey('lock-offline-receipt')),
        );
        final confirm = find.byKey(const ValueKey('confirm-offline-lock'));
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        expect(
          find.textContaining('không đổi quỹ, công nợ hay lương'),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const ValueKey('lock-offline-reason')),
          'Đếm lại tiền, lập mới',
        );
        await tester.pump();
        await tapVisible(tester, confirm);

        expect(OutboxRepository.isLocked(await record()), isTrue);
        expect(count('fundOpen'), 0);
        expect(
          server.state.audit.first['operationType'],
          OfflineBookOperation.lockedMoney,
        );
        await tapVisible(
          tester,
          find.byKey(const ValueKey('offline-filter-cancelled')),
        );
        expect(find.textContaining('Đã khóa mã và đóng'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await close(tester);
      },
    );

    testWidgets('Mất quyền chủ: chỉ kiểm tra, không khóa (${size.width})', (
      tester,
    ) async {
      await mount(tester, size, BusinessLedgerSection.cash);
      server.net = ReceiptNet.lostNoReply;
      await spend(tester);
      server.net = ReceiptNet.ok;
      shop.actor = const Actor('employee-001', Role.sales);
      await tapVisible(tester, find.byKey(const ValueKey('open-sync-status')));
      await openRecord(tester);

      expect(find.byKey(const ValueKey('lock-offline-receipt')), findsNothing);
      expect(
        find.text('Chỉ chủ cửa hàng được khóa mã chứng từ.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('check-offline-receipt')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }
}
