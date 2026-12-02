import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/domain/business_ledger.dart';

void main() {
  test('separates funds and excludes entries before checkpoint', () {
    final d = ShopData.empty();
    Json entry(String kind, String method, int amount, int hour) => {
      'kind': kind, 'method': method, 'amount': amount,
      'at': '2026-11-26T${hour.toString().padLeft(2, '0')}:00:00Z',
    };
    d.businessEntries.addAll([
      entry('expense', 'cash', 500, 1),
      entry('fundOpen', 'cash', 10000, 2),
      entry('expense', 'cash', 2000, 3),
      entry('expenseReverse', 'cash', 500, 4),
      entry('supplierPay', 'bank', 6000, 5),
    ]);
    d.orders.add({'payments': [{'amount': 3000, 'at': '2026-11-26T06:00:00Z'}]});
    final cash = BusinessLedger.fund(d, 'cash');
    expect(cash.subtotal, 8500);
    expect(cash.unclassifiedReceipts, 3000);
    expect(BusinessLedger.fund(d, 'bank').subtotal, isNull);
    expect(BusinessLedger.fund(d, 'bank').outgoing, 6000);
  });
  test('classified receipts stay in the correct fund', () {
    final d = ShopData.empty();
    d.orders.add({'payments': [
      {'amount': 1200, 'method': 'cash', 'at': '2026-11-26T06:00:00Z'},
      {'amount': 3400, 'method': 'bank', 'at': '2026-11-26T06:00:00Z'},
      {'amount': 50, 'at': '2026-11-26T06:00:00Z'},
    ]});
    expect(BusinessLedger.fund(d, 'cash').incoming, 1200);
    expect(BusinessLedger.fund(d, 'bank').incoming, 3400);
    expect(BusinessLedger.fund(d, 'cash').unclassifiedReceipts, 50);
  });
  test('refund voucher is counted only once', () {
    final d = ShopData.empty();
    d.orders.add({'id': 'D', 'refund': 1000, 'payments': []});
    d.audit.add({'id': 'V', 'target': 'D', 'at': '2026-11-26T06:00:00Z',
      'refundVoucher': {'amount': 1000, 'method': 'Tiền mặt'}});
    final cash = BusinessLedger.fund(d, 'cash');
    expect(cash.outgoing, 1000);
    expect(cash.unclassifiedRefunds, 0);
    expect(BusinessLedger.fund(d, 'bank').outgoing, 0);
  });
}
