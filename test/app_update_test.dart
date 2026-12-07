import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/data/web_update.dart';
import 'package:vlxd_app/ui/app_update.dart';

class FakeSource implements WebUpdateSource {
  String latest = 'BUILD-OLD-1234';
  String checkResult = 'current';
  int applied = 0;
  void Function(String)? listener;

  void publish(String build) {
    latest = build;
    listener?.call(status());
  }

  @override
  String status() => jsonEncode({
    'ready': latest != 'BUILD-OLD-1234',
    'version': '1.0.20+21',
    'build': 'BUILD-OLD-1234',
    'latest': latest,
  });

  @override
  Future<String> check() async => checkResult;

  @override
  void apply() => applied++;

  @override
  void listen(void Function(String status) onStatus) => listener = onStatus;
}

void main() {
  late FakeSource source;
  late AppUpdate update;
  var busy = false;

  setUp(() {
    busy = false;
    source = FakeSource();
    update = AppUpdate(source, busy: () => busy);
  });

  Future<void> open(WidgetTester tester, {double width = 360}) async {
    tester.view.physicalSize = Size(width, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [update.routes],
        builder: (context, child) =>
            AppUpdateNotice(update: update, child: child!),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                const TextField(),
                AppUpdatePanel(update: update),
              ],
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a new release shows a notice and never reloads by itself', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Có phiên bản mới'), findsNothing);
    await tester.enterText(find.byType(TextField), 'đang nhập');

    source.publish('BUILD-NEW');
    await tester.pump();

    expect(find.text('Có phiên bản mới'), findsOneWidget);
    expect(find.text('Cập nhật ngay'), findsNWidgets(2));
    expect(find.text('đang nhập'), findsOneWidget);
    expect(source.applied, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Để sau" hides this release only', (tester) async {
    await open(tester);
    source.publish('BUILD-NEW');
    await tester.pump();

    await tester.tap(find.text('Để sau'));
    await tester.pump();
    expect(find.text('Có phiên bản mới'), findsNothing);
    source.publish('BUILD-NEW');
    await tester.pump();
    expect(find.text('Có phiên bản mới'), findsNothing);

    source.publish('BUILD-NEWER');
    await tester.pump();
    expect(find.text('Có phiên bản mới'), findsOneWidget);
    expect(source.applied, 0);
  });

  testWidgets('no reload while a transaction is being saved', (tester) async {
    await open(tester);
    source.publish('BUILD-NEW');
    await tester.pump();
    busy = true;

    await tester.tap(find.text('Cập nhật ngay').first);
    await tester.pump();
    await tester.tap(find.text('Cập nhật ngay').first);
    await tester.pump();

    expect(source.applied, 0);
    expect(find.textContaining('Đang xử lý giao dịch'), findsWidgets);
    busy = false;
    await tester.tap(find.text('Cập nhật ngay').first);
    expect(source.applied, 1);
  });

  testWidgets('an open form needs a second tap', (tester) async {
    await open(tester);
    showDialog<void>(
      context: tester.element(find.byType(TextField)),
      builder: (_) => const AlertDialog(content: Text('Phiếu đang nhập')),
    );
    await tester.pumpAndSettle();
    source.publish('BUILD-NEW');
    await tester.pump();

    // The notice stays above the dialog barrier.
    await tester.tap(find.text('Cập nhật ngay').first);
    await tester.pump();
    expect(source.applied, 0);
    expect(find.textContaining('chưa lưu sẽ mất'), findsWidgets);

    await tester.tap(find.text('Cập nhật ngay').first);
    expect(source.applied, 1);
  });

  testWidgets('settings show the version and check on request', (tester) async {
    await open(tester, width: 1200);
    expect(
      find.text('Phiên bản hiện tại: 1.0.20+21 (mã BUILD-OL)'),
      findsOneWidget,
    );

    await tester.tap(find.text('Kiểm tra cập nhật'));
    await tester.pump();
    expect(find.text('Bạn đang dùng phiên bản mới nhất.'), findsOneWidget);

    source.checkResult = 'offline';
    await tester.tap(find.text('Kiểm tra cập nhật'));
    await tester.pump();
    expect(find.textContaining('Chưa có mạng'), findsOneWidget);
    expect(source.applied, 0);
  });

  testWidgets('without a Web bridge there is nothing to update', (_) async {
    final none = AppUpdate(createWebUpdateSource());
    expect(none.supported, isFalse);
    expect(none.showNotice, isFalse);
  });
}
