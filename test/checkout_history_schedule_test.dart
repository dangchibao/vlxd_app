import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/data/local/app_database.dart';
import 'package:vlxd_app/data/sync/auto_recovery_service.dart';
import 'package:vlxd_app/data/sync/checkout_content.dart';
import 'package:vlxd_app/data/sync/firebase_request_verifier.dart';
import 'package:vlxd_app/data/sync/offline_checkout_command.dart';
import 'package:vlxd_app/data/sync/outbox_reconciler.dart';
import 'package:vlxd_app/data/sync/outbox_repository.dart';
import 'package:vlxd_app/data/sync/server_check_schedule.dart';
import 'package:vlxd_app/domain/partial_return.dart';
import 'package:vlxd_app/domain/shop.dart';

const _owner = Actor('employee-001', Role.owner);
const _product = 'PR6060VD';

void main() {
  group('Giao dịch gốc và thay đổi hợp lệ sau đó', () {
    late ShopData data;
    setUp(() => data = ShopData.sample());

    ({Json order, OfflineCheckoutCommand sent}) sell({
      bool hold = false,
      int paid = 100000,
      List<int> areas = const [43200],
    }) {
      final product = data.product(_product);
      final lines = [for (final area in areas) CartLine(_product, area)];
      final sent = OfflineCheckoutCommand(
        requestId: 'req-h',
        actorId: _owner.id,
        customerId: 'KH001',
        lines: [
          for (final area in areas)
            OfflineCheckoutLine(
              productId: _product,
              area: area,
              note: '',
              quotedPrice: product.price,
              quotedRatio: product.ratio,
            ),
        ],
        paid: paid,
        paymentMethod: paid > 0 ? 'cash' : null,
        ship: 0,
        hold: hold,
        negativeReason: '',
        createdAt: DateTime.now().toUtc(),
      );
      final order = data.checkout(
        requestId: 'req-h',
        lines: lines,
        customerId: 'KH001',
        paid: paid,
        paymentMethod: paid > 0 ? 'cash' : null,
        ship: 0,
        hold: hold,
        actor: _owner,
      );
      return (order: order, sent: sent);
    }

    OfflineCheckoutCommand as(OfflineCheckoutCommand sent, {required bool hold}) =>
        OfflineCheckoutCommand.decode(
          jsonEncode(sent.toJson()..['hold'] = hold),
        );

    test('Giao hàng giữ, thu nợ, sửa lần thu vẫn là giao dịch gốc', () {
      final sale = sell(hold: true);
      data.fulfilHeld('${sale.order['id']}', _owner);
      data.recordPayment('${sale.order['id']}', 5000, 'p2', _owner);
      data.correctPayment(
        '${sale.order['id']}',
        'req-h-first',
        90000,
        'Nhập nhầm',
        'fix',
        _owner,
      );
      expect(checkoutDifferences(sale.sent, sale.order), isEmpty);
      expect(
        matchesSentCheckout(as(sale.sent, hold: false), sale.order),
        isFalse,
        reason: 'giữ hàng đã giao không phải bán thẳng',
      );
    });

    test('Hủy đơn giữ vẫn là giao dịch gốc', () {
      final sale = sell(hold: true, paid: 0);
      data.cancelHeld('${sale.order['id']}', 'Khách đổi ý', _owner);
      expect(matchesSentCheckout(sale.sent, sale.order), isTrue);
      expect(matchesSentCheckout(as(sale.sent, hold: false), sale.order), isFalse);
    });

    test('Trả toàn bộ đơn bán và đơn giữ đã giao', () {
      for (final hold in [false, true]) {
        data = ShopData.sample();
        final sale = sell(hold: hold);
        if (hold) data.fulfilHeld('${sale.order['id']}', _owner);
        data.returnSoldOrder(
          '${sale.order['id']}',
          'Hàng lỗi màu',
          _owner,
          cashWasReturned: true,
        );
        expect(matchesSentCheckout(sale.sent, sale.order), isTrue);
        expect(
          matchesSentCheckout(as(sale.sent, hold: !hold), sale.order),
          isFalse,
        );
      }
    });

    test('Trạng thái không giải thích được thì chưa kết luận', () {
      final sale = sell();
      expect(
        matchesSentCheckout(sale.sent, {...sale.order, 'status': 'Khác'}),
        isNull,
      );
      expect(
        matchesSentCheckout(sale.sent, {...sale.order, 'status': 'Đã hủy'}),
        isNull,
      );
    });

    test('Trả một phần nhiều lần: so với hóa đơn trước lần trả đầu', () async {
      final sale = sell(areas: [43200, 28800]);
      final id = '${sale.order['id']}';
      Json current() => data.orders.firstWhere((o) => o['id'] == id);
      for (final (entry, quantity) in [('r1', 14400), ('r2', 14400)]) {
        PartialReturn.commit(
          data,
          _owner,
          id: entry,
          expected: Json.from(jsonDecode(jsonEncode(current())) as Map),
          index: 0,
          quantity: quantity,
          reason: 'Khách trả bớt',
          cashReturned: true,
          method: 'cash',
        );
      }
      Future<Json?> ledger(String entry) async =>
          data.businessEntries.where((e) => e['id'] == entry).firstOrNull;

      expect(matchesSentCheckout(sale.sent, current()), isFalse);
      final original = (await originalInvoice(current(), ledger))!;
      expect(matchesSentCheckout(sale.sent, original), isTrue);

      expect(await originalInvoice(current(), (_) async => null), isNull);
      expect(
        await originalInvoice(
          current(),
          (e) async => {...(await ledger(e))!, 'ref': 'DH-khac'},
        ),
        isNull,
      );
    });
  });

  group('Giãn cách và giới hạn kiểm tra tự động', () {
    var now = DateTime(2026, 12, 4, 8);
    setUp(() => now = DateTime(2026, 12, 4, 8));

    /// Runs the 10-second loop for [duration], returns server reads.
    Future<int> run(
      AutoRecoveryService recovery,
      int Function() reads,
      Duration duration,
    ) async {
      final before = reads();
      final end = now.add(duration);
      while (now.isBefore(end)) {
        await recovery.sweep(actorId: _owner.id);
        now = now.add(const Duration(seconds: 10));
      }
      return reads() - before;
    }

    test('Chưa thấy trên máy chủ: tối đa 8 lần đọc, không đổi bản ghi', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final outbox = OutboxRepository(db);
      await outbox.enqueue(
        id: 'q',
        operationType: 'checkout.v1',
        payloadJson: OfflineCheckoutCommand(
          requestId: 'q',
          actorId: _owner.id,
          customerId: '',
          lines: const [],
          paid: 0,
          ship: 0,
          hold: false,
          negativeReason: '',
          createdAt: now,
        ).encode(),
      );
      await outbox.markFailed('q', 'unverified: x');
      final before = (await outbox.getById('q'))!;
      var reads = 0;
      var answer = RequestVerificationStatus.notFound;
      final schedule = ServerCheckSchedule(clock: () => now);
      final recovery = AutoRecoveryService(
        outbox: outbox,
        reconciler: OutboxReconciler(
          outbox: outbox,
          verifyRequest: (_) async {
            reads++;
            return RequestVerification(status: answer);
          },
        ),
        schedule: schedule,
      );

      // Without a schedule this hour would cost 360 reads.
      expect(await run(recovery, () => reads, const Duration(hours: 1)), 8);
      expect(await run(recovery, () => reads, const Duration(hours: 5)), 0);
      expect(await outbox.getById('q'), before);

      // A person asking starts over.
      schedule.reset();
      expect(await run(recovery, () => reads, const Duration(seconds: 10)), 1);

      // Unreachable: spaced out, and a restored connection checks at once.
      schedule.reset();
      answer = RequestVerificationStatus.uncertain;
      expect(
        await run(recovery, () => reads, const Duration(hours: 1)),
        lessThanOrEqualTo(10),
      );
      schedule.connectionRestored();
      expect(await run(recovery, () => reads, const Duration(seconds: 10)), 1);
    });

    test('Đơn chưa gửi chỉ giãn cách, tối đa một phút, không hết lượt', () {
      final schedule = ServerCheckSchedule(
        clock: () => now,
        maxDelay: const Duration(minutes: 1),
        maxAnswers: null,
        maxTries: null,
      );
      for (var i = 0; i < 200; i++) {
        schedule.unreachable('p');
      }
      expect(schedule.isDue('p'), isFalse);
      now = now.add(const Duration(minutes: 1));
      expect(schedule.isDue('p'), isTrue);
    });
  });
}
