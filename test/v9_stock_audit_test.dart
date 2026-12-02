import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/domain/shop.dart';

void main() {
  const actor = Actor('review', Role.owner);
  for (final fulfil in [true, false]) {
    test('held allocation is validated across lines before $fulfil', () {
      final data = ShopData.sample();
      final order = data.checkout(
        requestId: 'shared',
        lines: [const CartLine('PR6060VD', 20000)],
        customerId: 'KH001',
        paid: 0,
        ship: 0,
        hold: true,
        actor: actor,
      );
      final line = order['lines'].first;
      final allocation = line['allocations'].first;
      line['area'] = 10000;
      allocation['area'] = 10000;
      order['lines'].add(jsonDecode(jsonEncode(line)));
      final lot = data
          .product('PR6060VD')
          .lots
          .singleWhere((x) => x['id'] == allocation['lot']);
      lot['reserved'] = 15000;
      final before = jsonEncode(data.toJson());
      expect(
        () => fulfil
            ? data.fulfilHeld(order['id'], actor)
            : data.cancelHeld(order['id'], 'Khách hủy', actor),
        throwsStateError,
      );
      expect(jsonEncode(data.toJson()), before);
    });
  }

  test(
    'full return rejects mismatched allocations without refund or restock',
    () {
      final data = ShopData.sample();
      final order = data.checkout(
        requestId: 'return',
        lines: [const CartLine('PR6060VD', 10000)],
        customerId: 'KH001',
        paid: 1000,
        ship: 0,
        hold: false,
        actor: actor,
      );
      order['lines'].first['allocations'].first['area'] = 10001;
      final before = jsonEncode(data.toJson());
      expect(
        () => data.returnSoldOrder(
          order['id'],
          'Khách trả hàng',
          actor,
          cashWasReturned: true,
        ),
        throwsStateError,
      );
      expect(jsonEncode(data.toJson()), before);
    },
  );

  test('seed 9029: fulfil and cancellation preserve stock, debt and net cash on retries', () {
    final random = Random(9029);
    for (var i = 0; i < 80; i++) {
      final data = ShopData.sample();
      final product = data.product('PR6060VD');
      final stock = product.stock;
      final available = product.available;
      final quantity = 1 + random.nextInt(10000);
      final order = data.checkout(
        requestId: 'held-$i',
        lines: [CartLine(product.id, quantity)],
        customerId: 'KH001',
        paid: 0,
        ship: 7000,
        hold: true,
        actor: actor,
      );
      expect(product.available, available - quantity);
      final fulfil = random.nextBool();
      for (var retry = 0; retry < 2; retry++) {
        if (fulfil) {
          data.fulfilHeld(order['id'], actor);
        } else {
          data.cancelHeld(order['id'], 'Khách hủy', actor);
        }
        expect(product.stock, stock - (fulfil ? quantity : 0));
        expect(product.available, available - (fulfil ? quantity : 0));
        expect(
          data.debt('KH001'),
          fulfil ? ((quantity * 240000 + 5000) ~/ 10000) + 7000 : 0,
        );
        expect(ShopData.netCollected(order), 0);
      }
    }
  });
}
