part of 'app.dart';

// UUID vẫn là khóa lưu trữ; số lô đã cấp không thay đổi.
List<Json> _visibleInventoryLots(Product product) => product.lots
    .where(
      (lot) =>
          lot['hiddenFromInventory'] != true ||
          (lot['area'] as int? ?? 0) != 0 ||
          (lot['reserved'] as int? ?? 0) != 0,
    )
    .toList();

String _stockQuantity(num units) => NumberFormat('0.####', 'vi').format(
  units / 10000,
);

bool _hasNegativeInventory(Product product) => product.stock < 0 ||
    product.lots.any((lot) => lot['adminVoided'] != true &&
        lot['area'] is int && (lot['area'] as int) < 0);

({int value, int unknown}) _inventoryValuation(Iterable<Product> products) {
  var value = 0;
  var unknown = 0;
  for (final product in products) {
    for (final lot in product.lots) {
      if (lot['adminVoided'] == true) continue;
      final units = lot['area'], cost = lot['cost'];
      if (units == 0) continue;
      if (units is! int ||
          units < 0 ||
          cost is! int ||
          cost < 0 ||
          '${lot['id']}'.startsWith('AM-')) {
        unknown++;
      } else {
        value += lineMoney(units, cost);
      }
    }
  }
  return (value: value, unknown: unknown);
}

Future<void> _operationsDialog(
  BuildContext context,
  String title,
  Widget body,
) => safeDialog<void>(
  context: context,
  builder: (dialog) => AlertDialog(
    title: Text(title),
    content: SizedBox(
      width: 620,
      height: (MediaQuery.sizeOf(dialog).height * .55).clamp(180, 520).toDouble(),
      child: body,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialog),
        child: const Text('Đóng'),
      ),
    ],
  ),
);

Future<void> _showStockHistory(
  BuildContext context,
  ShopController controller, [
  Product? product,
]) {
  final data = controller.data;
  final transactions = <({DateTime? at, String title, String description})>[];
  for (final movement in data.stockMoves) {
    if (product != null &&
        !(movement['productId'] == product.id ||
            (movement['productId'] == null && movement['product'] == product.code))) {
      continue;
    }
    final details = <String>[];
    final units = movement['area'];
    if (units is int) {
      final unit = movement['unit'];
      details.add('${_stockQuantity(units)}'
          '${unit is String && unit.isNotEmpty ? ' $unit' : ' (đơn vị gốc)'}');
    }
    if (movement['cost'] case final int cost when cost >= 0) {
      details.add('Giá vốn ${money(cost)}');
    }
    transactions.add((
      at: DateTime.tryParse('${movement['date'] ?? movement['at']}'),
      title: '${movement['type'] ?? 'Biến động'} • ${movement['product'] ?? ''}',
      description: details.join(' · '),
    ));
  }
  if (product != null) {
    for (final entry in data.audit) {
      if (!['Tạo sản phẩm', 'Sửa sản phẩm'].contains(entry['action'])) continue;
      final detail = entry['detail'];
      if (detail is! String) continue;
      final split = detail.indexOf(' → {');
      if (split < 0) continue;
      try {
        final after = jsonDecode(detail.substring(split + 3));
        final beforeText = detail.substring(0, split);
        final before = beforeText == 'Mới' ? null : jsonDecode(beforeText);
        if (after is! Map || after['id'] != product.id || after['price'] is! int) {
          continue;
        }
        final from = before is Map && before['id'] == product.id
            ? before['price']
            : null;
        final to = after['price'] as int;
        if (from == to) continue;
        transactions.add((
          at: DateTime.tryParse('${entry['at']}'),
          title: 'Giá bán • ${after['code'] ?? product.code}',
          description: from is int ? '${money(from)} → ${money(to)}' : money(to),
        ));
      } on FormatException {
        // A legacy audit may contain a human description instead of snapshots.
      }
    }
  }
  final start = DateTime(1900);
  transactions.sort((a, b) => (b.at ?? start).compareTo(a.at ?? start));
  return _operationsDialog(
    context,
    product == null ? 'Lịch sử kho' : 'Lịch sử • ${product.code}',
    transactions.isEmpty
        ? const Center(child: Text('Chưa có biến động được ghi.'))
        : ListView.builder(
            itemCount: transactions.length,
            itemBuilder: (context, index) {
              final row = transactions[index];
              return ListTile(
                dense: true,
                title: Text(row.title),
                subtitle: Text([
                  if (row.at != null) _accDateDisplay(_accDate(row.at!.toIso8601String())),
                  if (row.description.isNotEmpty) row.description,
                ].join(' • ')),
              );
            },
          ),
  );
}

String _inventoryLotLabel(Product product, Json lot) {
  final index = product.lots.indexWhere((item) => item['id'] == lot['id']);
  if (index < 0) return 'Lô không xác định';
  final rawNumber = lot['lotNumber'];
  if (rawNumber is int && rawNumber > 0) {
    return '${product.code} – Lô ${rawNumber.toString().padLeft(3, '0')}';
  }
  // Chưa cấp số: một mã ổn định lấy từ UUID, không phụ thuộc thứ tự list.
  return readableDocumentCode('LO', lot['id']);
}

Future<void> hideEmptyInventoryLot(
  BuildContext context,
  Product product,
  Json lot,
) async {
  final quantity = lot['area'] as int? ?? 0;
  final reserved = lot['reserved'] as int? ?? 0;
  if (quantity != 0 || reserved != 0) {
    await safeDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Không thể ẩn lô đang có hàng'),
        content: const Text(
          'Chỉ ẩn khi tồn và giữ đều bằng 0. '
          'Nếu cần thay đổi số lượng, hãy dùng Kiểm kê / ảnh kho.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đã hiểu'),
          ),
        ],
      ),
    );
    return;
  }
  final label = _inventoryLotLabel(product, lot);
  final confirmed = await safeDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Ẩn $label khỏi Kho?'),
      content: const Text(
        'Lô hết hàng sẽ được ẩn khỏi màn hình Kho. '
        'Mã gốc, lịch sử và chứng từ không bị xóa.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Ẩn lô'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  await attempt(() async {
    final shop = Get.find<ShopController>();
    await shop.change((data, actor) {
      actor.requireAdmin();
      final currentProduct = data.product(product.id);
      final matches = currentProduct.lots.where(
        (item) => item['id'] == lot['id'],
      );
      if (matches.length != 1) {
        throw StateError('Lô đã thay đổi. Vui lòng tải lại danh sách Kho.');
      }
      final current = matches.single;
      if (current['hiddenFromInventory'] == true ||
          current['area'] != 0 ||
          (current['reserved'] as int? ?? 0) != 0) {
        throw StateError('Lô đã thay đổi hoặc vẫn còn tồn. Vui lòng tải lại.');
      }
      current['hiddenFromInventory'] = true;
      data.log(
        actor,
        'Ẩn lô hết hàng',
        currentProduct.code,
        '$label (${current['id']}) được ẩn khỏi Kho; giữ lịch sử.',
      );
    });
  });
}

Future<void> showHiddenInventoryLots(
  BuildContext context,
  Product product,
) async {
  final hidden = product.lots
      .where(
        (l) =>
            l['hiddenFromInventory'] == true &&
            (l['area'] as int? ?? 0) == 0 &&
            (l['reserved'] as int? ?? 0) == 0,
      )
      .toList();
  if (hidden.isEmpty) return;
  await safeDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Lô đã ẩn • ${product.code}'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final lot in hidden)
              ListTile(
                title: Text(_inventoryLotLabel(product, lot)),
                subtitle: Text('Ngày nhập ${day(lot['date'])}'),
                trailing: TextButton(
                  onPressed: () => attempt(() async {
                    await Get.find<ShopController>().change((data, actor) {
                      actor.requireAdmin();
                      final current = data
                          .product(product.id)
                          .lots
                          .firstWhere((l) => l['id'] == lot['id']);
                      if (current['hiddenFromInventory'] != true) return;
                      current['hiddenFromInventory'] = false;
                      data.log(
                        actor,
                        'Hiện lô hàng',
                        product.code,
                        'Khôi phục lô ${lot['id']} lên màn hình Kho.',
                      );
                    });
                    if (ctx.mounted) Navigator.pop(ctx);
                  }),
                  child: const Text('Hiện lại'),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Đóng'),
        ),
      ],
    ),
  );
}

class InventoryPage extends StatefulWidget {
  const InventoryPage({super.key});

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  String query = '';
  String? stockFilter;
  bool dense = !VlxdDisplayPreferences.instance.comfortableDensity;

  Future<void> _chooseReceiptProduct(
    BuildContext pageContext,
    ShopController controller,
  ) async {
    var searchText = '';
    await safeDialog<void>(
      context: pageContext,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) {
          final needle = ShopData.normalizeProductText(searchText);
          final matches = controller.data.products.where((product) =>
              product.active && !product.deleted && !product.archivedFromLists &&
              ShopData.normalizeProductText('${product.code} ${product.name}')
                  .contains(needle)).take(40).toList();
          return AlertDialog(
            title: const Text('Chọn hàng nhập kho'),
            content: SizedBox(
              width: 440,
              height: 340,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    onChanged: (value) => update(() {
                      searchText = value;
                    }),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Mã hoặc tên hàng',
                    ),
                  ),
                  Expanded(
                    child: matches.isEmpty
                        ? const Center(child: Text('Không có hàng phù hợp.'))
                        : ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (context, index) {
                              final product = matches[index];
                              return ListTile(
                                dense: true,
                                title: Text(product.name),
                                subtitle: Text(product.code),
                                onTap: () async {
                                  final saved = await receiveStock(pageContext, product);
                                  if (saved && dialog.mounted) Navigator.pop(dialog);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Đóng')),
              OutlinedButton.icon(icon: const Icon(Icons.add), label: const Text('Thêm hàng mới'),
                onPressed: () async {
                  final saved = await editProduct(pageContext, suggestedName: searchText.trim());
                  if (saved && dialog.mounted) Navigator.pop(dialog);
                }),
            ],
          );
        },
      ),
    );
  }

  Future<void> _stockWork(BuildContext context, ShopController controller) =>
      safeDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Kiểm kê và hàng hỏng'),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: BusinessLedgerPanel(
                controller: controller,
                section: BusinessLedgerSection.stock,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = Get.find<ShopController>();
    final compact = MediaQuery.sizeOf(context).width < 600;
    final needle = ShopData.normalizeProductText(query);
    final visible = c.data.products.where(
      (p) => !p.deleted && !p.archivedFromLists,
    ).toList();
    final now = DateTime.now();
    final checks = <String, bool Function(Product)>{
      'Tồn thấp': (p) => p.active && p.stock >= 0 &&
          p.minimum > 0 && p.available <= p.minimum,
      'Tồn lâu': (p) => p.isOld(now),
      'Tồn âm': _hasNegativeInventory,
      'Đang giữ': (p) => p.reserved > 0,
    };
    final statistics = _inventoryValuation(visible);
    final products = visible.where((p) {
      if (checks[stockFilter]?.call(p) == false) return false;
      if (needle.isEmpty) return true;
      final searchable = <String>[
        p.code,
        p.name,
        p.size,
        p.supplier,
        for (final lot in p.lots)
          '${_inventoryLotLabel(p, lot)} ${lot['id'] ?? ''}',
      ].join(' ');
      return ShopData.normalizeProductText(searchable).contains(needle);
    }).toList();
    return ListView(
      padding: vlxdPagePadding(context),
      children: [
        titleText('Kho và lô hàng'),
        const SizedBox(height: 8),
        if (!compact)
          hint('Theo dõi tồn thực tế, lượng đang giữ và giá vốn từng lô.'),
        const SizedBox(height: 12),
        if (_uiWideTable(context))
          LayoutBuilder(builder: (context, box) {
            final width = (box.maxWidth - 40) / 6;
            return Wrap(spacing: 8, runSpacing: 8, children: [
              SizedBox(width: width, child: _uiMetric('Số mặt hàng', '${visible.length} mặt hàng', Icons.inventory_2_outlined, blue)),
              SizedBox(width: width, child: _uiMetric('Vốn tồn${statistics.unknown == 0 ? '' : ' đã xác định'}', money(statistics.value), Icons.payments_outlined, VlxdPalette.success)),
              for (final entry in checks.entries)
                SizedBox(width: width, child: _uiMetric('${entry.key}${stockFilter == entry.key ? ' ✓' : ''}', '${visible.where(entry.value).length}',
                  entry.key == 'Đang giữ' ? Icons.lock_outline : Icons.warning_amber_outlined,
                  stockFilter == entry.key ? blue : VlxdPalette.warning,
                  onTap: () => setState(() { stockFilter = stockFilter == entry.key ? null : entry.key; }))),
            ]);
          })
        else
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            Chip(label: Text('${visible.length} mặt hàng')),
            Chip(label: Text('Vốn tồn: ${money(statistics.value)}'
                '${statistics.unknown == 0 ? '' : ' đã xác định'}')),
            for (final entry in checks.entries)
              FilterChip(
                label: Text('${entry.key}: ${visible.where(entry.value).length}'),
                selected: stockFilter == entry.key,
                onSelected: (value) => setState(() {
                  stockFilter = value ? entry.key : null;
                }),
              ),
          ],
        ),
        if (statistics.unknown > 0)
          hint('${statistics.unknown} lô thiếu giá vốn cần đối chiếu.'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilledButton.tonalIcon(
              onPressed: c.busy ? null : () => _chooseReceiptProduct(context, c),
              icon: const Icon(Icons.add_box_outlined),
              label: const Text('Nhập kho'),
            ),
            if (c.actor?.canAdmin == true)
              OutlinedButton.icon(
                onPressed: c.busy ? null : () => _stockWork(context, c),
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Kiểm kê / hỏng'),
              ),
            OutlinedButton.icon(
              onPressed: () => _showStockHistory(context, c),
              icon: const Icon(Icons.history),
              label: const Text('Lịch sử kho'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          onChanged: (text) => setState(() => query = text),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Tìm trong Kho: mã, tên, quy cách, nhà cung cấp, lô...',
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Đang hiển thị ${products.length} sản phẩm',
          style: const TextStyle(color: Colors.blueGrey, fontSize: 12),
        ),
        if (products.isEmpty)
          const EmptyState(
            'Không tìm thấy trong kho',
            'Thử tìm theo mã sản phẩm, tên, kích thước hoặc mã lô.',
            Icons.search_off,
          ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilterChip(
            label: const Text('Danh sách gọn'),
            selected: dense,
            onSelected: (value) => setState(() => dense = value),
          ),
        ),
        const SizedBox(height: 10),
        if (dense && _uiWideTable(context) && products.isNotEmpty)
          _uiTableHeader(const ['Sản phẩm / SKU', 'Quy cách', 'Tồn thực tế', 'Đang giữ', 'Khả dụng', 'Số lô'], const [6, 3, 3, 2, 3, 2], actionWidth: 150, numeric: const {2, 3, 4, 5}, expandable: true),
        VlxdPagedList<Product>(
          key: ValueKey(('inventory-search', query, dense, stockFilter)),
          items: products,
          pageSize: dense ? 20 : 10,
          itemBuilder: (p) => dense
              ? _compactInventoryProduct(context, c, p)
              : Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            IconButton.outlined(
                              tooltip: 'Lịch sử giá và kho',
                              onPressed: () => _showStockHistory(context, c, p),
                              icon: const Icon(Icons.history),
                            ),
                            titleText(
                              '${p.name} ${p.size}',
                              size: dense ? 16 : 18,
                            ),
                            hint('SKU: ${p.code}'),
                            if (!p.active) badge('Ngừng kinh doanh'),
                            if (productAvailability(p) != 'Còn hàng')
                              badge(productAvailability(p), warning: true),
                            if (p.isOld(DateTime.now()))
                              badge('Có lô tồn trên 60 ngày', warning: true),
                          ],
                        ),
                        SizedBox(height: dense ? 5 : 10),
                        Text(
                          'Tồn ${area(p.stock)} ${p.unit} • Giữ ${area(p.reserved)} ${p.unit} • Khả dụng ${area(p.available)} ${p.unit}',
                        ),
                        if (!dense)
                          hint(
                            p.minimum > 0
                                ? 'Cảnh báo khi tồn kho còn: ${area(p.minimum)} ${p.unit}'
                                : 'Chưa đặt ngưỡng cảnh báo',
                          ),
                        const SizedBox(height: 4),
                        if (_visibleInventoryLots(p).isNotEmpty)
                          ExpansionTile(
                            key: PageStorageKey('lots-${p.id}'),
                            tilePadding: EdgeInsets.zero,
                            childrenPadding: EdgeInsets.zero,
                            dense: true,
                            initiallyExpanded: false,
                            leading: const Icon(
                              Icons.layers_outlined,
                              size: 19,
                              color: blue,
                            ),
                            title: Text(
                              'Xem ${_visibleInventoryLots(p).length} lô hàng',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            children: [
                              for (final l in _visibleInventoryLots(p))
                                ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    '${_inventoryLotLabel(p, l)} • ${day(l['date'])}',
                                  ),
                                  subtitle: Text(
                                    '${area(l['area'])} ${p.unit} • Vốn ${money(l['cost'])}/${p.unit}',
                                  ),
                                  trailing: Tooltip(
                                    message:
                                        (l['area'] == 0 &&
                                            (l['reserved'] as int? ?? 0) == 0)
                                        ? 'Ẩn lô hết hàng (giữ lịch sử)'
                                        : 'Lô đang có tồn hoặc giữ: không thể ẩn',
                                    child: IconButton(
                                      icon: const Icon(
                                        Icons.visibility_off_outlined,
                                        color: Colors.orange,
                                      ),
                                      onPressed: c.busy
                                          ? null
                                          : () => hideEmptyInventoryLot(
                                              context,
                                              p,
                                              l,
                                            ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (compact || dense)
                              IconButton.outlined(
                                tooltip: 'Nhập hàng',
                                onPressed: () => receiveStock(context, p),
                                icon: const Icon(Icons.add_box_outlined),
                              )
                            else
                              OutlinedButton.icon(
                                onPressed: () => receiveStock(context, p),
                                icon: const Icon(Icons.add_box_outlined),
                                label: const Text('Nhập hàng'),
                              ),
                            if (compact || dense)
                              IconButton.outlined(
                                tooltip: 'Kiểm kê / ảnh kho',
                                onPressed: () => inspectStock(context, p),
                                icon: const Icon(Icons.fact_check_outlined),
                              )
                            else
                              OutlinedButton.icon(
                                onPressed: () => inspectStock(context, p),
                                icon: const Icon(Icons.fact_check_outlined),
                                label: const Text('Kiểm kê / ảnh kho'),
                              ),
                            if (c.actor?.canAdmin == true &&
                                p.lots.any(
                                  (l) =>
                                      l['hiddenFromInventory'] == true &&
                                      (l['area'] as int? ?? 0) == 0 &&
                                      (l['reserved'] as int? ?? 0) == 0,
                                ))
                              TextButton.icon(
                                icon: const Icon(Icons.visibility_outlined),
                                label: const Text('Xem lô đã ẩn'),
                                onPressed: () =>
                                    showHiddenInventoryLots(context, p),
                              ),
                            if (c.actor?.canAdmin == true &&
                                p.lots.any(
                                  (l) =>
                                      l['lotNumber'] is! int ||
                                      (l['lotNumber'] as int) <= 0,
                                ))
                              TextButton.icon(
                                icon: const Icon(Icons.push_pin_outlined),
                                label: const Text('Đánh số lô cũ'),
                                onPressed: () => attempt(() async {
                                  await c.change(
                                    (d, a) =>
                                        d.assignMissingLotNumbers(p.id, a),
                                  );
                                }),
                              ),
                          ],
                        ),
                      ],
                    ),
                    padding: EdgeInsets.all(dense ? 10 : 16),
                  ),
                ),
        ),
      ],
    );
  }

  // Dense view: show stock and the two daily actions immediately. Lot history
  // and administrative actions stay available inside the expandable details.
  // This widget never writes inventory; existing handlers keep their checks.
  Widget _compactInventoryProduct(
    BuildContext context,
    ShopController c,
    Product p,
  ) {
    final lots = _visibleInventoryLots(p);
    final status = productAvailability(p);
    final wide = _uiWideTable(context);
    final quickActions = Wrap(spacing: 2, children: [
      IconButton.outlined(tooltip: 'Nhập hàng', onPressed: c.busy ? null : () => receiveStock(context, p), icon: const Icon(Icons.add_box_outlined, size: 19)),
      IconButton.outlined(tooltip: 'Kiểm kê / ảnh kho', onPressed: c.busy ? null : () => inspectStock(context, p), icon: const Icon(Icons.fact_check_outlined, size: 19)),
      IconButton(tooltip: 'Lịch sử giá và kho', onPressed: () => _showStockHistory(context, c, p), icon: const Icon(Icons.history, size: 19)),
    ]);

    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: Color(0xFFDCE5F0)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: ExpansionTile(
        key: PageStorageKey('inventory-compact-${p.id}'),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        title: wide ? _uiColumns([
          _uiCell('${p.name} ${p.size}\nSKU: ${p.code}', strong: true),
          _uiCell('${p.size} / ${p.unit}'),
          _uiCell('${area(p.stock)} ${p.unit}', numeric: true),
          _uiCell('${area(p.reserved)} ${p.unit}', numeric: true),
          _uiCell('${area(p.available)} ${p.unit}\n$status', color: status == 'Còn hàng' ? VlxdPalette.success : VlxdPalette.warning, strong: true, numeric: true),
          _uiCell('${lots.length} lô', numeric: true),
        ], const [6, 3, 3, 2, 3, 2], actions: quickActions, actionWidth: 150) : Text(
          '${p.name} ${p.size}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        ),
        subtitle: wide ? null : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'SKU: ${p.code} • Khả dụng ${area(p.available)} ${p.unit}'
              '${status == 'Còn hàng' ? '' : ' • $status'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: status == 'Còn hàng'
                    ? const Color(0xFF526579)
                    : const Color(0xFFB45309),
              ),
            ),
            const SizedBox(height: 2),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [quickActions,
              if (lots.isNotEmpty) hint('${lots.length} lô'),
            ]),
          ],
        ),
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Three stats across on desktop; 2 columns / wrapped on mobile.
              // These are display-only, calculated from the existing product model.
              if (!wide) LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 660
                      ? 3
                      : constraints.maxWidth >= 240
                      ? 2
                      : 1;
                  final factWidth =
                      (constraints.maxWidth - (columns - 1) * 10) / columns;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 7,
                    children: [
                      _inventoryFact(
                        'Tồn thực tế',
                        '${area(p.stock)} ${p.unit}',
                        factWidth,
                      ),
                      _inventoryFact(
                        'Đang giữ',
                        '${area(p.reserved)} ${p.unit}',
                        factWidth,
                      ),
                      _inventoryFact(
                        'Khả dụng',
                        '${area(p.available)} ${p.unit}',
                        factWidth,
                      ),
                    ],
                  );
                },
              ),
              if (status != 'Còn hàng' || !p.active || p.isOld(DateTime.now()))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (status != 'Còn hàng') badge(status, warning: true),
                        if (!p.active) badge('Ngừng kinh doanh'),
                        if (p.isOld(DateTime.now()))
                          badge('Có lô tồn trên 60 ngày', warning: true),
                      ],
                    ),
                  ),
                ),
              if (p.minimum > 0)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: hint(
                      'Cảnh báo khi tồn còn: ${area(p.minimum)} ${p.unit}',
                    ),
                  ),
                ),
              if (lots.isNotEmpty)
                _uiLotSection(
                  key: PageStorageKey('inventory-lots-compact-${p.id}'),
                  wide: wide,
                  title: 'Xem ${lots.length} lô hàng',
                  children: [
                    if (wide)
                      Container(padding: const EdgeInsets.symmetric(vertical: 5), color: const Color(0xFFE6EEF9), child: _uiColumns([
                        _uiCell('Lô hàng', strong: true), _uiCell('Ngày nhập', strong: true), _uiCell('Tồn lô', strong: true, numeric: true), _uiCell('Giá vốn', strong: true, numeric: true),
                      ], const [4, 3, 2, 3], actions: const SizedBox.shrink(), actionWidth: 48)),
                    for (final lot in lots)
                      if (wide)
                        _uiColumns([
                          _uiCell(_inventoryLotLabel(p, lot), color: blue, strong: true),
                          _uiCell(day(lot['date'])),
                          _uiCell('${area(lot['area'])} ${p.unit}', numeric: true),
                          _uiCell('Vốn ${money(lot['cost'])}/${p.unit}', numeric: true),
                        ], const [4, 3, 2, 3], actions: Tooltip(
                          message: (lot['area'] == 0 && (lot['reserved'] as int? ?? 0) == 0)
                            ? 'Ẩn lô hết hàng (giữ lịch sử)' : 'Lô đang có tồn hoặc giữ: không thể ẩn',
                          child: IconButton(icon: const Icon(Icons.visibility_off_outlined, color: Colors.orange),
                            onPressed: c.busy ? null : () => hideEmptyInventoryLot(context, p, lot)),
                        ), actionWidth: 48)
                      else ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${_inventoryLotLabel(p, lot)} • ${day(lot['date'])}',
                        ),
                        subtitle: Text(
                          '${area(lot['area'])} ${p.unit} • '
                          'Vốn ${money(lot['cost'])}/${p.unit}',
                        ),
                        trailing: Tooltip(
                          message:
                              (lot['area'] == 0 &&
                                  (lot['reserved'] as int? ?? 0) == 0)
                              ? 'Ẩn lô hết hàng (giữ lịch sử)'
                              : 'Lô đang có tồn hoặc giữ: không thể ẩn',
                          child: IconButton(
                            icon: const Icon(
                              Icons.visibility_off_outlined,
                              color: Colors.orange,
                            ),
                            onPressed: c.busy
                                ? null
                                : () => hideEmptyInventoryLot(context, p, lot),
                          ),
                        ),
                      ),
                  ],
                ),
              if (c.actor?.canAdmin == true &&
                  (p.lots.any(
                        (lot) =>
                            lot['hiddenFromInventory'] == true &&
                            (lot['area'] as int? ?? 0) == 0 &&
                            (lot['reserved'] as int? ?? 0) == 0,
                      ) ||
                      p.lots.any(
                        (lot) =>
                            lot['lotNumber'] is! int ||
                            (lot['lotNumber'] as int) <= 0,
                      )))
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      if (p.lots.any(
                        (lot) =>
                            lot['hiddenFromInventory'] == true &&
                            (lot['area'] as int? ?? 0) == 0 &&
                            (lot['reserved'] as int? ?? 0) == 0,
                      ))
                        TextButton.icon(
                          icon: const Icon(Icons.visibility_outlined),
                          label: const Text('Xem lô đã ẩn'),
                          onPressed: () => showHiddenInventoryLots(context, p),
                        ),
                      if (p.lots.any(
                        (lot) =>
                            lot['lotNumber'] is! int ||
                            (lot['lotNumber'] as int) <= 0,
                      ))
                        TextButton.icon(
                          icon: const Icon(Icons.push_pin_outlined),
                          label: const Text('Đánh số lô cũ'),
                          onPressed: () => attempt(() async {
                            await c.change(
                              (d, a) => d.assignMissingLotNumbers(p.id, a),
                            );
                          }),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _inventoryFact(String label, String value, double width) => SizedBox(
    width: width,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color(0xFF17345E),
          ),
        ),
      ],
    ),
  );
}

Widget _receiptSettlementField({
  required GlobalKey fieldKey,
  required String? value,
  required bool showError,
  required ValueChanged<String?>? onChanged,
}) => DropdownButtonFormField<String>(
  key: fieldKey,
  initialValue: value,
  isExpanded: true,
  forceErrorText: showError && value == null
      ? 'Vui lòng chọn hình thức thanh toán'
      : null,
  decoration: const InputDecoration(
    labelText: 'Hình thức thanh toán',
    errorMaxLines: 2,
  ),
  items: const [
    DropdownMenuItem(value: 'untracked', child: Text('Nhập tồn cũ / chỉ ghi kho')),
    DropdownMenuItem(value: 'full', child: Text('Mua mới · Đã trả đủ')),
    DropdownMenuItem(value: 'partial', child: Text('Mua mới · Trả một phần')),
    DropdownMenuItem(value: 'debt', child: Text('Mua mới · Ghi nợ toàn bộ')),
  ],
  onChanged: onChanged,
);

void _revealReceiptSettlement(GlobalKey fieldKey) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final field = fieldKey.currentContext;
    if (field != null) {
      Scrollable.ensureVisible(field, duration: const Duration(milliseconds: 180));
    }
  });
}

Widget _receiptTotals({
  required String baseUnit,
  required bool byPack,
  required int quantity,
  required int cost,
  required int total,
  required String? settlement,
  required int paid,
}) {
  final remaining = switch (settlement) {
    'debt' => money(total),
    'partial' when paid >= 0 && paid < total => money(total - paid),
    'partial' => '—',
    _ => null,
  };
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: const Color(0xFFE8F2FF),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (byPack) ...[
          Text('Số lượng quy đổi: ${area(quantity)} $baseUnit'),
          Text('Giá nhập quy đổi: ${money(cost)}/$baseUnit'),
          const SizedBox(height: 6),
        ],
        Text(
          'Tổng tiền nhập: ${money(total)}',
          style: const TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        if (remaining != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Còn phải trả: $remaining',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
      ],
    ),
  );
}

Future<bool> receiveStock(BuildContext context, Product p) async {
  final shop = Get.find<ShopController>();
  final openedAdminEpoch = shop.data.adminEpoch;
  final operationId = newId();
  var inputUnit = p.packUnit;
  // Không tự sinh lượng nhập hay giá mua từ giá bán.
  final qty = TextEditingController();
  final cost = TextEditingController();
  var date = DateTime.now();
  final canSettle = shop.actor?.canAdmin == true;
  String? settlement = canSettle ? null : 'untracked';
  final settlementKey = GlobalKey();
  var settlementSubmitted = false;
  var method = 'cash';
  final resolvedSupplier = BusinessLedger.catalogSupplier(shop.data, p);
  Json? selectedSupplier = resolvedSupplier?['active'] == true ? resolvedSupplier : null;
  final paid = TextEditingController();
  var saving = false;
  String? saveError;
  ReceiptUnverified? unverified;
  // Phiếu có công nợ không được nhập khi máy còn giao dịch chưa rõ kết quả.
  final unsettled = canSettle
      ? shop.hasUnsettledOperations().catchError((Object _) => false)
      : Future.value(false);
  try {
    final saved = await safeDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => _SaveDialog(
          saving: saving, error: saveError,
          title: const Text('Nhập hàng theo lô'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: _uiFormChildren([
                  Text('${p.name} ${p.size}'),
                  const SizedBox(height: 16),
                  if (canSettle)
                    FutureBuilder<bool>(
                      future: unsettled,
                      builder: (context, snapshot) => snapshot.data != true
                          ? const SizedBox.shrink()
                          : _unsettledReceiptNotice(ctx),
                    ),
                  if (p.hasPackConversion) ...[
                    SegmentedButton<String>(
                      segments: [
                        ButtonSegment(
                          value: p.secondaryUnit,
                          label: Text('Theo ${p.secondaryUnit}'),
                        ),
                        ButtonSegment(
                          value: p.unit,
                          label: Text('Theo ${p.unit}'),
                        ),
                      ],
                      selected: {inputUnit},
                      onSelectionChanged: (selected) {
                        final next = selected.first;
                        if (next == inputUnit) return;
                        final oldFactor = p.factorForUnit(inputUnit);
                        final newFactor = p.factorForUnit(next);
                        final oldQty = decimal(qty.text);
                        if (oldQty.isFinite && oldQty > 0) {
                          qty.text = NumberFormat(
                            '0.##########',
                            'vi',
                          ).format(oldQty * oldFactor / newFactor);
                        }
                        // Chỉ quy đổi giá mua nếu người dùng đã thực sự nhập giá.
                        if (cost.text.trim().isNotEmpty) {
                          final oldCost = whole(cost.text);
                          if (oldCost > 0) {
                            cost.text =
                                '${(oldCost * newFactor / oldFactor).round()}';
                          }
                        }
                        set(() => inputUnit = next);
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  LayoutBuilder(builder: (context, box) {
                    final quantity = field(qty, 'Số lượng ($inputUnit)', number: true);
                    final price = field(cost, 'Giá nhập (đ/$inputUnit)', moneyInput: true);
                    return box.maxWidth >= 410 && MediaQuery.textScalerOf(context).scale(14) <= 16
                        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: quantity), const SizedBox(width: 10), Expanded(child: price)])
                        : Column(children: [quantity, price]);
                  }),
                  TextButton.icon(
                    onPressed: () async {
                      final selected = await showDatePicker(
                        context: ctx,
                        initialDate: date,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.now(),
                      );
                      if (selected != null) set(() => date = selected);
                    },
                    icon: const Icon(Icons.calendar_month),
                    label: Text(DateFormat('dd/MM/yyyy').format(date)),
                  ),
                  _supplierPicker(ctx, shop, selected: selectedSupplier,
                    legacyName: p.supplier, onChanged: (row) => set(() => selectedSupplier = row)),
                  if (canSettle) ...[
                    const SizedBox(height: 12),
                    _receiptSettlementField(
                      fieldKey: settlementKey, value: settlement,
                      showError: settlementSubmitted,
                      onChanged: (v) => set(() => settlement = v!),
                    ),
                    if (settlement != null && settlement != 'untracked') ...[
                      if (settlement == 'partial')
                        field(paid, 'Số tiền đã trả (đ)', moneyInput: true),
                      if (settlement != 'debt')
                        DropdownButtonFormField<String>(
                          initialValue: method,
                          decoration: const InputDecoration(labelText: 'Trả bằng'),
                          items: const [
                            DropdownMenuItem(value: 'cash', child: Text('Tiền mặt')),
                            DropdownMenuItem(value: 'bank', child: Text('Chuyển khoản')),
                          ],
                          onChanged: (v) => set(() => method = v!),
                        ),
                      if (shop.isLive) hint('Mua mới cần kết nối và đồng bộ xong.'),
                    ],
                  ],
                  ListenableBuilder(
                    listenable: Listenable.merge([qty, cost, paid]),
                    builder: (context, _) {
                      final n = decimal(qty.text);
                      if (!n.isFinite || n <= 0 || cost.text.trim().isEmpty) {
                        return const SizedBox.shrink();
                      }
                      final price = whole(cost.text);
                      if (price <= 0) return const Text('Giá nhập phải lớn hơn 0 đ.');
                      final byPack = p.isSecondaryUnit(inputUnit);
                      final factor = inputUnitFactor(packRatio: p.ratio, byPack: byPack);
                      if (factor <= 0 || n * factor < .5) {
                        return const Text('Số lượng quá nhỏ để ghi nhận.');
                      }
                      final amount = baseQuantityFromInput(quantity: n, packRatio: p.ratio, byPack: byPack);
                      final perBase = baseUnitCostFromInput(enteredUnitCost: price, packRatio: p.ratio, byPack: byPack);
                      return _receiptTotals(
                        baseUnit: p.unit, byPack: byPack, quantity: amount,
                        cost: perBase, total: lineMoney(amount, perBase),
                        settlement: settlement, paid: whole(paid.text),
                      );
                    },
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
              onPressed: saving ? null : () async {
                if (saving) return;
                FocusScope.of(ctx).unfocus();
                final mode = settlement;
                if (mode == null) {
                  set(() { settlementSubmitted = true; saveError = null; });
                  _revealReceiptSettlement(settlementKey);
                  return;
                }
                set(() { saving = true; saveError = null; });
                try {
                  final n = decimal(qty.text);
                  if (!n.isFinite || n <= 0) {
                    throw ArgumentError('Số lượng nhập không hợp lệ.');
                  }
                  final byPack = p.isSecondaryUnit(inputUnit);
                  final units = baseQuantityFromInput(
                    quantity: n,
                    packRatio: p.ratio,
                    byPack: byPack,
                  );
                  if (cost.text.trim().isEmpty) {
                    throw ArgumentError(
                      'Vui lòng điền giá nhập.',
                    );
                  }
                  final enteredCost = whole(cost.text);
                  if (enteredCost <= 0) {
                    throw ArgumentError('Giá nhập phải lớn hơn 0 đ.');
                  }
                  final unitCost = baseUnitCostFromInput(
                    enteredUnitCost: enteredCost,
                    packRatio: p.ratio,
                    byPack: byPack,
                  );
                  if (unitCost > 1000000000) {
                    throw ArgumentError('Giá vốn vượt giới hạn cho phép.');
                  }
                  final supplierId = selectedSupplier?['id'] as String?;
                  if (mode != 'untracked') {
                    if (supplierId == null) throw ArgumentError('Chọn hồ sơ nhà cung cấp cho phiếu mua mới.');
                    final total = lineMoney(units, unitCost);
                    final actualPaid = settlement == 'full' ? total :
                        settlement == 'debt' ? 0 : whole(paid.text);
                    if (settlement == 'partial' && (actualPaid <= 0 || actualPaid >= total)) {
                      throw ArgumentError('Số trả một phần phải lớn hơn 0 và nhỏ hơn tổng tiền nhập.');
                    }
                    await shop.submitPaidReceipt(
                      OfflineBookOperation(
                        adminEpoch: openedAdminEpoch,
                        type: OfflineBookOperation.paidReceipt,
                        id: operationId,
                        actorId: shop.actor!.id,
                        target: p.id,
                        amount: units,
                        cost: unitCost,
                        ratio: p.ratio,
                        unit: p.unit,
                        secondaryUnit: p.hasPackConversion ? p.secondaryUnit : '',
                        supplierId: supplierId,
                        date: date,
                        paid: actualPaid,
                        paymentMethod: method,
                        paidDate: BusinessLedger.today(),
                        fundChecks: BusinessLedger.fundChecks(shop.data, method),
                        createdAt: DateTime.now().toUtc(),
                      ),
                    );
                  } else if (shop.isLive) {
                    await _queueBookOperation(
                      shop,
                      OfflineBookOperation(
                        adminEpoch: openedAdminEpoch,
                        type: supplierId == null ? OfflineBookOperation.receipt : OfflineBookOperation.linkedReceipt,
                        supplierId: supplierId,
                        id: operationId,
                        actorId: shop.actor!.id,
                        target: p.id,
                        amount: units,
                        cost: unitCost,
                        ratio: p.ratio,
                        unit: p.unit,
                        secondaryUnit: p.hasPackConversion ? p.secondaryUnit : '',
                        date: date,
                      ),
                    );
                  } else {
                    await shop.change((d, a) {
                      if (supplierId != null) {
                        BusinessLedger.receiveLinkedStock(d, a, id: operationId,
                            productId: p.id, quantity: units, unitCost: unitCost,
                            receiptDate: date, supplierId: supplierId);
                        return;
                      }
                      d.receive(
                        p.id,
                        units,
                        unitCost,
                        date,
                        a,
                        'LO-$operationId',
                      );
                      d.stockMoves.first['id'] = 'receipt-$operationId';
                    });
                  }
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } on ReceiptUnverified catch (error) {
                  // Phiếu đã nằm trong trạng thái đồng bộ: đóng để không nhập lại.
                  unverified = error;
                  if (ctx.mounted) Navigator.pop(ctx, false);
                } catch (error) {
                  if (ctx.mounted) set(() { saving = false; saveError = _saveErrorText(error); });
                }
              },
              child: Text(
                saving ? 'Đang lưu…' : 'Nhập hàng',
              ),
            ),
          ],
        ),
      ),
    );
    if (saved == true && context.mounted && !(shop.isLive && settlement == 'untracked')) {
      _savedNotice(context, 'Đã nhập kho ${p.name}. Phiếu ${readableDocumentCode('PN', 'receipt-$operationId')}.');
    }
    if (unverified != null && context.mounted) {
      final code = readableDocumentCode('PN', 'receipt-$operationId');
      await safeDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Phiếu $code chưa xác minh'),
          content: SingleChildScrollView(child: Text(unverified!.message)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
            FilledButton(
              key: const ValueKey('open-sync-status'),
              onPressed: () {
                final navigator = Navigator.of(ctx);
                navigator.pop();
                navigator.push(
                  MaterialPageRoute(builder: (_) => const OfflineOrdersPage()),
                );
              },
              child: const Text('Mở trạng thái đồng bộ'),
            ),
          ],
        ),
      );
    }
    return saved == true;
  } finally {
    qty.dispose();
    cost.dispose();
    paid.dispose();
  }
}

Widget _unsettledReceiptNotice(BuildContext context) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    hint(
      'Máy này còn giao dịch chưa xác nhận. Phiếu có công nợ chỉ lưu được sau '
      'khi xử lý xong. Không nhập lại phiếu đã gửi.',
      color: const Color(0xFF8A3B00),
    ),
    TextButton.icon(
      key: const ValueKey('receipt-open-sync-status'),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const OfflineOrdersPage()),
      ),
      icon: const Icon(Icons.cloud_sync_outlined),
      label: const Text('Mở trạng thái đồng bộ'),
    ),
  ],
);

Future<void> inspectStock(BuildContext context, Product p) async {
  if (p.lots.isEmpty) return;
  var lot = p.lots.first;
  final actual = TextEditingController(text: '${(lot['area'] as int) / 10000}'),
      reason = TextEditingController();
  String? image;
  await safeDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('Kiểm kê và ảnh kho'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: lot['id'],
                  decoration: const InputDecoration(labelText: 'Lô hàng'),
                  items: p.lots
                      .map(
                        (l) => DropdownMenuItem<String>(
                          value: l['id'],
                          child: Text(_inventoryLotLabel(p, l)),
                        ),
                      )
                      .toList(),
                  onChanged: (id) => set(() {
                    lot = p.lots.firstWhere((l) => l['id'] == id);
                    actual.text = '${(lot['area'] as int) / 10000}';
                  }),
                ),
                const SizedBox(height: 16),
                Text('Sổ kho: ${area(lot['area'])} ${p.unit}'),
                const SizedBox(height: 12),
                field(actual, 'Tồn thực tế (${p.unit})', number: true),
                field(reason, 'Lý do / ghi chú kiểm kê'),
                if (image != null)
                  SizedBox(
                    height: 140,
                    child: Image.memory(
                      base64Decode(image!),
                      fit: BoxFit.cover,
                    ),
                  ),
                Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: () => attempt(() async {
                        final img = await pickImage();
                        if (img != null && ctx.mounted) set(() => image = img);
                      }),
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(image == null ? 'Thêm ảnh kho' : 'Đổi ảnh'),
                    ),
                    if (image != null)
                      TextButton(
                        onPressed: () => set(() => image = null),
                        child: const Text('Xóa ảnh'),
                      ),
                  ],
                ),
                hint(
                  'Chênh lệch được lưu thành phiếu điều chỉnh, không xóa lịch sử kho.',
                ),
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
              final n = decimal(actual.text);
              if (!n.isFinite || n < 0 || reason.text.trim().isEmpty) {
                throw ArgumentError('Nhập tồn không âm và lý do kiểm kê.');
              }
              await Get.find<ShopController>().change((d, a) {
                final current = d
                    .product(p.id)
                    .lots
                    .firstWhere((l) => l['id'] == lot['id']);
                if (current['area'] != lot['area'] ||
                    current['reserved'] != lot['reserved']) {
                  throw StateError(
                    'Tồn kho vừa thay đổi trên máy khác. Mở lại phiếu kiểm kê trước khi lưu.',
                  );
                }
                final target = areaUnits(n);
                if (target < (current['reserved'] as int)) {
                  throw StateError(
                    'Tồn thực tế thấp hơn lượng đang giữ, cần xử lý đơn giữ trước.',
                  );
                }
                final delta = target - (current['area'] as int);
                current['area'] = target;
                if (target != 0) current['hiddenFromInventory'] = false;
                final at = DateTime.now().toUtc().toIso8601String();
                d.stockMoves.insert(0, {
                  'product': p.code,
                  'area': delta,
                  'type': 'Kiểm kê',
                  'lot': lot['id'],
                  'actor': a.id,
                  'at': at,
                  'reason': reason.text.trim(),
                  'image': image,
                });
                d.log(
                  a,
                  'Kiểm kê',
                  p.code,
                  'Lô ${lot['id']}: chênh ${delta / 10000} ${p.unit}. ${reason.text.trim()}',
                );
              });
              if (ctx.mounted) Navigator.pop(ctx);
            }),
            child: const Text('Lưu kiểm kê'),
          ),
        ],
      ),
    ),
  );
  actual.dispose();
  reason.dispose();
}

class DeliveriesPage extends StatelessWidget {
  const DeliveriesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final c = Get.find<ShopController>();
    return ListView(
      padding: vlxdPagePadding(context),
      children: [
        Wrap(
          spacing: 20,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            titleText('Chuyến giao hàng'),
            FilledButton.icon(
              onPressed: () => editDelivery(context),
              icon: const Icon(Icons.add),
              label: const Text('Tạo chuyến'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        hint(
          'Chủ và nhân viên được xác nhận hoàn tất theo phân quyền đã chốt.',
        ),
        const SizedBox(height: 12),
        if (c.data.deliveries.isEmpty)
          const EmptyState(
            'Chưa có chuyến giao hàng',
            'Tạo đơn đã bán, sau đó gán đơn vào chuyến.',
            Icons.local_shipping_outlined,
          ),
        VlxdPagedList<Json>(
          items: c.data.deliveries,
          pageSize: 10,
          itemBuilder: (d) => Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      titleText(d['orderId'], size: 20),
                      Tooltip(message: '${d['id']}', child: Text(readableDocumentCode('GH', d['id']), style: const TextStyle(color: blue, fontWeight: FontWeight.w700))),
                      badge(d['status']),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Tài xế: ${d['driver']}\n${d['vehicle']} • ${d['address']}\nPhí thu khách: ${money(d['fee'])} • Chi tài xế: ${money(d['cost'] ?? 0)}',
                  ),
                  if ((d['images'] as List).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Wrap(
                        spacing: 8,
                        children: (d['images'] as List)
                            .map(
                              (img) => SizedBox(
                                width: 100,
                                height: 90,
                                child: Image.memory(
                                  base64Decode(img),
                                  fit: BoxFit.cover,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (d['status'] == 'Đang giao')
                        OutlinedButton.icon(
                          onPressed: () => editDelivery(context, original: d),
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Sửa / ảnh giao hàng'),
                        ),
                      if (d['status'] == 'Đang giao')
                        FilledButton.icon(
                          onPressed: () => attempt(() async {
                            if (!await confirm(
                              context,
                              'Xác nhận chuyến đã xong?',
                              'Ghi nhận người hoàn tất và tạo sự kiện thông báo nội bộ.',
                            )) {
                              return;
                            }
                            await c.change(
                              (db, a) => db.finishDelivery(d['id'], a),
                            );
                          }),
                          icon: const Icon(Icons.check),
                          label: const Text('Xác nhận đã xong'),
                        ),
                      if (d['status'] == 'Đang giao')
                        TextButton.icon(
                          icon: const Icon(Icons.cancel_outlined),
                          label: const Text('Hủy chuyến'),
                          onPressed: () => cancelDeliveryDialog(context, d),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> cancelDeliveryDialog(BuildContext context, Json delivery) async {
  final reason = TextEditingController();
  await safeDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Hủy chuyến ${readableDocumentCode('GH', delivery['id'])}?'),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: reason,
          decoration: const InputDecoration(
            labelText: 'Lý do hủy (ít nhất 5 ký tự)',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Quay lại'),
        ),
        FilledButton(
          onPressed: () => attempt(() async {
            await Get.find<ShopController>().change(
              (d, a) =>
                  d.cancelDelivery(delivery['id'] as String, reason.text, a),
            );
            if (ctx.mounted) Navigator.pop(ctx);
          }),
          child: const Text('Xác nhận hủy chuyến'),
        ),
      ],
    ),
  );
  reason.dispose();
}

Future<void> editDelivery(BuildContext context, {Json? original}) async {
  final c = Get.find<ShopController>();
  final available = c.data.orders
      .where((o) => o['status'] == 'Đã bán')
      .toList();
  if (available.isEmpty) {
    await attempt(
      () async => throw StateError('Cần có đơn đã bán trước khi tạo chuyến.'),
    );
    return;
  }
  var orderId = original?['orderId'] ?? available.first['id'];
  final driver = TextEditingController(text: original?['driver'] ?? ''),
      vehicle = TextEditingController(
        text: original?['vehicle'] ?? 'Xe tải 1,5 tấn',
      ),
      address = TextEditingController(text: original?['address'] ?? ''),
      fee = TextEditingController(text: '${original?['fee'] ?? 0}'),
      cost = TextEditingController(text: '${original?['cost'] ?? 0}');
  final images = List<String>.from(original?['images'] ?? []);
  await safeDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('Thông tin chuyến giao'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: orderId,
                  decoration: const InputDecoration(labelText: 'Đơn hàng'),
                  items: available
                      .map(
                        (o) => DropdownMenuItem<String>(
                          value: o['id'],
                          child: Text(o['id']),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => orderId = v,
                ),
                const SizedBox(height: 16),
                field(driver, 'Tài xế'),
                field(vehicle, 'Xe'),
                field(address, 'Địa chỉ giao'),
                field(
                  fee,
                  'Phí thu khách đã chốt trên đơn (đ)',
                  moneyInput: true,
                ),
                field(cost, 'Chi phí trả tài xế (đ)', moneyInput: true),
                hint(
                  'Phí chuyến lưu riêng để đối chiếu; không cộng thu khách lần nữa.',
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (int i = 0; i < images.length; i++)
                      InkWell(
                        onTap: () => set(() => images.removeAt(i)),
                        child: SizedBox(
                          width: 90,
                          height: 80,
                          child: Image.memory(
                            base64Decode(images[i]),
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                  ],
                ),
                TextButton.icon(
                  onPressed: images.length >= 10
                      ? null
                      : () => attempt(() async {
                          final image = await pickImage();
                          if (image != null && ctx.mounted) {
                            set(() => images.add(image));
                          }
                        }),
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: const Text('Thêm ảnh • Bấm ảnh để xóa'),
                ),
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
              if ([
                    driver.text,
                    vehicle.text,
                    address.text,
                  ].any((v) => v.trim().isEmpty) ||
                  whole(fee.text) < 0 ||
                  whole(cost.text) < 0) {
                throw ArgumentError(
                  'Điền đủ tài xế, xe, địa chỉ và phí không âm.',
                );
              }
              await c.change((db, a) {
                final id = original?['id'] ?? 'GH-${newId().substring(0, 8)}';
                final d = <String, dynamic>{
                  ...?original,
                  'id': id,
                  'orderId': orderId,
                  'driver': driver.text.trim(),
                  'vehicle': vehicle.text.trim(),
                  'address': address.text.trim(),
                  'fee': whole(fee.text),
                  'cost': whole(cost.text),
                  'status': original?['status'] ?? 'Đang giao',
                  'images': images,
                };
                final i = db.deliveries.indexWhere((x) => x['id'] == id);
                if (original != null &&
                    i >= 0 &&
                    db.deliveries[i]['status'] != 'Đang giao') {
                  throw StateError(
                    'Chuyến đã hoàn tất/hủy không thể sửa trực tiếp.',
                  );
                }
                if (original != null &&
                    (i < 0 ||
                        jsonEncode(db.deliveries[i]) != jsonEncode(original))) {
                  throw StateError(
                    'Chuyến vừa thay đổi. Mở lại thông tin để không ghi đè xác nhận giao hàng.',
                  );
                }
                if (i < 0) {
                  db.deliveries.insert(0, d);
                } else {
                  db.deliveries[i] = d;
                }
                db.log(
                  a,
                  original == null ? 'Tạo chuyến' : 'Sửa chuyến',
                  id,
                  '${driver.text} • $orderId',
                );
              });
              if (ctx.mounted) Navigator.pop(ctx);
            }),
            child: const Text('Lưu chuyến'),
          ),
        ],
      ),
    ),
  );
  for (final t in [driver, vehicle, address, fee, cost]) {
    t.dispose();
  }
}

Future<String?> editCustomer(BuildContext context, {Json? original}) async {
  final id = original?['id'] as String? ?? newId();
  final name = TextEditingController(text: original?['name'] ?? ''),
      phone = TextEditingController(text: original?['phone'] ?? ''),
      address = TextEditingController(text: original?['address'] ?? '');
  final result = await safeDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Thông tin khách hàng'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              field(name, 'Họ tên / công trình'),
              field(phone, 'Số điện thoại'),
              const SizedBox(height: 12),
              TextField(
                controller: address,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Địa chỉ khách hàng',
                  hintText: 'Có thể xuống dòng khi nhập địa chỉ',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.sentences,
              ),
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
            if (name.text.trim().isEmpty || address.text.length > 500) {
              throw ArgumentError('Nhập tên và địa chỉ tối đa 500 ký tự.');
            }
            final customers = Get.find<ShopController>().data.customers;
            final contact = phone.text.replaceAll(RegExp(r'[^0-9]'), '');
            final similar = customers
                .where(
                  (c) =>
                      c['id'] != id &&
                      ((contact.isNotEmpty &&
                              (c['phone'] as String? ?? '').replaceAll(
                                    RegExp(r'[^0-9]'),
                                    '',
                                  ) ==
                                  contact) ||
                          (ShopData.normalizeProductText(
                                    c['name'] as String? ?? '',
                                  ) ==
                                  ShopData.normalizeProductText(name.text) &&
                              ShopData.normalizeProductText(
                                    c['address'] as String? ?? '',
                                  ) ==
                                  ShopData.normalizeProductText(address.text))),
                )
                .toList();
            if (similar.isNotEmpty) {
              final existing = similar.first;
              final proceed = await confirm(
                ctx,
                'Khách hàng có thể bị trùng',
                'Đã có ${existing['name']} • ${existing['phone']} '
                    '(mã ${readableDocumentCode('KH', existing['id'])}). Kiểm tra công nợ trước khi tạo mới. '
                    'Bạn vẫn muốn lưu hồ sơ riêng?',
              );
              if (!proceed || !ctx.mounted) return;
            }
            void save(ShopData d, Actor a) {
              final value = <String, dynamic>{
                ...?original,
                'id': id,
                'name': name.text.trim(),
                'phone': phone.text.trim(),
                'address': address.text.trim(),
              };
              final i = d.customers.indexWhere((p) => p['id'] == id);
              if (original != null &&
                  (i < 0 ||
                      jsonEncode(d.customers[i]) != jsonEncode(original))) {
                throw StateError(
                  'Thông tin khách vừa thay đổi. Mở lại trước khi sửa.',
                );
              }
              if (i < 0) {
                d.customers.add(value);
              } else {
                d.customers[i] = value;
              }
              d.log(a, 'Lưu khách hàng', id, name.text.trim());
            }

            await Get.find<ShopController>().change(save);
            if (ctx.mounted) Navigator.pop(ctx, id);
          }),
          child: const Text('Lưu'),
        ),
      ],
    ),
  );
  name.dispose();
  phone.dispose();
  address.dispose();
  return result;
}

Future<void> collectPayment(BuildContext context, Json o) async {
  final shop = Get.find<ShopController>();
  final openedAdminEpoch = shop.data.adminEpoch;
  final current = shop.data.orders
      .where((row) => row['id'] == o['id'])
      .firstOrNull;
  if (current == null || current['status'] == 'Đã hủy') return;
  final remaining = shop.data.collectible(current);
  if (remaining <= 0) {
    await attempt(
      () async =>
          throw StateError('Đơn hoặc sổ công nợ đã hết số tiền cần thu.'),
    );
    return;
  }

  final amount = TextEditingController(
    text: NumberFormat.decimalPattern('vi').format(remaining),
  );

  final paymentId = newId();
  String paymentChannel = 'unknown';

  await safeDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Thu tiền ${o['id']}'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Tổng đơn: ${money(current['total'])} • Phí giao hàng đã tính: ${money(current['ship'] ?? 0)}',
            ),
            Text(
              'Thu ròng: ${money(ShopData.netCollected(current))} • Có thể thu: ${money(remaining)}',
            ),
            const SizedBox(height: 12),
            field(amount, 'Số tiền khách trả (đ)', moneyInput: true, strictMoney: true),
            DropdownButtonFormField<String>(
              initialValue: paymentChannel,
              decoration: const InputDecoration(labelText: 'Phương thức thu'),
              items: const [
                DropdownMenuItem(value: 'unknown', child: Text('Chưa phân loại')),
                DropdownMenuItem(value: 'cash', child: Text('Tiền mặt')),
                DropdownMenuItem(value: 'bank', child: Text('Chuyển khoản')),
              ],
              onChanged: (v) => paymentChannel = v ?? 'unknown',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () => attempt(() async {
            final paymentAmount = parseWholeVnd(amount.text);
            if (paymentAmount == null || paymentAmount <= 0) {
              throw ArgumentError('Nhập số tiền nguyên lớn hơn 0.');
            }

            if (shop.isLive) {
              await _queueBookOperation(
                shop,
                OfflineBookOperation(
                  adminEpoch: openedAdminEpoch,
                  type: OfflineBookOperation.payment,
                  id: paymentId,
                  actorId: shop.actor!.id,
                  target: o['id'] as String,
                  amount: paymentAmount,
                  paymentMethod: paymentChannel == 'unknown' ? null : paymentChannel,
                  expectedCollected: ShopData.collected(current),
                  expectedRefund: current['refund'] as int? ?? 0,
                ),
              );
            } else {
              await shop.change(
                (d, a) => d.recordPayment(o['id'], paymentAmount, paymentId, a, paymentMethod: paymentChannel == 'unknown' ? null : paymentChannel),
              );
            }

            if (ctx.mounted) {
              Navigator.pop(ctx);
            }
          }),
          child: Text(
            shop.isLive ? 'Xác nhận đã thu' : 'Xác nhận đã thu',
          ),
        ),
      ],
    ),
  );

  amount.dispose();
}

Future<void> _queueBookOperation(
  ShopController shop,
  OfflineBookOperation command,
) async {
  await shop.queueBookOperation(command);
  Get.snackbar(
    'Đã lưu trên thiết bị',
    'Giao dịch đang chờ máy chủ xác nhận. Xem trạng thái trong danh sách giao dịch ngoại tuyến.',
  );
  if (Get.isRegistered<AutoSyncCoordinator>()) {
    Get.find<AutoSyncCoordinator>().checkNow().ignore();
  }
}

Future<void> editSalary(BuildContext context, Json p) async {
  final salary = TextEditingController(text: '${p['salary']}'),
      advance = TextEditingController(text: '${p['advance']}');
  await safeDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Lương ${p['name']}'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            field(salary, 'Lương kỳ này (đ)', moneyInput: true),
            field(advance, 'Tổng đã ứng / đã trả (đ)', moneyInput: true),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () => attempt(() async {
            await Get.find<ShopController>().change((d, a) {
              if (jsonEncode(d.payroll.firstWhere((x) => x['id'] == p['id'])) !=
                  jsonEncode(p)) {
                throw StateError('Lương vừa thay đổi. Mở lại trước khi sửa.');
              }
              return d.setSalary(
                p['id'],
                whole(salary.text),
                whole(advance.text),
                a,
              );
            });
            if (ctx.mounted) Navigator.pop(ctx);
          }),
          child: const Text('Lưu'),
        ),
      ],
    ),
  );
  salary.dispose();
  advance.dispose();
}

/// Rank only completed m² sales, using saved identity rather than today's catalog.
List<({String name, String code, int quantity})> bestSellingTiles(
  Iterable<Json> orders,
) {
  final quantities = <String, int>{};
  final names = <String, String>{}, codes = <String, String>{};
  var legacyRow = 0;
  for (final order in orders.where((order) => order['status'] == 'Đã bán')) {
    for (final line in _reportInvoiceLines(order)) {
      if (line is! Map || line['area'] is! int || (line['area'] as int) <= 0) {
        continue;
      }
      if ((line['unit'] ?? 'm²') != 'm²') continue;
      final id = '${line['productId'] ?? ''}'.trim();
      // Missing IDs cannot prove two historical rows belong to one product.
      final key = id.isEmpty ? 'legacy:${legacyRow++}' : 'product:$id';
      names.putIfAbsent(key, () => '${line['name'] ?? 'Sản phẩm'}');
      codes.putIfAbsent(key, () => '${line['code'] ?? ''}');
      quantities.update(
        key,
        (value) => value + (line['area'] as int),
        ifAbsent: () => line['area'] as int,
      );
    }
  }
  return [
    for (final entry in quantities.entries)
      (name: names[entry.key]!, code: codes[entry.key]!, quantity: entry.value),
  ]..sort((a, b) {
    final byQuantity = b.quantity.compareTo(a.quantity);
    return byQuantity != 0
        ? byQuantity
        : '${a.code}${a.name}'.compareTo('${b.code}${b.name}');
  });
}

/// Aggregate completed-sale snapshot values across all product units.
/// Product identity is immutable; legacy rows without an ID stay separate.
List<({String name, String code, int total})> bestSellingByValue(
  Iterable<Json> orders,
) {
  final totals = <String, int>{};
  final names = <String, String>{};
  final codes = <String, String>{};
  var legacyRow = 0;
  for (final order in orders.where((o) => o['status'] == 'Đã bán')) {
    for (final line in _reportInvoiceLines(order)) {
      if (line is! Map) continue;
      final amount = line['amount'];
      if (amount is! int || amount <= 0) continue;
      final id = '${line['productId'] ?? ''}'.trim();
      final key = id.isEmpty ? 'legacy:${legacyRow++}' : 'product:$id';
      names.putIfAbsent(key, () => '${line['name'] ?? 'Sản phẩm'}');
      codes.putIfAbsent(key, () => '${line['code'] ?? ''}');
      totals.update(
        key,
        (previous) => previous + amount,
        ifAbsent: () => amount,
      );
    }
  }
  return [
    for (final entry in totals.entries)
      (name: names[entry.key]!, code: codes[entry.key]!, total: entry.value),
  ]..sort((a, b) {
    final byValue = b.total.compareTo(a.total);
    return byValue != 0
        ? byValue
        : '${a.code}${a.name}'.compareTo('${b.code}${b.name}');
  });
}

Iterable<Object?> _reportInvoiceLines(Json order) {
  final lines = order['lines'];
  return lines is List ? lines : const [];
}

enum _ReportPeriod {
  day('Ngày'),
  week('Tuần'),
  month('Tháng'),
  year('Năm'),
  custom('Tùy chọn');

  const _ReportPeriod(this.label);
  final String label;
}

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  _ReportPeriod period = _ReportPeriod.month;
  DateTimeRange? custom;

  DateTimeRange _range() {
    final clock = DateTime.now().toUtc().add(const Duration(hours: 7));
    final date = DateTime(clock.year, clock.month, clock.day);
    final start = switch (period) {
      _ReportPeriod.day => date,
      _ReportPeriod.week => date.subtract(Duration(days: date.weekday - 1)),
      _ReportPeriod.month => DateTime(date.year, date.month),
      _ReportPeriod.year => DateTime(date.year),
      _ReportPeriod.custom => custom!.start,
    };
    final end = switch (period) {
      _ReportPeriod.day => date,
      _ReportPeriod.week => start.add(const Duration(days: 6)),
      _ReportPeriod.month => DateTime(date.year, date.month + 1, 0),
      _ReportPeriod.year => DateTime(date.year, 12, 31),
      _ReportPeriod.custom => custom!.end,
    };
    return DateTimeRange(start: start, end: end);
  }

  Future<void> _select(_ReportPeriod value) async {
    if (value == _ReportPeriod.custom) {
      final range = await _uiDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        initialDateRange: _range(),
      );
      if (!mounted || range == null) return;
      setState(() {
        period = value;
        custom = range;
      });
    } else {
      setState(() => period = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Get.find<ShopController>();
    final range = _range();
    final data = c.data;
    final dateText = DateFormat('dd/MM/yyyy');
    bool includes(Object? value) => BusinessReview.inPeriod(
      value, range.start, range.end,
    );
    final sold = data.orders.where((order) => order['status'] == 'Đã bán' &&
        includes(order['soldAt'] ?? order['at'])).toList();
    final review = BusinessReview.calculate(data, range.start, range.end);
    final valuation = _inventoryValuation(data.products.where((p) => !p.deleted));
    final stats = review.rows.skip(1).map((row) => row[1]).toList();
    final receivables = [
      for (final row in data.customers)
        if (row['id'] case final String id)
          (customer: row, amount: data.debt(id)),
    ].where((row) => row.amount > 0).toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));
    final currentDebt = receivables.fold<int>(0, (total, row) => total + row.amount);
    final payable = BusinessLedger.of(data, 'supplierBill').fold<int>(
      0, (total, entry) => total + BusinessLedger.supplierDue(data, entry),
    );
    final salesRanking = bestSellingByValue(sold);
    final soldIds = {
      for (final order in sold)
        for (final line in _reportInvoiceLines(order))
          if (line is Map && line['productId'] is String) line['productId'],
    };
    final unsold = data.products.where((product) => product.active &&
        !product.deleted && !product.archivedFromLists &&
        product.stock > 0 && !soldIds.contains(product.id)).toList();
    unsold.sort((a, b) => a.name.compareTo(b.name));
    final cashRows = accountingPaymentRows(data).skip(1).where((row) =>
        row[5] != 'Có' && row[9] != 'fundTransfer' && includes(row[2])).toList();
    final classifiedCash = cashRows.where((row) => ['cash', 'bank'].contains(row[8]));
    final unclassifiedCount = cashRows.length - classifiedCash.length;
    final flowIn = classifiedCash.fold(0, (total, row) =>
        total + math.max(0, _accInt(row[4])));
    final flowOut = classifiedCash.fold(0, (total, row) =>
        total + math.max(0, -_accInt(row[4])));
    final owner = c.actor?.canAdmin == true;
    final trim = <({String label, Object? value, bool amount, VoidCallback? tap})>[
      (label: 'Tiền bán', value: stats[0], amount: true,
       tap: () => _showReportOrders(context, sold)),
      (label: 'Số đơn', value: sold.length, amount: false,
       tap: () => _showReportOrders(context, sold)),
      if (owner) ...[
        (label: 'Giá vốn', value: stats[1], amount: true,
         tap: () => _showReportOrders(context, sold)),
        (label: 'Lợi nhuận gộp', value: stats[2], amount: true, tap: null),
        (label: 'Lợi nhuận trước thuế', value: stats.last, amount: true, tap: null),
        (label: 'Vốn tồn hiện tại', value: valuation.unknown == 0 ? valuation.value : null,
         amount: true, tap: () => c.navigate(3)),
        (label: 'Phải thu hiện tại', value: currentDebt, amount: true, tap: () => c.navigate(5)),
        (label: 'Phải trả NCC hiện tại', value: payable, amount: true, tap: () => c.navigate(5)),
        (label: 'Thu đã rõ quỹ', value: flowIn, amount: true, tap: null),
        (label: 'Chi đã rõ quỹ', value: flowOut, amount: true, tap: null),
      ],
    ];
    return ListView(
      padding: vlxdPagePadding(context),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 8,
          children: [
            titleText('Báo cáo cửa hàng'),
            Wrap(
              children: [
                IconButton(
                  tooltip: 'Trung tâm cảnh báo',
                  icon: const Icon(Icons.notifications_outlined),
                  onPressed: () => showBusinessAlerts(context, c),
                ),
                IconButton(
                  tooltip: 'Đối chiếu giao dịch',
                  icon: const Icon(Icons.fact_check_outlined),
                  onPressed: () => _showReconciliation(context, c, range: range),
                ),
                if (owner)
                  IconButton(
                    tooltip: 'Xuất dữ liệu sao lưu',
                    icon: const Icon(Icons.download_outlined),
                    onPressed: () => exportData(context),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final option in _ReportPeriod.values)
              ChoiceChip(
                label: Text(option.label),
                selected: option == period,
                onSelected: (_) => _select(option),
              ),
          ],
        ),
        const SizedBox(height: 6),
        hint('${dateText.format(range.start)} – ${dateText.format(range.end)}'
             '${c.isLive ? '' : ' • Dữ liệu mẫu'}'),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            const gap = 8.0;
            final count = box.maxWidth >= 900 ? 4 : box.maxWidth >= 340 ? 2 : 1;
            final width = (box.maxWidth - (count - 1) * gap) / count;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final item in trim)
                  SizedBox(
                    width: width,
                    child: _uiMetric(item.label,
                      item.value == null ? 'Cần đối chiếu' : item.amount ? money(item.value as int) : '${item.value}',
                      item.label == 'Số đơn' ? Icons.receipt_long_outlined : Icons.analytics_outlined,
                      item.label.contains('Lợi nhuận') ? ((item.value is num && (item.value as num) < 0) ? const Color(0xFFB42318) : VlxdPalette.success) : blue,
                      onTap: item.tap),
                  ),
              ],
            );
          },
        ),
        if (owner) ...[
          const SizedBox(height: 8),
          panel(ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: const Text('Chi phí và chất lượng số liệu'),
            children: [
              for (final row in review.rows.skip(4).take(review.rows.length - 5))
                ListTile(
                  dense: true, contentPadding: EdgeInsets.zero,
                  title: Text('${row[0]}'),
                  subtitle: Text(row[1] is int ? money(row[1] as int) : 'Cần đối chiếu'),
                ),
              for (final message in review.warnings)
                Padding(padding: const EdgeInsets.only(bottom: 6), child: hint(message)),
              if (unclassifiedCount > 0)
                hint('$unclassifiedCount chứng từ trong kỳ chưa rõ quỹ thu/chi.'),
            ],
          )),
        ],
        const SizedBox(height: 8),
        panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          titleText('Mặt hàng bán theo giá trị', size: 18),
          if (salesRanking.isEmpty) hint('Chưa có hàng bán trong kỳ.'),
          if (salesRanking.isNotEmpty)
            _SalesValueBreakdown(ranking: salesRanking, onSelected: (item) =>
              _showReportOrders(context, sold.where((order) =>
                _reportInvoiceLines(order).any((line) => line is Map &&
                  (item.code.isNotEmpty ? line['code'] == item.code : line['name'] == item.name))).toList())),
        ])),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, box) {
          final width = box.maxWidth >= 800 ? (box.maxWidth - 8) / 2 : box.maxWidth;
          final tiles = bestSellingTiles(sold).take(10).toList();
          final margins = owner ? BusinessLedger.marginRanking(data,
            DateFormat('yyyy-MM-dd').format(range.start),
            DateFormat('yyyy-MM-dd').format(range.end)).skip(1).take(15).toList() : <List<Object?>>[];
          Widget section(String title, List<Widget> rows) => SizedBox(width: width,
            child: panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              titleText(title, size: 16),
              if (rows.isEmpty) hint('Chưa có dữ liệu trong phạm vi này.'),
              ...rows,
            ])));
          return Wrap(spacing: 8, runSpacing: 8, children: [
            if (owner) section('Lãi gộp theo mặt hàng', [
              for (final row in margins) ListTile(dense: true, contentPadding: EdgeInsets.zero,
                title: Text('${row[0]}'), trailing: Text(row[3] is int ? money(row[3] as int) : 'Thiếu giá vốn')),
            ]),
            section('Có tồn, chưa bán trong kỳ (${unsold.length})', [
              for (final p in unsold.take(15)) ListTile(dense: true, contentPadding: EdgeInsets.zero,
                title: Text(p.name), subtitle: Text(p.code),
                trailing: Text('${_stockQuantity(p.stock)} ${p.unit}'), onTap: () => _showStockHistory(context, c, p)),
              if (unsold.length > 15) TextButton(onPressed: () => c.navigate(3), child: const Text('Xem Kho')),
            ]),
            section('Khách còn nợ nhiều nhất (hiện tại)', [
              for (final row in receivables.take(10)) ListTile(dense: true, contentPadding: EdgeInsets.zero,
                title: Text('${row.customer['name'] ?? 'Khách chưa rõ tên'}'),
                trailing: Text(money(row.amount)), onTap: () => c.navigate(5)),
            ]),
            section('Gạch bán theo m²', [
              for (final item in tiles) ListTile(dense: true, contentPadding: EdgeInsets.zero,
                title: Text(item.name), trailing: Text('${_stockQuantity(item.quantity)} m²')),
            ]),
          ]);
        }),
      ],
    );
  }
}

Future<void> _showReportOrders(BuildContext context, List<Json> orders) {
  final rows = [...orders]..sort((a, b) =>
      '${b['soldAt'] ?? b['at']}'.compareTo('${a['soldAt'] ?? a['at']}'));
  return _operationsDialog(
    context, 'Chứng từ bán hàng',
    rows.isEmpty ? const Center(child: Text('Chưa có đơn trong kỳ.')) :
    ListView.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final order = rows[index];
        return ListTile(
          dense: true,
          title: Text(_bookDocumentCode('HD', order['id'])),
          subtitle: Text('${_accDateDisplay(_accDate(order['soldAt'] ?? order['at']))}'
              ' • ${order['customerName'] ?? 'Khách lẻ'}'),
          trailing: Text(order['total'] is int ? money(order['total'] as int) : '—'),
          onTap: () => showOrder(context, order),
        );
      },
    ),
  );
}

List<({Json order, List<String> reasons})> _orderReconciliation(
    ShopData data, {DateTimeRange? range}) {
  final rows = <({Json order, List<String> reasons})>[];
  for (final order in data.orders) {
    if (!['Đã bán', 'Giữ hàng', 'Đã hủy', 'Đã trả hàng'].contains(order['status'])) {
      continue;
    }
    final date = order['soldAt'] ?? order['at'];
    if (range != null && BusinessReview.documentDay(date) != null &&
        !BusinessReview.inPeriod(date, range.start, range.end)) {
      continue;
    }
    final reasons = <String>[];
    final lines = order['lines'];
    final amount = order['total'];
    if ((order['status'] == 'Đã bán' || order['status'] == 'Giữ hàng') &&
        (lines is! List || lines.isEmpty || lines.any((line) =>
            BusinessReview.lineCost(line) == null))) {
      reasons.add('Thiếu giá vốn hoặc phân bổ lô');
    }
    final payments = order['payments'];
    if (payments is List && payments.any((row) => row is Map &&
        row['voided'] != true &&
        row['amount'] is int && (row['amount'] as int) > 0 &&
        !['cash', 'bank'].contains(row['method']))) {
      reasons.add('Khoản thu thiếu phương thức');
    }
    final refund = order['refund'];
    if (refund is int && refund > 0 && '${order['refundMethod'] ?? ''}'.trim().isEmpty) {
      reasons.add('Khoản hoàn thiếu phương thức');
    }
    final subtotal = order['subtotal'], ship = order['ship'] ?? 0;
    if (BusinessReview.documentDay(date) == null || amount is! int ||
        subtotal is! int || ship is! int || amount != subtotal + ship) {
      reasons.add('Ngày hoặc tổng tiền chưa khớp');
    }
    if (reasons.isNotEmpty) rows.add((order: order, reasons: reasons));
  }
  return rows;
}

Future<void> _showReconciliation(
  BuildContext context,
  ShopController controller, {
  DateTimeRange? range,
}) {
  final data = controller.data;
  final rows = _orderReconciliation(data, range: range);
  return _operationsDialog(
    context,
    'Đối chiếu giao dịch',
    ListView(
      children: [
        if (controller.actor?.canAdmin == true)
          for (final label in [('cash', 'Tiền mặt'), ('bank', 'Ngân hàng')])
            Builder(
              builder: (context) {
                final fund = BusinessLedger.fund(data, label.$1);
                final closes = BusinessLedger.of(data, 'fundClose')
                    .where((row) => row['method'] == label.$1)
                    .toList()
                    ..sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
                final close = closes.firstOrNull;
                final details = close?['details'];
                final variance = details is Map ? details['variance'] : null;
                return ListTile(
                  dense: true,
                  leading: const Icon(Icons.balance_outlined),
                  title: Text(label.$2),
                  subtitle: Text([
                    if (fund.subtotal == null)
                      'Chưa có mốc quỹ thực tế'
                    else
                      'Theo sổ ${money(fund.subtotal!)} từ mốc gần nhất',
                    if (variance is int)
                      '${_accDateDisplay(_accDate(close?['date']))}: '
                      'chênh lệch lần chốt ${money(variance)}'
                    else if (close != null)
                      'Lần chốt trước chưa lưu số đối chiếu',
                  ].join('\n')),
                  onTap: () {
                    Navigator.pop(context);
                    controller.navigate(10);
                  },
                );
              },
            ),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('Chưa thấy chứng từ cần đối chiếu.'),
          ),
        for (final row in rows)
          ListTile(
            dense: true,
            leading: const Icon(Icons.warning_amber_outlined),
            title: Text(_bookDocumentCode('HD', row.order['id'])),
            subtitle: Text(row.reasons.join(' · ')),
            onTap: () => showOrder(context, row.order),
          ),
      ],
    ),
  );
}

Future<void> showBusinessAlerts(BuildContext context, ShopController controller) {
  final data = controller.data;
  final visible = data.products.where((p) => !p.deleted && !p.archivedFromLists);
  final low = visible.where((p) => p.active && p.minimum > 0 && p.available >= 0 &&
      p.available <= p.minimum).length;
  final negative = visible.where((p) =>
      _hasNegativeInventory(p) || p.available < 0).length;
  final old = visible.where((p) => p.isOld(DateTime.now())).length;
  final late = BusinessLedger.overdue(data).length;
  final documents = _orderReconciliation(data).length;
  final outbox = Get.isRegistered<OutboxRepository>()
      ? Get.find<OutboxRepository>() : null;
  final actor = controller.actor;
  final failures = outbox == null || actor == null
      ? Stream<int>.value(0)
      : outbox.db.select(outbox.db.pendingOperations).watch().map((rows) =>
          rows.where((row) => row.status == 'failed' &&
              offlineOperationOwner(row) == actor.id).length).distinct();
  return _operationsDialog(
    context, 'Trung tâm cảnh báo',
    StreamBuilder<int>(
      stream: failures,
      builder: (context, snapshot) {
        final failed = snapshot.data ?? 0;
        void openSync() {
          final navigator = Navigator.of(context);
          navigator.pop();
          navigator.push(MaterialPageRoute(
            builder: (_) => const OfflineOrdersPage(),
          ));
        }
        void navigate(int page) {
          Navigator.pop(context);
          controller.navigate(page);
        }
        final alerts = <({int count, String title, bool urgent, VoidCallback open})>[
          (count: failed, title: 'Giao dịch đồng bộ cần xác minh', urgent: true,
           open: openSync),
          (count: negative, title: 'Mặt hàng tồn âm hoặc giữ vượt tồn', urgent: true,
           open: () => navigate(3)),
          (count: late, title: 'Đơn quá hạn', urgent: true, open: () => navigate(5)),
          (count: documents, title: 'Chứng từ cần đối chiếu', urgent: false,
           open: () => _showReconciliation(context, controller)),
          (count: low, title: 'Mặt hàng tồn thấp', urgent: false, open: () => navigate(3)),
          (count: old, title: 'Mặt hàng có lô tồn lâu', urgent: false, open: () => navigate(3)),
        ];
        if (alerts.every((row) => row.count == 0) && controller.syncError == null) {
          return const Center(child: Text('Chưa có cảnh báo cần xử lý.'));
        }
        return ListView(
          children: [
            if (controller.syncError != null)
              ListTile(
                leading: const Icon(Icons.cloud_off_outlined),
                title: const Text('Kết nối đồng bộ cần kiểm tra'),
                onTap: outbox == null || actor == null ? null : openSync,
              ),
            for (final row in alerts.where((row) => row.count > 0))
              ListTile(
                dense: true,
                leading: Icon(row.urgent ? Icons.error_outline : Icons.warning_amber_outlined,
                  color: row.urgent ? Colors.red : Colors.orange.shade800),
                title: Text(row.title),
                subtitle: Text(row.urgent ? 'Ưu tiên cao' : 'Cần theo dõi'),
                trailing: Text('${row.count}'),
                onTap: row.open,
              ),
          ],
        );
      },
    ),
  );
}

class AuditPage extends StatefulWidget {
  const AuditPage({super.key});
  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  String query = '';
  int page = 0;
  @override
  Widget build(BuildContext context) {
    final c = Get.find<ShopController>();
    final needle = query.trim().toLowerCase();
    final rows = [
      for (final entry in c.data.audit)
        (entry: entry, view: auditPresentation(c.data, entry, actor: c.actor)),
    ].where((row) => needle.isEmpty ||
      '${row.view} ${row.entry['actor']} ${row.entry['action']} ${row.entry['target']}'
        .toLowerCase().contains(needle)).toList();
    final pages = math.max(1, (rows.length / 10).ceil());
    page = math.min(page, pages - 1);
    return ListView(
      padding: vlxdPagePadding(context),
      children: [
        titleText('Nhật ký thao tác'),
        const SizedBox(height: 8),
        hint(
          Get.find<ShopController>().isLive
              ? 'Lịch sử các thao tác đã thực hiện. Nhật ký được giữ lại, không sửa hoặc xóa.'
              : 'Không có nút sửa hoặc xóa. Đây là nhật ký dữ liệu mẫu cục bộ.',
        ),
        const SizedBox(height: 16),
        panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: TextField(
            decoration: const InputDecoration(hintText: 'Tìm người, thao tác hoặc mã', prefixIcon: Icon(Icons.search)),
            onChanged: (v) => setState(() { query = v; page = 0; }),
          )),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth >= 780 * MediaQuery.textScalerOf(context).scale(1);
            Widget cells(List<String> fields, {bool header = false}) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (var i = 0; i < fields.length; i++)
                  Expanded(flex: const [2,3,2,5][i], child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(fields[i], style: TextStyle(fontWeight: header || i == 1 ? FontWeight.w700 : FontWeight.normal)),
                  )),
              ]),
            );
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (wide) ColoredBox(color: const Color(0xFFEAF1FA),
                child: cells(['Thời gian','Thao tác','Người thực hiện','Chi tiết'], header: true)),
              if (rows.isEmpty) EmptyState(needle.isEmpty ? 'Chưa có nhật ký' : 'Không tìm thấy thao tác',
                needle.isEmpty ? 'Các thao tác đã ghi sẽ hiển thị tại đây.' : 'Thử từ khóa khác.', Icons.history),
              for (final row in rows.skip(page * 10).take(10)) ...[
                if (wide) cells([day(row.entry['at']), row.view.title, row.view.person, row.view.detail])
                else ListTile(contentPadding: EdgeInsets.zero, title: Text(row.view.title),
                  subtitle: Text('${row.view.person} • ${day(row.entry['at'])}\n${row.view.detail}')),
                const Divider(height: 1),
              ],
            ]);
          }),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              onPressed: page == 0 ? null : () => setState(() => page--),
              icon: const Icon(Icons.chevron_left),
            ),
            Text('${page + 1} / $pages'),
            IconButton(
              onPressed: page + 1 >= pages
                  ? null
                  : () => setState(() => page++),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        ])),
      ],
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final c = Get.find<ShopController>();
    final accounts = panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleText('Tài khoản và phân quyền', size: 18),
              const SizedBox(height: 12),
              Text(
                'Vai trò: ${c.actor!.canAdmin ? 'Chủ / admin' : 'Nhân viên bán hàng'}',
              ),
              const SizedBox(height: 8),
              const Text(
                'Chủ và nhân viên bán hàng có thể quản lý công nợ và lương. Chỉ chủ cửa hàng được cấp quyền hoặc khóa tài khoản. Tài xế và vị trí khác chưa có quyền vào nghiệp vụ.',
              ),
              const SizedBox(height: 12),
              if (!c.isLive)
                badge(
                  c.actor!.canAdmin
                      ? 'Chờ kết nối Firebase để quản lý tài khoản'
                      : 'Chỉ chủ được quản lý tài khoản',
                  warning: true,
                ),
              if (c.isLive) ...[
                OutlinedButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const PasswordPage(),
                    ),
                  ),
                  child: const Text('Đổi mật khẩu của tôi'),
                ),
                if (c.actor!.canAdmin) ...[
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const AccountsPage(),
                      ),
                    ),
                    child: const Text('Quản lý tài khoản và quyền'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => attempt(() => importLocalDemo(context)),
                    child: const Text('Nhập dữ liệu mẫu đã lưu vào kho trống'),
                  ),
                ],
              ],
            ],
          ),
        );
    final notifications = panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleText('Thông báo nội bộ', size: 18),
              const SizedBox(height: 12),
              Text(
                'Fanpage VLXD ${StoreProfile.current.name}\nNhóm Đơn mới — Ai cũng đọc',
              ),
              const SizedBox(height: 12),
              badge('Chưa kết nối • chưa xác minh API nhóm', warning: true),
              const SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: true,
                onChanged: null,
                title: Text('Đơn mới và chuyến vận chuyển đã xong'),
                subtitle: Text('Sự kiện được lưu nội bộ, chưa được gửi'),
              ),
              const SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: false,
                onChanged: null,
                title: Text('Tự gửi tin cho khách'),
                subtitle: Text('Luôn tắt theo yêu cầu cửa hàng'),
              ),
              LayoutBuilder(builder: (context, box) {
                final wide = box.maxWidth >= 420 * MediaQuery.textScalerOf(context).scale(1);
                Widget line(List<String> fields, {bool heading = false}) => Container(
                  color: heading ? const Color(0xFFEAF1FA) : null,
                  padding: const EdgeInsets.all(8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final text in fields) Expanded(child: Text(text,
                      style: TextStyle(fontSize: 13, fontWeight: heading ? FontWeight.bold : FontWeight.normal))),
                  ]),
                );
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (wide) line(['Sự kiện', 'Thời gian', 'Trạng thái'], heading: true),
                  VlxdPagedList<Json>(items: c.data.notifications, pageSize: 5,
                    itemBuilder: (n) => wide
                      ? line([_readableNotification(n), day(n['at']), '${n['status']}'])
                      : ListTile(contentPadding: EdgeInsets.zero, title: Text(_readableNotification(n)),
                          subtitle: Text("${day(n['at'])}\n${n['status']}"))),
                ]);
              }),
            ],
          ),
        );
    final printer = panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleText('Máy in và sao lưu', size: 18),
              const SizedBox(height: 12),
              const Text(
                'KiotViet KV804 • Giấy 80 mm • USB / LAN\nBản thử dùng hộp thoại in của hệ thống. Chưa có cầu nối in từ iPhone qua máy quầy.',
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => exportData(context),
                icon: const Icon(Icons.download),
                label: const Text('Xuất dữ liệu'),
              ),
            ],
          ),
        );
    return ListView(padding: vlxdPagePadding(context), children: [
      titleText('Cài đặt cửa hàng'),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, box) {
        const display = VlxdDisplayPreferencesPanel();
        Widget stack(List<Widget> cards) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, card) in cards.indexed) ...[if (i != 0) const SizedBox(height: 12), card],
        ]);
        if (box.maxWidth < 900 * MediaQuery.textScalerOf(context).scale(1)) {
          return stack([display, accounts, notifications, printer]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: stack([display, accounts])), const SizedBox(width: 16),
          Expanded(child: stack([notifications, printer])),
        ]);
      }),
    ]);
  }
}

String csvValue(Object? value) {
  var s = value?.toString() ?? '';
  if (RegExp(r'^[=+@\-\t\r]').hasMatch(s)) s = "'$s";
  return '"${s.replaceAll('"', '""')}"';
}

Future<void> exportData(BuildContext context) async {
  final c = Get.find<ShopController>();
  final types = [
    'Sản phẩm',
    'Lô hàng',
    'Đơn hàng',
    'Khách hàng và công nợ',
    'Các lần thu tiền',
    'Nhật ký',
    'Lương nhân viên',
    'Bản JSON dữ liệu',
  ];
  final type = await safeDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Chọn dữ liệu xuất'),
      children: types
          .map(
            (t) => SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, t),
              child: Padding(padding: const EdgeInsets.all(8), child: Text(t)),
            ),
          )
          .toList(),
    ),
  );
  if (type == null) return;
  await attempt(() async {
    if (!kIsWeb &&
        [
          TargetPlatform.android,
          TargetPlatform.iOS,
        ].contains(defaultTargetPlatform)) {
      throw StateError(
        'Bản thử hiện hỗ trợ tải CSV trên web và máy tính. Trên điện thoại hãy dùng bản web.',
      );
    }
    List<List<Object?>> rows;
    switch (type) {
      case 'Sản phẩm':
        rows = [
          [
            'Mã',
            'Tên',
            'Kích thước',
            'NCC',
            'Đơn vị',
            'Giá đ/đơn vị',
            'Đơn vị phụ',
            '1 đơn vị phụ = số đơn vị chính',
            'Tồn',
            'Giữ',
            'Đang bán',
            'Lưu ý',
          ],
          ...c.data.products.map(
            (p) => [
              p.code,
              p.name,
              p.size,
              p.supplier,
              p.unit,
              p.price,
              p.hasPackConversion ? p.secondaryUnit : '',
              p.ratio / 10000,
              p.stock / 10000,
              p.reserved / 10000,
              p.active,
              p.note,
            ],
          ),
        ];
      case 'Lô hàng':
        rows = [
          [
            'Mã hàng',
            'Mã lô',
            'Ngày nhập',
            'Đơn vị',
            'Tồn',
            'Giữ',
            'Giá vốn đ/đơn vị',
          ],
          ...c.data.products.expand(
            (p) => p.lots.map(
              (l) => [
                p.code,
                l['id'],
                l['date'],
                p.unit,
                (l['area'] as int) / 10000,
                (l['reserved'] as int) / 10000,
                l['cost'],
              ],
            ),
          ),
        ];
      case 'Đơn hàng':
        rows = [
          [
            'Mã đơn',
            'Mã chống trùng',
            'Khách',
            'Ngày',
            'Trạng thái',
            'Tổng đ',
            'Đã thu đ',
            'Hoàn cọc đ',
            'Thu ròng đ',
            'Chi tiết JSON',
          ],
          ...c.data.orders.map(
            (o) => [
              o['id'],
              o['requestId'],
              o['customerId'],
              o['at'],
              o['status'],
              o['total'],
              ShopData.collected(o),
              o['refund'] ?? 0,
              ShopData.netCollected(o),
              jsonEncode(o['lines']),
            ],
          ),
        ];
      case 'Khách hàng và công nợ':
        rows = [
          [
            'Mã khách',
            'Tên',
            'Điện thoại',
            'Phải thu đ',
            'Đã thu đ',
            'Còn nợ đ',
            'Đang sử dụng',
            'Điều chỉnh phải thu đ',
            'Điều chỉnh đã thu đ',
          ],
          ...c.data.customers.map(
            (p) => [
              p['id'],
              p['name'],
              p['phone'],
              c.data.customerBook(p['id']).receivable,
              c.data.customerBook(p['id']).received,
              c.data.debt(p['id']),
              p['active'] != false,
              p['receivableAdjustment'] ?? 0,
              p['receivedAdjustment'] ?? 0,
            ],
          ),
        ];
      case 'Các lần thu tiền':
        rows = [
          [
            'Mã đơn',
            'Mã lần thu',
            'Ngày',
            'Người thu',
            'Số tiền đ',
            'Hiệu lực',
            'Thay thế lần thu',
            'Mã điều chỉnh',
            'Lý do hủy lần thu',
          ],
          ...c.data.orders.expand(
            (o) => (o['payments'] as List).map(
              (p) => [
                o['id'],
                p['id'],
                p['at'],
                p['actor'],
                p['amount'],
                p['voided'] == true ? 'Đã điều chỉnh' : 'Hiệu lực',
                p['replaces'] ?? '',
                p['correctionId'] ?? '',
                p['voidReason'] ?? '',
              ],
            ),
          ),
        ];
      case 'Nhật ký':
        rows = [
          ['Thời điểm', 'Người', 'Thao tác', 'Đối tượng', 'Chi tiết'],
          ...c.data.audit.map(
            (a) => [a['at'], a['actor'], a['action'], a['target'], a['detail']],
          ),
        ];
      case 'Lương nhân viên':
        c.actor!.requireAccess();
        rows = [
          ['Mã', 'Tên', 'Kỳ', 'Lương đ', 'Đã trả đ'],
          ...c.data.payroll.map(
            (p) => [p['id'], p['name'], p['period'], p['salary'], p['advance']],
          ),
        ];
      default:
        rows = [];
    }
    final json = type == 'Bản JSON dữ liệu';
    final exported = c.data.toJson();
    final text = json
        ? const JsonEncoder.withIndent('  ').convert(exported)
        : '\uFEFF${rows.map((r) => r.map(csvValue).join(',')).join('\r\n')}';
    final filename =
        '${StoreProfile.current.id}-${DateTime.now().millisecondsSinceEpoch}.${json ? 'json' : 'csv'}';
    final target = await getSaveLocation(suggestedName: filename);
    if (target == null) return;
    await XFile.fromData(
      utf8.encode(text),
      name: filename,
      mimeType: json ? 'application/json' : 'text/csv',
    ).saveTo(target.path);
  });
}

// Presentation-only delivery references. Stored events remain untouched.
String _readableNotification(Json notification) {
  final event = '${notification['event'] ?? ''}';
  final id = '${notification['id'] ?? ''}';
  if (!id.startsWith('delivery-')) return event;
  final tripId = id.substring('delivery-'.length);
  if (tripId.isEmpty) return event;
  return event.replaceAll(tripId, readableDocumentCode('GH', tripId));
}

typedef _RankedSalesItem = ({String name, String code, int total});

/// The donut and ranking share the same existing positive line-value data.
/// No additional tax, revenue or profit calculations are introduced.
class _SalesValueBreakdown extends StatelessWidget {
  const _SalesValueBreakdown({required this.ranking, required this.onSelected});
  final List<_RankedSalesItem> ranking;
  final ValueChanged<_RankedSalesItem> onSelected;
  @override
  Widget build(BuildContext context) {
    final total = ranking.fold<int>(0, (acc, item) => acc + item.total);
    if (total <= 0) return hint('Chưa có giá trị bán dương.');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      titleText(money(total), size: 20),
      hint('Tổng giá trị dòng hàng trước giảm giá và phí giao; không phải tiền thực thu.'),
      for (final item in ranking.take(10)) InkWell(onTap: () => onSelected(item),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Column(children: [
          Row(children: [Expanded(child: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 8), Flexible(child: Text(money(item.total), textAlign: TextAlign.end)),
            const SizedBox(width: 4), const Icon(Icons.chevron_right, size: 16)]),
          const SizedBox(height: 4),
          Row(children: [Expanded(child: LinearProgressIndicator(value: (item.total / total).clamp(0.0, 1.0).toDouble(),
            minHeight: 7, borderRadius: BorderRadius.circular(6))), const SizedBox(width: 8),
            Text('${NumberFormat('0.#', 'vi').format(item.total * 100 / total)}%')]),
        ]))),
      if (ranking.length > 10) hint('Hiển thị 10 mặt hàng đứng đầu; tổng gồm toàn bộ mặt hàng.'),
    ]);
  }
}
