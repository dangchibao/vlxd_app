import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

const _owner = Actor('owner', Role.owner);

Matcher _says(String part) => throwsA(
  predicate(
    (Object? e) => e is ArgumentError && '${e.message}'.contains(part),
    'nói "$part"',
  ),
);

Product _product({
  String code = 'MOI-1',
  String name = 'Hàng thử',
  int price = 1000,
  int minimum = 0,
}) => Product(
  id: 'moi',
  code: code,
  name: name,
  size: '',
  supplier: '',
  price: price,
  ratio: 0,
  minimum: minimum,
);

void main() {
  test('Số lượng kiểu ngăn hàng nghìn bị từ chối, số lẻ vẫn đọc được', () {
    for (final grouped in ['1.000', '2.000', '10.000', ' 500.000 ']) {
      expect(decimal(grouped).isNaN, isTrue, reason: grouped);
    }
    expect(decimal('1,5'), 1.5);
    expect(decimal('1.5'), 1.5);
    expect(decimal('1.125'), 1.125);
    expect(decimal('0.000'), 0);
    expect(decimal('1000'), 1000);
    expect(decimal('1,000'), 1);
    expect(decimal('abc').isNaN, isTrue);
    expect(decimal('').isNaN, isTrue);
  });

  test('Sản phẩm thiếu hoặc sai: báo đúng ô cần sửa, không lưu', () {
    final d = ShopData.sample();
    final count = d.products.length;
    expect(() => d.saveProduct(_product(name: '  '), _owner), _says('tên sản phẩm'));
    expect(() => d.saveProduct(_product(code: 'có dấu'), _owner), _says('Mã sản phẩm'));
    expect(() => d.saveProduct(_product(price: -1), _owner), _says('giá bán'));
    expect(() => d.saveProduct(_product(minimum: -1), _owner), _says('Ngưỡng tồn'));
    expect(d.products, hasLength(count));
  });

  test('Đơn bán và lương nhập sai: báo rõ, không đổi dữ liệu', () {
    final d = ShopData.sample();
    Json sell({int paid = 0, int ship = 0, bool empty = false}) => d.checkout(
      requestId: 'thu',
      lines: empty ? const [] : const [CartLine('PR6060VD', 14400)],
      customerId: 'KH001',
      paid: paid,
      ship: ship,
      hold: false,
      actor: _owner,
    );
    expect(() => sell(empty: true), _says('chưa có mặt hàng'));
    expect(() => sell(paid: -1), _says('tiền thu'));
    expect(() => sell(ship: -1), _says('phí giao'));
    expect(d.orders.where((o) => o['requestId'] == 'thu'), isEmpty);

    d.payroll.add({
      'id': 'l1',
      'name': 'Thợ',
      'period': '12/2026',
      'salary': 100,
      'advance': 0,
    });
    expect(() => d.setSalary('l1', -1, 0, _owner), _says('từ 0 đ'));
    expect(() => d.setSalary('l1', 100, 101, _owner), _says('không được lớn hơn'));
    expect(d.payroll.last['salary'], 100);
  });
}
