import 'package:web/web.dart' as web;

class LocalStore {
  static const String storageKey = 'refract.workspace.v1';

  String? read() {
    try {
      return web.window.localStorage.getItem(storageKey);
    } catch (_) {
      return null;
    }
  }

  bool write(String value) {
    try {
      web.window.localStorage.setItem(storageKey, value);
      return true;
    } catch (_) {
      return false;
    }
  }

  void clear() {
    try {
      web.window.localStorage.removeItem(storageKey);
    } catch (_) {
      // Storage can be blocked in private or restricted contexts.
    }
  }
}
