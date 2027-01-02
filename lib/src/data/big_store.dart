// VALOWISH 35.0: big saved data in files of its own.
//
// Android keeps every "shared preference" of an app in one file. It is read
// whole when the app or its background service starts, written whole on every
// change, and Android makes the screen wait for that write when an app closes.
// With all of VALOWISH's lists, matches and statistics in there (megabytes), a
// slower phone could show "VALOWISH isn't responding" even when it was closed.
// Small settings stay there; everything big lives here, one file each.
// 42.1: the website keeps it in the browser's database. The small storage it
// used holds 5 MB for the whole site; full, nothing was saved anymore.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'web_store_none.dart' if (dart.library.js_interop) 'web_store.dart';

class BigStore {
  BigStore._();
  static final BigStore instance = BigStore._();

  static const _exact = {
    'valowish_app_data_v1', 'valowish_old_lists_v1', 'valowish_riot_owned_snap_v1', 'valowish_riot_detected_v1', 'friend_cards_v1', 'skin_lines_v1',
    'valowish_crash_log_v1', 'ingame.backups.v2', 'tcg.index', 'tcg.anime', 'eco.demand', 'valowish_patch_cache', 'card.rules',
  };
  static const _start = ['valowish_app_data_v1_unreadable_', 'valowish_app_sync_v1_', 'valowish_app_account_v1_', 'chat_log_v1_', 'stats.lines2.', 'tracker.profiles.', 'riot.link.copy.', 'tcg.mix.', 'tcg.ani.', 'games.'];

  static bool isBig(String key) => _exact.contains(key) || _start.any(key.startsWith);

  Directory? _dir;
  SharedPreferences? _p;
  final Map<String, String> _m = {};
  Future<void>? _loading;
  bool get usesFiles => _dir != null;

  /// The browser's database, on the website.
  WebStore? _web;
  bool get _own => _dir != null || _web != null;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final p = _p = await SharedPreferences.getInstance();
    if (kIsWeb) {
      try {
        await openWeb(await WebStore.open().timeout(const Duration(seconds: 6)), p);
      } catch (e) {
        // A private window can refuse it: the small storage, as before.
        debugPrint('BigStore: $e');
        _web = null;
      }
      return;
    }
    try {
      await open(Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}saved'), p);
    } catch (e) {
      // No folder to write in: everything keeps working the old way.
      debugPrint('BigStore: $e');
      _dir = null;
    }
  }

  /// Reads the files, then moves whatever is still in the preferences.
  @visibleForTesting
  Future<void> open(Directory dir, SharedPreferences p) async {
    _p = p;
    if (!await dir.exists()) await dir.create(recursive: true);
    _m.clear();
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      final name = f.uri.pathSegments.last;
      try {
        _m[Uri.decodeComponent(name.substring(0, name.length - 5))] = await f.readAsString();
      } catch (_) {}
    }
    _dir = dir;
    await _move(p, (k) => _file(k).exists());
  }

  /// The same with the browser's database.
  Future<void> openWeb(WebStore db, SharedPreferences p) async {
    final all = await db.all();
    _m
      ..clear()
      ..addAll(all);
    _web = db;
    await _move(p, (k) async => await db.get(k) == _m[k]);
  }

  Future<void> _move(SharedPreferences p, Future<bool> Function(String k) saved) async {
    for (final k in p.getKeys().where(isBig).toList()) {
      final v = p.get(k);
      if (v is! String) continue;
      // Written safely first, only then removed from the old place.
      if (!_m.containsKey(k)) {
        _m[k] = v;
        await _write(k);
        if (!await saved(k)) continue;
      }
      await p.remove(k);
    }
  }

  File _file(String k) => File('${_dir!.path}${Platform.pathSeparator}${Uri.encodeComponent(k).replaceAll('*', '%2A')}.json');

  String? getString(String k) => !_own ? _p?.getString(k) : _m[k];

  Future<void> setString(String k, String v) async {
    final p = _p ??= await SharedPreferences.getInstance();
    if (!_own) {
      await p.setString(k, v);
      return;
    }
    _m[k] = v;
    return _queue(k);
  }

  Future<void> remove(String k) async {
    if (!_own) {
      await (_p ??= await SharedPreferences.getInstance()).remove(k);
      return;
    }
    _m.remove(k);
    return _queue(k);
  }

  // One write at a time for each file; changes during a write are written once after it.
  final Map<String, Future<void>> _busy = {};
  final Set<String> _again = {};
  Future<void> _queue(String k) {
    final now = _busy[k];
    if (now != null) {
      _again.add(k);
      return now;
    }
    final f = () async {
      do {
        _again.remove(k);
        await _write(k);
      } while (_again.contains(k));
      _busy.remove(k);
    }();
    return _busy[k] = f;
  }

  Future<void> _write(String k) async {
    try {
      if (_web != null) {
        await _web!.put(k, _m[k]);
        return;
      }
      final f = _file(k), v = _m[k];
      if (v == null) {
        if (await f.exists()) await f.delete();
        return;
      }
      // A half-written file can never replace a good one.
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(v, flush: true);
      await tmp.rename(f.path);
    } catch (e) {
      debugPrint('BigStore $k: $e');
    }
  }

  /// Everything still being written (before the app sleeps).
  Future<void> flush() => Future.wait([..._busy.values]);
}
