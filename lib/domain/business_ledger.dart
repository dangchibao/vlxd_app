import 'dart:math';

import 'shop.dart';

/// Append-only management documents. All writes go through ShopController.change
/// and the existing store revision transaction. No historical cash is invented.
class BusinessLedger {
  static const reconciliationRef = 'fund-check-only.v1';
  static const kinds = <String, String>{
    'expense': 'Chi phí vận hành',
    'expenseReverse': 'Hủy chi phí',
    'salaryPay': 'Chi lương',
    'supplierBill': 'Công nợ nhập hàng',
    'supplierPay': 'Trả nhà cung cấp',
    'fundOpen': 'Thiết lập số dư',
    'fundClose': 'Kiểm tra số dư thực tế',
    'dueDate': 'Hạn thanh toán',
    'stockLoss': 'Hàng hỏng / hao hụt',
    'stockCount': 'Kiểm kê kho',
    'stockGain': 'Kiểm kê tăng',
    'quote': 'Báo giá lưu',
    'partialReturn': 'Trả một phần',
    'salaryAdjust': 'Điều chỉnh lương',
    'supplierProfile': 'Hồ sơ nhà cung cấp',
    'supplierLink': 'Liên kết phiếu nhập',
    'supplierDueDate': 'Hạn trả nhà cung cấp',
    'supplierReturn': 'Trả nhà cung cấp',
    'fundTransfer': 'Chuyển quỹ',
    'otherIncome': 'Thu khác',
    'otherExpense': 'Chi khác',
    'capitalIn': 'Góp vốn',
    'capitalOut': 'Rút vốn',
    'financeReverse': 'Hủy giao dịch quỹ',
    'quoteRevision': 'Sửa báo giá',
    'productGroup': 'Nhóm hàng',
  };
  static const fundKinds = [
    'fundTransfer',
    'otherIncome',
    'otherExpense',
    'capitalIn',
    'capitalOut',
  ];
  static List<Json> of(ShopData d, String kind) =>
      d.businessEntries.where((r) => r['kind'] == kind).toList();
  static int sum(Iterable<Json> rows) =>
      rows.fold<int>(0, (s, r) => s + (r['amount'] as int));
  static Json? supplierReturnDetails(Json row) =>
      row['kind'] == 'supplierReturn' && row['details'] is Map
      ? Json.from(row['details'] as Map)
      : null;
  static Iterable<Json> supplierActivity(ShopData d, Json bill) =>
      d.businessEntries.where(
        (row) =>
            row['ref'] == bill['id'] &&
            ['supplierPay', 'supplierReturn'].contains(row['kind']),
      );
  static int supplierDue(ShopData d, Json bill) =>
      (bill['amount'] as int) -
      supplierActivity(d, bill).fold<int>(
        0,
        (total, row) =>
            total +
            (row['kind'] == 'supplierPay'
                ? row['amount'] as int
                : supplierReturnDetails(row)!['credit'] as int),
      );
  static int supplierPaid(ShopData d, Json bill) => sum(
    supplierActivity(d, bill).where((row) => row['kind'] == 'supplierPay'),
  );
  static String? supplierDueDate(ShopData d, String billId) =>
      (of(d, 'supplierDueDate').where((row) => row['ref'] == billId).toList()
                ..sort(
                  (a, b) => (b['at'] as String).compareTo(a['at'] as String),
                ))
              .firstOrNull?['note']
          as String?;
  static String? supplierForBill(ShopData d, Json bill) {
    String ordering(Json row) {
      final at = '${row['at']}'.replaceFirstMapped(
        RegExp(r'(\.\d{3})Z$'),
        (match) => '${match[1]}000Z',
      );
      return "$at ${row['id']}";
    }

    Json? latest;
    for (final link in of(d, 'supplierLink')) {
      if (link['ref'] != bill['id']) continue;
      if (latest == null || ordering(link).compareTo(ordering(latest)) > 0) {
        latest = link;
      }
    }
    return (latest?['supplierId'] ??
            bill['supplierId'] ??
            d.stockMoves
                .where(
                  (row) =>
                      row['id'] == bill['ref'] && row['type'] == 'Nhập kho',
                )
                .firstOrNull?['supplierId'])
        as String?;
  }

  static ({
    String product,
    String unit,
    int? quantity,
    int? value,
    String? blocked,
  })
  payableReceipt(ShopData d, Json receipt) {
    final product = d.products
        .where(
          (p) => receipt['productId'] != null
              ? p.id == receipt['productId']
              : p.code == receipt['product'],
        )
        .firstOrNull;
    final lot = product?.lots
        .where((l) => l['id'] == receipt['lot'])
        .firstOrNull;
    final correctionId =
        lot?['adminReceiptOverrideId'] ?? lot?['adminReceiptCorrectionId'];
    final correction = correctionId == null
        ? null
        : d.stockMoves
              .where(
                (r) =>
                    r['id'] == correctionId &&
                    r['receiptId'] == receipt['id'] &&
                    r['lot'] == receipt['lot'] &&
                    r['productId'] == product?.id &&
                    r['cost'] == lot?['cost'] &&
                    r['correctedInitialArea'] == lot?['initialArea'] &&
                    [
                      'Đính chính phiếu nhập Super Admin',
                      'Đính chính lượng phiếu nhập Super Admin',
                    ].contains(r['type']),
              )
              .firstOrNull;
    final quantity =
        correction?['correctedInitialArea'] ??
        receipt['area'] ??
        lot?['initialArea'];
    final cost = correction?['cost'] ?? receipt['cost'] ?? lot?['cost'];
    final value = quantity is int && cost is int && quantity > 0 && cost >= 0
        ? lineMoney(quantity, cost)
        : null;
    final id = receipt['id'];
    final blocked = id is! String || id.isEmpty
        ? 'Thiếu mã chứng từ'
        : lot?['adminVoided'] == true || receipt['adminVoided'] == true
        ? 'Phiếu đã hủy'
        : of(d, 'supplierBill').any((bill) => bill['ref'] == id)
        ? 'Phiếu nhập đã có công nợ.'
        : correctionId != null && correction == null
        ? 'Đính chính cần đối chiếu'
        : value == null || value <= 0
        ? 'Thiếu giá trị nhập hợp lệ'
        : null;
    return (
      product: product?.name ?? '${receipt['product'] ?? ''}',
      unit: product?.unit ?? '',
      quantity: quantity is int ? quantity : null,
      value: value,
      blocked: blocked,
    );
  }

  static bool canChangeBillSupplier(ShopData d, Json bill) =>
      supplierForBill(d, bill) == null || supplierActivity(d, bill).isEmpty;

  static String supplierNameForBill(ShopData d, Json bill) {
    final id = supplierForBill(d, bill);
    final supplier = suppliers(d).where((row) => row['id'] == id).firstOrNull;
    return (supplier?['label'] ?? bill['label']) as String;
  }

  static String _supplierKey(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  static List<Json> suppliers(ShopData d) {
    final records = of(d, 'supplierProfile');
    final replaced = records
        .map((row) => (row['details'] as Map)['previousEventId'])
        .whereType<String>()
        .toSet();
    return <Json>[
      for (final row in records)
        if (!replaced.contains(row['id']))
          {
            'id': row['ref'],
            'label': row['label'],
            'eventId': row['id'],
            ...Json.from(row['details'] as Map),
          },
    ]..sort((a, b) => (a['code'] as String).compareTo(b['code'] as String));
  }

  /// Product.supplier is legacy display text, not a foreign key. Resolve only
  /// unambiguous exact names (case/space insensitive) or explicit receipt IDs.
  /// Never infer a supplier for a historical stock move from the catalog.
  static Json? catalogSupplier(ShopData d, Product product) {
    final profiles = suppliers(d);
    final name = _supplierKey(product.supplier);
    // Historical profile aliases remain associated with the same immutable
    // supplier ID after renames. A reused name produces multiple candidates.
    final namedIds = of(d, 'supplierProfile').where((row) =>
        name.isNotEmpty && _supplierKey('${row['label']}') == name)
        .map((row) => row['ref'] as String).toSet();
    final voided = product.lots.where((lot) => lot['adminVoided'] == true)
        .map((lot) => lot['adminVoidReceiptId']).toSet();
    final receiptIds = d.stockMoves.where((move) =>
        move['type'] == 'Nhập kho' && !voided.contains(move['id']) &&
        move['productId'] == product.id &&
        move['supplierId'] is String &&
        (name.isEmpty || _supplierKey('${move['supplierName'] ?? ''}') == name))
        .map((move) => move['supplierId'] as String).where((id) => id.isNotEmpty).toSet();
    final ids = {...receiptIds, ...namedIds};
    if (ids.length != 1) return null;
    final matches = profiles.where((row) => row['id'] == ids.single).toList();
    return matches.length == 1 ? matches.single : null;
  }

  /// Preview missing catalog names. Accent-insensitive similarity is search
  /// only: possible duplicates and ambiguous receipt IDs require review.
  static ({List<String> create, List<String> review}) catalogSupplierPlan(ShopData d) {
    final profiles = of(d, 'supplierProfile');
    final names = <String, String>{};
    final unresolved = <String, List<Product>>{};
    for (final product in d.products.where((p) => !p.deleted)) {
      final name = product.supplier.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (name.isEmpty || catalogSupplier(d, product) != null) continue;
      final key = _supplierKey(name);
      names.putIfAbsent(key, () => name);
      (unresolved[key] ??= []).add(product);
    }
    final create = <String>[], review = <String>[];
    for (final entry in names.entries) {
      final name = entry.value;
      final search = ShopData.normalizeProductText(name);
      final similar = profiles.any((row) =>
          ShopData.normalizeProductText('${row['label']}') == search);
      final another = names.entries.any((other) => other.key != entry.key &&
          ShopData.normalizeProductText(other.value) == search);
      final hasReceipt = unresolved[entry.key]!.any((p) => d.stockMoves.any((m) =>
          m['productId'] == p.id && m['supplierId'] is String &&
          (m['supplierId'] as String).isNotEmpty));
      if (name.length > 200 || search.isEmpty || similar || another || hasReceipt) {
        review.add(name);
      } else {
        create.add(name);
      }
    }
    create.sort();
    review.sort();
    return (create: create, review: review);
  }

  /// Owner-authorized metadata normalization. Re-check the safe plan inside
  /// the transaction; retries cannot create duplicate profiles.
  static int createCatalogSuppliers(ShopData d, Actor a, Map<String, String> approved) {
    a.requireAdmin();
    if (approved.length > 5) throw ArgumentError('Tối đa 5 NCC mỗi giao dịch.');
    final allowed = catalogSupplierPlan(d).create.map(_supplierKey).toSet();
    var count = 0;
    for (final entry in approved.entries) {
      if (!allowed.contains(_supplierKey(entry.key))) continue;
      saveSupplier(d, a, id: entry.value, supplierId: entry.value,
          expectedEventId: null, name: entry.key, contact: '', phone: '',
          address: '', active: true);
      allowed.remove(_supplierKey(entry.key));
      count++;
    }
    return count;
  }

  static Json _supplier(ShopData d, String id) => suppliers(d).firstWhere(
    (row) => row['id'] == id,
    orElse: () => throw StateError('Không tìm thấy nhà cung cấp.'),
  );

  static void saveSupplier(
    ShopData d,
    Actor a, {
    required String id,
    required String supplierId,
    required String? expectedEventId,
    String? code,
    required String name,
    required String contact,
    required String phone,
    required String address,
    required bool active,
  }) {
    final all = suppliers(d);
    final current = all.where((row) => row['id'] == supplierId).firstOrNull;
    final used = all.map((row) => row['code']).toSet();
    var next = 1;
    String generated() => 'NCC-${next.toString().padLeft(3, '0')}';
    while (code == null && current == null && used.contains(generated())) {
      next++;
    }
    final normalized =
        code?.trim().toUpperCase() ??
        current?['code'] as String? ??
        generated();
    if (!RegExp(r'^[A-Z0-9_-]{1,32}$').hasMatch(normalized) ||
        contact.length > 120 ||
        phone.length > 60 ||
        address.length > 500) {
      throw ArgumentError('Kiểm tra mã, người liên hệ, điện thoại và địa chỉ.');
    }
    if (current?['eventId'] != expectedEventId ||
        (current == null && supplierId != id)) {
      throw StateError('Hồ sơ nhà cung cấp vừa thay đổi. Vui lòng mở lại.');
    }
    if (all.any(
      (row) =>
          row['id'] != supplierId &&
          (row['code'] == normalized ||
              _supplierKey(row['label'] as String) == _supplierKey(name)),
    )) {
      throw StateError(
        'Trùng mã hoặc tên nhà cung cấp. Mở hồ sơ hiện có để liên kết.',
      );
    }
    _record(
      d,
      a,
      id: id,
      kind: 'supplierProfile',
      ref: supplierId,
      label: name,
      amount: 0,
      method: 'none',
      note: '',
      date: today(),
      details: {
        'code': normalized,
        'contact': contact.trim(),
        'phone': phone.trim(),
        'address': address.trim(),
        'active': active,
        'previousEventId': ?expectedEventId,
      },
    );
  }

  static Json? dueFor(ShopData d, String id) {
    final rows = of(d, 'dueDate').where((r) => r['ref'] == id).toList()
      ..sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
    return rows.firstOrNull;
  }

  /// Fund openings and checks recorded for [method]. Entries are never removed,
  /// so a higher count means the fund was reviewed since.
  static int fundChecks(ShopData d, String method) => d.businessEntries
      .where(
        (r) =>
            (r['kind'] == 'fundOpen' || r['kind'] == 'fundClose') &&
            r['method'] == method,
      )
      .length;

  static String today() => DateTime.now()
      .toUtc()
      .add(const Duration(hours: 7))
      .toIso8601String()
      .substring(0, 10);
  static bool validDate(String s) {
    final d = DateTime.tryParse(s);
    return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s) &&
        d != null &&
        d.toIso8601String().substring(0, 10) == s;
  }

  static List<Json> overdue(ShopData d) => d.orders.where((o) {
    final due = dueFor(d, '${o['id']}');
    return due != null &&
        '${due['note']}'.compareTo(today()) < 0 &&
        ShopData.balanceDue(o) > 0;
  }).toList();
  static void add(
    ShopData d,
    Actor a, {
    required String id,
    required String kind,
    required String ref,
    required String label,
    required int amount,
    required String method,
    required String note,
    required String date,
    String supplierId = '',
  }) {
    if (['supplierProfile', 'supplierReturn'].contains(kind)) {
      throw ArgumentError('Dùng thao tác nghiệp vụ riêng.');
    }
    _record(
      d,
      a,
      id: id,
      kind: kind,
      ref: ref,
      label: label,
      amount: amount,
      method: method,
      note: note,
      date: date,
      supplierId: supplierId,
    );
  }

  static void _record(
    ShopData d,
    Actor a, {
    required String id,
    required String kind,
    required String ref,
    required String label,
    required int amount,
    required String method,
    required String note,
    required String date,
    String supplierId = '',
    Json? details,
  }) {
    a.requireAdmin();
    if (!kinds.containsKey(kind) ||
        id.isEmpty ||
        id.length > 128 ||
        ref.length > 128 ||
        label.trim().isEmpty ||
        label.length > 200 ||
        note.length > 12000 ||
        !validDate(date) ||
        date.compareTo(today()) > 0 ||
        amount < 0 ||
        amount > 1000000000000 ||
        !['cash', 'bank', 'none'].contains(method)) {
      throw ArgumentError('Thông tin chứng từ không hợp lệ.');
    }
    final old = d.businessEntries.where((r) => r['id'] == id).firstOrNull;
    if (old != null) {
      throw StateError('Chứng từ đã tồn tại; đối chiếu trước khi thử lại.');
    }
    if ([
          'expense',
          'salaryPay',
          'supplierPay',
          'expenseReverse',
          'fundTransfer',
          'otherIncome',
          'otherExpense',
          'capitalIn',
          'capitalOut',
        ].contains(kind) &&
        (amount <= 0 || method == 'none')) {
      throw ArgumentError('Cần số tiền dương và phương thức thực tế.');
    }
    if (supplierId.isNotEmpty) {
      if (!['supplierBill', 'supplierLink'].contains(kind) ||
          _supplier(d, supplierId)['active'] != true) {
        throw StateError('Chọn nhà cung cấp đang hoạt động.');
      }
    }
    if (kind == 'fundClose') {
      final expected = fund(d, method).subtotal;
      if (expected == null) {
        throw StateError('Thiết lập số dư quỹ trước khi kiểm tra.');
      }
      if (date != today()) {
        throw StateError('Kiểm tra số dư hiện tại phải dùng ngày hôm nay.');
      }
      details = {'expected': expected, 'variance': amount - expected};
    }
    if (kind == 'expenseReverse') {
      final e = of(d, 'expense').firstWhere((r) => r['id'] == ref);
      if (of(d, 'expenseReverse').any((r) => r['ref'] == ref) ||
          amount != e['amount'] ||
          method != e['method'] ||
          note.trim().length < 5) {
        throw StateError('Không thể hoàn khoản chi này.');
      }
    }
    if (kind == 'financeReverse') {
      final original = d.businessEntries.firstWhere(
        (row) => row['id'] == ref && fundKinds.contains(row['kind']),
      );
      if (of(d, 'financeReverse').any((row) => row['ref'] == ref) ||
          amount != original['amount'] ||
          method != original['method'] ||
          note.trim().length < 5) {
        throw StateError(
          'Giao dịch đã hủy hoặc số tiền/phương thức không khớp.',
        );
      }
    }
    if (['fundOpen', 'fundClose'].contains(kind) && method == 'none') {
      throw ArgumentError('Chọn quỹ tiền mặt hoặc ngân hàng.');
    }
    if (kind == 'salaryPay') {
      final p = d.payroll.firstWhere((r) => r['id'] == ref);
      if (p['archived'] == true || p['adminVoided'] == true) {
        throw StateError('Kỳ lương không còn hoạt động.');
      }
      final salary = p['salary'] as int, advance = p['advance'] as int;
      if (amount > salary - advance) {
        throw StateError('Chi vượt lương còn phải trả.');
      }
      d.setSalary(ref, salary, advance + amount, a);
    }
    if (kind == 'salaryAdjust') {
      final p = d.payroll.firstWhere((r) => r['id'] == ref);
      if (p['archived'] == true ||
          p['adminVoided'] == true ||
          note.trim().length < 5 ||
          amount < (p['advance'] as int)) {
        throw StateError(
          'Lương mới không được thấp hơn số đã trả; ghi rõ lý do thưởng/phụ cấp/khấu trừ.',
        );
      }
      d.setSalary(ref, amount, p['advance'] as int, a);
    }
    var entrySupplierId = supplierId;
    if (kind == 'supplierBill') {
      // One opening payable for a real receipt. This is a separately confirmed
      // outstanding amount, NOT a duplicate inventory receipt or cash payment.
      final receipt = d.stockMoves.firstWhere(
        (r) => r['id'] == ref && r['type'] == 'Nhập kho',
      );
      if (supplierId.isNotEmpty &&
          receipt['supplierId'] != null &&
          supplierId != receipt['supplierId']) {
        throw StateError('Nhà cung cấp khác phiếu nhập gốc. Hãy kiểm tra lại.');
      }
      if (receipt['supplierId'] case final String linkedSupplier) {
        entrySupplierId = linkedSupplier;
      }
      final source = payableReceipt(d, receipt);
      if (source.blocked != null) throw StateError(source.blocked!);
      if (amount <= 0 || amount > source.value!) {
        throw StateError('Kiểm tra giá trị phiếu nhập và số còn phải trả.');
      }
    }
    var entryLabel = label;
    if (kind == 'supplierPay') {
      final b = of(d, 'supplierBill').firstWhere((r) => r['id'] == ref);
      if (amount > supplierDue(d, b)) {
        throw StateError('Trả vượt công nợ nhà cung cấp.');
      }
      entryLabel = supplierNameForBill(d, b);
    }
    if (kind == 'supplierLink' || kind == 'supplierDueDate') {
      final bill = of(d, 'supplierBill').firstWhere((row) => row['id'] == ref);
      final currentSupplier = supplierForBill(d, bill);
      if (amount != 0 ||
          method != 'none' ||
          (kind == 'supplierLink' &&
              (supplierId.isEmpty || supplierId == currentSupplier)) ||
          (kind == 'supplierDueDate' && !validDate(note))) {
        throw StateError(
          'Kiểm tra liên kết hoặc hạn thanh toán của phiếu nhập.',
        );
      }
      if (kind == 'supplierLink' &&
          currentSupplier != null &&
          (!canChangeBillSupplier(d, bill) || note.trim().isEmpty)) {
        throw StateError(
          'Chỉ đổi nhà cung cấp khi phiếu chưa trả tiền hoặc trả hàng và đã ghi lý do.',
        );
      }
    }
    if (kind == 'quoteRevision' &&
        !of(d, 'quote').any((row) => row['id'] == ref)) {
      throw StateError('Không tìm thấy báo giá gốc.');
    }
    if (kind == 'productGroup' &&
        (amount != 0 ||
            method != 'none' ||
            note.trim().length > 80 ||
            !d.products.any((p) => p.id == ref && !p.deleted))) {
      throw StateError(
        'Nhóm hàng không hợp lệ hoặc sản phẩm đã ngừng sử dụng.',
      );
    }
    if (kind == 'dueDate') {
      final o = d.orders.firstWhere((r) => r['id'] == ref);
      if (!validDate(note) || ShopData.balanceDue(o) <= 0) {
        throw StateError('Chọn đơn còn nợ và hạn hợp lệ (yyyy-MM-dd).');
      }
    }
    d.businessEntries.insert(0, {
      'id': id,
      'kind': kind,
      'ref': kind == 'fundClose' ? reconciliationRef : ref,
      'label': entryLabel.trim(),
      'amount': amount,
      'method': method,
      'note': note.trim(),
      'date': date,
      'actor': a.id,
      'at': DateTime.now().toUtc().toIso8601String(),
      if (entrySupplierId.isNotEmpty) 'supplierId': entrySupplierId,
      'details': ?details,
    });
    d.log(a, kinds[kind]!, id, '$entryLabel • $amount đ • $ref');
  }

  static void receiveLinkedStock(
    ShopData d,
    Actor a, {
    required String id,
    required String productId,
    required int quantity,
    required int unitCost,
    required DateTime receiptDate,
    required String supplierId,
    String? lotId,
  }) {
    final profile = _supplier(d, supplierId);
    if (profile['active'] != true) {
      throw StateError('Nhà cung cấp đã ngừng sử dụng. Chọn lại NCC.');
    }
    final receiptId = 'receipt-$id';
    if (d.stockMoves.any((row) => row['id'] == receiptId)) {
      throw StateError('Phiếu nhập đã tồn tại.');
    }
    d.receive(productId, quantity, unitCost, receiptDate, a, lotId ?? 'LO-$id');
    d.stockMoves.first.addAll({
      'id': receiptId,
      'supplierId': supplierId,
      'supplierName': profile['label'],
    });
  }

  /// Online owner receipt: inventory, payable and actual payment are saved
  /// together by the existing store revision transaction. No inferred cash.
  static void receiveWithSettlement(
    ShopData d,
    Actor a, {
    required String id,
    required String productId,
    required int quantity,
    required int unitCost,
    required DateTime receiptDate,
    required int paid,
    required String method,
    required int expectedRatio,
    required String expectedUnit,
    required String expectedSecondaryUnit,
    required String supplierId,
    String? paymentDate,
  }) {
    a.requireAdmin();
    final product = d.product(productId);
    final total = lineMoney(quantity, unitCost);
    if (supplierId.isEmpty) {
      throw ArgumentError('Chọn hồ sơ nhà cung cấp cho phiếu mua mới.');
    }
    final profile = _supplier(d, supplierId);
    final name = profile['label'] as String;
    final day = receiptDate.toIso8601String().substring(0, 10);
    final receiptId = 'receipt-$id';
    final billId = 'bill-$id';
    final paymentId = 'pay-$id';
    if (id.isEmpty ||
        id.length > 110 ||
        !product.active ||
        product.deleted ||
        profile['active'] != true ||
        product.ratio != expectedRatio ||
        product.unit != expectedUnit ||
        (product.hasPackConversion ? product.secondaryUnit : '') !=
            expectedSecondaryUnit ||
        quantity <= 0 ||
        quantity > 10000000000 ||
        unitCost <= 0 ||
        unitCost > 1000000000 ||
        receiptDate.isAfter(DateTime.now()) ||
        day.compareTo(today()) > 0 ||
        total <= 0 ||
        total > 1000000000000 ||
        paid < 0 ||
        paid > total ||
        name.isEmpty ||
        name.length > 200 ||
        (paid > 0 && !['cash', 'bank'].contains(method))) {
      throw StateError(
        'Kiểm tra lại sản phẩm, giá nhập, nhà cung cấp và số tiền thanh toán.',
      );
    }
    if (d.stockMoves.any((r) => r['id'] == receiptId) ||
        d.businessEntries.any(
          (r) => r['id'] == billId || r['id'] == paymentId,
        )) {
      throw StateError('Phiếu đã tồn tại; hãy đối chiếu trước khi nhập lại.');
    }
    receiveLinkedStock(
      d,
      a,
      id: id,
      productId: productId,
      quantity: quantity,
      unitCost: unitCost,
      receiptDate: receiptDate,
      supplierId: supplierId,
    );
    add(
      d,
      a,
      id: billId,
      kind: 'supplierBill',
      ref: receiptId,
      label: name,
      amount: total,
      method: 'none',
      note: 'Phiếu nhập $receiptId',
      date: day,
      supplierId: supplierId,
    );
    if (paid > 0) {
      add(
        d,
        a,
        id: paymentId,
        kind: 'supplierPay',
        ref: billId,
        label: name,
        amount: paid,
        method: method,
        note: 'Thanh toán khi lập phiếu nhập',
        date: paymentDate ?? today(),
      );
    }
  }

  static ({
    int maxQuantity,
    int value,
    int outstanding,
    int refundable,
    String unit,
    int unitCost,
    String productId,
    String lotId,
    String receiptId,
  })
  supplierReturnPreview(ShopData d, String billId, int quantity) {
    final bill = of(d, 'supplierBill').firstWhere((row) => row['id'] == billId);
    final receipt = d.stockMoves.firstWhere(
      (row) => row['id'] == bill['ref'] && row['type'] == 'Nhập kho',
    );
    final product = d.products.firstWhere(
      (p) => receipt['productId'] != null
          ? p.id == receipt['productId']
          : p.code == receipt['product'],
    );
    final lot = product.lots.firstWhere((row) => row['id'] == receipt['lot']);
    final received = receipt['area'], cost = receipt['cost'];
    if (product.deleted ||
        received is! int ||
        received <= 0 ||
        cost is! int ||
        cost < 0 ||
        lot['initialArea'] != received ||
        lot['adminVoided'] == true ||
        lot['adminReceiptOverrideId'] != null ||
        lot['unitCorrection'] != null ||
        lot['area'] is! int ||
        lot['reserved'] is! int) {
      throw StateError(
        'Phiếu nhập hoặc quy đổi lô đã thay đổi, cần đối chiếu trước khi trả.',
      );
    }
    var returned = 0, refunded = 0;
    for (final row in supplierActivity(
      d,
      bill,
    ).where((row) => row['kind'] == 'supplierReturn')) {
      final details = supplierReturnDetails(row)!;
      returned += details['quantity'] as int;
      refunded += details['refund'] as int;
    }
    final maxQuantity = max(
      0,
      min(received - returned, (lot['area'] as int) - (lot['reserved'] as int)),
    );
    if (quantity < 0 || quantity > maxQuantity) {
      throw StateError('Số trả vượt phiếu nhập gốc hoặc tồn khả dụng của lô.');
    }
    final value =
        lineMoney(returned + quantity, cost) - lineMoney(returned, cost);
    return (
      maxQuantity: maxQuantity,
      value: value,
      outstanding: supplierDue(d, bill),
      refundable: supplierPaid(d, bill) - refunded,
      unit: product.unit,
      unitCost: cost,
      productId: product.id,
      lotId: lot['id'] as String,
      receiptId: receipt['id'] as String,
    );
  }

  static void returnSupplier(
    ShopData d,
    Actor a, {
    required String id,
    required String billId,
    required int quantity,
    required int credit,
    required int refund,
    required String method,
    required String reason,
    required String date,
    required int expectedValue,
  }) {
    a.requireAdmin();
    final preview = supplierReturnPreview(d, billId, quantity);
    if (quantity <= 0 ||
        preview.value != expectedValue ||
        credit < 0 ||
        refund < 0 ||
        credit + refund != preview.value ||
        credit > preview.outstanding ||
        refund > preview.refundable ||
        reason.trim().length < 5 ||
        (refund > 0 ? !['cash', 'bank'].contains(method) : method != 'none')) {
      throw StateError(
        'Kiểm tra số đã trả, giá trị phiếu và phần giảm nợ hoặc tiền đã nhận.',
      );
    }
    if (d.stockMoves.any((row) => row['id'] == id)) {
      throw StateError('Phiếu xuất đã tồn tại.');
    }
    final bill = of(d, 'supplierBill').firstWhere((row) => row['id'] == billId);
    _record(
      d,
      a,
      id: id,
      kind: 'supplierReturn',
      ref: billId,
      label: supplierNameForBill(d, bill),
      amount: preview.value,
      method: method,
      note: reason,
      date: date,
      details: {
        'receiptId': preview.receiptId,
        'productId': preview.productId,
        'lotId': preview.lotId,
        'quantity': quantity,
        'credit': credit,
        'refund': refund,
        'unitCost': preview.unitCost,
        'unit': preview.unit,
      },
    );
    final p = d.product(preview.productId),
        lot = p.lots.firstWhere((row) => row['id'] == preview.lotId);
    lot['area'] = (lot['area'] as int) - quantity;
    d.stockMoves.insert(0, {
      'id': id,
      'product': p.code,
      'productId': p.id,
      'type': 'Trả nhà cung cấp',
      'lot': preview.lotId,
      'area': -quantity,
      'cost': preview.unitCost,
      'actor': a.id,
      'at': DateTime.now().toUtc().toIso8601String(),
      'date': date,
      'receiptId': preview.receiptId,
      'reason': reason.trim(),
    });
  }

  /// Reconcile recorded movements since the most recent confirmed balance.
  /// Use recording timestamps, not backdated document dates. This is an
  /// accounted subtotal, never a certified balance of the physical fund.
  static int fundMovement(ShopData d, Json row, String method) {
    if (row['kind'] == 'financeReverse') {
      final original = d.businessEntries
          .where((r) => r['id'] == row['ref'] && fundKinds.contains(r['kind']))
          .firstOrNull;
      return original == null ? 0 : -fundMovement(d, original, method);
    }
    if (row['kind'] == 'fundTransfer') {
      return row['method'] == method
          ? -(row['amount'] as int)
          : row['amount'] as int;
    }
    if (row['method'] != method) return 0;
    if (row['kind'] == 'supplierReturn') {
      return supplierReturnDetails(row)!['refund'] as int;
    }
    if (['expenseReverse', 'otherIncome', 'capitalIn'].contains(row['kind'])) {
      return row['amount'] as int;
    }
    if ([
      'expense',
      'salaryPay',
      'supplierPay',
      'otherExpense',
      'capitalOut',
    ].contains(row['kind'])) {
      return -(row['amount'] as int);
    }
    return 0;
  }

  static ({
    int? opening,
    int incoming,
    int outgoing,
    int? subtotal,
    String? since,
    int unclassifiedReceipts,
    int unclassifiedRefunds,
    int unlinkedPurchases,
    int changedPayroll,
    int deliveries,
  })
  fund(ShopData d, String method) {
    if (!['cash', 'bank'].contains(method)) {
      throw ArgumentError('Phương thức quỹ không hợp lệ.');
    }
    DateTime? timestamp(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toUtc() : null;
    final checkpoints =
        d.businessEntries
            .where(
              (r) =>
                  (r['kind'] == 'fundOpen' ||
                      (r['kind'] == 'fundClose' &&
                          r['ref'] != reconciliationRef)) &&
                  r['method'] == method &&
                  r['amount'] is int &&
                  timestamp(r['at']) != null,
            )
            .toList()
          ..sort((a, b) => timestamp(b['at'])!.compareTo(timestamp(a['at'])!));
    final checkpoint = checkpoints.firstOrNull;
    final start = timestamp(checkpoint?['at']);
    bool after(Object? v) {
      final at = timestamp(v);
      // Unknown dates require review; do not silently drop them.
      return at == null || start == null || at.isAfter(start);
    }

    int incoming = 0,
        outgoing = 0,
        unclassifiedReceipts = 0,
        unclassifiedRefunds = 0,
        unlinkedPurchases = 0,
        changedPayroll = 0,
        deliveries = 0;
    for (final r in d.businessEntries) {
      if (!after(r['at']) || timestamp(r['at']) == null) continue;
      final movement = fundMovement(d, r, method);
      if (movement > 0) incoming += movement;
      if (movement < 0) outgoing -= movement;
    }
    for (final order in d.orders) {
      for (final raw in order['payments'] as List? ?? const []) {
        if (raw is! Map ||
            raw['amount'] is! int ||
            raw['voided'] == true ||
            !after(raw['at'])) {
          continue;
        }
        final channel = raw['method'];
        if (timestamp(raw['at']) == null ||
            !['cash', 'bank'].contains(channel) ||
            raw['replaces'] != null) {
          unclassifiedReceipts += raw['amount'] as int;
        } else if (channel == method) {
          incoming += raw['amount'] as int;
        }
      }
    }
    final voided = d.audit
        .map((e) => e['voidRefundVoucher'])
        .whereType<String>()
        .toSet();
    final identified = <String, int>{};
    for (final e in d.audit) {
      final v = e['refundVoucher'];
      if (v is! Map || v['amount'] is! int || voided.contains(e['id'])) {
        continue;
      }
      final id = '${e['target']}';
      final value = v['amount'] as int;
      identified[id] = (identified[id] ?? 0) + value;
      if (!after(e['at'])) {
        continue;
      }
      final channel = v['method'];
      if (timestamp(e['at']) != null &&
          (channel == 'Tiền mặt' || channel == 'Chuyển khoản')) {
        if (channel == (method == 'cash' ? 'Tiền mặt' : 'Chuyển khoản')) {
          outgoing += value;
        }
      } else {
        unclassifiedRefunds += value;
      }
    }
    for (final o in d.orders) {
      final residual =
          (o['refund'] as int? ?? 0) - (identified['${o['id']}'] ?? 0);
      if (residual > 0 &&
          after(
            o['returnedAt'] ?? o['refundConfirmedAt'] ?? o['cancelledAt'],
          )) {
        unclassifiedRefunds += residual;
      }
    }
    // Only a new receipt with an explicit settlement proves payment coverage.
    // Manually opening an old payable does not prove what was paid before.
    final linked = of(d, 'supplierBill')
        .where(
          (r) =>
              '${r['ref']}'.startsWith('receipt-') &&
              '${r['note']}' == 'Phiếu nhập ${r['ref']}',
        )
        .map((r) => r['ref'])
        .toSet();
    unlinkedPurchases = d.stockMoves
        .where(
          (r) =>
              r['type'] == 'Nhập kho' &&
              after(r['at']) &&
              !linked.contains(r['id']),
        )
        .length;
    changedPayroll = d.audit
        .where((r) => r['action'] == 'Sửa lương' && after(r['at']))
        .length;
    deliveries = d.deliveries
        .where(
          (r) =>
              r['status'] == 'Đã xong' &&
              after(r['finishedAt']) &&
              (r['cost'] is! int || (r['cost'] as int) > 0),
        )
        .length;
    final opening = checkpoint?['amount'] as int?;
    return (
      opening: opening,
      incoming: incoming,
      outgoing: outgoing,
      subtotal: opening == null ? null : opening + incoming - outgoing,
      since: checkpoint?['at'] as String?,
      unclassifiedReceipts: unclassifiedReceipts,
      unclassifiedRefunds: unclassifiedRefunds,
      unlinkedPurchases: unlinkedPurchases,
      changedPayroll: changedPayroll,
      deliveries: deliveries,
    );
  }

  static List<List<Object?>> marginRanking(
    ShopData d,
    String start,
    String end,
  ) {
    final result = <String, List<int>>{}, unknown = <String>{};
    final labels = <String, String>{};
    var legacyRow = 0;
    for (final o in d.orders) {
      if (o['status'] != 'Đã bán') continue;
      final dt = DateTime.tryParse('${o['soldAt'] ?? o['at']}');
      if (dt == null) continue;
      final day = (dt.isUtc ? dt.add(const Duration(hours: 7)) : dt)
          .toIso8601String()
          .substring(0, 10);
      if (day.compareTo(start) < 0 || day.compareTo(end) > 0) continue;
      final rawLines = o['lines'];
      if (rawLines is! List) continue;
      final lines = rawLines.whereType<Map>().toList();
      final discount = o['discount'] ?? 0;
      final subtotal = o['subtotal'];
      final gross = subtotal is int && discount is int
          ? subtotal + discount
          : 0;
      final validTotal =
          discount is int &&
          discount >= 0 &&
          gross > 0 &&
          discount <= gross &&
          lines.length == rawLines.length &&
          lines.every(
            (row) => row['amount'] is int && (row['amount'] as int) >= 0,
          ) &&
          lines.fold<int>(0, (sum, row) => sum + (row['amount'] as int)) ==
              gross;
      var seen = 0, allocated = 0;
      for (final l in lines) {
        final id = l['productId'];
        final key = id is String && id.isNotEmpty
            ? 'product:$id'
            : 'legacy:${legacyRow++}';
        labels.putIfAbsent(
          key,
          () => '${l['code'] ?? l['name'] ?? 'Hàng chưa có mã'}',
        );
        if (!validTotal) {
          unknown.add(key);
          continue;
        }
        final amount = l['amount'] as int;
        seen += amount;
        final target =
            (BigInt.from(discount) * BigInt.from(seen) ~/ BigInt.from(gross))
                .toInt();
        final net = amount - target + allocated;
        allocated = target;
        var cost = 0, q = 0;
        var ok = true;
        final allocations = l['allocations'];
        for (final a in allocations is List ? allocations : const []) {
          if (a is! Map ||
              a['lot'] is! String ||
              a['cost'] is! int ||
              a['area'] is! int ||
              a['area'] <= 0 ||
              a['cost'] < 0 ||
              '${a['lot']}'.startsWith('AM-')) {
            ok = false;
            break;
          }
          cost += lineMoney(a['area'] as int, a['cost'] as int);
          q += a['area'] as int;
        }
        if (!ok || q == 0 || q != l['area']) {
          unknown.add(key);
          continue;
        }
        final r = result.putIfAbsent(key, () => [0, 0]);
        r[0] += net;
        r[1] += cost;
      }
    }
    final rows = <List<Object?>>[
      for (final e in result.entries)
        if (!unknown.contains(e.key))
          [labels[e.key]!, e.value[0], e.value[1], e.value[0] - e.value[1]],
    ];
    rows.sort((a, b) => (b[3] as int).compareTo(a[3] as int));
    return [
      ['Mã hàng', 'Tiền hàng sau giảm giá', 'Giá vốn', 'Lãi gộp'],
      ...rows,
      for (final key in unknown) [labels[key]!, null, null, null],
    ];
  }

  static void count(
    ShopData d,
    Actor a, {
    required String id,
    required String productId,
    required String lotId,
    required int expected,
    required int actual,
    required String reason,
    required bool damage,
  }) {
    a.requireAdmin();
    final p = d.product(productId),
        lot = p.lots.firstWhere((l) => l['id'] == lotId);
    if (p.deleted ||
        lot['adminVoided'] == true ||
        lot['area'] != expected ||
        actual < 0 ||
        (damage && actual > expected) ||
        actual > 10000000000 ||
        actual < (lot['reserved'] as int) ||
        reason.trim().length < 5 ||
        lot['cost'] is! int ||
        actual == expected) {
      throw StateError(
        'Chỉ điều chỉnh lô đã đối chiếu; không đụng hàng giữ hoặc lô thay đổi.',
      );
    }
    final loss = lineMoney((expected - actual).abs(), lot['cost'] as int);
    add(
      d,
      a,
      id: id,
      kind: damage
          ? 'stockLoss'
          : actual > expected
          ? 'stockGain'
          : 'stockCount',
      ref: lotId,
      label: p.code,
      amount: loss,
      method: 'none',
      note: '$reason • $expected → $actual (1/10000 ${p.unit})',
      date: today(),
    );
    lot['area'] = actual;
    d.stockMoves.insert(0, {
      'id': id,
      'product': p.code,
      'productId': p.id,
      'lot': lotId,
      'area': actual - expected,
      'type': damage
          ? 'Hàng hỏng'
          : actual > expected
          ? 'Kiểm kê tăng'
          : 'Kiểm kê giảm',
      'actor': a.id,
      'at': DateTime.now().toUtc().toIso8601String(),
      'reason': reason,
    });
  }
}
