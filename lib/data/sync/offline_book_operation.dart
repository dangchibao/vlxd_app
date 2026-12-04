import 'dart:convert';

import '../../domain/shop.dart';
import '../../domain/admin_epoch.dart';
import '../../domain/business_ledger.dart';
import '../../domain/money_entry.dart';
import '../local/app_database.dart';

/// A stock receipt, debt payment or money document kept in the Outbox. The
/// immutable audit marker is committed in the same Firestore transaction as the
/// business mutation.
class OfflineBookOperation {
  static const receipt = 'receive-stock.v1';
  // Older clients ignore this type instead of dispatching it without the link.
  static const linkedReceipt = 'receive-stock-ncc.v1';
  static const payment = 'collect-payment.v1';

  /// Owner receipt that records inventory, the supplier bill and what was paid.
  static const paidReceipt = 'receive-stock-paid.v1';

  /// Marker content that locks a [paidReceipt] ID the server never applied.
  static const lockedReceipt = 'void-receipt.v1';

  /// Owner money document of the shared ledger dialog; see [MoneyEntry].
  static const money = 'money-entry.v1';

  /// Marker content that locks a [money] ID the server never applied.
  static const lockedMoney = 'void-money.v1';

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

  /// [money] only.
  final MoneyEntry? entry;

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
    this.entry,
  });

  /// The business entry gets the operation ID, so the server can hold it once.
  factory OfflineBookOperation.moneySlip({
    required String id,
    required String actorId,
    required MoneyEntry entry,
    int adminEpoch = 0,
  }) => OfflineBookOperation(
    adminEpoch: adminEpoch,
    type: money,
    id: id,
    actorId: actorId,
    target: id,
    amount: entry.amount,
    entry: entry,
  );

  static bool supports(String type) =>
      type == receipt ||
      type == linkedReceipt ||
      type == paidReceipt ||
      type == payment ||
      type == money;

  /// Types that are stored before an online send and can have their ID locked.
  static bool lockable(String type) => type == paidReceipt || type == money;

  bool get isMoney => type == money;

  /// How people call this record.
  String get noun => isMoney ? 'chứng từ' : 'phiếu';

  bool get resendable => entry?.resendable ?? true;

  bool get isReceipt =>
      type == receipt || type == linkedReceipt || type == paidReceipt;

  String get label => isMoney
      ? BusinessLedger.kinds[entry!.kind]!
      : type == paidReceipt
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
    if (isMoney) 'entry': entry!.toJson(),
  });

  factory OfflineBookOperation.decode(PendingOperation row) {
    final json = jsonDecode(row.payloadJson) as Json;
    if (!supports(row.operationType) ||
        json['id'] != row.id ||
        row.id.isEmpty ||
        row.id.contains('/')) {
      throw const FormatException('Mã giao dịch offline không hợp lệ.');
    }
    if (row.operationType == money) {
      if (json['target'] != row.id) {
        throw const FormatException('Mã giao dịch offline không hợp lệ.');
      }
      return OfflineBookOperation.moneySlip(
        adminEpoch: parseAdminEpoch(json['adminEpoch']),
        id: row.id,
        actorId: json['actorId'] as String,
        entry: MoneyEntry.fromJson(
          json['entry'] as Json,
          amount: json['amount'] as int,
        ),
      );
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

  /// [fromOutbox]: this is a send of an already stored record, not the first one.
  void apply(ShopData data, Actor actor, {bool fromOutbox = false}) {
    actor.requireAccess();
    // A fund may be opened or counted at zero.
    if (actor.id != actorId ||
        amount < 0 ||
        (amount == 0 && !isMoney) ||
        !supports(type)) {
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
          isMoney
              ? 'Mã chứng từ đã được khóa trên máy chủ. Chứng từ này không còn '
                    'ghi được.'
              : 'Mã phiếu đã được khóa trên máy chủ. Phiếu này không còn ghi được.',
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
    if (isMoney) {
      _applyMoney(data, actor, fromOutbox);
    } else if (isReceipt) {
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
      'action': isMoney
          ? 'Xác nhận chứng từ ${label.toLowerCase()}'
          : type == paidReceipt
          ? 'Xác nhận phiếu nhập có công nợ'
          : '$label offline đã đồng bộ',
      'target': target,
      'detail': 'Xác nhận giao dịch $id',
      'at': DateTime.now().toUtc().toIso8601String(),
      'operationType': type,
      'operationPayload': encode(),
    });
  }

  String get _lockType => isMoney ? lockedMoney : lockedReceipt;

  /// Whether [marker] is the lock of exactly this record.
  bool isLockMarker(Map<dynamic, dynamic> marker) =>
      lockable(type) &&
      marker['id'] == markerId &&
      marker['actor'] == actorId &&
      marker['operationType'] == _lockType &&
      marker['operationPayload'] == encode();

  void _applyMoney(ShopData data, Actor actor, bool fromOutbox) {
    final slip = entry!;
    slip.requireConditions(data, resend: fromOutbox);
    BusinessLedger.add(
      data,
      actor,
      id: id,
      kind: slip.kind,
      ref: slip.ref,
      label: slip.label,
      amount: slip.amount,
      method: slip.method,
      note: slip.note,
      date: slip.date,
    );
  }

  /// Why this device must not make [next] while [unsettled] records remain.
  static String? moneyBlock(
    MoneyEntry next,
    Iterable<PendingOperation> unsettled,
  ) {
    const resolve =
        ' Kiểm tra, gửi lại hoặc khóa mã trong "Trạng thái đồng bộ" trước.';
    for (final row in unsettled) {
      if (row.operationType != money && row.operationType != paidReceipt) {
        continue;
      }
      final String? subject;
      final Set<String> funds;
      try {
        final held = OfflineBookOperation.decode(row);
        if (held.isMoney) {
          subject = held.entry!.subject;
          funds = held.entry!.funds;
        } else {
          subject = MoneyEntry.supplierSubject(held.supplierId!);
          funds = (held.paid ?? 0) > 0 ? {held.paymentMethod!} : const {};
        }
      } catch (_) {
        return 'Máy này có chứng từ tiền chưa xác minh không đọc được.$resolve';
      }
      if (subject == next.subject) {
        return 'Máy này còn chứng từ cùng nhóm chưa xác minh.$resolve';
      }
      if (next.isCheckpoint && funds.intersection(next.funds).isNotEmpty) {
        return 'Quỹ này còn khoản tiền chưa xác minh trên máy.$resolve';
      }
    }
    return null;
  }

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

  /// Occupies the marker of a record the server does not hold. Every send of
  /// this record writes that same marker, so none of them can be applied
  /// afterwards. Changes no stock, debt, salary or money.
  void lock(ShopData data, Actor actor, String reason) {
    if (!actor.canAdmin) {
      throw StateError('Chỉ chủ cửa hàng được khóa mã $noun.');
    }
    if (!lockable(type) || actor.id != actorId) {
      throw StateError(
        '${isMoney ? 'Chứng từ' : 'Phiếu'} này không được khóa mã bằng tài '
        'khoản hiện tại.',
      );
    }
    final existing = data.audit
        .where((row) => row['id'] == markerId)
        .firstOrNull;
    if (existing != null) {
      if (isLockMarker(existing)) return;
      throw StateError('Máy chủ đã ghi $noun này. Không khóa mã.');
    }
    final written = isMoney
        ? data.businessEntries.any((row) => row['id'] == id)
        : data.stockMoves.any((row) => row['id'] == 'receipt-$id') ||
              data.businessEntries.any(
                (row) => row['id'] == 'bill-$id' || row['id'] == 'pay-$id',
              ) ||
              data.products.any(
                (p) => p.lots.any((lot) => lot['id'] == 'LO-$id'),
              );
    if (written) {
      throw StateError('Đã có chứng từ mang mã $noun này. Cần đối chiếu, không khóa.');
    }
    data.audit.insert(0, {
      'id': markerId,
      'actor': actorId,
      if (actor.displayName?.trim().isNotEmpty == true)
        'actorName': actor.displayName!.trim(),
      'action': isMoney
          ? 'Khóa mã chứng từ tiền chưa ghi'
          : 'Khóa mã phiếu nhập chưa ghi',
      'target': target,
      'detail': 'Lý do: $reason. Nội dung trên máy (không ghi vào sổ): ${encode()}',
      'at': DateTime.now().toUtc().toIso8601String(),
      'operationType': _lockType,
      'operationPayload': encode(),
    });
  }
}
