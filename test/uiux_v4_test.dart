import 'dart:convert';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/data/store_profile.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';
import 'shop_test.dart' show MemoryRepository;

void main() {
  tearDown(() => Get.reset());
  test('Numeric display aliases keep the underlying ID intact and store prefix', () {
    final originalStore = StoreProfile.current;
    try {
      StoreProfile.current = StoreProfile.bayHai;
      const id = '12345678-1234-4234-abcd-1234567890ab';
      final a = readableDocumentCode('BG', id);
      expect(a, matches(RegExp(r'^BH-BG-\d{12}$')));
      expect(readableDocumentCode('BG', id), a);
      expect(readableDocumentCode('BG', '$id-2'), isNot(a));
      expect(readableDocumentCode('GH', 'GH-000000ff'), 'BH-GH-000000000255');
      expect(readableDocumentCode('HD', 'DH-3'), 'BH-HD-000003');
      StoreProfile.current = StoreProfile.haiSoc;
      expect(readableDocumentCode('BG', id), a.replaceFirst('BH-', 'HS-'));
    } finally {
      StoreProfile.current = originalStore;
    }
  });
  testWidgets('Saved quotes open a bounded dialog without mutating cart or data', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Get.testMode = true;
    final c = Get.put(ShopController(MemoryRepository(), ShopData.sample()))..enterDemo(Role.owner);
    c.navigate(2);
    final before = jsonEncode(c.data.toJson());
    await tester.pumpWidget(const BayHaiApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-saved-quotes')));
    await tester.pumpAndSettle();
    final workspace = find.byKey(const ValueKey('saved-quotes-workspace'));
    expect(workspace, findsOneWidget);
    expect(tester.getSize(workspace).width, lessThanOrEqualTo(860));
    expect(tester.getSize(workspace).height, lessThanOrEqualTo(460));
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    expect(workspace, findsNothing);
    expect(jsonEncode(c.data.toJson()), before);
    expect(tester.takeException(), isNull);
  });
}
