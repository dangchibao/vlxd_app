// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'shop_test.dart' show MemoryRepository;
import 'v91_initial_stock_test.dart' as fixture;

void main() {
  tearDown(() => Get.reset());

  testWidgets('Initial stock uses selected past date in lot and stock receipt', (tester) async {
    final shop = await fixture.mount(tester, const Size(390, 850));
    await fixture.type(tester, 'SL nhập (viên)', '20');
    await fixture.type(tester, 'Giá nhập (đ/viên)', '50000');
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    await fixture.tapVisible(tester, find.byKey(const ValueKey('initial-receipt-date')));
    final dialog = find.byType(DatePickerDialog);
    expect(dialog, findsOneWidget);
    final labels = MaterialLocalizations.of(tester.element(dialog));
    if (yesterday.month != now.month) {
      await tester.tap(find.byTooltip(labels.previousMonthTooltip));
      await tester.pumpAndSettle();
    }
    final day = find.descendant(of: dialog, matching: find.text(labels.formatDecimal(yesterday.day)));
    await tester.tap(day);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: dialog, matching: find.text(labels.okButtonLabel)));
    await tester.pumpAndSettle();
    await fixture.tapVisible(tester, find.text('Nhập hàng'));
    final product = shop.data.products.single;
    expect(DateTime.parse(product.lots.single['date'] as String), yesterday);
    expect(DateTime.parse(shop.data.stockMoves.single['date'] as String), yesterday);
    expect(product.stock, 200000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Below-cost initial warning is advisory and updates with price', (tester) async {
    final shop = await fixture.mount(tester, const Size(320, 850));
    await fixture.type(tester, 'SL nhập (viên)', '20');
    await fixture.type(tester, 'Giá nhập (đ/viên)', '50000');
    final warning = find.text('Giá bán thấp hơn giá nhập');
    expect(warning, findsNothing);
    await fixture.type(tester, 'Giá bán đ/viên', '40000');
    expect(warning, findsOneWidget);
    await fixture.type(tester, 'Giá bán đ/viên', '50000');
    expect(warning, findsNothing);
    await fixture.type(tester, 'Giá bán đ/viên', '40000');
    await fixture.tapVisible(tester, find.text('Nhập hàng'));
    expect(shop.data.products.single.price, 40000);
    expect(shop.data.products.single.lots.single['cost'], 50000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Cart shows reference cost warning without mutating stock or cart', (tester) async {
    Get.testMode = true;
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final shop = Get.put(ShopController(MemoryRepository(), ShopData.sample()))..enterDemo(Role.owner);
    final p = shop.data.product('PR6060VD');
    final cost = latestRecordedLotCost(p)!;
    p.price = cost - 1;
    final stock = p.stock;
    shop.addCart(p, p.ratio);
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold(body: CartPanel(compact: true))));
    await tester.pumpAndSettle();
    expect(find.text('Giá bán thấp hơn vốn lô gần nhất'), findsOneWidget);
    expect(p.stock, stock);
    expect(shop.cart.single.area, p.ratio);
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 390.0, 430.0]) {
    testWidgets('Mobile catalog quick actions fit $width', (tester) async {
      Get.testMode = true;
      tester.view.physicalSize = Size(width, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final shop = Get.put(ShopController(MemoryRepository(), ShopData.sample()))..enterDemo(Role.owner);
      await tester.pumpWidget(const GetMaterialApp(home: Scaffold(body: ProductsPage())));
      await tester.pumpAndSettle();
      final p = shop.catalogProducts.first;
      expect(find.byKey(ValueKey('mobile-receipt-${p.id}')), findsOneWidget);
      final edit = find.byKey(ValueKey('mobile-catalog-edit-${p.id}'));
      expect(edit, findsOneWidget);
      expect(find.byKey(ValueKey('mobile-catalog-details-${p.id}')), findsOneWidget);
      expect(find.byKey(ValueKey('mobile-catalog-options-${p.id}')), findsOneWidget);
      await fixture.tapVisible(tester, edit);
      expect(find.byKey(const ValueKey('product-editor-dialog')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await fixture.tapVisible(tester, find.text('Hủy'));
    });
  }
}
