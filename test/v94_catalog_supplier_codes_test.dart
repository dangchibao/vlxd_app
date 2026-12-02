import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/domain/business_ledger.dart';

const owner = Actor('owner', Role.owner);
Product product(String id, String name) => Product(id: id, code: id,
    name: 'Hàng $id', size: '', supplier: name, price: 100000, ratio: 0);
void add(ShopData data, String id, String name) => BusinessLedger.saveSupplier(
    data, owner, id: id, supplierId: id, expectedEventId: null, name: name,
    contact: '', phone: '', address: '', active: true);

void main() {
  test('same exact normalized name gets one code, rerun is safe', () {
    final data = ShopData.empty()..products.addAll([
      product('p1', 'Bảo'), product('p2', ' bảo '), product('p3', 'BẢO'),
    ]);
    data.receive('p1', 10000, 80000, DateTime.now(), owner, 'lot1');
    final before = jsonEncode(data.stockMoves);
    final products = jsonEncode(data.products.map((p) => p.toJson()).toList());
    final plan = BusinessLedger.catalogSupplierPlan(data);
    expect(plan.create, ['Bảo']);
    expect(BusinessLedger.createCatalogSuppliers(data, owner, {'Bảo':'ncc1'}), 1);
    expect(BusinessLedger.createCatalogSuppliers(data, owner, {'Bảo':'ncc2'}), 0);
    for (final p in data.products) {
      expect(BusinessLedger.catalogSupplier(data, p)?['code'], 'NCC-001');
    }
    expect(jsonEncode(data.stockMoves), before);
    expect(jsonEncode(data.products.map((p) => p.toJson()).toList()), products);
    expect(BusinessLedger.of(data, 'supplierBill'), isEmpty);
    expect(BusinessLedger.of(data, 'supplierPay'), isEmpty);
    final other = ShopData.empty()..products.add(product('p1', 'Bảo'));
    expect(BusinessLedger.catalogSupplier(other, other.products.single), isNull);
    expect(() => BusinessLedger.createCatalogSuppliers(other, const Actor('seller', Role.sales), {'Bảo':'new'}), throwsStateError);
  });

  test('accent-only similarity is reviewed, not auto-merged or created', () {
    final data = ShopData.empty()..products.addAll([product('p1', 'Bảo'), product('p2', 'Bao')]);
    expect(BusinessLedger.catalogSupplierPlan(data).create, isEmpty);
    expect(BusinessLedger.catalogSupplierPlan(data).review, containsAll(['Bảo', 'Bao']));
    add(data, 's1', 'Bảo');
    expect(BusinessLedger.catalogSupplier(data, data.products.first)?['id'], 's1');
    expect(BusinessLedger.catalogSupplier(data, data.products.last), isNull);
    expect(BusinessLedger.createCatalogSuppliers(data, owner, {'Bao':'s2'}), 0);
  });

  test('linked receipt resolves old name after rename, conflicting evidence stays unresolved', () {
    final data = ShopData.empty()..products.add(product('p1','Bảo'));
    add(data, 's1', 'Bảo');
    BusinessLedger.receiveLinkedStock(data, owner, id: 'r1', productId: 'p1',
      quantity: 10000, unitCost: 80000, receiptDate: DateTime.now(), supplierId: 's1');
    BusinessLedger.saveSupplier(data, owner, id: 's1-edit', supplierId: 's1',
      expectedEventId: 's1', name: 'VLXD Bảo', contact: '', phone: '', address: '', active: true);
    expect(BusinessLedger.catalogSupplier(data, data.products.single)?['label'], 'VLXD Bảo');
    add(data, 's2', 'Bảo');
    expect(BusinessLedger.catalogSupplier(data, data.products.single), isNull);
    expect(BusinessLedger.catalogSupplierPlan(data).review, ['Bảo']);
  });
  test('renamed supplier without receipts does not get recreated by auto migration', () {
    final data = ShopData.empty()..products.add(product('p1','Bảo'));
    add(data, 's1', 'Bảo');
    BusinessLedger.saveSupplier(data, owner, id: 's1-edit', supplierId: 's1',
      expectedEventId: 's1', name: 'VLXD Bảo', contact: '', phone: '', address: '', active: true);
    expect(BusinessLedger.catalogSupplier(data, data.products.single)?['id'], 's1');
    expect(BusinessLedger.catalogSupplierPlan(data).create, isEmpty);
    expect(BusinessLedger.createCatalogSuppliers(data, owner, {'Bảo':'new'}), 0);
    expect(BusinessLedger.suppliers(data).single['code'], 'NCC-001');
    expect(BusinessLedger.of(data, 'supplierBill'), isEmpty);
    expect(data.stockMoves, isEmpty);
  });

}
