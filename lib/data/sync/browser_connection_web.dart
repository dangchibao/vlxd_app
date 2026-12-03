import 'dart:js_interop';

@JS('window.addEventListener')
external void _addListener(JSString type, JSFunction listener);

@JS('window.removeEventListener')
external void _removeListener(JSString type, JSFunction listener);

@JS('document.visibilityState')
external JSString get _visibilityState;

void Function() listenForBrowserConnection({
  required void Function() onOnline,
  required void Function() onOffline,
}) {
  final online = ((JSObject _) => onOnline()).toJS;
  final offline = ((JSObject _) => onOffline()).toJS;
  final visibility = ((JSObject _) {
    if (_visibilityState.toDart == 'visible') onOnline();
  }).toJS;
  _addListener('visibilitychange'.toJS, visibility);
  _addListener('online'.toJS, online);
  _addListener('focus'.toJS, online);
  _addListener('offline'.toJS, offline);
  _addListener('pageshow'.toJS, online);
  return () {
    _removeListener('visibilitychange'.toJS, visibility);
    _removeListener('online'.toJS, online);
    _removeListener('focus'.toJS, online);
    _removeListener('offline'.toJS, offline);
    _removeListener('pageshow'.toJS, online);
  };
}
