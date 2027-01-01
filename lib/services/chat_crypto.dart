import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../domain/models.dart';

/// AES-256-GCM encryption for persisted AI chat threads.
///
/// A random device key is generated once per browser profile and kept in
/// IndexedDB (`refract-vault / keys`) under `chat-device-key-v1`, separate from
/// the workspace data in localStorage. Threads are encrypted with a fresh
/// 96-bit nonce per save and bound to their project id as additional
/// authenticated data. The key never leaves this origin and is never included
/// in exports or share links.
class ChatCipher {
  static const _dbName = 'refract-vault';
  static const _storeName = 'keys';
  static const _keyId = 'chat-device-key-v1';
  static const _prefix = 'v1:';

  web.CryptoKey? _key;
  bool _ready = false;
  String? _error;

  bool get isReady => _ready;
  String? get error => _error;

  Future<void> init() async {
    if (_ready) return;
    try {
      final subtle = web.window.crypto.subtle;
      var raw = await _readDeviceKey();
      if (raw == null) {
        final params = JSObject()
          ..setProperty('name'.toJS, 'AES-GCM'.toJS)
          ..setProperty('length'.toJS, 256.toJS);
        final usages = <JSString>['encrypt'.toJS, 'decrypt'.toJS].toJS;
        final generated = await subtle.generateKey(params, true, usages).toDart;
        final exported = await subtle.exportKey('raw', generated as web.CryptoKey).toDart;
        raw = base64Url.encode(_bytesOf(exported));
        await _writeDeviceKey(raw);
      }
      final keyBytes = base64Url.decode(base64Url.normalize(raw));
      if (keyBytes.length != 32) throw StateError('Invalid device key length');
      final importParams = JSObject()..setProperty('name'.toJS, 'AES-GCM'.toJS);
      final usages = <JSString>['encrypt'.toJS, 'decrypt'.toJS].toJS;
      final imported = await subtle.importKey('raw', keyBytes.toJS, importParams, false, usages).toDart;
      _key = imported;
      _ready = true;
    } catch (error) {
      _error = error.toString();
      _ready = false;
    }
  }

  Uint8List _bytesOf(JSAny? value) {
    if (value == null) return Uint8List(0);
    final buffer = (value as JSArrayBuffer).toDart;
    return Uint8List.view(buffer);
  }

  Future<String> encryptThreads(String projectId, List<ChatThread> threads) async {
    if (!_ready || _key == null) throw StateError('Chat encryption is unavailable.');
    final plaintext = utf8.encode(jsonEncode(threads.map((t) => t.toJson()).toList()));
    final nonce = Uint8List(12);
    web.window.crypto.getRandomValues(nonce.toJS);
    final params = JSObject()
      ..setProperty('name'.toJS, 'AES-GCM'.toJS)
      ..setProperty('iv'.toJS, nonce.toJS)
      ..setProperty('additionalData'.toJS, utf8.encode(projectId).toJS);
    final encrypted = await web.window.crypto.subtle.encrypt(params, _key!, plaintext.toJS).toDart;
    final cipherBytes = _bytesOf(encrypted);
    final combined = Uint8List(nonce.length + cipherBytes.length)
      ..setRange(0, nonce.length, nonce)
      ..setRange(nonce.length, nonce.length + cipherBytes.length, cipherBytes);
    return '$_prefix${base64Url.encode(combined)}';
  }

  Future<List<ChatThread>> decryptThreads(String projectId, String payload) async {
    if (!_ready || _key == null) throw StateError('Chat encryption is unavailable.');
    if (!payload.startsWith(_prefix)) throw const FormatException('Unsupported chat ciphertext.');
    final combined = base64Url.decode(base64Url.normalize(payload.substring(_prefix.length)));
    if (combined.length <= 12) throw const FormatException('Chat ciphertext is truncated.');
    final nonce = Uint8List.sublistView(combined, 0, 12);
    final cipherBytes = Uint8List.sublistView(combined, 12);
    final params = JSObject()
      ..setProperty('name'.toJS, 'AES-GCM'.toJS)
      ..setProperty('iv'.toJS, nonce.toJS)
      ..setProperty('additionalData'.toJS, utf8.encode(projectId).toJS);
    final decrypted = await web.window.crypto.subtle.decrypt(params, _key!, cipherBytes.toJS).toDart;
    final decoded = jsonDecode(utf8.decode(_bytesOf(decrypted)));
    if (decoded is! List) return const [];
    return [
      for (final raw in decoded)
        if (raw is Map) ChatThread.fromJson(Map<String, dynamic>.from(raw)),
    ];
  }

  Future<String?> _readDeviceKey() async {
    try {
      final result = await _idbRequest<String?>((db) {
        final tx = db.transaction(_storeName.toJS, 'readonly');
        final request = tx.objectStore('keys').get(_keyId.toJS);
        return request;
      }, (value) => value != null && value.isA<JSString>() ? (value as JSString).toDart : null);
      return result;
    } catch (_) {
      return _localKey();
    }
  }

  Future<void> _writeDeviceKey(String key) async {
    try {
      await _idbRequest<void>((db) {
        final tx = db.transaction(_storeName.toJS, 'readwrite');
        return tx.objectStore('keys').put(key.toJS, _keyId.toJS);
      }, (_) {});
    } catch (_) {
      _localKey(key);
    }
  }

  String? _localKey([String? value]) {
    try {
      if (value != null) {
        web.window.localStorage.setItem(_keyId, value);
      }
      return web.window.localStorage.getItem(_keyId);
    } catch (_) {
      return null;
    }
  }

  Future<T> _idbRequest<T>(web.IDBRequest Function(web.IDBDatabase db) run, T Function(JSAny? result) map) {
    final completer = Completer<T>();
    try {
      final open = web.window.indexedDB.open(_dbName, 1);
      open.onupgradeneeded = ((web.Event _) {
        final db = open.result as web.IDBDatabase;
        if (!db.objectStoreNames.contains(_storeName)) db.createObjectStore(_storeName);
      }).toJS;
      open.onerror = ((web.Event _) {
        if (!completer.isCompleted) completer.completeError(StateError('IndexedDB unavailable'));
      }).toJS;
      open.onsuccess = ((web.Event _) {
        try {
          final db = open.result as web.IDBDatabase;
          final request = run(db);
          request.onsuccess = ((web.Event _) {
            if (!completer.isCompleted) completer.complete(map(request.result));
            db.close();
          }).toJS;
          request.onerror = ((web.Event _) {
            if (!completer.isCompleted) completer.completeError(StateError('IndexedDB request failed'));
            db.close();
          }).toJS;
        } catch (error) {
          if (!completer.isCompleted) completer.completeError(error);
        }
      }).toJS;
    } catch (error) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    return completer.future.timeout(const Duration(seconds: 4));
  }
}
