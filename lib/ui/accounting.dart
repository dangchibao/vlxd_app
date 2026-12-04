part of 'app.dart';

// VLXD Bảy Hải – accounting workspace.
// This workspace is read-only against ShopData. Working notes are stored locally
// per installation and never alter invoices, receipts, stock or tax records.

class _AccLine {
  final String id, date, type, customer, description, status;
  final int amount, collected;
  final bool confirmed;
  const _AccLine(
    this.id,
    this.date,
    this.type,
    this.customer,
    this.description,
    this.status,
    this.amount,
    this.collected,
    this.confirmed,
  );
  int get due => amount - collected;
}

class _AccDraft {
  final String key, reason, note, author, created, reference;
  final bool reviewed;
  const _AccDraft(
    this.key,
    this.reason,
    this.note,
    this.author,
    this.created,
    this.reference,
    this.reviewed,
  );
  Map<String, dynamic> toJson() => {
    'key': key,
    'reason': reason,
    'note': note,
    'author': author,
    'created': created,
    'reference': reference,
    'reviewed': reviewed,
  };
  factory _AccDraft.fromJson(Map<String, dynamic> v) => _AccDraft(
    '${v['key'] ?? ''}',
    '${v['reason'] ?? ''}',
    '${v['note'] ?? ''}',
    '${v['author'] ?? ''}',
    '${v['created'] ?? ''}',
    '${v['reference'] ?? ''}',
    v['reviewed'] == true,
  );
}

String _accString(Object? value) => value?.toString() ?? '';
int _accInt(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
String _accDate(Object? value) {
  final date = BusinessReview.documentDay(value);
  return date == null ? '' : DateFormat('yyyy-MM-dd').format(date);
}

String _accDateDisplay(String date) {
  final d = DateTime.tryParse(date);
  return d == null ? date : DateFormat('dd/MM/yyyy').format(d);
}

String _legacyBookDocumentCode(String type, Object? rawId) {
  if (rawId is! String || rawId.isEmpty) return '—';
  final store = StoreProfile.current.id == StoreProfile.haiSoc.id ? 'HS' : 'BH';
  final orderNumber = type == 'HD'
      ? RegExp(r'^DH-([1-9][0-9]*)$').firstMatch(rawId)?.group(1)
      : null;
  if (orderNumber != null) {
    return '$store-$type-${orderNumber.padLeft(6, '0')}';
  }
  final uuid = RegExp(
    r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
  );
  // Preserve every bit instead of truncating or using the current row index.
  // The distinct prefixes cannot collide with numbered legacy orders.
  final compact = uuid.hasMatch(rawId)
      ? 'U${BigInt.parse(rawId.replaceAll('-', ''), radix: 16).toRadixString(36).toUpperCase()}'
      : 'X${base64Url.encode(utf8.encode(rawId)).replaceAll('=', '')}';
  return '$store-$type-$compact';
}

/// Short display reference only. Raw IDs remain the sole storage and mutation keys.
/// Customer codes compact the same checksum in base 36; all IDs remain unchanged.
String readableDocumentCode(String type, Object? rawId) {
  if (rawId is! String || rawId.isEmpty) return '—';
  if (type == 'HD' && RegExp(r'^DH-[1-9][0-9]*$').hasMatch(rawId)) {
    return _legacyBookDocumentCode(type, rawId);
  }
  if (type == 'KH') {
    final legacy = RegExp(r'^KH-?(\d+)$', caseSensitive: false).firstMatch(rawId);
    if (legacy != null) return 'KH-${legacy.group(1)!.padLeft(3, '0')}';
    var checksum = 0;
    for (final unit in rawId.codeUnits) {
      checksum = (checksum * 131 + unit) % 1000000000000;
    }
    // Compact encoding of the existing checksum; no extra truncation.
    return 'KH-X${checksum.toRadixString(36).toUpperCase().padLeft(8, '0')}';
  }
  final store = StoreProfile.current.id == StoreProfile.haiSoc.id ? 'HS' : 'BH';
  final legacyTrip = type == 'GH' ? RegExp(r'^GH-([0-9a-fA-F]{8})$').firstMatch(rawId) : null;
  if (legacyTrip != null) {
    final number = int.parse(legacyTrip.group(1)!, radix: 16);
    return '$store-GH-${number.toString().padLeft(12, '0')}';
  }
  var number = 0;
  for (final unit in rawId.codeUnits) {
    number = (number * 131 + unit) % 1000000000000;
  }
  return '$store-$type-${number.toString().padLeft(12, '0')}';
}

String _bookDocumentCode(String type, Object? rawId) =>
    readableDocumentCode(type, rawId);

// Store-scoped presentation only; never used to look up or mutate records.
String readableActorCode(Object? rawId) {
  if (rawId is! String || rawId.trim().isEmpty) return '—';
  // Older data may contain a human-readable name rather than a UID.
  if (RegExp(r'\s').hasMatch(rawId.trim())) return rawId;
  return readableDocumentCode('NV', rawId);
}

/// The code a money document will carry, also before the server holds it.
String moneyVoucherCode(String kind, String id) =>
    _businessVoucherCode({'kind': kind, 'id': id});

String _businessVoucherCode(Json entry) {
  final kind = entry['kind'];
  final type = switch (kind) {
    'supplierBill' => 'PN',
    'supplierReturn' || 'partialReturn' => 'TH',
    'quote' => 'BG',
    'stockCount' || 'stockGain' || 'stockLoss' => 'KK',
    'salaryPay' || 'salaryAdjust' => 'LG',
    'expense' || 'supplierPay' || 'otherExpense' || 'capitalOut' => 'PC',
    'expenseReverse' || 'otherIncome' || 'capitalIn' => 'PT',
    'fundTransfer' => 'CQ',
    _ => 'CT',
  };
  return readableDocumentCode(type, entry['id']);
}

bool _cashEntryMatches(Json entry, String normalizedQuery) {
  final fund = switch (entry['method']) { 'cash' => 'Tiền mặt', 'bank' => 'Ngân hàng', _ => '' };
  final fields = [entry['id'], _businessVoucherCode(entry), BusinessLedger.kinds[entry['kind']],
    entry['label'], entry['note'], entry['date'], entry['amount'], fund];
  return ShopData.normalizeProductText(fields.join(' ')).contains(normalizedQuery);
}

String ledgerDisplayValue(List<Object?> columns, List<Object?> row, int index) {
  if (index >= row.length || index >= columns.length) return '';
  final label = _accString(columns[index]);
  final value = row[index];
  if (label == 'Mã đơn') return _bookDocumentCode('HD', value);
  if (label == 'Mã phiếu') {
    return readableDocumentCode(row.length > 9 && row[9] == 'fundTransfer'
        ? 'CQ'
        : _accInt(row[4]) < 0 ? 'PC' : 'PT', value);
  }
  if (label == 'Mã khách') return _bookDocumentCode('KH', value);
  if (label == 'Mã đối tượng' && row[8] == 'Phải thu') {
    return _bookDocumentCode('KH', value);
  }
  if (label == 'Phiếu nhập gốc') return readableDocumentCode('PN', value);
  if (label == 'Mã lô') return readableDocumentCode('LO', value);
  if (label == 'Mã tham chiếu') return readableDocumentCode('CT', value);
  if (label == 'Mã' && columns.length > 2 && columns[1] == 'Loại sổ') {
    final prefix = switch (row[1]) {
      'Sổ bán hàng' => 'HD',
      'Sổ nhập hàng' => 'LO',
      'Sổ thu chi' => _accInt(row[5]) < 0 ? 'PC' : 'PT',
      _ => _accInt(row[5]) < 0 ? 'PX' : 'PN',
    };
    return prefix == 'PT' || prefix == 'PC' || prefix == 'CQ' ? readableDocumentCode(prefix, value) : _bookDocumentCode(prefix, value);
  }
  if (label.startsWith('Ngày')) return _accDateDisplay(_accString(value));
  if (label == 'Quỹ') {
    return switch (value) {
      'cash' => 'Tiền mặt',
      'bank' => 'Ngân hàng',
      _ => 'Chưa xác định',
    };
  }
  if (label == 'Liên kết gốc') return _bookDocumentCode('CT', value);
  if (label == 'Loại chứng từ') {
    return BusinessLedger.kinds[value] ??
        switch (value) {
          'salePayment' => 'Thu khách',
          'saleRefund' => 'Hoàn khách',
          _ => 'Khác',
        };
  }
  if (label == 'Người thu') return readableActorCode(value);
  if (value is num && (label.contains('Giá vốn') ||
        label.startsWith('Tiền ') || label == 'Số tiền' ||
        label == 'Phải thu' || label == 'Phải trả' || label == 'Đã nhận' ||
        label == 'Đã trả NCC' || label == 'Giảm phải trả' || label == 'Còn nợ' ||
        label.startsWith('Điều chỉnh') || label.startsWith('Giá bán') ||
        (label == 'Giá trị / số lượng' && ['Sổ bán hàng','Sổ thu chi'].contains(row[1])))) {
    return money(value);
  }
  if (value is num) return NumberFormat('0.####','vi').format(value);
  return _accString(value);
}

String _accCustomer(ShopData data, Map<String, dynamic> order) {
  final customerSnapshot = _accString(order['customerName']).trim();
  if (customerSnapshot.isNotEmpty) return customerSnapshot;
  final id = _accString(order['customerId']);
  for (final c in data.customers) {
    if (_accString(c['id']) == id) return _accString(c['name']);
  }
  return id.isEmpty ? 'Khách lẻ' : 'Khách chưa rõ tên';
}

void appendAccountingSheet(Excel workbook, String title, List<List<Object?>> data) {
  final target = workbook[title];
  final columns = data.isEmpty ? const <Object?>[] : data.first;
  final aliasIndices = <int>[
    for (var i = 0; i < columns.length; i++)
      if (const {'Mã lô', 'Mã phiếu', 'Mã khách', 'Mã đối tượng', 'Phiếu nhập gốc', 'Người thu', 'Mã tham chiếu'}.contains(columns[i]) &&
          const {'So_nhap_hang', 'Thu_chi', 'Cong_no', 'Bien_dong_kho', 'Ton_90_ngay'}.contains(title)) i,
  ];
  for (var index = 0; index < data.length; index++) {
    final row = data[index];
    final values = <Object?>[...row, for (final i in aliasIndices)
      index == 0 ? '${columns[i]} hiển thị' : ledgerDisplayValue(columns, row, i)];
    target.appendRow(
      values.map<CellValue?>((value) {
        if (value is int) return IntCellValue(value);
        if (value is double) return DoubleCellValue(value);
        if (value is bool) return TextCellValue(value ? 'Có' : 'Không');
        return TextCellValue(_accString(value));
      }).toList(),
    );
  }
}

List<_AccLine> _accSales(ShopData data) {
  final list = <_AccLine>[];
  for (final o in data.orders) {
    final status = _accString(o['status']);
    if (status != 'Đã bán') continue;
    final raw = <String, dynamic>{...o};
    list.add(
      _AccLine(
        _accString(o['id']),
        _accDate(o['soldAt'] ?? o['at']),
        'Bán hàng',
        _accCustomer(data, raw),
        (o['lines'] is List)
            ? (o['lines'] as List)
                  .map((e) => _accString(e is Map ? e['name'] : e))
                  .take(3)
                  .join(', ')
            : '',
        status,
        _accInt(o['total']),
        ShopData.netCollected(raw),
        true,
      ),
    );
  }
  list.sort((a, b) => b.date.compareTo(a.date));
  return list;
}

List<List<Object?>> accountingPaymentRows(ShopData data) {
  final rows = <List<Object?>>[
    [
      'Mã đơn',
      'Mã phiếu',
      'Ngày thu / chi',
      'Khách hàng',
      'Số tiền',
      'Đã hủy',
      'Người thu',
      'Lý do điều chỉnh',
      'Quỹ',
      'Loại chứng từ',
      'Liên kết gốc',
    ],
  ];
  final vouchers = <String, List<Json>>{};
  final voidReasons = <String, String>{};
  for (final entry in data.audit) {
    final orderId = entry['target'];
    if (orderId is! String) continue;
    final voucher = entry['refundVoucher'];
    if (voucher is Map && voucher['amount'] is int && voucher['amount'] > 0) {
      (vouchers[orderId] ??= []).add(entry);
    }
    final voidId = entry['voidRefundVoucher'];
    if (voidId is String) voidReasons[voidId] = _accString(entry['detail']);
  }
  for (final o in data.orders) {
    final order = <String, dynamic>{...o};
    final payments = o['payments'];
    if (payments is! List) continue;
    for (final p in payments) {
      if (p is! Map) continue;
      rows.add([
        _accString(o['id']),
        _accString(p['id']),
        _accDate(p['at']),
        _accCustomer(data, order),
        _accInt(p['amount']),
        p['voided'] == true ? 'Có' : 'Không',
        _accString(p['actor']),
        _accString(p['voidReason']),
        p['replaces'] == null ? p['method'] : null,
        'salePayment',
        o['id'],
      ]);
    }
    var identified = 0;
    for (final entry in vouchers[_accString(o['id'])] ?? const []) {
      final voucher = entry['refundVoucher'] as Map;
      final amount = voucher['amount'] as int;
      final voidReason = voidReasons[_accString(entry['id'])];
      if (voidReason == null) identified += amount;
      rows.add([
        _accString(o['id']),
        _accString(entry['id']),
        _accString(voucher['date']),
        _accString(voucher['beneficiary']),
        -amount,
        voidReason == null ? 'Không' : 'Có',
        _accString(entry['actor']),
        voidReason ??
            '${_accString(voucher['method'])} · ${_accString(entry['detail'])}',
        switch (voucher['method']) {
          'Tiền mặt' => 'cash',
          'Chuyển khoản' => 'bank',
          _ => null,
        },
        'saleRefund',
        o['id'],
      ]);
    }
    final legacyRefund = _accInt(o['refund']) - identified;
    if (legacyRefund > 0 &&
        !_accString(o['refundMethod']).startsWith('Bù trừ')) {
      rows.add([
        _accString(o['id']),
        'refund-${o['id']}',
        identified == 0
            ? _accDate(
                o['returnedAt'] ?? o['refundConfirmedAt'] ?? o['cancelledAt'],
              )
            : '',
        _accCustomer(data, order),
        -legacyRefund,
        'Không',
        _accString(
          o['returnedBy'] ?? o['refundConfirmedBy'] ?? o['cancelledBy'],
        ),
        'Tiền hoàn lũy kế cũ, chưa có phiếu chi riêng',
        null,
        'saleRefund',
        o['id'],
      ]);
    }
  }
  for(final e in data.businessEntries){
    final kind=e['kind'];
    for (final method in ['cash', 'bank']) {
      final amount = BusinessLedger.fundMovement(data, e, method);
      if (amount == 0) continue;
      rows.add([
        '',
        e['id'],
        e['date'],
        e['label'],
        amount,
        'Không',
        e['actor'],
        [BusinessLedger.kinds[kind], if (_accString(e['note']).trim().isNotEmpty) e['note']].join(' • '),
        method,
        kind,
        e['ref'],
      ]);
    }
  }
  return rows;
}

List<List<Object?>> _accStockRows(ShopData data) => [
  [
    'Mã hàng',
    'Tên hàng',
    'Đơn vị',
    'Tồn',
    'Giữ',
    'Khả dụng',
    'Giá bán niêm yết',
    'Cảnh báo',
  ],
  for (final p in data.products)
    [
      p.code,
      p.name,
      p.unit,
      p.stock / 10000,
      p.reserved / 10000,
      p.available / 10000,
      p.price,
      p.available <= 0
          ? 'Hết hàng'
          : (p.minimum > 0 && p.available <= p.minimum ? 'Tồn thấp' : ''),
    ],
];

List<List<Object?>> accountingPurchaseRows(ShopData data) {
  final receipts = <(String, Object?), List<Json>>{};
  for (final row in data.stockMoves) {
    if (row['type'] != 'Nhập kho') continue;
    final id = row['productId'];
    final key = id is String ? 'id:$id' : 'code:${row['product']}';
    (receipts[(key, row['lot'])] ??= []).add(row);
  }
  final bills = <Object?, List<Json>>{};
  for (final bill in BusinessLedger.of(data, 'supplierBill')) {
    (bills[bill['ref']] ??= []).add(bill);
  }
  final suppliers = _accSuppliers(data);
  return [
  [
    'Mã hàng',
    'Mã lô',
    'Ngày nhập',
    'Đơn vị',
    'Tồn lô',
    'Giữ lô',
    'Giá vốn lô/đơn vị',
    'SL nhập gốc (ước tính nếu thiếu chứng từ)',
    'Tiền nhập',
    'Nguồn số liệu',
    'Mã NCC',
    'Nhà cung cấp',
    'Phiếu nhập gốc',
    'Liên kết công nợ',
    'SL trả NCC',
  ],
  for (final p in data.products)
    for (final l in p.lots)
      if (!_accString(l['id']).startsWith('AM-'))
        (() {
          final item = _accResolveLot(data, p, l);
          final originals = [
            ...?receipts[('id:${p.id}', l['id'])],
            ...?receipts[('code:${p.code}', l['id'])],
          ];
          final receipt = originals.length == 1 ? originals.single : null;
          final receiptId = receipt?['id'];
          final linked = receiptId is String && receiptId.isNotEmpty
              ? bills[receiptId] ?? const <Json>[]
              : const <Json>[];
          final bill = linked.length == 1 ? linked.single : null;
          final supplierId = bill == null
              ? (receipt?['supplierId']) : BusinessLedger.supplierForBill(data, bill);
          final supplier = suppliers[supplierId];
          final returned = bill == null ? null : BusinessLedger.supplierActivity(data, bill)
              .map(BusinessLedger.supplierReturnDetails)
              .whereType<Json>()
              .fold<int>(0, (total, row) => total + _accInt(row['quantity']));
          return <Object?>[
            p.code,
            _accString(l['id']),
            _accDate(l['date']),
            p.unit,
            _accInt(l['area']) / 10000,
            _accInt(l['reserved']) / 10000,
            _accInt(l['cost']),
            item.units == null ? '' : item.units! / 10000,
            item.amount ?? '',
            item.source,
            supplier?['code'],
            supplier?['label'] ?? bill?['label'] ?? receipt?['supplierName'],
            receiptId,
            if (originals.length > 1 || linked.length > 1)
              'Cần đối chiếu chứng từ'
            else if (bill == null && supplierId != null)
              'Chỉ ghi kho · Đã liên kết NCC'
            else if (bill == null)
              'Chưa xác nhận công nợ'
            else if (supplier == null)
              'Chưa liên kết hồ sơ NCC'
            else
              'Đã liên kết',
            returned == null ? null : returned / 10000,
          ];
        })(),
  ];
}

Map<Object?, Json> _accSuppliers(ShopData data) => {
  for (final row in BusinessLedger.suppliers(data)) row['id']: row,
};

List<List<Object?>> _accMovesRows(ShopData data) => [
  [
    'Ngày',
    'Loại biến động',
    'Mã hàng',
    'Số lượng gốc (1/10000)',
    'Mã tham chiếu',
  ],
  for (final m in data.stockMoves)
    [
      _accDate(m['at']),
      _accString(m['type']),
      _accString(m['product']),
      _accInt(m['area']),
      _accString(m['reference'] ?? m['id']),
    ],
];

List<List<Object?>> accountingDebtRows(ShopData data) {
  final suppliers = _accSuppliers(data);
  return [
  [
    'Mã đối tượng',
    'Khách hàng / Nhà cung cấp',
    'Điện thoại',
    'Phải thu',
    'Đã nhận',
    'Còn nợ',
    'Điều chỉnh phải thu',
    'Điều chỉnh đã thu',
    'Loại công nợ',
    'Phải trả',
    'Đã trả NCC',
    'Phiếu nhập gốc',
    'Mã công nợ NCC',
    'Giảm phải trả',
  ],
  for (final p in data.customers)
    (() {
      final book = data.customerBook(_accString(p['id']));
      return <Object?>[
      _accString(p['id']),
      _accString(p['name']),
      _accString(p['phone']),
      book.receivable,
      book.received,
      book.receivable - book.received,
      _accInt(p['receivableAdjustment']),
      _accInt(p['receivedAdjustment']),
      'Phải thu', null, null, null, null, null,
      ];
    })(),
  for (final bill in BusinessLedger.of(data, 'supplierBill'))
    (() {
      final supplier = suppliers[BusinessLedger.supplierForBill(data, bill)];
      final due = BusinessLedger.supplierDue(data, bill);
      final paid = BusinessLedger.supplierPaid(data, bill);
      return <Object?>[
        supplier?['code'], supplier?['label'] ?? bill['label'], supplier?['phone'],
        null, null, due, null, null,
        'Phải trả', bill['amount'], paid,
        bill['ref'], bill['id'], (bill['amount'] as int) - paid - due,
      ];
    })(),
  ];
}

// Recover quantities for old lots without modifying persisted transactions.
// A stored original receipt or uniquely matched stock receipt is preferable.
// Only when those are absent, estimate the original lot quantity from current
// stock + confirmed sold allocations. Other stock adjustments may make the
// estimate differ from the original purchase, so never label it verified.
class _AccLotResolution {
  final int? units;
  final int? amount;
  final bool estimated;
  final String source;
  const _AccLotResolution(this.units, this.amount, this.estimated, this.source);
}

_AccLotResolution _accResolveLot(ShopData data, Product product, Json lot) {
  final lotId = _accString(lot['id']);
  final price = lot['cost'];
  if (lot['adminVoided'] == true) {
    final receipt = lot['adminVoidReceiptId'];
    final matches = data.stockMoves.where(
      (m) =>
          m['id'] == receipt &&
          m['type'] == 'Nhập kho' &&
          m['lot'] == lotId &&
          (m['productId'] == product.id || m['product'] == product.code) &&
          m['area'] == lot['initialArea'] &&
          m['cost'] == price,
    );
    if (receipt is String &&
        matches.length == 1 &&
        lot['area'] == 0 &&
        lot['reserved'] == 0) {
      return const _AccLotResolution(
        0,
        0,
        false,
        'Phiếu nhập đã hủy có đối chiếu',
      );
    }
    return const _AccLotResolution(
      null,
      null,
      false,
      'Phiếu nhập hủy chưa đối chiếu',
    );
  }
  if (lot['adminReceiptCorrectionId'] != null) {
    final moves = data.stockMoves
        .where(
          (m) =>
              m['id'] == lot['adminReceiptCorrectionId'] &&
              m['type'] == 'Đính chính lượng phiếu nhập Super Admin' &&
              m['lot'] == lotId &&
              m['productId'] == product.id &&
              m['cost'] == price &&
              m['correctedInitialArea'] == lot['initialArea'],
        )
        .toList();
    if (moves.length == 1 &&
        price is int &&
        lot['initialArea'] is int &&
        moves.single['area'] is int) {
      final move = moves.single, receipt = move['receiptId'];
      final original = data.stockMoves
          .where(
            (m) =>
                m['id'] == receipt &&
                m['type'] == 'Nhập kho' &&
                m['lot'] == lotId &&
                (m['productId'] == product.id ||
                    m['productId'] == null && m['product'] == product.code) &&
                m['cost'] == price &&
                m['area'] is int,
          )
          .toList();
      if (receipt is String &&
          original.length == 1 &&
          (original.single['area'] as int) + (move['area'] as int) ==
              lot['initialArea']) {
        final units = lot['initialArea'] as int;
        return _AccLotResolution(
          units,
          lineMoney(units, price),
          false,
          'Phiếu nhập đã đính chính',
        );
      }
    }
    return const _AccLotResolution(
      null,
      null,
      false,
      'Phiếu nhập đính chính chưa đối chiếu',
    );
  }
  if (lotId.startsWith('AM-') || price is! num || price < 0) {
    return const _AccLotResolution(null, null, false, 'Chưa đủ dữ liệu');
  }

  final original =
      lot['initialArea'] ?? lot['receivedArea'] ?? lot['originalArea'];
  if (original is num && original >= 0) {
    final units = original.toInt();
    return _AccLotResolution(
      units,
      lineMoney(units, price.toInt()),
      false,
      'Số lượng nhập gốc',
    );
  }

  final matchingLots = product.lots
      .where((v) => _accString(v['id']) == lotId)
      .length;
  final receiptMoves = data.stockMoves
      .where(
        (move) =>
            _accString(move['type']) == 'Nhập kho' &&
            _accString(move['product']) == product.code &&
            _accString(move['lot']) == lotId &&
            _accInt(move['area']) > 0,
      )
      .toList();
  if (matchingLots == 1 && receiptMoves.length == 1) {
    final units = _accInt(receiptMoves.single['area']);
    final historicalCost = receiptMoves.single['cost'];
    final unitPrice = historicalCost is num
        ? historicalCost.toInt()
        : price.toInt();
    return _AccLotResolution(
      units,
      lineMoney(units, unitPrice),
      historicalCost is! num,
      historicalCost is num
          ? 'Lịch sử nhập kho'
          : 'Lịch sử nhập · giá lô hiện tại',
    );
  }

  // Legacy sample/import lots can predate stockMoves. Rebuild conservatively
  // from sold order allocations; held orders are not deducted from lot area.
  if (matchingLots == 1 && receiptMoves.isEmpty) {
    final remaining = lot['area'];
    if (remaining is num && remaining >= 0) {
      var soldUnits = 0;
      for (final order in data.orders) {
        if (_accString(order['status']) != 'Đã bán') continue;
        final lines = order['lines'];
        if (lines is! List) continue;
        for (final line in lines) {
          if (line is! Map || _accString(line['productId']) != product.id) {
            continue;
          }
          final allocations = line['allocations'];
          if (allocations is! List) continue;
          for (final allocation in allocations) {
            if (allocation is Map && _accString(allocation['lot']) == lotId) {
              soldUnits += _accInt(allocation['area']);
            }
          }
        }
      }
      final units = remaining.toInt() + soldUnits;
      return _AccLotResolution(
        units,
        lineMoney(units, price.toInt()),
        true,
        'Tạm tính từ tồn + đã bán',
      );
    }
  }
  return const _AccLotResolution(null, null, false, 'Cần đối chiếu chứng từ');
}

class _AccPurchaseSummary {
  final int? amount;
  final int lotCount;
  final int completeLots;
  final int estimatedLots;
  const _AccPurchaseSummary(
    this.amount,
    this.lotCount,
    this.completeLots,
    this.estimatedLots,
  );
  bool get complete =>
      amount != null && completeLots == lotCount && estimatedLots == 0;
  bool get partial => completeLots < lotCount;
  bool get estimated => estimatedLots > 0;
  String get status => amount == null
      ? 'Chưa đủ dữ liệu'
      : partial
      ? 'Chưa đủ dữ liệu · tổng phần tính được'
      : estimated
      ? 'Tạm tính · đối chiếu phiếu nhập'
      : 'Đã đối chiếu';
}

_AccPurchaseSummary _accPurchaseSummary(
  ShopData data,
  bool Function(String) inPeriod,
) {
  var total = 0;
  var count = 0;
  var resolved = 0;
  var estimated = 0;
  for (final p in data.products) {
    for (final lot in p.lots) {
      if (_accString(lot['id']).startsWith('AM-')) continue;
      if (!inPeriod(_accDate(lot['date']))) continue;
      count++;
      final value = _accResolveLot(data, p, lot);
      if (value.amount != null) {
        total += value.amount!;
        resolved++;
        if (value.estimated) estimated++;
      }
    }
  }
  return _AccPurchaseSummary(
    count == 0 || resolved == 0 ? null : total,
    count,
    resolved,
    estimated,
  );
}

class AccountingPage extends StatefulWidget {
  const AccountingPage({super.key});
  @override
  State<AccountingPage> createState() => _AccountingPageState();
}

const _ledgerBlue = Color(0xFFE9F1FC);
const _ledgerLine = Color(0xFFDBE4EF);
const _ledgerStyle = TextStyle(fontSize: 13, height: 1.3, color: Color(0xFF183453));

double _ledgerWidth(BuildContext context, double width) =>
    width / math.max(1, MediaQuery.textScalerOf(context).scale(13) / 13);

Widget _bookTable({
  Key? key,
  required List<String> headers,
  required List<double> weights,
  required List<List<Widget>> rows,
  Set<int> totals = const {},
  Map<int, double> actionWidths = const {},
}) {
  Widget cell(Widget child, {bool strong = false}) => Container(
    constraints: const BoxConstraints(minHeight: 44),
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
    alignment: Alignment.center,
    child: DefaultTextStyle.merge(
      textAlign: TextAlign.center,
      style: _ledgerStyle.copyWith(fontWeight: strong ? FontWeight.w700 : FontWeight.w400),
      child: child,
    ),
  );
  final table = ClipRRect(
    key: key,
    borderRadius: BorderRadius.circular(9),
    child: Table(
      columnWidths: {for (var i = 0; i < weights.length; i++)
        i: FlexColumnWidth(weights[i]),
        for (final entry in actionWidths.entries) entry.key: FixedColumnWidth(entry.value)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: const TableBorder(horizontalInside: BorderSide(color: _ledgerLine)),
      children: [
        TableRow(decoration: const BoxDecoration(color: _ledgerBlue),
          children: [for (final h in headers) cell(Text(h), strong: true)]),
        for (var i = 0; i < rows.length; i++) TableRow(
          decoration: BoxDecoration(color: totals.contains(i) ? _ledgerBlue : Colors.white),
          children: [for (final w in rows[i]) cell(w, strong: totals.contains(i))],
        ),
      ],
    ),
  );
  // The parent card or explicit horizontal scroll viewport owns the width.
  // Flex columns distribute that width; the column count must not cap it.
  return SizedBox(width: double.infinity, child: table);
}

/// Bounded, presentation-only payment ledger. All callbacks receive the raw
/// row; display aliases must never be used as storage or mutation keys.
class PaymentLedgerTable extends StatelessWidget {
  const PaymentLedgerTable({
    super.key,
    required this.columns,
    required this.rows,
    required this.onDetail,
    required this.onAdjust,
    required this.hasDraft,
  });

  final List<Object?> columns;
  final List<List<Object?>> rows;
  final ValueChanged<List<Object?>> onDetail;
  final ValueChanged<List<Object?>> onAdjust;
  final bool Function(List<Object?>) hasDraft;

  String _value(List<Object?> row, int index) {
    final value = ledgerDisplayValue(columns, row, index);
    return value.trim().isEmpty ? '—' : value;
  }

  Widget _text(String value, {
    bool strong = false, bool full = false, Color? color}) => Text(
      value,
      textAlign: TextAlign.center,
      softWrap: true,
      maxLines: full ? null : 2,
      overflow: full ? null : TextOverflow.ellipsis,
      style: TextStyle(fontSize: 13, height: 1.3,
        fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
        color: color),
    );

  Widget _valueText(List<Object?> row, int index, {
    bool strong = false, bool full = false, Color? color}) => Tooltip(
      message: _value(row, index),
      child: _text(_value(row, index), strong: strong,
        full: full, color: color),
    );

  Widget _status(List<Object?> row) => _valueText(row, 5,
    color: row[5] == 'Có' ? const Color(0xFFB42318) : null);

  Widget _amount(List<Object?> row) => _valueText(row, 4,
    strong: true, full: true,
    color: _accInt(row[4]) < 0 ? const Color(0xFFB42318) : null);

  Widget _actions(List<Object?> row) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Chi tiết',
        onPressed: () => onDetail(row),
        icon: const Icon(Icons.info_outline, color: blue, size: 20),
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: const EdgeInsets.all(8),
      ),
      IconButton(
        tooltip: 'Điều chỉnh',
        onPressed: () => onAdjust(row),
        icon: Icon(hasDraft(row) ? Icons.sticky_note_2_outlined
            : Icons.edit_note_outlined, color: blue, size: 20),
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: const EdgeInsets.all(8),
      ),
    ],
  );

  Widget _reference(List<Object?> row) => Column(
    crossAxisAlignment: CrossAxisAlignment.center,
    mainAxisSize: MainAxisSize.min,
    children: [
      _valueText(row, 1, strong: true, full: true, color: blue),
      if (_accString(row[0]).isNotEmpty) ...[
        const SizedBox(height: 4),
        _valueText(row, 0, color: const Color(0xFF61758D)),
      ],
    ],
  );

  Widget _desktop(bool expanded) {
    final labels = <String>[
      'Mã phiếu / đơn', 'Ngày thu / chi', 'Khách hàng', 'Số tiền',
      'Đã hủy', 'Quỹ', if (expanded) 'Người thu',
      if (expanded) 'Lý do điều chỉnh', 'Thao tác',
    ];
    return _bookTable(
      key: const ValueKey('payment-ledger-table'), headers: labels,
      weights: [1.65, 1, 1.25, 1.2, .65, 1, if (expanded) 1.35, if (expanded) 1.6],
      actionWidths: {labels.length - 1: 112},
      rows: [for (final row in rows) [
        _reference(row), _valueText(row, 2), _valueText(row, 3), _amount(row),
        _status(row), _valueText(row, 8), if (expanded) _valueText(row, 6, full: true),
        if (expanded) _valueText(row, 7), _actions(row),
      ]],
    );
  }

  Widget _mobile() => Column(
    key: const ValueKey('payment-ledger-cards'),
    children: [for (final row in rows) Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _reference(row),
            const SizedBox(height: 6),
            _valueText(row, 3, strong: true),
            _valueText(row, 2),
            const SizedBox(height: 6),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _text('Số tiền', strong: true)),
              Expanded(flex: 2, child: _amount(row)),
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 12, runSpacing: 4, children: [
              _text('Quỹ: ${_value(row, 8)}', full: true),
              _text('Đã hủy: ${_value(row, 5)}', full: true,
                color: row[5] == 'Có' ? const Color(0xFFB42318) : null),
            ]),
            if (_accString(row[7]).trim().isNotEmpty) ...[
              const SizedBox(height: 5),
              _valueText(row, 7),
            ],
            Align(alignment: Alignment.centerRight, child: _actions(row)),
          ],
        ),
      ),
    )],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, layout) {
      final effectiveWidth = _ledgerWidth(context, layout.maxWidth);
      return effectiveWidth < 850 ? _mobile() : _desktop(effectiveWidth >= 1250);
    },
  );
}

class _AccountingPageState extends State<AccountingPage> {
  String tab = 'Tổng hợp', period = 'Tháng', keyword = '';
  String debtKind = 'Tất cả';
  String overviewType = 'Tất cả các sổ';
  String paymentFilter = 'Tất cả trạng thái';
  DateTime month = DateTime.now();
  bool advancedFilters = false;
  bool showReviewCosts = true;
  bool exporting = false;
  final Set<String> _temporarilyExcluded = <String>{};
  final Set<String> _temporaryLots = <String>{};
  int _page = 0;
  static const int _pageSize = 12;
  void _setTab(String next) => setState(() {
    tab = next;
    if (next != 'Công nợ') debtKind = 'Tất cả';
    _page = 0;
    if (next != 'Tổng hợp' && next != 'Sổ bán hàng') paymentFilter = 'Tất cả trạng thái';
  });
  IconData _tabIcon(String value) => switch (value) {
    'Tổng hợp' => Icons.dashboard_outlined,
    'Sổ bán hàng' => Icons.receipt_long_outlined,
    'Sổ nhập hàng' => Icons.local_shipping_outlined,
    'Sổ thu chi' => Icons.payments_outlined,
    'Chi phí & quỹ' => Icons.account_balance_outlined,
    'Công nợ' => Icons.account_balance_wallet_outlined,
    'Tồn kho' => Icons.inventory_2_outlined,
    _ => Icons.bar_chart,
  };
  String _lotKey(List<Object?> row) =>
      'LOT:${_accString(row[0])}:${_accString(row[1])}';
  String _ledgerRowKey(String ledger, List<Object?> row) {
    // Stable identity: payment ID, customer ID, or product code.
    if (ledger == 'Công nợ' && row[8] == 'Phải trả') {
      return 'LEDGER:$ledger:NCC:${row[12]}';
    }
    final index = ledger == 'Sổ thu chi' && row.length > 1 ? 1 : 0;
    return 'LEDGER:$ledger:${_accString(row[index])}';
  }

  final Map<String, _AccDraft> drafts = {};
  final _prefsKey =
      'vlxd_accounting_notes_${storeDataGeneration}_${StoreProfile.current.id}';
  static const _tabs = [
    'Tổng hợp',
    'Sổ bán hàng',
    'Sổ nhập hàng',
    'Sổ thu chi',
    'Công nợ',
    'Tồn kho',
    'Chi phí & quỹ',
    'Kết quả kinh doanh',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_prefsKey);
      if (raw == null) return;
      final value = jsonDecode(raw);
      if (value is List && mounted) {
        setState(() {
          for (final item in value) {
            if (item is Map) {
              final note = _AccDraft.fromJson(Map<String, dynamic>.from(item));
              if (note.key.isNotEmpty) drafts[note.key] = note;
            }
          }
        });
      }
    } catch (_) {
      /* No edits to transactional data on read failure. */
    }
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _prefsKey,
      jsonEncode(drafts.values.map((e) => e.toJson()).toList()),
    );
  }

  bool _inPeriod(String value) {
    final d = DateTime.tryParse(value);
    if (d == null) return false;
    if (period == 'Tất cả') return true;
    if (period == 'Năm') return d.year == month.year;
    if (period == 'Quý') {
      return d.year == month.year &&
          ((d.month - 1) ~/ 3) == ((month.month - 1) ~/ 3);
    }
    if (period == 'Ngày') {
      return d.year == month.year &&
          d.month == month.month &&
          d.day == month.day;
    }
    return d.year == month.year && d.month == month.month;
  }

  bool _matches(_AccLine item) =>
      _inPeriod(item.date) &&
      ('${item.id} ${_bookDocumentCode('HD', item.id)} ${item.customer} ${item.description} ${item.status}'
          .toLowerCase()
          .contains(keyword.toLowerCase())) &&
      (paymentFilter != 'Đã thanh toán' || item.due <= 0) &&
      (paymentFilter != 'Còn nợ' || item.due > 0);

  // A unified, read-only timeline. Snapshot books (stock and receivables)
  // are displayed separately: summing them with sales would double-count.
  List<List<Object?>> _overviewRows(ShopData data) {
    final entries = <List<Object?>>[];
    void add(
      String date,
      String type,
      String id,
      String who,
      String summary,
      Object? value,
      String status,
    ) {
      if (!_inPeriod(date)) return;
      if (overviewType != 'Tất cả các sổ' && overviewType != type) return;
      final query = keyword.trim().toLowerCase();
      final displayType = switch (type) {
        'Sổ bán hàng' => 'HD',
        'Sổ nhập hàng' => 'LO',
        'Sổ thu chi' => _accInt(value) < 0 ? 'PC' : 'PT',
        _ => _accInt(value) < 0 ? 'PX' : 'PN',
      };
      if (query.isNotEmpty &&
          !('$type $id $who $summary $status ${readableDocumentCode(displayType, id)}'.toLowerCase().contains(query))) {
        return;
      }
      entries.add([date, type, id, who, summary, value ?? '', status]);
    }

    for (final sale in _accSales(data)) {
      if (paymentFilter == 'Còn nợ' && sale.due <= 0) continue;
      if (paymentFilter == 'Đã thanh toán' && sale.due > 0) continue;
      add(
        sale.date,
        'Sổ bán hàng',
        sale.id,
        sale.customer,
        sale.description,
        sale.amount,
        sale.due > 0 ? 'Còn nợ' : 'Đã thanh toán',
      );
    }
    if (paymentFilter == 'Tất cả trạng thái') {
      final payment = accountingPaymentRows(data);
      for (final row in payment.skip(1)) {
        if (row.length < 8) continue;
        add(
          _accString(row[2]),
          'Sổ thu chi',
            _accString(row[1]),
          _accString(row[3]),
            row[9] == 'salePayment' || row[9] == 'saleRefund'
                ? '${_accInt(row[4]) < 0 ? 'Hoàn tiền' : 'Thu'} ${_bookDocumentCode('HD', row[0])}'
                : _accString(row[7]),
          row[4],
          _accString(row[5]) == 'Có'
              ? 'Đã hủy'
              : (_accInt(row[4]) < 0 ? 'Đã chi' : 'Đã thu'),
        );
      }
      for (final p in data.products) {
        for (final l in p.lots) {
          add(
            _accDate(l['date']),
            'Sổ nhập hàng',
            _accString(l['id']),
            p.name,
            'Nhập lô · ${p.code}',
            _accInt(l['area']) / 10000,
            'Số lượng ${p.unit}',
          );
        }
      }
      for (final m in data.stockMoves) {
        add(
          _accDate(m['at']),
          'Biến động kho',
          _accString(m['reference'] ?? m['id']),
          _accString(m['product']),
          _accString(m['type']),
          _accInt(m['area']) / 10000,
          'Số lượng gốc',
        );
      }
    }
    entries.sort((a, b) => _accString(b[0]).compareTo(_accString(a[0])));
    return [
      [
        'Ngày',
        'Loại sổ',
        'Mã',
        'Khách / hàng hóa',
        'Nội dung',
        'Giá trị / số lượng',
        'Trạng thái',
      ],
      ...entries,
    ];
  }

  int _debtBalance(List<List<Object?>> rows, String kind) => rows.skip(1)
      .where((row) => row[8] == kind && _accInt(row[5]) > 0)
      .fold(0, (total, row) => total + _accInt(row[5]));

  List<List<Object?>> _debtRows(ShopData data) {
    final rows = _filteredRows(accountingDebtRows(data));
    return [rows.first, ...rows.skip(1).where((row) => debtKind == 'Tất cả' || row[8] == debtKind)];
  }

  List<List<Object?>> _filteredRows(
    List<List<Object?>> rows, {
    int? dateColumn,
  }) {
    if (rows.isEmpty) return rows;
    final search = keyword.trim().toLowerCase();
    return [
      rows.first,
      for (final row in rows.skip(1))
        if ((dateColumn == null ||
                (dateColumn < row.length &&
                    _inPeriod(_accString(row[dateColumn])))) &&
            (search.isEmpty ||
                row.join(' ').toLowerCase().contains(search) ||
                Iterable<int>.generate(rows.first.length)
                    .any((i) {
                      final display = ledgerDisplayValue(rows.first, row, i);
                      if (display.toLowerCase().contains(search)) return true;
                      final match = RegExp(r'^(?:BH|HS)-([A-Z]+)-[0-9]{12}$').firstMatch(display);
                      return match != null && i < row.length &&
                          (_legacyBookDocumentCode(match.group(1)!, row[i]).toLowerCase().contains(search) ||
                           (match.group(1) == 'LO' && _legacyBookDocumentCode('PN', row[i]).toLowerCase().contains(search)));
                    })))
          row,
    ];
  }

  Future<void> _editNote(
    String key, {
    String? lotLabel,
    bool allowTemporary = true,
  }) async {
    final existing = drafts[key];
    final controller = Get.find<ShopController>();
    final matches = _accSales(controller.data).where((r) => r.id == key);
    final sale = matches.isEmpty ? null : matches.first;
    final isLot = lotLabel != null;
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    final referenceCtrl = TextEditingController(
      text: existing?.reference ?? '',
    );
    const reasons = <String>[
      'Thanh toán / công nợ',
      'Thông tin cần sửa',
      'Hủy / trả hàng cần xử lý',
      'Chứng từ trùng cần kiểm tra',
      'Khác',
    ];
    var reason = reasons.contains(existing?.reason)
        ? existing!.reason
        : reasons.first;
    var agreed = false;
    var marked = isLot
        ? _temporaryLots.contains(key)
        : _temporarilyExcluded.contains(key);
    try {
      await safeDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: Text('Điều chỉnh · ${lotLabel ?? (sale == null ? tab : _bookDocumentCode('HD', sale.id))}'),
            content: SizedBox(
              width: 450,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (sale != null) ...[
                      Text('Tổng đơn: ${money(sale.amount)}'),
                      Text('Đã thu: ${money(sale.collected)}'),
                      Text('Còn nợ: ${money(sale.due)}'),
                      const SizedBox(height: 12),
                    ],
                    if (isLot) ...[
                      Text('Lô nhập: $lotLabel'),
                      const SizedBox(height: 12),
                    ],
                    DropdownButtonFormField<String>(
                      initialValue: reason,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Lý do'),
                      items: reasons
                          .map(
                            (r) => DropdownMenuItem(value: r, child: Text(r)),
                          )
                          .toList(),
                      onChanged: (v) => update(() => reason = v ?? reason),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Ghi chú'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: referenceCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Mã chứng từ (nếu có)',
                      ),
                    ),
                    if (allowTemporary)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: marked,
                        title: const Text('Gạch tạm trong bản xem thử'),
                        subtitle: const Text(
                          'Có thể khôi phục; không xóa dữ liệu gốc.',
                        ),
                        onChanged: (v) => update(() => marked = v ?? marked),
                      ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: agreed,
                      title: const Text('Đồng ý lưu thay đổi'),
                      onChanged: (v) => update(() => agreed = v ?? false),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (existing != null)
                TextButton(
                  onPressed: agreed
                      ? () async {
                          setState(() => drafts.remove(key));
                          await _save();
                          if (ctx.mounted) Navigator.pop(ctx);
                        }
                      : null,
                  child: const Text('Xóa ghi chú'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: agreed
                    ? () async {
                        setState(() {
                          if (allowTemporary) {
                            if (isLot) {
                              if (marked) {
                                _temporaryLots.add(key);
                              } else {
                                _temporaryLots.remove(key);
                              }
                            } else {
                              if (marked) {
                                _temporarilyExcluded.add(key);
                              } else {
                                _temporarilyExcluded.remove(key);
                              }
                            }
                          }
                          drafts[key] = _AccDraft(
                            key,
                            reason,
                            noteCtrl.text.trim(),
                            _accString(controller.actor?.id ?? 'Người dùng'),
                            DateTime.now().toIso8601String(),
                            referenceCtrl.text.trim(),
                            false,
                          );
                        });
                        await _save();
                        if (ctx.mounted) Navigator.pop(ctx);
                      }
                    : null,
                child: const Text('Lưu thay đổi'),
              ),
            ],
          ),
        ),
      );
    } finally {
      noteCtrl.dispose();
      referenceCtrl.dispose();
    }
  }

  Future<void> _export(ShopController c) async {
    if (exporting) return;
    setState(() => exporting = true);
    try {
      final workbook = Excel.createExcel();
      void sheet(String title, List<List<Object?>> data) =>
          appendAccountingSheet(workbook, title, data);

      final sales = _accSales(c.data).where(_matches).toList();
      final salesRows = <List<Object?>>[
        [
          'Ngày bán',
          'Mã đơn',
          'Mã hiển thị',
          'Khách hàng',
          'Sản phẩm',
          'Tổng tiền bán',
          'Đã thu',
          'Còn nợ',
          'Trạng thái xem thử',
          'Ghi chú',
        ],
        for (final r in sales)
          [
            r.date,
            r.id,
            _bookDocumentCode('HD', r.id),
            r.customer,
            r.description,
            r.amount,
            r.collected,
            r.due,
            _temporarilyExcluded.contains(r.id) ? 'Gạch tạm' : 'Giữ',
            drafts[r.id]?.note ?? '',
          ],
      ];
      final salesSum = sales.fold<int>(0, (a, r) => a + r.amount);
      final receivedSum = sales.fold<int>(0, (a, r) => a + r.collected);
      final markedSum = sales
          .where((r) => _temporarilyExcluded.contains(r.id))
          .fold<int>(0, (a, r) => a + r.amount);
      final overview = _overviewRows(c.data);
      final purchaseSource = _filteredRows(accountingPurchaseRows(c.data), dateColumn: 2);
      final purchases = <List<Object?>>[
        [...purchaseSource.first, 'Xem thử', 'Ghi chú'],
        for (final row in purchaseSource.skip(1))
          [
            ...row,
            _temporaryLots.contains(_lotKey(row)) ? 'Gạch tạm' : 'Giữ',
            drafts[_lotKey(row)]?.note ?? '',
          ],
      ];
      final receipts = _filteredRows(accountingPaymentRows(c.data), dateColumn: 2);
      final debts = _debtRows(c.data);
      final stock = _filteredRows(_accStockRows(c.data));
      final stockMoves = _filteredRows(_accMovesRows(c.data), dateColumn: 0);
      final purchaseSummary = _accPurchaseSummary(c.data, _inPeriod);
      final meta = <List<Object?>>[
        ['VLXD ${StoreProfile.current.name}', 'SỔ QUẢN LÝ KINH DOANH'],
        ['Kỳ xem', period],
        ['Ngày đang chọn', DateFormat('dd/MM/yyyy').format(month)],
        ['Tìm kiếm', keyword],
        ['Loại sổ', overviewType],
        ['Trạng thái thanh toán', paymentFilter],
        ['Số hóa đơn đang lọc', sales.length],
        ['Tổng tiền bán hàng (gốc)', salesSum],
        [
          'Tổng tiền nhập hàng (phần tính được)',
          purchaseSummary.amount ?? 'Chưa đủ dữ liệu',
        ],
        ['Mức độ tin cậy tiền nhập', purchaseSummary.status],
        [
          'Số lô đã tính / tổng số lô',
          '${purchaseSummary.completeLots}/${purchaseSummary.lotCount}',
        ],
        [
          'Tổng giá trị bán và nhập trong kỳ (phần tính được)',
          purchaseSummary.amount == null
              ? 'Chưa đủ dữ liệu'
              : _accSales(c.data).where((r) => _inPeriod(r.date)).fold<int>(0, (total, r) => total + r.amount) + purchaseSummary.amount!,
        ],
        ['Đã thu theo các hóa đơn đang lọc', receivedSum],
        ['Còn nợ theo các hóa đơn đang lọc', salesSum - receivedSum],
        [
          'Hóa đơn gạch tạm khi xem thử',
          sales.where((r) => _temporarilyExcluded.contains(r.id)).length,
        ],
        ['Giá trị đánh dấu tạm', markedSum],
        ['Tổng xem thử nội bộ', salesSum - markedSum],
        ['Lưu ý', 'Gạch tạm chỉ là thao tác xem thử; không sửa chứng từ gốc.'],
        [
          'Lưu ý',
          'Tổng giá trị bán và nhập là chỉ tiêu quản trị, không phải doanh thu tính thuế.',
        ],
        [
          'Lưu ý',
          'Một số lô cũ được tạm tính từ tồn còn lại và lượng đã bán; phải đối chiếu chứng từ trước khi dùng cho báo cáo chính thức.',
        ],
      ];
      if (tab == 'Tổng hợp' || tab == 'Chi phí & quỹ' || tab == 'Sổ thu chi') {
        final term = ShopData.normalizeProductText(keyword);
        sheet('Chung_tu_quan_tri', [['Mã','Mã hiển thị','Loại','Liên kết','Nội dung','Ngày','Tiền','Phương thức','Ghi chú'], for(final r in c.data.businessEntries) if(_inPeriod('${r['date']}') && (tab != 'Chi phí & quỹ' || term.isEmpty || _cashEntryMatches(r, term))) [r['id'],_businessVoucherCode(r),BusinessLedger.kinds[r['kind']],r['ref'],r['label'],r['date'],r['amount'],r['method'],r['note']]]);
      }
    if (tab == 'Tổng hợp' || tab == 'Kết quả kinh doanh') {
        final report = _review(c.data);
        sheet('Ket_qua', [...report.rows, ['Lưu ý'], for (final warning in report.warnings) [warning]]);
        sheet('Ton_90_ngay', report.slowLots);
        sheet('Lai_gop_hang', _marginRows(c.data));
      }
      if (tab == 'Tổng hợp') {
        sheet('Tong_hop', meta);
        sheet('Giao_dich', overview);
        sheet('So_ban_hang', salesRows);
        sheet('So_nhap_hang', purchases);
        sheet('Thu_chi', receipts);
        sheet('Cong_no', debts);
        sheet('Ton_kho', stock);
        sheet('Bien_dong_kho', stockMoves);
      } else if (tab == 'Sổ bán hàng') {
        sheet('So_ban_hang', salesRows);
      } else if (tab == 'Sổ nhập hàng') {
        sheet('So_nhap_hang', purchases);
      } else if (tab == 'Sổ thu chi') {
        sheet('Thu_chi', receipts);
      } else if (tab == 'Công nợ') {
        sheet('Cong_no', debts);
        sheet('Tong_hop_cong_no', [
          ['Loại công nợ', debtKind], ['Tìm kiếm', keyword],
          if (debtKind != 'Phải trả') ['Còn phải thu', _debtBalance(debts, 'Phải thu')],
          if (debtKind != 'Phải thu') ['Còn phải trả', _debtBalance(debts, 'Phải trả')],
        ]);
      } else if (tab == 'Tồn kho') {
        sheet('Ton_kho', stock);
      }
      sheet('Ghi_chu', [
        ['Mã tham chiếu', 'Lý do', 'Ghi chú', 'Người viết', 'Thời gian'],
        for (final n in drafts.values)
          [n.key, n.reason, n.note, n.author, n.created],
      ]);
      final bytes = workbook.encode();
      if (bytes == null) throw StateError('Không tạo được file Excel.');
      final fileName =
          'VLXD_${tab.replaceAll(' ', '_')}_'
          '${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';
      final location = await getSaveLocation(
        suggestedName: fileName,
        acceptedTypeGroups: [
          const XTypeGroup(label: 'Excel', extensions: ['xlsx']),
        ],
      );
      if (location == null) return;
      await XFile.fromData(
        Uint8List.fromList(bytes),
        name: fileName,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      ).saveTo(location.path);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Đã xuất Excel: $tab')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Chưa xuất được Excel: $e')));
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Widget _summaryCard(
    String label,
    String value,
    IconData icon,
    Color tint, {
    bool primary = false,
    Color? valueColor,
  }) => Container(
    key: ValueKey('ledger-kpi-$label'),
    width: double.infinity,
    constraints: const BoxConstraints(minHeight: 78),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    decoration: BoxDecoration(
      color: tint,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: primary ? const Color(0xFF83B5FA) : const Color(0xFFDCE7F5),
        width: primary ? 1.5 : 1,
      ),
      boxShadow: primary
          ? const [
              BoxShadow(
                color: Color(0x160066CC),
                blurRadius: 12,
                offset: Offset(0, 3),
              ),
            ]
          : null,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: blue, size: primary ? 22 : 19),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: primary ? 15 : 14,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: primary ? 18 : 16,
            fontWeight: FontWeight.w800,
            color: valueColor ?? ink,
          ),
        ),
      ],
    ),
  );

  Widget _summaryGrid(List<Widget> cards, {Key? key}) => LayoutBuilder(
    key: key,
    builder: (context, constraints) {
      const spacing = 10.0;
      final available = constraints.maxWidth;
      final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
      final minimum = (available < 600 ? 170.0 : 190.0) * scale;
      final capacity = math.max(1, ((available + spacing) / (minimum + spacing)).floor());
      final columns = math.min(cards.length, capacity);
      final rowCount = (cards.length + columns - 1) ~/ columns;
      // Balance rows (e.g. 5 = 3 + 2), never leave a narrow orphan tile.
      final rowSize = (cards.length + rowCount - 1) ~/ rowCount;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < cards.length; i += rowSize) ...[
            if (i > 0) const SizedBox(height: spacing),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < math.min(i + rowSize, cards.length); j++) ...[
                    if (j > i) const SizedBox(width: spacing),
                    Expanded(child: cards[j]),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );

  void _toggleTemporary(String id) {
    setState(() {
      if (!_temporarilyExcluded.add(id)) {
        _temporarilyExcluded.remove(id);
      }
    });
  }

  Widget _pager(int itemCount) {
    final pageCount = itemCount == 0
        ? 1
        : (itemCount + _pageSize - 1) ~/ _pageSize;
    final current = _page.clamp(0, pageCount - 1).toInt();
    if (pageCount <= 1) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          '$itemCount dòng',
          style: const TextStyle(color: Color(0xFF61758D)),
        ),
      );
    }
    final first = (current - 2)
        .clamp(0, (pageCount - 5).clamp(0, pageCount))
        .toInt();
    final last = (first + 5).clamp(0, pageCount).toInt();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '$itemCount dòng · Trang ${current + 1}/$pageCount',
            style: const TextStyle(fontSize: 14, color: Color(0xFF435C78)),
          ),
          IconButton(
            tooltip: 'Trang trước',
            onPressed: current == 0
                ? null
                : () => setState(() => _page = current - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          for (var i = first; i < last; i++)
            SizedBox(
              width: 42,
              child: i == current
                  ? FilledButton(
                      style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () {},
                      child: Text('${i + 1}'),
                    )
                  : OutlinedButton(
                      style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () => setState(() => _page = i),
                      child: Text('${i + 1}'),
                    ),
            ),
          IconButton(
            tooltip: 'Trang sau',
            onPressed: current >= pageCount - 1
                ? null
                : () => setState(() => _page = current + 1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  int _rowCount(ShopController c, List<_AccLine> sales) {
    switch (tab) {
      case 'Tổng hợp':
        return _overviewRows(c.data).length - 1;
      case 'Sổ bán hàng':
        return sales.length;
      case 'Sổ nhập hàng':
        return _filteredRows(accountingPurchaseRows(c.data), dateColumn: 2).length - 1;
      case 'Sổ thu chi':
        return _filteredRows(accountingPaymentRows(c.data), dateColumn: 2).length - 1;
      case 'Công nợ':
        return _debtRows(c.data).length - 1;
      case 'Tồn kho':
        return _filteredRows(_accStockRows(c.data)).length - 1;
      default:
        return 0;
    }
  }

  Widget _listTable(List<_AccLine> sales) {
    if (sales.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: Text('Chưa có hóa đơn phù hợp bộ lọc.')),
      );
    }
    final start = _page * _pageSize;
    final pageRows = sales.skip(start).take(_pageSize).toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_ledgerWidth(context, constraints.maxWidth) < 780) {
          return Column(
            children: [
              for (final r in pageRows)
                Builder(
                  builder: (context) {
                    final marked = _temporarilyExcluded.contains(r.id);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(
                          '${_bookDocumentCode('HD', r.id)} · ${money(r.amount)}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            decoration: marked
                                ? TextDecoration.lineThrough
                                : null,
                            decorationColor: Colors.red,
                            decorationThickness: 2.4,
                          ),
                        ),
                        subtitle: Text(
                          '${_accDateDisplay(r.date)} · ${r.customer}\n'
                          'Đã thu: ${money(r.collected)} · Còn nợ: ${money(r.due)}',
                          style: TextStyle(
                            fontSize: 14,
                            decoration: marked
                                ? TextDecoration.lineThrough
                                : null,
                            decorationColor: Colors.red,
                            decorationThickness: 2.4,
                          ),
                        ),
                        isThreeLine: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Điều chỉnh',
                              onPressed: () => _editNote(r.id),
                              icon: const Icon(
                                Icons.edit_note_outlined,
                                color: blue,
                              ),
                            ),
                            IconButton(
                              tooltip: marked ? 'Khôi phục' : 'Gạch tạm',
                              onPressed: () => _toggleTemporary(r.id),
                              icon: Icon(
                                marked
                                    ? Icons.add_circle_outline
                                    : Icons.remove_circle_outline,
                                color: marked ? Colors.green : Colors.red,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          );
        }
        return _bookTable(
          headers: const ['Ngày bán', 'Mã đơn', 'Khách hàng', 'Tiền bán', 'Đã thu', 'Còn nợ', 'Ghi chú', 'Tạm loại'],
          weights: const [1, 1.15, 1.6, 1.15, 1.15, 1.15],
          actionWidths: const {6: 64, 7: 64},
          rows: [for (final r in pageRows) [
            for (final value in [_accDateDisplay(r.date), _bookDocumentCode('HD', r.id),
                r.customer, money(r.amount), money(r.collected), money(r.due)])
              Text(value, style: _temporarilyExcluded.contains(r.id) ? const TextStyle(
                decoration: TextDecoration.lineThrough, color: Color(0xFFAD5555)) : null),
            IconButton(tooltip: 'Ghi chú / Điều chỉnh', onPressed: () => _editNote(r.id),
              icon: Icon(drafts.containsKey(r.id) ? Icons.sticky_note_2_outlined : Icons.edit_note_outlined, color: blue)),
            IconButton(tooltip: _temporarilyExcluded.contains(r.id) ? 'Khôi phục' : 'Gạch tạm',
              onPressed: () => _toggleTemporary(r.id), icon: Icon(_temporarilyExcluded.contains(r.id)
                ? Icons.add_circle_outline : Icons.remove_circle_outline,
                color: _temporarilyExcluded.contains(r.id) ? Colors.green : Colors.red)),
          ]],
        );
      },
    );
  }

  Widget _previewTotals(List<_AccLine> sales) {
    final original = sales.fold<int>(0, (a, r) => a + r.amount);
    final temporarilyMarked = sales
        .where((r) => _temporarilyExcluded.contains(r.id))
        .fold<int>(0, (a, r) => a + r.amount);
    final count = sales
        .where((r) => _temporarilyExcluded.contains(r.id))
        .length;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _ledgerBlue,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFDCE7F5)),
      ),
      child: Wrap(
        spacing: 22,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Tổng tiền bán gốc: ${money(original)}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text('Đánh dấu tạm ($count): ${money(temporarilyMarked)}'),
          Text(
            'Tổng bản xem thử: ${money(original - temporarilyMarked)}',
            style: const TextStyle(fontWeight: FontWeight.w800, color: blue),
          ),
          if (count > 0)
            TextButton.icon(
              onPressed: () => setState(() => _temporarilyExcluded.clear()),
              icon: const Icon(Icons.restore),
              label: const Text('Bỏ tất cả dấu gạch'),
            ),
        ],
      ),
    );
  }

  // Full-width overview: wrap long description instead of stretching the page.
  Widget _overviewTable(List<List<Object?>> rows) => LayoutBuilder(
    builder: (context, constraints) {
      if (rows.length < 2) {
        return const Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: Text('Chưa có giao dịch phù hợp.')),
        );
      }
      final page = _page.clamp(0, (rows.length - 2) ~/ _pageSize).toInt();
      final visible = rows.skip(1 + page * _pageSize).take(_pageSize);
      if (_ledgerWidth(context, constraints.maxWidth) < 680) return Column(children: [for (final row in visible) Card(margin: const EdgeInsets.only(bottom: 8), child: ListTile(title: Text('${row[1]} · ${ledgerDisplayValue(rows.first, row, 2)}'), subtitle: Text('${ledgerDisplayValue(rows.first, row, 0)} · ${row[4]}'), trailing: IconButton(tooltip: 'Chi tiết', icon: const Icon(Icons.info_outline), onPressed: () => _showLedgerDetail(rows.first, row))))]);
      return _bookTable(headers: rows.first.map(_accString).toList(),
        weights: const [1.05, 1.2, 1.2, 1.45, 2.8, 1.4, 1.15],
        rows: [for (final row in visible) [for (var i = 0; i < 7; i++)
          Tooltip(message: _accString(row[i]), child: Text(ledgerDisplayValue(rows.first, row, i))) ]]);
    },
  );

  Future<void> _showLedgerDetail(List<Object?> columns, List<Object?> row) async {
      await safeDialog<void>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Chi tiết chứng từ'),
        content: SizedBox(width: 460, child: SingleChildScrollView(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (var i = 0; i < columns.length; i++) Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_accString(columns[i]), style: const TextStyle(fontSize: 12, color: Color(0xFF61758D))),
              SelectableText(ledgerDisplayValue(columns, row, i)),
              if (_accString(columns[i]).startsWith('Mã') || columns[i] == 'Người thu') SelectableText('${row[i]}', style: const TextStyle(fontSize: 11, color: Color(0xFF61758D))),
            ]),
          )],
        ))),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng'))],
      ));
  }

  Widget _mobileLedger(List<Object?> columns, List<List<Object?>> rows, String ledger) => Column(
    children: [for (final row in rows) Card(margin: const EdgeInsets.only(bottom: 8), child: Padding(padding: const EdgeInsets.all(10), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final i in (ledger == 'Sổ thu chi' ? [0, 1, 2, 3, 4, 5, 6] : ledger == 'Công nợ' ? [8, 0, 1, 3, 4, 9, 10, 13, 5, 11] : [0, 1, 2, 3, 5]))
          if (i < row.length && row[i] != null) Text('${_accString(columns[i])}: ${ledgerDisplayValue(columns, row, i)}'),
        Wrap(children: [
          IconButton(tooltip: 'Chi tiết', onPressed: () => _showLedgerDetail(columns, row), icon: const Icon(Icons.info_outline)),
          IconButton(tooltip: 'Điều chỉnh', onPressed: () => _editNote(_ledgerRowKey(ledger, row), allowTemporary: false), icon: const Icon(Icons.edit_note_outlined)),
        ]),
      ],
    )))],
  );

  Widget _purchaseRows(List<Object?> columns, List<List<Object?>> rows, double width) {
    Widget actions(List<Object?> row) => PopupMenuButton<String>(
      tooltip: 'Thao tác lô',
      icon: const Icon(Icons.more_vert),
      onSelected: (v) {
        if (v == 'detail') { _showLedgerDetail(columns, row); }
        if (v == 'note') {
          _editNote(_lotKey(row), lotLabel: '${row[0]} · ${ledgerDisplayValue(columns, row, 1)}');
        }
        if (v == 'mark') setState(() { final key = _lotKey(row); if (!_temporaryLots.add(key)) _temporaryLots.remove(key); });
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'detail', child: Text('Chi tiết đầy đủ')),
        const PopupMenuItem(value: 'note', child: Text('Ghi chú / Điều chỉnh')),
        PopupMenuItem(value: 'mark', child: Text(_temporaryLots.contains(_lotKey(row)) ? 'Khôi phục' : 'Gạch tạm')),
      ],
    );
    String value(List<Object?> row, int i) {
      if ((i == 7 || i == 8) && _accString(row[i]).isEmpty) return 'Chưa rõ';
      return ledgerDisplayValue(columns, row, i);
    }
    Widget cell(List<Object?> row, int i) => Text(value(row, i),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 13, fontWeight: i == 1 ? FontWeight.w600 : null, decoration: _temporaryLots.contains(_lotKey(row)) ? TextDecoration.lineThrough : null));
    if (width < 760) {
      return Column(children: [for (final row in rows)
      Card(margin: const EdgeInsets.only(bottom: 8), child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 4, 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: cell(row, 0)), actions(row)]),
        cell(row, 1), Text('${_accDateDisplay(_accString(row[2]))} · ${row[3]}', style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 5),
        Wrap(spacing: 16, runSpacing: 5, children: [Text('SL nhập: ${value(row, 7)}'), Text('Giá: ${value(row, 6)}'), Text('Tiền nhập: ${value(row, 8)}', style: const TextStyle(fontWeight: FontWeight.w700))]),
        Text(value(row, 9), style: const TextStyle(fontSize: 12)),
        Text(_purchaseSupplier(row), style: const TextStyle(fontSize: 12)),
      ]))),
      ]);
    }
    const indices = [0, 1, 2, 7, 6, 8, 11];
    const labels = ['Mã hàng', 'Mã lô', 'Ngày nhập', 'SL nhập', 'Giá nhập', 'Tiền nhập', 'Nhà cung cấp'];
    return _bookTable(headers: [...labels, 'Thao tác'],
      weights: const [1, 1.1, 1, .8, 1, 1.2, 1.4], actionWidths: const {7: 64},
      rows: [for (final row in rows) [for (final i in indices)
        InkWell(onTap: () => _showLedgerDetail(columns, row),
          child: i == 11 ? Text(_purchaseSupplier(row)) : cell(row, i)), actions(row)]]);

  }

  String _purchaseSupplier(List<Object?> row) => [
    if (row[10] != null) row[10],
    if (row[11] != null) row[11],
    if (row[13] != 'Đã liên kết') row[13],
  ].join(' · ');

  DateTimeRange _reviewRange() {
    final y = month.year, m = month.month;
    final start = switch (period) { 'Ngày' => month, 'Năm' => DateTime(y), 'Quý' => DateTime(y, ((m - 1) ~/ 3) * 3 + 1), 'Tất cả' => DateTime(1900), _ => DateTime(y, m) };
    final end = switch (period) { 'Ngày' => month, 'Năm' => DateTime(y, 12, 31), 'Quý' => DateTime(y, ((m - 1) ~/ 3) * 3 + 4, 0), 'Tất cả' => DateTime(9999, 12, 31), _ => DateTime(y, m + 1, 0) };
    return DateTimeRange(start: start, end: end);
  }

  BusinessReview _review(ShopData data) {
    final range = _reviewRange();
    return BusinessReview.calculate(data, range.start, range.end);
  }

  List<List<Object?>> _marginRows(ShopData d) {
    final y=month.year,m=month.month;
    final start=switch(period){'Ngày'=>month,'Năm'=>DateTime(y),'Quý'=>DateTime(y,((m-1)~/3)*3+1),'Tất cả'=>DateTime(1900),_=>DateTime(y,m)};
    final end=switch(period){'Ngày'=>month,'Năm'=>DateTime(y,12,31),'Quý'=>DateTime(y,((m-1)~/3)*3+4,0),'Tất cả'=>DateTime(9999,12,31),_=>DateTime(y,m+1,0)};
    return BusinessLedger.marginRanking(d,DateFormat('yyyy-MM-dd').format(start),DateFormat('yyyy-MM-dd').format(end));
  }

  Widget _businessReview(ShopData data) {
    final report = _review(data);
    final amounts = {for (final row in report.rows.skip(1)) row.first: row[1] as int?};
    final costs = <String, int?>{
      'Lương trong kỳ': amounts['Lương theo kỳ'],
      'Giao hàng': amounts['Chi phí chuyến đã hoàn tất'],
      'Vận hành': amounts['Chi phí vận hành đã ghi'],
      'Hao hụt hàng hóa': amounts['Hao hụt đã ghi'],
    };
    final totalCost = costs.containsValue(null)
        ? null : costs.values.whereType<int>().fold<int>(0, (a, b) => a + b);
    final revenue = amounts['Tiền bán (đơn hiện còn Đã bán)'];
    final gross = amounts['Chênh lệch bán - vốn'];
    final profit = amounts['Kết quả tạm tính (trước thuế)'];
    final ranking = _marginRows(data).skip(1).toList();

    final rows = <List<Widget>>[];
    final totals = <int>{};
    void line(String label, int? value, {bool deduct = false, bool showPlus = false,
        bool total = false, bool detail = false, String? subtitle, VoidCallback? toggle}) {
      final signed = value == null ? null : deduct ? -value : value;
      final amount = signed == null ? 'Cần đối chiếu'
          : '${showPlus && signed > 0 ? '+' : ''}${money(signed)}';
      final weight = total || toggle != null ? FontWeight.w700 : FontWeight.w400;
      final caption = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, textAlign: TextAlign.center, style: TextStyle(
            fontWeight: weight, color: detail ? VlxdPalette.secondary : null)),
          if (subtitle != null) Text(subtitle, textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: VlxdPalette.secondary)),
        ],
      );
      if (total) totals.add(rows.length);
      rows.add([
        if (toggle == null) caption else Semantics(
          button: true,
          expanded: showReviewCosts,
          child: InkWell(
            onTap: toggle,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(child: caption),
              const SizedBox(width: 4),
              Icon(showReviewCosts ? Icons.expand_less : Icons.expand_more, size: 18),
            ]),
          ),
        ),
        Text(amount, textAlign: TextAlign.center, style: TextStyle(
          fontWeight: weight, color: signed == null ? VlxdPalette.warning
              : signed < 0 ? VlxdPalette.danger : ink)),
      ]);
    }

    line('Doanh thu đơn đã bán', revenue, showPlus: true);
    line('Giá vốn hàng bán', amounts['Giá vốn đã xác định'], deduct: true, showPlus: true);
    line('Lãi gộp', gross, total: true, subtitle: revenue != null && revenue > 0 && gross != null
        ? 'Biên lãi gộp ${NumberFormat('0.##', 'vi').format(gross * 100 / revenue)}%' : null);
    line('Tổng chi phí sau giá vốn', totalCost, deduct: true, showPlus: true,
        toggle: () => setState(() => showReviewCosts = !showReviewCosts));
    if (showReviewCosts) {
      for (final cost in costs.entries) {
        line(cost.key, cost.value, deduct: true, showPlus: true, detail: true);
      }
    }
    if (amounts.containsKey('Thu khác đã ghi')) {
      line('Thu khác', amounts['Thu khác đã ghi'], showPlus: true);
    }
    line('Lãi / lỗ tạm tính trước thuế', profit, total: true);
    // The salary drill-down is a separate view, not an additional expense.
    final resultRows = List<List<Widget>>.of(rows);
    final resultTotals = Set<int>.of(totals);
    rows.clear();
    totals.clear();
    line('Đã ứng / trả', amounts['Đã ứng/trả của các kỳ lương (không theo ngày chi)']);
    line('Còn phải trả', amounts['Lương còn phải trả']);
    final salaryRows = List<List<Widget>>.of(rows);

    String display(int? value) => value == null ? 'Cần đối chiếu' : money(value);
    Color resultColor(int? value) => value == null ? VlxdPalette.warning
        : value < 0 ? VlxdPalette.danger : VlxdPalette.success;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        hint('Số liệu quản trị theo kỳ đã chọn, chưa tính thuế. Không dùng bộ lọc từ khóa.'),
        const SizedBox(height: 10),
        _summaryGrid([
          _summaryCard('Tiền bán còn hiệu lực', display(revenue), Icons.shopping_cart_outlined,
              const Color(0xFFE9F3FF), valueColor: blue),
          _summaryCard('Giá vốn hàng đã bán', display(amounts['Giá vốn đã xác định']), Icons.inventory_2_outlined,
              const Color(0xFFFFF2E4), valueColor: VlxdPalette.warning),
          _summaryCard('Lợi nhuận gộp', display(gross), Icons.trending_up,
              const Color(0xFFE7F8EF), valueColor: resultColor(gross)),
          _summaryCard('Chi phí đã ghi nhận', display(totalCost), Icons.payments_outlined,
              const Color(0xFFFFEFF0), valueColor: VlxdPalette.danger),
          _summaryCard('Lãi / lỗ trước thuế (tạm tính)', display(profit), Icons.analytics_outlined,
              const Color(0xFFDCEEFF), primary: true, valueColor: resultColor(profit)),
        ], key: const ValueKey('ledger-review-kpis')),
        const SizedBox(height: 16),
        const Text('Chi tiết tính lợi nhuận', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        _bookTable(
          key: const ValueKey('ledger-review-main-table'),
          headers: const ['Khoản mục', 'Số tiền'],
          weights: const [1.6, 1],
          rows: resultRows,
          totals: resultTotals,
        ),
        const SizedBox(height: 8),
        if (report.warnings.isNotEmpty) ExpansionTile(
          key: ValueKey(profit == null), tilePadding: EdgeInsets.zero, initiallyExpanded: profit == null,
          title: Text(profit == null ? 'Số liệu cần đối chiếu' : 'Lưu ý về số liệu'),
          children: [for (final warning in report.warnings)
            Align(alignment: Alignment.centerLeft, child: Padding(
              padding: const EdgeInsets.only(bottom: 6), child: hint(warning)))],
        ),
        ExpansionTile(tilePadding: EdgeInsets.zero, title: const Text('Thanh toán theo kỳ lương'),
          children: [
            _bookTable(headers: const ['Khoản mục', 'Số tiền'],
                weights: const [1.6, 1], rows: salaryRows),
          ]),
        ExpansionTile(tilePadding: EdgeInsets.zero, title: const Text('Lãi gộp theo hàng'),
          children: [
            if (ranking.isEmpty) hint('Chưa có hàng bán trong kỳ.') else ...[
              hint('Lãi gộp theo hàng chưa gồm phí giao.'),
              _bookTable(headers: const ['Hàng hóa', 'Lãi gộp'], weights: const [1.5, 1],
                rows: [for (final row in ranking.take(20))
                  [Text('${row[0]}'), Text(row[3] is int ? money(row[3] as int) : 'Thiếu giá vốn')]]),
              if (ranking.length > 20) hint('Xem toàn bộ trong Excel.'),
            ],
          ]),
        ExpansionTile(tilePadding: EdgeInsets.zero,
          title: Text('Lô tồn từ 90 ngày (${report.slowLots.length - 1})'),
          children: [
            if (report.slowLots.length == 1) hint('Chưa có lô tồn từ 90 ngày.') else
              _bookTable(headers: const ['Hàng / lô', 'Số ngày', 'Tồn'], weights: const [1.6, .8, 1],
                rows: [for (final row in report.slowLots.skip(1).take(20)) [
                  Text("${row[0]} · ${readableDocumentCode('LO', row[1])}"), Text('${row[2]}'),
                  Text("${NumberFormat('#,##0.####', 'vi').format(row[3])} ${row[4]}"),
                ]]),
            if (report.slowLots.length > 21) hint('Xem toàn bộ trong Excel.'),
          ]),
      ]);
  }

  Widget _ledgerTable(
    List<List<Object?>> rows, {
    bool purchases = false,
    String? ledgerName,
  }) => LayoutBuilder(
    builder: (ctx, layout) {
      if (rows.length < 2) {
        return const Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: Text('Chưa có dữ liệu trong sổ này.')),
        );
      }
      final columns = rows.first;
      final page = _page.clamp(0, (rows.length - 2) ~/ _pageSize).toInt();
      final visible = rows.skip(1 + page * _pageSize).take(_pageSize).toList();
      if (purchases) return _purchaseRows(columns, visible, _ledgerWidth(ctx, layout.maxWidth));
      if (ledgerName == 'Sổ thu chi') {
        return PaymentLedgerTable(
          columns: columns,
          rows: visible,
          onDetail: (row) => _showLedgerDetail(columns, row),
          onAdjust: (row) => _editNote(_ledgerRowKey('Sổ thu chi', row), allowTemporary: false),
          hasDraft: (row) => drafts.containsKey(_ledgerRowKey('Sổ thu chi', row)),
        );
      }
      if (_ledgerWidth(ctx, layout.maxWidth) < 680) return _mobileLedger(columns, visible, ledgerName ?? tab);
      final indices = ledgerName == 'Công nợ'
          ? [8, 0, 1, 3, 4, 9, 10, 13, 5]
          : List<int>.generate(columns.length, (index) => index);
      final debt = ledgerName == 'Công nợ';
      return _bookTable(
        headers: [for (final i in indices) _accString(columns[i]), 'Điều chỉnh'],
        weights: debt ? const [1, 1, 1.55, 1, 1, 1, 1, 1.2, 1]
            : const [1, 1.8, .7, .8, .8, 1, 1.3, 1],
        actionWidths: {indices.length: 70},
        rows: [for (final row in visible) [
          for (final i in indices)
            InkWell(onTap: debt ? () => _showLedgerDetail(columns, row) : null,
              child: Text(ledgerDisplayValue(columns, row, i))),
          IconButton(tooltip: 'Điều chỉnh', onPressed: () =>
            _editNote(_ledgerRowKey(ledgerName ?? tab, row), allowTemporary: false),
            icon: Icon(drafts.containsKey(_ledgerRowKey(ledgerName ?? tab, row))
              ? Icons.sticky_note_2_outlined : Icons.edit_note_outlined, color: blue)),
        ]],
      );
    },
  );

  Widget _content(ShopController c, List<_AccLine> sales) {
    switch (tab) {
      case 'Tổng hợp':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Giao dịch từ các sổ · công nợ và tồn kho xem ở tab riêng',
              style: TextStyle(color: Color(0xFF61758D), fontSize: 12),
            ),
            const SizedBox(height: 8),
            _overviewTable(_overviewRows(c.data)),
          ],
        );
      case 'Sổ bán hàng':
        return _listTable(sales);
      case 'Kết quả kinh doanh':
        return _businessReview(c.data);
      case 'Chi phí & quỹ':
        return BusinessLedgerPanel(controller: c, period: _reviewRange(), cashSearch: keyword);
      case 'Sổ nhập hàng':
        return _ledgerTable(
          _filteredRows(accountingPurchaseRows(c.data), dateColumn: 2),
          purchases: true,
          ledgerName: 'Sổ nhập hàng',
        );
      case 'Sổ thu chi':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Các khoản thu/chi đã ghi; lịch sử chưa có chứng từ chi phí cần đối chiếu.',
              style: TextStyle(fontSize: 12, color: Color(0xFF61758D)),
            ),
            const SizedBox(height: 8),
            _ledgerTable(
              _filteredRows(accountingPaymentRows(c.data), dateColumn: 2),
              ledgerName: 'Sổ thu chi',
            ),
          ],
        );
      case 'Công nợ':
        final rows = _debtRows(c.data);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, children: [for (final kind in ['Tất cả', 'Phải thu', 'Phải trả'])
            ChoiceChip(label: Text(kind), selected: debtKind == kind,
                onSelected: (_) => setState(() { debtKind = kind; _page = 0; }))]),
          Wrap(spacing: 16, runSpacing: 6, children: [
            if (debtKind != 'Phải trả') Text('Còn phải thu: ${money(_debtBalance(rows, 'Phải thu'))}'),
            if (debtKind != 'Phải thu') Text('Còn phải trả: ${money(_debtBalance(rows, 'Phải trả'))}'),
          ]),
          hint('Số dư hiện tại, không lọc theo kỳ. Phải trả chỉ gồm công nợ đã ghi nhận.'),
          _ledgerTable(rows, ledgerName: 'Công nợ'),
        ]);
      case 'Tồn kho':
        return _ledgerTable(
          _filteredRows(_accStockRows(c.data)),
          ledgerName: 'Tồn kho',
        );
      default:
        return _listTable(sales);
    }
  }

  @override
  Widget build(BuildContext context) => GetBuilder<ShopController>(
    builder: (c) {
      if (c.actor?.canAdmin != true) {
        return const Center(
          child: Text('Chỉ chủ cửa hàng được xem sổ kế toán và xuất dữ liệu.'),
        );
      }
      final all = _accSales(c.data);
      final sales = all.where(_matches).toList();
      final gross = sales.fold<int>(0, (total, r) => total + r.amount);
      final collected = sales.fold<int>(0, (total, r) => total + r.collected);
      final purchaseSummary = _accPurchaseSummary(c.data, _inPeriod);
      final purchaseTotal = purchaseSummary.amount;
      final periodSalesTotal = all.where((r) => _inPeriod(r.date)).fold<int>(0, (total, r) => total + r.amount);
      final combinedTotal = purchaseTotal == null
          ? null
          : periodSalesTotal + purchaseTotal;
      final width = MediaQuery.sizeOf(context).width;
      final compact = width < 1100;
      return ListView(
        padding: EdgeInsets.all(compact ? 12 : 18),
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              titleText('Sổ kinh doanh', size: 24),
              const Text(
                'Dùng quản trị nội bộ • Hồ sơ thuế lập riêng',
                style: TextStyle(fontSize: 12, color: Color(0xFF61758D)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final t in _tabs)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      avatar: width < 600 ? Icon(_tabIcon(t), size: 18) : null,
                      label: Text(t),
                      selected: tab == t,
                      onSelected: (_) => _setTab(t),
                    ),
                  ),
                const SizedBox(width: 8),
                if (width < 600) IconButton(tooltip: 'Xuất Excel', onPressed: exporting ? null : () => _export(c), icon: const Icon(Icons.file_download_outlined)) else FilledButton.icon(
                  onPressed: exporting ? null : () => _export(c),
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('Excel · Sổ đang xem'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          panel(
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (tab != 'Công nợ') SizedBox(
                  width: 160,
                  child: DropdownButtonFormField<String>(
                    initialValue: period,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Kỳ báo cáo',
                      isDense: true,
                    ),
                    items: ['Ngày', 'Tháng', 'Quý', 'Năm', 'Tất cả']
                        .map((v) => DropdownMenuItem(value: v, child: Text(v, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) => setState(() {
                      period = v ?? period;
                      _page = 0;
                    }),
                  ),
                ),
                if (tab != 'Công nợ' && period != 'Tất cả')
                  OutlinedButton.icon(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: month,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (d != null) {
                        setState(() {
                          month = DateTime(d.year, d.month, d.day);
                          _page = 0;
                        });
                      }
                    },
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(
                      period == 'Năm'
                          ? '${month.year}'
                          : period == 'Ngày'
                          ? DateFormat('dd/MM/yyyy').format(month)
                          : tab == 'Kết quả kinh doanh' && period == 'Quý'
                          ? 'Quý ${(month.month - 1) ~/ 3 + 1}/${month.year}'
                          : DateFormat('MM/yyyy').format(month),
                    ),
                  ),
                Visibility(
                  visible: tab != 'Kết quả kinh doanh',
                  maintainState: true,
                  child: SizedBox(
                  width: compact ? 230 : 310,
                  child: TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: switch (tab) {
                        'Sổ nhập hàng' => 'Tìm hàng, lô hoặc nhà cung cấp',
                        'Công nợ' => 'Tìm khách hoặc nhà cung cấp',
                        _ => 'Tìm chứng từ',
                      },
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() {
                      keyword = v;
                      _page = 0;
                    }),
                  ),
                )),
                if (tab != 'Chi phí & quỹ' && tab != 'Kết quả kinh doanh') IconButton(tooltip: 'Bộ lọc nâng cao${paymentFilter != 'Tất cả trạng thái' || overviewType != 'Tất cả các sổ' ? ' (đang áp dụng)' : ''}', onPressed: () => setState(() { advancedFilters = !advancedFilters; if (!advancedFilters) { paymentFilter = 'Tất cả trạng thái'; overviewType = 'Tất cả các sổ'; _page = 0; } }), icon: Icon(advancedFilters ? Icons.filter_list_off : Icons.filter_list)),
                if (advancedFilters && tab == 'Tổng hợp')
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(overviewType),
                      initialValue: overviewType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Loại sổ',
                        isDense: true,
                      ),
                      items:
                          const [
                                'Tất cả các sổ',
                                'Sổ bán hàng',
                                'Sổ nhập hàng',
                                'Sổ thu chi',
                                'Biến động kho',
                              ]
                              .map(
                                (v) =>
                                    DropdownMenuItem(value: v, child: Text(v)),
                              )
                              .toList(),
                      onChanged: (v) => setState(() {
                        overviewType = v ?? overviewType;
                        _page = 0;
                      }),
                    ),
                  ),
                if (advancedFilters && (tab == 'Tổng hợp' || tab == 'Sổ bán hàng')) SizedBox(
                  width: 185,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(paymentFilter),
                    initialValue: paymentFilter,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Thanh toán',
                      isDense: true,
                    ),
                    items:
                        const ['Tất cả trạng thái', 'Đã thanh toán', 'Còn nợ']
                            .map(
                              (v) => DropdownMenuItem(value: v, child: Text(v)),
                            )
                            .toList(),
                    onChanged: (v) => setState(() {
                      paymentFilter = v ?? paymentFilter;
                      _page = 0;
                    }),
                  ),
                ),
              ],
            ),
            padding: const EdgeInsets.all(12),
          ),
          const SizedBox(height: 12),
          if (tab == 'Sổ nhập hàng')
            _summaryGrid([
              _summaryCard('Tiền nhập trong kỳ', purchaseTotal == null ? 'Chưa đủ dữ liệu' : money(purchaseTotal),
                  Icons.local_shipping_outlined, const Color(0xFFFFF2E4)),
              _summaryCard('Lô trong kỳ', '${purchaseSummary.lotCount}',
                  Icons.inventory_2_outlined, const Color(0xFFE9F3FF)),
            ])
          else if (tab != 'Kết quả kinh doanh' && tab != 'Công nợ' && tab != 'Chi phí & quỹ')
            _summaryGrid([
              _summaryCard('Tổng giá trị bán & nhập', combinedTotal == null ? 'Chưa đủ dữ liệu' : money(combinedTotal),
                  Icons.analytics_outlined, const Color(0xFFDCEEFF), primary: true),
              _summaryCard('Tiền bán đang lọc', money(gross),
                  Icons.shopping_cart_outlined, const Color(0xFFE9F3FF)),
              _summaryCard('Tiền nhập trong kỳ', purchaseTotal == null ? 'Chưa đủ dữ liệu' : money(purchaseTotal),
                  Icons.local_shipping_outlined, const Color(0xFFFFF2E4)),
              _summaryCard('Đã thu từ khách', money(collected),
                  Icons.payments_outlined, const Color(0xFFE7F8EF)),
              _summaryCard('Khách còn nợ', money(gross - collected),
                  Icons.account_balance_wallet_outlined, const Color(0xFFFFEFF0)),
              _summaryCard('Số hóa đơn đã bán', '${sales.length}',
                  Icons.receipt_long_outlined, const Color(0xFFF1EEFF)),
            ]),
          if (tab == 'Tổng hợp' || tab == 'Sổ nhập hàng')
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: hint('Số liệu nhập: ${purchaseSummary.status}. Tổng bán & nhập không phải doanh thu tính thuế.'),
            ),
          const SizedBox(height: 12),
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tab == 'Tổng hợp' ? 'Tổng hợp giao dịch các sổ' : tab,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(key: const ValueKey('ledger-content'), width: double.infinity, child: _content(c, sales)),
                if (tab != 'Kết quả kinh doanh' && tab != 'Chi phí & quỹ')
                  _pager(_rowCount(c, sales)),
                if (tab == 'Sổ nhập hàng') ...[
                  const SizedBox(height: 12),
                  Builder(
                    builder: (context) {
                      final source = _filteredRows(
                        accountingPurchaseRows(c.data),
                        dateColumn: 2,
                      );
                      final marked = source
                          .skip(1)
                          .where((row) => _temporaryLots.contains(_lotKey(row)))
                          .length;
                      final summary = _accPurchaseSummary(c.data, _inPeriod);
                      final filteredLots = source.skip(1).toList();
                      final known = filteredLots.where((r) => r[8] is int);
                      final filteredTotal = known.fold<int>(0, (total, r) => total + (r[8] as int));
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _ledgerBlue,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: _ledgerLine),
                        ),
                        child: Wrap(
                          spacing: 22,
                          runSpacing: 8,
                          children: [
                            Text(
                              'Tổng tiền nhập trong kỳ: ${summary.amount == null ? 'Chưa đủ dữ liệu' : money(summary.amount!)}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${source.length - 1} lô đang lọc · Gạch tạm: $marked lô',
                              style: const TextStyle(fontSize: 14),
                            ),
                            Text('Tiền nhập đang lọc: ${known.length == filteredLots.length ? money(filteredTotal) : 'Chưa đủ dữ liệu (${known.length}/${filteredLots.length} lô)'}'),
                            if (!summary.complete)
                              Text(
                                '${summary.status}. Đã tính ${summary.completeLots}/${summary.lotCount} lô; ${summary.estimatedLots} lô dùng ước tính từ lịch sử bán. Cần đối chiếu phiếu nhập gốc.',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF98651A),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                if (tab == 'Sổ bán hàng') ...[
                  const SizedBox(height: 14),
                  _previewTotals(sales),
                ],
              ],
            ),
            padding: const EdgeInsets.all(16),
          ),
        ],
      );
    },
  );
}
