import 'shop.dart';
import 'unit_rules.dart';

DateTime? purchaseDate(Json order) =>
    DateTime.tryParse('${order['soldAt'] ?? order['at'] ?? ''}')?.toLocal();

List<Json> purchasesFor(ShopData data, String customerId) {
  final orders = data.orders
      .where(
        (order) =>
            order['customerId'] == customerId &&
            order['adminDeleted'] != true &&
            const ['Đã bán', 'Đã trả hàng', 'Đã hủy'].contains(order['status']),
      )
      .toList();
  orders.sort(
    (a, b) => (purchaseDate(b)?.millisecondsSinceEpoch ?? 0).compareTo(
      purchaseDate(a)?.millisecondsSinceEpoch ?? 0,
    ),
  );
  return orders;
}

int purchaseTotal(Iterable<Json> orders) => orders
    .where((order) => order['status'] == 'Đã bán')
    .fold(0, (sum, order) => sum + (order['total'] as int? ?? 0));

Product? reorderProduct(ShopData data, Json line) => data.products
    .where((product) => product.id == line['productId'])
    .firstOrNull;

String? reorderProductProblem(Product? product) {
  if (product == null || product.deleted) return 'Hàng đã xóa hoặc không còn.';
  if (!product.active || product.archivedFromLists) {
    return 'Hàng đã ẩn hoặc ngừng bán.';
  }
  if (product.available <= 0) return 'Hết tồn khả dụng.';
  return null;
}

({String unit, String quantity, bool fromSnapshot}) previousPurchase(
  Json line,
) {
  final unit = line['saleUnit'];
  final value = line['saleQuantity'];
  if (unit is String && unit.isNotEmpty && value != null) {
    try {
      final quantity = saleDecimal('$value');
      if (quantity != '0') {
        return (unit: unit, quantity: quantity, fromSnapshot: true);
      }
    } on FormatException {
      // Legacy or malformed snapshots still have a base quantity.
    }
  }
  final base = line['unit'];
  final area = line['area'];
  return (
    unit: base is String ? base : '',
    quantity: area is int && area > 0
        ? saleDecimal('${area / productUnitScale}')
        : '',
    fromSnapshot: false,
  );
}

CartLine reorderLine(Product product, String unit, String input) {
  final problem = reorderProductProblem(product);
  if (problem != null) throw StateError(problem);
  if (unit != product.unit && !product.isSecondaryUnit(unit)) {
    throw ArgumentError('Chọn đơn vị đang bán.');
  }
  final quantity = saleDecimal(input);
  final scaled = baseQuantityFromInput(
    quantity: double.parse(quantity),
    packRatio: product.ratio,
    byPack: product.isSecondaryUnit(unit),
  );
  if (scaled > maxCheckoutLineArea) {
    throw ArgumentError('Số lượng vượt giới hạn.');
  }
  return CartLine(product.id, scaled, saleUnit: unit, saleQuantity: quantity);
}

int cartSubtotal(ShopData data, Iterable<CartLine> lines) {
  final quantities = <String, int>{};
  for (final line in lines) {
    quantities.update(
      line.productId,
      (weight) => weight + line.area,
      ifAbsent: () => line.area,
    );
  }
  return quantities.entries.fold(
    0,
    (sum, item) => sum + lineMoney(item.value, data.product(item.key).price),
  );
}

void checkReorderStock(
  ShopData data,
  Iterable<CartLine> existing,
  Iterable<CartLine> added,
) {
  final quantities = <String, int>{};
  for (final line in added) {
    quantities.update(
      line.productId,
      (area) => area + line.area,
      ifAbsent: () => line.area,
    );
  }
  for (final line in existing) {
    if (quantities.containsKey(line.productId)) {
      quantities[line.productId] = quantities[line.productId]! + line.area;
    }
  }
  for (final item in quantities.entries) {
    final product = data.product(item.key);
    if (item.value > product.available) {
      throw StateError('${product.name}: vượt tồn khả dụng.');
    }
  }
}
