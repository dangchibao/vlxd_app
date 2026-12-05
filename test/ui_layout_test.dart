import 'dart:io';

import 'package:flutter/services.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'shop_test.dart' show MemoryRepository;

ShopData _debts() {
  final d = ShopData.sample();
  d.customers.insert(0, {
    'id': 'dai',
    'name':
        'Công ty trách nhiệm hữu hạn xây dựng và trang trí nội thất Bảy Hải',
    'phone': '0900000000',
    'receivableAdjustment': 8336687350,
  });
  return d;
}

Future<void> _show(
  WidgetTester tester,
  Size size,
  Widget page,
  ShopData d,
) async {
  Get.testMode = true;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  Get.put(ShopController(MemoryRepository(), d)).enterDemo(Role.owner);
  await tester.pumpWidget(
    GetMaterialApp(
      theme: ThemeData(fontFamily: 'Roboto'),
      home: Scaffold(body: page),
    ),
  );
  await tester.pumpAndSettle();
}

/// Real glyph widths; the default test font is far wider than any shipped one.
Future<void> _loadFont() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? 'D:/development/flutter';
  final fonts = '$root/bin/cache/artifacts/material_fonts';
  final loader = FontLoader('Roboto');
  for (final name in ['Roboto-Regular.ttf', 'Roboto-Bold.ttf']) {
    final bytes = await File('$fonts/$name').readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

void main() {
  setUpAll(_loadFont);
  tearDown(Get.reset);

  // 1366×768, Windows 1920 at 125%, a tablet and a full desktop.
  for (final width in [768.0, 1024.0, 1366.0, 1536.0, 1920.0]) {
    testWidgets(
      'Công nợ khách: thấy Còn nợ mà không phải cuộn ngang ($width)',
      (tester) async {
        await _show(tester, Size(width, 900), const DebtPage(), _debts());
        final table = find.byType(DataTable);
        if (table.evaluate().isEmpty) {
          expect(find.textContaining('Còn nợ: 8'), findsWidgets);
        } else {
          final header = find.descendant(
            of: table.first,
            matching: find.text('Trạng thái'),
          );
          final scroll = tester.state<ScrollableState>(
            find
                .ancestor(of: table.first, matching: find.byType(Scrollable))
                .first,
          );
          expect(scroll.position.axis, Axis.horizontal);
          expect(
            scroll.position.maxScrollExtent,
            0,
            reason: 'bảng rộng hơn khung',
          );
          expect(tester.getTopRight(header).dx, lessThanOrEqualTo(width));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final width in [768.0, 1024.0, 1366.0, 1920.0]) {
    testWidgets('Hóa đơn: cột tiền nằm trong màn hình ($width)', (tester) async {
      final d = _debts();
      final order = d.checkout(
        requestId: 'dai',
        lines: const [CartLine('PR6060VD', 14400)],
        customerId: 'dai',
        paid: 0,
        ship: 8336687350,
        hold: false,
        actor: const Actor('owner', Role.owner),
      );
      await _show(tester, Size(width, 900), const InvoicesPage(), d);
      final table = find.byType(DataTable);
      if (table.evaluate().isEmpty) {
        expect(find.text('Còn nợ: '), findsWidgets);
      } else {
        final scroll = tester.state<ScrollableState>(
          find
              .ancestor(of: table, matching: find.byType(Scrollable))
              .first,
        );
        expect(scroll.position.axis, Axis.horizontal);
        expect(
          scroll.position.maxScrollExtent,
          lessThan(1),
          reason: 'bảng rộng hơn khung',
        );
      }
      expect(find.textContaining(money(order['total'])), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Cửa sổ Windows nhỏ nhất vẫn có menu ngang, không tràn', (
    tester,
  ) async {
    Get.testMode = true;
    tester.view.physicalSize = const Size(986, 521);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = Get.put(ShopController(MemoryRepository(), _debts()))
      ..enterDemo(Role.owner);
    await tester.pumpWidget(const BayHaiApp());
    await tester.pumpAndSettle();
    for (var page = 0; page < 6; page++) {
      c.navigate(page);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('desktop-settings')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'trang $page');
    }
  });

  // 200% zoom of a 1366×768 screen leaves about 684×300 for the page; a phone
  // on its side is similar.
  for (final size in const [Size(684, 300), Size(800, 360), Size(1100, 420)]) {
    testWidgets(
      'Bán hàng màn thấp: cuộn tới được sản phẩm và giỏ (${size.width})',
      (tester) async {
        final d = ShopData.sample();
        await _show(tester, size, const SalesPage(), d);
        final first = d.products.firstWhere((p) => p.active);
        final add = find.byKey(ValueKey('mobile-add-to-cart-${first.id}'));
        await tester.scrollUntilVisible(
          add,
          80,
          scrollable: find
              .descendant(
                of: find.byKey(const ValueKey('mobile-sales-product-list')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(add);
        await tester.pumpAndSettle();
        await tester.tap(add);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Giỏ hàng 1366×768: nút chốt đơn nằm trong màn hình', (
    tester,
  ) async {
    final d = ShopData.sample();
    await _show(tester, const Size(1366, 650), const SalesPage(), d);
    Get.find<ShopController>().addCart(d.product('PR6060VD'), 14400);
    await tester.pumpAndSettle();
    final button = find.text('Chốt đơn mẫu');
    expect(button.hitTestable(), findsOneWidget);
    expect(tester.getBottomRight(button).dy, lessThanOrEqualTo(650));
    expect(tester.takeException(), isNull);
  });
}
