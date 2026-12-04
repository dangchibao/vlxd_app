import 'dart:convert';

import '../../domain/shop.dart';
import 'offline_checkout_command.dart';

/// Compares the checkout this device sent (or queued) with the invoice created
/// for the same request ID. Equal request IDs or totals prove nothing.
/// Returns null when [order] lacks the data needed to decide.
bool? matchesSentCheckout(
  OfflineCheckoutCommand sent,
  Map<String, dynamic> order,
) => checkoutDifferences(sent, order)?.isEmpty;

/// Names what the invoice records differently from [sent]. Empty: the same
/// transaction. Null: [order] lacks the data needed to decide.
List<String>? checkoutDifferences(
  OfflineCheckoutCommand sent,
  Map<String, dynamic> order,
) {
  try {
    final saved = order['lines'];
    if (saved is! List ||
        order['payments'] is! List ||
        ShopData.originallyHeld(order) == null) {
      return null;
    }
    final lines = [
      for (final line in sent.lines)
        CartLine(
          line.productId,
          line.area,
          note: line.note,
          saleUnit: line.saleUnit,
          saleQuantity: line.saleQuantity,
        ),
    ];
    final differences = [
      if (order['requestId'] != sent.requestId) 'Mã giao dịch',
      if (order['actor'] != sent.actorId) 'Người lập',
      ...ShopData.checkoutMismatches(
        order,
        lines: lines,
        customerId: sent.customerId,
        paid: sent.paid,
        paymentMethod: sent.paymentMethod,
        ship: sent.ship,
        discount: sent.discount,
        hold: sent.hold,
        negativeReason: sent.negativeReason,
      ),
    ];
    if (ShopData.sameLines(order, lines)) {
      for (var i = 0; i < sent.lines.length; i++) {
        final row = saved[i] as Map;
        if (row['price'] is! num || row['ratio'] is! num) return null;
        if (row['price'] != sent.lines[i].quotedPrice ||
            row['ratio'] != sent.lines[i].quotedRatio) {
          differences.add('Đơn giá hoặc quy đổi');
          break;
        }
      }
    }
    return differences;
  } catch (_) {
    return null;
  }
}

/// The invoice as it was created. A partial return rewrites lines and totals but
/// keeps the previous invoice in its ledger entry, so the chain is followed back.
/// Returns null when that chain is missing or does not belong to [order].
Future<Map<String, dynamic>?> originalInvoice(
  Map<String, dynamic> order,
  Future<Map<String, dynamic>?> Function(String entryId) ledgerEntry,
) async {
  var snapshot = order;
  final visited = <String>{};
  while (snapshot['lastPartialReturnId'] != null) {
    final id = snapshot['lastPartialReturnId'];
    if (id is! String ||
        id.isEmpty ||
        id.contains('/') ||
        !visited.add(id) ||
        visited.length > 50) {
      return null;
    }
    final entry = await ledgerEntry(id);
    if (entry == null ||
        entry['kind'] != 'partialReturn' ||
        entry['ref'] != order['id']) {
      return null;
    }
    try {
      final previous = (jsonDecode(entry['note'] as String) as Map)['original'];
      if (previous is! Map ||
          previous['id'] != order['id'] ||
          previous['requestId'] != order['requestId']) {
        return null;
      }
      snapshot = Map<String, dynamic>.from(previous);
    } catch (_) {
      return null;
    }
  }
  return snapshot;
}
