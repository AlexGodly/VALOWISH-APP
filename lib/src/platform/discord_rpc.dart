// VALOWISH 10.0: Discord status ("Rich Presence") on Windows, Mac and Linux.
//
// Talks to the Discord app on this computer over its local connection (the
// discord-ipc pipe or socket): nothing to link, it works whenever Discord runs.
//   • Using VALOWISH, VALORANT closed → "Playing VALOWISH", with the page you're on.
//   • VALORANT open → "Playing VALORANT", like VALORANT Tracker: map art (or the
//     VALORANT emblem in the lobby), game mode, what's happening (lobby, in queue,
//     agent select, live score), your agent's icon (your rank's in Competitive),
//     the rank as text, party size, and custom games.
// Only the Riot account selected in VALOWISH is shown. VALOWISH keeps it going
// from the tray when its window is closed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/game_content.dart';
import '../data/queues.dart';
import '../data/online.dart';
import '../riot/live_match.dart';
import '../riot/riot_accounts.dart';
import '../riot/riot_chat.dart';
import '../ui/app_icon.dart' show AppIcons;
import 'chat_watch.dart';

/// The two Discord applications: their names are what Discord shows after "Playing".
const kDiscordValowishApp = '1585024799388864735';
const kDiscordValorantApp = '1585026767326941316';
/// VALORANT's own Discord application (the one Discord detects the game as).
const kDiscordOfficialValorant = '700136079562375258';
/// Where the app writes the icon picked for Discord, for Android's background
/// service: it runs apart from the app and never saw the change.
const kDiscordIconKey = 'discord.icon';

/// 41.0: the picked icon (Settings › App icon), else VALOWISH's own. 42.0: full
/// color pictures without see-through parts, like the VALORANT one: Discord
/// didn't take the others and kept showing the app's own icon.
String _valowishLogo(SharedPreferences p) => switch (p.getString(kDiscordIconKey) ?? AppIcons.nameFor('discord')) {
      '' => 'https://alexgodly.github.io/VALOWISH/assets/icon-512.png',
      final n => 'https://alexgodly.github.io/VALOWISH/assets/discord/icons/$n.png?v=2',
    };
/// 11.0.2: VALORANT's official mark at 1024 px on a dark VALOWISH tile (hosted on the website).
const _kValorantEmblem = 'https://alexgodly.github.io/VALOWISH/assets/discord/valorant.png?v=1';
const _kSite = 'https://alexgodly.github.io/VALOWISH/';

class DiscordPrefs {
  static const kOn = 'discord.on', kApp = 'discord.app', kGame = 'discord.game', kRank = 'discord.rank', kParty = 'discord.party', kButton = 'discord.button';
  /// 11.0 (PC): show the game status as VALORANT's own Discord activity, so there is one
  /// "Playing VALORANT" with VALOWISH's details instead of two.
  static const kReplace = 'discord.replace';
  static bool get(SharedPreferences p, String k) => p.getBool(k) ?? true;
}

/// The local Discord connection: frames of (opcode, length, JSON).
abstract class _Pipe {
  Future<void> write(int op, Map body);
  Future<(int, Map)> read();
  Future<void> close();

  static Future<_Pipe?> open() async {
    if (kIsWeb) return null;
    for (var i = 0; i < 10; i++) {
      try {
        if (Platform.isWindows) {
          final f = await File('\\\\?\\pipe\\discord-ipc-$i').open(mode: FileMode.append);
          return _WinPipe(f);
        }
        for (final dir in _unixDirs()) {
          final path = '$dir/discord-ipc-$i';
          if (!File(path).existsSync() && FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) continue;
          final s = await Socket.connect(InternetAddress(path, type: InternetAddressType.unix), 0, timeout: const Duration(seconds: 2));
          return _UnixPipe(s);
        }
      } catch (_) {}
    }
    return null;
  }

  static List<String> _unixDirs() {
    final env = Platform.environment;
    final base = [env['XDG_RUNTIME_DIR'], env['TMPDIR'], env['TMP'], env['TEMP'], '/tmp'].whereType<String>().where((x) => x.isNotEmpty).map((x) => x.endsWith('/') ? x.substring(0, x.length - 1) : x);
    return [
      for (final b in base) ...[b, '$b/app/com.discordapp.Discord', '$b/snap.discord', '$b/.flatpak/com.discordapp.Discord/xdg-run'],
    ];
  }

  static Uint8List frame(int op, Map body) {
    final data = utf8.encode(jsonEncode(body));
    final b = BytesBuilder();
    final h = ByteData(8)
      ..setUint32(0, op, Endian.little)
      ..setUint32(4, data.length, Endian.little);
    b
      ..add(h.buffer.asUint8List())
      ..add(data);
    return b.toBytes();
  }
}

class _WinPipe extends _Pipe {
  _WinPipe(this.f);
  final RandomAccessFile f;
  @override
  Future<void> write(int op, Map body) async => f.writeFrom(_Pipe.frame(op, body));
  @override
  Future<(int, Map)> read() async {
    final h = await f.read(8);
    if (h.length < 8) throw const SocketException('Discord closed');
    final bd = ByteData.sublistView(h);
    final op = bd.getUint32(0, Endian.little), len = bd.getUint32(4, Endian.little);
    final body = len == 0 ? Uint8List(0) : await f.read(len);
    return (op, (jsonDecode(utf8.decode(body)) as Map?) ?? const {});
  }

  @override
  Future<void> close() async {
    try {
      await f.close();
    } catch (_) {}
  }
}

class _UnixPipe extends _Pipe {
  _UnixPipe(this.s) {
    s.listen((d) {
      _buf.add(d);
      _pump();
    }, onDone: () => _closed = true, onError: (_) => _closed = true);
  }
  final Socket s;
  final _buf = BytesBuilder();
  final _waiting = <Completer<(int, Map)>>[];
  final _ready = <(int, Map)>[];
  bool _closed = false;

  void _pump() {
    while (true) {
      final all = _buf.toBytes();
      if (all.length < 8) return;
      final bd = ByteData.sublistView(all);
      final op = bd.getUint32(0, Endian.little), len = bd.getUint32(4, Endian.little);
      if (all.length < 8 + len) return;
      Map body = const {};
      try {
        body = (jsonDecode(utf8.decode(all.sublist(8, 8 + len))) as Map?) ?? const {};
      } catch (_) {}
      _buf.clear();
      _buf.add(all.sublist(8 + len));
      final msg = (op, body);
      if (_waiting.isNotEmpty) {
        _waiting.removeAt(0).complete(msg);
      } else {
        _ready.add(msg);
      }
    }
  }

  @override
  Future<void> write(int op, Map body) async {
    if (_closed) throw const SocketException('Discord closed');
    s.add(_Pipe.frame(op, body));
    await s.flush();
  }

  @override
  Future<(int, Map)> read() {
    if (_ready.isNotEmpty) return Future.value(_ready.removeAt(0));
    if (_closed) return Future.error(const SocketException('Discord closed'));
    final c = Completer<(int, Map)>();
    _waiting.add(c);
    return c.future.timeout(const Duration(seconds: 10));
  }

  @override
  Future<void> close() async {
    try {
      await s.close();
    } catch (_) {}
  }
}

class DiscordRpc extends ChangeNotifier {
  DiscordRpc._();
  static final DiscordRpc instance = DiscordRpc._();

  static bool get supported => !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  RiotAccounts? _riot;
  GameContent? _content;
  /// The rank of a player: (tier, rr). Filled by the app (RankCache).
  Future<(int, int)?> Function(String puuid)? rankOf;

  _Pipe? _pipe;
  String _pipeApp = '';
  Timer? _tick;
  bool _busy = false;
  String _lastSent = '';
  SharedPreferences? _p;

  /// What Discord shows now, for Settings ("Playing VALORANT · Ascent").
  String status = 'Not connected';
  String discordUser = '';
  bool connected = false;

  /// The page open in VALOWISH ("Store", "Collection"…), for "Playing VALOWISH".
  String screen = '';
  final DateTime _appStart = DateTime.now();

  // The game state we last saw, for the "since" timer and the agent lookup.
  String _stateKey = '';
  DateTime _stateSince = DateTime.now();
  String _agent = '', _agentFor = '';
  DateTime _agentAt = DateTime.fromMillisecondsSinceEpoch(0);
  (int, int)? _rank;
  DateTime _rankAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Gives the presence builder its data, without the computer's Discord pipe
  /// (phones use it with Discord's Social SDK).
  Future<void> attach(RiotAccounts riot, GameContent content) async {
    _riot = riot;
    _content = content;
    // Maps, agents, modes and ranks for the status text and pictures.
    unawaited(content.ensureMatchData().catchError((_) {}));
    unawaited(content.ensureRanks().catchError((_) {}));
    unawaited(Queues.instance.ensure().catchError((_) {}));
    _p = await SharedPreferences.getInstance();
    // The selected account's chat connection carries VALORANT's own status.
    ChatWatch.extraWant = (puuid) => (_on || Online.instance.wantsGame) && puuid == _riot?.active?.puuid;
    ChatWatch.instance.settingsChanged();
  }

  Future<void> start(RiotAccounts riot, GameContent content) async {
    if (!supported) return;
    await attach(riot, content);
    _tick ??= Timer.periodic(const Duration(seconds: 5), (_) => update());
    ChatWatch.instance.addListener(update);
    RiotChat.instance.addListener(update);
    riot.addListener(update);
    unawaited(update());
  }

  bool get _on => _p == null || DiscordPrefs.get(_p!, DiscordPrefs.kOn);

  /// 42.0: another icon was picked: Discord gets it at once, on a new
  /// connection, so it doesn't keep the picture it has.
  Future<void> iconChanged(String name) async {
    final p = _p ??= await SharedPreferences.getInstance();
    if ((p.getString(kDiscordIconKey) ?? '') == name && p.containsKey(kDiscordIconKey)) return;
    await p.setString(kDiscordIconKey, name);
    if (!supported || _riot == null) return;
    for (var i = 0; i < 40 && _busy; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    await _clear('New icon');
    await _drop();
    await update();
  }

  Future<void> settingsChanged() async {
    _p = await SharedPreferences.getInstance();
    _lastSent = '';
    ChatWatch.instance.settingsChanged();
    await update();
    notifyListeners();
  }

  /// Your own VALORANT status for the selected account (from Riot chat).
  Map? _self() {
    final id = _riot?.active?.puuid ?? '';
    if (id.isEmpty) return null;
    final w = ChatWatch.instance.chats[id];
    if (w != null && w.connected && w.selfValorant != null) return w.selfValorant;
    final c = RiotChat.instance;
    if (c.connected && c.forPuuid == id) return c.selfValorant;
    return null;
  }

  /// What to show now: (Discord application id, activity) or (…, null) for nothing.
  Future<(String, Map?)> build() async {
    final p = _p ??= await SharedPreferences.getInstance();
    await p.reload();
    if (!_on || _riot == null) return (kDiscordValowishApp, null);
    final self = _self();
    if (self != null && DiscordPrefs.get(p, DiscordPrefs.kGame)) {
      final app = supported && DiscordPrefs.get(p, DiscordPrefs.kReplace) && !_officialRefused ? kDiscordOfficialValorant : kDiscordValorantApp;
      return (app, await _game(self, p));
    }
    // 11.0.1: computers show it whenever VALOWISH runs (another window in front, or the
    // tray, still counts); phones while VALOWISH is on screen.
    final using = supported || ChatWatch.instance.appVisible;
    return (kDiscordValowishApp, using && DiscordPrefs.get(p, DiscordPrefs.kApp) ? _app(p) : null);
  }

  Future<void> update() async {
    if (_busy || _riot == null || !supported) return;
    _busy = true;
    try {
      final (app, activity) = await build();
      if (activity == null) {
        await _clear(_on ? 'Nothing to show' : 'Off');
        return;
      }
      await _send(app, activity);
    } catch (_) {
      await _drop();
    } finally {
      _busy = false;
    }
  }

  Map _app(SharedPreferences p) {
    final a = _riot?.active;
    return {
      'details': screen.isEmpty ? 'Using VALOWISH' : 'In $screen',
      if (a != null) 'state': a.gameName.isEmpty ? 'Riot account' : a.gameName,
      'timestamps': {'start': _appStart.millisecondsSinceEpoch},
      'assets': {'large_image': _valowishLogo(p), 'large_text': 'VALOWISH'},
      if (DiscordPrefs.get(p, DiscordPrefs.kButton)) 'buttons': [
        {'label': 'Get VALOWISH', 'url': _kSite},
      ],
    };
  }

  Future<Map> _game(Map v, SharedPreferences p) async {
    String f(String k) => '${presenceField(v, k) ?? ''}';
    final loop = f('sessionLoopState').toUpperCase();
    final partyState = f('partyState').toUpperCase();
    final custom = f('provisioningFlow').toLowerCase().contains('custom') || partyState.contains('CUSTOM_GAME');
    final queue = f('queueId');
    final mapPath = f('matchMap').isNotEmpty ? f('matchMap') : f('partyOwnerMatchMap');
    final map = mapPath.isEmpty ? null : _content?.named('maps', mapPath);
    final mode = custom ? 'Custom Game' : (queue.isEmpty ? 'VALORANT' : Queues.instance.name(queue));
    final comp = !custom && (queue == 'competitive' || queue == 'premier');
    final size = (presenceField(v, 'partySize') as num?)?.toInt() ?? 1;
    final max = (presenceField(v, 'maxPartySize') as num?)?.toInt() ?? 5;
    final sc = scoreOf(v);
    final inQueue = partyState == 'MATCHMAKING' || partyState == 'STARTING_MATCHMAKING';
    final matchFound = partyState == 'MATCHMADE_GAME_STARTING';

    final idle = presenceField(v, 'isIdle') == true;
    // 11.0.1: where you are comes first (Discord often shows only the first line).
    String phase;
    if (loop == 'INGAME') {
      phase = sc == null ? 'In a match' : 'In a match · ${sc.$1} - ${sc.$2}';
    } else if (loop == 'PREGAME') {
      phase = 'Agent select';
    } else if (matchFound) {
      phase = 'Match found · Game starting';
    } else if (inQueue) {
      phase = 'In queue';
    } else if (custom) {
      phase = 'Setting up a custom game';
    } else {
      phase = idle ? 'In the lobby · Away' : 'In the lobby';
    }
    final key = '$loop|${inQueue ? 'q' : ''}|$custom|$queue|$mapPath';
    if (key != _stateKey) {
      _stateKey = key;
      _stateSince = DateTime.now();
    }

    // Your agent, from Riot's match service (agent select and in match).
    final a = _riot!.active!;
    if (loop == 'PREGAME' || loop == 'INGAME') {
      final want = '$loop:${f('matchId')}';
      if (_agentFor != want || DateTime.now().difference(_agentAt).inSeconds > (loop == 'PREGAME' ? 6 : 60)) {
        _agentAt = DateTime.now();
        try {
          final c = _riot!.client;
          LiveMatch? m;
          if (loop == 'INGAME') {
            final id = await c.coreGameMatchId(a);
            if (id != null) m = await c.coreGameMatch(a, id);
          } else {
            final id = await c.pregameMatchId(a);
            if (id != null) m = await c.pregameMatch(a, id);
          }
          final ag = m?.player(a.puuid)?.agent ?? '';
          if (ag.isNotEmpty) {
            _agent = ag;
            _agentFor = want;
          }
        } catch (_) {}
      }
    } else {
      _agent = '';
      _agentFor = '';
    }
    final agent = _agent.isEmpty ? null : _content?.named('agents', _agent);

    // Your rank (tier from VALORANT's status, RR from your profile).
    if (comp && DiscordPrefs.get(p, DiscordPrefs.kRank) && DateTime.now().difference(_rankAt).inMinutes > 3) {
      _rankAt = DateTime.now();
      try {
        _rank = await rankOf?.call(a.puuid);
      } catch (_) {}
    }
    final tier = (presenceField(v, 'competitiveTier') as num?)?.toInt() ?? _rank?.$1 ?? 0;
    final rt = tier > 2 ? _content?.rank(tier) : null;
    String title(String s) => s.isEmpty ? s : s.split(' ').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}').join(' ');
    final rankText = rt == null ? '' : '${title(rt.name)}${_rank != null && _rank!.$1 == tier ? ' · ${_rank!.$2} RR' : ''}';
    final showRank = comp && DiscordPrefs.get(p, DiscordPrefs.kRank) && rt != null;

    // 11.0.2: party size in the short first line, so it never wraps (Discord's own
    // "(2 of 5)" goes at the end of the long second line).
    // 11.2: top line = the mode, map and your rank or agent; second line = where you
    // are, short, so Discord's own "(2 of 5)" party size fits right after it.
    final partyOn = DiscordPrefs.get(p, DiscordPrefs.kParty) && max > 1;
    final details = capParts([
      mode,
      if (map != null && (loop == 'INGAME' || loop == 'PREGAME' || custom)) map.name,
      if (showRank) rankText else if (agent != null) agent.name,
    ].join(' · '));
    final state = capParts(phase);
    final partyId = f('partyId');
    // In queue the timer counts from when you started queueing.
    // VALORANT writes it as 2026.12.23-02.37.00 (UTC).
    final qm = RegExp(r'^(\d{4})\.(\d\d)\.(\d\d)-(\d\d)\.(\d\d)\.(\d\d)').firstMatch('${presenceField(v, 'queueEntryTime') ?? ''}');
    final qStart = qm == null ? null : DateTime.utc(int.parse(qm[1]!), int.parse(qm[2]!), int.parse(qm[3]!), int.parse(qm[4]!), int.parse(qm[5]!), int.parse(qm[6]!));

    final large = map != null && (loop != 'MENU' || custom) && map.icon.isNotEmpty ? (map.extra.isNotEmpty ? map.extra : map.icon) : _kValorantEmblem;
    final small = showRank ? rt.icon : (agent?.icon ?? '');
    return {
      'details': details,
      'state': state,
      'timestamps': {'start': (inQueue && qStart != null && qStart.isBefore(DateTime.now()) ? qStart : _stateSince).millisecondsSinceEpoch},
      'assets': {
        'large_image': large,
        'large_text': map != null && large != _kValorantEmblem ? map.name : 'VALORANT',
        if (small.isNotEmpty) 'small_image': small,
        if (small.isNotEmpty) 'small_text': capParts(showRank ? '$rankText${agent != null ? ' · ${agent.name}' : ''}' : agent!.name),
      },
      if (partyOn) 'party': {'id': partyId.isEmpty ? 'valowish-party' : partyId, 'size': [size.clamp(1, max), max]},
      if (DiscordPrefs.get(p, DiscordPrefs.kButton)) 'buttons': [
        {'label': 'Get VALOWISH', 'url': _kSite},
      ],
    };
  }

  /// 11.0.1: this PC is showing your status on Discord right now.
  bool get showing => connected && _lastSent.isNotEmpty;
  DateTime _lastSentAt = DateTime(2000);
  int? _gamePid;
  DateTime _gamePidAt = DateTime(2000);

  /// VALORANT's own process on Windows: the status is tied to it, so Discord treats
  /// it as the game's status instead of a second one that keeps replacing it.
  Future<int?> _valorantPid() async {
    if (!Platform.isWindows) return null;
    if (DateTime.now().difference(_gamePidAt).inSeconds < 30) return _gamePid;
    _gamePidAt = DateTime.now();
    try {
      final r = await Process.run('tasklist', ['/FI', 'IMAGENAME eq VALORANT-Win64-Shipping.exe', '/FO', 'CSV', '/NH']);
      final m = RegExp(r'"VALORANT-Win64-Shipping\.exe","(\d+)"').firstMatch('${r.stdout}');
      _gamePid = m == null ? null : int.tryParse(m.group(1)!);
    } catch (_) {
      _gamePid = null;
    }
    return _gamePid;
  }

  /// Discord didn't take the status as VALORANT's own (then VALOWISH's VALORANT app is used).
  bool _officialRefused = false;

  /// The last error Discord gave for a status update (empty when it worked).
  String lastError = '';

  /// Discord wants text fields of 2 to 128 characters and times in milliseconds.
  static Map _clean(Map a) {
    final out = <String, dynamic>{};
    for (final e in a.entries) {
      final v = e.value;
      if (v is String) {
        var t = v.trim();
        if (t.isEmpty) continue;
        if (t.length < 2) t = '$t ';
        if (t.length > 128) t = '${t.substring(0, 127)}…';
        out['${e.key}'] = t;
      } else if (v is Map) {
        final m = _clean(v);
        if (m.isNotEmpty) out['${e.key}'] = m;
      } else if (v is List) {
        out['${e.key}'] = [for (final x in v) x is Map ? _clean(x) : x];
      } else {
        out['${e.key}'] = v;
      }
    }
    return out;
  }

  Future<void> _send(String app, Map activity) async {
    final sig = '$app|${jsonEncode(activity)}';
    // Unchanged: still send again now and then, so nothing else keeps the status.
    if (sig == _lastSent && connected && DateTime.now().difference(_lastSentAt).inSeconds < 15) return;
    if (_pipe == null || _pipeApp != app) {
      await _drop();
      final pipe = await _Pipe.open();
      if (pipe == null) {
        status = 'Discord isn\'t running on this computer';
        connected = false;
        notifyListeners();
        return;
      }
      await pipe.write(0, {'v': 1, 'client_id': app});
      final (op, ready) = await pipe.read().timeout(const Duration(seconds: 10));
      if (op == 2) {
        await pipe.close();
        if (app == kDiscordOfficialValorant) {
          _officialRefused = true;
          return _send(kDiscordValorantApp, activity);
        }
        status = 'Discord refused the connection: ${ready['message'] ?? ''}';
        notifyListeners();
        return;
      }
      final u = (ready['data'] as Map?)?['user'] as Map?;
      discordUser = '${u?['global_name'] ?? u?['username'] ?? ''}';
      _pipe = pipe;
      _pipeApp = app;
      connected = true;
    }
    final nonce = '${DateTime.now().microsecondsSinceEpoch}';
    final owner = app == kDiscordOfficialValorant ? (await _valorantPid() ?? pid) : pid;
    await _pipe!.write(1, {
      'cmd': 'SET_ACTIVITY',
      'args': {'pid': owner, 'activity': _clean(activity)},
      'nonce': nonce,
    });
    // 11.0: read Discord's answer to this update (skipping other events) and show its
    // error instead of pretending it worked.
    Map? answer;
    for (var i = 0; i < 5; i++) {
      final (op, body) = await _pipe!.read().timeout(const Duration(seconds: 10));
      if (op == 2) {
        await _drop();
        status = 'Discord closed the connection: ${body['message'] ?? 'no reason'}';
        notifyListeners();
        return;
      }
      if (body['nonce'] == nonce || body['cmd'] == 'SET_ACTIVITY') {
        answer = body;
        break;
      }
    }
    if (answer != null && answer['evt'] == 'ERROR') {
      final d = answer['data'] as Map?;
      if (app == kDiscordOfficialValorant) {
        _officialRefused = true;
        await _drop();
        return _send(kDiscordValorantApp, activity);
      }
      _lastSent = '';
      lastError = '${d?['message'] ?? 'unknown error'} (${d?['code'] ?? '?'})';
      status = 'Discord refused the status: $lastError';
      notifyListeners();
      return;
    }
    lastError = '';
    _lastSent = sig;
    _lastSentAt = DateTime.now();
    status = 'Showing on Discord: Playing ${app == kDiscordValowishApp ? 'VALOWISH' : 'VALORANT'} · ${activity['details']}';
    notifyListeners();
  }

  Future<void> _clear(String why) async {
    if (_pipe != null) {
      try {
        await _pipe!.write(1, {
          'cmd': 'SET_ACTIVITY',
          'args': {'pid': pid},
          'nonce': '${DateTime.now().microsecondsSinceEpoch}',
        });
        await _pipe!.read().timeout(const Duration(seconds: 5));
      } catch (_) {
        await _drop();
      }
    }
    _lastSent = '';
    status = why;
    notifyListeners();
  }

  Future<void> _drop() async {
    final p = _pipe;
    _pipe = null;
    _pipeApp = '';
    connected = false;
    _lastSent = '';
    await p?.close();
  }

  Future<void> stop() async {
    _tick?.cancel();
    _tick = null;
    await _clear('Off');
    await _drop();
  }
}

/// 12.0: every part of a Discord line starts with a capital ("In the lobby · Away").
String capParts(String s) => s
    .split(' · ')
    .map((p) => p.isEmpty ? p : '${p[0].toUpperCase()}${p.substring(1)}')
    .join(' · ');
