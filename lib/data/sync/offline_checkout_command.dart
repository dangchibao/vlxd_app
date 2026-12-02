import 'dart:convert';

import '../../domain/admin_epoch.dart';

class OfflineCheckoutLine {
  final String productId;
  final int area;
  final String note;

  /// Optional in older pending checkouts; empty means legacy/base unit.
  final String saleUnit;
  final String? saleQuantity;
  final num quotedPrice;
  final num quotedRatio;

  const OfflineCheckoutLine({
    required this.productId,
    required this.area,
    required this.note,
    this.saleUnit = '',
    this.saleQuantity,
    required this.quotedPrice,
    required this.quotedRatio,
  });

  Map<String, dynamic> toJson() => {
    'productId': productId,
    'area': area,
    'note': note,
    if (saleUnit.isNotEmpty) 'saleUnit': saleUnit,
    if (saleQuantity != null) 'saleQuantity': saleQuantity,
    'quotedPrice': quotedPrice,
    'quotedRatio': quotedRatio,
  };

  factory OfflineCheckoutLine.fromJson(Map<String, dynamic> json) {
    return OfflineCheckoutLine(
      productId: json['productId'] as String,
      area: json['area'] as int,
      note: json['note'] as String,
      saleUnit: json['saleUnit'] as String? ?? '',
      saleQuantity: json['saleQuantity'] as String?,
      quotedPrice: json['quotedPrice'] as num,
      quotedRatio: json['quotedRatio'] as num,
    );
  }
}

class OfflineCheckoutCommand {
  final int adminEpoch;
  final String requestId;
  final String actorId;
  final String customerId;
  final List<OfflineCheckoutLine> lines;
  final int paid;
  final String? paymentMethod;
  final int ship;
  final int discount;
  final bool hold;
  final String negativeReason;
  final DateTime createdAt;

  const OfflineCheckoutCommand({
    this.adminEpoch = 0,
    required this.requestId,
    required this.actorId,
    required this.customerId,
    required this.lines,
    required this.paid,
    this.paymentMethod,
    required this.ship,
    this.discount = 0,
    required this.hold,
    required this.negativeReason,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
    'version': 1,
    if (adminEpoch != 0) 'adminEpoch': adminEpoch,
    'requestId': requestId,
    'actorId': actorId,
    'customerId': customerId,
    'lines': lines.map((line) => line.toJson()).toList(),
    'paid': paid,
    if (paymentMethod != null) 'paymentMethod': paymentMethod,
    'ship': ship,
    if (discount > 0) 'discount': discount,
    'hold': hold,
    'negativeReason': negativeReason,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };

  String encode() => jsonEncode(toJson());

  factory OfflineCheckoutCommand.decode(String value) {
    final json = Map<String, dynamic>.from(jsonDecode(value) as Map);

    if (json['version'] != 1) {
      throw const FormatException('Phiên bản lệnh không hỗ trợ');
    }

    return OfflineCheckoutCommand(
      adminEpoch: parseAdminEpoch(json['adminEpoch']),
      requestId: json['requestId'] as String,
      actorId: json['actorId'] as String,
      customerId: json['customerId'] as String,
      lines: (json['lines'] as List)
          .map(
            (line) => OfflineCheckoutLine.fromJson(
              Map<String, dynamic>.from(line as Map),
            ),
          )
          .toList(),
      paid: json['paid'] as int,
      paymentMethod: json['paymentMethod'] as String?,
      ship: json['ship'] as int,
      discount: json['discount'] as int? ?? 0,
      hold: json['hold'] as bool,
      negativeReason: json['negativeReason'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }
}
