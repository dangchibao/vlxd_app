import 'package:excel_community/excel_community.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show ChoiceChip, MaterialApp, Scaffold, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/data/sync/offline_book_operation.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/business_review.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import '../super_admin/super_admin/domain_bridge.dart' show applyCommand;
import 'shop_test.dart' show MemoryRepository;

const owner = Actor('owner', Role.owner);

void supplier(ShopData data, String id, String code, String name) {
  BusinessLedger.saveSupplier(
    data,
    owner,
    id: id,
    supplierId: id,
    expectedEventId: null,
    code: code,
    name: name,
    contact: '',
    phone: '',
    address: '',
    active: true,
  );
}

ShopData purchase({int paid = 30000}) {
  final product = Product(
    id: 'p',
    code: 'GACH',
    name: 'Gạch',
    size: '60×60',
    supplier: 'Tên nhập tay cũ',
    price: 150000,
    ratio: 10000,
  );
  final data = ShopData.empty()
    ..products.add(product)
    ..customers.add({'id': 'kh', 'name': 'Mai', 'phone': '0900000000'});
  supplier(data, 'vendor', 'NCC-A', 'Kho Gạch A');
  void receive() => BusinessLedger.receiveWithSettlement(
    data,
    owner,
    id: 'in',
    productId: 'p',
    quantity: 20000,
    unitCost: 50000,
    receiptDate: DateTime.now(),
    supplierId: 'vendor',
    paid: paid,
    method: 'cash',
    expectedRatio: product.ratio,
    expectedUnit: product.unit,
    expectedSecondaryUnit: product.hasPackConversion
        ? product.secondaryUnit
        : '',
  );
  receive();
  expect(receive, throwsStateError);
  return data;
}

void addEntry(
  ShopData data,
  String id,
  String kind,
  String ref,
  int amount,
  String method,
) => BusinessLedger.add(
  data,
  owner,
  id: id,
  kind: kind,
  ref: ref,
  label: 'Đối chiếu',
  amount: amount,
  method: method,
  note: '',
  date: BusinessLedger.today(),
);

void main() {
  test('sold-out receipt opens one payable using its original supplier and value', () {
    final data = ShopData.empty();
    supplier(data, 'vendor', 'NCC-A', 'Kho Gạch A');
    final product = Product(id: 'p', code: 'P', name: 'Gạch', size: '',
        supplier: 'Kho Gạch A', price: 150000, ratio: 0);
    data.saveProduct(product, owner);
    final profile = BusinessLedger.catalogSupplier(data, product)!;
    BusinessLedger.receiveLinkedStock(data, owner, id: 'manual', productId: 'p',
        supplierId: profile['id'] as String, quantity: 10000, unitCost: 80000,
        receiptDate: DateTime.now());
    data.customers.add({'id':'customer','name':'Khách thử','phone':''});
    data.checkout(requestId: 'sold', lines: [const CartLine('p',10000)],
        customerId: 'customer', paid: 150000, ship: 0, hold: false, actor: owner, paymentMethod: 'cash');
    expect(data.product('p').stock, 0);
    final receipt = data.stockMoves.singleWhere((r) => r['id'] == 'receipt-manual');
    expect(BusinessLedger.payableReceipt(data, receipt).value, 80000);
    void open(String id, int amount) => BusinessLedger.add(data, owner, id: id,
      kind: 'supplierBill', ref: 'receipt-manual', label: 'Kho Gạch A', amount: amount,
      method: 'none', note: '', date: BusinessLedger.today());
    expect(() => open('excess',80001), throwsStateError);
    open('payable',65000);
    expect(BusinessLedger.payableReceipt(data,receipt).blocked,contains('đã có công nợ'));
    expect(() => open('again',65000),throwsStateError);
    expect(accountingDebtRows(data).last[5],65000);
    expect(accountingPurchaseRows(data).last[10],'NCC-A');
    expect(BusinessLedger.fund(data,'cash').outgoing,0);
    expect(BusinessLedger.of(data,'supplierBill').single['supplierId'],'vendor');
  });

  test('auto profile is shared with accounting only when a purchase is recorded', () {
    final data = ShopData.empty()..products.add(Product(id: 'p', code: 'SP1', name: 'Xi măng',
      size: '', supplier: 'Bảo', price: 100000, ratio: 0));
    expect(BusinessLedger.createCatalogSuppliers(data, owner, {'Bảo':'vendor'}), 1);
    expect(BusinessLedger.catalogSupplier(data, data.product('p'))?['code'], 'NCC-001');
    expect(BusinessLedger.of(data, 'supplierBill'), isEmpty);
    expect(BusinessLedger.fund(data, 'cash').outgoing, 0);
    final p = data.product('p');
    BusinessLedger.receiveWithSettlement(data, owner, id: 'purchase', productId: 'p',
      quantity: 50000, unitCost: 80000, receiptDate: DateTime.now(), supplierId: 'vendor',
      paid: 100000, method: 'cash', expectedRatio: p.ratio, expectedUnit: p.unit,
      expectedSecondaryUnit: p.hasPackConversion ? p.secondaryUnit : '');
    expect(data.product('p').stock, 50000);
    expect(accountingPurchaseRows(data).last[10], 'NCC-001');
    expect(accountingDebtRows(data).last[5], 300000);
    expect(BusinessLedger.fund(data, 'cash').outgoing, 100000);
    expect(BusinessLedger.createCatalogSuppliers(data, owner, {'bảo':'duplicate'}), 0);
    expect(BusinessLedger.suppliers(data).length, 1);
  });

  test(
    'receipt → part pay → sale → retry collection → supplier pay → XLSX',
    () {
      final data = purchase();
      final purchaseRow = accountingPurchaseRows(data).last;
      expect(purchaseRow[8], 100000);
      expect(purchaseRow.sublist(10, 14), [
        'NCC-A',
        'Kho Gạch A',
        'receipt-in',
        'Đã liên kết',
      ]);
      expect(accountingDebtRows(data).last[5], 70000);
      expect(BusinessLedger.fund(data, 'cash').outgoing, 30000);

      final order = data.checkout(
        requestId: 'sale',
        lines: [const CartLine('p', 10000)],
        customerId: 'kh',
        paid: 50000,
        ship: 0,
        hold: false,
        actor: owner,
        paymentMethod: 'cash',
      );
      expect(data.product('p').stock, 10000);
      expect(accountingDebtRows(data)[1][5], 100000);
      final collection = OfflineBookOperation(
        type: OfflineBookOperation.payment,
        id: 'collect',
        actorId: owner.id,
        target: order['id'] as String,
        amount: 100000,
        expectedCollected: 50000,
        paymentMethod: 'bank',
      );
      collection.apply(data, owner);
      final reloaded = data.copy();
      collection.apply(reloaded, owner);
      addEntry(reloaded, 'settle', 'supplierPay', 'bill-in', 70000, 'bank');
      expect(
        () => addEntry(
          reloaded,
          'settle',
          'supplierPay',
          'bill-in',
          70000,
          'bank',
        ),
        throwsStateError,
      );
      addEntry(reloaded, 'capital', 'capitalIn', '', 999000, 'cash');
      addEntry(reloaded, 'transfer', 'fundTransfer', '', 5000, 'cash');
      final debts = accountingDebtRows(reloaded);
      expect(debts[1][5], 0);
      expect(debts.last.sublist(8, 13), [
        'Phải trả',
        100000,
        100000,
        'receipt-in',
        'bill-in',
      ]);
      expect(debts.last[5], 0);
      final cash = accountingPaymentRows(reloaded);
      expect(
        cash.where((row) => row[9] == 'salePayment').map((row) => row[4]),
        [50000, 100000],
      );
      expect(
        cash.where((row) => row[9] == 'supplierPay').map((row) => row[4]),
        [-70000, -30000],
      );
      expect(BusinessLedger.fund(reloaded, 'bank').incoming, 105000);
      expect(BusinessLedger.fund(reloaded, 'bank').outgoing, 70000);
      final day = DateTime.parse(BusinessLedger.today());
      final review = BusinessReview.calculate(reloaded, day, day);
      expect(review.rows[1][1], 150000);
      expect(review.rows[2][1], 50000);
      expect(review.rows[8][1], 0);
      expect(review.rows.last[1], 100000);
      final workbook = Excel.createExcel();
      appendAccountingSheet(
        workbook,
        'So_nhap_hang',
        accountingPurchaseRows(reloaded),
      );
      appendAccountingSheet(workbook, 'Cong_no', debts);
      appendAccountingSheet(workbook, 'Thu_chi', cash);
      appendAccountingSheet(workbook, 'Ket_qua', review.rows);
      final sheets = Excel.decodeBytes(workbook.encode()!).tables;
      expect(sheets['So_nhap_hang']!.rows[1][10]!.value.toString(), 'NCC-A');
      expect(sheets['Cong_no']!.rows[2][9]!.value, const IntCellValue(100000));
      expect(sheets['Ket_qua']!.rows[2][1]!.value, const IntCellValue(50000));
      expect(
        sheets['Thu_chi']!.rows.where(
          (row) => row[9]?.value.toString() == 'supplierPay',
        ),
        hasLength(2),
      );
    },
  );

  test(
    'offline stock-only receipt retry never infers a payable or cash payment',
    () {
      final data = purchase();
      final p = data.product('p');
      final operation = OfflineBookOperation(
        type: OfflineBookOperation.receipt,
        id: 'second-in',
        actorId: owner.id,
        target: p.id,
        amount: 10000,
        cost: 50000,
        date: DateTime.now(),
        ratio: p.ratio,
        unit: p.unit,
      );
      operation.apply(data, owner);
      final reloaded = data.copy();
      operation.apply(reloaded, owner);
      expect(reloaded.product('p').stock, 30000);
      expect(accountingPurchaseRows(reloaded).last.sublist(10, 14), [
        null,
        null,
        null,
        'Chưa xác nhận công nợ',
      ]);
      expect(accountingDebtRows(reloaded), hasLength(3));
      expect(BusinessLedger.fund(reloaded, 'cash').outgoing, 30000);
    },
  );

  test('offline linked receipt is idempotent and exports NCC without inventing debt', () {
    final data = purchase();
    final p = data.product('p');
    final command = OfflineBookOperation(
      type: OfflineBookOperation.linkedReceipt,
      id: 'old-stock',
      actorId: owner.id,
      target: p.id,
      amount: 10000,
      cost: 50000,
      date: DateTime.now(),
      ratio: p.ratio,
      unit: p.unit,
      supplierId: 'vendor',
    );
    command.apply(data, owner);
    final reloaded = data.copy();
    command.apply(reloaded, owner);
    expect(accountingPurchaseRows(reloaded).last.sublist(10, 14), [
      'NCC-A',
      'Kho Gạch A',
      'receipt-old-stock',
      'Chỉ ghi kho · Đã liên kết NCC',
    ]);
    expect(BusinessLedger.of(reloaded, 'supplierBill'), hasLength(1));
    expect(BusinessLedger.fund(reloaded, 'cash').outgoing, 30000);
    expect(reloaded.product('p').stock, 30000);
  });

  test('Super Admin protects linked receipts; reassignment and return use the same source', () {
    final data = purchase(paid: 0);
    supplier(data, 'vendor-b', 'NCC-B', 'Kho Gạch B');
    Json command(String type, String id, Json args) => {
      'type': type,
      'id': id,
      'args': args,
      'reason': 'Đối chiếu chứng từ nhập',
    };
    expect(
      () => applyCommand(
        data,
        command('lot.void', 'p', {'lotId': 'LO-in'}),
        owner,
        'void',
      ),
      throwsStateError,
    );
    expect(
      () => applyCommand(
        data,
        command('lot.correct', 'p', {'lotId': 'LO-in', 'cost': 20000}),
        owner,
        'correct',
      ),
      throwsStateError,
    );
    applyCommand(
      data,
      command('business.supplierLink', 'relink', {
        'ref': 'bill-in',
        'label': 'Kho Gạch B',
        'amount': 0,
        'method': 'none',
        'note': '',
        'supplierId': 'vendor-b',
        'date': BusinessLedger.today(),
      }),
      owner,
      'relink',
    );
    expect(accountingPurchaseRows(data).last[10], 'NCC-B');
    expect(accountingDebtRows(data).last[1], 'Kho Gạch B');
    addEntry(data, 'payout', 'supplierPay', 'bill-in', 80000, 'cash');
    BusinessLedger.returnSupplier(
      data,
      owner,
      id: 'return',
      billId: 'bill-in',
      quantity: 10000,
      credit: 20000,
      refund: 30000,
      method: 'cash',
      reason: 'Trả gạch theo lô',
      date: BusinessLedger.today(),
      expectedValue: 50000,
    );
    final row = accountingDebtRows(data).last;
    expect(row[5], 0);
    expect(row[13], 20000);
    expect(accountingPurchaseRows(data).last[14], 1);
    expect(data.product('p').stock, 10000);
    expect(BusinessLedger.fund(data, 'cash').incoming, 30000);
    expect(
      BusinessLedger.canChangeBillSupplier(
        data,
        BusinessLedger.of(data, 'supplierBill').single,
      ),
      isFalse,
    );
    expect(accountingPurchaseRows(ShopData.empty()), hasLength(1));
  });

  test('customer return in Super Admin restores stock and refunds the declared fund only', () {
    final data = purchase(paid: 0);
    final order = data.checkout(
      requestId: 'to-return',
      lines: [const CartLine('p', 10000)],
      customerId: 'kh',
      paid: 50000,
      ship: 0,
      hold: false,
      actor: owner,
      paymentMethod: 'cash',
    );
    applyCommand(
      data,
      {
        'type': 'order.cancel',
        'id': order['id'],
        'reason': 'Khách đã trả hàng đúng lô',
        'args': {'cashReturned': true, 'refundMethod': 'Chuyển khoản'},
      },
      owner,
      'return-sale',
    );
    expect(data.product('p').stock, 20000);
    expect(accountingDebtRows(data)[1][5], 0);
    expect(accountingDebtRows(data).last[5], 100000);
    expect(BusinessLedger.fund(data, 'cash').outgoing, 0);
    expect(BusinessLedger.fund(data, 'bank').outgoing, 50000);
    final refund = accountingPaymentRows(data)
        .singleWhere((row) => row[9] == 'saleRefund');
    expect(refund[4], -50000);
    expect(refund[8], 'bank');
    final day = DateTime.parse(BusinessLedger.today());
    final report = BusinessReview.calculate(data, day, day);
    expect(report.rows[1][1], 0);
    expect(report.rows[2][1], 0);
    expect(report.rows.last[1], isNull);
  });

  for (final width in [320.0, 390.0, 430.0, 768.0, 1440.0]) {
    testWidgets('Sổ nhập hiển thị nhà cung cấp tại $width px', (tester) async {
      Get.testMode = true;
      addTearDown(() => Get.reset());
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = Size(width, 980);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Get.put(ShopController(MemoryRepository(), purchase()))
          .enterDemo(Role.owner);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: AccountingPage())),
      );
      await tester.pumpAndSettle();
      final tab = find.text('Sổ nhập hàng').first;
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(find.text('NCC-A · Kho Gạch A'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final debt = find.text('Công nợ').first;
      await tester.ensureVisible(debt);
      await tester.tap(debt);
      await tester.pumpAndSettle();
      expect(find.text('Còn phải trả: ${money(70000)}'), findsOneWidget);
      final payable = find.widgetWithText(ChoiceChip, 'Phải trả');
      await tester.ensureVisible(payable);
      await tester.tap(payable);
      await tester.pumpAndSettle();
      expect(find.textContaining('Còn phải thu:'), findsNothing);
      expect(find.text('Còn phải trả: ${money(70000)}'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
