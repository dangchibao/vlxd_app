// A product photo scrolled away and back must not be decoded a second time.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

// 1x1 PNG.
const _photo =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

void main() {
  testWidgets('the same photo keeps one decoded image', (tester) async {
    final product = ShopData.sample().products.first..images.insert(0, _photo);

    Future<Object> shownKey() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(width: 64, height: 88, child: ProductPicture(product)),
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image)).image;
      return image.obtainKey(ImageConfiguration.empty);
    }

    final first = await shownKey();
    // The list drops the row, then builds it again.
    await tester.pumpWidget(const SizedBox());
    final second = await shownKey();
    expect(second, first);
  });
}
