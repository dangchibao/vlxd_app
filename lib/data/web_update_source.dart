/// Bridge to `web/app-update.js`. Only the Web/PWA build has one.
abstract class WebUpdateSource {
  /// JSON text: `{ready, version, build, latest}`.
  String status();

  /// `ready`, `current`, `offline` or `failed`.
  Future<String> check();

  /// Reloads the page into the new release. Only on the user's request.
  void apply();

  void listen(void Function(String status) onStatus);
}
