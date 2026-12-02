import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/business_review.dart';
import 'package:vlxd_app/data/sync/auto_sync_coordinator.dart';
import 'package:vlxd_app/data/sync/offline_checkout_command.dart';

void main() {
  test('new count records variance without resetting balance; legacy marker still works', () {
    final d = ShopData.empty();
    d.businessEntries.add({'id':'opening','kind':'fundOpen','method':'cash','amount':10000,'at':'2026-01-01T00:00:00Z'});
    d.businessEntries.add({'id':'legacy','kind':'fundClose','method':'cash','amount':9000,'at':'2026-01-02T00:00:00Z'});
    const actor = Actor('owner', Role.owner);
    BusinessLedger.add(d, actor, id:'check',kind:'fundClose',ref:'',label:'Tiền mặt',amount:8500,method:'cash',note:'Kiểm đếm',date:BusinessLedger.today());
    final check = d.businessEntries.first;
    expect(check['ref'], BusinessLedger.reconciliationRef);
    expect(check['details'], {'expected':9000,'variance':-500});
    expect(BusinessLedger.fund(d,'cash').subtotal,9000);
    expect(BusinessLedger.fund(d,'bank').subtotal,isNull);
  });
  test('missing reversal original cannot produce a verified profit', () {
    final d=ShopData.empty()..businessEntries.add({'id':'bad','kind':'financeReverse','ref':'missing','amount':100,'date':'2026-11-01'});
    final report=BusinessReview.calculate(d,DateTime(2026,11),DateTime(2026,11,30));
    expect(report.rows.last[1],isNull);
    expect(report.rows[8][1],isNull);
  });
  test('only verified temporary retries may continue after three attempts', () {
    final command = OfflineCheckoutCommand(requestId:'r',actorId:'owner',customerId:'',
      lines: const [OfflineCheckoutLine(productId:'p',area:10000,note:'',quotedPrice:10,quotedRatio:10000)],
      paid:10,ship:0,hold:false,negativeReason:'',createdAt:DateTime.now());
    bool retry(String error) => AutoSyncCoordinator.canRetryTemporary(command:command,operationId:'r',status:'failed',lastError:error,attempts:9,actorId:'owner');
    expect(retry('temporary: unavailable'),isTrue);
    expect(retry('uncertain: unknown'),isFalse);
    expect(retry('permanent: permission-denied'),isFalse);
    expect(AutoSyncCoordinator.canAttempt(command:command,operationId:'r',status:'pending',attempts:9,actorId:'owner',lastError:'auto-retry-verified'),isTrue);
    expect(AutoSyncCoordinator.canAttempt(command:command,operationId:'r',status:'pending',attempts:9,actorId:'owner'),isFalse);
  });
  test('temporary retry delay grows and is bounded', () {
    expect(AutoSyncCoordinator.retryDelay(1).inSeconds,10);
    expect(AutoSyncCoordinator.retryDelay(3).inSeconds,40);
    expect(AutoSyncCoordinator.retryDelay(100).inSeconds,160);
  });
}
