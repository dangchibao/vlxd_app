import 'dart:convert';
import 'dart:math';

import 'admin_epoch.dart';
import 'unit_rules.dart';

import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;

// Areas use 1/10,000 m² and money uses whole VND, never binary floats.
int areaUnits(num squareMetres) => (squareMetres * 10000).round();
int lineMoney(int area, int price) =>
    (area ~/ 10000) * price + ((area % 10000) * price + 5000) ~/ 10000;

const maxCheckoutLineArea = 10000000000;
const maxCheckoutTotal = 9000000000000;

enum Role { owner, sales, driver, other }

class Actor {
  final String id;
  final Role role;
  final String? displayName;
  const Actor(this.id, this.role, {this.displayName});
  bool get canAccess => role == Role.owner || role == Role.sales;
  bool get canAdmin => role == Role.owner;
  void requireAccess() {
    if (!canAccess) {
      throw StateError('Vị trí này chưa được cấp quyền truy cập.');
    }
  }

  void requireAdmin() {
    if (!canAdmin) {
      throw StateError('Chỉ chủ cửa hàng được thực hiện thao tác này.');
    }
  }
}

class Product {
  String id, code, name, size, supplier, note;
  String unitLabel;
  String categoryLabel;
  // Empty on legacy records: ratio was historically '1 thùng = N base units'.
  String secondaryUnitLabel;
  int price, ratio, minimum;
  bool active;
  bool deleted;
  // Hide zero-stock discontinued items from day-to-day screens; preserve history.
  bool archivedFromLists;
  List<String> images;
  List<Json> lots;
  Product({
    required this.id,
    required this.code,
    required this.name,
    required this.size,
    required this.supplier,
    required this.price,
    required this.ratio,
    this.minimum = 144000,
    this.active = true,
    this.deleted = false,
    this.archivedFromLists = false,
    this.note = '',
    this.unitLabel = '',
    this.categoryLabel = '',
    this.secondaryUnitLabel = '',
    List<String>? images,
    List<Json>? lots,
  }) : images = images ?? [],
       lots = lots ?? [];
  // Existing size field also identifies bulk material units, preserving the
  // deployed document schema. All legacy tile sizes remain square metres.
  bool get isBulk =>
      canonicalProductUnit(unitLabel.trim().isNotEmpty ? unitLabel : size) ==
      'm³';
  String get unit => canonicalProductUnit(
    unitLabel.trim().isNotEmpty ? unitLabel : (isBulk ? 'm³' : 'm²'),
  );
  // Generic secondary unit. Legacy non-bulk products with ratio retain 'thùng'.
  // Legacy m³ products did not activate carton conversion automatically.
  String get secondaryUnit => canonicalProductUnit(
    secondaryUnitLabel.trim().isNotEmpty
        ? secondaryUnitLabel
        : (isBulk ? '' : 'thùng'),
  );
  bool get hasPackConversion =>
      ratio > 0 && secondaryUnit.isNotEmpty && secondaryUnit != unit;
  bool isSecondaryUnit(String selected) =>
      hasPackConversion && selected == secondaryUnit;
  int factorForUnit(String selected) =>
      isSecondaryUnit(selected) ? ratio : productUnitScale;
  int get quantityStep => hasPackConversion ? ratio : productUnitScale;
  String get packUnit => hasPackConversion ? secondaryUnit : unit;
  bool get showReverseConversion =>
      hasPackConversion && ratio < productUnitScale;
  String get conversionFromUnit => showReverseConversion ? unit : secondaryUnit;
  String get conversionToUnit => showReverseConversion ? secondaryUnit : unit;
  double get conversionDisplayFactor => showReverseConversion
      ? productUnitScale / ratio
      : ratio / productUnitScale;
  int get stock => lots.fold(0, (v, l) => v + (l['area'] as int));
  int get reserved => lots.fold(0, (v, l) => v + (l['reserved'] as int? ?? 0));
  int get available => stock - reserved;
  bool isOld(DateTime now) => lots.any(
    (l) =>
        (l['area'] as int) > 0 &&
        now.difference(DateTime.parse(l['date'])).inDays > 60,
  );
  Json toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'size': size,
    if (unitLabel.trim().isNotEmpty) 'unit': unitLabel.trim(),
    if (secondaryUnitLabel.trim().isNotEmpty && ratio > 0)
      'secondaryUnit': canonicalProductUnit(secondaryUnitLabel),
    'supplier': supplier,
    if (note.isNotEmpty) 'note': note,
    'price': price,
    'ratio': ratio,
    'minimum': minimum,
    'active': active,
    if (deleted) 'deleted': true,
    if (archivedFromLists) 'archivedFromLists': true,
    'images': images,
    'lots': lots,
  };
  factory Product.fromJson(Json j) => Product(
    id: j['id'],
    code: j['code'],
    name: j['name'],
    size: j['size'],
    unitLabel: j['unit'] as String? ?? '',
    secondaryUnitLabel: j['secondaryUnit'] as String? ?? '',
    supplier: j['supplier'],
    note: j['note'] as String? ?? '',
    price: j['price'],
    ratio: j['ratio'],
    minimum: j['minimum'],
    active: j['active'],
    deleted: j['deleted'] == true,
    archivedFromLists: j['archivedFromLists'] == true,
    images: List<String>.from(j['images']),
    lots: (j['lots'] as List).map((x) => Json.from(x)).toList(),
  );
}

class CartLine {
  final String productId;
  final int area;
  final String note;

  /// Unit chosen for this sale line. Empty denotes a legacy/base-unit line.
  final String saleUnit;
  final String? saleQuantity;
  const CartLine(
    this.productId,
    this.area, {
    this.note = '',
    this.saleUnit = '',
    this.saleQuantity,
  });
}

String mergeLineNotes(Iterable<String> notes) =>
    notes.map((v) => v.trim()).where((v) => v.isNotEmpty).toSet().join('\n');

class ShopData {
  // Only populated from server metadata or a cached server snapshot.
  int adminEpoch;
  factory ShopData.empty() => ShopData(
    products: [],
    orders: [],
    customers: [],
    deliveries: [],
    payroll: [],
    audit: [],
    notifications: [],
    stockMoves: [],
  );
  List<Json> businessEntries;
  List<Product> products;
  List<Json> orders,
      customers,
      deliveries,
      payroll,
      audit,
      notifications,
      stockMoves;
  ShopData({
    this.adminEpoch = 0,
    List<Json>? businessEntries,
    required this.products,
    required this.orders,
    required this.customers,
    required this.deliveries,
    required this.payroll,
    required this.audit,
    required this.notifications,
    required this.stockMoves,
  }) : businessEntries = businessEntries ?? [] {
    final groups = <String, Json>{};
    for (final row in this.businessEntries.where((r) => r['kind'] == 'productGroup')) {
      final id = row['ref'];
      final note = row['note'];
      if (id is! String || note is! String || note.length > 80) continue;
      final previous = groups[id];
      if (previous == null ||
          '${row['at']}:${row['id']}'.compareTo('${previous['at']}:${previous['id']}') > 0) {
        groups[id] = row;
      }
    }
    for (final p in products) {
      p.categoryLabel = groups[p.id]?['note'] as String? ?? '';
    }
  }
  Json toJson() => {
    'schema': 1,
    if (adminEpoch != 0) 'adminEpoch': adminEpoch,
    'products': products.map((p) => p.toJson()).toList(),
    'orders': orders,
    'customers': customers,
    'deliveries': deliveries,
    'payroll': payroll,
    'audit': audit,
    'notifications': notifications,
    'stockMoves': stockMoves,
    'businessEntries': businessEntries,
  };
  factory ShopData.fromJson(Json j) {
    if (j['schema'] != 1) {
      throw StateError('Phiên bản dữ liệu không được hỗ trợ.');
    }
    List<Json> rows(String key) =>
        (j[key] as List).map((x) => Json.from(x)).toList();
    return ShopData(
      adminEpoch: parseAdminEpoch(j['adminEpoch']),
      products: (j['products'] as List)
          .map((p) => Product.fromJson(Json.from(p)))
          .toList(),
      orders: rows('orders'),
      customers: rows('customers'),
      deliveries: rows('deliveries'),
      payroll: rows('payroll'),
      audit: rows('audit'),
      notifications: rows('notifications'),
      stockMoves: rows('stockMoves'),
      businessEntries: j['businessEntries'] == null ? [] : rows('businessEntries'),
    );
  }
  /// Same result as a JSON round trip, without writing every product photo out
  /// and reading it back (seconds on a phone, on every server check).
  ShopData copy() => ShopData.fromJson(_copyOf(toJson()) as Json);
  static Object? _copyOf(Object? value) => switch (value) {
    String() || num() || bool() || null => value,
    List() => <dynamic>[for (final item in value) _copyOf(item)],
    Map() => <String, dynamic>{
      for (final entry in value.entries)
        entry.key as String: _copyOf(entry.value),
    },
    _ => jsonDecode(jsonEncode(value)),
  };
  Product product(String id) => products.firstWhere((p) => p.id == id);
  void log(
    Actor actor,
    String action,
    String target,
    String detail, {
    Json? refundVoucher,
  }) {
    final eventId = const Uuid().v4();
    audit.insert(0, {
      'id': refundVoucher == null ? eventId : 'PC-$eventId',
      'actor': actor.id,
      if (actor.displayName?.trim().isNotEmpty == true)
        'actorName': actor.displayName!.trim(),
      'action': action,
      'target': target,
      'detail': detail,
      'at': DateTime.now().toUtc().toIso8601String(),
      'refundVoucher': ?refundVoucher,
    });
  }

  // Normalized for searching and exact duplicate checking (including archived items).
  // Intentionally keep product identity/ID independent from the human-readable code.
  static String normalizeProductText(String value) {
    var text = value
        .trim()
        .toLowerCase()
        .replaceAllMapped(
          RegExp(r'(\d)\s*[x×]\s*(\d)'),
          (match) => '${match[1]}x${match[2]}',
        )
        .replaceAllMapped(
          RegExp(r'(\d)\s+(kg|g|mm|cm|ml|lit|l)\b'),
          (match) => '${match[1]}${match[2]}',
        );
    const accented = [
      'àáạảãâầấậẩẫăằắặẳẵ',
      'èéẹẻẽêềếệểễ',
      'ìíịỉĩ',
      'òóọỏõôồốộổỗơờớợởỡ',
      'ùúụủũưừứựửữ',
      'ỳýỵỷỹ',
      'đ',
    ];
    const ascii = 'aeiouyd';
    for (var i = 0; i < accented.length; i++) {
      for (final ch in accented[i].split('')) {
        text = text.replaceAll(ch, ascii[i]);
      }
    }
    return text.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  String nextProductCode() {
    final used = products.map((p) => p.code.toUpperCase()).toSet();
    var number = 1;
    for (final p in products) {
      final match = RegExp(
        r'^SP(\d+)$',
        caseSensitive: false,
      ).firstMatch(p.code);
      if (match != null) {
        final candidate = int.tryParse(match.group(1) ?? '') ?? 0;
        if (candidate >= number) number = candidate + 1;
      }
    }
    while (used.contains('SP${number.toString().padLeft(4, '0')}')) {
      number++;
    }
    return 'SP${number.toString().padLeft(4, '0')}';
  }

  bool canDeleteUnusedProduct(String id) {
    final p = product(id);
    if (p.deleted || p.lots.isNotEmpty || p.stock != 0 || p.reserved != 0) {
      return false;
    }
    // Be conservative: a product with any stock movement/order/delivery/reference
    // is not eligible for hard deletion, even if its stock is currently zero.
    bool references(List<Json> rows) => rows.any(
      (row) => jsonEncode(row).contains(id) || jsonEncode(row).contains(p.code),
    );
    return !references(orders) &&
        !references(deliveries) &&
        !references(stockMoves);
  }

  void deleteUnusedProduct(String id, Actor actor) {
    actor.requireAdmin();
    if (!canDeleteUnusedProduct(id)) {
      throw StateError(
        'Không thể xóa hẳn: sản phẩm có lô hàng, tồn kho hoặc lịch sử. '
        'Hãy dùng Ngừng kinh doanh để giữ đối chiếu.',
      );
    }
    final p = product(id);
    // Soft-delete (tombstone) is required: live Firestore transactions
    // explicitly reject physical document deletion. No inventory is touched.
    p.active = false;
    p.deleted = true;
    log(
      actor,
      'Xóa sản phẩm chưa sử dụng',
      p.code,
      'Ẩn vĩnh viễn khỏi danh sách; giữ bản ghi kỹ thuật để an toàn đồng bộ.',
    );
  }

  // An archived item is NOT deleted: orders, lot history and movements remain.
  // Only unused stock quantity and reservations are required to be zero.
  // Unlike deleting a product, archiving allows historical lots to remain.
  void archiveDiscontinuedProduct(String id, Actor actor) {
    actor.requireAdmin();
    final p = product(id);
    if (p.deleted ||
        p.archivedFromLists ||
        p.active ||
        p.stock != 0 ||
        p.reserved != 0) {
      throw StateError(
        'Chỉ ẩn được sản phẩm đã ngừng kinh doanh, tồn kho và giữ hàng đều bằng 0.',
      );
    }
    p.archivedFromLists = true;
    log(
      actor,
      'Ẩn sản phẩm hết tồn',
      p.code,
      'Ẩn khỏi Hàng hóa và Kho; giữ mã, lô, kiểm kê và lịch sử giao dịch.',
    );
  }

  void unarchiveDiscontinuedProduct(String id, Actor actor) {
    actor.requireAdmin();
    final p = product(id);
    if (p.deleted || !p.archivedFromLists) {
      throw StateError('Sản phẩm không ở trạng thái đã ẩn.');
    }
    p.archivedFromLists = false;
    log(
      actor,
      'Khôi phục sản phẩm đã ẩn',
      p.code,
      'Hiển thị lại trong danh sách ngừng kinh doanh và Kho.',
    );
  }

  // A mistaken unused-product deletion must not permanently reserve a new
  // identity. Restore the original record so SKU and references stay stable.
  void restoreDeletedProduct(String id, Actor actor) {
    actor.requireAdmin();
    final p = product(id);
    if (!p.deleted) throw StateError('Sản phẩm không ở trạng thái đã xóa.');
    if (p.stock != 0 || p.reserved != 0) {
      throw StateError(
        'Sản phẩm xóa nhầm có tồn: cần đối chiếu trước khi khôi phục.',
      );
    }
    p.deleted = false;
    p.archivedFromLists = false;
    p.active = true;
    log(
      actor,
      'Khôi phục sản phẩm xóa nhầm',
      p.code,
      'Giữ nguyên mã SKU và định danh sản phẩm.',
    );
  }

  bool hasProductHistory(Product p) {
    if (p.lots.isNotEmpty) return true;
    if (orders.any(
      (o) => (o['lines'] as List).any((l) => l['productId'] == p.id),
    )) {
      return true;
    }
    // Older stock movements store only the SKU, not the stable product ID.
    if (stockMoves.any(
      (m) => m['product'] == p.code || m['productId'] == p.id,
    )) {
      return true;
    }
    return false;
  }

  void restoreProduct(String id, Actor actor) {
    actor.requireAccess();
    final p = product(id);
    if (p.deleted) throw StateError('Sản phẩm đã xóa khỏi danh sách.');
    if (p.archivedFromLists) {
      throw StateError(
        'Hãy khôi phục sản phẩm đã ẩn trước khi kinh doanh lại.',
      );
    }
    if (p.active) return;
    p.active = true;
    log(
      actor,
      'Kinh doanh lại',
      p.code,
      'Khôi phục sản phẩm cũ, giữ nguyên mã và các lô hàng.',
    );
  }

  void saveProduct(Product p, Actor actor, {Product? expected}) {
    actor.requireAccess();
    if (p.categoryLabel.trim().length > 80) {
      throw ArgumentError('Tên nhóm hàng tối đa 80 ký tự.');
    }
    // Firestore transactions read the freshest version for every retry.
    // Reconcile only editable product fields; stock lots may have changed
    // independently through sales or receiving on another device.
    final current = expected == null ? null : product(p.id);
    final editedLots =
        expected != null && jsonEncode(p.lots) != jsonEncode(expected.lots);
    // Lock the visible SKU once it has been written to any stock/order ledger.
    // Existing movements reference the SKU string, not just the product ID.
    if (expected != null &&
        p.code != expected.code &&
        hasProductHistory(current!)) {
      throw StateError(
        'Mã SKU đã có chứng từ nhập/xuất/bán nên không thể đổi. '
        'Hãy giữ mã cũ để bảo toàn lịch sử kho và hóa đơn.',
      );
    }
    // Never reinterpret historical stock quantities in a new unit.
    // The old check only ran when p.unitLabel was empty and missed BAO -> CÂY.
    if (expected != null &&
        expected.unit.toLowerCase().trim() != p.unit.toLowerCase().trim() &&
        (current!.lots.isNotEmpty ||
            orders.any(
              (o) => (o['lines'] as List).any((l) => l['productId'] == p.id),
            ) ||
            stockMoves.any((m) => m['product'] == expected.code))) {
      throw StateError(
        'Không được đổi đơn vị khi sản phẩm có lô hoặc lịch sử nhập/xuất/bán. '
        'Dùng quy trình chuyển đổi có chứng từ, không tự đổi số tồn.',
      );
    }
    // A configured conversion used in historical documents must not be silently
    // rewritten. An unused product may change it. Adding a NEW conversion to
    // a previously base-only product does not reinterpret historic quantities.
    if (expected != null &&
        expected.hasPackConversion &&
        hasProductHistory(current!) &&
        (expected.ratio != p.ratio ||
            expected.secondaryUnit != p.secondaryUnit)) {
      throw StateError(
        'Sản phẩm đã phát sinh chứng từ với đơn vị quy đổi cũ. '
        'Không đổi hệ số hoặc tên đơn vị phụ trực tiếp; '
        'hãy dùng quy trình chuyển đổi có chứng từ.',
      );
    }
    if (expected != null) {
      // A concurrent edit of name, price, images, unit or status must NEVER
      // be silently overwritten by an editor opened on a stale device.
      final serverDetails = Map<String, dynamic>.from(current!.toJson())
        ..remove('lots');
      final openedDetails = Map<String, dynamic>.from(expected.toJson())
        ..remove('lots');
      if (jsonEncode(serverDetails) != jsonEncode(openedDetails)) {
        throw StateError(
          'Thông tin hoặc ảnh sản phẩm đã được máy khác sửa. '
          'Đóng và mở lại sản phẩm để kiểm tra trước khi lưu.',
        );
      }
      // The lot-date editor is a separate action: reject competing lot edits.
      // Plain product/photograph edits should keep live stock, not restore
      // the old stock snapshot captured when the dialog opened.
      if (editedLots && jsonEncode(current.lots) != jsonEncode(expected.lots)) {
        throw StateError(
          'Lô hàng hoặc tồn kho đã thay đổi trong khi sửa ngày nhập. '
          'Đóng và mở lại sản phẩm rồi kiểm tra lô trước khi lưu.',
        );
      }
      if (!editedLots &&
          jsonEncode(p.toJson()..remove('lots')) ==
              jsonEncode(expected.toJson()..remove('lots')) &&
          jsonEncode(current.lots) != jsonEncode(expected.lots)) {
        // Keep the existing guard for a stale *no-op* Save action.
        throw StateError(
          'Tồn kho vừa thay đổi. Bạn chưa sửa thông tin sản phẩm; '
          'hãy mở lại để xem số lượng mới.',
        );
      }
    } else if (products.any((existing) => existing.id == p.id)) {
      throw StateError(
        'Mã định danh sản phẩm đã tồn tại. Hãy tải lại danh sách.',
      );
    }
    if (p.unitLabel.trim().length > 40) {
      throw ArgumentError('Đơn vị sản phẩm tối đa 40 ký tự.');
    }
    // One message per field, so the person knows what to correct.
    if (p.name.trim().isEmpty) throw ArgumentError('Nhập tên sản phẩm.');
    if (!RegExp(r'^[A-Za-z0-9_-]{1,40}$').hasMatch(p.code)) {
      throw ArgumentError(
        'Mã sản phẩm chỉ gồm chữ không dấu, số, "-" hoặc "_", tối đa 40 ký tự.',
      );
    }
    if (p.price <= 0 || p.price > 1000000000) {
      throw ArgumentError('Nhập giá bán từ 1 đ đến 1.000.000.000 đ.');
    }
    if (p.ratio < 0 ||
        p.ratio > 100000000 ||
        (p.ratio > 0 &&
            !(p.isBulk && p.secondaryUnitLabel.trim().isEmpty) &&
            (p.secondaryUnit.isEmpty ||
                p.secondaryUnit == p.unit ||
                p.secondaryUnit.length > 40))) {
      throw ArgumentError(
        'Kiểm tra đơn vị phụ (khác đơn vị chính) và hệ số quy đổi.',
      );
    }
    if (p.minimum < 0) throw ArgumentError('Ngưỡng tồn không được âm.');
    if (p.note.length > 1000) throw ArgumentError('Ghi chú tối đa 1000 ký tự.');
    if (p.images.length > 11) throw ArgumentError('Tối đa 11 ảnh cho một sản phẩm.');
    if (products.any(
      (x) => x.id != p.id && x.code.toLowerCase() == p.code.toLowerCase(),
    )) {
      throw StateError('Mã sản phẩm đã tồn tại.');
    }
    // Prevent two identities for the same name, unit and size, even when one
    // item is archived. Different units/sizes can legitimately be different.
    final sameProduct = products.where(
      (x) =>
          x.id != p.id &&
          normalizeProductText(x.name) == normalizeProductText(p.name) &&
          normalizeProductText(x.unit) == normalizeProductText(p.unit) &&
          normalizeProductText(x.size) == normalizeProductText(p.size),
    );
    if (sameProduct.isNotEmpty) {
      final existing = sameProduct.first;
      throw StateError(
        'Sản phẩm tương tự đã có: ${existing.name} '
        '(mã ${existing.code}, ${existing.deleted
            ? 'đã xóa mềm'
            : existing.active
            ? 'đang bán'
            : 'ngừng kinh doanh'}). '
        'Hãy tìm và sửa hoặc khôi phục sản phẩm cũ; không tạo mã mới.',
      );
    }
    final merged = Product.fromJson(p.toJson());
    merged.categoryLabel = current?.categoryLabel ?? '';
    if (expected != null && !editedLots) {
      // No stock quantity, reserved count, cost, batch ID or lot number from
      // an older modal may overwrite the transaction's live inventory state.
      merged.lots = current!.lots;
    }
    final index = products.indexWhere((x) => x.id == p.id);
    final before = index < 0
        ? 'Mới'
        : jsonEncode(products[index].toJson()..remove('images'));
    if (index < 0) {
      products.add(merged);
    } else {
      products[index] = merged;
    }
    log(
      actor,
      index < 0 ? 'Tạo sản phẩm' : 'Sửa sản phẩm',
      merged.code,
      '$before → ${jsonEncode(merged.toJson()..remove('images'))}',
    );
  }

  /// Administrator-only correction for receipts entered under a wrong base unit.
  /// This is intentionally narrower than changing units on products with trades.
  /// No prior ledger is deleted: append corrective entries and an audit record.
  void correctReceivedProductUnit({
    required String productId,
    required String expectedProductJson,
    required String newUnit,
    required String secondaryUnit,
    required int newRatio,
    required int newSalePrice,
    required Map<String, int> actualLotQuantities,
    required String reason,
    required Actor actor,
  }) {
    actor.requireAdmin();
    final p = product(productId);
    final before = p.toJson();
    if (jsonEncode(before) != expectedProductJson) {
      throw StateError(
        'Sản phẩm/lô hàng đã thay đổi. Hãy mở lại phiếu đính chính.',
      );
    }
    final oldUnit = p.unit;
    final normalizedUnit = canonicalProductUnit(newUnit);
    final normalizedSecondary = canonicalProductUnit(secondaryUnit);
    final explanation = reason.trim();
    if (p.deleted ||
        p.archivedFromLists ||
        normalizedUnit.isEmpty ||
        normalizedUnit.length > 40 ||
        normalizedUnit == oldUnit ||
        explanation
                .split(RegExp(r'\s+'))
                .where((part) => part.isNotEmpty)
                .length <
            3 ||
        newSalePrice <= 0 ||
        newSalePrice > 1000000000 ||
        newRatio < 0 ||
        newRatio > 100000000 ||
        (newRatio == 0 && normalizedSecondary.isNotEmpty) ||
        (newRatio > 0 &&
            (normalizedSecondary.isEmpty ||
                normalizedSecondary == normalizedUnit ||
                normalizedSecondary.length > 40))) {
      throw ArgumentError(
        'Đơn vị mới, giá bán, quy đổi hoặc lý do không hợp lệ.',
      );
    }
    if (p.lots.isEmpty || p.reserved != 0) {
      throw StateError(
        'Chỉ đính chính sản phẩm đã nhập kho và không giữ hàng.',
      );
    }
    if (orders.any(
          (o) => (o['lines'] as List).any((raw) {
            final line = Json.from(raw as Map);
            return line['productId'] == p.id || line['code'] == p.code;
          }),
        ) ||
        deliveries.any((d) => jsonEncode(d).contains(p.id))) {
      throw StateError(
        'Sản phẩm đã có đơn bán/giao. Cần chứng từ điều chỉnh riêng.',
      );
    }
    // Zero-stock exception: change ONLY the unit used for future receipts.
    // Never revalue historical sales/receipts or create inventory from zero.
    // Legacy zero lots may lack a receipt, so do not require an intact inbound
    // receipt here. Block any sale/delivery above and any nonreceipt/noncount
    // stock movement below; store the original lot metadata in the audit.
    final zeroLots = p.lots.every(
      (lot) => lot['area'] == 0 && (lot['reserved'] as int? ?? 0) == 0,
    );
    if (zeroLots) {
      if (p.lots.any((lot) => lot['unitCorrection'] != null)) {
        throw StateError(
          'Sản phẩm đã được đính chính trước đây. Cần đối chiếu lịch sử.',
        );
      }
      if (actualLotQuantities.length != p.lots.length ||
          p.lots.any((lot) {
            final id = lot['id'];
            return id is! String ||
                !actualLotQuantities.containsKey(id) ||
                actualLotQuantities[id] != 0;
          })) {
        throw ArgumentError(
          'Lô đã hết hàng phải ghi chính xác 0 theo đơn vị mới.',
        );
      }
      final previousMoves = stockMoves.where(
        (m) => m['productId'] == p.id || m['product'] == p.code,
      );
      if (previousMoves.any(
        (m) => m['type'] != 'Nhập kho' && m['type'] != 'Kiểm kê',
      )) {
        throw StateError(
          'Có giao dịch khác ngoài nhập/kiểm kê; cần đối chiếu riêng.',
        );
      }
      final time = DateTime.now().toUtc().toIso8601String();
      for (final lot in p.lots) {
        lot['unitCorrection'] = {
          'oldUnit': oldUnit,
          'oldQuantity': 0,
          'oldUnitCost': lot['cost'],
          'oldInitialArea': lot['initialArea'],
          'newUnit': normalizedUnit,
          'actor': actor.id,
          'correctedAt': time,
          'reason': explanation,
        };
        // Zero current stock means zero carried inventory value. Keep the old
        // cost in the immutable-style correction metadata for audit only.
        lot['initialArea'] = 0;
        lot['cost'] = 0;
        lot['ratio'] = newRatio;
      }
      stockMoves.insert(0, {
        'id': const Uuid().v4(),
        'product': p.code,
        'productId': p.id,
        'type': 'Đính chính đơn vị khi hết tồn',
        'area': 0,
        'oldUnit': oldUnit,
        'newUnit': normalizedUnit,
        'actor': actor.id,
        'at': time,
        'reason': explanation,
      });
      p.unitLabel = normalizedUnit;
      p.secondaryUnitLabel = normalizedSecondary;
      p.ratio = newRatio;
      p.price = newSalePrice;
      p.minimum = 0;
      log(
        actor,
        'Đính chính đơn vị khi hết tồn',
        p.code,
        'Đổi $oldUnit → $normalizedUnit khi tất cả lô đã tồn 0. '
            'Không tăng tồn, không viết lại phiếu nhập. '
            'Lý do: $explanation. Dữ liệu cũ: ${jsonEncode(before..remove('images'))}',
      );
      return;
    }
    // Match every movement to an original receipt; any other stock movement
    // (including a previous unit correction) requires manual reconciliation.
    final moves = stockMoves
        .where((m) => m['productId'] == p.id || m['product'] == p.code)
        .toList();
    if (moves.length != p.lots.length ||
        moves.any((m) => m['type'] != 'Nhập kho') ||
        actualLotQuantities.length != p.lots.length) {
      throw StateError(
        'Kho đã có giao dịch khác hoặc phiếu nhập thiếu; không thể tự đính chính.',
      );
    }
    for (final lot in p.lots) {
      final id = lot['id'] as String?;
      final originalQuantity = lot['initialArea'];
      final oldCost = lot['cost'];
      if (id == null ||
          id.isEmpty ||
          originalQuantity is! int ||
          originalQuantity <= 0 ||
          lot['area'] != originalQuantity ||
          (lot['reserved'] as int? ?? 0) != 0 ||
          oldCost is! int ||
          oldCost < 0 ||
          moves
                  .where((m) => m['lot'] == id && m['area'] == originalQuantity)
                  .length !=
              1 ||
          !actualLotQuantities.containsKey(id)) {
        throw StateError(
          'Lô ${id ?? '(trống)'} không phải phiếu nhập nguyên vẹn.',
        );
      }
      final correctedQuantity = actualLotQuantities[id]!;
      if (correctedQuantity <= 0 || correctedQuantity > 10000000000) {
        throw ArgumentError('Số lượng thực của lô $id không hợp lệ.');
      }
      // Preserve monetary cost of each original receipt. Lot unit costs are
      // stored as whole VND, so the nearest-VND division may have rounding.
      final totalCost = lineMoney(originalQuantity, oldCost);
      final correctedCost =
          (BigInt.from(totalCost) * BigInt.from(productUnitScale) +
              BigInt.from(correctedQuantity ~/ 2)) ~/
          BigInt.from(correctedQuantity);
      if (correctedCost < BigInt.zero ||
          correctedCost > BigInt.from(1000000000)) {
        throw StateError('Giá vốn quy đổi lô $id vượt giới hạn.');
      }
    }
    final time = DateTime.now().toUtc().toIso8601String();
    for (final lot in p.lots) {
      final id = lot['id'] as String;
      final oldQuantity = lot['area'] as int;
      final oldCost = lot['cost'] as int;
      final correctedQuantity = actualLotQuantities[id]!;
      final totalCost = lineMoney(oldQuantity, oldCost);
      final correctedCost =
          ((BigInt.from(totalCost) * BigInt.from(productUnitScale) +
                      BigInt.from(correctedQuantity ~/ 2)) ~/
                  BigInt.from(correctedQuantity))
              .toInt();
      lot['area'] = correctedQuantity;
      lot['initialArea'] = correctedQuantity;
      lot['cost'] = correctedCost;
      lot['ratio'] = newRatio;
      lot['unitCorrection'] = {
        'oldUnit': oldUnit,
        'oldQuantity': oldQuantity,
        'oldUnitCost': oldCost,
        'newUnit': normalizedUnit,
        'correctedAt': time,
        'actor': actor.id,
        'reason': explanation,
      };
      stockMoves.insert(0, {
        'id': const Uuid().v4(),
        'product': p.code,
        'productId': p.id,
        'lot': id,
        'type': 'Đính chính đơn vị nhập nhầm',
        'area': correctedQuantity - oldQuantity,
        'oldQuantity': oldQuantity,
        'newQuantity': correctedQuantity,
        'oldUnit': oldUnit,
        'newUnit': normalizedUnit,
        'oldUnitCost': oldCost,
        'newUnitCost': correctedCost,
        'actor': actor.id,
        'at': time,
        'reason': explanation,
      });
    }
    p.unitLabel = normalizedUnit;
    p.secondaryUnitLabel = normalizedSecondary;
    p.ratio = newRatio;
    p.price = newSalePrice;
    // Threshold was in the original unit; never reinterpret it silently.
    p.minimum = 0;
    log(
      actor,
      'Đính chính đơn vị nhập nhầm',
      p.code,
      'Đổi $oldUnit → $normalizedUnit sau nhập kho (chưa bán/xuất/giữ). '
          'Cũ: ${jsonEncode(before..remove('images'))}; '
          'Mới: ${jsonEncode(p.toJson()..remove('images'))}. '
          'Lý do: $explanation. Tổng vốn mỗi lô được bảo toàn trong giới hạn làm tròn.',
    );
  }

  void archiveProduct(String id, Actor actor) {
    actor.requireAccess();
    final p = product(id);
    if (p.reserved != 0) throw StateError('Sản phẩm đang giữ cho đơn hàng.');
    p.active = false;
    log(
      actor,
      'Ngừng kinh doanh',
      p.code,
      'Giữ lịch sử và tồn kho, ẩn khỏi bán hàng.',
    );
  }

  // Assign permanent, per-product readable lot numbers, once only.
  // Legacy UUIDs and their transaction references are never changed.
  void assignMissingLotNumbers(String productId, Actor actor) {
    actor.requireAdmin();
    final p = product(productId);
    final used = p.lots.map((l) => l['lotNumber']).whereType<int>().toSet();
    var next = 1;
    var assigned = 0;
    for (final lot in p.lots) {
      if (lot['lotNumber'] is int && (lot['lotNumber'] as int) > 0) continue;
      while (used.contains(next)) {
        next++;
      }
      lot['lotNumber'] = next;
      used.add(next);
      assigned++;
    }
    if (assigned > 0) {
      log(
        actor,
        'Đánh số lô cũ',
        p.code,
        'Đã cấp số cố định cho $assigned lô, không thay UUID gốc.',
      );
    }
  }

  void receive(
    String id,
    int area,
    int cost,
    DateTime date,
    Actor actor,
    String lotId,
  ) {
    actor.requireAccess();
    if (area <= 0 ||
        area > 10000000000 ||
        cost < 0 ||
        cost > 1000000000 ||
        date.isAfter(DateTime.now())) {
      throw ArgumentError(
        'Số lượng phải dương, giá vốn không âm, ngày nhập không ở tương lai.',
      );
    }
    final p = product(id);
    if (lotId.trim().isEmpty || p.lots.any((l) => l['id'] == lotId)) {
      throw StateError(
        'Mã định danh lô trống hoặc đã tồn tại. '
        'Không nhập trùng phiếu; hãy kiểm tra lịch sử nhập.',
      );
    }
    final assigned = p.lots.map((l) => l['lotNumber']).whereType<int>();
    final nextLotNumber = assigned.isEmpty
        ? p.lots.length + 1
        : (assigned.reduce(max) + 1 > p.lots.length + 1
              ? assigned.reduce(max) + 1
              : p.lots.length + 1);
    p.lots.add({
      'id': lotId,
      'lotNumber': nextLotNumber,
      'date': date.toIso8601String(),
      'area': area,
      // Giu nguyen so luong nhap ban dau khi ban hang tru ton kho.
      'initialArea': area,
      'reserved': 0,
      'cost': cost,
      'ratio': p.ratio,
    });
    stockMoves.insert(0, {
      'product': p.code,
      'productId': p.id,
      'area': area,
      'type': 'Nhập kho',
      'lot': lotId,
      // Chot gia nhap tai thoi diem ghi nhan phieu nhap.
      'cost': cost,
      'date': date.toIso8601String(),
      'actor': actor.id,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
    log(
      actor,
      'Nhập kho',
      p.code,
      'Lô $lotId: ${area / 10000} ${p.unit}, giá vốn $cost đ/${p.unit}',
    );
  }

  /// Whether [order] lists exactly these cart lines.
  static bool sameLines(Json order, List<CartLine> lines) {
    final saved = (order['lines'] as List?) ?? const [];
    if (saved.length != lines.length) return false;
    for (var i = 0; i < lines.length; i++) {
      final row = saved[i] as Map, line = lines[i];
      if (row['productId'] != line.productId ||
          row['area'] != line.area ||
          (row['note'] ?? '') != line.note ||
          (row['saleUnit'] ?? '') != line.saleUnit ||
          row['saleQuantity'] !=
              (line.saleQuantity == null
                  ? null
                  : saleDecimal(line.saleQuantity!))) {
        return false;
      }
    }
    return true;
  }

  /// Whether [order] was created as a held order, however it moved on since:
  /// fulfilment, cancellation and return leave their own markers. Null when the
  /// status and markers do not tell.
  static bool? originallyHeld(Json order) {
    final fulfilled = order['soldAt'] != null;
    final cancelled = order['cancelledAt'] != null;
    return switch (order['status']) {
      'Giữ hàng' when !fulfilled && !cancelled => true,
      'Đã bán' when !cancelled => fulfilled,
      'Đã hủy' when !fulfilled && cancelled => true,
      'Đã trả hàng' when !cancelled && order['returnId'] != null => fulfilled,
      _ => null,
    };
  }

  /// Whether [order], already saved for this request ID, records exactly this
  /// checkout. [checkout] returns an existing order unchanged, so a cart edited
  /// after an earlier attempt had saved must not be reported as saved.
  static bool sameCheckout(
    Json order, {
    required List<CartLine> lines,
    required String customerId,
    required int paid,
    String? paymentMethod,
    required int ship,
    int discount = 0,
    required bool hold,
    String negativeReason = '',
  }) => checkoutMismatches(
    order,
    lines: lines,
    customerId: customerId,
    paid: paid,
    paymentMethod: paymentMethod,
    ship: ship,
    discount: discount,
    hold: hold,
    negativeReason: negativeReason,
  ).isEmpty;

  /// Names what [order] records differently from this checkout. Later
  /// fulfilment, cancellation, return and payments are not differences.
  static List<String> checkoutMismatches(
    Json order, {
    required List<CartLine> lines,
    required String customerId,
    required int paid,
    String? paymentMethod,
    required int ship,
    int discount = 0,
    required bool hold,
    String negativeReason = '',
  }) {
    final first = ((order['payments'] as List?) ?? const [])
        .whereType<Map>()
        .where((p) => p['id'] == '${order['requestId']}-first')
        .firstOrNull;
    return [
      if (!sameLines(order, lines)) 'Sản phẩm, số lượng hoặc ghi chú dòng',
      if (order['customerId'] != customerId) 'Khách hàng',
      if (order['ship'] != ship) 'Phí giao hàng',
      if ((order['discount'] ?? 0) != discount) 'Giảm giá',
      if (originallyHeld(order) != hold) 'Hình thức bán hoặc giữ hàng',
      if ((order['negativeReason'] ?? '') != negativeReason) 'Lý do bán âm',
      if ((first?['amount'] ?? 0) != paid) 'Tiền thu lúc lập đơn',
      if (first?['method'] != (paid > 0 ? paymentMethod : null))
        'Phương thức thu',
    ];
  }

  /// Per product, the quantity [lines] sell beyond what is available now.
  Map<String, int> shortages(Iterable<CartLine> lines) {
    final quantities = <String, int>{};
    for (final line in lines) {
      quantities.update(
        line.productId,
        (v) => v + line.area,
        ifAbsent: () => line.area,
      );
    }
    return {
      for (final entry in quantities.entries)
        if (entry.value > product(entry.key).available)
          entry.key: entry.value - max(0, product(entry.key).available),
    };
  }

  /// "Tên hàng: thiếu 2,5 m²" for each entry of [shortages].
  List<String> shortageLines(Map<String, int> short) => [
    for (final entry in short.entries)
      '${product(entry.key).name}: thiếu ${_exactQuantity(entry.value)} '
          '${product(entry.key).unit}',
  ];

  /// Stored 1/10.000 units written the Vietnamese way, without rounding.
  static String _exactQuantity(int units) {
    final rest = (units % 10000)
        .toString()
        .padLeft(4, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return '${units ~/ 10000}${rest.isEmpty ? '' : ',$rest'}';
  }

  Json checkout({
    required String requestId,
    required List<CartLine> lines,
    required String customerId,
    required int paid,
    required int ship,
    required bool hold,
    required Actor actor,
    String negativeReason = '',
    int discount = 0,
    String? paymentMethod,
  }) {
    actor.requireAccess();
    if (paymentMethod != null && !['cash', 'bank'].contains(paymentMethod)) {
      throw ArgumentError('Phương thức thanh toán không hợp lệ.');
    }
    // An owner closed this ID while the server held nothing for it: a send that
    // is still travelling or being retried must not create the sale afterwards.
    if (audit.any((row) => row['id'] == 'abandon-$requestId')) {
      throw StateError(
        'Chủ cửa hàng đã đóng mã đơn này khi máy chủ chưa có đơn. Mã không còn '
        'ghi được.',
      );
    }
    final existing = orders.where((o) => o['requestId'] == requestId);
    if (existing.isNotEmpty) return existing.first;
    if (requestId.isEmpty || lines.isEmpty) {
      throw ArgumentError('Đơn hàng chưa có mặt hàng hoặc thiếu mã đơn.');
    }
    if (paid < 0) throw ArgumentError('Nhập số tiền thu từ 0 đ.');
    if (ship < 0) throw ArgumentError('Nhập phí giao từ 0 đ.');
    final quantities = <String, int>{};
    final notes = <String, String>{};
    for (final line in lines) {
      notes[line.productId] = mergeLineNotes([
        notes[line.productId] ?? '',
        line.note,
      ]);
      if (notes[line.productId]!.length > 1000) {
        throw ArgumentError(
          'Lưu ý sản phẩm tối đa 1.000 ký tự; rút gọn trước khi chốt đơn.',
        );
      }
      if (line.area <= 0 || line.area > maxCheckoutLineArea) {
        throw ArgumentError(
          'Số lượng không hợp lệ hoặc vượt giới hạn một phiếu.',
        );
      }
      final saleProduct = product(line.productId);
      if (line.saleQuantity != null &&
          (line.saleUnit.isEmpty || saleDecimal(line.saleQuantity!) == '0')) {
        throw ArgumentError('Thiếu đơn vị hoặc số lượng bán không hợp lệ.');
      }
      if (line.saleUnit.isNotEmpty &&
          line.saleUnit != saleProduct.unit &&
          !saleProduct.isSecondaryUnit(line.saleUnit)) {
        throw StateError(
          'Đơn vị bán không còn phù hợp với ${saleProduct.name}.',
        );
      }
      quantities.update(
        line.productId,
        (v) => v + line.area,
        ifAbsent: () => line.area,
      );
    }
    int subtotal = 0;
    for (final entry in quantities.entries) {
      final p = product(entry.key);
      if (!p.active) throw StateError('Sản phẩm đã ngừng kinh doanh.');
      if (hold && entry.value > p.available) {
        throw StateError('${p.name} vượt tồn. Giữ hàng phải đủ tồn.');
      }
      subtotal += lineMoney(entry.value, p.price);
    }
    // Owner and sales may sell beyond stock, with a reason that is logged.
    // Measured before the lots change.
    final short = shortages(lines);
    if (short.isNotEmpty && negativeReason.trim().length < 5) {
      throw StateError(
        '${shortageLines(short).join('; ')}. Bán vượt tồn cần lý do ít nhất '
        '5 ký tự.',
      );
    }
    if (discount < 0 || discount > subtotal) {
      throw ArgumentError('Giảm giá phải từ 0 đến tổng tiền hàng.');
    }
    subtotal -= discount;
    final total = subtotal + ship;
    if (total > maxCheckoutTotal) {
      throw ArgumentError('Giá trị đơn vượt giới hạn một phiếu.');
    }
    if (paid > total) throw ArgumentError('Tiền thu vượt tổng đơn.');
    if (customerId.isEmpty && (paid < total || hold)) {
      throw StateError('Chọn khách để ghi công nợ hoặc giữ đơn.');
    }
    if (customerId.isNotEmpty && !customers.any((c) => c['id'] == customerId)) {
      throw StateError('Không tìm thấy khách hàng.');
    }
    if (customers.any((c) => c['id'] == customerId && c['active'] == false)) {
      throw StateError('Khách hàng đã ngừng sử dụng.');
    }
    _checkBookChange(customerId, total, paid);
    // Deduct/reserve ONCE per product. Then distribute exact lot allocations
    // across each sale line so cartons and loose items appear separately.
    final allocationPools = <String, List<Json>>{};
    for (final entry in quantities.entries) {
      final p = product(entry.key);
      int remaining = entry.value;
      final allocations = <Json>[];
      final sorted = [...p.lots]
        ..sort((a, b) => (a['date'] as String).compareTo(b['date']));
      for (final lot in sorted) {
        final available = (lot['area'] as int) - (lot['reserved'] as int);
        final take = min(remaining, max(0, available));
        if (take == 0) continue;
        if (hold) {
          lot['reserved'] += take;
        } else {
          lot['area'] -= take;
        }
        allocations.add({'lot': lot['id'], 'area': take, 'cost': lot['cost']});
        remaining -= take;
        if (remaining == 0) break;
      }
      if (remaining > 0) {
        p.lots.add({
          'id': 'AM-$requestId',
          'date': DateTime.now().toIso8601String(),
          'area': -remaining,
          'reserved': 0,
          'cost': 0,
          'ratio': p.ratio,
        });
        allocations.add({
          'lot': 'AM-$requestId',
          'area': remaining,
          'cost': null,
        });
      }
      allocationPools[entry.key] = allocations;
    }

    // Each line gets its exact portion of the allocations. This also lets
    // existing return/cancel/fulfil flows operate without double-counting.
    final nextAllocationIndex = <String, int>{};
    final partialAllocationUsed = <String, int>{};
    final quantityLeft = Map<String, int>.from(quantities);
    final moneyLeft = <String, int>{
      for (final entry in quantities.entries)
        entry.key: lineMoney(entry.value, product(entry.key).price),
    };
    final snapshots = <Json>[];
    for (final line in lines) {
      final p = product(line.productId);
      final pool = allocationPools[p.id]!;
      var index = nextAllocationIndex[p.id] ?? 0;
      var offset = partialAllocationUsed[p.id] ?? 0;
      var needed = line.area;
      final allocations = <Json>[];
      while (needed > 0) {
        if (index >= pool.length) {
          throw StateError('Không đủ phân bổ tồn kho để lập chứng từ.');
        }
        final source = pool[index];
        final available = (source['area'] as int) - offset;
        final take = min(needed, available);
        allocations.add({
          'lot': source['lot'],
          'area': take,
          'cost': source['cost'],
        });
        needed -= take;
        offset += take;
        if (offset == source['area']) {
          index++;
          offset = 0;
        }
      }
      nextAllocationIndex[p.id] = index;
      partialAllocationUsed[p.id] = offset;
      final isLast = quantityLeft[p.id] == line.area;
      final amount = isLast
          ? moneyLeft[p.id]!
          : min(moneyLeft[p.id]!, lineMoney(line.area, p.price));
      moneyLeft[p.id] = moneyLeft[p.id]! - amount;
      quantityLeft[p.id] = quantityLeft[p.id]! - line.area;
      snapshots.add({
        'productId': p.id,
        'code': p.code,
        'name': p.name,
        if (line.note.isNotEmpty) 'note': line.note,
        'unit': p.unit,
        if (line.saleUnit.isNotEmpty) 'saleUnit': line.saleUnit,
        if (line.saleQuantity != null) ...{
          'saleQuantity': saleDecimal(line.saleQuantity!),
          'salePrice': salePriceSnapshot(
            p.price,
            p.factorForUnit(line.saleUnit),
          ),
        },
        'price': p.price,
        'ratio': p.ratio,
        'area': line.area,
        'amount': amount,
        'allocations': allocations,
      });
    }
    final at = DateTime.now().toUtc().toIso8601String();
    var sequence = orders.length + 1;
    while (orders.any((o) => o['id'] == 'DH-$sequence')) {
      sequence++;
    }
    final customer = customers.where((c) => c['id'] == customerId).firstOrNull;
    final order = <String, dynamic>{
      'id': 'DH-$sequence',
      if (customer != null) 'customerName': customer['name'] ?? '',
      if (customer != null) 'customerPhone': customer['phone'] ?? '',
      if (customer != null) 'customerAddress': customer['address'] ?? '',
      'requestId': requestId,
      'customerId': customerId,
      'lines': snapshots,
      'subtotal': subtotal,
      if (discount > 0) 'discount': discount,
      'ship': ship,
      'total': total,
      'status': hold ? 'Giữ hàng' : 'Đã bán',
      'payments': paid == 0
          ? <Json>[]
          : <Json>[
              {
                'id': '$requestId-first',
                'amount': paid,
                'method': ?paymentMethod,
                'at': at,
                'actor': actor.id,
              },
            ],
      'at': at,
      'actor': actor.id,
      'negativeReason': negativeReason,
    };
    orders.insert(0, order);
    for (final line in snapshots) {
      stockMoves.insert(0, {
        'product': line['code'],
        'area': -line['area'],
        'type': hold ? 'Giữ hàng' : 'Bán hàng',
        'lot': requestId,
        'actor': actor.id,
        'at': at,
      });
    }
    log(
      actor,
      hold
          ? 'Giữ đơn'
          : short.isEmpty
          ? 'Chốt đơn'
          : 'Chốt đơn vượt tồn',
      order['id'],
      'Tổng $total đ; thu $paid đ. '
      '${short.isEmpty ? negativeReason : '${shortageLines(short).join('; ')}. Lý do bán vượt tồn: ${negativeReason.trim()}'}',
    );
    notifications.insert(0, {
      'id': requestId,
      'event': 'Đơn mới ${order['id']}',
      'at': at,
      'status': 'Chưa gửi • chưa kết nối Messenger',
    });
    return order;
  }

  /// Full return of a *sold* order, only by owner. Reinstates each original
  /// lot allocation and records an external/manual cash refund. No deletion.
  /// Partial returns and automatic bank transfer are intentionally unsupported.
  void returnSoldOrder(
    String orderId,
    String reason,
    Actor actor, {
    required bool cashWasReturned,
    String refundMethod = '',
  }) {
    actor.requireAdmin();
    if (reason.trim().length < 5) {
      throw ArgumentError('Nhập lý do trả hàng ít nhất 5 ký tự.');
    }
    final o = orders.firstWhere((x) => x['id'] == orderId);
    if (o['status'] != 'Đã bán') {
      throw StateError('Chỉ trả toàn bộ đơn đã bán, chưa trả lần nào.');
    }
    final paid = netCollected(o);
    final method = refundMethod.trim();
    if (paid > 0 && !['', 'Tiền mặt', 'Chuyển khoản', 'Đã hoàn thủ công'].contains(method)) {
      throw ArgumentError('Chọn Tiền mặt hoặc Chuyển khoản cho khoản hoàn.');
    }
    if (paid > 0 && !cashWasReturned) {
      throw StateError(
        'Đơn đã thu tiền. Phải xác nhận đã hoàn tiền ngoài phần mềm.',
      );
    }
    if (deliveries.any(
      (d) =>
          (d['orderId'] == orderId || d['id'] == 'delivery-$orderId') &&
          d['status'] != 'Đã hủy',
    )) {
      throw StateError(
        'Đơn có giao hàng liên quan: xử lý giao hàng trước khi trả.',
      );
    }
    _checkBookChange(
      o['customerId'] as String,
      -(o['total'] as int),
      -settledAmount(o),
    );
    // Validate ALL references before mutating any quantity.
    final restocks = <({Product product, Json lot, int quantity})>[];
    for (final raw in o['lines'] as List) {
      final line = Json.from(raw as Map);
      final p = product(line['productId'] as String);
      var allocated = 0;
      for (final item in line['allocations'] as List) {
        final allocation = Json.from(item as Map);
        final matches = p.lots.where((l) => l['id'] == allocation['lot']);
        if (matches.length != 1 || (allocation['area'] as int) <= 0) {
          throw StateError(
            'Thiếu lô gốc của $orderId; không được cộng tồn bằng tay.',
          );
        }
        allocated += allocation['area'] as int;
        restocks.add((
          product: p,
          lot: matches.single,
          quantity: allocation['area'] as int,
        ));
      }
      if (allocated <= 0 || allocated != line['area']) {
        throw StateError('Phân bổ lô không khớp số lượng trả.');
      }
    }
    final at = DateTime.now().toUtc().toIso8601String();
    for (final record in restocks) {
      record.lot['area'] = (record.lot['area'] as int) + record.quantity;
      record.lot['hiddenFromInventory'] = false;
      stockMoves.insert(0, {
        'id': const Uuid().v4(),
        'product': record.product.code,
        'area': record.quantity,
        'type': 'Trả hàng đã bán',
        'lot': record.lot['id'],
        'orderId': orderId,
        'actor': actor.id,
        'at': at,
      });
    }
    o['status'] = 'Đã trả hàng';
    o['returnId'] = const Uuid().v4();
    o['returnedAt'] = at;
    o['returnedBy'] = actor.id;
    o['returnReason'] = reason.trim();
    // refund records cash actually paid back, NOT a scheduled payout.
    o['refund'] = collected(o);
    if (paid > 0) o['refundMethod'] = method.isEmpty ? 'Đã hoàn thủ công' : method;
    log(
      actor,
      'Trả toàn bộ đơn và hoàn tiền',
      orderId,
      'Trả ${restocks.length} phân bổ lô, hoàn $paid đ (ngoài ứng dụng). '
          'Lý do: ${reason.trim()}',
      refundVoucher: paid > 0
          ? _refundVoucher(o, paid, o['refundMethod'] as String)
          : null,
    );
  }

  static int collected(Json order) => (order['payments'] as List)
      .where((p) => p['voided'] != true)
      .fold<int>(0, (v, p) => v + (p['amount'] as int));
  static int netCollected(Json order) =>
      collected(order) - ((order['refund'] as int?) ?? 0);

  static bool hasOpenBalance(Json order) =>
      !['Đã hủy', 'Đã trả hàng'].contains(order['status']);

  static int settledAmount(Json order) => hasOpenBalance(order)
      ? netCollected(order).clamp(0, order['total'] as int)
      : 0;

  static int balanceDue(Json order) => hasOpenBalance(order)
      ? (order['total'] as int) - settledAmount(order)
      : 0;

  static int retainedOverpayment(Json order) => hasOpenBalance(order)
      ? max(0, netCollected(order) - (order['total'] as int))
      : 0;

  Json _refundVoucher(Json order, int amount, String method) => {
    'amount': amount,
    'date': DateTime.now()
        .toUtc()
        .add(const Duration(hours: 7))
        .toIso8601String()
        .substring(0, 10),
    'method': method,
    'beneficiary': (order['customerName'] as String?)?.trim().isNotEmpty == true
        ? order['customerName']
        : customers
                  .where((row) => row['id'] == order['customerId'])
                  .firstOrNull?['name'] ??
              'Khách lẻ',
  };
  void _checkHeldAllocations(Json order) {
    final needed = <Json, int>{};
    for (final line in order['lines']) {
      final p = product(line['productId']);
      var allocated = 0;
      for (final allocation in line['allocations']) {
        final lot = p.lots.singleWhere((l) => l['id'] == allocation['lot']);
        final quantity = allocation['area'];
        if (quantity is! int || quantity <= 0) {
          throw StateError('Số lượng giữ theo lô không hợp lệ.');
        }
        allocated += quantity;
        final total = (needed[lot] ?? 0) + quantity;
        if (total > (lot['reserved'] as int) || total > (lot['area'] as int)) {
          throw StateError('Lô giữ hàng không đủ, cần đối chiếu chứng từ.');
        }
        needed[lot] = total;
      }
      if (allocated <= 0 || allocated != line['area']) {
        throw StateError('Phân bổ lô không khớp số lượng giữ.');
      }
    }
  }

  void cancelHeld(
    String id,
    String reason,
    Actor actor, {
    bool depositRefunded = false,
    String refundMethod = '',
  }) {
    actor.requireAccess();
    final o = orders.firstWhere((o) => o['id'] == id);
    if (o['status'] == 'Đã hủy') return;
    if (o['status'] != 'Giữ hàng' || reason.trim().isEmpty) {
      throw StateError('Chỉ hủy đơn giữ và phải ghi lý do.');
    }
    final deposit = netCollected(o);
    if (deposit > 0) {
      actor.requireAdmin();
      if (!depositRefunded || refundMethod.trim().isEmpty) {
        throw StateError(
          'Chỉ chủ cửa hàng được xác nhận đã hoàn cọc '
          'ngoài phần mềm và phải chọn phương thức hoàn.',
        );
      }
    }
    _checkBookChange(o['customerId'], -(o['total'] as int), -settledAmount(o));
    _checkHeldAllocations(o);
    for (final line in o['lines']) {
      final p = product(line['productId']);
      for (final allocation in line['allocations']) {
        p.lots.firstWhere((l) => l['id'] == allocation['lot'])['reserved'] -=
            allocation['area'];
      }
      stockMoves.insert(0, {
        'id': const Uuid().v4(),
        'product': p.code,
        'area': line['area'],
        'type': 'Hủy giữ',
        'lot': id,
        'actor': actor.id,
        'at': DateTime.now().toUtc().toIso8601String(),
      });
    }
    o['status'] = 'Đã hủy';
    o['refund'] = collected(o);
    if (deposit > 0) {
      o['refundMethod'] = refundMethod.trim();
      o['refundConfirmedBy'] = actor.id;
      o['refundConfirmedAt'] = DateTime.now().toUtc().toIso8601String();
    }
    o['cancelReason'] = reason.trim();
    o['cancelledBy'] = actor.id;
    o['cancelledAt'] = DateTime.now().toUtc().toIso8601String();
    log(
      actor,
      'Hủy giữ và hoàn cọc',
      id,
      'Đã ghi hoàn thêm $deposit đ. ${reason.trim()}',
      refundVoucher: deposit > 0
          ? _refundVoucher(o, deposit, refundMethod.trim())
          : null,
    );
  }

  void correctPayment(
    String orderId,
    String paymentId,
    int replacementAmount,
    String reason,
    String correctionId,
    Actor actor,
  ) {
    actor.requireAccess();
    final o = orders.firstWhere((o) => o['id'] == orderId);
    if (['Đã hủy', 'Đã trả hàng'].contains(o['status'])) {
      throw StateError('Không sửa thu tiền của đơn đã hủy hoặc trả hàng.');
    }
    final payments = o['payments'] as List;
    if (payments.any(
      (p) => p['id'] == correctionId || p['correctionId'] == correctionId,
    )) {
      return;
    }
    final old = payments.firstWhere((p) => p['id'] == paymentId);
    if (old['voided'] == true ||
        replacementAmount < 0 ||
        reason.trim().isEmpty) {
      throw ArgumentError('Lần thu đã hủy hoặc thiếu số tiền / lý do hợp lệ.');
    }
    final nextNet =
        netCollected(o) - (old['amount'] as int) + replacementAmount;
    if (nextNet < 0) {
      throw ArgumentError('Tiền thu sau điều chỉnh thấp hơn tiền đã hoàn.');
    }
    final total = o['total'] as int;
    if (nextNet > max(total, netCollected(o))) {
      throw ArgumentError('Sửa tiền thu làm vượt tổng đơn.');
    }
    _checkBookChange(
      o['customerId'],
      0,
      min(nextNet, total) - settledAmount(o),
    );
    old['voided'] = true;
    old['correctionId'] = correctionId;
    old['voidReason'] = reason.trim();
    old['voidedBy'] = actor.id;
    if (replacementAmount > 0) {
      payments.add({
        'id': correctionId,
        'amount': replacementAmount,
        'actor': actor.id,
        'at': DateTime.now().toUtc().toIso8601String(),
        'replaces': paymentId,
      });
    }
    final customer = customers
        .where((c) => c['id'] == o['customerId'])
        .firstOrNull;
    if (customer?['active'] == false && debt(o['customerId']) > 0) {
      customer!['active'] = true;
      log(
        actor,
        'Hiện lại khách có công nợ',
        customer['id'],
        'Điều chỉnh lần thu làm phát sinh công nợ; hiển thị lại để theo dõi.',
      );
    }
    log(
      actor,
      'Điều chỉnh lần thu',
      orderId,
      '${old['amount']} đ → $replacementAmount đ. ${reason.trim()}',
    );
  }

  void fulfilHeld(String id, Actor actor) {
    actor.requireAccess();
    final o = orders.firstWhere((o) => o['id'] == id);
    if (o['status'] == 'Đã bán') return;
    if (o['status'] != 'Giữ hàng') {
      throw StateError('Đơn không ở trạng thái giữ hàng.');
    }
    _checkHeldAllocations(o);
    for (final line in o['lines']) {
      final p = product(line['productId']);
      for (final allocation in line['allocations']) {
        final lot = p.lots.firstWhere((l) => l['id'] == allocation['lot']);
        lot['reserved'] -= allocation['area'];
        lot['area'] -= allocation['area'];
      }
      stockMoves.insert(0, {
        'product': p.code,
        'area': -line['area'],
        'type': 'Xuất đơn giữ',
        'lot': id,
        'actor': actor.id,
        'at': DateTime.now().toUtc().toIso8601String(),
      });
    }
    o['status'] = 'Đã bán';
    o['soldAt'] = DateTime.now().toUtc().toIso8601String();
    log(
      actor,
      'Xuất đơn giữ',
      id,
      'Tiền cọc giữ nguyên trong lịch sử thu, không thu lại.',
    );
  }

  ({int receivable, int received}) customerBook(String customerId) {
    final customer = customers.where((c) => c['id'] == customerId).firstOrNull;
    final sold = orders.where(
      (o) =>
          o['customerId'] == customerId &&
          !['Đã hủy', 'Đã trả hàng'].contains(o['status']),
    );
    return (
      receivable:
          sold.fold<int>(0, (s, o) => s + (o['total'] as int)) +
          (customer?['receivableAdjustment'] as int? ?? 0),
      received:
          sold.fold<int>(0, (s, o) => s + settledAmount(o)) +
          (customer?['receivedAdjustment'] as int? ?? 0),
    );
  }

  int debt(String customerId) {
    final book = customerBook(customerId);
    return book.receivable - book.received;
  }

  /// The order balance and the adjusted customer book both bound a receipt.
  int collectible(Json order) {
    if (['Đã hủy', 'Đã trả hàng'].contains(order['status'])) return 0;
    final due = balanceDue(order);
    final customerId = order['customerId'] as String;
    return max(0, customerId.isEmpty ? due : min(due, debt(customerId)));
  }

  void _checkBookChange(String customerId, int totalDelta, int paidDelta) {
    if (customerId.isEmpty) return;
    final before = customerBook(customerId);
    final total = before.receivable + totalDelta,
        paid = before.received + paidDelta;
    if (total < 0 || paid < 0 || paid > total) {
      throw StateError(
        'Sổ công nợ có điều chỉnh không còn khớp thao tác này. Nhờ admin đối chiếu Phải thu/Đã thu trước.',
      );
    }
  }

  void adjustCustomerBook(
    String customerId,
    int receivable,
    int received,
    String reason,
    Actor actor, {
    required int expectedReceivable,
    required int expectedReceived,
  }) {
    actor.requireAccess();
    if (receivable < 0 ||
        received < 0 ||
        received > receivable ||
        receivable > 9000000000000 ||
        reason.trim().isEmpty) {
      throw ArgumentError(
        'Phải thu/đã thu phải là số không âm, đã thu không vượt phải thu và cần lý do.',
      );
    }
    final customer = customers.firstWhere((c) => c['id'] == customerId);
    if (customer['active'] == false) {
      throw StateError('Khách đã ngừng sử dụng.');
    }
    final before = customerBook(customerId);
    if (before.receivable != expectedReceivable ||
        before.received != expectedReceived) {
      throw StateError('Sổ công nợ vừa thay đổi. Mở lại trước khi sửa.');
    }
    final recordedReceipts =
        before.received - (customer['receivedAdjustment'] as int? ?? 0);
    if (received < recordedReceipts) {
      throw StateError(
        'Đã thu không được thấp hơn tổng phiếu thu hợp lệ. '
        'Nếu ghi nhầm tiền, hãy sửa lần thu trên đúng đơn hàng.',
      );
    }
    customer['receivableAdjustment'] =
        (customer['receivableAdjustment'] as int? ?? 0) +
        receivable -
        before.receivable;
    customer['receivedAdjustment'] =
        (customer['receivedAdjustment'] as int? ?? 0) +
        received -
        before.received;
    customer['ledgerVersion'] = (customer['ledgerVersion'] as int? ?? 0) + 1;
    log(
      actor,
      'Điều chỉnh sổ công nợ',
      customerId,
      'Phải thu ${before.receivable} → $receivable đ; đã thu ${before.received} → $received đ. ${reason.trim()}',
    );
  }

  void archiveCustomer(String customerId, Actor actor) {
    actor.requireAccess();
    final customer = customers.firstWhere((c) => c['id'] == customerId);
    if (customer['active'] == false) return;
    if (debt(customerId) != 0 ||
        orders.any(
          (o) => o['customerId'] == customerId && o['status'] == 'Giữ hàng',
        )) {
      throw StateError(
        'Khách còn số dư công nợ hoặc đơn giữ hàng. Xử lý trước khi xóa khỏi danh sách.',
      );
    }
    customer['active'] = false;
    log(
      actor,
      'Ẩn khách hàng',
      customerId,
      'Ẩn ${customer['name']}; giữ hóa đơn và lịch sử.',
    );
  }

  void recordPayment(
    String orderId,
    int amount,
    String paymentId,
    Actor actor, {
    String? paymentMethod,
  }) {
    actor.requireAccess();
    if (paymentMethod != null && !['cash', 'bank'].contains(paymentMethod)) {
      throw ArgumentError('Phương thức thanh toán không hợp lệ.');
    }
    final o = orders.firstWhere((o) => o['id'] == orderId);
    if (['Đã hủy', 'Đã trả hàng'].contains(o['status'])) {
      throw StateError('Không thu thêm tiền cho đơn đã hủy hoặc trả hàng.');
    }
    final payments = o['payments'] as List;
    if (payments.any((p) => p['id'] == paymentId)) return;
    if (amount <= 0 || amount > balanceDue(o)) {
      throw ArgumentError('Tiền thu phải dương và không vượt số còn nợ.');
    }
    _checkBookChange(o['customerId'], 0, amount);
    payments.add({
      'id': paymentId,
      'amount': amount,
      'method': ?paymentMethod,
      'actor': actor.id,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
    log(actor, 'Thu nợ', orderId, '$amount đ');
  }

  void finishDelivery(String id, Actor actor) {
    actor.requireAccess(); // Latest requirement grants sales staff this right too.
    final d = deliveries.firstWhere((d) => d['id'] == id);
    if (d['status'] == 'Đã xong') return;
    if (d['status'] != 'Đang giao') {
      throw StateError(
        'Chỉ hoàn tất chuyến đang giao, không được mở lại chuyến đã hủy.',
      );
    }
    d['status'] = 'Đã xong';
    d['finishedBy'] = actor.id;
    d['finishedAt'] = DateTime.now().toUtc().toIso8601String();
    log(actor, 'Hoàn tất chuyến', id, 'Xác nhận đã giao xong');
    notifications.insert(0, {
      'id': 'delivery-$id',
      'event': 'Chuyến $id đã xong',
      'at': d['finishedAt'],
      'status': 'Chưa gửi • chưa kết nối Messenger',
    });
  }

  void cancelDelivery(String id, String reason, Actor actor) {
    actor.requireAccess();
    if (reason.trim().length < 5) {
      throw ArgumentError('Cần lý do hủy chuyến ít nhất 5 ký tự.');
    }
    final d = deliveries.firstWhere((d) => d['id'] == id);
    if (d['status'] == 'Đã hủy') return;
    if (d['status'] != 'Đang giao') {
      throw StateError(
        'Chuyến đã hoàn thành: không được hủy trực tiếp. '
        'Cần xử lý trả hàng/điều chỉnh có chứng từ.',
      );
    }
    d['status'] = 'Đã hủy';
    d['cancelledAt'] = DateTime.now().toUtc().toIso8601String();
    d['cancelledBy'] = actor.id;
    d['cancelReason'] = reason.trim();
    log(actor, 'Hủy chuyến giao', id, reason.trim());
  }

  void setSalary(String id, int salary, int advance, Actor actor) {
    actor.requireAccess();
    if (salary < 0 || advance < 0) {
      throw ArgumentError('Nhập lương và số đã ứng / đã trả là số tiền từ 0 đ.');
    }
    if (advance > salary) {
      throw ArgumentError('Số đã ứng / đã trả không được lớn hơn lương kỳ này.');
    }
    final p = payroll.firstWhere((p) => p['id'] == id);
    log(
      actor,
      'Sửa lương',
      id,
      '${p['salary']} / ${p['advance']} → $salary / $advance',
    );
    p['salary'] = salary;
    p['advance'] = advance;
  }

  factory ShopData.sample() {
    final now = DateTime.now();
    final specs = [
      [
        'PR6060VD',
        'Prime vân đá trắng',
        '60×60',
        'Prime',
        240000,
        14400,
        100,
        65,
      ],
      [
        'DT8080XM',
        'Đồng Tâm xám mờ',
        '80×80',
        'Đồng Tâm',
        320000,
        12800,
        50,
        25,
      ],
      [
        'VG6060BE',
        'Viglacera kem bóng',
        '60×60',
        'Viglacera',
        260000,
        14400,
        8,
        70,
      ],
      [
        'PR3060CT',
        'Prime chống trơn',
        '30×60',
        'Prime',
        180000,
        14400,
        120,
        20,
      ],
      [
        'DT6060VM',
        'Đồng Tâm vân mây',
        '60×60',
        'Đồng Tâm',
        245000,
        14400,
        68,
        40,
      ],
      [
        'VG8080DX',
        'Viglacera đá xám',
        '80×80',
        'Viglacera',
        335000,
        12800,
        4,
        12,
      ],
    ];
    return ShopData(
      products: specs
          .map(
            (s) => Product(
              id: s[0] as String,
              code: s[0] as String,
              name: s[1] as String,
              size: s[2] as String,
              supplier: s[3] as String,
              price: s[4] as int,
              ratio: s[5] as int,
              minimum: (s[5] as int) * 10,
              lots: [
                {
                  'id': 'LO-${s[0]}',
                  'date': now
                      .subtract(Duration(days: s[7] as int))
                      .toIso8601String(),
                  'area': (s[5] as int) * (s[6] as int),
                  'reserved': 0,
                  'cost': ((s[4] as int) * .7).round(),
                  'ratio': s[5],
                },
              ],
            ),
          )
          .toList(),
      orders: [],
      customers: [
        {
          'id': 'KH001',
          'name': 'Anh Minh • Công trình Gò Dầu',
          'phone': '0900000001',
        },
        {'id': 'KH002', 'name': 'Chị Lan', 'phone': '0900000002'},
      ],
      deliveries: [],
      payroll: [
        {
          'id': 'NV001',
          'name': 'Anh Hùng',
          'period': '${now.month}/${now.year}',
          'salary': 8000000,
          'advance': 2000000,
        },
      ],
      audit: [],
      notifications: [],
      stockMoves: [],
    );
  }
}
