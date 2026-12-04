import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/data/demo_repository.dart';
import 'package:vlxd_app/data/firestore_repository.dart';
import 'package:vlxd_app/data/local/app_database.dart';
import 'package:vlxd_app/data/local/cart_draft_repository.dart';
import 'package:vlxd_app/data/sync/outbox_repository.dart';
import 'package:vlxd_app/domain/shop.dart';

/// Keeps committed data between calls, like the server does.
class _ServerRepository implements TransactionalShopRepository {
  ShopData state = ShopData.sample();
  @override
  Future<ShopData> load() async => state.copy();
  @override
  Future<void> save(ShopData data) async => throw UnsupportedError('no');
  @override
  Stream<ShopData> watch() => const Stream<ShopData>.empty();
  @override
  Future<({ShopData data, T result})> transact<T>(
    T Function(ShopData data, Actor actor) operation,
    Actor actor,
  ) async {
    final next = state.copy();
    final result = operation(next, actor);
    state = next;
    return (data: next.copy(), result: result);
  }
}

const _owner = Actor('employee-001', Role.owner);
const _product = 'PR6060VD';

/// An earlier attempt with [requestId] reached the server, the reply did not.
Json _savedEarlier(_ServerRepository server, String requestId, ShopController c, int area) {
  // Same line the cart builds (pack unit, product note).
  c.addCart(c.data.product(_product), area);
  final lines = List<CartLine>.from(c.cart);
  c.cart.clear();
  return server.state.checkout(
      requestId: requestId,
      lines: lines,
      customerId: 'KH001',
      paid: 0,
      ship: 0,
      hold: false,
      actor: _owner,
    );
}

void main() {
  group('TransactionAttempt', () {
    test('Web: lỗi bị bọc trong handler được ném lại đúng kiểu', () async {
      final attempt = TransactionAttempt();
      final future = attempt.guard(() async {
        try {
          await attempt.run<void>(() async => throw const RevisionConflict());
        } catch (error) {
          // What FlutterFire Web hands back after the JS promise rejects.
          throw StateError('Dart exception: $error');
        }
      });
      await expectLater(future, throwsA(isA<RevisionConflict>()));
      expect(attempt.commitSent, isFalse);
    });

    test('Native: lỗi gốc đi thẳng, không đổi hành vi', () async {
      final attempt = TransactionAttempt();
      final error = FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
      final future = attempt.guard(
        () => attempt.run<void>(() async => throw error),
      );
      await expectLater(future, throwsA(same(error)));
    });

    test('Handler xong rồi commit lỗi: ghi nhận có thể đã gửi', () async {
      final attempt = TransactionAttempt();
      final future = attempt.guard(() async {
        await attempt.run(() async {});
        throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
      });
      await expectLater(
        future,
        throwsA(isA<FirebaseException>().having((e) => e.code, 'code', 'unavailable')),
      );
      expect(attempt.commitSent, isTrue);
    });

    test('SDK thử lại sau khi mất phản hồi: thấy xung đột, vẫn biết đã gửi', () async {
      final attempt = TransactionAttempt();
      final future = attempt.guard(() async {
        await attempt.run(() async {});
        try {
          await attempt.run<void>(() async => throw const RevisionConflict());
        } catch (error) {
          throw StateError('Dart exception: $error');
        }
      });
      await expectLater(future, throwsA(isA<RevisionConflict>()));
      expect(attempt.commitSent, isTrue);
    });

    test('Hết giờ trên Web: handler chạy muộn không được ghi', () async {
      final attempt = TransactionAttempt();
      final read = Completer<void>();
      late Future<void> lateRun;
      final future = attempt.guard(() async {
        lateRun = attempt.run(() => read.future);
        throw TimeoutException('runTransaction');
      });
      await expectLater(future, throwsA(isA<TimeoutException>()));
      read.complete();
      await expectLater(lateRun, throwsA(isNot(isA<TimeoutException>())));
      expect(attempt.commitSent, isFalse);
    });
  });

  group('Dùng lại requestId đã thành đơn', () {
    late AppDatabase db;
    late CartDraftRepository drafts;
    late OutboxRepository outbox;
    late _ServerRepository server;
    late ShopController c;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      drafts = CartDraftRepository(db);
      outbox = OutboxRepository(db);
      server = _ServerRepository();
      c = ShopController(server, ShopData.sample());
      c.attachCheckoutOutbox(outbox);
      c.attachCartDrafts(drafts);
      c.actor = _owner;
    });
    tearDown(() async {
      c.onClose();
      await db.close();
    });

    test('Giỏ không đổi: trả đúng đơn đã lưu, không tạo thêm', () async {
      final saved = _savedEarlier(server, 'req-same', c, 14400);
      final before = server.state.orders.length;
      c.requestId = 'req-same';
      c.addCart(c.data.product(_product), 14400);

      final order = await c.checkout(customerId: 'KH001', paid: 0, ship: 0);

      expect(order['id'], saved['id']);
      expect(server.state.orders.length, before);
      expect(c.cart, isEmpty);
      expect(c.requestId, isNot('req-same'));
    });

    test('Giỏ đã sửa: không báo thành công, giữ giỏ, đổi mã giao dịch', () async {
      final saved = _savedEarlier(server, 'req-edited', c, 14400);
      final before = server.state.orders.length;
      final stock = server.state.product(_product).available;
      c.requestId = 'req-edited';
      c.addCart(c.data.product(_product), 28800);

      await expectLater(
        c.checkout(customerId: 'KH001', paid: 0, ship: 0),
        throwsA(
          isA<CheckoutAlreadySaved>()
              .having((e) => e.orderId, 'orderId', saved['id'])
              .having((e) => e.message, 'message', contains('${saved['id']}')),
        ),
      );
      expect(server.state.orders.length, before);
      expect(server.state.product(_product).available, stock);
      expect(c.cart.single.area, 28800);
      expect(c.requestId, isNot('req-edited'));
      expect(c.cartEditingLocked, isFalse);
      await drafts.flush();
      expect((await drafts.read(_owner.id))!['requestId'], c.requestId);

      // Người bán đã thấy cảnh báo và bấm lại: tạo đơn mới cho đúng giỏ này.
      final order = await c.checkout(customerId: 'KH001', paid: 0, ship: 0);
      expect(order['id'], isNot(saved['id']));
      expect((order['lines'] as List).single['area'], 28800);
      expect(server.state.orders.length, before + 1);
    });

    test('Đổi khách hoặc tiền thu cũng không được coi là cùng đơn', () async {
      final saved = _savedEarlier(server, 'req-paid', c, 14400);
      final row = (saved['lines'] as List).single as Map;
      final line = CartLine(_product, 14400,
          note: '${row['note'] ?? ''}', saleUnit: '${row['saleUnit'] ?? ''}');
      expect(
        ShopData.sameCheckout(saved, lines: [line],
            customerId: 'KH001', paid: 0, ship: 0, hold: false),
        isTrue,
      );
      expect(
        ShopData.sameCheckout(saved, lines: [line],
            customerId: 'KH001', paid: 1000, paymentMethod: 'cash', ship: 0,
            hold: false),
        isFalse,
      );
      expect(
        ShopData.sameCheckout(saved, lines: [line],
            customerId: '', paid: 0, ship: 0, hold: false),
        isFalse,
      );
      expect(
        ShopData.sameCheckout(saved, lines: [line],
            customerId: 'KH001', paid: 0, ship: 0, hold: true),
        isFalse,
      );
      expect(
        ShopData.sameCheckout(saved,
            lines: [CartLine(_product, 14400, note: 'Giao sáng', saleUnit: line.saleUnit)],
            customerId: 'KH001', paid: 0, ship: 0, hold: false),
        isFalse,
      );
    });

    test('Không khôi phục giỏ nháp đã chốt thành đơn', () async {
      final data = ShopData.sample();
      final saved = data.checkout(
        requestId: 'req-draft',
        lines: [CartLine(_product, 14400)],
        customerId: 'KH001',
        paid: 0,
        ship: 0,
        hold: false,
        actor: _owner,
      );
      await drafts.save(
        actorId: _owner.id,
        requestId: 'req-draft',
        lines: [
          {'productId': _product, 'area': 14400, 'note': ''},
        ],
        customerId: 'KH001',
      );
      final restarted = ShopController(server, data);
      restarted.attachCheckoutOutbox(outbox);
      restarted.attachCartDrafts(drafts);
      restarted.actor = _owner;

      await expectLater(
        restarted.restoreLocalDraft(),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('${saved['id']}'))),
      );
      expect(restarted.cart, isEmpty);
      expect((await drafts.read(_owner.id))!['requestId'], 'req-draft');
      restarted.onClose();
    });
  });
}
