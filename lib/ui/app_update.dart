import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/shop_controller.dart';
import '../data/web_update.dart';

const _busyText = 'Đang xử lý giao dịch. Hãy cập nhật sau khi hoàn tất.';
const _openFormText = 'Nội dung đang nhập chưa lưu sẽ mất khi cập nhật.';

/// Counts open screens and dialogs, so an update asks again before it would
/// discard a form.
class OpenRouteCounter extends NavigatorObserver {
  final _routes = <Route<dynamic>>[];

  bool get formOpen => _routes.length > 1;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _routes.remove(oldRoute);
    if (newRoute != null) _routes.add(newRoute);
  }
}

bool _transactionRunning() =>
    Get.isRegistered<ShopController>() && Get.find<ShopController>().busy;

/// State of the Web/PWA release. Nothing here reloads without a tap.
class AppUpdate extends ChangeNotifier {
  AppUpdate(this._source, {this.busy = _transactionRunning}) {
    final source = _source;
    if (source == null) return;
    source.listen(_read);
    _read(source.status());
  }

  static AppUpdate instance = AppUpdate(createWebUpdateSource());

  final WebUpdateSource? _source;
  final bool Function() busy;
  final routes = OpenRouteCounter();

  bool ready = false;
  String version = '';
  String build = '';
  String _latest = '';
  String _postponed = '';

  /// Why the update has not started yet, or what is at risk.
  String warning = '';

  bool get supported => _source != null;
  bool get showNotice => ready && _latest != _postponed;

  void _read(String status) {
    try {
      final data = jsonDecode(status) as Map<String, dynamic>;
      ready = data['ready'] == true;
      version = '${data['version'] ?? ''}';
      build = '${data['build'] ?? ''}';
      _latest = '${data['latest'] ?? ''}';
      notifyListeners();
    } on FormatException {
      // Keep the previous state.
    }
  }

  Future<String> check() async {
    final source = _source;
    if (source == null) return 'failed';
    final result = await source.check();
    _read(source.status());
    // Asking again brings back a postponed notice.
    if (result == 'ready') {
      _postponed = '';
      notifyListeners();
    }
    return result;
  }

  void later() {
    _postponed = _latest;
    warning = '';
    notifyListeners();
  }

  /// Never during a transaction. With a form open, a second tap is needed.
  void updateNow() {
    if (busy()) {
      warning = _busyText;
    } else if (routes.formOpen && warning != _openFormText) {
      warning = _openFormText;
    } else {
      _source?.apply();
      return;
    }
    _postponed = '';
    notifyListeners();
  }
}

/// A thin bar above the app. It takes its own space and covers no button.
class AppUpdateNotice extends StatelessWidget {
  const AppUpdateNotice({super.key, required this.update, required this.child});
  final AppUpdate update;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: update,
    builder: (context, _) {
      final show = update.showNotice;
      // The tree shape stays the same, so the app below keeps its state.
      return Column(
        children: [
          if (show) _bar(context) else const SizedBox.shrink(),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: show,
              child: child,
            ),
          ),
        ],
      );
    },
  );

  Widget _bar(BuildContext context) => Material(
    color: const Color(0xFFFFF4D6),
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                update.warning.isEmpty
                    ? 'Có phiên bản mới'
                    : 'Có phiên bản mới. ${update.warning}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF3D2E00),
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: update.later,
                    child: const Text('Để sau'),
                  ),
                  FilledButton(
                    onPressed: update.updateNow,
                    child: const Text('Cập nhật ngay'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Settings card: current version and a manual check.
class AppUpdatePanel extends StatefulWidget {
  const AppUpdatePanel({super.key, required this.update});
  final AppUpdate update;

  @override
  State<AppUpdatePanel> createState() => _AppUpdatePanelState();
}

class _AppUpdatePanelState extends State<AppUpdatePanel> {
  bool checking = false;
  String result = '';

  Future<void> check() async {
    setState(() {
      checking = true;
      result = '';
    });
    String answer;
    try {
      answer = await widget.update.check();
    } catch (_) {
      answer = 'failed';
    }
    if (!mounted) return;
    setState(() {
      checking = false;
      result = switch (answer) {
        'ready' => 'Có phiên bản mới.',
        'current' => 'Bạn đang dùng phiên bản mới nhất.',
        'offline' => 'Chưa có mạng. Ứng dụng vẫn dùng được, hãy thử lại sau.',
        _ => 'Chưa kiểm tra được. Hãy thử lại sau.',
      };
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.update,
    builder: (context, _) {
      final update = widget.update;
      final code = update.build.length > 8
          ? update.build.substring(0, 8)
          : update.build;
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Phiên bản ứng dụng',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Text(
                update.version.isEmpty
                    ? 'Phiên bản hiện tại: chưa xác định'
                    : 'Phiên bản hiện tại: ${update.version} (mã $code)',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: checking ? null : check,
                    icon: const Icon(Icons.system_update_alt),
                    label: Text(
                      checking ? 'Đang kiểm tra…' : 'Kiểm tra cập nhật',
                    ),
                  ),
                  if (update.ready)
                    FilledButton(
                      onPressed: update.updateNow,
                      child: const Text('Cập nhật ngay'),
                    ),
                ],
              ),
              if (result.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(result),
              ],
              if (update.ready && update.warning.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(update.warning),
              ],
            ],
          ),
        ),
      );
    },
  );
}
