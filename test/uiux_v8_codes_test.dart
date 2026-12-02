import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/data/store_profile.dart';
import 'package:vlxd_app/ui/app.dart';

void main() {
  test('shared navigation and currency keep Vietnamese accents', () {
    expect(destinations, containsAll(['Bán hàng', 'Công nợ', 'Sổ kinh doanh', 'Lịch sử khách hàng']));
    expect(money(12000), '12.000 đ');
  });

  test('ledger aliases remain stable across views and stores; raw rows unchanged', () {
    final prior = StoreProfile.current;
    addTearDown(() => StoreProfile.current = prior);
    StoreProfile.current = StoreProfile.haiSoc;
    const raw = '12345678-1234-4234-abcd-1234567890ab';
    final lot = <Object?>['KDG', raw];
    final code = ledgerDisplayValue(['Mã hàng', 'Mã lô'], lot, 1);
    expect(code, matches(RegExp(r'^HS-LO-\d{12}$')));
    expect(code, readableDocumentCode('LO', raw));
    expect(ledgerDisplayValue(['Mã khách'], [raw], 0), readableDocumentCode('KH', raw));
    expect(ledgerDisplayValue(['Người thu'], [raw], 0), readableActorCode(raw));
    expect(ledgerDisplayValue(['Người thu'], ['Chủ cửa hàng'], 0), 'Chủ cửa hàng');
    expect(readableDocumentCode('KH', 'abc'), 'KH-X0000ZYEQ');
    expect(readableDocumentCode('HD', 'DH-3'), 'HS-HD-000003');
    const headers = ['Mã đơn', 'Mã phiếu', 'Ngày thu / chi', 'Khách hàng', 'Số tiền', 'Đã hủy', 'Người thu', 'Lý do điều chỉnh', 'Quỹ', 'Loại chứng từ'];
    final row = <Object?>['DH-3', raw, '2026-11-29', 'Khách', -170000, 'Không', raw, '', 'cash', 'saleRefund'];
    expect(ledgerDisplayValue(headers, row, 1), readableDocumentCode('PC', raw));
    expect(ledgerDisplayValue(headers, row, 6), readableDocumentCode('NV', raw));
    expect(row[1], raw);
    expect(row[4], -170000);
    expect(lot[1], raw);
    StoreProfile.current = StoreProfile.bayHai;
    expect(readableDocumentCode('LO', raw), code.replaceFirst('HS-', 'BH-'));
  });
}
