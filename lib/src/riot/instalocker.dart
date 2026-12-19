// Instalocker (5.0): when agent select starts, VALOWISH picks your agent for
// that map (or your default agent) and locks it, after the delay you chose.
// A risky feature: it only runs when "Disable risky features" is off.
import 'dart:convert';

import '../data/store_prefs.dart';
import 'live_match.dart';
import 'party.dart';
import 'riot_client.dart';

/// The five agents every account has.
const kFreeAgents = {
  'add6443a-41bd-e414-f6ad-e58d267f4e95', // Jett
  'eb93336a-449b-9c1b-0a54-a891f7921d69', // Phoenix
  '569fdd95-4d10-43ab-ca70-79becc718b46', // Sage
  '320b2a48-4d9b-a075-30f1-1f93a9b638fa', // Sova
  '9f0d8ba9-4140-b941-57d3-a7ad57c6b417', // Brimstone
};

class Instalocker {
  static final Set<String> _done = {};

  /// Agent queues per map: map → agents in order ("Chamber, then Iso…").
  static Map<String, List<String>> perMap() {
    try {
      final m = jsonDecode(StorePrefs.instance.get<String>('insta.maps'));
      return {for (final e in (m as Map).entries) '${e.key}': split('${e.value}')};
    } catch (_) {
      return {};
    }
  }

  static List<String> split(String v) => [for (final x in v.split(',')) if (x.trim().isNotEmpty) x.trim().toLowerCase()];

  /// Your default queue, for maps without their own.
  static List<String> get defaults => split(StorePrefs.instance.get<String>('insta.agent'));

  static Future<void> setDefaults(List<String> agents) => StorePrefs.instance.put('insta.agent', agents.join(','));

  static Future<void> setMap(String map, List<String> agents) async {
    final m = {for (final e in perMap().entries) e.key: e.value.join(',')};
    if (agents.isEmpty) {
      m.remove(map);
    } else {
      m[map] = agents.join(',');
    }
    await StorePrefs.instance.put('insta.maps', jsonEncode(m));
  }

  static bool get active => StorePrefs.instance.on('insta.on') && !StorePrefs.instance.on('risky.off');

  /// Runs once per agent select: the first agent of your queue that a
  /// teammate hasn't locked (or that Riot accepts). Returns the agent, or null.
  static Future<String?> run(RiotClient c, RiotAccount a, String matchId) async {
    if (!active || _done.contains(matchId)) return null;
    _done.add(matchId);
    final m = await c.pregameMatch(a, matchId);
    final queue = perMap()[m?.map ?? ''] ?? defaults;
    if (queue.isEmpty) return null;
    final delay = StorePrefs.instance.get<int>('insta.delay');
    if (delay > 0) await Future<void>.delayed(Duration(milliseconds: delay));
    final api = PartyApi(c);
    for (final agent in queue) {
      // Taken: a teammate already locked them.
      final now = await c.pregameMatch(a, matchId).catchError((_) => m);
      final taken = (now ?? m)?.players.any((p) => p.puuid != a.puuid && p.locked && p.agent.toLowerCase() == agent) ?? false;
      if (taken) continue;
      try {
        await api.selectAgent(a, matchId, agent);
        if (StorePrefs.instance.on('insta.lock')) await api.lockAgent(a, matchId, agent);
        return agent;
      } catch (_) {
        // Riot refused (taken a moment ago, not owned…): try the next one.
      }
    }
    return null;
  }
}
