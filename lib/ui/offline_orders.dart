// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../controllers/shop_controller.dart';
import '../data/local/app_database.dart';
import '../data/sync/offline_checkout_command.dart';
import '../data/sync/outbox_repository.dart';
import '../data/sync/outbox_reconciler.dart';
import '../data/sync/offline_book_operation.dart';
import '../data/sync/auto_sync_coordinator.dart';
import '../data/sync/firebase_request_verifier.dart';
import '../data/sync/manual_outbox.dart';
import '../domain/business_ledger.dart';
import '../domain/shop.dart' show CartLine, lineMoney;
import 'app.dart' show moneyVoucherCode, readableDocumentCode;

/// Các giao dịch đã lưu trên thiết bị. Chỉ gửi, bỏ hoặc đóng một bản ghi khi
/// người dùng yêu cầu đúng bản ghi đó, qua [ManualOutbox]. Không xóa bản ghi.
class OfflineOrdersPage extends StatefulWidget {
  const OfflineOrdersPage({super.key});

  @override
  State<OfflineOrdersPage> createState() => _OfflineOrdersPageState();
}

/// Which transactions this screen lists. The Outbox stays on the device that
/// created it and is never copied or sent from another device.
const _scopeText =
    'Chỉ hiện giao dịch được lưu chờ gửi trên chính máy này, bằng tài khoản '
    'đang đăng nhập. Giao dịch của máy khác không hiện ở đây. Giao dịch gửi '
    'thành công ngay khi tạo không lưu ở đây, xem trong các mục như Hóa đơn. '
    'Trên iPhone, ứng dụng ngoài màn hình chính và Safari lưu riêng.';

class _OfflineOrdersPageState extends State<OfflineOrdersPage> {
  late Stream<List<PendingOperation>> _operations;
  String _searchText = '';
  String _statusFilter = 'active';

  bool _acting = false;

  bool get _canAct => Get.isRegistered<ManualOutbox>();

  bool get _isOwner =>
      Get.isRegistered<ShopController>() &&
      Get.find<ShopController>().actor?.canAdmin == true;

  /// Bản không tự gửi: giao dịch chờ cũng phải do người dùng gửi.
  bool get _manualOnly => !Get.isRegistered<AutoSyncCoordinator>();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _operations = _watchOperations();
    if (_canAct) {
      Get.find<ManualOutbox>().recoverInterrupted().ignore();
    }
  }

  bool _canSend(PendingOperation row) =>
      _canAct &&
      !OutboxRepository.isConflict(row) &&
      (row.operationType != OfflineBookOperation.money ||
          OfflineBookOperation.decode(row).resendable) &&
      // An over-stock sale is never sent unattended, so it is always offered.
      (row.status == 'failed' ||
          (row.status == 'pending' &&
              (_manualOnly || _shortReason(row).isNotEmpty)));

  /// The saved reason of an over-stock sale; empty for anything else.
  String _shortReason(PendingOperation row) =>
      row.operationType == 'checkout.v1'
      ? OfflineCheckoutCommand.decode(row.payloadJson).negativeReason.trim()
      : '';

  /// What such a sale is short of, against the data now on this device.
  String _shortage(PendingOperation row) {
    if (_shortReason(row).isEmpty) return '';
    final data = Get.find<ShopController>().data;
    try {
      return data
          .shortageLines(
            data.shortages([
              for (final line
                  in OfflineCheckoutCommand.decode(row.payloadJson).lines)
                CartLine(line.productId, line.area),
            ]),
          )
          .join('\n');
    } on StateError {
      return '';
    }
  }

  String _sendLabel(PendingOperation row) =>
      row.status == 'failed' ? 'Xác minh và gửi lại' : 'Gửi giao dịch này';

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 6)),
    );
  }

  /// Bỏ tiền tố kỹ thuật của lỗi trước khi hiện cho người dùng.
  String _errorText(Object error) => '$error'
      .replaceFirst(RegExp(r'^(Error: )?Dart exception: '), '')
      .replaceFirst(RegExp(r'^(Bad state: |Invalid argument\(s\): |Exception: )'), '');

  /// Chạy một thao tác của người dùng; không cho bấm chồng.
  Future<void> _act(Future<String?> Function() action) async {
    if (_acting) return;
    _acting = true;
    try {
      final message = await action();
      if (message != null) _say(message);
    } catch (error) {
      _say(_errorText(error));
    } finally {
      _acting = false;
    }
  }

  Stream<List<PendingOperation>> _watchOperations() {
    if (!Get.isRegistered<OutboxRepository>()) {
      throw StateError('Outbox chưa được khởi tạo trên thiết bị này.');
    }
    if (!Get.isRegistered<ShopController>()) {
      throw StateError('Phiên bán hàng chưa sẵn sàng.');
    }
    final actor = Get.find<ShopController>().actor;
    if (actor == null) {
      throw StateError('Vui lòng đăng nhập để xem đơn offline.');
    }

    final outbox = Get.find<OutboxRepository>();
    return outbox.db.select(outbox.db.pendingOperations).watch().map((all) {
      final visible = <PendingOperation>[];
      visible.addAll(
        all.where((row) => offlineOperationOwner(row) == actor.id),
      );
      visible.sort((a, b) {
        final byDate = b.createdAt.compareTo(a.createdAt);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
      return visible;
    });
  }

  // Tên chỉ được tra từ dữ liệu hiện có trên máy, không gọi Firebase.
  // Các đơn cũ chưa lưu snapshot tên nên tên hiện tại có thể khác lúc bán.
  String _customerName(String id) {
    if (id.isEmpty) return 'Khách lẻ';
    final customers = Get.find<ShopController>().data.customers;
    for (final customer in customers) {
      if (customer['id'] == id) {
        final name = (customer['name'] as String? ?? '').trim();
        if (name.isNotEmpty) return name;
      }
    }
    return 'Chưa có tên khách hàng';
  }

  String _sendNote(PendingOperation row) {
    if (OfflineBookOperation.isReturnType(row.operationType)) {
      final command = OfflineBookOperation.decode(row);
      return 'Phiếu trả ${_slipCode(command)} được gửi đúng nội dung đã lưu: giữ '
          'mã, số lượng, tiền và ngày ${_isoDay(command.slip!.date)}. Máy chủ '
          'được kiểm tra trước: nếu đã có thì không ghi thêm. Không ghi nếu đơn '
          'hoặc phiếu nhập, công nợ, lô hàng hay quỹ liên quan đã đổi sau khi '
          'lập phiếu.\n\nKhông gửi nếu lượt trả này đã được ghi tay, kể cả trên '
          'máy khác.';
    }
    if (row.operationType == OfflineBookOperation.money) {
      final command = OfflineBookOperation.decode(row);
      return 'Chứng từ ${_slipCode(command)} được gửi đúng nội dung đã lưu: giữ '
          'mã, số tiền, quỹ và ngày ${_isoDay(command.entry!.date)}. Máy chủ '
          'được kiểm tra trước: nếu đã có thì không ghi thêm. Không ghi nếu quỹ '
          'đã được đặt số dư hoặc kiểm tra, công nợ hay kỳ lương đã đổi, hoặc đã '
          'có chứng từ giống được ghi sau đó.\n\nKhông gửi nếu khoản này đã được '
          'ghi tay, kể cả trên máy khác.';
    }
    if (row.operationType != OfflineBookOperation.paidReceipt) {
      final reason = _shortReason(row);
      final shortage = _shortage(row);
      return '${reason.isEmpty ? '' : '${shortage.isEmpty ? '' : '$shortage\n'}Lý do bán vượt tồn: $reason\n\n'}'
          'Giao dịch ${_shortReference(row.id)} được gửi đúng nội dung đã lưu, '
          'giữ nguyên mã. Máy chủ được kiểm tra trước: nếu đã có thì không gửi '
          'thêm.\n\nKhông gửi nếu bạn đã bán lại hoặc ghi tay giao dịch này.';
    }
    final command = OfflineBookOperation.decode(row);
    return 'Phiếu ${_receiptCode(command)} được gửi đúng nội dung đã lưu: giữ mã, '
        'ngày nhập ${_day(command.date)}'
        '${command.paid! > 0 ? ', ngày chi ${_isoDay(command.paidDate!)}' : ''}. '
        'Máy chủ được kiểm tra trước: nếu đã có thì không ghi thêm. Phiếu không '
        'được ghi nếu mã hàng đã được kiểm kho sau khi lập phiếu.\n\n'
        'Không gửi nếu bạn đã nhập tay phiếu này.';
  }

  Future<void> _retry(PendingOperation row) => _act(() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          _shortage(row).isEmpty
              ? '${_sendLabel(row)}?'
              : 'Không đủ tồn kho. Bạn có muốn tiếp tục bán?',
        ),
        content: SingleChildScrollView(child: Text(_sendNote(row))),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            key: const ValueKey('confirm-offline-send'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Gửi'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return null;
    _say('Đang kiểm tra máy chủ…');
    return Get.find<ManualOutbox>().send(row.id);
  });

  /// Chủ cửa hàng đóng một bản ghi khác với máy chủ, sau khi đối chiếu.
  Future<void> _close(String id) => _act(() async {
    final actions = Get.find<ManualOutbox>();
    final found = await actions.review(id);
    final status = found.verification.status;
    if (status == RequestVerificationStatus.uncertain) {
      return 'Chưa đọc được máy chủ. Hãy thử lại khi có mạng.';
    }
    if (status == RequestVerificationStatus.confirmed) {
      return actions.close(id, 'Nội dung khớp với máy chủ');
    }
    if (status != RequestVerificationStatus.conflict) {
      return 'Máy chủ chưa có đơn này. Chưa đủ căn cứ để đóng, bản ghi được giữ nguyên.';
    }
    if (!mounted) return null;
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => _closeDialog(found),
    );
    if (reason == null || !mounted) return null;
    return actions.close(id, reason);
  });

  /// Chủ cửa hàng đóng một đơn máy chủ không có và không còn lối ra khác.
  Future<void> _abandon(String id) => _act(() async {
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => const _ReasonDialog(
        title: 'Đóng đơn chưa có trên máy chủ',
        fieldLabel: 'Đã xử lý thế nào',
        fieldKey: ValueKey('abandon-offline-reason'),
        confirmKey: ValueKey('confirm-offline-abandon'),
        confirmLabel: 'Khóa mã và đóng',
        children: [
          Text(
            'Chỉ đóng khi máy chủ không có đơn này. Mã đơn bị khóa nên các lần '
            'gửi cũ không ghi được nữa. Không tạo hóa đơn, không đổi tồn kho '
            'hay tiền. Nếu hàng đã giao hoặc tiền đã thu, phải lập đơn mới.',
          ),
          SizedBox(height: 8),
        ],
      ),
    );
    if (reason == null || !mounted) return null;
    return Get.find<ManualOutbox>().abandon(id, reason);
  });

  Future<void> _cancel(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bỏ giao dịch chờ đồng bộ?'),
        content: const Text(
          'Giao dịch sẽ được giữ trong lịch sử trên máy. Bạn có thể nhập lại theo thông tin đã đối chiếu.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Bỏ giao dịch'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _act(() async {
      await Get.find<ManualOutbox>().cancel(id);
      return null;
    });
  }

  /// Chủ cửa hàng khóa mã một phiếu nhập máy chủ chưa ghi.
  Future<void> _lock(PendingOperation row) => _act(() async {
    final command = OfflineBookOperation.decode(row);
    final noun = command.noun;
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => _ReasonDialog(
        title: 'Khóa mã $noun ${_slipCode(command)}',
        fieldLabel: 'Lý do khóa mã',
        fieldKey: const ValueKey('lock-offline-reason'),
        confirmKey: const ValueKey('confirm-offline-lock'),
        confirmLabel: 'Khóa mã và đóng',
        children: [
          Text(
            'Máy chủ được kiểm tra trước. Nếu đã có $noun thì chỉ xác nhận, '
            'không khóa. Nếu chưa có, máy chủ ghi một dòng nhật ký chiếm mã '
            '$noun: $noun này không bao giờ ghi được nữa, kể cả yêu cầu đang '
            'đến muộn.\n\n'
            '${command.isMoney
                ? 'Khóa mã không đổi quỹ, công nợ hay lương. Nếu khoản tiền đã thực hiện, hãy lập chứng từ mới sau khi khóa.'
                : command.isReturn
                ? 'Khóa mã không đổi tồn kho, công nợ hay quỹ. Nếu hàng hoặc tiền đã chuyển thật, hãy lập phiếu trả mới sau khi khóa.'
                : 'Khóa mã không đổi tồn kho, công nợ hay quỹ. Nếu hàng đã về, hãy lập phiếu nhập mới sau khi khóa.'}',
          ),
        ],
      ),
    );
    if (reason == null || !mounted) return null;
    _say('Đang kiểm tra máy chủ…');
    return Get.find<ManualOutbox>().lockReceipt(row.id, reason);
  });

  String _receiptCode(OfflineBookOperation command) =>
      readableDocumentCode('PN', 'receipt-${command.id}');

  String _slipCode(OfflineBookOperation command) => command.isMoney
      ? moneyVoucherCode(command.entry!.kind, command.id)
      : command.isReturn
      ? moneyVoucherCode(command.slip!.kind, command.id)
      : _receiptCode(command);

  /// What was stored on this device for a goods return.
  List<String> _returnLines(OfflineBookOperation command) {
    final slip = command.slip!;
    return [
      'Loại: ${command.label}',
      slip.isSupplier
          ? 'Nhà cung cấp: ${slip.label}'
          : 'Đơn: ${slip.ref} · dòng hàng ${slip.lineIndex! + 1}',
      'Số lượng trả: ${NumberFormat('#,##0.####', 'vi_VN').format(slip.quantity / 10000)}',
      '${slip.isSupplier ? 'Giảm nợ nhà cung cấp' : 'Giảm giá trị đơn'}: ${_money(slip.credit)}',
      '${slip.isSupplier ? 'Tiền đã nhận lại' : 'Tiền đã hoàn khách'}: ${_money(slip.refund)}'
          '${slip.refund > 0 ? ' (${_fundName(slip.method)})' : ''}',
      'Ngày chứng từ: ${_isoDay(slip.date)}',
      'Lý do: ${slip.reason.trim()}',
      'Lập lúc: ${_date(slip.createdAt)}',
    ];
  }

  String _fundName(String method) =>
      method == 'bank' ? 'Ngân hàng' : 'Tiền mặt';

  /// What was stored on this device; nothing is recalculated from newer data.
  List<String> _moneyLines(OfflineBookOperation command) {
    final slip = command.entry!;
    final bill = slip.kind == 'supplierPay'
        ? BusinessLedger.of(
            Get.find<ShopController>().data,
            'supplierBill',
          ).where((row) => row['id'] == slip.ref).firstOrNull
        : null;
    return [
      'Loại: ${command.label}',
      'Nội dung: ${slip.label}',
      'Số tiền: ${_money(slip.amount)}',
      slip.kind == 'fundTransfer'
          ? 'Chuyển từ ${_fundName(slip.method)}'
          : 'Quỹ: ${_fundName(slip.method)}',
      if (slip.kind == 'supplierPay') ...[
        if (bill != null)
          'Phiếu nhập: ${readableDocumentCode('PN', bill['ref'])}',
        'Còn phải trả lúc lập: ${_money(slip.due!)}',
      ],
      if (slip.kind == 'salaryPay') ...[
        'Kỳ lương: ${slip.party}',
        'Đã chi lúc lập: ${_money(slip.advance!)} / ${_money(slip.salary!)}',
      ],
      'Ngày chứng từ: ${_isoDay(slip.date)}',
      if (slip.note.trim().isNotEmpty) 'Ghi chú: ${slip.note.trim()}',
      'Lập lúc: ${_date(slip.createdAt)}',
    ];
  }

  String _unverifiedWarning(OfflineBookOperation command) => command.isReturn
      ? 'CHƯA XÁC MINH: máy chủ có thể đã ghi phiếu trả này. Không lập lại và '
            'không hoàn tiền hay xuất hàng lần nữa. Hãy kiểm tra trước, rồi gửi '
            'lại đúng phiếu này hoặc để chủ cửa hàng khóa mã.'
      : !command.isMoney
      ? 'CHƯA XÁC MINH: máy chủ có thể đã ghi phiếu này. Không nhập lại. Hãy '
            'kiểm tra trước, rồi gửi lại đúng phiếu này hoặc để chủ cửa hàng '
            'khóa mã.'
      : command.resendable
      ? 'CHƯA XÁC MINH: máy chủ có thể đã ghi chứng từ này. Không lập lại. Hãy '
            'kiểm tra trước, rồi gửi lại đúng chứng từ này hoặc để chủ cửa hàng '
            'khóa mã.'
      : 'CHƯA XÁC MINH: máy chủ có thể đã ghi chứng từ này. Không lập lại; loại '
            'này không gửi lại. Hãy kiểm tra; nếu máy chủ chưa có, chủ cửa hàng '
            'khóa mã rồi đếm tiền và lập lại.';

  String _day(DateTime? value) => value == null
      ? ''
      : DateFormat('dd/MM/yyyy').format(value);

  String _isoDay(String value) => _day(DateTime.tryParse(value));

  String _supplierName(String? id) {
    final rows = BusinessLedger.suppliers(Get.find<ShopController>().data);
    for (final row in rows) {
      if (row['id'] == id) return '${row['label']}';
    }
    return 'Nhà cung cấp không còn trong danh mục';
  }

  String _quantity(OfflineBookOperation command) =>
      '${NumberFormat('#,##0.####', 'vi_VN').format(command.amount / 10000)} '
      '${command.unit}';

  /// Chỉ đọc nội dung đã lưu trên máy; không tính lại theo giá hiện tại.
  List<String> _receiptLines(OfflineBookOperation command) {
    final total = lineMoney(command.amount, command.cost!);
    final paid = command.paid!;
    return [
      'Sản phẩm: ${_productName(command.target)}',
      'Nhà cung cấp: ${_supplierName(command.supplierId)}',
      'Số lượng: ${_quantity(command)}',
      'Giá nhập: ${_money(command.cost!)} / ${command.unit}',
      'Tổng tiền hàng: ${_money(total)}',
      'Đã trả khi nhập: ${_money(paid)}'
          '${paid > 0 ? ' (${command.paymentMethod == 'bank' ? 'chuyển khoản' : 'tiền mặt'}, ngày ${_isoDay(command.paidDate!)})' : ''}',
      'Còn nợ nhà cung cấp: ${_money(total - paid)}',
      'Ngày nhập: ${_day(command.date)}',
      if (command.createdAt != null)
        'Lập phiếu lúc: ${_date(command.createdAt!)}',
    ];
  }

  void _showReceipt(PendingOperation row) {
    final command = OfflineBookOperation.decode(row);
    var checking = false;
    String? result;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(
            command.isMoney
                ? 'Chứng từ ${_slipCode(command)}'
                : command.isReturn
                ? 'Phiếu trả ${_slipCode(command)}'
                : 'Phiếu nhập ${_receiptCode(command)}',
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Trạng thái: ${_rowStatus(row)}'),
                  for (final line
                      in command.isMoney
                          ? _moneyLines(command)
                          : command.isReturn
                          ? _returnLines(command)
                          : _receiptLines(command))
                    Text(line),
                  if (row.lastError?.isNotEmpty == true)
                    Text('Ghi chú đồng bộ: ${row.lastError}'),
                  if (row.status == 'failed') ...[
                    const SizedBox(height: 8),
                    Text(
                      _unverifiedWarning(command),
                      style: const TextStyle(
                        color: Color(0xFF8A3B00),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  if (_canAct && !_isOwner && ManualOutbox.canLock(row))
                    Text('Chỉ chủ cửa hàng được khóa mã ${command.noun}.'),
                  if (result != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      result!,
                      key: const ValueKey('offline-receipt-result'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            if (_canSend(row))
              TextButton(
                key: const ValueKey('send-offline-receipt'),
                onPressed: checking
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _retry(row);
                      },
                child: Text(_sendLabel(row)),
              ),
            if (_canAct && _isOwner && ManualOutbox.canLock(row))
              TextButton(
                key: const ValueKey('lock-offline-receipt'),
                onPressed: checking
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _lock(row);
                      },
                child: Text('Khóa mã ${command.noun}'),
              ),
            if (_canAct && row.status == 'failed')
              OutlinedButton.icon(
                key: const ValueKey('check-offline-receipt'),
                onPressed: checking
                    ? null
                    : () async {
                        update(() => checking = true);
                        String message;
                        try {
                          message = await Get.find<ManualOutbox>().check(row.id);
                        } catch (error) {
                          message = _errorText(error);
                        }
                        if (!ctx.mounted) return;
                        final current = await Get.find<OutboxRepository>()
                            .getById(row.id);
                        if (!ctx.mounted) return;
                        if (current?.status != 'failed') {
                          Navigator.pop(ctx);
                          _say(message);
                          return;
                        }
                        update(() {
                          checking = false;
                          result = message;
                        });
                      },
                icon: checking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_done_outlined),
                label: const Text('Kiểm tra trên Firebase'),
              ),
            if (_canAct && _isOwner && command.isReceipt &&
                row.status == 'pending' && OutboxRepository.canCancel(row))
              TextButton(
                onPressed: checking
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _cancel(row.id);
                      },
                child: const Text('Bỏ phiếu'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _receiptTile(PendingOperation row, OfflineBookOperation command) {
    final total = lineMoney(command.amount, command.cost!);
    return Card(
      child: ListTile(
        key: ValueKey('offline-receipt-${row.id}'),
        title: Text('Phiếu nhập ${_receiptCode(command)}'),
        subtitle: Text(
          '${_productName(command.target)} • ${_quantity(command)}\n'
          '${_money(total)} · đã trả ${_money(command.paid!)} · ${_rowStatus(row)}',
        ),
        isThreeLine: true,
        trailing: Icon(
          Icons.circle,
          size: 15,
          color: _statusColor(row.status),
        ),
        onTap: () => _showReceipt(row),
      ),
    );
  }

  Widget _moneyTile(PendingOperation row, OfflineBookOperation command) => Card(
    child: ListTile(
      key: ValueKey('offline-money-${row.id}'),
      title: Text('${command.label} ${_slipCode(command)}'),
      subtitle: Text(
        '${command.entry!.label}\n'
        '${_money(command.amount)} · ${_rowStatus(row)}',
      ),
      isThreeLine: true,
      trailing: Icon(Icons.circle, size: 15, color: _statusColor(row.status)),
      onTap: () => _showReceipt(row),
    ),
  );

  Widget _returnTile(PendingOperation row, OfflineBookOperation command) => Card(
    child: ListTile(
      key: ValueKey('offline-return-${row.id}'),
      title: Text('${command.label} ${_slipCode(command)}'),
      subtitle: Text(
        '${command.slip!.label}\n'
        '${_money(command.slip!.credit + command.slip!.refund)} · ${_rowStatus(row)}',
      ),
      isThreeLine: true,
      trailing: Icon(Icons.circle, size: 15, color: _statusColor(row.status)),
      onTap: () => _showReceipt(row),
    ),
  );

  Widget _bookTile(PendingOperation row) {
    final command = OfflineBookOperation.decode(row);
    if (command.isReturn) return _returnTile(row, command);
    if (command.type == OfflineBookOperation.paidReceipt) {
      return _receiptTile(row, command);
    }
    if (command.isMoney) return _moneyTile(row, command);
    final detail = command.type == OfflineBookOperation.payment
        ? 'Đơn ${command.target} • ${_money(command.amount)}'
        : '${_productName(command.target)} • ${command.amount / 10000} ${command.unit}';
    return Card(
      child: ListTile(
        title: Text('${command.label} • ${_shortReference(row.id)}'),
        subtitle: Text(
          '$detail\n${_rowStatus(row)}'
          '${row.lastError?.startsWith(OutboxRepository.unverifiedPrefix) == true ? '\nMáy chủ có thể đã ghi. Hãy kiểm tra trước khi nhập lại.' : ''}',
        ),
        trailing: _canAct
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (command.isReceipt && row.status == 'failed')
                    IconButton(
                      tooltip: 'Kiểm tra trên máy chủ',
                      onPressed: () => _act(
                        () => Get.find<ManualOutbox>().check(row.id),
                      ),
                      icon: const Icon(Icons.fact_check_outlined),
                    ),
                  if (_canSend(row))
                    IconButton(
                      tooltip: _sendLabel(row),
                      onPressed: () => _retry(row),
                      icon: const Icon(Icons.sync),
                    ),
                  if (OutboxRepository.canCancel(row))
                    IconButton(
                      tooltip: 'Bỏ giao dịch',
                      onPressed: () => _cancel(row.id),
                      icon: const Icon(Icons.close),
                    ),
                ],
              )
            : null,
      ),
    );
  }

  String _staffName(String id) {
    final actor = Get.find<ShopController>().actor;
    if (actor != null && actor.id == id) {
      final name = actor.displayName?.trim() ?? '';
      if (name.isNotEmpty) return name;
    }
    return 'Chưa có tên nhân viên đã lưu';
  }

  String _productName(String id) {
    final products = Get.find<ShopController>().data.products;
    for (final product in products) {
      if (product.id == id) {
        return '${product.name} ${product.size}'.trim();
      }
    }
    return 'Sản phẩm không còn trong danh mục';
  }

  // Chỉ là mã tham chiếu dễ nhìn, KHÔNG thay thế requestId duy nhất.
  String _shortReference(String id) {
    final fragment = id.replaceAll('-', '').toUpperCase();
    return 'OFF-${fragment.length > 8 ? fragment.substring(0, 8) : fragment}';
  }

  String _money(num amount) =>
      '${NumberFormat.decimalPattern('vi_VN').format(amount)} đ';

  String _rowStatus(PendingOperation row) => OutboxRepository.isConflict(row)
      ? 'Cần đối chiếu'
      : OutboxRepository.isReconciled(row)
      ? 'Đã đối chiếu và đóng'
      : OutboxRepository.isLocked(row)
      ? 'Đã khóa mã và đóng'
      : OutboxRepository.isAbandoned(row)
      ? 'Đã đóng, không có trên máy chủ'
      : _statusText(row.status);

  String _statusText(String status) => switch (status) {
    'pending' => 'Chờ đồng bộ',
    'syncing' => 'Đang xử lý',
    'failed' => 'Cần xác minh',
    'synced' => 'Server đã xác nhận',
    'cancelled' => 'Đã bỏ trên máy',
    _ => 'Trạng thái: $status',
  };

  Color _statusColor(String status) => switch (status) {
    'pending' => const Color(0xFFAA6900),
    'syncing' => const Color(0xFF086EEB),
    'failed' => const Color(0xFFB3261E),
    'synced' => const Color(0xFF168366),
    _ => Colors.grey,
  };

  String _date(DateTime value) {
    final local = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  // Phiếu đối chiếu là bản ghi chẩn đoán, không phải hóa đơn hay lệnh gửi lại.
  // Chỉ chứa mã kỹ thuật và thông tin của giao dịch để quản lý đối chiếu.
  String _reviewReport(
    PendingOperation operation,
    OfflineCheckoutCommand command,
  ) {
    final lines = <String>[
      'VLXD BAY HAI - PHIEU DOI CHIEU DON OFFLINE',
      'KHONG PHAI HOA DON - KHONG TU GUI LAI',
      'Ma tham chieu: ${_shortReference(operation.id)}',
      'Request ID: ${operation.id}',
      'Trang thai tren may: ${_rowStatus(operation)}',
      'So lan thu: ${operation.attempts}',
      'Thoi diem luu: ${_date(operation.createdAt)}',
      'Ma khach hang: ${command.customerId}',
      'UID nhan vien: ${command.actorId}',
      'Da thu: ${_money(command.paid)}',
      'Phi giao hang: ${_money(command.ship)}',
      if (command.discount > 0) 'Giam gia: ${_money(command.discount)}',
      'Giu hang: ${command.hold ? 'Co' : 'Khong'}',
      'San pham:',
      for (final line in command.lines)
        '- ${line.productId} | so luong quy doi ${line.area} | '
            'don gia ${_money(line.quotedPrice)} | he so ${line.quotedRatio}',
      if (operation.lastError != null && operation.lastError!.isNotEmpty)
        'Loi dong bo: ${operation.lastError}',
      'DOI CHIEU REQUEST ID VA TON KHO TREN FIREBASE TRUOC KHI XU LY.',
    ];
    return lines.join('\n');
  }

  void _showDetails(PendingOperation operation) {
    final command = OfflineCheckoutCommand.decode(operation.payloadJson);
    var verifying = false;
    String? verifyMessage;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, updateDialog) => AlertDialog(
          title: const Text('Chi tiết đơn offline'),
          content: SizedBox(
            width: 550,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Mã tham chiếu: ${_shortReference(operation.id)}'),
                  SelectableText('Request ID (kỹ thuật): ${operation.id}'),
                  const SizedBox(height: 8),
                  Text('Trạng thái: ${_rowStatus(operation)}'),
                  if (operation.status == 'failed') ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF2E8),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        OutboxRepository.isConflict(operation)
                            ? 'CẦN ĐỐI CHIẾU: máy chủ có hóa đơn cùng mã nhưng nội '
                                  'dung khác bản dưới đây. Bản trên máy được giữ '
                                  'nguyên và không gửi lại. So sánh với hóa đơn trên '
                                  'Firebase, xử lý phần chênh, rồi bấm "Kết thúc '
                                  'đối chiếu".'
                            : 'CẦN KIỂM TRA: Không tự tạo lại đơn. Quản lý cần đối chiếu '
                                  'Request ID trên Firebase và xác minh hóa đơn, tồn kho '
                                  'trước khi quyết định xử lý.',
                        style: const TextStyle(
                          color: Color(0xFF8A3B00),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  if (verifyMessage != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      verifyMessage!,
                      key: const ValueKey('offline-verification-result'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                  Text('Số lần thử đồng bộ: ${operation.attempts}'),
                  Text('Lưu lúc: ${_date(operation.createdAt)}'),
                  Text('Khách hàng: ${_customerName(command.customerId)}'),
                  Text('Mã khách hàng: ${command.customerId}'),
                  Text('Nhân viên: ${_staffName(command.actorId)}'),
                  Text('UID nhân viên: ${command.actorId}'),
                  Text('Tiền đã thu: ${_money(command.paid)}'),
                  Text('Phí giao hàng: ${_money(command.ship)}'),
                  if (command.discount > 0)
                    Text('Giảm giá: ${_money(command.discount)}'),
                  Text('Giữ hàng / đặt cọc: ${command.hold ? 'Có' : 'Không'}'),
                  if (command.negativeReason.isNotEmpty)
                    Text('Lý do bán vượt tồn: ${command.negativeReason}'),
                  if (operation.lastError != null &&
                      operation.lastError!.isNotEmpty)
                    Text('Ghi chú đồng bộ: ${operation.lastError}'),
                  const Divider(height: 24),
                  const Text(
                    'Sản phẩm (giá và quy đổi tại lúc lưu)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final line in command.lines)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_productName(line.productId)),
                      subtitle: Text(
                        'Mã sản phẩm: ${line.productId}\n'
                        'Số lượng quy đổi: ${line.area}\n'
                        'Đơn giá khi lưu: ${_money(line.quotedPrice)} / đơn vị\n'
                        'Hệ số quy đổi: ${line.quotedRatio}'
                        '${line.note.isEmpty ? '' : '\nGhi chú: ${line.note}'}',
                      ),
                    ),
                  if (ManualOutbox.canClose(operation) && !_isOwner)
                    const Text(
                      'Chỉ chủ cửa hàng được kết thúc đối chiếu. Bản ghi được giữ nguyên.',
                    ),
                  const SizedBox(height: 8),
                  const Text(
                    'Đây là lệnh lưu trên thiết bị. Chưa được coi là hóa đơn '
                    'hoàn tất nếu server chưa xác nhận.',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (OutboxRepository.canCancel(operation) && _canAct)
              TextButton(
                onPressed: verifying
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _cancel(operation.id);
                      },
                child: const Text('Bỏ giao dịch'),
              ),
            if (_canSend(operation))
              TextButton(
                key: const ValueKey('send-offline-order'),
                onPressed: verifying
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _retry(operation);
                      },
                child: Text(_sendLabel(operation)),
              ),
            if (_canAct && _isOwner && ManualOutbox.canAbandon(operation))
              TextButton(
                key: const ValueKey('abandon-offline-order'),
                onPressed: verifying
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _abandon(operation.id);
                      },
                child: const Text('Đóng đơn chưa có'),
              ),
            if (_canAct && _isOwner && ManualOutbox.canClose(operation))
              TextButton(
                key: const ValueKey('close-offline-order'),
                onPressed: verifying
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _close(operation.id);
                      },
                child: const Text('Kết thúc đối chiếu'),
              ),
            if (operation.status == 'failed')
              OutlinedButton.icon(
                key: const ValueKey('verify-offline-failed-order'),
                onPressed: verifying
                    ? null
                    : () async {
                        updateDialog(() {
                          verifying = true;
                          verifyMessage = null;
                        });
                        String message;
                        var confirmed = false;
                        try {
                          if (!Get.isRegistered<OutboxReconciler>() ||
                              !Get.isRegistered<OutboxRepository>() ||
                              !Get.isRegistered<ShopController>()) {
                            throw StateError(
                              'Chưa sẵn sàng xác minh Firebase.',
                            );
                          }
                          final actor = Get.find<ShopController>().actor;
                          final outbox = Get.find<OutboxRepository>();
                          final current = await outbox.getById(operation.id);
                          if (actor == null ||
                              actor.id != command.actorId ||
                              current == null ||
                              current.status != 'failed' ||
                              current.operationType != 'checkout.v1' ||
                              current.payloadJson != operation.payloadJson) {
                            throw StateError(
                              'Đơn hoặc phiên đăng nhập đã thay đổi. Mở lại danh sách để kiểm tra.',
                            );
                          }
                          final result = await Get.find<OutboxReconciler>()
                              .reconcile(operation.id);
                          switch (result) {
                            case ReconcileResult.confirmed:
                              final refreshed = await outbox.getById(
                                operation.id,
                              );
                              confirmed = refreshed?.status == 'synced';
                              message = confirmed
                                  ? 'Firebase đã xác nhận. Đơn chuyển sang Đã đồng bộ.'
                                  : 'Chưa xác nhận được trạng thái lưu trên máy.';
                            case ReconcileResult.notFound:
                              message = 'Firebase chưa tìm thấy đơn. Giữ nguyên trạng thái Cần xác minh; không tự gửi lại.';
                            case ReconcileResult.uncertain:
                              message = 'Chưa xác minh được trên Firebase (mạng, quyền hoặc dữ liệu). Không gửi lại đơn.';
                            case ReconcileResult.unsupported:
                              message = 'Loại đơn chưa được hỗ trợ xác minh.';
                            case ReconcileResult.conflict:
                              message = 'Máy chủ có đơn cùng mã nhưng nội dung KHÁC. Giữ nguyên bản trên máy; cần đối chiếu.';
                          }
                        } catch (error) {
                          message = 'Không thể kiểm tra: $error';
                        }
                        if (!ctx.mounted) return;
                        updateDialog(() {
                          verifying = false;
                          verifyMessage = message;
                        });
                        if (confirmed) {
                          Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.maybeOf(
                              context,
                            )?.showSnackBar(SnackBar(content: Text(message)));
                          }
                        }
                      },
                icon: verifying
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_done_outlined),
                label: const Text('Kiểm tra trên Firebase'),
              ),
            if (operation.status == 'failed')
              TextButton.icon(
                key: const ValueKey('copy-offline-review-report'),
                onPressed: verifying
                    ? null
                    : () async {
                        // Không sửa Outbox hay gọi mạng. Chỉ sao chép dữ liệu.
                        await Clipboard.setData(
                          ClipboardData(
                            text: _reviewReport(operation, command),
                          ),
                        );
                        if (!ctx.mounted) return;
                        ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Đã sao chép phiếu đối chiếu cho quản lý',
                            ),
                          ),
                        );
                      },
                icon: const Icon(Icons.assignment_outlined),
                label: const Text('Sao chép phiếu đối chiếu'),
              ),
            TextButton.icon(
              key: const ValueKey('copy-offline-request-id'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: operation.id));
                if (!ctx.mounted) return;
                ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
                  const SnackBar(content: Text('Đã sao chép mã giao dịch')),
                );
              },
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Sao chép mã giao dịch'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(onPressed: () => Navigator.of(context).pop()),
      title: const Text('Giao dịch chưa đồng bộ'),
      actions: [
        if (Get.isRegistered<AutoSyncCoordinator>())
          IconButton(
            tooltip: 'Đồng bộ ngay',
            icon: const Icon(Icons.sync),
            onPressed: () async {
              await Get.find<AutoSyncCoordinator>().checkNow(manual: true);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Đã kiểm tra hàng đợi. Xem trạng thái từng giao dịch.',
                    ),
                  ),
                );
              }
            },
          ),
        IconButton(
          tooltip: 'Làm mới danh sách',
          icon: const Icon(Icons.refresh),
          onPressed: () => setState(_reload),
        ),
      ],
    ),
    body: StreamBuilder<List<PendingOperation>>(
      stream: _operations,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData &&
            !snapshot.hasError) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text('Không thể đọc đơn offline: ${snapshot.error}'),
            ),
          );
        }
        final items = snapshot.data ?? const <PendingOperation>[];
        if (items.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Máy này không có giao dịch chờ gửi của tài khoản đang đăng nhập.\n\n'
                '$_scopeText',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final pendingCount = items
            .where((item) => item.status == 'pending')
            .length;
        final needsReviewCount = items
            .where((item) => item.status == 'failed')
            .length;
        final syncedCount = items
            .where((item) => item.status == 'synced')
            .length;
        final search = _searchText.trim().toLowerCase();
        final filtered = items.where((operation) {
          if (_statusFilter == 'active' && !['pending', 'syncing', 'failed'].contains(operation.status)) return false;
          if (_statusFilter != 'active' && _statusFilter != 'all' && operation.status != _statusFilter) {
            return false;
          }
          if (search.isEmpty) return true;
          if (OfflineBookOperation.supports(operation.operationType)) {
            final command = OfflineBookOperation.decode(operation);
            final subject = command.isMoney
                ? '${command.entry!.label} ${_slipCode(command)}'
                : command.isReturn
                ? '${command.slip!.label} ${_slipCode(command)}'
                : _productName(command.target);
            return '${command.label} ${command.target} ${operation.id} $subject'
                .toLowerCase()
                .contains(search);
          }
          final command = OfflineCheckoutCommand.decode(operation.payloadJson);
          final searchable = <String>[
            operation.id,
            _shortReference(operation.id),
            command.customerId,
            _customerName(command.customerId),
            for (final line in command.lines) ...[
              line.productId,
              _productName(line.productId),
            ],
          ].join(' ').toLowerCase();
          return searchable.contains(search);
        }).toList();
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _manualOnly
                        ? 'Bản này không tự gửi. Mở từng giao dịch để kiểm tra và gửi.'
                        : 'Giao dịch hợp lệ tự đồng bộ khi có mạng và phiên đăng nhập hợp lệ.',
                    style: const TextStyle(color: Color(0xFF526780), fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    _scopeText,
                    style: TextStyle(color: Color(0xFF526780), fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('offline-order-search'),
                    decoration: const InputDecoration(
                      labelText: 'Tìm đơn offline',
                      hintText: 'Mã đơn, tên khách hoặc sản phẩm',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) => setState(() => _searchText = value),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final filter in const <(String, String)>[
                          ('active', 'Cần xử lý'),
                          ('all', 'Tất cả'),
                          ('pending', 'Chờ đồng bộ'),
                          ('syncing', 'Đang xử lý'),
                          ('failed', 'Cần kiểm tra'),
                          ('synced', 'Lịch sử thành công'),
                          ('cancelled', 'Đã bỏ'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              key: ValueKey('offline-filter-${filter.$1}'),
                              label: Text(filter.$2),
                              selected: _statusFilter == filter.$1,
                              onSelected: (_) =>
                                  setState(() => _statusFilter = filter.$1),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(
                        label: Text('Chờ: $pendingCount'),
                        backgroundColor: const Color(0xFFFFF2D8),
                      ),
                      Chip(
                        label: Text('Cần kiểm tra: $needsReviewCount'),
                        backgroundColor: const Color(0xFFFFE5E3),
                      ),
                      Chip(
                        label: Text('Đã xác nhận: $syncedCount'),
                        backgroundColor: const Color(0xFFE4F5EC),
                      ),
                    ],
                  ),
                  if (needsReviewCount > 0)
                    Text(
                      _manualOnly
                          ? 'Giao dịch cần kiểm tra không tự gửi lại.'
                          : 'Lỗi mạng tạm thời được thử lại có giới hạn. Xung đột hoặc kết quả chưa rõ cần kiểm tra.',
                      style: const TextStyle(
                        color: Color(0xFFB3261E),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(child: Text(search.isEmpty && _statusFilter == 'active' ? 'Không có giao dịch đang chờ hoặc cần xử lý.' : 'Không tìm thấy đơn phù hợp.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final operation = filtered[index];
                        if (OfflineBookOperation.supports(
                          operation.operationType,
                        )) {
                          return _bookTile(operation);
                        }
                        final command = OfflineCheckoutCommand.decode(
                          operation.payloadJson,
                        );
                        return Card(
                          child: ListTile(
                            key: ValueKey('offline-order-${operation.id}'),
                            title: Text(
                              'Mã tham chiếu ${_shortReference(operation.id)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${_date(operation.createdAt)} · Khách ${_customerName(command.customerId)}\n'
                              '${command.lines.length} mặt hàng · ${_rowStatus(operation)}',
                            ),
                            isThreeLine: true,
                            trailing: Icon(
                              Icons.circle,
                              size: 15,
                              color: _statusColor(operation.status),
                            ),
                            onTap: () => _showDetails(operation),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    ),
  );
}

/// Cho xem điểm khác với máy chủ và bắt buộc ghi đã xử lý thế nào.
Widget _closeDialog(ReconciliationReview found) {
  final verification = found.verification;
  final order = verification.order!;
  return _ReasonDialog(
    title: 'Kết thúc đối chiếu',
    fieldLabel: 'Đã xử lý thế nào',
    fieldKey: const ValueKey('close-offline-reason'),
    confirmKey: const ValueKey('confirm-offline-close'),
    confirmLabel: 'Ghi nhật ký và đóng',
    children: [
      Text(
        'Hóa đơn trên máy chủ: ${verification.orderId} · '
        'tổng lúc lập ${NumberFormat.decimalPattern('vi_VN').format(order['total'] ?? 0)} đ',
      ),
      const SizedBox(height: 4),
      const Text('Khác với bản trên máy:'),
      for (final difference in found.differences) Text('• $difference'),
      const SizedBox(height: 8),
      const Text(
        'Đóng không tạo hóa đơn, không đổi tồn kho hay tiền. Máy chủ ghi '
        'một dòng nhật ký có lý do và nội dung trên máy. Phần hàng hoặc '
        'tiền còn thiếu phải được xử lý riêng.',
      ),
    ],
  );
}

/// Một thao tác của chủ cửa hàng, chỉ xác nhận được sau khi ghi lý do.
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({
    required this.title,
    required this.children,
    required this.fieldLabel,
    required this.fieldKey,
    required this.confirmKey,
    required this.confirmLabel,
  });

  final String title, fieldLabel, confirmLabel;
  final List<Widget> children;
  final Key fieldKey, confirmKey;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ...widget.children,
            TextField(
              key: widget.fieldKey,
              controller: _reason,
              autofocus: true,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(labelText: widget.fieldLabel),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Quay lại'),
      ),
      FilledButton(
        key: widget.confirmKey,
        onPressed: _reason.text.trim().length < ManualOutbox.minimumReason
            ? null
            : () => Navigator.pop(context, _reason.text.trim()),
        child: Text(widget.confirmLabel),
      ),
    ],
  );
}
