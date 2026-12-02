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
  });

  static bool supports(String type) =>
      type == receipt || type == linkedReceipt || type == payment;

  bool get isReceipt => type == receipt || type == linkedReceipt;

  String get label => isReceipt ? 'Nhập kho' : 'Thu nợ';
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
      if (type == linkedReceipt) 'supplierId': supplierId,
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
      if (type == linkedReceipt) {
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
      'action': '$label offline đã đồng bộ',
      'target': target,
      'detail': 'Xác nhận giao dịch $id',
      'at': DateTime.now().toUtc().toIso8601String(),
      'operationType': type,
      'operationPayload': encode(),
    });
  }
}
