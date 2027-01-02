// VALOWISH 46.0: party games and duels: secret roles, funny answers, drawing,
// guess who, word boards, monsters, tanks, a dungeon and two lanes.
import 'dart:math' as math;

import 'game_files.dart' show WordBook;
import 'party_words.dart';
import 'table_game.dart';

/// Games where everyone picks at the same time: what they picked stays hidden
/// until all have.
abstract class TogetherGameBase extends TableGame {
  TogetherGameBase(super.seats, super.seed);
  final Map<int, String> picks = {};
  List<int> get waiting;
  @override
  List<int> get turns => over ? const [] : [for (final s in waiting) if (!picks.containsKey(s)) s];
  bool allowed(int seat, String m) => moves(seat).contains(m);
  void resolve(Map<int, String> p);
  @override
  bool play(int seat, String m) {
    if (!turns.contains(seat) || !allowed(seat, m)) return false;
    picks[seat] = m;
    if (waiting.every(picks.containsKey)) {
      final p = {for (final s in waiting) s: picks[s]!};
      picks.clear();
      resolve(p);
    }
    return true;
  }
}

// ---------------------------------------------------------------- werewolf

/// Night: the wolves choose, the seer looks, the doctor protects. Day: everyone
/// votes. "x<seat>" points at someone, "-" nobody, "ready" after the talk.
class Werewolf extends TogetherGameBase {
  Werewolf(super.seats, super.seed) : alive = List.filled(seats, true) {
    final wolves = seats >= 8 ? 2 : seats >= 7 ? 2 : 1;
    role = [for (var i = 0; i < wolves; i++) 'wolf', 'seer', 'doctor']..length = math.min(seats, wolves + 2);
    role = [...role, for (var i = role.length; i < seats; i++) 'villager']..shuffle(r);
  }
  late List<String> role;
  final List<bool> alive;

  /// What each seer has seen: (who, is a wolf).
  final List<(int, bool)> seen = [];
  String phase = 'night';
  int day = 1, lastSafe = -1;
  final List<String> story = ['Night falls. The village sleeps.'];
  Map<int, String> votes = {};
  List<int> get wolves => [for (var s = 0; s < seats; s++) if (role[s] == 'wolf' && alive[s]) s];
  List<int> get people => [for (var s = 0; s < seats; s++) if (role[s] != 'wolf' && alive[s]) s];
  @override
  bool get over => wolves.isEmpty || wolves.length >= people.length;
  @override
  List<int> get waiting => [for (var s = 0; s < seats; s++) if (alive[s]) s];
  @override
  List<String> moves(int seat) {
    final others = [for (var s = 0; s < seats; s++) if (alive[s] && s != seat) 'x$s'];
    if (phase == 'talk') return ['ready'];
    if (phase == 'vote') return ['-', ...others];
    return switch (role[seat]) {
      'wolf' => [for (final s in people) 'x$s'],
      'seer' => others,
      'doctor' => [for (var s = 0; s < seats; s++) if (alive[s] && s != lastSafe) 'x$s'],
      _ => ['ready'],
    };
  }

  int _top(Iterable<String> l) {
    final n = <int, int>{};
    for (final x in l) {
      if (x.startsWith('x')) n[int.parse(x.substring(1))] = (n[int.parse(x.substring(1))] ?? 0) + 1;
    }
    if (n.isEmpty) return -1;
    final top = n.values.reduce(math.max), w = [for (final e in n.entries) if (e.value == top) e.key];
    return w.length == 1 ? w.first : -2 - w[r.nextInt(w.length)];
  }

  @override
  void resolve(Map<int, String> p) {
    if (phase == 'night') {
      var prey = _top([for (final w in wolves) p[w]!]);
      if (prey < -1) prey = -2 - prey;
      final d = [for (final s in p.keys) if (role[s] == 'doctor') int.parse(p[s]!.substring(1))].firstOrNull ?? -1;
      lastSafe = d;
      for (final s in p.keys) {
        if (role[s] == 'seer') {
          final x = int.parse(p[s]!.substring(1));
          seen.add((x, role[x] == 'wolf'));
        }
      }
      if (prey == d || prey < 0) {
        story.add('Morning $day. Everyone is still here.');
      } else {
        alive[prey] = false;
        story.add('Morning $day. {$prey} was taken in the night. They were the ${role[prey]}.');
      }
      phase = 'talk';
    } else if (phase == 'talk') {
      phase = 'vote';
    } else {
      votes = p;
      final out = _top(p.values), none = p.values.where((x) => x == '-').length;
      if (out < 0 || none >= p.values.where((x) => x == 'x$out').length) {
        story.add('The village can\'t agree. Nobody is sent away.');
      } else {
        alive[out] = false;
        story.add('The village sends {$out} away. They were the ${role[out]}.');
      }
      day++;
      phase = 'night';
    }
    if (over) {
      story.add(wolves.isEmpty ? 'The village is safe. The villagers win!' : 'The wolves take over the village.');
      phase = 'end';
    }
    note = story.last;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat);
    if (l.length == 1) return l.first;
    String one(List<int> s) => 'x${s[r.nextInt(s.length)]}';
    if (phase == 'night') {
      if (role[seat] == 'seer') {
        final n = l.map((m) => int.parse(m.substring(1))).where((s) => !seen.any((x) => x.$1 == s)).toList();
        return n.isEmpty ? l.first : one(n);
      }
      return l[r.nextInt(l.length)];
    }
    if (role[seat] == 'seer') {
      final w = [for (final (s, bad) in seen) if (bad && alive[s]) s];
      if (w.isNotEmpty) return 'x${w.first}';
    }
    if (role[seat] == 'wolf') return one(people);
    // Who voted for someone who turned out good looks worse.
    final bad = [for (final e in votes.entries) if (alive[e.key] && e.key != seat && e.value.startsWith('x') && !alive[int.parse(e.value.substring(1))] && role[int.parse(e.value.substring(1))] != 'wolf') e.key];
    if (bad.isNotEmpty && r.nextInt(3) > 0) return one(bad);
    return r.nextInt(4) == 0 ? '-' : one([for (var s = 0; s < seats; s++) if (alive[s] && s != seat && !(role[seat] == 'seer' && seen.any((x) => x.$1 == s && !x.$2))) s]);
  }

  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) over && (role[s] == 'wolf') == wolves.isNotEmpty ? 2 + (alive[s] ? 1 : 0) : alive[s] ? 1 : 0];
  @override
  List<int> get winners => [for (var s = 0; s < seats; s++) if ((role[s] == 'wolf') == wolves.isNotEmpty) s];
  @override
  int get turnSeconds => phase == 'talk' ? 75 : 35;
}

// ---------------------------------------------------------------- the society

/// A leader picks a team, everyone votes on it, and the team's cards say whether
/// the mission worked. Spies want three to fail. "t0,2,3", "yes"/"no",
/// "good"/"bad".
class Society extends TableGame {
  Society(super.seats, super.seed) {
    spies = (List.generate(seats, (i) => i)..shuffle(r)).take((seats + 2) ~/ 3).toSet();
    leader = r.nextInt(seats);
  }
  late final Set<int> spies;
  late int leader;
  static const _size = {5: [2, 3, 2, 3, 3], 6: [2, 3, 4, 3, 4], 7: [2, 3, 3, 4, 4], 8: [3, 4, 4, 5, 5]};
  int get size => _size[seats]![math.min(4, done.length)];

  /// How each mission went, and how many cards said "bad".
  final List<(bool, int)> done = [];

  /// Every team that was proposed: leader, team, who said yes, went.
  final List<(int, List<int>, Set<int>, bool)> log = [];
  List<int> team = [];
  String phase = 'pick';
  int refused = 0;
  final Map<int, String> _in = {};
  int get wins => done.where((d) => d.$1).length;
  int get fails => done.length - wins;
  @override
  bool get over => wins == 3 || fails == 3 || refused == 5;
  @override
  List<int> get turns => over ? const [] : switch (phase) { 'pick' => [leader], 'vote' => [for (var s = 0; s < seats; s++) if (!_in.containsKey(s)) s], _ => [for (final s in team) if (!_in.containsKey(s)) s] };
  @override
  List<String> moves(int seat) => switch (phase) {
        'pick' => () {
            final l = List.generate(seats, (i) => i)..remove(seat);
            return ['t${[seat, ...l.take(size - 1)].join(',')}'];
          }(),
        'vote' => const ['yes', 'no'],
        _ => ['good', if (spies.contains(seat)) 'bad'],
      };
  @override
  bool play(int seat, String m) {
    if (!turns.contains(seat)) return false;
    if (phase == 'pick') {
      final l = m.startsWith('t') ? {for (final x in m.substring(1).split(',')) int.tryParse(x) ?? -1} : const <int>{};
      if (l.length != size || l.any((x) => x < 0 || x >= seats)) return false;
      team = l.toList()..sort();
      phase = 'vote';
      note = '';
      return true;
    }
    if (!moves(seat).contains(m)) return false;
    _in[seat] = m;
    if (turns.isNotEmpty) return true;
    final got = {..._in};
    _in.clear();
    if (phase == 'vote') {
      final yes = {for (final e in got.entries) if (e.value == 'yes') e.key}, go = yes.length * 2 > seats;
      log.add((leader, team, yes, go));
      if (go) {
        refused = 0;
        phase = 'go';
        note = 'The team goes, ${yes.length} to ${seats - yes.length}';
      } else {
        refused++;
        note = 'The team is refused, ${yes.length} to ${seats - yes.length}';
        leader = (leader + 1) % seats;
        phase = 'pick';
      }
      return true;
    }
    final bad = got.values.where((x) => x == 'bad').length, ok = bad < (seats >= 7 && done.length == 3 ? 2 : 1);
    done.add((ok, bad));
    sent.add(team);
    note = ok ? 'The mission worked' : 'The mission failed: $bad ${bad == 1 ? 'spy' : 'spies'}';
    leader = (leader + 1) % seats;
    phase = 'pick';
    return true;
  }

  final List<List<int>> sent = [];

  /// How much a seat looks like a spy from the outside.
  double doubt(int s) => [for (final (i, t) in sent.indexed) if (t.contains(s)) done[i].$1 ? -0.3 : 1.2 * done[i].$2 / t.length].fold(0.0, (a, b) => a + b);
  @override
  String bot(int seat, int level, math.Random r) {
    final spy = spies.contains(seat);
    if (phase == 'pick') {
      final l = [for (var s = 0; s < seats; s++) if (s != seat) s]..shuffle(r);
      l.sort((a, b) => doubt(a).compareTo(doubt(b)));
      return 't${[seat, ...l.take(size - 1)].join(',')}';
    }
    if (phase == 'vote') {
      if (refused == 4) return spy ? 'no' : 'yes';
      if (spy) return team.any(spies.contains) || r.nextInt(3) == 0 ? 'yes' : 'no';
      final worst = team.where((s) => s != seat).map(doubt).fold(0.0, math.max);
      return worst > 0.35 && r.nextInt(6) > 0 ? 'no' : team.contains(seat) || r.nextInt(3) > 0 ? 'yes' : 'no';
    }
    if (!spy) return 'good';
    return done.isEmpty && level > 0 && r.nextBool() ? 'good' : 'bad';
  }

  bool get good => wins == 3;
  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) over && spies.contains(s) != good ? 3 : 0];
  @override
  int get turnSeconds => phase == 'pick' ? 60 : 30;
}

// ---------------------------------------------------------------- the island

/// Everyone starts with food and friends. Each day: gather, share or steal, then
/// the camp votes someone off. The last two are judged by the ones who left.
class Island extends TogetherGameBase {
  Island(super.seats, super.seed)
      : alive = List.filled(seats, true),
        food = List.filled(seats, 4),
        like = List.generate(seats, (_) => List.filled(seats, 0));
  final List<bool> alive;
  final List<int> food;

  /// How much each one likes each other one, from what they did.
  final List<List<int>> like;
  String phase = 'day';
  int day = 1;
  final List<String> story = ['You wash up on an island. Day 1.'];
  Map<int, String> votes = {};
  final List<int> order = [];
  List<int> get left => [for (var s = 0; s < seats; s++) if (alive[s]) s];
  int champion = -1;
  @override
  bool get over => champion >= 0;
  @override
  List<int> get waiting => phase == 'jury' ? order : left;
  @override
  List<String> moves(int seat) {
    final o = [for (final s in left) if (s != seat) s];
    return switch (phase) {
      'day' => ['fish', 'explore', if (food[seat] > 1) for (final s in o) 'give$s', for (final s in o) 'steal$s'],
      'vote' => [for (final s in o) 'x$s'],
      _ => [for (final s in left) 'x$s'],
    };
  }

  @override
  void resolve(Map<int, String> p) {
    if (phase == 'day') {
      final watch = <int>{};
      for (final e in p.entries) {
        final s = e.key, m = e.value;
        if (m == 'fish') {
          food[s] += 2;
          watch.add(s);
        } else if (m == 'explore') {
          final x = r.nextInt(6);
          food[s] += x > 3 ? 4 : x > 1 ? 1 : 0;
          story.add(x > 3 ? '{$s} found a crate of food.' : x > 1 ? '{$s} found some fruit.' : '{$s} got lost and came back with nothing.');
        } else if (m.startsWith('give')) {
          final o = int.parse(m.substring(4));
          food[s]--;
          food[o] += 2;
          like[o][s] += 3;
          story.add('{$s} shared food with {$o}.');
        }
      }
      for (final e in p.entries) {
        if (!e.value.startsWith('steal')) continue;
        final o = int.parse(e.value.substring(5));
        // Someone who stayed by their net sees it happen.
        if (watch.contains(o)) {
          like[o][e.key] -= 4;
          for (final x in left) {
            if (x != o) like[x][e.key]--;
          }
          story.add('{${e.key}} was caught stealing from {$o}!');
        } else {
          final n = math.min(2, food[o]);
          food[o] -= n;
          food[e.key] += n;
          story.add('Someone stole from {$o} in the night.');
          like[o][e.key]--;
        }
      }
      final gone = <int>[];
      for (final s in left) {
        food[s]--;
        if (food[s] < 0) gone.add(s);
      }
      for (final s in gone) {
        if (left.length <= 2) break;
        alive[s] = false;
        order.add(s);
        story.add('{$s} had nothing left to eat and was picked up by a boat.');
      }
      phase = left.length <= 2 ? 'jury' : 'vote';
    } else if (phase == 'vote') {
      votes = p;
      final n = {for (final s in left) s: p.values.where((x) => x == 'x$s').length}, top = n.values.reduce(math.max);
      final l = [for (final e in n.entries) if (e.value == top) e.key];
      // A tie: the one with more food stays.
      l.sort((a, b) => food[a] != food[b] ? food[a].compareTo(food[b]) : a.compareTo(b));
      for (final e in p.entries) {
        like[int.parse(e.value.substring(1))][e.key] -= 2;
      }
      alive[l.first] = false;
      order.add(l.first);
      story.add('The camp votes: {${l.first}} leaves the island, $top ${top == 1 ? 'vote' : 'votes'}.');
      day++;
      phase = left.length <= 2 ? 'jury' : 'day';
      if (phase == 'day') story.add('Day $day.');
    } else {
      final n = {for (final s in left) s: p.values.where((x) => x == 'x$s').length};
      final l = left..sort((a, b) => n[a] != n[b] ? n[b]!.compareTo(n[a]!) : food[b].compareTo(food[a]));
      champion = l.first;
      story.add('The ones who left have decided: {$champion} wins the island!');
      phase = 'end';
    }
    if (phase == 'jury') story.add('Two are left. Everyone who left the island picks the winner.');
    note = story.last;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final o = [for (final s in left) if (s != seat) s];
    if (phase == 'day') {
      if (food[seat] < 2) return r.nextInt(3) == 0 ? 'explore' : 'fish';
      final k = r.nextInt(10);
      if (k < 3) return 'fish';
      if (k < 5) return 'explore';
      o.sort((a, b) => like[seat][b].compareTo(like[seat][a]));
      if (k < 8) return 'give${o.first}';
      return 'steal${o.last}';
    }
    final l = phase == 'vote' ? o : left;
    l.shuffle(r);
    l.sort((a, b) => like[seat][a].compareTo(like[seat][b]));
    return 'x${phase == 'vote' ? l.first : l.last}';
  }

  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) s == champion ? seats + 2 : alive[s] ? seats : order.indexOf(s)];
  @override
  int get turnSeconds => 40;
}

// ---------------------------------------------------------------- funny answers

/// A prompt, seven answer cards each, and a judge who picks the best one. To 5
/// points. "c<card>" plays, "w<seat>" picks.
class RockCard extends TableGame {
  RockCard(super.seats, super.seed, {this.goal = 5}) : score = List.filled(seats, 0) {
    prompts = List.generate(kCardPrompts.length, (i) => i)..shuffle(r);
    deck = List.generate(kCardAnswers.length, (i) => i)..shuffle(r);
    hands = [for (var s = 0; s < seats; s++) [for (var i = 0; i < 7; i++) deck.removeLast()]];
  }
  final int goal;
  final List<int> score;
  late final List<int> prompts;
  late List<int> deck;
  late final List<List<int>> hands;
  int judge = 0, round = 0;
  final Map<int, int> played = {};

  /// The order the answers are shown in, so nobody sees whose is whose.
  List<int> shown = [];

  /// The last round: prompt, answer, who won it.
  (int, int, int)? before;
  int get prompt => prompts[round % prompts.length];
  @override
  bool get over => score.any((s) => s >= goal) || round >= prompts.length;
  @override
  List<int> get turns => over ? const [] : shown.isNotEmpty ? [judge] : [for (var s = 0; s < seats; s++) if (s != judge && !played.containsKey(s)) s];
  @override
  List<String> moves(int seat) => shown.isNotEmpty ? [for (final s in shown) 'w$s'] : [for (final c in hands[seat]) 'c$c'];
  @override
  bool play(int seat, String m) {
    if (!turns.contains(seat) || !moves(seat).contains(m)) return false;
    final x = int.parse(m.substring(1));
    if (m[0] == 'c') {
      hands[seat].remove(x);
      played[seat] = x;
      if (played.length == seats - 1) shown = played.keys.toList()..sort()..shuffle(r);
      return true;
    }
    score[x]++;
    before = (prompt, played[x]!, x);
    for (final s in played.keys.toList()..sort()) {
      if (deck.isEmpty) deck = [for (var i = 0; i < kCardAnswers.length; i++) if (!hands.any((h) => h.contains(i))) i]..shuffle(r);
      hands[s].add(deck.removeLast());
    }
    played.clear();
    shown = [];
    judge = (judge + 1) % seats;
    round++;
    note = '';
    return true;
  }

  @override
  List<int> get scores => [...score];
  @override
  int get turnSeconds => 45;
}

/// A big question; everyone writes, then everyone picks their favourite that
/// isn't their own. Five questions. "a<text>" and "v<seat>".
class DeepThoughts extends TogetherGameBase {
  DeepThoughts(super.seats, super.seed) : score = List.filled(seats, 0) {
    order = List.generate(kBigQuestions.length, (i) => i)..shuffle(r);
  }
  static const rounds = 5;
  final List<int> score;
  late final List<int> order;
  int round = 0;
  Map<int, String> answers = {};

  /// Each round that is over: question, answers, and the votes each got.
  final List<(int, Map<int, String>, Map<int, int>)> past = [];
  int get question => order[round % order.length];
  List<int> shown = [];
  @override
  bool get over => round >= rounds;
  @override
  List<int> get waiting => [for (var s = 0; s < seats; s++) s];
  @override
  List<String> moves(int seat) => answers.isEmpty ? ['a${kSillyAnswers[(seat * 7 + round * 3) % kSillyAnswers.length]}'] : [for (final s in shown) if (s != seat) 'v$s'];
  @override
  bool allowed(int seat, String m) => answers.isEmpty ? m.startsWith('a') && m.trim().length > 1 && m.length <= 141 : moves(seat).contains(m);
  @override
  void resolve(Map<int, String> p) {
    if (answers.isEmpty) {
      answers = {for (final e in p.entries) e.key: e.value.substring(1).trim()};
      shown = [...waiting]..shuffle(r);
      return;
    }
    final n = <int, int>{};
    for (final v in p.values) {
      final s = int.parse(v.substring(1));
      n[s] = (n[s] ?? 0) + 1;
      score[s]++;
    }
    past.add((question, answers, n));
    answers = {};
    round++;
  }

  @override
  String bot(int seat, int level, math.Random r) => answers.isEmpty ? 'a${kSillyAnswers[r.nextInt(kSillyAnswers.length)]}' : super.bot(seat, level, r);
  @override
  List<int> get scores => [for (final s in score) s];
  @override
  int get turnSeconds => answers.isEmpty ? 75 : 30;
}

// ---------------------------------------------------------------- drawing

/// One draws a word, the others guess it. "p0" picks a word, "s<colour>,<width>:
/// x,y,x,y…" is a line (0 to 1000), "z" takes one back, "g<word>" guesses, "t"
/// ends the time.
class DrawTogether extends TableGame {
  DrawTogether(super.seats, super.seed) : score = List.filled(seats, 0) {
    words = [...kDrawWords]..shuffle(r);
    _offer();
  }
  final List<int> score;
  late final List<String> words;
  int artist = 0, round = 0;
  List<String> offer = [];
  String word = '';
  final List<String> lines = [];
  final List<(int, String, bool)> guesses = [];
  final Set<int> right = {};
  final Set<int> timeUp = {};
  (String, int)? before;
  int get rounds => seats * (seats < 4 ? 2 : 1);
  void _offer() {
    offer = [for (var i = 0; i < 3; i++) words[(round * 3 + i) % words.length]];
    // One of them is something a bot can draw.
    final l = [for (final k in kBotDrawings.keys) if (!offer.contains(k)) k];
    offer[2] = l[(words.indexOf('cat') + 1 + round) % l.length];
    word = '';
    lines.clear();
    guesses.clear();
    right.clear();
    timeUp.clear();
  }

  @override
  bool get over => round >= rounds;
  @override
  List<int> get turns => over ? const [] : word.isEmpty ? [artist] : [for (var s = 0; s < seats; s++) if (!right.contains(s)) s];
  @override
  List<String> moves(int seat) => word.isEmpty ? const ['p0', 'p1', 'p2'] : ['t'];
  static String _n(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
  @override
  bool play(int seat, String m) {
    if (!turns.contains(seat) || m.isEmpty) return false;
    final t = m.substring(1);
    switch (m[0]) {
      case 'p':
        if (word.isNotEmpty || !const ['0', '1', '2'].contains(t)) return false;
        word = offer[int.parse(t)];
        note = '';
      case 's':
        if (seat != artist || word.isEmpty || t.length > 4000 || lines.length > 400) return false;
        lines.add(t);
      case 'z':
        if (seat != artist || lines.isEmpty) return false;
        lines.removeLast();
      case 'g':
        if (seat == artist || word.isEmpty || t.trim().isEmpty || t.length > 40) return false;
        final ok = _n(t) == _n(word);
        guesses.add((seat, ok ? '' : t.trim(), ok));
        if (ok) {
          right.add(seat);
          final n = math.max(2, 7 - right.length);
          score[seat] += n;
          score[artist] += 3;
          if (right.length == seats - 1) _next();
        }
      case 't':
        if (word.isEmpty) return false;
        timeUp.add(seat);
        // The artist's clock decides, or everyone else's.
        if (seat == artist || timeUp.length >= seats - 1) _next();
      default:
        return false;
    }
    return true;
  }

  void _next() {
    before = (word, right.length);
    note = 'It was "$word"';
    round++;
    artist = round % seats;
    _offer();
  }

  /// A bot draws the picture that belongs to the word, and guesses late.
  @override
  String bot(int seat, int level, math.Random r) {
    if (word.isEmpty) {
      final k = offer.indexWhere(kBotDrawings.containsKey);
      return 'p${k < 0 ? 0 : k}';
    }
    if (seat == artist) {
      final d = kBotDrawings[word] ?? kBotDrawings.values.first;
      return lines.length < d.length ? 's${d[lines.length]}' : 'wait';
    }
    final said = guesses.where((g) => g.$1 == seat).length, pen = lines.fold(0, (a, l) => a + l.length);
    if (pen > 250 && r.nextInt(const [26, 14, 8][level]) == 0) return 'g$word';
    if (said < 4 && r.nextInt(10) == 0) return 'g${words[r.nextInt(words.length)]}';
    return 'wait';
  }

  @override
  List<int> get scores => [...score];
  @override
  int get turnSeconds => word.isEmpty ? 20 : 80;
}

// ---------------------------------------------------------------- guess who

/// Everyone has a secret agent out of 24. Ask one thing a turn: "q<fact>=<value>",
/// or say who it is: "g<agent>".
class GuessWho extends TableGame {
  /// [facts]: for each agent, its facts by name.
  GuessWho(int seed, List<String> agents, this.facts) : super(2, seed) {
    board = ([...agents]..shuffle(r)).take(24).toList()..sort();
    secret = [board[r.nextInt(board.length)], board[r.nextInt(board.length)]];
  }
  final Map<String, Map<String, String>> facts;
  late final List<String> board;
  late final List<String> secret;

  /// What each player has asked and heard: (question, yes).
  final List<List<(String, bool)>> asked = [[], []];
  int turn = 0, won = -1;
  @override
  bool get over => won >= 0;
  @override
  List<int> get turns => over ? const [] : [turn];

  bool _is(String agent, String q) {
    final x = q.split('=');
    return facts[agent]?[x[0]] == x[1];
  }

  /// Who it can still be, for [seat].
  List<String> left(int seat) => [for (final a in board) if (asked[seat].every((q) => q.$1.startsWith('g') ? a != q.$1.substring(1) : _is(a, q.$1) == q.$2)) a];

  /// Every question that says something about the board.
  Map<String, List<String>> get questions {
    final out = <String, List<String>>{};
    for (final a in board) {
      (facts[a] ?? const {}).forEach((k, v) {
        final l = out[k] ??= [];
        if (!l.contains(v)) l.add(v);
      });
    }
    for (final l in out.values) {
      l.sort();
    }
    return out;
  }

  @override
  List<String> moves(int seat) => [for (final e in questions.entries) for (final v in e.value) 'q${e.key}=$v', for (final a in board) 'g$a'];
  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    final x = m.substring(1), his = secret[1 - seat];
    if (m[0] == 'g') {
      if (x == his) {
        won = seat;
        note = 'Yes, it was $x!';
        return true;
      }
      asked[seat].add(('g$x', false));
      note = 'No, it isn\'t $x';
    } else {
      final yes = _is(his, x);
      asked[seat].add((x, yes));
      note = '${x[0].toUpperCase()}${x.substring(1).replaceAll('=', ': ')}? ${yes ? 'Yes' : 'No'}';
    }
    turn = 1 - seat;
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = left(seat);
    if (l.length < 3 || (level == 0 && r.nextInt(8) == 0)) return 'g${l[r.nextInt(l.length)]}';
    final q = [for (final m in moves(seat)) if (m[0] == 'q') m.substring(1)].where((q) {
      final n = l.where((a) => _is(a, q)).length;
      return n > 0 && n < l.length;
    }).toList()..shuffle(r);
    if (q.isEmpty) return 'g${l[r.nextInt(l.length)]}';
    if (level == 0) return 'q${q.first}';
    q.sort((a, b) => (l.where((x) => _is(x, a)).length * 2 - l.length).abs().compareTo((l.where((x) => _is(x, b)).length * 2 - l.length).abs()));
    return 'q${q.first}';
  }

  @override
  List<int> get scores => [for (var s = 0; s < 2; s++) s == won ? 3 : 0];
}

// ---------------------------------------------------------------- word board

const _letters = {'a': (9, 1), 'b': (2, 3), 'c': (2, 3), 'd': (4, 2), 'e': (12, 1), 'f': (2, 4), 'g': (3, 2), 'h': (2, 4), 'i': (9, 1), 'j': (1, 8), 'k': (1, 5), 'l': (4, 1), 'm': (2, 3), 'n': (6, 1), 'o': (8, 1), 'p': (2, 3), 'q': (1, 10), 'r': (6, 1), 's': (4, 1), 't': (6, 1), 'u': (4, 1), 'v': (2, 4), 'w': (2, 4), 'x': (1, 8), 'y': (2, 4), 'z': (1, 10), '?': (2, 0)};
int letterWorth(String l) => _letters[l]?.$2 ?? 0;

/// Words crossing on a board. "w<square><a|d>:<letters>" where a capital is a
/// blank; "x<letters>" swaps, "pass" passes.
class WordBoard extends TableGame {
  WordBoard(super.seats, super.seed, this.book, {this.n = 15}) : score = List.filled(seats, 0) {
    final part = n < 15 ? 0.65 : 1.0;
    bag = [for (final e in _letters.entries) for (var i = 0; i < math.max(1, (e.value.$1 * part).round()); i++) e.key]..shuffle(r);
    racks = [for (var s = 0; s < seats; s++) [for (var i = 0; i < 7; i++) bag.removeLast()]];
    at = List.filled(n * n, '');
  }
  final WordBook book;
  final int n;
  final List<int> score;
  late List<String> bag;
  late final List<List<String>> racks;
  late final List<String> at;
  int turn = 0, passes = 0;
  List<int> last = [];
  String lastWord = '';
  bool ended = false;

  /// What a square multiplies: 2 and 3 for the letter, 12 and 13 for the word.
  int bonus(int i) {
    final x = (i % n - n ~/ 2).abs(), y = (i ~/ n - n ~/ 2).abs(), a = math.min(x, y), b = math.max(x, y), e = n ~/ 2;
    if (a == 0 && b == 0) return 12;
    if (a == e && b == e || a == 0 && b == e) return 13;
    if (a == b) return a == 1 ? 2 : a == 2 ? 3 : 12;
    if (a == e - 4 && b == e || a == 0 && b == e - 3 || a == 1 && b == e - 1) return 2;
    if (a == 2 && b == e - 1) return 3;
    return 0;
  }

  bool get first => at.every((x) => x.isEmpty);
  @override
  bool get over => ended;
  @override
  List<int> get turns => ended ? const [] : [turn];
  @override
  List<String> moves(int seat) => ['pass', if (bag.length >= 7) 'x${racks[seat].join()}'];

  /// The words a play makes and its points; the reason when it isn't allowed.
  (String?, int, List<String>, List<int>) check(int seat, int start, bool down, String letters) {
    (String?, int, List<String>, List<int>) no(String why) => (why, 0, const [], const []);
    final rack = [...racks[seat]], put = <int, String>{}, step = down ? n : 1;
    bool on(int i, int from) => i >= 0 && i < n * n && (down || i ~/ n == from ~/ n);
    var i = start;
    for (final l in letters.split('')) {
      while (on(i, start) && at[i].isNotEmpty) {
        i += step;
      }
      if (!on(i, start)) return no('It goes over the edge');
      final want = l == l.toLowerCase() ? l : '?';
      if (!rack.remove(want)) return no('You don\'t have those letters');
      put[i] = l;
      i += step;
    }
    if (put.isEmpty) return no('Lay a letter');
    String l(int i) => put[i] ?? at[i];
    final touches = put.keys.any((i) => [if (i % n > 0) i - 1, if (i % n < n - 1) i + 1, if (i >= n) i - n, if (i < n * (n - 1)) i + n].any((k) => at[k].isNotEmpty));
    if (first) {
      if (!put.containsKey(n * n ~/ 2)) return no('The first word covers the middle');
      if (put.length < 2) return no('Two letters or more');
    } else if (!touches) {
      return no('It has to touch a word');
    }
    final words = <String>[];
    var points = 0;
    void word(int i, int d) {
      bool ok(int k, int from) => k >= 0 && k < n * n && (d != 1 || k ~/ n == from ~/ n) && l(k).isNotEmpty;
      var a = i;
      while (ok(a - d, a)) {
        a -= d;
      }
      final cells = [for (var k = a; ok(k, a); k += d) k];
      if (cells.length < 2) return;
      var sum = 0, times = 1;
      for (final c in cells) {
        final w = l(c) == l(c).toLowerCase() ? letterWorth(l(c)) : 0, b = put.containsKey(c) ? bonus(c) : 0;
        sum += w * (b == 2 || b == 3 ? b : 1);
        if (b > 10) times *= b - 10;
      }
      words.add(cells.map(l).join().toLowerCase());
      points += sum * times;
    }

    word(put.keys.first, step);
    for (final k in put.keys) {
      word(k, down ? 1 : n);
    }
    if (words.isEmpty) return no('Make a word');
    final bad = words.where((w) => !book.has(w)).firstOrNull;
    if (bad != null) return no('"$bad" isn\'t in the dictionary');
    return (null, points + (put.length == 7 ? 50 : 0), words, put.keys.toList());
  }

  void _after(int seat) {
    if (passes >= seats * 2 || (bag.isEmpty && racks[seat].isEmpty)) {
      ended = true;
      var got = 0;
      for (var s = 0; s < seats; s++) {
        final x = racks[s].fold(0, (a, l) => a + letterWorth(l));
        score[s] -= x;
        got += x;
      }
      if (racks[seat].isEmpty) score[seat] += got;
    }
    turn = (turn + 1) % seats;
  }

  @override
  bool play(int seat, String m) {
    if (ended || seat != turn) return false;
    if (m == 'pass') {
      passes++;
      last = [];
      note = 'Passed';
      _after(seat);
      return true;
    }
    if (m[0] == 'x') {
      final l = m.substring(1).split(''), rack = [...racks[seat]];
      if (bag.length < 7 || l.isEmpty || !l.every(rack.remove)) return false;
      final now = [for (var i = 0; i < l.length; i++) bag.removeLast()];
      bag = [...bag, ...l]..shuffle(r);
      racks[seat] = [...rack, ...now];
      passes++;
      last = [];
      note = 'Swapped ${l.length} letters';
      _after(seat);
      return true;
    }
    final x = RegExp(r'^w(\d+)([ad]):([a-zA-Z]+)$').firstMatch(m);
    if (x == null) return false;
    final (why, points, words, cells) = check(seat, int.parse(x[1]!), x[2] == 'd', x[3]!);
    if (why != null) return false;
    for (final (i, l) in x[3]!.split('').indexed) {
      at[cells[i]] = l;
      racks[seat].remove(l == l.toLowerCase() ? l : '?');
    }
    while (racks[seat].length < 7 && bag.isNotEmpty) {
      racks[seat].add(bag.removeLast());
    }
    score[seat] += points;
    passes = 0;
    last = cells;
    lastWord = words.first;
    note = '${words.first.toUpperCase()}: +$points';
    _after(seat);
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final rack = racks[seat], easy = level < 2, tried = <(int, String)>[];
    final real = rack.where((l) => l != '?').toList(), blank = rack.length - real.length;
    // For each line that touches the board, walk through the words that can go there.
    final rows = <(int, bool)>[for (var s = 0; s < n * n; s++) for (final d in const [false, true]) (s, d)]..shuffle(r);
    var left = const [1200, 5000, 16000][level];
    for (final (s, down) in rows) {
      if (left <= 0) break;
      final step = down ? n : 1, end = down ? (n - 1) * n + s % n : (s ~/ n + 1) * n - 1;
      if ((down ? s >= n : s % n > 0) && at[s - step].isNotEmpty) continue;
      // Does it reach a letter within seven squares?
      var reach = -1, free = 0;
      for (var i = s; i <= end && free <= rack.length; i += step) {
        if (at[i].isEmpty) free++;
        if (first ? i == n * n ~/ 2 : at[i].isNotEmpty || [if (i % n > 0) i - 1, if (i % n < n - 1) i + 1, if (i >= n) i - n, if (i < n * (n - 1)) i + n].any((k) => at[k].isNotEmpty)) {
          reach = i;
          break;
        }
      }
      if (reach < 0 || free > rack.length) continue;
      void go(int i, String word, String put, List<String> have, int blanks) {
        if (--left < 0) return;
        if (i > end || at[i].isEmpty) {
          if (put.isNotEmpty && word.length > 1 && i > reach && (easy ? book.isCommon(word) : book.has(word))) {
            final (why, p, _, _) = check(seat, s, down, put);
            if (why == null) tried.add((p, 'w$s${down ? 'd' : 'a'}:$put'));
          }
          if (i > end || put.length >= rack.length) return;
          for (final l in have.toSet()) {
            if (book.starts(word + l, easy: easy)) go(i + step, word + l, put + l, [...have]..remove(l), blanks);
          }
          if (blanks > 0 && word.length < 4) {
            for (final l in const ['e', 's', 'a', 'r', 't']) {
              if (book.starts(word + l, easy: easy)) go(i + step, word + l, put + l.toUpperCase(), have, blanks - 1);
            }
          }
          return;
        }
        final w = word + at[i].toLowerCase();
        if (book.starts(w, easy: easy)) go(i + step, w, put, have, blanks);
      }

      go(s, '', '', real, blank);
    }
    if (tried.isEmpty) return bag.length >= 7 ? 'x${rack.take(4).join()}' : 'pass';
    tried.sort((a, b) => b.$1.compareTo(a.$1));
    return tried[level == 2 ? 0 : math.min(tried.length - 1, r.nextInt(level == 1 ? 4 : 12))].$2;
  }

  @override
  List<int> get scores => [for (final s in score) math.max(0, s)];
  @override
  int get turnSeconds => 90;
}

// ---------------------------------------------------------------- match monsters

/// A board of 7 by 7 gems for two. Two swaps a turn; each colour charges one of
/// your monsters, and a charged one attacks. "a-b" swaps, "m<k>" attacks.
class MatchMonsters extends TableGame {
  MatchMonsters(int seed) : super(2, seed) {
    at = List.filled(n * n, 0);
    for (var i = 0; i < at.length; i++) {
      do {
        at[i] = r.nextInt(5);
      } while ((i % n > 1 && at[i - 1] == at[i] && at[i - 2] == at[i]) || (i >= 2 * n && at[i - n] == at[i] && at[i - 2 * n] == at[i]));
    }
  }
  static const n = 7;

  /// Name, what it costs, the damage, and healing.
  static const monsters = [('Emberfang', 8, 16, 0), ('Tidejaw', 7, 11, 5), ('Thornback', 6, 11, 0), ('Voltwing', 9, 20, 0), ('Duskmaw', 7, 9, 9)];
  late final List<int> at;
  final List<int> life = [80, 80];
  final List<List<int>> charge = [[0, 0, 0, 0, 0], [0, 0, 0, 0, 0]];
  int turn = 0, left = 2, count = 0;
  List<int> cleared = [];
  int combo = 0;

  /// The last attack: monster and damage.
  (int, int)? hit;
  @override
  bool get over => life.any((l) => l <= 0) || count > 200;
  @override
  List<int> get turns => over ? const [] : [turn];

  static Set<int> runs(List<int> b) {
    final out = <int>{};
    for (var i = 0; i < n * n; i++) {
      if (b[i] < 0) continue;
      if (i % n < n - 2 && b[i + 1] == b[i] && b[i + 2] == b[i]) out.addAll([i, i + 1, i + 2]);
      if (i < n * (n - 2) && b[i + n] == b[i] && b[i + 2 * n] == b[i]) out.addAll([i, i + n, i + 2 * n]);
    }
    return out;
  }

  List<String> _swaps() {
    final out = <String>[];
    for (var i = 0; i < n * n; i++) {
      for (final d in [if (i % n < n - 1) 1, if (i < n * (n - 1)) n]) {
        final b = [...at], t = b[i];
        b[i] = b[i + d];
        b[i + d] = t;
        if (runs(b).isNotEmpty) out.add('$i-${i + d}');
      }
    }
    return out;
  }

  @override
  List<String> moves(int seat) => [for (var k = 0; k < 5; k++) if (charge[seat][k] >= monsters[k].$2) 'm$k', ..._swaps()];
  void _next() {
    left = 2;
    turn = 1 - turn;
  }

  @override
  bool play(int seat, String m) {
    if (over || seat != turn) return false;
    hit = null;
    if (m.startsWith('m')) {
      final k = int.tryParse(m.substring(1)) ?? -1;
      if (k < 0 || k > 4 || charge[seat][k] < monsters[k].$2) return false;
      charge[seat][k] = 0;
      life[1 - seat] = math.max(0, life[1 - seat] - monsters[k].$3);
      life[seat] = math.min(80, life[seat] + monsters[k].$4);
      hit = (k, monsters[k].$3);
      note = '${monsters[k].$1} hits for ${monsters[k].$3}';
      count++;
      return true;
    }
    if (!_swaps().contains(m)) return false;
    final x = m.split('-').map(int.parse).toList(), t = at[x[0]];
    at[x[0]] = at[x[1]];
    at[x[1]] = t;
    cleared = [];
    combo = 0;
    var big = false;
    while (true) {
      final g = runs(at);
      if (g.isEmpty) break;
      combo++;
      cleared.addAll(g);
      for (final i in g) {
        charge[seat][at[i]] = math.min(monsters[at[i]].$2, charge[seat][at[i]] + 1);
      }
      if (combo == 1 && g.length > 3) big = true;
      for (final i in g) {
        at[i] = -1;
      }
      for (var c = 0; c < n; c++) {
        final l = [for (var y = n - 1; y >= 0; y--) if (at[y * n + c] >= 0) at[y * n + c]];
        for (var y = n - 1, k = 0; y >= 0; y--, k++) {
          at[y * n + c] = k < l.length ? l[k] : r.nextInt(5);
        }
      }
    }
    count++;
    note = big ? 'Four or more: one more move' : combo > 1 ? '$combo in a row' : '';
    if (!big) left--;
    // Never a board without a move.
    while (_swaps().isEmpty) {
      at.shuffle(r);
    }
    if (left == 0) _next();
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat), m = l.where((x) => x[0] == 'm').toList();
    if (m.isNotEmpty) return m.last;
    if (level == 0) return l[r.nextInt(l.length)];
    double rate(String m) {
      final x = m.split('-').map(int.parse).toList(), b = [...at], t = b[x[0]];
      b[x[0]] = b[x[1]];
      b[x[1]] = t;
      final g = runs(b);
      return g.length * 2.0 + (g.length > 3 ? 4 : 0) + g.fold(0.0, (a, i) => a + charge[seat][b[i]] / monsters[b[i]].$2) + r.nextDouble();
    }

    return l.reduce((a, b) => rate(a) >= rate(b) ? a : b);
  }

  @override
  List<int> get scores => [...life];
}

// ---------------------------------------------------------------- brawlbots

/// Tanks in an arena with walls. Everyone plans at once: "<steps in x>,<in y>,
/// <aim x>,<aim y>", then all drive and all fire.
class Brawlbots extends TogetherGameBase {
  Brawlbots(super.seats, super.seed) : life = List.filled(seats, 100) {
    const spots = [(1, 1), (size - 2, size - 2), (size - 2, 1), (1, size - 2), (size ~/ 2, 1), (size ~/ 2, size - 2)];
    at = [for (var s = 0; s < seats; s++) spots[s]];
    for (var s = 0; s < seats; s++) {
      life[s] = model(s).$4;
    }
    for (var k = 0; k < 9; k++) {
      final x = 1 + r.nextInt(size - 2), y = 1 + r.nextInt(size - 2);
      if (!at.any((p) => (p.$1 - x).abs() + (p.$2 - y).abs() < 3)) walls.add((x, y));
    }
  }
  static const size = 11, models = [('Bulwark', 1, 26, 130), ('Dash', 3, 20, 85), ('Longshot', 2, 24, 95), ('Scrapper', 2, 30, 90), ('Medic', 2, 18, 100), ('Nova', 1, 34, 90)];
  final List<int> life;
  late List<(int, int)> at;
  final Set<(int, int)> walls = {};
  int round = 0;

  /// What happened in the last round, to show: paths, shots (from, to, who was hit).
  List<((int, int), (int, int))> drove = [];
  List<(int, (int, int), (int, int), int)> shots = [];
  final List<int> hits = [];

  /// The ring that burns, closing from round 6.
  int get ring => math.max(0, math.min(size ~/ 2 - 1, (round - 5) ~/ 2));
  bool burns((int, int) p) => p.$1 < ring || p.$2 < ring || p.$1 >= size - ring || p.$2 >= size - ring;
  (String, int, int, int) model(int s) => models[s % models.length];
  @override
  List<int> get waiting => [for (var s = 0; s < seats; s++) if (life[s] > 0) s];
  @override
  bool get over => waiting.length < 2 || round > 30;
  @override
  List<String> moves(int seat) => ['0,0,1,0'];
  @override
  bool allowed(int seat, String m) {
    final x = m.split(',').map(int.tryParse).toList();
    return x.length == 4 && !x.contains(null) && x[0]!.abs() + x[1]!.abs() <= model(seat).$2 && (x[2] != 0 || x[3] != 0) && x[2]!.abs() <= 20 && x[3]!.abs() <= 20 && free((at[seat].$1 + x[0]!, at[seat].$2 + x[1]!));
  }

  bool free((int, int) p) => p.$1 >= 0 && p.$2 >= 0 && p.$1 < size && p.$2 < size && !walls.contains(p);

  /// Where a shot ends, and who it hits (-1 nobody).
  ((int, int), int) ray((int, int) from, int dx, int dy, List<(int, int)> who, int me) {
    final n = math.max(dx.abs(), dy.abs());
    var last = from;
    if (n == 0) return (from, -1);
    for (var i = 1; i < 40; i++) {
      // Whole numbers only, so every device agrees.
      final p = (from.$1 + _div(dx * i, n), from.$2 + _div(dy * i, n));
      if (!free(p)) return (walls.contains(p) ? p : last, -1);
      for (final (s, q) in who.indexed) {
        if (s != me && life[s] > 0 && q == p) return (p, s);
      }
      last = p;
    }
    return (last, -1);
  }

  static int _div(int a, int b) => a >= 0 ? (a * 2 + b) ~/ (b * 2) : -((-a * 2 + b) ~/ (b * 2));
  @override
  void resolve(Map<int, String> p) {
    round++;
    drove = [for (final x in at) (x, x)];
    shots = [];
    final want = <int, (int, int)>{};
    final x = {for (final e in p.entries) e.key: e.value.split(',').map(int.parse).toList()};
    for (final e in x.entries) {
      want[e.key] = (at[e.key].$1 + e.value[0], at[e.key].$2 + e.value[1]);
    }
    // Two in one place: both stay.
    final next = [...at];
    for (final e in want.entries) {
      final clash = want.entries.any((o) => o.key != e.key && o.value == e.value) || [for (final s in waiting) if (s != e.key) at[s]].contains(e.value);
      if (!clash) next[e.key] = e.value;
      drove[e.key] = (at[e.key], next[e.key]);
    }
    at = next;
    final hurt = List.filled(seats, 0);
    for (final e in x.entries) {
      final (to, s) = ray(at[e.key], e.value[2], e.value[3], at, e.key);
      shots.add((e.key, at[e.key], to, s));
      if (s >= 0) hurt[s] += model(e.key).$3;
      if (model(e.key).$1 == 'Medic') life[e.key] = math.min(model(e.key).$4, life[e.key] + 5);
    }
    final had = waiting;
    for (final s in had) {
      if (burns(at[s])) hurt[s] += 15;
      life[s] = math.max(0, life[s] - hurt[s]);
    }
    // All gone at once: the healthiest stays standing.
    if (waiting.isEmpty) {
      final best = had.reduce((a, b) => hurt[a] <= hurt[b] ? a : b);
      life[best] = 1;
    }
    for (final s in had) {
      if (life[s] == 0) out.add(s);
    }
    note = had.where((s) => life[s] == 0).isEmpty ? '' : 'Knocked out!';
  }

  final List<int> out = [];
  @override
  String bot(int seat, int level, math.Random r) {
    final me = at[seat], foes = [for (final s in waiting) if (s != seat) s], k = model(seat).$2;
    var best = '', top = -1e9;
    for (var t = 0; t < const [6, 30, 90][level]; t++) {
      final dx = r.nextInt(k * 2 + 1) - k, left = k - dx.abs(), dy = left == 0 ? 0 : r.nextInt(left * 2 + 1) - left, p = (me.$1 + dx, me.$2 + dy);
      if (!free(p)) continue;
      final f = foes[r.nextInt(foes.length)];
      // Lead the target a little sometimes.
      final ax = at[f].$1 + (r.nextInt(3) == 0 ? r.nextInt(3) - 1 : 0) - p.$1, ay = at[f].$2 + (r.nextInt(3) == 0 ? r.nextInt(3) - 1 : 0) - p.$2;
      if (ax == 0 && ay == 0) continue;
      var v = ray(p, ax, ay, at, seat).$2 >= 0 ? 30.0 : 0.0;
      for (final o in foes) {
        if (ray(at[o], p.$1 - at[o].$1, p.$2 - at[o].$2, [...at]..[seat] = p, o).$2 == seat) v -= level == 2 ? 9.0 : 4.0;
      }
      if (burns(p)) v -= 40;
      if (p == me) v -= 6;
      v += r.nextDouble() * 6;
      if (v > top) {
        top = v;
        best = '$dx,$dy,$ax,$ay';
      }
    }
    return best.isEmpty ? '0,0,${foes.isEmpty ? 1 : (at[foes.first].$1 - me.$1 == 0 && at[foes.first].$2 - me.$2 == 0 ? 1 : at[foes.first].$1 - me.$1)},${foes.isEmpty ? 0 : at[foes.first].$2 - me.$2}' : best;
  }

  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) life[s] > 0 ? 1000 + life[s] : out.indexOf(s)];
  @override
  int get turnSeconds => 25;
}

// ---------------------------------------------------------------- blitz league

class BlitzUnit {
  BlitzUnit(this.owner, this.kind, this.x) : life = BlitzLeague.units[kind].life;
  final int owner, kind;
  int x, life;
  int wait = 0;
}

typedef BlitzKind = ({String name, int cost, int life, int hit, int reach, int speed});

/// One lane, two bases. Every few seconds both choose what to send: "u<kind>" or
/// "save". Everything walks and fights by itself in between.
class BlitzLeague extends TogetherGameBase {
  BlitzLeague(int seed) : super(2, seed);
  static const lane = 1000, steps = 30;
  static const List<BlitzKind> units = [
    (name: 'Runner', cost: 2, life: 30, hit: 8, reach: 40, speed: 14),
    (name: 'Guard', cost: 3, life: 90, hit: 7, reach: 40, speed: 7),
    (name: 'Archer', cost: 3, life: 32, hit: 9, reach: 190, speed: 8),
    (name: 'Blaster', cost: 5, life: 45, hit: 22, reach: 130, speed: 7),
    (name: 'Giant', cost: 6, life: 210, hit: 18, reach: 50, speed: 5),
  ];
  final List<int> base = [300, 300], energy = [4, 4];
  final List<BlitzUnit> field = [];
  int round = 0;

  /// Every step of the last round, to show: where each unit was, with its life.
  List<List<(int, int, int, int)>> film = [];
  @override
  List<int> get waiting => const [0, 1];
  @override
  bool get over => base.any((b) => b <= 0) || round >= 45;
  @override
  List<String> moves(int seat) => ['save', for (final (i, u) in units.indexed) if (u.cost <= energy[seat]) 'u$i'];
  @override
  void resolve(Map<int, String> p) {
    round++;
    for (var s = 0; s < 2; s++) {
      if (p[s]![0] == 'u') {
        final k = int.parse(p[s]!.substring(1));
        energy[s] -= units[k].cost;
        field.add(BlitzUnit(s, k, s == 0 ? 0 : lane));
      }
      energy[s] = math.min(10, energy[s] + (round > 25 ? 3 : 2));
    }
    film = [];
    for (var t = 0; t < steps; t++) {
      final hurt = <BlitzUnit, int>{}, hitBase = [0, 0];
      for (final u in field) {
        final k = units[u.kind], d = u.owner == 0 ? 1 : -1;
        final foes = field.where((f) => f.owner != u.owner && (f.x - u.x) * d >= -30 && (f.x - u.x).abs() <= k.reach).toList()..sort((a, b) => (a.x - u.x).abs().compareTo((b.x - u.x).abs()));
        final end = u.owner == 0 ? lane - u.x : u.x;
        if (foes.isNotEmpty || end <= k.reach) {
          if (u.wait-- <= 0) {
            u.wait = 7;
            foes.isNotEmpty ? hurt[foes.first] = (hurt[foes.first] ?? 0) + k.hit : hitBase[1 - u.owner] += k.hit;
          }
        } else {
          u.x = (u.x + k.speed * d).clamp(0, lane);
        }
      }
      hurt.forEach((u, n) => u.life -= n);
      field.removeWhere((u) => u.life <= 0);
      for (var s = 0; s < 2; s++) {
        base[s] = math.max(0, base[s] - hitBase[s]);
      }
      film.add([for (final u in field) (u.owner, u.kind, u.x, u.life)]);
    }
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat);
    if (level == 0) return l[r.nextInt(l.length)];
    final foe = field.where((u) => u.owner != seat).toList(), near = foe.where((u) => seat == 0 ? u.x < 450 : u.x > 550).length, mine = field.where((u) => u.owner == seat).length;
    if (near == 0 && energy[seat] < (level == 2 ? 6 : 5) && r.nextInt(4) > 0) return 'save';
    double rate(String m) {
      if (m == 'save') return near > 0 ? -5 : 1;
      final k = int.parse(m.substring(1));
      return units[k].cost * 1.0 + (k == 2 && mine > 0 ? 2.5 : 0) + (k == 1 && near > 0 ? 2 : 0) + (k == 3 && foe.length > 1 ? 2 : 0) + r.nextDouble() * 2;
    }

    return l.reduce((a, b) => rate(a) >= rate(b) ? a : b);
  }

  @override
  List<int> get scores => [...base];
  @override
  int get turnSeconds => 6;
}

// ---------------------------------------------------------------- dungeon tales

class DungeonHero {
  DungeonHero(this.name, this.life, this.hit, this.skill, this.about) : most = life;
  final String name, skill, about;
  final int hit;
  int life, most, rest = 0, guard = 0, more = 0;
}

/// Everyone together against the dungeon: six rooms of monsters and a boss. All
/// choose, then the heroes act, then the monsters. "a<k>" attacks, "skill",
/// "guard", "potion"; "p<k>" picks a find after a room.
class DungeonTales extends TogetherGameBase {
  DungeonTales(super.seats, super.seed) {
    heroes = [
      for (var s = 0; s < seats; s++)
        switch (s % 4) {
          0 => DungeonHero('Knight', 60, 9, 'Shield wall', 'Everyone takes half the damage this round'),
          1 => DungeonHero('Mage', 38, 8, 'Firestorm', 'Hits every monster for 10'),
          2 => DungeonHero('Healer', 44, 6, 'Blessing', 'Everyone gets 12 life back'),
          _ => DungeonHero('Rogue', 42, 10, 'Ambush', 'One hit for three times the damage'),
        },
    ];
    _room();
  }
  static const rooms = 7;
  static const names = [['Cave rat', 'Slime', 'Bat'], ['Goblin', 'Skeleton', 'Spider'], ['Orc', 'Ghoul', 'Cultist'], ['Ogre', 'Wraith', 'Gargoyle']];
  static const finds = [('Whetstone', '+3 damage'), ('Armor plate', '+12 life, and healed by 12'), ('Potion', 'One more potion for everyone'), ('Hourglass', 'Your skill comes back sooner')];
  late final List<DungeonHero> heroes;
  final List<int> quick = List.filled(8, 0);

  /// Name, life, most life, damage.
  List<(String, int, int, int)> foes = [];
  int room = 0, potions = 3;
  bool loot = false;
  List<String> log = [];
  void _room() {
    room++;
    final k = math.min(3, (room - 1) ~/ 2), strong = 0.7 + seats * 0.3;
    if (room == rooms) {
      foes = [('The Hollow King', (150 * strong).round(), (150 * strong).round(), 13), ('Bone servant', 24, 24, 5)];
    } else {
      foes = [
        for (var i = 0; i < 1 + (seats > 2 ? 1 : 0) + r.nextInt(2); i++)
          () {
            final l = ((16 + room * 7) * (seats > 2 ? 1 : 0.8)).round() + r.nextInt(6);
            return (names[k][r.nextInt(3)], l, l, 3 + room + r.nextInt(3));
          }(),
      ];
    }
    log = ['Room $room${room == rooms ? ', the last one' : ''}'];
  }

  @override
  List<int> get waiting => [for (var s = 0; s < seats; s++) if (heroes[s].life > 0) s];
  @override
  bool get over => waiting.isEmpty || room > rooms;
  bool get won => room > rooms && waiting.isNotEmpty;
  @override
  List<String> moves(int seat) => loot
      ? const ['p0', 'p1', 'p2', 'p3']
      : [for (var i = 0; i < foes.length; i++) if (foes[i].$2 > 0) 'a$i', if (heroes[seat].rest == 0) 'skill', 'guard', if (potions > 0) 'potion'];
  void _hit(int i, int n) {
    final f = foes[i];
    foes[i] = (f.$1, math.max(0, f.$2 - n), f.$3, f.$4);
  }

  @override
  void resolve(Map<int, String> p) {
    log = [];
    if (loot) {
      for (final e in p.entries) {
        final h = heroes[e.key];
        switch (e.value) {
          case 'p0':
            h.more += 3;
          case 'p1':
            h.most += 12;
            h.life += 12;
          case 'p2':
            potions++;
          default:
            quick[e.key]++;
        }
      }
      for (final h in heroes) {
        // The fallen get up again, weak.
        h.life = h.life <= 0 ? h.most ~/ 3 : math.min(h.most, h.life + h.most ~/ 5);
      }
      loot = false;
      _room();
      return;
    }
    var wall = false;
    for (final s in waiting) {
      final h = heroes[s], m = p[s]!;
      h.guard = 0;
      if (h.rest > 0) h.rest--;
      int target(int want) => want < foes.length && foes[want].$2 > 0 ? want : foes.indexWhere((f) => f.$2 > 0);
      if (m == 'guard') {
        h.guard = 1;
      } else if (m == 'potion' && potions > 0) {
        potions--;
        h.life = math.min(h.most, h.life + 22);
        log.add('{$s} drinks a potion');
      } else if (m == 'skill') {
        h.rest = math.max(1, 3 - quick[s]);
        log.add('{$s}: ${h.skill}!');
        switch (s % 4) {
          case 0:
            wall = true;
          case 1:
            for (var i = 0; i < foes.length; i++) {
              if (foes[i].$2 > 0) _hit(i, 10 + h.more);
            }
          case 2:
            for (final x in heroes) {
              if (x.life > 0) x.life = math.min(x.most, x.life + 12 + h.more);
            }
          default:
            final i = target(0);
            if (i >= 0) _hit(i, (h.hit + h.more) * 3);
        }
      } else {
        final i = target(int.tryParse(m.substring(1)) ?? 0);
        if (i >= 0) {
          final n = h.hit + h.more + r.nextInt(5), crit = r.nextInt(8) == 0;
          _hit(i, crit ? n * 2 : n);
          log.add('{$s} hits the ${foes[i].$1} for ${crit ? '${n * 2}, a great hit' : n}');
        }
      }
    }
    for (final f in foes) {
      if (f.$2 <= 0) continue;
      final l = waiting;
      if (l.isEmpty) break;
      // Someone on guard draws the blows.
      final g = l.where((s) => heroes[s].guard > 0).toList(), t = g.isNotEmpty && r.nextInt(3) > 0 ? g[r.nextInt(g.length)] : l[r.nextInt(l.length)];
      final n = ((f.$4 + r.nextInt(4)) * (wall ? 0.5 : 1) * (heroes[t].guard > 0 ? 0.4 : 1)).round();
      heroes[t].life = math.max(0, heroes[t].life - n);
      log.add('The ${f.$1} hits {$t} for $n${heroes[t].life == 0 ? '. They fall!' : ''}');
    }
    if (foes.every((f) => f.$2 <= 0)) {
      if (room == rooms) {
        room++;
        log.add('The Hollow King is defeated!');
      } else if (waiting.isNotEmpty) {
        loot = true;
        log.add('The room is clear. Everyone picks something.');
      }
    }
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat), h = heroes[seat];
    if (loot) return l[r.nextInt(l.length)];
    if (h.life < h.most * 0.35) return potions > 0 && r.nextBool() ? 'potion' : 'guard';
    final hurt = heroes.where((x) => x.life > 0 && x.life < x.most * 0.7).length;
    if (l.contains('skill') && (seat % 4 == 2 ? hurt > 0 : seat % 4 == 1 ? foes.where((f) => f.$2 > 0).length > 1 || r.nextBool() : true)) return 'skill';
    final a = l.where((m) => m[0] == 'a').toList()..sort((x, y) => foes[int.parse(x.substring(1))].$2.compareTo(foes[int.parse(y.substring(1))].$2));
    return a.first;
  }

  /// Everyone gets the same: it's won or lost together.
  @override
  List<int> get scores => List.filled(seats, won ? 100 + waiting.length * 10 : (room - 1) * 10);
}
