import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/data/demo_repository.dart';
import 'package:vlxd_app/data/firestore_repository.dart';
import 'package:vlxd_app/data/local/app_database.dart';
import 'package:vlxd_app/data/sync/firebase_request_verifier.dart';
import 'package:vlxd_app/data/sync/manual_outbox.dart';
import 'package:vlxd_app/data/sync/offline_book_operation.dart';
import 'package:vlxd_app/data/sync/outbox_reconciler.dart';
import 'package:vlxd_app/data/sync/outbox_repository.dart';
import 'package:vlxd_app/data/sync/sync_engine.dart';
import 'package:vlxd_app/data/sync/sync_failure.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/shop.dart';

const _owner = Actor('employee-001', Role.owner);
const _sales = Actor('employee-001', Role.sales);
const _product = 'PR6060VD';
const _supplier = 'ncc-n4';

enum ReceiptNet {
  ok,
  notSent, // fails before anything is sent
  appliedNoReply, // saved, the reply is lost
  lostNoReply, // never saved, the client cannot tell
  hangBeforeWrite, // the app is killed while sending
  hangAfterWrite, // the app is killed after the server saved
}

/// A server with the same ordering rule as Firestore plus Security Rules: a
/// commit built on an older revision is refused, then rebuilt on a fresh read.
class ReceiptServer implements TransactionalShopRepository {
  ReceiptServer() {
    BusinessLedger.saveSupplier(
      state,
      _owner,
      id: _supplier,
      supplierId: _supplier,
      expectedEventId: null,
      name: 'NCC thử N4',
      contact: '',
      phone: '',
      address: '',
      active: true,
    );
  }

  ShopData state = ShopData.sample();
  int revision = 0;
  int calls = 0;
  ReceiptNet net = ReceiptNet.ok;
  Future<void> Function()? onSend;
  Completer<void> reached = Completer<void>();

  /// Holds the next built commit "on the wire" until completed.
  Completer<void>? hold;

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
    calls++;
    await onSend?.call();
    final mode = net;
    if (mode == ReceiptNet.notSent) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    if (mode == ReceiptNet.hangBeforeWrite) {
      reached.complete();
      await Completer<void>().future;
    }
    while (true) {
      final built = revision;
      final next = state.copy();
      final result = operation(next, actor);
      final wire = hold;
      if (wire != null) {
        hold = null;
        reached.complete();
        await wire.future;
      }
      if (built != revision) continue;
      if (mode == ReceiptNet.lostNoReply) throw const UnconfirmedCommit();
      if (jsonEncode(next.toJson()) != jsonEncode(state.toJson())) {
        state = next;
        revision++;
      }
      if (mode == ReceiptNet.appliedNoReply) throw const UnconfirmedCommit();
      if (mode == ReceiptNet.hangAfterWrite) {
        reached.complete();
        await Completer<void>().future;
      }
      return (data: next.copy(), result: result);
    }
  }

  /// What a server read of the marker answers.
  Future<RequestVerification> verifyBook(OfflineBookOperation command) async {
    final marker = state.audit
        .where((row) => row['id'] == command.markerId)
        .firstOrNull;
    if (marker == null) {
      return const RequestVerification(
        status: RequestVerificationStatus.notFound,
      );
    }
    if (command.isLockMarker(marker)) {
      return const RequestVerification(
        status: RequestVerificationStatus.uncertain,
        locked: true,
      );
    }
    final same =
        marker['operationType'] == command.type &&
        marker['operationPayload'] == command.encode();
    return RequestVerification(
      status: same
          ? RequestVerificationStatus.confirmed
          : RequestVerificationStatus.uncertain,
      orderId: same ? command.target : null,
    );
  }
}

/// Everything the receipt may change, as the server holds it.
({int stock, int lots, int moves, int bills, int pays, int paid, int markers})
_books(ShopData d) {
  final product = d.product(_product);
  final pays = BusinessLedger.of(d, 'supplierPay');
  return (
    stock: product.stock,
    lots: product.lots.length,
    moves: d.stockMoves.length,
    bills: BusinessLedger.of(d, 'supplierBill').length,
    pays: pays.length,
    paid: BusinessLedger.sum(pays),
    markers: d.audit.where((r) => '${r['id']}'.startsWith('offline-')).length,
  );
}

String _isoDaysAgo(int days) => DateTime.parse(
  BusinessLedger.today(),
).subtract(Duration(days: days)).toIso8601String().substring(0, 10);

OfflineBookOperation _receipt(
  ShopData d, {
  String id = 'phieu-1',
  String type = OfflineBookOperation.paidReceipt,
  int paid = 30000,
  String method = 'cash',
  String? paidDate,
  DateTime? date,
  String actorId = 'employee-001',
}) {
  final p = d.product(_product);
  return OfflineBookOperation(
    adminEpoch: d.adminEpoch,
    type: type,
    id: id,
    actorId: actorId,
    target: _product,
    amount: 14400,
    cost: 100000,
    ratio: p.ratio,
    unit: p.unit,
    secondaryUnit: p.hasPackConversion ? p.secondaryUnit : '',
    supplierId: type == OfflineBookOperation.receipt ? null : _supplier,
    date: date ?? DateTime.now(),
    paid: paid,
    paymentMethod: method,
    paidDate: paidDate ?? BusinessLedger.today(),
    fundChecks: BusinessLedger.fundChecks(d, method),
    createdAt: DateTime.now().toUtc(),
    stockCounts: OfflineBookOperation.stockCountsOf(d, _product),
  );
}

void _openFund(ShopData d, {String id = 'mo-quy', String method = 'cash'}) =>
    BusinessLedger.add(
      d,
      _owner,
      id: id,
      kind: 'fundOpen',
      ref: '',
      label: 'Thiết lập số dư',
      amount: 5000000,
      method: method,
      note: '',
      date: BusinessLedger.today(),
    );

class _BrokenJournal extends OutboxRepository {
  _BrokenJournal(super.db);
  @override
  Future<void> journalBeforeSend({
    required String id,
    required String operationType,
    required String payloadJson,
    bool onlyWhenSettled = false,
  }) async => throw StateError('Không ghi được vào máy');
}

void main() {
  late AppDatabase db;
  late OutboxRepository outbox;
  late ReceiptServer server;
  late ShopController c;
  final controllers = <ShopController>[];

  ShopController open({Actor actor = _owner, OutboxRepository? store}) {
    final controller = ShopController(server, server.state.copy())
      ..attachCheckoutOutbox(store ?? outbox)
      ..actor = actor;
    controllers.add(controller);
    return controller;
  }

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    outbox = OutboxRepository(db);
    server = ReceiptServer();
    c = open();
  });
  tearDown(() async {
    for (final controller in controllers) {
      controller.onClose();
    }
    controllers.clear();
    await db.close();
  });

  OutboxReconciler reconciler([OutboxRepository? store]) => OutboxReconciler(
    outbox: store ?? outbox,
    verifyRequest: (_) async => const RequestVerification(
      status: RequestVerificationStatus.uncertain,
    ),
    verifyBook: server.verifyBook,
  );

  ManualOutbox manual({
    ShopController? shop,
    OutboxRepository? store,
    Actor? serverActor,
  }) {
    final controller = shop ?? c;
    final records = store ?? outbox;
    return ManualOutbox(
      shop: controller,
      outbox: records,
      reconciler: reconciler(records),
      engine: SyncEngine(
        outbox: records,
        // The same steps the Firebase dispatcher takes for a book operation.
        dispatcher: (row) async {
          final command = OfflineBookOperation.decode(row);
          try {
            await server.transact(command.apply, controller.actor!);
          } on StateError catch (error) {
            throw SyncFailure(SyncFailureKind.permanent, error.message);
          } on ArgumentError catch (error) {
            throw SyncFailure(SyncFailureKind.permanent, '${error.message}');
          }
        },
      ),
      currentUid: () => controller.actor?.id,
      readServerActor: (_) async => serverActor ?? controller.actor!,
    );
  }

  Future<OfflineBookOperation> loseReply({
    ReceiptNet net = ReceiptNet.appliedNoReply,
    String id = 'phieu-1',
    int paid = 30000,
  }) async {
    final command = _receipt(c.data, id: id, paid: paid);
    server.net = net;
    await expectLater(
      c.submitPaidReceipt(command),
      throwsA(isA<ReceiptUnverified>()),
    );
    server.net = ReceiptNet.ok;
    return command;
  }

  test('Mã hàng được kiểm kho sau khi lập phiếu: gửi lại bị từ chối', () async {
    final command = await loseReply(net: ReceiptNet.lostNoReply);
    final lot = server.state
        .product(_product)
        .lots
        .firstWhere((l) => (l['reserved'] as int) == 0);
    BusinessLedger.count(
      server.state,
      _owner,
      id: 'kiem-1',
      productId: _product,
      lotId: '${lot['id']}',
      actual: (lot['area'] as int) + 14400,
      expected: lot['area'] as int,
      reason: 'kiểm kho thử',
      damage: false,
    );
    server.revision++;
    final before = _books(server.state);

    await expectLater(
      manual().send(command.id),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('kiểm kho'),
        ),
      ),
    );

    expect(_books(server.state), before);
    expect(
      await manual().lockReceipt(command.id, 'Đã tính hàng khi kiểm kho'),
      contains('Đã khóa mã'),
    );
  });

  group('Nội dung phiếu', () {
    for (final paid in [0, 30000, 144000]) {
      test('Một lần ghi đủ lô, tồn, công nợ, tiền chi và dấu ($paid)', () {
        final d = server.state.copy();
        final before = _books(d);
        final command = _receipt(d, paid: paid);

        command.apply(d, _owner);
        final once = _books(d);
        command.apply(d, _owner);

        expect(_books(d), once);
        expect(once.stock, before.stock + 14400);
        expect(once.lots, before.lots + 1);
        expect(once.moves, before.moves + 1);
        expect(once.bills, before.bills + 1);
        expect(once.pays, before.pays + (paid > 0 ? 1 : 0));
        expect(once.paid, before.paid + paid);
        expect(once.markers, before.markers + 1);
        final bill = BusinessLedger.of(d, 'supplierBill').single;
        expect(BusinessLedger.supplierDue(d, bill), 144000 - paid);
      });
    }

    test('Cùng mã nhưng khác nội dung bị từ chối, không đổi gì', () {
      final d = server.state.copy();
      _receipt(d).apply(d, _owner);
      final before = _books(d);

      for (final other in [
        _receipt(d, paid: 40000),
        _receipt(d, method: 'bank'),
      ]) {
        expect(() => other.apply(d, _owner), throwsStateError);
      }
      expect(_books(d), before);
    });

    test('Giữ ngày nhập và ngày chi gốc khi ghi muộn', () {
      final d = server.state.copy();
      final received = DateTime.now().subtract(const Duration(days: 3));
      final command = _receipt(d, date: received, paidDate: _isoDaysAgo(2));

      command.apply(d, _owner);

      final bill = BusinessLedger.of(d, 'supplierBill').single;
      final pay = BusinessLedger.of(d, 'supplierPay').single;
      expect(pay['date'], _isoDaysAgo(2));
      expect('${bill['date']}', _isoDaysAgo(3));
    });

    test('Quỹ được đặt số dư sau khi lập phiếu: không tự ghi tiền chi', () {
      final d = server.state.copy();
      final command = _receipt(d);
      _openFund(d);
      final before = _books(d);

      expect(
        () => command.apply(d, _owner),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', contains('kỳ đã kiểm')),
        ),
      );
      expect(_books(d), before);
    });

    test('Kiểm quỹ khác phương thức hoặc phiếu chưa trả tiền vẫn ghi được', () {
      final d = server.state.copy();
      final cash = _receipt(d);
      final debt = _receipt(d, id: 'phieu-no', paid: 0, method: 'bank');
      _openFund(d, method: 'bank');

      cash.apply(d, _owner);
      debt.apply(d, _owner);

      expect(_books(d).bills, 2);
      expect(_books(d).pays, 1);
    });

    test('Mã hóa và đọc lại giữ nguyên từng byte; phiếu cũ không đổi định dạng', () {
      final command = _receipt(server.state);
      final row = PendingOperation(
        id: command.id,
        operationType: command.type,
        payloadJson: command.encode(),
        status: 'failed',
        attempts: 1,
        createdAt: DateTime.now(),
      );
      expect(OfflineBookOperation.decode(row).encode(), command.encode());

      final legacy = OfflineBookOperation(
        type: OfflineBookOperation.linkedReceipt,
        id: 'cu',
        actorId: 'a',
        target: 'p',
        amount: 1,
        cost: 2,
        ratio: 3,
        unit: 'm²',
        secondaryUnit: '',
        supplierId: 's',
        date: DateTime.utc(2026, 1, 2),
      );
      expect(
        legacy.encode(),
        '{"id":"cu","actorId":"a","target":"p","amount":1,"cost":2,"ratio":3,'
        '"unit":"m²","secondaryUnit":"","date":"2026-01-02T00:00:00.000Z",'
        '"supplierId":"s"}',
      );
    });

    test('Nhân viên bán hàng không ghi và không khóa được phiếu', () {
      final d = server.state.copy();
      final command = _receipt(d);
      final before = _books(d);

      expect(() => command.apply(d, _sales), throwsStateError);
      expect(
        () => command.lock(d, _sales, 'Không được phép làm việc này'),
        throwsStateError,
      );
      expect(_books(d), before);
    });

    test('Khóa mã không đổi sổ; sau đó phiếu không ghi được; khóa lại vô hại', () {
      final d = server.state.copy();
      final command = _receipt(d);
      final before = _books(d);

      command.lock(d, _owner, 'Hàng không về, hủy phiếu');
      final locked = _books(d);
      command.lock(d, _owner, 'Hàng không về, hủy phiếu');

      expect(locked, _books(d));
      expect(locked.markers, before.markers + 1);
      expect(
        (locked.stock, locked.lots, locked.moves, locked.bills, locked.pays),
        (before.stock, before.lots, before.moves, before.bills, before.pays),
      );
      expect(
        () => command.apply(d, _owner),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', contains('đã được khóa')),
        ),
      );
      expect(d.audit.first['detail'], contains('Hàng không về'));
      expect(d.audit.first['detail'], contains(command.encode()));
    });

    test('Phiếu đã ghi, hoặc đã có chứng từ cùng mã, thì không khóa được', () {
      final d = server.state.copy();
      final command = _receipt(d);
      command.apply(d, _owner);
      expect(
        () => command.lock(d, _owner, 'Thử khóa phiếu đã ghi'),
        throwsStateError,
      );
      d.audit.removeWhere((row) => row['id'] == command.markerId);
      expect(
        () => command.lock(d, _owner, 'Thử khóa phiếu thiếu dấu'),
        throwsStateError,
      );
    });
  });

  group('Ghi trước khi gửi', () {
    for (final type in [
      OfflineBookOperation.receipt,
      OfflineBookOperation.linkedReceipt,
    ]) {
      test('Nhập tồn $type gửi ngay, không gửi phiếu có sẵn', () async {
        final shop = open(actor: _sales);
        final old = _receipt(shop.data, id: 'phieu-cu', type: type);
        await shop.queueBookOperation(old);
        final command = _receipt(shop.data, type: type);
        final before = _books(shop.data);
        final hold = server.hold = Completer<void>();
        final sending = shop.submitStockReceipt(command);
        await server.reached.future;
        expect(_books(shop.data), before);
        hold.complete();

        expect(await sending, isTrue);
        expect(_books(shop.data).stock, before.stock + command.amount);
        expect(_books(shop.data).lots, before.lots + 1);
        expect(_books(shop.data).bills, before.bills);
        expect(_books(shop.data).pays, before.pays);
        expect(server.calls, 1);
        expect(await outbox.getById(command.id), isNull);
        expect((await outbox.getById(old.id))?.status, 'pending');

        await shop.submitStockReceipt(command);
        expect(_books(shop.data).stock, before.stock + command.amount);
        expect(_books(shop.data).lots, before.lots + 1);
      });

      test('Nhập tồn $type mất phản hồi, đối chiếu trước khi gửi lại', () async {
        final command = _receipt(c.data, type: type);
        final before = _books(c.data);
        server.net = ReceiptNet.appliedNoReply;
        await expectLater(c.submitStockReceipt(command),
            throwsA(isA<ReceiptUnverified>()));
        expect(_books(c.data), before);
        expect((await outbox.getById(command.id))?.status, 'failed');

        server.net = ReceiptNet.ok;
        expect(await manual().send(command.id), contains('Không gửi thêm'));
        expect(server.calls, 1);
        expect(_books(server.state).stock, before.stock + command.amount);
        expect(_books(server.state).lots, before.lots + 1);
      });

      test('Nhập tồn $type mất mạng, giữ nguyên phiếu chờ gửi', () async {
        c.showingOfflineSnapshot = true;
        c.syncError = 'Đang kết nối lại';
        final command = _receipt(c.data, type: type);
        final before = _books(c.data);
        server.net = ReceiptNet.notSent;
        expect(await c.submitStockReceipt(command), isFalse);
        expect(_books(c.data), before);
        expect((await outbox.getById(command.id))?.status, 'pending');

        server.net = ReceiptNet.ok;
        expect(await manual().send(command.id), contains('đã xác nhận'));
        expect(_books(server.state).stock, before.stock + command.amount);
        expect(_books(server.state).lots, before.lots + 1);
      });
    }

    for (final (paid, method) in [(0, 'cash'), (30000, 'cash'), (144000, 'bank')]) {
      test('Mua mới trả $paid ($method) cập nhật kho, nợ và quỹ khi xác nhận', () async {
        final command = _receipt(c.data, paid: paid, method: method);
        final before = _books(c.data);
        final beforeOutgoing = BusinessLedger.fund(c.data, method).outgoing;
        expect(await c.submitPaidReceipt(command), isTrue);

        final bill = BusinessLedger.of(c.data, 'supplierBill').single;
        expect(BusinessLedger.supplierDue(c.data, bill), 144000 - paid);
        expect(_books(c.data).paid, before.paid + paid);
        expect(_books(c.data).pays, before.pays + (paid > 0 ? 1 : 0));
        expect(BusinessLedger.fund(c.data, method).outgoing, beforeOutgoing + paid);
        if (paid > 0) {
          expect(BusinessLedger.of(c.data, 'supplierPay').single['method'], method);
        }
        expect(_books(c.data).stock, before.stock + command.amount);
        expect(_books(c.data).lots, before.lots + 1);
        expect(await outbox.getById(command.id), isNull);
      });
    }
    test('Bản ghi bền có đủ nội dung trong lúc gửi; thành công thì bỏ', () async {
      final command = _receipt(c.data);
      PendingOperation? during;
      server.onSend = () async => during = await outbox.getById(command.id);

      await c.submitPaidReceipt(command);

      expect(during!.status, 'failed');
      expect(during!.attempts, 1);
      expect(during!.lastError, startsWith(OutboxRepository.unverifiedPrefix));
      expect(during!.payloadJson, command.encode());
      expect(OutboxRepository.canCancel(during!), isFalse);
      expect(await outbox.getById(command.id), isNull);
      expect(_books(server.state).bills, 1);
    });

    test('Không lưu được trên máy thì không gửi lên máy chủ', () async {
      final broken = open(store: _BrokenJournal(db));
      final before = _books(server.state);

      await expectLater(
        broken.submitPaidReceipt(_receipt(broken.data)),
        throwsStateError,
      );

      expect(server.calls, 0);
      expect(_books(server.state), before);
    });

    test('Chắc chắn chưa gửi: giữ phiếu mua và gửi đúng một lần khi có mạng', () async {
      final command = _receipt(c.data);
      final before = _books(c.data);
      server.net = ReceiptNet.notSent;

      expect(await c.submitPaidReceipt(command), isFalse);
      final queued = (await outbox.getById(command.id))!;
      expect(queued.status, 'pending');
      expect(queued.attempts, 0);
      expect(queued.payloadJson, command.encode());
      expect(_books(server.state), before);
      expect(_books(c.data), before);

      server.net = ReceiptNet.ok;
      expect(await manual().send(command.id), contains('đã xác nhận'));
      await expectLater(manual().send(command.id), throwsStateError);
      expect(_books(server.state).bills, 1);
      expect(_books(server.state).stock, before.stock + command.amount);
      expect(_books(server.state).lots, before.lots + 1);
      expect(_books(server.state).pays, 1);
      expect(_books(server.state).paid, command.paid);
    });

    test('Dữ liệu máy chủ đã đổi: lỗi chắc chắn, không giữ bản ghi', () async {
      final command = _receipt(c.data);
      server.state.product(_product).active = false;

      await expectLater(c.submitPaidReceipt(command), throwsStateError);

      expect(await outbox.getById(command.id), isNull);
      expect(_books(server.state).bills, 0);
    });

    test('Mất phản hồi, đã ghi: đóng hộp thoại rồi nhập mã mới bị chặn', () async {
      final command = await loseReply();
      final saved = _books(server.state);

      // Mã mới như khi mở lại hộp thoại, và đúng mã cũ.
      for (final again in [_receipt(c.data, id: 'phieu-2'), command]) {
        await expectLater(c.submitPaidReceipt(again), throwsStateError);
      }
      expect(server.calls, 1);
      expect(_books(server.state), saved);
      final row = (await outbox.getById(command.id))!;
      expect(OutboxRepository.canCancel(row), isFalse);
      await expectLater(manual().cancel(command.id), throwsStateError);

      expect(await manual().check(command.id), contains('Đã xác nhận'));
      expect((await outbox.getById(command.id))!.status, 'synced');
      expect(_books(server.state), saved);
      await c.submitPaidReceipt(_receipt(c.data, id: 'phieu-2'));
      expect(_books(server.state).bills, 2);
    });

    test('Mất phản hồi, đã ghi: gửi lại chỉ xác nhận, không ghi thêm', () async {
      final command = await loseReply();
      final saved = _books(server.state);

      expect(await manual().send(command.id), contains('Không gửi thêm'));

      expect(server.calls, 1);
      expect(_books(server.state), saved);
    });

    test('Mất phản hồi, chưa ghi: kiểm tra giữ nguyên, gửi lại đúng một lần', () async {
      final command = await loseReply(net: ReceiptNet.lostNoReply);
      expect(_books(server.state).bills, 0);

      expect(await manual().check(command.id), contains('chưa có'));
      expect((await outbox.getById(command.id))!.status, 'failed');
      expect(server.calls, 1);

      await manual().send(command.id);
      await expectLater(manual().send(command.id), throwsStateError);

      expect((await outbox.getById(command.id))!.status, 'synced');
      expect(_books(server.state).bills, 1);
      expect(_books(server.state).paid, 30000);
      expect(_books(server.state).markers, 1);
    });

    test('Đổi phiên trong lúc gửi: giữ bản ghi', () async {
      final command = _receipt(c.data);
      server.onSend = () async {
        server.onSend = null;
        await c.clearSession();
      };

      await expectLater(
        c.submitPaidReceipt(command),
        throwsA(isA<SessionChangedAfterCommit>()),
      );

      expect((await outbox.getById(command.id))!.payloadJson, command.encode());
      expect(_books(server.state).bills, 1);
    });

    for (final applied in [true, false]) {
      test('Tắt ứng dụng khi đang gửi (máy chủ ${applied ? 'đã' : 'chưa'} ghi), mở lại', () async {
        final folder = await Directory.systemTemp.createTemp('vlxd_n4_');
        addTearDown(() => folder.delete(recursive: true));
        final file = File('${folder.path}/outbox.sqlite');
        final first = AppDatabase.forTesting(NativeDatabase(file));
        final shop = open(store: OutboxRepository(first));
        final command = _receipt(shop.data);
        server.net = applied ? ReceiptNet.hangAfterWrite : ReceiptNet.hangBeforeWrite;
        unawaited(shop.submitPaidReceipt(command));
        await server.reached.future;
        await first.close();
        server.net = ReceiptNet.ok;

        final second = AppDatabase.forTesting(NativeDatabase(file));
        addTearDown(second.close);
        final records = OutboxRepository(second);
        final reopened = open(store: records);
        final row = (await records.getById(command.id))!;
        expect(row.payloadJson, command.encode());
        await expectLater(
          reopened.submitPaidReceipt(_receipt(reopened.data, id: 'khac')),
          throwsStateError,
        );

        await manual(shop: reopened, store: records).send(command.id);

        expect((await records.getById(command.id))!.status, 'synced');
        expect(_books(server.state).bills, 1);
        expect(_books(server.state).pays, 1);
      });
    }

    test('Hai thẻ cùng máy gửi đồng thời: chỉ một phiếu được gửi', () async {
      final other = open();
      final results = await Future.wait([
        c.submitPaidReceipt(_receipt(c.data, id: 'tab-1')).then((_) => true, onError: (_) => false),
        other.submitPaidReceipt(_receipt(other.data, id: 'tab-2')).then((_) => true, onError: (_) => false),
      ]);

      expect(results.where((ok) => ok), hasLength(1));
      expect(_books(server.state).bills, 1);
    });

    test('Đang gửi thì không kiểm tra, gửi lại hay khóa được mã đó', () async {
      final command = _receipt(c.data);
      final wire = server.hold = Completer<void>();
      final sending = c.submitPaidReceipt(command);
      await server.reached.future;

      final actions = manual();
      await expectLater(actions.check(command.id), throwsStateError);
      await expectLater(actions.send(command.id), throwsStateError);
      await expectLater(
        actions.lockReceipt(command.id, 'Khóa trong lúc đang gửi'),
        throwsStateError,
      );

      wire.complete();
      await sending;
      expect(_books(server.state).bills, 1);
    });

    test('Bộ đồng bộ tự động không gửi phiếu chưa xác minh', () async {
      final command = await loseReply(net: ReceiptNet.lostNoReply);
      var dispatched = 0;
      final engine = SyncEngine(outbox: outbox, dispatcher: (_) async => dispatched++);

      expect(await engine.processNext(), SyncAttemptResult.idle);
      expect(dispatched, 0);
      expect((await outbox.getById(command.id))!.attempts, 1);
    });
  });

  group('Nghiệp vụ thay đổi trước khi gửi lại', () {
    final changes = <String, void Function(ShopData)>{
      'đổi hệ số quy đổi': (d) => d.product(_product).ratio += 100,
      'ngừng bán mã hàng': (d) => d.product(_product).active = false,
      'quản trị chỉnh dữ liệu': (d) => d.adminEpoch += 1,
      'ngừng dùng nhà cung cấp': (d) => BusinessLedger.saveSupplier(
        d,
        _owner,
        id: 'ncc-off',
        supplierId: _supplier,
        expectedEventId: BusinessLedger.suppliers(d).single['eventId'] as String?,
        name: 'NCC thử N4',
        contact: '',
        phone: '',
        address: '',
        active: false,
      ),
      'đặt số dư quỹ': _openFund,
    };
    changes.forEach((name, change) {
      test('$name: không ghi, giữ nguyên bản gốc, chủ khóa mã được', () async {
        final command = await loseReply(net: ReceiptNet.lostNoReply);
        change(server.state);
        final before = _books(server.state);

        await expectLater(manual().send(command.id), throwsStateError);

        final row = (await outbox.getById(command.id))!;
        expect(row.status, 'failed');
        expect(row.payloadJson, command.encode());
        expect(OutboxRepository.canCancel(row), isFalse);
        expect(_books(server.state), before);

        c.data = server.state.copy();
        await manual().lockReceipt(command.id, 'Nhập lại bằng phiếu mới');
        expect(OutboxRepository.isLocked((await outbox.getById(command.id))!), isTrue);
        expect(_books(server.state).bills, 0);
      });
    });
  });

  group('Khóa mã phiếu', () {
    const reason = 'Hàng chưa về, nhập lại sau';

    test('Khóa xong: bản ghi đóng, không gửi được, nhập phiếu mới được', () async {
      final command = await loseReply(net: ReceiptNet.lostNoReply);

      await manual().lockReceipt(command.id, reason);

      final row = (await outbox.getById(command.id))!;
      expect(row.status, 'cancelled');
      expect(OutboxRepository.isLocked(row), isTrue);
      expect(row.payloadJson, command.encode());
      expect(row.lastError, contains(reason));
      await expectLater(manual().send(command.id), throwsStateError);
      await c.submitPaidReceipt(_receipt(c.data, id: 'phieu-moi'));
      expect(_books(server.state).bills, 1);
      expect(_books(server.state).markers, 2);
    });

    test('Máy chủ đã ghi: không khóa, chỉ xác nhận', () async {
      final command = await loseReply();
      final saved = _books(server.state);

      expect(await manual().lockReceipt(command.id, reason), contains('không khóa'));

      expect((await outbox.getById(command.id))!.status, 'synced');
      expect(_books(server.state), saved);
    });

    for (final applied in [true, false]) {
      test('Mất phản hồi khi khóa (máy chủ ${applied ? 'đã' : 'chưa'} khóa): bấm lại', () async {
        final command = await loseReply(net: ReceiptNet.lostNoReply);
        server.net = applied ? ReceiptNet.appliedNoReply : ReceiptNet.lostNoReply;
        await expectLater(
          manual().lockReceipt(command.id, reason),
          throwsA(isA<UnconfirmedCommit>()),
        );
        server.net = ReceiptNet.ok;
        expect((await outbox.getById(command.id))!.status, 'failed');
        if (applied) {
          expect(await manual().check(command.id), contains('đã được khóa'));
          await expectLater(manual().send(command.id), throwsStateError);
        }

        await manual().lockReceipt(command.id, reason);

        expect(OutboxRepository.isLocked((await outbox.getById(command.id))!), isTrue);
        expect(_books(server.state).bills, 0);
        expect(_books(server.state).markers, 1);
      });
    }

    test('Yêu cầu gốc đến muộn sau khi khóa không ghi được', () async {
      // Máy gửi bị tải lại; yêu cầu cũ vẫn đang trên đường.
      final command = _receipt(c.data);
      final wire = server.hold = Completer<void>();
      final late = c.submitPaidReceipt(command);
      final refused = expectLater(late, throwsStateError);
      await server.reached.future;
      final reloaded = open();

      await manual(shop: reloaded).lockReceipt(command.id, reason);
      wire.complete();
      await refused;

      expect(_books(server.state).bills, 0);
      expect(_books(server.state).pays, 0);
      expect(_books(server.state).stock, ShopData.sample().product(_product).stock);
      expect(OutboxRepository.isLocked((await outbox.getById(command.id))!), isTrue);
    });

    test('Yêu cầu gốc đến trước khi lệnh khóa commit: khóa bị từ chối', () async {
      final command = _receipt(c.data);
      final original = Completer<void>();
      server.hold = original;
      final sending = c.submitPaidReceipt(command);
      final ignored = sending.then((_) {}, onError: (_) {});
      await server.reached.future;
      final reloaded = open();

      final lockWire = Completer<void>();
      server.reached = Completer<void>();
      server.hold = lockWire;
      final locking = manual(shop: reloaded).lockReceipt(command.id, reason);
      final refused = expectLater(locking, throwsStateError);
      await server.reached.future;
      original.complete();
      await ignored;
      lockWire.complete();
      await refused;

      expect(_books(server.state).bills, 1);
      expect(_books(server.state).markers, 1);
      expect(
        server.state.audit.where((r) => r['operationType'] == OfflineBookOperation.lockedReceipt),
        isEmpty,
      );
    });

    test('Chỉ chủ được khóa, kiểm cả quyền trên máy chủ; bắt buộc lý do', () async {
      final command = await loseReply(net: ReceiptNet.lostNoReply);
      final calls = server.calls;

      await expectLater(manual().lockReceipt(command.id, 'ngắn'), throwsArgumentError);
      await expectLater(
        manual(serverActor: _sales).lockReceipt(command.id, reason),
        throwsStateError,
      );
      c.actor = _sales;
      await expectLater(manual().lockReceipt(command.id, reason), throwsStateError);

      expect(server.calls, calls);
      expect((await outbox.getById(command.id))!.status, 'failed');
    });

    test('Đơn bán hàng và phiếu nhập không công nợ không khóa được', () async {
      await outbox.journalBeforeSend(
        id: 'khac',
        operationType: OfflineBookOperation.linkedReceipt,
        payloadJson: jsonEncode({'id': 'khac', 'actorId': _owner.id}),
      );
      expect(ManualOutbox.canLock((await outbox.getById('khac'))!), isFalse);
    });
  });

  test('Bản demo vẫn lưu thẳng, không dùng hàng đợi', () async {
    final memory = _Memory(server.state.copy());
    final demo = ShopController(memory, memory.value.copy())
      ..attachCheckoutOutbox(outbox)
      ..actor = _owner;
    controllers.add(demo);

    await demo.submitPaidReceipt(_receipt(demo.data));

    expect(_books(memory.value).bills, 1);
    expect(await outbox.hasUnsettledOperations(), isFalse);
  });
}

class _Memory implements ShopRepository {
  _Memory(this.value);
  ShopData value;
  @override
  Future<ShopData> load() async => value.copy();
  @override
  Future<void> save(ShopData data) async => value = data.copy();
}
