// VALOWISH 42.1: the browser's own database (IndexedDB), with room for
// everything VALOWISH keeps on the website.
import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

class WebStore {
  WebStore._(this._db);
  final web.IDBDatabase _db;
  static const _name = 'valowish_app', _table = 'saved';

  static Future<T> _done<T>(web.IDBRequest r, T Function() value) {
    final c = Completer<T>();
    r.onsuccess = ((web.Event _) {
      if (!c.isCompleted) c.complete(value());
    }).toJS;
    r.onerror = ((web.Event _) {
      if (!c.isCompleted) c.completeError(StateError('Browser database: ${r.error?.message}'));
    }).toJS;
    return c.future;
  }

  static Future<WebStore> open() async {
    final r = web.window.indexedDB.open(_name, 1);
    r.onupgradeneeded = ((web.Event _) {
      (r.result as web.IDBDatabase).createObjectStore(_table);
    }).toJS;
    return WebStore._(await _done(r, () => r.result as web.IDBDatabase));
  }

  web.IDBObjectStore _at(String mode) => _db.transaction(_table.toJS, mode).objectStore(_table);

  Future<Map<String, String>> all() async {
    final s = _at('readonly');
    final keys = s.getAllKeys(), values = s.getAll();
    final k = _done(keys, () => (keys.result as JSArray<JSAny?>).toDart);
    final v = await _done(values, () => (values.result as JSArray<JSAny?>).toDart);
    final names = await k;
    return {for (var i = 0; i < names.length && i < v.length; i++) (names[i] as JSString).toDart: (v[i] as JSString).toDart};
  }

  Future<String?> get(String k) {
    final r = _at('readonly').get(k.toJS);
    return _done(r, () => (r.result as JSString?)?.toDart);
  }

  /// Saves [v], or removes it when null.
  Future<void> put(String k, String? v) {
    final s = _at('readwrite');
    final r = v == null ? s.delete(k.toJS) : s.put(v.toJS, k.toJS);
    return _done(r, () {});
  }
}
