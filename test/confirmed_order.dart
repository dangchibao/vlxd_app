import 'package:vlxd_app/data/sync/firebase_request_verifier.dart';
import 'package:vlxd_app/data/sync/offline_checkout_command.dart';
import 'package:vlxd_app/data/sync/outbox_repository.dart';

/// A server answer holding exactly what the Outbox record [id] would send.
Future<RequestVerification> confirmedFor(
  OutboxRepository outbox,
  String id, {
  String orderId = 'DH-1',
}) async {
  final command = OfflineCheckoutCommand.decode(
    (await outbox.getById(id))!.payloadJson,
  );
  return RequestVerification(
    status: RequestVerificationStatus.confirmed,
    orderId: orderId,
    order: <String, dynamic>{
      'id': orderId,
      'requestId': command.requestId,
      'actor': command.actorId,
      'customerId': command.customerId,
      'lines': [
        for (final line in command.lines)
          <String, dynamic>{
            ...line.toJson(),
            'price': line.quotedPrice,
            'ratio': line.quotedRatio,
          },
      ],
      'payments': [
        if (command.paid > 0)
          <String, dynamic>{
            'id': '${command.requestId}-first',
            'amount': command.paid,
            'method': ?command.paymentMethod,
          },
      ],
      'ship': command.ship,
      'discount': command.discount,
      'status': command.hold ? 'Giữ hàng' : 'Đã bán',
      'negativeReason': command.negativeReason,
    },
  );
}
