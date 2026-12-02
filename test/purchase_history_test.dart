import 'dart:convert';

import 'package:drift/native.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/data/local/app_database.dart';
import 'package:vlxd_app/data/sync/outbox_repository.dart';
import 'package:vlxd_app/domain/purchase_history.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'shop_offline_checkout_test.dart' show FakeLiveRepository;
import 'shop_test.dart' show MemoryRepository;

const seller = Actor('test-history', Role.sales);

Json sale(ShopData data, String key, String customer, {bool two = false}) {
  final p = data.products.first;
  final q = data.products[1];
  return data.checkout(
    requestId: key,
    customerId: customer,
    paid: 0,
    ship: 1000,
    lines: [
      CartLine(p.id, p.ratio, saleUnit: p.secondaryUnit, saleQuantity: '1'),
      if (two) CartLine(q.id, 10000, saleUnit: q.unit, saleQuantity: '1'),
    ],
    hold: false,
    actor: seller,
  );
}

void main() {
  tearDown(() => Get.reset());

  Future<ShopController> open(
    WidgetTester tester,
    double width,
    ShopData data, {
    String? customerId,
    bool offline = false,
  }) async {
    Get.testMode = true;
    tester.view.physicalSize = Size(width, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final shop = Get.put(ShopController(MemoryRepository(), data))
      ..enterDemo(Role.sales)
      ..showingOfflineSnapshot = offline;
    await tester.pumpWidget(
      GetMaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PurchaseHistoryPage(customerId: customerId),
                  ),
                ),
                child: const Text('Mở lịch sử'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở lịch sử'));
    await tester.pumpAndSettle();
    return shop;
  }

  Future<void> viewOrder(WidgetTester tester, Json order) async {
    await tester.tap(find.textContaining('${order['id']} ·').first);
    await tester.pumpAndSettle();
  }

  testWidgets('hides a customer removed from the admin list without erasing invoices', (tester) async {
    final data = ShopData.sample();
    final customer = data.customers.first;
    final name = customer['name'] as String;
    sale(data, 'archived-customer-order', customer['id'] as String);
    final shop = await open(tester, 430, data);
    expect(find.text(name), findsOneWidget);
    customer['active'] = false;
    shop.update();
    await tester.pumpAndSettle();
    expect(find.text(name), findsNothing);
    expect(shop.data.orders, hasLength(1));
    customer['active'] = true;
    shop.update();
    await tester.pumpAndSettle();
    expect(find.text(name), findsOneWidget);
  });

  test('sorts by purchase date and isolates customer and store datasets', () {
    final bayHai = ShopData.sample(), haiSoc = ShopData.sample();
    final first = sale(bayHai, '1', 'KH001')..['at'] = '2026-11-01T09:00:00Z';
    final latest = sale(bayHai, '2', 'KH001')
      ..['soldAt'] = '2026-11-02T09:00:00Z';
    sale(bayHai, '3', 'KH002');
    expect(purchasesFor(bayHai, 'KH001'), [latest, first]);
    expect(purchasesFor(haiSoc, 'KH001'), isEmpty);
    expect(purchasesFor(bayHai, 'missing'), isEmpty);
  });

  test(
    'refreshes canceled, returned, changed, removed and restored invoices',
    () {
      final data = ShopData.sample();
      final a = sale(data, 'a', 'KH001');
      final b = sale(data, 'b', 'KH001');
      final current = sale(data, 'c', 'KH001');
      a['status'] = 'Đã hủy';
      b['status'] = 'Đã trả hàng';
      current['total'] = 210000;
      current['refund'] = 5000;
      expect(purchasesFor(data, 'KH001'), hasLength(3));
      expect(purchaseTotal(purchasesFor(data, 'KH001')), 210000);
      expect(data.debt('KH001'), 210000);
      a['adminDeleted'] = true;
      expect(purchasesFor(data, 'KH001'), hasLength(2));
      a.remove('adminDeleted');
      expect(purchasesFor(data, 'KH001'), hasLength(3));
      data.orders.remove(current);
      expect(purchaseTotal(purchasesFor(data, 'KH001')), 0);
      data.orders.add(current);
      expect(purchaseTotal(purchasesFor(data, 'KH001')), 210000);
    },
  );

  test('uses current unit factor and price and never rewrites history', () {
    final data = ShopData.sample();
    final order = sale(data, 'begin', 'KH001');
    final row = (order['lines'] as List).single as Json;
    final snapshot = jsonEncode(order);
    final p = data.products.first;
    p.price = 100000;
    p.ratio = 15000;
    final newLine = reorderLine(p, p.secondaryUnit, '2,5');
    expect(previousPurchase(row).quantity, '1');
    expect(newLine.area, 37500);
    expect(cartSubtotal(data, [newLine]), 375000);
    expect(jsonEncode(order), snapshot);
    expect(
      () => checkReorderStock(data, [CartLine(p.id, p.available)], [newLine]),
      throwsStateError,
    );
    p.archivedFromLists = true;
    expect(reorderProductProblem(p), contains('ẩn'));
    p.deleted = true;
    expect(reorderProductProblem(p), contains('xóa'));
  });

  for (final width in [320.0, 390.0, 430.0, 768.0, 1440.0]) {
    testWidgets('customer search, reorder and keyboard fit at $width', (
      tester,
    ) async {
      final data = ShopData.sample();
      final invoice = sale(data, 'responsive', 'KH002', two: true);
      await open(tester, width, data);
      await tester.enterText(find.byType(TextFormField), switch (width) {
        320.0 => '0900 000-002',
        390.0 => 'chi lan',
        430.0 => 'KH002',
        _ => readableDocumentCode('KH', 'KH002'),
      });
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chị Lan'));
      await tester.pumpAndSettle();
      expect(find.text('Mã khách: KH-002'), findsOneWidget);
      await viewOrder(tester, invoice);
      await tester.tap(find.text('Chọn tất cả hàng còn bán'));
      await tester.pumpAndSettle();
      final quantity = find.widgetWithText(TextField, 'Số lượng mới').first;
      await tester.ensureVisible(quantity);
      await tester.enterText(quantity, '2');
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      await tester.pumpAndSettle();
      expect(find.text('Chuyển sang bán hàng').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('empty customer can start a new sale with preselected customer', (
    tester,
  ) async {
    final shop = await open(
      tester,
      390,
      ShopData.sample(),
      customerId: 'KH002',
    );
    expect(find.text('Khách chưa có hóa đơn.'), findsOneWidget);
    await tester.tap(find.text('Mua thêm'));
    await tester.pumpAndSettle();
    expect(shop.page, 2);
    expect(shop.draftCustomerId, 'KH002');
    expect(shop.cart, isEmpty);
    expect(shop.data.orders, isEmpty);
  });

  testWidgets(
    'reorder appends selected rows and uses current prices without checkout',
    (tester) async {
      final data = ShopData.sample();
      final invoice = sale(data, 'original', 'KH001', two: true);
      final p = data.products.first;
      final old = jsonEncode(invoice);
      p.price = 130000;
      final shop = await open(tester, 1440, data, customerId: 'KH001');
      final existing = CartLine(data.products[1].id, 10000);
      shop.cart.add(existing);
      shop.update();
      await tester.pumpAndSettle();
      await viewOrder(tester, invoice);
      await tester.tap(find.text(p.name));
      await tester.pumpAndSettle();
      final units = find.byType(DropdownButtonFormField<String>);
      await tester.ensureVisible(units);
      await tester.tap(units);
      await tester.pumpAndSettle();
      await tester.tap(find.text(p.unit).last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Số lượng mới'),
        '2',
      );
      await tester.pumpAndSettle();
      expect(find.text('Dự kiến: ${money(260000)}'), findsOneWidget);
      await tester.tap(find.text('Chuyển sang bán hàng'));
      await tester.pumpAndSettle();
      expect(find.text('Giỏ đang có hàng'), findsOneWidget);
      await tester.tap(find.text('Giữ và tiếp tục'));
      await tester.pumpAndSettle();
      expect(shop.cart.first, same(existing));
      expect(shop.cart.last.productId, p.id);
      expect(shop.cart.last.saleUnit, p.unit);
      expect(shop.cart.last.area, 20000);
      expect(shop.draftCustomerId, 'KH001');
      expect(shop.draftShippingText, '0');
      expect(shop.draftPaidText, isEmpty);
      expect(shop.data.orders, hasLength(1));
      expect(jsonEncode(invoice), old);
    },
  );

  testWidgets(
    'offline cache notice and sync refresh remove and restore invoice',
    (tester) async {
      final data = ShopData.sample();
      final invoice = sale(data, 'cached', 'KH001');
      final shop = await open(
        tester,
        430,
        data,
        customerId: 'KH001',
        offline: true,
      );
      expect(find.textContaining('Dữ liệu đã lưu trên máy'), findsOneWidget);
      final next = data.copy();
      next.orders.clear();
      shop.data = next;
      shop.showingOfflineSnapshot = false;
      shop.update();
      await tester.pumpAndSettle();
      expect(find.text('Khách chưa có hóa đơn.'), findsOneWidget);
      expect(find.textContaining('Dữ liệu đã lưu trên máy'), findsNothing);
      shop.data.orders.add(invoice);
      shop.update();
      await tester.pumpAndSettle();
      expect(find.textContaining('${invoice['id']} ·'), findsOneWidget);
    },
  );

  testWidgets('unavailable rows cannot be selected', (tester) async {
    final data = ShopData.sample();
    final invoice = sale(data, 'unavailable', 'KH001', two: true);
    data.products.first.lots.clear();
    data.products[1].archivedFromLists = true;
    await open(tester, 390, data, customerId: 'KH001');
    await viewOrder(tester, invoice);
    expect(find.textContaining('Hết tồn khả dụng'), findsOneWidget);
    expect(find.textContaining('Hàng đã ẩn hoặc ngừng bán'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Chuyển sang bán hàng'),
          )
          .onPressed,
      isNull,
    );
  });

  test(
    'offline checkout draft is blocked if its request is already queued',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final outbox = OutboxRepository(db);
      final shop = ShopController(FakeLiveRepository(), ShopData.sample())
        ..actor = seller
        ..showingOfflineSnapshot = true
        ..attachCheckoutOutbox(outbox);
      addTearDown(shop.onClose);
      await outbox.enqueue(
        id: shop.requestId,
        operationType: 'checkout.v1',
        payloadJson: '{}',
      );
      await expectLater(
        shop.loadPurchaseCart(customerId: 'KH001', merge: false),
        throwsStateError,
      );
      expect(shop.cart, isEmpty);
      expect(shop.draftCustomerId, isEmpty);
      expect(await outbox.getPending(), hasLength(1));
    },
  );

  testWidgets(
    'customer ledger opens history and Sales displays prefilled customer',
    (tester) async {
      Get.testMode = true;
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final shop =
          Get.put(ShopController(MemoryRepository(), ShopData.sample()))
            ..enterDemo(Role.sales)
            ..navigate(5);
      await tester.pumpWidget(const BayHaiApp());
      await tester.pumpAndSettle();
      final history = find.widgetWithText(OutlinedButton, 'Lịch sử mua hàng');
      await tester.ensureVisible(history);
      await tester.tap(history);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mua thêm'));
      await tester.pumpAndSettle();
      expect(shop.draftCustomerId, 'KH001');
      expect(find.byKey(const ValueKey('KH001')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [390.0, 1440.0]) {
    testWidgets('main history navigation keeps shell and loads reorder at $width', (tester) async {
      Get.testMode = true;
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data = ShopData.sample();
      final invoice = sale(data, 'main-nav', 'KH002');
      final before = jsonEncode(invoice);
      final shop = Get.put(ShopController(MemoryRepository(), data))..enterDemo(Role.sales);
      await tester.pumpWidget(const BayHaiApp());
      await tester.pumpAndSettle();
      final menu = width < 1000
          ? find.byKey(const ValueKey('mobile-nav-11'))
          : find.text('Lịch sử khách hàng');
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(shop.page, 11);
      await tester.tap(find.text('Chị Lan'));
      await tester.pumpAndSettle();
      await viewOrder(tester, invoice);
      await tester.tap(find.text('Chọn tất cả hàng còn bán'));
      await tester.pumpAndSettle();
      final qty = find.widgetWithText(TextField, 'Số lượng mới');
      await tester.ensureVisible(qty);
      await tester.enterText(qty, '2');
      await tester.pumpAndSettle();
      final send = find.text('Chuyển sang bán hàng');
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(shop.page, 2);
      expect(shop.draftCustomerId, 'KH002');
      expect(shop.cart.single.saleQuantity, '2');
      expect(jsonEncode(data.orders.single), before);
      expect(find.byType(ShopShell), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [1024.0, 1280.0, 1440.0, 1680.0]) {
    testWidgets('desktop history and settings fit at $width', (tester) async {
      Get.testMode = true;
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final shop = Get.put(ShopController(MemoryRepository(), ShopData.sample()))..enterDemo(Role.owner);
      await tester.pumpWidget(const BayHaiApp());
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('desktop-nav-11')).hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('desktop-settings')).hitTestable(), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('desktop-settings')));
      await tester.pumpAndSettle();
      expect(shop.page, 8);
      expect(tester.takeException(), isNull);
    });
  }

  test('cannot merge into another customer draft', () async {
    final data = ShopData.sample();
    final shop = ShopController(MemoryRepository(), data)
      ..enterDemo(Role.sales);
    addTearDown(shop.onClose);
    shop.addCart(data.products.first, 10000);
    shop.updateDraftForm(
      customerId: 'KH002',
      shippingText: '123',
      paidText: '',
      hold: false,
      negativeReason: '',
    );
    final saved = shop.cart.single;
    await expectLater(
      shop.loadPurchaseCart(customerId: 'KH001', merge: true),
      throwsStateError,
    );
    expect(shop.cart.single, same(saved));
    expect(shop.draftCustomerId, 'KH002');
    expect(shop.draftShippingText, '123');
  });
}
