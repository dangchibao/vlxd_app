// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart' as vlxd_admin_launcher;

import '../data/store_profile.dart';

class StoreSelectionPage extends StatefulWidget {
  final Future<void> Function(StoreProfile) onSelected;
  final Future<bool> Function(Uri)? superAdminLauncher;
  const StoreSelectionPage({
    super.key,
    required this.onSelected,
    this.superAdminLauncher,
  });
  @override
  State<StoreSelectionPage> createState() => _StoreSelectionPageState();
}

class _StoreSelectionPageState extends State<StoreSelectionPage> {
  bool opening = false;
  String? error;

  // VLXD_SUPER_ADMIN_SHORTCUT_V1
  bool openingAdmin = false;

  Future<void> _openSuperAdmin() async {
    if (opening || openingAdmin) return;
    setState(() {
      openingAdmin = true;
      error = null;
    });
    try {
      final uri = Uri.parse('https://vlxd-admin.pages.dev');
      final launcher = widget.superAdminLauncher;
      final opened = await (launcher != null
          ? launcher(uri)
          : vlxd_admin_launcher.launchUrl(
              uri,
              mode: vlxd_admin_launcher.LaunchMode.externalApplication,
              webOnlyWindowName: '_blank',
            ));
      if (!opened && mounted) {
        setState(() => error = 'Không mở được Super Admin. Hãy thử lại.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Không mở được Super Admin. Hãy thử lại.');
      }
    } finally {
      if (mounted) setState(() => openingAdmin = false);
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.storefront,
                  size: 64,
                  color: Color(0xFF086EEB),
                ),
                const SizedBox(height: 20),
                Text(
                  'Chọn cửa hàng',
                  style: Theme.of(context).textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Chọn cửa hàng hoặc khu vực quản trị.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                for (final store in StoreProfile.stores)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: FilledButton.icon(
                      icon: const Icon(Icons.store),
                      label: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Text('Cửa hàng ${store.name}'),
                      ),
                      onPressed: opening
                          ? null
                          : () async {
                              setState(() {
                                opening = true;
                                error = null;
                              });
                              try {
                                await widget.onSelected(store);
                              } catch (_) {
                                if (mounted) {
                                  setState(() {
                                    opening = false;
                                    error =
                                        'Chưa mở được cửa hàng. Hãy thử lại.';
                                  });
                                }
                              }
                            },
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF153C69),
                      foregroundColor: const Color(0xFFFFFFFF),
                    ),
                    icon: const Icon(Icons.admin_panel_settings),
                    label: const Padding(
                      padding: EdgeInsets.all(18),
                      child: Text('Super Admin'),
                    ),
                    onPressed: opening || openingAdmin ? null : _openSuperAdmin,
                  ),
                ),
                if (opening) const Center(child: CircularProgressIndicator()),
                if (error != null) Text(error!, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
