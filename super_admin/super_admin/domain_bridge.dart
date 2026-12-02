import 'dart:convert';
import 'dart:io';

import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/partial_return.dart';
import 'package:vlxd_app/domain/unit_rules.dart';

const collections = [
  'products',
  'orders',
  'customers',
  'deliveries',
  'payroll',
  'audit',
  'notifications',
  'stockMoves',
  'businessEntries',
];
const productFields = {
  'code',
  'name',
  'size',
  'unit',
  'secondaryUnit',
  'ratio',
  'price',
  'supplier',
  'minimum',
  'note',
  'images',
};

int integer(
  Json value,
  String key, {
  int? fallback,
  int min = 0,
  int max = 9000000000000,
}) {
  final number = value[key] ?? fallback;
  if (number is! int || number < min || number > max) {
    throw ArgumentError('$key phải là số nguyên từ $min đến $max.');
  }
  return number;
}

String text(Json value, String key) => (value[key] as String? ?? '').trim();
void allowed(Json patch, Set<String> fields) {
  if (patch.keys.any((key) => !fields.contains(key))) {
    throw ArgumentError('Có trường không được sửa trực tiếp.');
  }
}

void validDate(String input) {
  if (DateTime.parse(input).isAfter(DateTime.now())) {
    throw ArgumentError('Ngày không được ở tương lai.');
  }
}

void validate(ShopData data) {
  final ids = <String>{}, skus = <String>{};
  for (final product in data.products) {
    if (!ids.add(product.id) || !skus.add(product.code.toLowerCase())) {
      throw StateError('Trùng ID/SKU sản phẩm.');
    }
    final lots = <String>{};
    for (final lot in product.lots) {
      if (!lots.add(lot['id'] as String) ||
          lot['area'] is! int ||
          lot['reserved'] is! int ||
          (lot['reserved'] as int) < 0 ||
          lot['cost'] is! int ||
          (lot['cost'] as int) < 0) {
        throw StateError('Lô hàng không hợp lệ.');
      }
    }
  }
  for (final customer in data.customers) {
    final book = data.customerBook(customer['id']);
    if (book.receivable < 0 ||
        book.received < 0 ||
        book.received > book.receivable) {
      throw StateError(
        'Sổ công nợ âm hoặc đã thu vượt phải thu; cần đối chiếu điều chỉnh.',
      );
    }
  }
  for (final order in data.orders) {
    final total = integer(order, 'total'),
        subtotal = integer(order, 'subtotal'),
        discount = integer(order, 'discount', fallback: 0);
    if (total != subtotal + integer(order, 'ship')) {
      throw StateError('Tổng đơn không khớp phí giao hàng.');
    }
    final paymentIds = <String>{};
    for (final payment in order['payments'] as List) {
      if (!paymentIds.add(payment['id'] as String)) {
        throw StateError('Trùng ID khoản thu; không tự gộp.');
      }
      integer(Json.from(payment as Map), 'amount');
    }
    if ((order['lines'] as List).fold<int>(
          0,
          (sum, row) => sum + integer(Json.from(row), 'amount'),
        ) !=
        subtotal + discount) {
      throw StateError('Tổng dòng hàng không khớp tiền hàng.');
    }
    if (integer(order, 'refund', fallback: 0) > ShopData.collected(order)) {
      throw StateError('Tiền hoàn vượt khoản đã thu; cần đối chiếu chứng từ.');
    }
    for (final line in order['lines'] as List) {
      final p = data.product(line['productId']);
      if (line['allocations'] is! List) {
        throw StateError('Thiếu phân bổ lô gốc; không tự đoán.');
      }
      for (final allocation in line['allocations']) {
        if (p.lots.where((lot) => lot['id'] == allocation['lot']).length != 1) {
          throw StateError('Thiếu lô được tham chiếu bởi hóa đơn.');
        }
        integer(Json.from(allocation as Map), 'area', min: 1);
        if (allocation['cost'] != null || !allocation['lot'].toString().startsWith('AM-')) { integer(Json.from(allocation), 'cost'); }
      }
      if ((line['allocations'] as List).fold<int>(
            0,
            (sum, row) => sum + (row['area'] as int),
          ) !=
          line['area']) {
        throw StateError('Phân bổ lô không khớp số lượng dòng hàng.');
      }
    }
  }
  for (final product in data.products) {
    for (final lot in product.lots) {
      var reserved = 0;
      for (final order in data.orders.where(
        (row) => row['status'] == 'Giữ hàng',
      )) {
        for (final line in (order['lines'] as List).where(
          (row) => row['productId'] == product.id,
        )) {
          for (final allocation in (line['allocations'] as List).where(
            (row) => row['lot'] == lot['id'],
          )) {
            reserved += allocation['area'] as int;
          }
        }
      }
      if (reserved != lot['reserved']) {
        throw StateError('Lượng giữ không khớp chứng từ; cần đối soát trước.');
      }
    }
  }
}

String receiptOverrideId(ShopData data, String operationId) {
  final base = 'admin-receipt-full-$operationId';
  var candidate = base;
  var suffix = 1;
  while (data.stockMoves.any((m) => m['id'] == candidate)) {
    candidate = '$base-${suffix++}';
  }
  return candidate;
}

void requireUnlinkedReceipt(ShopData data, Json receipt) {
  if (BusinessLedger.of(data, 'supplierBill').any((bill) => bill['ref'] == receipt['id'])) {
    throw StateError('Phiếu nhập đã ghi công nợ nhà cung cấp. Dùng chứng từ trả hàng hoặc đối chiếu công nợ trước khi sửa giá trị phiếu.');
  }
}

void setAdminDeliveryStatus(Json row, String status, Actor actor, String reason) {
  if (!['Đang giao', 'Đã xong', 'Đã hủy'].contains(status)) {
    throw ArgumentError('Trạng thái chuyến không hợp lệ.');
  }
  if (row['status'] == status) return;
  row['status'] = status;
  for (final key in ['finishedAt','finishedBy','cancelledAt','cancelledBy','cancelReason']) {
    row.remove(key);
  }
  final at = DateTime.now().toUtc().toIso8601String();
  if (status == 'Đã xong') {
    row['finishedAt'] = at; row['finishedBy'] = actor.id;
  } else if (status == 'Đã hủy') {
    row['cancelledAt'] = at; row['cancelledBy'] = actor.id; row['cancelReason'] = reason;
  }
}

Json applyCommand(
  ShopData data,
  Json command,
  Actor actor,
  String operationId,
) {
  final type = text(command, 'type'), id = text(command, 'id');
  final args = Json.from(command['args'] as Map? ?? {});
  final reason = text(command, 'reason');
  if (reason.split(RegExp(r'\s+')).where((part)=>part.isNotEmpty && RegExp(r'[A-Za-z0-9À-ỹĐđ]').hasMatch(part)).length < 4 || reason.length > 1000) throw ArgumentError('Lý do ít nhất 4 từ, tối đa 1.000 ký tự.');
  Json find(List<Json> rows) => rows.firstWhere((row) => row['id'] == id);
  switch (type) {
    case 'business.quoteRestore':
      allowed(args, {'quoteId', 'expectedEventId'});
      final quoteId = text(args, 'quoteId');
      final original = BusinessLedger.of(data, 'quote').where((row) => row['id'] == quoteId).firstOrNull;
      final revisions = BusinessLedger.of(data, 'quoteRevision').where((row) => row['ref'] == quoteId).toList()
        ..sort((a,b) => '${b['at']}:${b['id']}'.compareTo('${a['at']}:${a['id']}'));
      if (original == null || revisions.isEmpty || revisions.first['id'] != text(args, 'expectedEventId') ||
          data.orders.any((row) => row['requestId'] == 'quote-$quoteId')) {
        throw StateError('Báo giá đã thay đổi hoặc đã chuyển thành đơn. Hãy tải lại.');
      }
      final latest = Json.from(jsonDecode(revisions.first['note'] as String) as Map);
      if (latest['archived'] != true) throw StateError('Báo giá chưa bị xóa.');
      final previous = [...revisions.skip(1), original].firstWhere((row) {
        final snapshot = Json.from(jsonDecode(row['note'] as String) as Map);
        return snapshot['archived'] != true;
      });
      final snapshot = Json.from(jsonDecode(previous['note'] as String) as Map);
      final lines = snapshot['lines'];
      if (lines is! List || lines.isEmpty || snapshot['shipping'] is! int || snapshot['discount'] is! int || previous['amount'] is! int) {
        throw StateError('Thiếu nội dung báo giá gốc.');
      }
      final groups = <(String,int),int>{};
      for (final raw in lines) {
        final line = Json.from(raw as Map);
        final productId = text(line,'productId');
        if(productId.isEmpty)throw StateError('Thiếu mã hàng trong báo giá gốc.');
        final area = integer(line,'area',min:1,max:10000000000);
        final price = integer(line,'price',min:1,max:1000000000);
        groups.update((productId,price),(value)=>value+area,ifAbsent:()=>area);
      }
      final subtotal = groups.entries.fold<int>(0,(total,row)=>total+lineMoney(row.value,row.key.$2));
      final discount = integer(snapshot,'discount',max:subtotal);
      final shipping = integer(snapshot,'shipping',max:1000000000000);
      if(subtotal-discount+shipping!=previous['amount'])throw StateError('Tổng tiền báo giá gốc không khớp.');
      // Preserve the historical quote verbatim, not current catalog prices.
      BusinessLedger.add(data, actor, id:id, kind:'quoteRevision', ref:quoteId,
        label:previous['label'] as String, amount:previous['amount'] as int, method:'none',
        note:jsonEncode({...snapshot, 'archived':false}), date:BusinessLedger.today());
      return {'quoteId':quoteId, 'amount':previous['amount']};
    case 'business.quoteSave':
      allowed(args, {'quoteId','expectedEventId','customerId','ship','discount','lines'});
      final quoteId=text(args,'quoteId');
      final existing=quoteId.isNotEmpty;
      if(existing){
        final original=BusinessLedger.of(data,'quote').where((row)=>row['id']==quoteId).firstOrNull;
        final revisions=BusinessLedger.of(data,'quoteRevision').where((row)=>row['ref']==quoteId).toList()
          ..sort((a,b)=>'${b['at']}:${b['id']}'.compareTo('${a['at']}:${a['id']}'));
        if(original==null||(revisions.firstOrNull??original)['id']!=text(args,'expectedEventId')||
            data.orders.any((row)=>row['requestId']=='quote-$quoteId')){
          throw StateError('Báo giá đã thay đổi hoặc đã chuyển thành đơn. Hãy tải lại.');
        }
        final snapshot=Json.from(jsonDecode((revisions.firstOrNull??original)['note'] as String) as Map);
        if(snapshot['archived']==true)throw StateError('Báo giá đã xóa. Khôi phục trước khi sửa.');
      }else if(text(args,'expectedEventId').isNotEmpty){
        throw ArgumentError('Phiên bản báo giá không hợp lệ.');
      }
      final customerId=text(args,'customerId');
      final customer=data.customers.where((row)=>row['id']==customerId&&row['active']!=false).firstOrNull;
      if(customerId.isNotEmpty&&customer==null)throw StateError('Khách hàng đã ngừng sử dụng.');
      final source=args['lines'];
      if(source is! List||source.isEmpty||source.length>100)throw ArgumentError('Cần 1–100 dòng báo giá.');
      final lines=<Json>[];
      final amounts=<(String,int),int>{};
      for(final raw in source){
        final line=Json.from(raw as Map);
        allowed(line,{'productId','saleUnit','saleQuantity','area','basePrice','note'});
        final p=data.product(text(line,'productId'));
        if(!p.active||p.deleted||p.archivedFromLists)throw StateError('Hàng đã ngừng bán.');
        final area=integer(line,'area',min:1,max:10000000000);
        final price=integer(line,'basePrice',min:1,max:1000000000);
        final declared=canonicalProductUnit(text(line,'saleUnit'));
        final unit=declared.isEmpty?p.unit:declared;
        if(unit!=p.unit&&!p.isSecondaryUnit(unit))throw StateError('Đơn vị báo giá không còn hợp lệ.');
        final factor=p.factorForUnit(unit);
        final rawQuantity=text(line,'saleQuantity');
        final quantity=rawQuantity.isEmpty&&unit==p.unit?salePriceSnapshot(area,1):saleDecimal(rawQuantity);
        if(quantity=='0'||roundedSaleDisplayAmount(quantity,'$factor')!=area)throw StateError('Số lượng và quy đổi không khớp.');
        final note=text(line,'note');
        if(note.length>1000)throw ArgumentError('Lưu ý dòng hàng tối đa 1.000 ký tự.');
        lines.add({'productId':p.id,'code':p.code,'name':p.name,'price':price,'baseUnit':p.unit,'unit':unit,'factor':factor,'quantity':quantity,'area':area,'lineNote':note});
        amounts.update((p.id,price),(quantity)=>quantity+area,ifAbsent:()=>area);
      }
      final subtotal=amounts.entries.fold<int>(0,(sum,row)=>sum+lineMoney(row.value,row.key.$2));
      final discount=integer(args,'discount',fallback:0,max:subtotal);
      final shipping=integer(args,'ship',fallback:0,max:1000000000000);
      final stableId=existing?quoteId:id;
      final short=stableId.replaceAll('-','').toUpperCase();
      final snapshot={'customerId':customerId,'customerName':customer?['name']??'Khách lẻ','shipping':shipping,'discount':discount,'lines':lines};
      BusinessLedger.add(data,actor,id:id,kind:existing?'quoteRevision':'quote',ref:existing?quoteId:customerId,
        label:'Báo giá ${short.substring(0,short.length<10?short.length:10)}',
        amount:subtotal-discount+shipping,method:'none',note:jsonEncode(snapshot),date:BusinessLedger.today());
      return {'quoteId':stableId,'amount':subtotal-discount+shipping};
    case 'business.expense':
    case 'business.expenseReverse':
    case 'business.salaryPay':
    case 'business.salaryAdjust':
    case 'business.supplierBill':
    case 'business.supplierPay':
    case 'business.fundOpen':
    case 'business.fundClose':
    case 'business.dueDate':
    case 'business.fundTransfer':
    case 'business.otherIncome':
    case 'business.otherExpense':
    case 'business.capitalIn':
    case 'business.capitalOut':
    case 'business.supplierDueDate':
    case 'business.financeReverse':
    case 'business.supplierLink':
    case 'business.productGroup':
      allowed(args, {'ref','label','amount','method','note','date','supplierId'});
      BusinessLedger.add(data,actor,id:id,kind:type.substring(9),ref:text(args,'ref'),label:text(args,'label'),amount:integer(args,'amount',max:1000000000000),method:text(args,'method'),note:type == 'business.supplierLink' && text(args,'note').trim().isEmpty ? reason : text(args,'note'),date:text(args,'date'),supplierId:text(args,'supplierId'));
    case 'business.supplierProfile':
      allowed(args, {'supplierId','expectedEventId','code','name','contact','phone','address','active'});
      final code = text(args,'code');
      BusinessLedger.saveSupplier(data,actor,id:id,supplierId:text(args,'supplierId').isEmpty?id:text(args,'supplierId'),expectedEventId:args['expectedEventId'] as String?,code:code.isEmpty ? null : code,name:text(args,'name'),contact:text(args,'contact'),phone:text(args,'phone'),address:text(args,'address'),active:args['active']!=false);
    case 'business.supplierReturn':
      allowed(args, {'billId','quantity','credit','refund','expectedValue','method','date'});
      BusinessLedger.returnSupplier(data,actor,id:id,billId:text(args,'billId'),quantity:integer(args,'quantity',min:1),credit:integer(args,'credit'),refund:integer(args,'refund'),expectedValue:integer(args,'expectedValue'),method:text(args,'method'),reason:reason,date:text(args,'date'));
    case 'internal.supplierReturnEstimate':
      final p=BusinessLedger.supplierReturnPreview(data,id,integer(args,'quantity',min:1));
      return {'quantity':p.maxQuantity,'value':p.value,'outstanding':p.outstanding,'refundable':p.refundable,'unit':p.unit};
    case 'business.stockCount':
      allowed(args, {'productId','lotId','expected','actual','damage'});
      BusinessLedger.count(data,actor,id:id,productId:text(args,'productId'),lotId:text(args,'lotId'),expected:integer(args,'expected'),actual:integer(args,'actual'),reason:reason,damage:args['damage']==true);
    case 'business.partialReturn':
      if(!const bool.fromEnvironment('VLXD_PARTIAL_RETURN_REVIEWED')) throw StateError('Chưa nghiệm thu trả một phần.');
      allowed(args, {'expected','index','quantity','cashReturned','method'});
      PartialReturn.commit(data,actor,id:id,expected:Json.from(args['expected'] as Map),index:integer(args,'index'),quantity:integer(args,'quantity',min:1),reason:reason,cashReturned:args['cashReturned']==true,method:text(args,'method'));
    case 'product.save':
      allowed(args, productFields);
      final existing = data.products.where((p) => p.id == id).firstOrNull;
      final value =
          existing?.toJson() ??
          {
            'id': id,
            'code': id,
            'name': '',
            'size': '',
            'supplier': '',
            'price': 0,
            'ratio': 0,
            'minimum': 0,
            'active': true,
            'images': <String>[],
            'lots': <Json>[],
          };
      final before = existing == null
          ? null
          : Product.fromJson(existing.toJson());
      value.addAll(args);
      final replacement = Product.fromJson(value);
      if (existing != null && before != null && (replacement.code != before.code || replacement.unit != before.unit || replacement.secondaryUnit != before.secondaryUnit || replacement.ratio != before.ratio)) {
        // A Super Admin edits the current catalogue. Historical invoice units/prices
        // and lot quantities stay as recorded; a quantity conversion is a separate operation.
        final index = data.products.indexOf(existing);
        data.products[index] = replacement;
        data.saveProduct(replacement, actor, expected: replacement);
      } else {
        data.saveProduct(replacement, actor, expected: before);
      }
    case 'product.archive':
      data.product(id).active = false;
    case 'product.hide':
      final p = data.product(id);
      p.active = false;
      p.archivedFromLists = true;
    case 'product.delete':
      final p = data.product(id);
      p.active = false;
      p.deleted = true;
    case 'product.restore':
      final p = data.product(id);
      p.deleted = false;
      p.archivedFromLists = false;
      p.active = true;
    case 'product.purge':
      final p = data.product(id);
      final deleted = p.deleted;
      p.deleted = false;
      final safe = data.canDeleteUnusedProduct(id);
      p.deleted = deleted;
      if (!safe) {
        throw StateError(
          'Chỉ xóa vật lý sản phẩm không lô/tồn/lịch sử/tham chiếu.',
        );
      }
      data.products.remove(p);
    case 'product.correctUnit':
      final p = data.product(id);
      data.correctReceivedProductUnit(
        productId: id,
        expectedProductJson: jsonEncode(p.toJson()),
        newUnit: text(args, 'unit'),
        secondaryUnit: text(args, 'secondaryUnit'),
        newRatio: integer(args, 'ratio'),
        newSalePrice: integer(args, 'price'),
        actualLotQuantities: Map<String, int>.from(
          args['lotQuantities'] as Map,
        ),
        reason: reason,
        actor: actor,
      );
    case 'stock.receive':
      allowed(args, {'lotId', 'date', 'area', 'cost', 'supplierId'});
      data.product(id);
      validDate(text(args, 'date'));
      if (text(args, 'lotId').isEmpty) throw ArgumentError('Cần mã lô nhập.');
      final supplierId = text(args, 'supplierId');
      if (supplierId.isNotEmpty) {
        BusinessLedger.receiveLinkedStock(data, actor, id: operationId,
          productId: id, quantity: integer(args, 'area', min: 1),
          unitCost: integer(args, 'cost'), receiptDate: DateTime.parse(text(args, 'date')),
          supplierId: supplierId, lotId: text(args, 'lotId'));
      } else { data.receive(
        id,
        integer(args, 'area', min: 1),
        integer(args, 'cost'),
        DateTime.parse(text(args, 'date')),
        actor,
        text(args, 'lotId'),
      ); }
    case 'lot.correct':
      allowed(args, {'lotId', 'area', 'initialArea', 'cost', 'date'});
      final p = data.product(id),
          lot = p.lots.firstWhere((row) => row['id'] == args['lotId']);
      // Direct quantity/date adjustments remain available after receipt correction.
      final before = Json.from(lot);
      final next = {...lot, ...args}..remove('lotId');
      final quantity = integer(next, 'area', min: -10000000000, max: 10000000000),
          cost = integer(next, 'cost', max: 1000000000);
      if (args.containsKey('initialArea')) integer(next,'initialArea',max:10000000000);
      validDate(next['date'] as String);
      final receipts = data.stockMoves.where((m) => m['type']=='Nhập kho' && m['lot']==lot['id'] && (m['productId']==p.id || (m['productId']==null && m['product']==p.code))).toList();
      final changesReceiptValue = next['initialArea'] != lot['initialArea'] || next['cost'] != lot['cost'];
      final changesReceiptDate = DateTime.tryParse('${lot['date']}')?.toIso8601String().split('T').first !=
          DateTime.parse(next['date'] as String).toIso8601String().split('T').first;
      if (changesReceiptValue || changesReceiptDate) {
        for (final receipt in receipts) {
          requireUnlinkedReceipt(data, receipt);
        }
      }
      if (receipts.length == 1 && receipts.single['id'] is String && changesReceiptValue) {
        final receipt = receipts.single;
        next['initialArea'] ??= receipt['area'];
        final correctionId = receiptOverrideId(data, operationId);
        for (final key in ['adminVoided','adminVoidReceiptId','adminReceiptCorrectionId']) { lot.remove(key); next.remove(key); }
        next['adminReceiptOverrideId'] = correctionId;
        data.stockMoves.add({'id':correctionId,'product':p.code,'productId':p.id,'lot':lot['id'],'type':'Đính chính phiếu nhập Super Admin','receiptId':receipt['id'],'area':0,'correctedInitialArea':next['initialArea'],'cost':cost,'previousCost':before['cost'],'actor':actor.id,'at':DateTime.now().toUtc().toIso8601String(),'reason':reason});
      }
      lot.addAll(next);
      data.stockMoves.insert(0, {
        'id': 'admin-stock-$operationId',
        'product': p.code,
        'productId': p.id,
        'lot': lot['id'],
        'area': quantity - (before['area'] as int),
        'cost': cost,
        'type': 'Điều chỉnh lô Super Admin',
        'actor': actor.id,
        'at': DateTime.now().toUtc().toIso8601String(),
        'reason': reason,
      });
    case 'lot.receiptCorrect':
    case 'lot.void':
    case 'lot.historicalCost':
      allowed(args, type == 'lot.void' ? {'lotId'} : type == 'lot.historicalCost' ? {'lotId','cost'} : {'lotId','initialArea'});
      final p = data.product(id), lot = p.lots.firstWhere((row) => row['id'] == args['lotId']);
      final receipts = data.stockMoves.where((m) => m['type'] == 'Nhập kho' && m['lot'] == lot['id'] && (m['productId'] == p.id || (m['productId'] == null && (m['product'] == p.code || data.products.where((item)=>item.lots.any((entry)=>entry['id']==lot['id'])).length==1)))).toList();
      if (type == 'lot.historicalCost' && receipts.isEmpty) {
        final cost = integer(args,'cost',max:1000000000);
        lot['cost'] = cost;
        for (final order in data.orders) {
          for (final line in order['lines'] as List) {
            if (line['productId'] != p.id) continue;
            for (final allocation in line['allocations'] as List) {
              if (allocation['lot'] == lot['id']) allocation['cost'] = cost;
            }
          }
        }
        data.stockMoves.add({'id':'admin-cost-$operationId','product':p.code,'productId':p.id,'lot':lot['id'],'type':'Đính chính giá vốn lịch sử Super Admin','area':0,'cost':cost,'actor':actor.id,'at':DateTime.now().toUtc().toIso8601String(),'reason':reason});
        return {'id':id,'type':type,'purchaseReceiptNotFound':true};
      }
      if (receipts.length != 1 || receipts.single['id'] is! String || receipts.single['area'] is! int || receipts.single['cost'] is! int) {
        throw StateError('Không xác định được duy nhất phiếu nhập gốc. Có thể sửa lô trực tiếp; không tự gán chứng từ khác.');
      }
      final receipt = receipts.single;
      final oldInitial = lot['adminVoided'] == true ? 0 : (lot['initialArea'] as int? ?? receipt['area'] as int);
      final oldArea = lot['area'] as int;
      final oldCost = integer(lot,'cost');
      final nextInitial = type == 'lot.void' ? 0 : type == 'lot.receiptCorrect' ? integer(args,'initialArea',max:10000000000) : oldInitial;
      final nextCost = type == 'lot.historicalCost' ? integer(args,'cost',max:1000000000) : oldCost;
      if (nextInitial != oldInitial || nextCost != oldCost) {
        requireUnlinkedReceipt(data, receipt);
      }
      final delta = nextInitial - oldInitial;
      lot['initialArea'] = nextInitial; lot['area'] = oldArea + delta; lot['cost'] = nextCost;
      lot['hiddenFromInventory'] = lot['area'] == 0 && lot['reserved'] == 0;
      lot.remove('adminVoided'); lot.remove('adminVoidReceiptId'); lot.remove('adminReceiptCorrectionId');
      final correctionId = receiptOverrideId(data, operationId);
      lot['adminReceiptOverrideId'] = correctionId;
      if (type == 'lot.historicalCost') {
        for (final order in data.orders) {
          for (final line in order['lines'] as List) {
            if (line['productId'] != p.id) continue;
            for (final allocation in line['allocations'] as List) {
              if (allocation['lot'] == lot['id']) allocation['cost'] = nextCost;
            }
          }
        }
      }
      data.stockMoves.insert(0, {'id':correctionId,'product':p.code,'productId':p.id,'lot':lot['id'],'type':'Đính chính phiếu nhập Super Admin','receiptId':receipt['id'],'area':delta,'correctedInitialArea':nextInitial,'cost':nextCost,'previousCost':oldCost,'actor':actor.id,'at':DateTime.now().toUtc().toIso8601String(),'reason':reason});
    // Historical allocation cost snapshots are intentionally preserved.
    case 'order.metadata':
      allowed(args, {
        'customerName',
        'customerPhone',
        'customerAddress',
        'note',
        'soldAt',
      });
      if (args['soldAt'] is String) validDate(args['soldAt'] as String);
      if (args.values.any((value) => value != null && value is! String)) {
        throw ArgumentError('Thông tin đơn phải là chuỗi.');
      }
      final order = find(data.orders);
      for (final entry in args.entries) {
        if (entry.value == null) {
          order.remove(entry.key);
        } else {
          order[entry.key] = entry.value;
        }
      }
    case 'order.delete':
      final order = find(data.orders);
      if (['Đã bán','Giữ hàng'].contains(order['status'])) {
        for (final line in order['lines'] as List) {
          final p = data.product(line['productId']);
          for (final allocation in line['allocations'] as List) {
            final lot = p.lots.firstWhere((row) => row['id'] == allocation['lot']);
            if (order['status'] == 'Giữ hàng') { lot['reserved'] -= allocation['area']; }
            else { lot['area'] += allocation['area']; }
            lot['hiddenFromInventory'] = false;
          }
          data.stockMoves.add({'id':'delete-$operationId-${data.stockMoves.length}','product':p.code,'productId':p.id,'lot':id,'area':line['area'],'type':order['status']=='Giữ hàng'?'Bù trừ xóa: giải phóng giữ':'Bù trừ xóa: nhập lại','actor':actor.id,'at':DateTime.now().toUtc().toIso8601String(),'reason':reason});
        }
      }
      order['status'] = 'Đã hủy'; order['adminDeleted'] = true;
      order['cancelReason'] = reason;
      for (final trip in data.deliveries.where((row) => row['orderId'] == id)) {
        setAdminDeliveryStatus(trip, 'Đã hủy', actor, reason);
      }
    case 'order.cancel':
      final order = find(data.orders);
      if (order['status'] == 'Giữ hàng') {
        data.cancelHeld(
          id,
          reason,
          actor,
          depositRefunded: args['cashReturned'] == true,
          refundMethod: text(args, 'refundMethod'),
        );
      } else {
        data.returnSoldOrder(
          id,
          reason,
          actor,
          cashWasReturned: args['cashReturned'] == true,
          refundMethod: text(args, 'refundMethod'),
        );
      }
    case 'order.fulfil':
      data.fulfilHeld(id, actor);
    case 'order.create':
      allowed(args, {'lines','ship','discount','hold','customerId','paid','soldAt','note','allowNegative','paymentMethod','sourceQuoteId','sourceQuoteEventId'});
      final sourceQuoteId=text(args,'sourceQuoteId');
      final requestId=sourceQuoteId.isEmpty?'admin-$operationId':'quote-$sourceQuoteId';
      if(sourceQuoteId.isNotEmpty){
        if(!RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(sourceQuoteId)||
           !BusinessLedger.of(data,'quote').any((row)=>row['id']==sourceQuoteId)||
           data.orders.any((row)=>row['requestId']==requestId)){
          throw StateError('Báo giá không tồn tại hoặc đã được chuyển thành đơn.');
        }
        final revisions=BusinessLedger.of(data,'quoteRevision').where((r)=>r['ref']==sourceQuoteId).toList()
          ..sort((a,b)=>'${b['at']}:${b['id']}'.compareTo('${a['at']}:${a['id']}'));
        if(revisions.isNotEmpty && (jsonDecode(revisions.first['note'] as String) as Map)['archived']==true){
          throw StateError('Báo giá đã xóa. Khôi phục trước khi lập đơn.');
        }
        if(text(args,'sourceQuoteEventId')!=(revisions.firstOrNull?['id']??sourceQuoteId)){
          throw StateError('Báo giá đã thay đổi; tải lại phiên bản mới nhất.');
        }
      }
      final rawLines = args['lines'];
      if (rawLines is! List || rawLines.isEmpty || rawLines.length > 100) {
        throw ArgumentError('Cần từ 1 đến 100 dòng hàng.');
      }
      final prices = <String,int>{}, originalPrices = <String,int>{};
      final lines = <CartLine>[];
      late Json created;
      try {
        for(final raw in rawLines) {
          final row = Json.from(raw as Map);
          allowed(row, {'productId','area','basePrice','saleUnit','saleQuantity','note'});
          final p = data.product(text(row,'productId'));
          if(p.deleted || p.archivedFromLists || !p.active) throw StateError('Hàng đã xóa, ẩn hoặc ngừng bán.');
          final price=integer(row,'basePrice',min:1,max:1000000000);
          if(prices.containsKey(p.id) && prices[p.id] != price) throw ArgumentError('Một hàng có nhiều đơn giá khác nhau.');
          prices[p.id]=price; originalPrices.putIfAbsent(p.id,()=>p.price); p.price=price;
          lines.add(CartLine(p.id,integer(row,'area',min:1,max:10000000000),note:text(row,'note'),saleUnit:text(row,'saleUnit'),saleQuantity:row['saleQuantity'] as String?));
        }
        if(args['soldAt'] is String) validDate(args['soldAt'] as String);
        created = data.checkout(requestId:requestId,lines:lines,customerId:text(args,'customerId'),paid:integer(args,'paid'),ship:integer(args,'ship'),discount:integer(args,'discount',fallback:0),hold:args['hold']==true,negativeReason:args['allowNegative']==true?reason:'',actor:actor,paymentMethod:args['paymentMethod'] as String?);
        if(args['soldAt'] is String && args['hold'] != true) created['soldAt']=args['soldAt'];
        if(args['note'] is String) created['note']=args['note'];
      } finally {
        for(final entry in originalPrices.entries) {data.product(entry.key).price=entry.value;}
      }
      return {'orderId':created['id']};
    case 'order.amend':
    case 'order.replace':
      final old = find(data.orders);
      final amend = type == 'order.amend';
      // Preserve identity, original collections and the actual cash receipts.
      final original = Json.from(jsonDecode(jsonEncode(old)) as Map);
      final existingAuditIds = data.audit.map((row) => row['id']).toSet();
      if (amend) {
        allowed(args, {'lines', 'ship', 'discount', 'customerId', 'customerName', 'customerPhone', 'customerAddress', 'soldAt', 'note', 'status', 'allowNegative'});
        // Status belongs to the Super Admin form, not the employee workflow.
      }
      final oldStatus = old['status'] as String;
      final desiredStatus = amend ? (args['status'] as String? ?? oldStatus) : (args['hold'] == true ? 'Giữ hàng' : 'Đã bán');
      if (!['Đã bán','Giữ hàng','Đã hủy','Đã trả hàng'].contains(desiredStatus)) {
        throw ArgumentError('Trạng thái hóa đơn không hợp lệ.');
      }
      if (!amend && !['Đã bán','Giữ hàng'].contains(oldStatus)) {
        throw StateError('Dùng Sửa hóa đơn gốc để chỉnh chứng từ đã hủy/trả.');
      }
      final oldActive = ['Đã bán','Giữ hàng'].contains(oldStatus);
      final nextActive = ['Đã bán','Giữ hàng'].contains(desiredStatus);
      final carried = ShopData.collected(old);
      if (amend && desiredStatus == oldStatus && args['lines'] is List) {
        final rows = args['lines'] as List, originalLines = old['lines'] as List;
        var sameLines = rows.length == originalLines.length;
        if (sameLines) {
          for (var i=0; i<rows.length; i++) {
            final row = rows[i], prior = originalLines[i];
            if (row['productId'] != prior['productId'] || row['area'] != prior['area'] || row['basePrice'] != prior['price'] || (row['saleUnit'] ?? '') != (prior['saleUnit'] ?? '') || row['saleQuantity'] != prior['saleQuantity'] || (row['note'] ?? '') != (prior['note'] ?? '')) { sameLines = false; break; }
          }
        }
        final targetCustomer = args['customerId'] as String? ?? old['customerId'] as String;
        if (sameLines && targetCustomer == old['customerId']) {
          final gross = originalLines.fold<int>(0,(sum,row)=>sum+(row['amount'] as int));
          final discount = integer(args,'discount',fallback:0,max:gross), ship = integer(args,'ship');
          final total = gross-discount+ship;
          old['subtotal'] = gross-discount; old['discount'] = discount; old['ship'] = ship; old['total'] = total;
          for (final key in ['customerName','customerPhone','customerAddress','note','soldAt']) {
            if (args[key] is String) { if (key=='soldAt') validDate(args[key] as String); old[key]=args[key]; }
          }
          return {'orderId':id,'carriedPayment':carried};
        }
      }
      if (nextActive && ((old['refund'] ?? 0) != 0 || ShopData.retainedOverpayment(old) > 0)) {
        throw StateError('Đơn có tiền hoàn hoặc tiền thừa. Sửa thông tin/phí trên dòng hàng hiện tại, hoặc đối chiếu khoản thu trước khi thay đổi dòng hàng hay trạng thái.');
      }
      // Reverse original allocations, then let checkout allocate and price the
      // replacement. Cash is transferred, never invented as a real refund.
      if (oldActive) {
        for (final line in old['lines'] as List) {
          final p = data.product(line['productId']);
          for (final allocation in line['allocations']) {
            final lot = p.lots.firstWhere(
              (row) => row['id'] == allocation['lot'],
            );
            if (old['status'] == 'Giữ hàng') {
              lot['reserved'] -= allocation['area'];
            } else {
              lot['area'] += allocation['area'];
            }
            lot['hiddenFromInventory'] = false;
          }
          data.stockMoves.insert(0, {
            'id': 'reverse-$operationId-${data.stockMoves.length}',
            'product': p.code,
            'productId': p.id,
            'lot': id,
            'area': line['area'],
            'type': old['status'] == 'Giữ hàng'
                ? 'Bù trừ thay thế: giải phóng giữ'
                : 'Bù trừ thay thế: nhập lại',
            'reason': reason,
            'actor': actor.id,
            'at': DateTime.now().toUtc().toIso8601String(),
          });
        }
      }
      old['status'] = 'Đã hủy';
      old['refund'] = carried;
      old['refundMethod'] = 'Bù trừ sang chứng từ thay thế, không chi tiền mặt';
      old['cancelReason'] = reason;
      final prices = <String, int>{}, originalPrices = <String, int>{};
      final lines = <CartLine>[];
      for (final raw in args['lines'] as List) {
        final row = Json.from(raw as Map),
            p = data.product(row['productId'] as String);
        final price = integer(row, 'basePrice', min: 1, max: 1000000000);
        if (prices.containsKey(p.id) && prices[p.id] != price) {
          throw StateError(
            'Một sản phẩm có hai giá cơ sở: tách thành chứng từ riêng để giữ quy tắc làm tròn hiện tại.',
          );
        }
        prices[p.id] = price;
        originalPrices.putIfAbsent(p.id, () => p.price);
        p.price = price;
        lines.add(
          CartLine(
            p.id,
            integer(row, 'area', min: 1, max: 10000000000),
            note: text(row, 'note'),
            saleUnit: text(row, 'saleUnit'),
            saleQuantity: row['saleQuantity'] as String?,
          ),
        );
      }
      late Json replacement;
      final activeFlags = <String,bool>{};
      final selectedCustomer = args['customerId'] as String? ?? old['customerId'] as String;
      final customer = data.customers.where((c) => c['id'] == selectedCustomer).firstOrNull;
      final hadActive = customer?.containsKey('active') ?? false;
      final customerActive = customer?['active'];
      try {
        for (final line in lines) {
          final p = data.product(line.productId);
          activeFlags.putIfAbsent(p.id, () => p.active);
          p.active = true;
        }
        if (customer != null) customer['active'] = true;

        replacement = data.checkout(
          requestId: 'admin-$operationId',
          lines: lines,
          customerId: args['customerId'] as String? ?? old['customerId'],
          paid: carried,
          ship: integer(args, 'ship'),
          discount: integer(args, 'discount', fallback: 0),
          hold: desiredStatus == 'Giữ hàng',
          negativeReason: args['allowNegative'] == true ? reason : '',
          actor: actor,
        );
      } finally {
        for (final entry in originalPrices.entries) { data.product(entry.key).price = entry.value; }
        for (final entry in activeFlags.entries) { data.product(entry.key).active = entry.value; }
        if (customer != null) {
          if (hadActive) { customer['active'] = customerActive; } else { customer.remove('active'); }
        }
      }
      // For an inactive final document, remove the temporary checkout's inventory effect.
      if (!nextActive) {
        for (final line in replacement['lines'] as List) {
          final p = data.product(line['productId']);
          for (final allocation in line['allocations'] as List) {
            final lot = p.lots.firstWhere((row) => row['id'] == allocation['lot']);
            lot['area'] += allocation['area'];
            lot['hiddenFromInventory'] = false;
          }
          data.stockMoves.add({'id':'inactive-$operationId-${data.stockMoves.length}','product':p.code,'productId':p.id,'lot':id,'area':line['area'],'type':'Bù trừ đính chính chứng từ không hiệu lực','actor':actor.id,'at':DateTime.now().toUtc().toIso8601String(),'reason':reason});
        }
      }
      old['adminReplacementId'] = replacement['id'];
      replacement['adminReplaces'] = old['id'];
      if (args['soldAt'] is String) {
        validDate(args['soldAt']);
        replacement['soldAt'] = args['soldAt'];
      }
      for (final key in ['customerName', 'customerPhone', 'customerAddress']) {
        if (args[key] is String) {
          replacement[key] = args[key];
        } else if (replacement['customerId'] == old['customerId'] &&
            old[key] is String) {
          replacement[key] = old[key];
        }
      }
      if (amend) {
        final temporaryId = replacement['id'];
        final revised = Json.from(original);
        // Reuse the calculated line amounts, lot allocations and customer
        // identity, not the temporary invoice's payment history or metadata.
        for (final key in ['customerId', 'customerName', 'customerPhone',
          'customerAddress', 'lines', 'subtotal', 'discount', 'ship', 'total',
          'status']) {
          if (replacement.containsKey(key)) {
            revised[key] = replacement[key];
          } else {
            revised.remove(key);
          }
        }
        revised['status'] = desiredStatus;
        if (nextActive) revised.remove('adminDeleted');
        if (desiredStatus != oldStatus && !nextActive) { revised['cancelReason']=reason; revised['adminStatusChangedAt']=DateTime.now().toUtc().toIso8601String(); }
        if (nextActive) {
          for (final key in ['cancelledAt','cancelledBy','cancelReason','returnedAt','returnedBy','returnReason','returnId']) { revised.remove(key); }
        }
        if (args['soldAt'] is String) revised['soldAt'] = replacement['soldAt'];
        if (args['note'] is String) revised['note'] = args['note'];
        // Keep the existing original payment IDs, dates, void flags and actor.
        // Cash corrections use payment.correct/payment.receive separately.
        if (ShopData.collected(revised) != carried) {
          throw StateError('Không được tự thay đổi khoản tiền đã thực thu.');
        }
        data.orders.removeWhere((row) => row['id'] == temporaryId);
        data.orders[data.orders.indexWhere((row) => row['id'] == id)] = revised;
        // The synthetic checkout is a calculation step, not a new invoice.
        data.notifications.removeWhere((row) => row['id'] == 'admin-$operationId');
        for (final entry in data.audit.where((row) => !existingAuditIds.contains(row['id']) && row['target'] == temporaryId)) {
          entry['target'] = id;
          entry['action'] = 'Đính chính hóa đơn';
        }
        for (final move in data.stockMoves.where((row) => row['lot'] == 'admin-$operationId')) {
          move['type'] = desiredStatus == 'Giữ hàng' ? 'Bù trừ đính chính: giữ hàng' : 'Bù trừ đính chính: xuất hàng';
          move['orderId'] = id;
          move['reason'] = reason;
        }
        return {'orderId': id, 'carriedPayment': carried};
      }
      for (final trip in data.deliveries.where((row) => row['orderId'] == id)) { trip['orderId'] = replacement['id']; }
      return {'replacementId': replacement['id'], 'carriedPayment': carried};
    case 'payment.correct':
      final o = find(data.orders), payments = o['payments'] as List;
      final old = payments.firstWhere((row)=>row['id']==text(args,'paymentId'));
      final amount = integer(args,'amount');
      final correctionId = 'admin-$operationId';
      if (!payments.any((row)=>row['id']==correctionId)) {
        old['voided']=true; old['correctionId']=correctionId; old['voidReason']=reason; old['voidedBy']=actor.id;
        if(amount>0) payments.add({'id':correctionId,'amount':amount,'actor':actor.id,'at':DateTime.now().toUtc().toIso8601String(),'replaces':old['id']});
      }
    case 'payment.receive':
      allowed(args, {'amount', 'retainOverpayment', 'paymentMethod'});
      final o = find(data.orders), payments = o['payments'] as List;
      if (!ShopData.hasOpenBalance(o)) {
        throw StateError('Chỉ ghi khoản thu mới trên đơn còn hoạt động.');
      }
      final amount = integer(args,'amount',min:1), paymentId='admin-$operationId';
      if (amount > ShopData.balanceDue(o) && args['retainOverpayment'] != true) {
        throw StateError('Khoản thu vượt số còn nợ. Xác nhận giữ tiền thừa trên đơn này.');
      }
      final method=args['paymentMethod'] as String?;
      if(method!=null&&!['cash','bank'].contains(method))throw ArgumentError('Phương thức thu không hợp lệ.');
      if(!payments.any((row)=>row['id']==paymentId)) payments.add({'id':paymentId,'amount':amount,'actor':actor.id,'at':DateTime.now().toUtc().toIso8601String(),'method':?method});
      return {'id': id, 'balanceDue': ShopData.balanceDue(o), 'retainedOverpayment': ShopData.retainedOverpayment(o)};
    case 'debt.adjust':
      final customer = find(data.customers);
      final before = data.customerBook(id);
      final receivable=integer(args,'receivable'), received=integer(args,'received');
      if (received>receivable) throw StateError('Đã thu không được vượt phải thu trong mô hình sổ nợ hiện tại.');
      customer['receivableAdjustment']=(customer['receivableAdjustment'] as int? ?? 0)+receivable-before.receivable;
      customer['receivedAdjustment']=(customer['receivedAdjustment'] as int? ?? 0)+received-before.received;
      customer['ledgerVersion']=(customer['ledgerVersion'] as int? ?? 0)+1;
    case 'customer.save':
      allowed(args, {'name', 'phone', 'address'});
      if (args.values.any((value) => value is! String) ||
          text(args, 'name').isEmpty) {
        throw ArgumentError('Tên/liên hệ khách hàng không hợp lệ.');
      }
      final existing = data.customers
          .where((row) => row['id'] == id)
          .firstOrNull;
      if (existing == null) {
        data.customers.add({'id': id, ...args, 'active': true});
      } else {
        existing.addAll(args);
      }
    case 'customer.archive':
    case 'customer.delete':
      find(data.customers)['active'] = false;
    case 'customer.restore':
      find(data.customers)['active'] = true;
    case 'customer.purge':
      final customer = find(data.customers);
      if (data.orders.any((row) => row['customerId'] == id) ||
          data.debt(id) != 0 ||
          (customer['receivedAdjustment'] ?? 0) != 0 ||
          (customer['receivableAdjustment'] ?? 0) != 0) {
        throw StateError('Khách có đơn/sổ nợ; không xóa vật lý.');
      }
      data.customers.remove(customer);
    case 'delivery.save':
      allowed(args, {'orderId','driver','vehicle','address','fee','cost','note','images','status'});
      final existing = data.deliveries.where((row) => row['id'] == id).firstOrNull;
      final next = <String, dynamic>{...?existing, ...args};
      if (!data.orders.any((row) => row['id'] == next['orderId'])) {
        throw StateError('Không tìm thấy hóa đơn được liên kết.');
      }
      integer(next, 'fee', fallback: 0);
      integer(next, 'cost', fallback: 0);
      final status = next['status'] as String? ?? 'Đang giao';
      next['status'] = existing?['status'];
      setAdminDeliveryStatus(next, status, actor, reason);
      if (existing == null) {
        data.deliveries.add({'id': id, ...next});
      } else {
        existing..clear()..addAll(next);
      }
    case 'delivery.finish':
      setAdminDeliveryStatus(find(data.deliveries), 'Đã xong', actor, reason);
    case 'delivery.cancel':
    case 'delivery.delete':
      setAdminDeliveryStatus(find(data.deliveries), 'Đã hủy', actor, reason);
    case 'delivery.reopen':
      setAdminDeliveryStatus(find(data.deliveries), 'Đang giao', actor, reason);
    case 'payroll.save':
      allowed(args, {'name','period','salary','advance'});
      final existing=data.payroll.where((row)=>row['id']==id).firstOrNull;
      final name=text(args,'name'),period=text(args,'period'),salary=integer(args,'salary'),advance=integer(args,'advance');
      if(name.isEmpty || name.length>200 || !RegExp(r'^(0?[1-9]|1[0-2])/\d{4}$').hasMatch(period) || advance>salary) throw ArgumentError('Kiểm tra tên, kỳ lương tháng/năm và tiền ứng.');
      if(existing==null){data.payroll.add({'id':id,'name':name,'period':period,'salary':salary,'advance':advance});}
      else {data.setSalary(id,salary,advance,actor);existing['name']=name;existing['period']=period;existing.remove('adminVoided');}
    case 'internal.retireNewPayroll':
    case 'payroll.void':
      allowed(args, <String>{});
      final row=find(data.payroll);
      if (type == 'internal.retireNewPayroll' && (row['advance'] as int) > 0) {
        throw StateError('Kỳ lương đã ghi tiền ứng; cần đối chiếu trước khi hủy.');
      }
      data.setSalary(id,0,0,actor);row['adminVoided']=true;
    case 'payroll.correct':
      data.setSalary(
        id,
        integer(args, 'salary'),
        integer(args, 'advance'),
        actor,
      );
    case 'json.patch':
      final target = text(args, 'collection'),
          patch = Json.from(args['patch'] as Map);
      final mapped = {
        'products': 'product.save',
        'customers': 'customer.save',
        'deliveries': 'delivery.save',
        'orders': 'order.metadata',
      }[target];
      if (mapped == null) {
        throw StateError(
          'JSON tài chính/audit/requests phải dùng command nghiệp vụ riêng.',
        );
      }
      return applyCommand(
        data,
        {'type': mapped, 'id': id, 'args': patch, 'reason': reason},
        actor,
        operationId,
      );
    case 'doctor.reservations':
      for (final p in data.products) {
        for (final lot in p.lots) {
          var total = 0;
          for (final order in data.orders.where(
            (row) => row['status'] == 'Giữ hàng',
          )) {
            for (final line in (order['lines'] as List).where(
              (row) => row['productId'] == p.id,
            )) {
              for (final allocation in line['allocations'] as List) {
                if (allocation['lot'] == lot['id']) {
                  total += allocation['area'] as int;
                }
              }
            }
          }
          if (total > (lot['area'] as int)) {
            throw StateError(
              'Đơn giữ vượt tồn; phải xử lý chứng từ, không bịa thêm tồn.',
            );
          }
          lot['reserved'] = total;
        }
      }
    case 'internal.noop':
      break;
    case 'internal.retireNewProduct':
      if (!data.canDeleteUnusedProduct(id)) {
        throw StateError('Hàng đã có tồn hoặc lịch sử; cần kiểm tra chứng từ.');
      }
      final product = data.product(id);
      product.active = false;
      product.deleted = true;
    case 'internal.retireNewCustomer':
      final customer = find(data.customers);
      if (data.orders.any((row) => row['customerId'] == id) ||
          data.debt(id) != 0 ||
          (customer['receivedAdjustment'] ?? 0) != 0 ||
          (customer['receivableAdjustment'] ?? 0) != 0) {
        throw StateError('Khách đã có chứng từ hoặc số dư; cần đối chiếu.');
      }
      customer['active'] = false;
    case 'internal.restoreRow':
      final collection = args['collection'] as String, value = args['value'];
      if (collection == 'products') {
        final current = data.products.where((p) => p.id == id).firstOrNull;
        if (value == null) {
          if (!data.canDeleteUnusedProduct(id)) {
            throw StateError(
              'Sản phẩm mới đã có lịch sử; không undo bằng xóa.',
            );
          }
          data.products.remove(current);
        } else {
          final restored = Product.fromJson(Json.from(value as Map));
          if (current != null) {
            for (final lot in [
              ...restored.lots,
              ...current.lots
                  .where(
                    (old) =>
                        !restored.lots.any((row) => row['id'] == old['id']),
                  )
                  .map((old) => {...old, 'area': 0}),
            ]) {
              final old = current.lots
                  .where((row) => row['id'] == lot['id'])
                  .firstOrNull;
              final delta = (lot['area'] as int) - (old?['area'] as int? ?? 0);
              if (delta != 0) {
                data.stockMoves.add({
                  'id': 'undo-$operationId-$id-${lot['id']}',
                  'product': restored.code,
                  'productId': id,
                  'lot': lot['id'],
                  'type': 'Bù trừ hoàn tác quản trị',
                  'area': delta,
                  'actor': actor.id,
                  'at': DateTime.now().toUtc().toIso8601String(),
                });
              }
            }
            data.products[data.products.indexOf(current)] = restored;
          } else {
            data.products.add(restored);
          }
        }
      } else {
        final rows = switch (collection) {
          'customers' => data.customers,
          'orders' => data.orders,
          'deliveries' => data.deliveries,
          'payroll' => data.payroll,
          _ => throw StateError(
            'Không được hoàn tác audit/stockMoves/requests trực tiếp.',
          ),
        };
        final index = rows.indexWhere((row) => row['id'] == id);
        if (value == null) {
          if (index >= 0) rows.removeAt(index);
        } else if (index < 0) {
          rows.add(Json.from(value as Map));
        } else {
          rows[index] = Json.from(value as Map);
        }
      }
    case 'internal.orderRestore':
      final original = Json.from(args['original'] as Map);
      final replacementId = args['replacementId'] as String?;
      final active = data.orders.firstWhere(
        (row) => row['id'] == (replacementId ?? id),
      );
      if (['Đã bán', 'Giữ hàng'].contains(active['status'])) {
        for (final line in active['lines'] as List) {
          final p = data.product(line['productId']);
          for (final allocation in line['allocations']) {
            final lot = p.lots.firstWhere(
              (row) => row['id'] == allocation['lot'],
            );
            if (active['status'] == 'Giữ hàng') {
              lot['reserved'] -= allocation['area'];
            } else {
              lot['area'] += allocation['area'];
            }
          }
          data.stockMoves.add({
            'id': 'undo-reverse-$operationId-${data.stockMoves.length}',
            'product': p.code,
            'productId': p.id,
            'lot': active['id'],
            'type': active['status'] == 'Giữ hàng'
                ? 'Bù trừ hoàn tác: giải phóng giữ'
                : 'Bù trừ hoàn tác: nhập lại',
            'area': line['area'],
            'reason': reason,
            'actor': actor.id,
            'at': DateTime.now().toUtc().toIso8601String(),
          });
        }
      }
      for (final line in original['lines'] as List) {
        final p = data.product(line['productId']);
        for (final allocation in line['allocations']) {
          final lot = p.lots.firstWhere(
            (row) => row['id'] == allocation['lot'],
          );
          if (original['status'] == 'Giữ hàng') {
            lot['reserved'] += allocation['area'];
          } else {
            lot['area'] -= allocation['area'];
          }
        }
        data.stockMoves.add({
          'id': 'undo-order-$operationId-${data.stockMoves.length}',
          'product': p.code,
          'productId': p.id,
          'lot': id,
          'type': original['status'] == 'Giữ hàng'
              ? 'Bù trừ hoàn tác: giữ lại'
              : 'Bù trừ hoàn tác: xuất lại',
          'area': original['status'] == 'Giữ hàng'
              ? line['area']
              : -(line['area'] as int),
          'reason': reason,
          'actor': actor.id,
          'at': DateTime.now().toUtc().toIso8601String(),
        });
      }
      if (replacementId != null) {
        active['status'] = 'Đã hủy';
        active['refund'] = ShopData.collected(active);
        active['refundMethod'] = 'Bù trừ hoàn tác về $id';
        active['cancelReason'] = reason;
      }
      data.orders[data.orders.indexWhere((row) => row['id'] == id)] = original;
    default:
      throw ArgumentError('Command chưa được hỗ trợ: $type');
  }
  return {'id': id, 'type': type};
}

Future<void> main() async {
  try {
    final input = Json.from(
      jsonDecode(await stdin.transform(utf8.decoder).join()) as Map,
    );
    final data = ShopData.fromJson(Json.from(input['data'] as Map));
    final normalizedBefore = jsonDecode(jsonEncode(data.toJson()));
    final actor = Actor(
      input['actor'] as String,
      Role.owner,
      displayName: 'Super Admin',
    );
    final operationId = input['operationId'] as String;
    final beforeBooks = {
      for (final c in data.customers)
        c['id'] as String: {
          'receivable': data.customerBook(c['id']).receivable,
          'received': data.customerBook(c['id']).received,
        },
    };
    final result = <Json>[];
    for (final raw in input['commands'] as List) {
      final command = Json.from(raw as Map);
      result.add(applyCommand(data, command, actor, operationId));
      data.log(
        actor,
        'Super Admin: ${command['type']}',
        '${command['id']}',
        command['reason'] as String,
      );
    }
    validate(data);
    for (final name in collections.where((name) => name != 'products')) {
      for (final row in data.toJson()[name] as List) {
        row['id'] ??=
            'admin-$operationId-$name-${(data.toJson()[name] as List).indexOf(row)}';
      }
    }
    // Returning this baseline lets the adapter apply only domain deltas while
    // preserving unknown legacy fields instead of normalizing the whole store.
    final voidedReceiptIds = <String>{};
    var unmatchedVoids = 0;
    for (final p in data.products) {
      for (final lot in p.lots.where((l)=>l['adminVoided']==true)) {
        final receiptId=lot['adminVoidReceiptId'];
        final matches=data.stockMoves.where((m)=>m['id']==receiptId && m['type']=='Nhập kho' && m['lot']==lot['id'] && (m['productId']==p.id || m['product']==p.code) && m['area']==lot['initialArea'] && m['cost']==lot['cost']);
        if(receiptId is! String || matches.length!=1 || !voidedReceiptIds.add(receiptId)) unmatchedVoids++;
      }
    }
    final correctedReceipts = <String, int>{};
    for (final p in data.products) {
      for (final lot in p.lots.where((l) => l['adminReceiptCorrectionId'] != null)) {
        final moves = data.stockMoves.where((m) => m['id'] == lot['adminReceiptCorrectionId'] && m['type'] == 'Đính chính lượng phiếu nhập Super Admin' && m['lot'] == lot['id'] && m['productId'] == p.id && m['cost'] == lot['cost'] && m['correctedInitialArea'] == lot['initialArea']).toList();
        if (moves.length != 1) {unmatchedVoids++; continue;}
        final move = moves.single, receiptId = move['receiptId'];
        final originals = data.stockMoves.where((m) => m['id'] == receiptId && m['type'] == 'Nhập kho' && m['lot'] == lot['id'] && (m['productId'] == p.id || m['productId'] == null && m['product'] == p.code) && m['cost'] == lot['cost'] && m['area'] is int).toList();
        if (receiptId is! String || originals.length != 1 || move['area'] is! int || lot['initialArea'] is! int || (originals.single['area'] as int) + (move['area'] as int) != lot['initialArea'] || correctedReceipts.containsKey(receiptId) || voidedReceiptIds.contains(receiptId)) {unmatchedVoids++; continue;}
        correctedReceipts[receiptId] = lot['initialArea'] as int;
      }
    }
    final correctedCosts = <String,int>{};
    for (final p in data.products) {
      for (final lot in p.lots.where((l) => l['adminReceiptOverrideId'] != null)) {
        final overrides = data.stockMoves.where((m) => m['id'] == lot['adminReceiptOverrideId'] && m['type'] == 'Đính chính phiếu nhập Super Admin' && m['productId'] == p.id && m['lot'] == lot['id']).toList();
        if (overrides.length != 1) { unmatchedVoids++; continue; }
        final move = overrides.single, receiptId = move['receiptId'];
        final originals = data.stockMoves.where((m) => m['id'] == receiptId && m['type'] == 'Nhập kho' && m['lot'] == lot['id'] && (m['productId'] == p.id || (m['productId'] == null && (m['product'] == p.code || data.products.where((item)=>item.lots.any((entry)=>entry['id']==lot['id'])).length==1)))).toList();
        if (receiptId is! String || originals.length != 1 || lot['initialArea'] is! int || lot['cost'] is! int || move['correctedInitialArea'] != lot['initialArea'] || move['cost'] != lot['cost'] || correctedReceipts.containsKey(receiptId) || voidedReceiptIds.contains(receiptId)) { unmatchedVoids++; continue; }
        correctedReceipts[receiptId] = lot['initialArea'] as int;
        correctedCosts[receiptId] = lot['cost'] as int;
      }
    }
    final incompletePurchases = unmatchedVoids + data.stockMoves
        .where(
          (row) =>
              row['type'] == 'Nhập kho' &&
              (row['cost'] is! int || row['area'] is! int),
        )
        .length;
    final negativeInventory = data.products.any(
      (p) => p.lots.any((lot) => (lot['area'] as int) < 0),
    );
    stdout.write(
      jsonEncode({
        'ok': true,
        'data': data.toJson(),
        'normalizedBefore': normalizedBefore,
        'result': result,
        'beforeBooks': beforeBooks,
        'afterBooks': {
          for (final c in data.customers)
            c['id'] as String: {
              'receivable': data.customerBook(c['id']).receivable,
              'received': data.customerBook(c['id']).received,
            },
        },
        'summary': {
          'revenue': data.orders
              .where((row) => row['status'] == 'Đã bán')
              .fold<int>(0, (sum, row) => sum + (row['total'] as int)),
          'collected': data.orders.fold<int>(
            0,
            (sum, row) => sum + ShopData.netCollected(row),
          ),
          'debt': data.customers.fold<int>(
            0,
            (sum, row) => sum + data.debt(row['id']),
          ),
          'inventoryValue': negativeInventory
              ? null
              : data.products.fold<int>(
                  0,
                  (sum, p) =>
                      sum +
                      p.lots.fold<int>(
                        0,
                        (total, lot) =>
                            total +
                            lineMoney(lot['area'] as int, lot['cost'] as int),
                      ),
                ),
          'purchases': incompletePurchases > 0
              ? null
              : data.stockMoves
                    .where((row) => row['type'] == 'Nhập kho' && !voidedReceiptIds.contains(row['id']))
                    .fold<int>(
                      0,
                      (sum, row) =>
                          sum +
                          lineMoney(correctedReceipts[row['id']] ?? (row['area'] as int), correctedCosts[row['id']] ?? (row['cost'] as int)),
                    ),
          'incompletePurchases': incompletePurchases,
        },
      }),
    );
  } catch (error) {
    stdout.write(jsonEncode({'ok': false, 'message': '$error'}));
    exitCode = 1;
  }
}
