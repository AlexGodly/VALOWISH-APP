// Your VALORANT party from the phone (4.0): members, queue, privacy, party
// code and invites, and queue / ready controls. Riot's party service, with
// your Riot login. Actions that drive the game client are "risky features"
// and can be turned off in Settings.
import 'riot_client.dart';

class PartyMember {
  PartyMember({required this.puuid, required this.owner, required this.ready, required this.tier, required this.level, required this.card, required this.ping, required this.incognito});
  final String puuid, card;
  final bool owner, ready, incognito;
  final int tier, level, ping;
  String name = '', tag = '';
}

class Party {
  Party({required this.id, required this.state, required this.open, required this.queue, required this.inviteCode, required this.queueSince, required this.members,
      required this.eligibleQueues, required this.raw});
  final String id, state, queue, inviteCode;
  final bool open;
  final DateTime? queueSince;
  final List<PartyMember> members;
  final List<String> eligibleQueues;
  final Map raw;
  bool get matchmaking => state.toUpperCase() == 'MATCHMAKING';
  bool get custom => queue.toLowerCase() == 'custom' || raw['CustomGameData'] != null && (raw['CustomGameData'] as Map?)?['Settings'] != null && state.toUpperCase() == 'CUSTOM_GAME_SETUP';
}

class PartyApi {
  PartyApi(this.c);
  final RiotClient c;
  String _p(RiotAccount a) => '${c.glz(a)}/parties/v1';

  /// Your current party (null when VALORANT isn't open, so you have no party).
  Future<Party?> current(RiotAccount a) async {
    final me = await c.getOrNull(a, '${_p(a)}/players/${a.puuid}', 'your party');
    if (me is! Map) return null;
    final id = '${me['CurrentPartyID'] ?? ''}';
    if (id.isEmpty) return null;
    final j = await c.getJson(a, '${_p(a)}/parties/$id', 'your party') as Map;
    final members = [
      for (final m in (j['Members'] as List? ?? const []).whereType<Map>())
        PartyMember(
          puuid: '${m['Subject']}',
          owner: m['IsOwner'] == true,
          ready: m['IsReady'] == true,
          tier: (m['CompetitiveTier'] as num?)?.toInt() ?? 0,
          level: ((m['PlayerIdentity'] as Map?)?['AccountLevel'] as num?)?.toInt() ?? 0,
          card: '${(m['PlayerIdentity'] as Map?)?['PlayerCardID'] ?? ''}',
          incognito: (m['PlayerIdentity'] as Map?)?['Incognito'] == true,
          ping: _bestPing(m['Pings']),
        ),
    ];
    final mm = (j['MatchmakingData'] as Map?) ?? const {};
    return Party(
      id: id,
      state: '${j['State'] ?? ''}',
      open: '${j['Accessibility'] ?? ''}'.toUpperCase() == 'OPEN',
      queue: '${mm['QueueID'] ?? ''}',
      inviteCode: '${j['InviteCode'] ?? ''}',
      queueSince: DateTime.tryParse('${j['QueueEntryTime'] ?? ''}'),
      members: members,
      eligibleQueues: [for (final q in (j['EligibleQueues'] as List? ?? const [])) '$q'],
      raw: j,
    );
  }

  static int _bestPing(dynamic pings) {
    var best = 0;
    for (final p in (pings as List? ?? const []).whereType<Map>()) {
      final v = (p['Ping'] as num?)?.toInt() ?? 0;
      if (v > 0 && (best == 0 || v < best)) best = v;
    }
    return best;
  }

  Future<void> setReady(RiotAccount a, Party p, bool ready) => c.postJson(a, '${_p(a)}/parties/${p.id}/members/${a.puuid}/setReady', 'ready', {'ready': ready});
  Future<void> setQueue(RiotAccount a, Party p, String queue) => c.postJson(a, '${_p(a)}/parties/${p.id}/queue', 'the queue', {'queueID': queue});
  Future<void> setOpen(RiotAccount a, Party p, bool open) => c.postJson(a, '${_p(a)}/parties/${p.id}/accessibility', 'privacy', {'accessibility': open ? 'OPEN' : 'CLOSED'});
  Future<void> startQueue(RiotAccount a, Party p) => c.postJson(a, '${_p(a)}/parties/${p.id}/matchmaking/join', 'start queue');
  Future<void> stopQueue(RiotAccount a, Party p) => c.postJson(a, '${_p(a)}/parties/${p.id}/matchmaking/leave', 'leave queue');
  Future<void> leave(RiotAccount a, Party p) => c.postJson(a, '${_p(a)}/players/${a.puuid}/leaveparty/${p.id}', 'leave the party');
  Future<void> invite(RiotAccount a, Party p, String name, String tag) =>
      c.postJson(a, '${_p(a)}/parties/${p.id}/invites/name/${Uri.encodeComponent(name)}/tag/${Uri.encodeComponent(tag)}', 'the invite');
  /// Your servers in this party with your ping to each (best first), and the ones picked now.
  List<(String, int)> pods(Party p, String puuid) {
    for (final m in (p.raw['Members'] as List? ?? const []).whereType<Map>()) {
      if ('${m['Subject']}' != puuid) continue;
      final l = [
        for (final x in (m['Pings'] as List? ?? const []).whereType<Map>())
          if ('${x['GamePodID'] ?? ''}'.isNotEmpty) ('${x['GamePodID']}', (x['Ping'] as num?)?.toInt() ?? 0),
      ]..sort((a, b) => (a.$2 == 0 ? 9999 : a.$2) - (b.$2 == 0 ? 9999 : b.$2));
      return l;
    }
    return const [];
  }

  List<String> preferredPods(Party p) => [for (final x in (((p.raw['MatchmakingData'] as Map?)?['PreferredGamePods']) as List? ?? const [])) '$x'];

  /// Picks the servers to queue on (empty = all of them, the game's default).
  Future<void> setPods(RiotAccount a, Party p, List<String> pods) => c.postJson(a, '${_p(a)}/parties/${p.id}/preferredgamepods', 'the server', {'GamePodIDs': pods});

  /// "aresriot.aws-rclusterprod-euc1-1.eu-gp-frankfurt-1" → "Frankfurt".
  static String podName(String id) {
    final last = id.split('.').last.split('-');
    final words = last.where((w) => w.length > 2 && int.tryParse(w) == null && w != 'gp').toList();
    if (words.isEmpty) return id;
    return words.map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
  }

  Future<void> makeCode(RiotAccount a, Party p) => c.postJson(a, '${_p(a)}/parties/${p.id}/invitecode', 'the party code');
  Future<void> revokeCode(RiotAccount a, Party p) => c.deleteJson(a, '${_p(a)}/parties/${p.id}/invitecode', 'the party code');
  Future<void> joinByCode(RiotAccount a, String code) => c.postJson(a, '${_p(a)}/players/joinbycode/${Uri.encodeComponent(code.trim())}', 'joining with the code');
  Future<void> kick(RiotAccount a, Party p, String puuid) => c.deleteJson(a, '${_p(a)}/parties/${p.id}/members/$puuid', 'removing the player');
  Future<void> makeOwner(RiotAccount a, Party p, String puuid) => c.postJson(a, '${_p(a)}/parties/${p.id}/members/$puuid/owner', 'the new leader');
  Future<void> customGame(RiotAccount a, Party p) => c.postJson(a, '${_p(a)}/parties/${p.id}/makecustomgame', 'custom game');
  Future<void> leaveCustom(RiotAccount a, Party p, String queue) => c.postJson(a, '${_p(a)}/parties/${p.id}/converttodefault?queueID=$queue', 'leaving custom game');

  static List<String>? _enabled;

  /// Every queue Riot has switched on right now (the game's play menu).
  Future<List<String>> enabledQueues(RiotAccount a) async {
    if (_enabled != null) return _enabled!;
    final j = await c.getOrNull(a, '${c.glz(a)}/matchmaking/v1/queues/configs', 'the queues');
    final l = [
      for (final q in (j is List ? j : const []).whereType<Map>())
        if (q['Enabled'] != false && '${q['QueueID'] ?? ''}'.isNotEmpty) '${q['QueueID']}',
    ];
    if (l.isNotEmpty) _enabled = l;
    return l;
  }

  /// The Range (or another solo mode) straight from the lobby.
  Future<void> startRange(RiotAccount a) =>
      c.postJson(a, '${_p(a)}/players/${a.puuid}/startsoloexperience', 'The Range', {'gameType': 'ShootingRange', 'module': ''});

  /// Agent select: pick, lock, and dodge (leave) — risky features.
  Future<void> selectAgent(RiotAccount a, String matchId, String agent) => c.postJson(a, '${c.glz(a)}/pregame/v1/matches/$matchId/select/$agent', 'picking the agent');
  Future<void> lockAgent(RiotAccount a, String matchId, String agent) => c.postJson(a, '${c.glz(a)}/pregame/v1/matches/$matchId/lock/$agent', 'locking the agent');
  Future<void> quitPregame(RiotAccount a, String matchId) => c.postJson(a, '${c.glz(a)}/pregame/v1/matches/$matchId/quit', 'leaving agent select');
  Future<void> leaveGame(RiotAccount a, String matchId) => c.postJson(a, '${c.glz(a)}/core-game/v1/players/${a.puuid}/disassociate/$matchId', 'leaving the match');

  /// Everyone's loadout in a running game: puuid → weapon id → {skin, buddy}.
  Future<Map<String, Map<String, Map>>> gameLoadouts(RiotAccount a, String matchId) async {
    final j = await c.getOrNull(a, '${c.glz(a)}/core-game/v1/matches/$matchId/loadouts', 'loadouts');
    final out = <String, Map<String, Map>>{};
    if (j is! Map) return out;
    const skinSocket = 'bcef87d6-209b-46c6-8b19-fbe40bd95abc', buddySocket = '77258665-71d1-4623-bc72-44db9bd5b3b3';
    const chromaSocket = '3ad1b2b2-acdb-4524-852f-954a76ddae0a', levelSocket = 'e7c63390-eda7-46e0-bb7a-a6abdacd2433';
    for (final l in (j['Loadouts'] as List? ?? const []).whereType<Map>()) {
      final who = '${(l['Loadout'] as Map?)?['Subject'] ?? ''}';
      final items = ((l['Loadout'] as Map?)?['Items'] as Map?) ?? const {};
      final guns = <String, Map>{};
      for (final e in items.entries) {
        final sockets = ((e.value as Map?)?['Sockets'] as Map?) ?? const {};
        guns['${e.key}'.toLowerCase()] = {
          'skin': '${((sockets[skinSocket] as Map?)?['Item'] as Map?)?['ID'] ?? ''}',
          if (sockets[buddySocket] != null) 'buddy': '${((sockets[buddySocket] as Map?)?['Item'] as Map?)?['ID'] ?? ''}',
          // The variant (chroma) and upgrade level they use.
          if (sockets[chromaSocket] != null) 'chroma': '${((sockets[chromaSocket] as Map?)?['Item'] as Map?)?['ID'] ?? ''}'.toLowerCase(),
          if (sockets[levelSocket] != null) 'level': '${((sockets[levelSocket] as Map?)?['Item'] as Map?)?['ID'] ?? ''}'.toLowerCase(),
        };
      }
      if (who.isNotEmpty) out[who] = guns;
    }
    return out;
  }
}
