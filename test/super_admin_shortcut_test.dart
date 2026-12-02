// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/data/store_profile.dart';
import 'package:vlxd_app/ui/store_selection.dart';

void main() {
  for (final size in [const Size(320, 640), const Size(390, 844), const Size(1440, 900)]) {
    testWidgets('three choices at ${size.width}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      StoreProfile? selected;
      Uri? opened;
      Future<void> show() => tester.pumpWidget(MaterialApp(
        home: StoreSelectionPage(
          key: UniqueKey(),
          onSelected: (store) async { selected = store; },
          superAdminLauncher: (uri) async { opened = uri; return true; },
        ),
      ));
      await show();
      expect(find.text('Cửa hàng Hai Sóc'), findsOneWidget);
      expect(find.text('Cửa hàng Bảy Hải'), findsOneWidget);
      expect(find.text('Super Admin'), findsOneWidget);
      await tester.ensureVisible(find.text('Super Admin'));
      expect(tester.getCenter(find.text('Super Admin')).dy,
          greaterThan(tester.getCenter(find.text('Cửa hàng Bảy Hải')).dy));
      await tester.tap(find.text('Super Admin'));
      await tester.pumpAndSettle();
      expect(opened, Uri.parse('https://vlxd-admin.pages.dev'));
      expect(selected, isNull);
      await tester.ensureVisible(find.text('Cửa hàng Hai Sóc'));
      await tester.tap(find.text('Cửa hàng Hai Sóc'));
      expect(selected, StoreProfile.haiSoc);
      await show();
      await tester.ensureVisible(find.text('Cửa hàng Bảy Hải'));
      await tester.tap(find.text('Cửa hàng Bảy Hải'));
      expect(selected, StoreProfile.bayHai);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('failed browser launch allows retry', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(home: StoreSelectionPage(
      onSelected: (_) async {},
      superAdminLauncher: (_) async => ++attempts > 1,
    )));
    await tester.ensureVisible(find.text('Super Admin'));
    await tester.tap(find.text('Super Admin'));
    await tester.pumpAndSettle();
    expect(find.text('Không mở được Super Admin. Hãy thử lại.'), findsOneWidget);
    await tester.tap(find.text('Super Admin'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Không mở được Super Admin. Hãy thử lại.'), findsNothing);
  });
}
