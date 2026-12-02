part of 'app.dart';

class PurchaseHistoryPage extends StatefulWidget {
  const PurchaseHistoryPage({this.customerId, this.embedded = false, super.key});

  final String? customerId;
  final bool embedded;

  @override
  State<PurchaseHistoryPage> createState() => _PurchaseHistoryPageState();
}

String _purchaseCustomerCode(Json row) => readableDocumentCode('KH', row['id']);

class _PurchaseHistoryPageState extends State<PurchaseHistoryPage> {
  String query = '';
  String? customerId;
  String? orderId;
  bool sendingCustomer = false;
  late final ShopController openedShop;
  String? openedActor;

  @override
  void initState() {
    super.initState();
    customerId = widget.customerId;
    openedShop = Get.find<ShopController>();
    openedActor = openedShop.actor?.id;
  }

  @override
  Widget build(BuildContext context) => GetBuilder<ShopController>(
    builder: (shop) {
      if (!identical(shop, openedShop) ||
          shop.actor?.id != openedActor ||
          openedActor == null) {
        return Scaffold(
          appBar: AppBar(title: const Text('Lịch sử mua hàng')),
          body: const Center(child: Text('Phiên đã đổi. Mở lại lịch sử.')),
        );
      }
      final customer = shop.data.customers
          .where((row) => row['id'] == customerId &&
              (widget.customerId == customerId || row['active'] != false))
          .firstOrNull;
      final orders = customer == null
          ? <Json>[]
          : purchasesFor(shop.data, customerId!);
      final order = orders.where((row) => row['id'] == orderId).firstOrNull;
      final body = SafeArea(
          child: Column(
            children: [
              if (widget.embedded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: Align(alignment: Alignment.centerLeft, child: titleText('Lịch sử khách hàng')),
                ),
              if (shop.showingOfflineSnapshot)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Dữ liệu đã lưu trên máy. Có thể chưa cập nhật.'),
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final wide = box.maxWidth >= 700 && MediaQuery.textScalerOf(context).scale(14) <= 18;
                    final inlineDetail = box.maxWidth >= 1240 && MediaQuery.textScalerOf(context).scale(14) <= 16;
                    final customers = _customerList(shop, table: wide && customer == null);
                    final history = customer == null
                        ? const Center(
                            child: Text('Chọn khách để xem hóa đơn.'),
                          )
                        : _orderList(
                            shop,
                            customer,
                            orders,
                            inlineDetail: inlineDetail,
                          );
                    if (!wide) return customer == null ? customers : history;
                    if (customer == null) {
                      return Center(child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1050), child: customers));
                    }
                    return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1400), child: Row(
                      children: [
                        SizedBox(
                          width: inlineDetail ? 255 : 220,
                          child: customers,
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(child: history),
                        if (inlineDetail && order != null) ...[
                          const VerticalDivider(width: 1),
                          Expanded(
                            child: _PurchaseReorder(
                              key: ValueKey(jsonEncode(order)),
                              shop: shop,
                              order: order,
                              onSent: () {
                                if (!widget.embedded && mounted) Navigator.of(context).pop();
                              },
                              onClose: () => setState(() => orderId = null),
                            ),
                          ),
                        ],
                      ],
                    )));
                  },
                ),
              ),
            ],
          ),
        );
      return widget.embedded
          ? body
          : Scaffold(appBar: AppBar(title: const Text('Lịch sử mua hàng')), body: body);
    },
  );

  Widget _customerList(ShopController shop, {bool table = false}) {
    final words = ShopData.normalizeProductText(query).split(RegExp(r'\s+'));
    final digits = query.replaceAll(RegExp(r'\D'), '');
    final phoneSearch =
        digits.isNotEmpty &&
        !RegExp(r'[A-Za-z]').hasMatch(query) &&
        RegExp(r'^[0-9 ()+.-]+$').hasMatch(query);
    final matches = shop.data.customers.where((row) {
      if (row['active'] == false) return false;
      final text = ShopData.normalizeProductText(
        '${row['name']} ${row['id']} ${_purchaseCustomerCode(row)} ${row['phone'] ?? ''}',
      );
      final phone = '${row['phone'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
      return words.every(text.contains) ||
          (phoneSearch && phone.contains(digits));
    }).toList();
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          TextFormField(
            initialValue: query,
            onChanged: (value) => setState(() => query = value),
            decoration: const InputDecoration(
              labelText: 'Tên, mã hoặc số điện thoại',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 8),
          if (table) Container(color: const Color(0xFFE8F1FC), padding: const EdgeInsets.all(10), child: const Row(children: [
            Expanded(flex: 3, child: Text('Mã KH')),
            Expanded(flex: 5, child: Text('Khách hàng')),
            Expanded(flex: 3, child: Text('Số điện thoại')),
            Expanded(flex: 3, child: Text('Còn nợ', textAlign: TextAlign.end)),
            SizedBox(width: 20),
          ])),
          Expanded(
            child: matches.isEmpty
                ? const Center(child: Text('Không tìm thấy khách hàng.'))
                : ListView.builder(
                    itemCount: matches.length,
                    itemBuilder: (context, index) {
                      final row = matches[index];
                      if (table) {
                        Widget cell(String value, int flex, {bool end = false}) => Expanded(flex: flex,
                          child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis,
                            textAlign: end ? TextAlign.end : TextAlign.start, style: const TextStyle(fontSize: 13)));
                        return Column(children: [
                          Material(color: Colors.white, child: InkWell(onTap: () => setState(() {
                            customerId = row['id'] as String;
                            orderId = null;
                          }), child: Padding(padding: const EdgeInsets.all(10), child: Row(children: [
                            cell(_purchaseCustomerCode(row), 3), cell('${row['name']}', 5),
                            cell('${row['phone'] ?? ''}', 3), cell(money(shop.data.debt(row['id'] as String)), 3, end: true),
                            const Icon(Icons.chevron_right, size: 20, color: blue),
                          ])))),
                          const Divider(height: 1),
                        ]);
                      }
                      return ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        selected: customerId == row['id'],
                        title: Text(
                          '${row['name']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${_purchaseCustomerCode(row)} · ${row['phone'] ?? ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => setState(() {
                          customerId = row['id'] as String;
                          orderId = null;
                        }),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _orderList(
    ShopController shop,
    Json customer,
    List<Json> orders, {
    required bool inlineDetail,
  }) {
    final id = customer['id'] as String;
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: orders.isEmpty ? 2 : orders.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleText('${customer['name']}', size: 20),
                Text('Mã khách: ${_purchaseCustomerCode(customer)}'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    Text('${orders.length} đơn'),
                    Text('Tổng mua: ${money(purchaseTotal(orders))}'),
                    Text('Còn nợ: ${money(shop.data.debt(id))}'),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: customer['active'] == false || sendingCustomer
                          ? null
                          : () async {
                              setState(() => sendingCustomer = true);
                              try {
                                final sent = await _sendPurchase(
                                  this.context,
                                  shop,
                                  id,
                                );
                                if (sent && mounted && !widget.embedded) {
                                  Navigator.of(this.context).pop();
                                }
                              } finally {
                                if (mounted) {
                                  setState(() => sendingCustomer = false);
                                }
                              }
                            },
                      icon: const Icon(Icons.add_shopping_cart),
                      label: const Text('Mua thêm'),
                    ),
                    TextButton(
                        onPressed: () => setState(() {
                          customerId = null;
                          orderId = null;
                        }),
                        child: const Text('Đổi khách'),
                      ),
                  ],
                ),
                if (customer['active'] == false)
                  const Text('Khách đã ngừng sử dụng.'),
              ],
            ),
          );
        }
        if (orders.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Khách chưa có hóa đơn.'),
          );
        }
        final order = orders[index - 1];
        final lines = (order['lines'] as List? ?? const []).whereType<Map>();
        final names = lines
            .map((row) {
              final previous = previousPurchase(Json.from(row));
              final quantity = previous.quantity.replaceAll('.', ',');
              return '${row['name'] ?? 'Hàng hóa'}${quantity.isEmpty ? '' : ' × $quantity ${previous.unit}'}';
            })
            .toSet()
            .toList();
        final shortNames =
            names.take(2).join(', ') +
            (names.length > 2 ? ' +${names.length - 2}' : '');
        final date = purchaseDate(order);
        final status = order['status'];
        Future<Null> openOrder() async {
              if (inlineDetail) {
                setState(() => orderId = order['id'] as String);
                return;
              }
              final result = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (context) => Scaffold(
                    appBar: AppBar(title: Text('Hóa đơn ${order['id']}')),
                    body: SafeArea(
                      child: GetBuilder<ShopController>(
                        builder: (current) {
                          if (!identical(current, openedShop) ||
                              current.actor?.id != openedActor) {
                            return const Center(
                              child: Text('Phiên đã đổi. Mở lại lịch sử.'),
                            );
                          }
                          final fresh = purchasesFor(current.data, id)
                              .where((row) => row['id'] == order['id'])
                              .firstOrNull;
                          if (fresh == null) {
                            return const Center(
                              child: Text(
                                'Hóa đơn đã thay đổi hoặc không còn.',
                              ),
                            );
                          }
                          return _PurchaseReorder(
                            key: ValueKey(jsonEncode(fresh)),
                            shop: current,
                            order: fresh,
                            onSent: () => Navigator.of(context).pop(true),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              );
              if (result == true && context.mounted && mounted && !widget.embedded) {
                Navigator.of(context).pop();
              }
            }
        final dateText = date == null ? 'Chưa rõ ngày' : DateFormat('dd/MM/yyyy').format(date);
        return LayoutBuilder(builder: (context, bounds) {
          final table = bounds.maxWidth >= 460 && MediaQuery.textScalerOf(context).scale(14) <= 16;
          if (!table) {
            return Card(child: ListTile(
            dense: true,
            selected: inlineDetail && orderId == order['id'],
            title: Text('${order['id']} · ${money(order['total'] as int? ?? 0)}', maxLines: 2),
            subtitle: Text([dateText, shortNames, if (status != 'Đã bán') '$status'].where((v) => v.isNotEmpty).join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.chevron_right), onTap: openOrder,
          ));
          }
          Widget cell(String value, int flex, {bool end = false, bool bold = false}) => Expanded(flex: flex,
            child: Text(value, textAlign: end ? TextAlign.end : TextAlign.start,
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400, fontSize: 13)));
          return Column(children: [
            if (index == 1) Container(color: const Color(0xFFE8F1FC), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(children: [cell('Mã đơn / Ngày', 3, bold: true), cell('Hàng đã mua', 4, bold: true), cell('Tổng tiền', 3, end: true, bold: true), const SizedBox(width: 20)])),
            Material(color: inlineDetail && orderId == order['id'] ? const Color(0xFFE6F0FE) : Colors.white,
              child: InkWell(onTap: openOrder, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                child: Row(children: [cell('${order['id']} ·\n$dateText', 3, bold: true), cell([shortNames, if (status != 'Đã bán') '$status'].join(' · '), 4), cell(money(order['total'] as int? ?? 0), 3, end: true, bold: true), const Icon(Icons.chevron_right, size: 20, color: blue)])))),
            const Divider(height: 1),
          ]);
        });
      },
    );
  }
}

Future<bool> _sendPurchase(
  BuildContext context,
  ShopController shop,
  String customerId, {
  List<CartLine> Function(ShopData)? readLines,
}) async {
  final actor = shop.actor;
  final requestId = shop.requestId;
  final existing = shop.cart.toList();
  final previousCustomer = shop.draftCustomerId;
  var merge = false;
  if (existing.isNotEmpty) {
    final otherCustomer =
        previousCustomer.isNotEmpty && previousCustomer != customerId;
    final choice = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Giỏ đang có hàng'),
        content: Text(
          otherCustomer
              ? 'Giỏ thuộc khách khác. Mở giỏ để xử lý trước.'
              : 'Giữ các dòng đang có và dùng khách đã chọn cho giỏ này?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, !otherCustomer),
            child: Text(otherCustomer ? 'Mở giỏ hiện tại' : 'Giữ và tiếp tục'),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return false;
    if (!choice) {
      if (shop.actor != actor || shop.requestId != requestId) return false;
      shop.navigate(2);
      return true;
    }
    merge = true;
  }
  var sent = false;
  await attempt(() async {
    if (shop.actor != actor ||
        shop.requestId != requestId ||
        shop.draftCustomerId != previousCustomer ||
        !listEquals(shop.cart, existing)) {
      throw StateError('Giỏ hoặc phiên đã đổi. Thử lại.');
    }
    await shop.loadPurchaseCart(
      customerId: customerId,
      readLines: readLines,
      merge: merge,
    );
    sent = true;
  });
  return sent;
}

class _PurchaseReorder extends StatefulWidget {
  const _PurchaseReorder({
    required this.shop,
    required this.order,
    required this.onSent,
    this.onClose,
    super.key,
  });

  final ShopController shop;
  final Json order;
  final VoidCallback onSent;
  final VoidCallback? onClose;

  @override
  State<_PurchaseReorder> createState() => _PurchaseReorderState();
}

class _ReorderItem {
  _ReorderItem(this.row, Product? product) : previous = previousPurchase(row) {
    final supported =
        product != null &&
        (previous.unit == product.unit ||
            product.isSecondaryUnit(previous.unit));
    unit = supported ? previous.unit : product?.unit ?? '';
    quantity = TextEditingController(text: supported ? previous.quantity : '');
  }

  final Json row;
  final ({String unit, String quantity, bool fromSnapshot}) previous;
  late String unit;
  late final TextEditingController quantity;
  bool selected = false;
}

class _PurchaseReorderState extends State<_PurchaseReorder> {
  late final items = <_ReorderItem>[
    for (final row
        in (widget.order['lines'] as List? ?? const []).whereType<Map>())
      _ReorderItem(
        Json.from(row),
        reorderProduct(widget.shop.data, Json.from(row)),
      ),
  ];
  bool sending = false;

  @override
  void dispose() {
    for (final item in items) {
      item.quantity.dispose();
    }
    super.dispose();
  }

  String? _problem(ShopData data, _ReorderItem item) {
    final product = reorderProduct(data, item.row);
    final problem = reorderProductProblem(product);
    if (problem != null) return problem;
    if (item.unit != product!.unit && !product.isSecondaryUnit(item.unit)) {
      return 'Chọn đơn vị hiện hành.';
    }
    return null;
  }

  List<CartLine> _lines(ShopData data) => [
    for (final item in items.where((item) => item.selected))
      reorderLine(
        reorderProduct(data, item.row) ?? (throw StateError('Hàng không còn.')),
        item.unit,
        item.quantity.text,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final shop = widget.shop;
    final data = shop.data;
    final id = widget.order['customerId'] as String;
    final active = data.customers.any(
      (row) => row['id'] == id && row['active'] != false,
    );
    final eligible = items
        .where(
          (item) =>
              reorderProductProblem(reorderProduct(data, item.row)) == null,
        )
        .toList();
    final all = eligible.isNotEmpty && eligible.every((item) => item.selected);
    final count = items.where((item) => item.selected).length;
    int? subtotal;
    String? warning;
    if (count > 0) {
      try {
        final lines = _lines(data);
        checkReorderStock(data, shop.cart, lines);
        subtotal = cartSubtotal(data, lines);
      } catch (error) {
        warning = error is FormatException
            ? 'Kiểm tra số lượng đã nhập.'
            : error.toString().replaceFirst(
                RegExp(r'^(Bad state|Invalid argument\(s\)): '),
                '',
              );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shop.showingOfflineSnapshot && widget.onClose == null)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('Dữ liệu đã lưu trên máy. Có thể chưa cập nhật.'),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Chọn hàng mua lại · ${widget.order['id']}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              if (widget.onClose != null)
                IconButton(
                  tooltip: 'Đóng chi tiết',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
        ),
        CheckboxListTile(
          dense: true,
          title: const Text('Chọn tất cả hàng còn bán'),
          value: all,
          onChanged: sending || !active || eligible.isEmpty
              ? null
              : (value) => setState(() {
                  for (final item in items) {
                    item.selected = value == true && eligible.contains(item);
                  }
                }),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Hóa đơn không còn dòng hàng.'),
                ),
              for (final item in items) _item(context, item),
            ],
          ),
        ),
        Material(
          elevation: 2,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!active)
                  const Text('Khách đã ngừng sử dụng.')
                else if (warning != null)
                  Text(warning, style: const TextStyle(color: Colors.red)),
                Text(
                  'Dự kiến: ${subtotal == null ? '—' : money(subtotal)}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                FilledButton(
                  onPressed: !active || sending || subtotal == null
                      ? null
                      : () async {
                          final before = jsonEncode(widget.order);
                          final reviewed = _lines(data);
                          final prices = [
                            for (final line in reviewed)
                              data.product(line.productId).price,
                          ];
                          setState(() => sending = true);
                          try {
                            final sent = await _sendPurchase(
                              context,
                              shop,
                              id,
                              readLines: (current) {
                                final order = purchasesFor(current, id)
                                    .where(
                                      (row) => row['id'] == widget.order['id'],
                                    )
                                    .firstOrNull;
                                if (order == null ||
                                    jsonEncode(order) != before) {
                                  throw StateError(
                                    'Hóa đơn vừa đổi. Xem lại trước khi tiếp tục.',
                                  );
                                }
                                final fresh = [
                                  for (final line in reviewed)
                                    reorderLine(
                                      current.product(line.productId),
                                      line.saleUnit,
                                      line.saleQuantity!,
                                    ),
                                ];
                                if (fresh.length != reviewed.length ||
                                    Iterable<int>.generate(fresh.length).any(
                                      (i) =>
                                          fresh[i].productId !=
                                              reviewed[i].productId ||
                                          fresh[i].area != reviewed[i].area ||
                                          fresh[i].saleUnit !=
                                              reviewed[i].saleUnit ||
                                          fresh[i].saleQuantity !=
                                              reviewed[i].saleQuantity ||
                                          current
                                                  .product(fresh[i].productId)
                                                  .price !=
                                              prices[i],
                                    )) {
                                  throw StateError(
                                    'Giá hoặc quy đổi vừa đổi. Kiểm tra lại.',
                                  );
                                }
                                return fresh;
                              },
                            );
                            if (sent && mounted) widget.onSent();
                          } finally {
                            if (mounted) setState(() => sending = false);
                          }
                        },
                  child: const Text('Chuyển sang bán hàng'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _item(BuildContext context, _ReorderItem item) {
    final product = reorderProduct(widget.shop.data, item.row);
    final unavailable = reorderProductProblem(product);
    final problem = _problem(widget.shop.data, item);
    final selected = item.selected;
    final changedRatio =
        product != null &&
        item.previous.fromSnapshot &&
        product.isSecondaryUnit(item.previous.unit) &&
        item.row['ratio'] is int &&
        item.row['ratio'] != product.ratio;
    final units = product == null
        ? <String>[]
        : [product.unit, if (product.hasPackConversion) product.secondaryUnit];
    void step(int delta) {
      String next;
      try {
        final raw = item.quantity.text;
        next = addSaleQuantities(
          raw.trim().isEmpty ? '0' : raw,
          '1',
          subtract: delta < 0,
        );
      } on FormatException {
        next = delta > 0 ? '1' : '0';
      }
      item.quantity.text = next;
      setState(() {});
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text('${item.row['name'] ?? 'Hàng hóa'}'),
              subtitle: Text(
                [
                  if (item.previous.quantity.isNotEmpty)
                    'Lần trước: ${item.previous.quantity.replaceAll('.', ',')} ${item.previous.unit}',
                  if (!item.previous.fromSnapshot) 'Theo số lượng lưu kho',
                  if (changedRatio) 'Áp dụng quy đổi hiện tại',
                  ?problem,
                ].join(' · '),
              ),
              value: selected,
              onChanged: sending || unavailable != null
                  ? null
                  : (v) => setState(() => item.selected = v == true),
            ),
            if (product != null && unavailable == null) ...[
              if (problem == null)
                Text(
                  'Giá hiện tại: ${salePriceSnapshot(product.price, product.factorForUnit(item.unit)).replaceAll('.', ',')} đ/${item.unit}',
                ),
              if (selected) ...[
                DropdownButtonFormField<String>(
                  key: ValueKey((item.unit, units.join('|'))),
                  initialValue: units.contains(item.unit) ? item.unit : null,
                  decoration: const InputDecoration(labelText: 'Đơn vị'),
                  isExpanded: true,
                  items: [
                    for (final unit in units)
                      DropdownMenuItem(value: unit, child: Text(unit)),
                  ],
                  onChanged: sending
                      ? null
                      : (value) {
                          if (value != null) setState(() => item.unit = value);
                        },
                ),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Giảm số lượng',
                      onPressed: sending ? null : () => step(-1),
                      icon: const Icon(Icons.remove),
                    ),
                    Expanded(
                      child: TextField(
                        controller: item.quantity,
                        enabled: !sending,
                        onChanged: (_) => setState(() {}),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Số lượng mới',
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tăng số lượng',
                      onPressed: sending ? null : () => step(1),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
