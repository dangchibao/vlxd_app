// Regression for compact checkout UX. No real Firebase, payments or stock writes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'shop_test.dart' show MemoryRepository;

void main() {
  tearDown(() => Get.reset());

  Future<ShopController> showCart(WidgetTester tester) async {
    Get.testMode = true;
    tester.view.physicalSize = const Size(1440, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final shop = Get.put(
      ShopController(MemoryRepository(), ShopData.sample()),
    )..enterDemo(Role.sales);
    shop.addCart(shop.data.product('PR6060VD'), 144000);
    await tester.pumpWidget(
      const GetMaterialApp(home: Scaffold(body: CartPanel(compact: false))),
    );
    await tester.pumpAndSettle();
    return shop;
  }

  Finder checkout() => find.widgetWithText(FilledButton, 'Chốt đơn mẫu');

  testWidgets('Đóng lịch sử bằng Escape giữ giỏ và nội dung tìm sản phẩm', (tester) async {
    Get.testMode = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1366, 768);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final shop = Get.put(ShopController(MemoryRepository(), ShopData.sample()))
      ..enterDemo(Role.owner)
      ..navigate(2);
    final product = shop.data.products.first;
    shop.addCart(product, 10000);
    await tester.pumpWidget(const BayHaiApp());
    await tester.pumpAndSettle();
    final search = find.byWidgetPredicate((w) => w is TextField &&
        w.decoration?.hintText == 'Tìm tên hoặc mã sản phẩm');
    await tester.enterText(search, product.code);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lịch sử đơn hàng'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(shop.query, product.code);
    expect(shop.cart.single.productId, product.id);
    expect(shop.data.orders, isEmpty);
    shop.navigate(1);
    await tester.pumpAndSettle();
    expect(shop.query, isEmpty);
    shop.navigate(2);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, product.code);
    shop.logout();
    expect(shop.query, isEmpty);

  });
  testWidgets('Tìm khách trong giỏ bằng điện thoại và giữ nguyên tiền hàng', (tester) async {
    final shop = await showCart(tester);
    final customer = shop.data.customers.firstWhere((row) => row['id'] == 'KH001');
    final amount = shop.subtotal;
    await tester.tap(find.text('Tìm khách'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    final field = find.descendant(of: dialog, matching: find.byType(TextField));
    await tester.enterText(field, 'zzz-no-match');
    await tester.pump();
    expect(find.text('Không tìm thấy khách hàng'), findsOneWidget);
    final phone = customer['phone'] as String;
    expect(phone, isNotEmpty);
    await tester.enterText(field, phone);
    await tester.pump();
    await tester.tap(find.descendant(of: dialog, matching: find.text(customer['name'] as String)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('KH001')), findsOneWidget);
    expect(shop.subtotal, amount);
    expect(shop.data.orders, isEmpty);
  });

  testWidgets('Thanh toán đủ cho khách lẻ; ghi nợ cần khách hàng', (
    tester,
  ) async {
    final shop = await showCart(tester);
    final stock = shop.data.product('PR6060VD').stock;
    expect(find.text('Còn phải thu: 0 đ'), findsOneWidget);
    expect(tester.widget<FilledButton>(checkout()).onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey('payment-debt')));
    await tester.pumpAndSettle();
    expect(find.text('Chọn khách hàng trước khi ghi nợ hoặc giữ hàng.'),
        findsOneWidget);
    expect(find.text('Còn phải thu: ${money(shop.subtotal)}'), findsOneWidget);
    expect(tester.widget<FilledButton>(checkout()).onPressed, isNull);

    // Make the required selection without committing a sale.
    await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    final name = shop.data.customers.firstWhere(
      (customer) => customer['id'] == 'KH001',
    )['name'] as String;
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(checkout()).onPressed, isNotNull);
    expect(shop.data.orders, isEmpty);
    expect(shop.data.product('PR6060VD').stock, stock);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Thanh toán một phần: nhập tiền nhanh, lỗi nhập và trở về trả đủ',
      (tester) async {
    final shop = await showCart(tester);
    final total = shop.subtotal;
    await tester.tap(find.byKey(const ValueKey('payment-partial')));
    await tester.pumpAndSettle();

    // Empty is not silently interpreted as full payment.
    expect(find.textContaining('Một phần phải lớn hơn 0'), findsOneWidget);
    expect(tester.widget<FilledButton>(checkout()).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('payment-quick-30-percent')));
    await tester.pumpAndSettle();
    final expected = (total * 3 / 10).round();
    expect(find.text('Còn phải thu: ${money(total - expected)}'), findsOneWidget);
    expect(tester.widget<FilledButton>(checkout()).onPressed, isNull);

    final paidField = find.byWidgetPredicate(
      (w) => w is TextField &&
          w.decoration?.labelText == 'Số tiền thu lần này (đ)',
    );
    await tester.enterText(paidField, '${total + 1000}');
    await tester.pump();
    expect(find.textContaining('Số tiền thu không hợp lệ'), findsOneWidget);
    expect(tester.widget<FilledButton>(checkout()).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('payment-quick-full')));
    await tester.pumpAndSettle();
    expect(find.text('Còn phải thu: 0 đ'), findsOneWidget);
    expect(find.byKey(const ValueKey('payment-summary')), findsOneWidget);
    expect(tester.widget<FilledButton>(checkout()).onPressed, isNotNull);
    expect(shop.data.orders, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects ambiguous money before review and accepts 150.000', (tester) async {
    final shop = await showCart(tester);
    final shipping = find.widgetWithText(TextField, 'Phí giao hàng (đ)');
    for (final invalid in ['-100', '1.5', 'abc']) {
      await tester.enterText(shipping, invalid);
      await tester.pump();
      expect(find.text('Phí giao hàng không hợp lệ.'), findsOneWidget);
      expect(tester.widget<FilledButton>(checkout()).onPressed, isNull);
      expect(shop.data.orders, isEmpty);
    }
    await tester.enterText(shipping, '150.000');
    await tester.pump();
    await tester.tap(checkout());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(shop.data.orders.single['ship'], 150000);
  });

  testWidgets('sales staff sell beyond stock after a warning, reason and confirmation', (tester) async {
    final shop = await showCart(tester);
    final product = shop.data.product('PR6060VD');
    final available = product.available;
    final perLine = available * 2 ~/ 3;
    shop.cart
      ..clear()
      ..add(CartLine(product.id, perLine, saleUnit: product.unit))
      ..add(CartLine(product.id, perLine, saleUnit: product.secondaryUnit));
    shop.update();
    await tester.pumpAndSettle();
    // Two units of one product are summed before comparing with stock.
    final shortage = shop.data.shortageLines(shop.data.shortages(shop.cart)).single;
    expect(shortage, contains('thiếu'));
    expect(find.text('Không đủ tồn kho'), findsOneWidget);
    expect(find.text(shortage), findsOneWidget);
    expect(find.byKey(const ValueKey('short-reason-needed')), findsOneWidget);
    expect(tester.widget<FilledButton>(checkout()).onPressed, isNull);

    final reason = find.widgetWithText(TextField, 'Lý do bán vượt tồn');
    await tester.enterText(reason, 'về');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(checkout()).onPressed, isNull);
    await tester.enterText(reason, 'Hàng đang về');
    await tester.pumpAndSettle();
    await tester.tap(checkout());
    await tester.pumpAndSettle();
    expect(find.text('Không đủ tồn kho. Bạn có muốn tiếp tục bán?'), findsOneWidget);
    expect(find.textContaining('$shortage\nLý do: Hàng đang về'), findsOneWidget);
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(shop.data.orders, isEmpty);
    expect(shop.data.product(product.id).available, available);

    await tester.tap(checkout());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(shop.data.orders.single['negativeReason'], 'Hàng đang về');
    expect(shop.data.product(product.id).available, available - perLine * 2);
    expect(shop.data.audit.first['action'], 'Chốt đơn vượt tồn');
    expect(shop.data.audit.first['detail'], contains('Hàng đang về'));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a reason left from a short cart is not saved on a stocked sale', (tester) async {
    final shop = await showCart(tester);
    final line = shop.cart.single;
    final product = shop.data.product(line.productId);
    shop.cart[0] = CartLine(product.id, product.available + 10000);
    shop.update();
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Lý do bán vượt tồn'), 'Hàng đang về');
    shop.cart[0] = line;
    shop.update();
    await tester.pumpAndSettle();
    expect(find.text('Không đủ tồn kho'), findsNothing);
    await tester.tap(checkout());
    await tester.pumpAndSettle();
    expect(find.text('Xác nhận chốt đơn?'), findsOneWidget);
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(shop.data.orders.single['negativeReason'], '');
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('rejects changed line with the same total after confirmation opens', (tester) async {
    final shop = await showCart(tester);
    final original = shop.cart.single;
    final total = shop.subtotal;
    final stock = shop.data.product(original.productId).stock;
    await tester.tap(checkout());
    await tester.pumpAndSettle();
    shop.cart[0] = CartLine(original.productId, original.area, note: 'Đổi ghi chú');
    shop.update();
    expect(shop.subtotal, total);
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(find.text('Giỏ hoặc thông tin đơn đã đổi. Xác nhận lại.'), findsOneWidget);
    expect(shop.data.orders, isEmpty);
    expect(shop.data.product(original.productId).stock, stock);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });
}
