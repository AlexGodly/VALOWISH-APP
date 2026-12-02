import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// One cosmetic from the game catalog (valorant-api.com, unofficial and public).
/// Ids match the website: skins use the bare uuid, other kinds `kind:uuid`.
class Item {
  final String id, kind, name, weapon, tierName, icon, hero;
  final bool isDefault;
  /// Skin level uuids (the Riot store and inventory use these, not the skin id).
  final List<String> levels;
  const Item({required this.id, required this.kind, required this.name, this.weapon = '', this.tierName = '',
      this.icon = '', this.hero = '', this.isDefault = false, this.levels = const []});

  bool get known => !name.startsWith('Saved cosmetic');
  String get edition => tierName.replaceFirst(RegExp(r'\s+Edition$', caseSensitive: false), '').trim();

  Map<String, dynamic> toJson() => {'id': id, 'kind': kind, 'name': name, 'weapon': weapon, 'tierName': tierName,
        'icon': icon, 'hero': hero, 'isDefault': isDefault, 'levels': levels};
  factory Item.fromJson(Map<String, dynamic> j) => Item(id: '${j['id']}', kind: '${j['kind']}', name: '${j['name']}',
      weapon: '${j['weapon'] ?? ''}', tierName: '${j['tierName'] ?? ''}', icon: '${j['icon'] ?? ''}',
      hero: '${j['hero'] ?? ''}', isDefault: j['isDefault'] == true,
      levels: [for (final l in (j['levels'] as List? ?? const [])) '$l']);

  /// Placeholder for an id the catalog doesn't have (yet): saved data is kept as is.
  factory Item.unknown(String id) {
    final kind = id.contains(':') ? id.split(':').first : 'skins';
    return Item(id: id, kind: kind, name: 'Saved cosmetic · ${id.length > 8 ? id.substring(0, 8) : id}');
  }
}

const List<(String, String, List<String>)> kWeaponGroups = [
  ('sidearms', 'SIDEARMS', ['Classic', 'Shorty', 'Frenzy', 'Ghost', 'Bandit', 'Sheriff']),
  ('smgs', 'SMGS', ['Stinger', 'Spectre']),
  ('shotguns', 'SHOTGUNS', ['Bucky', 'Judge']),
  ('rifles', 'RIFLES', ['Bulldog', 'Guardian', 'Phantom', 'Vandal', 'Warden']),
  ('snipers', 'SNIPERS', ['Marshal', 'Outlaw', 'Operator']),
  ('machineguns', 'MACHINE GUNS', ['Ares', 'Odin']),
  ('melee', 'MELEE', ['Melee']),
];

String weaponType(String weapon) {
  final w = weapon.toLowerCase();
  if (w.isEmpty) return '';
  for (final g in kWeaponGroups) {
    if (g.$3.any((x) => x.toLowerCase() == w)) return g.$1;
  }
  return 'other';
}

bool _isDefaultSkin(String name, String weapon) =>
    RegExp(r'^standard\b', caseSensitive: false).hasMatch(name.trim()) || (weapon.isNotEmpty && name.trim().toLowerCase() == weapon.toLowerCase());

class Catalog extends ChangeNotifier {
  static const _base = 'https://valorant-api.com/v1';
  static const _maxAge = Duration(hours: 18);
  final Map<String, List<Item>> _kinds = {};
  final Map<String, Item> _byId = {};
  final Map<String, String> _skinByLevel = {};
  final Set<String> _loading = {};
  String? error;

  List<Item> kind(String k) => _kinds[k] ?? const [];
  bool has(String k) => _kinds.containsKey(k);
  bool isLoading(String k) => _loading.contains(k);
  Item item(String id) => _byId[id] ?? Item.unknown(id);

  /// The skin a Riot skin-level uuid belongs to (null until the catalog is loaded).
  String? skinForLevel(String levelId) => _skinByLevel[levelId.toLowerCase()] ?? (_byId.containsKey(levelId) ? levelId : null);
  List<String> get weapons {
    final names = <String>{for (final g in kWeaponGroups) ...g.$3};
    for (final s in kind('skins')) {
      if (s.weapon.isNotEmpty) names.add(s.weapon);
    }
    return names.toList();
  }

  Future<File> _cacheFile(String k) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/catalog_v2_$k.json');
  }

  Future<void> ensure(String k, {bool force = false}) async {
    if (_loading.contains(k) || (has(k) && !force)) return;
    _loading.add(k);
    DateTime? cachedAt;
    try {
      final f = await _cacheFile(k);
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _set(k, (j['items'] as List).map((e) => Item.fromJson(Map<String, dynamic>.from(e as Map))).toList());
        cachedAt = DateTime.tryParse('${j['time']}');
      }
    } catch (e) {
      debugPrint('Catalog cache unreadable ($k): $e');
    }
    if (force || cachedAt == null || DateTime.now().difference(cachedAt) > _maxAge) {
      try {
        final items = await _fetch(k);
        _set(k, items);
        error = null;
        final f = await _cacheFile(k);
        await f.writeAsString(jsonEncode({'time': DateTime.now().toIso8601String(), 'items': items.map((e) => e.toJson()).toList()}));
      } catch (e) {
        error = has(k) ? null : 'Could not load the game catalog. Check your connection.';
        debugPrint('Catalog fetch failed ($k): $e');
      }
    }
    _loading.remove(k);
    notifyListeners();
  }

  void _set(String k, List<Item> items) {
    _kinds[k] = items;
    for (final i in items) {
      _byId[i.id] = i;
      for (final l in i.levels) {
        _skinByLevel[l.toLowerCase()] = i.id;
      }
    }
  }

  Future<dynamic> _get(String path) async {
    final r = await http.get(Uri.parse('$_base/$path')).timeout(const Duration(seconds: 25));
    if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode} for $path');
    return (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['data'];
  }

  Future<List<Item>> _fetch(String k) async {
    final out = <Item>[];
    if (k == 'skins') {
      final weapons = await _get('weapons') as List;
      final tiers = <String, String>{};
      try {
        for (final t in (await _get('contenttiers') as List)) {
          tiers['${t['uuid']}'] = '${t['displayName'] ?? ''}';
        }
      } catch (_) {}
      for (final w in weapons) {
        final weapon = '${w['displayName'] ?? ''}';
        for (final x in (w['skins'] as List? ?? const [])) {
          final name = '${x['displayName'] ?? ''}', uuid = '${x['uuid'] ?? ''}';
          if (uuid.isEmpty || RegExp('random', caseSensitive: false).hasMatch(name)) continue;
          final isDefault = _isDefaultSkin(name, weapon);
          if (isDefault && RegExp('standard', caseSensitive: false).hasMatch(name)) continue;
          final chromas = x['chromas'] as List? ?? const [], levels = x['levels'] as List? ?? const [];
          final icon = x['displayIcon'] ?? (chromas.isNotEmpty ? chromas[0]['fullRender'] : null) ?? (levels.isNotEmpty ? levels[0]['displayIcon'] : null) ?? '';
          out.add(Item(id: uuid, kind: 'skins', name: name, weapon: weapon, tierName: tiers['${x['contentTierUuid']}'] ?? '',
              icon: '$icon', isDefault: isDefault,
              levels: [for (final l in levels) if (l is Map && l['uuid'] != null) '${l['uuid']}']));
        }
      }
    } else if (k == 'bundles') {
      for (final x in (await _get('bundles') as List)) {
        final uuid = '${x['uuid'] ?? ''}';
        if (uuid.isEmpty) continue;
        out.add(Item(id: 'bundles:$uuid', kind: 'bundles', name: '${x['displayName'] ?? 'Bundle'}',
            icon: '${x['displayIcon'] ?? x['verticalPromoImage'] ?? ''}', hero: '${x['displayIcon2'] ?? x['displayIcon'] ?? ''}'));
      }
    }
    out.sort((a, b) => a.name.compareTo(b.name));
    return out;
  }
}
