// Match the Material widgets and fonts used by BayHaiApp.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'shop_test.dart' show MemoryRepository;

const goldenFont = 'VlxdGolden';

ButtonStyle? withGoldenFont(ButtonStyle? style) => style?.copyWith(
  textStyle: WidgetStateProperty.resolveWith(
    (states) => (style.textStyle?.resolve(states) ?? const TextStyle())
        .copyWith(fontFamily: goldenFont),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(goldenFont)
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf')))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  tearDown(() => Get.reset());

  for (final size in [
    const Size(390, 844),
    const Size(768, 1024),
    const Size(1440, 900),
  ]) {
    testWidgets('demo entry golden at ${size.width.toInt()}', (tester) async {
      Get.testMode = true;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Get.put(ShopController(MemoryRepository(), ShopData.sample()));
      await tester.pumpWidget(
        BayHaiApp(
          home: Builder(
            builder: (context) {
              final theme = Theme.of(context);
              return Theme(
                data: theme.copyWith(
                  textTheme: theme.textTheme.apply(fontFamily: goldenFont),
                  filledButtonTheme: FilledButtonThemeData(
                    style: withGoldenFont(theme.filledButtonTheme.style),
                  ),
                  outlinedButtonTheme: OutlinedButtonThemeData(
                    style: withGoldenFont(theme.outlinedButtonTheme.style),
                  ),
                ),
                child: const LoginPage(),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Dùng thử với vai trò Chủ'), findsOneWidget);
      await expectLater(
        find.byType(BayHaiApp),
        matchesGoldenFile('goldens/uiux-demo-${size.width.toInt()}.png'),
      );
    });
  }
}
