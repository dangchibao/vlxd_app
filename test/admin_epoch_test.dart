import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:vlxd_app/domain/admin_epoch.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/data/local/app_database.dart';
import 'package:vlxd_app/data/local/shop_snapshot_cache.dart';
import 'package:vlxd_app/data/sync/offline_checkout_command.dart';
import 'package:vlxd_app/data/sync/offline_book_operation.dart';
import 'package:vlxd_app/data/sync/outbox_repository.dart';
import 'package:vlxd_app/data/sync/sync_failure.dart';

void main() {
  test('legacy epoch and strict parsing; invalidate incremental checkpoint', () {
    expect(parseAdminEpoch(null), 0);
    expect(parseAdminEpoch(2), 2);
    for (final invalid in [-1, '2', 1.5, true]) {
      expect(() => parseAdminEpoch(invalid), throwsFormatException);
    }
    expect(canUseIncrementalAdminEpoch(0, 1), isFalse);
    expect(canUseIncrementalAdminEpoch(2, 2), isTrue);
    expect(() => requireAdminEpoch(0, 1), throwsA(isA<AdminEpochChanged>()));
    expect(SyncFailureClassifier.classify(const AdminEpochChanged()), SyncFailureKind.permanent);
  });
  test('server epoch survives copy and SQLite offline snapshot', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final cache = ShopSnapshotCache(db);
    final data = ShopData.sample();
    expect(data.toJson().containsKey('adminEpoch'), isFalse);
    data.adminEpoch = 4;
    expect(data.copy().adminEpoch, 4);
    await cache.save('operator', data);
    expect((await cache.load('operator'))?.data.adminEpoch, 4);
  });
  test('legacy checkout payload unchanged; epoch persists with new checkout', () {
    OfflineCheckoutCommand command(int epoch) => OfflineCheckoutCommand(
      adminEpoch: epoch, requestId: 'sale-1', actorId: 'operator', customerId: '',
      lines: const [OfflineCheckoutLine(productId: 'p', area: 1, note: '', quotedPrice: 100, quotedRatio: 0)],
      paid: 0, ship: 0, hold: false, negativeReason: '', createdAt: DateTime.utc(2026, 11, 25));
    final old = command(0).encode();
    expect(jsonDecode(old).containsKey('adminEpoch'), isFalse);
    expect(OfflineCheckoutCommand.decode(old).encode(), old);
    expect(OfflineCheckoutCommand.decode(command(7).encode()).adminEpoch, 7);
  });
  test('stale receipt cannot mutate stock; new reviewed receipt can apply once', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final outbox = OutboxRepository(db);
    final data = ShopData.sample()..adminEpoch = 2;
    final p = data.products.first;
    final actor = Actor('operator', Role.sales);
    OfflineBookOperation receipt(int epoch, String id) => OfflineBookOperation(
      adminEpoch: epoch, type: OfflineBookOperation.receipt, id: id,
      actorId: actor.id, target: p.id, amount: 10000, cost: 100000,
      ratio: p.ratio, unit: p.unit, date: DateTime.now().toUtc().subtract(const Duration(days: 1)));
    final old = receipt(0, 'old');
    final before = jsonEncode(data.toJson());
    await outbox.enqueue(id: old.id, operationType: old.type, payloadJson: old.encode());
    final pending = (await outbox.getPending()).single;
    expect(OfflineBookOperation.decode(pending).encode(), old.encode());
    expect(() => old.apply(data, actor), throwsA(isA<AdminEpochChanged>()));
    expect(jsonEncode(data.toJson()), before);
    final fresh = receipt(2, 'fresh');
    final stock = p.stock;
    fresh.apply(data, actor);
    fresh.apply(data, actor);
    expect(p.stock, stock + 10000);
    expect((await outbox.getPending()).single.id, old.id);
  });
}
