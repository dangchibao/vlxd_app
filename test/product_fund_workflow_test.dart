import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:vlxd_app/controllers/shop_controller.dart';
import 'package:vlxd_app/domain/business_ledger.dart';
import 'package:vlxd_app/domain/shop.dart';
import 'package:vlxd_app/ui/app.dart';

import 'shop_test.dart' show MemoryRepository;
import 'accounting_linkage_test.dart' show owner, purchase, supplier;
import 'v91_initial_stock_test.dart' show input, receiptPayment, tapVisible, type;

class _DelayedRepository extends MemoryRepository {
  Completer<void>? pending;
  int writes = 0;

  @override
  Future<void> save(ShopData data) async {
    writes++;
    if (pending != null) await pending!.future;
    await super.save(data);
  }
}

void main() {
  tearDown(() => Get.reset());

  Future<ShopController> mount(
    WidgetTester tester,
    ShopData data,
    MemoryRepository repo,
    Widget child, {
    double width = 390,
  }) async {
    Get.testMode = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 850);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final shop = Get.put(ShopController(repo, data))..enterDemo(Role.owner);
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(body: GetBuilder<ShopController>(builder: (_) => child)),
      ),
    );
    await tester.pumpAndSettle();
    return shop;
  }

  testWidgets(
    'Kho carries the typed name and the newly saved SKU into receiving',
    (tester) async {
      final shop = await mount(
        tester,
        ShopData.empty(),
        MemoryRepository(),
        const InventoryPage(),
      );
      await tapVisible(tester, find.widgetWithText(FilledButton, 'Nhập kho'));
      final search = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Mã hoặc tên hàng',
      );
      await tester.enterText(search, 'Đá xanh thử');
      await tapVisible(tester, find.text('Thêm hàng mới'));
      expect(
        tester.widget<TextField>(input('Tên sản phẩm')).controller!.text,
        'Đá xanh thử',
      );
      await tapVisible(tester, find.text('Hủy'));
      final editor = find.descendant(
        of: search,
        matching: find.byType(EditableText),
      );
      expect(
        tester.widget<EditableText>(editor).controller.text,
        'Đá xanh thử',
      );
      await tapVisible(tester, find.text('Thêm hàng mới'));
      final price = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.labelText?.startsWith('Giá bán đ/') ?? false),
        );
      await tester.ensureVisible(price);
      await tester.enterText(price, '150000');
      await tapVisible(
        tester,
        find.byKey(const ValueKey('initial-receipt-toggle')),
      );
      await tapVisible(tester, find.text('Lưu sản phẩm'));
      expect(shop.data.products, hasLength(1));
      expect(find.text('Chọn hàng nhập kho'), findsNothing);
      expect(find.text('Đã thêm Đá xanh thử vào danh mục.'), findsOneWidget);
      await tapVisible(tester, find.widgetWithText(SnackBarAction, 'Nhập kho'));
      expect(find.text('Nhập hàng theo lô'), findsOneWidget);
      final product = shop.data.products.single;
      await type(tester, 'Số lượng (${product.packUnit})', '2');
      await type(tester, 'Giá nhập (đ/${product.packUnit})', '10000');
      await tapVisible(tester, receiptPayment());
      await tapVisible(tester, find.text('Nhập tồn cũ / chỉ ghi kho').last);
      await tapVisible(tester, find.text('Nhập hàng'));
      expect(shop.data.stockMoves.single['productId'], product.id);
      expect(find.textContaining('Đã nhập kho Đá xanh thử'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Inspecting a matching SKU and cancelling its receipt keeps the original draft',
    (tester) async {
      final data = ShopData.sample();
      final previous = data.product('PR6060VD');
      await mount(
        tester,
        data,
        MemoryRepository(),
        Builder(
          builder: (ctx) => TextButton(
            onPressed: () => editProduct(ctx),
            child: const Text('Thêm hàng'),
          ),
        ),
      );
      await tapVisible(tester, find.text('Thêm hàng'));
      await type(tester, 'Tên sản phẩm', previous.name);
      await type(tester, 'Mã sản phẩm / mã vạch', 'BAN-NHAP');
      await tapVisible(tester, find.text('Mở sản phẩm cũ').first);
      expect(find.text('Chi tiết sản phẩm'), findsOneWidget);
      await tapVisible(tester, find.text('Hủy').last);
      expect(
        tester
            .widget<TextField>(input('Mã sản phẩm / mã vạch'))
            .controller!
            .text,
        'BAN-NHAP',
      );
      await tapVisible(tester, find.text('Dùng lại & nhập kho').first);
      await tapVisible(tester, find.text('Hủy').last);
      expect(
        tester.widget<TextField>(input('Tên sản phẩm')).controller!.text,
        previous.name,
      );
      expect(
        tester
            .widget<TextField>(input('Mã sản phẩm / mã vạch'))
            .controller!
            .text,
        'BAN-NHAP',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Pay from the supplier directory only offers that supplier’s bills',
    (tester) async {
      final data = purchase(paid: 0);
      supplier(data, 'vendor-b', 'NCC-B', 'Kho Gạch B');
      final product = data.product('p');
      BusinessLedger.receiveWithSettlement(
        data,
        owner,
        id: 'second',
        productId: product.id,
        quantity: 10000,
        unitCost: 4000,
        receiptDate: DateTime.now(),
        supplierId: 'vendor-b',
        paid: 0,
        method: 'cash',
        expectedRatio: product.ratio,
        expectedUnit: product.unit,
        expectedSecondaryUnit: product.hasPackConversion
            ? product.secondaryUnit
            : '',
      );
      final shop = await mount(
        tester,
        data,
        MemoryRepository(),
        Builder(
          builder: (_) => SingleChildScrollView(
            child: BusinessLedgerPanel(
              controller: Get.find(),
              section: BusinessLedgerSection.supplier,
            ),
          ),
        ),
      );
      await tapVisible(tester, find.text('Kho Gạch A').first);
      await tapVisible(tester, find.text('Trả nhà cung cấp'));
      final selector = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Chứng từ',
      );
      final options = tester
          .widget<DropdownButton<String>>(
            find.descendant(
              of: selector,
              matching: find.byType(DropdownButton<String>),
            ),
          )
          .items!;
      expect(options.map((e) => e.value), ['bill-in']);
      await type(tester, 'Số tiền', '2000');
      await tapVisible(tester, find.text('Lưu'));
      expect(
        BusinessLedger.of(shop.data, 'supplierPay').single['ref'],
        'bill-in',
      );
      final bills = BusinessLedger.of(shop.data, 'supplierBill');
      expect(
        BusinessLedger.supplierDue(
          shop.data,
          bills.firstWhere((r) => r['id'] == 'bill-second'),
        ),
        4000,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [320.0, 1440.0]) {
    testWidgets(
      'Fund expense failure, retry, double tap and voucher at $width',
      (tester) async {
        final repo = _DelayedRepository();
        final shop = await mount(
          tester,
          ShopData.empty(),
          repo,
          Builder(
            builder: (_) => SingleChildScrollView(
              child: BusinessLedgerPanel(controller: Get.find()),
            ),
          ),
          width: width,
        );
        final bankCard = find
            .ancestor(of: find.text('Ngân hàng'), matching: find.byType(Card))
            .first;
        await tapVisible(
          tester,
          find.descendant(of: bankCard, matching: find.text('Thiết lập số dư')),
        );
        await type(tester, 'Số dư thực tế xác nhận', '500000');
        await tapVisible(tester, find.text('Lưu'));
        expect(BusinessLedger.fund(shop.data, 'bank').subtotal, 500000);
        expect(BusinessLedger.fund(shop.data, 'cash').subtotal, isNull);
        await tapVisible(tester, find.text('Ghi chi phí'));
        await type(tester, 'Nội dung', 'Tiền điện kho');
        await type(tester, 'Số tiền', '120000');
        await tapVisible(
          tester,
          find.widgetWithText(DropdownButtonFormField<String>, 'Quỹ'),
        );
        await tapVisible(tester, find.text('Ngân hàng').last);
        repo.fail = true;
        await tapVisible(tester, find.text('Lưu chi phí'));
        expect(find.textContaining('Chưa lưu.'), findsOneWidget);
        expect(
          tester.widget<TextField>(input('Nội dung')).controller!.text,
          'Tiền điện kho',
        );
        expect(BusinessLedger.of(shop.data, 'expense'), isEmpty);
        repo.fail = false;
        repo.pending = Completer<void>();
        final count = repo.writes;
        await tester.tap(find.text('Lưu chi phí'));
        await tester.tap(find.text('Lưu chi phí'));
        await tester.pump();
        expect(find.text('Đang lưu…'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.text('Đang lưu…'), findsOneWidget);
        repo.pending!.complete();
        await tester.pumpAndSettle();
        expect(repo.writes, count + 1);
        expect(BusinessLedger.fund(shop.data, 'bank').subtotal, 380000);
        expect(BusinessLedger.of(shop.data, 'expense'), hasLength(1));
        await tapVisible(tester, find.text('Xem phiếu'));
        expect(find.text('Phiếu trong Sổ thu chi'), findsOneWidget);
        expect(find.text('-120.000 đ'), findsOneWidget);
        expect(find.textContaining('Tiền điện kho'), findsWidgets);
        await tapVisible(tester, find.text('Đóng'));
        expect(find.text('Ghi chi phí'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
