import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';
import 'shop_test.dart' show MemoryRepository;

void main() {
  tearDown(() => Get.reset());
  Future<ShopController> mount(WidgetTester tester, int page) async {
    Get.testMode = true;
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final shop = Get.put(ShopController(MemoryRepository(), ShopData.sample()))
      ..enterDemo(Role.owner)
      ..navigate(page);
    await tester.pumpWidget(const BayHaiApp());
    await tester.pumpAndSettle();
    return shop;
  }

  testWidgets('Catalog price uses the same right-aligned column as heading', (tester) async {
    final shop = await mount(tester, 1);
    final product = shop.catalogProducts.first;
    final heading = find.text('Giá bán');
    final value = find.text('${money(product.price)} / ${product.unit}').first;
    expect(tester.widget<Text>(heading).textAlign, TextAlign.end);
    expect(tester.widget<Text>(value).textAlign, TextAlign.end);
    expect(tester.getTopRight(heading).dx, closeTo(tester.getTopRight(value).dx, 8));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Report custom period uses a bounded dialog and cancel preserves selection', (tester) async {
    final shop = await mount(tester, 6);
    final before = jsonEncode(shop.data.toJson());
    await tester.tap(find.text('Tùy chọn'));
    await tester.pumpAndSettle();
    final dialog = find.byKey(const ValueKey('compact-date-range'));
    expect(dialog, findsOneWidget);
    // Measure the content rather than AlertDialog's full-screen route wrapper.
    expect(tester.getSize(find.descendant(of: dialog, matching: find.text('Từ ngày'))).width, lessThan(600));
    expect(find.text('Đến ngày'), findsOneWidget);
    await tester.tap(find.descendant(of: dialog, matching: find.text('Hủy')));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(jsonEncode(shop.data.toJson()), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Salary adjustment fields have a visible gap', (tester) async {
    await mount(tester, 5);
    await tester.tap(find.text('Nhân viên'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Điều chỉnh lương'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    final dropdown = find.descendant(of: dialog, matching: find.byType(DropdownButtonFormField<String>));
    final amount = find.descendant(of: dialog, matching: find.byType(TextField)).first;
    expect(tester.getTopLeft(amount).dy - tester.getBottomLeft(dropdown).dy, greaterThanOrEqualTo(8));
    await tester.tap(find.descendant(of: dialog, matching: find.text('Hủy')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Deleting a saved quotation preserves original, cart, orders and stock', (tester) async {
    final shop = await mount(tester, 2);
    final p = shop.data.products.first;
    const originalId = 'quote-v5-test';
    final snapshot = <String, dynamic>{
      'customerId': '', 'customerName': 'Khách lẻ', 'shipping': 0, 'discount': 0,
      'lines': [<String, dynamic>{'productId': p.id, 'code': p.code, 'name': p.name, 'price': p.price, 'baseUnit': p.unit, 'area': 10000}],
    };
    await shop.change((d, actor) => BusinessLedger.add(d, actor, id: originalId,
      kind: 'quote', ref: '', label: 'Báo giá kiểm thử', amount: p.price,
      method: 'none', note: jsonEncode(snapshot), date: BusinessLedger.today()));
    await tester.pumpAndSettle();
    final beforeProducts = jsonEncode(shop.data.toJson()['products']);
    final beforeOrders = jsonEncode(shop.data.orders);
    await tester.tap(find.byKey(const ValueKey('open-saved-quotes')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Xóa báo giá'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(BusinessLedger.of(shop.data, 'quoteRevision'), isEmpty);
    await tester.tap(find.byTooltip('Xóa báo giá'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có báo giá'), findsOneWidget);
    expect(BusinessLedger.of(shop.data, 'quote').single['id'], originalId);
    final revision = BusinessLedger.of(shop.data, 'quoteRevision').single;
    expect(jsonDecode(revision['note'] as String)['archived'], isTrue);
    expect(revision['amount'], 0);
    expect(jsonEncode(shop.data.toJson()['products']), beforeProducts);
    expect(jsonEncode(shop.data.orders), beforeOrders);
    expect(shop.cart, isEmpty);
    expect(tester.takeException(), isNull);
    // Mirror the reviewed Super Admin restore event, without rewriting old rows.
    await shop.change((d, actor) => BusinessLedger.add(d, actor,
      id: 'quote-v7-restored', kind: 'quoteRevision', ref: originalId,
      label: 'Khôi phục báo giá kiểm thử', amount: p.price, method: 'none',
      note: jsonEncode({...snapshot, 'archived': false}), date: BusinessLedger.today()));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có báo giá'), findsNothing);
    expect(find.byTooltip('Xóa báo giá'), findsOneWidget);
    expect(BusinessLedger.of(shop.data, 'quoteRevision').length, 2);
    expect(jsonEncode(shop.data.toJson()['products']), beforeProducts);
    expect(jsonEncode(shop.data.orders), beforeOrders);
    expect(tester.takeException(), isNull);
  });
}
