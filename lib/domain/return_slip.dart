import 'dart:convert';

import 'business_ledger.dart';
import 'money_entry.dart';
import 'partial_return.dart';
import 'shop.dart';

/// A goods return (to a supplier, or part of a sold order) together with the
/// books it was made against. It is kept on the device under its own ID before
/// it is sent; the first send and every later one require the same books, so a
/// return is never fitted to data that changed in between.
class ReturnSlip {
  static const supplier = 'supplierReturn', partial = 'partialReturn';

  /// [supplier] or [partial]; also the kind of the ledger entry it writes.
  final String kind;

  /// The supplier bill or the order the goods come back from.
  final String ref;

  /// While one is unresolved on this device, no other with the same subject.
  final String subject;

  final String label, reason, method, date;

  /// [quantity] in 1/10 000 of the base unit; [credit] lowers what is owed and
  /// [refund] is money that already changed hands.
  final int quantity, credit, refund;

  /// [partial] only.
  final int? lineIndex;

  /// The books when the form was opened, by name; see [_books].
  final Json books;

  final DateTime createdAt;

  const ReturnSlip._({
    required this.kind,
    required this.ref,
    required this.subject,
    required this.label,
    required this.reason,
    required this.method,
    required this.date,
    required this.quantity,
    required this.credit,
    required this.refund,
    required this.books,
    required this.createdAt,
    this.lineIndex,
  });

  bool get isSupplier => kind == supplier;

  Set<String> get funds => refund > 0 ? {method} : const {};

  /// [basis] is the data the form was opened on, not the latest.
  factory ReturnSlip.supplierReturn(
    ShopData basis, {
    required String billId,
    required int quantity,
    required int credit,
    required int refund,
    required String method,
    required String reason,
    required String date,
    DateTime? createdAt,
  }) {
    final bill = BusinessLedger.of(
      basis,
      'supplierBill',
    ).firstWhere((row) => row['id'] == billId);
    final used = refund > 0 ? method : 'none';
    return ReturnSlip._(
      kind: supplier,
      ref: billId,
      subject: MoneyEntry.subjectOf(basis, 'supplierPay', billId, used),
      label: BusinessLedger.supplierNameForBill(basis, bill),
      reason: reason,
      method: used,
      date: date,
      quantity: quantity,
      credit: credit,
      refund: refund,
      books: _books(basis, supplier, billId, null, quantity, refund, used),
      createdAt: createdAt ?? DateTime.now().toUtc(),
    );
  }

  factory ReturnSlip.partialReturn(
    ShopData basis, {
    required String orderId,
    required int lineIndex,
    required int quantity,
    required String method,
    required String reason,
    required String date,
    DateTime? createdAt,
  }) {
    final order = basis.orders.firstWhere((o) => o['id'] == orderId);
    final result = PartialReturn.preview(order, lineIndex, quantity);
    final used = result.refund > 0 ? method : 'none';
    return ReturnSlip._(
      kind: partial,
      ref: orderId,
      subject: orderSubject(orderId),
      label: 'Trả một phần $orderId',
      reason: reason,
      method: used,
      date: date,
      quantity: quantity,
      credit: result.credit,
      refund: result.refund,
      lineIndex: lineIndex,
      books: _books(
        basis,
        partial,
        orderId,
        lineIndex,
        quantity,
        result.refund,
        used,
      ),
      createdAt: createdAt ?? DateTime.now().toUtc(),
    );
  }

  static String orderSubject(String orderId) => 'order:$orderId';

  /// Stock counts, losses and gains recorded for each lot.
  static Map<String, int> lotCounts(ShopData d, Iterable<Object?> lots) => {
    for (final lot in lots.map((l) => '$l').toSet().toList()..sort())
      lot: d.businessEntries
          .where(
            (r) =>
                const {'stockCount', 'stockGain', 'stockLoss'}.contains(
                  r['kind'],
                ) &&
                r['ref'] == lot,
          )
          .length,
  };

  /// Manual corrections of the customer's debt book.
  static int customerVersion(ShopData d, Object? customerId) =>
      d.customers
          .where((c) => c['id'] == customerId)
          .map((c) => c['ledgerVersion'] as int? ?? 0)
          .firstOrNull ??
      0;

  static Object? _sorted(Object? value) => value is Map
      ? {
          for (final key in value.keys.map((k) => '$k').toList()..sort())
            key: _sorted(value[key]),
        }
      : value is List
      ? value.map(_sorted).toList()
      : value;

  /// Everything the return depends on and that someone else can change.
  static Json _books(
    ShopData d,
    String kind,
    String ref,
    int? lineIndex,
    int quantity,
    int refund,
    String method,
  ) {
    final Json books;
    if (kind == supplier) {
      final preview = BusinessLedger.supplierReturnPreview(d, ref, quantity);
      final bill = BusinessLedger.of(
        d,
        'supplierBill',
      ).firstWhere((row) => row['id'] == ref);
      final earlier = BusinessLedger.supplierActivity(
        d,
        bill,
      ).where((row) => row['kind'] == supplier).toList();
      books = {
        'bill': jsonEncode([
          BusinessLedger.supplierForBill(d, bill),
          preview.receiptId,
          preview.productId,
          preview.lotId,
          preview.unit,
          preview.unitCost,
        ]),
        'returned': jsonEncode([
          earlier.length,
          earlier.fold<int>(
            0,
            (sum, row) =>
                sum +
                (BusinessLedger.supplierReturnDetails(row)!['quantity'] as int),
          ),
        ]),
        'due': jsonEncode([preview.outstanding, preview.refundable]),
        'lots': jsonEncode(lotCounts(d, [preview.lotId])),
      };
    } else {
      final order = d.orders.firstWhere((o) => o['id'] == ref);
      final result = PartialReturn.preview(order, lineIndex!, quantity);
      books = {
        'order': jsonEncode(_sorted(order)),
        'customer': customerVersion(d, order['customerId']),
        'lots': jsonEncode(
          lotCounts(d, result.allocations.map((a) => a['lot'])),
        ),
      };
    }
    if (refund > 0) books['fund'] = BusinessLedger.fundChecks(d, method);
    return books;
  }

  static const _changed = {
    'bill': 'Phiếu nhập, nhà cung cấp hoặc lô đã thay đổi sau khi lập phiếu trả.',
    'returned': 'Phiếu nhập đã có lượt trả khác sau khi lập phiếu này.',
    'due': 'Công nợ hoặc tiền đã trả của phiếu nhập đã thay đổi sau khi lập phiếu.',
    'order':
        'Đơn đã thay đổi (thu tiền, trả hàng, hủy hoặc sửa) sau khi lập phiếu.',
    'customer': 'Công nợ khách đã được chỉnh tay sau khi lập phiếu.',
    'lots':
        'Lô hàng đã được kiểm kê hoặc ghi hao hụt/thừa sau khi lập phiếu. Nếu '
        'số đếm đã gồm hàng trả, lập phiếu mới rồi kiểm kê lại lô.',
    'fund':
        'Quỹ đã được đặt số dư hoặc kiểm tra sau khi lập phiếu. Nếu số đếm đã '
        'gồm khoản này, lập phiếu mới rồi kiểm quỹ lại.',
  };

  /// Writes the return, or refuses and says what changed. Nothing is adjusted:
  /// quantity, money and date stay as they were entered.
  void write(ShopData d, Actor a, String id) {
    a.requireAdmin();
    final Json now;
    try {
      now = _books(d, kind, ref, lineIndex, quantity, refund, method);
    } on StateError {
      rethrow;
    } on ArgumentError {
      rethrow;
    } catch (_) {
      throw StateError('Chứng từ gốc của phiếu trả không còn trong dữ liệu.');
    }
    for (final entry in _changed.entries) {
      if (books[entry.key] != now[entry.key]) {
        throw StateError('${entry.value} Chưa ghi phiếu trả.');
      }
    }
    if (isSupplier) {
      BusinessLedger.returnSupplier(
        d,
        a,
        id: id,
        billId: ref,
        quantity: quantity,
        credit: credit,
        refund: refund,
        method: method,
        reason: reason,
        date: date,
        expectedValue: credit + refund,
      );
    } else {
      PartialReturn.commit(
        d,
        a,
        id: id,
        expected: d.orders.firstWhere((o) => o['id'] == ref),
        index: lineIndex!,
        quantity: quantity,
        reason: reason,
        // The form cannot be saved before the refund is ticked.
        cashReturned: refund > 0,
        method: method,
        date: date,
      );
    }
  }

  Json toJson() => {
    'kind': kind,
    'ref': ref,
    'subject': subject,
    'label': label,
    'reason': reason,
    'method': method,
    'date': date,
    'quantity': quantity,
    'credit': credit,
    'refund': refund,
    'lineIndex': ?lineIndex,
    'books': _sorted(books),
    'createdAt': createdAt.toIso8601String(),
  };

  factory ReturnSlip.fromJson(Json json) {
    final slip = ReturnSlip._(
      kind: json['kind'] as String,
      ref: json['ref'] as String,
      subject: json['subject'] as String,
      label: json['label'] as String,
      reason: json['reason'] as String,
      method: json['method'] as String,
      date: json['date'] as String,
      quantity: json['quantity'] as int,
      credit: json['credit'] as int,
      refund: json['refund'] as int,
      lineIndex: json['lineIndex'] as int?,
      books: Json.from(json['books'] as Map),
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
    if (![supplier, partial].contains(slip.kind) ||
        slip.ref.isEmpty ||
        slip.quantity <= 0 ||
        slip.credit < 0 ||
        slip.refund < 0 ||
        !['cash', 'bank', 'none'].contains(slip.method) ||
        (slip.refund > 0) != (slip.method != 'none') ||
        (slip.kind == partial && slip.lineIndex == null)) {
      throw const FormatException('Phiếu trả lưu trên máy không hợp lệ.');
    }
    return slip;
  }
}
