// 12.0: your crosshair library (no limit, synced with your VALOWISH account)
// and VALOWISH's own lists of crosshairs (General, Pro, Fun). The lists come
// with the app and are refreshed from the website, so they grow without an update.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../config.dart';
import 'app_data.dart';
import 'crosshair.dart';
import 'json_util.dart';

class CatalogCrosshair {
  CatalogCrosshair(this.name, this.code, {this.team = '', this.kind = ''});
  final String name, code, team, kind;
  Crosshair? _x;
  Crosshair? get crosshair => _x ??= Crosshair.tryParse(code);
}

/// VALOWISH's lists: General, Pro and Fun.
class CrosshairCatalog extends ChangeNotifier {
  CrosshairCatalog._();
  static final instance = CrosshairCatalog._();

  List<CatalogCrosshair> general = [], pro = [], fun = [];
  bool _started = false;
  int _version = 0;

  void ensure() {
    if (_started) return;
    _started = true;
    _load();
  }

  void _use(Map j) {
    List<CatalogCrosshair> list(String k) => [
          for (final e in (j[k] as List? ?? const []).whereType<Map>())
            if ('${e['code'] ?? ''}'.isNotEmpty) CatalogCrosshair('${e['name'] ?? 'Crosshair'}', '${e['code']}', team: '${e['team'] ?? ''}', kind: k),
        ];
    general = list('general');
    pro = list('pro');
    fun = list('fun');
    _version = (j['version'] as num?)?.toInt() ?? 0;
    notifyListeners();
  }

  Future<void> _load() async {
    try {
      _use(jsonDecode(await rootBundle.loadString('assets/data/crosshairs.json')) as Map);
    } catch (_) {}
    try {
      final r = await http.get(Uri.parse('${kWebsiteUrl}assets/crosshairs.json?t=${DateTime.now().millisecondsSinceEpoch ~/ 3600000}'));
      if (r.statusCode == 200) {
        final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
        final count = [for (final k in ['general', 'pro', 'fun']) (j[k] as List? ?? const []).length].fold<int>(0, (a, b) => a + b);
        if ((j['version'] as num? ?? 0) >= _version && count >= general.length + pro.length + fun.length) _use(j);
      }
    } catch (_) {}
  }
}

/// One crosshair in your library.
class SavedCrosshair {
  SavedCrosshair({required this.id, required this.name, required this.code, required this.added, this.source = '', this.used = 0});
  final String id;
  String name, code, source;
  final int added;
  /// When it was last applied to a Riot account (for "replace the least used").
  int used;

  Crosshair? get crosshair => Crosshair.tryParse(code);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'code': code, 'added': added, if (source.isNotEmpty) 'source': source, if (used > 0) 'used': used};
  static SavedCrosshair? fromJson(Object? o) {
    final m = asMap(o);
    final code = '${m['code'] ?? ''}';
    if (code.isEmpty) return null;
    return SavedCrosshair(
      id: '${m['id'] ?? code}',
      name: '${m['name'] ?? 'Crosshair'}',
      code: code,
      added: (m['added'] as num?)?.toInt() ?? 0,
      source: '${m['source'] ?? ''}',
      used: (m['used'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Your library: one for every Riot account (default) or one per Riot account.
class CrosshairLibrary {
  CrosshairLibrary(this.data);
  final AppData data;

  static const _key = 'crosshairLibrary';

  bool get perAccount => asMap(data.root['preferences'])['crosshairLibraryMode'] == 'account';
  set perAccount(bool v) {
    data.root['preferences'] = {...asMap(data.root['preferences']), 'crosshairLibraryMode': v ? 'account' : 'shared'};
    data.save();
  }

  /// Where the list lives: the VALOWISH account, or the Riot profile in use.
  Map<String, dynamic> get _home => perAccount && data.isRiotProfile ? data.db : data.root;

  List<SavedCrosshair> get items => [for (final o in (_home[_key] as List? ?? const [])) SavedCrosshair.fromJson(o)].whereType<SavedCrosshair>().toList();

  void _write(List<SavedCrosshair> list) {
    final home = _home;
    home[_key] = [for (final c in list) c.toJson()];
    if (identical(home, data.db) && data.isRiotProfile) data.db = home;
    data.save();
  }

  bool has(String code) => items.any((c) => _same(c.code, code));

  SavedCrosshair? find(String code) {
    for (final c in items) {
      if (_same(c.code, code)) return c;
    }
    return null;
  }

  /// Adds a crosshair (or renames it if the same one is already there).
  SavedCrosshair add(String name, String code, {String source = ''}) {
    final list = items;
    final i = list.indexWhere((c) => _same(c.code, code));
    if (i >= 0) return list[i];
    final c = SavedCrosshair(id: '${DateTime.now().microsecondsSinceEpoch}', name: name.trim().isEmpty ? 'Crosshair' : name.trim(), code: code, added: DateTime.now().millisecondsSinceEpoch, source: source);
    _write([c, ...list]);
    return c;
  }

  void update(SavedCrosshair c) {
    final list = items;
    final i = list.indexWhere((x) => x.id == c.id);
    if (i < 0) {
      _write([c, ...list]);
    } else {
      list[i] = c;
      _write(list);
    }
  }

  void remove(Iterable<String> ids) {
    final set = ids.toSet();
    _write([for (final c in items) if (!set.contains(c.id)) c]);
  }

  void removeCode(String code) => _write([for (final c in items) if (!_same(c.code, code)) c]);

  void markUsed(String code) {
    final list = items;
    for (final c in list) {
      if (_same(c.code, code)) c.used = DateTime.now().millisecondsSinceEpoch;
    }
    _write(list);
  }

  /// Copies every crosshair of one place into the other (used when switching modes, so nothing is lost).
  void mergeInto({required bool toPerAccount}) {
    final from = toPerAccount ? data.root : data.db;
    final to = toPerAccount ? data.db : data.root;
    if (identical(from, to)) return;
    final have = [for (final o in (to[_key] as List? ?? const [])) SavedCrosshair.fromJson(o)].whereType<SavedCrosshair>().toList();
    for (final o in (from[_key] as List? ?? const [])) {
      final c = SavedCrosshair.fromJson(o);
      if (c != null && !have.any((h) => _same(h.code, c.code))) have.add(c);
    }
    to[_key] = [for (final c in have) c.toJson()];
    if (identical(to, data.db) && data.isRiotProfile) data.db = to;
  }

  /// Two codes are the same crosshair when they read the same.
  static bool _same(String a, String b) {
    if (a == b) return true;
    final x = Crosshair.tryParse(a), y = Crosshair.tryParse(b);
    return x != null && y != null && x.code == y.code;
  }

  static bool same(String a, String b) => _same(a, b);
}
