part of 'app.dart';

// product-action-glyphs-exact-v4: 24x24 line icons copied as vector strokes
// from the four visual shapes requested for the Hàng hóa action row.
// Self-contained painter: no external font, package or image assets.
enum _ProductActionKind { pencil, clipboardCheck, printer, ban }

class _ProductActionGlyph extends StatelessWidget {
  final _ProductActionKind kind;
  final Color color;
  const _ProductActionGlyph(this.kind, this.color);

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 24,
    height: 24,
    child: CustomPaint(painter: _ProductActionGlyphPainter(kind, color)),
  );
}

class _ProductActionGlyphPainter extends CustomPainter {
  final _ProductActionKind kind;
  final Color color;
  const _ProductActionGlyphPainter(this.kind, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    switch (kind) {
      case _ProductActionKind.pencil:
        // Slim diagonal pencil, like the blue pencil in the reference.
        final pencil = Path()
          ..moveTo(4.2, 16.9)
          ..lineTo(15.9, 5.2)
          ..quadraticBezierTo(17.5, 3.6, 19.1, 5.2)
          ..quadraticBezierTo(20.8, 6.9, 19.2, 8.5)
          ..lineTo(7.5, 20.2)
          ..lineTo(3.0, 21.3)
          ..close();
        canvas.drawPath(pencil, pen);
        canvas.drawLine(const Offset(13.4, 7.7), const Offset(16.7, 11.0), pen);
        canvas.drawLine(const Offset(4.2, 16.9), const Offset(7.5, 20.2), pen);
        break;
      case _ProductActionKind.clipboardCheck:
        // Clipboard outline, top metal clip and a check inside.
        final board = Path()
          ..moveTo(9, 4.6)
          ..lineTo(6.5, 4.6)
          ..quadraticBezierTo(5, 4.6, 5, 6.3)
          ..lineTo(5, 20)
          ..quadraticBezierTo(5, 22, 7, 22)
          ..lineTo(17, 22)
          ..quadraticBezierTo(19, 22, 19, 20)
          ..lineTo(19, 6.3)
          ..quadraticBezierTo(19, 4.6, 17.5, 4.6)
          ..lineTo(15, 4.6);
        canvas.drawPath(board, pen);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(9, 2.5, 6, 4),
            const Radius.circular(1.1),
          ),
          pen,
        );
        final tick = Path()
          ..moveTo(8.4, 13.4)
          ..lineTo(11.1, 16.1)
          ..lineTo(15.7, 11.5);
        canvas.drawPath(tick, pen);
        break;
      case _ProductActionKind.printer:
        // Classic line-art printer, not the old QR-code symbol.
        canvas.drawPath(
          Path()
            ..moveTo(6, 9)
            ..lineTo(6, 3)
            ..lineTo(18, 3)
            ..lineTo(18, 9),
          pen,
        );
        final housing = Path()
          ..moveTo(6, 18)
          ..lineTo(5, 18)
          ..quadraticBezierTo(3, 18, 3, 16)
          ..lineTo(3, 11)
          ..quadraticBezierTo(3, 9, 5, 9)
          ..lineTo(19, 9)
          ..quadraticBezierTo(21, 9, 21, 11)
          ..lineTo(21, 16)
          ..quadraticBezierTo(21, 18, 19, 18)
          ..lineTo(18, 18);
        canvas.drawPath(housing, pen);
        canvas.drawPath(
          Path()
            ..moveTo(6, 15)
            ..lineTo(18, 15)
            ..lineTo(18, 22)
            ..lineTo(6, 22)
            ..close(),
          pen,
        );
        canvas.drawCircle(const Offset(17, 12), 0.65, Paint()..color = color);
        break;
      case _ProductActionKind.ban:
        // Red circle with a diagonal line.
        canvas.drawCircle(const Offset(12, 12), 9, pen);
        canvas.drawLine(
          const Offset(5.65, 5.65),
          const Offset(18.35, 18.35),
          pen,
        );
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ProductActionGlyphPainter oldDelegate) =>
      kind != oldDelegate.kind || color != oldDelegate.color;
}

class ProductPicture extends StatefulWidget {
  final Product product;
  final BoxFit fit;
  const ProductPicture(this.product, {super.key, this.fit = BoxFit.contain});
  @override
  State<ProductPicture> createState() => _ProductPictureState();
}

/// Flutter caches a decoded photo by its byte list. A list scrolled away and
/// back must get the same list, or the photo is decoded again (blank for a
/// moment) and kept twice in memory. Photos are at most 40 KB each.
final _photoBytes = <String, Uint8List>{};

Uint8List? _decodedPhoto(String image) {
  final known = _photoBytes.remove(image);
  try {
    final bytes = known ?? base64Decode(image);
    _photoBytes[image] = bytes; // Last used goes to the end.
    if (_photoBytes.length > 300) _photoBytes.remove(_photoBytes.keys.first);
    return bytes;
  } on FormatException {
    return null;
  }
}

class _ProductPictureState extends State<ProductPicture> {
  String? _source;
  Uint8List? _bytes;

  Product get product => widget.product;

  Uint8List? _imageBytes() {
    final image = product.images.firstOrNull;
    if (image != _source) {
      _source = image;
      _bytes = image == null ? null : _decodedPhoto(image);
    }
    return _bytes;
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: _imageBytes() != null
        ? Image.memory(
            _bytes!,
            fit: widget.fit,
            width: double.infinity,
            errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
          )
        : Container(
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: product.supplier == 'Prime'
                    ? [const Color(0xFFE8E9E8), const Color(0xFFB5C0C5)]
                    : product.supplier == 'Đồng Tâm'
                    ? [const Color(0xFF8E969D), const Color(0xFFD8DDE1)]
                    : [const Color(0xFFF1E9D9), const Color(0xFFD0BEA6)],
              ),
            ),
            child: Center(
              // Anh dai dien thu gon 66x66: co gian noi dung de tranh
              // RenderFlex overflow khi ten kich thuoc dai.
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.grid_on,
                        size: 32,
                        color: Colors.white70,
                      ),
                      Text(
                        product.size,
                        maxLines: 1,
                        style: const TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
  );
}

// A sold-out product with history is not a product awaiting its first receipt.
bool _needsInitialStock(ShopController shop, Product product) =>
    product.active && !product.deleted && !product.archivedFromLists &&
    product.stock == 0 && !shop.data.hasProductHistory(product);

String _catalogAvailability(ShopController shop, Product product) =>
    _needsInitialStock(shop, product) ? 'Chưa nhập kho' : productAvailability(product);

/// Giá vốn đã ghi trong lô có ngày nhập mới nhất.
/// KHÔNG coi đây là giá nhập hóa đơn hay giá vốn bình quân gia quyền.
/// Không có lô hợp lệ => trả về null, không tự điền giá 0.
int? latestRecordedLotCost(Product product) {
  DateTime? newestDate;
  int? newestCost;
  for (final lot in product.lots) {
    final date = DateTime.tryParse(lot['date']?.toString() ?? '');
    final rawCost = lot['cost'];
    if (date == null || rawCost is! num || !rawCost.isFinite || rawCost <= 0) {
      continue;
    }
    if (newestDate == null || date.isAfter(newestDate)) {
      newestDate = date;
      newestCost = rawCost.round();
    }
  }
  return newestCost;
}

// Advisory only: compare base-unit prices to a known reference lot cost.
// Never use this as a checkout block or as the realized FIFO profit.
Widget _saleCostWarning(int salePrice, int? cost, {bool initial = false}) {
  if (salePrice <= 0 || cost == null || cost <= 0 || salePrice >= cost) {
    return const SizedBox.shrink();
  }
  return Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.warning_amber_rounded, color: Color(0xFFB45309), size: 17),
        const SizedBox(width: 6),
        Expanded(child: Text(
          initial ? 'Giá bán thấp hơn giá nhập' : 'Giá bán thấp hơn vốn lô gần nhất',
          style: const TextStyle(color: Color(0xFF92400E), fontSize: 12),
        )),
      ],
    ),
  );
}

/// Nhãn màu vàng phân biệt giá vốn ghi theo lô và giá bán thực tế.
/// Chỉ dùng cho nhân viên trong app, không đưa lên hóa đơn khách hàng.
Widget productLotCostBadge(Product product) {
  final cost = latestRecordedLotCost(product);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF2D6),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'GIÁ VỐN LÔ GẦN NHẤT',
          style: TextStyle(
            color: Color(0xFF805500),
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          cost == null ? 'Chưa có dữ liệu' : '${money(cost)} / ${product.unit}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xFF493000),
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );
}

class ProductsPage extends StatefulWidget {
  const ProductsPage({super.key});
  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  bool dense = !VlxdDisplayPreferences.instance.comfortableDensity;
  // Presentation-only. Keep category/specification filters and their values intact.
  @override
  Widget build(BuildContext context) {
    final c = Get.find<ShopController>();
    if (MediaQuery.sizeOf(context).width < 600) {
      return VlxdMobileProductsView();
    }
    return ListView(
      padding: vlxdPagePadding(context),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: math.min(420, MediaQuery.sizeOf(context).width - 32),
              child: TextFormField(
                initialValue: c.query,
                decoration: const InputDecoration(
                  hintText:
                      'Tìm mã, tên, quy cách, nhà cung cấp (có hoặc không dấu)',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) {
                  c.query = v;
                  c.update();
                },
              ),
            ),
            FilledButton.icon(
              onPressed: () => editProduct(context),
              icon: const Icon(Icons.add),
              label: const Text('Thêm hàng'),
            ),
            Builder(builder: (anchor) => IconButton(
              tooltip: 'Lọc hàng hóa',
              onPressed: () => VlxdMobileProductsView.showFilters(anchor, c),
              icon: const Icon(Icons.tune),
            )),
            _catalogTools(context, c),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: dense ? 'Danh sách chi tiết' : 'Danh sách gọn',
              onPressed: () => setState(() => dense = !dense),
              icon: Icon(
                dense ? Icons.view_agenda_outlined : Icons.view_list_outlined,
              ),
            ),
            Text(
              '${c.catalogProducts.length} sản phẩm',
              style: const TextStyle(color: Colors.blueGrey, fontSize: 12),
            ),
          ],
        ),
        if (c.catalogCategory != 'Tất cả' ||
            c.group != 'Tất cả' ||
            c.catalogStatus != 'Đang bán')
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: hint(
              [
                c.catalogStatus,
                if (c.catalogCategory != 'Tất cả') c.catalogCategory,
                if (c.group != 'Tất cả') c.group,
              ].join(' • '),
            ),
          ),
        const SizedBox(height: 8),
        if (c.catalogProducts.isEmpty)
          const EmptyState(
            'Không tìm thấy sản phẩm',
            'Thử mã hoặc tên khác.',
            Icons.search_off,
          ),
        if (dense && _uiWideTable(context) && c.catalogProducts.isNotEmpty)
          _uiTableHeader(const ['Hàng hóa', 'SKU', 'Quy cách / hãng', 'Giá bán', 'Khả dụng', 'Giá vốn lô gần nhất'], const [5, 2, 3, 3, 3, 3], numeric: const {3, 4, 5}, expandable: true),
        VlxdPagedList<Product>(
          key: ValueKey(
            'catalog-${c.query}-${c.catalogCategory}-${c.group}-${c.catalogStatus}-$dense',
          ),
          items: c.catalogProducts,
          pageSize: dense ? 20 : 10,
          itemBuilder: (p) => dense
              ? _compactProduct(context, p)
              : Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: panel(
                    LayoutBuilder(
                      builder: (context, box) => Column(
                        children: [
                          Row(
                            children: [
                              SizedBox(
                                width: 66,
                                height: 66,
                                child: ProductPicture(p),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 16,
                                      ),
                                    ),
                                    hint(
                                      '${p.code} • ${p.size} • ${_catalogSupplierLabel(c.data, p)}',
                                    ),
                                    if (_needsInitialStock(c, p))
                                      const Text('Chưa nhập kho', style: TextStyle(color: Color(0xFFB45309), fontSize: 12, fontWeight: FontWeight.w600)),
                                    if (p.deleted)
                                      hint('Đã xóa mềm • giữ mã SKU')
                                    else if (p.archivedFromLists)
                                      hint('Đã ẩn khỏi danh sách')
                                    else if (!p.active)
                                      hint('Ngừng kinh doanh'),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 12,
                                      runSpacing: 6,
                                      children: [
                                        productLotCostBadge(p),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Text(
                                              'GIÁ BÁN',
                                              style: TextStyle(
                                                color: blue,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            Text(
                                              '${money(p.price)} / ${p.unit}',
                                              style: const TextStyle(
                                                color: blue,
                                                fontSize: 17,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    hint(
                                      'Còn ${area(p.available)} ${p.unit}${p.hasPackConversion ? ' • ${NumberFormat('0.##', 'vi').format(p.available / p.ratio)} ${p.secondaryUnit} (${conversionHint(p)})' : ''}',
                                    ),
                                    if (p.note.isNotEmpty)
                                      Text(
                                        'Lưu ý: ${p.note}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF657993),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (box.maxWidth > 700) actions(context, p),
                            ],
                          ),
                          if (box.maxWidth <= 700)
                            Align(
                              alignment: Alignment.centerRight,
                              child: actions(context, p),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  // Keep the original four product action glyphs below unchanged.
  // Detail content uses natural height; desktop = 3 columns, smaller widths wrap.
  Widget _compactProduct(BuildContext context, Product p) {
    final cost = latestRecordedLotCost(p);
    final wide = _uiWideTable(context);
    final availability = _catalogAvailability(Get.find<ShopController>(), p);

    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: Color(0xFFDCE5F0)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: ExpansionTile(
        key: PageStorageKey('compact-product-${p.id}'),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        childrenPadding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
        leading: wide ? null : SizedBox(width: 40, height: 40, child: ProductPicture(p)),
        title: wide ? _uiColumns([
          Row(children: [SizedBox(width: 36, height: 36, child: ProductPicture(p)), const SizedBox(width: 7), Expanded(child: _uiCell(p.name, strong: true))]),
          _uiCell(p.code),
          _uiCell([p.size, _catalogSupplierLabel(Get.find<ShopController>().data, p)].where((v) => v.isNotEmpty).join(' • ')),
          _uiCell('${money(p.price)} / ${p.unit}', color: blue, strong: true, numeric: true),
          _uiCell('${area(p.available)} ${p.unit}\n$availability', color: availability == 'Còn hàng' ? VlxdPalette.success : VlxdPalette.warning, numeric: true),
          _uiCell(cost == null ? 'Chưa có dữ liệu' : '${money(cost)} / ${p.unit}', color: VlxdPalette.warning, numeric: true),
        ], const [5, 2, 3, 3, 3, 3], actions: actions(context, p)) : Text(
          p.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: wide ? null : Text(
          '${p.code} • ${money(p.price)}/${p.unit}\n'
          '$availability • Khả dụng ${area(p.available)} ${p.unit}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 720
                  ? 3
                  : constraints.maxWidth >= 430
                  ? 2
                  : 1;
              final factWidth =
                  (constraints.maxWidth - (columns - 1) * 12) / columns;
              return Wrap(
                alignment: WrapAlignment.start,
                spacing: 12,
                runSpacing: 7,
                children: [
                  _compactCatalogFact(
                    label: 'Quy cách / hãng',
                    value: [
                      p.size,
                      _catalogSupplierLabel(Get.find<ShopController>().data, p),
                    ].where((v) => v.isNotEmpty).join(' • '),
                    width: factWidth,
                  ),
                  if (p.hasPackConversion)
                    _compactCatalogFact(
                      label: 'Quy đổi',
                      value: conversionHint(p),
                      width: factWidth,
                    ),
                  _compactCatalogFact(
                    label: 'Giá vốn lô gần nhất',
                    value: cost == null
                        ? 'Chưa có dữ liệu'
                        : '${money(cost)} / ${p.unit}',
                    width: factWidth,
                    highlight: true,
                  ),
                ],
              );
            },
          ),
          if (p.deleted || p.archivedFromLists || !p.active)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                p.deleted
                    ? 'Đã xóa mềm'
                    : p.archivedFromLists
                    ? 'Đã ẩn khỏi danh sách'
                    : 'Ngừng kinh doanh',
                style: const TextStyle(color: Color(0xFFB45309), fontSize: 12),
              ),
            ),
          if (p.note.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Lưu ý: ${p.note}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF526579),
                  ),
                ),
              ),
            ),
          if (!wide) Align(alignment: Alignment.centerRight, child: actions(context, p)),
        ],
      ),
    );
  }

  Widget _compactCatalogFact({
    required String label,
    required String value,
    required double width,
    bool highlight = false,
  }) => SizedBox(
    width: width,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: highlight
                  ? const Color(0xFF805500)
                  : const Color(0xFF64748B),
            ),
          ),
          Text(
            value.isEmpty ? '—' : value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: highlight
                  ? const Color(0xFF805500)
                  : const Color(0xFF17345E),
            ),
          ),
        ],
      ),
    ),
  );

  Widget actions(BuildContext context, Product p) => Wrap(
    spacing: 2,
    children: [
      if (p.active && !p.deleted && !p.archivedFromLists) ...[
        // Keep four icon slots: first receipt replaces correction for new stock.
        IconButton(
          tooltip: 'Sửa sản phẩm',
          onPressed: () => editProduct(context, original: p),
          icon: const _ProductActionGlyph(
            _ProductActionKind.pencil,
            Color(0xFF1976D2),
          ),
        ),
        if (_needsInitialStock(Get.find<ShopController>(), p))
          IconButton(
            key: ValueKey('catalog-initial-receipt-${p.id}'),
            tooltip: 'Nhập kho ban đầu',
            onPressed: Get.find<ShopController>().busy ? null : () => receiveStock(context, p),
            icon: const Icon(Icons.add_box_outlined, color: blue),
          )
        else if (Get.find<ShopController>().actor?.canAdmin == true &&
            p.lots.isNotEmpty)
          IconButton(
            tooltip: 'Đính chính đơn vị nhập nhầm (Admin)',
            onPressed: () => correctReceivedUnitDialog(context, p),
            icon: const _ProductActionGlyph(
              _ProductActionKind.clipboardCheck,
              Color(0xFFD97706),
            ),
          ),
        IconButton(
          tooltip: 'Mã vạch & In',
          onPressed: () => showBarcode(context, p),
          icon: const _ProductActionGlyph(
            _ProductActionKind.printer,
            Color(0xFF0D9488),
          ),
        ),
        IconButton(
          tooltip: 'Ngừng kinh doanh (không xóa dữ liệu)',
          onPressed: () => archiveProductDialog(context, p),
          icon: const _ProductActionGlyph(
            _ProductActionKind.ban,
            Color(0xFFDC2626),
          ),
        ),
      ] else if (p.deleted) ...[
        if (Get.find<ShopController>().actor?.canAdmin == true)
          TextButton.icon(
            icon: const Icon(Icons.restore),
            label: const Text('Khôi phục xóa nhầm'),
            onPressed: () => restoreCatalogProduct(context, p, 'deleted'),
          ),
      ] else ...[
        if (p.archivedFromLists)
          TextButton.icon(
            icon: const Icon(Icons.unarchive_outlined),
            label: const Text('Hiện lại'),
            onPressed: () => restoreCatalogProduct(context, p, 'archived'),
          )
        else
          TextButton.icon(
            icon: const Icon(Icons.restore),
            label: const Text('Kinh doanh lại'),
            onPressed: () => restoreCatalogProduct(context, p, 'inactive'),
          ),
      ],
    ],
  );
}

Future<void> restoreCatalogProduct(
  BuildContext context,
  Product p,
  String status,
) async {
  if (!await confirm(
    context,
    'Khôi phục ${p.name}?',
    'Dùng lại đúng mã SKU ${p.code}, giữ nguyên lịch sử và lô cũ.',
  )) {
    return;
  }
  await attempt(() async {
    final controller = Get.find<ShopController>();
    await controller.change((d, a) {
      if (status == 'deleted') {
        d.restoreDeletedProduct(p.id, a);
      } else if (status == 'archived') {
        d.unarchiveDiscontinuedProduct(p.id, a);
      } else {
        d.restoreProduct(p.id, a);
      }
    });
  });
}

String _catalogSupplierLabel(ShopData data, Product p) {
  final supplier = BusinessLedger.catalogSupplier(data, p);
  if (supplier == null) return p.supplier;
  return '${supplier['label']} · ${supplier['code']}';
}

Future<void> _assignCatalogSupplierCodes(BuildContext context, ShopController shop) async {
  if (shop.actor?.canAdmin != true || shop.busy) return;
  final actor = shop.actor;
  final epoch = shop.data.adminEpoch;
  final plan = BusinessLedger.catalogSupplierPlan(shop.data);
  final approved = await safeDialog<bool>(context: context, builder: (dialog) => AlertDialog(
    title: const Text('Gán mã NCC hàng hóa cũ'),
    content: SizedBox(width: 460, child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Tên khớp hồ sơ tự hiện mã. Hệ thống tự cấp mã khi online; dùng màn hình này để kiểm tra tên chưa rõ hoặc thử lại.'),
        if (shop.catalogSupplierAutoError != null) Text(shop.catalogSupplierAutoError!),
        const SizedBox(height: 8),
        Text('Tạo mới: ${plan.create.length} nhà cung cấp'),
        for (final name in plan.create) Text('• $name'),
        if (plan.review.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Cần đối chiếu thủ công (${plan.review.length}):'),
          for (final name in plan.review) Text('• $name'),
        ],
        const SizedBox(height: 8),
        const Text('Không đổi tồn kho, phiếu nhập cũ, công nợ hoặc quỹ.'),
      ],
    ))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Đóng')),
      FilledButton(onPressed: plan.create.isEmpty ? null : () => Navigator.pop(dialog, true),
        child: const Text('Tạo mã NCC')),
    ],
  ));
  if (approved != true || !context.mounted) return;
  await attempt(() async {
    await shop.verifyUnitCorrectionReady();
    var created = 0;
    for (var i = 0; i < plan.create.length; i += 5) {
      if (shop.actor != actor || shop.data.adminEpoch != epoch) {
        throw StateError('Phiên đã đổi. Kiểm tra các NCC đã tạo rồi mở lại.');
      }
      final batch = {for (final name in plan.create.skip(i).take(5)) name: newId()};
      created += await shop.change((d, a) => BusinessLedger.createCatalogSuppliers(d, a, batch));
    }
    Get.snackbar('Đã cập nhật', 'Tạo $created hồ sơ NCC. Mở Công nợ để kiểm tra.');
  });
}

Widget _catalogTools(BuildContext context, ShopController shop) =>
    PopupMenuButton<String>(
      tooltip: 'Thao tác danh mục',
      enabled: !shop.busy,
      onSelected: (value) async {
        switch (value) {
          case 'duplicate':
            await _duplicateCatalogProduct(context, shop);
          case 'bulk':
            await _bulkCatalogEdit(context, shop);
          case 'calculator':
            await _quantityCalculator(context);
          case 'supplier-codes':
            await _assignCatalogSupplierCodes(context, shop);
        }
      },
      itemBuilder: (_) => [
        if (shop.actor?.canAdmin == true)
          const PopupMenuItem(value: 'supplier-codes', child: Text('Đối chiếu mã NCC cũ')),
        const PopupMenuItem(value: 'duplicate', child: Text('Nhân bản hàng hóa')),
        const PopupMenuItem(value: 'bulk', child: Text('Chỉnh sửa hàng loạt')),
        const PopupMenuItem(value: 'calculator', child: Text('Tính số lượng VLXD')),
      ],
    );

Future<void> _duplicateCatalogProduct(
  BuildContext context,
  ShopController shop,
) async {
  final products = shop.catalogProducts
      .where((p) => p.active && !p.deleted && !p.archivedFromLists)
      .toList();
  final source = await safeDialog<Product>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Chọn hàng để nhân bản'),
      content: SizedBox(
        width: 400,
        height: 310,
        child: products.isEmpty
            ? const Center(child: Text('Bộ lọc chưa có hàng đang bán.'))
            : ListView.builder(
                itemCount: products.length,
                itemBuilder: (_, index) {
                  final product = products[index];
                  return ListTile(
                    title: Text(product.name),
                    subtitle: Text(product.code),
                    onTap: () => Navigator.pop(dialog, product),
                  );
                },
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
  if (source != null && context.mounted) {
    await editProduct(context, duplicateFrom: source);
  }
}

Future<void> _bulkCatalogEdit(BuildContext context, ShopController shop) async {
  final products = shop.catalogProducts
      .where((p) => p.active && !p.deleted && !p.archivedFromLists)
      .toList();
  final labels = {
    'price': 'Giá bán',
    if (shop.actor?.canAdmin == true) 'category': 'Nhóm hàng',
    'supplier': 'Nhà cung cấp',
  };
  final selected = <String>{};
  final input = TextEditingController();
  var fieldName = 'price';
  var saving = false;
  List<(Product, Product)>? preview;
  try {
    await safeDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, set) => AlertDialog(
          title: const Text('Chỉnh sửa hàng loạt'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (preview != null) ...[
                    Text('Xem trước ${preview!.length} thay đổi'),
                    for (final (old, next) in preview!)
                      ListTile(
                        title: Text(old.name),
                        subtitle: Text(switch (fieldName) {
                          'price' =>
                            '${money(old.price)} → ${money(next.price)}',
                          'category' =>
                            '${ProductDiscovery.suggestedCategory(old)} → ${ProductDiscovery.suggestedCategory(next)}',
                          _ => '${old.supplier} → ${next.supplier}',
                        }),
                      ),
                  ] else ...[
                    DropdownButtonFormField<String>(
                      initialValue: fieldName,
                      items: [
                        for (final entry in labels.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          input.clear();
                          set(() => fieldName = value);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    field(
                      input,
                      labels[fieldName]!,
                      moneyInput: fieldName == 'price',
                    ),
                    Text('Đã chọn ${selected.length}/12 hàng'),
                    if (products.isEmpty)
                      const Text('Bộ lọc chưa có hàng đang bán.'),
                    SizedBox(
                      height: 224,
                      child: ListView.builder(
                        itemCount: products.length,
                        itemBuilder: (_, index) {
                          final product = products[index];
                          final checked = selected.contains(product.id);
                          return CheckboxListTile(
                            dense: true,
                            title: Text(product.name),
                            subtitle: Text(product.code),
                            value: checked,
                            onChanged: !checked && selected.length == 12
                                ? null
                                : (value) {
                                    set(() {
                                      if (value == true) {
                                        selected.add(product.id);
                                      } else {
                                        selected.remove(product.id);
                                      }
                                    });
                                  },
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving
                  ? null
                  : () {
                      if (preview == null) {
                        Navigator.pop(dialog);
                      } else {
                        set(() => preview = null);
                      }
                    },
              child: Text(preview == null ? 'Hủy' : 'Quay lại'),
            ),
            FilledButton(
              onPressed: saving || selected.isEmpty
                  ? null
                  : () => attempt(() async {
                      if (preview == null) {
                        final value = input.text.trim();
                        final price = fieldName == 'price' ? whole(value) : 0;
                        if ((fieldName == 'price' &&
                                (price <= 0 || price > 1000000000)) ||
                            (fieldName == 'category' && value.length > 80) ||
                            (fieldName == 'supplier' && value.length > 200)) {
                          throw ArgumentError(
                            'Kiểm tra lại nội dung cập nhật.',
                          );
                        }
                        final changes = <(Product, Product)>[];
                        for (final product in products.where(
                          (p) => selected.contains(p.id),
                        )) {
                          final old = Product.fromJson(
                            jsonDecode(jsonEncode(product.toJson())),
                          )..categoryLabel = product.categoryLabel;
                          final next = Product.fromJson(old.toJson())
                            ..categoryLabel = old.categoryLabel;
                          switch (fieldName) {
                            case 'price':
                              next.price = price;
                            case 'category':
                              next.categoryLabel = value;
                            default:
                              next.supplier = value;
                          }
                          if (old.categoryLabel != next.categoryLabel ||
                              jsonEncode(old.toJson()) !=
                                  jsonEncode(next.toJson())) {
                            changes.add((old, next));
                          }
                        }
                        if (changes.isEmpty) {
                          throw StateError('Không có thay đổi để lưu.');
                        }
                        set(() => preview = changes);
                        return;
                      }
                      final changes = preview!;
                      set(() => saving = true);
                      try {
                        final ids = [for (final _ in changes) newId()];
                        await shop.change((data, actor) {
                          for (var i = 0; i < changes.length; i++) {
                            final (expected, next) = changes[i];
                            if (fieldName == 'category') {
                              final current = data.product(expected.id);
                              if (current.categoryLabel !=
                                      expected.categoryLabel ||
                                  !current.active ||
                                  current.deleted ||
                                  current.archivedFromLists) {
                                throw StateError(
                                  'Hàng hoặc nhóm đã thay đổi. Hãy xem trước lại.',
                                );
                              }
                              _recordCatalogGroup(
                                data,
                                actor,
                                id: ids[i],
                                product: current,
                                value: next.categoryLabel,
                              );
                            } else {
                              data.saveProduct(next, actor, expected: expected);
                            }
                          }
                        });
                        if (dialog.mounted) Navigator.pop(dialog);
                      } finally {
                        if (dialog.mounted) set(() => saving = false);
                      }
                    }),
              child: Text(preview == null ? 'Xem trước' : 'Lưu thay đổi'),
            ),
          ],
        ),
      ),
    );
  } finally {
    input.dispose();
  }
}

void _recordCatalogGroup(
  ShopData data,
  Actor actor, {
  required String id,
  required Product product,
  required String value,
}) {
  if (value == product.categoryLabel) return;
  if (value.length > 80) throw ArgumentError('Tên nhóm hàng tối đa 80 ký tự.');
  BusinessLedger.add(
    data,
    actor,
    id: id,
    kind: 'productGroup',
    ref: product.id,
    label: 'Nhóm hàng',
    amount: 0,
    method: 'none',
    note: value,
    date: BusinessLedger.today(),
  );
  product.categoryLabel = value;
}

Future<void> archiveProductDialog(BuildContext context, Product p) async {
  final c = Get.find<ShopController>();
  if (c.busy) return;

  // Không tự động làm thay đổi giỏ hàng đã chuẩn bị hoặc đã lưu Outbox.
  if (c.cart.any((line) => line.productId == p.id)) {
    await attempt(() async {
      throw StateError(
        'Sản phẩm đang nằm trong giỏ hàng. '
        'Kiểm tra và xử lý đơn hàng trước khi ngừng kinh doanh.',
      );
    });
    return;
  }

  if (!await confirm(
    context,
    'Xóa / ngừng bán ${p.name}?',
    'Sản phẩm sẽ ẩn khỏi danh sách bán hàng. '
        'Tồn kho và hóa đơn cũ vẫn được giữ. '
        'Sản phẩm đang được giữ cho khách phải giải phóng trước.',
  )) {
    return;
  }
  if (!context.mounted) return;

  await attempt(() async {
    // Kiểm tra lại sau khi người dùng xác nhận và ngay trước khi ghi.
    await c.change((d, a) {
      if (c.cart.any((line) => line.productId == p.id)) {
        throw StateError(
          'Sản phẩm vừa có trong giỏ hàng. '
          'Không thể ngừng kinh doanh lúc này.',
        );
      }
      return d.archiveProduct(p.id, a);
    });
    // Không dùng c.cart.removeWhere(): không thay đổi giỏ hàng ngầm.
  });
}

Future<bool> editProduct(
  BuildContext context, {
  Product? original,
  Product? duplicateFrom,
  String suggestedName = '',
}) async {
  final c = Get.find<ShopController>();
  final id = original?.id ?? newId();
  final p = duplicateFrom != null
      ? (Product.fromJson({
          ...duplicateFrom.toJson(),
          'id': id,
          'code': 'SP-${id.substring(0, 12)}',
          'name': '${duplicateFrom.name} (bản sao)',
          'active': true,
          'deleted': false,
          'archivedFromLists': false,
          'lots': <Json>[],
        })..categoryLabel = duplicateFrom.categoryLabel)
      : original == null
      ? Product(
          id: id,
          code: 'SP-${id.substring(0, 12)}',
          name: suggestedName,
          size: '',
          supplier: '',
          price: 0,
          ratio: 0,
          minimum: 0,
        )
      : (Product.fromJson(jsonDecode(jsonEncode(original.toJson())))
          ..categoryLabel = original.categoryLabel);
  final reverseInitially = p.hasPackConversion && p.ratio < productUnitScale;
  final code = TextEditingController(text: p.code),
      name = TextEditingController(text: p.name),
      size = TextEditingController(text: p.size.trim() == 'm³' ? '' : p.size),
      unit = TextEditingController(text: p.unit),
      secondaryUnit = TextEditingController(
        text: p.secondaryUnitLabel.isNotEmpty
            ? p.secondaryUnitLabel
            : (p.isBulk ? '' : 'thùng'),
      ),
      supplier = TextEditingController(text: p.supplier),
      category = TextEditingController(text: p.categoryLabel),
      price = TextEditingController(
        text: original == null && duplicateFrom == null ? '' : '${p.price}',
      ),
      ratio = TextEditingController(
        text: p.ratio == 0
            ? ''
            : reverseInitially
            ? '${productUnitScale / p.ratio}'
            : '${p.ratio / productUnitScale}',
      ),
      minimum = TextEditingController(
        text: p.minimum == 0 ? '' : '${p.minimum / 10000}',
      ),
      note = TextEditingController(text: p.note);
  final initialQty = TextEditingController();
  final initialCost = TextEditingController();
  final initialPaid = TextEditingController();
  final initialReceiptId = newId();
  final openedEpoch = c.data.adminEpoch;
  final openedActor = c.actor?.id;
  final canSettle = c.actor?.canAdmin == true;
  final resolvedSupplier = BusinessLedger.catalogSupplier(c.data, p);
  Json? selectedSupplier = resolvedSupplier?['active'] == true ? resolvedSupplier : null;
  var receiveNow = original == null;
  var initialByPack = false;
  var initialReceiptDate = DateTime.now();
  String? initialSettlement = canSettle ? null : 'untracked';
  final initialSettlementKey = GlobalKey();
  var initialSettlementSubmitted = false;
  var initialMethod = 'cash';
  var reverseConversion = reverseInitially;
  var saving = false;
  String typedState() => jsonEncode([
    for (final field in [
      code, name, size, unit, secondaryUnit, supplier, category, price, ratio,
      minimum, note, initialQty, initialCost, initialPaid,
    ])
      field.text,
    p.images,
    selectedSupplier?['id'],
  ]);
  final openedState = typedState();

  double enteredConversion() {
    final entered = ratio.text.trim().isEmpty ? 0.0 : decimal(ratio.text);
    return reverseConversion && entered > 0 ? 1 / entered : entered;
  }

  void resetInitialUnit() {
    if (original != null) return;
    initialByPack = false;
    initialQty.clear();
    initialCost.clear();
    initialPaid.clear();
  }

  bool canUseInitialPack() {
    final r = enteredConversion();
    final secondary = canonicalProductUnit(secondaryUnit.text);
    return r.isFinite && r >= 0.0001 && r <= 10000 &&
        secondary.isNotEmpty && secondary != canonicalProductUnit(unit.text);
  }

  String receiptUnit() => initialByPack && canUseInitialPack()
      ? canonicalProductUnit(secondaryUnit.text) : canonicalProductUnit(unit.text);

  ({int quantity, int cost, int total}) initialAmounts(int packRatio, bool byPack) {
    final n = decimal(initialQty.text);
    final enteredCost = whole(initialCost.text);
    if (!n.isFinite || n <= 0 || n > 10000000000 || enteredCost <= 0 || enteredCost > 1000000000000) {
      throw ArgumentError('Số lượng và giá nhập phải lớn hơn 0.');
    }
    final quantity = baseQuantityFromInput(quantity: n, packRatio: packRatio, byPack: byPack);
    final cost = baseUnitCostFromInput(enteredUnitCost: enteredCost, packRatio: packRatio, byPack: byPack);
    if (quantity > 10000000000 || cost <= 0 || cost > 1000000000) {
      throw ArgumentError('Số lượng hoặc giá vốn vượt giới hạn.');
    }
    final total = lineMoney(quantity, cost);
    if (total <= 0 || total > 1000000000000) {
      throw ArgumentError('Tổng tiền nhập không hợp lệ.');
    }
    return (quantity: quantity, cost: cost, total: total);
  }
  String? saveError;
  final editorScroll = ScrollController();
  Widget paired(BuildContext ctx, Widget left, Widget right) {
    final wide = MediaQuery.sizeOf(ctx).width >= 920 &&
        MediaQuery.textScalerOf(ctx).scale(14) <= 16;
    return wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left),
              const SizedBox(width: 16),
              Expanded(child: right),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [left, right],
          );
  }
  try {
    final saved = await safeDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => _SaveDialog(
        key: const ValueKey('product-editor-dialog'),
        saving: saving, error: saveError,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
        title: Text(
          duplicateFrom != null
              ? 'Nhân bản hàng hóa'
              : original == null
              ? 'Thêm sản phẩm'
              : 'Chi tiết sản phẩm',
        ),
        content: SizedBox(
          width: 760,
          child: Scrollbar(
            controller: editorScroll,
            thumbVisibility: true,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(ctx).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                key: const ValueKey('product-editor-scroll'),
                controller: editorScroll,
                padding: const EdgeInsets.fromLTRB(2, 10, 14, 16),
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (original == null) SwitchListTile(
                  key: const ValueKey('initial-receipt-toggle'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(receiveNow ? 'Nhập kho ngay' : 'Nhập kho sau'),
                  subtitle: Text(receiveNow
                      ? 'Lưu hàng hóa và phiếu nhập cùng lúc.'
                      : 'Chỉ tạo mã hàng. Có thể nhập kho sau khi lưu.'),
                  value: receiveNow,
                  onChanged: saving ? null : (v) => set(() => receiveNow = v),
                ),
                if (original == null)
                  field(name, 'Tên sản phẩm', onChanged: (_) => set(() {})),
                field(
                  code,
                  'Mã sản phẩm / mã vạch',
                  onChanged: (_) => set(() {}),
                  helperText: 'Mã được gợi ý tự động.',
                ),
                if (original != null)
                  field(name, 'Tên sản phẩm', onChanged: (_) => set(() {})),
                paired(
                  ctx,
                  field(
                    size,
                    'Kích thước / quy cách (tùy chọn)',
                    onChanged: (_) => set(() {}),
                  ),
                  field(
                    unit,
                    'Đơn vị (ví dụ: cái, viên, m², m³)',
                    onChanged: (_) => set(resetInitialUnit),
                  ),
                ),
                if (original == null) ...[
                  Builder(
                    builder: (ctx) {
                      final suggestions = ProductDiscovery.suggest(
                        products: c.data.products,
                        name: name.text,
                        code: code.text,
                        specification: size.text,
                        unit: unit.text,
                        supplier: supplier.text,
                        excludeId: p.id,
                      );
                      if (suggestions.isEmpty) return const SizedBox.shrink();
                      return Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF7E5),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Có thể sản phẩm đã tồn tại:',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 5),
                            const Text(
                              'Hãy đối chiếu tên, quy cách, đơn vị và nhà cung cấp. '
                              'Nhà cung cấp khác chưa chắc là hàng khác hãng.',
                            ),
                            for (final suggestion in suggestions) ...[
                              const Divider(height: 14),
                              Text(
                                suggestion.product.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Mã: ${suggestion.product.code} • '
                                '${suggestion.product.size} • ${suggestion.product.unit}',
                              ),
                              Text(
                                'Nhà cung cấp: ${suggestion.product.supplier.isEmpty ? 'Chưa ghi' : suggestion.product.supplier} '
                                '• Tồn: ${area(suggestion.product.stock)} ${suggestion.product.unit}',
                              ),
                              Text(
                                suggestion.explanation,
                                style: const TextStyle(
                                  color: Color(0xFF76500B),
                                ),
                              ),
                              if (suggestion.product.deleted ||
                                  suggestion.product.archivedFromLists ||
                                  !suggestion.product.active)
                                const Text(
                                  'Sản phẩm đã ngừng/ẩn/xóa mềm. '
                                  'Hãy khôi phục trước khi nhập hàng.',
                                ),
                              Wrap(
                                spacing: 8,
                                children: [
                                  TextButton.icon(
                                    onPressed: saving
                                        ? null
                                        : () async {
                                            await editProduct(ctx, original: c.data.product(suggestion.product.id));
                                            if (ctx.mounted) set(() {});
                                          },
                                    icon: const Icon(
                                      Icons.open_in_new_outlined,
                                    ),
                                    label: const Text('Mở sản phẩm cũ'),
                                  ),
                                  if (!suggestion.product.active ||
                                      suggestion.product.deleted ||
                                      suggestion.product.archivedFromLists)
                                    TextButton.icon(
                                      onPressed: saving
                                          ? null
                                          : () async {
                                              final item = c.data.product(suggestion.product.id);
                                              await restoreCatalogProduct(ctx, item, item.deleted ? 'deleted'
                                                  : item.archivedFromLists ? 'archived' : 'inactive');
                                              if (ctx.mounted) set(() {});
                                            },
                                      icon: const Icon(Icons.restore_outlined),
                                      label: const Text('Khôi phục mã cũ'),
                                    ),
                                  if (suggestion.product.active &&
                                      !suggestion.product.deleted &&
                                      !suggestion.product.archivedFromLists)
                                    TextButton.icon(
                                      onPressed: saving
                                          ? null
                                          : () async {
                                              final item = c.data.products.where((v) => v.id == suggestion.product.id).firstOrNull;
                                              if (item == null || !item.active || item.deleted || item.archivedFromLists) {
                                                set(() => saveError = 'Chưa lưu. Hàng hóa đã ngừng bán hoặc bị ẩn. Khôi phục mã hàng trước khi nhập.');
                                                return;
                                              }
                                              final received = await receiveStock(ctx, item);
                                              if (received && ctx.mounted) Navigator.pop(ctx, false);
                                            },
                                      icon: const Icon(Icons.add_box_outlined),
                                      label: const Text('Dùng lại & nhập kho'),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ],
                field(
                  price,
                  'Giá bán đ/${canonicalProductUnit(unit.text)}',
                  moneyInput: true,
                ),
                if (original != null && original.lots.isNotEmpty)
                  ListenableBuilder(
                    listenable: price,
                    builder: (context, _) =>
                        canonicalProductUnit(unit.text) == original.unit
                        ? _saleCostWarning(whole(price.text), latestRecordedLotCost(original))
                        : const SizedBox.shrink(),
                  ),
                _supplierPicker(ctx, c, selected: selectedSupplier, legacyName: supplier.text,
                  enabled: !saving, onChanged: (row) => set(() {
                    selectedSupplier = row;
                    supplier.text = row?['label'] as String? ?? '';
                  })),
                if (selectedSupplier == null && supplier.text.isNotEmpty)
                  hint('Tên NCC cũ: ${supplier.text} · Chọn hồ sơ nếu nhập hàng mua mới.'),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.fromLTRB(2, 12, 2, 8),
                  expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                  maintainState: true,
                  leading: const Icon(Icons.tune),
                  title: const Text('Đơn vị phụ, nhóm hàng, ảnh và tùy chọn'),
                  children: [
                    if (c.actor?.canAdmin == true) field(category, 'Nhóm hàng'),
                    field(
                      secondaryUnit,
                      'Đơn vị phụ (nếu có)',
                      onChanged: (_) => set(() { if (initialByPack) resetInitialUnit(); }),
                    ),
                    field(
                      ratio,
                      reverseConversion
                          ? '1 ${canonicalProductUnit(unit.text).isEmpty ? 'đơn vị chính' : canonicalProductUnit(unit.text)} = bao nhiêu ${canonicalProductUnit(secondaryUnit.text).isEmpty ? 'đơn vị phụ' : canonicalProductUnit(secondaryUnit.text)}?'
                          : '1 ${canonicalProductUnit(secondaryUnit.text).isEmpty ? 'đơn vị phụ' : canonicalProductUnit(secondaryUnit.text)} = bao nhiêu ${canonicalProductUnit(unit.text).isEmpty ? 'đơn vị chính' : canonicalProductUnit(unit.text)}?',
                      number: true,
                      onChanged: (_) => set(() { if (initialByPack) resetInitialUnit(); }),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Đổi chiều quy đổi'),
                      value: reverseConversion,
                      onChanged: (v) {
                        final current = decimal(ratio.text);
                        if (current.isFinite && current > 0) {
                          ratio.text = (1 / current).toString();
                        }
                        set(() {
                          if (initialByPack) resetInitialUnit();
                          reverseConversion = v;
                        });
                      },
                    ),
                    hint(
                      'VD: 1 thùng = 5 cái. '
                      'Chiều ngược: 1 bao = 25 kg. '
                      'Một đơn vị thì để trống hệ số. '
                      'Không tự quy đổi các chứng từ cũ.',
                    ),
                    SizedBox(
                      key: const ValueKey('vlxd-low-stock-space-v1'),
                      height: MediaQuery.sizeOf(ctx).width < 600 ? 12 : 16,
                    ),
                    field(minimum, 'Báo tồn thấp (tùy chọn)', number: true),
                    TextField(
                      controller: note,
                      minLines: 2,
                      maxLines: 5,
                      maxLength: 1000,
                      decoration: const InputDecoration(
                        labelText: 'Lưu ý (tùy chọn)',
                        hintText: 'VD: 5 tấm = 3,6 m²',
                        helperText: 'Ghi chú không tự tính.',
                        helperMaxLines: 3,
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        alignLabelWithHint: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 18,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    hint(
                      'Nhập số lượng đúng đơn vị. Đổi đơn vị không tự đổi tồn.',
                    ),
                    const SizedBox(height: 12),
                    hint('Ảnh đầu là ảnh chính • Tối đa 11 ảnh • Chạm để sửa'),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (int i = 0; i < p.images.length; i++)
                          InkWell(
                            onTap: saving
                                ? null
                                : () => attempt(() async {
                                    final action = await safeDialog<String>(
                                      context: ctx,
                                      builder: (dctx) => SimpleDialog(
                                        title: const Text('Chỉnh ảnh'),
                                        children: [
                                          SimpleDialogOption(
                                            onPressed: () =>
                                                Navigator.pop(dctx, 'replace'),
                                            child: const Text('Đổi ảnh'),
                                          ),
                                          SimpleDialogOption(
                                            onPressed: () =>
                                                Navigator.pop(dctx, 'primary'),
                                            child: const Text(
                                              'Chọn làm ảnh đại diện',
                                            ),
                                          ),
                                          SimpleDialogOption(
                                            onPressed: () =>
                                                Navigator.pop(dctx, 'delete'),
                                            child: const Text('Xóa ảnh'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (action == 'delete') {
                                      set(() => p.images.removeAt(i));
                                    }
                                    if (action == 'primary') {
                                      set(() {
                                        final img = p.images.removeAt(i);
                                        p.images.insert(0, img);
                                      });
                                    }
                                    if (action == 'replace') {
                                      final image = await pickImage();
                                      if (image != null && ctx.mounted) {
                                        set(() => p.images[i] = image);
                                      }
                                    }
                                  }),
                            child: SizedBox(
                              width: 82,
                              height: 82,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(
                                  base64Decode(p.images[i]),
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                        if (p.images.length < 11)
                          IconButton.filledTonal(
                            onPressed: saving
                                ? null
                                : () => attempt(() async {
                                    final image = await pickImage();
                                    if (image != null && ctx.mounted) {
                                      set(() => p.images.add(image));
                                    }
                                  }),
                            icon: const Icon(
                              Icons.add_photo_alternate_outlined,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                if (original == null && receiveNow) ...[
                  const Divider(height: 24),
                  Row(children: [
                    const Icon(Icons.add_box_outlined, color: blue),
                    const SizedBox(width: 8),
                    Expanded(child: titleText('Nhập kho ban đầu', size: 16)),
                  ]),
                    TextButton.icon(
                      key: const ValueKey('initial-receipt-date'),
                      onPressed: saving ? null : () async {
                        final selected = await showDatePicker(
                          context: ctx,
                          initialDate: initialReceiptDate,
                          firstDate: DateTime(2000),
                          lastDate: DateTime.now(),
                        );
                        if (selected != null && ctx.mounted) {
                          set(() => initialReceiptDate = selected);
                        }
                      },
                      icon: const Icon(Icons.calendar_month),
                      label: Text('Ngày nhập: ${DateFormat('dd/MM/yyyy').format(initialReceiptDate)}'),
                    ),
                    if (canUseInitialPack())
                      DropdownButtonFormField<bool>(
                        key: ValueKey('initial-receipt-unit-${unit.text}-${secondaryUnit.text}-$initialByPack'),
                        initialValue: initialByPack,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Đơn vị nhập'),
                        items: [
                          DropdownMenuItem(value: false, child: Text(canonicalProductUnit(unit.text), overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(value: true, child: Text(canonicalProductUnit(secondaryUnit.text), overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: saving ? null : (v) => set(() {
                          if (v != null && v != initialByPack) {
                            // Never reinterpret an already entered quantity or cost.
                            initialQty.clear();
                            initialCost.clear();
                            initialPaid.clear();
                            initialByPack = v;
                          }
                        }),
                      ),
                    const SizedBox(height: 8),
                    paired(ctx,
                      field(initialQty, 'SL nhập (${receiptUnit()})', number: true, enabled: !saving),
                      field(initialCost, 'Giá nhập (đ/${receiptUnit()})', moneyInput: true, enabled: !saving),
                    ),
                    const SizedBox(height: 12),
                    if (canSettle) ...[
                      _receiptSettlementField(
                        fieldKey: initialSettlementKey, value: initialSettlement,
                        showError: initialSettlementSubmitted,
                        onChanged: saving ? null : (v) => set(() => initialSettlement = v!),
                      ),
                      const SizedBox(height: 10),
                      if (initialSettlement != null && initialSettlement != 'untracked') ...[
                        if (initialSettlement == 'partial')
                          field(initialPaid, 'Đã trả (đ)', moneyInput: true, enabled: !saving),
                        if (initialSettlement != 'debt')
                          DropdownButtonFormField<String>(
                            initialValue: initialMethod,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Trả bằng'),
                            items: const [
                              DropdownMenuItem(value: 'cash', child: Text('Tiền mặt')),
                              DropdownMenuItem(value: 'bank', child: Text('Ngân hàng')),
                            ],
                            onChanged: saving ? null : (v) => set(() => initialMethod = v!),
                          ),
                      ],
                    ],
                    ListenableBuilder(
                      listenable: Listenable.merge([initialQty, initialCost, initialPaid, price]),
                      builder: (context, _) {
                        try {
                          final usePack = initialByPack && canUseInitialPack();
                          final amounts = initialAmounts(usePack ? areaUnits(enteredConversion()) : 0, usePack);
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _receiptTotals(
                                baseUnit: canonicalProductUnit(unit.text),
                                byPack: usePack, quantity: amounts.quantity,
                                cost: amounts.cost, total: amounts.total,
                                settlement: initialSettlement, paid: whole(initialPaid.text),
                              ),
                              _saleCostWarning(whole(price.text), amounts.cost, initial: true),
                            ],
                          );
                        } catch (_) {
                          return const SizedBox.shrink();
                        }
                      },
                    ),
                    if (c.isLive) hint('Tạo mã hàng mới cần kết nối máy chủ.'),
                ],
                const SizedBox(height: 16),
                if (p.lots.isNotEmpty) ...[
                  titleText('Lô hàng và ngày nhập', size: 16),
                  ...p.lots.map(
                    (l) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_inventoryLotLabel(p, l)),
                      subtitle: Text(
                        '${day(l['date'])}\nTồn ${area(l['area'])} ${p.unit} • Giá vốn ${money(l['cost'])}/${p.unit}',
                      ),
                      isThreeLine: true,
                      trailing: IconButton(
                        tooltip: 'Sửa ngày nhập lô',
                        icon: const Icon(Icons.edit_calendar_outlined),
                        onPressed: saving
                            ? null
                            : () async {
                                final date = await showDatePicker(
                                  context: ctx,
                                  initialDate: DateTime.parse(l['date']),
                                  firstDate: DateTime(2000),
                                  lastDate: DateTime.now(),
                                );
                                if (date != null) {
                                  set(() => l['date'] = date.toIso8601String());
                                }
                              },
                      ),
                    ),
                  ),
                  hint(
                    'Nhập hàng ở mục Kho. Chứng từ cũ giữ nguyên quy đổi tại lúc lập đơn.',
                  ),
                ],
                  ],
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving
                ? null
                : () async {
                    if (typedState() != openedState &&
                        !await _confirmDiscard(ctx)) {
                      return;
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    if (saving) return;
                    FocusScope.of(ctx).unfocus();
                    if (original == null && receiveNow && initialSettlement == null) {
                      set(() { initialSettlementSubmitted = true; saveError = null; });
                      _revealReceiptSettlement(initialSettlementKey);
                      return;
                    }
                    set(() { saving = true; saveError = null; });
                    try {
                      if (name.text.trim().isEmpty) throw ArgumentError('Nhập tên sản phẩm.');
                      final enteredRatio = ratio.text.trim().isEmpty
                              ? 0.0
                              : decimal(ratio.text),
                          m = minimum.text.trim().isEmpty
                              ? 0.0
                              : decimal(minimum.text);
                      final r = reverseConversion && enteredRatio > 0
                          ? 1 / enteredRatio
                          : enteredRatio;
                      if (!r.isFinite || !m.isFinite || enteredRatio < 0) {
                        throw ArgumentError(
                          'Quy đổi hoặc ngưỡng tồn không hợp lệ.',
                        );
                      }
                      p.code = code.text.trim();
                      p.name = name.text.trim();
                      p.size = size.text.trim();
                      if (unit.text.trim().isEmpty ||
                          unit.text.trim().length > 40) {
                        throw ArgumentError('Nhập đơn vị từ 1 đến 40 ký tự.');
                      }
                      p.unitLabel = canonicalProductUnit(unit.text);
                      final secondary = canonicalProductUnit(secondaryUnit.text);
                      if (r > 0 &&
                          (secondary.isEmpty ||
                              secondary == p.unit ||
                              secondary.length > 40 ||
                              areaUnits(r) <= 0)) {
                        throw ArgumentError(
                          'Nhập đơn vị phụ khác đơn vị chính và hệ số lớn hơn 0.',
                        );
                      }
                      p.secondaryUnitLabel = r > 0 ? secondary : '';
                      p.supplier = (selectedSupplier?['label'] as String? ?? supplier.text).trim();
                      p.categoryLabel = category.text.trim();
                      p.note = note.text.trim();
                      p.price = whole(price.text);
                      p.ratio = areaUnits(r);
                      p.minimum = areaUnits(m);
                      final receive = original == null && receiveNow;
                      if (receive && initialByPack && !p.hasPackConversion) {
                        throw ArgumentError('Đơn vị phụ đã thay đổi. Chọn lại đơn vị nhập.');
                      }
                      final amounts = receive ? initialAmounts(p.ratio, initialByPack) : null;
                      final settlement = initialSettlement;
                      final initialDate = initialReceiptDate;
                      final receiptSupplierId = selectedSupplier?['id'] as String?;
                      final receiptMethod = initialMethod;
                      final paid = amounts == null || settlement == 'untracked' || settlement == 'debt'
                          ? 0 : settlement == 'full' ? amounts.total : whole(initialPaid.text);
                      if (amounts != null && settlement == 'partial' && (paid <= 0 || paid >= amounts.total)) {
                        throw ArgumentError('Số trả một phần phải lớn hơn 0 và nhỏ hơn tổng nhập.');
                      }
                      if (amounts != null && settlement != 'untracked' && receiptSupplierId == null) {
                        throw ArgumentError('Chọn hồ sơ nhà cung cấp cho phiếu mua mới.');
                      }
                      if (amounts != null && settlement != 'untracked') {
                        await c.verifyUnitCorrectionReady();
                      }
                      if (!ctx.mounted) return;
                      if (original == null && (c.actor?.id != openedActor || c.data.adminEpoch != openedEpoch)) {
                        throw StateError('Phiên hoặc dữ liệu đã đổi. Hãy mở lại sản phẩm.');
                      }
                      final groupId = newId();
                      await c.change((d, a) {
                        if (original == null && (a.id != openedActor || d.adminEpoch != openedEpoch)) {
                          throw StateError('Phiên hoặc dữ liệu đã đổi. Hãy mở lại sản phẩm.');
                        }
                        if (receiptSupplierId != null && !BusinessLedger.suppliers(d).any((row) =>
                            row['id'] == receiptSupplierId && row['active'] == true && row['label'] == p.supplier)) {
                          throw StateError('Nhà cung cấp vừa thay đổi. Hãy chọn lại.');
                        }
                        if (original == null && d.products.any((x) => x.id == p.id)) {
                          throw StateError(
                            'Hàng này đã được lưu ở lần bấm trước. Đóng phiếu và xem '
                            'danh mục; không nhập lại.',
                          );
                        }
                        final before = original == null
                            ? ''
                            : d.product(p.id).categoryLabel;
                        final changeGroup =
                            a.canAdmin &&
                            (original?.categoryLabel ?? '') != p.categoryLabel;
                        if (changeGroup &&
                            before != (original?.categoryLabel ?? '')) {
                          throw StateError(
                            'Nhóm hàng vừa thay đổi. Hãy mở lại sản phẩm.',
                          );
                        }
                        if (original == null ||
                            jsonEncode(p.toJson()) !=
                                jsonEncode(original.toJson())) {
                          d.saveProduct(p, a, expected: original);
                        }
                        if (changeGroup) {
                          _recordCatalogGroup(
                            d,
                            a,
                            id: groupId,
                            product: d.product(p.id),
                            value: p.categoryLabel,
                          );
                        }
                        // One existing repository transaction: product, lot, stock move,
                        // supplier ledger and payment either commit together or not at all.
                        if (amounts != null) {
                          if (settlement == 'untracked') {
                            if (receiptSupplierId == null) {
                              d.receive(p.id, amounts.quantity, amounts.cost, initialDate, a, 'LO-$initialReceiptId');
                              d.stockMoves.first['id'] = 'receipt-$initialReceiptId';
                            } else {
                              BusinessLedger.receiveLinkedStock(d, a, id: initialReceiptId,
                                productId: p.id, quantity: amounts.quantity, unitCost: amounts.cost,
                                receiptDate: initialDate, supplierId: receiptSupplierId);
                            }
                          } else {
                            BusinessLedger.receiveWithSettlement(d, a,
                              id: initialReceiptId, productId: p.id,
                              quantity: amounts.quantity, unitCost: amounts.cost,
                              receiptDate: initialDate, supplierId: receiptSupplierId!, paid: paid, method: receiptMethod,
                              expectedRatio: p.ratio, expectedUnit: p.unit,
                              expectedSecondaryUnit: p.hasPackConversion ? p.secondaryUnit : '',
                            );
                          }
                        }
                      });
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } catch (error) {
                      if (ctx.mounted) set(() { saving = false; saveError = _saveFailureText(error); });
                    }
                  },
            child: Text(saving ? 'Đang lưu…' : original != null ? 'Lưu thay đổi' : receiveNow ? 'Nhập hàng' : 'Lưu sản phẩm'),
          ),
        ],
      ),
    ),
    );
    if (saved == true && context.mounted) {
      final message = original != null ? 'Đã lưu thay đổi cho ${p.name}.'
          : receiveNow ? 'Đã thêm ${p.name} và ghi phiếu nhập ${readableDocumentCode('PN', 'receipt-$initialReceiptId')}.'
          : 'Đã thêm ${p.name} vào danh mục.';
      _savedNotice(context, message, action: original == null && !receiveNow ? SnackBarAction(
        label: 'Nhập kho', onPressed: () {
          if (context.mounted && c.actor?.id == openedActor && c.data.adminEpoch == openedEpoch) {
            final item = c.data.products.where((v) => v.id == id && v.active && !v.deleted && !v.archivedFromLists).firstOrNull;
            if (item != null) receiveStock(context, item);
          }
        }) : null);
    }
    // A completed receipt for an existing SKU also finishes the stock picker.
    return saved != null;
  } finally {
    editorScroll.dispose();
    for (final controller in [
    code,
    name,
    size,
    unit,
    secondaryUnit,
    supplier,
    category,
    price,
    ratio,
    minimum,
    note,
    initialQty,
    initialCost,
    initialPaid,
    ]) {
      controller.dispose();
    }
  }
}

// UI-only shorthand. The full UUID stays unchanged in Firestore/SQLite.
String _shortCorrectionLotId(Object? id) {
  final full = id?.toString() ?? '';
  return full.length <= 8 ? full : full.substring(full.length - 8);
}

// vlxd-responsive-real-v3: labels are separate from input boxes so no text overlaps.
Widget _unitCorrectionInput(
  TextEditingController controller,
  String label, {
  bool decimalNumber = false,
  bool moneyInput = false,
  String? hintText,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 10),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      TextField(
        controller: controller,
        keyboardType: moneyInput
            ? TextInputType.number
            : decimalNumber
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        inputFormatters: moneyInput ? [const MoneyInputFormatter()] : null,
        decoration: InputDecoration(
          hintText: hintText,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
        ),
      ),
    ],
  ),
);

/// Standalone, intentional correction workflow. Normal product editing
/// continues to lock unit changes once stock history exists.
Future<void> correctReceivedUnitDialog(
  BuildContext context,
  Product original,
) async {
  final c = Get.find<ShopController>();
  if (c.actor?.canAdmin != true) return;
  final openingJson = jsonEncode(original.toJson());
  final newUnit = TextEditingController(text: ''),
      secondary = TextEditingController(text: original.unit),
      ratio = TextEditingController(),
      newPrice = TextEditingController(),
      reason = TextEditingController();
  final lotQuantities = <String, TextEditingController>{
    for (final lot in original.lots)
      (lot['id'] as String): TextEditingController(),
  };
  var confirmed = false;
  var saving = false;
  try {
    await safeDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Đính chính đơn vị nhập nhầm'),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 640,
              maxHeight:
                  (MediaQuery.sizeOf(ctx).height -
                      MediaQuery.viewInsetsOf(ctx).bottom) *
                  .68,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sản phẩm: ${original.code} • ${original.name}'),
                  const SizedBox(height: 8),
                  Text('Đơn vị đã nhập sai: ${original.unit}'),
                  const SizedBox(height: 8),
                  const Text(
                    'CHỈ DÙNG nếu sản phẩm mới có phiếu nhập, chưa bán/xuất, '
                    'chưa giữ hàng. Các thiết bị khác phải đồng bộ xong.',
                    style: TextStyle(
                      color: Colors.deepOrange,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _unitCorrectionInput(newUnit, 'Đơn vị chính đúng (ví dụ m²)'),
                  _unitCorrectionInput(
                    secondary,
                    'Đơn vị phụ (ví dụ thùng; để trống nếu không dùng)',
                  ),
                  _unitCorrectionInput(
                    ratio,
                    '1 đơn vị phụ = bao nhiêu đơn vị chính?',
                    decimalNumber: true,
                  ),
                  _unitCorrectionInput(
                    newPrice,
                    'Giá bán mới / đơn vị chính (đ)',
                    moneyInput: true,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Nhập số lượng THỰC TẾ của từng lô theo đơn vị chính mới:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final lot in original.lots) ...[
                    const SizedBox(height: 14),
                    Text(
                      _inventoryLotLabel(original, lot),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Đã ghi ${area(lot['area'])} ${original.unit} • '
                      'Giá vốn cũ ${money(lot['cost'])}/${original.unit}',
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'ID ngắn: ${_shortCorrectionLotId(lot['id'])}',
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.blueGrey,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Sao chép mã lô đầy đủ: ${lot['id']}',
                          icon: const Icon(Icons.copy_outlined, size: 18),
                          onPressed: () => Clipboard.setData(
                            ClipboardData(text: lot['id'].toString()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _unitCorrectionInput(
                      lotQuantities[lot['id'] as String]!,
                      'Số lượng thực tế theo đơn vị chính mới',
                      decimalNumber: true,
                      hintText: 'Nhập 0 nếu lô hiện đã hết hàng',
                    ),
                  ],
                  const SizedBox(height: 12),
                  const Text(
                    'Giá vốn mỗi lô được quy đổi để giữ tổng tiền vốn cũ '
                    '(có thể làm tròn đến đồng). Ngưỡng cảnh báo tồn sẽ đặt lại 0.',
                  ),
                  _unitCorrectionInput(
                    reason,
                    'Lý do sửa sai (ít nhất 3 từ)',
                    hintText: 'Ví dụ: Nhập nhầm đơn vị',
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    title: const Text(
                      'Tôi đã đối chiếu phiếu nhập, tồn thực tế và các thiết bị khác; '
                      'sản phẩm chưa từng bán/xuất/giữ hàng.',
                    ),
                    value: confirmed,
                    onChanged: saving
                        ? null
                        : (v) => set(() => confirmed = v ?? false),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: saving || !confirmed
                  ? null
                  : () => attempt(() async {
                      final canonical = canonicalProductUnit(newUnit.text);
                      final second = canonicalProductUnit(secondary.text);
                      final rawFactor = ratio.text.trim().isEmpty
                          ? 0.0
                          : decimal(ratio.text);
                      if (canonical.isEmpty ||
                          !rawFactor.isFinite ||
                          rawFactor < 0 ||
                          (second.isNotEmpty && rawFactor <= 0) ||
                          (second.isEmpty && rawFactor > 0)) {
                        throw ArgumentError(
                          'Nhập đúng đơn vị và hệ số quy đổi.',
                        );
                      }
                      final adjusted = <String, int>{};
                      for (final lot in original.lots) {
                        final id = lot['id'] as String;
                        final amount = decimal(lotQuantities[id]!.text);
                        if (!amount.isFinite || amount < 0) {
                          throw ArgumentError(
                            'Số lượng lô phải từ 0 trở lên: $id.',
                          );
                        }
                        adjusted[id] = areaUnits(amount);
                      }
                      final price = whole(newPrice.text);
                      if (price <= 0) {
                        throw ArgumentError(
                          'Cần xác nhận giá bán theo đơn vị mới.',
                        );
                      }
                      set(() => saving = true);
                      try {
                        await c.verifyUnitCorrectionReady();
                        await c.change(
                          (d, a) => d.correctReceivedProductUnit(
                            productId: original.id,
                            expectedProductJson: openingJson,
                            newUnit: canonical,
                            secondaryUnit: second,
                            newRatio: areaUnits(rawFactor),
                            newSalePrice: price,
                            actualLotQuantities: adjusted,
                            reason: reason.text,
                            actor: a,
                          ),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                      } finally {
                        if (ctx.mounted) set(() => saving = false);
                      }
                    }),
              child: const Text('Xác nhận đính chính'),
            ),
          ],
        ),
      ),
    );
  } finally {
    for (final controller in [
      newUnit,
      secondary,
      ratio,
      newPrice,
      reason,
      ...lotQuantities.values,
    ]) {
      controller.dispose();
    }
  }
}

Future<String?> pickImage() async {
  final live = Get.find<ShopController>().isLive;
  final image = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    // Browser/iOS pickers may ignore resize options. The second-stage
    // adaptive compressor below is the actual 40 KB safeguard.
    maxWidth: live ? 640 : 1200,
    maxHeight: live ? 640 : 1200,
    imageQuality: live ? 80 : 75,
  );
  if (image == null) return null;
  final bytes = await image.readAsBytes();
  if (live) {
    // No Cloudinary, no change to Firestore schema or existing photos.
    return encodeProductPhotoForFirestore(bytes);
  }
  if (bytes.length > 600000) {
    throw StateError('Ảnh quá lớn cho bản thử. Vui lòng chọn ảnh dưới 600 KB.');
  }
  return base64Encode(bytes);
}

Future<void> showBarcode(BuildContext context, Product p) => safeDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: const Text('Mã vạch & In tem'),
    content: SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 20),
          BarcodeWidget(
            barcode: Barcode.code128(),
            data: p.code,
            width: 280,
            height: 100,
          ),
          const SizedBox(height: 18),
          Text('${money(p.price)} / ${p.unit}'),
          const SizedBox(height: 12),
          hint(
            'KV804 • Giấy cuộn 80 mm\nChọn máy in trong hộp thoại hệ thống. Mã được tạo thật theo Code 128.',
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Đóng'),
      ),
      FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF0F766E),
          foregroundColor: Colors.white,
        ),
        onPressed: () => attempt(() => PrintService.barcode(p)),
        icon: const Icon(Icons.print_outlined),
        label: const Text('In tem mã vạch'),
      ),
    ],
  ),
);
