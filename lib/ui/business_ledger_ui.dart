part of 'app.dart';

Future<Json?> _editSupplier(BuildContext context, ShopController c, {Json? current, String suggestedName = ''}) async {
  final name = TextEditingController(text: current?['label'] as String? ?? suggestedName);
  final contact = TextEditingController(text: current?['contact'] as String?);
  final phone = TextEditingController(text: current?['phone'] as String?);
  final address = TextEditingController(text: current?['address'] as String?);
  var active = current?['active'] != false;
  var saving = false;
  String? saveError;
  final id = newId();
  try {
    return await safeDialog<Json>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => _SaveDialog(
          saving: saving, error: saveError,
          title: Text(
            current == null ? 'Thêm nhà cung cấp' : 'Sửa nhà cung cấp',
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: _uiFormChildren([
                  if (current != null) Text('Mã NCC: ${current['code']}') else hint('Mã nhà cung cấp được tạo tự động.'),
                  field(name, 'Tên nhà cung cấp'),
                  field(contact, 'Người liên hệ'),
                  field(phone, 'Điện thoại'),
                  field(address, 'Địa chỉ'),
                  if (current != null)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Đang sử dụng'),
                      value: active,
                      onChanged: saving ? null : (v) => set(() => active = v),
                    ),
                ]),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (saving) return;
                      FocusScope.of(ctx).unfocus();
                      set(() { saving = true; saveError = null; });
                      try {
                        if (name.text.trim().isEmpty) throw ArgumentError('Nhập tên nhà cung cấp.');
                        final profileId = current?['id'] as String? ?? id;
                        await c.change(
                          (d, a) => BusinessLedger.saveSupplier(
                            d,
                            a,
                            id: id,
                            supplierId: profileId,
                            expectedEventId: current?['eventId'] as String?,
                            code: current?['code'] as String?,
                            name: name.text,
                            contact: contact.text,
                            phone: phone.text,
                            address: address.text,
                            active: active,
                          ),
                        );
                        if (ctx.mounted) Navigator.pop(ctx, BusinessLedger.suppliers(c.data).firstWhere((row) => row['id'] == profileId));
                      } catch (e) {
                        if (ctx.mounted) {
                          set(() { saving = false; saveError = _saveFailureText(e); });
                        }
                      }
                    },
              child: Text(saving ? 'Đang lưu…' : 'Lưu'),
            ),
          ],
        ),
      ),
    );
  } finally {
    for (final t in [name, contact, phone, address]) {
      t.dispose();
    }
  }
}


Widget _supplierPicker(BuildContext context, ShopController shop, {
  required Json? selected,
  required ValueChanged<Json?> onChanged,
  String legacyName = '',
  bool enabled = true,
}) => _SupplierChoice(shop: shop, selected: selected, onChanged: onChanged,
    legacyName: legacyName, enabled: enabled);

class _SupplierChoice extends StatefulWidget {
  const _SupplierChoice({required this.shop, required this.selected,
    required this.onChanged, required this.legacyName, required this.enabled});
  final ShopController shop;
  final Json? selected;
  final ValueChanged<Json?> onChanged;
  final String legacyName;
  final bool enabled;
  @override
  State<_SupplierChoice> createState() => _SupplierChoiceState();
}

class _SupplierChoiceState extends State<_SupplierChoice> {
  bool byCode = true;
  bool adding = false;
  final name = TextEditingController();
  List<Json> get active => BusinessLedger.suppliers(widget.shop.data)
      .where((row) => row['active'] == true).toList();

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  List<Json> matches(String query, {required bool code}) {
    final words = ShopData.normalizeProductText(query).split(' ')
        .where((word) => word.isNotEmpty);
    return active.where((row) {
      final value = ShopData.normalizeProductText('${row[code ? 'code' : 'label']}');
      return words.every(value.contains);
    }).toList();
  }

  Future<void> chooseCode() async {
    var query = '';
    final result = await safeDialog<Json>(context: context, builder: (dialog) =>
      StatefulBuilder(builder: (dialog, set) {
        final rows = matches(query, code: true);
        return AlertDialog(
          title: const Text('Chọn mã nhà cung cấp'),
          content: SizedBox(width: 420, height: 300, child: Column(children: [
            TextField(decoration: const InputDecoration(labelText: 'Tìm mã NCC', prefixIcon: Icon(Icons.search)),
              onChanged: (value) => set(() => query = value)),
            Expanded(child: ListView.builder(itemCount: rows.isEmpty ? 1 : rows.length,
              itemBuilder: (_, index) {
                if (rows.isEmpty) return const ListTile(title: Text('Không tìm thấy NCC'));
                final row = rows[index];
                return ListTile(title: Text('${row['code']}'), subtitle: Text('${row['label']}'),
                    onTap: () => Navigator.pop(dialog, row));
              })),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Đóng'))],
        );
      }));
    if (mounted && result != null) widget.onChanged(result);
  }

  Future<void> add() async {
    if (adding || !widget.enabled) return;
    setState(() => adding = true);
    try {
      final suggested = !byCode && name.text.trim().isNotEmpty
          ? name.text.trim() : widget.legacyName;
      final row = await _editSupplier(context, widget.shop, suggestedName: suggested);
      if (mounted && row != null) {
        name.clear();
        widget.onChanged(row);
      }
    } finally {
      if (mounted) setState(() => adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final enabled = widget.enabled && !adding;
    final rows = !byCode && name.text.trim().isNotEmpty
        ? matches(name.text, code: false) : <Json>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Nhà cung cấp', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(spacing: 8, children: [
        ChoiceChip(label: const Text('Theo mã NCC'), selected: byCode,
          onSelected: enabled ? (_) => setState(() { byCode = true; name.clear(); }) : null),
        ChoiceChip(label: const Text('Theo tên NCC'), selected: !byCode,
          onSelected: enabled ? (_) => setState(() { byCode = false; name.clear(); }) : null),
      ]),
      if (selected != null)
        Row(children: [
          const Icon(Icons.check_circle_outline, color: blue),
          const SizedBox(width: 8),
          Expanded(child: Text('${selected['code']} · ${selected['label']}')),
          IconButton(tooltip: 'Bỏ chọn nhà cung cấp', onPressed: enabled ? () {
            name.clear(); widget.onChanged(null);
          } : null, icon: const Icon(Icons.close)),
        ])
      else if (byCode)
        OutlinedButton.icon(onPressed: enabled ? chooseCode : null,
          icon: const Icon(Icons.expand_more), label: const Text('Chọn mã nhà cung cấp'))
      else ...[
        TextField(controller: name, enabled: enabled,
          decoration: const InputDecoration(labelText: 'Nhập tên nhà cung cấp', prefixIcon: Icon(Icons.search)),
          onChanged: (_) => setState(() {})),
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 160),
          alignment: Alignment.topCenter,
          child: name.text.trim().isEmpty ? const SizedBox(width: double.infinity) :
            rows.isEmpty ? const Padding(padding: EdgeInsets.all(8), child: Text('Không tìm thấy NCC')) :
            ConstrainedBox(constraints: const BoxConstraints(maxHeight: 180),
              child: ListView.builder(primary: false, shrinkWrap: true, itemCount: rows.length,
                itemBuilder: (_, index) {
                  final row = rows[index];
                  return ListTile(dense: true, title: Text('${row['label']}'), subtitle: Text('${row['code']}'),
                    onTap: enabled ? () { name.clear(); widget.onChanged(row); } : null);
                })),
        ),
      ],
      if (selected == null && widget.shop.actor?.canAdmin == true)
        Align(alignment: Alignment.centerLeft, child: TextButton.icon(
          onPressed: enabled ? add : null, icon: const Icon(Icons.person_add_alt_1_outlined),
          label: const Text('Thêm nhà cung cấp'))),
    ]);
  }
}

enum BusinessLedgerSection { cash, supplier, workforce, stock, receivables }

class BusinessLedgerPanel extends StatefulWidget {
  const BusinessLedgerPanel({
    super.key,
    required this.controller,
    this.section = BusinessLedgerSection.cash,
    this.period,
    this.cashSearch = '',
  });

  final ShopController controller;
  final BusinessLedgerSection section;
  final DateTimeRange? period;
  final String cashSearch;

  @override
  State<BusinessLedgerPanel> createState() => _BusinessLedgerPanelState();
}

class _BusinessLedgerPanelState extends State<BusinessLedgerPanel> {
  String? filter;
  String? selectedSupplier;
  String query = '';
  final search = TextEditingController();
  int page = 0;
  int directoryPage = 0;
  bool transactionsTab = false;
  ShopController get c => widget.controller;
  bool get canWrite => c.actor?.canAdmin == true && !c.busy;

  @override
  void didUpdateWidget(BusinessLedgerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cashSearch != oldWidget.cashSearch || widget.period != oldWidget.period) {
      page = 0;
    }
  }

  static const actions = <String, (String, IconData)>{
    'expense': ('Ghi chi phí', Icons.payments_outlined),
    'otherIncome': ('Thêm khoản thu khác', Icons.south_west),
    'otherExpense': ('Chi khác', Icons.north_east),
    'fundTransfer': ('Chuyển quỹ', Icons.swap_horiz),
    'fundOpen': ('Thiết lập số dư', Icons.account_balance_outlined),
    'fundClose': ('Kiểm tra số dư', Icons.fact_check_outlined),
    'capitalIn': ('Chủ nạp tiền', Icons.add_circle_outline),
    'capitalOut': ('Chủ rút tiền', Icons.remove_circle_outline),
    'supplierBill': ('Ghi nợ nhập hàng', Icons.local_shipping_outlined),
    'supplierPay': ('Trả nhà cung cấp', Icons.account_balance_wallet_outlined),
    'salaryPay': ('Chi lương', Icons.payments_outlined),
    'salaryAdjust': ('Điều chỉnh lương', Icons.edit_outlined),
    'dueDate': ('Đặt hạn thu', Icons.event_outlined),
    'stockLoss': ('Ghi hàng hỏng', Icons.warning_amber_outlined),
    'stockCount': ('Kiểm kê', Icons.inventory_2_outlined),
  };

  List<String> get visibleActions => switch (widget.section) {
    BusinessLedgerSection.cash => [
      'expense',
      'otherIncome',
      'capitalIn',
      'capitalOut',
      'fundTransfer',
      'fundOpen',
      'fundClose',
      'otherExpense',
    ],
    BusinessLedgerSection.supplier => ['supplierBill', 'supplierPay'],
    BusinessLedgerSection.workforce => ['salaryPay', 'salaryAdjust'],
    BusinessLedgerSection.stock => ['stockCount', 'stockLoss'],
    BusinessLedgerSection.receivables => ['dueDate'],
  };

  List<String> get visibleKinds => switch (widget.section) {
    BusinessLedgerSection.cash => [
      'otherIncome',
      'expense',
      'otherExpense',
      'expenseReverse',
      'fundTransfer',
      'fundOpen',
      'fundClose',
      'capitalIn',
      'capitalOut',
      'financeReverse',
      'supplierPay',
      'salaryPay',
      'supplierReturn',
    ],
    BusinessLedgerSection.supplier => [
      'supplierBill',
      'supplierPay',
      'supplierReturn',
      'supplierLink',
      'supplierDueDate',
    ],
    BusinessLedgerSection.workforce => ['salaryPay', 'salaryAdjust'],
    BusinessLedgerSection.stock => [
      'stockCount',
      'stockGain',
      'stockLoss',
      'supplierReturn',
    ],
    BusinessLedgerSection.receivables => ['dueDate'],
  };

  static const paymentMethods = [
    DropdownMenuItem(value: 'cash', child: Text('Tiền mặt')),
    DropdownMenuItem(value: 'bank', child: Text('Ngân hàng')),
  ];

  String methodText(Object? value) => switch (value) {
    'cash' => 'Tiền mặt',
    'bank' => 'Ngân hàng',
    _ => '',
  };

  String dayLabel(Object? raw) {
    final day = DateTime.tryParse('$raw');
    return day == null ? '—' : DateFormat('dd/MM/yyyy').format(day);
  }

  Widget dateButton(
    DateTime day,
    ValueChanged<DateTime> choose, {
    String title = 'Ngày chứng từ',
    bool future = false,
  }) => OutlinedButton.icon(
    icon: const Icon(Icons.calendar_month_outlined),
    label: Text('$title · ${DateFormat('dd/MM/yyyy').format(day)}'),
    onPressed: () async {
      final selected = await showDatePicker(
        context: context,
        initialDate: day,
        firstDate: DateTime(2000),
        lastDate: future
            ? DateTime.now().add(const Duration(days: 3650))
            : DateTime.now(),
      );
      if (selected != null && mounted) choose(selected);
    },
  );

  List<({String id, String label})> refs(String kind) {
    final d = c.data;
    if (kind == 'salaryPay' || kind == 'salaryAdjust') {
      return [
        for (final p in d.payroll)
          if (p['archived'] != true &&
              p['adminVoided'] != true &&
              (kind == 'salaryAdjust' ||
                  (p['salary'] as int) > (p['advance'] as int)))
            (
              id: p['id'] as String,
              label:
                  "${p['name']} · ${p['period']} · ${money((p['salary'] as int) - (p['advance'] as int))}",
            ),
      ];
    }
    if (['supplierPay', 'supplierDueDate', 'supplierLink'].contains(kind)) {
      final suppliers = {for (final row in BusinessLedger.suppliers(d)) row['id']: row['label']};
      return [
        for (final r in BusinessLedger.of(d, 'supplierBill'))
          if ((kind != 'supplierPay' || (BusinessLedger.supplierDue(d, r) > 0 &&
                (selectedSupplier == null || BusinessLedger.supplierForBill(d, r) == selectedSupplier))) &&
              (kind != 'supplierLink' || BusinessLedger.canChangeBillSupplier(d, r)))
            (
              id: r['id'] as String,
              label:
                  "${suppliers[BusinessLedger.supplierForBill(d, r)] ?? r['label']} · ${readableDocumentCode('PN', r['ref'])} · ${dayLabel(r['date'])} · ${money(BusinessLedger.supplierDue(d, r))}",
            ),
      ];
    }
    if (kind == 'dueDate') {
      return [
        for (final o in d.orders)
          if (ShopData.balanceDue(o) > 0)
            (
              id: o['id'] as String,
              label:
                  "${o['customerName'] ?? 'Khách hàng'} · ${dayLabel(o['soldAt'] ?? o['at'])} · ${money(ShopData.balanceDue(o))}",
            ),
      ];
    }
    return [];
  }

  Future<Json?> chooseReceipt(BuildContext context) {
    var term = '';
    final moves = c.data.stockMoves
        .where((r) => r['type'] == 'Nhập kho')
        .toList();
    final options = [
      for (final r in moves) (r, BusinessLedger.payableReceipt(c.data, r)),
    ];
    return safeDialog<Json>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, set) {
          final matches = options.where((option) {
            final (r, info) = option;
            return ShopData.normalizeProductText(
              "${info.product} ${r['product']} ${r['supplierName'] ?? ''} ${r['id'] ?? ''} ${readableDocumentCode('PN', r['id'])} ${dayLabel(r['date'] ?? r['at'])}",
            ).contains(ShopData.normalizeProductText(term));
          }).toList();
          return AlertDialog(
            title: const Text('Chọn chứng từ nhập hàng'),
            content: SizedBox(
              width: 520,
              height: 340,
              child: Column(
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Tìm phiếu nhập',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) => set(() => term = v),
                  ),
                  Expanded(
                    child: matches.isEmpty
                        ? const Center(
                            child: Text('Không có phiếu nhập phù hợp.'),
                          )
                        : ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (_, index) {
                              final (r, info) = matches[index];
                              return ListTile(
                                enabled: info.blocked == null,
                                title: Text(
                                  "${readableDocumentCode('PN', r['id'])} · ${info.product}",
                                ),
                                subtitle: Text(
                                  [
                                    dayLabel(r['date'] ?? r['at']),
                                    if (info.value != null) money(info.value!),
                                    if (info.blocked != null) info.blocked!,
                                  ].join(' · '),
                                ),
                                onTap: info.blocked == null
                                    ? () => Navigator.pop(dialog, r)
                                    : null,
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Đóng'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> form(String kind, {Json? original, String? target, String initialMethod = 'cash'}) async {
    if (kind == 'stockLoss' || kind == 'stockCount') {
      await stockForm(kind == 'stockLoss');
      return;
    }
    final options = refs(kind);
    final selectsRef = [
      'salaryPay',
      'salaryAdjust',
      'supplierPay',
      'supplierBill',
      'supplierDueDate',
      'supplierLink',
      'dueDate',
    ].contains(kind);
    final supplierOptions = BusinessLedger.suppliers(c.data)
        .where((r) => r['active'] == true)
        .toList();
    final supplierBefore = <Object?, String?>{
      if (kind == 'supplierLink')
        for (final bill in BusinessLedger.of(c.data, 'supplierBill'))
          bill['id']: BusinessLedger.supplierForBill(c.data, bill),
    };
    if ((selectsRef && kind != 'supplierBill' && options.isEmpty) ||
        (kind == 'supplierLink' && supplierOptions.isEmpty)) {
      Get.snackbar(
        'Chưa có lựa chọn',
        kind == 'supplierPay' ? 'Không có khoản còn phải trả cho lựa chọn hiện tại.' : 'Tạo nhà cung cấp hoặc chứng từ phù hợp trước.',
      );
      return;
    }
    var ref =
        original?['id'] as String? ?? target ?? options.firstOrNull?.id ?? '';
    var supplierId = '';
    Json? receipt, billSupplier;
    int? openedValue;
    final label = TextEditingController(
      text: original?['label'] as String? ?? '',
    );
    final amount = TextEditingController(
      text: original == null ? '' : '${original['amount']}',
    );
    final note = TextEditingController();
    var day = DateTime.now();
    var due = day;
    var method = original?['method'] as String? ?? initialMethod;
    final isDue = kind == 'dueDate' || kind == 'supplierDueDate';
    final hasMoney = !isDue && kind != 'supplierLink';
    final hasMethod =
        original != null ||
        BusinessLedger.fundKinds.contains(kind) ||
        [
          'expense',
          'supplierPay',
          'salaryPay',
          'fundOpen',
          'fundClose',
        ].contains(kind);
    final id = newId();
    final epoch = c.data.adminEpoch;
    // Money documents are stored on this device before they are sent.
    final isMoney = MoneyEntry.kinds.contains(kind);
    final unsettled = isMoney
        ? c.hasUnsettledMoney().catchError((Object _) => false)
        : Future.value(false);
    MoneyUnverified? unverified;
    var unverifiedAmount = 0;
    var saving = false;
    String? saveError;
    try {
      final saved = await safeDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) => _SaveDialog(
            saving: saving, error: saveError,
            title: Text(actions[kind]?.$1 ?? BusinessLedger.kinds[kind]!),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _uiFormChildren([
                    if (isMoney)
                      FutureBuilder<bool>(
                        future: unsettled,
                        builder: (_, snapshot) => snapshot.data != true
                            ? const SizedBox.shrink()
                            : _unsettledNotice(
                                ctx,
                                'Máy này còn chứng từ tiền chưa xác minh. Không '
                                'lập lại khoản đã gửi.',
                                const ValueKey('money-open-sync-status'),
                              ),
                      ),
                    if (kind == 'supplierBill') ...[
                      OutlinedButton.icon(icon: const Icon(Icons.receipt_long_outlined),
                        label: Text(receipt == null ? 'Chọn chứng từ nhập hàng' : readableDocumentCode('PN', ref)),
                        onPressed: saving ? null : () async {
                          final next = await chooseReceipt(ctx);
                          if (next == null || !ctx.mounted) return;
                          set(() {
                            receipt = next;
                            openedValue = BusinessLedger.payableReceipt(c.data, next).value;
                            ref = next['id'] as String;
                            billSupplier = BusinessLedger.suppliers(c.data).where((r) => r['id'] == next['supplierId']).firstOrNull;
                            supplierId = billSupplier?['id'] as String? ?? '';
                            amount.clear();
                          });
                        }),
                      if (receipt != null) Builder(builder: (_) {
                        final source = BusinessLedger.payableReceipt(c.data, receipt!);
                        return Text([source.product, dayLabel(receipt!['date'] ?? receipt!['at']),
                          if (source.quantity != null) '${area(source.quantity!)} ${source.unit}',
                          if (source.value != null) money(source.value!)].join(' · '));
                      }),
                      if (receipt != null) _supplierPicker(ctx, c, selected: billSupplier,
                        enabled: !saving && receipt!['supplierId'] == null,
                        onChanged: (r) => set(() { billSupplier = r; supplierId = r?['id'] as String? ?? ''; })),
                    ],
                    if (selectsRef && target == null && kind != 'supplierBill')
                      DropdownButtonFormField<String>(
                        initialValue: ref,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Chứng từ',
                        ),
                        items: [
                          for (final o in options)
                            DropdownMenuItem(
                              value: o.id,
                              child: Text(
                                o.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: saving ? null : (v) => set(() => ref = v!),
                      ),
                    if (target != null && selectsRef)
                      Text(options.where((o) => o.id == target).firstOrNull?.label ?? readableDocumentCode('CT', target)),
                    if (kind == 'supplierLink' &&
                        supplierOptions.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue: supplierId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Hồ sơ nhà cung cấp',
                        ),
                        items: [
                          DropdownMenuItem(
                            value: '',
                            child: Text(
                              'Chọn nhà cung cấp',
                            ),
                          ),
                          for (final row in supplierOptions)
                            DropdownMenuItem(
                              value: row['id'] as String,
                              child: Text(
                                "${row['code']} · ${row['label']}",
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: saving
                            ? null
                            : (v) => set(() => supplierId = v!),
                      ),
                    if (((!selectsRef && original == null) &&
                            ![
                              'fundOpen',
                              'fundClose',
                              'fundTransfer',
                            ].contains(kind)))
                      field(
                        label,
                        'Nội dung',
                      ),
                    if (kind == 'fundClose')
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: amount,
                        builder: (_, value, _) {
                          final expected = BusinessLedger.fund(c.data, method).subtotal;
                          final actual = value.text.trim().isEmpty ? null : whole(value.text);
                          return Text(expected == null
                              ? 'Chưa có số dư ban đầu'
                              : 'Theo phần mềm: ${money(expected)}${actual == null ? '' : ' · Chênh lệch: ${money(actual - expected)}'}');
                        },
                      ),
                    if (hasMoney)
                      TextField(
                        controller: amount,
                        readOnly: original != null,
                        keyboardType: TextInputType.number,
                        inputFormatters: [MoneyInputFormatter()],
                        decoration: InputDecoration(
                          labelText: switch (kind) {
                            'supplierBill' => 'Số còn phải trả đã xác nhận',
                            'salaryAdjust' => 'Tổng lương mới',
                            'fundClose' => 'Số tiền thực tế đếm được',
                            'fundOpen' => 'Số dư thực tế xác nhận',
                            _ => 'Số tiền',
                          },
                        ),
                      ),
                    if (hasMethod)
                      DropdownButtonFormField<String>(
                        initialValue: method,
                        decoration: InputDecoration(
                          labelText: kind == 'fundTransfer'
                              ? 'Chuyển từ'
                              : 'Quỹ',
                        ),
                        items: paymentMethods,
                        onChanged: saving || original != null
                            ? null
                            : (v) => set(() => method = v!),
                      ),
                    if (kind == 'fundTransfer')
                      Text(
                        'Chuyển đến ${methodText(method == 'cash' ? 'bank' : 'cash')}',
                      ),
                    if (isDue)
                      dateButton(
                        due,
                        (next) => set(() => due = next),
                        title: 'Hạn thanh toán',
                        future: true,
                      )
                    else ...[
                      if (kind != 'fundClose' && kind != 'supplierBill')
                        dateButton(day, (next) => set(() => day = next)),
                      field(
                        note,
                        original != null || kind == 'supplierLink' ? 'Lý do điều chỉnh' : 'Ghi chú',
                      ),
                    ],
                    if (kind == 'fundClose')
                      hint(
                        'Chỉ lưu kết quả kiểm tra; không tự đổi số dư hay ghi chi phí.',
                      ),
                    if (kind == 'fundOpen')
                      hint('Thiết lập mốc tiền thực tế tại thời điểm lưu. Các giao dịch trước mốc không cộng lại.'),
                    if (kind == 'capitalIn' || kind == 'capitalOut')
                      hint('Không tính vào doanh thu hoặc chi phí.'),
                    if (kind == 'otherIncome' || kind == 'expense' || kind == 'otherExpense')
                      hint('Không nhập lại khoản bán hàng, thu nợ, trả NCC hoặc chi lương đã có chứng từ.'),
                    if (kind == 'supplierBill')
                      hint(
                        'Chỉ ghi số còn phải trả đã xác nhận từ phiếu nhập cũ.',
                      ),
                    if (original != null)
                      hint(
                        'Đối chiếu dòng tiền đã thực hiện trước khi lưu bút toán bù.',
                      ),
                  ]),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: saving || (kind == 'supplierBill' && (receipt == null || billSupplier == null))
                    ? null
                    : () async {
                        if (saving) return;
                        FocusScope.of(ctx).unfocus();
                        set(() { saving = true; saveError = null; });
                        try {
                          if (kind == 'fundClose' && c.isLive &&
                              !(const bool.fromEnvironment('USE_FIREBASE_EMULATOR'))) {
                            throw StateError('Chưa mở lưu đối chiếu trên dữ liệu thật: cần xác nhận tương thích các thiết bị cũ.');
                          }
                          if (hasMoney && amount.text.trim().isEmpty) {
                            throw StateError(kind == 'fundOpen' || kind == 'fundClose'
                                ? 'Nhập số dư thực tế, kể cả khi bằng 0.' : 'Nhập số tiền của chứng từ.');
                          }
                          if (['expense', 'otherIncome', 'otherExpense', 'capitalIn', 'capitalOut'].contains(kind) &&
                              label.text.trim().isEmpty) {
                            throw ArgumentError('Nhập nội dung chứng từ.');
                          }
                          final supplier = kind == 'supplierBill' ? billSupplier : supplierOptions
                              .where((r) => r['id'] == supplierId)
                              .firstOrNull;
                          final selectedSource = options
                              .where((o) => o.id == ref)
                              .firstOrNull;
                          final name = switch (kind) {
                            'supplierBill' || 'supplierLink' =>
                              supplier?['label'] as String? ?? label.text,
                            'supplierPay' => BusinessLedger.supplierNameForBill(
                              c.data, BusinessLedger.of(c.data, 'supplierBill')
                                  .firstWhere((bill) => bill['id'] == ref),
                            ),
                            'fundOpen' || 'fundClose' => methodText(method),
                            'fundTransfer' =>
                              "${methodText(method)} → ${methodText(method == 'cash' ? 'bank' : 'cash')}",
                            _ => selectedSource?.label ?? label.text,
                          };
                          final documentDate = kind == 'fundClose'
                              ? BusinessLedger.today()
                              : DateFormat('yyyy-MM-dd').format(day);
                          if (isMoney) {
                            if (c.data.adminEpoch != epoch) {
                              throw StateError(
                                'Dữ liệu đã thay đổi. Mở lại chứng từ.',
                              );
                            }
                            if (kind == 'supplierPay' && selectedSupplier != null) {
                              final bill = BusinessLedger.of(c.data, 'supplierBill').where((r) => r['id'] == ref).firstOrNull;
                              if (bill == null || BusinessLedger.supplierForBill(c.data, bill) != selectedSupplier) {
                                throw StateError('Nhà cung cấp của phiếu đã thay đổi. Mở lại khoản phải trả.');
                              }
                            }
                            unverifiedAmount = whole(amount.text);
                            await c.submitMoneyEntry(
                              OfflineBookOperation.moneySlip(
                                id: id,
                                actorId: c.actor!.id,
                                adminEpoch: epoch,
                                entry: MoneyEntry.capture(
                                  c.data,
                                  kind: kind,
                                  ref: ref,
                                  label: name,
                                  amount: unverifiedAmount,
                                  method: method,
                                  note: note.text,
                                  date: documentDate,
                                ),
                              ),
                            );
                            if (ctx.mounted) Navigator.pop(ctx, true);
                            return;
                          }
                          if (kind == 'financeReverse') {
                            await c.verifyUnitCorrectionReady();
                          }
                          await c.change((d, a) {
                            if (d.adminEpoch != epoch) {
                              throw StateError(
                                'Dữ liệu đã thay đổi. Mở lại chứng từ.',
                              );
                            }
                            if (kind == 'supplierBill') {
                              final move = d.stockMoves.where((r) => r['id'] == ref).firstOrNull;
                              final profile = BusinessLedger.suppliers(d).where((r) => r['id'] == supplierId).firstOrNull;
                              if (move == null || move['supplierId'] != receipt?['supplierId'] ||
                                  profile?['eventId'] != billSupplier?['eventId'] ||
                                  BusinessLedger.payableReceipt(d, move).value != openedValue) {
                                throw StateError('Phiếu nhập hoặc hồ sơ NCC đã thay đổi. Mở lại chứng từ.');
                              }
                            }
                            if (kind == 'supplierLink') {
                              final bill = BusinessLedger.of(d, 'supplierBill')
                                  .where((row) => row['id'] == ref).firstOrNull;
                              if (bill == null || BusinessLedger.supplierForBill(d, bill) != supplierBefore[ref]) {
                                throw StateError('Nhà cung cấp đã thay đổi. Mở lại phiếu nhập.');
                              }
                            }
                            BusinessLedger.add(
                              d,
                              a,
                              id: id,
                              kind: kind,
                              ref: ref,
                              label: name,
                              amount: hasMoney ? whole(amount.text) : 0,
                              method: hasMethod ? method : 'none',
                              note: isDue
                                  ? DateFormat('yyyy-MM-dd').format(due)
                                  : note.text,
                              date: documentDate,
                              supplierId: kind == 'supplierBill' && receipt?['supplierId'] == supplierId ? '' : supplierId,
                            );
                          });
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } on MoneyUnverified catch (e) {
                          // Đã nằm trong trạng thái đồng bộ: đóng để không lập lại.
                          unverified = e;
                          if (ctx.mounted) Navigator.pop(ctx, false);
                        } catch (e) {
                          if (ctx.mounted) {
                            set(() { saving = false; saveError = _saveFailureText(e); });
                          }
                        }
                      },
                child: Text(saving ? 'Đang lưu…' : kind == 'supplierBill' ? 'Lưu công nợ' : kind == 'expense' ? 'Lưu chi phí' : 'Lưu'),
              ),
            ],
          ),
        ),
      );
      if (saved == true && mounted) {
        final row = c.data.businessEntries.where((r) => r['id'] == id).firstOrNull;
        if (row != null) {
          final isCash = widget.section == BusinessLedgerSection.cash;
          final hasMovement = isCash && _movesMoney(row);
          if (isCash) setState(() => page = 0);
          _savedNotice(context, [
            'Đã lưu ${BusinessLedger.kinds[kind]!.toLowerCase()}',
            if (hasMoney) money(row['amount'] as int),
            if (hasMethod) methodText(row['method']),
            _businessVoucherCode(row),
          ].join(' · '), action: hasMovement ? SnackBarAction(label: 'Xem phiếu',
              onPressed: () { if (mounted) _viewPayment(id); }) : null);
        }
      }
      if (unverified != null && mounted) {
        await _showUnverified(
          context,
          'Chứng từ chưa xác minh',
          '${BusinessLedger.kinds[kind]} ${money(unverifiedAmount)}. '
          '${unverified!.message}',
        );
      }
    } finally {
      for (final t in [label, amount, note]) {
        t.dispose();
      }
    }
  }

  Future<void> supplierForm([Json? current]) async {
    final row = await _editSupplier(context, c, current: current);
    if (row != null && mounted) _savedNotice(context, 'Đã lưu nhà cung cấp ${row['code']} · ${row['label']}.');
  }

  Future<void> returnForm(Json bill) async {
    final billId = bill['id'] as String;
    final basis = c.data;
    final initial = BusinessLedger.supplierReturnPreview(basis, billId, 0);
    if (initial.maxQuantity == 0) {
      throw StateError('Lô đã hết hàng khả dụng để trả.');
    }
    final qty = TextEditingController(),
        refund = TextEditingController(),
        reason = TextEditingController();
    final id = newId(), epoch = c.data.adminEpoch;
    var method = 'cash';
    var confirmed = false;
    var saving = false;
    ReturnUnverified? unverified;
    try {
      await safeDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) {
            final entered = decimal(qty.text);
            final quantity =
                entered.isFinite && entered > 0 && entered <= 1000000
                ? areaUnits(entered)
                : 0;
            final valid = quantity > 0 && quantity <= initial.maxQuantity;
            final amount = valid
                ? BusinessLedger.supplierReturnPreview(
                    basis,
                    billId,
                    quantity,
                  ).value
                : 0;
            final refunded = refund.text.trim().isEmpty
                ? 0
                : whole(refund.text);
            final credit = amount - refunded;
            return AlertDialog(
              title: const Text('Trả hàng nhà cung cấp'),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _uiFormChildren([
                      Text(
                        "${bill['label']} · Tối đa ${area(initial.maxQuantity)} ${initial.unit}",
                      ),
                      TextField(
                        controller: qty,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Số lượng trả (${initial.unit})',
                        ),
                        onChanged: (_) => set(() {}),
                      ),
                      Text(
                        'Giá nhập gốc ${money(initial.unitCost)}/${initial.unit} · Giá trị trả ${money(amount)}',
                      ),
                      TextField(
                        controller: refund,
                        keyboardType: TextInputType.number,
                        inputFormatters: [MoneyInputFormatter()],
                        decoration: const InputDecoration(
                          labelText: 'Tiền đã nhận lại',
                        ),
                        onChanged: (_) => set(() => confirmed = false),
                      ),
                      Text(
                        'Giảm nợ ${money(credit < 0 ? 0 : credit)} · Nợ còn ${money(initial.outstanding)}',
                      ),
                      if (refunded > 0) ...[
                        DropdownButtonFormField<String>(
                          initialValue: method,
                          decoration: const InputDecoration(
                            labelText: 'Nhận bằng',
                          ),
                          items: paymentMethods,
                          onChanged: saving
                              ? null
                              : (v) => set(() {
                                  method = v!;
                                  confirmed = false;
                                }),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Đã nhận tiền thực tế'),
                          value: confirmed,
                          onChanged: saving
                              ? null
                              : (v) => set(() => confirmed = v == true),
                        ),
                      ],
                      field(reason, 'Lý do trả hàng'),
                      if (qty.text.isNotEmpty && !valid)
                        hint('Số lượng vượt phiếu gốc hoặc tồn khả dụng.'),
                      if (credit > initial.outstanding ||
                          refunded > initial.refundable)
                        hint(
                          'Kiểm tra số còn nợ và tiền đã thanh toán có chứng từ.',
                        ),
                    ]),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(ctx),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  onPressed:
                      saving ||
                          !valid ||
                          refunded < 0 ||
                          credit < 0 ||
                          credit > initial.outstanding ||
                          refunded > initial.refundable ||
                          (refunded > 0 && !confirmed)
                      ? null
                      : () async {
                          set(() => saving = true);
                          try {
                            await c.submitSupplierReturn(
                              OfflineBookOperation.returnSlip(
                                id: id,
                                actorId: c.actor!.id,
                                adminEpoch: epoch,
                                // The books as the form showed them.
                                slip: ReturnSlip.supplierReturn(
                                  basis,
                                  billId: billId,
                                  quantity: quantity,
                                  credit: credit,
                                  refund: refunded,
                                  method: method,
                                  reason: reason.text,
                                  date: BusinessLedger.today(),
                                ),
                              ),
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                          } on ReturnUnverified catch (e) {
                            // Đã nằm trong trạng thái đồng bộ: đóng để không
                            // lập lại.
                            unverified = e;
                            if (ctx.mounted) Navigator.pop(ctx);
                          } catch (e) {
                            if (ctx.mounted) {
                              set(() => saving = false);
                              _saveFailureNotice(e);
                            }
                          }
                        },
                  child: const Text('Lưu phiếu trả'),
                ),
              ],
            );
          },
        ),
      );
      if (unverified != null && mounted) {
        await _showUnverified(
          context,
          'Phiếu trả chưa xác minh',
          '${bill['label']} · ${unverified!.message}',
        );
      }
    } finally {
      qty.dispose();
      refund.dispose();
      reason.dispose();
    }
  }

  Future<void> stockForm(bool damage) async {
    final choices = [
      for (final p in c.data.products)
        if (!p.deleted)
          for (final l in p.lots)
            if (l['adminVoided'] != true &&
                l['area'] is int &&
                (!damage || (l['area'] as int) > (l['reserved'] as int? ?? 0)))
              (
                product: p.id,
                lot: l['id'] as String,
                quantity: l['area'] as int,
                label:
                    "${p.code} · Lô ${l['lotNumber'] ?? '—'} · ${area(l['area'] as int)} ${p.unit}",
              ),
    ];
    if (choices.isEmpty) {
      Get.snackbar('Chưa có lô', 'Chưa có lô phù hợp để kiểm tra.');
      return;
    }
    var selected = 0;
    final qty = TextEditingController(), reason = TextEditingController();
    final id = newId();
    var saving = false;
    try {
      await safeDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
            title: Text(damage ? 'Ghi hàng hỏng' : 'Kiểm kê tồn kho'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: _uiFormChildren([
                  DropdownButtonFormField<int>(
                    initialValue: selected,
                    isExpanded: true,
                    items: [
                      for (var i = 0; i < choices.length; i++)
                        DropdownMenuItem(
                          value: i,
                          child: Text(
                            choices[i].label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: saving ? null : (v) => set(() => selected = v!),
                  ),
                  TextField(
                    controller: qty,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Số lượng thực còn',
                    ),
                  ),
                  field(reason, 'Lý do điều chỉnh'),
                  hint('Giữ nguyên số lượng nhập gốc và lượng đang giữ.'),
                ]),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        set(() => saving = true);
                        try {
                          final value = decimal(qty.text);
                          if (qty.text.trim().isEmpty ||
                              !value.isFinite ||
                              value < 0 ||
                              value > 1000000) {
                            throw ArgumentError('Số lượng không hợp lệ.');
                          }
                          final row = choices[selected];
                          await c.verifyUnitCorrectionReady();
                          await c.change(
                            (d, a) => BusinessLedger.count(
                              d,
                              a,
                              id: id,
                              productId: row.product,
                              lotId: row.lot,
                              expected: row.quantity,
                              actual: areaUnits(value),
                              reason: reason.text,
                              damage: damage,
                            ),
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                        } catch (e) {
                          if (ctx.mounted) {
                            set(() => saving = false);
                            _saveFailureNotice(e);
                          }
                        }
                      },
                child: const Text('Lưu'),
              ),
            ],
          ),
        ),
      );
    } finally {
      qty.dispose();
      reason.dispose();
    }
  }

  Widget fundSummary(ShopData d, String method) {
    final f = BusinessLedger.fund(d, method);
    final last =
        (BusinessLedger.of(
                d,
                'fundClose',
              ).where((r) => r['method'] == method).toList()
              ..sort((a, b) => '${b['at']}'.compareTo('${a['at']}')))
            .firstOrNull;
    final variance = (last?['details'] as Map?)?['variance'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  method == 'cash'
                      ? Icons.account_balance_wallet_outlined
                      : Icons.account_balance_outlined,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    methodText(method),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            titleText(
              f.subtotal == null ? 'Chưa thiết lập số dư' : money(f.subtotal!),
            ),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('Thu ${money(f.incoming)}'),
                Text('Chi ${money(f.outgoing)}'),
                if (variance is int) Text('Lệch lần kiểm tra ${money(variance)}'),
              ],
            ),
            if (f.since != null) hint('Số dư tính từ mốc ${dayLabel(f.since)}'),
            if (canWrite) TextButton.icon(
              icon: Icon(f.since == null ? Icons.add_card : Icons.fact_check_outlined),
              label: Text(f.since == null ? 'Thiết lập số dư' : 'Kiểm tra số dư'),
              onPressed: () => form(f.since == null ? 'fundOpen' : 'fundClose', initialMethod: method),
            ),
            if (f.unclassifiedReceipts +
                    f.unclassifiedRefunds +
                    f.unlinkedPurchases +
                    f.changedPayroll +
                    f.deliveries >
                0)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Giao dịch chưa rõ thông tin'),
                children: [
                  if (f.unclassifiedReceipts != 0)
                    Text(
                      'Thu thiếu phương thức ${money(f.unclassifiedReceipts)}',
                    ),
                  if (f.unclassifiedRefunds != 0)
                    Text(
                      'Tiền hoàn chưa phân loại ${money(f.unclassifiedRefunds)}',
                    ),
                  if (f.unlinkedPurchases > 0)
                    Text(
                      '${f.unlinkedPurchases} phiếu nhập chưa rõ thanh toán lúc nhập',
                    ),
                  if (f.changedPayroll > 0)
                    Text(
                      '${f.changedPayroll} thay đổi lương cần kiểm tra chứng từ',
                    ),
                  if (f.deliveries > 0)
                    Text(
                      '${f.deliveries} chuyến giao cần đối chiếu tiền thực trả',
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget supplierWorkspace(ShopData d) {
    final suppliers = BusinessLedger.suppliers(d);
    final profiles = {
      for (final supplier in suppliers) supplier['id']: supplier,
    };
    final bills = BusinessLedger.of(d, 'supplierBill');
    final billIds = {for (final b in bills) b['id']: b};
    final billedReceipts = bills.map((b) => b['ref']).toSet();
    final supplierIds = {
      for (final b in bills) b['id']: BusinessLedger.supplierForBill(d, b),
    };
    final balances = <Object?, int>{};
    for (final b in bills) {
      final id = supplierIds[b['id']];
      balances[id] = (balances[id] ?? 0) + BusinessLedger.supplierDue(d, b);
    }
    final paid = bills.fold<int>(
      0,
      (s, b) => s + BusinessLedger.supplierPaid(d, b),
    );
    final totalDue = bills.fold<int>(
      0,
      (s, b) => s + BusinessLedger.supplierDue(d, b),
    );
    final today = BusinessLedger.today();
    final overdue = bills
        .where((b) {
          final limit = BusinessLedger.supplierDueDate(d, b['id'] as String);
          return limit != null &&
              limit.compareTo(today) < 0 &&
              BusinessLedger.supplierDue(d, b) > 0;
        })
        .fold<int>(0, (s, b) => s + BusinessLedger.supplierDue(d, b));
    bool matches(String text) =>
        ShopData.normalizeProductText(text)
            .contains(ShopData.normalizeProductText(query));
    final directory = suppliers
        .where((r) => matches("${r['code']} ${r['label']} ${r['phone']}"))
        .toList();
    final transactions = <({Json row, String name, bool stock})>[];
    void include(Json r, Object? id, String name, bool stock) {
      final kind = stock ? 'stockReceipt' : r['kind'];
      final code = stock
          ? readableDocumentCode('PN', r['id'])
          : _businessVoucherCode(r);
      if ((selectedSupplier == null || selectedSupplier == id) &&
          (filter == null || filter == kind) &&
          matches(
            "$name ${profiles[id]?['code'] ?? ''} $code ${r['product'] ?? ''} ${r['label'] ?? ''} ${r['note'] ?? ''}",
          )) {
        transactions.add((row: r, name: name, stock: stock));
      }
    }

    for (final r in d.businessEntries.where(
      (r) => visibleKinds.contains(r['kind']),
    )) {
      final b = r['kind'] == 'supplierBill' ? r : billIds[r['ref']];
      final id = supplierIds[b?['id']];
      include(
        r,
        id,
        '${profiles[id]?['label'] ?? b?['label'] ?? r['label']}',
        false,
      );
    }
    for (final r in d.stockMoves.where(
      (r) => r['type'] == 'Nhập kho' && !billedReceipts.contains(r['id']),
    )) {
      include(
        r,
        r['supplierId'],
        "${profiles[r['supplierId']]?['label'] ?? r['supplierName'] ?? '—'}",
        true,
      );
    }
    transactions.sort((a, b) => '${b.row['at']}'.compareTo('${a.row['at']}'));
    int last(int count) => count == 0 ? 0 : (count - 1) ~/ 10;
    final dp = directoryPage.clamp(0, last(directory.length));
    final tp = page.clamp(0, last(transactions.length));
    Widget pager(int current, int count, ValueChanged<int> change) =>
        count <= 10
        ? const SizedBox.shrink()
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Trang trước',
                onPressed: current == 0
                    ? null
                    : () => setState(() => change(current - 1)),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('${current + 1} / ${last(count) + 1}'),
              IconButton(
                tooltip: 'Trang sau',
                onPressed: current == last(count)
                    ? null
                    : () => setState(() => change(current + 1)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          );
    void select(Json r) => setState(() {
      selectedSupplier = r['id'] as String;
      transactionsTab = true;
      page = 0;
      filter = null;
      search.clear();
      query = '';
    });
    Widget directoryPanel() => panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          titleText('Danh mục nhà cung cấp', size: 16),
          if (c.catalogSupplierAutoError != null)
            Text(c.catalogSupplierAutoError!),
          if (canWrite)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => supplierForm(),
                icon: const Icon(Icons.add),
                label: const Text('Thêm nhà cung cấp'),
              ),
            ),
          _bookTable(
            headers: const ['Mã NCC', 'Tên NCC', 'Còn nợ', 'Sửa'],
            weights: const [1, 1.6, 1.2],
            actionWidths: const {0: 70, 3: 48},
            rows: [
              for (final r in directory.skip(dp * 10).take(10))
                [
                  for (final label in [
                    '${r['code']}',
                    "${r['label']}${r['active'] == false ? ' (ngừng dùng)' : ''}",
                    money(balances[r['id']] ?? 0),
                  ])
                    InkWell(
                      onTap: () => select(r),
                      child: Container(
                        alignment: Alignment.center,
                        constraints: const BoxConstraints(minHeight: 40),
                        child: Text(
                          label,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: selectedSupplier == r['id']
                              ? const TextStyle(
                                  color: blue,
                                  fontWeight: FontWeight.bold,
                                )
                              : null,
                        ),
                      ),
                    ),
                  if (canWrite)
                    IconButton(
                      tooltip: 'Sửa nhà cung cấp',
                      onPressed: () => supplierForm(r),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                    )
                  else
                    const SizedBox.shrink(),
                ],
            ],
          ),
          if (directory.isEmpty) hint('Không có nhà cung cấp phù hợp.'),
          pager(dp, directory.length, (next) => directoryPage = next),
        ],
      ),
    );
    Widget transactionPanel() => panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          titleText('Lịch sử giao dịch', size: 16),
          if (selectedSupplier != null)
            Text("${profiles[selectedSupplier]?['label'] ?? ''}"),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PopupMenuButton<String>(
                tooltip: 'Lọc loại chứng từ',
                icon: Icon(
                  filter == null ? Icons.filter_list : Icons.filter_alt,
                  color: blue,
                ),
                onSelected: (v) => setState(() {
                  filter = v == 'all' ? null : v;
                  page = 0;
                }),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'all', child: Text('Tất cả')),
                  for (final kind in visibleKinds)
                    PopupMenuItem(
                      value: kind,
                      child: Text(BusinessLedger.kinds[kind]!),
                    ),
                  const PopupMenuItem(
                    value: 'stockReceipt',
                    child: Text('Chỉ ghi kho'),
                  ),
                ],
              ),
              TextButton(
                onPressed: () => setState(() {
                  selectedSupplier = null;
                  filter = null;
                  search.clear();
                  query = '';
                  page = 0;
                }),
                child: const Text('Tất cả giao dịch'),
              ),
              if (canWrite)
                for (final key in visibleActions)
                  OutlinedButton.icon(
                    onPressed: () => form(key),
                    icon: Icon(actions[key]!.$2),
                    label: Text(actions[key]!.$1),
                  ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (_, box) {
              final table = _bookTable(
                headers: const [
                  'Ngày',
                  'Mã chứng từ',
                  'Nhà cung cấp',
                  'Loại giao dịch',
                  'Số tiền',
                  'Thao tác',
                ],
                weights: const [1, 1.35, 1.5, 1.25, 1.2],
                actionWidths: const {5: 56},
                rows: [
                  for (final t in transactions.skip(tp * 10).take(10))
                    [
                      Text(dayLabel(t.row['date'] ?? t.row['at'])),
                      if (t.stock)
                        Text(readableDocumentCode('PN', t.row['id']))
                      else
                        InkWell(
                          onTap: () => safeDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text(_businessVoucherCode(t.row)),
                              scrollable: true,
                              content: SizedBox(
                                width: 420,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: _voucherCells(
                                    d,
                                    t.row,
                                  ).sublist(2, 5),
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('Đóng'),
                                ),
                              ],
                            ),
                          ),
                          child: Text(
                            _businessVoucherCode(t.row),
                            style: const TextStyle(color: blue),
                          ),
                        ),
                      Text(
                        t.name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        t.stock
                            ? 'Chỉ ghi kho'
                            : BusinessLedger.kinds[t.row['kind']]!,
                      ),
                      Text(t.stock
                          ? switch (BusinessLedger.payableReceipt(d, t.row).value) {
                              final int value => money(value), _ => '—',
                            }
                          : money(t.row['amount'] as int)),
                      if (t.stock)
                        Tooltip(
                          message: "${t.row['product']}",
                          child: const Icon(
                            Icons.inventory_2_outlined,
                            size: 18,
                          ),
                        )
                      else
                        _voucherCells(d, t.row).last,
                    ],
                ],
              );
              return box.maxWidth >= 690
                  ? table
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(width: 690, child: table),
                    );
            },
          ),
          if (transactions.isEmpty) hint('Chưa có giao dịch phù hợp.'),
          pager(tp, transactions.length, (next) => page = next),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 840;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: search,
              onChanged: (v) => setState(() {
                query = v.trim();
                directoryPage = 0;
                page = 0;
              }),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Tìm nhà cung cấp, phiếu nhập',
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final m in [
                  (
                    'Phải trả',
                    totalDue,
                    Icons.account_balance_wallet_outlined,
                    VlxdPalette.warning,
                  ),
                  (
                    'Đã trả',
                    paid,
                    Icons.payments_outlined,
                    VlxdPalette.success,
                  ),
                  (
                    'Quá hạn',
                    overdue,
                    Icons.warning_amber_outlined,
                    overdue > 0 ? VlxdPalette.danger : blue,
                  ),
                ])
                  SizedBox(
                    width: (box.maxWidth - 16) / 3,
                    child: box.maxWidth >= 650
                        ? _uiMetric(m.$1, money(m.$2), m.$3, m.$4)
                        : panel(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 8,
                            ),
                            Column(
                              children: [
                                Text(m.$1, textAlign: TextAlign.center),
                                Text(
                                  money(m.$2),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: m.$4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (narrow) ...[
              Wrap(
                spacing: 8,
                children: [
                  for (final item in [
                    ('Nhà cung cấp', false),
                    ('Giao dịch', true),
                  ])
                    ChoiceChip(
                      label: Text(item.$1),
                      selected: transactionsTab == item.$2,
                      onSelected: (_) =>
                          setState(() => transactionsTab = item.$2),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (transactionsTab) transactionPanel() else directoryPanel(),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 35, child: directoryPanel()),
                  const SizedBox(width: 12),
                  Expanded(flex: 65, child: transactionPanel()),
                ],
              ),
          ],
        );
      },
    );
  }

  bool _movesMoney(Json row) => ['cash', 'bank'].any((method) =>
      BusinessLedger.fundMovement(c.data, row, method) != 0);

  Future<void> _viewPayment(String id) async {
    final payments = accountingPaymentRows(c.data);
    final rows = payments.skip(1).where((row) => row[1] == id).toList();
    if (rows.isEmpty) {
      _savedNotice(context, 'Chưa tìm thấy dòng tiền của chứng từ trong Sổ thu chi.');
      return;
    }
    final first = rows.first;
    await safeDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Phiếu trong Sổ thu chi'),
      content: SizedBox(width: 400, child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(ledgerDisplayValue(payments.first, first, 1), style: const TextStyle(fontWeight: FontWeight.bold)),
          Text('${dayLabel(first[2])} · ${first[3]}'),
          const SizedBox(height: 12),
          _bookTable(headers: const ['Quỹ', 'Thu / chi'], weights: const [1, 1],
            rows: [for (final row in rows) [Text(methodText(row[8])), Text(money(row[4] as int))]]),
          const SizedBox(height: 8),
          Text('${first[7]}'),
        ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng'))],
    ));
  }

  List<Widget> _voucherCells(ShopData d, Json row) {
    final kind = row['kind'] as String;
    final bill = kind == 'supplierBill';
    final details = BusinessLedger.supplierReturnDetails(row);
    final variance = (row['details'] as Map?)?['variance'];
    final due = bill
        ? BusinessLedger.supplierDueDate(d, row['id'] as String)
        : null;
    final displayNote =
        !['supplierDueDate', 'dueDate'].contains(kind) &&
        !((row['note'] as String).startsWith('Phiếu nhập receipt-'));
    final reversible =
        kind == 'expense' || BusinessLedger.fundKinds.contains(kind);
    final reverseKind = kind == 'expense' ? 'expenseReverse' : 'financeReverse';
    final reversed =
        reversible &&
        BusinessLedger.of(d, reverseKind).any((r) => r['ref'] == row['id']);
    final displayAmount =
        widget.section == BusinessLedgerSection.cash && details != null
        ? details['refund'] as int
        : row['amount'] as int;
    final showAmount = displayAmount != 0 || ['fundOpen', 'fundClose'].contains(kind);
    final items = <PopupMenuEntry<String>>[
      if (widget.section == BusinessLedgerSection.cash && _movesMoney(row))
        const PopupMenuItem(value: 'viewPayment', child: Text('Xem trong Sổ thu chi')),
      if (canWrite && bill) ...[
        if (BusinessLedger.supplierDue(d, row) > 0)
          const PopupMenuItem(
            value: 'supplierPay',
            child: Text('Trả nhà cung cấp'),
          ),
        const PopupMenuItem(
          value: 'supplierDueDate',
          child: Text('Đặt hạn thanh toán'),
        ),
        if (BusinessLedger.canChangeBillSupplier(d, row))
          PopupMenuItem(
            value: 'supplierLink',
            child: Text(BusinessLedger.supplierForBill(d, row) == null
                ? 'Liên kết nhà cung cấp' : 'Đổi nhà cung cấp'),
          ),
        const PopupMenuItem(
          value: 'supplierReturn',
          child: Text('Trả hàng theo lô'),
        ),
      ],
      if (canWrite && reversible && !reversed)
        PopupMenuItem(value: reverseKind, child: const Text('Ghi bút toán bù')),
    ];
    return [
      Text(_businessVoucherCode(row)),
      Text(dayLabel(row['date'])),
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text("${BusinessLedger.kinds[kind]} · ${bill ? BusinessLedger.supplierNameForBill(d, row) : row['label']}",
          style: const TextStyle(fontWeight: FontWeight.w700)),
        if (bill)
          Text(
            'Đã trả ${money(BusinessLedger.supplierPaid(d, row))} · Còn phải trả ${money(BusinessLedger.supplierDue(d, row))}',
          ),
        if (bill && BusinessLedger.supplierForBill(d, row) == null)
          hint('Chưa liên kết hồ sơ nhà cung cấp'),
        if (due != null) Text('Hạn trả ${dayLabel(due)}'),
        if (details != null)
          Text(
            "Trả ${area(details['quantity'] as int)} ${details['unit']} · Giảm nợ ${money(details['credit'] as int)} · Đã nhận ${money(details['refund'] as int)}",
          ),
        if (variance is int)
          Text('Chênh lệch đối chiếu ${money(variance)}'),
        if (!displayNote && ['supplierDueDate', 'dueDate'].contains(kind))
          Text('Hạn thanh toán ${dayLabel(row['note'])}'),
        if (displayNote && (row['note'] as String).isNotEmpty)
          Text(row['note'] as String),
        if (bill && BusinessLedger.supplierActivity(d, row).isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Lịch sử giao dịch'),
            children: [
              _bookTable(headers: const ['Chứng từ', 'Ngày', 'Số tiền'], weights: const [1.5, 1, 1],
                rows: [for (final entry in (BusinessLedger.supplierActivity(d, row).toList()
                    ..sort((a, b) => '${b['at']}'.compareTo('${a['at']}')))) [
                  Text('${BusinessLedger.kinds[entry['kind']]}'), Text(dayLabel(entry['date'])),
                  Text(money(entry['amount'] as int)),
                ]]),
            ],
          ),
      ]),
      Text(showAmount ? money(displayAmount) : '—'),
      Text([methodText(row['method']), if (reversed) 'Đã bù'].where((s) => s.isNotEmpty).join(' · ')),
      if (items.isEmpty) const SizedBox.shrink() else PopupMenuButton<String>(
        tooltip: 'Thao tác chứng từ',
        itemBuilder: (_) => items,
        onSelected: (value) {
          if (value == 'viewPayment') {
            _viewPayment(row['id'] as String);
          } else if (value == 'supplierReturn') {
            attempt(() => returnForm(row));
          } else if (value == reverseKind) {
            form(value, original: row);
          } else {
            form(value, target: row['id'] as String);
          }
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final d = c.data;
    if (widget.section == BusinessLedgerSection.supplier) return supplierWorkspace(d);
    final activeFilter = visibleKinds.contains(filter) ? filter : null;
    final term = ShopData.normalizeProductText(widget.cashSearch);
    final rows =
        d.businessEntries
            .where(
              (r) =>
                  visibleKinds.contains(r['kind']) &&
                  (widget.period == null || BusinessReview.inPeriod(
                    r['date'], widget.period!.start, widget.period!.end)) &&
                  (activeFilter == null || r['kind'] == activeFilter) &&
                  (term.isEmpty || _cashEntryMatches(r, term)) &&
                  (widget.section != BusinessLedgerSection.cash ||
                      r['kind'] != 'supplierReturn' ||
                      (BusinessLedger.supplierReturnDetails(r)!['refund']
                              as int) >
                          0),
            )
            .toList()
          ..sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
    final current = page
        .clamp(0, rows.isEmpty ? 0 : (rows.length - 1) ~/ 15)
        .toInt();
    final cash = widget.section == BusinessLedgerSection.cash;
    final cashFund = cash ? BusinessLedger.fund(d, 'cash').subtotal : null;
    final bankFund = cash ? BusinessLedger.fund(d, 'bank').subtotal : null;
    final report = cash && widget.period != null
        ? BusinessReview.calculate(d, widget.period!.start, widget.period!.end) : null;
    final operatingExpense = report?.rows[8][1];
    final automaticRows = cash ? accountingPaymentRows(d).skip(1).where((row) =>
      ['salePayment', 'saleRefund'].contains(row[9]) && row[5] != 'Có' &&
      (term.isEmpty || ShopData.normalizeProductText('${row.join(' ')} ${readableDocumentCode(_accInt(row[4]) < 0 ? 'PC' : 'PT', row[1])} ${methodText(row[8])}').contains(term)) &&
      (widget.period == null || BusinessReview.inPeriod(row[2], widget.period!.start, widget.period!.end)))
      .toList() : <List<Object?>>[];
    automaticRows.sort((a, b) => '${b[2]}'.compareTo('${a[2]}'));
    final overdue = widget.section == BusinessLedgerSection.receivables
        ? BusinessLedger.overdue(d)
        : const <Json>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (cash && canWrite) Padding(padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(spacing: 8, runSpacing: 6, children: [
            FilledButton.icon(onPressed: () => form('expense'), icon: Icon(actions['expense']!.$2),
                label: Text(actions['expense']!.$1)),
            OutlinedButton.icon(onPressed: () => form('otherIncome'), icon: Icon(actions['otherIncome']!.$2),
                label: Text(actions['otherIncome']!.$1)),
            PopupMenuButton<String>(tooltip: 'Nghiệp vụ quỹ', onSelected: (key) => form(key),
              itemBuilder: (_) => [for (final key in visibleActions.skip(2))
                PopupMenuItem(value: key, child: Text(actions[key]!.$1))],
              child: const Padding(padding: EdgeInsets.all(12), child: Row(mainAxisSize: MainAxisSize.min,
                children: [Text('Nghiệp vụ quỹ'), Icon(Icons.arrow_drop_down)]))),
          ])),
        if (cash)
          LayoutBuilder(
            builder: (context, box) => box.maxWidth < 650
                ? Column(
                    children: [fundSummary(d, 'cash'), const SizedBox(height: 8), fundSummary(d, 'bank')],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: fundSummary(d, 'cash')),
                      const SizedBox(width: 10),
                      Expanded(child: fundSummary(d, 'bank')),
                    ],
                  ),
          ),
        if (cash) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 6, children: [
            Text('Tổng số dư theo sổ: ${cashFund == null || bankFund == null ? 'Chưa đủ mốc quỹ' : money(cashFund + bankFund)}', style: const TextStyle(fontWeight: FontWeight.w700)),
            if (report != null) Text('Chi phí vận hành trong kỳ: ${operatingExpense is int ? money(operatingExpense) : 'Cần đối chiếu'}'),
          ]),
          hint('Số dư là số hiện tại; lịch sử và chi phí theo kỳ đã chọn. Khoản chưa rõ quỹ không tự phân bổ.'),
          const SizedBox(height: 8),
        ],
        if (canWrite && !cash)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final key in visibleActions)
                OutlinedButton.icon(
                  onPressed: () => form(key),
                  icon: Icon(actions[key]!.$2),
                  label: Text(actions[key]!.$1),
                ),

            ],
          ),
        if (overdue.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('${overdue.length} đơn quá hạn'),
          for (final o in overdue.take(5))
            ListTile(
              dense: true,
              title: Text(o['customerName'] as String? ?? 'Khách hàng'),
              subtitle: Text(
                'Hạn ${dayLabel(BusinessLedger.dueFor(d, o['id'] as String)?['note'])}',
              ),
              trailing: Text(money(ShopData.balanceDue(o))),
            ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Lịch sử giao dịch',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Lọc loại chứng từ',
              icon: Icon(
                activeFilter == null ? Icons.filter_list : Icons.filter_alt,
                color: blue,
              ),
              onSelected: (v) => setState(() {
                filter = v == 'all' ? null : v;
                page = 0;
              }),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'all', child: Text('Tất cả')),
                for (final key in visibleKinds)
                  PopupMenuItem(
                    value: key,
                    child: Text(BusinessLedger.kinds[key]!),
                  ),
              ],
            ),
          ],
        ),
        if (cash && activeFilter == null) ...[
          const SizedBox(height: 6),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('Thu tiền và hoàn tiền từ bán hàng (${automaticRows.length})'),
            children: [
              if (automaticRows.isEmpty) hint('Chưa có giao dịch bán hàng trong kỳ.'),
              if (automaticRows.isNotEmpty) _bookTable(
                headers: const ['Chứng từ / khách', 'Ngày / quỹ', 'Số tiền'], weights: const [1.4, 1.25, 1],
                rows: [for (final row in automaticRows.take(20)) [
                  Text("${row[9] == 'saleRefund' ? 'Hoàn tiền' : 'Thu tiền'} · ${row[3]}"),
                  Text("${_accDateDisplay('${row[2]}')} · ${methodText(row[8]).isEmpty ? 'Chưa rõ quỹ' : methodText(row[8])}"),
                  Text(money(_accInt(row[4]))),
                ]]),
              if (automaticRows.length > 20) hint('Xem toàn bộ tại Sổ thu chi.'),
            ],
          ),
        ],
        if (rows.isNotEmpty) LayoutBuilder(builder: (context, box) {
          final pageRows = [for (final row in rows.skip(current * 15).take(15)) _voucherCells(d, row)];
          if (_ledgerWidth(context, box.maxWidth) >= 700) {
            return _bookTable(headers: const ['Mã chứng từ', 'Ngày', 'Nội dung', 'Số tiền', 'Quỹ', 'Thao tác'],
              weights: const [1.25, 1, 2.5, 1.15, 1], actionWidths: const {5: 68}, rows: pageRows);
          }
          return Column(children: [for (final cells in pageRows) Card(
            child: Padding(padding: const EdgeInsets.all(10), child: Column(children: [
              Row(children: [Expanded(child: cells[0]), cells[5]]),
              cells[2],
              Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 4,
                children: [cells[1], cells[3], cells[4]]),
            ])),
          )]);
        }),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('Chưa có giao dịch phù hợp.'),
          ),
        if (rows.length > 15)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Trang trước',
                onPressed: current == 0
                    ? null
                    : () => setState(() => page = current - 1),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('${current + 1}/${(rows.length + 14) ~/ 15}'),
              IconButton(
                tooltip: 'Trang sau',
                onPressed: (current + 1) * 15 >= rows.length
                    ? null
                    : () => setState(() => page = current + 1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
      ],
    );
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }
}
