// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/ui/app.dart';

void main() {
  const columns = <Object?>[
    'Mã đơn', 'Mã phiếu', 'Ngày thu / chi', 'Khách hàng', 'Số tiền',
    'Đã hủy', 'Người thu', 'Lý do điều chỉnh', 'Quỹ', 'Loại chứng từ',
    'Liên kết gốc',
  ];
  for (final (width, scale) in [
    for (final w in [320.0, 390.0, 430.0, 768.0, 1024.0, 1280.0, 1366.0, 1440.0, 1600.0, 1920.0])
      for (final s in [1.0, 1.25, 1.45]) (w, s),
  ]) {
    testWidgets('Payment ledger stays bounded and actions work at $width / $scale', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final reason = List.filled(30, 'Hoàn tiền ngoài hệ thống, đối chiếu chứng từ.').join(' ');
      final row = <Object?>[
        'DH-3', '12345678-1234-4234-abcd-1234567890ab', '2026-11-29',
        'Khách hàng có tên rất dài để kiểm thử', -170000, 'Không',
        '87654321-1234-4234-abcd-1234567890ab', reason, null,
        'saleRefund', 'DH-3',
      ];
      final before = List<Object?>.of(row);
      List<Object?>? detail;
      List<Object?>? adjustment;
      await tester.pumpWidget(MaterialApp(builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!), home: Scaffold(body: ListView(
        padding: const EdgeInsets.all(16),
        children: [PaymentLedgerTable(columns: columns, rows: [row],
          onDetail: (value) => detail = value,
          onAdjust: (value) => adjustment = value,
          hasDraft: (_) => false)],
      ))));
      await tester.pumpAndSettle();
      final table = find.byKey(ValueKey((width - 32) / scale < 850 ? 'payment-ledger-cards' : 'payment-ledger-table'));
      expect(table, findsOneWidget);
      final bounds = tester.getRect(table);
      expect(bounds.left, greaterThanOrEqualTo(16));
      expect(bounds.right, lessThanOrEqualTo(width - 16 + .01));
      expect(find.text(ledgerDisplayValue(columns, row, 1)), findsOneWidget);
      expect(find.text(money(-170000)), findsOneWidget);
      expect(find.textContaining('Chưa xác định'), findsOneWidget);
      expect(find.byType(DataTable), findsNothing);
      if ((width - 32) / scale >= 850) {
        expect(bounds.left, closeTo(16, .5));
        expect(bounds.right, closeTo(width - 16, .5));
        final heading = tester.getCenter(find.text('Số tiền'));
        final amount = tester.getCenter(find.text(money(-170000)));
        expect(amount.dx, closeTo(heading.dx, .5));
      }
      if ((width - 32) / scale >= 1250) {
        expect(find.text('Lý do điều chỉnh'), findsOneWidget);
        expect(find.text(reason), findsOneWidget);
        expect(tester.widget<Text>(find.text(reason)).overflow, TextOverflow.ellipsis);
      }
      for (final label in ['Chi tiết', 'Điều chỉnh']) {
        final action = find.byTooltip(label);
        expect(action, findsOneWidget);
        expect(tester.getRect(action).right, lessThanOrEqualTo(bounds.right + .01));
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(detail, same(row));
      expect(adjustment, same(row));
      expect(detail![7], reason);
      expect(row, before);
    });
  }

  testWidgets('Large text falls back to cards and preserves action access', (tester) async {
    tester.view.physicalSize = const Size(1024, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final row = <Object?>['DH-1', 'payment-1', '2026-11-29', 'Khách lẻ',
      100000, 'Có', 'Chủ cửa hàng', 'Ghi chú', 'cash', 'salePayment', 'DH-1'];
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.45)),
        child: child!,
      ),
      home: Scaffold(body: ListView(children: [PaymentLedgerTable(
        columns: columns, rows: [row], onDetail: (_) {}, onAdjust: (_) {},
        hasDraft: (_) => true,
      )])),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('payment-ledger-cards')), findsOneWidget);
    expect(find.text('Đã hủy: Có'), findsOneWidget);
    expect(find.byIcon(Icons.sticky_note_2_outlined), findsOneWidget);
    final action = find.byTooltip('Chi tiết');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
