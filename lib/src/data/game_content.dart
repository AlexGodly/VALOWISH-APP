import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// A name and picture for something in the game (agent, map, reward, rank…).
class Named {
  const Named(this.name, [this.icon = '', this.extra = '']);
  final String name, icon, extra;
}

class RankTier {
  const RankTier(this.tier, this.name, this.icon, this.color);
  final int tier;
  final String name, icon;
  final int color;
}

class ContractLevel {
  const ContractLevel(this.type, this.uuid, this.amount, this.xp, this.epilogue, this.free, {this.chapter = 0});
  final String type, uuid;
  final int amount, xp;
  final bool epilogue, free;
  /// Index of the chapter this reward belongs to (0-based).
  final int chapter;
}

class ContractDef {
  const ContractDef(this.uuid, this.name, this.relationType, this.relationUuid, this.levels, {this.free = const []});
  final String uuid, name, relationType, relationUuid;
  /// Premium track, level by level.
  final List<ContractLevel> levels;
  /// Free track rewards, each tagged with its chapter.
  final List<ContractLevel> free;
  int get chapters => levels.isEmpty ? 0 : levels.map((l) => l.chapter).reduce((a, b) => a > b ? a : b) + 1;
}

class MissionDef {
  const MissionDef(this.uuid, this.title, this.type, this.xp, this.target, {this.activation, this.expiration});
  final String uuid, title, type;
  final int xp, target;
  /// When the mission unlocks and ends (weekly missions belong to a week).
  final DateTime? activation, expiration;
  bool get weekly => type.contains('Weekly');
}

/// Game data from valorant-api.com (unofficial, public), cached on the device for 18 hours.
class GameContent extends ChangeNotifier {
  static const _base = 'https://valorant-api.com/v1';
  final Map<String, Map<String, Named>> _named = {};
  List<RankTier> ranks = [];
  List<ContractDef> contracts = [];
  Map<String, MissionDef> missions = {};
  final Set<String> _loading = {};
  final Map<String, DateTime> _tried = {};

  /// 42.1: whether to load [k] now. When it couldn't be read, it waits a minute
  /// before the next try instead of asking again at once.
  bool _start(String k) {
    final t = _tried[k];
    if (_loading.contains(k) || (t != null && DateTime.now().difference(t) < const Duration(minutes: 1))) return false;
    _tried[k] = DateTime.now();
    return _loading.add(k);
  }

  Future<File> _file(String k) async => File('${(await getApplicationSupportDirectory()).path}/content_v1_$k.json');

  Future<dynamic> _cached(String k, String path, dynamic Function(dynamic data) trim) async {
    // The web app has no files: it reads valorant-api each time (the browser caches it).
    File? f;
    try {
      if (!kIsWeb) f = await _file(k);
    } catch (_) {}
    try {
      if (f != null && await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map;
        final t = DateTime.tryParse('${j['time']}');
        if (t != null && DateTime.now().difference(t) < const Duration(hours: 18)) return j['data'];
      }
    } catch (_) {}
    try {
      final r = await http.get(Uri.parse('$_base/$path')).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
      final data = trim((jsonDecode(utf8.decode(r.bodyBytes)) as Map)['data']);
      await f?.writeAsString(jsonEncode({'time': DateTime.now().toIso8601String(), 'data': data}));
      return data;
    } catch (e) {
      debugPrint('Game content $k: $e');
      if (f != null && await f.exists()) return (jsonDecode(await f.readAsString()) as Map)['data'];
      return null;
    }
  }

  Future<void> _named2(String k, String path, Map<String, List<String>> Function(Map x) entries, {String? cacheKey}) async {
    if (_named.containsKey(k) || !_loading.add(k)) return;
    final data = await _cached(cacheKey ?? k, path, (d) {
      final out = <String, List<String>>{};
      for (final x in (d as List).whereType<Map>()) {
        out.addAll(entries(x));
      }
      return out;
    });
    _named[k] = {
      if (data is Map)
        for (final e in data.entries)
          '${e.key}'.toLowerCase(): Named('${(e.value as List)[0]}', '${(e.value as List).length > 1 ? (e.value as List)[1] : ''}', '${(e.value as List).length > 2 ? (e.value as List)[2] : ''}'),
    };
    _loading.remove(k);
    notifyListeners();
  }

  Named? named(String kind, String id) => _named[kind]?[id.toLowerCase()];

  /// Every agent: uuid → name (once the agents are loaded).
  Map<String, String> get agentNames => {for (final e in (_named['agents'] ?? const <String, Named>{}).entries) e.key: e.value.name};

  Future<void> ensureMatchData() => Future.wait([
        ensureRanks(),
        _named2('maps', 'maps', (x) => {'${x['mapUrl']}': ['${x['displayName']}', '${x['listViewIcon'] ?? x['listViewIconTall'] ?? x['splash'] ?? ''}', '${x['splash'] ?? x['stylizedBackgroundImage'] ?? x['premierBackgroundImage'] ?? x['listViewIconTall'] ?? x['listViewIcon'] ?? ''}']}, cacheKey: 'maps_art2'),
        _named2('agents', 'agents?isPlayableCharacter=true', (x) => {'${x['uuid']}': ['${x['displayName']}', '${x['displayIconSmall'] ?? x['displayIcon'] ?? ''}']}),
      ]);

  Future<void> ensureRanks() async {
    if (ranks.isNotEmpty || !_start('ranks')) return;
    final data = await _cached('ranks', 'competitivetiers', (d) {
      final last = (d as List).last as Map;
      return [
        for (final t in (last['tiers'] as List).whereType<Map>())
          {'tier': t['tier'], 'name': '${t['tierName']}', 'icon': '${t['largeIcon'] ?? t['smallIcon'] ?? ''}', 'color': '${t['color'] ?? 'ffffffff'}'}
      ];
    });
    ranks = [
      if (data is List)
        for (final t in data.whereType<Map>())
          RankTier((t['tier'] as num).toInt(), '${t['name']}', '${t['icon']}', _color('${t['color']}'))
    ];
    _loading.remove('ranks');
    notifyListeners();
  }

  static int _color(String hex) {
    final h = hex.length >= 6 ? hex.substring(0, 6) : 'ffffff';
    return 0xFF000000 | (int.tryParse(h, radix: 16) ?? 0xFFFFFF);
  }

  RankTier? rank(int tier) {
    for (final r in ranks) {
      if (r.tier == tier) return r;
    }
    return null;
  }

  Future<void> ensureBattlePassData() => Future.wait([
        _ensureContracts(),
        _ensureMissions(),
        _named2('buddies', 'buddies', (x) => {for (final l in (x['levels'] as List? ?? const []).whereType<Map>()) '${l['uuid']}': ['${x['displayName']}', '${x['displayIcon'] ?? ''}', 'Gun Buddy']}),
        _named2('cards', 'playercards', (x) => {'${x['uuid']}': ['${x['displayName']}', '${x['smallArt'] ?? x['displayIcon'] ?? ''}', 'Player Card']}),
        _named2('sprays', 'sprays', (x) => {'${x['uuid']}': ['${x['displayName']}', '${x['displayIcon'] ?? ''}', 'Spray']}),
        _named2('titles', 'playertitles', (x) => {'${x['uuid']}': ['${x['titleText'] ?? x['displayName'] ?? 'Title'}', '', 'Player Title']}),
        _named2('currencies', 'currencies', (x) => {'${x['uuid']}': ['${x['displayName']}', '${x['displayIcon'] ?? ''}', 'Currency']}),
        _named2('agents', 'agents?isPlayableCharacter=true', (x) => {'${x['uuid']}': ['${x['displayName']}', '${x['displayIconSmall'] ?? x['displayIcon'] ?? ''}']}),
      ]);

  /// Every battle pass and event pass (for labels, filters and Discover).
  Future<void> ensurePasses() => Future.wait([
        _ensureContracts(),
        _ensureStarts(),
        _named2('agents', 'agents?isPlayableCharacter=true', (x) => {'${x['uuid']}': ['${x['displayName']}', '${x['displayIconSmall'] ?? x['displayIcon'] ?? ''}']}),
      ]);

  /// When each act and event started (uuid → ISO date): passes sort newest first (8.0).
  Map<String, String> starts = {};
  Future<void> _ensureStarts() async {
    if (starts.isNotEmpty || !_start('starts')) return;
    try {
      final out = <String, String>{};
      for (final path in const ['seasons', 'events']) {
        final d = await _cached('starts_$path', path, (d) => [for (final x in (d as List).whereType<Map>()) [x['uuid'], x['startTime']]]);
        if (d is List) {
          for (final x in d.whereType<List>()) {
            out['${x[0]}'.toLowerCase()] = '${x[1] ?? ''}';
          }
        }
      }
      starts = out;
    } catch (_) {}
    _loading.remove('starts');
  }

  /// Battle and event passes, the latest first.
  List<ContractDef> passesNewestFirst(List<ContractDef> passes) {
    final l = [...passes];
    final idx = {for (final (i, p) in passes.indexed) p.uuid: i};
    l.sort((a, b) {
      final sa = starts[a.relationUuid.toLowerCase()] ?? '', sb = starts[b.relationUuid.toLowerCase()] ?? '';
      if (sa.isNotEmpty && sb.isNotEmpty && sa != sb) return sb.compareTo(sa);
      return (idx[b.uuid] ?? 0) - (idx[a.uuid] ?? 0);
    });
    return l;
  }

  Future<void> _ensureContracts() async {
    if (contracts.isNotEmpty || !_start('contracts')) return;
    final data = await _cached('contracts_v2', 'contracts', (d) => [
          for (final c in (d as List).whereType<Map>())
            {
              'uuid': c['uuid'],
              'name': '${c['displayName']}',
              'rt': '${(c['content'] as Map?)?['relationType'] ?? ''}',
              'ru': '${(c['content'] as Map?)?['relationUuid'] ?? ''}',
              'levels': [
                for (final (i, ch) in ((c['content'] as Map?)?['chapters'] as List? ?? const []).whereType<Map>().indexed) ...[
                  for (final l in (ch['levels'] as List? ?? const []).whereType<Map>())
                    [
                      '${(l['reward'] as Map?)?['type'] ?? ''}',
                      '${(l['reward'] as Map?)?['uuid'] ?? ''}',
                      (l['reward'] as Map?)?['amount'] ?? 1,
                      l['xp'] ?? 0,
                      ch['isEpilogue'] == true,
                      false,
                      i,
                    ],
                ],
              ],
              'free': [
                for (final (i, ch) in ((c['content'] as Map?)?['chapters'] as List? ?? const []).whereType<Map>().indexed) ...[
                  for (final r in (ch['freeRewards'] as List? ?? const []).whereType<Map>())
                    ['${r['type'] ?? ''}', '${r['uuid'] ?? ''}', r['amount'] ?? 1, 0, ch['isEpilogue'] == true, true, i],
                ],
              ],
            }
        ]);
    ContractLevel lv(List l) => ContractLevel('${l[0]}', '${l[1]}', (l[2] as num?)?.toInt() ?? 1, (l[3] as num?)?.toInt() ?? 0, l[4] == true, l[5] == true,
        chapter: l.length > 6 ? (l[6] as num?)?.toInt() ?? 0 : 0);
    contracts = [
      if (data is List)
        for (final c in data.whereType<Map>())
          ContractDef('${c['uuid']}', '${c['name']}', '${c['rt']}', '${c['ru']}', [
            for (final l in (c['levels'] as List).whereType<List>()) lv(l),
          ], free: [
            for (final l in (c['free'] as List? ?? const []).whereType<List>()) lv(l),
          ]),
    ];
    _loading.remove('contracts');
    notifyListeners();
  }

  Future<void> _ensureMissions() async {
    if (missions.isNotEmpty || !_start('missions')) return;
    final data = await _cached('missions_v2', 'missions', (d) => [
          for (final m in (d as List).whereType<Map>())
            ['${m['uuid']}', '${m['title'] ?? m['displayName'] ?? 'Mission'}', '${m['type'] ?? ''}', m['xpGrant'] ?? 0, m['progressToComplete'] ?? 0,
              '${m['activationDate'] ?? ''}', '${m['expirationDate'] ?? ''}']
        ]);
    missions = {
      if (data is List)
        for (final m in data.whereType<List>())
          '${m[0]}'.toLowerCase(): MissionDef('${m[0]}', '${m[1]}', '${m[2]}', (m[3] as num?)?.toInt() ?? 0, (m[4] as num?)?.toInt() ?? 0,
              activation: m.length > 5 ? DateTime.tryParse('${m[5]}') : null, expiration: m.length > 6 ? DateTime.tryParse('${m[6]}') : null),
    };
    _loading.remove('missions');
    notifyListeners();
  }

  ContractDef? contractForAct(String actId) {
    for (final c in contracts) {
      if (c.relationType == 'Season' && c.relationUuid.toLowerCase() == actId.toLowerCase()) return c;
    }
    return null;
  }

  ContractDef? contract(String id) {
    for (final c in contracts) {
      if (c.uuid.toLowerCase() == id.toLowerCase()) return c;
    }
    return null;
  }

  /// Name, picture and kind of a contract reward.
  Named reward(String type, String uuid, {String Function(String levelId)? skinName, String Function(String levelId)? skinIcon}) {
    switch (type) {
      case 'EquippableSkinLevel':
        return Named(skinName?.call(uuid) ?? 'Weapon skin', skinIcon?.call(uuid) ?? '', 'Weapon Skin');
      case 'EquippableCharmLevel':
        return named('buddies', uuid) ?? const Named('Gun Buddy', '', 'Gun Buddy');
      case 'PlayerCard':
        return named('cards', uuid) ?? const Named('Player Card', '', 'Player Card');
      case 'Spray':
        return named('sprays', uuid) ?? const Named('Spray', '', 'Spray');
      case 'Title':
        return named('titles', uuid) ?? const Named('Player Title', '', 'Player Title');
      case 'Currency':
        return named('currencies', uuid) ?? const Named('Currency', '', 'Currency');
      case 'Character':
        final a = named('agents', uuid);
        return Named(a?.name ?? 'Agent', a?.icon ?? '', 'Agent');
    }
    return Named(type.isEmpty ? 'Reward' : type, '', 'Reward');
  }
}
