// Game data for Discover: agents (abilities, colors), maps (minimap and
// callouts) and weapons (stats and cost). From valorant-api.com, cached on the
// device for a day, so new agents, maps and weapons show up on their own.

import 'dart:convert';
import 'dart:io';

import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// VALORANT marks words of its texts for the game (`<teal>…</>`): not for us.
String plainText(String t) => t.replaceAll(RegExp(r'<[^<>]*>'), '').replaceAll(RegExp(r'[ \t]{2,}'), ' ').trim();

class Ability {
  const Ability(this.slot, this.name, this.description, this.icon);
  final String slot, name, description, icon;
  String get key => switch (slot) {
        'Ability1' => 'Q',
        'Ability2' => 'E',
        'Grenade' => 'C',
        'Ultimate' => 'X',
        'Passive' => 'PASSIVE',
        _ => slot.toUpperCase(),
      };
}

class AgentInfo {
  const AgentInfo({required this.id, required this.name, required this.role, required this.roleIcon, required this.description,
      required this.icon, required this.portrait, required this.background, required this.colors, required this.abilities});
  final String id, name, role, roleIcon, description, icon, portrait, background;
  /// Hex colors (RRGGBBAA from the API) of the agent's card background.
  final List<int> colors;
  final List<Ability> abilities;
  String get itemId => 'agents:$id';

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'role': role, 'roleIcon': roleIcon, 'description': description, 'icon': icon,
        'portrait': portrait, 'background': background, 'colors': colors,
        'abilities': [for (final a in abilities) [a.slot, a.name, a.description, a.icon]],
      };
  factory AgentInfo.fromJson(Map j) => AgentInfo(
        id: '${j['id']}', name: '${j['name']}', role: '${j['role']}', roleIcon: '${j['roleIcon']}', description: plainText('${j['description']}'),
        icon: '${j['icon']}', portrait: '${j['portrait']}', background: '${j['background']}',
        colors: [for (final c in (j['colors'] as List? ?? const [])) (c as num).toInt()],
        abilities: [for (final a in (j['abilities'] as List? ?? const []).whereType<List>()) Ability('${a[0]}', plainText('${a[1]}'), plainText('${a[2]}'), '${a[3]}')],
      );
}

class Callout {
  const Callout(this.region, this.area, this.x, this.y);
  /// "Link", "Heaven"… and the area it belongs to ("A", "B", "Mid", "Attacker Side").
  final String region, area;
  /// Position on the minimap, 0–1 from the top-left corner.
  final double x, y;
  // "A Site", "B Main", "Mid Courtyard", "Defender Side Spawn".
  String get label => area.isEmpty || region.startsWith(area) ? region : region == 'Site' ? areaLabel : '$area $region';
  String get areaLabel => switch (area) {
        'A' => 'A Site',
        'B' => 'B Site',
        'C' => 'C Site',
        _ => area,
      };
}

class MapInfo {
  const MapInfo({required this.id, required this.name, required this.splash, required this.minimap, required this.listImage,
      required this.coordinates, required this.callouts, required this.sites, this.url = '', this.xm = 0, this.ym = 0, this.xs = 0, this.ys = 0});
  final String id, name, splash, minimap, listImage, coordinates, sites;
  final List<Callout> callouts;
  /// The game's map path (matches use it), and valorant-api's numbers that turn
  /// game coordinates into a spot on the minimap.
  final String url;
  final double xm, ym, xs, ys;

  /// A game position (from match data) as 0–1 on the minimap.
  Offset? toMinimap(num? x, num? y) {
    if (x == null || y == null || (xm == 0 && ym == 0)) return null;
    return Offset((y * xm + xs).clamp(0, 1).toDouble(), (x * ym + ys).clamp(0, 1).toDouble());
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'splash': splash, 'minimap': minimap, 'listImage': listImage, 'coordinates': coordinates, 'sites': sites,
        'url': url, 'xm': xm, 'ym': ym, 'xs': xs, 'ys': ys,
        'callouts': [for (final c in callouts) [c.region, c.area, c.x, c.y]],
      };
  factory MapInfo.fromJson(Map j) => MapInfo(
        id: '${j['id']}', name: '${j['name']}', splash: '${j['splash']}', minimap: '${j['minimap']}', listImage: '${j['listImage']}',
        coordinates: '${j['coordinates']}', sites: '${j['sites'] ?? ''}', url: '${j['url'] ?? ''}',
        xm: (j['xm'] as num?)?.toDouble() ?? 0, ym: (j['ym'] as num?)?.toDouble() ?? 0, xs: (j['xs'] as num?)?.toDouble() ?? 0, ys: (j['ys'] as num?)?.toDouble() ?? 0,
        callouts: [
          for (final c in (j['callouts'] as List? ?? const []).whereType<List>())
            Callout('${c[0]}', '${c[1]}', (c[2] as num).toDouble(), (c[3] as num).toDouble()),
        ],
      );
}

class DamageRange {
  const DamageRange(this.from, this.to, this.head, this.body, this.leg);
  final double from, to, head, body, leg;
}

class WeaponStats {
  const WeaponStats({required this.id, required this.name, required this.category, required this.cost, required this.icon,
      required this.fireRate, required this.magazine, required this.reload, required this.equip, required this.penetration, required this.ranges,
      this.firstShot = 0, this.pellets = 1, this.runSpeed = 0, this.altFire = '', this.feature = '', this.killfeed = '', this.shopImage = '',
      this.adsZoom = 0, this.adsFireRate = 0, this.adsRunSpeed = 0, this.adsBurst = 0, this.adsFirstShot = 0, this.altBurst = 0, this.shopCategory = '',
      this.randomSkin = const ['', '', ''], this.defaultSkin = const ['', '', '']});
  final String id, name, category, icon, penetration;
  final int cost, magazine;
  final double fireRate, reload, equip;
  final List<DamageRange> ranges;
  // 13.0: every stat valorant-api has.
  final double firstShot, runSpeed, adsZoom, adsFireRate, adsRunSpeed, adsFirstShot;
  final int pellets, adsBurst, altBurst;
  final String altFire, feature, killfeed, shopImage, shopCategory;
  /// 13.1: [skin, level, chroma] ids of the gun's hidden "Random Favorite Skin"
  /// (equipping it is VALORANT's Random favorite) and of its standard skin.
  final List<String> randomSkin, defaultSkin;

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'category': category, 'cost': cost, 'icon': icon, 'fireRate': fireRate, 'magazine': magazine,
        'reload': reload, 'equip': equip, 'penetration': penetration,
        'ranges': [for (final r in ranges) [r.from, r.to, r.head, r.body, r.leg]],
        'firstShot': firstShot, 'pellets': pellets, 'runSpeed': runSpeed, 'altFire': altFire, 'feature': feature, 'killfeed': killfeed,
        'shopImage': shopImage, 'shopCategory': shopCategory, 'adsZoom': adsZoom, 'adsFireRate': adsFireRate, 'adsRunSpeed': adsRunSpeed,
        'adsBurst': adsBurst, 'adsFirstShot': adsFirstShot, 'altBurst': altBurst, 'randomSkin': randomSkin, 'defaultSkin': defaultSkin,
      };
  factory WeaponStats.fromJson(Map j) => WeaponStats(
        id: '${j['id']}', name: '${j['name']}', category: '${j['category']}', cost: (j['cost'] as num?)?.toInt() ?? 0, icon: '${j['icon']}',
        fireRate: (j['fireRate'] as num?)?.toDouble() ?? 0, magazine: (j['magazine'] as num?)?.toInt() ?? 0,
        reload: (j['reload'] as num?)?.toDouble() ?? 0, equip: (j['equip'] as num?)?.toDouble() ?? 0, penetration: '${j['penetration'] ?? ''}',
        ranges: [
          for (final r in (j['ranges'] as List? ?? const []).whereType<List>())
            DamageRange((r[0] as num).toDouble(), (r[1] as num).toDouble(), (r[2] as num).toDouble(), (r[3] as num).toDouble(), (r[4] as num).toDouble()),
        ],
        firstShot: _d(j['firstShot']), pellets: (j['pellets'] as num?)?.toInt() ?? 1, runSpeed: _d(j['runSpeed']),
        altFire: '${j['altFire'] ?? ''}', feature: '${j['feature'] ?? ''}', killfeed: '${j['killfeed'] ?? ''}', shopImage: '${j['shopImage'] ?? ''}',
        shopCategory: '${j['shopCategory'] ?? ''}', adsZoom: _d(j['adsZoom']), adsFireRate: _d(j['adsFireRate']), adsRunSpeed: _d(j['adsRunSpeed']),
        adsBurst: (j['adsBurst'] as num?)?.toInt() ?? 0, adsFirstShot: _d(j['adsFirstShot']), altBurst: (j['altBurst'] as num?)?.toInt() ?? 0,
        randomSkin: _three(j['randomSkin']), defaultSkin: _three(j['defaultSkin']),
      );
}

List<String> _three(dynamic v) => v is List && v.length == 3 ? [for (final x in v) '$x'] : const ['', '', ''];

List<String> _skinIds(Map? sk) {
  if (sk == null) return const ['', '', ''];
  String first(String k) => '${((sk[k] as List?) ?? const []).whereType<Map>().firstOrNull?['uuid'] ?? ''}'.toLowerCase();
  return ['${sk['uuid'] ?? ''}'.toLowerCase(), first('levels'), first('chromas')];
}

double _d(dynamic v) => v is num ? v.toDouble() : 0;

int _hex(String s) {
  // valorant-api gives RRGGBBAA; Flutter wants AARRGGBB.
  final v = int.tryParse(s, radix: 16) ?? 0;
  if (s.length == 8) return ((v & 0xFF) << 24) | (v >> 8);
  return 0xFF000000 | v;
}

class DiscoverData extends ChangeNotifier {
  DiscoverData._();
  static final DiscoverData instance = DiscoverData._();
  static const _base = 'https://valorant-api.com/v1';

  List<AgentInfo> agents = [];
  /// Every map Riot has, game modes included (Skirmish, Team Deathmatch, The Range…), for match art.
  List<MapInfo> allMaps = [];
  List<MapInfo> maps = [];
  List<WeaponStats> weapons = [];
  String error = '';
  final Set<String> _loading = {};

  Future<File> _file(String k) async => File('${(await getApplicationSupportDirectory()).path}/discover_v1_$k.json');

  Future<List?> _cached(String k, String path, List Function(List data) trim) async {
    // The web app has no files: it reads valorant-api each time (the browser caches it).
    File? f;
    try {
      if (!kIsWeb) f = await _file(k);
    } catch (_) {}
    List? old;
    try {
      if (f != null && await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map;
        old = j['data'] as List?;
        final t = DateTime.tryParse('${j['time']}');
        if (t != null && DateTime.now().difference(t) < const Duration(hours: 24)) return old;
      }
    } catch (_) {}
    try {
      final r = await http.get(Uri.parse('$_base/$path')).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
      final data = trim((jsonDecode(utf8.decode(r.bodyBytes)) as Map)['data'] as List);
      await f?.writeAsString(jsonEncode({'time': DateTime.now().toIso8601String(), 'data': data}));
      return data;
    } catch (e) {
      error = 'Could not load game data: $e';
      return old;
    }
  }

  Future<void> ensureAgents() async {
    if (agents.isNotEmpty || !_loading.add('agents')) return;
    final data = await _cached('agents', 'agents?isPlayableCharacter=true', (d) => [
          for (final x in d.whereType<Map>())
            AgentInfo(
              id: '${x['uuid']}'.toLowerCase(),
              name: '${x['displayName'] ?? ''}',
              role: '${(x['role'] as Map?)?['displayName'] ?? ''}',
              roleIcon: '${(x['role'] as Map?)?['displayIcon'] ?? ''}',
              description: '${x['description'] ?? ''}',
              icon: '${x['displayIcon'] ?? ''}',
              portrait: '${x['fullPortrait'] ?? x['bustPortrait'] ?? ''}',
              background: '${x['background'] ?? ''}',
              colors: [for (final c in (x['backgroundGradientColors'] as List? ?? const [])) _hex('$c')],
              abilities: [
                for (final a in (x['abilities'] as List? ?? const []).whereType<Map>())
                  Ability('${a['slot'] ?? ''}', '${a['displayName'] ?? ''}', '${a['description'] ?? ''}', '${a['displayIcon'] ?? ''}'),
              ],
            ).toJson(),
        ]);
    agents = [for (final j in (data ?? const []).whereType<Map>()) AgentInfo.fromJson(j)]..sort((a, b) => a.name.compareTo(b.name));
    _loading.remove('agents');
    notifyListeners();
  }

  /// The map a match was played on (matches name it by its game path).
  MapInfo? mapByUrl(String url) {
    for (final m in allMaps.isEmpty ? maps : allMaps) {
      if (m.url.isNotEmpty && m.url.toLowerCase() == url.toLowerCase()) return m;
    }
    return null;
  }

  Future<void> ensureMaps() async {
    if (maps.isNotEmpty || !_loading.add('maps')) return;
    // 19.1.1: fresh map data, so callouts sit on the right spots.
    final data = await _cached('maps_v4', 'maps', (d) => [
          for (final x in d.whereType<Map>())
              () {
                final xm = _d(x['xMultiplier']), ym = _d(x['yMultiplier']), xs = _d(x['xScalarToAdd']), ys = _d(x['yScalarToAdd']);
                return MapInfo(
                  id: '${x['uuid']}'.toLowerCase(),
                  name: '${x['displayName'] ?? ''}',
                  // Game-mode maps (Skirmish, Team Deathmatch…) may lack a splash: use their other art.
                  splash: '${x['splash'] ?? x['stylizedBackgroundImage'] ?? x['premierBackgroundImage'] ?? x['listViewIconTall'] ?? x['listViewIcon'] ?? ''}',
                  minimap: '${x['displayIcon'] ?? ''}',
                  listImage: '${x['listViewIconTall'] ?? x['listViewIcon'] ?? x['splash'] ?? x['stylizedBackgroundImage'] ?? ''}',
                  coordinates: '${x['coordinates'] ?? ''}',
                  sites: '${x['tacticalDescription'] ?? ''}',
                  url: '${x['mapUrl'] ?? ''}',
                  xm: xm, ym: ym, xs: xs, ys: ys,
                  callouts: [
                    for (final c in (x['callouts'] as List? ?? const []).whereType<Map>())
                      // Game coordinates to minimap position (valorant-api's documented formula).
                      Callout('${c['regionName'] ?? ''}', '${c['superRegionName'] ?? ''}',
                          (_d((c['location'] as Map?)?['y']) * xm + xs).clamp(0, 1).toDouble(),
                          (_d((c['location'] as Map?)?['x']) * ym + ys).clamp(0, 1).toDouble()),
                  ],
                ).toJson();
              }(),
        ]);
    allMaps = [for (final j in (data ?? const []).whereType<Map>()) MapInfo.fromJson(j)]..sort((a, b) => a.name.compareTo(b.name));
    // Discover and the map tools: the real maps, with callouts and a minimap.
    maps = [for (final m in allMaps) if (m.callouts.isNotEmpty && m.minimap.isNotEmpty) m];
    _loading.remove('maps');
    notifyListeners();
  }

  Future<void> ensureWeapons() async {
    if (weapons.isNotEmpty || !_loading.add('weapons')) return;
    final data = await _cached('weapons_v3', 'weapons', (d) => [
          for (final x in d.whereType<Map>())
            () {
              final st = (x['weaponStats'] as Map?) ?? const {};
              final shop = (x['shopData'] as Map?) ?? const {};
              final skins = ((x['skins'] as List?) ?? const []).whereType<Map>();
              final rnd = skins.where((k) => '${k['assetPath'] ?? ''}'.contains('/Random/') || '${k['displayName']}' == 'Random Favorite Skin').firstOrNull;
              final std = skins.where((k) => '${k['uuid']}'.toLowerCase() == '${x['defaultSkinUuid'] ?? ''}'.toLowerCase()).firstOrNull;
              return WeaponStats(
                randomSkin: _skinIds(rnd),
                defaultSkin: _skinIds(std),
                id: '${x['uuid']}'.toLowerCase(),
                name: '${x['displayName'] ?? ''}',
                category: '${x['category'] ?? ''}'.split('::').last,
                cost: (shop['cost'] as num?)?.toInt() ?? 0,
                icon: '${x['displayIcon'] ?? ''}',
                fireRate: _d(st['fireRate']),
                magazine: (st['magazineSize'] as num?)?.toInt() ?? 0,
                reload: _d(st['reloadTimeSeconds']),
                equip: _d(st['equipTimeSeconds']),
                penetration: '${st['wallPenetration'] ?? ''}'.split('::').last,
                firstShot: _d(st['firstBulletAccuracy']),
                pellets: (st['shotgunPelletCount'] as num?)?.toInt() ?? 1,
                runSpeed: _d(st['runSpeedMultiplier']),
                altFire: '${st['altFireType'] ?? ''}'.split('::').last,
                feature: '${st['feature'] ?? ''}'.split('::').last,
                killfeed: '${x['killStreamIcon'] ?? ''}',
                shopImage: '${shop['newImage'] ?? ''}',
                shopCategory: '${shop['categoryText'] ?? ''}',
                adsZoom: _d((st['adsStats'] as Map?)?['zoomMultiplier']),
                adsFireRate: _d((st['adsStats'] as Map?)?['fireRate']),
                adsRunSpeed: _d((st['adsStats'] as Map?)?['runSpeedMultiplier']),
                adsBurst: ((st['adsStats'] as Map?)?['burstCount'] as num?)?.toInt() ?? 0,
                adsFirstShot: _d((st['adsStats'] as Map?)?['firstBulletAccuracy']),
                altBurst: ((st['altShotgunStats'] as Map?)?['shotgunPelletCount'] as num?)?.toInt() ?? ((st['airBurstStats'] as Map?)?['shotgunPelletCount'] as num?)?.toInt() ?? 0,
                ranges: [
                  for (final r in (st['damageRanges'] as List? ?? const []).whereType<Map>())
                    DamageRange(_d(r['rangeStartMeters']), _d(r['rangeEndMeters']), _d(r['headDamage']), _d(r['bodyDamage']), _d(r['legDamage'])),
                ],
              ).toJson();
            }(),
        ]);
    weapons = [for (final j in (data ?? const []).whereType<Map>()) WeaponStats.fromJson(j)];
    _loading.remove('weapons');
    notifyListeners();
  }

  AgentInfo? agent(String id) {
    final k = id.replaceFirst('agents:', '').toLowerCase();
    for (final a in agents) {
      if (a.id == k) return a;
    }
    return null;
  }

  WeaponStats? weapon(String name) {
    for (final w in weapons) {
      if (w.name.toLowerCase() == name.toLowerCase()) return w;
    }
    return null;
  }

  /// Spotlight: the same agent for everyone on a given UTC day.
  AgentInfo? agentOfTheDay([DateTime? when]) {
    if (agents.isEmpty) return null;
    final d = (when ?? DateTime.now()).toUtc();
    final day = DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;
    // A fixed shuffle so neighbouring days don't follow the alphabet.
    final seed = (day * 2654435761) & 0x7fffffff;
    return agents[seed % agents.length];
  }
}
