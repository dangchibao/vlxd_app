part of 'app.dart';

const _shortSalesHeight = 430.0;

/// Height of [box] as if the on-screen keyboard were closed. The Scaffold
/// removes the keyboard from the MediaQuery below it, so read the view.
double _heightWithoutKeyboard(BuildContext context, BoxConstraints box) =>
    box.maxHeight +
    MediaQueryData.fromView(View.of(context)).viewInsets.bottom;

/// The cart sheet ends above the on-screen keyboard, so a field being typed in
/// scrolls into view and the checkout buttons stay reachable.
Future<void> showCartSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (sheet) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
    child: SizedBox(
      height: MediaQuery.sizeOf(sheet).height * .9,
      child: SafeArea(
        top: false,
        child: GetBuilder<ShopController>(
          builder: (_) => const CartPanel(compact: true),
        ),
      ),
    ),
  ),
);

class SalesPage extends StatefulWidget {
  const SalesPage({super.key});
  @override
  State<SalesPage> createState() => _SalesPageState();
}

class _SalesPageState extends State<SalesPage> {
  // Has focus while a field of this page has it.
  final _inside = FocusNode(canRequestFocus: false, skipTraversal: true);
  bool? _mobile;

  /// The on-screen keyboard makes the screen lower. Switching layout while the
  /// user types would rebuild the field elsewhere and close the keyboard again.
  bool _useMobile(bool measured) {
    final typing =
        _inside.hasFocus &&
        FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>() !=
            null;
    if (_mobile == null || !typing) _mobile = measured;
    return _mobile!;
  }

  @override
  void dispose() {
    _inside.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _inside,
    includeSemantics: false,
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final c = Get.find<ShopController>();
    return LayoutBuilder(
      builder: (context, box) {
        // Mobile-first sales layout; desktop and tablet keep their old widgets.
        // A low screen (zoomed in, or a phone on its side) uses it too: there
        // the whole page scrolls, so the products can always be reached.
        if (_useMobile(box.maxWidth < 600 ||
            _heightWithoutKeyboard(context, box) < _shortSalesHeight)) {
          return VlxdMobileSalesView();
        }
        final catalogue = Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Column(
                children: [
                  TextFormField(
                    initialValue: c.query,
                    decoration: const InputDecoration(
                      hintText: 'Tìm tên hoặc mã sản phẩm',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) {
                      c.query = v;
                      c.update();
                    },
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: c.busy ? null : () => editProduct(context),
                        icon: const Icon(Icons.add),
                        label: const Text('Tạo sản phẩm'),
                      ),
                      if (c.isLive)
                        OutlinedButton.icon(
                          key: const ValueKey('restore-local-cart-draft'),
                          onPressed:
                              c.busy || c.cart.isNotEmpty || c.cartEditingLocked
                              ? null
                              : () => attempt(() async {
                                  final restored = await c.restoreLocalDraft();
                                  if (!restored) {
                                    throw StateError(
                                      'Không có giỏ nháp phù hợp để khôi phục. '
                                      'Đơn đã gửi hoặc đã lưu nằm trong Giao dịch chưa đồng bộ.',
                                    );
                                  }
                                }),
                          icon: const Icon(Icons.restore),
                          label: const Text('Khôi phục giỏ nháp'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => scanProduct(context),
                        icon: const Icon(Icons.qr_code_scanner),
                        label: const Text('Quét / nhập mã'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('open-saved-quotes'),
                        onPressed: () => _openSavedQuotes(context),
                        icon: const Icon(Icons.request_quote_outlined),
                        label: const Text('Báo giá đã lưu'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => c.navigate(9),
                        icon: const Icon(Icons.description_outlined),
                        label: const Text('Hóa đơn đã bán'),
                      ),
                      if (c.isLive)
                        OutlinedButton.icon(
                          key: const ValueKey('open-offline-orders'),
                          onPressed: () => _openUiWorkspace(context, const OfflineOrdersPage()),
                          icon: const Icon(Icons.cloud_off_outlined),
                          label: const Text('Giao dịch chưa đồng bộ'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => _openUiWorkspace(context, const OrdersPage()),
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: const Text('Lịch sử đơn hàng'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, grid) => VlxdPagedGrid<Product>(
                  key: ValueKey('sales-${c.query}'),
                  items: c.visibleProducts,
                  pageSize: 12,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    // Compact sales cards: prioritize selecting products,
                    // while keeping management actions in a separate menu.
                    crossAxisCount: grid.maxWidth >= 930 && MediaQuery.textScalerOf(context).scale(14) <= 16
                        ? 4
                        : grid.maxWidth >= 680 * (MediaQuery.textScalerOf(context).scale(14) / 14)
                        ? 3
                        : grid.maxWidth >= 420 * (MediaQuery.textScalerOf(context).scale(14) / 14)
                        ? 2
                        : 1,
                    mainAxisExtent: (VlxdDisplayPreferences.instance.comfortableDensity ? 232.0 : 195.0)
                        + math.max(0.0, (MediaQuery.textScalerOf(context).scale(14) / 14 - 1) * 128),
                    crossAxisSpacing: 9,
                    mainAxisSpacing: 9,
                  ),
                  itemBuilder: (context, p) {
                    return panel(
                      InkWell(
                        onTap: () => confirmProduct(context, p),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: SizedBox(width: double.infinity, child: ProductPicture(p, fit: BoxFit.contain)),
                            ),
                            const SizedBox(height: 5),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    '${p.name} ${p.size}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 30,
                                  height: 30,
                                  child: PopupMenuButton<String>(
                                    key: ValueKey(
                                      'sale-product-options-${p.id}',
                                    ),
                                    tooltip: 'Quản lý sản phẩm',
                                    icon: const Icon(Icons.more_vert, size: 19),
                                    padding: EdgeInsets.zero,
                                    enabled: !c.busy,
                                    onSelected: (action) {
                                      if (action == 'edit') {
                                        editProduct(context, original: p);
                                      }
                                      if (action == 'archive') {
                                        archiveProductDialog(context, p);
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      PopupMenuItem(
                                        value: 'edit',
                                        key: ValueKey(
                                          'edit-sale-product-${p.id}',
                                        ),
                                        child: const Text('Sửa sản phẩm'),
                                      ),
                                      PopupMenuItem(
                                        value: 'archive',
                                        key: ValueKey(
                                          'delete-sale-product-${p.id}',
                                        ),
                                        child: const Text('Ngừng kinh doanh'),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${money(p.price)} / ${p.unit}',
                              style: const TextStyle(
                                color: blue,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Expanded(
                                  child: Text('${productAvailability(p)} • ${area(p.available)} ${p.unit}',
                                    maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: productAvailability(p) == 'Còn hàng' ? VlxdPalette.success : VlxdPalette.warning)),
                                ),
                                const Icon(Icons.add_circle, color: blue),
                              ],
                            ),
                          ],
                        ),
                      ),
                      padding: const EdgeInsets.all(7),
                    );
                  },
                ),
              ),
            ),
          ],
        );
        if (box.maxWidth >= 1050) {
          return Row(
            children: [
              Expanded(child: catalogue),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
                child: SizedBox(width: (box.maxWidth * .30).clamp(330.0, 470.0).toDouble(), child: const CartPanel(compact: false)),
              ),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: catalogue),
            SafeArea(
              top: false,
              child: Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${c.cart.length} mặt hàng\n${money(c.subtotal)}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () => showCartSheet(context),
                      icon: const Icon(Icons.shopping_bag_outlined),
                      label: const Text('Xem giỏ hàng'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// Ngăn thêm sản phẩm vào request đã lưu Outbox.
// Đây là kiểm tra phía giao diện; quy tắc cuối cùng vẫn phải được giữ
// tại controller khi tích hợp đường bán offline thật.
Future<void> _ensureCartRequestIsEditable(ShopController c) async {
  if (!c.isLive) return;
  if (!Get.isRegistered<OutboxRepository>()) {
    throw StateError('Chưa kết nối Outbox của cửa hàng.');
  }
  final operation = await Get.find<OutboxRepository>().getById(c.requestId);
  if (operation != null) {
    throw StateError(
      'Đơn này đã có trong Outbox (${operation.status}). '
      'Không thể thêm sản phẩm vào cùng mã giao dịch.',
    );
  }
}

Future<void> confirmProduct(
  BuildContext context,
  Product p, {
  int? suggested,
}) async {
  final c = Get.find<ShopController>();
  final qty = TextEditingController(
    text: suggested == null
        ? '1'
        : NumberFormat('0.####', 'vi').format(suggested / p.quantityStep),
  );
  final note = TextEditingController(text: p.note);
  var unit = p.packUnit;
  final existing = c.cart.any((l) => l.productId == p.id);
  await safeDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(
          existing ? 'Cộng thêm vào giỏ hàng?' : 'Thêm sản phẩm vào giỏ?',
        ),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 140,
                  width: double.infinity,
                  child: ProductPicture(p),
                ),
                const SizedBox(height: 14),
                titleText('${p.name} ${p.size}', size: 18),
                hint('${p.code} • ${money(p.price)} / ${p.unit}'),
                hint(
                  'Còn ${area(p.available)} ${p.unit}${p.hasPackConversion ? ' • ${conversionHint(p)}' : ''}',
                ),
                const SizedBox(height: 16),
                if (p.hasPackConversion)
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
                    selected: {unit},
                    onSelectionChanged: (v) {
                      final next = v.first;
                      if (next == unit) return;
                      final n = decimal(qty.text);
                      if (n.isFinite && n > 0) {
                        final oldFactor = p.factorForUnit(unit);
                        final newFactor = p.factorForUnit(next);
                        // Preserve the physical quantity when switching units.
                        qty.text = NumberFormat(
                          '0.##########',
                          'vi',
                        ).format(n * oldFactor / newFactor);
                      }
                      set(() => unit = next);
                    },
                  ),
                const SizedBox(height: 16),
                field(qty, 'Số lượng ($unit)', number: true),
                TextButton.icon(
                  onPressed: () async {
                    final calculated = await _quantityCalculator(
                      ctx,
                      product: p,
                      resultUnit: unit,
                    );
                    if (calculated != null && ctx.mounted) {
                      qty.text = calculated;
                    }
                  },
                  icon: const Icon(Icons.calculate_outlined),
                  label: const Text('Tính số lượng'),
                ),
                // Listen to the existing editor; never rewrite its value or
                // wait for submit/focus changes to show the derived amounts.
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: qty,
                  builder: (context, value, _) {
                    final n = decimal(value.text);
                    final scaled = n * (p.factorForUnit(unit));
                    if (!scaled.isFinite ||
                        scaled <= 0 ||
                        scaled.round() <= 0) {
                      return const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: Text('Nhập số lượng hợp lệ để tính tiền.'),
                      );
                    }
                    final units = scaled.round();
                    final amount = lineMoney(units, p.price);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Số lượng quy đổi: ${area(units)} ${p.unit}'),
                          Text(
                            'Thành tiền: ${money(amount)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: blue,
                            ),
                          ),
                          GetBuilder<ShopController>(
                            builder: (shop) => Text(
                              'Tổng tiền hàng dự kiến: ${money(shop.subtotal + amount)}',
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                TextField(
                  controller: note,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                    labelText: 'Lưu ý cho lần bán này (tùy chọn)',
                    hintText: 'Ghi số tấm, kích thước, cách tự ước tính…',
                    helperText: 'Bạn tự tính và nhập số lượng ở ô phía trên. Lưu ý không làm đổi số tiền.',
                    helperMaxLines: 3,
                  ),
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
              final n = decimal(qty.text);
              if (!n.isFinite || n <= 0) {
                throw ArgumentError('Nhập số lượng dương.');
              }
              // Cũng kiểm tra tại điểm ghi, không chỉ khóa nút trong giỏ.
              await _ensureCartRequestIsEditable(c);
              c.addCart(
                p,
                (n * (p.factorForUnit(unit))).round(),
                note: note.text,
                saleUnit: unit,
                saleQuantity: qty.text,
              );
              if (ctx.mounted) Navigator.pop(ctx);
            }),
            child: Text(existing ? 'Xác nhận cộng thêm' : 'Thêm vào giỏ hàng'),
          ),
        ],
      ),
    ),
  );
  qty.dispose();
  note.dispose();
}

Future<void> scanProduct(BuildContext context) async {
  final code = TextEditingController();
  final result = await safeDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Quét mã hoặc nhập mã'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: code,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Mã vạch sản phẩm'),
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
            const SizedBox(height: 10),
            hint(
              'Máy quét USB nhập như bàn phím. Đặt con trỏ vào ô trên và quét.',
            ),
            if (kIsWeb ||
                [
                  TargetPlatform.android,
                  TargetPlatform.iOS,
                  TargetPlatform.macOS,
                ].contains(defaultTargetPlatform))
              TextButton.icon(
                onPressed: () async {
                  final scanned = await Navigator.push<String>(
                    ctx,
                    MaterialPageRoute(builder: (_) => const CameraScanner()),
                  );
                  if (scanned != null && ctx.mounted) {
                    Navigator.pop(ctx, scanned);
                  }
                },
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Quét bằng camera'),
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
          onPressed: () => Navigator.pop(ctx, code.text.trim()),
          child: const Text('Tìm sản phẩm'),
        ),
      ],
    ),
  );
  code.dispose();
  if (result == null || !context.mounted) return;
  final matches = Get.find<ShopController>().data.products.where(
    (p) => p.active && p.code.toLowerCase() == result.toLowerCase(),
  );
  if (matches.isEmpty) {
    await attempt(
      () async => throw StateError(
        'Không tìm thấy mã "$result". Hãy quét lại hoặc tìm thủ công.',
      ),
    );
    return;
  }
  await confirmProduct(context, matches.first);
}

class CameraScanner extends StatefulWidget {
  const CameraScanner({super.key});
  @override
  State<CameraScanner> createState() => _CameraScannerState();
}

class _CameraScannerState extends State<CameraScanner> {
  final controller = MobileScannerController();
  bool returned = false;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Đưa mã vạch vào camera')),
    body: MobileScanner(
      controller: controller,
      errorBuilder: (ctx, error) => const EmptyState(
        'Không mở được camera',
        'Cho phép camera hoặc quay lại nhập mã bằng tay. Trên web cần HTTPS hoặc localhost.',
        Icons.no_photography_outlined,
      ),
      onDetect: (capture) {
        final value = capture.barcodes.firstOrNull?.rawValue;
        if (!returned && value != null) {
          returned = true;
          Navigator.pop(context, value);
        }
      },
    ),
  );
}

Future<String?> _findCartCustomer(BuildContext context, ShopController shop) {
  var query = '';
  return safeDialog<String>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) {
        final needle = ProductDiscovery.normalize(query);
        final results = shop.data.customers.where((row) =>
          row['active'] != false &&
          ProductDiscovery.normalize('${row['name'] ?? ''} ${row['phone'] ?? ''}').contains(needle),
        ).toList();
        final showGuest = needle.isEmpty;
        return AlertDialog(
          title: const Text('Chọn khách hàng'),
          content: SizedBox(
            width: 440,
            height: math.min(320.0, MediaQuery.sizeOf(context).height * .48),
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  onChanged: (v) => update(() => query = v),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Tên / số điện thoại',
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: results.isEmpty && !showGuest
                      ? const Center(child: Text('Không tìm thấy khách hàng'))
                      : ListView.builder(
                          itemCount: results.length + (showGuest ? 1 : 0),
                          itemBuilder: (_, i) {
                            if (showGuest && i == 0) {
                              return ListTile(
                                dense: true,
                                leading: const Icon(Icons.person_outline),
                                title: const Text('Khách lẻ'),
                                onTap: () => Navigator.pop(dialog, ''),
                              );
                            }
                            final row = results[i - (showGuest ? 1 : 0)];
                            return ListTile(
                              dense: true,
                              title: Text('${row['name']}'),
                              subtitle: Text('${row['phone'] ?? ''} • ${row['address'] ?? ''}'),
                              onTap: () => Navigator.pop(dialog, row['id'] as String),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Đóng')),
          ],
        );
      },
    ),
  );
}

class CartPanel extends StatefulWidget {
  final bool compact;
  const CartPanel({required this.compact, super.key});
  @override
  State<CartPanel> createState() => _CartPanelState();
}

enum _PaymentMode { full, partial, debt }

class _CartPanelState extends State<CartPanel> {
  _PaymentMode paymentMode = _PaymentMode.full;
  String paymentChannel = 'unknown';
  final paid = TextEditingController(),
      shipping = TextEditingController(text: '0'),
      discountInput = TextEditingController(),
      reason = TextEditingController();
  String customerId = '';
  bool hold = false;
  bool showDiscount = false;
  bool restoringForm = false;
  int? _seenDraftFormRevision;

  // Cache one Outbox check per requestId, rather than launching a new
  // database read whenever the cart widget rebuilds.
  String? _checkedRequestId;
  int _checkedStamp = 0;
  Future<String?>? _outboxStatusFuture;

  Future<String?> _readOutboxStatus(String id) async {
    if (!Get.isRegistered<OutboxRepository>()) {
      throw StateError('Chưa kết nối Outbox của cửa hàng.');
    }
    final operation = await Get.find<OutboxRepository>().getById(id);
    return operation?.status;
  }

  Future<String?> _statusFor(ShopController c) {
    if (_checkedRequestId != c.requestId ||
        _checkedStamp != c.outboxStamp ||
        _outboxStatusFuture == null) {
      _checkedRequestId = c.requestId;
      _checkedStamp = c.outboxStamp;
      _outboxStatusFuture = _readOutboxStatus(c.requestId);
    }
    return _outboxStatusFuture!;
  }

  void _refreshOutboxStatus(ShopController c) {
    setState(() {
      _checkedRequestId = c.requestId;
      _outboxStatusFuture = _readOutboxStatus(c.requestId);
    });
  }

  @override
  void initState() {
    super.initState();
    shipping.addListener(refresh);
    paid.addListener(refresh);
    discountInput.addListener(refresh);
    discountInput.addListener(_saveFormDraft);
    paid.addListener(_saveFormDraft);
    shipping.addListener(_saveFormDraft);
    reason.addListener(refresh);
    reason.addListener(_saveFormDraft);
  }

  void _saveFormDraft({bool customerSelection = false}) {
    if (restoringForm) return;
    if (!Get.isRegistered<ShopController>()) return;
    final shop = Get.find<ShopController>();
    if (shop.cartEditingLocked || (shop.cart.isEmpty && !customerSelection)) return;
    shop.updateDraftForm(
      customerId: customerId,
      shippingText: shipping.text,
      paidText: paid.text,
      discountText: showDiscount ? discountInput.text : '',
      hold: hold,
      negativeReason: reason.text,
    );
  }

  void refresh() {
    if (mounted && !restoringForm) setState(() {});
  }

  ({int ship, int discount, int total, int paid}) _saleAmounts(int subtotal) {
    final ship = shipping.text.trim().isEmpty ? 0 : (parseWholeVnd(shipping.text) ?? -1);
    final discount = showDiscount && discountInput.text.trim().isNotEmpty
        ? (parseWholeVnd(discountInput.text) ?? -1)
        : 0;
    if (ship < 0 || discount < 0 || discount > subtotal) {
      throw ArgumentError('Kiểm tra phí giao hàng và số tiền giảm giá.');
    }
    if (ship > maxCheckoutTotal - (subtotal - discount)) {
      throw ArgumentError('Tổng đơn vượt giới hạn.');
    }
    final total = subtotal - discount + ship;
    if (paymentMode == _PaymentMode.partial && paid.text.trim().isEmpty) {
      throw ArgumentError('Nhập số tiền thu hoặc chọn Thanh toán đủ / Ghi nợ.');
    }
    final received = switch (paymentMode) {
      _PaymentMode.full => total,
      _PaymentMode.debt => 0,
      _PaymentMode.partial => parseWholeVnd(paid.text) ?? -1,
    };
    if (received < 0 || received > total) {
      throw ArgumentError('Tiền đã thu phải từ 0 đến tổng thanh toán.');
    }
    if (paymentMode == _PaymentMode.partial &&
        (received == 0 || received == total)) {
      throw ArgumentError(
        'Thanh toán một phần phải lớn hơn 0 và nhỏ hơn tổng tiền. '
        'Chọn Thanh toán đủ hoặc Ghi nợ nếu phù hợp.',
      );
    }
    return (ship: ship, discount: discount, total: total, paid: received);
  }

  String _saleSummary(
    ({int ship, int discount, int total, int paid}) amounts,
  ) =>
      'Tổng ${money(amounts.total)} (gồm phí giao hàng ${money(amounts.ship)})\n'
      '${amounts.discount > 0 ? 'Giảm giá: ${money(amounts.discount)}\n' : ''}'
      'Thu ${money(amounts.paid)}\n'
      '${amounts.paid > 0 ? 'Phương thức: ${paymentChannel == 'cash'
                ? 'Tiền mặt'
                : paymentChannel == 'bank'
                ? 'Chuyển khoản'
                : 'Chưa phân loại'}\n' : ''}'
      'Còn phải thu: ${money(amounts.total - amounts.paid)}';

  // Compare the reviewed lines, prices and form fields even when totals match.
  List<Object?> _checkoutSnapshot(ShopController shop) => [
    shop.requestId,
    shop.data.adminEpoch,
    (shop.actor?.id, shop.actor?.role),
    (customerId, shipping.text, discountInput.text, showDiscount),
    (paid.text, paymentMode, paymentChannel, hold, reason.text),
    for (final line in shop.cart)
      (
        line,
        shop.data.product(line.productId).price,
        shop.data.product(line.productId).ratio,
        shop.data.product(line.productId).available,
      ),
  ];

  void _checkReview(ShopController shop, List<Object?> reviewed) {
    if (!listEquals(reviewed, _checkoutSnapshot(shop))) {
      throw StateError('Giỏ hoặc thông tin đơn đã đổi. Xác nhận lại.');
    }
  }

  @override
  void dispose() {
    paid.removeListener(_saveFormDraft);
    shipping.removeListener(_saveFormDraft);
    reason.removeListener(_saveFormDraft);
    paid.dispose();
    shipping.dispose();
    discountInput.dispose();
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      GetBuilder<ShopController>(builder: (c) => _buildCart(context, c));

  Widget _buildCart(BuildContext context, ShopController c) {
    if (_seenDraftFormRevision != c.draftFormRevision) {
      // Phục hồi cả trường đang nhập sau khi controller khôi phục nháp.
      // Ghi trực tiếp vào controller text (không gọi setState trong build).
      _seenDraftFormRevision = c.draftFormRevision;
      customerId = c.draftCustomerId;
      hold = c.draftHold;
      restoringForm = true;
      try {
        shipping.text = c.draftShippingText;
        paid.text = c.draftPaidText;
        paymentChannel = 'unknown';
        paymentMode = paid.text.trim().isEmpty
            ? _PaymentMode.full
            : whole(paid.text) == 0
            ? _PaymentMode.debt
            : _PaymentMode.partial;
        reason.text = c.draftNegativeReason;
        discountInput.text = c.draftDiscountText;
        showDiscount = discountInput.text.isNotEmpty;
      } finally {
        restoringForm = false;
      }
    }
    if (!c.isLive) return _buildCartBody(context, c, false);

    return FutureBuilder<String?>(
      future: _statusFor(c),
      builder: (context, snapshot) {
        // Khóa cả khi đang đọc và khi đọc thất bại (fail closed).
        final locked =
            snapshot.connectionState != ConnectionState.done ||
            snapshot.hasError ||
            snapshot.data != null;
        // Controller may have locked the request while the cached DB read
        // still says null. Never enable editing during that interval.
        return _buildCartBody(context, c, locked || c.cartEditingLocked);
      },
    );
  }

  Widget _compactReference(String value, {IconData? icon, String? description}) =>
      Tooltip(
        message: description == null ? value : '$description: $value',
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: VlxdPalette.secondary),
              const SizedBox(width: 4),
            ],
            Expanded(child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: VlxdPalette.secondary),
            )),
          ],
        ),
      );

  Widget _buildCartBody(BuildContext context, ShopController c, bool locked) {
    final shortage = c.data.shortages(c.cart);
    final exceeds = shortage.isNotEmpty;
    final shortageText = c.data.shortageLines(shortage).join('\n');
    final canSellShort = !hold && c.actor?.canAccess == true;
    // A reason left in the hidden field is not recorded on a stocked sale.
    final shortReason = exceeds ? reason.text.trim() : '';
    final shippingValue = shipping.text.trim().isEmpty
        ? 0
        : (parseWholeVnd(shipping.text) ?? -1);
    final ship = math.max(0, shippingValue);
    final enteredDiscount = showDiscount && discountInput.text.trim().isNotEmpty
        ? (parseWholeVnd(discountInput.text) ?? -1)
        : 0;
    final invalidDiscount = enteredDiscount < 0 || enteredDiscount > c.subtotal;
    final discounted = c.subtotal - (invalidDiscount ? 0 : enteredDiscount);
    final invalidShipping = shippingValue < 0 || ship > maxCheckoutTotal - discounted;
    final total = discounted + (invalidShipping ? 0 : ship);
    final received = switch (paymentMode) {
      _PaymentMode.full => total,
      _PaymentMode.debt => 0,
      _PaymentMode.partial => paid.text.trim().isEmpty ? 0 : (parseWholeVnd(paid.text) ?? -1),
    };
    final invalidReceived = received < 0 || received > total;
    final invalidPartial =
        paymentMode == _PaymentMode.partial &&
        (paid.text.trim().isEmpty || received <= 0 || received >= total);
    final needsCustomer =
        customerId.isEmpty && (hold || (!invalidReceived && received < total));
    final children = <Widget>[
      Row(
        children: [
          const Icon(Icons.shopping_cart_outlined, color: blue, size: 21),
          const SizedBox(width: 7),
          Expanded(child: titleText('Đơn hàng mới', size: 19)),
          if (widget.compact)
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        key: ValueKey(customerId),
        initialValue: customerId,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Khách hàng'),
        items: [
          const DropdownMenuItem(
            value: '',
            child: Text('Khách lẻ • thanh toán đủ'),
          ),
          ...c.data.customers
              .where((p) => p['active'] != false || p['id'] == customerId)
              .map(
                (p) => DropdownMenuItem<String>(
                  value: p['id'],
                  child: Text('${p['name']}', overflow: TextOverflow.ellipsis),
                ),
              ),
        ],
        onChanged: locked
            ? null
            : (v) {
                setState(() => customerId = v!);
                _saveFormDraft(customerSelection: true);
              },
      ),
      if (widget.compact && (customerId.isNotEmpty || c.actor != null))
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: Row(
            children: [
              if (customerId.isNotEmpty)
                Expanded(child: _compactReference(
                  readableDocumentCode('KH', customerId),
                )),
              if (customerId.isNotEmpty && c.actor != null)
                const SizedBox(width: 8),
              if (c.actor != null)
                Expanded(child: _compactReference(
                  readableActorCode(c.actor!.id),
                  icon: Icons.person_outline,
                  description: 'Người thao tác',
                )),
            ],
          ),
        )
      else
        const SizedBox(height: 8),
      Wrap(
        alignment: WrapAlignment.start,
        spacing: 6,
        runSpacing: 4,
        children: [
        OutlinedButton.icon(
          onPressed: c.busy || locked
              ? null
              : () async {
                  final id = await editCustomer(context);
                  if (id != null && mounted) {
                    setState(() => customerId = id);
                    _saveFormDraft(customerSelection: true);
                  }
                },
          icon: const Icon(Icons.person_add_alt_1_outlined, size: 20),
          label: const Text('Thêm khách hàng mới'),
        ),
        OutlinedButton.icon(
          onPressed: c.busy || locked ? null : () async {
            final id = await _findCartCustomer(context, c);
            if (id != null && mounted && !c.busy && !c.cartEditingLocked &&
                (id.isEmpty || c.data.customers.any((row) => row['id'] == id && row['active'] != false))) {
              setState(() => customerId = id);
              _saveFormDraft(customerSelection: true);
            }
          },
          icon: const Icon(Icons.person_search_outlined, size: 20),
          label: const Text('Tìm khách'),
        ),
        ],
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: PopupMenuButton<String>(
          key: const ValueKey('export-cart-quote'),
          tooltip: 'Lưu hoặc xuất giá tham khảo từ giỏ; chưa bán hàng',
          enabled: !c.busy && !locked && c.cart.isNotEmpty && !invalidDiscount && !invalidShipping,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.request_quote_outlined, size: 18, color: c.cart.isEmpty || locked || invalidDiscount || invalidShipping ? Colors.grey : blue),
                const SizedBox(width: 7),
                Flexible(child: Text('Lập báo giá từ giỏ', style: TextStyle(color: c.cart.isEmpty || locked || invalidDiscount || invalidShipping ? Colors.grey : blue, fontWeight: FontWeight.w600))),
                const Icon(Icons.expand_more, size: 18),
              ],
            ),
          ),
          onSelected: (action) => attempt(() async {
            final snapshot = _quoteFromCart(
              c,
              customerId,
              ship,
              enteredDiscount,
            );
            if (action == 'excel') {
              await _exportSavedQuote(snapshot);
              return;
            }
            await _saveNewQuote(c, snapshot);
          }),
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'excel',
              enabled:
                  !locked &&
                  c.cart.isNotEmpty &&
                  !invalidDiscount &&
                  !invalidShipping,
              child: const Text('Xuất báo giá Excel'),
            ),
            if (c.actor?.canAdmin == true)
              PopupMenuItem(
                value: 'save',
                enabled:
                    !locked &&
                    c.cart.isNotEmpty &&
                    !invalidDiscount &&
                    !invalidShipping,
                child: const Text('Lưu báo giá'),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      const Divider(height: 14),
      if (c.cart.isEmpty)
        const EmptyState(
          'Giỏ hàng trống',
          'Chọn hoặc quét mã gạch để bắt đầu.',
          Icons.shopping_bag_outlined,
        ),
      ...c.cart.map((l) {
        final p = c.data.product(l.productId);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (widget.compact) ...[
                    SizedBox(width: 48, height: 48, child: ProductPicture(p, fit: BoxFit.contain)),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${p.name} ${p.size}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if (widget.compact)
                          Tooltip(
                            message: '${p.code} · ${money(p.price)}/${p.unit}',
                            child: Text(
                              '${p.code} · ${money(p.price)}/${p.unit}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: VlxdPalette.secondary),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Bỏ khỏi giỏ',
                    onPressed: c.busy || locked
                        ? null
                        : () {
                            c.cart.remove(l);
                            c.update();
                          },
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
              hint(
                p.isSecondaryUnit(
                      l.saleUnit.isEmpty ? p.packUnit : l.saleUnit,
                    )
                    ? '${NumberFormat('0.####', 'vi').format(l.area / p.ratio)} ${p.secondaryUnit} • ${area(l.area)} ${p.unit}'
                    : '${area(l.area)} ${p.unit}',
              ),
              _saleCostWarning(p.price, latestRecordedLotCost(p)),
              if (l.note.isNotEmpty)
                Text(
                  'Lưu ý: ${l.note}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF657993),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      money(lineMoney(l.area, p.price)),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: blue,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip:
                        'Bớt một ${l.saleUnit.isEmpty ? p.packUnit : l.saleUnit}',
                    onPressed: c.busy || locked
                        ? null
                        : () {
                            final i = c.cart.indexOf(l);
                            final step =
                                p.isSecondaryUnit(
                                  l.saleUnit.isEmpty
                                      ? p.packUnit
                                      : l.saleUnit,
                                )
                                ? p.ratio
                                : productUnitScale;
                            if (l.area <= step) {
                              c.cart.removeAt(i);
                            } else {
                              c.cart[i] = CartLine(
                                p.id,
                                l.area - step,
                                note: l.note,
                                saleUnit: l.saleUnit,
                                saleQuantity: l.saleQuantity == null
                                    ? null
                                    : addSaleQuantities(
                                        l.saleQuantity!,
                                        '1',
                                        subtract: true,
                                      ),
                              );
                            }
                            c.update();
                          },
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  IconButton(
                    tooltip:
                        'Thêm một ${l.saleUnit.isEmpty ? p.packUnit : l.saleUnit}',
                    onPressed: c.busy || locked
                        ? null
                        : () => c.addCart(
                            p,
                            p.isSecondaryUnit(
                                  l.saleUnit.isEmpty
                                      ? p.packUnit
                                      : l.saleUnit,
                                )
                                ? p.ratio
                                : productUnitScale,
                            note: '',
                            saleUnit: l.saleUnit,
                            saleQuantity: '1',
                          ),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              const Divider(height: 1),
            ],
          ),
        );
      }),
      field(
        shipping,
        'Phí giao hàng (đ)',
        moneyInput: true,
        strictMoney: true,
        enabled: !locked,
      ),
      if (invalidShipping)
        const Text(
          'Phí giao hàng không hợp lệ.',
          style: TextStyle(color: Colors.red),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: locked || c.cart.isEmpty
              ? null
              : () {
                  setState(() => showDiscount = !showDiscount);
                  if (!showDiscount) discountInput.clear();
                  _saveFormDraft();
                },
          icon: Icon(showDiscount ? Icons.close : Icons.discount_outlined),
          label: Text(showDiscount ? 'Bỏ giảm giá' : 'Giảm giá'),
        ),
      ),
      if (showDiscount) ...[
        field(
          discountInput,
          'Số tiền giảm giá (đ)',
          moneyInput: true,
          strictMoney: true,
          enabled: !locked,
        ),
        if (invalidDiscount)
          const Text(
            'Nhập giảm giá từ 0 đến tiền hàng.',
            style: TextStyle(color: Colors.red),
          ),
      ],
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(color: const Color(0xFFE5F0FF), borderRadius: BorderRadius.circular(9)),
        child: Row(
        children: [
          const Expanded(child: Text('Tổng thanh toán', style: TextStyle(fontWeight: FontWeight.w700))),
          Flexible(
            child: Text(
              invalidDiscount || invalidShipping ? '—' : money(total),
              style: const TextStyle(
                color: blue,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      ),
      const SizedBox(height: 10),
      const Text(
        'Cách thanh toán',
        style: TextStyle(fontWeight: FontWeight.w700, color: ink),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final mode in _PaymentMode.values)
            ChoiceChip(
              key: ValueKey('payment-${mode.name}'),
              label: Text(switch (mode) {
                _PaymentMode.full => 'Thanh toán đủ',
                _PaymentMode.partial => 'Một phần',
                _PaymentMode.debt => 'Ghi nợ',
              }),
              selected: paymentMode == mode,
              onSelected: locked
                  ? null
                  : (_) {
                      setState(() {
                        paymentMode = mode;
                        if (mode == _PaymentMode.full) {
                          paid.clear();
                        } else if (mode == _PaymentMode.debt) {
                          paid.text = '0';
                        } else if (paid.text.trim().isEmpty ||
                            whole(paid.text) == 0) {
                          paid.clear();
                        }
                      });
                      _saveFormDraft();
                    },
            ),
        ],
      ),
      if (paymentMode != _PaymentMode.debt) ...[
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          key: ValueKey('payment-channel-$paymentChannel'),
          initialValue: paymentChannel,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Phương thức thu'),
          items: const [
            DropdownMenuItem(
              value: 'unknown',
              child: Text('Chưa phân loại'),
            ),
            DropdownMenuItem(value: 'cash', child: Text('Tiền mặt')),
            DropdownMenuItem(value: 'bank', child: Text('Chuyển khoản')),
          ],
          onChanged: locked
              ? null
              : (value) {
                  if (value != null) setState(() => paymentChannel = value);
                },
        ),
      ],
      if (paymentMode == _PaymentMode.partial) ...[
        const SizedBox(height: 8),
        field(
          paid,
          'Số tiền thu lần này (đ)',
          moneyInput: true,
          strictMoney: true,
          enabled: !locked,
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final amount in [100000, 500000, 1000000])
              if (amount < total)
                ActionChip(
                  label: Text(money(amount)),
                  onPressed: locked ? null : () => paid.text = '$amount',
                ),
            if (total > 1)
              ActionChip(
                key: const ValueKey('payment-quick-30-percent'),
                label: const Text('Thu 30%'),
                onPressed: locked
                    ? null
                    : () => paid.text =
                          '${(total * 3 / 10).round().clamp(1, total - 1)}',
              ),
            if (total > 1)
              ActionChip(
                key: const ValueKey('payment-quick-half'),
                label: const Text('50%'),
                onPressed: locked
                    ? null
                    : () => paid.text =
                          '${((total + 1) ~/ 2).clamp(1, total - 1)}',
              ),
            ActionChip(
              key: const ValueKey('payment-quick-full'),
              label: const Text('Trả đủ'),
              onPressed: locked
                  ? null
                  : () {
                      setState(() {
                        paymentMode = _PaymentMode.full;
                        paid.clear();
                      });
                      _saveFormDraft();
                    },
            ),
          ],
        ),
      ] else if (paymentMode == _PaymentMode.debt) ...[
        const SizedBox(height: 6),
        hint('Không thu tiền trong lần bán này.'),
      ],
      if (invalidReceived || invalidPartial)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            invalidReceived
                ? 'Số tiền thu không hợp lệ.'
                : 'Một phần phải lớn hơn 0 và nhỏ hơn tổng đơn.',
            style: const TextStyle(color: Colors.red),
          ),
        ),
      if (!invalidShipping && !invalidDiscount && !invalidReceived)
        Container(
          key: const ValueKey('payment-summary'),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          margin: const EdgeInsets.only(top: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFF2F6FC),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Đã thu lần này')),
                  Text(
                    money(received),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Còn phải thu: ${money(total - received)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      if (needsCustomer)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Chọn khách hàng trước khi ghi nợ hoặc giữ hàng.',
            style: TextStyle(color: Color(0xFFAD5700)),
          ),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Giữ hàng / đặt cọc'),
        value: hold,
        onChanged: locked
            ? null
            : (v) {
                setState(() => hold = v);
                _saveFormDraft();
              },
      ),
      if (exceeds) ...[
        badge(
          hold ? 'Vượt tồn. Không thể giữ hàng.' : 'Không đủ tồn kho',
          warning: true,
        ),
        const SizedBox(height: 6),
        Text(shortageText, key: const ValueKey('stock-shortage')),
        const SizedBox(height: 12),
        if (canSellShort)
          field(
            reason,
            'Lý do bán vượt tồn',
            helperText: 'Bắt buộc, ít nhất 5 ký tự.',
            enabled: !locked,
          ),
      ],
      const SizedBox(height: 8),
      // For real accounts, show Outbox status before attempting a sale.
      // Demo keeps the original checkout button behavior.
      FutureBuilder<String?>(
        future: c.isLive ? _statusFor(c) : null,
        builder: (context, snapshot) {
          final checking =
              c.isLive && snapshot.connectionState != ConnectionState.done;
          final checkFailed = c.isLive && snapshot.hasError;
          final status = snapshot.data;
          final alreadyQueued = c.isLive && status != null;
          final blocked =
              locked ||
              c.busy ||
              c.cart.isEmpty ||
              checking ||
              checkFailed ||
              alreadyQueued ||
              invalidShipping ||
              invalidDiscount ||
              invalidReceived ||
              invalidPartial ||
              needsCustomer ||
              (exceeds && (!canSellShort || shortReason.length < 5));

          String? message;
          if (checking) {
            message = 'Đang kiểm tra hóa đơn trên máy...';
          } else if (checkFailed) {
            message =
                'Không kiểm tra được Outbox. '
                'Tạm khóa Chốt đơn để bảo vệ dữ liệu.';
          } else if (alreadyQueued) {
            message = switch (status) {
              'pending' =>
                'Đã lưu trên máy • Chờ đồng bộ Firebase. '
                    'Chưa phải hóa đơn đã chốt.',
              'syncing' => 'Đơn đang đồng bộ. Không chốt lại.',
              'failed' =>
                'Chưa xác minh được đơn này trên Firebase, có thể đã lưu. '
                    'Không bán lại đơn này; kiểm tra trong Giao dịch chưa đồng bộ.',
              'synced' =>
                'Đơn đã được đồng bộ. '
                    'Không chốt lại mã giao dịch này.',
              _ =>
                'Đơn đã có trong Outbox ($status). '
                    'Cần kiểm tra trước khi thao tác.',
            };
          }

          Future<void> saveOffline(int subtotal, String requestId,
              ({int ship, int discount, int total, int paid}) amounts,
              {OfflineCheckoutCommand? expectedCommand}) async {
            // This controller method atomically guards cart
            // edits while the Outbox write is in progress.
            // Never call SyncRuntime.drain() from this UI.
            // Snapshot for the temporary paper slip before the
            // cart can change. This is NOT a server invoice.
            final temporarySlip = <String, dynamic>{
              'id': 'TAM-$requestId',
              'status': 'Chờ đồng bộ',
              'customerId': customerId,
              ...{
                for (final customer in c.data.customers.where(
                  (entry) => entry['id'] == customerId,
                )) ...{
                  'customerName': customer['name'],
                  'customerPhone': customer['phone'],
                  'customerAddress': customer['address'],
                },
              },
              'at': DateTime.now().toUtc().toIso8601String(),
              'lines': [
                for (final line in c.cart)
                  <String, dynamic>{
                    'productId': line.productId,
                    'name': c.data
                        .product(line.productId)
                        .name,
                    'code': c.data
                        .product(line.productId)
                        .code,
                    'unit': c.data
                        .product(line.productId)
                        .unit,
                    'ratio': c.data
                        .product(line.productId)
                        .ratio,
                    if (line.saleUnit.isNotEmpty)
                      'saleUnit': line.saleUnit,
                    if (line.saleQuantity != null) ...{
                      'saleQuantity': line.saleQuantity,
                      'salePrice': salePriceSnapshot(
                        c.data.product(line.productId).price,
                        c.data
                            .product(line.productId)
                            .factorForUnit(line.saleUnit),
                      ),
                    },
                    'area': line.area,
                    'price': c.data
                        .product(line.productId)
                        .price,
                    'amount': lineMoney(
                      line.area,
                      c.data.product(line.productId).price,
                    ),
                    'note': line.note,
                  },
              ],
              'subtotal': subtotal - amounts.discount,
              'discount': amounts.discount,
              'ship': amounts.ship,
              'total':
                  subtotal - amounts.discount + amounts.ship,
            };
            // Match checkout's per-product rounding and last-line
            // remainder without creating a business transaction.
            final remainingQuantity = <String, int>{};
            for (final line in c.cart) {
              remainingQuantity.update(
                line.productId,
                (value) => value + line.area,
                ifAbsent: () => line.area,
              );
            }
            final remainingMoney = <String, int>{
              for (final entry in remainingQuantity.entries)
                entry.key: lineMoney(
                  entry.value,
                  c.data.product(entry.key).price,
                ),
            };
            for (final row
                in temporarySlip['lines'] as List) {
              final id = row['productId'] as String;
              final quantity = row['area'] as int;
              row['amount'] =
                  remainingQuantity[id] == quantity
                  ? remainingMoney[id]!
                  : math.min(
                      remainingMoney[id]!,
                      row['amount'] as int,
                    );
              remainingQuantity[id] =
                  remainingQuantity[id]! - quantity;
              remainingMoney[id] =
                  remainingMoney[id]! -
                  (row['amount'] as int);
            }
            final temporaryCustomer = invoiceCustomer(
              c.data,
              temporarySlip,
            );
            await c.queueOfflineCheckout(
              outbox: Get.find<OutboxRepository>(),
              customerId: customerId,
              paid: amounts.paid,
              paymentMethod:
                  amounts.paid > 0 &&
                      paymentChannel != 'unknown'
                  ? paymentChannel
                  : null,
              ship: amounts.ship,
              discount: amounts.discount,
              hold: hold,
              negativeReason: shortReason,
              expectedCommand: expectedCommand,
            );
            if (mounted) _refreshOutboxStatus(c);
            if (Get.isRegistered<AutoSyncCoordinator>()) {
              Get.find<AutoSyncCoordinator>()
                  .checkNow()
                  .ignore();
            }
            if (context.mounted) {
              await showCheckoutResult(
                context,
                temporarySlip,
                customerName: temporaryCustomer,
                provisional: true,
              );
            }

          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (message != null) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          message,
                          style: const TextStyle(
                            color: Color(0xFF657993),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (c.isLive)
                        IconButton(
                          tooltip: 'Kiểm tra lại trạng thái Outbox',
                          onPressed: () => _refreshOutboxStatus(c),
                          icon: const Icon(Icons.refresh),
                        ),
                    ],
                  ),
                ),
              ],
              if (alreadyQueued && !checking && !checkFailed) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('new-cart-after-offline-save'),
                  onPressed: c.busy
                      ? null
                      : () => attempt(() async {
                          final accepted = await confirm(
                            context,
                            'Tạo đơn mới?',
                            'Đơn trước đã lưu trên máy và vẫn nằm '
                                'trong danh sách Giao dịch chưa đồng bộ. '
                                'Tạo giỏ mới không có nghĩa là đơn cũ '
                                'đã được Firebase xác nhận hay đã bị hủy.\n'
                                'Giỏ hiện tại sẽ được làm trống để bán '
                                'cho khách tiếp theo.',
                          );
                          if (!accepted || !context.mounted) return;
                          await c.startNewCartAfterOfflineSave(
                            outbox: Get.find<OutboxRepository>(),
                          );
                          if (!mounted) return;
                          paid.clear();
                          paymentMode = _PaymentMode.full;
                          paymentChannel = 'unknown';
                          shipping.text = '0';
                          discountInput.clear();
                          reason.clear();
                          setState(() {
                            customerId = '';
                            hold = false;
                            showDiscount = false;
                            _checkedRequestId = null;
                            _outboxStatusFuture = null;
                          });
                        }),
                  icon: const Icon(Icons.add_shopping_cart_outlined),
                  label: const Text('Tạo đơn mới'),
                ),
                const SizedBox(height: 6),
                hint('Đơn cũ vẫn lưu trên máy trong Giao dịch chưa đồng bộ.'),
              ],
              // The warning and the field may be scrolled out of this panel.
              if (message == null &&
                  exceeds &&
                  canSellShort &&
                  shortReason.length < 5)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    'Không đủ tồn kho. Nhập lý do để chốt.',
                    key: const ValueKey('short-reason-needed'),
                    style: const TextStyle(
                      color: Color(0xFF985B05),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              FilledButton.icon(
                onPressed: blocked
                    ? null
                    : () => attempt(() async {
                        final subtotal = c.subtotal;
                        final requestId = c.requestId;
                        final amounts = _saleAmounts(subtotal);
                        final reviewed = _checkoutSnapshot(c);
                        if (!await confirm(
                          context,
                          exceeds
                              ? 'Không đủ tồn kho. Bạn có muốn tiếp tục bán?'
                              : hold
                              ? 'Xác nhận giữ hàng?'
                              : 'Xác nhận chốt đơn?',
                          exceeds
                              ? '$shortageText\nLý do: $shortReason\n\n'
                                    '${_saleSummary(amounts)}'
                              : _saleSummary(amounts),
                        )) {
                          return;
                        }
                        if (!context.mounted) return;
                        _checkReview(c, reviewed);
                        if (c.isLive && c.showingOfflineSnapshot) {
                          await saveOffline(subtotal, requestId, amounts);
                          return;
                        }
                        OfflineCheckoutCommand? captured;
                        if (c.isLive) {
                          try {
                            captured = c.prepareOfflineCheckout(
                              customerId: customerId, paid: amounts.paid,
                              paymentMethod: amounts.paid > 0 && paymentChannel != 'unknown' ? paymentChannel : null,
                              ship: amounts.ship, discount: amounts.discount, hold: hold,
                              negativeReason: shortReason,
                            );
                          } catch (_) {
                            // Do not block an online checkout that is not eligible offline.
                          }
                        }
                        final Json order;
                        try {
                        // Checkout performs its own Outbox check again.
                        order = await c.checkout(
                          customerId: customerId,
                          paid: amounts.paid,
                          paymentMethod:
                              amounts.paid > 0 &&
                                  paymentChannel != 'unknown'
                              ? paymentChannel
                              : null,
                          ship: amounts.ship,
                          discount: amounts.discount,
                          hold: hold,
                          negativeReason: shortReason,
                        );
                        } on FirebaseException catch (error) {
                          if (captured == null ||
                              !['unavailable', 'deadline-exceeded'].contains(error.code) ||
                              c.requestId != requestId || c.actor?.id != captured.actorId ||
                              !context.mounted) {
                            rethrow;
                          }
                          _checkReview(c, reviewed);
                          await saveOffline(subtotal, requestId, amounts, expectedCommand: captured);
                          return;
                        }
                        if (!mounted) return;
                        paid.clear();
                        paymentMode = _PaymentMode.full;
                        paymentChannel = 'unknown';
                        shipping.text = '0';
                        discountInput.clear();
                        setState(() => showDiscount = false);
                        reason.clear();
                        if (context.mounted) {
                          // Keep the order-details dialog visible for existing
                          // flows and tests; offer printing within that dialog.
                          await showOrder(
                            context,
                            order,
                            offerPrint: order['status'] == 'Đã bán',
                          );
                        }
                      }),
                icon: const Icon(Icons.check_circle_outline),
                label: Text(
                  hold
                      ? 'Xác nhận giữ đơn'
                      : c.isLive
                      ? 'Chốt đơn'
                      : 'Chốt đơn mẫu',
                ),
              ),
              if (c.isLive) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('save-offline-checkout'),
                  onPressed: blocked
                      ? null
                      : () => attempt(() async {
                          if (!Get.isRegistered<OutboxRepository>()) {
                            throw StateError(
                              'Chưa kết nối Outbox. Không thể lưu đơn offline.',
                            );
                          }
                          final subtotal = c.subtotal;
                          final requestId = c.requestId;
                          final amounts = _saleAmounts(subtotal);
                        final reviewed = _checkoutSnapshot(c);

                          final accepted = await confirm(
                            context,
                            exceeds
                                ? 'Không đủ tồn kho. Bạn có muốn tiếp tục bán?'
                                : 'Lưu đơn offline trên máy?',
                            '${exceeds ? '$shortageText\nLý do: $shortReason\n\n' : ''}'
                                'Đơn sẽ chỉ được lưu vào SQLite trên thiết bị này. '
                                'Chưa tạo hóa đơn Firebase, chưa trừ tồn kho trên server '
                                'cho đến khi máy chủ xác nhận. '
                                // An over-stock sale waits for a person to send it.
                                '${exceeds ? 'Khi có mạng, mở "Giao dịch chưa đồng bộ" để gửi.' : _offlineSendPromise}\n'
                                '${_saleSummary(amounts)}',
                          );
                          if (!accepted || !context.mounted) return;
                          _checkReview(c, reviewed);

                          await saveOffline(subtotal, requestId, amounts);
                        }),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Lưu đơn offline'),
                ),
                const SizedBox(height: 6),
                hint(
                  'Chỉ lưu trên thiết bị này • Chưa phải hóa đơn đã chốt. '
                  '$_offlineSendPromise',
                ),
              ],
            ],
          );
        },
      ),
    ];
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: VlxdPalette.border),
      ),
      clipBehavior: Clip.antiAlias,
      // Compact checkout forms need an exact scroll extent, including after
      // a dropdown closes or an optional field changes the form height.
      // Desktop retains its original lazy list.
      child: widget.compact
          ? SingleChildScrollView(
              key: const ValueKey('compact-cart-scroll'),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            )
          : LayoutBuilder(
              builder: (context, panelBox) {
                // The checkout actions are the last entry. Where there is room
                // they stay in view; a short panel scrolls as one list.
                if (panelBox.maxHeight < 520) {
                  return ListView(
                    padding: const EdgeInsets.all(12),
                    children: children,
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(12),
                        children: children.sublist(0, children.length - 1),
                      ),
                    ),
                    const Divider(height: 1),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: panelBox.maxHeight * .42,
                      ),
                      child: SingleChildScrollView(
                        key: const ValueKey('cart-checkout-actions'),
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [children.last],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}

// The same user-facing success layout is used for live and offline saves.
// Offline is always labelled temporary; a queued operation is NOT a sale.
Future<void> showCheckoutResult(
  BuildContext context,
  Json order, {
  required String customerName,
  bool provisional = false,
}) => safeDialog<void>(
  context: context,
  builder: (dialogContext) => checkoutResultContent(
    dialogContext,
    order,
    customerName: customerName,
    provisional: provisional,
  ),
);

Widget checkoutResultContent(
  BuildContext dialogContext,
  Json order, {
  required String customerName,
  bool provisional = false,
}) {
  final subtotal = (order['subtotal'] as num).toInt();
  final discount = (order['discount'] as num? ?? 0).toInt();
  final shipping = (order['ship'] as num? ?? 0).toInt();
  final total = (order['total'] as num).toInt();
  final lines = (order['lines'] as List).cast<Map>();
  final totalCount = lines.fold<double>(
    0,
    (accumulated, line) => accumulated + (line['area'] as num) / 10000,
  );
  final width = MediaQuery.sizeOf(dialogContext).width;
  final compact = width < 680;
  Widget labelValue(String label, String value, {Color? valueColor}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: valueColor ?? ink,
          ),
        ),
      ],
    ),
  );

  return Dialog(
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 650,
        maxHeight: MediaQuery.sizeOf(dialogContext).height * .9,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: const Color(0xFF0759BE),
              padding: const EdgeInsets.fromLTRB(20, 12, 10, 12),
              child: Row(
                children: [
                  Icon(
                    provisional ? Icons.cloud_off : Icons.check_circle_outline,
                    color: Colors.white,
                    size: 27,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      provisional
                          ? 'Đã lưu đơn offline'
                          : 'Chốt đơn thành công',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: compact ? 19 : 23,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: provisional
                          ? const Color(0xFFFFF7E8)
                          : const Color(0xFFF0F7FF),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          provisional
                              ? 'Đã lưu trên thiết bị — đang chờ đồng bộ Firebase'
                              : 'Đơn hàng đã được lưu',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          'Mã đơn: ${order['id']}',
                          style: const TextStyle(
                            color: blue,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        // Keep the exact label visible for existing widget tests.
                        InvoiceSnapshotWarning(order: order),
                        Text('Khách hàng: $customerName'),
                        if (provisional)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                              'Đây là phiếu tạm, chưa xác nhận đơn bán và chưa trừ tồn kho trên máy chủ.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF895E16),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (compact) ...[
                    labelValue('Số mặt hàng:', '${lines.length}'),
                    labelValue(
                      'Tổng số lượng:',
                      NumberFormat('0.####', 'vi').format(totalCount),
                    ),
                    const Divider(),
                  ] else
                    Row(
                      children: [
                        Expanded(
                          child: labelValue('Số mặt hàng:', '${lines.length}'),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          child: labelValue(
                            'Tổng số lượng:',
                            NumberFormat('0.####', 'vi').format(totalCount),
                          ),
                        ),
                      ],
                    ),
                  const Divider(height: 15),
                  labelValue('Tổng tiền hàng:', money(subtotal + discount)),
                  if (discount > 0)
                    labelValue(
                      'Giảm giá:',
                      '-${money(discount)}',
                      valueColor: const Color(0xFFC52931),
                    ),
                  if (shipping > 0)
                    labelValue('Phí vận chuyển:', money(shipping)),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE3EFFD),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Tổng thanh toán:',
                            style: TextStyle(
                              color: Color(0xFF074CB7),
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Text(
                          money(total),
                          style: TextStyle(
                            color: const Color(0xFF074CB7),
                            fontWeight: FontWeight.w900,
                            fontSize: compact ? 20 : 25,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 9,
                    runSpacing: 9,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        key: const ValueKey('checkout-preview-invoice'),
                        icon: const Icon(Icons.preview_outlined),
                        label: const Text('Xem trước hóa đơn'),
                        onPressed: () => _openInvoicePreview(dialogContext, order,
                          provisional: provisional,
                          demo: !Get.find<ShopController>().isLive,
                        ),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('checkout-confirm-print'),
                        icon: const Icon(Icons.print_outlined),
                        label: Text(provisional ? 'In phiếu tạm' : 'In hóa đơn'),
                        onPressed: () => _openInvoicePreview(dialogContext, order,
                          provisional: provisional,
                          demo: !Get.find<ShopController>().isLive,
                        ),
                      ),
                      FilledButton.icon(
                        key: const ValueKey('checkout-skip-print'),
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        icon: const Icon(Icons.check),
                        label: const Text('Đóng'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showOrder(
  BuildContext context,
  Json original, {
  bool offerPrint = false,
}) => safeDialog<void>(
  context: context,
  builder: (ctx) => GetBuilder<ShopController>(
    builder: (c) {
      final o = c.data.orders.firstWhere(
        (x) => x['id'] == original['id'],
        orElse: () => original,
      );
      if (offerPrint && o['status'] == 'Đã bán') {
        return checkoutResultContent(
          ctx,
          o,
          customerName: invoiceCustomer(c.data, o),
        );
      }
      return AlertDialog(
        title: Text('Đơn ${o['id']}'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                badge(o['status']),
                if (offerPrint && o['status'] == 'Đã bán') ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Chốt đơn thành công! Bạn có muốn in phiếu bán hàng không?',
                  ),
                ],
                const SizedBox(height: 12),
                Text('Khách hàng: ${invoiceCustomer(c.data, o)}'),
                Text('Ngày bán: ${day(o['soldAt'] ?? o['at'])}'),
                const SizedBox(height: 16),
                ...((o['lines'] as List).map(
                  (l) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l['name']),
                    subtitle: Text(
                      '${l['code']} • ${area(l['area'])} ${l['unit'] ?? 'm²'} × ${money(l['price'])}/${l['unit'] ?? 'm²'}${(l['note'] as String? ?? '').isEmpty ? '' : '\nLưu ý: ${l['note']}'}',
                    ),
                    trailing: Text(money(l['amount'])),
                  ),
                )),
                const Divider(),
                if ((o['discount'] as int? ?? 0) > 0)
                  Text('Giảm giá: ${money(o['discount'])}'),
                Text('Phí giao hàng: ${money(o['ship'] ?? 0)}'),
                Text('Tổng: ${money(o['total'])}'),
                Text('Đã thu: ${money(ShopData.collected(o))}'),
                Text('Còn nợ: ${money(ShopData.balanceDue(o))}'),
                if (ShopData.retainedOverpayment(o) > 0)
                  Text(
                    'Tiền thừa còn giữ: ${money(ShopData.retainedOverpayment(o))}',
                  ),
                if (['Đã hủy', 'Đã trả hàng'].contains(o['status']))
                  Text('Đã hoàn: ${money(o['refund'] ?? 0)}'),
                const SizedBox(height: 16),
                titleText('Lịch sử thu tiền', size: 16),
                ...(o['payments'] as List).map((raw) {
                  final p = Json.from(raw);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${money(p['amount'])}${p['voided'] == true ? ' • Đã điều chỉnh' : ''}',
                    ),
                    subtitle: Text('${day(p['at'])}\n${p['actor']}'),
                    isThreeLine: true,
                    trailing: p['voided'] == true || o['status'] == 'Đã hủy'
                        ? null
                        : IconButton(
                            tooltip: 'Sửa / hủy lần thu',
                            onPressed: () => correctPaymentDialog(ctx, o, p),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                  );
                }),
                const SizedBox(height: 12),
                hint('Thông báo nội bộ chưa gửi: chưa kết nối Messenger.'),
              ],
            ),
          ),
        ),
        actions: [
          if (offerPrint && o['status'] == 'Đã bán') ...[
            TextButton(
              key: const ValueKey('checkout-skip-print'),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Không in'),
            ),
            FilledButton.icon(
              key: const ValueKey('checkout-confirm-print'),
              onPressed: () async {
                Navigator.of(ctx).pop();
                await printSavedCheckoutInvoice(context, o);
              },
              icon: const Icon(Icons.print_outlined),
              label: const Text('In phiếu'),
            ),
          ],
          if (o['status'] == 'Đã bán' && !offerPrint)
            OutlinedButton.icon(
              onPressed: () => printReceipt80(ctx, o),
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('In 80 mm (KV804)'),
            ),
          if (o['status'] == 'Đã bán' && c.actor?.canAdmin == true)
            OutlinedButton.icon(
              onPressed: () => returnSoldOrderDialog(ctx, o),
              icon: const Icon(Icons.assignment_return_outlined),
              label: const Text('Trả toàn bộ / Hoàn tiền'),
            ),
          if (o['status'] == 'Đã bán' &&
              c.actor?.canAdmin == true &&
              const bool.fromEnvironment('VLXD_PARTIAL_RETURN_REVIEWED'))
            OutlinedButton.icon(
              onPressed: () => partialReturnDialog(ctx, o),
              icon: const Icon(Icons.assignment_return_outlined),
              label: const Text('Trả một phần'),
            ),
          if (o['status'] == 'Đã bán' && !offerPrint)
            OutlinedButton.icon(
              onPressed: () => _openUiWorkspace(ctx, InvoicePdfPage(orderId: o['id']), width: 760, height: 680),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Xem / in PDF'),
            ),
          if (c.data.collectible(o) > 0)
            TextButton(
              onPressed: () => collectPayment(ctx, o),
              child: const Text('Ghi nhận trả tiền'),
            ),
          if (o['status'] == 'Giữ hàng')
            TextButton(
              onPressed: () => cancelHeldDialog(ctx, o),
              child: const Text('Hủy giữ / hoàn cọc'),
            ),
          if (o['status'] == 'Giữ hàng')
            FilledButton(
              onPressed: () => attempt(() async {
                await Get.find<ShopController>().change(
                  (d, a) => d.fulfilHeld(o['id'], a),
                );
                if (ctx.mounted) Navigator.pop(ctx);
              }),
              child: const Text('Xuất hàng đã giữ'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      );
    },
  ),
);

/// Owner-only full return with manual refund confirmation.
/// Does not send money through a payment gateway.
Future<void> returnSoldOrderDialog(BuildContext context, Json order) async {
  final controller = Get.find<ShopController>();
  if (controller.actor?.canAdmin != true) {
    throw StateError('Chỉ chủ cửa hàng có thể trả hàng và hoàn tiền.');
  }
  final reason = TextEditingController();
  final expectedRefund = ShopData.netCollected(order);
  final hasRefund = expectedRefund > 0;
  var confirmedRefund = !hasRefund;
  var refundMethod = '';
  // The books as the form showed them: a stock count, a fund check or a debt
  // correction made meanwhile may already include this return.
  final basis = controller.data;
  final lots = [
    for (final line in order['lines'] as List)
      for (final allocation in (line as Map)['allocations'] as List? ?? const [])
        (allocation as Map)['lot'],
  ];
  final lotCounts = ReturnSlip.lotCounts(basis, lots);
  final debtVersion = ReturnSlip.customerVersion(basis, order['customerId']);
  final fundChecks = {
    for (final fund in ['cash', 'bank'])
      fund: BusinessLedger.fundChecks(basis, fund),
  };
  try {
    await safeDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Trả TOÀN BỘ đơn ${order['id']}?'),
          scrollable: true,
          content: SizedBox(
            width: 450,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Hàng sẽ nhập lại ĐÚNG lô đã xuất. '
                  'Không xóa chứng từ bán; lưu lịch sử trả hàng.',
                ),
                const SizedBox(height: 12),
                Text(
                  'Tiền cần hoàn thêm: ${money(expectedRefund)}',
                ),
                const SizedBox(height: 12),
                field(reason, 'Lý do trả hàng (bắt buộc)'),
                if (hasRefund) CheckboxListTile(
                  value: confirmedRefund,
                  onChanged: (v) => set(() => confirmedRefund = v ?? false),
                  title: const Text('Tôi đã hoàn tiền ngoài phần mềm'),
                  subtitle: const Text('Chỉ đánh dấu khi thật sự đã chi tiền.'),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                ),
                if (hasRefund && confirmedRefund)
                  DropdownButtonFormField<String>(
                    initialValue: refundMethod,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Quỹ đã hoàn'),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('Chưa xác định')),
                      DropdownMenuItem(value: 'Tiền mặt', child: Text('Tiền mặt')),
                      DropdownMenuItem(value: 'Chuyển khoản', child: Text('Chuyển khoản')),
                    ],
                    onChanged: (value) => set(() => refundMethod = value ?? ''),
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
                await controller.requireNoPendingReturn(order['id'] as String);
                await controller.change(
                  (d, a) {
                    final current = d.orders.firstWhere((row) => row['id'] == order['id']);
                    if (current['status'] == 'Đã trả hàng') {
                      throw StateError('Đơn này đã được ghi trả hàng. Không hoàn tiền lần nữa; xem lịch sử đơn.');
                    }
                    if (ShopData.netCollected(current) != expectedRefund) {
                      throw StateError('Tiền đã thu thay đổi. Mở lại phiếu trả hàng.');
                    }
                    if (jsonEncode(ReturnSlip.lotCounts(d, lots)) != jsonEncode(lotCounts)) {
                      throw StateError('Lô hàng vừa được kiểm kê hoặc ghi hao hụt/thừa. Nếu số đếm đã gồm hàng trả, mở lại phiếu rồi kiểm kê lại lô.');
                    }
                    if (ReturnSlip.customerVersion(d, current['customerId']) != debtVersion) {
                      throw StateError('Công nợ khách vừa được chỉnh tay. Đối chiếu rồi mở lại phiếu trả hàng.');
                    }
                    final fund = switch (refundMethod) { 'Tiền mặt' => 'cash', 'Chuyển khoản' => 'bank', _ => null };
                    if (hasRefund && fund != null && BusinessLedger.fundChecks(d, fund) != fundChecks[fund]) {
                      throw StateError('Quỹ vừa được đặt số dư hoặc kiểm tra. Nếu số đếm đã gồm khoản hoàn, mở lại phiếu rồi kiểm quỹ lại.');
                    }
                    d.returnSoldOrder(order['id'] as String, reason.text, a,
                      cashWasReturned: confirmedRefund, refundMethod: refundMethod);
                  },
                );
                if (ctx.mounted) Navigator.pop(ctx);
              }),
              child: const Text('Xác nhận trả hàng'),
            ),
          ],
        ),
      ),
    );
  } finally {
    reason.dispose();
  }
}

Future<void> printReceipt80(BuildContext context, Json order) async {
  try {
    if (!await confirmInvoiceSnapshot(context, order)) return;
    final controller = Get.find<ShopController>();
    final name = invoiceCustomer(controller.data, order);
    final receipt = await PrintService.receipt80(
      order,
      name,
      demo: !controller.isLive,
    );
    await Printing.layoutPdf(
      name: 'phieu-80mm-${order['id']}.pdf',
      format: receipt.format,
      dynamicLayout: false,
      forceCustomPrintPaper: true,
      onLayout: (_) async => receipt.bytes,
    );
  } catch (e) {
    if (!context.mounted) return;
    await safeDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Không in được phiếu 80 mm'),
        content: Text('$e\nĐơn đã lưu không thay đổi.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }
}

/// Print the already-saved invoice. Never creates a new checkout or mutates data.
Future<void> printSavedCheckoutInvoice(BuildContext context, Json order) async {
  if (order['status'] != 'Đã bán' || !context.mounted) return;
  if (!await confirmInvoiceSnapshot(context, order) || !context.mounted) return;
  final controller = Get.find<ShopController>();
  await _openInvoicePreview(context, order, demo: !controller.isLive);
}

Future<String?> _quantityCalculator(
  BuildContext context, {
  Product? product,
  String? resultUnit,
}) async {
  final length = TextEditingController();
  final width = TextEditingController();
  final quantity = TextEditingController(text: '1');
  final pieces = TextEditingController(text: '1');
  final tileLength = TextEditingController();
  final tileWidth = TextEditingController();
  final waste = TextEditingController(text: '0');
  final canMeasureArea = product == null || product.unit == 'm²';
  var roomMode = canMeasureArea;
  var sourceUnit = product?.unit ?? 'm²';
  String? result;
  String? description;
  try {
    return await safeDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, set) {
          void invalidate([String? _]) => set(() {
            result = null;
            description = null;
          });
          return AlertDialog(
            title: const Text('Tính số lượng VLXD'),
            content: SizedBox(
              width: 395,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (canMeasureArea && product != null)
                      DropdownButtonFormField<bool>(
                        initialValue: roomMode,
                        decoration: const InputDecoration(
                          labelText: 'Cách tính',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: true,
                            child: Text('Diện tích cần lát'),
                          ),
                          DropdownMenuItem(
                            value: false,
                            child: Text('Quy đổi đơn vị'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            roomMode = value;
                            invalidate();
                          }
                        },
                      ),
                    if (roomMode) ...[
                      field(
                        length,
                        'Chiều dài mặt lát (m)',
                        number: true,
                        onChanged: invalidate,
                      ),
                      field(
                        width,
                        'Chiều rộng mặt lát (m)',
                        number: true,
                        onChanged: invalidate,
                      ),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        maintainState: true,
                        title: const Text('Tính thêm số viên / thùng'),
                        children: [
                          field(
                            tileLength,
                            'Chiều dài viên (cm)',
                            number: true,
                            onChanged: invalidate,
                          ),
                          field(
                            tileWidth,
                            'Chiều rộng viên (cm)',
                            number: true,
                            onChanged: invalidate,
                          ),
                          field(
                            pieces,
                            'Số viên mỗi thùng',
                            number: true,
                            onChanged: invalidate,
                          ),
                        ],
                      ),
                    ] else ...[
                      if (product?.hasPackConversion == true)
                        DropdownButtonFormField<String>(
                          initialValue: sourceUnit,
                          decoration: const InputDecoration(
                            labelText: 'Đơn vị nhập',
                          ),
                          items: [
                            DropdownMenuItem(
                              value: product!.unit,
                              child: Text(product.unit),
                            ),
                            DropdownMenuItem(
                              value: product.secondaryUnit,
                              child: Text(product.secondaryUnit),
                            ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              sourceUnit = value;
                              invalidate();
                            }
                          },
                        ),
                      field(
                        quantity,
                        'Số lượng ($sourceUnit)',
                        number: true,
                        onChanged: invalidate,
                      ),
                    ],
                    field(
                      waste,
                      'Hao hụt (%)',
                      number: true,
                      onChanged: invalidate,
                    ),
                    if (description != null)
                      Text(
                        description!,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Đóng'),
              ),
              TextButton(
                onPressed: () => attempt(() async {
                  final allowance = decimal(waste.text);
                  if (!allowance.isFinite || allowance < 0 || allowance > 100) {
                    throw ArgumentError('Hao hụt phải từ 0 đến 100%.');
                  }
                  double positive(TextEditingController field) {
                    final n = decimal(field.text);
                    if (!n.isFinite || n <= 0) {
                      throw ArgumentError(
                        'Nhập số lượng hoặc kích thước dương.',
                      );
                    }
                    return n;
                  }

                  final base =
                      (roomMode
                          ? positive(length) * positive(width)
                          : positive(quantity) *
                                (product?.factorForUnit(sourceUnit) ??
                                    productUnitScale) /
                                productUnitScale) *
                      (1 + allowance / 100);
                  if (!base.isFinite || base <= 0 || base > 1000000) {
                    throw ArgumentError('Số lượng vượt phạm vi tính.');
                  }
                  final scaled = (base * productUnitScale).ceil();
                  final target = resultUnit ?? product?.packUnit ?? 'm²';
                  final factor =
                      product?.factorForUnit(target) ?? productUnitScale;
                  final targetIsPack = product?.isSecondaryUnit(target) == true;
                  final targetQuantity = targetIsPack && roomMode
                      ? (scaled / factor).ceil()
                      : (scaled / factor * 10000).ceil() / 10000;
                  final format = NumberFormat('0.####', 'vi');
                  final lines = [
                    '${format.format(scaled / productUnitScale)} ${product?.unit ?? 'm²'}',
                    if (target != (product?.unit ?? 'm²'))
                      '${format.format(targetQuantity)} $target',
                  ];
                  if (roomMode &&
                      (tileLength.text.isNotEmpty ||
                          tileWidth.text.isNotEmpty)) {
                    final tileArea =
                        positive(tileLength) * positive(tileWidth) / 10000;
                    final perPack = whole(pieces.text);
                    if (perPack <= 0) {
                      throw ArgumentError(
                        'Nhập số viên mỗi thùng là số nguyên dương.',
                      );
                    }
                    final tiles = (base / tileArea).ceil();
                    lines.add(
                      '$tiles viên • ${(tiles / perPack).ceil()} thùng',
                    );
                  }
                  set(() {
                    result = format.format(targetQuantity);
                    description = lines.join('\n');
                  });
                }),
                child: const Text('Tính'),
              ),
              if (resultUnit != null)
                FilledButton(
                  onPressed: result == null
                      ? null
                      : () => Navigator.pop(dialog, result),
                  child: const Text('Dùng số lượng'),
                ),
            ],
          );
        },
      ),
    );
  } finally {
    for (final c in [
      length,
      width,
      quantity,
      pieces,
      tileLength,
      tileWidth,
      waste,
    ]) {
      c.dispose();
    }
  }
}

typedef _SavedQuote = ({Json original, Json latest});

Future<void> _openSavedQuotes(BuildContext context) => _openUiWorkspace(context, const _SavedQuotesPage(), width: 860, height: 460);

class _SavedQuotesPage extends StatefulWidget {
  const _SavedQuotesPage();
  @override
  State<_SavedQuotesPage> createState() => _SavedQuotesPageState();
}

class _SavedQuotesPageState extends State<_SavedQuotesPage> {
  String query = '';

  @override
  Widget build(BuildContext context) => GetBuilder<ShopController>(
    builder: (shop) {
      final needle = ProductDiscovery.normalize(query);
      final quotes = _savedQuotes(shop.data).where((entry) {
        final quote = _readQuote(entry.latest);
        return ProductDiscovery.normalize(
          '${_quoteCode(entry.original)} ${entry.original['id']} ${_bookDocumentCode('BG', entry.original['id'])} ${quote['customerName'] ?? ''} ${entry.latest['date']}',
        ).contains(needle);
      }).toList();
      final wide = _uiWideTable(context);
      return Scaffold(
        key: const ValueKey('saved-quotes-workspace'),
        appBar: AppBar(title: const Text('Báo giá'), leading: BackButton(onPressed: () => Navigator.of(context).pop())),
        body: ListView(
          padding: vlxdPagePadding(context),
          children: [
            TextField(
              decoration: const InputDecoration(
                hintText: 'Tìm mã, khách hàng hoặc ngày',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) => setState(() => query = value),
            ),
            const SizedBox(height: 10),
            if (quotes.isEmpty)
              const EmptyState(
                'Chưa có báo giá',
                'Lưu báo giá từ giỏ bán hàng.',
                Icons.request_quote_outlined,
              ),
            if (wide && quotes.isNotEmpty)
              _uiTableHeader(const ['Mã báo giá', 'Khách hàng', 'Ngày lập', 'Giá trị'], const [3, 4, 3, 3], actions: 'Thao tác', actionWidth: 96, numeric: const {3}, rightPadding: 12),
            VlxdPagedList<_SavedQuote>(
              key: ValueKey('quotes-$query'),
              items: quotes,
              pageSize: 15,
              itemBuilder: (entry) {
                final snapshot = _readQuote(entry.latest);
                final canDelete = shop.actor?.canAdmin == true && !shop.busy && _quoteOrder(shop.data, entry) == null;
                final rowActions = Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (canDelete) IconButton(tooltip: 'Xóa báo giá', icon: const Icon(Icons.delete_outline, color: VlxdPalette.danger), onPressed: () => attempt(() => _archiveSavedQuote(context, shop, entry))),
                  IconButton(tooltip: 'Xem báo giá', icon: const Icon(Icons.chevron_right), onPressed: () => attempt(() => _showSavedQuote(context, shop, entry))),
                ]);
                return Card(
                  margin: const EdgeInsets.only(bottom: 7),
                  child: wide ? InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => attempt(() => _showSavedQuote(context, shop, entry)),
                    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: _uiColumns([
                      Tooltip(message: '${entry.original['id']}', child: _uiCell(_quoteCode(entry.original), strong: true, color: blue)),
                      _uiCell('${snapshot['customerName'] ?? 'Khách theo hồ sơ cũ'}'),
                      _uiCell(day(entry.latest['date'])),
                      _uiCell(money(entry.latest['amount']), strong: true, numeric: true),
                    ], const [3, 4, 3, 3], actions: rowActions, actionWidth: 96)),
                  ) : ListTile(
                    title: Tooltip(message: '${entry.original['id']}', child: Text(_quoteCode(entry.original))),
                    subtitle: Text(
                      '${snapshot['customerName'] ?? 'Khách theo hồ sơ cũ'} • '
                      '${day(entry.latest['date'])}\n${money(entry.latest['amount'])}',
                    ),
                    onTap: () =>
                        attempt(() => _showSavedQuote(context, shop, entry)),
                    trailing: rowActions,
                  ),
                );
              },
            ),
          ],
        ),
      );
    },
  );
}

String _quoteCode(Json original) => readableDocumentCode('BG', original['id']);

Json? _quoteOrder(ShopData data, _SavedQuote quote) {
  final id = ShopController.quoteRequestId(quote.original['id'] as String);
  return data.orders.where((order) => order['requestId'] == id).firstOrNull;
}

List<_SavedQuote> _savedQuotes(ShopData data) {
  final revisions = <String, Json>{};
  final sorted = BusinessLedger.of(
    data,
    'quoteRevision',
  )..sort((a, b) => '${b['at']}:${b['id']}'.compareTo('${a['at']}:${a['id']}'));
  for (final row in sorted) {
    revisions.putIfAbsent('${row['ref']}', () => row);
  }
  final originals = BusinessLedger.of(
    data,
    'quote',
  )..sort((a, b) => '${b['at']}:${b['id']}'.compareTo('${a['at']}:${a['id']}'));
  return [
    for (final original in originals)
      if (_readQuote(revisions[original['id']] ?? original)['archived'] != true)
        (original: original, latest: revisions[original['id']] ?? original),
  ];
}

Json _readQuote(Json entry) {
  try {
    final snapshot = Json.from(jsonDecode(entry['note'] as String) as Map);
    if (snapshot['lines'] is! List ||
        snapshot['shipping'] is! int ||
        snapshot['discount'] is! int) {
      return {};
    }
    return snapshot;
  } on Object {
    return {};
  }
}

Json _quoteFromCart(
  ShopController shop,
  String customerId,
  int shipping,
  int discount,
) {
  final customer = shop.data.customers
      .where((row) => row['id'] == customerId)
      .firstOrNull;
  return {
    'customerId': customerId,
    'customerName': customer?['name'] ?? 'Khách lẻ',
    'shipping': shipping,
    'discount': discount,
    'lines': [
      for (final line in shop.cart)
        _snapshotQuoteLine(shop.data.product(line.productId), line),
    ],
  };
}

Json _snapshotQuoteLine(Product product, CartLine line) {
  final unit = line.saleQuantity == null || line.saleUnit.isEmpty
      ? product.unit
      : line.saleUnit;
  return {
    'productId': product.id,
    'code': product.code,
    'name': product.name,
    'price': product.price,
    'baseUnit': product.unit,
    'unit': unit,
    'factor': product.factorForUnit(unit),
    'quantity': line.saleQuantity == null || line.saleUnit.isEmpty
        ? salePriceSnapshot(line.area, 1)
        : saleDecimal(line.saleQuantity!),
    'area': line.area,
    'lineNote': line.note,
  };
}

/// Line totals share the same per-product rounding as checkout and cart totals.
List<
  ({
    String code,
    String name,
    String unit,
    String quantity,
    String price,
    int amount,
  })
>
_quoteRows(Json snapshot) {
  final lines = (snapshot['lines'] as List? ?? [])
      .map((r) => Json.from(r as Map))
      .toList();
  final left = <(String, int), int>{};
  final totals = <(String, int), int>{};
  for (final line in lines) {
    final group = (line['productId'] as String, line['price'] as int);
    final quantity = line['area'] as int;
    left.update(group, (old) => old + quantity, ifAbsent: () => quantity);
    if (quantity <= 0 || group.$2 <= 0) {
      throw StateError('Báo giá có số lượng hoặc giá không hợp lệ.');
    }
  }
  for (final entry in left.entries) {
    totals[entry.key] = lineMoney(entry.value, entry.key.$2);
  }
  return lines.map((line) {
    final quantity = line['area'] as int;
    final basePrice = line['price'] as int;
    final group = (line['productId'] as String, basePrice);
    final declared =
        line['unit'] is String &&
        (line['unit'] as String).isNotEmpty &&
        line['factor'] is int &&
        line['quantity'] is String &&
        (line['factor'] as int) > 0;
    final amount = left[group] == quantity
        ? totals[group]!
        : math.min(totals[group]!, lineMoney(quantity, basePrice));
    left[group] = left[group]! - quantity;
    totals[group] = totals[group]! - amount;
    return (
      code: line['code'] as String? ?? '',
      name: line['name'] as String? ?? 'Hàng theo báo giá',
      unit: declared
          ? line['unit'] as String
          : line['baseUnit'] as String? ?? '',
      quantity: declared
          ? saleDecimal(line['quantity'] as String)
          : salePriceSnapshot(quantity, 1),
      price: declared
          ? salePriceSnapshot(basePrice, line['factor'] as int)
          : '$basePrice',
      amount: amount,
    );
  }).toList();
}

int _quoteTotal(Json quote) {
  final rows = _quoteRows(quote);
  final subtotal = rows.fold<int>(0, (total, row) => total + row.amount);
  final ship = quote['shipping'] as int;
  final discount = quote['discount'] as int;
  if (rows.isEmpty) throw StateError('Báo giá chưa có mặt hàng.');
  if (ship < 0 || discount < 0) {
    throw StateError('Nhập phí giao và giảm giá từ 0 đ.');
  }
  if (discount > subtotal) {
    throw StateError('Giảm giá không được lớn hơn tiền hàng.');
  }
  return subtotal + ship - discount;
}

Future<void> _saveNewQuote(ShopController shop, Json quote) async {
  final id = newId();
  await shop.change((data, actor) {
    _cartLinesFromQuote(data, quote);
    BusinessLedger.add(
      data,
      actor,
      id: id,
      kind: 'quote',
      ref: quote['customerId'] as String,
      label: _bookDocumentCode('BG', id),
      amount: _quoteTotal(quote),
      method: 'none',
      note: jsonEncode(quote),
      date: BusinessLedger.today(),
    );
  });
  Get.snackbar('Đã lưu báo giá', 'Mở mục Báo giá để in, sửa hoặc đưa vào giỏ.');
}

List<CartLine> _cartLinesFromQuote(ShopData data, Json quote) {
  final customerId = quote['customerId'] as String;
  if (customerId.isNotEmpty &&
      !data.customers.any(
        (c) => c['id'] == customerId && c['active'] != false,
      )) {
    throw StateError('Khách hàng của báo giá đã ngừng sử dụng.');
  }
  return [
    for (final raw in quote['lines'] as List)
      _cartLineFromQuote(
        data.product(raw['productId'] as String),
        Json.from(raw as Map),
      ),
  ];
}

CartLine _cartLineFromQuote(Product product, Json line) {
  final unit = (line['unit'] as String? ?? '').isEmpty
      ? product.unit
      : line['unit'] as String;
  final factor = product.factorForUnit(unit);
  if (!product.active ||
      product.deleted ||
      product.archivedFromLists ||
      product.price != line['price'] ||
      product.unit != line['baseUnit'] ||
      (unit != product.unit && !product.isSecondaryUnit(unit)) ||
      line['factor'] != factor) {
    throw StateError('Hàng, giá hoặc đơn vị đã thay đổi. Hãy lập báo giá mới.');
  }
  final baseQuantity = line['area'] as int;
  final quantity = line['quantity'] as String?;
  if (baseQuantity <= 0 ||
      (quantity != null &&
          (decimal(quantity) * factor).round() != baseQuantity)) {
    throw StateError('Số lượng và quy đổi của báo giá không khớp.');
  }
  return CartLine(
    product.id,
    baseQuantity,
    saleUnit: unit,
    saleQuantity: quantity,
    note: line['lineNote'] as String? ?? '',
  );
}

Future<void> _showSavedQuote(
  BuildContext context,
  ShopController shop,
  _SavedQuote entry,
) async {
  final snapshot = _readQuote(entry.latest);
  if (snapshot.isEmpty) {
    throw StateError('Báo giá này thiếu dữ liệu. Hãy đối chiếu chứng từ gốc.');
  }
  final rows = _quoteRows(snapshot);
  final code = _quoteCode(entry.original);
  final linked = _quoteOrder(shop.data, entry);
  final action = await safeDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Tooltip(message: '${entry.original['id']}', child: Text(code)),
      content: SizedBox(
        width: 450,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                snapshot['customerName'] as String? ?? 'Khách theo hồ sơ cũ',
              ),
              ExpansionTile(dense: true, tilePadding: EdgeInsets.zero, title: const Text('Mã tham chiếu gốc'), children: [SelectableText('${entry.original['id']}')]),
              if (linked != null)
                Text(
                  'Đã chuyển thành đơn ${_bookDocumentCode('HD', linked['id'])}',
                ),
              for (final row in rows)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(row.name),
                  subtitle: Text(
                    '${row.quantity} ${row.unit} • ${money(row.amount)}',
                  ),
                ),
              const Divider(),
              Text(
                'Giảm giá ${money(snapshot['discount'])} • Phí giao ${money(snapshot['shipping'])}',
              ),
              titleText(money(entry.latest['amount']), size: 18),
            ],
          ),
        ),
      ),
      actions: [
        if (shop.actor?.canAdmin == true && linked == null)
          TextButton(onPressed: () => Navigator.pop(dialog, 'delete'), child: const Text('Xóa báo giá', style: TextStyle(color: VlxdPalette.danger))),
        TextButton(
          onPressed: () => Navigator.pop(dialog, 'print'),
          child: const Text('In'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, 'excel'),
          child: const Text('Excel'),
        ),
        if (shop.actor?.canAdmin == true)
          TextButton(
            onPressed: () => Navigator.pop(dialog, 'edit'),
            child: const Text('Sửa'),
          ),
        if (linked == null)
          FilledButton(
            onPressed: () => Navigator.pop(dialog, 'sale'),
            child: const Text('Đưa vào giỏ'),
          ),
      ],
    ),
  );
  if (!context.mounted || action == null) return;
  final date = day(entry.latest['date']);
  switch (action) {
    case 'excel':
      await _exportSavedQuote(snapshot, code: code, issued: date, originalId: '${entry.original['id']}');
    case 'print':
      await Printing.layoutPdf(
        name: code,
        onLayout: (_) => PrintService.quotationPdf(
          code: code,
          issued: date,
          customer:
              snapshot['customerName'] as String? ?? 'Khách theo hồ sơ cũ',
          rows: [
            for (final row in rows)
              [
                row.code,
                row.name,
                row.quantity,
                row.unit,
                row.price,
                money(row.amount),
              ],
          ],
          shipping: money(snapshot['shipping']),
          discount: money(snapshot['discount']),
          total: money(entry.latest['amount']),
        ),
      );
    case 'delete':
      await _archiveSavedQuote(context, shop, entry);
    case 'edit':
      await _editSavedQuote(context, shop, entry, snapshot);
    case 'sale':
      await _ensureCartRequestIsEditable(shop);
      if (!context.mounted) return;
      await shop.loadQuoteCart(
        (data) {
          final active = _savedQuotes(data).where((item) => item.original['id'] == entry.original['id']).firstOrNull;
          if (active == null || active.latest['id'] != entry.latest['id']) {
            throw StateError('Báo giá đã thay đổi hoặc bị xóa. Mở lại danh sách.');
          }
          return _cartLinesFromQuote(data, snapshot);
        },
        quoteId: entry.original['id'] as String,
        customerId: snapshot['customerId'] as String,
        shipping: snapshot['shipping'] as int,
        discount: snapshot['discount'] as int,
      );
      if (context.mounted) Navigator.pop(context);
  }
}

/// Remove a saved quotation from the active list without deleting its original
/// journal document. Reuse the existing append-only quoteRevision transaction.
Future<void> _archiveSavedQuote(BuildContext context, ShopController shop, _SavedQuote entry) async {
  final originalId = entry.original['id'] as String;
  final request = ShopController.quoteRequestId(originalId);
  if (!await confirm(context, 'Xóa báo giá ${_quoteCode(entry.original)}?', 'Báo giá sẽ không còn trong danh sách. Lịch sử gốc được giữ lại; không thay đổi đơn bán, tồn kho hoặc tiền. Hãy bảo đảm các thiết bị đã đồng bộ.')) return;
  if (!context.mounted) return;
  if (shop.requestId == request && shop.cart.isNotEmpty) {
    throw StateError('Báo giá đang nằm trong giỏ. Hoàn tất hoặc bỏ giỏ trước.');
  }
  if (shop.isLive) {
    await shop.verifyUnitCorrectionReady();
    if (!Get.isRegistered<OutboxRepository>() || await Get.find<OutboxRepository>().getById(request) != null) {
      throw StateError('Báo giá có đơn chờ đồng bộ hoặc chưa kiểm tra được hàng đợi.');
    }
  }
  if (!context.mounted) return;
  final id = newId();
  await shop.change((data, actor) {
    actor.requireAdmin();
    final current = _savedQuotes(data).where((item) => item.original['id'] == originalId).firstOrNull;
    if (current == null || current.latest['id'] != entry.latest['id'] || _quoteOrder(data, current) != null || (shop.requestId == request && shop.cart.isNotEmpty)) {
      throw StateError('Báo giá đã đổi, đã bán hoặc đang được sử dụng.');
    }
    final snapshot = _readQuote(current.latest);
    // Empty lines prevent normal conversion by older clients as well. The
    // previous original/revision retains the full quotation for audit.
    final archived = {...snapshot, 'archived': true, 'lines': <Json>[], 'shipping': 0, 'discount': 0};
    BusinessLedger.add(data, actor, id: id, kind: 'quoteRevision', ref: originalId,
      label: _bookDocumentCode('BG', originalId), amount: 0, method: 'none',
      note: jsonEncode(archived), date: BusinessLedger.today());
  });
}

Future<void> _editSavedQuote(
  BuildContext context,
  ShopController shop,
  _SavedQuote entry,
  Json snapshot,
) async {
  final lines = (snapshot['lines'] as List)
      .map((r) => Json.from(r as Map))
      .toList();
  final quantities = [
    for (final row in _quoteRows(snapshot))
      TextEditingController(text: row.quantity),
  ];
  final ship = TextEditingController(text: '${snapshot['shipping']}');
  final discount = TextEditingController(text: '${snapshot['discount']}');
  final removedControllers = <TextEditingController>[];
  final customers = shop.data.customers
      .where((row) => row['active'] != false)
      .toList();
  final originalCustomer = snapshot['customerId'] as String? ?? '';
  var customerId = originalCustomer;
  final products = shop.data.products
      .where((p) => p.active && !p.deleted && !p.archivedFromLists)
      .toList();
  var saving = false;
  try {
    await safeDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, set) => AlertDialog(
          title: const Text('Sửa báo giá'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: customerId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Khách hàng'),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Khách lẻ'),
                      ),
                      if (originalCustomer.isNotEmpty &&
                          !customers.any(
                            (row) => row['id'] == originalCustomer,
                          ))
                        DropdownMenuItem(
                          value: originalCustomer,
                          enabled: false,
                          child: const Text('Khách hàng cũ'),
                        ),
                      for (final row in customers)
                        DropdownMenuItem(
                          value: row['id'] as String,
                          child: Text('${row['name']}'),
                        ),
                    ],
                    onChanged: saving
                        ? null
                        : (value) {
                            if (value != null) set(() => customerId = value);
                          },
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < lines.length; i++)
                    Row(
                      key: ObjectKey(quantities[i]),
                      children: [
                        Expanded(
                          child: field(
                            quantities[i],
                            '${lines[i]['name']} (${lines[i]['unit'] ?? lines[i]['baseUnit'] ?? ''})',
                            number: true,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Bỏ dòng hàng',
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: saving
                              ? null
                              : () => set(() {
                                  lines.removeAt(i);
                                  removedControllers.add(
                                    quantities.removeAt(i),
                                  );
                                }),
                        ),
                      ],
                    ),
                  if (products.isNotEmpty)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Thêm dòng hàng'),
                      onPressed: saving
                          ? null
                          : () async {
                              final p = await _selectQuoteProduct(
                                dialog,
                                products,
                              );
                              if (!dialog.mounted || p == null) return;
                              set(() {
                                lines.add(
                                  _snapshotQuoteLine(
                                    p,
                                    CartLine(
                                      p.id,
                                      productUnitScale,
                                      saleUnit: p.unit,
                                      saleQuantity: '1',
                                    ),
                                  ),
                                );
                                quantities.add(
                                  TextEditingController(text: '1'),
                                );
                              });
                            },
                    ),
                  field(discount, 'Giảm giá (đ)', moneyInput: true),
                  field(ship, 'Phí giao (đ)', moneyInput: true),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialog),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () => attempt(() async {
                      final revised = <Json>[];
                      for (var index = 0; index < lines.length; index++) {
                        final line = lines[index];
                        final factor = line['factor'] as int?;
                        final quantityText = saleDecimal(
                          quantities[index].text,
                        );
                        final scaled = decimal(quantityText) * (factor ?? 0);
                        if (!scaled.isFinite ||
                            scaled < 1 ||
                            scaled > 10000000000) {
                          throw StateError(
                            'Kiểm tra số lượng và hệ số của báo giá gốc.',
                          );
                        }
                        revised.add({
                          ...line,
                          'quantity': quantityText,
                          'area': scaled.round(),
                        });
                      }
                      final next = {
                        ...snapshot,
                        'lines': revised,
                        'customerId': customerId,
                        if (customerId != originalCustomer)
                          'customerName':
                              customers
                                  .where((row) => row['id'] == customerId)
                                  .firstOrNull?['name'] ??
                              'Khách lẻ',
                        'shipping': whole(ship.text),
                        'discount': whole(discount.text),
                      };
                      final total = _quoteTotal(next);
                      final id = newId();
                      set(() => saving = true);
                      try {
                        await shop.change((data, actor) {
                          final current = _savedQuotes(data).firstWhere(
                            (item) =>
                                item.original['id'] == entry.original['id'],
                          );
                          if (current.latest['id'] != entry.latest['id']) {
                            throw StateError(
                              'Báo giá vừa được sửa. Mở lại để kiểm tra.',
                            );
                          }
                          BusinessLedger.add(
                            data,
                            actor,
                            id: id,
                            kind: 'quoteRevision',
                            ref: entry.original['id'] as String,
                            label: _bookDocumentCode('BG', entry.original['id']),
                            amount: total,
                            method: 'none',
                            note: jsonEncode(next),
                            date: BusinessLedger.today(),
                          );
                        });
                        if (dialog.mounted) Navigator.pop(dialog);
                      } finally {
                        if (dialog.mounted) set(() => saving = false);
                      }
                    }),
              child: const Text('Lưu phiên bản mới'),
            ),
          ],
        ),
      ),
    );
  } finally {
    for (final controller in [
      ...quantities,
      ...removedControllers,
      ship,
      discount,
    ]) {
      controller.dispose();
    }
  }
}

Future<Product?> _selectQuoteProduct(
  BuildContext context,
  List<Product> products,
) {
  var query = '';
  return safeDialog<Product>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, set) {
        final visible = products
            .where((p) => ProductDiscovery.hasText(p, query))
            .toList();
        return AlertDialog(
          title: const Text('Chọn hàng báo giá'),
          content: SizedBox(
            width: 390,
            height: 350,
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Tên hoặc mã hàng',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) => set(() => query = value),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (_, index) {
                      final product = visible[index];
                      return ListTile(
                        title: Text(product.name),
                        subtitle: Text(
                          '${product.code} • ${money(product.price)}/${product.unit}',
                        ),
                        onTap: () => Navigator.pop(dialog, product),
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

Future<void> _exportSavedQuote(
  Json snapshot, {
  String? code,
  String? issued,
  String? originalId,
}) async {
  final rows = _quoteRows(snapshot);
  final workbook = Excel.createExcel();
  final sheet = workbook['Bao_gia'];
  void add(List<Object?> values) => sheet.appendRow(
    values.map<CellValue?>((value) {
      if (value is int) return IntCellValue(value);
      return TextCellValue(value?.toString() ?? '');
    }).toList(),
  );
  add(['BÁO GIÁ - ${StoreProfile.current.name}', code]);
  add([
    'Ngày',
    issued ?? DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now()),
  ]);
  add(['Khách hàng', snapshot['customerName'] ?? 'Khách theo hồ sơ cũ']);
  add([
    'Mã hàng',
    'Tên hàng',
    'Số lượng',
    'Đơn vị',
    'Đơn giá (đ)',
    'Thành tiền (đ)',
  ]);
  for (final row in rows) {
    add([row.code, row.name, row.quantity, row.unit, row.price, row.amount]);
  }
  add(['Tiền hàng', rows.fold<int>(0, (total, row) => total + row.amount)]);
  add(['Giảm giá', snapshot['discount']]);
  add(['Phí giao', snapshot['shipping']]);
  add(['Tổng báo giá', _quoteTotal(snapshot)]);
  add(['Báo giá tham khảo, chưa giữ hàng, chưa thu tiền.']);
  if (originalId != null) add(['Mã tham chiếu gốc', originalId]);
  final bytes = workbook.encode();
  if (bytes == null) throw StateError('Không tạo được báo giá.');
  final file =
      '${code ?? 'VLXD_Bao_gia_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}'}.xlsx';
  final location = await getSaveLocation(
    suggestedName: file,
    acceptedTypeGroups: [
      const XTypeGroup(label: 'Excel', extensions: ['xlsx']),
    ],
  );
  if (location == null) return;
  await XFile.fromData(
    Uint8List.fromList(bytes),
    name: file,
    mimeType:
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  ).saveTo(location.path);
}

Future<void> partialReturnDialog(BuildContext context, Json order) async {
  final c = Get.find<ShopController>(),
      expected = Json.from(jsonDecode(jsonEncode(order)) as Map);
  final basis = c.data, epoch = c.data.adminEpoch;
  ReturnUnverified? unverified;
  final lines = expected['lines'] as List;
  int selected = 0;
  final qty = TextEditingController(), reason = TextEditingController();
  bool confirmed = false, saving = false;
  String method = 'cash';
  final id = newId();
  try {
    await safeDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          ({Json order, List<Json> allocations, int refund, int credit})?
          preview;
          final parsed = decimal(qty.text);
          if (parsed.isFinite && parsed > 0 && parsed <= 1000000) {
            try {
              preview = PartialReturn.preview(
                expected,
                selected,
                areaUnits(parsed),
              );
            } catch (_) {}
          }
          return AlertDialog(
            title: const Text('Trả một phần đơn hàng'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: selected,
                    isExpanded: true,
                    items: [
                      for (var i = 0; i < lines.length; i++)
                        DropdownMenuItem(
                          value: i,
                          child: Text(
                            '${lines[i]['name']} • ${area(lines[i]['area'] as int)} ${lines[i]['unit']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: saving
                        ? null
                        : (v) => set(() {
                            selected = v!;
                            confirmed = false;
                          }),
                  ),
                  TextField(
                    controller: qty,
                    onChanged: (_) => set(() => confirmed = false),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Số lượng trả theo đơn vị cơ sở',
                    ),
                  ),
                  TextField(
                    controller: reason,
                    decoration: const InputDecoration(labelText: 'Lý do'),
                  ),
                  if (preview != null) ...[
                    Text('Giảm giá trị đơn: ${money(preview.credit)}'),
                    Text('Cần hoàn: ${money(preview.refund)}'),
                    if (preview.refund > 0) ...[
                      DropdownButtonFormField<String>(
                        initialValue: method,
                        items: const [
                          DropdownMenuItem(
                            value: 'cash',
                            child: Text('Tiền mặt'),
                          ),
                          DropdownMenuItem(
                            value: 'bank',
                            child: Text('Chuyển khoản'),
                          ),
                        ],
                        onChanged: (v) => set(() {
                          method = v!;
                          confirmed = false;
                        }),
                      ),
                      CheckboxListTile(
                        value: confirmed,
                        onChanged: (v) => set(() => confirmed = v ?? false),
                        title: const Text('Đã thực sự hoàn tiền'),
                      ),
                    ],
                  ],
                  const Text(
                    'Giữ phí giao; lưu bản gốc trong chứng từ trả hàng.',
                  ),
                ],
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
                        preview == null ||
                        (preview.refund > 0 && !confirmed)
                    ? null
                    : () async {
                        set(() => saving = true);
                        try {
                          await c.submitPartialReturn(
                            OfflineBookOperation.returnSlip(
                              id: id,
                              actorId: c.actor!.id,
                              adminEpoch: epoch,
                              slip: ReturnSlip.partialReturn(
                                basis,
                                orderId: expected['id'] as String,
                                lineIndex: selected,
                                quantity: areaUnits(parsed),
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
                child: const Text('Xác nhận trả'),
              ),
            ],
          );
        },
      ),
    );
    if (unverified != null && context.mounted) {
      await _showUnverified(
        context,
        'Phiếu trả chưa xác minh',
        'Đơn ${expected['id']} · ${unverified!.message}',
      );
    }
  } finally {
    qty.dispose();
    reason.dispose();
  }
}

/// Builds without automatic sending must not promise it.
String get _offlineSendPromise => Get.isRegistered<AutoSyncCoordinator>()
    ? 'Tự động gửi khi có mạng; chỉ cần kiểm tra nếu có xung đột.'
    : 'Bản này không tự gửi: khi có mạng, mở "Giao dịch chưa đồng bộ" để gửi.';
