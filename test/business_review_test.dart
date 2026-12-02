import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/domain/business_review.dart';
import 'package:vlxd_app/domain/shop.dart';

void main() {
  final start = DateTime(2026, 11), end = DateTime(2026, 11, 30);
  ShopData fixture() => ShopData.empty()
    ..orders.add({
      'id': 'sample', 'status': 'Đã bán', 'at': '2026-11-10T10:00:00Z',
      'total': 100000, 'lines': [
        {'area': 10000, 'allocations': [<String, dynamic>{'area': 10000, 'cost': 60000, 'lot': 'L1'}]},
      ],
    })
    ..payroll.add({'id': 'P1', 'period': '11/2026', 'salary': 10000, 'advance': 4000})
    ..deliveries.add({'id': 'D1', 'status': 'Đã xong', 'finishedAt': '2026-11-10T10:00:00Z', 'cost': 5000});
  test('Salary is an expense, advance does not deduct twice', () {
    final r = BusinessReview.calculate(fixture(), start, end);
    expect(r.rows.skip(1).map((v) => v[1]).toList(),
        [100000, 60000, 40000, 10000, 4000, 6000, 5000, 0, 0, 25000]);
  });
  test('Unknown cost is not zero', () {
    final data = fixture();
    data.orders.first['lines'][0]['allocations'][0]['cost'] = null;
    final r = BusinessReview.calculate(data, start, end);
    expect(r.rows[2][1], isNull);
    expect(r.rows.last[1], isNull);
  });
  test('A daily report does not invent a daily wage', () {
    final r = BusinessReview.calculate(fixture(), DateTime(2026,11,10), DateTime(2026,11,10));
    expect(r.rows[4][1], isNull);
    expect(r.rows.last[1], isNull);
  });
  test('Archived payroll is not assumed canceled', () {
    final data = fixture();
    data.payroll.first['archived'] = true;
    expect(BusinessReview.calculate(data,start,end).rows[4][1],isNull);
  });
}

