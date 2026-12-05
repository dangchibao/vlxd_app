import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/data/demo_repository.dart';
import 'package:vlxd_app/data/firestore_repository.dart';
import 'package:vlxd_app/data/local/app_database.dart';
import 'package:vlxd_app/data/local/cart_draft_repository.dart';
import 'package:vlxd_app/data/sync/firebase_request_verifier.dart';
import 'package:vlxd_app/data/sync/manual_outbox.dart';
import 'package:vlxd_app/data/sync/offline_book_operation.dart';
import 'package:vlxd_app/data/sync/offline_checkout_command.dart';
import 'package:vlxd_app/data/sync/outbox_reconciler.dart';
import 'package:vlxd_app/data/sync/outbox_repository.dart';
import 'package:vlxd_app/data/sync/sync_engine.dart';
import 'package:vlxd_app/data/sync/sync_failure.dart';
import 'package:vlxd_app/domain/shop.dart';

const _owner = Actor('employee-001', Role.owner);
const _other = Actor('employee-002', Role.sales);
const _product = 'PR6060VD';

class _Server implements TransactionalShopRepository {
  ShopData state = ShopData.sample();
  bool reachable = true;

  /// The next commit is saved or not, but the client never learns which.
  bool? loseNextReply;

  /// Runs while a write is travelling.
  Future<void> Function()? onSend;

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
    if (!reachable) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    final next = state.copy();
    final result = operation(next, actor);
    final lost = loseNextReply;
    loseNextReply = null;
    if (lost == false) throw const UnconfirmedCommit();
    state = next;
    if (lost == true) throw const UnconfirmedCommit();
    return (data: next.copy(), result: result);
  }

  Future<RequestVerification> verify(String requestId) async {
    if (!reachable) {
      return const RequestVerification(
        status: RequestVerificationStatus.uncertain,
      );
    }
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

void main() {
  late AppDatabase db;
  late OutboxRepository outbox;
  late CartDraftRepository drafts;
  late _Server server;
  late ShopController shop;
  late int dispatches;
  String? uid;
  late Actor profile;
  Object? refusal;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    outbox = OutboxRepository(db);
    drafts = CartDraftRepository(db);
    server = _Server();
    shop = ShopController(server, server.state.copy())
      ..attachCheckoutOutbox(outbox)
      ..attachCartDrafts(drafts)
      ..actor = _owner;
    dispatches = 0;
    uid = _owner.id;
    profile = _owner;
    refusal = null;
  });
  tearDown(() async {
    shop.onClose();
    await db.close();
  });

  /// One browser tab or process: its own engine over the same local database.
  ManualOutbox tab() {
    final engine = SyncEngine(
      outbox: outbox,
      dispatcher: (row) async {
        dispatches++;
        if (refusal != null) throw refusal!;
        final command = OfflineCheckoutCommand.decode(row.payloadJson);
        await server.transact(
          (data, actor) => data.checkout(
            requestId: command.requestId,
            lines: [
              for (final line in command.lines)
                CartLine(line.productId, line.area, note: line.note),
            ],
            customerId: command.customerId,
            paid: command.paid,
            paymentMethod: command.paymentMethod,
            ship: command.ship,
            hold: command.hold,
            negativeReason: command.negativeReason,
            actor: actor,
          ),
          _owner,
        );
      },
    );
    return ManualOutbox(
      shop: shop,
      outbox: outbox,
      reconciler: OutboxReconciler(outbox: outbox, verifyRequest: server.verify),
      engine: engine,
      currentUid: () => uid,
      readServerActor: (_) async => profile,
    );
  }

  OfflineCheckoutCommand command(
    String id, {
    int area = 14400,
    String negativeReason = '',
    bool hold = false,
    String actorId = 'employee-001',
  }) => OfflineCheckoutCommand(
    requestId: id,
    actorId: actorId,
    customerId: 'KH001',
    lines: [
      OfflineCheckoutLine(
        productId: _product,
        area: area,
        note: '',
        quotedPrice: server.state.product(_product).price,
        quotedRatio: server.state.product(_product).ratio,
      ),
    ],
    paid: 0,
    ship: 0,
    hold: hold,
    negativeReason: negativeReason,
    createdAt: DateTime.now().toUtc(),
  );

  /// The sale of [held] written into [data], as any send of it would.
  void write(ShopData data, OfflineCheckoutCommand held) => data.checkout(
    requestId: held.requestId,
    lines: [for (final line in held.lines) CartLine(line.productId, line.area)],
    customerId: held.customerId,
    paid: held.paid,
    ship: held.ship,
    hold: held.hold,
    negativeReason: held.negativeReason,
    actor: _owner,
  );

  /// An online sale whose commit never reached the server.
  Future<String> lostSale() async {
    shop.addCart(shop.data.product(_product), 14400);
    final id = shop.requestId;
    server.loseNextReply = false;
    await expectLater(
      shop.checkout(customerId: 'KH001', paid: 0, ship: 0),
      throwsA(isA<CheckoutUnverified>()),
    );
    return id;
  }

  int stock() => server.state.product(_product).available;
  int saved(String id) =>
      server.state.orders.where((o) => o['requestId'] == id).length;
  int reconciliations() => server.state.audit
      .where((row) => '${row['id']}'.startsWith('reconcile-'))
      .length;

  group('Gửi lại thủ công', () {
    test('Đơn chưa ghi: gửi đúng một lần, giữ mã và nội dung', () async {
      final id = await lostSale();
      final payload = (await outbox.getById(id))!.payloadJson;
      final before = stock();

      await tab().send(id);

      final row = (await outbox.getById(id))!;
      expect(row.status, 'synced');
      expect(row.payloadJson, payload);
      expect(saved(id), 1);
      expect(stock(), before - 14400);
      expect(dispatches, 1);
    });

    test('Phiếu thu nợ chờ gửi tay: thu đúng một lần kể cả khi mất phản hồi', () async {
      final order = server.state.checkout(
        requestId: 'debt-sale',
        lines: [CartLine(_product, 14400)],
        customerId: 'KH001',
        paid: 0,
        ship: 0,
        hold: false,
        actor: _owner,
      );
      final payment = OfflineBookOperation(
        type: OfflineBookOperation.payment,
        id: 'thu-1',
        actorId: _owner.id,
        target: '${order['id']}',
        amount: 10000,
        paymentMethod: 'cash',
        expectedCollected: 0,
      );
      await outbox.enqueue(
        id: payment.id,
        operationType: payment.type,
        payloadJson: payment.encode(),
      );
      var sends = 0;
      final actions = ManualOutbox(
        shop: shop,
        outbox: outbox,
        reconciler: OutboxReconciler(
          outbox: outbox,
          verifyRequest: server.verify,
          verifyBook: (command) async => RequestVerification(
            status: server.state.audit.any((row) => row['id'] == command.markerId)
                ? RequestVerificationStatus.confirmed
                : RequestVerificationStatus.notFound,
            orderId: command.target,
          ),
        ),
        engine: SyncEngine(
          outbox: outbox,
          dispatcher: (row) async {
            sends++;
            await server.transact(
              (data, actor) => OfflineBookOperation.decode(row).apply(data, actor),
              _owner,
            );
          },
        ),
        currentUid: () => uid,
        readServerActor: (_) async => profile,
      );
      int collected() => ShopData.collected(
        server.state.orders.firstWhere((o) => o['id'] == order['id']),
      );

      server.loseNextReply = true;
      await expectLater(actions.send(payment.id), throwsStateError);
      expect(collected(), 10000);
      expect((await outbox.getById(payment.id))!.status, 'failed');

      await actions.send(payment.id);
      expect((await outbox.getById(payment.id))!.status, 'synced');
      expect(collected(), 10000);
      expect(sends, 1);
    });

    test('Máy chủ đã có đơn: xác nhận, không gửi thêm', () async {
      await outbox.enqueueCheckout(command('had'));
      await tab().send('had');
      final before = stock();
      await outbox.markFailed('had', 'uncertain: mất phản hồi');
      dispatches = 0;

      expect(await tab().send('had'), contains('Không gửi thêm'));

      expect(dispatches, 0);
      expect(saved('had'), 1);
      expect(stock(), before);
    });

    test('Không tới được máy chủ: không gửi, không đổi bản ghi', () async {
      final id = await lostSale();
      final before = (await outbox.getById(id))!;
      server.reachable = false;

      await expectLater(tab().send(id), throwsStateError);

      expect(await outbox.getById(id), before);
      expect(dispatches, 0);
    });

    test('Lỗi khi đang gửi: giữ nội dung, gửi lại được và chỉ ghi một lần', () async {
      await outbox.enqueueCheckout(command('retry'));
      final payload = (await outbox.getById('retry'))!.payloadJson;
      server.loseNextReply = true; // saved, reply lost

      await expectLater(tab().send('retry'), throwsStateError);
      expect((await outbox.getById('retry'))!.status, 'failed');
      await tab().send('retry');

      expect((await outbox.getById('retry'))!.payloadJson, payload);
      expect((await outbox.getById('retry'))!.status, 'synced');
      expect(saved('retry'), 1);
      expect(dispatches, 1);
    });

    test('Nội dung máy chủ khác: không gửi, chuyển Cần đối chiếu', () async {
      await outbox.enqueueCheckout(command('dup'));
      await tab().send('dup');
      await (db.update(db.pendingOperations)..where((t) => t.id.equals('dup')))
          .write(
            PendingOperationsCompanion(
              status: const Value('failed'),
              payloadJson: Value(command('dup', area: 43200).encode()),
            ),
          );
      dispatches = 0;

      await expectLater(tab().send('dup'), throwsStateError);

      final row = (await outbox.getById('dup'))!;
      expect(OutboxRepository.isConflict(row), isTrue);
      expect(await outbox.claimReviewed(row), isNull);
      expect(OutboxRepository.canCancel(row), isFalse);
      expect(dispatches, 0);
    });

    test('Đơn bán vượt tồn gửi tay ghi đúng một lần, có nhật ký', () async {
      final over = stock() + 14400;
      final held = command('neg', area: over, negativeReason: 'Hàng về mai');
      await outbox.enqueueCheckout(held);

      await tab().send('neg');
      await expectLater(tab().send('neg'), throwsStateError);

      expect(saved('neg'), 1);
      expect(stock(), -14400);
      expect(dispatches, 1);
      expect((await outbox.getById('neg'))!.status, 'synced');
      expect(
        server.state.audit.first['detail'],
        contains('Lý do bán vượt tồn: Hàng về mai'),
      );
    });

    test('Đơn bán vượt tồn mất phản hồi: không gửi lần hai', () async {
      final over = stock() + 14400;
      await outbox.enqueueCheckout(
        command('neg', area: over, negativeReason: 'Hàng về mai'),
      );
      server.loseNextReply = true;
      await expectLater(tab().send('neg'), throwsStateError);

      await tab().send('neg');

      expect(saved('neg'), 1);
      expect(stock(), -14400);
      expect(dispatches, 1);
      expect((await outbox.getById('neg'))!.status, 'synced');
    });

    test('Tài khoản khác bị từ chối', () async {
      await outbox.enqueueCheckout(command('mine'));
      uid = _other.id;
      shop.actor = _other;
      await expectLater(tab().send('mine'), throwsStateError);
      expect((await outbox.getById('mine'))!.status, 'pending');
      expect(dispatches, 0);
    });

    test('Hai thẻ cùng bấm gửi một bản ghi: chỉ một lượt gửi', () async {
      await outbox.enqueueCheckout(command('twice'));
      final release = Completer<void>();
      server.onSend = () => release.future;
      final first = tab().send('twice');
      final second = tab().send('twice');
      final results = Future.wait([
        for (final send in [first, second])
          send.then((_) => true, onError: (Object _) => false),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      release.complete();

      expect((await results).where((ok) => ok).length, 1);
      expect(dispatches, 1);
      expect(saved('twice'), 1);
    });

    test('Đơn đang gửi trực tuyến ở thẻ này không gửi chồng được', () async {
      shop.addCart(shop.data.product(_product), 14400);
      final id = shop.requestId;
      final reached = Completer<void>();
      final release = Completer<void>();
      server.onSend = () {
        reached.complete();
        return release.future;
      };
      final sale = shop.checkout(customerId: 'KH001', paid: 0, ship: 0);
      await reached.future;

      await expectLater(tab().send(id), throwsStateError);

      release.complete();
      await sale;
      expect(saved(id), 1);
      expect(dispatches, 0);
    });

    test('Đóng ứng dụng khi đang gửi: quá hạn thì xét lại được, còn mới thì giữ', () async {
      await outbox.enqueueCheckout(command('cut'));
      await outbox.claimNext(expectedId: 'cut');
      await tab().recoverInterrupted();
      expect((await outbox.getById('cut'))!.status, 'syncing');

      final old = DateTime.now()
          .subtract(const Duration(minutes: 4))
          .millisecondsSinceEpoch;
      await (db.update(db.pendingOperations)..where((t) => t.id.equals('cut')))
          .write(PendingOperationsCompanion(lastError: Value('claim:$old')));
      await tab().recoverInterrupted();
      expect((await outbox.getById('cut'))!.status, 'failed');
      expect(dispatches, 0);

      await tab().send('cut');
      expect(saved('cut'), 1);
    });
  });

  group('Bỏ giao dịch', () {
    const refused = SyncFailure(SyncFailureKind.permanent, 'Không đủ tồn');

    test('Lượt trước chưa rõ, gửi lại bị từ chối: vẫn không bỏ được', () async {
      final id = await lostSale();
      refusal = refused;

      for (var round = 0; round < 2; round++) {
        await expectLater(tab().send(id), throwsStateError);
        final row = (await outbox.getById(id))!;
        expect(row.lastError, startsWith('uncertain:'));
        expect(OutboxRepository.canCancel(row), isFalse);
        await expectLater(tab().cancel(id), throwsStateError);
      }
      expect(dispatches, 2);
    });

    test('Mất mạng khi gửi rồi bị từ chối ở lượt sau: vẫn không bỏ được', () async {
      await outbox.enqueueCheckout(command('drop'));
      refusal = const SyncFailure(SyncFailureKind.temporary, 'Mất mạng');
      await expectLater(tab().send('drop'), throwsStateError);
      await expectLater(tab().send('drop'), throwsStateError);
      expect((await outbox.getById('drop'))!.lastError, startsWith('temporary:'));

      refusal = refused;
      await expectLater(tab().send('drop'), throwsStateError);

      expect(OutboxRepository.canCancel((await outbox.getById('drop'))!), isFalse);
    });

    test('Đơn chưa từng gửi bị từ chối ở lượt đầu thì vẫn bỏ được', () async {
      await outbox.enqueueCheckout(command('first'));
      refusal = refused;
      await expectLater(tab().send('first'), throwsStateError);
      await expectLater(tab().send('first'), throwsStateError);

      await tab().cancel('first');
      expect((await outbox.getById('first'))!.status, 'cancelled');
    });

    test('Chỉ bỏ được đơn chưa gửi hoặc bị máy chủ từ chối', () async {
      final unverified = await lostSale();
      await expectLater(tab().cancel(unverified), throwsStateError);

      await outbox.enqueueCheckout(command('refused'));
      final claim = (await outbox.claimNext(expectedId: 'refused'))!;
      await outbox.failClaimed(
        id: claim.id,
        attempts: claim.attempts,
        error: 'permanent: giá đã đổi',
      );
      server.reachable = false;
      await expectLater(tab().cancel('refused'), throwsStateError);
      server.reachable = true;
      await tab().cancel('refused');
      expect((await outbox.getById('refused'))!.status, 'cancelled');
    });
  });

  group('Cần đối chiếu', () {
    const reason = 'Đã lập phiếu bù phần còn thiếu';

    Future<String> conflict() async {
      await outbox.enqueueCheckout(command('c1'));
      await tab().send('c1');
      await (db.update(db.pendingOperations)..where((t) => t.id.equals('c1')))
          .write(
            PendingOperationsCompanion(
              status: const Value('failed'),
              payloadJson: Value(command('c1', area: 43200).encode()),
            ),
          );
      final check = OutboxReconciler(outbox: outbox, verifyRequest: server.verify);
      expect(await check.reconcile('c1'), ReconcileResult.conflict);
      return 'c1';
    }

    test('Đóng cần lý do và máy chủ ghi nhật ký; không đổi tiền, kho, hóa đơn', () async {
      final id = await conflict();
      final payload = (await outbox.getById(id))!.payloadJson;
      final orders = server.state.orders.length;
      final before = stock();
      final moves = server.state.stockMoves.length;

      expect((await tab().review(id)).differences, isNotEmpty);
      await expectLater(tab().close(id, 'ngắn'), throwsArgumentError);
      server.reachable = false;
      await expectLater(tab().close(id, reason), throwsStateError);
      expect(OutboxRepository.isConflict((await outbox.getById(id))!), isTrue);
      expect(reconciliations(), 0);

      server.reachable = true;
      await tab().close(id, reason);

      final row = (await outbox.getById(id))!;
      expect(row.status, 'cancelled');
      expect(OutboxRepository.isReconciled(row), isTrue);
      expect(row.payloadJson, payload);
      expect(await outbox.hasUnsettledOperations(), isFalse);
      expect(reconciliations(), 1);
      final audit = server.state.audit.firstWhere((a) => a['id'] == 'reconcile-$id');
      expect(audit['detail'], allOf(contains(reason), contains('43200')));
      expect(server.state.orders.length, orders);
      expect(stock(), before);
      expect(server.state.stockMoves.length, moves);
    });

    test('Mất phản hồi khi ghi nhật ký: giữ bản ghi, làm lại không ghi trùng', () async {
      final id = await conflict();
      server.loseNextReply = true;

      await expectLater(tab().close(id, reason), throwsA(isA<UnconfirmedCommit>()));
      expect((await outbox.getById(id))!.status, 'failed');
      await tab().close(id, reason);

      expect((await outbox.getById(id))!.status, 'cancelled');
      expect(reconciliations(), 1);
    });

    test('Đơn thường chưa thấy trên máy chủ không đóng được', () async {
      final id = await lostSale();
      expect(ManualOutbox.canClose((await outbox.getById(id))!), isFalse);
      await expectLater(tab().close(id, reason), throwsStateError);
      expect(reconciliations(), 0);
    });

    test('Bán vượt tồn chưa thấy trên máy chủ: không bỏ, không đóng đối chiếu', () async {
      await outbox.enqueueCheckout(command('neg', negativeReason: 'Hàng về mai'));
      await outbox.markFailed('neg', 'unverified: x');
      final before = (await outbox.getById('neg'))!;

      expect(ManualOutbox.canClose(before), isFalse);
      await expectLater(tab().cancel('neg'), throwsStateError);
      await expectLater(tab().close('neg', reason), throwsStateError);
      expect(await outbox.closeReconciled(before, reason), isFalse);

      expect(await outbox.getById('neg'), before);
      expect(await outbox.hasUnsettledOperations(), isTrue);
      expect(reconciliations(), 0);
    });

    Future<void> stuck() async {
      await outbox.enqueueCheckout(
        command('neg', negativeReason: 'Hàng về mai'),
      );
      await outbox.markFailed('neg', 'unverified: x');
    }

    test(
      'Chủ đóng đơn máy chủ không có: khóa mã, giữ nội dung, hết khóa máy',
      () async {
        await stuck();
        final payload = (await outbox.getById('neg'))!.payloadJson;
        final before = stock();
        final orders = server.state.orders.length;

        await expectLater(tab().abandon('neg', 'ngắn'), throwsArgumentError);
        server.reachable = false;
        await expectLater(tab().abandon('neg', reason), throwsStateError);
        server.reachable = true;
        await tab().abandon('neg', reason);

        final row = (await outbox.getById('neg'))!;
        expect(OutboxRepository.isAbandoned(row), isTrue);
        expect(row.payloadJson, payload);
        expect(await outbox.hasUnsettledOperations(), isFalse);
        expect(
          server.state.audit.where((a) => a['id'] == 'abandon-neg'),
          hasLength(1),
        );
        expect(server.state.orders.length, orders);
        expect(stock(), before);

        // A send of the old ID that arrives, or is retried, afterwards.
        final late = server.state.copy();
        expect(
          () => write(late, OfflineCheckoutCommand.decode(payload)),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('đã đóng mã'),
            ),
          ),
        );
        expect(late.orders.length, orders);
      },
    );

    test(
      'Đơn đã có trên máy chủ thì không đóng; nhân viên không đóng được',
      () async {
        final id = await lostSale();
        final row = (await outbox.getById(id))!;
        expect(ManualOutbox.canAbandon(row), isTrue);

        final data = server.state.copy();
        final held = OfflineCheckoutCommand.decode(row.payloadJson);
        expect(
          () => ManualOutbox.recordAbandonment(
            data,
            const Actor('employee-001', Role.sales),
            held,
            reason: reason,
          ),
          throwsStateError,
        );
        write(data, held);
        expect(
          () => ManualOutbox.recordAbandonment(
            data,
            _owner,
            held,
            reason: reason,
          ),
          throwsStateError,
        );
        expect(data.audit.where((a) => a['id'] == 'abandon-$id'), isEmpty);
      },
    );

    test('Từng là Cần đối chiếu nhưng máy chủ không còn thấy: giữ bản ghi', () async {
      final id = await conflict();
      final before = (await outbox.getById(id))!;
      server.state.orders.removeWhere((o) => o['requestId'] == id);

      await expectLater(tab().close(id, reason), throwsStateError);

      expect(await outbox.getById(id), before);
      expect(reconciliations(), 0);
    });

    test('Hóa đơn mất ngay lúc ghi nhật ký: không ghi, không đóng', () async {
      final id = await conflict();
      server.onSend = () async {
        server.onSend = null;
        server.state.orders.removeWhere((o) => o['requestId'] == id);
      };

      await expectLater(tab().close(id, reason), throwsStateError);

      expect(OutboxRepository.isConflict((await outbox.getById(id))!), isTrue);
      expect(reconciliations(), 0);
    });

    test('Nhân viên bán hàng không đóng được, kể cả gọi thẳng xử lý', () async {
      final id = await conflict();
      final before = (await outbox.getById(id))!;
      final sale = command(id, actorId: _other.id);
      uid = _other.id;
      shop.actor = _other;
      profile = _other;
      await (db.update(db.pendingOperations)..where((t) => t.id.equals(id)))
          .write(PendingOperationsCompanion(payloadJson: Value(sale.encode())));
      final own = (await outbox.getById(id))!;

      await expectLater(tab().close(id, reason), throwsStateError);
      expect(
        () => ManualOutbox.recordReconciliation(
          server.state,
          _other,
          sale,
          reason: reason,
        ),
        throwsStateError,
      );

      expect(await outbox.getById(id), own);
      expect(own.status, before.status);
      expect(reconciliations(), 0);
    });

    test('Máy còn ghi là chủ nhưng máy chủ đã hạ quyền: không đóng', () async {
      final id = await conflict();
      final before = (await outbox.getById(id))!;
      profile = const Actor('employee-001', Role.sales);

      await expectLater(tab().close(id, reason), throwsStateError);

      expect(await outbox.getById(id), before);
      expect(reconciliations(), 0);
    });

    test('Nội dung thật ra khớp thì xác nhận, không đóng', () async {
      await outbox.enqueueCheckout(command('same', negativeReason: ''));
      await tab().send('same');
      await (db.update(db.pendingOperations)..where((t) => t.id.equals('same')))
          .write(
            const PendingOperationsCompanion(
              status: Value('failed'),
              lastError: Value('conflict: cũ'),
            ),
          );

      await tab().close('same', reason);

      expect((await outbox.getById('same'))!.status, 'synced');
      expect(reconciliations(), 0);
    });
  });

  group('Đăng xuất khi đang gửi đơn', () {
    Future<({Future<Json> sale, Completer<void> release, String id})>
    inFlight() async {
      shop.addCart(shop.data.product(_product), 14400);
      shop.updateDraftForm(
        customerId: 'KH001',
        shippingText: '0',
        paidText: '',
        hold: false,
        negativeReason: '',
      );
      await drafts.flush();
      final id = shop.requestId;
      final reached = Completer<void>();
      final release = Completer<void>();
      server.onSend = () {
        server.onSend = null;
        reached.complete();
        return release.future;
      };
      final sale = shop.checkout(customerId: 'KH001', paid: 0, ship: 0);
      await reached.future;
      return (sale: sale, release: release, id: id);
    }

    Future<void> login(Actor actor) async {
      shop.actor = actor;
      shop.data = server.state.copy();
    }

    test('Đăng xuất không lỗi; bản ghi và nháp vẫn thuộc tài khoản cũ', () async {
      final flight = await inFlight();

      await shop.clearSession();

      expect(shop.actor, isNull);
      expect(shop.cart, isEmpty);
      expect(shop.busy, isFalse);
      expect(shop.requestId, isNot(flight.id));
      final row = (await outbox.getById(flight.id))!;
      expect(offlineOperationOwner(row), _owner.id);
      expect((await drafts.read(_owner.id))!['requestId'], flight.id);
      expect(shop.isSendingCheckout(flight.id), isTrue);
      flight.release.complete();
      await expectLater(flight.sale, throwsA(isA<SessionChangedAfterCommit>()));
      expect(await outbox.getById(flight.id), isNotNull);
      expect(shop.isSendingCheckout(flight.id), isFalse);
    });

    test('Lượt gửi cũ kết thúc không đụng giỏ và khóa của tài khoản mới', () async {
      final flight = await inFlight();
      await shop.clearSession();
      await login(_other);

      shop.addCart(shop.data.product(_product), 28800);
      final mine = shop.requestId;
      final reached = Completer<void>();
      final release = Completer<void>();
      server.onSend = () {
        server.onSend = null;
        reached.complete();
        return release.future;
      };
      final next = shop.checkout(customerId: 'KH001', paid: 0, ship: 0);
      await reached.future;

      flight.release.complete();
      await expectLater(flight.sale, throwsA(isA<SessionChangedAfterCommit>()));

      // The new account's send is still protected.
      expect(shop.busy, isTrue);
      expect(shop.cartEditingLocked, isTrue);
      expect(shop.requestId, mine);
      expect(shop.cart.single.area, 28800);
      release.complete();
      await next;
      expect(shop.busy, isFalse);
      expect(shop.cart, isEmpty);
      expect(await outbox.getById(mine), isNull);
    });

    test('Lượt cũ bị từ chối sau khi đăng xuất: chỉ bỏ đúng bản ghi đó', () async {
      final flight = await inFlight();
      await shop.clearSession();
      await login(_other);
      shop.addCart(shop.data.product(_product), 28800);
      server.reachable = false;
      flight.release.complete();

      await expectLater(flight.sale, throwsA(isA<FirebaseException>()));

      expect(await outbox.getById(flight.id), isNull);
      expect(shop.cart.single.area, 28800);
      expect(shop.cartEditingLocked, isFalse);
      // The unsent cart of the old account is still on disk.
      expect((await drafts.read(_owner.id))!['requestId'], flight.id);
    });
  });
}
