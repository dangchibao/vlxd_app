import 'dart:convert';

import '../../domain/shop.dart';
import '../../domain/admin_epoch.dart';
import '../../domain/business_ledger.dart';
import '../local/app_database.dart';

/// Pending inventory receipt or debt payment. The immutable audit marker is
/// committed in the same Firestore transaction as the business mutation.
class OfflineBookOperation {
  static const receipt = 'receive-stock.v1';
  // Older clients ignore this type instead of dispatching it without the link.
  static const linkedReceipt = 'receive-stock-ncc.v1';
  static const payment = 'collect-payment.v1';

  /// Owner receipt that records inventory, the supplier bill and what was paid.
  static const paidReceipt = 'receive-stock-paid.v1';

  /// Marker content that locks a [paidReceipt] ID the server never applied.
  static const lockedReceipt = 'void-receipt.v1';

  final String type, id, actorId, target;
  final int adminEpoch;
  final int amount;
  final String? paymentMethod;
  final int? cost, ratio, expectedCollected;
  final int expectedRefund;
  final String? unit;
  // Absent in legacy pending receipts; preserve their exact payload bytes.
  final String? secondaryUnit;
  final String? supplierId;
  final DateTime? date;

  /// [paidReceipt] only: what was paid, on which day, when the slip was made
  /// and how many fund openings or checks existed then for [paymentMethod].
  final int? paid, fundChecks;
  final String? paidDate;
  final DateTime? createdAt;

  const OfflineBookOperation({
    this.adminEpoch = 0,
    required this.type,
    required this.id,
    required this.actorId,
    required this.target,
    required this.amount,
    this.paymentMethod,
    this.cost,
    this.ratio,
    this.expectedCollected,
    this.expectedRefund = 0,
    this.unit,
    this.secondaryUnit,
    this.supplierId,
    this.date,
    this.paid,
    this.paidDate,
    this.fundChecks,
    this.createdAt,
  });

  static bool supports(String type) =>
      type == receipt ||
      type == linkedReceipt ||
      type == paidReceipt ||
      type == payment;

  bool get isReceipt =>
      type == receipt || type == linkedReceipt || type == paidReceipt;

  String get label => type == paidReceipt
      ? 'Nhập kho có công nợ NCC'
      : isReceipt
      ? 'Nhập kho'
      : 'Thu nợ';
  String get markerId => 'offline-$id';

  String encode() => jsonEncode({
    'id': id,
    if (adminEpoch != 0) 'adminEpoch': adminEpoch,
    'actorId': actorId,
    'target': target,
    'amount': amount,
    if (type == payment && paymentMethod != null)
      'paymentMethod': paymentMethod,
    if (type == payment) 'expectedCollected': expectedCollected,
    if (type == payment && expectedRefund != 0)
      'expectedRefund': expectedRefund,
    if (isReceipt) ...{
      'cost': cost,
      'ratio': ratio,
      'unit': unit,
      if (secondaryUnit != null) 'secondaryUnit': secondaryUnit,
      'date': date?.toIso8601String(),
      if (type == linkedReceipt || type == paidReceipt)
        'supplierId': supplierId,
    },
    if (type == paidReceipt) ...{
      'paid': paid,
      'paymentMethod': paymentMethod,
      'paidDate': paidDate,
      'fundChecks': fundChecks,
      'createdAt': createdAt?.toIso8601String(),
    },
  });

  factory OfflineBookOperation.decode(PendingOperation row) {
    final json = jsonDecode(row.payloadJson) as Json;
    if (!supports(row.operationType) ||
        json['id'] != row.id ||
        row.id.isEmpty ||
        row.id.contains('/')) {
      throw const FormatException('Mã giao dịch offline không hợp lệ.');
    }
    return OfflineBookOperation(
      adminEpoch: parseAdminEpoch(json['adminEpoch']),
      type: row.operationType,
      id: row.id,
      actorId: json['actorId'] as String,
      target: json['target'] as String,
      amount: json['amount'] as int,
      paymentMethod: json['paymentMethod'] as String?,
      cost: json['cost'] as int?,
      ratio: json['ratio'] as int?,
      expectedCollected: json['expectedCollected'] as int?,
      expectedRefund: json['expectedRefund'] as int? ?? 0,
      unit: json['unit'] as String?,
      secondaryUnit: json['secondaryUnit'] as String?,
      supplierId: json['supplierId'] as String?,
      date: json['date'] is String
          ? DateTime.parse(json['date'] as String)
          : null,
      paid: json['paid'] as int?,
      paidDate: json['paidDate'] as String?,
      fundChecks: json['fundChecks'] as int?,
      createdAt: json['createdAt'] is String
          ? DateTime.parse(json['createdAt'] as String)
          : null,
    );
  }

  void apply(ShopData data, Actor actor) {
    actor.requireAccess();
    if (actor.id != actorId || amount <= 0 || !supports(type)) {
      throw StateError(
        'Tài khoản hoặc số lượng giao dịch offline không hợp lệ.',
      );
    }
    final existing = data.audit
        .where((row) => row['id'] == markerId)
        .firstOrNull;
    if (existing != null) {
      if (isLockMarker(existing)) {
        throw StateError(
          'Mã phiếu đã được khóa trên máy chủ. Phiếu này không còn ghi được.',
        );
      }
      if (existing['actor'] != actorId ||
          existing['operationType'] != type ||
          existing['operationPayload'] != encode()) {
        throw StateError('Mã giao dịch đã được dùng với nội dung khác.');
      }
      return;
    }

    requireAdminEpoch(adminEpoch, data.adminEpoch);
    if (isReceipt) {
      final product = data.product(target);
      if (!product.active ||
          product.ratio != ratio ||
          product.unit != unit ||
          (secondaryUnit != null &&
              (product.hasPackConversion ? product.secondaryUnit : '') !=
                  secondaryUnit) ||
          cost == null ||
          date == null) {
        throw StateError(
          'Sản phẩm hoặc quy đổi đã đổi. Cần đối chiếu phiếu nhập.',
        );
      }
      if (type == paidReceipt) {
        _applyPaidReceipt(data, actor);
      } else if (type == linkedReceipt) {
        final supplier = supplierId;
        if (supplier == null || supplier.isEmpty) {
          throw StateError('Phiếu nhập thiếu nhà cung cấp.');
        }
        BusinessLedger.receiveLinkedStock(
          data,
          actor,
          id: id,
          productId: target,
          quantity: amount,
          unitCost: cost!,
          receiptDate: date!,
          supplierId: supplier,
        );
      } else {
        data.receive(target, amount, cost!, date!, actor, 'LO-$id');
      }
    } else {
      final order = data.orders.firstWhere((o) => o['id'] == target);
      if (ShopData.collected(order) != expectedCollected ||
          (order['refund'] as int? ?? 0) != expectedRefund) {
        throw StateError(
          'Đơn đã thay đổi tiền thu hoặc tiền hoàn. Cần đối chiếu khoản thu.',
        );
      }
      data.recordPayment(
        target,
        amount,
        id,
        actor,
        paymentMethod: paymentMethod,
      );
    }
    data.audit.insert(0, {
      'id': markerId,
      'actor': actorId,
      'action': type == paidReceipt
          ? 'Xác nhận phiếu nhập có công nợ'
          : '$label offline đã đồng bộ',
      'target': target,
      'detail': 'Xác nhận giao dịch $id',
      'at': DateTime.now().toUtc().toIso8601String(),
      'operationType': type,
      'operationPayload': encode(),
    });
  }

  /// Whether [marker] is the lock of exactly this receipt.
  bool isLockMarker(Map<dynamic, dynamic> marker) =>
      type == paidReceipt &&
      marker['id'] == markerId &&
      marker['actor'] == actorId &&
      marker['operationType'] == lockedReceipt &&
      marker['operationPayload'] == encode();

  /// Records the receipt with its original dates. The payment is never written
  /// into a fund that was opened or checked after this slip was made.
  void _applyPaidReceipt(ShopData data, Actor actor) {
    final money = paid, supplier = supplierId, method = paymentMethod;
    if (money == null ||
        supplier == null ||
        method == null ||
        paidDate == null ||
        fundChecks == null) {
      throw StateError('Phiếu nhập thiếu thông tin nhà cung cấp hoặc thanh toán.');
    }
    if (money > 0 && BusinessLedger.fundChecks(data, method) != fundChecks) {
      throw StateError(
        'Quỹ đã được đặt số dư hoặc kiểm tra sau khi lập phiếu này. Không tự '
        'ghi khoản chi vào kỳ đã kiểm và không đổi ngày chi.',
      );
    }
    BusinessLedger.receiveWithSettlement(
      data,
      actor,
      id: id,
      productId: target,
      quantity: amount,
      unitCost: cost!,
      receiptDate: date!,
      supplierId: supplier,
      paid: money,
      method: method,
      paymentDate: paidDate,
      expectedRatio: ratio!,
      expectedUnit: unit!,
      expectedSecondaryUnit: secondaryUnit ?? '',
    );
  }

  /// Occupies the marker of a receipt the server does not hold. Every send of
  /// this receipt writes that same marker, so none of them can be applied
  /// afterwards. Changes no stock, debt or money.
  void lock(ShopData data, Actor actor, String reason) {
    if (!actor.canAdmin) {
      throw StateError('Chỉ chủ cửa hàng được khóa mã phiếu.');
    }
    if (type != paidReceipt || actor.id != actorId) {
      throw StateError('Phiếu này không được khóa mã bằng tài khoản hiện tại.');
    }
    final existing = data.audit
        .where((row) => row['id'] == markerId)
        .firstOrNull;
    if (existing != null) {
      if (isLockMarker(existing)) return;
      throw StateError('Máy chủ đã ghi phiếu này. Không khóa mã.');
    }
    if (data.stockMoves.any((row) => row['id'] == 'receipt-$id') ||
        data.businessEntries.any(
          (row) => row['id'] == 'bill-$id' || row['id'] == 'pay-$id',
        ) ||
        data.products.any((p) => p.lots.any((lot) => lot['id'] == 'LO-$id'))) {
      throw StateError('Đã có chứng từ mang mã phiếu này. Cần đối chiếu, không khóa.');
    }
    data.audit.insert(0, {
      'id': markerId,
      'actor': actorId,
      if (actor.displayName?.trim().isNotEmpty == true)
        'actorName': actor.displayName!.trim(),
      'action': 'Khóa mã phiếu nhập chưa ghi',
      'target': target,
      'detail': 'Lý do: $reason. Nội dung trên máy (không ghi vào sổ): ${encode()}',
      'at': DateTime.now().toUtc().toIso8601String(),
      'operationType': lockedReceipt,
      'operationPayload': encode(),
    });
  }
}
