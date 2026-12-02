import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'shop_test.dart' show MemoryRepository;

// Only the demo repository. Never connect to a live Firebase project.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => Get.reset());

  for (final width in [1280.0, 1600.0, 390.0]) {
    testWidgets('UI layout smoke and read-only navigation $width', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Get.testMode = true;
      final c = Get.put(ShopController(MemoryRepository(), ShopData.sample()))
        ..enterDemo(Role.owner);
      final before = jsonEncode(c.data.toJson());
      await tester.pumpWidget(const BayHaiApp());
      await tester.pumpAndSettle();
      for (final page in [0, 1, 2, 3, 4, 5, 6, 9, 10, 7, 8]) {
        c.navigate(page);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'page=$page width=$width');
        if (page == 1 && width >= 1120) {
          expect(find.text('SKU'), findsWidgets);
          expect(find.text('Giá vốn lô gần nhất'), findsWidgets);
        }
        if (page == 3 && width >= 1120) {
          expect(find.text('Tồn thực tế'), findsWidgets);
          expect(find.text('Số lô'), findsWidgets);
        }
      }
      expect(jsonEncode(c.data.toJson()), before);
    });
  }

  testWidgets('Desktop history opens in a dialog and preserves POS cart', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Get.testMode = true;
    final c = Get.put(ShopController(MemoryRepository(), ShopData.sample()))
      ..enterDemo(Role.owner);
    c.addCart(c.data.products.first, 14400);
    final subtotal = c.subtotal;
    c.navigate(2);
    await tester.pumpWidget(const BayHaiApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lịch sử đơn hàng').first);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(OrdersPage), findsOneWidget);
    expect(c.cart, isNotEmpty);
    expect(c.subtotal, subtotal);
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    expect(find.byType(OrdersPage), findsNothing);
    expect(c.subtotal, subtotal);
    expect(tester.takeException(), isNull);
  });
}
