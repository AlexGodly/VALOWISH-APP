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

  static Map<String, String> perMap() {
    try {
      final m = jsonDecode(StorePrefs.instance.get<String>('insta.maps'));
      return {for (final e in (m as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return {};
    }
  }

  static Future<void> setMap(String map, String agent) async {
    final m = perMap();
    if (agent.isEmpty) {
      m.remove(map);
    } else {
      m[map] = agent;
    }
    await StorePrefs.instance.put('insta.maps', jsonEncode(m));
  }

  static bool get active => StorePrefs.instance.on('insta.on') && !StorePrefs.instance.on('risky.off');

  /// Runs once per agent select. Returns what it did, or null.
  static Future<String?> run(RiotClient c, RiotAccount a, String matchId) async {
    if (!active || _done.contains(matchId)) return null;
    _done.add(matchId);
    final m = await c.pregameMatch(a, matchId);
    final agent = perMap()[m?.map ?? ''] ?? StorePrefs.instance.get<String>('insta.agent');
    if (agent.isEmpty) return null;
    final delay = StorePrefs.instance.get<int>('insta.delay');
    if (delay > 0) await Future<void>.delayed(Duration(milliseconds: delay));
    final api = PartyApi(c);
    await api.selectAgent(a, matchId, agent);
    if (StorePrefs.instance.on('insta.lock')) await api.lockAgent(a, matchId, agent);
    return agent;
  }
}
