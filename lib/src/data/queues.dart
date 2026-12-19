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
  bool _loading = false;

  Future<void> ensure() async {
    if (_loading) return;
    _loading = true;
    try {
      final r = await http.get(Uri.parse('https://valorant-api.com/v1/gamemodes/queues')).timeout(const Duration(seconds: 15));
      for (final q in ((jsonDecode(r.body) as Map)['data'] as List? ?? const []).whereType<Map>()) {
        final id = '${q['queueId'] ?? ''}';
        final n = '${q['dropdownText'] ?? q['displayName'] ?? ''}';
        if (id.isNotEmpty && n.isNotEmpty) _names[id] = n;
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
