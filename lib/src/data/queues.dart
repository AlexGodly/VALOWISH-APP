// Every VALORANT queue with its in-game name and its group in the play menu
// (Core, Limited time, Warm up, Arcade, Custom). Names come from Riot's game
// files (valorant-api.com) so new modes show up by themselves.
import 'dart:convert';

import 'package:http/http.dart' as http;

class Queues {
  Queues._();
  static final Queues instance = Queues._();

  final Map<String, String> _names = {
    'competitive': 'Competitive', 'unrated': 'Unrated', 'swiftplay': 'Swiftplay', 'premier': 'Premier', 'deathmatch': 'Deathmatch',
    'hurm': 'Team Deathmatch', 'spikerush': 'Spike Rush', 'ggteam': 'Escalation', 'onefa': 'Replication', 'snowball': 'Snowball Fight',
    'abilitydraftarena': 'Gauntlet: Glitched', 'valaram': 'All Random One Site', 'aros_replication': 'All Random One Site: Replication',
    'dodgeball': 'Knockout', 'fortcollins': 'Retake', 'newmap': 'Summit', 'skirmish2v2': 'Skirmish: 2v2',
    'skirmishascension1v1': 'Skirmish: Ascension 1v1', 'skirmishascension2v2': 'Skirmish: Ascension 2v2', 'custom': 'Custom Game',
  };
  /// Each queue's icon and banner (valorant-api, 8.2).
  final Map<String, String> _icons = {}, _banners = {}, _about = {};

  String icon(String id) =>
      _icons[id] ?? _icons[id.replaceFirst('console_', '')] ?? (Queues.core.contains(id.replaceFirst('console_', '')) || id.replaceFirst('console_', '') == 'custom' || id.isEmpty ? kStandardIcon : '');

  static const kStandardIcon = 'https://media.valorant-api.com/gamemodes/96bd3920-4f36-d026-2b28-c683eb0bcac5/displayicon.png';
  /// Custom games use the Standard mode's banner (Riot gives them none).
  String banner(String id) =>
      _banners[id] ?? _banners[id.replaceFirst('console_', '')] ?? (id.replaceFirst('console_', '') == 'custom' || id.isEmpty ? (_banners['unrated'] ?? _banners['competitive'] ?? '') : '');
  String about(String id) =>
      _about[id] ?? _about[id.replaceFirst('console_', '')] ?? (id.replaceFirst('console_', '') == 'custom' || id.isEmpty ? 'Your own lobby: pick the map, mode and teams, with friends or alone.' : '');

  Future<void>? _load;
  Future<void> ensure() => _load ??= _fetch();

  Future<void> _fetch() async {
    try {
      final r = await http.get(Uri.parse('https://valorant-api.com/v1/gamemodes/queues')).timeout(const Duration(seconds: 15));
      for (final q in ((jsonDecode(r.body) as Map)['data'] as List? ?? const []).whereType<Map>()) {
        final id = '${q['queueId'] ?? ''}';
        final n = '${q['dropdownText'] ?? q['displayName'] ?? ''}';
        if (id.isNotEmpty && n.isNotEmpty) _names[id] = n;
        if (id.isEmpty) continue;
        if ('${q['displayIcon'] ?? ''}'.startsWith('http')) _icons[id] = '${q['displayIcon']}';
        if ('${q['listViewIconTall'] ?? ''}'.startsWith('http')) _banners[id] = '${q['listViewIconTall']}';
        if ('${q['description'] ?? ''}'.isNotEmpty && q['description'] != null) _about[id] = '${q['description']}';
      }
    } catch (_) {}
    // Modes whose queue has no icon borrow their game mode's icon.
    try {
      final r = await http.get(Uri.parse('https://valorant-api.com/v1/gamemodes')).timeout(const Duration(seconds: 15));
      final modes = ((jsonDecode(r.body) as Map)['data'] as List? ?? const []).whereType<Map>().toList();
      // Unrated, Competitive and Premier are the Standard mode in the game files.
      final standard = modes.where((m) => '${m['displayName']}' == 'Standard').firstOrNull;
      if (standard != null && '${standard['displayIcon'] ?? ''}'.startsWith('http')) {
        for (final q in const ['unrated', 'competitive', 'premier', 'swiftplay']) {
          _icons.putIfAbsent(q, () => '${standard['displayIcon']}');
        }
      }
      for (final e in _names.entries) {
        if (_icons.containsKey(e.key)) continue;
        final m = modes.where((m) => '${m['displayName']}'.toLowerCase() == e.value.toLowerCase() || e.value.toLowerCase().startsWith('${m['displayName']}'.toLowerCase())).firstOrNull;
        if (m != null && '${m['displayIcon'] ?? ''}'.startsWith('http')) _icons[e.key] = '${m['displayIcon']}';
      }
    } catch (_) {}
  }

  String name(String id) {
    if (id.isEmpty) return 'Custom Game';
    final n = _names[id] ?? _names[id.replaceFirst('console_', '')];
    if (n != null) return n;
    return id.replaceAll('_', ' ').split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
  }

  static const core = ['unrated', 'competitive', 'swiftplay', 'premier'];
  static const warmUp = ['skirmish2v2', 'skirmishascension1v1', 'skirmishascension2v2', 'deathmatch', 'newmap'];
  static const arcade = ['hurm', 'spikerush', 'ggteam', 'onefa', 'snowball', 'dodgeball', 'fortcollins', 'valaram', 'aros_replication'];

  /// The play-menu group of a queue, like the game.
  String group(String id) {
    final q = id.replaceFirst('console_', '');
    if (core.contains(q)) return 'CORE';
    if (warmUp.contains(q)) return 'WARM UP';
    if (arcade.contains(q)) return 'ARCADE';
    if (q == 'custom' || q.isEmpty) return 'CUSTOM';
    return 'LIMITED TIME';
  }
}
