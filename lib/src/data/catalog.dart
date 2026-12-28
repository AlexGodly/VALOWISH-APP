import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// A skin variant (chroma): its swatch, render and video.
class Chroma {
  const Chroma({required this.id, required this.name, this.swatch = '', this.render = '', this.video = ''});
  final String id, name, swatch, render, video;
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'swatch': swatch, 'render': render, 'video': video};
  factory Chroma.fromJson(Map j) => Chroma(id: '${j['id']}', name: '${j['name'] ?? ''}', swatch: '${j['swatch'] ?? ''}',
      render: '${j['render'] ?? ''}', video: '${j['video'] ?? ''}');
}

/// A skin upgrade level (Level 1 is the base skin).
class SkinLevel {
  const SkinLevel({required this.id, required this.name, this.video = '', this.kind = '', this.icon = ''});
  final String id, name, video, icon;
  /// What the level adds: VFX, Animation, Finisher, KillBanner, KillCounter, Audio, Transformation…
  final String kind;
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'video': video, 'kind': kind, 'icon': icon};
  factory SkinLevel.fromJson(Map j) => SkinLevel(id: '${j['id']}', name: '${j['name'] ?? ''}', video: '${j['video'] ?? ''}',
      kind: '${j['kind'] ?? ''}', icon: '${j['icon'] ?? ''}');
}

/// One content tier (edition): Select, Deluxe, Premium, Exclusive, Ultra.
class Edition {
  const Edition(this.id, this.name, this.color, this.icon, this.rank);
  final String id, name, icon;
  final int color, rank;
}

/// Editions as valorant-api.com lists them (used before the catalog loads, and as fallback).
const Map<String, Edition> kEditions = {
  '12683d76-48d7-84a3-4e09-6985794f0445': Edition('12683d76-48d7-84a3-4e09-6985794f0445', 'Select', 0xFF5A9FE2, 'https://media.valorant-api.com/contenttiers/12683d76-48d7-84a3-4e09-6985794f0445/displayicon.png', 0),
  '0cebb8be-46d7-c12a-d306-e9907bfc5a25': Edition('0cebb8be-46d7-c12a-d306-e9907bfc5a25', 'Deluxe', 0xFF009587, 'https://media.valorant-api.com/contenttiers/0cebb8be-46d7-c12a-d306-e9907bfc5a25/displayicon.png', 1),
  '60bca009-4182-7998-dee7-b8a2558dc369': Edition('60bca009-4182-7998-dee7-b8a2558dc369', 'Premium', 0xFFD1548D, 'https://media.valorant-api.com/contenttiers/60bca009-4182-7998-dee7-b8a2558dc369/displayicon.png', 2),
  'e046854e-406c-37f4-6607-19a9ba8426fc': Edition('e046854e-406c-37f4-6607-19a9ba8426fc', 'Exclusive', 0xFFF5955B, 'https://media.valorant-api.com/contenttiers/e046854e-406c-37f4-6607-19a9ba8426fc/displayicon.png', 3),
  '411e4a55-4e59-7757-41f0-86a53f101bb5': Edition('411e4a55-4e59-7757-41f0-86a53f101bb5', 'Ultra', 0xFFFAD663, 'https://media.valorant-api.com/contenttiers/411e4a55-4e59-7757-41f0-86a53f101bb5/displayicon.png', 4),
};

Edition? editionNamed(String name) {
  for (final e in kEditions.values) {
    if (e.name.toLowerCase() == name.toLowerCase()) return e;
  }
  return null;
}

/// One weapon, from valorant-api.com (so new weapons show up on their own).
class Weapon {
  const Weapon({required this.id, required this.name, required this.category, this.cost = 0, this.icon = '', this.order = 0});
  final String id, name, icon;
  /// Group key: sidearms, smgs, shotguns, rifles, snipers, machineguns, melee.
  final String category;
  final int cost, order;
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'category': category, 'cost': cost, 'icon': icon, 'order': order};
  factory Weapon.fromJson(Map j) => Weapon(id: '${j['id']}', name: '${j['name']}', category: '${j['category'] ?? 'other'}',
      cost: (j['cost'] as num?)?.toInt() ?? 0, icon: '${j['icon'] ?? ''}', order: (j['order'] as num?)?.toInt() ?? 0);
}

String _categoryKey(String apiCategory) {
  final c = apiCategory.split('::').last.toLowerCase();
  return switch (c) {
    'sidearm' => 'sidearms',
    'smg' => 'smgs',
    'shotgun' => 'shotguns',
    'rifle' => 'rifles',
    'sniper' => 'snipers',
    'heavy' => 'machineguns',
    'melee' => 'melee',
    _ => 'other',
  };
}

/// One cosmetic from the game catalog (valorant-api.com, unofficial and public).
/// Ids match the website: skins use the bare uuid, other kinds `kind:uuid`.
class Item {
  final String id, kind, name, weapon, tierName, icon, hero;
  final bool isDefault;
  /// Skin level uuids (the Riot store and inventory use these, not the skin id).
  final List<String> levels;
  /// Content tier uuid ('' when the skin has none: Battle Pass, agent and free skins).
  final String tier;
  final List<Chroma> chromas;
  final List<SkinLevel> levelInfo;
  /// Theme uuid (skins of one line share it) and the weapon's uuid.
  final String theme, weaponId;
  /// Player cards: the small square icon (icon is the tall card, hero the wide banner).
  final String small;
  const Item({required this.id, required this.kind, required this.name, this.weapon = '', this.tierName = '',
      this.icon = '', this.hero = '', this.isDefault = false, this.levels = const [], this.tier = '',
      this.chromas = const [], this.levelInfo = const [], this.theme = '', this.weaponId = '', this.small = ''});

  bool get known => !name.startsWith('Saved cosmetic');
  String get edition => tierName.replaceFirst(RegExp(r'\s+Edition$', caseSensitive: false), '').trim();
  Edition? get editionInfo => kEditions[tier.toLowerCase()] ?? (edition.isEmpty ? null : editionNamed(edition));
  /// The id without its `kind:` prefix (what valorant-api.com and Riot use).
  String get uuid => id.contains(':') ? id.split(':').last : id;

  Map<String, dynamic> toJson() => {'id': id, 'kind': kind, 'name': name, 'weapon': weapon, 'tierName': tierName,
        'icon': icon, 'hero': hero, 'isDefault': isDefault, 'levels': levels, 'tier': tier, 'theme': theme, 'weaponId': weaponId,
        if (small.isNotEmpty) 'small': small,
        if (chromas.isNotEmpty) 'chromas': [for (final c in chromas) c.toJson()],
        if (levelInfo.isNotEmpty) 'levelInfo': [for (final l in levelInfo) l.toJson()]};
  factory Item.fromJson(Map<String, dynamic> j) => Item(id: '${j['id']}', kind: '${j['kind']}', name: '${j['name']}',
      weapon: '${j['weapon'] ?? ''}', tierName: '${j['tierName'] ?? ''}', icon: '${j['icon'] ?? ''}',
      hero: '${j['hero'] ?? ''}', isDefault: j['isDefault'] == true,
      levels: [for (final l in (j['levels'] as List? ?? const [])) '$l'],
      tier: '${j['tier'] ?? ''}', theme: '${j['theme'] ?? ''}', weaponId: '${j['weaponId'] ?? ''}', small: '${j['small'] ?? ''}',
      chromas: [for (final c in (j['chromas'] as List? ?? const []).whereType<Map>()) Chroma.fromJson(c)],
      levelInfo: [for (final l in (j['levelInfo'] as List? ?? const []).whereType<Map>()) SkinLevel.fromJson(l)]);

  /// Placeholder for an id the catalog doesn't have (yet): saved data is kept as is.
  factory Item.unknown(String id) {
    final kind = id.contains(':') ? id.split(':').first : 'skins';
    return Item(id: id, kind: kind, name: 'Saved cosmetic · ${id.length > 8 ? id.substring(0, 8) : id}');
  }
}

/// The picture for a skin: its own icon, then the first variant's render or icon,
/// then the first level's icon, then the weapon's default look. Never empty when
/// any of them exists (fixes the "X" on skins without a displayIcon).
String skinImage(Map x, {String weaponIcon = ''}) {
  String pick(dynamic v) => v is String && v.isNotEmpty ? v : '';
  final chromas = (x['chromas'] as List? ?? const []).whereType<Map>().toList();
  final levels = (x['levels'] as List? ?? const []).whereType<Map>().toList();
  // Level 1's icon first: some skins' own displayIcon is a grey "X"
  // placeholder in valorant-api (e.g. Prime Guardian), while level 1 is right.
  for (final c in [
    if (levels.isNotEmpty) pick(levels.first['displayIcon']),
    if (chromas.isNotEmpty) pick(chromas.first['fullRender']),
    pick(x['displayIcon']),
    if (chromas.isNotEmpty) pick(chromas.first['displayIcon']),
    weaponIcon,
  ]) {
    if (c.isNotEmpty) return c;
  }
  return '';
}

const List<(String, String, List<String>)> kWeaponGroups = [
  ('sidearms', 'SIDEARMS', ['Classic', 'Shorty', 'Frenzy', 'Ghost', 'Bandit', 'Sheriff']),
  ('smgs', 'SMGS', ['Stinger', 'Spectre']),
  ('shotguns', 'SHOTGUNS', ['Bucky', 'Judge']),
  ('rifles', 'RIFLES', ['Bulldog', 'Guardian', 'Warden', 'Phantom', 'Vandal']),
  ('snipers', 'SNIPERS', ['Marshal', 'Outlaw', 'Operator']),
  ('machineguns', 'MACHINE GUNS', ['Ares', 'Odin']),
  ('melee', 'MELEE', ['Melee']),
];

/// 42.0: the order of the game's own Collection. A gun newer than this list
/// goes by its price, after the ones before it.
List<Weapon> inGameOrder(List<Weapon> l) {
  final groups = [for (final g in kWeaponGroups) g.$1];
  final names = [for (final g in kWeaponGroups) ...g.$3];
  int group(Weapon w) => groups.contains(w.category) ? groups.indexOf(w.category) : groups.length;
  int place(Weapon w) => names.contains(w.name) ? names.indexOf(w.name) : names.length;
  final out = [...l]..sort((a, b) {
      final c = group(a).compareTo(group(b));
      if (c != 0) return c;
      final p = place(a).compareTo(place(b));
      return p != 0 ? p : (a.cost != b.cost ? a.cost.compareTo(b.cost) : a.name.compareTo(b.name));
    });
  return [for (final (i, w) in out.indexed) Weapon.fromJson({...w.toJson(), 'order': i})];
}

/// Weapons from the latest catalog, by lower-case name (filled when the catalog loads).
final Map<String, Weapon> kKnownWeapons = {};

String weaponType(String weapon) {
  final w = weapon.toLowerCase();
  if (w.isEmpty) return '';
  final known = kKnownWeapons[w];
  if (known != null && known.category != 'other') return known.category;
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
  /// The website calls flexes `flexes:uuid`; both spellings find the same item.
  Item item(String id) => _byId[id] ?? (id.startsWith('flexes:') ? _byId['flex:${id.substring(7)}'] : null) ?? Item.unknown(id);

  /// The VALOWISH id for something Riot sells: a skin (from its level uuid),
  /// a buddy (from its level uuid) or `kind:uuid` for the rest.
  String? idForRiot(String kind, String itemId) {
    final id = itemId.toLowerCase();
    if (kind == 'skins') return skinForLevel(id);
    if (kind == 'buddies') return _skinByLevel[id] ?? 'buddies:$id';
    return kind.isEmpty ? null : '$kind:$id';
  }

  /// Bundles whose name matches a skin line ("Reaver 2.0" for Reaver skins).
  Item? bundleFor(Item skin) {
    final line = skin.weapon.isNotEmpty && skin.name.toLowerCase().endsWith(' ${skin.weapon.toLowerCase()}')
        ? skin.name.substring(0, skin.name.length - skin.weapon.length).trim().toLowerCase()
        : '';
    if (line.isEmpty) return null;
    Item? best;
    for (final b in kind('bundles')) {
      final n = b.name.toLowerCase();
      if (n == line) return b;
      if (best == null && (n.startsWith('$line ') || line.startsWith('$n '))) best = b;
    }
    return best;
  }

  /// Everything that belongs to a bundle by name (skins, buddies, cards, sprays, titles).
  /// Used only when Riot never showed the bundle's real contents.
  final Map<String, List<Item>> _themedMemo = {};
  int _themedSig = -1;
  List<Item> themedContents(Item bundle) {
    // Cached: Insights asks for every bundle, and matching names across every
    // cosmetic for each one made it lag.
    final sig = Object.hashAll([for (final k in const ['skins', 'buddies', 'playercards', 'sprays', 'playertitles', 'flex']) kind(k).length]);
    if (sig != _themedSig) {
      _themedSig = sig;
      _themedMemo.clear();
    }
    return _themedMemo.putIfAbsent(bundle.id, () => _themed(bundle));
  }

  List<Item> _themed(Item bundle) {
    final n = bundle.name.toLowerCase().replaceAll(RegExp(r'\s*(bundle|collection)$'), '').trim();
    if (n.isEmpty) return const [];
    bool named(Item x) => x.name.toLowerCase() == n || x.name.toLowerCase().startsWith('$n ');
    const kinds = ['skins', 'buddies', 'playercards', 'sprays', 'playertitles', 'flex'];
    final byName = [for (final k in kinds) for (final x in kind(k)) if (!x.isDefault && named(x)) x];
    // Same theme as the named skins: catches items whose name differs a little.
    final themes = {for (final x in byName) if (x.kind == 'skins' && x.theme.isNotEmpty) x.theme};
    final ids = {for (final x in byName) x.id};
    return [
      ...byName,
      if (themes.isNotEmpty)
        for (final k in kinds)
          for (final x in kind(k))
            if (!x.isDefault && !ids.contains(x.id) && themes.contains(x.theme) && (k != 'skins' || x.name.toLowerCase().contains(n.split(' ').first))) x,
    ];
  }

  /// The skin a Riot skin-level uuid belongs to (null until the catalog is loaded).
  String? skinForLevel(String levelId) => _skinByLevel[levelId.toLowerCase()] ?? (_byId.containsKey(levelId) ? levelId : null);
  List<Weapon> _weapons = [];

  /// Every weapon in game order (category, then price), straight from the game data.
  List<Weapon> get weaponList {
    if (_weapons.isNotEmpty) return _weapons;
    var i = 0;
    return [
      for (final g in kWeaponGroups)
        for (final n in g.$3) Weapon(id: n.toLowerCase(), name: n, category: g.$1, order: i++),
    ];
  }

  /// Weapon names in game order (new weapons included).
  List<String> get weapons {
    final names = <String>[for (final w in weaponList) w.name];
    for (final s in kind('skins')) {
      if (s.weapon.isNotEmpty && !names.contains(s.weapon)) names.add(s.weapon);
    }
    return names;
  }

  Weapon? weaponNamed(String name) {
    for (final w in weaponList) {
      if (w.name.toLowerCase() == name.toLowerCase()) return w;
    }
    return null;
  }

  /// Skins of one weapon (no default skin).
  List<Item> skinsOf(String weapon) => [for (final s in kind('skins')) if (s.weapon == weapon && !s.isDefault) s];

  /// Skins of one line (same theme), e.g. every Reaver skin.
  List<Item> line(Item skin) => skin.theme.isEmpty ? const [] : [for (final s in kind('skins')) if (s.theme == skin.theme && !s.isDefault) s];

  Future<File> _cacheFile(String k) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/catalog_v6_$k.json');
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
        _setWeapons(j['weapons']);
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
        await f.writeAsString(jsonEncode({'time': DateTime.now().toIso8601String(), 'items': items.map((e) => e.toJson()).toList(),
          if (k == 'skins') 'weapons': [for (final w in _weapons) w.toJson()]}));
      } catch (e) {
        error = has(k) ? null : 'Could not load the game catalog. Check your connection.';
        debugPrint('Catalog fetch failed ($k): $e');
      }
    }
    _loading.remove(k);
    notifyListeners();
  }

  void _setWeapons(dynamic raw) {
    if (raw is! List || raw.isEmpty) return;
    _weapons = inGameOrder([for (final w in raw.whereType<Map>()) Weapon.fromJson(w)]);
    kKnownWeapons
      ..clear()
      ..addEntries(_weapons.map((w) => MapEntry(w.name.toLowerCase(), w)));
  }

  void _set(String k, List<Item> items) {
    _kinds[k] = items;
    for (final i in items) {
      _byId[i.id] = i;
      for (final l in i.levels) {
        _skinByLevel[l.toLowerCase()] = i.id;
      }
      for (final c in i.chromas) {
        _skinByChroma[c.id.toLowerCase()] = i.id;
      }
    }
  }

  final Map<String, String> _skinByChroma = {};

  /// The skin a chroma (variant) uuid belongs to.
  String? skinForChroma(String chromaId) => _skinByChroma[chromaId.toLowerCase()] ?? _skinByLevel[chromaId.toLowerCase()];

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
          tiers['${t['uuid']}'.toLowerCase()] = '${t['displayName'] ?? ''}';
        }
      } catch (_) {}
      final ws = <Weapon>[];
      for (final w in weapons.whereType<Map>()) {
        final shop = w['shopData'] as Map?;
        ws.add(Weapon(id: '${w['uuid']}', name: '${w['displayName'] ?? ''}', category: _categoryKey('${w['category'] ?? ''}'),
            cost: (shop?['cost'] as num?)?.toInt() ?? 0, icon: '${w['killStreamIcon'] ?? w['displayIcon'] ?? ''}'));
      }
      _setWeapons([for (final w in ws) w.toJson()]);
      for (final w in weapons.whereType<Map>()) {
        final weapon = '${w['displayName'] ?? ''}', weaponId = '${w['uuid'] ?? ''}';
        final weaponIcon = '${w['displayIcon'] ?? ''}';
        for (final x in (w['skins'] as List? ?? const []).whereType<Map>()) {
          final name = '${x['displayName'] ?? ''}', uuid = '${x['uuid'] ?? ''}';
          if (uuid.isEmpty || RegExp('random', caseSensitive: false).hasMatch(name)) continue;
          // Standard (default) skins are kept, with the weapon's model as their picture.
          final isDefault = _isDefaultSkin(name, weapon);
          final chromas = (x['chromas'] as List? ?? const []).whereType<Map>().toList();
          final levels = (x['levels'] as List? ?? const []).whereType<Map>().toList();
          final tier = '${x['contentTierUuid'] ?? ''}'.toLowerCase();
          out.add(Item(
            id: uuid,
            kind: 'skins',
            name: name,
            weapon: weapon,
            weaponId: weaponId,
            tierName: tiers[tier] ?? '',
            tier: tier,
            theme: '${x['themeUuid'] ?? ''}',
            // Standard skins: the weapon's own model (their level icon is valorant-api's grey "X").
            icon: isDefault && weaponIcon.isNotEmpty ? weaponIcon : skinImage(x, weaponIcon: weaponIcon),
            isDefault: isDefault,
            levels: [for (final l in levels) if (l['uuid'] != null) '${l['uuid']}'],
            levelInfo: [
              for (final l in levels)
                if (l['uuid'] != null)
                  SkinLevel(id: '${l['uuid']}', name: '${l['displayName'] ?? ''}', video: '${l['streamedVideo'] ?? ''}',
                      kind: '${l['levelItem'] ?? ''}'.split('::').last, icon: '${l['displayIcon'] ?? ''}'),
            ],
            chromas: [
              for (final c in chromas)
                if (c['uuid'] != null)
                  Chroma(id: '${c['uuid']}', name: '${c['displayName'] ?? ''}', swatch: '${c['swatch'] ?? ''}',
                      render: '${c['fullRender'] ?? c['displayIcon'] ?? ''}', video: '${c['streamedVideo'] ?? ''}'),
            ],
          ));
        }
      }
    } else if (k == 'buddies') {
      for (final x in (await _get('buddies') as List).whereType<Map>()) {
        final uuid = '${x['uuid'] ?? ''}';
        if (uuid.isEmpty) continue;
        out.add(Item(id: 'buddies:$uuid', kind: 'buddies', name: '${x['displayName'] ?? 'Gun Buddy'}', icon: '${x['displayIcon'] ?? ''}',
            theme: '${x['themeUuid'] ?? ''}',
            levels: [for (final l in (x['levels'] as List? ?? const []).whereType<Map>()) if (l['uuid'] != null) '${l['uuid']}']));
      }
    } else if (k == 'sprays') {
      for (final x in (await _get('sprays') as List).whereType<Map>()) {
        final uuid = '${x['uuid'] ?? ''}';
        if (uuid.isEmpty) continue;
        out.add(Item(id: 'sprays:$uuid', kind: 'sprays', name: '${x['displayName'] ?? 'Spray'}',
            icon: '${x['fullTransparentIcon'] ?? x['displayIcon'] ?? ''}', hero: '${x['animationGif'] ?? ''}', theme: '${x['themeUuid'] ?? ''}'));
      }
    } else if (k == 'playercards') {
      for (final x in (await _get('playercards') as List).whereType<Map>()) {
        final uuid = '${x['uuid'] ?? ''}';
        if (uuid.isEmpty) continue;
        out.add(Item(id: 'playercards:$uuid', kind: 'playercards', name: '${x['displayName'] ?? 'Player Card'}',
            icon: '${x['largeArt'] ?? x['displayIcon'] ?? ''}', hero: '${x['wideArt'] ?? ''}', small: '${x['displayIcon'] ?? ''}',
            theme: '${x['themeUuid'] ?? ''}'));
      }
    } else if (k == 'playertitles') {
      for (final x in (await _get('playertitles') as List).whereType<Map>()) {
        final uuid = '${x['uuid'] ?? ''}';
        final text = '${x['titleText'] ?? ''}';
        if (uuid.isEmpty || text.isEmpty || text == 'null') continue;
        out.add(Item(id: 'playertitles:$uuid', kind: 'playertitles', name: text));
      }
    } else if (k == 'flex') {
      for (final x in (await _get('flex') as List).whereType<Map>()) {
        final uuid = '${x['uuid'] ?? ''}';
        if (uuid.isEmpty) continue;
        out.add(Item(id: 'flex:$uuid', kind: 'flex', name: '${x['displayName'] ?? 'Flex'}', icon: '${x['displayIcon'] ?? ''}'));
      }
    } else if (k == 'agents') {
      for (final x in (await _get('agents?isPlayableCharacter=true') as List).whereType<Map>()) {
        final uuid = '${x['uuid'] ?? ''}';
        if (uuid.isEmpty) continue;
        final role = (x['role'] as Map?)?['displayName'];
        out.add(Item(id: 'agents:$uuid', kind: 'agents', name: '${x['displayName'] ?? 'Agent'}', icon: '${x['displayIcon'] ?? ''}',
            hero: '${x['fullPortrait'] ?? ''}', tierName: role == null ? '' : '$role'));
      }
    } else if (k == 'bundles') {
      for (final x in (await _get('bundles') as List)) {
        final uuid = '${x['uuid'] ?? ''}';
        if (uuid.isEmpty) continue;
        out.add(Item(id: 'bundles:$uuid', kind: 'bundles', name: '${x['displayName'] ?? 'Bundle'}',
            icon: '${x['displayIcon'] ?? x['verticalPromoImage'] ?? ''}', hero: '${x['displayIcon2'] ?? x['displayIcon'] ?? ''}',
            tierName: '${x['displayNameSubText'] ?? ''}'.replaceAll('null', '')));
      }
    }
    out.sort((a, b) => a.name.compareTo(b.name));
    return out;
  }
}

/// 16.2: HD copies of gun buddies, flex (128 px from Riot) and player cards
/// (268 x 640), made once with an AI upscaler and served by the VALOWISH
/// website. Null for other kinds; always pass the original as a fallback for
/// items too new to have one yet.
const kHdArtBase = 'https://alexgodly.github.io/VALOWISH/data/hd/';
/// 42.0: gun skins too (Riot's are 512 px wide), by the id of the variant: see
/// [hdCopy].
String? hdArt(Item it) => (it.kind == 'buddies' || it.kind == 'flex' || it.kind == 'playercards') && it.id.contains(':') ? '$kHdArtBase${it.kind}/${it.id.split(':').last}.webp' : null;
