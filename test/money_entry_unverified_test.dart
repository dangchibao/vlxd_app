import 'dart:async';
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
import 'package:vlxd_app/domain/admin_epoch.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/money_entry.dart';
import 'package:vlxd_app/domain/shop.dart';

import 'paid_receipt_unverified_test.dart' show ReceiptNet, ReceiptServer;

const _owner = Actor('employee-001', Role.owner);
const _sales = Actor('employee-001', Role.sales);
const _product = 'PR6060VD';
const _supplier = 'ncc-n4';
const _other = 'ncc-khac';
const _bill = 'bill-nhap-no-1';
const _otherBill = 'bill-nhap-no-2';
const _pay = 'luong-a';
const _otherPay = 'luong-b';

String _today() => BusinessLedger.today();

String _daysAgo(int days) =>
    DateTime.parse(_today())
        .subtract(Duration(days: days))
        .toIso8601String()
        .substring(0, 10);

void _debtReceipt(ShopData d, String id, String supplierId) {
  final p = d.product(_product);
  BusinessLedger.receiveWithSettlement(
    d,
    _owner,
    id: id,
    productId: _product,
    quantity: 14400,
    unitCost: 100000,
    receiptDate: DateTime.now(),
    supplierId: supplierId,
    paid: 0,
    method: 'cash',
    paymentDate: _today(),
    expectedRatio: p.ratio,
    expectedUnit: p.unit,
    expectedSecondaryUnit: p.hasPackConversion ? p.secondaryUnit : '',
  );
}

/// Two suppliers with one unpaid bill each, two payroll rows, both funds opened
/// yesterday.
void _seed(ShopData d) {
  BusinessLedger.saveSupplier(
    d,
    _owner,
    id: _other,
    supplierId: _other,
    expectedEventId: null,
    name: 'NCC khác',
    contact: '',
    phone: '',
    address: '',
    active: true,
  );
  _debtReceipt(d, 'nhap-no-1', _supplier);
  _debtReceipt(d, 'nhap-no-2', _other);
  d.payroll.addAll([
    {
      'id': _pay,
      'name': 'Thợ A',
      'period': '11/2026',
      'salary': 8000000,
      'advance': 1000000,
    },
    {
      'id': _otherPay,
      'name': 'Thợ B',
      'period': '11/2026',
      'salary': 6000000,
      'advance': 0,
    },
  ]);
  for (final method in ['cash', 'bank']) {
    _enter(d, 'fundOpen', id: 'mo-dau-$method', method: method);
    d.businessEntries.firstWhere(
      (r) => r['id'] == 'mo-dau-$method',
    )['at'] = DateTime.now()
        .toUtc()
        .subtract(const Duration(days: 1))
        .toIso8601String();
  }
}

/// A document written directly, as another device or an older client would.
void _enter(
  ShopData d,
  String kind, {
  required String id,
  String method = 'cash',
  String ref = '',
  int? amount,
}) => BusinessLedger.add(
  d,
  _owner,
  id: id,
  kind: kind,
  ref: ref,
  label: 'Máy khác ghi',
  amount: amount ?? (MoneyEntry.checkpoints.contains(kind) ? 5000000 : 100000),
  method: method,
  note: '',
  date: _today(),
);

String _refFor(String kind) => switch (kind) {
  'supplierPay' => _bill,
  'salaryPay' => _pay,
  _ => '',
};

OfflineBookOperation _slip(
  ShopData d,
  String kind, {
  String id = 'ct-1',
  String method = 'cash',
  String? ref,
  int? amount,
  String? date,
}) => OfflineBookOperation.moneySlip(
  id: id,
  actorId: 'employee-001',
  adminEpoch: d.adminEpoch,
  entry: MoneyEntry.capture(
    d,
    kind: kind,
    ref: ref ?? _refFor(kind),
    label: 'Chứng từ thử',
    amount:
        amount ?? (MoneyEntry.checkpoints.contains(kind) ? 5000000 : 100000),
    method: method,
    note: 'Ghi chú thử',
    date: date ?? _today(),
  ),
);

typedef _Money = ({
  int entries,
  int markers,
  int cash,
  int bank,
  int due,
  int advance,
});

/// Everything a money document may change, as the server holds it.
_Money _books(ShopData d) {
  int moved(String method) => d.businessEntries.fold<int>(
    0,
    (total, row) => total + BusinessLedger.fundMovement(d, row, method),
  );
  return (
    entries: d.businessEntries.length,
    markers: d.audit.where((r) => '${r['id']}'.startsWith('offline-')).length,
    cash: moved('cash'),
    bank: moved('bank'),
    due: BusinessLedger.supplierDue(
      d,
      d.businessEntries.firstWhere((r) => r['id'] == _bill),
    ),
    advance: d.payroll.firstWhere((r) => r['id'] == _pay)['advance'] as int,
  );
}

/// What one document of [kind] and [amount] from cash must change.
_Money _after(_Money b, String kind, int amount) => (
  entries: b.entries + 1,
  markers: b.markers + 1,
  cash:
      b.cash +
      (MoneyEntry.inflows.contains(kind)
          ? amount
          : MoneyEntry.checkpoints.contains(kind)
          ? 0
          : -amount),
  bank: b.bank + (kind == 'fundTransfer' ? amount : 0),
  due: b.due - (kind == 'supplierPay' ? amount : 0),
  advance: b.advance + (kind == 'salaryPay' ? amount : 0),
);

Matcher _refused(String part) => throwsA(
  isA<StateError>().having((e) => e.message, 'message', contains(part)),
);

PendingOperation _row(OfflineBookOperation command) => PendingOperation(
  id: command.id,
  operationType: command.type,
  payloadJson: command.encode(),
  status: 'failed',
  attempts: 1,
  createdAt: DateTime.now(),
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

class _Memory implements ShopRepository {
  _Memory(this.value);
  ShopData value;
  @override
  Future<ShopData> load() async => value.copy();
  @override
  Future<void> save(ShopData data) async => value = data.copy();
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
    _seed(server.state);
    c = open();
  });
  tearDown(() async {
    for (final controller in controllers) {
      controller.onClose();
    }
    controllers.clear();
    await db.close();
  });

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
      reconciler: OutboxReconciler(
        outbox: records,
        verifyRequest: (_) async => const RequestVerification(
          status: RequestVerificationStatus.uncertain,
        ),
        verifyBook: server.verifyBook,
      ),
      engine: SyncEngine(
        outbox: records,
        // The same steps the Firebase dispatcher takes for a book operation.
        dispatcher: (row) async {
          final command = OfflineBookOperation.decode(row);
          try {
            await server.transact(
              (data, actor) => command.apply(data, actor, fromOutbox: true),
              controller.actor!,
            );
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

  Future<OfflineBookOperation> lose(
    String kind, {
    ReceiptNet net = ReceiptNet.lostNoReply,
    String id = 'ct-1',
    String method = 'cash',
    ShopController? shop,
  }) async {
    final controller = shop ?? c;
    final command = _slip(controller.data, kind, id: id, method: method);
    server.net = net;
    await expectLater(
      controller.submitMoneyEntry(command),
      throwsA(isA<MoneyUnverified>()),
    );
    server.net = ReceiptNet.ok;
    return command;
  }

  group('Nội dung chứng từ', () {
    for (final kind in MoneyEntry.kinds) {
      test('$kind: một lần ghi đủ tác động và dấu; áp lại không đổi gì', () {
        final d = server.state.copy();
        final before = _books(d);
        final command = _slip(d, kind);

        command.apply(d, _owner);
        final once = _books(d);
        command.apply(d, _owner);
        command.apply(d, _owner, fromOutbox: true);

        expect(once, _after(before, kind, command.amount));
        expect(_books(d), once);
        expect(d.businessEntries.first['id'], command.id);
        expect(d.audit.first['id'], command.markerId);
        expect(d.audit.first['operationPayload'], command.encode());
        expect(
          OfflineBookOperation.decode(_row(command)).encode(),
          command.encode(),
        );
      });

      test('$kind: bị từ chối thì không đổi sổ; nhân viên không ghi được', () {
        final d = server.state.copy();
        final command = _slip(d, kind);
        final before = _books(d);

        expect(() => command.apply(d, _sales), throwsStateError);
        expect(
          () => command.lock(d, _sales, 'Không được phép làm việc này'),
          throwsStateError,
        );
        d.adminEpoch += 1;
        expect(
          () => command.apply(d, _owner),
          throwsA(isA<AdminEpochChanged>()),
        );
        expect(_books(d), before);
      });
    }

    test('Cùng mã khác nội dung bị từ chối', () {
      final d = server.state.copy();
      final command = _slip(d, 'expense');
      final others = [
        _slip(d, 'expense', amount: 200000),
        _slip(d, 'expense', method: 'bank'),
        _slip(d, 'capitalOut'),
      ];
      command.apply(d, _owner);
      final before = _books(d);

      for (final other in others) {
        expect(() => other.apply(d, _owner), _refused('nội dung khác'));
      }
      expect(_books(d), before);
    });

    test('Đặt số dư 0 được; khoản tiền 0 không được', () {
      final d = server.state.copy();
      _slip(d, 'fundOpen', amount: 0).apply(d, _owner);
      expect(d.businessEntries.first['amount'], 0);
      final before = _books(d);

      expect(
        () => _slip(d, 'expense', id: 'khong', amount: 0).apply(d, _owner),
        throwsArgumentError,
      );
      expect(_books(d), before);
    });

    test('Ghi muộn giữ ngày chứng từ gốc', () {
      final d = server.state.copy();
      final command = _slip(d, 'expense', date: _daysAgo(3));

      command.apply(d, _owner, fromOutbox: true);

      expect(d.businessEntries.first['date'], _daysAgo(3));
    });

    test('Chứng từ ngoài nhóm tiền và bản lưu hỏng bị từ chối', () {
      final d = server.state;
      expect(() => _slip(d, 'supplierBill'), throwsArgumentError);
      expect(() => _slip(d, 'financeReverse'), throwsArgumentError);
      expect(() => _slip(d, 'expense', method: 'none'), throwsArgumentError);

      final command = _slip(d, 'fundTransfer');
      for (final broken in [
        command.encode().replaceFirst('"target":"ct-1"', '"target":"khac"'),
        command.encode().replaceFirst('"bank":1,', ''),
        command.encode().replaceFirst('"kind":"fundTransfer"', '"kind":"x"'),
      ]) {
        expect(broken, isNot(command.encode()));
        expect(
          () => OfflineBookOperation.decode(
            _row(command).copyWith(payloadJson: broken),
          ),
          throwsFormatException,
        );
      }
    });
  });

  group('Điều kiện gốc', () {
    for (final kind in MoneyEntry.kinds) {
      test('$kind: quỹ đã đặt số dư hoặc kiểm sau khi lập thì không ghi', () {
        final d = server.state.copy();
        final command = _slip(d, kind);
        _enter(d, 'fundClose', id: 'kiem-sau');
        final before = _books(d);

        for (final fromOutbox in [false, true]) {
          expect(
            () => command.apply(d, _owner, fromOutbox: fromOutbox),
            throwsStateError,
          );
        }
        expect(_books(d), before);
      });
    }

    test('Kiểm quỹ khác không chặn; chuyển quỹ bị chặn bởi cả hai quỹ', () {
      final d = server.state.copy();
      final expense = _slip(d, 'expense', id: 'chi');
      final transfer = _slip(d, 'fundTransfer', id: 'chuyen');
      _enter(d, 'fundClose', id: 'kiem-nh', method: 'bank');

      expense.apply(d, _owner, fromOutbox: true);
      expect(() => transfer.apply(d, _owner), _refused('Quỹ ngân hàng'));
    });

    final debt = <String, void Function(ShopData)>{
      'phiếu đã được trả thêm': (d) =>
          _enter(d, 'supplierPay', id: 'tra-khac', ref: _bill, amount: 1000),
      'phiếu đã đổi nhà cung cấp': (d) => BusinessLedger.add(
        d,
        _owner,
        id: 'doi-ncc',
        kind: 'supplierLink',
        ref: _bill,
        label: 'NCC khác',
        amount: 0,
        method: 'none',
        note: 'Ghi nhầm nhà cung cấp',
        date: _today(),
        supplierId: _other,
      ),
    };
    debt.forEach((name, change) {
      test('Trả NCC: $name thì không ghi, không tự đổi số tiền', () {
        final d = server.state.copy();
        final command = _slip(d, 'supplierPay');
        change(d);
        final before = _books(d);

        expect(
          () => command.apply(d, _owner, fromOutbox: true),
          _refused('Công nợ phiếu nhập đã thay đổi'),
        );
        expect(_books(d), before);
      });
    });

    final payroll = <String, void Function(ShopData)>{
      'đã chi thêm': (d) =>
          _enter(d, 'salaryPay', id: 'chi-khac', ref: _pay, amount: 1000),
      'đã sửa tổng lương': (d) => d.setSalary(_pay, 9000000, 1000000, _owner),
      'đã sửa số đã ứng': (d) => d.setSalary(_pay, 8000000, 1100000, _owner),
    };
    payroll.forEach((name, change) {
      test('Chi lương: kỳ lương $name thì không ghi', () {
        final d = server.state.copy();
        final command = _slip(d, 'salaryPay');
        change(d);
        final before = _books(d);

        expect(
          () => command.apply(d, _owner, fromOutbox: true),
          _refused('Kỳ lương đã thay đổi'),
        );
        expect(_books(d), before);
      });
    });

    for (final kind in [
      'expense',
      'otherExpense',
      'capitalOut',
      'otherIncome',
      'capitalIn',
      'fundTransfer',
    ]) {
      test('$kind: đã có chứng từ giống ghi sau thì không gửi lại', () {
        final d = server.state.copy();
        final command = _slip(d, kind);
        _enter(d, kind, id: 'nhap-tay');
        final before = _books(d);

        expect(
          () => command.apply(d, _owner, fromOutbox: true),
          _refused('Đã có chứng từ cùng nhóm'),
        );
        expect(_books(d), before);
      });
    }

    test('Chứng từ khác số tiền, quỹ hoặc nhóm không chặn gửi lại', () {
      final d = server.state.copy();
      final command = _slip(d, 'expense');
      _enter(d, 'expense', id: 'khac-tien', amount: 100001);
      _enter(d, 'expense', id: 'khac-quy', method: 'bank');
      _enter(d, 'otherIncome', id: 'khac-nhom');

      command.apply(d, _owner, fromOutbox: true);

      expect(d.businessEntries.first['id'], command.id);
    });

    test('Chi ra khác loại cùng số tiền và quỹ vẫn chặn gửi lại', () {
      final d = server.state.copy();
      final command = _slip(d, 'expense');
      _enter(d, 'otherExpense', id: 'ghi-loai-khac');

      expect(
        () => command.apply(d, _owner, fromOutbox: true),
        _refused('Đã có chứng từ cùng nhóm'),
      );
    });

    for (final kind in MoneyEntry.checkpoints) {
      test('$kind: không gửi lại kể cả khi chưa có gì đổi', () {
        final d = server.state.copy();
        final command = _slip(d, kind);
        final before = _books(d);

        expect(command.resendable, isFalse);
        expect(
          () => command.apply(d, _owner, fromOutbox: true),
          _refused('không gửi lại'),
        );
        expect(_books(d), before);
        command.apply(d, _owner);
        expect(_books(d), _after(before, kind, command.amount));
      });
    }
  });

  group('Ghi trước khi gửi', () {
    test('Bản ghi bền đủ nội dung trong lúc gửi; thành công thì bỏ', () async {
      final command = _slip(c.data, 'expense');
      PendingOperation? during;
      server.onSend = () async => during = await outbox.getById(command.id);

      await c.submitMoneyEntry(command);

      expect(during!.status, 'failed');
      expect(during!.lastError, startsWith(OutboxRepository.unverifiedPrefix));
      expect(during!.payloadJson, command.encode());
      expect(OutboxRepository.canCancel(during!), isFalse);
      expect(await outbox.getById(command.id), isNull);
      expect(await c.hasUnsettledMoney(), isFalse);
    });

    test('Không lưu được trên máy thì không gửi', () async {
      final broken = open(store: _BrokenJournal(db));
      final before = _books(server.state);

      for (final kind in ['expense', 'fundTransfer']) {
        await expectLater(
          broken.submitMoneyEntry(_slip(broken.data, kind)),
          throwsStateError,
        );
      }
      final bare = ShopController(server, server.state.copy())..actor = _owner;
      controllers.add(bare);
      await expectLater(
        bare.submitMoneyEntry(_slip(bare.data, 'expense')),
        _refused('chưa sẵn sàng lưu chứng từ'),
      );

      expect(server.calls, 0);
      expect(_books(server.state), before);
    });

    test(
      'Chắc chắn chưa gửi hoặc máy chủ từ chối: không giữ bản ghi',
      () async {
        final command = _slip(c.data, 'expense');
        server.net = ReceiptNet.notSent;
        await expectLater(
          c.submitMoneyEntry(command),
          throwsA(isA<FirebaseException>()),
        );
        server.net = ReceiptNet.ok;
        expect(await outbox.getById(command.id), isNull);

        // Máy khác đã kiểm quỹ, máy này chưa thấy: lần gửi đầu bị từ chối.
        final stale = _slip(c.data, 'expense', id: 'cu');
        _enter(server.state, 'fundClose', id: 'kiem-may-khac');
        final before = _books(server.state);
        await expectLater(c.submitMoneyEntry(stale), _refused('Quỹ tiền mặt'));

        expect(await outbox.getById(stale.id), isNull);
        expect(_books(server.state), before);
      },
    );

    test('Nhân viên bán hàng không lưu, không gửi được', () async {
      final sales = open(actor: _sales);

      await expectLater(
        sales.submitMoneyEntry(_slip(sales.data, 'expense')),
        throwsStateError,
      );

      expect(server.calls, 0);
      expect(await outbox.unsettledOperations(), isEmpty);
    });

    for (final kind in MoneyEntry.kinds) {
      test(
        '$kind: mất phản hồi, đã ghi: không nhập lại, chỉ xác nhận',
        () async {
          final before = _books(server.state);
          final command = await lose(kind, net: ReceiptNet.appliedNoReply);
          final saved = _books(server.state);
          expect(saved, _after(before, kind, command.amount));
          expect(await c.hasUnsettledMoney(), isTrue);

          // Mã mới như khi mở lại hộp thoại, và đúng mã cũ.
          for (final again in [_slip(c.data, kind, id: 'ct-2'), command]) {
            await expectLater(c.submitMoneyEntry(again), throwsStateError);
          }
          await expectLater(manual().cancel(command.id), throwsStateError);
          expect(await manual().send(command.id), contains('Không gửi thêm'));

          expect(server.calls, 1);
          expect(_books(server.state), saved);
          expect((await outbox.getById(command.id))!.status, 'synced');
          expect(await c.hasUnsettledMoney(), isFalse);
        },
      );
    }

    for (final kind in MoneyEntry.kinds.difference(MoneyEntry.checkpoints)) {
      test('$kind: mất phản hồi, chưa ghi: gửi lại đúng một lần', () async {
        final before = _books(server.state);
        final command = await lose(kind);
        expect(_books(server.state), before);

        expect(await manual().check(command.id), contains('chưa có'));
        expect(server.calls, 1);

        await manual().send(command.id);
        await expectLater(manual().send(command.id), throwsStateError);

        expect(_books(server.state), _after(before, kind, command.amount));
        expect((await outbox.getById(command.id))!.status, 'synced');
        expect(server.calls, 2);
      });
    }

    for (final kind in MoneyEntry.checkpoints) {
      test(
        '$kind: mất phản hồi, chưa ghi: không gửi lại, chỉ khóa mã',
        () async {
          final before = _books(server.state);
          final command = await lose(kind);

          expect(await manual().check(command.id), contains('chưa có'));
          await expectLater(
            manual().send(command.id),
            _refused('không gửi lại'),
          );
          expect(server.calls, 1);
          expect(_books(server.state), before);
          expect((await outbox.getById(command.id))!.status, 'failed');

          await manual().lockReceipt(command.id, 'Đếm lại tiền và lập mới');
          await c.submitMoneyEntry(_slip(c.data, kind, id: 'ct-moi'));
          expect(_books(server.state), (
            entries: before.entries + 1,
            markers: before.markers + 2,
            cash: before.cash,
            bank: before.bank,
            due: before.due,
            advance: before.advance,
          ));
        },
      );
    }

    test('Gửi lại lại mất phản hồi: vẫn chỉ một chứng từ', () async {
      final before = _books(server.state);
      final command = await lose('expense');

      server.net = ReceiptNet.appliedNoReply;
      try {
        await manual().send(command.id);
      } on StateError catch (_) {
        // Chưa có phản hồi: bản ghi được giữ để kiểm tra.
      }
      server.net = ReceiptNet.ok;
      await manual().send(command.id).then((_) {}, onError: (_) {});

      expect((await outbox.getById(command.id))!.status, 'synced');
      expect(_books(server.state), _after(before, 'expense', 100000));
    });

    test('Bộ đồng bộ tự động không gửi, cả sau lần gửi tay thất bại', () async {
      final command = await lose('supplierPay');
      var dispatched = 0;
      final auto = SyncEngine(
        outbox: outbox,
        dispatcher: (_) async => dispatched++,
      );
      expect(await auto.processNext(), SyncAttemptResult.idle);

      server.net = ReceiptNet.lostNoReply;
      await expectLater(manual().send(command.id), throwsStateError);
      server.net = ReceiptNet.ok;

      expect(await auto.processNext(), SyncAttemptResult.idle);
      expect(dispatched, 0);
      final row = (await outbox.getById(command.id))!;
      expect(row.status, isNot('pending'));
      expect(OutboxRepository.canCancel(row), isFalse);
      expect(row.payloadJson, command.encode());
    });

    test('Đổi phiên trong lúc gửi: giữ bản ghi', () async {
      final command = _slip(c.data, 'capitalIn');
      server.onSend = () async {
        server.onSend = null;
        await c.clearSession();
      };

      await expectLater(
        c.submitMoneyEntry(command),
        throwsA(isA<SessionChangedAfterCommit>()),
      );

      expect((await outbox.getById(command.id))!.payloadJson, command.encode());
    });

    for (final kind in [
      'supplierPay',
      'salaryPay',
      'fundTransfer',
      'fundOpen',
    ]) {
      for (final applied in [true, false]) {
        test(
          '$kind: tắt ứng dụng khi đang gửi (máy chủ ${applied ? 'đã' : 'chưa'} ghi)',
          () async {
            final folder = await Directory.systemTemp.createTemp('vlxd_n5a_');
            addTearDown(() => folder.delete(recursive: true));
            final file = File('${folder.path}/outbox.sqlite');
            final first = AppDatabase.forTesting(NativeDatabase(file));
            final shop = open(store: OutboxRepository(first));
            final before = _books(server.state);
            final command = _slip(shop.data, kind);
            server.net = applied
                ? ReceiptNet.hangAfterWrite
                : ReceiptNet.hangBeforeWrite;
            unawaited(shop.submitMoneyEntry(command));
            await server.reached.future;
            await first.close();
            server.net = ReceiptNet.ok;

            final second = AppDatabase.forTesting(NativeDatabase(file));
            addTearDown(second.close);
            final records = OutboxRepository(second);
            final reopened = open(store: records);
            expect(
              (await records.getById(command.id))!.payloadJson,
              command.encode(),
            );
            await expectLater(
              reopened.submitMoneyEntry(_slip(reopened.data, kind, id: 'khac')),
              throwsStateError,
            );
            final actions = manual(shop: reopened, store: records);

            if (!applied && kind == 'fundOpen') {
              await expectLater(actions.send(command.id), throwsStateError);
              expect(_books(server.state), before);
              return;
            }
            await actions.send(command.id);

            expect((await records.getById(command.id))!.status, 'synced');
            expect(_books(server.state), _after(before, kind, command.amount));
          },
        );
      }
    }

    test('Hai thẻ cùng máy gửi cùng nhóm: chỉ một chứng từ được gửi', () async {
      final other = open();
      final before = _books(server.state);
      final results = await Future.wait([
        c
            .submitMoneyEntry(_slip(c.data, 'expense', id: 'tab-1'))
            .then((_) => true, onError: (_) => false),
        other
            .submitMoneyEntry(_slip(other.data, 'expense', id: 'tab-2'))
            .then((_) => true, onError: (_) => false),
      ]);

      expect(results.where((ok) => ok), hasLength(1));
      expect(_books(server.state), _after(before, 'expense', 100000));
    });

    test('Đang gửi thì không kiểm tra, gửi lại hay khóa được mã đó', () async {
      final command = _slip(c.data, 'expense');
      final wire = server.hold = Completer<void>();
      final sending = c.submitMoneyEntry(command);
      await server.reached.future;

      await expectLater(manual().check(command.id), throwsStateError);
      await expectLater(manual().send(command.id), throwsStateError);
      await expectLater(
        manual().lockReceipt(command.id, 'Khóa trong lúc đang gửi'),
        throwsStateError,
      );

      wire.complete();
      await sending;
    });
  });

  group('Hai máy', () {
    late AppDatabase secondDb;
    late OutboxRepository secondOutbox;
    late ShopController b;

    setUp(() {
      secondDb = AppDatabase.forTesting(NativeDatabase.memory());
      secondOutbox = OutboxRepository(secondDb);
      b = open(store: secondOutbox);
    });
    tearDown(() => secondDb.close());

    final cases = <String, (String, String, String, String)>{
      // máy A, máy B, quỹ máy B, lý do A bị từ chối
      'B ghi lại cùng khoản chi': (
        'expense',
        'expense',
        'cash',
        'Đã có chứng từ cùng nhóm',
      ),
      'B trả cùng phiếu nhập': (
        'supplierPay',
        'supplierPay',
        'bank',
        'Công nợ phiếu nhập đã thay đổi',
      ),
      'B chi cùng kỳ lương': (
        'salaryPay',
        'salaryPay',
        'bank',
        'Kỳ lương đã thay đổi',
      ),
      'B kiểm quỹ': ('expense', 'fundClose', 'cash', 'Quỹ tiền mặt'),
      'B đặt số dư quỹ đích': (
        'fundTransfer',
        'fundOpen',
        'bank',
        'Quỹ ngân hàng',
      ),
      'B chuyển cùng khoản': (
        'fundTransfer',
        'fundTransfer',
        'cash',
        'Đã có chứng từ cùng nhóm',
      ),
    };
    cases.forEach((name, row) {
      final (mine, theirs, method, reason) = row;
      test(
        'A chưa xác minh $mine, $name: A không gửi được, khóa được',
        () async {
          final command = await lose(mine);
          b.data = server.state.copy();
          await b.submitMoneyEntry(
            _slip(b.data, theirs, id: 'b-1', method: method),
          );
          final saved = _books(server.state);

          await expectLater(manual().send(command.id), _refused(reason));

          expect(_books(server.state), saved);
          expect(
            (await outbox.getById(command.id))!.payloadJson,
            command.encode(),
          );
          c.data = server.state.copy();
          await manual().lockReceipt(command.id, 'Máy khác đã ghi khoản này');
          expect(_books(server.state).entries, saved.entries);
          expect(_books(server.state).cash, saved.cash);
          expect(
            OutboxRepository.isLocked((await outbox.getById(command.id))!),
            isTrue,
          );
        },
      );
    });

    test(
      'Quỹ và công nợ đổi vì khoản không liên quan: A vẫn gửi lại được',
      () async {
        final command = await lose('supplierPay');
        b.data = server.state.copy();
        await b.submitMoneyEntry(_slip(b.data, 'expense', id: 'b-chi'));
        await b.submitMoneyEntry(
          _slip(
            b.data,
            'supplierPay',
            id: 'b-tra',
            ref: _otherBill,
            amount: 5000,
          ),
        );
        final saved = _books(server.state);

        await manual().send(command.id);

        expect(_books(server.state), _after(saved, 'supplierPay', 100000));
      },
    );

    test('Giới hạn: hai máy cùng nhập mới thì máy chủ ghi cả hai', () async {
      final before = _books(server.state);

      await c.submitMoneyEntry(_slip(c.data, 'expense', id: 'a'));
      await b.submitMoneyEntry(_slip(b.data, 'expense', id: 'b'));

      expect(_books(server.state).entries, before.entries + 2);
    });
  });

  group('Phạm vi khóa trên máy', () {
    Future<void> expectBlocked(OfflineBookOperation command) async {
      final calls = server.calls;
      await expectLater(c.submitMoneyEntry(command), throwsStateError);
      expect(server.calls, calls);
      expect(await outbox.getById(command.id), isNull);
    }

    OfflineBookOperation next(
      String kind, {
      String method = 'cash',
      String? ref,
    }) => _slip(
      c.data,
      kind,
      id: 'tiep-$kind-$method-$ref',
      method: method,
      ref: ref,
      amount: 7000,
    );

    test(
      'Khoản chi treo: chặn chi ra khác và mốc cùng quỹ, không chặn khoản khác',
      () async {
        await lose('expense');

        for (final kind in ['expense', 'otherExpense', 'capitalOut']) {
          await expectBlocked(next(kind));
          await expectBlocked(next(kind, method: 'bank'));
        }
        await expectBlocked(next('fundOpen'));
        await expectBlocked(next('fundClose'));
        await expectBlocked(next('fundTransfer', method: 'bank'));

        for (final allowed in [
          next('otherIncome'),
          next('capitalIn'),
          next('supplierPay'),
          next('salaryPay'),
          next('fundOpen', method: 'bank'),
        ]) {
          await c.submitMoneyEntry(allowed);
        }
      },
    );

    test(
      'Trả NCC treo: chặn mọi phiếu của NCC đó, kể cả phiếu nhập trả ngay',
      () async {
        _debtReceipt(server.state, 'nhap-no-3', _supplier);
        c.data = server.state.copy();
        await lose('supplierPay');

        await expectBlocked(next('supplierPay', ref: 'bill-nhap-no-3'));
        await expectBlocked(next('fundOpen'));
        await c.submitMoneyEntry(next('supplierPay', ref: _otherBill));
        await c.submitMoneyEntry(next('expense'));
        await c.submitMoneyEntry(next('salaryPay'));
      },
    );

    test('Chi lương treo: không sửa tay dòng lương đó, dòng khác vẫn sửa', () async {
      await lose('salaryPay');

      await expectLater(c.requireNoPendingSalary(_pay), throwsStateError);
      await c.requireNoPendingSalary(_otherPay);
    });

    test(
      'Chi lương treo: chặn mọi kỳ của người đó, không chặn người khác',
      () async {
        server.state.payroll.add({
          'id': 'luong-a-12',
          'name': 'Thợ A',
          'period': '12/2026',
          'salary': 8000000,
          'advance': 0,
        });
        c.data = server.state.copy();
        await lose('salaryPay');

        await expectBlocked(next('salaryPay', ref: 'luong-a-12'));
        await c.submitMoneyEntry(next('salaryPay', ref: _otherPay));
      },
    );

    test(
      'Mốc quỹ treo: chặn mốc cùng quỹ; khoản phát sinh vẫn ghi được',
      () async {
        final command = await lose('fundOpen');

        await expectBlocked(next('fundOpen'));
        await expectBlocked(next('fundClose'));
        await c.submitMoneyEntry(next('fundClose', method: 'bank'));
        await c.submitMoneyEntry(next('expense'));
        // Không gửi lại được, nên mốc cũ không đè lên khoản vừa ghi.
        await expectLater(manual().send(command.id), throwsStateError);
      },
    );

    test(
      'Chuyển quỹ treo: chặn mốc cả hai quỹ; chuyển quỹ chờ mọi bản ghi',
      () async {
        await lose('fundTransfer');

        await expectBlocked(next('fundOpen'));
        await expectBlocked(next('fundOpen', method: 'bank'));
        await expectBlocked(next('fundTransfer', method: 'bank'));
        await c.submitMoneyEntry(next('expense'));
      },
    );

    test(
      'Bản ghi tiền treo vẫn chặn phiếu nhập trả ngay như trước (N4)',
      () async {
        await lose('expense');
        final p = c.data.product(_product);
        final receipt = OfflineBookOperation(
          adminEpoch: c.data.adminEpoch,
          type: OfflineBookOperation.paidReceipt,
          id: 'nhap-moi',
          actorId: 'employee-001',
          target: _product,
          amount: 14400,
          cost: 100000,
          ratio: p.ratio,
          unit: p.unit,
          secondaryUnit: p.hasPackConversion ? p.secondaryUnit : '',
          supplierId: _other,
          date: DateTime.now(),
          paid: 0,
          paymentMethod: 'bank',
          paidDate: _today(),
          fundChecks: BusinessLedger.fundChecks(c.data, 'bank'),
          createdAt: DateTime.now().toUtc(),
        );

        await expectLater(
          c.submitPaidReceipt(receipt),
          _refused('Thiết bị đang có'),
        );
      },
    );

    test(
      'Phiếu nhập trả ngay treo: chặn trả NCC đó và mốc quỹ đã chi',
      () async {
        final p = c.data.product(_product);
        server.net = ReceiptNet.lostNoReply;
        await expectLater(
          c.submitPaidReceipt(
            OfflineBookOperation(
              adminEpoch: c.data.adminEpoch,
              type: OfflineBookOperation.paidReceipt,
              id: 'nhap-treo',
              actorId: 'employee-001',
              target: _product,
              amount: 14400,
              cost: 100000,
              ratio: p.ratio,
              unit: p.unit,
              secondaryUnit: p.hasPackConversion ? p.secondaryUnit : '',
              supplierId: _supplier,
              date: DateTime.now(),
              paid: 30000,
              paymentMethod: 'cash',
              paidDate: _today(),
              fundChecks: BusinessLedger.fundChecks(c.data, 'cash'),
              createdAt: DateTime.now().toUtc(),
            ),
          ),
          throwsA(isA<ReceiptUnverified>()),
        );
        server.net = ReceiptNet.ok;

        await expectBlocked(next('supplierPay'));
        await expectBlocked(next('fundOpen'));
        await c.submitMoneyEntry(next('supplierPay', ref: _otherBill));
        await c.submitMoneyEntry(next('fundOpen', method: 'bank'));
        await c.submitMoneyEntry(next('expense'));
      },
    );

    test('Bản ghi tiền không đọc được thì chặn chứng từ tiền mới', () async {
      await outbox.journalBeforeSend(
        id: 'hong',
        operationType: OfflineBookOperation.money,
        payloadJson: '{"id":"hong"}',
      );

      await expectBlocked(next('expense'));
    });

    test('Đóng bản ghi (đã xác nhận hoặc đã khóa) thì hết chặn', () async {
      final confirmed = await lose('expense', net: ReceiptNet.appliedNoReply);
      final locked = await lose('otherIncome', id: 'ct-2');

      await manual().check(confirmed.id);
      await manual().lockReceipt(locked.id, 'Khoản thu này không có');

      await c.submitMoneyEntry(next('expense'));
      await c.submitMoneyEntry(next('otherIncome'));
      await c.submitMoneyEntry(next('fundTransfer'));
    });
  });

  group('Khóa mã chứng từ', () {
    const reason = 'Chưa chi tiền, lập lại sau';

    for (final kind in MoneyEntry.kinds) {
      test(
        '$kind: khóa không đổi sổ; yêu cầu đến muộn không ghi được',
        () async {
          final before = _books(server.state);
          final command = _slip(c.data, kind);
          final wire = server.hold = Completer<void>();
          final late = c.submitMoneyEntry(command);
          final refused = expectLater(late, throwsStateError);
          await server.reached.future;
          final reloaded = open();

          expect(
            await manual(shop: reloaded).lockReceipt(command.id, reason),
            contains('Đã khóa mã chứng từ'),
          );
          wire.complete();
          await refused;
          final row = (await outbox.getById(command.id))!;

          expect(OutboxRepository.isLocked(row), isTrue);
          expect(row.status, 'cancelled');
          expect(row.payloadJson, command.encode());
          expect(row.lastError, contains(reason));
          expect(_books(server.state), (
            entries: before.entries,
            markers: before.markers + 1,
            cash: before.cash,
            bank: before.bank,
            due: before.due,
            advance: before.advance,
          ));
          expect(
            server.state.audit.first['operationType'],
            OfflineBookOperation.lockedMoney,
          );
          expect(server.state.audit.first['detail'], contains(reason));
          await expectLater(manual().send(command.id), throwsStateError);
          expect(
            () => command.apply(server.state.copy(), _owner),
            _refused('đã được khóa'),
          );
        },
      );
    }

    test('Yêu cầu gốc đến trước lệnh khóa: khóa bị từ chối', () async {
      final before = _books(server.state);
      final command = _slip(c.data, 'supplierPay');
      final original = Completer<void>();
      server.hold = original;
      final sending = c.submitMoneyEntry(command);
      final ignored = sending.then((_) {}, onError: (_) {});
      await server.reached.future;
      final reloaded = open();
      final lockWire = Completer<void>();
      server.reached = Completer<void>();
      server.hold = lockWire;
      final refused = expectLater(
        manual(shop: reloaded).lockReceipt(command.id, reason),
        throwsStateError,
      );
      await server.reached.future;

      original.complete();
      await ignored;
      lockWire.complete();
      await refused;

      expect(_books(server.state), _after(before, 'supplierPay', 100000));
    });

    test('Máy chủ đã ghi: không khóa, chỉ xác nhận', () async {
      final command = await lose('salaryPay', net: ReceiptNet.appliedNoReply);
      final saved = _books(server.state);

      expect(
        await manual().lockReceipt(command.id, reason),
        contains('không khóa'),
      );

      expect((await outbox.getById(command.id))!.status, 'synced');
      expect(_books(server.state), saved);
    });

    test('Có chứng từ cùng mã nhưng thiếu dấu: không khóa', () async {
      final command = await lose('expense', net: ReceiptNet.appliedNoReply);
      server.state.audit.removeWhere((r) => r['id'] == command.markerId);
      final saved = _books(server.state);

      await expectLater(
        manual().lockReceipt(command.id, reason),
        _refused('Cần đối chiếu'),
      );

      expect(_books(server.state), saved);
    });

    for (final applied in [true, false]) {
      test(
        'Mất phản hồi khi khóa (máy chủ ${applied ? 'đã' : 'chưa'} khóa)',
        () async {
          final before = _books(server.state);
          final command = await lose('expense');
          server.net = applied
              ? ReceiptNet.appliedNoReply
              : ReceiptNet.lostNoReply;
          await expectLater(
            manual().lockReceipt(command.id, reason),
            throwsA(isA<UnconfirmedCommit>()),
          );
          server.net = ReceiptNet.ok;
          // Chưa chắc đã khóa thì chưa được lập mã mới.
          await expectLater(
            c.submitMoneyEntry(_slip(c.data, 'expense', id: 'som')),
            throwsStateError,
          );
          if (applied) {
            expect(await manual().check(command.id), contains('đã được khóa'));
            await expectLater(manual().send(command.id), throwsStateError);
          }

          await manual().lockReceipt(command.id, reason);

          expect(_books(server.state).markers, before.markers + 1);
          expect(_books(server.state).entries, before.entries);
          await c.submitMoneyEntry(_slip(c.data, 'expense', id: 'moi'));
          expect(_books(server.state).cash, before.cash - 100000);
        },
      );
    }

    test('Chỉ chủ, kiểm cả quyền trên máy chủ; bắt buộc lý do', () async {
      final command = await lose('expense');
      final calls = server.calls;

      await expectLater(
        manual().lockReceipt(command.id, 'ngắn'),
        throwsArgumentError,
      );
      await expectLater(
        manual(serverActor: _sales).lockReceipt(command.id, reason),
        _refused('Chỉ chủ cửa hàng được khóa mã chứng từ'),
      );
      c.actor = _sales;
      await expectLater(
        manual().lockReceipt(command.id, reason),
        _refused('Chỉ chủ'),
      );

      expect(server.calls, calls);
      expect((await outbox.getById(command.id))!.status, 'failed');
    });

    test('Mất quyền chủ: không gửi lại, thông báo đúng việc', () async {
      final command = await lose('salaryPay');
      final calls = server.calls;
      final before = (await outbox.getById(command.id))!;
      c.actor = _sales;

      await expectLater(
        manual().send(command.id),
        _refused('Chỉ chủ cửa hàng được gửi lại chứng từ này'),
      );

      final after = (await outbox.getById(command.id))!;
      expect(server.calls, calls);
      expect(after.status, 'failed');
      expect(after.attempts, before.attempts);
    });
  });

  test('Bản demo vẫn lưu thẳng, không dùng hàng đợi', () async {
    final memory = _Memory(server.state.copy());
    final demo = ShopController(memory, memory.value.copy())
      ..attachCheckoutOutbox(outbox)
      ..actor = _owner;
    controllers.add(demo);
    final before = _books(memory.value);

    await demo.submitMoneyEntry(_slip(demo.data, 'salaryPay'));

    expect(_books(memory.value), _after(before, 'salaryPay', 100000));
    expect(await outbox.hasUnsettledOperations(), isFalse);
    expect(await demo.hasUnsettledMoney(), isFalse);
  });
}
