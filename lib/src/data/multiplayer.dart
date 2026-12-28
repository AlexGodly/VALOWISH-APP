// 23.0: Multiplayer rooms for Minigames and Gambling. 35.0: a party that stays
// together between games.
//
// A party is a Supabase Realtime channel (`vwmp-<CODE>`): players show up with
// presence, and the leader's choices, the start signal and everyone's scores
// travel as broadcast messages. Nothing is stored on the server. Everyone pays
// the entry fee from their own WishCoins when the match starts, and the
// winner (or winners, splitting it) adds the pot to their own.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'people.dart' show nameOf;

class MpPlayer {
  MpPlayer(this.name, {this.ready = false, this.host = false, this.joined = 0, this.pfp = ''});
  final String name, pfp;
  final bool ready, host;
  final int joined;
}

/// Tournament chips for gambling rooms.
const kMpChips = 10000;

/// How long a gambling tournament lasts.
const kMpGambleSeconds = 180;

/// How long anyone has to finish a minigame before the results close.
const kMpMiniSeconds = 300;

/// The countdown before a match.
const kMpIntroSeconds = 5;

/// Someone whose connection drops has this long to come back in a match.
const kMpGraceSeconds = 12;

/// How a match ended.
class MpResult {
  const MpResult({required this.game, required this.name, required this.fee, required this.pot, required this.ranking, required this.scores, required this.done, required this.winners, required this.change});
  final String game, name;
  final int fee, pot;
  final List<String> ranking, winners;
  final Map<String, int> scores;

  /// Who finished (the others left or ran out of time).
  final Set<String> done;

  /// What it did to your WishCoins.
  final int change;
  bool get gamble => game.startsWith('gamble:');
  int get share => winners.isEmpty ? fee : pot ~/ winners.length;
}

class Mp extends ChangeNotifier {
  Mp._();
  static final Mp instance = Mp._();

  /// For tests: a party without a connection.
  @visibleForTesting
  Mp.offline(this.me, {this.isHost = false}) {
    _offline = true;
    ready = isHost;
  }
  bool _offline = false;

  RealtimeChannel? _ch;
  String code = '', me = '', pfp = '';
  bool isHost = false, ready = false, connected = false;

  /// What the party plays: 'mini:<id>' or 'gamble:<id>', its name, the fee and the size.
  String game = '', gameName = '';
  int fee = 1000, maxPlayers = 4;

  final Map<String, MpPlayer> players = {};

  /// 'lobby' or 'playing'.
  String state = 'lobby';

  /// The others are in a match you joined too late for.
  bool roomBusy = false;
  int seed = 0, startAt = 0;
  List<String> starters = [];
  final Map<String, int> scores = {};
  final Set<String> finished = {};
  int chips = kMpChips;

  /// The last match, and how many each player won in this party.
  MpResult? last;
  final Map<String, int> wins = {};
  int played = 0;

  /// Who was invited: 'sent', 'no' or '' (failed).
  final Map<String, String> invited = {};

  /// Why you are not in the party anymore, or what just changed in it.
  String? error, news;
  bool _seenHost = false;
  Timer? _clock, _scoreSend, _hostGone, _empty;
  final Map<String, int> _gone = {};

  bool get inRoom => _ch != null || _offline;
  bool get playing => state == 'playing';
  bool get intro => playing && DateTime.now().millisecondsSinceEpoch < startAt;
  bool get tournament => playing && game.startsWith('gamble:') && !finished.contains(me);
  bool playingMini(String id) => playing && game == 'mini:$id' && !finished.contains(me);
  int get pot => fee * starters.length;
  String get leader => players.values.where((p) => p.host).firstOrNull?.name ?? '';
  List<MpPlayer> get byJoin => players.values.toList()..sort((a, b) => a.joined != b.joined ? a.joined.compareTo(b.joined) : a.name.compareTo(b.name));
  bool get allReady => players.length >= 2 && players.values.every((p) => p.ready || p.host);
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

  Future<void> open(String roomCode, String name, {required bool host, String? gameKey, String? title, int? entry, int? size, String picture = ''}) async {
    await leave();
    code = roomCode.toUpperCase().trim();
    me = name;
    pfp = picture;
    isHost = host;
    ready = host;
    _seenHost = host;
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
      ..onBroadcast(event: 'cfg', callback: (m) => onCfg(_body(m)))
      ..onBroadcast(event: 'hello', callback: (_) => _sendCfg())
      ..onBroadcast(event: 'start', callback: (m) => onStart(_body(m)))
      ..onBroadcast(event: 'score', callback: (m) => onScore(_body(m)))
      ..onBroadcast(event: 'crown', callback: (m) => onCrown(_body(m)))
      ..onBroadcast(event: 'kick', callback: (m) {
        if ('${_body(m)['u']}' == me && !isHost) _out('The leader removed you from the party.');
      })
      ..subscribe((status, err) async {
        if (_ch != ch) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          connected = true;
          error = null;
          await _track(joined);
          if (isHost) {
            _sendCfg();
          } else {
            _send('hello', {'u': me});
            // Nobody there: a wrong code, or everyone left.
            _empty?.cancel();
            _empty = Timer(const Duration(seconds: 7), () {
              if (_ch == ch && !_seenHost) _out('That party doesn\'t exist anymore. Check the code, or start your own.');
            });
          }
          notifyListeners();
        } else if (status == RealtimeSubscribeStatus.channelError || status == RealtimeSubscribeStatus.timedOut) {
          error = 'Couldn\'t reach the party. Check your connection.';
          notifyListeners();
        }
      });
    notifyListeners();
  }

  /// Out of the party, with the reason.
  Future<void> _out(String why) async {
    await leave();
    error = why;
    notifyListeners();
  }

  Map _body(Map m) => m['payload'] is Map ? m['payload'] as Map : m;

  int _joined = 0;
  Future<void> _track([int? joined]) async {
    if (joined != null && _joined == 0) _joined = joined;
    try {
      await _ch?.track({'u': me, 'ready': ready, 'host': isHost, 't': _joined, 'p': pfp});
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
          next[n] = MpPlayer(n, ready: j['ready'] == true || (prev?.ready ?? false), host: j['host'] == true || (prev?.host ?? false), joined: prev == null ? t : math.min(t, prev.joined), pfp: '${j['p'] ?? prev?.pfp ?? ''}');
        }
      }
    } catch (_) {}
    onPlayers(next);
  }

  /// Who is in the party now.
  void onPlayers(Map<String, MpPlayer> next) {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final p in players.keys) {
      if (!next.containsKey(p)) _gone.putIfAbsent(p, () => now);
    }
    for (final p in next.keys) {
      _gone.remove(p);
      invited.remove(p);
    }
    players
      ..clear()
      ..addAll(next);
    final hosts = [for (final p in byJoin) if (p.host) p];
    if (hosts.isNotEmpty) {
      _seenHost = true;
      _hostGone?.cancel();
      _hostGone = null;
      // Two leaders (a crown passed while someone was reconnecting): the first in stays.
      if (isHost && hosts.length > 1 && hosts.first.name != me) {
        isHost = false;
        ready = false;
        _track();
      }
    } else if (_seenHost && !isHost && players.isNotEmpty) {
      // The leader is gone: whoever joined first takes over.
      _hostGone ??= Timer(const Duration(seconds: 5), () {
        _hostGone = null;
        if (inRoom && leader.isEmpty && byJoin.firstOrNull?.name == me) _lead('The leader left: you lead the party now.');
      });
    }
    if (!isHost && !playing && players.length > maxPlayers && hosts.isNotEmpty && game.isNotEmpty) {
      final l = [...hosts.take(1), for (final p in byJoin) if (!p.host) p];
      if (l.indexWhere((p) => p.name == me) >= maxPlayers) {
        _out('That party is full.');
        return;
      }
    }
    if (isHost) _sendCfg();
    _checkDone();
    notifyListeners();
  }

  void _lead(String why) {
    isHost = true;
    ready = true;
    roomBusy = false;
    news = why;
    _track();
    _sendCfg();
    notifyListeners();
  }

  // ---------------------------------------------------------------- what the leader decides, live

  void _sendCfg() {
    if (!isHost) return;
    _send('cfg', {'game': game, 'name': gameName, 'fee': fee, 'max': maxPlayers, 'state': state, 'by': me});
  }

  void setGame(String key, String name) {
    if (!isHost || playing || key == game) return;
    game = key;
    gameName = name;
    _sendCfg();
    notifyListeners();
  }

  void setFee(int v) {
    if (!isHost || playing) return;
    fee = v.clamp(0, 10000000);
    _sendCfg();
    notifyListeners();
  }

  void setSize(int v) {
    if (!isHost || playing) return;
    maxPlayers = v.clamp(math.max(2, players.length), 8);
    _sendCfg();
    notifyListeners();
  }

  void onCfg(Map j) {
    if (isHost) return;
    final g = '${j['game'] ?? ''}', f = (j['fee'] as num?)?.toInt() ?? fee;
    roomBusy = j['state'] == 'playing' && !playing;
    if (playing) return;
    final first = game.isEmpty;
    // You said ready for another game or another fee: you decide again.
    if (!first && (g != game || f != fee)) {
      news = g != game ? 'The leader picked ${j['name']}' : f == 0 ? 'The entry is free now' : 'The entry fee is ${_n(f)} WishCoins now';
      if (ready) {
        ready = false;
        _track();
      }
    }
    game = g;
    gameName = '${j['name'] ?? ''}';
    fee = f;
    maxPlayers = (j['max'] as num?)?.toInt() ?? maxPlayers;
    notifyListeners();
  }

  static String _n(int v) => v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

  /// Leader: hand the crown to someone else.
  void crown(String to) {
    if (!isHost || !players.containsKey(to) || to == me) return;
    _send('crown', {'to': to});
    if (_offline) onCrown({'to': to});
  }

  void onCrown(Map j) {
    final to = '${j['to'] ?? ''}';
    if (to == me) {
      _lead('You lead the party now.');
    } else if (isHost) {
      isHost = false;
      ready = false;
      news = '${nameOf(to)} leads the party now';
      _track();
      notifyListeners();
    } else {
      news = '${nameOf(to)} leads the party now';
      notifyListeners();
    }
  }

  void kick(String who) {
    if (isHost && who != me) _send('kick', {'u': who});
  }

  Future<void> setReady(bool v) async {
    ready = v;
    final p = players[me];
    if (p != null) players[me] = MpPlayer(me, ready: v, host: p.host, joined: p.joined, pfp: p.pfp);
    if (v) news = null;
    notifyListeners();
    await _track();
  }

  /// Leader: start once everyone is ready. Returns an error to show, or null.
  String? hostStart() {
    if (!isHost || playing) return null;
    if (game.isEmpty) return 'Pick a game first.';
    final list = byJoin;
    if (list.length < 2) return 'You need at least 2 players.';
    if (!allReady) return 'Wait until everyone is ready.';
    final m = {'seed': math.Random().nextInt(1 << 31), 'game': game, 'name': gameName, 'fee': fee, 'players': [for (final p in list.take(maxPlayers)) p.name]};
    _send('start', m);
    if (_offline) onStart(m);
    return null;
  }

  // ---------------------------------------------------------------- the match

  /// The fee is taken when the match starts, the winnings come at the end.
  void Function(int fee)? pay;
  void Function(int won)? collect;
  void Function(int fee)? refund;

  void onStart(Map j) {
    if (state == 'playing') return;
    final l = [for (final x in (j['players'] as List? ?? const [])) '$x'];
    if (!l.contains(me)) {
      roomBusy = true;
      notifyListeners();
      return;
    }
    // What you said ready to is what you play and pay.
    if (!isHost && (!ready || (j['fee'] as num?)?.toInt() != fee || '${j['game']}' != game)) return;
    starters = l;
    seed = (j['seed'] as num?)?.toInt() ?? 0;
    // Counted from now on each device, so a clock that is wrong doesn't matter.
    startAt = DateTime.now().millisecondsSinceEpoch + kMpIntroSeconds * 1000;
    scores
      ..clear()
      ..addEntries([for (final p in starters) MapEntry(p, game.startsWith('gamble:') ? kMpChips : 0)]);
    finished.clear();
    _gone.clear();
    chips = kMpChips;
    state = 'playing';
    news = null;
    last = null;
    pay?.call(fee);
    _sendCfg();
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (secondsLeft <= 0) {
        if (!finished.contains(me)) submit(game.startsWith('gamble:') ? chips : scores[me] ?? 0, final_: true);
        _checkDone(force: true);
      } else {
        _checkDone();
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
      _send('score', {'u': me, 's': score, 'f': true, 'm': seed});
      _checkDone();
      notifyListeners();
      return;
    }
    // Live updates at most twice a second.
    _scoreSend ??= Timer(const Duration(milliseconds: 500), () {
      _scoreSend = null;
      _send('score', {'u': me, 's': scores[me] ?? 0, 'f': finished.contains(me), 'm': seed});
      notifyListeners();
    });
  }

  void onScore(Map j) {
    final u = '${j['u'] ?? ''}';
    if (!playing || !starters.contains(u) || (j['m'] != null && j['m'] != seed)) return;
    // Your own comes back too, and a late live score never replaces a final one.
    if (u == me || (finished.contains(u) && j['f'] != true)) return;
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

  bool _left(String p) {
    if (players.containsKey(p)) return false;
    final t = _gone[p];
    return t == null || DateTime.now().millisecondsSinceEpoch - t > kMpGraceSeconds * 1000;
  }

  /// Everyone finished (or left, or time ran out): pay the winners.
  void _checkDone({bool force = false}) {
    if (state != 'playing' || intro) return;
    final waiting = starters.where((p) => !finished.contains(p) && (p == me || !_left(p)));
    if (waiting.isNotEmpty && !force) return;
    _clock?.cancel();
    final w = winners;
    // Nobody scored: everyone gets their entry back.
    final back = w.isEmpty ? fee : (w.contains(me) ? pot ~/ w.length : 0);
    last = MpResult(game: game, name: gameName, fee: fee, pot: pot, ranking: ranking, scores: {...scores}, done: {...finished}, winners: w, change: back - fee);
    played++;
    for (final p in w) {
      wins[p] = (wins[p] ?? 0) + 1;
    }
    state = 'lobby';
    roomBusy = false;
    ready = isHost;
    _track();
    _sendCfg();
    if (back > 0) w.isEmpty ? refund?.call(back) : collect?.call(back);
  }

  /// Players with the top final score (players who never finished score 0).
  List<String> get winners {
    if (starters.isEmpty) return const [];
    int s(String p) => finished.contains(p) ? (scores[p] ?? 0) : 0;
    final best = starters.map(s).reduce(math.max);
    if (best <= 0) return const [];
    return [for (final p in starters) if (s(p) == best) p];
  }

  List<String> get ranking {
    int s(String p) => playing && !finished.contains(p) && _left(p) ? -1 : scores[p] ?? 0;
    return [...starters]..sort((a, b) => s(b).compareTo(s(a)));
  }

  /// Something about the party changed outside of it (an invite).
  void touch() => notifyListeners();

  void setNews(String? v) {
    news = v;
    notifyListeners();
  }

  void closeResult() {
    last = null;
    notifyListeners();
  }

  Future<void> leave() async {
    for (final t in [_clock, _scoreSend, _hostGone, _empty]) {
      t?.cancel();
    }
    _clock = _scoreSend = _hostGone = _empty = null;
    final ch = _ch;
    // The one who joined next leads from here.
    if (ch != null && isHost) {
      final next = byJoin.where((p) => p.name != me).firstOrNull;
      if (next != null) _send('crown', {'to': next.name});
    }
    _ch = null;
    _offline = false;
    connected = isHost = ready = roomBusy = _seenHost = false;
    code = '';
    state = 'lobby';
    news = null;
    last = null;
    played = 0;
    _joined = 0;
    starters = [];
    for (final m in [players, scores, wins, invited, _gone]) {
      m.clear();
    }
    finished.clear();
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

/// Random numbers for minigames: the match's shared seed in a multiplayer match.
math.Random mpRng() => Mp.instance.rng();
