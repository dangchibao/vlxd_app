import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/data/demo_repository.dart';
import 'package:vlxd_app/data/firestore_repository.dart';
import 'package:vlxd_app/data/local/app_database.dart';
import 'package:vlxd_app/data/local/cart_draft_repository.dart';
import 'package:vlxd_app/data/sync/auto_recovery_service.dart';
import 'package:vlxd_app/data/sync/checkout_content.dart';
import 'package:vlxd_app/data/sync/firebase_request_verifier.dart';
import 'package:vlxd_app/data/sync/offline_checkout_command.dart';
import 'package:vlxd_app/data/sync/outbox_reconciler.dart';
import 'package:vlxd_app/data/sync/outbox_repository.dart';
import 'package:vlxd_app/domain/shop.dart';

enum _Net {
  ok,
  notSent, // fails before anything is sent
  appliedNoReply, // saved, the reply is lost
  lostNoReply, // never saved, the client cannot tell
  hangBeforeWrite, // the app is killed while sending
  hangAfterWrite, // the app is killed after the server saved
}

class _Server implements TransactionalShopRepository {
  ShopData state = ShopData.sample();
  _Net net = _Net.ok;

  /// Runs while the request is "on the wire".
  Future<void> Function()? onSend;
  Completer<void> reached = Completer<void>();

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
    await onSend?.call();
    if (net == _Net.notSent) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    if (net == _Net.hangBeforeWrite) {
      reached.complete();
      await Completer<void>().future;
    }
    final next = state.copy();
    final result = operation(next, actor);
    if (net == _Net.lostNoReply) throw const UnconfirmedCommit();
    state = next;
    if (net == _Net.appliedNoReply) throw const UnconfirmedCommit();
    if (net == _Net.hangAfterWrite) {
      reached.complete();
      await Completer<void>().future;
    }
    return (data: next.copy(), result: result);
  }

  /// What a server read would answer.
  Future<RequestVerification> verify(String requestId) async {
    final order = state.orders
        .where((o) => o['requestId'] == requestId)
        .firstOrNull;
    return order == null
        ? const RequestVerification(status: RequestVerificationStatus.notFound)
        : RequestVerification(
            status: RequestVerificationStatus.confirmed,
            orderId: '${order['id']}',
            order: order,
          );
  }
}

const _owner = Actor('employee-001', Role.owner);
const _product = 'PR6060VD';

/// Money, stock and documents as the server holds them.
({int orders, int stock, int revenue, int collected, int debt, int moves})
_books(ShopData d) {
  final sold = d.orders.where((o) => o['status'] == 'Đã bán');
  return (
    orders: d.orders.length,
    stock: d.product(_product).available,
    revenue: sold.fold(0, (s, o) => s + (o['total'] as int)),
    collected: d.orders.fold(0, (s, o) => s + ShopData.netCollected(o)),
    debt: sold.fold(
      0,
      (s, o) => s + (o['total'] as int) - ShopData.netCollected(o),
    ),
    moves: d.stockMoves.length,
  );
}

void main() {
  late AppDatabase db;
  late CartDraftRepository drafts;
  late OutboxRepository outbox;
  late _Server server;
  late ShopController c;

  ShopController open([ShopData? data]) {
    final controller = ShopController(server, data ?? server.state.copy());
    controller.attachCheckoutOutbox(outbox);
    controller.attachCartDrafts(drafts);
    controller.actor = _owner;
    return controller;
  }

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    drafts = CartDraftRepository(db);
    outbox = OutboxRepository(db);
    server = _Server();
    c = open();
  });
  tearDown(() async {
    c.onClose();
    await db.close();
  });

  OutboxReconciler reconciler([
    Future<RequestVerification> Function(String)? verify,
  ]) => OutboxReconciler(outbox: outbox, verifyRequest: verify ?? server.verify);

  Future<void> fill({int area = 14400}) async {
    c.addCart(c.data.product(_product), area);
    c.updateDraftForm(
      customerId: 'KH001',
      shippingText: '0',
      paidText: '',
      hold: false,
      negativeReason: '',
    );
    await drafts.flush();
  }

  Future<Json> sell({int paid = 0}) => c.checkout(
    customerId: 'KH001',
    paid: paid,
    paymentMethod: paid > 0 ? 'cash' : null,
    ship: 0,
  );

  Future<String> loseReply({_Net net = _Net.appliedNoReply}) async {
    await fill();
    final id = c.requestId;
    server.net = net;
    await expectLater(sell(), throwsA(isA<CheckoutUnverified>()));
    server.net = _Net.ok;
    return id;
  }

  group('S2/S3: ghi trước khi gửi', () {
    test('Bản ghi bền đã có đủ nội dung ngay trong lúc gửi', () async {
      await fill();
      final id = c.requestId;
      PendingOperation? during;
      server.onSend = () async => during = await outbox.getById(id);

      await sell(paid: 1000);

      expect(during!.status, 'failed');
      expect(during!.attempts, 1);
      expect(during!.lastError, startsWith(OutboxRepository.unverifiedPrefix));
      final sent = OfflineCheckoutCommand.decode(during!.payloadJson);
      expect(sent.lines.single.area, 14400);
      expect(sent.paid, 1000);
      expect(OutboxRepository.canCancel(during!), isFalse);
      // Verified success leaves neither record nor draft behind.
      expect(await outbox.getById(id), isNull);
      await drafts.flush();
      expect(await drafts.read(_owner.id), isNull);
    });

    test('Chưa gửi được: bỏ bản ghi, giỏ vẫn sửa được và lưu offline được', () async {
      await fill();
      final id = c.requestId;
      final before = _books(server.state);
      server.net = _Net.notSent;

      await expectLater(sell(), throwsA(isA<FirebaseException>()));

      expect(await outbox.getById(id), isNull);
      expect(c.cartEditingLocked, isFalse);
      expect(c.requestId, id);
      await c.queueOfflineCheckout(
        outbox: outbox,
        customerId: 'KH001',
        paid: 0,
        ship: 0,
      );
      expect((await outbox.getById(id))!.status, 'pending');
      expect(_books(server.state), before);
    });

    test('Mất phản hồi, vẫn offline: không sửa giỏ, không lập phiếu tạm cùng mã', () async {
      final before = _books(server.state);
      final id = await loseReply();
      final after = _books(server.state);

      expect(c.cartEditingLocked, isTrue);
      expect(c.requestId, id);
      expect(c.cart.single.area, 14400);
      expect(
        () => c.addCart(c.data.product(_product), 14400),
        throwsStateError,
      );
      await expectLater(
        c.queueOfflineCheckout(
          outbox: outbox,
          customerId: 'KH001',
          paid: 0,
          ship: 0,
        ),
        throwsStateError,
      );
      await expectLater(sell(), throwsStateError);
      expect(after.orders, before.orders + 1);
      expect(after.stock, before.stock - 14400);
      expect(after.moves, before.moves + 1);
      expect(after.collected, before.collected);
      expect(after.debt - before.debt, after.revenue - before.revenue);
      expect(_books(server.state), after);

      // Network back: the record matches the invoice and becomes synced.
      expect(await reconciler().reconcile(id), ReconcileResult.confirmed);
      expect((await outbox.getById(id))!.status, 'synced');
      expect(_books(server.state), after);
    });

    test('Mất phản hồi rồi bán cho khách tiếp theo: không mất đơn nào', () async {
      final before = _books(server.state);
      final first = await loseReply();

      await c.startNewCartAfterOfflineSave(outbox: outbox);
      expect(c.requestId, isNot(first));
      expect(c.cartEditingLocked, isFalse);
      await fill(area: 43200);
      final order = await sell();

      expect((order['lines'] as List).single['area'], 43200);
      final after = _books(server.state);
      expect(after.orders, before.orders + 2);
      expect(after.stock, before.stock - 14400 - 43200);
      expect(after.moves, before.moves + 2);
      expect((await outbox.getById(first))!.status, 'failed');
      expect(
        OfflineCheckoutCommand.decode(
          (await outbox.getById(first))!.payloadJson,
        ).lines.single.area,
        14400,
      );
    });

    test('Chưa thấy trên máy chủ không phải là bằng chứng chưa ghi', () async {
      final id = await loseReply(net: _Net.lostNoReply);
      final row = (await outbox.getById(id))!;

      expect(await reconciler().reconcile(id), ReconcileResult.notFound);

      final kept = (await outbox.getById(id))!;
      expect(kept.status, 'failed');
      expect(kept.payloadJson, row.payloadJson);
      expect(OutboxRepository.canCancel(kept), isFalse);
      expect(await outbox.cancelReviewed(kept), isFalse);
      expect(await outbox.getPending(), isEmpty);
      // A reviewed resend keeps the same request ID and content, and never
      // waits in the automatic queue.
      final claimed = (await outbox.claimReviewed(kept))!;
      expect(claimed.id, id);
      expect(claimed.payloadJson, row.payloadJson);
      expect(claimed.status, 'syncing');
      expect(await outbox.getPending(), isEmpty);
    });

    for (final (label, net, saved) in [
      ('trong lúc gửi, máy chủ chưa ghi', _Net.hangBeforeWrite, 0),
      ('sau khi máy chủ ghi, chưa nhận phản hồi', _Net.hangAfterWrite, 1),
    ]) {
      test('Tắt ứng dụng $label', () async {
        await fill();
        final id = c.requestId;
        final before = _books(server.state);
        server.net = net;
        unawaited(sell().then((_) {}, onError: (Object _) {}));
        await server.reached.future;
        server.net = _Net.ok;

        // A new process: same disk, nothing in memory.
        final restarted = open();
        addTearDown(restarted.onClose);
        expect((await outbox.getById(id))!.status, 'failed');
        expect(await restarted.restoreLocalDraft(), isFalse);
        expect(restarted.cart, isEmpty);
        expect((await drafts.read(_owner.id))!['requestId'], id);
        restarted.requestId = id;
        restarted.addCart(restarted.data.product(_product), 14400);
        await expectLater(
          restarted.checkout(customerId: 'KH001', paid: 0, ship: 0),
          throwsStateError,
        );

        expect(
          await reconciler().reconcile(id),
          saved == 1 ? ReconcileResult.confirmed : ReconcileResult.notFound,
        );
        expect(_books(server.state).orders, before.orders + saved);
        expect(_books(server.state).stock, before.stock - 14400 * saved);
      });
    }

    test('Tắt ứng dụng ngay trước khi gửi: bản ghi còn, không tự gửi', () async {
      await fill();
      final id = c.requestId;
      final before = _books(server.state);
      final sending = Completer<void>();
      server.onSend = () {
        sending.complete();
        return Completer<void>().future;
      };
      unawaited(sell().then((_) {}, onError: (Object _) {}));
      await sending.future;
      server.onSend = null;

      final row = (await outbox.getById(id))!;
      expect(row.status, 'failed');
      expect(await outbox.getPending(), isEmpty);
      expect(await reconciler().reconcile(id), ReconcileResult.notFound);
      expect(_books(server.state), before);
    });

    test('Đổi phiên sau khi máy chủ đã ghi: giữ bản ghi để đối chiếu', () async {
      await fill();
      final id = c.requestId;
      server.onSend = () => c.clearSession();

      await expectLater(sell(), throwsA(isA<SessionChangedAfterCommit>()));

      expect(await outbox.getById(id), isNotNull);
      expect(c.cartEditingLocked, isFalse);
      expect(await reconciler().reconcile(id), ReconcileResult.confirmed);
    });
  });

  group('S1: đối chiếu nội dung', () {
    OfflineCheckoutCommand command(
      Json order, {
      int? area,
      String? customerId,
      int? paid,
      num? price,
      String? note,
      String? actorId,
    }) {
      final line = (order['lines'] as List).first as Map;
      return OfflineCheckoutCommand(
        requestId: '${order['requestId']}',
        actorId: actorId ?? '${order['actor']}',
        customerId: customerId ?? '${order['customerId']}',
        lines: [
          OfflineCheckoutLine(
            productId: '${line['productId']}',
            area: area ?? line['area'] as int,
            note: note ?? '${line['note'] ?? ''}',
            saleUnit: '${line['saleUnit'] ?? ''}',
            saleQuantity: line['saleQuantity'] as String?,
            quotedPrice: price ?? line['price'] as num,
            quotedRatio: line['ratio'] as num,
          ),
        ],
        paid: paid ?? 0,
        paymentMethod: (paid ?? 0) > 0 ? 'cash' : null,
        ship: order['ship'] as int,
        hold: false,
        negativeReason: '',
        createdAt: DateTime.now().toUtc(),
      );
    }

    Json savedOrder() => server.state.checkout(
      requestId: 'req-s1',
      lines: [CartLine(_product, 14400)],
      customerId: 'KH001',
      paid: 0,
      ship: 0,
      hold: false,
      actor: _owner,
    );

    test('Khớp hoàn toàn mới được coi là cùng giao dịch', () {
      final order = savedOrder();
      expect(matchesSentCheckout(command(order), order), isTrue);
      for (final different in [
        command(order, area: 28800),
        command(order, customerId: ''),
        command(order, paid: 1000),
        command(order, price: 1),
        command(order, note: 'Giao sáng'),
        command(order, actorId: 'khac'),
      ]) {
        expect(matchesSentCheckout(different, order), isFalse);
      }
      expect(
        matchesSentCheckout(command(order), {...order}..remove('lines')),
        isNull,
      );
    });

    for (final attempts in [0, 1]) {
      test(
        'Cùng mã, nội dung khác (${attempts == 0 ? 'chờ gửi' : 'đã thử gửi'}): giữ bản ghi, báo đối chiếu',
        () async {
          final order = savedOrder();
          final more = command(order, area: 43200);
          await outbox.enqueueCheckout(more);
          if (attempts == 1) {
            await outbox.markFailed(more.requestId, 'uncertain: x');
          }
          final before = _books(server.state);

          expect(
            await reconciler().reconcile(more.requestId),
            ReconcileResult.conflict,
          );

          final row = (await outbox.getById(more.requestId))!;
          expect(OutboxRepository.isConflict(row), isTrue);
          expect(row.lastError, contains('${order['id']}'));
          expect(row.payloadJson, more.encode());
          expect(OutboxRepository.canCancel(row), isFalse);
          expect(await outbox.getPending(), isEmpty);
          expect(await outbox.hasUnsettledOperations(), isTrue);
          expect(_books(server.state), before);
          // Conflicts wait for a person instead of being polled.
          var reads = 0;
          final sweep = AutoRecoveryService(
            outbox: outbox,
            reconciler: reconciler((id) {
              reads++;
              return server.verify(id);
            }),
          );
          expect(await sweep.sweep(actorId: _owner.id), 0);
          expect(reads, 0);
        },
      );
    }

    test('Máy chủ không đưa đủ dữ liệu: chưa xác minh, không đổi bản ghi', () async {
      final order = savedOrder();
      await outbox.enqueueCheckout(command(order));
      final check = reconciler(
        (_) async => RequestVerification(
          status: RequestVerificationStatus.confirmed,
          orderId: '${order['id']}',
        ),
      );

      expect(await check.reconcile('req-s1'), ReconcileResult.uncertain);
      expect((await outbox.getById('req-s1'))!.status, 'pending');
    });
  });

  group('S4: chỉ xóa nháp đã xác minh', () {
    Json savedAs(String requestId) => server.state.checkout(
      requestId: requestId,
      lines: [
        CartLine(_product, 14400),
      ],
      customerId: 'KH001',
      paid: 0,
      ship: 0,
      hold: false,
      actor: _owner,
    );

    Future<void> draft(String requestId, int area) => drafts.save(
      actorId: _owner.id,
      requestId: requestId,
      lines: [
        {'productId': _product, 'area': area, 'note': ''},
      ],
      customerId: 'KH001',
    );

    test('Nháp trùng đơn đã lưu: không khôi phục, vẫn giữ nháp', () async {
      final order = savedAs('req-same');
      await draft('req-same', 14400);
      final restarted = open();
      addTearDown(restarted.onClose);

      await expectLater(
        restarted.restoreLocalDraft(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('${order['id']}'),
          ),
        ),
      );
      expect(restarted.cart, isEmpty);
      expect((await drafts.read(_owner.id))!['requestId'], 'req-same');
    });

    test('Nháp đã sửa so với đơn đã lưu: khôi phục dưới mã mới, không xóa', () async {
      final order = savedAs('req-edit');
      await draft('req-edit', 43200);
      final restarted = open();
      addTearDown(restarted.onClose);

      await expectLater(
        restarted.restoreLocalDraft(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('${order['id']}'),
          ),
        ),
      );
      expect(restarted.cart.single.area, 43200);
      expect(restarted.requestId, isNot('req-edit'));
      await drafts.flush();
      final stored = (await drafts.read(_owner.id))!;
      expect(stored['requestId'], restarted.requestId);
      expect((stored['lines'] as List).single['area'], 43200);
    });

    test('Nháp của giỏ khác không bị xóa theo mã giao dịch cũ', () async {
      await draft('next-customer', 43200);
      await drafts.deleteIfRequest(_owner.id, 'previous');
      expect((await drafts.read(_owner.id))!['requestId'], 'next-customer');
      await drafts.deleteIfRequest(_owner.id, 'next-customer');
      expect(await drafts.read(_owner.id), isNull);
    });

    test('Chốt xong không xóa nháp đã bị giỏ khác ghi đè trong lúc gửi', () async {
      await fill();
      server.onSend = () => draft('other-tab', 43200);

      await sell();
      await drafts.flush();

      expect((await drafts.read(_owner.id))!['requestId'], 'other-tab');
    });
  });
}
