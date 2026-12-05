part of 'app.dart';

Future<void> createPayroll(BuildContext context) async {
  final name = TextEditingController(),
      period = TextEditingController(
        text: DateFormat('MM/yyyy').format(DateTime.now()),
      ),
      salary = TextEditingController(),
      advance = TextEditingController(text: '0');
  final id = newId();
  await safeDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Tạo kỳ lương nhân viên'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              field(name, 'Tên nhân viên'),
              field(period, 'Kỳ lương MM/yyyy'),
              field(salary, 'Lương kỳ này (đ)', moneyInput: true),
              field(advance, 'Đã ứng / đã trả (đ)', moneyInput: true),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () => attempt(() async {
            final pay = whole(salary.text), paid = whole(advance.text);
            if (name.text.trim().isEmpty) {
              throw ArgumentError('Nhập tên nhân viên.');
            }
            if (!RegExp(r'^(0[1-9]|1[0-2])/20\d{2}$').hasMatch(period.text)) {
              throw ArgumentError('Nhập kỳ lương dạng MM/yyyy, ví dụ 12/2026.');
            }
            if (pay < 0 || paid < 0) {
              throw ArgumentError('Nhập lương và số đã ứng / đã trả là số tiền từ 0 đ.');
            }
            if (paid > pay) {
              throw ArgumentError('Số đã ứng / đã trả không được lớn hơn lương kỳ này.');
            }
            await Get.find<ShopController>().change((d, actor) {
              actor.requireAccess();
              if (d.payroll.any((p) => p['id'] == id)) return;
              if (d.payroll.any(
                (p) =>
                    p['name'] == name.text.trim() && p['period'] == period.text,
              )) {
                throw StateError('Nhân viên này đã có kỳ lương tương ứng.');
              }
              d.payroll.add({
                'id': id,
                'name': name.text.trim(),
                'period': period.text,
                'salary': pay,
                'advance': paid,
              });
              d.log(
                actor,
                'Tạo kỳ lương',
                id,
                '${name.text.trim()} • ${period.text} • $pay đ',
              );
            });
            if (ctx.mounted) Navigator.pop(ctx);
          }),
          child: const Text('Lưu kỳ lương'),
        ),
      ],
    ),
  );
  for (final c in [name, period, salary, advance]) {
    c.dispose();
  }
}

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});
  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  String query = '', status = 'Tất cả';
  @override
  Widget build(BuildContext context) => GetBuilder<ShopController>(
    builder: (c) {
      final orders = c.data.orders
          .where(
            (o) =>
                (status == 'Tất cả' || o['status'] == status) &&
                '${o['id']} ${o['customerId']}'.toLowerCase().contains(
                  query.toLowerCase(),
                ),
          )
          .toList();
      return Scaffold(
        appBar: AppBar(title: const Text('Lịch sử đơn hàng'), leading: BackButton(onPressed: () => Navigator.of(context).pop())),
        body: ListView(
          padding: vlxdPagePadding(context),
          children: [
            TextField(
              decoration: const InputDecoration(
                hintText: 'Tìm mã đơn hoặc mã khách',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => query = v),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children:
                  ['Tất cả', 'Giữ hàng', 'Đã bán', 'Đã trả hàng', 'Đã hủy']
                      .map(
                        (v) => ChoiceChip(
                          label: Text(v),
                          selected: status == v,
                          onSelected: (_) => setState(() => status = v),
                        ),
                      )
                      .toList(),
            ),
            const SizedBox(height: 16),
            if (orders.isEmpty)
              const EmptyState(
                'Chưa có đơn phù hợp',
                'Thử bộ lọc hoặc mã khác.',
                Icons.receipt_long_outlined,
              ),
            if (_uiWideTable(context) && orders.isNotEmpty)
              _uiTableHeader(const ['Mã đơn', 'Trạng thái', 'Ngày / giờ', 'Thu ròng', 'Tổng tiền'], const [2, 2, 3, 3, 3], actions: '', actionWidth: 44, numeric: const {3, 4}),
            VlxdPagedList<Json>(items: orders, key: ValueKey('orders-$query-$status'), pageSize: 15,
              itemBuilder: (o) => Padding(padding: const EdgeInsets.only(bottom: 5), child: Card(
                child: InkWell(onTap: () => showOrder(context, o), borderRadius: BorderRadius.circular(12),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    child: _uiWideTable(context) ? _uiColumns([
                      _uiCell('${o['id']}', strong: true, color: blue),
                      _uiCell('${o['status']}', color: o['status'] == 'Đã bán' ? VlxdPalette.success : ink),
                      _uiCell(day(o['at'])),
                      _uiCell(money(ShopData.netCollected(o)), numeric: true),
                      _uiCell(money(o['total']), strong: true, numeric: true),
                    ], const [2, 2, 3, 3, 3], actions: const Icon(Icons.chevron_right), actionWidth: 44)
                    : ListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text('${o['id']} • ${o['status']}'),
                      subtitle: Text('${day(o['at'])}\nThu ròng ${money(ShopData.netCollected(o))}'),
                      trailing: Text(money(o['total'])), onTap: () => showOrder(context, o)),
                  ),
                ),
              )),
            ),
          ],
        ),
      );
    },
  );
}

Future<void> correctPaymentDialog(
  BuildContext context,
  Json o,
  Json payment,
) async {
  final amount = TextEditingController(text: '${payment['amount']}'),
      reason = TextEditingController();
  final correctionId = newId();
  await safeDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Sửa hoặc xóa lần thu'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Đang ghi ${money(payment['amount'])}. Nhập 0 để hủy lần thu, nhập số mới để điều chỉnh. Bản ghi cũ vẫn giữ trong lịch sử.',
              ),
              const SizedBox(height: 16),
              field(amount, 'Số tiền thay thế (đ)', moneyInput: true),
              field(reason, 'Lý do điều chỉnh'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () => attempt(() async {
            await Get.find<ShopController>().change(
              (d, a) => d.correctPayment(
                o['id'],
                payment['id'],
                whole(amount.text),
                reason.text,
                correctionId,
                a,
              ),
            );
            if (ctx.mounted) Navigator.pop(ctx);
          }),
          child: const Text('Ghi điều chỉnh'),
        ),
      ],
    ),
  );
  amount.dispose();
  reason.dispose();
}

Future<void> cancelHeldDialog(BuildContext context, Json o) async {
  final reason = TextEditingController();
  bool refunded = false;
  await safeDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('Hủy giữ hàng và hoàn cọc'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Giải phóng hàng đang giữ. Tiền cần hoàn thêm: ${money(ShopData.netCollected(o))}.',
              ),
              const SizedBox(height: 16),
              field(reason, 'Lý do hủy'),
              if (ShopData.netCollected(o) > 0) ...[
                const Text(
                  'Chỉ tài khoản chủ được xác nhận đã hoàn tiền thực tế. '
                  'Nếu chưa hoàn cọc, không được hủy đơn theo quy trình này.',
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: refunded,
                  onChanged: Get.find<ShopController>().actor?.canAdmin == true
                      ? (v) => set(() => refunded = v ?? false)
                      : null,
                  title: const Text('Chủ xác nhận đã hoàn cọc ngoài phần mềm'),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: (ShopData.netCollected(o) > 0 && !refunded)
                ? null
                : () => attempt(() async {
                    await Get.find<ShopController>().change(
                      (d, a) => d.cancelHeld(
                        o['id'],
                        reason.text,
                        a,
                        depositRefunded: refunded,
                        refundMethod: refunded ? 'Tiền mặt (chủ xác nhận)' : '',
                      ),
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                  }),
            child: const Text('Xác nhận hủy giữ'),
          ),
        ],
      ),
    ),
  );
  reason.dispose();
}
