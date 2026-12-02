import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/domain/partial_return.dart';
import 'package:vlxd_app/domain/shop.dart';

void main() {
  const owner = Actor('owner', Role.owner);
  const staff = Actor('staff', Role.sales);
  ShopData fixture({int paid = 180000}) {
    final d = ShopData.empty();
    d.products.add(Product(id: 'p', code: 'P', name: 'Gach', size: '60x60',
      supplier: 'NCC', price: 100000, ratio: 10000,
      lots: [{'id': 'L', 'area': 0, 'reserved': 0, 'cost': 60000}]));
    d.customers.add({'id': 'C', 'name': 'Khach', 'phone': ''});
    d.orders.add({'id': 'D', 'customerId': 'C', 'status': 'Đã bán',
      'subtotal': 180000, 'discount': 20000, 'total': 180000, 'ship': 0,
      'payments': [{'id': 'P1', 'amount': paid}],
      'lines': [{'productId': 'p', 'area': 20000, 'amount': 200000,
        'allocations': [{'lot': 'L', 'area': 20000, 'cost': 60000}]}]});
    return d;
  }
  void commit(ShopData d, {String id = 'R1', int quantity = 5000,
      Actor actor = owner, bool confirmed = true, Json? expected}) {
    PartialReturn.commit(d, actor, id: id, expected: expected ?? d.copy().orders.single,
      index: 0, quantity: quantity, reason: 'Khach tra hang',
      cashReturned: confirmed, method: 'cash');
  }
  test('partial returns preserve lot, discount, debt and cumulative refund', () {
    final d = fixture();
    commit(d);
    expect(d.products.single.stock, 5000);
    expect(d.orders.single['total'], 135000);
    expect(d.orders.single['refund'], 45000);
    expect(d.debt('C'), 0);
    commit(d, id: 'R2');
    expect(d.products.single.stock, 10000);
    expect(d.orders.single['total'], 90000);
    expect(d.orders.single['refund'], 90000);
    expect(d.businessEntries.length, 2);
    expect(d.debt('C'), 0);
  });
  test('unpaid partial return reduces debt without cash refund', () {
    final d = fixture(paid: 0);
    commit(d, confirmed: false);
    expect(d.debt('C'), 135000);
    expect(d.orders.single['refund'], 0);
    expect(d.products.single.stock, 5000);
  });
  test('rejected refund, duplicate ID and staff cannot mutate stock', () {
    final d = fixture();
    expect(() => commit(d, confirmed: false), throwsStateError);
    expect(() => commit(d, actor: staff), throwsStateError);
    expect(d.products.single.stock, 0);
    commit(d);
    expect(() => commit(d), throwsStateError);
    expect(d.products.single.stock, 5000);
    expect(d.businessEntries.length, 1);
  });
  test('legacy delivery reference and inconsistent lot prevent return', () {
    final d = fixture();
    d.deliveries.add({'id': 'delivery-D', 'status': 'Đang giao'});
    expect(() => commit(d), throwsStateError);
    d.deliveries.clear();
    d.products.single.lots.single['reserved'] = 1;
    expect(() => commit(d), throwsStateError);
    expect(d.products.single.stock, 0);
    expect(d.businessEntries, isEmpty);
  });
  test('stale order and mismatched line amounts reject without mutation', () {
    final d = fixture();
    final expected = d.copy().orders.single;
    commit(d);
    expect(() => commit(d, id: 'R2', expected: expected), throwsStateError);
    d.orders.single['lines'][0]['amount'] = 1;
    expect(() => commit(d, id: 'R3'), throwsStateError);
    expect(d.products.single.stock, 5000);
  });
}
