// Riot friends and chat from the phone (4.0), the way Riot's own mobile app
// does it: Riot's chat server (XMPP over TLS, port 5223) with your Riot login.
// Friends list with presence (in menus, agent select, in game, party size),
// messages and history, and incoming friend requests.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

import '../data/queues.dart';
import 'live_match.dart' show RiotLive;
import 'riot_client.dart';

class RiotFriend {
  RiotFriend({required this.puuid, required this.jid});
  final String puuid, jid;
  String name = '', tag = '', note = '', group = '';
  String subscription = 'both';
  /// Latest VALORANT presence (decoded JSON), null when offline or in another game.
  Map? valorant;
  bool online = false, onMobile = false;
  String otherGame = '';
  DateTime? lastOnline;

  String get riotId => tag.isEmpty ? name : '$name#$tag';
  /// From their VALORANT status: player card, title, level and rank.
  String get card => '${presenceField(valorant, 'playerCardId') ?? ''}'.toLowerCase();
  String get titleId => '${presenceField(valorant, 'playerTitleId') ?? ''}'.toLowerCase();
  int get level => (presenceField(valorant, 'accountLevel') as num?)?.toInt() ?? 0;
  int get tier => (presenceField(valorant, 'competitiveTier') as num?)?.toInt() ?? 0;
  /// Remembered from the last time they were in VALORANT, so offline friends keep their card.
  String lastCard = '';
  int lastLevel = 0;
  /// Party from their VALORANT status (8.0): id, size, open/closed, leader.
  String get partyId => '${presenceField(valorant, 'partyId') ?? ''}';
  int get partySize => (presenceField(valorant, 'partySize') as num?)?.toInt() ?? 1;
  int get partyMax => (presenceField(valorant, 'maxPartySize') as num?)?.toInt() ?? 5;
  bool get partyOpen => '${presenceField(valorant, 'partyAccessibility') ?? ''}'.toUpperCase() == 'OPEN';
  bool get partyLeader => presenceField(valorant, 'isPartyOwner') == true;
  /// Playing VALORANT on console (Xbox / PlayStation).
  bool console = false;
  bool get request => subscription == 'pending_in';
  bool get outgoing => subscription == 'pending_out';

  /// MENUS / PREGAME / INGAME, or ''.
  String get loop => '${presenceField(valorant, 'sessionLoopState') ?? ''}';
  String get status {
    if (!online) return 'Offline';
    if (valorant == null) return otherGame.isNotEmpty ? 'Playing $otherGame' : (onMobile ? 'On Riot Mobile' : 'In the Riot Client');
    final v = valorant!;
    final party = (presenceField(v, 'partySize') as num?)?.toInt() ?? 1;
    final ps = party > 1 ? ' · party of $party' : '';
    final q = '${presenceField(v, 'queueId') ?? ''}';
    // The real mode name ("Gauntlet: Glitched", not "abilitydraftarena").
    final qn = q.isEmpty ? '' : ' · ${Queues.instance.name(q)}';
    switch (loop) {
      case 'INGAME':
        final sc = scoreOf(v);
        return 'In game$qn${sc == null ? '' : ' · ${sc.$1}–${sc.$2}'}$ps';
      case 'PREGAME':
        return 'Agent select$qn$ps';
      default:
        final mm = '${presenceField(v, 'partyState') ?? ''}' == 'MATCHMAKING';
        return mm ? 'In queue$qn$ps' : 'In menus$ps';
    }
  }

}

/// A Riot game's proper name from its chat key ('' for the Riot Client itself).
String gameName(String? key) => switch (key) {
      null || '' || 'riot_client' || 'keystone' => '',
      'league_of_legends' => 'League of Legends',
      'bacon' => 'Legends of Runeterra',
      'tft' || 'teamfight_tactics' => 'Teamfight Tactics',
      'lion' => '2XKO',
      'wildrift' || 'wild_rift' => 'Wild Rift',
      'valorant' => 'VALORANT',
      _ => key.split(RegExp(r'[_\-]')).where((w) => w.isNotEmpty).map((w) => w[0].toUpperCase() + w.substring(1)).join(' '),
    };

/// A field from a VALORANT presence, old flat shape or the newer nested one.
dynamic presenceField(Map? v, String key) {
  if (v == null) return null;
  if (v[key] != null) return v[key];
  for (final k in const ['matchPresenceData', 'partyPresenceData', 'playerPresenceData', 'premierPresenceData']) {
    final m = v[k];
    if (m is Map && m[key] != null) return m[key];
  }
  return null;
}

/// The live round score (your team, enemy team) from a presence, if Riot shares it.
(int, int)? scoreOf(Map? v) {
  final a = presenceField(v, 'partyOwnerMatchScoreAllyTeam'), b = presenceField(v, 'partyOwnerMatchScoreEnemyTeam');
  if (a is! num || b is! num) return null;
  return (a.toInt(), b.toInt());
}

class RiotMessage {
  RiotMessage({required this.from, required this.to, required this.body, required this.at, required this.mine, this.id = ''});
  final String from, to, body, id;
  final DateTime at;
  final bool mine;
}

class RiotChat extends ChangeNotifier {
  RiotChat._()
      : watcher = false,
        appearOffline = false;

  /// 9.0: a quiet connection for notifications on any Riot account (not only the
  /// one switched on). It saves nothing, reads no cards and, by default, shows
  /// that account as offline to friends.
  RiotChat.watcher({this.appearOffline = true}) : watcher = true;
  static final RiotChat instance = RiotChat._();
  final bool watcher;
  bool appearOffline;

  /// A message from someone else arrived (live or delivered after being offline).
  void Function(RiotChat chat, RiotFriend from, RiotMessage m)? onIncoming;

  /// A friend's presence changed: [wasOnline] / [wasValorant] are the state before.
  void Function(RiotChat chat, RiotFriend f, bool wasOnline, bool wasValorant)? onPresenceChange;

  /// When the roster and first presences finished arriving (no "came online" burst).
  DateTime connectedAt = DateTime.fromMillisecondsSinceEpoch(0);
  RiotAccount? get account => _acc;

  RiotClient? _client;
  RiotAccount? _acc;
  SecureSocket? _socket;
  StreamSubscription? _sub;
  final StringBuffer _buf = StringBuffer();
  String _domain = '', _me = '';
  int _id = 0;
  final Map<String, Completer<XmlElement>> _pending = {};
  Timer? _ping;

  bool connecting = false, connected = false;
  String? error;
  final Map<String, RiotFriend> friends = {};
  final Map<String, List<RiotMessage>> messages = {};
  final Map<String, int> unread = {};
  String forPuuid = '';

  List<RiotFriend> get sorted {
    final l = friends.values.where((f) => !f.request && !f.outgoing).toList();
    int rank(RiotFriend f) => !f.online ? 3 : f.valorant != null ? 0 : 1;
    l.sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return l;
  }

  List<RiotFriend> get requests => friends.values.where((f) => f.request).toList();
  int get unreadTotal => unread.values.fold(0, (a, b) => a + b);

  static const _hosts = {
    'as2': 'as2.chat.si.riotgames.com', 'asia': 'jp1.chat.si.riotgames.com', 'br1': 'br.chat.si.riotgames.com', 'eu1': 'ru1.chat.si.riotgames.com',
    'eu3': 'eu3.chat.si.riotgames.com', 'eun1': 'eun1.chat.si.riotgames.com', 'euw1': 'euw1.chat.si.riotgames.com', 'jp1': 'jp1.chat.si.riotgames.com',
    'kr1': 'kr1.chat.si.riotgames.com', 'la1': 'la1.chat.si.riotgames.com', 'la2': 'la2.chat.si.riotgames.com', 'na1': 'na2.chat.si.riotgames.com',
    'oc1': 'oc1.chat.si.riotgames.com', 'ru1': 'ru1.chat.si.riotgames.com', 'sea1': 'sa1.chat.si.riotgames.com', 'sea2': 'sa2.chat.si.riotgames.com',
    'sea3': 'sa3.chat.si.riotgames.com', 'sea4': 'sa4.chat.si.riotgames.com', 'tr1': 'tr1.chat.si.riotgames.com', 'us2': 'us2.chat.si.riotgames.com',
  };

  /// Connects for this account (reconnects when the account changed).
  Future<void> connect(RiotClient client, RiotAccount account) async {
    if (kIsWeb) {
      error = 'Riot chat needs the VALOWISH app.';
      notifyListeners();
      return;
    }
    if ((connected || connecting) && forPuuid == account.puuid) return;
    await disconnect();
    _client = client;
    forPuuid = account.puuid;
    connecting = true;
    error = null;
    notifyListeners();
    try {
      final a = await client.fresh(account);
      _acc = a;
      final pas = await http.get(Uri.parse('https://riot-geo.pas.si.riotgames.com/pas/v1/service/chat'), headers: {'Authorization': 'Bearer ${a.accessToken}'});
      if (pas.statusCode != 200) throw RiotException('Riot chat refused the login (${pas.statusCode}). Sign in to Riot again.');
      final pasToken = pas.body.trim();
      final claims = _jwt(pasToken);
      final affinity = '${claims['affinity'] ?? ''}';
      var host = _hosts[affinity] ?? '', domain = affinity;
      // Riot's client config has the current servers; the table is a fallback.
      try {
        final cfg = await http.get(Uri.parse('https://clientconfig.rpg.riotgames.com/api/v1/config/player?app=Riot%20Client'),
            headers: {'Authorization': 'Bearer ${a.accessToken}', 'X-Riot-Entitlements-JWT': a.entitlementsToken});
        if (cfg.statusCode == 200) {
          final j = jsonDecode(cfg.body) as Map;
          host = '${(j['chat.affinities'] as Map?)?[affinity] ?? host}';
          domain = '${(j['chat.affinity_domains'] as Map?)?[affinity] ?? domain}';
        }
      } catch (_) {}
      if (host.isEmpty) throw RiotException('Unknown Riot chat region "$affinity".');
      _domain = '$domain.pvp.net';
      _me = '${a.puuid}@$_domain';
      _socket = await SecureSocket.connect(host, 5223, timeout: const Duration(seconds: 15));
      _sub = _socket!.cast<List<int>>().transform(utf8.decoder).listen(_onData, onDone: _onClosed, onError: (_) => _onClosed());
      await _step(_open(), 'stream:features');
      final authOk = await _step(
          '<auth mechanism="X-Riot-RSO-PAS" xmlns="urn:ietf:params:xml:ns:xmpp-sasl"><rso_token>${a.accessToken}</rso_token><pas_token>$pasToken</pas_token></auth>', 'success|failure');
      if (authOk.contains('<failure')) throw RiotException('Riot chat refused the login. Sign in to Riot again.');
      await _step(_open(), 'stream:features');
      await _iq('set', '<bind xmlns="urn:ietf:params:xml:ns:xmpp-bind"><resource>${watcher ? 'RC-VALOWISH-WATCH' : 'RC-VALOWISH'}</resource></bind>');
      await _iq('set', '<session xmlns="urn:ietf:params:xml:ns:xmpp-session"/>');
      await _iq('set', '<entitlements xmlns="urn:riotgames:entitlements"><token>${a.entitlementsToken}</token></entitlements>').catchError((_) => XmlElement(XmlName('x')));
      connected = true;
      connecting = false;
      connectedAt = DateTime.now();
      if (!watcher) {
        await _loadLocal();
        await _loadCards();
      }
      notifyListeners();
      final roster = await _iq('get', '<query xmlns="jabber:iq:riotgames:roster" last_state="true"/>');
      _roster(roster);
      // Ask for everyone's presence. Shows you as online on mobile, like Riot Mobile;
      // a watcher can stay offline to friends while still receiving theirs.
      _send(watcher && appearOffline ? '<presence><show>offline</show></presence>' : '<presence/>');
      _ping = Timer.periodic(const Duration(seconds: 60), (_) => _send(' '));
      notifyListeners();
    } catch (e) {
      error = e is RiotException ? e.message : 'Could not reach Riot chat: $e';
      connecting = false;
      connected = false;
      await _close();
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    await _close();
    connected = false;
    connecting = false;
    friends.clear();
    messages.clear();
    unread.clear();
    notifyListeners();
  }

  Future<void> _close() async {
    _ping?.cancel();
    _ping = null;
    try {
      _socket?.write('</stream:stream>');
    } catch (_) {}
    await _sub?.cancel();
    _sub = null;
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
    _buf.clear();
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(RiotException('Riot chat disconnected.'));
    }
    _pending.clear();
  }

  DateTime? _lastAutoReconnect;

  void _onClosed() {
    if (!connected) return;
    connected = false;
    // 10.0: one quiet reconnect first (a dropped network, a new Wi-Fi); the
    // message only shows when that fails too.
    final c = _client, a = _acc;
    final last = _lastAutoReconnect;
    if (c != null && a != null && (last == null || DateTime.now().difference(last).inSeconds > 60)) {
      _lastAutoReconnect = DateTime.now();
      final keep = forPuuid;
      Future<void>.delayed(const Duration(seconds: 2), () async {
        if (connected || connecting || forPuuid != keep) return;
        forPuuid = '';
        await connect(c, a);
      });
      return;
    }
    error = 'Riot chat disconnected. Pull to reconnect.';
    notifyListeners();
  }

  String _open() => '<?xml version="1.0"?><stream:stream to="$_domain" version="1.0" xmlns:stream="http://etherx.jabber.org/streams">';

  void _send(String s) {
    try {
      _socket?.write(s);
    } catch (_) {}
  }

  // Raw waits during the login handshake.
  Completer<String>? _raw;
  String _rawWant = '';
  Future<String> _step(String send, String want) {
    _raw = Completer<String>();
    _rawWant = want;
    _send(send);
    return _raw!.future.timeout(const Duration(seconds: 15), onTimeout: () => throw RiotException('Riot chat did not answer.'));
  }

  Future<XmlElement> _iq(String type, String inner, {String to = ''}) {
    final id = 'vw${_id++}';
    final c = Completer<XmlElement>();
    _pending[id] = c;
    _send('<iq type="$type" id="$id"${to.isEmpty ? '' : ' to="$to"'}>$inner</iq>');
    return c.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _pending.remove(id);
      throw RiotException('Riot chat did not answer.');
    });
  }

  void _onData(String d) {
    _buf.write(d);
    var s = _buf.toString();
    final raw = _raw;
    if (raw != null && !raw.isCompleted) {
      final ok = _rawWant.split('|').any((w) => s.contains(w == 'stream:features' ? '</stream:features>' : '<$w'));
      if (ok) {
        _buf.clear();
        _raw = null;
        raw.complete(s);
      }
      return;
    }
    // Split complete top-level stanzas.
    while (true) {
      s = s.trimLeft();
      if (s.isEmpty) break;
      final end = _stanzaEnd(s);
      if (end < 0) break;
      final one = s.substring(0, end);
      s = s.substring(end);
      _handle(one);
    }
    _buf
      ..clear()
      ..write(s);
  }

  /// End index of the first complete element in [s], or -1.
  static int _stanzaEnd(String s) {
    if (!s.startsWith('<')) {
      final i = s.indexOf('<');
      return i < 0 ? s.length : i;
    }
    var depth = 0, i = 0;
    while (i < s.length) {
      final lt = s.indexOf('<', i);
      if (lt < 0) return -1;
      final gt = s.indexOf('>', lt);
      if (gt < 0) return -1;
      final tag = s.substring(lt, gt + 1);
      if (tag.startsWith('<?') || tag.startsWith('<!')) {
      } else if (tag.startsWith('</')) {
        depth--;
      } else if (!tag.endsWith('/>')) {
        depth++;
      }
      i = gt + 1;
      if (depth <= 0) return i;
    }
    return -1;
  }

  void _handle(String x) {
    XmlElement e;
    try {
      e = XmlDocument.parse(x).rootElement;
    } catch (_) {
      return;
    }
    switch (e.name.local) {
      case 'iq':
        final id = e.getAttribute('id') ?? '';
        final c = _pending.remove(id);
        if (c != null && !c.isCompleted) {
          if (e.getAttribute('type') == 'error') {
            c.completeError(RiotException('Riot chat: ${e.findAllElements('text').firstOrNull?.innerText ?? 'error'}'));
          } else {
            c.complete(e);
          }
        } else if (e.getAttribute('type') == 'set') {
          // Roster pushes (new friend, request, removal).
          _roster(e, push: true);
          notifyListeners();
        }
      case 'presence':
        _presence(e);
      case 'message':
        _message(e);
    }
  }

  void _roster(XmlElement e, {bool push = false}) {
    for (final it in e.findAllElements('item')) {
      final jid = it.getAttribute('jid') ?? '';
      final puuid = it.getAttribute('puuid') ?? jid.split('@').first;
      if (puuid.isEmpty) continue;
      if (it.getAttribute('subscription') == 'remove') {
        friends.remove(puuid);
        continue;
      }
      final f = friends.putIfAbsent(puuid, () => _withCard(RiotFriend(puuid: puuid, jid: jid.isEmpty ? '$puuid@$_domain' : jid)));
      final id = it.findElements('id').firstOrNull;
      f.name = id?.getAttribute('name') ?? it.getAttribute('name') ?? f.name;
      f.tag = id?.getAttribute('tagline') ?? f.tag;
      f.note = it.findElements('note').firstOrNull?.innerText ?? '';
      f.group = it.findElements('group').firstOrNull?.innerText ?? '';
      f.subscription = it.getAttribute('subscription') ?? 'both';
      final ls = it.findElements('last_state').firstOrNull;
      final lo = int.tryParse(ls?.getAttribute('last_online') ?? '');
      if (lo != null && lo > 0) f.lastOnline = DateTime.fromMillisecondsSinceEpoch(lo);
    }
    if (!push) notifyListeners();
  }

  /// Your own VALORANT presence (from the game on your PC): the live score.
  Map? selfValorant;

  void _presence(XmlElement e) {
    final from = e.getAttribute('from') ?? '';
    final puuid = from.split('@').first;
    if (puuid == _acc?.puuid) {
      final p = e.findElements('games').firstOrNull?.findElements('valorant').firstOrNull?.findElements('p').firstOrNull?.innerText ?? '';
      if (p.isNotEmpty) {
        try {
          selfValorant = jsonDecode(utf8.decode(base64.decode(base64.normalize(p)))) as Map;
          notifyListeners();
        } catch (_) {}
      } else if (e.getAttribute('type') == 'unavailable') {
        selfValorant = null;
        notifyListeners();
      }
      return;
    }
    final f = friends[puuid];
    if (f == null) return;
    final wasOnline = f.online, wasValorant = f.valorant != null;
    if (e.getAttribute('type') == 'unavailable') {
      f.online = false;
      f.valorant = null;
      f.lastOnline = DateTime.now();
      onPresenceChange?.call(this, f, wasOnline, wasValorant);
      notifyListeners();
      return;
    }
    f.online = true;
    final games = e.findElements('games').firstOrNull;
    f.onMobile = games?.findElements('keystone').firstOrNull?.findElements('st').firstOrNull?.innerText == 'mobile';
    final val = games?.findElements('valorant').firstOrNull;
    final p = val?.findElements('p').firstOrNull?.innerText ?? '';
    if (p.isNotEmpty) {
      try {
        f.valorant = jsonDecode(utf8.decode(base64.decode(base64.normalize(p)))) as Map;
        final plat = '${presenceField(f.valorant, 'platform') ?? presenceField(f.valorant, 'platformType') ?? ''} ${val?.childElements.map((c) => c.innerText).where((x) => x.length < 40).join(' ') ?? ''}'.toLowerCase();
        f.console = presenceField(f.valorant, 'isConsole') == true || RegExp(r'xbox|playstation|ps5|console').hasMatch(plat);
        if (f.card.isNotEmpty) f.lastCard = f.card;
        if (f.level > 0) f.lastLevel = f.level;
        _rememberCard(f);
      } catch (_) {}
    } else {
      f.valorant = null;
      final other = games?.childElements.where((g) => gameName(g.name.local).isNotEmpty).firstOrNull;
      f.otherGame = gameName(other?.name.local);
    }
    onPresenceChange?.call(this, f, wasOnline, wasValorant);
    notifyListeners();
  }

  void _message(XmlElement e) {
    final body = e.findElements('body').firstOrNull?.innerText ?? '';
    if (body.isEmpty) return;
    final from = (e.getAttribute('from') ?? '').split('/').first;
    final stamp = DateTime.tryParse(e.getAttribute('stamp') ?? '') ?? DateTime.now();
    final who = from.split('@').first;
    final mine = who == _acc?.puuid;
    final other = mine ? (e.getAttribute('to') ?? '').split('@').first : who;
    final list = messages.putIfAbsent(other, () => []);
    final id = e.getAttribute('id') ?? '';
    if (id.isNotEmpty && list.any((m) => m.id == id)) return;
    list.add(RiotMessage(from: who, to: other, body: body, at: stamp.toLocal(), mine: mine, id: id));
    if (!mine) unread[other] = (unread[other] ?? 0) + 1;
    if (!mine && friends[other] != null) onIncoming?.call(this, friends[other]!, list.last);
    _saveLocal();
    notifyListeners();
  }

  /// Older messages with a friend (Riot keeps recent chat history).
  Future<void> history(RiotFriend f) async {
    if (!connected) return;
    try {
      final r = await _iq('get', '<query xmlns="jabber:iq:riotgames:archive"><with>${f.jid.split('/').first}</with></query>');
      final list = messages.putIfAbsent(f.puuid, () => []);
      for (final m in r.findAllElements('message')) {
        final body = m.findElements('body').firstOrNull?.innerText ?? '';
        if (body.isEmpty) continue;
        final id = m.getAttribute('id') ?? '';
        if (id.isNotEmpty && list.any((x) => x.id == id)) continue;
        final from = (m.getAttribute('from') ?? '').split('@').first;
        final at = DateTime.tryParse(m.getAttribute('stamp') ?? '')?.toLocal() ?? DateTime.now();
        list.add(RiotMessage(from: from, to: f.puuid, body: body, at: at, mine: from == _acc?.puuid, id: id));
      }
      list.sort((a, b) => a.at.compareTo(b.at));
      _saveLocal();
      notifyListeners();
    } catch (_) {}
  }

  void read(String puuid) {
    if ((unread[puuid] ?? 0) == 0) return;
    unread.remove(puuid);
    notifyListeners();
  }

  void sendMessage(RiotFriend f, String text) {
    final t = text.trim();
    if (t.isEmpty || !connected) return;
    final id = '${DateTime.now().millisecondsSinceEpoch}:${_id++}';
    _send('<message id="$id" to="${f.jid.split('/').first}" type="chat"><body>${const HtmlEscape(HtmlEscapeMode.element).convert(t)}</body></message>');
    messages.putIfAbsent(f.puuid, () => []).add(RiotMessage(from: _acc?.puuid ?? '', to: f.puuid, body: t, at: DateTime.now(), mine: true, id: id));
    _saveLocal();
    notifyListeners();
  }

  /// Accept or decline an in-game friend request (Riot chat roster).
  Future<void> answerRequest(RiotFriend f, bool accept) async {
    if (!connected) return;
    final jid = f.jid.split('/').first;
    // Riot's roster call, plus the standard XMPP answer.
    _send('<iq type="set" id="vw${_id++}"><query xmlns="jabber:iq:riotgames:roster"><item jid="$jid"${accept ? '' : ' subscription="remove"'}/></query></iq>');
    if (accept) {
      _send('<presence to="${f.jid.split('/').first}" type="subscribed"/>');
      _send('<presence to="${f.jid.split('/').first}" type="subscribe"/>');
      f.subscription = 'both';
    } else {
      _send('<presence to="${f.jid.split('/').first}" type="unsubscribed"/>');
      friends.remove(f.puuid);
    }
    notifyListeners();
  }

  /// Sends a friend request by Riot ID.
  void addFriend(String name, String tag) {
    if (!connected) return;
    _send('<iq type="set" id="vw${_id++}"><query xmlns="jabber:iq:riotgames:roster"><item subscription="pending_out"><id name="${const HtmlEscape(HtmlEscapeMode.attribute).convert(name)}" tagline="${const HtmlEscape(HtmlEscapeMode.attribute).convert(tag)}"/></item></query></iq>');
  }

  /// Friends you've chatted with, newest conversation first.
  List<RiotFriend> get conversations {
    final l = [for (final e in messages.entries) if (e.value.isNotEmpty && friends[e.key] != null) friends[e.key]!];
    l.sort((a, b) => messages[b.puuid]!.last.at.compareTo(messages[a.puuid]!.last.at));
    return l;
  }

  static Map _jwt(String t) {
    try {
      return jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(t.split('.')[1])))) as Map;
    } catch (_) {
      return const {};
    }
  }

  // --- Friends' cards remembered on this device (8.2) ---------------------------
  // Riot only says a friend's card and level while they're in VALORANT, so the
  // last ones seen are kept: offline friends, friends in other games and chats
  // still show their picture and banner.
  static Map<String, List>? _cards;
  Timer? _cardT;

  Future<void> _loadCards() async {
    if (_cards != null) return;
    try {
      final raw = (await SharedPreferences.getInstance()).getString('friend_cards_v1');
      _cards = raw == null ? {} : {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': e.value as List};
    } catch (_) {
      _cards = {};
    }
    for (final f in friends.values) {
      _withCard(f);
    }
  }

  RiotFriend _withCard(RiotFriend f) {
    final c = _cards?[f.puuid];
    if (c != null && c.length >= 2) {
      if (f.lastCard.isEmpty) f.lastCard = '${c[0]}';
      if (f.lastLevel == 0) f.lastLevel = (c[1] as num?)?.toInt() ?? 0;
    }
    return f;
  }

  void _rememberCard(RiotFriend f) {
    if (watcher) return;
    if (f.lastCard.isEmpty) return;
    final m = _cards ??= {};
    final now = [f.lastCard, f.lastLevel];
    final old = m[f.puuid];
    if (old != null && old.length >= 2 && old[0] == now[0] && old[1] == now[1]) return;
    m[f.puuid] = now;
    _cardT?.cancel();
    _cardT = Timer(const Duration(seconds: 3), () async {
      try {
        await (await SharedPreferences.getInstance()).setString('friend_cards_v1', jsonEncode(m));
      } catch (_) {}
    });
  }

  /// For friends never seen in VALORANT on this device: their card and level from
  /// their latest match, one at a time and slowly (Riot rate-limits).
  final Set<String> _asked = {};
  final List<RiotFriend> _cardQueue = [];
  bool _cardBusy = false;

  void lookupCard(RiotFriend f) {
    if (f.lastCard.isNotEmpty || f.card.isNotEmpty || !_asked.add(f.puuid)) return;
    _cardQueue.add(f);
    _pumpCards();
  }

  Future<void> _pumpCards() async {
    if (_cardBusy) return;
    _cardBusy = true;
    while (_cardQueue.isNotEmpty) {
      final f = _cardQueue.removeAt(0);
      final c = _client, a = _acc;
      if (c == null || a == null) break;
      try {
        final ids = await c.historyOf(a, f.puuid, count: 1);
        if (ids.isNotEmpty) {
          final m = await c.matchOrNull(a, ids.first);
          final p = (m?['players'] as List? ?? const []).whereType<Map>().where((p) => '${p['subject']}' == f.puuid).firstOrNull;
          if (p != null) {
            f.lastCard = '${p['playerCard'] ?? ''}'.toLowerCase();
            f.lastLevel = (p['accountLevel'] as num?)?.toInt() ?? f.lastLevel;
            _rememberCard(f);
            notifyListeners();
          }
        }
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 1600));
    }
    _cardBusy = false;
  }

  // --- Chats kept on this device (8.0) ---------------------------------------
  // Riot only keeps recent history, so VALOWISH stores your conversations on the
  // device (never in the cloud), per Riot account. Settings → Live can turn it off.
  static const kKeepChats = 'chat_keep_local';
  Timer? _saveT;
  String get _key => 'chat_log_v1_$forPuuid';

  static Future<bool> keepChats() async => (await SharedPreferences.getInstance()).getBool(kKeepChats) ?? true;

  Future<void> _loadLocal() async {
    try {
      if (!await keepChats()) return;
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map;
      for (final e in j.entries) {
        final list = messages.putIfAbsent('${e.key}', () => []);
        for (final m in (e.value as List).whereType<Map>()) {
          final id = '${m['i'] ?? ''}';
          if (id.isNotEmpty && list.any((x) => x.id == id)) continue;
          final mine = m['m'] == true;
          list.add(RiotMessage(from: mine ? forPuuid : '${e.key}', to: mine ? '${e.key}' : forPuuid, body: '${m['b']}', at: DateTime.fromMillisecondsSinceEpoch((m['t'] as num).toInt()), mine: mine, id: id));
        }
        list.sort((a, b) => a.at.compareTo(b.at));
      }
    } catch (_) {}
  }

  void _saveLocal() {
    if (watcher) return;
    _saveT?.cancel();
    _saveT = Timer(const Duration(seconds: 2), () async {
      try {
        if (!await keepChats() || forPuuid.isEmpty) return;
        final out = {
          for (final e in messages.entries)
            if (e.value.isNotEmpty)
              e.key: [
                for (final m in e.value.length > 500 ? e.value.sublist(e.value.length - 500) : e.value) {'b': m.body, 't': m.at.millisecondsSinceEpoch, 'm': m.mine, 'i': m.id}
              ]
        };
        await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(out));
      } catch (_) {}
    });
  }

  /// Turning it off deletes what was kept on this device.
  Future<void> setKeepChats(bool on) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(kKeepChats, on);
    if (!on) {
      for (final k in p.getKeys().where((k) => k.startsWith('chat_log_v1_')).toList()) {
        await p.remove(k);
      }
    } else {
      _saveLocal();
    }
  }

  /// Deletes one conversation from this device.
  void forgetChat(String puuid) {
    messages.remove(puuid);
    unread.remove(puuid);
    _saveLocal();
    notifyListeners();
  }

  // --- Unfriend and block (8.0) ----------------------------------------------
  void removeFriend(RiotFriend f) {
    if (!connected) return;
    final jid = f.jid.split('/').first;
    _send('<iq type="set" id="vw${_id++}"><query xmlns="jabber:iq:riotgames:roster"><item jid="$jid" subscription="remove"/></query></iq>');
    _send('<presence to="$jid" type="unsubscribe"/>');
    _send('<presence to="$jid" type="unsubscribed"/>');
    friends.remove(f.puuid);
    notifyListeners();
  }

  /// Blocks a player: they can't message you or send requests (Riot's block list).
  void blockPlayer(RiotFriend f) {
    if (!connected) return;
    final jid = f.jid.split('/').first;
    _send('<iq type="set" id="vw${_id++}"><query xmlns="jabber:iq:privacy"><list name="LOL"><item type="jid" value="$jid" action="deny" order="${DateTime.now().millisecondsSinceEpoch ~/ 1000}"><message/><presence-in/><presence-out/><iq/></item></list></query></iq>');
    _send('<iq type="set" id="vw${_id++}"><block xmlns="urn:xmpp:blocking"><item jid="$jid"/></block></iq>');
    removeFriend(f);
  }

  String get me => _me;
  RiotClient? get client => _client;
}
