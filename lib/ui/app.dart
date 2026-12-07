import 'package:excel_community/excel_community.dart' hide Border, TextSpan;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:barcode_widget/barcode_widget.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart' hide Barcode;
import 'package:printing/printing.dart';
import 'package:uuid/uuid.dart';

import '../controllers/shop_controller.dart';
import '../controllers/session_controller.dart';
import '../data/demo_repository.dart';
import '../data/store_profile.dart';
import '../data/store_connection.dart';
import '../data/data_generation.dart';
import '../data/firestore_repository.dart' show UnconfirmedCommit;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../domain/shop.dart';
import '../domain/purchase_history.dart';
import '../domain/business_review.dart';
import '../domain/business_ledger.dart';
import '../domain/money_entry.dart';
import '../domain/partial_return.dart';
import '../domain/return_slip.dart';
import '../domain/unit_rules.dart';
import '../domain/product_discovery.dart';
import '../domain/invoice_filter.dart';
import 'print_service.dart';
import '../utils/money_input_formatter.dart';
import '../utils/product_image_codec.dart';

import '../data/sync/outbox_repository.dart';
import '../data/sync/offline_book_operation.dart';
import '../data/sync/offline_checkout_command.dart';
import '../data/sync/auto_sync_coordinator.dart';

import 'offline_orders.dart';

import 'app_update.dart';
import 'vlxd_theme.dart';
import 'display_preferences.dart';
part 'catalog.dart';
part 'sales.dart';
part 'mobile_sales.dart';
part 'mobile_products.dart';
part 'operations.dart';
part 'authentication.dart';
part 'accounts.dart';
part 'history.dart';
part 'shell.dart';
part 'accounting.dart';
part 'business_ledger_ui.dart';
part 'debt.dart';
part 'purchase_history.dart';
part 'invoices.dart';
part 'finance_settings.dart';
part 'audit_text.dart';
part 'pagination.dart';
part 'responsive_ui.dart';

const blue = VlxdPalette.primary;
const ink = VlxdPalette.ink;
String money(num v) => '${NumberFormat.decimalPattern('vi').format(v)} đ';
String area(num v) => NumberFormat('0.##', 'vi').format(v / 10000);
String productAvailability(Product p) {
  if (p.stock < 0) return 'Tồn âm';
  if (p.stock == 0) return 'Hết tồn';
  if (p.available < 0) return 'Giữ vượt tồn';
  if (p.available == 0) return 'Đã giữ hết';
  if (p.minimum > 0 && p.available <= p.minimum) return 'Sắp hết khả dụng';
  return 'Còn hàng';
}

String conversionHint(Product p) =>
    '1 ${p.conversionFromUnit} = ${NumberFormat('0.####', 'vi').format(p.conversionDisplayFactor)} ${p.conversionToUnit}';
String day(String v) =>
    DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(v).toLocal());
/// A comma or a dot marks the fraction. "2.000" is how people write two
/// thousand, so it is refused instead of being read as 2.
double decimal(String v) {
  final text = v.trim();
  if (_groupedThousand.hasMatch(text)) return double.nan;
  return double.tryParse(text.replaceAll(',', '.')) ?? double.nan;
}

final _groupedThousand = RegExp(r'^[1-9]\d{0,2}\.000$');
int whole(String v) => int.tryParse(v.replaceAll(' ', '').trim()) ?? -1;
String newId() => const Uuid().v4();

class BayHaiApp extends StatefulWidget {
  const BayHaiApp({super.key, this.home, this.homeChanges});
  final Widget? home;
  final ValueListenable<Widget?>? homeChanges;

  @override
  State<BayHaiApp> createState() => _BayHaiAppState();
}

class _BayHaiAppState extends State<BayHaiApp> {
  final display = VlxdDisplayPreferences.instance;

  @override
  void initState() {
    super.initState();
    display.load();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      display,
      if (widget.homeChanges != null) widget.homeChanges!,
    ]),
    builder: (context, _) => GetMaterialApp(
      title: (widget.homeChanges?.value ?? widget.home) == null
          ? 'VLXD ${StoreProfile.current.name}'
          : 'Chọn cửa hàng VLXD',
      debugShowCheckedModeBanner: false,
      theme: display.applyTheme(VlxdUiTheme.light),
      locale: const Locale('vi', 'VN'),
      supportedLocales: const [Locale('vi', 'VN'), Locale('en', 'US')],
      localizationsDelegates: const [
        // Flutter 3.47 deprecated the old facade; preserve existing localization
        // behavior until the material_ui / cupertino_ui migration is tested.
        // ignore: deprecated_member_use
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        // ignore: deprecated_member_use
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final media = MediaQuery.of(context);
        // Preserve the device's accessibility font setting, then apply
        // the local in-app multiplier. Do not change layout/zoom scale.
        final systemScale = media.textScaler.scale(1.0);
        final totalScale = (systemScale * display.fontFactor)
            .clamp(0.8, 2.5)
            .toDouble();
        final app = child ?? const SizedBox.shrink();
        final update = AppUpdate.instance;
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(totalScale)),
          child: update.supported
              ? AppUpdateNotice(update: update, child: app)
              : app,
        );
      },
      navigatorObservers: [
        if (AppUpdate.instance.supported) AppUpdate.instance.routes,
      ],
      home: widget.homeChanges != null
          ? ValueListenableBuilder<Widget?>(
              valueListenable: widget.homeChanges!,
              builder: (context, home, _) =>
                  home ??
                  KeyedSubtree(
                    key: ValueKey(StoreProfile.current.id),
                    child: _businessHome(),
                  ),
            )
          : widget.home ?? _businessHome(),
    ),
  );

  Widget _businessHome() => GetBuilder<ShopController>(
    builder: (c) => Get.isRegistered<SessionController>()
        ? const FirebaseGate()
        : c.actor == null
        ? const LoginPage()
        : const ShopShell(),
  );
}

Future<void> attempt(Future<void> Function() work) async {
  try {
    await work();
  } catch (e) {
    Get.snackbar(
      _outcomeUnknown(e) ? 'Chưa xác minh được' : 'Chưa thực hiện được',
      _saveErrorText(e),
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.white,
      duration: const Duration(seconds: 5),
    );
  }
}

// A pop future resolves before the closing animation. Keep form controllers
// alive until the route is actually removed, including when opening a new dialog.
Future<T?> safeDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) async {
  final route = DialogRoute<T>(context: context, builder: builder,
      barrierDismissible: barrierDismissible);
  final result = await Navigator.of(context).push<T>(route);
  await route.completed;
  return result;
}

/// Whether [error] leaves it open that the server saved. Such a message must
/// never be introduced as "not saved".
bool _outcomeUnknown(Object error) =>
    error is UnconfirmedCommit ||
    error is SessionChangedAfterCommit ||
    error is OperationUnverified ||
    (error is FirebaseException &&
        const {'unavailable', 'deadline-exceeded'}.contains(error.code));

/// The line a form shows after a failed save.
String _saveFailureText(Object error) => _outcomeUnknown(error)
    ? _saveErrorText(error)
    : 'Chưa lưu. ${_saveErrorText(error)}';

void _saveFailureNotice(Object error) => Get.snackbar(
  _outcomeUnknown(error) ? 'Chưa xác minh được' : 'Chưa lưu',
  _saveErrorText(error),
);

String _saveErrorText(Object error) {
  if (error is UnconfirmedCommit) {
    return 'Chưa xác minh được kết quả, có thể đã lưu. Kiểm tra lịch sử chứng '
        'từ trước khi nhập lại.';
  }
  if (error is OperationUnverified) return error.message;
  if (error is FirebaseException) {
    switch (error.code) {
      case 'permission-denied':
        return 'Tài khoản chưa có quyền ghi thao tác này.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'Chưa nhận được xác nhận từ máy chủ. Kiểm tra kết nối và lịch sử trước khi thử lại.';
      case 'unauthenticated':
        return 'Phiên đăng nhập đã hết hạn. Đăng nhập lại để tiếp tục.';
    }
  }
  // On Web, errors thrown inside a Firestore transaction arrive wrapped.
  return error
      .toString()
      .replaceFirst(RegExp(r'^(Error: )?Dart exception: '), '')
      .replaceFirst(RegExp(r'^(Bad state: |Invalid argument\(s\): |Exception: )'), '');
}

/// Shown after the form of an unverified record is closed, so that nothing
/// invites entering it again.
Future<void> _showUnverified(
  BuildContext context,
  String title,
  String message,
) => safeDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: Text(title),
    content: SingleChildScrollView(child: Text(message)),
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
        child: const Text('Mở giao dịch chưa đồng bộ'),
      ),
    ],
  ),
);

/// A form that may be blocked by, or tempt a repeat of, an unresolved record.
Widget _unsettledNotice(BuildContext context, String text, Key key) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    hint(text, color: const Color(0xFF8A3B00)),
    TextButton.icon(
      key: key,
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const OfflineOrdersPage()),
      ),
      icon: const Icon(Icons.cloud_sync_outlined),
      label: const Text('Mở giao dịch chưa đồng bộ'),
    ),
  ],
);

void _savedNotice(BuildContext context, String message, {SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), action: action,
        duration: Duration(seconds: action == null ? 4 : 7)));
}

/// Asks before a form with typed data is thrown away.
Future<bool> _confirmDiscard(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bỏ dữ liệu đang nhập?'),
        content: const Text('Những gì vừa nhập chưa được lưu.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Nhập tiếp'),
          ),
          FilledButton(
            key: const ValueKey('confirm-discard-form'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Bỏ và đóng'),
          ),
        ],
      ),
    ) ??
    false;

class _SaveDialog extends StatelessWidget {
  const _SaveDialog({super.key, required this.title, required this.content,
    required this.actions, required this.saving, required this.error,
    this.insetPadding, this.contentPadding});

  final Widget title, content;
  final List<Widget> actions;
  final bool saving;
  final String? error;
  final EdgeInsets? insetPadding, contentPadding;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: title, insetPadding: insetPadding, contentPadding: contentPadding,
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(child: AbsorbPointer(absorbing: saving, child: content)),
          if (error != null) Padding(padding: const EdgeInsets.only(top: 8),
            child: Semantics(liveRegion: true, child: Text(error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)))),
        ]),
      actions: actions,
    ),
  );
}

Widget panel(Widget child, {EdgeInsets padding = const EdgeInsets.all(14)}) =>
    Card(
      margin: EdgeInsets.zero,
      child: Padding(padding: padding, child: child),
    );
Widget titleText(String text, {double size = 22}) => Text(
  text,
  style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: ink),
);
Widget hint(String text, {Color? color}) => Text(
  text,
  style: TextStyle(fontSize: 13, color: color ?? const Color(0xFF657993)),
);
Widget badge(String text, {bool warning = false}) {
  final lower = text.toLowerCase();
  final danger =
      lower.contains('lỗi') ||
      lower.contains('thất bại') ||
      lower.contains('hủy') ||
      lower.contains('quá hạn');
  final success =
      lower.contains('đã xong') ||
      lower.contains('đã bán') ||
      lower.contains('thành công') ||
      lower.contains('đã đồng bộ');
  final attention =
      warning ||
      lower.contains('chờ') ||
      lower.contains('sắp hết') ||
      lower.contains('đang giao');
  final foreground = danger
      ? const Color(0xFFB42333)
      : success
      ? const Color(0xFF147B55)
      : attention
      ? const Color(0xFF985B05)
      : blue;
  final background = danger
      ? const Color(0xFFFFE9EB)
      : success
      ? const Color(0xFFE6F6EE)
      : attention
      ? const Color(0xFFFFF2DA)
      : const Color(0xFFE8F2FF);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        color: foreground,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// Spacing scales down on a phone without changing data or business rules.
EdgeInsets vlxdPagePadding(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  return EdgeInsets.all(
    width < 600
        ? 12
        : width < 1000
        ? 14
        : 16,
  );
}

class LoginPage extends StatelessWidget {
  const LoginPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: panel(
              LayoutBuilder(
                builder: (context, box) {
                  final form = Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(
                          Icons.roofing_rounded,
                          color: blue,
                          size: 50,
                        ),
                        const SizedBox(height: 12),
                        titleText('VLXD Bảy Hải', size: 30),
                        const SizedBox(height: 6),
                        hint('Gò Dầu • Tây Ninh'),
                        const SizedBox(height: 30),
                        titleText('Chào mừng trở lại'),
                        const SizedBox(height: 12),
                        const Text(
                          'Bản chạy thử giao diện và nghiệp vụ. Dữ liệu mẫu lưu trên thiết bị này, chưa kết nối Firebase.',
                        ),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          onPressed: () =>
                              Get.find<ShopController>().enterDemo(Role.owner),
                          icon: const Icon(Icons.admin_panel_settings_outlined),
                          label: const Text('Dùng thử với vai trò Chủ'),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () =>
                              Get.find<ShopController>().enterDemo(Role.sales),
                          icon: const Icon(Icons.person_outline),
                          label: const Padding(
                            padding: EdgeInsets.all(12),
                            child: Text('Dùng thử với vai trò Nhân viên'),
                          ),
                        ),
                        const SizedBox(height: 20),
                        hint(
                          'Đăng nhập tên tài khoản / SĐT và mật khẩu sẽ bật sau khi cấu hình Firebase. Không nhập dữ liệu thật vào bản thử.',
                        ),
                        const SizedBox(height: 12),
                        hint(
                          'Quên mật khẩu: nhờ admin đặt lại. Tài xế và vị trí khác chưa được truy cập.',
                        ),
                      ],
                    ),
                  );
                  if (box.maxWidth < 750) return form;
                  return IntrinsicHeight(
                    child: Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(40),
                            decoration: BoxDecoration(
                              color: blue,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.grid_view_rounded,
                                  color: Colors.white,
                                  size: 80,
                                ),
                                const SizedBox(height: 30),
                                const Text(
                                  'Quản lý cửa hàng\nngay trong tầm tay',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 34,
                                    fontWeight: FontWeight.w800,
                                    height: 1.25,
                                  ),
                                ),
                                const SizedBox(height: 24),
                                const Text(
                                  'Gạch men • Bán hàng • Kho\nGiao hàng • Công nợ',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    height: 1.8,
                                  ),
                                ),
                                const SizedBox(height: 40),
                                badge('BẢN THỬ • KHÔNG THU PHÍ'),
                              ],
                            ),
                          ),
                        ),
                        Expanded(child: form),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

const destinations = [
  'Tổng quan',
  'Hàng hóa',
  'Bán hàng',
  'Kho',
  'Giao hàng',
  'Công nợ',
  'Báo cáo',
  'Nhật ký',
  'Cài đặt',
  'Hóa đơn',
  'Sổ kinh doanh',
  'Lịch sử khách hàng',
];
const navIcons = [
  Icons.dashboard_outlined,
  Icons.grid_view_outlined,
  Icons.shopping_cart_outlined,
  Icons.warehouse_outlined,
  Icons.local_shipping_outlined,
  Icons.account_balance_wallet_outlined,
  Icons.bar_chart,
  Icons.history,
  Icons.settings_outlined,
  Icons.receipt_long_outlined,
  Icons.calculate_outlined,
  Icons.history_outlined,
];

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});
  @override
  Widget build(BuildContext context) {
    final c = Get.find<ShopController>();
    final sold = c.data.orders.where((o) => o['status'] == 'Đã bán').toList();
    final revenue = sold.fold<int>(0, (s, o) => s + (o['total'] as int));
    final collected = c.data.orders.fold<int>(
      0,
      (s, o) => s + ShopData.netCollected(o),
    );
    final soldArea = sold.fold<int>(
      0,
      (s, o) =>
          s +
          (o['lines'] as List)
              .where((l) => (l['unit'] ?? 'm²') == 'm²')
              .fold<int>(0, (v, l) => v + (l['area'] as int)),
    );
    final heldOrders = c.data.orders
        .where((o) => o['status'] == 'Giữ hàng')
        .length;
    final activeTrips = c.data.deliveries
        .where((d) => d['status'] == 'Đang giao')
        .length;
    final debtCustomers = c.data.customers
        .where((customer) => c.data.debt(customer['id'] as String) > 0)
        .length;

    return ListView(
      padding: vlxdPagePadding(context),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 20,
          runSpacing: 12,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleText('Tổng quan cửa hàng'),
                const SizedBox(height: 6),
                hint(
                  '${c.isLive ? 'Dữ liệu cửa hàng' : 'Dữ liệu mẫu'} • Toàn bộ thời gian • ${DateFormat('dd/MM/yyyy').format(DateTime.now())}',
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => showBusinessAlerts(context, c),
                  icon: const Icon(Icons.notifications_outlined),
                  label: const Text('Cảnh báo'),
                ),
                FilledButton.icon(
                  onPressed: () => c.navigate(2),
                  icon: const Icon(Icons.add_shopping_cart),
                  label: const Text('Tạo đơn hàng'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, b) {
            final cols = b.maxWidth >= 850
                ? 4
                : b.maxWidth >= 330
                ? 2
                : 1;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children:
                  [
                        metric(
                          'Tổng doanh thu đơn đã bán',
                          money(revenue),
                          Icons.trending_up,
                          blue,
                        ),
                        metric(
                          'Tổng tiền thực thu',
                          money(collected),
                          Icons.payments_outlined,
                          const Color(0xFF168366),
                        ),
                        metric(
                          'Diện tích đã bán',
                          '${area(soldArea)} m²',
                          Icons.layers_outlined,
                          const Color(0xFF7353BA),
                        ),
                        metric(
                          'Chuyến chưa hoàn tất',
                          '$activeTrips',
                          Icons.local_shipping_outlined,
                          const Color(0xFFC17C10),
                        ),
                      ]
                      .map(
                        (w) => SizedBox(
                          width: (b.maxWidth - (cols - 1) * 10) / cols,
                          child: w,
                        ),
                      )
                      .toList(),
            );
          },
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, sectionBox) {
            final sideBySide = sectionBox.maxWidth >= 1050;
            final sectionWidth = sideBySide
                ? (sectionBox.maxWidth - 12) / 2
                : sectionBox.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: sectionWidth,
                  child: panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleText('Công việc đang mở', size: 18),
                        const SizedBox(height: 6),
                        if (heldOrders > 0 || activeTrips > 0 || debtCustomers > 0)
                          hint('Nhấn vào từng mục để xử lý trực tiếp.'),
                        if (heldOrders > 0)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.shopping_bag_outlined, color: blue),
                            title: Text('$heldOrders đơn đang giữ hàng'),
                            subtitle: const Text('Kiểm tra và xử lý đơn chưa hoàn tất'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(builder: (_) => const OrdersPage()),
                            ),
                          ),
                        if (activeTrips > 0)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.local_shipping_outlined,
                              color: blue,
                            ),
                            title: Text('$activeTrips chuyến đang giao'),
                            subtitle: const Text('Theo dõi giao hàng chưa hoàn thành'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => c.navigate(4),
                          ),
                        if (debtCustomers > 0)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.account_balance_wallet_outlined,
                              color: blue,
                            ),
                            title: Text('$debtCustomers khách hàng còn công nợ'),
                            subtitle: const Text(
                              'Mở sổ công nợ để đối chiếu và thu tiền',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => c.navigate(5),
                          ),
                        if (heldOrders == 0 && activeTrips == 0 && debtCustomers == 0)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              'Đã xử lý hết đơn giữ, chuyến đang giao và công nợ cần thu.',
                            ),
                          ),
                        if (heldOrders > 0 || activeTrips > 0 || debtCustomers > 0)
                          const Divider(),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.warehouse_outlined),
                              label: const Text('Mở Kho / nhập hàng'),
                              onPressed: () => c.navigate(3),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.local_shipping_outlined),
                              label: const Text('Giao hàng'),
                              onPressed: () => c.navigate(4),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.payments_outlined),
                              label: const Text('Sổ công nợ'),
                              onPressed: () => c.navigate(5),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                ),
                SizedBox(
                  width: sectionWidth,
                  child: panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(child: titleText('Đơn hàng gần đây', size: 18)),
                          TextButton(onPressed: () => _openUiWorkspace(context, const OrdersPage()), child: const Text('Xem tất cả')),
                        ]),
                        const SizedBox(height: 6),
                        if (c.data.orders.isEmpty)
                          const EmptyState(
                            'Chưa có đơn hàng',
                            'Chọn Bán hàng để tạo đơn đầu tiên.',
                            Icons.receipt_long_outlined,
                          ),
                        VlxdPagedList<Json>(
                          items: c.data.orders,
                          pageSize: 6,
                          itemBuilder: (o) => Column(children: [ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(o['id']),
                            subtitle: Text('${day(o['at'])} • ${o['status']}'),
                            trailing: Text(
                              money(o['total']),
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            onTap: () => showOrder(context, o),
                          ), const Divider(height: 1)]),
                        ),
                      ],
                    ),
                  )
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget metric(String label, String value, IconData icon, Color color) =>
      _uiMetric(label, value, icon, color);

}

class EmptyState extends StatelessWidget {
  final String title, description;
  final IconData icon;
  const EmptyState(this.title, this.description, this.icon, {super.key});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: const Color(0xFF91A6C0), size: 32),
          const SizedBox(height: 8),
          titleText(title, size: 17),
          const SizedBox(height: 4),
          Text(
            description,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF657993)),
          ),
        ],
      ),
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, String body) async =>
    await safeDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    ) ??
    false;

Widget field(
  TextEditingController c,
  String label, {
  bool number = false,
  bool moneyInput = false,
  bool strictMoney = false,
  bool enabled = true,
  String? helperText,
  String? hintText,
  ValueChanged<String>? onChanged,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 16),
  child: TextField(
    controller: c,
    enabled: enabled,
    onChanged: onChanged,
    keyboardType: moneyInput
        ? TextInputType.number
        : number
        ? const TextInputType.numberWithOptions(decimal: true)
        : TextInputType.text,
    inputFormatters: moneyInput ? [MoneyInputFormatter(strict: strictMoney)] : null,
    decoration: InputDecoration(
      labelText: label,
      hintText: hintText,
      helperText: helperText,
      helperMaxLines: 3,
      floatingLabelBehavior: FloatingLabelBehavior.auto,
      alignLabelWithHint: false,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    ),
  ),
);
