import 'dart:convert';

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
import 'package:vlxd_app/data/sync/sync_failure.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/money_entry.dart';
import 'package:vlxd_app/domain/purchase_history.dart';
import 'package:vlxd_app/domain/return_slip.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'paid_receipt_unverified_test.dart' show ReceiptNet, ReceiptServer;
import 'v91_initial_stock_test.dart' show tapVisible, type;

const _owner = Actor('employee-001', Role.owner);
const _sales = Actor('employee-001', Role.sales);
const _product = 'PR6060VD';
const _supplier = 'ncc-n4';
const _bill = 'bill-seed';
const _lot = 'LO-seed';

void _fund(
  ShopData d,
  String id, {
  String kind = 'fundOpen',
  String method = 'cash',
}) => BusinessLedger.add(
  d,
  _owner,
  id: id,
  kind: kind,
  ref: '',
  label: 'Mốc',
  amount: 5000000,
  method: method,
  note: 'mốc thử',
  date: BusinessLedger.today(),
);

/// A supplier receipt of 3 units at 100 000, 300 000 of it already paid when
/// [paid]; and a fully paid sale of 3 units to a known customer.
void _seed(ShopData d, {int paid = 100000}) {
  _fund(d, 'mo-cash');
  final p = d.product(_product);
  BusinessLedger.receiveWithSettlement(
    d,
    _owner,
    id: 'seed',
    productId: _product,
    quantity: 30000,
    unitCost: 100000,
    receiptDate: DateTime.now(),
    supplierId: _supplier,
    paid: paid,
    method: 'cash',
    expectedRatio: p.ratio,
    expectedUnit: p.unit,
    expectedSecondaryUnit: p.hasPackConversion ? p.secondaryUnit : '',
  );
  d.customers.add({'id': 'khach', 'name': 'Khách thử', 'phone': ''});
  final lines = [CartLine(p.id, 30000)];
  d.checkout(
    requestId: 'sale',
    lines: lines,
    customerId: 'khach',
    paid: cartSubtotal(d, lines),
    paymentMethod: 'cash',
    ship: 0,
    hold: false,
    actor: _owner,
  );
}

typedef _Build = OfflineBookOperation Function(
  ShopData d, {
  String id,
  String? date,
});

String _orderId(ShopData d) => d.orders.single['id'] as String;

OfflineBookOperation _supplierSlip(
  ShopData d, {
  String id = 'tra-1',
  int refund = 50000,
  String? date,
}) {
  final value = BusinessLedger.supplierReturnPreview(d, _bill, 10000).value;
  return OfflineBookOperation.returnSlip(
    id: id,
    actorId: _owner.id,
    adminEpoch: d.adminEpoch,
    slip: ReturnSlip.supplierReturn(
      d,
      billId: _bill,
      quantity: 10000,
      credit: value - refund,
      refund: refund,
      method: 'cash',
      reason: 'hàng lỗi thử',
      date: date ?? BusinessLedger.today(),
    ),
  );
}

OfflineBookOperation _partialSlip(
  ShopData d, {
  String id = 'tra-1',
  String? date,
}) => OfflineBookOperation.returnSlip(
  id: id,
  actorId: _owner.id,
  adminEpoch: d.adminEpoch,
  slip: ReturnSlip.partialReturn(
    d,
    orderId: _orderId(d),
    lineIndex: 0,
    quantity: 10000,
    method: 'cash',
    reason: 'khách trả thử',
    date: date ?? BusinessLedger.today(),
  ),
);

/// Everything a return may change, as the server holds it.
String _books(ShopData d) {
  final o = d.orders.single;
  final book = d.customerBook('khach');
  return jsonEncode([
    d.businessEntries.length,
    d.stockMoves.length,
    d.product(_product).lots.map((l) => l['area']).toList(),
    o['total'],
    o['refund'] ?? 0,
    book.receivable,
    book.received,
    BusinessLedger.supplierDue(
      d,
      d.businessEntries.firstWhere((r) => r['id'] == _bill),
    ),
    BusinessLedger.fund(d, 'cash').subtotal,
    d.audit.where((r) => r['refundVoucher'] != null).length,
  ]);
}

PendingOperation _row(OfflineBookOperation command) => PendingOperation(
  id: command.id,
  operationType: command.type,
  payloadJson: command.encode(),
  status: 'failed',
  attempts: 1,
  createdAt: DateTime.now(),
);

Matcher _refused(String part) => throwsA(
  isA<StateError>().having((e) => e.message, 'message', contains(part)),
);

void main() {
  late AppDatabase db;
  late OutboxRepository outbox;
  late ReceiptServer server;
  late ShopController c;
  final extra = <AppDatabase>[];

  ShopController open({Actor actor = _owner, OutboxRepository? store}) =>
      ShopController(server, server.state.copy())
        ..attachCheckoutOutbox(store ?? outbox)
        ..actor = actor;

  void boot() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    outbox = OutboxRepository(db);
    server = ReceiptServer();
    _seed(server.state);
    c = open();
  }

  tearDown(() async {
    Get.reset();
    await db.close();
    for (final other in extra) {
      await other.close();
    }
    extra.clear();
  });

  ManualOutbox manual() => ManualOutbox(
    shop: c,
    outbox: outbox,
    reconciler: OutboxReconciler(
      outbox: outbox,
      verifyRequest: (_) async => const RequestVerification(
        status: RequestVerificationStatus.uncertain,
      ),
      verifyBook: server.verifyBook,
    ),
    engine: SyncEngine(
      outbox: outbox,
      dispatcher: (row) async {
        final command = OfflineBookOperation.decode(row);
        try {
          await server.transact(
            (data, actor) => command.apply(data, actor, fromOutbox: true),
            c.actor!,
          );
        } on StateError catch (error) {
          throw SyncFailure(SyncFailureKind.permanent, error.message);
        }
      },
    ),
    currentUid: () => c.actor?.id,
    readServerActor: (_) async => c.actor!,
  );

  Future<void> send(OfflineBookOperation command) =>
      command.type == OfflineBookOperation.supplierReturn
      ? c.submitSupplierReturn(command)
      : c.submitPartialReturn(command);

  Future<void> lose(OfflineBookOperation command, ReceiptNet net) async {
    server.net = net;
    await expectLater(send(command), throwsA(isA<ReturnUnverified>()));
    server.net = ReceiptNet.ok;
  }

  for (final (name, build) in <(String, _Build)>[
    ('trả NCC', _supplierSlip),
    ('trả một phần', _partialSlip),
  ]) {
    group(name, () {
      setUp(boot);

      test('ghi đúng một lần kèm dấu; áp lại không đổi; đọc lại được', () {
        final d = server.state.copy();
        final command = build(d);
        final before = _books(d);

        command.apply(d, _owner);
        final once = _books(d);
        command.apply(d, _owner, fromOutbox: true);

        expect(once, isNot(before));
        expect(_books(d), once);
        expect(d.audit.first['id'], command.markerId);
        expect(
          OfflineBookOperation.decode(_row(command)).encode(),
          command.encode(),
        );
        expect(
          () => command.lock(d, _owner, 'Khóa sau khi đã ghi'),
          _refused('Máy chủ đã ghi phiếu trả'),
        );
      });

      test('nhân viên không ghi, không khóa; khóa rồi thì không ghi được', () {
        final d = server.state.copy();
        final command = build(d);
        final before = _books(d);

        expect(() => command.apply(d, _sales), throwsStateError);
        expect(
          () => command.lock(d, _sales, 'Không được phép làm việc này'),
          throwsStateError,
        );
        command.lock(d, _owner, 'Lập nhầm, không trả nữa');

        expect(_books(d), before);
        expect(() => command.apply(d, _owner), _refused('đã được khóa'));
      });

      test('mất phản hồi: giữ bản, không lập lại, Kiểm tra xác nhận', () async {
        final command = build(c.data);
        await lose(command, ReceiptNet.appliedNoReply);
        final once = _books(server.state);

        expect((await outbox.getById(command.id))!.status, 'failed');
        c.data = server.state.copy();
        await expectLater(send(build(c.data, id: 'tra-2')), throwsStateError);
        expect(await manual().check(command.id), contains('Đã xác nhận'));
        expect((await outbox.getById(command.id))!.status, 'synced');
        expect(_books(server.state), once);
      });

      test(
        'máy chủ chưa nhận: gửi lại ghi đúng một lần, giữ ngày gốc',
        () async {
          final command = build(c.data, date: '2026-01-02');
          await lose(command, ReceiptNet.lostNoReply);

          expect(await manual().send(command.id), contains('Đã gửi'));

          final entry = server.state.businessEntries.firstWhere(
            (r) => r['id'] == command.id,
          );
          expect(entry['date'], '2026-01-02');
          expect(
            server.state.audit
                .where((r) => r['refundVoucher'] != null)
                .every(
                  (r) => (r['refundVoucher'] as Map)['date'] == '2026-01-02',
                ),
            isTrue,
          );
          expect(
            server.state.businessEntries.where((r) => r['id'] == command.id),
            hasLength(1),
          );
        },
      );

      test('khóa mã: yêu cầu đến muộn bị từ chối, sổ không đổi', () async {
        final command = build(c.data);
        await lose(command, ReceiptNet.lostNoReply);
        final before = _books(server.state);

        expect(
          await manual().lockReceipt(command.id, 'Không trả nữa, khóa mã'),
          contains('Đã khóa mã phiếu trả'),
        );
        expect(
          () => command.apply(server.state.copy(), _owner),
          _refused('đã được khóa'),
        );
        expect(_books(server.state), before);
        expect((await outbox.getById(command.id))!.status, 'cancelled');
      });
    });
  }

  group('điều kiện: dữ liệu đổi sau khi lập thì không ghi', () {
    setUp(boot);

    void refusedAfter(
      OfflineBookOperation Function(ShopData d) build,
      void Function(ShopData d) change,
      String part,
    ) {
      final basis = server.state.copy();
      final command = build(basis);
      final now = basis.copy();
      change(now);
      final before = _books(now);
      expect(() => command.apply(now, _owner), _refused(part));
      expect(
        () => command.apply(now, _owner, fromOutbox: true),
        _refused(part),
      );
      expect(_books(now), before);
    }

    void count(ShopData d, [String id = _lot]) {
      final lot = d.product(_product).lots.firstWhere((l) => l['id'] == id);
      BusinessLedger.count(
        d,
        _owner,
        id: 'kiem-1',
        productId: _product,
        lotId: id,
        actual: (lot['area'] as int) + 10000,
        expected: lot['area'] as int,
        reason: 'kiểm kê thử',
        damage: false,
      );
    }

    test('trả NCC: lượt trả khác, trả tiền, kiểm lô, đặt lại quỹ', () {
      refusedAfter(
        _supplierSlip,
        (d) => _supplierSlip(d, id: 'may-khac').apply(d, _owner),
        'lượt trả khác',
      );
      refusedAfter(
        _supplierSlip,
        (d) => BusinessLedger.add(
          d,
          _owner,
          id: 'tra-tien',
          kind: 'supplierPay',
          ref: _bill,
          label: 'NCC',
          amount: 10000,
          method: 'cash',
          note: '',
          date: BusinessLedger.today(),
        ),
        'Công nợ hoặc tiền đã trả',
      );
      refusedAfter(_supplierSlip, count, 'kiểm kê');
      refusedAfter(
        _supplierSlip,
        (d) => _fund(d, 'dem-lai', kind: 'fundClose'),
        'Quỹ đã được',
      );
    });

    test('trả NCC không nhận tiền: kiểm quỹ không cản', () {
      final basis = server.state.copy();
      final command = _supplierSlip(basis, refund: 0);
      final now = basis.copy();
      _fund(now, 'dem-lai', kind: 'fundClose');
      command.apply(now, _owner);
      expect(now.businessEntries.first['id'], isNotNull);
      expect(now.stockMoves.any((r) => r['id'] == command.id), isTrue);
    });

    test('trả một phần: đơn đổi, kiểm lô, chỉnh nợ khách, đặt lại quỹ', () {
      refusedAfter(
        _partialSlip,
        (d) => _partialSlip(d, id: 'may-khac').apply(d, _owner),
        'Đơn đã thay đổi',
      );
      // The sale took its stock from an older lot than the seeded receipt.
      refusedAfter(
        _partialSlip,
        (d) =>
            count(d, '${d.orders.single['lines'][0]['allocations'][0]['lot']}'),
        'kiểm kê',
      );
      refusedAfter(
        _partialSlip,
        (d) =>
            d.customers.firstWhere((r) => r['id'] == 'khach')['ledgerVersion'] =
                1,
        'chỉnh tay',
      );
      refusedAfter(
        _partialSlip,
        (d) => _fund(d, 'dem-lai', kind: 'fundClose'),
        'Quỹ đã được',
      );
    });

    test('thứ tự khóa của đơn khác nhau không bị coi là đã đổi', () {
      final basis = server.state.copy();
      final command = _partialSlip(basis);
      final now = basis.copy();
      final order = now.orders.single;
      final reversed = Json.fromEntries(order.entries.toList().reversed);
      order
        ..clear()
        ..addAll(reversed);
      command.apply(now, _owner);
      expect(now.orders.single['lastPartialReturnId'], command.id);
    });
  });

  group('khóa thao tác trên máy', () {
    setUp(boot);

    test('phiếu trả một phần chưa rõ chặn trả toàn bộ cùng đơn, không chặn đơn khác', () async {
      final command = _partialSlip(c.data);
      await lose(command, ReceiptNet.lostNoReply);

      await expectLater(
        c.requireNoPendingReturn(_orderId(server.state)),
        _refused('còn phiếu trả chưa xác minh'),
      );
      await c.requireNoPendingReturn('don-khac');
      // Trả NCC vẫn chờ mọi bản chưa xử lý như trước.
      await expectLater(
        c.submitSupplierReturn(_supplierSlip(c.data, id: 'tra-ncc')),
        throwsStateError,
      );
    });

    test(
      'phiếu trả chưa rõ chặn chứng từ tiền cùng NCC và mốc quỹ hoàn',
      () async {
        await lose(_supplierSlip(c.data), ReceiptNet.lostNoReply);
        final rows = (await outbox.unsettledOperations());
        MoneyEntry money(String kind, String ref) => MoneyEntry.capture(
          c.data,
          kind: kind,
          ref: ref,
          label: 'x',
          amount: 1000,
          method: 'cash',
          note: '',
          date: BusinessLedger.today(),
        );
        expect(
          OfflineBookOperation.moneyBlock(money('supplierPay', _bill), rows),
          contains('cùng nhóm'),
        );
        expect(
          OfflineBookOperation.moneyBlock(money('fundOpen', ''), rows),
          contains('Quỹ này'),
        );
        expect(
          OfflineBookOperation.moneyBlock(money('expense', ''), rows),
          isNull,
        );
      },
    );
  });

  group(
    'hộp thoại: mất phản hồi thì đóng, báo chưa xác minh, không ghi lại',
    () {
      void screen(WidgetTester tester) {
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }

      Future<void> start(WidgetTester tester, Widget home) async {
        Get.testMode = true;
        Get.put(outbox);
        Get.put(c);
        await tester.pumpWidget(GetMaterialApp(home: Scaffold(body: home)));
        await tester.pumpAndSettle();
      }

      Future<void> finish(WidgetTester tester) async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }

      testWidgets('trả hàng nhà cung cấp', (tester) async {
        screen(tester);
        await tester.runAsync(() async => boot());
        await start(
          tester,
          SingleChildScrollView(
            child: GetBuilder<ShopController>(
              builder: (c) => BusinessLedgerPanel(
                controller: c,
                section: BusinessLedgerSection.supplier,
              ),
            ),
          ),
        );
        await tapVisible(tester, find.text('NCC thử N4').first);
        await tapVisible(tester, find.byTooltip('Thao tác chứng từ').first);
        await tapVisible(tester, find.text('Trả hàng theo lô'));
        await type(
          tester,
          'Số lượng trả (${server.state.product(_product).unit})',
          '1',
        );
        await type(tester, 'Lý do trả hàng', 'hàng lỗi thử');
        server.net = ReceiptNet.appliedNoReply;
        await tapVisible(tester, find.text('Lưu phiếu trả'));

        expect(find.text('Phiếu trả chưa xác minh'), findsOneWidget);
        expect(find.text('Lưu phiếu trả'), findsNothing);
        expect(find.textContaining('Chưa lưu'), findsNothing);
        expect(BusinessLedger.of(server.state, 'supplierReturn'), hasLength(1));
        await finish(tester);
      });

      testWidgets('khách trả một phần', (tester) async {
        screen(tester);
        await tester.runAsync(() async => boot());
        await start(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  partialReturnDialog(context, c.data.orders.single),
              child: const Text('Mở trả'),
            ),
          ),
        );
        await tapVisible(tester, find.text('Mở trả'));
        await type(tester, 'Số lượng trả theo đơn vị cơ sở', '1');
        await type(tester, 'Lý do', 'khách trả thử');
        await tapVisible(tester, find.text('Đã thực sự hoàn tiền'));
        server.net = ReceiptNet.appliedNoReply;
        await tapVisible(tester, find.text('Xác nhận trả'));

        expect(find.text('Phiếu trả chưa xác minh'), findsOneWidget);
        expect(find.text('Xác nhận trả'), findsNothing);
        expect(find.textContaining('Chưa lưu'), findsNothing);
        expect(BusinessLedger.of(server.state, 'partialReturn'), hasLength(1));
        await finish(tester);
      });
    },
  );
}
