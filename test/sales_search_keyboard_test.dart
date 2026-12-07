// The on-screen keyboard must not move the sales search field elsewhere.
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

  Future<ShopController> openSales(WidgetTester tester, Size size) async {
    Get.testMode = true;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shop = Get.put(ShopController(MemoryRepository(), ShopData.sample()))
      ..enterDemo(Role.sales);
    shop.navigate(2);
    await tester.pumpWidget(const BayHaiApp());
    await tester.pumpAndSettle();
    return shop;
  }

  EditableTextState editor(WidgetTester tester) =>
      tester.state<EditableTextState>(find.byType(EditableText).first);

  Future<void> typeWhileKeyboardOpens(
    WidgetTester tester,
    Future<void> Function() openKeyboard,
  ) async {
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    final before = editor(tester);
    expect(before.widget.focusNode.hasFocus, isTrue);

    await openKeyboard();
    await tester.pumpAndSettle();

    // Same field, still focused: the keyboard stays open.
    expect(identical(editor(tester), before), isTrue);
    expect(editor(tester).widget.focusNode.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField).first, 'Gạch ốp lát');
    await tester.pump();
    expect(Get.find<ShopController>().query, 'Gạch ốp lát');
    expect(editor(tester).widget.focusNode.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  }

  testWidgets('iPhone keyboard reported as an inset keeps the search field', (
    tester,
  ) async {
    await openSales(tester, const Size(390, 700));
    await typeWhileKeyboardOpens(tester, () async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    });
  });

  testWidgets('a browser that shrinks the page keeps the search field', (
    tester,
  ) async {
    await openSales(tester, const Size(390, 700));
    await typeWhileKeyboardOpens(tester, () async {
      tester.view.physicalSize = const Size(390, 364);
    });
  });

  testWidgets('a tablet keeps its layout while typing', (tester) async {
    await openSales(tester, const Size(820, 700));
    await typeWhileKeyboardOpens(tester, () async {
      tester.view.physicalSize = const Size(820, 380);
    });
  });

  testWidgets('a low screen scrolls the actions, not the search field', (
    tester,
  ) async {
    await openSales(tester, const Size(390, 380));
    final list = find.byKey(const ValueKey('mobile-sales-product-list'));
    expect(
      find.descendant(of: list, matching: find.byType(TextField)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: list,
        matching: find.byKey(const ValueKey('mobile-sales-actions')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the whole cart can be scrolled above the iPhone keyboard', (
    tester,
  ) async {
    final shop = await openSales(tester, const Size(390, 700));
    final product = shop.visibleProducts.first;
    shop.cart.add(CartLine(product.id, product.quantityStep));
    shop.update();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mobile-sales-open-cart')));
    await tester.pumpAndSettle();

    final cart = find.byKey(const ValueKey('compact-cart-scroll'));
    final field = find.descendant(of: cart, matching: find.byType(EditableText));
    await tester.tap(field.first);
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await tester.pumpAndSettle();
    expect(tester.getRect(field.first).bottom, lessThanOrEqualTo(364));

    // The last rows, with the checkout buttons, must be reachable too.
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: cart, matching: find.byType(Scrollable)).first,
        )
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(tester.getRect(cart).bottom, lessThanOrEqualTo(364));
    expect(tester.takeException(), isNull);
  });
}
