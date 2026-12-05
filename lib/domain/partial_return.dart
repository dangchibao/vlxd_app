import 'dart:convert';
import 'dart:math';
import 'shop.dart';
import 'business_ledger.dart';

/// Preview and commit share one deterministic calculation. The original
/// commercial snapshot is retained in the immutable return ledger document.
/// Restrict this first implementation to orders without active deliveries.
class PartialReturn {
  static ({Json order, List<Json> allocations, int refund, int credit}) preview(Json original, int index, int quantity) {
    if(original['status']!='Đã bán'||original['adminVoided']==true) throw StateError('Chỉ trả đơn đã bán.');
    final o=Json.from(jsonDecode(jsonEncode(original)) as Map);
    final lines=(o['lines'] as List).cast<Map>();
    if(index<0||index>=lines.length) throw ArgumentError('Dòng hàng không hợp lệ.');
    final line=lines[index], q=line['area'] as int, gross=line['amount'] as int;
    if(quantity<=0||quantity>q||(quantity==q&&lines.length==1)) throw StateError('Chọn một phần; nếu trả hết hãy dùng Trả toàn bộ.');
    int portion(int value,int n,int denominator)=>(BigInt.from(value)*BigInt.from(n)~/BigInt.from(denominator)).toInt();
    final discount=o['discount'] as int? ?? 0;
    final subtotal = o['subtotal'];
    final shipping = o['ship'];
    final total = o['total'];
    final previousRefund = o['refund'] ?? 0;
    if (subtotal is! int || subtotal < 0 || shipping is! int || shipping < 0 ||
        total is! int || total != subtotal + shipping || discount < 0 ||
        previousRefund is! int || previousRefund < 0 ||
        o['payments'] is! List) {
      throw StateError('Đơn hàng có số liệu tiền chưa hợp lệ.');
    }
    final collected = ShopData.collected(o);
    if (previousRefund > collected || collected - previousRefund > total) {
      throw StateError('Cần đối chiếu số tiền thu và hoàn trước khi trả.');
    }
    final grossTotal = subtotal + discount;
    if (lines.any((l) => l['amount'] is! int || (l['amount'] as int) < 0) ||
        lines.fold<int>(0, (total, l) => total + (l['amount'] as int)) != grossTotal) {
      throw StateError('Tổng các dòng hàng không khớp đơn gốc.');
    }
    if(grossTotal<=0||gross<0) throw StateError('Đơn thiếu giá trị hợp lệ.');
    final grossCredit=portion(gross,quantity,q);
    final discountCredit=portion(discount,grossCredit,grossTotal);
    final credit=grossCredit-discountCredit;
    if(credit<0||credit>o['subtotal']) throw StateError('Giá trị trả không hợp lệ.');
    final allocations=<Json>[], keep=<Json>[];var left=quantity, sum=0;
    for(final raw in line['allocations'] as List){final a=Json.from(raw as Map);final n=a['area'] as int;if(n<=0||'${a['lot']}'.startsWith('AM-')||a['cost'] is! int)throw StateError('Cần đối chiếu lô gốc trước khi trả.');sum+=n;final take=min(left,n);if(take>0)allocations.add({...a,'area':take});if(n>take)keep.add({...a,'area':n-take});left-=take;}
    if(left!=0||sum!=q)throw StateError('Phân bổ lô không khớp.');
    if (q == quantity) {
      lines.removeAt(index);
    } else {
      line['area'] = q - quantity;
      line['amount'] = gross - grossCredit;
      line['allocations'] = keep;
      // Do not invent a decimal sold-unit snapshot when quantities were rounded.
      line.remove('saleQuantity');line.remove('salePrice');
    }
    o['lines']=lines;
    o['subtotal']=(o['subtotal'] as int)-credit;
    if (discount - discountCredit > 0) {
      o['discount'] = discount - discountCredit;
    } else {
      o.remove('discount');
    }
    o['total']=(o['subtotal'] as int)+(o['ship'] as int);
    final refund=max(0,ShopData.netCollected(original)-(o['total'] as int));
    o['refund']=(original['refund'] as int? ?? 0)+refund;
    return(order:o,allocations:allocations,refund:refund,credit:credit);
  }
  static void commit(ShopData d,Actor a,{required String id,required Json expected,required int index,required int quantity,required String reason,required bool cashReturned,required String method,String? date}) {
    // A stored slip keeps the day it was made when it is sent later.
    final day = date ?? BusinessLedger.today();
    a.requireAdmin();if(reason.trim().length<5)throw ArgumentError('Nhập lý do ít nhất 5 ký tự.');
    final o=d.orders.firstWhere((o)=>o['id']==expected['id']);
    if(jsonEncode(o)!=jsonEncode(expected))throw StateError('Đơn đã thay đổi. Mở lại.');
    if(d.deliveries.any((x)=>(x['orderId']==o['id']||x['id']=='delivery-${o['id']}')&&x['status']!='Đã hủy'))throw StateError('Xử lý giao hàng trước khi trả.');
    if (d.businessEntries.any((e) => e['id'] == id)) {
      throw StateError('Chứng từ đã tồn tại; đối chiếu trước khi thử lại.');
    }
    final result=preview(o,index,quantity);
    if(result.refund>0&&(!cashReturned||!['cash','bank'].contains(method)))throw StateError('Chỉ lưu sau khi đã hoàn tiền thực tế.');
    final p=d.product('${o['lines'][index]['productId']}');
    final lots=<({Json lot,int qty})>[];
    for(final allocation in result.allocations){final matches=p.lots.where((l)=>l['id']==allocation['lot']&&l['adminVoided']!=true);if (matches.length != 1) {
      throw StateError('Thiếu lô gốc.');
    }
    final lot = matches.single;
    final onHand = lot['area'];
    final reserved = lot['reserved'] ?? 0;
    if (onHand is! int || reserved is! int || onHand < 0 || reserved < 0 || reserved > onHand) {
      throw StateError('Lô gốc cần đối chiếu tồn kho trước khi trả.');
    }
    lots.add((lot:lot,qty:allocation['area'] as int));}
    final customer='${o['customerId']??''}';if(customer.isNotEmpty){final b=d.customerBook(customer);final received=b.received+ShopData.settledAmount(result.order)-ShopData.settledAmount(o);final total=b.receivable-result.credit;if(received<0||received>total||total<0)throw StateError('Cần đối chiếu công nợ trước.');}
    final at=DateTime.now().toUtc().toIso8601String();
    BusinessLedger.add(d,a,id:id,kind:'partialReturn',ref:'${o['id']}',label:'Trả một phần ${o['id']}',amount:result.credit,method:result.refund>0?method:'none',note:jsonEncode({'reason':reason,'original':o,'credit':result.credit,'refund':result.refund,'quantity':quantity,'lineIndex':index}),date:day);
    for(var i=0;i<lots.length;i++){final l=lots[i];l.lot['area']=(l.lot['area'] as int)+l.qty;l.lot['hiddenFromInventory']=false;d.stockMoves.insert(0,{'id':'$id-$i','product':p.code,'productId':p.id,'lot':l.lot['id'],'area':l.qty,'type':'Trả một phần','orderId':o['id'],'actor':a.id,'at':at});}
    o.clear();o.addAll(result.order);o['lastPartialReturnId']=id;
    if(result.refund>0)o['refundMethod']=method=='cash'?'Tiền mặt':'Chuyển khoản';
    d.log(a,'Trả một phần','${o['id']}','Giảm ${result.credit} đ; hoàn ${result.refund} đ; $reason',refundVoucher:result.refund>0?{'amount':result.refund,'date':day,'method':o['refundMethod'],'beneficiary':o['customerName']??'Khách lẻ'}:null);
  }
}
