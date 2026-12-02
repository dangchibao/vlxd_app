import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import '../test/shop_test.dart' show MemoryRepository;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('enter demo and open sales without Firebase', (tester) async {
    final shop = Get.put(ShopController(MemoryRepository(), ShopData.sample()));
    addTearDown(() => Get.reset());
    await tester.pumpWidget(const BayHaiApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dùng thử với vai trò Chủ'));
    await tester.pumpAndSettle();
    expect(shop.actor?.canAdmin, isTrue);
    expect(find.text('Tổng quan cửa hàng'), findsOneWidget);
    await tester.tap(find.text('Bán hàng').first);
    await tester.pumpAndSettle();
    expect(shop.page, 2);
    expect(tester.takeException(), isNull);
  });
}
