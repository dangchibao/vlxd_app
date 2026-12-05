import 'dart:convert';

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

  Finder input(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );

  Future<ShopController> mount(WidgetTester tester, Size size) async {
    Get.testMode = true;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final shop = Get.put(ShopController(MemoryRepository(), ShopData.sample()))
      ..enterDemo(Role.owner);
    await tester.pumpWidget(GetMaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => editProduct(context, original: shop.data.products.first),
        child: const Text('Mở kiểm thử'),
      ),
    ))));
    await tester.tap(find.text('Mở kiểm thử'));
    await tester.pumpAndSettle();
    return shop;
  }

  for (final size in [const Size(1440, 900), const Size(1280, 720), const Size(390, 844)]) {
    testWidgets('Product editor scroll and cancel at ${size.width}', (tester) async {
      final shop = await mount(tester, size);
      final before = jsonEncode(shop.data.toJson());
      final editor = find.byKey(const ValueKey('product-editor-dialog'));
      final scroll = find.byKey(const ValueKey('product-editor-scroll'));
      final code = input('Mã sản phẩm / mã vạch');
      expect(editor, findsOneWidget);
      expect(scroll, findsOneWidget);
      expect(tester.getTopLeft(code).dy - tester.getTopLeft(scroll).dy, greaterThanOrEqualTo(8));
      final spec = input('Kích thước / quy cách (tùy chọn)');
      final unit = input('Đơn vị (ví dụ: cái, viên, m², m³)');
      if (size.width >= 920) {
        expect(tester.getTopLeft(spec).dy, closeTo(tester.getTopLeft(unit).dy, 2));
        expect(tester.getTopRight(spec).dx, lessThan(tester.getTopLeft(unit).dx));
      } else {
        expect(tester.getTopLeft(unit).dy, greaterThan(tester.getBottomLeft(spec).dy));
      }
      final options = find.text('Đơn vị phụ, nhóm hàng, ảnh và tùy chọn');
      await tester.ensureVisible(options);
      await tester.tap(options);
      await tester.pumpAndSettle();
      final secondary = input('Đơn vị phụ (nếu có)');
      expect(secondary, findsOneWidget);
      await tester.ensureVisible(secondary);
      await tester.pumpAndSettle();
      expect(secondary.hitTestable(), findsOneWidget);
      await tester.enterText(secondary, 'đơn vị thử');
      await tester.pumpAndSettle();
      final cancel = find.descendant(of: editor, matching: find.text('Hủy'));
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      // Typed data is only thrown away after a second answer.
      await tester.tap(find.text('Nhập tiếp'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(secondary).controller!.text,
        'đơn vị thử',
      );
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-discard-form')));
      await tester.pumpAndSettle();
      expect(editor, findsNothing);
      expect(jsonEncode(shop.data.toJson()), before);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Saving product name keeps identity, lots and conversion', (tester) async {
    final shop = await mount(tester, const Size(1440, 900));
    final before = shop.data.products.first;
    final lots = jsonEncode(before.lots);
    final orders = jsonEncode(shop.data.orders);
    final id = before.id;
    final code = before.code;
    final ratio = before.ratio;
    final price = before.price;
    final unit = before.unit;
    await tester.enterText(input('Tên sản phẩm'), 'Tên kiểm thử V6');
    await tester.tap(find.text('Lưu thay đổi'));
    await tester.pumpAndSettle();
    final after = shop.data.product(id);
    expect(find.byKey(const ValueKey('product-editor-dialog')), findsNothing);
    expect(after.name, 'Tên kiểm thử V6');
    expect(after.code, code);
    expect(after.price, price);
    expect(after.unit, unit);
    expect(after.ratio, ratio);
    expect(jsonEncode(after.lots), lots);
    expect(jsonEncode(shop.data.orders), orders);
    expect(tester.takeException(), isNull);
  });
}
