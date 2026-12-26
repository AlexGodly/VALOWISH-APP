// 23.0: Multiplayer rooms for Minigames and Gambling.
//
// A room is a Supabase Realtime channel (`vwmp-<CODE>`): players show up with
// presence, and the host's settings, the start signal and everyone's scores
// travel as broadcast messages. Nothing is stored on the server. Everyone pays
// the entry fee from their own WishCoins when the match starts, and the
// winner (or winners, splitting it) adds the pot to their own.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MpPlayer {
  MpPlayer(this.name, {this.ready = false, this.host = false, this.joined = 0});
  final String name;
  final bool ready, host;
  final int joined;
}

/// Tournament chips for gambling rooms.
const kMpChips = 10000;

/// How long a gambling tournament lasts.
const kMpGambleSeconds = 180;

/// How long anyone has to finish a minigame before the results close.
const kMpMiniSeconds = 300;

class Mp extends ChangeNotifier {
  Mp._();
  static final Mp instance = Mp._();

  RealtimeChannel? _ch;
  String code = '', me = '';
  bool isHost = false, ready = false, connected = false;

  /// What the room plays: 'mini:<id>' or 'gamble:<id>', its name, the fee and the size.
  String game = '', gameName = '';
  int fee = 1000, maxPlayers = 4;

  final Map<String, MpPlayer> players = {};

  /// 'lobby', 'playing' or 'done'.
  String state = 'lobby';
  int seed = 0, startAt = 0;
  List<String> starters = [];
  final Map<String, int> scores = {};
  final Set<String> finished = {};
  int chips = kMpChips;
  bool paidOut = false, hostLeft = false;
  String? error;
  Timer? _clock, _scoreSend;

  bool get inRoom => _ch != null;
  bool get playing => state == 'playing';
  bool get tournament => playing && game.startsWith('gamble:') && !finished.contains(me);
  bool playingMini(String id) => playing && game == 'mini:$id' && !finished.contains(me);
  int get pot => fee * starters.length;
  int get secondsLeft {
    final total = game.startsWith('gamble:') ? kMpGambleSeconds : kMpMiniSeconds;
    final left = startAt + total * 1000 - DateTime.now().millisecondsSinceEpoch;
    return math.max(0, left ~/ 1000);
  }

  static String newCode() {
    const abc = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = math.Random();
    return List.generate(6, (_) => abc[r.nextInt(abc.length)]).join();
  }

  /// The same random numbers for everyone in the match.
  math.Random rng() => playing ? math.Random(seed) : math.Random();

  Future<void> open(String roomCode, String name, {required bool host, String? gameKey, String? title, int? entry, int? size}) async {
    await leave();
    code = roomCode.toUpperCase().trim();
    me = name;
    isHost = host;
    ready = host;
    state = 'lobby';
    players.clear();
    scores.clear();
    finished.clear();
    starters = [];
    paidOut = false;
    hostLeft = false;
    error = null;
    if (host) {
      game = gameKey ?? '';
      gameName = title ?? '';
      fee = entry ?? 1000;
      maxPlayers = size ?? 4;
    } else {
      game = '';
      gameName = '';
    }
    final joined = DateTime.now().millisecondsSinceEpoch;
    final ch = Supabase.instance.client.channel('vwmp-$code', opts: const RealtimeChannelConfig(self: true));
    _ch = ch;
    ch
      ..onPresenceSync((_) => _sync())
      ..onBroadcast(event: 'cfg', callback: (m) => _cfg(_body(m)))
      ..onBroadcast(event: 'hello', callback: (_) => _sendCfg())
      ..onBroadcast(event: 'start', callback: (m) => _start(_body(m)))
      ..onBroadcast(event: 'score', callback: (m) => _score(_body(m)))
      ..onBroadcast(event: 'close', callback: (_) {
        if (!isHost) {
          hostLeft = true;
          notifyListeners();
        }
      })
      ..subscribe((status, err) async {
        if (status == RealtimeSubscribeStatus.subscribed) {
          connected = true;
          await _track(joined);
          if (host) {
            _sendCfg();
          } else {
            _send('hello', {'u': me});
          }
          notifyListeners();
        } else if (status == RealtimeSubscribeStatus.channelError || status == RealtimeSubscribeStatus.timedOut) {
          error = 'Couldn\'t reach the room. Check your connection and try again.';
          notifyListeners();
        }
      });
    notifyListeners();
  }

  Map _body(Map m) => m['payload'] is Map ? m['payload'] as Map : m;

  int _joined = 0;
  Future<void> _track([int? joined]) async {
    if (joined != null) _joined = joined;
    try {
      await _ch?.track({'u': me, 'ready': ready, 'host': isHost, 't': _joined});
    } catch (_) {}
  }

  void _send(String event, Map<String, dynamic> payload) {
    try {
      _ch?.sendBroadcastMessage(event: event, payload: payload);
    } catch (_) {}
  }

  void _sync() {
    final ch = _ch;
    if (ch == null) return;
    final next = <String, MpPlayer>{};
    try {
      for (final st in ch.presenceState()) {
        for (final p in st.presences) {
          final j = p.payload;
          final n = '${j['u'] ?? ''}';
          if (n.isEmpty) continue;
          // One account on two devices counts once: host or ready on either.
          final prev = next[n];
          final t = (j['t'] as num?)?.toInt() ?? 0;
          next[n] = MpPlayer(n, ready: j['ready'] == true || (prev?.ready ?? false), host: j['host'] == true || (prev?.host ?? false), joined: prev == null ? t : (t < prev.joined ? t : prev.joined));
        }
      }
    } catch (_) {}
    final hadHost = players.values.any((p) => p.host);
    players
      ..clear()
      ..addAll(next);
    if (!isHost && hadHost && !players.values.any((p) => p.host) && state != 'done') hostLeft = true;
    if (isHost) _sendCfg();
    _checkDone();
    notifyListeners();
  }

  void _sendCfg() {
    if (!isHost) return;
    _send('cfg', {'game': game, 'name': gameName, 'fee': fee, 'max': maxPlayers, 'state': state});
  }

  void _cfg(Map j) {
    if (isHost) return;
    game = '${j['game'] ?? ''}';
    gameName = '${j['name'] ?? ''}';
    fee = (j['fee'] as num?)?.toInt() ?? fee;
    maxPlayers = (j['max'] as num?)?.toInt() ?? maxPlayers;
    notifyListeners();
  }

  Future<void> setReady(bool v) async {
    ready = v;
    await _track();
    notifyListeners();
  }

  /// Host: start once everyone is ready. Returns an error to show, or null.
  String? hostStart() {
    if (!isHost) return null;
    final list = players.values.toList();
    if (list.length < 2) return 'You need at least 2 players.';
    if (list.any((p) => !p.ready)) return 'Wait until everyone is ready.';
    final at = DateTime.now().millisecondsSinceEpoch + 4000;
    _send('start', {'seed': math.Random().nextInt(1 << 31), 'at': at, 'players': [for (final p in list.take(maxPlayers)) p.name]});
    return null;
  }

  /// Called when the match starts: the fee is taken by [pay].
  void Function(int fee)? pay;
  void Function(int won)? collect;

  void _start(Map j) {
    if (state == 'playing') return;
    starters = [for (final x in (j['players'] as List? ?? const [])) '$x'];
    if (!starters.contains(me)) return;
    seed = (j['seed'] as num?)?.toInt() ?? 0;
    startAt = (j['at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
    scores
      ..clear()
      ..addEntries([for (final p in starters) MapEntry(p, game.startsWith('gamble:') ? kMpChips : 0)]);
    finished.clear();
    chips = kMpChips;
    paidOut = false;
    state = 'playing';
    pay?.call(fee);
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (secondsLeft <= 0) {
        if (!finished.contains(me)) submit(game.startsWith('gamble:') ? chips : 0, final_: true);
        _checkDone(force: true);
      }
      notifyListeners();
    });
    notifyListeners();
  }

  /// Your score so far (live) or your final score.
  void submit(int score, {bool final_ = false}) {
    if (!playing || finished.contains(me)) return;
    scores[me] = score;
    if (final_) {
      finished.add(me);
      _send('score', {'u': me, 's': score, 'f': true});
      _checkDone();
      notifyListeners();
      return;
    }
    // Live updates at most twice a second.
    _scoreSend ??= Timer(const Duration(milliseconds: 500), () {
      _scoreSend = null;
      _send('score', {'u': me, 's': scores[me] ?? 0, 'f': false});
    });
  }

  void _score(Map j) {
    final u = '${j['u'] ?? ''}';
    if (u.isEmpty || !starters.contains(u)) return;
    scores[u] = (j['s'] as num?)?.toInt() ?? 0;
    if (j['f'] == true) finished.add(u);
    _checkDone();
    notifyListeners();
  }

  /// Chips for gambling tournaments.
  bool takeChips(int n) {
    if (n <= 0 || chips < n) return false;
    chips -= n;
    submit(chips);
    return true;
  }

  void addChips(int n) {
    if (n <= 0) return;
    chips += n;
    submit(chips);
  }

  /// Everyone finished (or left, or time ran out): pay the winners.
  void _checkDone({bool force = false}) {
    if (state != 'playing') return;
    final present = players.keys.toSet();
    final waiting = starters.where((p) => !finished.contains(p) && present.contains(p));
    if (waiting.isNotEmpty && !force) return;
    state = 'done';
    _clock?.cancel();
    final w = winners;
    if (!paidOut && w.contains(me) && pot > 0) {
      paidOut = true;
      collect?.call(pot ~/ w.length);
    }
    paidOut = true;
  }

  /// Players with the top final score (players who never finished score 0).
  List<String> get winners {
    if (starters.isEmpty) return const [];
    int s(String p) => finished.contains(p) ? (scores[p] ?? 0) : 0;
    final best = starters.map(s).reduce(math.max);
    if (best <= 0 && !game.startsWith('gamble:')) return const [];
    return [for (final p in starters) if (s(p) == best) p];
  }

  List<String> get ranking {
    int s(String p) => finished.contains(p) ? (scores[p] ?? 0) : (scores[p] ?? 0) - 1;
    return [...starters]..sort((a, b) => s(b).compareTo(s(a)));
  }

  void backToLobby() {
    state = 'lobby';
    ready = isHost;
    _track();
    _sendCfg();
    notifyListeners();
  }

  Future<void> leave() async {
    _clock?.cancel();
    _scoreSend?.cancel();
    _scoreSend = null;
    final ch = _ch;
    if (ch != null && isHost) _send('close', {});
    _ch = null;
    connected = false;
    code = '';
    state = 'lobby';
    players.clear();
    if (ch != null) {
      try {
        await ch.untrack();
      } catch (_) {}
      try {
        await Supabase.instance.client.removeChannel(ch);
      } catch (_) {}
    }
    notifyListeners();
  }
}

/// Random numbers for minigames: the match's shared seed in a multiplayer room.
math.Random mpRng() => Mp.instance.rng();
