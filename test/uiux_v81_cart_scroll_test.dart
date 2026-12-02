// UI-only regression: demo data, no cloud writes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'shop_test.dart' show MemoryRepository;

void main() {
  tearDown(() => Get.reset());
  for (final width in [320.0, 390.0, 430.0]) {
    testWidgets('Compact checkout remains tappable with discount at $width', (tester) async {
      Get.testMode = true;
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final shop = Get.put(ShopController(MemoryRepository(), ShopData.sample()))
        ..enterDemo(Role.sales);
      final product = shop.data.products.first;
      shop.addCart(product, product.ratio);
      await tester.pumpWidget(const GetMaterialApp(home: Scaffold(body: CartPanel(compact: true))));
      await tester.pumpAndSettle();
      final discount = find.text('Giảm giá');
      await tester.ensureVisible(discount);
      await tester.pumpAndSettle();
      await tester.tap(discount.hitTestable());
      await tester.pumpAndSettle();
      final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Số tiền giảm giá (đ)');
      await tester.ensureVisible(field);
      await tester.enterText(field, '1000');
      await tester.pumpAndSettle();
      final checkout = find.text('Chốt đơn mẫu');
      await tester.ensureVisible(checkout);
      await tester.pumpAndSettle();
      expect(checkout.hitTestable(), findsOneWidget);
      await tester.tap(checkout.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Xác nhận'), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(shop.data.orders, isEmpty);
      expect(shop.cart, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }
}
