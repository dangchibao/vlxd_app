// Match the Material widgets rendered by lib/ui/app.dart.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'shop_test.dart' show MemoryRepository;

Finder input(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Finder receiptPayment() => find.descendant(
  of: find.ancestor(
    of: find.text('Hình thức thanh toán'),
    matching: find.byType(DropdownButtonFormField<String>),
  ),
  matching: find.byType(DropdownButton<String>),
);

Future<void> type(WidgetTester tester, String label, String value) async {
  final target = input(label);
  await tester.ensureVisible(target);
  await tester.enterText(target, value);
  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<ShopController> mount(WidgetTester tester, Size size, {
  MemoryRepository? repo,
  Role role = Role.owner,
  bool selectSettlement = true,
}) async {
  Get.testMode = true;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final shop = Get.put(ShopController(repo ?? MemoryRepository(), ShopData.empty()))
    ..enterDemo(role);
  await tester.pumpWidget(GetMaterialApp(home: Scaffold(body: Builder(
    builder: (context) => TextButton(
      onPressed: () => editProduct(context),
      child: const Text('Mở kiểm thử'),
    ),
  ))));
  await tester.tap(find.text('Mở kiểm thử'));
  await tester.pumpAndSettle();
  await type(tester, 'Mã sản phẩm / mã vạch', 'V91-STOCK');
  await type(tester, 'Tên sản phẩm', 'Gạch kiểm thử V91');
  await type(tester, 'Đơn vị (ví dụ: cái, viên, m², m³)', 'viên');
  await type(tester, 'Giá bán đ/viên', '240000');
  if (role == Role.owner && selectSettlement) {
    await tapVisible(tester, receiptPayment());
    await tester.tap(find.text('Nhập tồn cũ / chỉ ghi kho').last);
    await tester.pumpAndSettle();
  }
  return shop;
}

void main() {
  tearDown(() => Get.reset());

  testWidgets('Kho searches NCC by name tokens and links stock without payment', (tester) async {
    Get.testMode = true;
    tester.view.physicalSize = const Size(390, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data = ShopData.sample();
    final product = data.product('PR6060VD');
    BusinessLedger.saveSupplier(data, const Actor('fixture', Role.owner),
      id:'vendor', supplierId:'vendor', expectedEventId:null, name:'Đá Minh Tâm',
      contact:'', phone:'', address:'', active:true);
    final shop = Get.put(ShopController(MemoryRepository(), data))..enterDemo(Role.owner);
    await tester.pumpWidget(GetMaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(onPressed: () => receiveStock(context, product), child: const Text('Mở Kho')),
    ))));
    await tapVisible(tester, find.text('Mở Kho'));
    await type(tester, 'Số lượng (${product.packUnit})', '3');
    await type(tester, 'Giá nhập (đ/${product.packUnit})', '70000');
    expect(find.text('Vui lòng chọn hình thức thanh toán'), findsNothing);
    expect(find.text('Nhập tồn cũ / chỉ ghi kho'), findsNothing);
    final oldMoves = shop.data.stockMoves.length;
    await tapVisible(tester, find.text('Nhập hàng'));
    final missing = find.text('Vui lòng chọn hình thức thanh toán');
    expect(missing.hitTestable(), findsOneWidget);
    expect(shop.data.stockMoves.length, oldMoves);
    await tapVisible(tester, receiptPayment());
    await tester.tap(find.text('Mua mới · Ghi nợ toàn bộ').last);
    await tester.pumpAndSettle();
    expect(missing, findsNothing);
    final total = find.textContaining('Tổng tiền nhập: ');
    final due = find.textContaining('Còn phải trả: ');
    expect(tester.widget<Text>(due).data!.substring('Còn phải trả: '.length),
        tester.widget<Text>(total).data!.substring('Tổng tiền nhập: '.length));
    await tapVisible(tester, find.text('Chọn mã nhà cung cấp'));
    expect(find.text('Đá Minh Tâm'), findsOneWidget);
    await type(tester, 'Tìm mã NCC', 'NCC-001');
    expect(find.text('Đá Minh Tâm'), findsOneWidget);
    await tapVisible(tester, find.text('Đóng'));
    await tapVisible(tester, find.text('Theo tên NCC'));
    await type(tester, 'Nhập tên nhà cung cấp', 't');
    expect(find.text('Đá Minh Tâm'), findsOneWidget);
    await type(tester, 'Nhập tên nhà cung cấp', 'tam minh');
    await tapVisible(tester, find.text('Đá Minh Tâm'));
    await tapVisible(tester, receiptPayment());
    await tapVisible(tester, find.text('Nhập tồn cũ / chỉ ghi kho').last);
    await tapVisible(tester, find.text('Nhập hàng'));
    expect(shop.data.stockMoves.first['supplierId'], 'vendor');
    expect(BusinessLedger.of(shop.data, 'supplierBill'), isEmpty);
    expect(BusinessLedger.of(shop.data, 'supplierPay'), isEmpty);
    expect(accountingPurchaseRows(shop.data).any((row) => row[11] == 'Đá Minh Tâm'), isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 390.0, 1440.0]) {
    testWidgets('Initial receipt fits $width and creates exactly one lot', (tester) async {
      final shop = await mount(tester, Size(width, 850));
      final toggle = find.byKey(const ValueKey('initial-receipt-toggle'));
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(tester.widget<TextField>(input('SL nhập (viên)')).controller!.text, isEmpty);
      expect(tester.widget<TextField>(input('Giá nhập (đ/viên)')).controller!.text, isEmpty);
      await type(tester, 'SL nhập (viên)', '20');
      await type(tester, 'Giá nhập (đ/viên)', '50000');
      expect(find.text('Tổng tiền nhập: 1.000.000 đ'), findsOneWidget);
      expect(find.textContaining('quy đổi:'), findsNothing);
      await tapVisible(tester, find.text('Nhập hàng'));
      final product = shop.data.products.single;
      expect(product.code, 'V91-STOCK');
      expect(product.stock, 200000);
      expect(product.lots, hasLength(1));
      expect(product.lots.single['cost'], 50000);
      expect(shop.data.stockMoves, hasLength(1));
      expect(shop.data.stockMoves.single['productId'], product.id);
      expect(shop.data.stockMoves.single['lot'], product.lots.single['id']);
      expect(shop.data.businessEntries, isEmpty);
      expect(find.byKey(const ValueKey('product-editor-dialog')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Explicit create-only retains zero stock and no invented cost', (tester) async {
    final shop = await mount(tester, const Size(390, 850), role: Role.sales);
    await tapVisible(tester, find.byKey(const ValueKey('initial-receipt-toggle')));
    expect(find.text('Hình thức thanh toán'), findsNothing);
    await tapVisible(tester, find.text('Lưu sản phẩm'));
    expect(shop.data.products.single.stock, 0);
    expect(shop.data.products.single.lots, isEmpty);
    expect(shop.data.stockMoves, isEmpty);
    expect(shop.data.businessEntries, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pack receipt converts both quantity and unit cost', (tester) async {
    final shop = await mount(tester, const Size(1440, 1000));
    await tapVisible(tester, find.text('Đơn vị phụ, nhóm hàng, ảnh và tùy chọn'));
    await type(tester, 'Đơn vị phụ (nếu có)', 'thùng');
    await type(tester, '1 thùng = bao nhiêu viên?', '4');
    await tapVisible(tester, find.text('Đơn vị phụ, nhóm hàng, ảnh và tùy chọn'));
    final dropdown = find.byWidgetPredicate((w) => w is DropdownButtonFormField<bool> && w.key == const ValueKey('initial-receipt-unit-viên-thùng-false'));
    await tapVisible(tester, dropdown);
    await tester.tap(find.text('thùng').last);
    await tester.pumpAndSettle();
    await type(tester, 'SL nhập (thùng)', '5');
    await type(tester, 'Giá nhập (đ/thùng)', '200000');
    expect(find.text('Số lượng quy đổi: 20 viên'), findsOneWidget);
    expect(find.text('Giá nhập quy đổi: 50.000 đ/viên'), findsOneWidget);
    expect(find.text('Tổng tiền nhập: 1.000.000 đ'), findsOneWidget);
    await tapVisible(tester, find.text('Nhập hàng'));
    final product = shop.data.products.single;
    expect(product.ratio, 40000);
    expect(product.stock, 200000);
    expect(product.lots.single['cost'], 50000);
    expect(shop.data.stockMoves, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Owner initial receipt records linked supplier bill and payment', (tester) async {
    final shop = await mount(tester, const Size(390, 850), selectSettlement: false);
    await type(tester, 'SL nhập (viên)', '20');
    await type(tester, 'Giá nhập (đ/viên)', '50000');
    await tapVisible(tester, find.text('Nhập hàng'));
    final missing = find.text('Vui lòng chọn hình thức thanh toán');
    expect(missing.hitTestable(), findsOneWidget);
    expect(shop.data.products, isEmpty);
    await tapVisible(tester, receiptPayment());
    await tester.tap(find.text('Mua mới · Trả một phần').last);
    await tester.pumpAndSettle();
    await type(tester, 'Đã trả (đ)', '300000');
    expect(missing, findsNothing);
    expect(find.text('Còn phải trả: 700.000 đ'), findsOneWidget);
    await tapVisible(tester, find.text('Nhập hàng'));
    expect(shop.data.stockMoves, isEmpty);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Thêm nhà cung cấp'));
    await type(tester, 'Tên nhà cung cấp', 'NCC kiểm thử');
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Lưu'));
    expect(find.text('NCC-001 · NCC kiểm thử'), findsOneWidget);
    await tapVisible(tester, find.text('Nhập hàng'));
    final product = shop.data.products.single;
    expect(product.stock, 200000);
    final move = shop.data.stockMoves.single;
    final bill = shop.data.businessEntries.singleWhere((r) => r['kind'] == 'supplierBill');
    final payment = shop.data.businessEntries.singleWhere((r) => r['kind'] == 'supplierPay');
    expect(bill['ref'], move['id']);
    expect(move['supplierId'], bill['supplierId']);
    expect(move['supplierName'], 'NCC kiểm thử');
    expect(bill['amount'], 1000000);
    expect(payment['ref'], bill['id']);
    expect(payment['amount'], 300000);
    expect(payment['method'], 'cash');
    expect(tester.takeException(), isNull);
  });

  testWidgets('A new form for the same goods cannot add stock again', (tester) async {
    final shop = await mount(tester, const Size(390, 850));
    await type(tester, 'SL nhập (viên)', '20');
    await type(tester, 'Giá nhập (đ/viên)', '50000');
    await tapVisible(tester, find.text('Nhập hàng'));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    // A new form, as after an unconfirmed save: new IDs and a new code.
    await tapVisible(tester, find.text('Mở kiểm thử'));
    await type(tester, 'Mã sản phẩm / mã vạch', 'V91-AGAIN');
    await type(tester, 'Tên sản phẩm', '  gạch kiểm thử  V91 ');
    await type(tester, 'Đơn vị (ví dụ: cái, viên, m², m³)', 'viên');
    await type(tester, 'Giá bán đ/viên', '240000');
    await tapVisible(tester, receiptPayment());
    await tester.tap(find.text('Nhập tồn cũ / chỉ ghi kho').last);
    await tester.pumpAndSettle();
    await type(tester, 'SL nhập (viên)', '20');
    await type(tester, 'Giá nhập (đ/viên)', '50000');
    await tapVisible(tester, find.text('Nhập hàng'));
    expect(find.textContaining('Sản phẩm tương tự đã có'), findsWidgets);
    expect(shop.data.products, hasLength(1));
    expect(shop.data.stockMoves, hasLength(1));
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Missing cost and failed save do not leave orphan product or lot', (tester) async {
    final repo = MemoryRepository()..state = ShopData.empty();
    final shop = await mount(tester, const Size(390, 850), repo: repo);
    await type(tester, 'SL nhập (viên)', '20');
    await tapVisible(tester, find.text('Nhập hàng'));
    expect(shop.data.products, isEmpty);
    expect(shop.data.stockMoves, isEmpty);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await type(tester, 'Giá nhập (đ/viên)', '50000');
    repo.fail = true;
    await tapVisible(tester, find.text('Nhập hàng'));
    expect(shop.data.products, isEmpty);
    expect(shop.data.stockMoves, isEmpty);
    expect(repo.state.products, isEmpty);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    repo.fail = false;
    await tapVisible(tester, find.text('Nhập hàng'));
    expect(shop.data.products, hasLength(1));
    expect(shop.data.stockMoves, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
