import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/domain/business_ledger.dart';

void main() {
  const owner = Actor('owner', Role.owner);
  for (final paid in [0, 30000, 100000]) {
    test('receipt with settlement $paid', () {
      final product = Product(
        id: 'p',
        code: 'P',
        name: 'Gạch',
        size: '60x60',
        supplier: 'NCC',
        price: 150000,
        ratio: 10000,
      );
      final d = ShopData.empty()..products.add(product);
      BusinessLedger.saveSupplier(
        d,
        owner,
        id: 'vendor',
        supplierId: 'vendor',
        expectedEventId: null,
        name: 'NCC',
        contact: '',
        phone: '',
        address: '',
        active: true,
      );
      void receive([String supplierId = 'vendor']) =>
          BusinessLedger.receiveWithSettlement(
            d,
            owner,
            id: 'r',
            productId: 'p',
            quantity: 10000,
            unitCost: 100000,
            receiptDate: DateTime.now(),
            supplierId: supplierId,
            paid: paid,
            method: 'cash',
            expectedRatio: product.ratio,
            expectedUnit: product.unit,
            expectedSecondaryUnit: product.hasPackConversion
                ? product.secondaryUnit
                : '',
          );
      expect(() => receive(''), throwsArgumentError);
      expect(product.stock, 0);
      receive();
      final bill = BusinessLedger.of(d, 'supplierBill').single;
      expect(bill['ref'], d.stockMoves.single['id']);
      expect(d.stockMoves.single['supplierId'], 'vendor');
      expect(BusinessLedger.suppliers(d).single['code'], 'NCC-001');
      expect(BusinessLedger.supplierDue(d, bill), 100000 - paid);
      expect(product.stock, 10000);
      expect(BusinessLedger.sum(BusinessLedger.of(d, 'supplierPay')), paid);
      expect(receive, throwsStateError);
      expect(product.stock, 10000);
    });
  }

  test('auto-code rejects duplicate names and remains scoped to each shop', () {
    final storeA = ShopData.empty(), storeB = ShopData.empty();
    void add(ShopData store, String id, String name) =>
        BusinessLedger.saveSupplier(
          store,
          owner,
          id: id,
          supplierId: id,
          expectedEventId: null,
          name: name,
          contact: '',
          phone: '',
          address: '',
          active: true,
        );
    add(storeA, 'one', 'Nhà Cung Cấp');
    expect(() => add(storeA, 'two', '  nhà   cung cấp  '), throwsStateError);
    add(storeA, 'two', 'Đá xây dựng');
    add(storeB, 'two', 'Nhà Cung Cấp');
    expect(BusinessLedger.suppliers(storeA).map((row) => row['code']), [
      'NCC-001',
      'NCC-002',
    ]);
    expect(BusinessLedger.suppliers(storeB).single['code'], 'NCC-001');
  });
}
