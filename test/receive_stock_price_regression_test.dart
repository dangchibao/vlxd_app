// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/domain/unit_rules.dart';
import 'package:vlxd_app/ui/app.dart';

import 'shop_test.dart' show MemoryRepository;
import 'v91_initial_stock_test.dart' show input, tapVisible, type;

void main() {
  testWidgets('Nhập kho yêu cầu giá mua thực tế dù hàng đã có giá bán', (
    tester,
  ) async {
    Get.testMode = true;
    addTearDown(() => Get.reset());
    final shop = Get.put(ShopController(MemoryRepository(), ShopData.sample()))
      ..enterDemo(Role.sales);
    final item = shop.data.product('PR6060VD');
    final before = shop.data.stockMoves.length;
    expect(item.price, greaterThan(0));
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => receiveStock(ctx, item),
              child: const Text('Mở phiếu'),
            ),
          ),
        ),
      ),
    );
    await tapVisible(tester, find.text('Mở phiếu'));
    final qty = 'Số lượng (${item.packUnit})';
    final cost = 'Giá nhập (đ/${item.packUnit})';
    expect(tester.widget<TextField>(input(qty)).controller!.text, isEmpty);
    expect(tester.widget<TextField>(input(cost)).controller!.text, isEmpty);
    await type(tester, qty, '2');
    await tapVisible(tester, find.text('Nhập hàng'));
    expect(
      find.textContaining('Chưa lưu. Vui lòng điền giá nhập'),
      findsOneWidget,
    );
    expect(shop.data.stockMoves.length, before);
    await type(tester, cost, '126000');
    expect(find.textContaining('Giá nhập quy đổi'), findsOneWidget);
    expect(find.text('Tổng tiền nhập: 252.000 đ'), findsOneWidget);
    await tapVisible(tester, find.text('Theo ${item.unit}'));
    expect(find.textContaining('Số lượng quy đổi'), findsNothing);
    expect(find.textContaining('Giá nhập quy đổi'), findsNothing);
    expect(find.text('Tổng tiền nhập: 252.000 đ'), findsOneWidget);
    await tapVisible(tester, find.text('Theo ${item.secondaryUnit}'));
    await tapVisible(tester, find.text('Nhập hàng'));
    expect(shop.data.stockMoves.length, before + 1);
    expect(
      shop.data.stockMoves.first['cost'],
      baseUnitCostFromInput(
        enteredUnitCost: 126000,
        packRatio: item.ratio,
        byPack: item.isSecondaryUnit(item.packUnit),
      ),
    );
  });

  test('gia mua 126000/thung quy doi thanh 84000/m2', () {
    expect(
      baseUnitCostFromInput(
        enteredUnitCost: 126000,
        packRatio: 15000, // 1 thùng = 1.5 m²
        byPack: true,
      ),
      84000,
    );
    expect(
      baseQuantityFromInput(quantity: 10, packRatio: 15000, byPack: true),
      150000, // 15 m², lưu nội bộ 1/10000 m²
    );
    expect(
      baseUnitCostFromInput(
        enteredUnitCost: 90000,
        packRatio: 15000,
        byPack: false,
      ),
      90000,
    );
  });
}
