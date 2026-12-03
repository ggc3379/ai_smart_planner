import 'dart:js_interop';

@JS('window.localStorage')
external _BrowserStorage get _localStorage;

@JS('window.sessionStorage')
external _BrowserStorage get _sessionStorage;

extension type _BrowserStorage(JSObject _) implements JSObject {
  external void removeItem(JSString key);
}

void resetStoredAppCheckProvider() {
  // FlutterFire restores these two keys during Firebase initialization.
  for (final key in [
    'FlutterFire-[DEFAULT]-recaptchaType',
    'FlutterFire-[DEFAULT]-recaptchaSiteKey',
  ]) {
    _localStorage.removeItem(key.toJS);
    _sessionStorage.removeItem(key.toJS);
  }
}
