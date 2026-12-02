import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/partial_return.dart';
void main(){
 const owner=Actor('owner',Role.owner), staff=Actor('staff',Role.sales);
 test('expense is append-only and cannot be reversed twice',(){final d=ShopData.empty();void add(String id,String kind,String ref,Actor a)=>BusinessLedger.add(d,a,id:id,kind:kind,ref:ref,label:'Tiền điện',amount:1000,method:'cash',note:'Đối chiếu hoàn chi',date:BusinessLedger.today());expect(()=>add('x','expense','',staff),throwsStateError);add('a','expense','',owner);add('b','expenseReverse','a',owner);expect(()=>add('c','expenseReverse','a',owner),throwsStateError);expect(d.copy().businessEntries.length,2);});
 test('salary payment updates advance once and rejects excess',(){final d=ShopData.empty()..payroll.add({'id':'P','salary':1000,'advance':200});void pay(String id,int amount)=>BusinessLedger.add(d,owner,id:id,kind:'salaryPay',ref:'P',label:'Lương',amount:amount,method:'bank',note:'Đã trả',date:BusinessLedger.today());pay('a',300);expect(d.payroll.first['advance'],500);expect(()=>pay('b',501),throwsStateError);expect(d.businessEntries.length,1);});
 test('partial return preview preserves original and calculates refund',(){final o=<String,dynamic>{'id':'D','status':'Đã bán','subtotal':100000,'total':100000,'ship':0,'payments':[{'amount':100000}],'lines':[{'area':20000,'amount':100000,'allocations':[{'lot':'L','area':20000,'cost':30000}]}]};final result=PartialReturn.preview(o,0,10000);expect(result.credit,50000);expect(result.refund,50000);expect(o['total'],100000);expect(result.order['total'],50000);});
}
