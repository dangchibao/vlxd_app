// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/business_review.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'shop_test.dart' show MemoryRepository;

ShopData _fixture() {
  final data = ShopData.sample();
  const actor = Actor('owner', Role.owner);
  final product = data.product('PR6060VD');
  BusinessLedger.saveSupplier(data, actor,
    id: 'layout-vendor', supplierId: 'layout-vendor', expectedEventId: null,
    name: 'Nhà cung cấp thử bố cục', contact: '', phone: '', address: '',
    active: true);
  BusinessLedger.receiveWithSettlement(data, actor,
    id: 'layout-receipt', productId: product.id, quantity: 14400,
    unitCost: 100000, receiptDate: DateTime.now(), paid: 0, method: 'none',
    expectedRatio: product.ratio, expectedUnit: product.unit,
    expectedSecondaryUnit: product.hasPackConversion ? product.secondaryUnit : '',
    supplierId: 'layout-vendor');
  data.checkout(requestId: 'layout-sale', lines: [const CartLine('PR6060VD', 14400)],
    customerId: 'KH001', paid: 100000, ship: 0, hold: false, actor: actor,
    paymentMethod: 'cash');
  BusinessLedger.add(data, actor, id: 'layout-expense', kind: 'expense',
    ref: '', label: 'Chi phí thử bố cục', amount: 25000, method: 'cash',
    note: 'Thử giao diện', date: BusinessLedger.today());
  return data;
}

Future<ShopController> _mount(WidgetTester tester, double width, double scale) async {
  Get.testMode = true;
  addTearDown(() => Get.reset());
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = Size(width, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final controller = Get.put(ShopController(MemoryRepository(), _fixture()))
    ..enterDemo(Role.owner);
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: const Scaffold(body: AccountingPage()),
  ));
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _open(WidgetTester tester, String name) async {
  final chip = find.widgetWithText(ChoiceChip, name);
  await tester.ensureVisible(chip);
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

void _fillsContent(WidgetTester tester, Finder table) {
  final content = find.byKey(const ValueKey('ledger-content'));
  expect(content, findsOneWidget);
  expect(table, findsWidgets);
  final area = tester.getRect(content);
  final bounds = tester.getRect(table.first);
  expect(bounds.left, closeTo(area.left, 1));
  expect(bounds.right, closeTo(area.right, 1));
}

void main() {
  for (final width in [1440.0, 1920.0]) {
    testWidgets('All eight ledger tabs fill their card at $width', (tester) async {
      final controller = await _mount(tester, width, 1);
      final before = controller.data.copy().toJson();
      for (final tab in ['Tổng hợp', 'Sổ bán hàng', 'Sổ nhập hàng', 'Sổ thu chi',
        'Công nợ', 'Tồn kho', 'Chi phí & quỹ', 'Kết quả kinh doanh']) {
        await _open(tester, tab);
        _fillsContent(tester, find.descendant(
          of: find.byKey(const ValueKey('ledger-content')), matching: find.byType(Table)));
        expect(tester.takeException(), isNull, reason: tab);
      }
      final first = tester.getRect(find.byKey(const ValueKey('ledger-kpi-Tiền bán còn hiệu lực')));
      final last = tester.getRect(find.byKey(const ValueKey('ledger-kpi-Lãi / lỗ trước thuế (tạm tính)')));
      expect(first.top, closeTo(last.top, 1));
      expect(first.height, closeTo(last.height, 1));
      expect(controller.data.toJson(), before);
    });
  }

  for (final (width, scale) in [(320.0, 1.0), (390.0, 1.0), (430.0, 1.45), (768.0, 1.25), (1440.0, 1.45)]) {
    testWidgets('Result table fits and cost drill-down works at $width / $scale', (tester) async {
      final controller = await _mount(tester, width, scale);
      await _open(tester, 'Kết quả kinh doanh');
      final table = find.byKey(const ValueKey('ledger-review-main-table'));
      _fillsContent(tester, table);
      final now = DateTime.now();
      final report = BusinessReview.calculate(controller.data, DateTime(now.year, now.month),
        DateTime(now.year, now.month + 1, 0));
      final profit = report.rows.last[1] as int?;
      expect(find.descendant(of: table, matching: find.text(profit == null ? 'Cần đối chiếu' : money(profit))), findsWidgets);
      final cost = find.descendant(of: table, matching: find.text('Tổng chi phí sau giá vốn'));
      expect(find.text('Lương trong kỳ'), findsOneWidget);
      await tester.ensureVisible(cost);
      await tester.tap(cost);
      await tester.pumpAndSettle();
      expect(find.text('Lương trong kỳ'), findsNothing);
      await tester.tap(cost);
      await tester.pumpAndSettle();
      expect(find.text('Lương trong kỳ'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
