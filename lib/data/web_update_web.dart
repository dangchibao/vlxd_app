import 'dart:js_interop';

import 'web_update_source.dart';

extension type _Bridge(JSObject _) implements JSObject {
  external JSString status();
  external JSPromise<JSString> check();
  external void apply();
  external void listen(JSFunction listener);
}

@JS('window.vlxdUpdate')
external _Bridge? get _bridge;

WebUpdateSource? createWebUpdateSource() {
  final bridge = _bridge;
  return bridge == null ? null : _BrowserUpdateSource(bridge);
}

class _BrowserUpdateSource implements WebUpdateSource {
  _BrowserUpdateSource(this.bridge);
  final _Bridge bridge;

  @override
  String status() => bridge.status().toDart;

  @override
  Future<String> check() async => (await bridge.check().toDart).toDart;

  @override
  void apply() => bridge.apply();

  @override
  void listen(void Function(String status) onStatus) =>
      bridge.listen(((JSString value) => onStatus(value.toDart)).toJS);
}
