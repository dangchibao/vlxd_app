part of 'app.dart';

class FirebaseGate extends StatelessWidget {
  const FirebaseGate({super.key});
  @override
  Widget build(BuildContext context) => GetBuilder<ShopController>(
    builder: (shop) => GetBuilder<SessionController>(
      builder: (session) {
        if (session.loading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (session.mustChangePassword) {
          return const PasswordPage(requiredChange: true);
        }
        if (session.connectionFailure case final failure?) {
          return _StoreConnectionPage(
            session: session,
            message: 'Chưa xác nhận được quyền vào cửa hàng.',
            failure: failure,
          );
        }
        if (shop.actor != null) {
          if (shop.syncing) return const FirstLoadPage();
          if (shop.syncError != null && !shop.showingOfflineSnapshot) {
            return _StoreConnectionPage(
              session: session,
              message: shop.syncError!,
              failure: shop.readFailure,
            );
          }
          return const ShopShell();
        }
        return const FirebaseLoginPage();
      },
    ),
  );
}

/// The first download on this device. After a while it says why it takes long,
/// so the app is not closed halfway.
class FirstLoadPage extends StatefulWidget {
  const FirstLoadPage({super.key});

  @override
  State<FirstLoadPage> createState() => _FirstLoadPageState();
}

class _FirstLoadPageState extends State<FirstLoadPage> {
  late final Timer _timer = Timer(
    const Duration(seconds: 12),
    () => setState(() => _slow = true),
  );
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            const Text('Đang tải dữ liệu cửa hàng…'),
            if (_slow) ...[
              const SizedBox(height: 8),
              const Text(
                'Kết nối chậm. Vui lòng giữ ứng dụng mở.',
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _StoreConnectionPage extends StatelessWidget {
  const _StoreConnectionPage({
    required this.session,
    required this.message,
    required this.failure,
  });

  final SessionController session;
  final String message;
  final StoreReadFailure? failure;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kết nối cửa hàng')),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The error code stays behind the "copy details" button.
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: session.refreshFromServer,
              child: const Text('Thử lại'),
            ),
            TextButton(
              onPressed: () => _copyStoreConnection(context, failure),
              child: const Text('Sao chép chi tiết'),
            ),
            TextButton(
              onPressed: session.signOut,
              child: const Text('Đăng xuất'),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _copyStoreConnection(BuildContext context, StoreReadFailure? failure) async {
  final details = await StoreConnectionLog.details(failure);
  if (!context.mounted) return;
  try {
    await Clipboard.setData(ClipboardData(text: details));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã sao chép chi tiết')),
      );
    }
  } catch (_) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Chi tiết kết nối'),
        content: SingleChildScrollView(child: SelectableText(details)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Đóng')),
        ],
      ),
    );
  }
}

class FirebaseLoginPage extends StatefulWidget {
  const FirebaseLoginPage({super.key});
  @override
  State<FirebaseLoginPage> createState() => _FirebaseLoginPageState();
}

class _FirebaseLoginPageState extends State<FirebaseLoginPage> {
  // Signing in replaces this page with a spinner; a failed attempt must not
  // make the account name be typed again.
  static String _typedAccount = '';
  final account = TextEditingController(text: _typedAccount),
      password = TextEditingController();
  bool obscure = true;
  String? missing;

  void _submit(SessionController session) {
    final note = account.text.trim().isEmpty
        ? 'Nhập tài khoản, số điện thoại hoặc email.'
        : password.text.isEmpty
        ? 'Nhập mật khẩu.'
        : null;
    setState(() => missing = note);
    if (note != null) return;
    _typedAccount = account.text;
    session.signIn(account.text, password.text);
  }
  @override
  void dispose() {
    account.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = Get.find<SessionController>();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: panel(
                AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.roofing_rounded, color: blue, size: 56),
                      const SizedBox(height: 16),
                      titleText('VLXD ${StoreProfile.current.name}', size: 30),
                      if (StoreProfile.chooseAnother != null)
                        TextButton.icon(
                          onPressed: () => attempt(StoreProfile.chooseAnother!),
                          icon: const Icon(Icons.swap_horiz),
                          label: const Text('Chọn cửa hàng khác'),
                        ),
                      if (StoreProfile.current.location.isNotEmpty)
                        hint(StoreProfile.current.location),
                      const SizedBox(height: 28),
                      titleText('Đăng nhập', size: 24),
                      const SizedBox(height: 16),
                      TextField(
                        controller: account,
                        autofillHints: const [AutofillHints.username],
                        decoration: const InputDecoration(
                          labelText: 'Tài khoản / SĐT / Email',
                        ),
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: password,
                        obscureText: obscure,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _submit(session),
                        decoration: InputDecoration(
                          labelText: 'Mật khẩu',
                          suffixIcon: IconButton(
                            tooltip: 'Ẩn / hiện mật khẩu',
                            onPressed: () => setState(() => obscure = !obscure),
                            icon: Icon(
                              obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      if ((missing ?? session.error) != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Text(
                            (missing ?? session.error)!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                      FilledButton(
                        onPressed: session.loading
                            ? null
                            : () => _submit(session),
                        child: const Text('Đăng nhập'),
                      ),
                      TextButton(
                        onPressed: () => safeDialog<void>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Quên mật khẩu'),
                            content: const Text(
                              'Liên hệ chủ cửa hàng để được đặt mật khẩu tạm. Không gửi SMS hoặc email khôi phục.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text('Đã hiểu'),
                              ),
                            ],
                          ),
                        ),
                        child: const Text('Quên mật khẩu?'),
                      ),
                      hint(
                        'Chỉ tài khoản được chủ cấp quyền mới truy cập dữ liệu. Không có đăng ký tự do hoặc mật khẩu mặc định.',
                      ),
                      if (session.auth.currentUser != null)
                        TextButton(
                          onPressed: session.signOut,
                          child: const Text('Đăng xuất tài khoản hiện tại'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PasswordPage extends StatefulWidget {
  final bool requiredChange;
  const PasswordPage({this.requiredChange = false, super.key});
  @override
  State<PasswordPage> createState() => _PasswordPageState();
}

class _PasswordPageState extends State<PasswordPage> {
  final current = TextEditingController(),
      next = TextEditingController(),
      repeat = TextEditingController();
  bool saving = false;
  @override
  void dispose() {
    current.dispose();
    next.dispose();
    repeat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.requiredChange ? 'Đổi mật khẩu tạm' : 'Đổi mật khẩu của tôi',
      ),
    ),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: panel(
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.requiredChange)
                  const Text('Bạn cần đổi mật khẩu trước khi vào cửa hàng.'),
                const SizedBox(height: 16),
                for (final entry in [
                  (current, 'Mật khẩu hiện tại'),
                  (next, 'Mật khẩu mới • ít nhất 10 ký tự'),
                  (repeat, 'Nhập lại mật khẩu mới'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: TextField(
                      controller: entry.$1,
                      obscureText: true,
                      decoration: InputDecoration(labelText: entry.$2),
                    ),
                  ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () => attempt(() async {
                          if (next.text != repeat.text) {
                            throw ArgumentError('Hai mật khẩu mới không khớp.');
                          }
                          setState(() => saving = true);
                          try {
                            await Get.find<SessionController>().changePassword(
                              current.text,
                              next.text,
                            );
                            if (!widget.requiredChange && context.mounted) {
                              Navigator.pop(context);
                            }
                          } finally {
                            if (mounted) setState(() => saving = false);
                          }
                        }),
                  child: const Text('Lưu mật khẩu mới'),
                ),
                TextButton(
                  onPressed: saving
                      ? null
                      : Get.find<SessionController>().signOut,
                  child: const Text('Đăng xuất'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
