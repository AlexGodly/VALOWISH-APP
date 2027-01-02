// VALOWISH 46.0: a table game being played, alone against bots or with a party.
//
// Everyone has the same table: it starts from the match's number, and the moves
// come in one order, which the leader of the party decides. A move is proposed
// to the leader, who puts it in the line and tells everyone. Whoever misses one
// asks for it. Nothing is stored on a server.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'board_list.dart';
import 'cards.dart';
import 'discs.dart';
import 'party.dart';
import 'races.dart';
import 'table_game.dart';

/// Things to say at the table: only these, so nobody has to read what strangers
/// type. "@" is someone at the table.
const kTableTalk = ['I think it\'s @', 'I trust @', 'Vote for @', 'Not me!', 'I have proof', 'Too quiet, @', 'Good move!', 'Hurry up', 'Haha', 'Good game'];

class BoardTable extends ChangeNotifier {
  BoardTable({required this.info, required this.names, required this.me, required this.seed, required this.level, required this.stuff, this.leads, this.send, this.away, this.startIn = 0}) {
    _begin();
  }

  final BoardInfo info;

  /// Who sits where.
  final List<String> names;
  final int me, seed, level, startIn;
  final Future<BoardStuff?> Function() stuff;

  /// Whether this device decides the order (always when nobody else plays).
  final bool Function()? leads;
  final void Function(Map<String, dynamic>)? send;

  /// Whether someone is gone, and a bot plays on for them.
  final bool Function(String who)? away;

  TableGame? g;
  bool failed = false;
  final List<(int, String)> log = [];
  final Map<int, (int, String)> _early = {};

  /// A number for the moves so far, one for each length: the same number, the
  /// same moves.
  final List<int> _marks = [7];
  bool _again = false;
  Timer? _tick, _bot;

  /// When the turn began, and how often someone let their time run out.
  int since = 0;
  final Map<int, int> slow = {};
  int _beat = 0, _asked = 0;

  /// A move of yours on its way.
  (int, String)? waiting;
  int _waitSince = 0;

  /// What was said: (seat, text), the newest last.
  final List<(int, String, int)> said = [];
  final _r = math.Random();
  static int get _now => clock();

  /// The time in milliseconds; tests have their own.
  static int Function() clock = () => DateTime.now().millisecondsSinceEpoch;
  bool get leading => leads?.call() ?? true;
  bool get solo => send == null;
  bool get over => g?.over ?? false;
  bool get myTurn => g != null && !over && waiting == null && me >= 0 && g!.turns.contains(me);
  static bool bot(String n) => n.startsWith('bot:');
  bool _played(int s) => bot(names[s]) || (away?.call(names[s]) ?? false);

  Future<void> _begin() async {
    if (failed) {
      failed = false;
      notifyListeners();
    }
    final x = await stuff();
    if (_gone) return;
    if (x == null) {
      failed = true;
      notifyListeners();
      return;
    }
    _stuff = x;
    g = info.make(names.length, seed, x);
    since = math.max(_now, startIn);
    final l = [...log];
    log.clear();
    _marks
      ..clear()
      ..add(7);
    for (final (s, m) in l) {
      _do(s, m);
    }
    _late();
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) => _step());
    _plan();
    notifyListeners();
  }

  BoardStuff? _stuff;
  void retry() => failed ? _begin() : null;
  bool _gone = false;
  @override
  void dispose() {
    _gone = true;
    _tick?.cancel();
    _bot?.cancel();
    super.dispose();
  }

  /// Seconds left for whoever is at it. Alone against bots there is no clock.
  int get left {
    final t = g;
    if (t == null || over || (solo && !timed)) return 0;
    return math.max(0, (_limit - (_now - since)) ~/ 1000);
  }

  /// Games that go by themselves need their clock alone too.
  bool get timed => const {'bingo', 'blitz', 'draw'}.contains(info.id);
  int get _limit {
    final t = g!, full = t.turnSeconds * 1000;
    // Someone who let it run out twice doesn't hold everyone up again.
    return t.turns.every((s) => (slow[s] ?? 0) >= 2) ? math.min(full, 8000) : full;
  }

  /// Your move. False when it isn't allowed.
  bool play(String m) {
    final t = g;
    if (t == null || me < 0 || over || waiting != null) return false;
    slow.remove(me);
    if (leading) return _order(me, m);
    if (!t.turns.contains(me)) return false;
    waiting = (me, m);
    _waitSince = _now;
    send!({'k': 'try', 's': me, 'v': m, 'i': log.length});
    notifyListeners();
    return true;
  }

  /// Puts a move in the line and tells everyone.
  bool _order(int s, String m) {
    if (!_do(s, m)) return false;
    send?.call({'k': 'mv', 'i': log.length - 1, 's': s, 'v': m});
    _beat = _now;
    _plan();
    notifyListeners();
    return true;
  }

  bool _do(int s, String m) {
    final t = g!, was = t.turns, about = _about(t);
    if (!t.play(s, m)) return false;
    log.add((s, m));
    _marks.add(m.codeUnits.fold(_marks.last * 31 + s, (a, c) => (a * 31 + c) & 0x3FFFFFFF));
    if (waiting != null && (waiting!.$1 == s || !t.turns.contains(me))) waiting = null;
    // What everyone does at the same time has one clock; everything else starts
    // it over.
    final now = t.turns, going = t is DrawTogether ? about == _about(t) : was.length > 1 && now.length < was.length && now.isNotEmpty && now.every(was.contains);
    if (!going) since = math.max(startIn, _now + _show(t));
    return true;
  }

  String _about(TableGame t) => t is DrawTogether ? '${t.round} ${t.word}' : '';

  /// How long the screen shows a move before the clock runs.
  int _show(TableGame t) => switch (t) {
        Holdem() when t.result.isNotEmpty => t.result.length > 1 || t.shownBoard.length == 5 ? 4200 : 2200,
        Cribbage() when t.up < 0 && t.counted.isNotEmpty && t.crib.isEmpty => 4500,
        GinRummy() when t.note.contains('+') => 2600,
        TrickGame() when t.trick.isEmpty && t.before.isNotEmpty => 1300,
        Truco() when t.trick.isEmpty && t.before.isNotEmpty => 1500,
        Bluff() when t.called != null => 2200,
        Ocho() when t.note.contains('points') => 1800,
        BigTwo() when t.table.isEmpty => 1000,
        RockCard() when t.before != null && t.shown.isEmpty && t.played.isEmpty => 2600,
        DeepThoughts() when t.past.isNotEmpty && t.answers.isEmpty => 3200,
        Pool() || Carrom() || TableSoccer() || SlideDiscs() => 2600,
        Brawlbots() => 1900,
        Conquest() => 500,
        BlitzLeague() => 0,
        _ => 300,
      };

  void _late() {
    while (_early.isNotEmpty) {
      final x = _early.remove(log.length);
      if (x == null || !_do(x.$1, x.$2)) break;
    }
    _early.removeWhere((i, _) => i < log.length);
  }

  /// Something came from someone else at the table.
  void on(Map j) {
    final i = (j['i'] as num?)?.toInt() ?? -1, s = (j['s'] as num?)?.toInt() ?? -1, v = '${j['v'] ?? ''}';
    switch (j['k']) {
      case 'try':
        // One move at a time: an old proposal for a turn that is over is no move.
        if (leading && g != null && s >= 0 && s < names.length && (g!.turns.length > 1 || i == log.length)) {
          slow.remove(s);
          if (!_order(s, v)) send?.call({'k': 'no', 's': s, 'i': log.length});
        } else if (leading && g != null) {
          send?.call({'k': 'no', 's': s, 'i': log.length});
        }
      case 'no':
        if (s == me) waiting = null;
        if (i > log.length) _need();
      case 'mv':
        if (i == log.length && g != null) {
          if (_do(s, v)) {
            _late();
          } else {
            _need();
          }
        } else if (i > log.length || g == null) {
          _early[i] = (s, v);
          if (g != null) _need();
        }
      case 'hb':
        final n = (j['n'] as num?)?.toInt() ?? 0;
        if (g == null) break;
        if (n > log.length) _need();
        if (n <= log.length && j['h'] != _marks[n]) {
          // Not the same game any more (you led, and lost the connection).
          if (!leading) _from0();
          break;
        }
        // A new leader who missed something gets it from the others.
        if (n < log.length) _tell(n);
      case 'need':
        if (leading) _tell(math.max(0, i));
      case 'log':
        final l = j['l'] as List? ?? const [];
        if (g == null) break;
        if (_again && i == 0) {
          _again = false;
          _early.clear();
          log.clear();
          _marks
            ..clear()
            ..add(7);
          g = info.make(names.length, seed, _stuff!);
          waiting = null;
        } else if (i <= log.length && j['h'] != _marks[i]) {
          if (!leading) _from0();
          break;
        }
        for (final (k, x) in l.indexed) {
          if (x is List && x.length == 2) _early[i + k] = ((x[0] as num).toInt(), '${x[1]}');
        }
        if (g != null) _late();
      case 'say':
        _hear(s, (j['p'] as num?)?.toInt() ?? -1, (j['t'] as num?)?.toInt() ?? -1);
    }
    _plan();
    notifyListeners();
  }

  void _tell(int from) {
    for (var a = math.min(from, log.length); a < log.length; a += 60) {
      send?.call({'k': 'log', 'i': a, 'h': _marks[a], 'l': [for (final (s, m) in log.skip(a).take(60)) [s, m]]});
    }
  }

  void _need() {
    if (_now - _asked < 1500) return;
    _asked = _now;
    send?.call({'k': 'need', 'i': _again ? 0 : log.length});
  }

  void _from0() {
    _again = true;
    if (_now - _asked < 1500) return;
    _asked = _now;
    send?.call({'k': 'need', 'i': 0});
  }

  void _heart() {
    if (solo || _now - _beat < (over ? 1200 : 5000)) return;
    _beat = _now;
    send!({'k': 'hb', 'n': log.length, 'h': _marks[log.length]});
  }

  void _step() {
    final t = g;
    if (t != null && leading) _heart();
    if (t == null || over) return notifyListeners();
    final now = _now;
    if (now < startIn) return notifyListeners();
    if (waiting != null && now - _waitSince > 4000) {
      // The leader never heard it, or is gone.
      waiting = null;
    }
    if (leading) {
      if ((!solo || timed) && now - since > _limit + 400) _timeOut(t);
      if (_bot == null) _plan();
    }
    notifyListeners();
  }

  void _timeOut(TableGame t) {
    if (t is DrawTogether) {
      _order(t.artist, t.word.isEmpty ? 'p0' : 't');
      return;
    }
    for (final s in [...t.turns]) {
      if (over || !t.turns.contains(s) || _played(s)) continue;
      slow[s] = (slow[s] ?? 0) + 1;
      _order(s, info.id == 'bingo' ? 'next' : t.bot(s, 0, _r));
      if (t.turns.length == 1) break;
    }
  }

  /// The next bot to play, a moment from now.
  void _plan() {
    final t = g;
    if (!leading || t == null || over || _gone || (_bot?.isActive ?? false)) return;
    final l = [for (final s in t.turns) if (_played(s)) s];
    if (l.isEmpty) return;
    final wait = math.max(0, since - _now) + switch (info.id) {
      'bingo' => 900 + _r.nextInt(900),
      'blitz' => 1400,
      'draw' => 260 + _r.nextInt(500),
      'chess' || 'go' => 500 + _r.nextInt(500),
      _ => (t.turns.length > 1 ? 500 : 800) + _r.nextInt(700),
    };
    _bot = Timer(Duration(milliseconds: wait), () {
      _bot = null;
      if (_gone || !leading || over || _now < startIn) return _plan();
      final s = l[_r.nextInt(l.length)];
      if (t.turns.contains(s)) {
        final m = t.bot(s, bot(names[s]) ? level : 1, _r);
        if (m != 'wait') _order(s, m);
      }
      _plan();
    });
  }

  /// Something from [kTableTalk], about someone or not.
  void say(int p, [int about = -1]) {
    if (_now - _spoke < 1500 || me < 0) return;
    _spoke = _now;
    _hear(me, p, about);
    send?.call({'k': 'say', 's': me, 'p': p, 't': about});
    notifyListeners();
  }

  int _spoke = 0;
  String Function(String who) nameOf = (w) => w;
  void _hear(int s, int p, int about) {
    if (s < 0 || s >= names.length || p < 0 || p >= kTableTalk.length) return;
    said.add((s, kTableTalk[p].replaceAll('@', about < 0 || about >= names.length ? 'someone' : nameOf(names[about])), _now));
    if (said.length > 40) said.removeAt(0);
  }

  /// What each seat ends with: the winners always have the most, and more than 0.
  List<int> get result {
    final t = g;
    if (t == null) return List.filled(names.length, 0);
    final s = t.scores, top = s.reduce(math.max), add = top <= 0 ? 1 - top : 0, w = t.winners;
    return [for (var i = 0; i < s.length; i++) t.over && w.contains(i) ? top + add : math.max(0, math.min(s[i] + add, t.over ? top + add - 1 : top + add))];
  }
}
