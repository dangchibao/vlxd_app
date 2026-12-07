part of 'app.dart';

// Presentation order is independent of page IDs used by existing shortcuts.
const _navigationOrder = [0, 1, 2, 3, 4, 5, 11, 6, 9, 10, 7, 8];

class ShopShell extends StatelessWidget {
  const ShopShell({super.key});

  void _logout(ShopController c) {
    if (Get.isRegistered<SessionController>()) {
      attempt(() => Get.find<SessionController>().signOut());
    } else {
      c.logout();
    }
  }

  @override
  Widget build(BuildContext context) => GetBuilder<ShopController>(
    builder: (c) => LayoutBuilder(
      builder: (context, box) {
        final desktop = box.maxWidth >= _desktopShellWidth;
        // New page widgets must receive controller updates. Reusing const
        // instances here skips rebuilding stateless catalogs after a save.
        // A stable key keeps forms/filters alive while the same page is open.
        final pageKey = ValueKey(c.page);
        final pages = <Widget>[
          DashboardPage(key: pageKey),
          ProductsPage(key: pageKey),
          SalesPage(key: pageKey),
          InventoryPage(key: pageKey),
          DeliveriesPage(key: pageKey),
          DebtPage(key: pageKey),
          ReportsPage(key: pageKey),
          AuditPage(key: pageKey),
          SettingsPage(key: pageKey),
          InvoicesPage(key: pageKey),
          AccountingPage(key: pageKey),
          PurchaseHistoryPage(key: pageKey, embedded: true),
        ];
        final navigation = ListView(
          children: [
            const Padding(padding: EdgeInsets.all(16), child: _ShopBrand()),
            for (final i in _navigationOrder)
              ListTile(
                selected: c.page == i,
                selectedColor: blue,
                leading: Icon(navIcons[i]),
                title: Text(destinations[i]),
                onTap: () {
                  c.navigate(i);
                  Navigator.pop(context);
                },
              ),
          ],
        );
        final warning = !c.isLive || c.syncError != null;
        return Scaffold(
          appBar: AppBar(
            backgroundColor: const Color(0xFF0866DD),
            foregroundColor: Colors.white,
            automaticallyImplyLeading: !desktop,
            titleSpacing: desktop ? 12 : null,
            title: desktop
                ? Row(
                    children: [
                      const _ShopBrand(light: true),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.zero,
                          child: _DesktopShopNavigation(shop: c),
                        ),
                      ),
                    ],
                  )
                : Text(
                    '${StoreProfile.current.name} • ${destinations[c.page]}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
            actions: [
              if (desktop)
                IconButton(
                  key: const ValueKey('desktop-settings'),
                  tooltip: 'Cài đặt',
                  color: c.page == 8 ? blue : Colors.white,
                  style: IconButton.styleFrom(
                    backgroundColor: c.page == 8 ? Colors.white : Colors.transparent,
                  ),
                  onPressed: () => c.navigate(8),
                  icon: const Icon(Icons.settings_outlined),
                ),
              IconButton(
                tooltip: 'Đăng xuất',
                onPressed: c.busy ? null : () => _logout(c),
                icon: const Icon(Icons.logout),
              ),
              const SizedBox(width: 8),
            ],
            toolbarHeight: desktop ? 58 : 54,
          ),
          bottomNavigationBar: desktop
              ? null
              : SafeArea(
                  top: false,
                  child: Material(
                    color: Colors.white,
                    elevation: 2,
                    child: SizedBox(
                      height: math.max(60.0, 36 + MediaQuery.textScalerOf(context).scale(12) * 2),
                      child: Row(
                        children: [
                          for (final i in [0, 1, 2, 3, 11])
                            Expanded(
                              child: InkWell(
                                key: ValueKey('mobile-nav-$i'),
                                onTap: () => c.navigate(i),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      navIcons[i],
                                      size: 22,
                                      color: c.page == i
                                          ? blue
                                          : const Color(0xFF657993),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      i == 11 ? 'Lịch sử' : destinations[i],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: c.page == i
                                            ? FontWeight.w800
                                            : FontWeight.w500,
                                        color: c.page == i
                                            ? blue
                                            : const Color(0xFF657993),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          Expanded(
                            child: Builder(
                              builder: (inner) => InkWell(
                                onTap: () => Scaffold.of(inner).openDrawer(),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.grid_view_rounded, size: 22, color: c.page > 3 && c.page != 11 ? blue : const Color(0xFF657993)),
                                    const SizedBox(height: 3),
                                    Text('Thêm', style: TextStyle(fontSize: 11, color: c.page > 3 && c.page != 11 ? blue : const Color(0xFF657993), fontWeight: c.page > 3 && c.page != 11 ? FontWeight.w800 : FontWeight.w500)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          drawer: desktop ? null : Drawer(child: navigation),
          body: Row(
            children: [
              // Desktop already has full navigation in the blue header.
              // Remove redundant 196px sidebar and its blank branding panel.
              Expanded(
                child: Column(
                  children: [
                    if (warning || c.isLive)
                      ColoredBox(
                        color: warning
                            ? const Color(0xFFFFF3DC)
                            : const Color(0xFFEAF3FF),
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: c.isLive ? 0 : 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  !c.isLive
                                      ? 'DỮ LIỆU MẪU • Lưu trên thiết bị này'
                                      : [
                                          if (c.showingOfflineSnapshot &&
                                              c.refreshing)
                                            'Đang kết nối…'
                                          else if (c.refreshing)
                                            'Đang cập nhật…'
                                          else if (c.syncError != null)
                                            c.syncError!
                                          else if (c.lastServerSyncAt != null)
                                            'Dữ liệu đã mới nhất',
                                          // The error code stays behind the
                                          // "copy details" button.
                                          if (c.snapshotAt case final at?)
                                            'Dữ liệu xác nhận lúc ${DateFormat('dd/MM HH:mm:ss').format(at)}',
                                        ].join(' • '),
                                  style: const TextStyle(fontSize: 12, height: 1.25),
                                ),
                              ),
                              if (c.isLive && c.readFailure != null)
                                IconButton(
                                  tooltip: 'Sao chép chi tiết',
                                  onPressed: () => _copyStoreConnection(context, c.readFailure),
                                  icon: const Icon(Icons.copy_outlined, size: 18),
                                ),
                              if (c.isLive)
                                IconButton(
                                  tooltip: c.showingOfflineSnapshot ? 'Thử lại' : 'Đồng bộ dữ liệu ngay',
                                  // While a check runs, a tap joins it.
                                  onPressed: c.busy
                                      ? null
                                      : () async {
                                          final messenger =
                                              ScaffoldMessenger.maybeOf(context);
                                          final result = await Get.find<
                                            SessionController
                                          >().syncNow();
                                          messenger
                                            ?..hideCurrentSnackBar()
                                            ..showSnackBar(
                                              SnackBar(
                                                content: Text(result),
                                                duration: const Duration(
                                                  seconds: 3,
                                                ),
                                              ),
                                            );
                                        },
                                  icon: const Icon(Icons.sync, size: 20),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (c.busy || c.syncing)
                      const LinearProgressIndicator(minHeight: 2),
                    Expanded(child: pages[c.page]),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// The smallest Windows window is 1000 wide including its border, which leaves
/// about 986 for the app. That window keeps the top menu.
const _desktopShellWidth = 980.0;

class _DesktopShopNavigation extends StatelessWidget {
  const _DesktopShopNavigation({required this.shop});
  final ShopController shop;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final ids = _navigationOrder.where((i) => i != 8).toList();
    const style = TextStyle(fontFamily: 'Roboto', fontSize: 13, fontWeight: FontWeight.w700);
    double labelWidth(int i) {
      final painter = TextPainter(text: TextSpan(text: destinations[i], style: style),
        textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context), maxLines: 1)..layout();
      final width = painter.width;
      painter.dispose();
      return width.ceilToDouble() + 1;
    }
    final textWidth = ids.fold<double>(0, (totalWidth, i) => totalWidth + labelWidth(i) + 12);
    final icons = textWidth + ids.length * 21 <= box.maxWidth;
    final visible = <int>[];
    final hidden = <int>[];
    // Keep the customer history and core work visible; less-used pages move
    // into a labelled overflow menu only when the full row cannot fit.
    final priority = [11, 0, 1, 2, 3, 4, 5, 6, 9, 10, 7];
    var remaining = box.maxWidth - (textWidth > box.maxWidth ? 44 : 0);
    for (final i in priority) {
      final needed = labelWidth(i) + 12 + (icons ? 21 : 0);
      if (remaining >= needed) { visible.add(i); remaining -= needed; }
      else { hidden.add(i); }
    }
    return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
      for (final i in ids.where(visible.contains))
        Tooltip(message: destinations[i], child: TextButton(
          key: ValueKey('desktop-nav-$i'),
          onPressed: () => shop.navigate(i),
          style: TextButton.styleFrom(
            foregroundColor: shop.page == i ? blue : Colors.white,
            backgroundColor: shop.page == i ? Colors.white : Colors.transparent,
            minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            textStyle: style,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icons) ...[Icon(navIcons[i], size: 17), const SizedBox(width: 4)],
            Text(destinations[i], maxLines: 1, softWrap: false),
          ]),
        )),
      if (hidden.isNotEmpty)
        SizedBox(width: 44, child: PopupMenuButton<int>(
          tooltip: 'Thêm chức năng', icon: const Icon(Icons.more_horiz, color: Colors.white),
          onSelected: shop.navigate,
          itemBuilder: (_) => [for (final i in hidden) PopupMenuItem(value: i,
            child: Row(children: [Icon(navIcons[i], size: 18, color: blue), const SizedBox(width: 8), Flexible(child: Text(destinations[i]))]))],
        )),
    ]);
  });
}

class _ShopBrand extends StatelessWidget {
  final bool light;
  const _ShopBrand({this.light = false});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.layers, size: light ? 30 : 36, color: light ? Colors.white : blue),
      const SizedBox(width: 7),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'VLXD ${StoreProfile.current.name}',
            style: TextStyle(
              fontSize: light ? 17 : 19,
              fontWeight: FontWeight.w800,
              color: light ? Colors.white : ink,
            ),
          ),
          Text(
            StoreProfile.current.location,
            style: TextStyle(
              fontSize: 12,
              color: light ? Colors.white : const Color(0xFF657993),
            ),
          ),
        ],
      ),
    ],
  );
}
