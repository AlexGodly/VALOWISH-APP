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

import '../games/board_list.dart';
import '../games/board_match.dart';
import 'people.dart' show nameOf;
import 'together.dart';

class MpPlayer {
  MpPlayer(this.name, {this.ready = false, this.host = false, this.joined = 0, this.pfp = '', this.v = 45});

  /// Their VALOWISH: playing together needs 45 or newer.
  final int v;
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

/// 46.0: a table game at most.
const kMpBoardSeconds = 45 * 60;

/// The countdown before a match.
const kMpIntroSeconds = 5;

/// Someone whose connection drops has this long to come back in a match.
const kMpGraceSeconds = 12;

/// 41.0: who the party plays with.
const kMpModes = [
  ('friends', 'Friends only', 'Your party, nobody else'),
  ('players', 'Find players', 'Alone or as a party, against whoever is looking'),
  ('bots', 'Play with bots', 'Start right away, no waiting'),
];

/// Everyone for themselves, two teams, or your party together against the bots.
const kMpFormats = [
  ('ffa', 'Free for all', 'Everyone for themselves'),
  ('teams', 'Two teams', 'The better average wins'),
  ('coop', 'Together against bots', 'Your party on one team'),
];

/// The bots' names: they are always shown as bots.
const kMpBots = ['Pixel', 'Orbit', 'Rusty', 'Nimbus', 'Cobalt', 'Tango', 'Marble', 'Echo'];
const kMpBotLevels = ['Easy', 'Normal', 'Hard'];
bool isBot(String name) => name.startsWith('bot:');

/// 42.0: with bots a match can cost up to this much.
const kMpBotFee = 5000;

/// What the bots put in the pot, all of them together: a part of your entry that
/// grows with how good they are, or in a free match a small prize.
int mpBotPot(int fee, int level) => fee > 0 ? (fee * const [0.4, 1.0, 2.5][level.clamp(0, 2)]).round() : const [100, 250, 600][level.clamp(0, 2)];

/// "Any entry": the most you'd pay.
const kMpAnyFees = [1000, 5000, 25000];

/// The XP of a match: for playing it, for how well you did (against your best,
/// and against the others), and for winning. A match with real people gives more.
int mpXp({required int score, required int base, required int place, required int of, required bool won, required bool gamble, required bool people}) {
  // Chips you never played with aren't a performance.
  if (score <= 0 || (gamble && score == kMpChips)) return 500;
  final did = (gamble ? (score - kMpChips) / kMpChips : score / math.max(1, base)).clamp(0.0, 1.6);
  final beat = of < 2 ? 0.0 : (of - 1 - place) / (of - 1);
  final x = 1000 + 4000 * did + 2000 * beat + (won ? 4000 : 0);
  return (x * (people ? 1.25 : 1) / 50).round() * 50;
}

/// Someone looking for a match, as everyone looking sees it.
class MpTicket {
  const MpTicket({required this.user, required this.code, required this.game, required this.any, required this.fee, required this.size, required this.n, required this.at, this.format = 'ffa', this.upTo = 0});
  factory MpTicket.from(Map j) => MpTicket(
        user: '${j['u'] ?? ''}',
        code: '${j['c'] ?? ''}',
        game: '${j['g'] ?? ''}',
        any: j['any'] == true,
        fee: (j['fee'] as num?)?.toInt() ?? 0,
        size: (j['size'] as num?)?.toInt() ?? 4,
        n: (j['n'] as num?)?.toInt() ?? 1,
        at: (j['t'] as num?)?.toInt() ?? 0,
        format: '${j['f'] ?? 'ffa'}',
        upTo: (j['uf'] as num?)?.toInt() ?? 0,
      );
  final String user, code, game, format;
  final bool any;
  final int fee, size, n, at;

  /// Any entry is fine up to this much (0: only [fee]).
  final int upTo;
  Map<String, dynamic> toJson() => {'u': user, 'c': code, 'g': game, 'any': any, 'fee': fee, 'size': size, 'n': n, 't': at, 'f': format, if (upTo > 0) 'uf': upTo};
}

/// What [code] does next, worked out the same way on every device from who is
/// looking: join someone's party, change to the game or the entry they want, or
/// wait. [fee] is -1 when the entry stays.
({String join, String game, int fee}) mpMatch(List<MpTicket> all, String code) {
  final l = [...all]..sort((a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.code.compareTo(b.code));
  final taken = <String>{};
  for (final a in l) {
    if (taken.contains(a.code)) continue;
    var room = a.n;
    // A party open to any game plays the one its first match asked for, and one
    // open to any entry pays what the first with a set entry asked for.
    var game = a.any ? '' : a.game;
    int? fee = a.upTo > 0 ? null : a.fee;
    var most = a.upTo > 0 ? a.upTo : 1 << 30;
    int pays() => fee ?? math.min(1000, most);
    for (final b in l) {
      if (b.code == a.code || taken.contains(b.code) || (b.at != a.at ? b.at < a.at : b.code.compareTo(a.code) < 0)) continue;
      final f = b.upTo > 0 ? null : b.fee, top = b.upTo > 0 ? math.min(most, b.upTo) : most;
      if (fee != null && f != null && f != fee) continue;
      if ((fee ?? f ?? 0) > top) continue;
      if (b.format != a.format || room + b.n > a.size) continue;
      if (!b.any && game.isNotEmpty && b.game != game) continue;
      if (!b.any && game.isEmpty) game = b.game;
      fee ??= f;
      most = top;
      room += b.n;
      taken.add(b.code);
      if (b.code == code) return (join: (b.any || a.game == b.game) && a.fee == pays() ? a.code : '', game: '', fee: -1);
    }
    if (a.code == code) return (join: '', game: a.any && game.isNotEmpty && game != a.game ? game : '', fee: a.upTo > 0 && pays() != a.fee ? pays() : -1);
    taken.add(a.code);
  }
  return (join: '', game: '', fee: -1);
}

/// Two even teams: 0, 1, 1, 0, 0, 1… or people against bots.
Map<String, int> mpTeams(List<String> names, String format) => switch (format) {
      'coop' => {for (final n in names) n: isBot(n) ? 1 : 0},
      'teams' => {for (final (i, n) in names.indexed) n: ((i + 1) ~/ 2).isEven ? 0 : 1},
      _ => const {},
    };

/// A bot's score [sec] seconds into a match. Every device works out the same one
/// from the match's seed, so nothing has to be sent.
int mpBotScore(String name, {required int seed, required bool gamble, required int base, required int level, required double sec, bool end = false}) {
  final r = math.Random(seed ^ name.codeUnits.fold(7, (a, c) => (a * 31 + c) & 0x3FFFFFFF));
  if (gamble) {
    var chips = kMpChips;
    final win = const [0.44, 0.47, 0.5][level.clamp(0, 2)];
    for (var t = 5.0; t <= (end ? kMpGambleSeconds : sec); t += 4 + r.nextInt(5)) {
      final bet = math.max(100, (chips * (0.05 + r.nextDouble() * 0.2)) ~/ 100 * 100);
      if (chips < 100) break;
      chips += r.nextDouble() < win ? bet : -math.min(bet, chips);
    }
    return chips;
  }
  final top = math.max(1, (base * const [0.55, 0.8, 1.05][level.clamp(0, 2)] * (0.75 + r.nextDouble() * 0.5)).round());
  final takes = 28 + r.nextDouble() * 45;
  return end || sec >= takes ? top : (top * math.max(0, sec) / takes).floor();
}

/// How a match ended.
class MpResult {
  const MpResult({required this.game, required this.name, required this.fee, required this.pot, required this.ranking, required this.scores, required this.done, required this.winners, required this.change, this.teams = const {}, this.xp = 0});

  /// Which team everyone was on (empty: everyone for themselves).
  final Map<String, int> teams;
  final String game, name;
  final int fee, pot;
  final List<String> ranking, winners;
  final Map<String, int> scores;

  /// Who finished (the others left or ran out of time).
  final Set<String> done;

  /// What it did to your WishCoins.
  final int change;

  /// The XP you got for it.
  final int xp;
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
  int fee = 1000, maxPlayers = 5;

  final Map<String, MpPlayer> players = {};

  // 41.0: who the party plays with, and the bots in it.
  String mode = 'friends', format = 'ffa';

  /// 45.0: everyone in the same round, and who pays (kTgBanks).
  bool together = false;
  String bank = 'house';

  /// Whether the game picked is played that way.
  bool get asOne => together && canTogether(game);

  /// The match everyone is in together.
  TgTable? table;
  TgRange? range;
  bool get sharing => table != null || range != null;

  /// 46.0: the table game everyone is at, and what it needs to start.
  BoardTable? board;
  static BoardInfo? boardOf(String game) => game.startsWith('mini:') ? kBoards[game.substring(5)] : null;
  Future<BoardStuff?> Function(BoardInfo i)? boardStuff;
  int botLevel = 1;
  List<String> bots = [];

  /// Looking for players: any game is fine, and bots come in when nobody does.
  bool anyGame = true, fillBots = true;

  /// 42.0: any entry up to this much is fine (0: only the one picked).
  int anyFee = 0;
  bool searching = false;
  int searchSince = 0, lookingNow = 0, _arrivedAt = 0, _hadPeople = 1;
  RealtimeChannel? _queue;
  Timer? _queueTick;
  bool _fromQueue = false;
  Map<String, int> teams = {};
  int _paid = 0, _botBase = 7;

  /// A game's usual good score for the bots (your best at it, when you have one).
  int Function(String game)? botBase;

  /// Someone you blocked never ends up in your party through the search.
  bool Function(String user)? isBlocked;

  /// Every game that can be played, for a party that takes any.
  List<(String, String)> Function()? allGames;

  /// Alone with bots: no connection at all.
  bool get local => _offline;
  List<MpPlayer> get people => [for (final p in byJoin) if (!isBot(p.name)) p];

  /// What a match costs you. With bots there is a limit.
  int get entry => playing ? _paid : bots.isEmpty ? fee : math.min(fee, kMpBotFee);

  /// What the winner of the next match would get.
  int potOf(int people) => entry * people + (bots.isEmpty ? 0 : mpBotPot(entry, botLevel));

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
  int get pot {
    final people = starters.where((p) => !isBot(p)).length;
    return _paid * people + (people < starters.length ? mpBotPot(_paid, botLevel) : 0);
  }
  String get leader => players.values.where((p) => p.host).firstOrNull?.name ?? '';
  List<MpPlayer> get byJoin => players.values.toList()..sort((a, b) => a.joined != b.joined ? a.joined.compareTo(b.joined) : a.name.compareTo(b.name));
  bool get allReady => players.length >= 2 && readyAll;
  bool get readyAll => players.values.every((p) => p.ready || p.host);
  int get secondsLeft {
    final total = board != null ? kMpBoardSeconds : range != null ? TgRange.length ~/ 1000 + 2 : table != null ? table!.length ~/ 1000 + 2 : game.startsWith('gamble:') ? kMpGambleSeconds : kMpMiniSeconds;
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

  Future<void> open(String roomCode, String name, {required bool host, String? gameKey, String? title, int? entry, int? size, String picture = '', bool local = false, bool queued = false}) async {
    await leave(quiet: queued);
    code = roomCode.toUpperCase().trim();
    me = name;
    pfp = picture;
    isHost = host;
    ready = host || queued;
    _fromQueue = queued;
    _seenHost = host;
    error = null;
    if (host) {
      game = gameKey ?? '';
      gameName = title ?? '';
      fee = entry ?? 1000;
      maxPlayers = size ?? 5;
    } else {
      game = '';
      gameName = '';
    }
    if (local) {
      _offline = connected = true;
      onPlayers({me: MpPlayer(me, ready: true, host: true, joined: 1, pfp: pfp)});
      return;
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
      ..onBroadcast(event: 'tg', callback: (m) => onTogether(_body(m)))
      ..onBroadcast(event: 'bd', callback: (m) {
        final j = _body(m);
        if (playing && j['m'] == seed && '${j['u']}' != me) board?.on(j);
      })
      ..onBroadcast(event: 'crown', callback: (m) => onCrown(_body(m)))
      ..onBroadcast(event: 'move', callback: (m) {
        // The leader found a match: the whole party goes there.
        final to = '${_body(m)['c'] ?? ''}';
        if (!isHost && to.isNotEmpty && _body(m)['by'] == leader) open(to, me, host: false, picture: pfp, queued: true);
      })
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
      await _ch?.track({'u': me, 'ready': ready, 'host': isHost, 't': _joined, 'p': pfp, 'v': 46});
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
          next[n] = MpPlayer(n, ready: j['ready'] == true || (prev?.ready ?? false), host: j['host'] == true || (prev?.host ?? false), joined: prev == null ? t : math.min(t, prev.joined), pfp: '${j['p'] ?? prev?.pfp ?? ''}', v: (j['v'] as num?)?.toInt() ?? 0);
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
    final before = {for (final p in players.keys) if (!isBot(p)) p};
    players
      ..clear()
      ..addAll({for (final e in next.entries) if (!isBot(e.key)) e.key: e.value});
    if (isHost && !playing) {
      // People come before bots.
      final room = math.max(0, maxPlayers - players.length);
      if (bots.length > room) bots = bots.take(room).toList();
      final came = players.keys.where((p) => !before.contains(p) && p != me);
      if (came.isNotEmpty) _arrivedAt = DateTime.now().millisecondsSinceEpoch;
      for (final p in came) {
        if (_fromQueue || searching) {
          if (isBlocked?.call(p) ?? false) kick(p);
        }
      }
      if (searching) _trackQueue();
    }
    _fitSeats();
    _addBots();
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
        if (inRoom && leader.isEmpty && people.firstOrNull?.name == me) _lead('The leader left: you lead the party now.');
      });
    }
    if (!isHost && !playing && people.length > maxPlayers && hosts.isNotEmpty && game.isNotEmpty) {
      final l = [...hosts.take(1), for (final p in people) if (!p.host) p];
      if (l.indexWhere((p) => p.name == me) >= maxPlayers) {
        _out(_fromQueue ? 'That match filled up before you got in. Search again.' : 'That party is full.');
        return;
      }
    }
    if (isHost) _sendCfg();
    _checkDone();
    notifyListeners();
  }

  /// 46.0: a table game has a number of seats: bots take the ones nobody has.
  void _fitSeats() {
    final b = boardOf(game);
    if (!isHost || playing || b == null) return;
    if (maxPlayers > b.seats.last) maxPlayers = math.max(people.length, b.seats.last);
    final n = math.max(1, people.length);
    if (mode == 'bots') {
      final all = b.fit(math.max(2, n + math.max(1, bots.length)));
      bots = [for (final x in kMpBots.take(math.max(0, all - n))) 'bot:${x.toLowerCase()}'];
    } else if (n >= 2 && !searching) {
      bots = [for (final x in kMpBots.take(math.max(0, b.fit(n) - n))) 'bot:${x.toLowerCase()}'];
    }
    if (n + bots.length > maxPlayers) maxPlayers = math.min(8, n + bots.length);
  }

  void _addBots() {
    players.removeWhere((k, _) => isBot(k));
    for (final (i, b) in bots.indexed) {
      players[b] = MpPlayer(b, ready: true, joined: 9000000000000000 + i);
    }
  }

  /// Leader: how many bots play along.
  void setBots(int n) {
    if ((inRoom && !isHost) || playing) return;
    final int room = math.max<int>(0, maxPlayers - math.max<int>(1, people.length));
    bots = [for (final b in kMpBots.take(n.clamp(0, room))) 'bot:${b.toLowerCase()}'];
    if (bots.isEmpty && format == 'coop') format = 'ffa';
    _fitSeats();
    if (inRoom) _addBots();
    _sendCfg();
    notifyListeners();
  }

  void removeBot(String b) {
    if (!isHost || playing) return;
    bots = [for (final x in bots) if (x != b) x];
    if (bots.isEmpty && format == 'coop') format = 'ffa';
    _fitSeats();
    _addBots();
    _sendCfg();
    notifyListeners();
  }

  void setMode(String m) {
    if ((inRoom && !isHost) || playing || m == mode) return;
    stopSearch();
    mode = m;
    if (m != 'bots' && format == 'coop') format = 'ffa';
    final room = maxPlayers - math.max<int>(1, people.length);
    setBots(m == 'bots' ? math.max<int>(1, room) : 0);
  }

  void setFormat(String f) {
    if ((inRoom && !isHost) || playing) return;
    format = f;
    _sendCfg();
    notifyListeners();
  }

  /// Leader: the same round for everyone ('house' or 'pot' pays), or each your
  /// own ('').
  void setTogether(String b) {
    if ((inRoom && !isHost) || playing || searching) return;
    together = b.isNotEmpty;
    if (b.isNotEmpty) bank = b;
    _sendCfg();
    notifyListeners();
  }

  void setBotLevel(int l) {
    if ((inRoom && !isHost) || playing) return;
    botLevel = l;
    _sendCfg();
    notifyListeners();
  }

  // ---------------------------------------------------------------- looking for players

  /// Leader: everyone looking shares one presence channel; nothing is stored.
  /// Returns what's wrong, or null.
  String? startSearch() {
    if (!isHost || playing || searching || _offline) return null;
    if (!readyAll) return 'Wait until everyone in your party is ready.';
    if (people.length >= maxPlayers) return 'Your party is full: start the game, or make it bigger.';
    if (anyGame) {
      final l = [for (final g in allGames?.call() ?? const <(String, String)>[]) if (!together || canTogether(g.$1)) g];
      if (l.isNotEmpty) {
        final g = l[math.Random().nextInt(l.length)];
        game = g.$1;
        gameName = g.$2;
      }
    }
    setBots(0);
    searching = true;
    searchSince = DateTime.now().millisecondsSinceEpoch;
    _arrivedAt = 0;
    _hadPeople = people.length;
    lookingNow = 0;
    final q = Supabase.instance.client.channel('vwmp-looking', opts: RealtimeChannelConfig(key: code));
    _queue = q;
    q
      ..onPresenceSync((_) => _lookQueue())
      ..subscribe((status, _) {
        if (_queue == q && status == RealtimeSubscribeStatus.subscribed) _trackQueue();
      });
    _queueTick = Timer.periodic(const Duration(seconds: 1), (_) => _searchBeat());
    _sendCfg();
    notifyListeners();
    return null;
  }

  Future<void> _trackQueue() async {
    try {
      await _queue?.track(MpTicket(user: me, code: code, game: game, any: anyGame, fee: fee, size: maxPlayers, n: people.length, at: searchSince, format: asOne ? '$format+$bank' : format, upTo: anyFee).toJson());
    } catch (_) {}
  }

  void _lookQueue() {
    final q = _queue;
    if (q == null || !searching) return;
    final l = <String, MpTicket>{};
    try {
      for (final st in q.presenceState()) {
        for (final p in st.presences) {
          final t = MpTicket.from(p.payload);
          if (t.code.isNotEmpty && !(isBlocked?.call(t.user) ?? false)) l[t.code] = t;
        }
      }
    } catch (_) {}
    lookingNow = l.values.fold(0, (a, t) => a + t.n);
    final next = mpMatch(l.values.toList(), code);
    if (next.join.isNotEmpty && _arrivedAt == 0) {
      _send('move', {'c': next.join, 'by': me});
      final to = next.join;
      // The others hear about it before the party closes.
      Future.delayed(const Duration(milliseconds: 350), () {
        if (searching) open(to, me, host: false, picture: pfp, queued: true);
      });
      return;
    }
    if (next.fee >= 0 && next.fee != fee) {
      fee = next.fee;
      _trackQueue();
      _sendCfg();
    }
    if (next.game.isNotEmpty) {
      final g = (allGames?.call() ?? const <(String, String)>[]).where((x) => x.$1 == next.game).firstOrNull;
      if (g != null) {
        game = g.$1;
        gameName = g.$2;
        _trackQueue();
        _sendCfg();
      }
    }
    notifyListeners();
  }

  /// Once a second while looking: starts when it's full, a little after the last
  /// person came, or with bots when nobody does.
  void _searchBeat() {
    if (!searching || !isHost) return;
    final now = DateTime.now().millisecondsSinceEpoch, n = people.length;
    final since = _arrivedAt == 0 ? 0 : (now - _arrivedAt) ~/ 1000;
    if (n >= 2 && readyAll && _arrivedAt > 0 && (boardOf(game)?.seats.contains(n) ?? true) && (n >= maxPlayers ? since >= 2 : since >= 10)) {
      hostStart();
    } else if (fillBots && n <= _hadPeople && now - searchSince > 40000) {
      stopSearch();
      setBots(maxPlayers - n);
      news = entry < fee ? 'Nobody else was looking, so bots joined. The entry is ${_n(entry)} WishCoins with them.' : 'Nobody else was looking, so bots joined.';
      hostStart();
    }
    notifyListeners();
  }

  void stopSearch() {
    if (!searching) return;
    searching = false;
    _queueTick?.cancel();
    _queueTick = null;
    final q = _queue;
    _queue = null;
    if (q != null) {
      () async {
        try {
          await q.untrack();
        } catch (_) {}
        try {
          await Supabase.instance.client.removeChannel(q);
        } catch (_) {}
      }();
    }
    _sendCfg();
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
    _send('cfg', {'game': game, 'name': gameName, 'fee': fee, 'max': maxPlayers, 'state': state, 'by': me, 'mode': mode, 'bots': bots, 'lv': botLevel, 'fmt': format, 'look': searching, if (together) 'tg': bank});
  }

  void setGame(String key, String name) {
    if ((inRoom && !isHost) || playing || searching || key == game) return;
    final was = boardOf(game) != null;
    game = key;
    gameName = name;
    if (was && mode != 'bots') bots = [];
    _fitSeats();
    if (inRoom) _addBots();
    _sendCfg();
    notifyListeners();
  }

  void setFee(int v) {
    if ((inRoom && !isHost) || playing || searching) return;
    fee = v.clamp(0, 10000000);
    _sendCfg();
    notifyListeners();
  }

  void setSize(int v) {
    if ((inRoom && !isHost) || playing || searching) return;
    maxPlayers = v.clamp(math.max(2, people.length), 8);
    // With bots, a bigger party means more of them.
    if (mode == 'bots') setBots(maxPlayers - math.max(1, people.length));
    _fitSeats();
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
      // Found through the search with "any": this is what you said yes to.
      final fine = _fromQueue && (g == game || anyGame) && (f == fee || (anyFee > 0 && f <= anyFee));
      if (ready && !fine) {
        ready = false;
        _track();
      }
    }
    game = g;
    gameName = '${j['name'] ?? ''}';
    fee = f;
    mode = '${j['mode'] ?? 'friends'}';
    format = '${j['fmt'] ?? 'ffa'}';
    together = j['tg'] != null;
    if (together) bank = '${j['tg']}';
    botLevel = (j['lv'] as num?)?.toInt() ?? 1;
    searching = j['look'] == true;
    bots = [for (final b in (j['bots'] as List? ?? const [])) if (isBot('$b')) '$b'];
    _addBots();
    maxPlayers = (j['max'] as num?)?.toInt() ?? maxPlayers;
    notifyListeners();
  }

  static String _n(int v) => v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

  /// Leader: hand the crown to someone else.
  void crown(String to) {
    if (!isHost || !players.containsKey(to) || to == me || isBot(to)) return;
    stopSearch();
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
    if (isBot(who)) return removeBot(who);
    if (isHost && who != me) _send('kick', {'u': who});
  }

  Future<void> setReady(bool v) async {
    ready = v;
    final p = players[me];
    if (p != null) players[me] = MpPlayer(me, ready: v, host: p.host, joined: p.joined, pfp: p.pfp, v: p.v);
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
    final b = boardOf(game);
    if (b != null && !b.seats.contains(list.length)) {
      return people.length > b.seats.last ? '${b.title} is for ${b.seats.last} at most. Pick another game, or make your party smaller.' : '${b.title} is for ${b.seats.join(', ')} players.';
    }
    final late = newGame(game) ? people.where((p) => p.v < 46).firstOrNull : null;
    if (late != null) return '${nameOf(late.name)} needs the newest VALOWISH for this game.';
    final old = asOne ? people.where((p) => p.v < 45).firstOrNull : null;
    if (old != null) return '${nameOf(old.name)} needs the newest VALOWISH to play in the same round. Or switch to each your own.';
    final names = [for (final p in list.take(maxPlayers)) p.name];
    final m = {
      'seed': math.Random().nextInt(1 << 31), 'game': game, 'name': gameName, 'fee': entry, 'players': names, //
      'teams': b != null ? const <String, int>{} : mpTeams(names, format), 'base': math.max(1, botBase?.call(game) ?? 7), 'lv': botLevel, if (asOne) 'tg': bank,
    };
    stopSearch();
    _send('start', m);
    if (_offline) onStart(m);
    return null;
  }

  // ---------------------------------------------------------------- the match

  /// The fee is taken when the match starts, the winnings come at the end.
  void Function(int fee)? pay;
  void Function(int won)? collect;
  void Function(int fee)? refund;
  void Function(int xp, bool won)? learn;

  void onStart(Map j) {
    if (state == 'playing') return;
    final l = [for (final x in (j['players'] as List? ?? const [])) '$x'];
    if (!l.contains(me)) {
      roomBusy = true;
      notifyListeners();
      return;
    }
    // What you said ready to is what you play and pay.
    if (!isHost && (!ready || (j['fee'] as num?)?.toInt() != entry || '${j['game']}' != game)) return;
    _paid = (j['fee'] as num?)?.toInt() ?? 0;
    _botBase = (j['base'] as num?)?.toInt() ?? 7;
    botLevel = (j['lv'] as num?)?.toInt() ?? 1;
    teams = {for (final e in ((j['teams'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toInt()};
    searching = false;
    starters = l;
    seed = (j['seed'] as num?)?.toInt() ?? 0;
    // Counted from now on each device, so a clock that is wrong doesn't matter.
    startAt = DateTime.now().millisecondsSinceEpoch + kMpIntroSeconds * 1000;
    scores
      ..clear()
      ..addEntries([for (final p in starters) MapEntry(p, game.startsWith('gamble:') ? kMpChips : 0)]);
    finished.clear();
    _gone.clear();
    table = null;
    range = null;
    _noBoard();
    final tg = '${j['tg'] ?? ''}', id = game.substring(game.indexOf(':') + 1);
    if (tg.isNotEmpty && canTogether(game)) {
      if (id == 'range') {
        range = TgRange(seed: seed, players: starters, me: me, level: botLevel);
      } else {
        table = TgTable(game: id, seed: seed, players: starters, me: me, start: game.startsWith('gamble:') ? kMpChips : 0, bank: tg, level: botLevel);
      }
    }
    if (boardOf(game) case final b?) {
      board = BoardTable(
        info: b,
        names: l,
        me: l.indexOf(me),
        seed: seed,
        level: botLevel,
        startIn: startAt,
        stuff: () => boardStuff?.call(b) ?? Future.value(const BoardStuff()),
        leads: () => isHost,
        send: (m) => _send('bd', {...m, 'u': me, 'm': seed}),
        away: (p) => p != me && (_left(p) || finished.contains(p)),
      )
        ..nameOf = nameOf
        ..addListener(_boardMoved);
    }
    chips = kMpChips;
    state = 'playing';
    news = null;
    last = null;
    pay?.call(_paid);
    _sendCfg();
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      stepTogether();
      _playBots();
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

  void _noBoard() {
    final b = board;
    board = null;
    if (b == null) return;
    b.removeListener(_boardMoved);
    // Not while it's telling its listeners.
    Future.microtask(b.dispose);
  }

  /// The table is done: everyone's score is the one on it.
  void _boardMoved() {
    final b = board;
    if (b == null || !playing || b.g == null) return;
    final s = b.result;
    for (final (i, p) in b.names.indexed) {
      if (!finished.contains(p)) scores[p] = s[i];
    }
    if (b.over && !finished.contains(me) && !_ending) {
      _ending = true;
      // A moment to see how it ended.
      Future.delayed(const Duration(milliseconds: 4200), () {
        _ending = false;
        if (playing && board == b) submit(s[b.me], final_: true);
      });
    }
  }

  bool _ending = false;

  void _playBots({bool end = false}) {
    if (!playing) return;
    if (board case final b?) {
      final s = b.result;
      for (final (i, p) in b.names.indexed) {
        if (!isBot(p)) continue;
        scores[p] = s[i];
        if (end) finished.add(p);
      }
      return;
    }
    final sec = (DateTime.now().millisecondsSinceEpoch - startAt) / 1000;
    if (sharing) {
      for (final b in starters.where(isBot)) {
        scores[b] = range?.score(b) ?? table!.botChips[b] ?? 0;
        if (end) finished.add(b);
      }
      return;
    }
    for (final b in starters.where(isBot)) {
      if (finished.contains(b)) continue;
      final gamble = game.startsWith('gamble:');
      int at({bool last = false}) => mpBotScore(b, seed: seed, gamble: gamble, base: _botBase, level: botLevel, sec: sec, end: last);
      scores[b] = at(last: end);
      if (end || (!gamble && sec > 0 && scores[b] == at(last: true))) finished.add(b);
    }
  }

  // ---------------------------------------------------------------- 45.0 the same round

  /// Milliseconds into the match.
  int get matchMs => DateTime.now().millisecondsSinceEpoch - startAt;

  void onTogether(Map j) {
    if (!playing || j['m'] != seed || '${j['u']}' == me) return;
    final r = range;
    if (r != null) {
      r.claim((j['i'] as num?)?.toInt() ?? -1, (j['t'] as num?)?.toInt() ?? -1, '${j['u']}', j['h'] == true);
      _myHits();
    } else {
      table?.on(j, matchMs);
    }
    notifyListeners();
  }

  void _tg(Map<String, dynamic> m) => _send('tg', {...m, 'u': me, 'm': seed});

  /// Goes on with the round: pays what is over, and ends the match after the last.
  void stepTogether() {
    if (!playing || !sharing || intro) return;
    final t = table, ms = matchMs, r = range;
    if (r != null) {
      r.step(ms);
      if (ms > TgRange.length + 700 && !finished.contains(me)) submit(r.score(me), final_: true);
      return;
    }
    final got = t!.step(ms);
    if (got > 0 && !finished.contains(me)) t.quiz ? submit((scores[me] ?? 0) + got) : addChips(got);
    if (ms >= t.length - 200 && !finished.contains(me)) submit(t.quiz ? scores[me] ?? 0 : chips, final_: true);
  }

  /// Your bet, or your answer ('+' or '-' and what it said).
  bool tgBet(String pick, int amount) {
    final t = table, ms = matchMs, r = t?.at(ms);
    if (t == null || r == null || finished.contains(me) || t.phase(ms) != TgPhase.bet || t.move(r.i) != null) return false;
    if (amount > 0 && !takeChips(amount)) return false;
    (t.moves[r.i] ??= {})[me] = TgMove(pick, amount, ms - r.start);
    _tg({'r': r.i, 'p': pick, 'a': amount, 't': ms - r.start});
    notifyListeners();
    return true;
  }

  /// Crash: out now. Answers the multiplier, 0 when it is too late.
  double tgOut() {
    final t = table, ms = matchMs, r = t?.at(ms), m = r == null ? null : t!.move(r.i);
    if (t == null || r == null || m == null || m.out > 0 || t.phase(ms) != TgPhase.play) return 0;
    final x = (TgTable.climb(ms - r.shown) * 100).floor() / 100;
    if (x > t.crashAt(r.i) || x <= 1) return 0;
    m.out = x;
    _tg({'r': r.i, 'o': x});
    notifyListeners();
    return x;
  }

  /// Blackjack: one more card, or enough.
  void tgCard({required bool hit}) {
    final t = table, ms = matchMs, r = t?.at(ms), m = r == null ? null : t!.move(r.i);
    if (t == null || r == null || m == null || m.stand || t.phase(ms) != TgPhase.play || ms > r.done - 700) return;
    hit ? m.hits++ : m.stand = true;
    if (tgTotal(t.hand(r.i, me, 2 + m.hits)) >= 21) m.stand = true;
    _tg({'r': r.i, 'h': m.hits, if (m.stand) 's': true});
    notifyListeners();
  }

  /// Shooting Range: you hit target [i].
  void tgHit(int i, {required bool head}) {
    final r = range, ms = matchMs;
    if (r == null || finished.contains(me)) return;
    r.claim(i, ms, me, head);
    _tg({'i': i, 't': ms, if (head) 'h': true});
    _myHits();
  }

  /// Someone was faster after all: the target is theirs.
  void _myHits() {
    final n = range?.score(me) ?? 0;
    if (!finished.contains(me) && n != scores[me]) submit(n);
  }

  /// 42.1: out of the match with the score you have; the party stays.
  void leaveMatch() {
    // Leaving a table gives it up; a bot plays on for you.
    if (playing && board != null && !board!.over) return submit(0, final_: true);
    if (playing) submit(game.startsWith('gamble:') ? chips : scores[me] ?? 0, final_: true);
  }

  /// Your score right now.
  int get myScore => game.startsWith('gamble:') ? chips : scores[me] ?? 0;

  /// Who is still playing, besides you.
  List<String> get stillPlaying => [for (final p in starters) if (p != me && !isBot(p) && !finished.contains(p) && !_left(p)) p];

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
    // On your own screen at once; to the others at most twice a second.
    notifyListeners();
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
    // Every person is done: the bots don't keep you waiting.
    if (force || starters.every((p) => isBot(p) || finished.contains(p) || (p != me && _left(p)))) _playBots(end: true);
    final waiting = starters.where((p) => !finished.contains(p) && (p == me || !_left(p)));
    if (waiting.isNotEmpty && !force) return;
    _clock?.cancel();
    final w = winners;
    // Nobody scored: everyone gets their entry back.
    final fee = _paid;
    final back = w.isEmpty ? fee : (w.contains(me) ? pot ~/ w.length : 0);
    final rank = ranking, mine = finished.contains(me) ? scores[me] ?? 0 : 0;
    final xp = mpXp(
      score: mine,
      base: boardOf(game) != null ? math.max(1, scores.values.fold(0, math.max)) : math.max(1, botBase?.call(game) ?? _botBase),
      place: math.max(0, rank.indexOf(me)),
      of: rank.length,
      won: w.contains(me),
      gamble: game.startsWith('gamble:'),
      people: starters.where((p) => !isBot(p)).length > 1,
    );
    last = MpResult(game: game, name: gameName, fee: fee, pot: pot, ranking: rank, scores: {...scores}, done: {...finished}, winners: w, change: back - fee, teams: {...teams}, xp: xp);
    learn?.call(xp, w.contains(me));
    played++;
    for (final p in w) {
      wins[p] = (wins[p] ?? 0) + 1;
    }
    state = 'lobby';
    table = null;
    range = null;
    _noBoard();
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
    if (teams.isNotEmpty) {
      double mean(int t) {
        final l = [for (final p in starters) if (teams[p] == t) s(p)];
        return l.isEmpty ? 0 : l.reduce((a, b) => a + b) / l.length;
      }

      final a = mean(0), b = mean(1), top = math.max(a, b);
      if (top <= 0) return const [];
      return [for (final p in starters) if ((teams[p] == 0 ? a : b) == top) p];
    }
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

  /// [quiet]: the whole party moves on, so nobody takes over the old one.
  Future<void> leave({bool quiet = false}) async {
    stopSearch();
    for (final t in [_clock, _scoreSend, _hostGone, _empty]) {
      t?.cancel();
    }
    _clock = _scoreSend = _hostGone = _empty = null;
    final ch = _ch;
    // The one who joined next leads from here.
    if (ch != null && isHost && !quiet) {
      final next = byJoin.where((p) => p.name != me && !isBot(p.name)).firstOrNull;
      if (next != null) _send('crown', {'to': next.name});
    }
    _ch = null;
    _offline = false;
    connected = isHost = ready = roomBusy = _seenHost = false;
    code = '';
    table = null;
    range = null;
    _noBoard();
    state = 'lobby';
    news = null;
    last = null;
    played = 0;
    _joined = 0;
    starters = [];
    teams = {};
    _paid = 0;
    _fromQueue = searching = false;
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

/// 42.1: your score as it goes. Every minigame calls this at each step, so the
/// others see it live and it counts when the time runs out.
void mpLive(String game, int score) {
  if (Mp.instance.playingMini(game)) Mp.instance.submit(score);
}
