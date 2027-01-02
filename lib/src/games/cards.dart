// VALOWISH 46.0: the card games. Everyone's hand is in the engine; each screen
// only shows its own.
import 'dart:math' as math;

import 'table_game.dart';

int byRank(int a, int b) => cardRank(a) != cardRank(b) ? cardRank(a).compareTo(cardRank(b)) : a.compareTo(b);
int bySuit(int a, int b) => a.compareTo(b);

abstract class CardGame extends TableGame {
  CardGame(super.seats, super.seed);
  late List<List<int>> hands;
  int turn = 0;
}

// ---------------------------------------------------------------- ocho

/// Colours 0 to 3, each with 0 to 9, skip (10), turn around (11) and +2 (12);
/// wild (52) and wild +4 (53). A card is colour * 13 + value, more than one of
/// each. "c5" or "c52:2" with a new colour, "draw", "pass".
class Ocho extends CardGame {
  Ocho(super.seats, super.seed, {this.goal = 200}) : total = List.filled(seats, 0) {
    _deal();
  }
  final int goal;
  final List<int> total;
  List<int> deck = [], pile = [];
  int dir = 1, color = 0, owed = 0;
  bool drew = false;
  static bool wild(int c) => c >= 52;
  static int value(int c) => c % 13;
  void _deal() {
    deck = [for (var c = 0; c < 52; c++) ...[c, if (c % 13 > 0) c], for (var i = 0; i < 4; i++) ...[52, 53]]..shuffle(r);
    hands = [for (var s = 0; s < seats; s++) [for (var i = 0; i < 7; i++) deck.removeLast()]];
    var i = deck.length - 1;
    while (wild(deck[i]) || value(deck[i]) > 9) {
      i--;
    }
    pile = [deck.removeAt(i)];
    color = pile.last ~/ 13;
    dir = 1;
    owed = 0;
    drew = false;
  }

  @override
  bool get over => total.any((t) => t >= goal);
  @override
  List<int> get turns => over ? const [] : [turn];
  bool fits(int c) => wild(c) || c ~/ 13 == color || (!wild(pile.last) && value(c) == value(pile.last));
  @override
  List<String> moves(int seat) {
    final h = hands[seat].toSet();
    if (drew) {
      final c = hands[seat].last;
      return ['pass', if (fits(c)) ...(wild(c) ? [for (var k = 0; k < 4; k++) 'c$c:$k'] : ['c$c'])];
    }
    return [for (final c in h) if (fits(c)) ...(wild(c) ? [for (var k = 0; k < 4; k++) 'c$c:$k'] : ['c$c']), 'draw'];
  }

  void _take(int s, int n) {
    for (var i = 0; i < n; i++) {
      if (deck.isEmpty) {
        deck = pile.sublist(0, pile.length - 1)..shuffle(r);
        pile = [pile.last];
        if (deck.isEmpty) return;
      }
      hands[s].add(deck.removeLast());
    }
  }

  void _step([int n = 1]) {
    turn = ((turn + dir * n) % seats + seats) % seats;
    drew = false;
  }

  static int points(int c) => wild(c) ? 50 : value(c) > 9 ? 20 : value(c);
  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    note = '';
    if (m == 'draw') {
      _take(seat, 1);
      fits(hands[seat].last) ? drew = true : _step();
      return true;
    }
    if (m == 'pass') {
      _step();
      return true;
    }
    final x = m.substring(1).split(':'), c = int.parse(x[0]);
    hands[seat].remove(c);
    pile.add(c);
    color = wild(c) ? int.parse(x[1]) : c ~/ 13;
    if (hands[seat].isEmpty) {
      final got = [for (final h in hands) for (final c in h) points(c)].fold(0, (a, b) => a + b);
      total[seat] += got;
      note = '+$got points';
      won = seat;
      if (!over) {
        _deal();
        turn = (seat + 1) % seats;
      }
      return true;
    }
    final next = ((turn + dir) % seats + seats) % seats, v = wild(c) ? (c == 53 ? 14 : 0) : value(c);
    switch (v) {
      case 10:
        note = 'Skipped';
        _step(2);
      case 11:
        dir = -dir;
        note = 'The other way round';
        _step(seats == 2 ? 2 : 1);
      case 12:
        note = '+2';
        _take(next, 2);
        _step(2);
      case 14:
        note = '+4';
        _take(next, 4);
        _step(2);
      default:
        _step();
    }
    return true;
  }

  int won = -1;
  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat);
    final ok = [for (final m in l) if (m[0] == 'c') m];
    if (level == 0 && ok.isNotEmpty) return ok[r.nextInt(ok.length)];
    int of(int k) => hands[seat].where((c) => !wild(c) && c ~/ 13 == k).length;
    final low = [for (var s = 0; s < seats; s++) if (s != seat) hands[s].length].reduce(math.min);
    double rate(String m) {
      if (m == 'draw' || m == 'pass') return -50;
      final x = m.substring(1).split(':'), c = int.parse(x[0]);
      if (wild(c)) return (low < 3 ? 20 : -20) + of(int.parse(x[1])) * 3.0 + (c == 53 && low < 3 ? 20 : 0);
      return points(c) * 0.5 + of(c ~/ 13) * 2 + (value(c) > 9 && low < 3 ? 25 : 0);
    }

    return l.reduce((a, b) => rate(a) >= rate(b) ? a : b);
  }

  @override
  List<int> get scores => [...total];
  @override
  int get turnSeconds => 25;
}

// ---------------------------------------------------------------- hold'em

/// The best five of seven: higher is better.
int pokerRank(List<int> c) {
  final n = List.filled(13, 0), s = List.filled(4, 0);
  for (final x in c) {
    n[cardRank(x)]++;
    s[cardSuit(x)]++;
  }
  int run(Set<int> has) {
    for (var t = 12; t >= 3; t--) {
      if ([for (var k = 0; k < 5; k++) t - k < 0 ? 12 : t - k].every(has.contains)) return t;
    }
    return -1;
  }

  int pack(int kind, List<int> l) => l.take(5).fold(kind, (a, b) => a * 13 + b) * math.pow(13, 5 - math.min(5, l.length)).toInt();
  final suit = s.indexWhere((x) => x >= 5), by = List.generate(13, (i) => i)..sort((a, b) => n[b] != n[a] ? n[b].compareTo(n[a]) : b.compareTo(a));
  if (suit >= 0) {
    final f = {for (final x in c) if (cardSuit(x) == suit) cardRank(x)}, t = run(f);
    if (t >= 0) return pack(8, [t]);
  }
  final kick = [for (var k = 12; k >= 0; k--) if (n[k] > 0) k];
  if (n[by[0]] == 4) return pack(7, [by[0], kick.firstWhere((k) => k != by[0])]);
  if (n[by[0]] == 3 && n[by[1]] >= 2) return pack(6, [by[0], by[1]]);
  if (suit >= 0) return pack(5, ([for (final x in c) if (cardSuit(x) == suit) cardRank(x)]..sort((a, b) => b.compareTo(a))).take(5).toList());
  final t = run(kick.toSet());
  if (t >= 0) return pack(4, [t]);
  if (n[by[0]] == 3) return pack(3, [by[0], ...kick.where((k) => k != by[0]).take(2)]);
  if (n[by[0]] == 2 && n[by[1]] == 2) return pack(2, [by[0], by[1], kick.firstWhere((k) => k != by[0] && k != by[1])]);
  if (n[by[0]] == 2) return pack(1, [by[0], ...kick.where((k) => k != by[0]).take(3)]);
  return pack(0, kick.take(5).toList());
}

const kPokerHands = ['High card', 'A pair', 'Two pairs', 'Three of a kind', 'A straight', 'A flush', 'A full house', 'Four of a kind', 'A straight flush'];
String pokerName(List<int> c) => kPokerHands[pokerRank(c) ~/ math.pow(13, 5).toInt()];

/// Texas hold'em without real money: chips, blinds that rise, last one standing
/// (or the biggest stack after 40 hands). "fold", "call" and "raise:<to>".
class Holdem extends CardGame {
  Holdem(super.seats, super.seed) : chips = List.filled(seats, 1500) {
    dealer = r.nextInt(seats);
    _deal();
  }
  final List<int> chips;
  late List<int> bets, put, deck;
  late List<bool> folded, acted;
  List<int> board = [];
  int dealer = 0, hand = 0, small = 10;

  /// How the last hand ended: who won what, and the hands that were shown.
  List<(int, int, String)> result = [];
  List<List<int>> shown = [];
  List<int> shownBoard = [];
  List<int> get alive => [for (var s = 0; s < seats; s++) if (chips[s] > 0 || put[s] > 0) s];
  int get top => bets.reduce(math.max);
  int get pot => put.fold(0, (a, b) => a + b);
  int _after(int s, bool Function(int) ok) {
    for (var k = 1; k <= seats; k++) {
      if (ok((s + k) % seats)) return (s + k) % seats;
    }
    return -1;
  }

  void _deal() {
    hand++;
    small = 10 * (1 << math.min(7, (hand - 1) ~/ 6));
    deck = newDeck(r);
    board = [];
    bets = List.filled(seats, 0);
    put = List.filled(seats, 0);
    folded = [for (var s = 0; s < seats; s++) chips[s] <= 0];
    acted = List.filled(seats, false);
    hands = [for (var s = 0; s < seats; s++) chips[s] > 0 ? ([deck.removeLast(), deck.removeLast()]..sort((a, b) => byRank(b, a))) : []];
    dealer = _after(dealer, (s) => chips[s] > 0);
    final two = chips.where((c) => c > 0).length == 2, sb = two ? dealer : _after(dealer, (s) => chips[s] > 0), bb = _after(sb, (s) => chips[s] > 0);
    _bet(sb, small);
    _bet(bb, small * 2);
    turn = _after(bb, _can);
    if (turn < 0) _next();
  }

  bool _can(int s) => !folded[s] && chips[s] > 0;
  void _bet(int s, int n) {
    n = math.min(n, chips[s]);
    chips[s] -= n;
    bets[s] += n;
    put[s] += n;
  }

  @override
  bool get over => chips.where((c) => c > 0).length < 2 && pot == 0 || hand > 40;
  @override
  List<int> get turns => over ? const [] : [turn];
  int get minRaise => top + math.max(small * 2, top);
  @override
  List<String> moves(int seat) {
    final all = bets[seat] + chips[seat], l = <int>{};
    if (all > top && [for (var s = 0; s < seats; s++) if (s != seat && _can(s)) s].isNotEmpty) {
      for (final x in [math.max(minRaise, small * 4), top + pot ~/ 2, top + pot, all]) {
        l.add(x.clamp(math.min(all, minRaise), all));
      }
    }
    return [if (top > bets[seat]) 'fold', 'call', for (final x in l) 'raise:$x'];
  }

  @override
  bool play(int seat, String m) {
    if (over || seat != turn) return false;
    result = [];
    if (m == 'fold') {
      if (top == bets[seat]) return false;
      folded[seat] = true;
      note = 'Fold';
    } else if (m == 'call') {
      note = top == bets[seat] ? 'Check' : 'Call';
      _bet(seat, top - bets[seat]);
    } else if (m.startsWith('raise:')) {
      final to = int.tryParse(m.substring(6)) ?? 0, all = bets[seat] + chips[seat];
      if (to > all || to <= top || (to < minRaise && to != all)) return false;
      note = to == all ? 'All in' : 'Raise to $to';
      _bet(seat, to - bets[seat]);
      acted = List.filled(seats, false);
    } else {
      return false;
    }
    acted[seat] = true;
    _next();
    return true;
  }

  void _next() {
    final inHand = [for (var s = 0; s < seats; s++) if (!folded[s]) s];
    if (inHand.length == 1) return _pay(inHand);
    final n = turn < 0 ? -1 : _after(turn, (s) => _can(s) && (!acted[s] || bets[s] < top));
    if (n >= 0) {
      // Nobody left to bet against.
      if (inHand.where(_can).length > 1 || bets[n] < top) {
        turn = n;
        return;
      }
    }
    bets = List.filled(seats, 0);
    acted = List.filled(seats, false);
    while (true) {
      if (board.length == 5) return _pay(inHand);
      board.addAll([for (var i = 0; i < (board.isEmpty ? 3 : 1); i++) deck.removeLast()]);
      if (inHand.where(_can).length > 1) {
        turn = _after(dealer, _can);
        return;
      }
    }
  }

  void _pay(List<int> l) {
    final left = [...put], won = List.filled(seats, 0);
    final rank = {for (final s in l) s: board.length < 5 ? 0 : pokerRank([...hands[s], ...board])};
    // Side pots: each level of money goes to the best hand that reached it.
    while (left.any((x) => x > 0)) {
      final level = left.where((x) => x > 0).reduce(math.min), from = [for (var s = 0; s < seats; s++) if (left[s] > 0) s];
      final can = from.where(l.contains).toList(), who = can.isEmpty ? l : can;
      final best = who.map((s) => rank[s]!).reduce(math.max), w = who.where((s) => rank[s] == best).toList(), money = level * from.length;
      for (final (i, s) in w.indexed) {
        won[s] += money ~/ w.length + (i < money % w.length ? 1 : 0);
      }
      for (final s in from) {
        left[s] -= level;
      }
    }
    result = [for (var s = 0; s < seats; s++) if (won[s] > 0) (s, won[s], l.length > 1 && board.length == 5 ? pokerName([...hands[s], ...board]) : '')];
    shown = [for (var s = 0; s < seats; s++) l.length > 1 && l.contains(s) ? [...hands[s]] : []];
    shownBoard = [...board];
    for (var s = 0; s < seats; s++) {
      chips[s] += won[s];
    }
    put = List.filled(seats, 0);
    bets = List.filled(seats, 0);
    if (!over) _deal();
  }

  @override
  String bot(int seat, int level, math.Random r) {
    // How often this hand wins against random ones.
    final mine = hands[seat], rest = [for (var c = 0; c < 52; c++) if (!mine.contains(c) && !board.contains(c)) c], foes = math.max(1, folded.where((f) => !f).length - 1);
    var w = 0.0;
    final n = const [30, 80, 160][level];
    for (var t = 0; t < n; t++) {
      final used = <int>{};
      int draw() {
        while (true) {
          final c = rest[r.nextInt(rest.length)];
          if (used.add(c)) return c;
        }
      }

      final b = [...board, for (var i = board.length; i < 5; i++) draw()], me = pokerRank([...mine, ...b]);
      var ok = 1.0;
      for (var f = 0; f < math.min(foes, 3); f++) {
        final x = pokerRank([draw(), draw(), ...b]);
        if (x > me) {
          ok = 0;
          break;
        }
        if (x == me) ok = 0.5;
      }
      w += ok;
    }
    final p = w / n + (r.nextDouble() - 0.5) * const [0.3, 0.14, 0.08][level], need = top - bets[seat], odds = need / (pot + need + 1), l = moves(seat);
    final raises = l.where((m) => m.startsWith('raise')).toList();
    if (raises.isNotEmpty && (p > 0.72 || (p > 0.55 && need == 0 && r.nextBool()) || (level == 2 && need == 0 && r.nextInt(12) == 0))) return raises[p > 0.88 ? r.nextInt(raises.length) : math.min(raises.length - 1, r.nextInt(2))];
    if (need == 0) return 'call';
    return p > odds + 0.06 || (need <= small && p > 0.25) ? 'call' : 'fold';
  }

  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) chips[s] + put[s]];
  @override
  int get turnSeconds => 30;
}

// ---------------------------------------------------------------- gin rummy

/// The least points a hand can hold outside sets and runs, and the groups.
(int, List<List<int>>) bestMelds(List<int> hand) {
  final h = [...hand]..sort();
  final melds = <List<int>>[];
  for (var k = 0; k < 13; k++) {
    final l = h.where((c) => cardRank(c) == k).toList();
    if (l.length >= 3) {
      melds.add(l);
      if (l.length == 4) {
        for (final x in l) {
          melds.add([...l]..remove(x));
        }
      }
    }
  }
  // Runs with the ace low.
  int low(int c) => (cardRank(c) + 1) % 13;
  for (var s = 0; s < 4; s++) {
    final l = h.where((c) => cardSuit(c) == s).toList()..sort((a, b) => low(a).compareTo(low(b)));
    for (var i = 0; i < l.length; i++) {
      for (var j = i + 1; j < l.length && low(l[j]) == low(l[j - 1]) + 1; j++) {
        if (j - i >= 2) melds.add(l.sublist(i, j + 1));
      }
    }
  }
  var best = h.fold(0, (a, c) => a + ginPoints(c));
  var out = <List<int>>[];
  void go(int i, Set<int> used, int left, List<List<int>> l) {
    if (left < best) {
      best = left;
      out = [...l];
    }
    for (var k = i; k < melds.length; k++) {
      if (melds[k].any(used.contains)) continue;
      go(k + 1, {...used, ...melds[k]}, left - melds[k].fold(0, (a, c) => a + ginPoints(c)), [...l, melds[k]]);
    }
  }

  go(0, {}, best, []);
  return (best, out);
}

int ginPoints(int c) => cardRank(c) == 12 ? 1 : math.min(10, cardRank(c) + 2);

/// "deck" or "pile" to draw, then "c12" to throw a card, "k12" to knock with it.
class GinRummy extends CardGame {
  GinRummy(int seed, {this.goal = 60}) : super(2, seed) {
    _deal();
  }
  final int goal;
  final List<int> total = [0, 0];
  List<int> deck = [], pile = [];
  bool drew = false;
  int fromPile = -1, starter = 0;
  List<List<int>> shown = [];
  void _deal() {
    deck = newDeck(r);
    hands = [for (var s = 0; s < 2; s++) [for (var i = 0; i < 10; i++) deck.removeLast()]..sort()];
    pile = [deck.removeLast()];
    turn = starter;
    drew = false;
  }

  @override
  bool get over => total.any((t) => t >= goal);
  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  List<String> moves(int seat) => !drew
      ? ['deck', if (pile.isNotEmpty) 'pile']
      : [for (final c in hands[seat]) if (c != fromPile) 'c$c', for (final c in hands[seat]) if (c != fromPile && bestMelds([...hands[seat]]..remove(c)).$1 <= 10) 'k$c'];
  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    note = '';
    if (!drew) {
      final c = m == 'deck' ? deck.removeLast() : pile.removeLast();
      fromPile = m == 'pile' ? c : -1;
      hands[seat] = [...hands[seat], c]..sort();
      drew = true;
      return true;
    }
    final c = int.parse(m.substring(1));
    hands[seat].remove(c);
    pile.add(c);
    drew = false;
    if (m[0] == 'k') {
      final o = 1 - seat;
      final (mine, melds) = bestMelds(hands[seat]);
      // The other one can lay cards off on your groups.
      var theirs = [...hands[o]];
      if (mine > 0) {
        var more = true;
        while (more) {
          more = false;
          for (final x in [...theirs]) {
            final (d, _) = bestMelds(theirs);
            for (final g in melds) {
              if (bestMelds([...g, x]).$1 == 0 && bestMelds([...theirs]..remove(x)).$1 < d) {
                g.add(x);
                theirs.remove(x);
                more = true;
                break;
              }
            }
            if (more) break;
          }
        }
      }
      final left = bestMelds(theirs).$1;
      shown = [for (var s = 0; s < 2; s++) [...hands[s]]];
      if (mine == 0) {
        total[seat] += 25 + left;
        note = 'Gin! +${25 + left}';
        starter = o;
      } else if (left <= mine) {
        total[o] += 25 + mine - left;
        note = 'Undercut! +${25 + mine - left} for the other side';
        starter = seat;
      } else {
        total[seat] += left - mine;
        note = 'Knock: +${left - mine}';
        starter = o;
      }
      if (!over) _deal();
      return true;
    }
    if (deck.length <= 2) {
      note = 'The deck ran out: dealt again';
      _deal();
      return true;
    }
    turn = 1 - seat;
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final h = hands[seat];
    if (!drew) {
      if (pile.isEmpty) return 'deck';
      final now = bestMelds(h).$1, c = pile.last, w = [...h, c];
      final then = [for (final x in h) bestMelds([...w]..remove(x)).$1].reduce(math.min);
      return then < now - (level == 0 ? 6 : 3) ? 'pile' : 'deck';
    }
    double rate(int c) {
      final l = [...h]..remove(c);
      var v = bestMelds(l).$1.toDouble();
      if (level > 0) {
        // Cards that could still become a group.
        for (final a in l) {
          if (l.any((b) => a != b && (cardRank(a) == cardRank(b) || (cardSuit(a) == cardSuit(b) && (a - b).abs() <= 2)))) v -= 0.7;
        }
      }
      return v;
    }

    final l = h.where((c) => c != fromPile).toList()..sort((a, b) => rate(a).compareTo(rate(b)));
    final k = 'k${l.first}', d = bestMelds([...h]..remove(l.first)).$1;
    if (moves(seat).contains(k) && (d <= const [10, 8, 5][level] || deck.length < 16)) return k;
    return 'c${l.first}';
  }

  @override
  List<int> get scores => [...total];
}

// ---------------------------------------------------------------- go fish

/// "a<seat>:<rank>" asks someone for a rank.
class GoFish extends CardGame {
  GoFish(super.seats, super.seed) : books = List.generate(seats, (_) => []) {
    deck = newDeck(r);
    hands = [for (var s = 0; s < seats; s++) [for (var i = 0; i < (seats < 4 ? 7 : 5); i++) deck.removeLast()]];
    for (var s = 0; s < seats; s++) {
      _tidy(s);
    }
  }
  late List<int> deck;
  final List<List<int>> books;

  /// What everyone has heard: who asked for which rank.
  final List<(int, int)> heard = [];
  void _tidy(int s) {
    hands[s].sort(byRank);
    for (var k = 0; k < 13; k++) {
      if (hands[s].where((c) => cardRank(c) == k).length == 4) {
        hands[s].removeWhere((c) => cardRank(c) == k);
        books[s].add(k);
      }
    }
  }

  @override
  bool get over => books.fold(0, (a, b) => a + b.length) == 13;
  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  List<String> moves(int seat) {
    final l = [for (var o = 0; o < seats; o++) if (o != seat && hands[o].isNotEmpty) for (final k in hands[seat].map(cardRank).toSet()) 'a$o:$k'];
    return l.isEmpty ? ['draw'] : l;
  }

  void _pass() {
    for (var k = 0; k < seats; k++) {
      turn = (turn + 1) % seats;
      if (hands[turn].isNotEmpty || deck.isNotEmpty) return;
    }
  }

  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    if (m == 'draw') {
      if (deck.isNotEmpty) {
        hands[seat].add(deck.removeLast());
        _tidy(seat);
      }
      note = '';
      _pass();
      return true;
    }
    final x = m.substring(1).split(':').map(int.parse).toList(), o = x[0], k = x[1], got = hands[o].where((c) => cardRank(c) == k).toList();
    heard.add((seat, k));
    if (got.isNotEmpty) {
      hands[o].removeWhere((c) => cardRank(c) == k);
      hands[seat].addAll(got);
      heard.removeWhere((h) => h.$1 == o && h.$2 == k);
      note = 'Got ${got.length} ${got.length == 1 ? 'card' : 'cards'} of ${kCardRanks[k]}';
      _tidy(seat);
      if (hands[seat].isEmpty && deck.isNotEmpty) hands[seat].add(deck.removeLast());
      if (hands[seat].isEmpty) _pass();
      return true;
    }
    note = 'Go fish!';
    if (deck.isNotEmpty) {
      final c = deck.removeLast();
      hands[seat].add(c);
      _tidy(seat);
      if (cardRank(c) == k) {
        note = 'Fished the ${kCardRanks[k]}: one more turn';
        if (hands[seat].isNotEmpty) return true;
      }
    }
    _pass();
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat);
    if (level > 0 && l.first != 'draw') {
      final h = heard.reversed.take(level == 2 ? 20 : 5).where((h) => h.$1 != seat && hands[seat].any((c) => cardRank(c) == h.$2)).firstOrNull;
      if (h != null && l.contains('a${h.$1}:${h.$2}')) return 'a${h.$1}:${h.$2}';
      int n(String m) => hands[seat].where((c) => '${cardRank(c)}' == m.split(':')[1]).length;
      l.shuffle(r);
      return l.reduce((a, b) => n(a) >= n(b) ? a : b);
    }
    return l[r.nextInt(l.length)];
  }

  @override
  List<int> get scores => [for (final b in books) b.length];
  @override
  int get turnSeconds => 25;
}

// ---------------------------------------------------------------- tricks

/// Hearts and spades: everyone plays a card of the suit that was led.
abstract class TrickGame extends CardGame {
  TrickGame(super.seats, super.seed);

  /// The cards on the table, by seat, and who led.
  Map<int, int> trick = {};
  int leader = 0;
  Map<int, int> before = {};
  int beforeWon = -1;
  late List<int> took = List.filled(seats, 0);
  int get led => trick.isEmpty ? -1 : cardSuit(trick[leader]!);
  List<int> playable(int s);
  int strength(int c) => cardSuit(c) == led ? cardRank(c) : -1;

  /// Puts a card down; the seat that won when the trick is full, otherwise -1.
  int lay(int s, int c) {
    hands[s].remove(c);
    if (trick.isEmpty) leader = s;
    trick[s] = c;
    if (trick.length < seats) {
      turn = (s + 1) % seats;
      return -1;
    }
    final w = trick.keys.reduce((a, b) => strength(trick[a]!) >= strength(trick[b]!) ? a : b);
    before = trick;
    beforeWon = w;
    trick = {};
    turn = leader = w;
    took[w]++;
    return w;
  }
}

/// To 50 points; the fewest win. "p1,2,3" passes three cards, "c12" plays one.
class Hearts extends TrickGame {
  Hearts(int seed, {this.goal = 50}) : super(4, seed) {
    _deal();
  }
  final int goal;
  final List<int> total = [0, 0, 0, 0];
  late List<int> points;
  int round = 0;
  Map<int, List<int>>? passing;
  bool broken = false;
  static const queen = 3 * 13 + 10;
  void _deal() {
    final d = newDeck(r);
    hands = [for (var s = 0; s < 4; s++) d.sublist(s * 13, s * 13 + 13)..sort()];
    points = [0, 0, 0, 0];
    took = [0, 0, 0, 0];
    broken = false;
    // Left, right, across, and not at all.
    passing = round % 4 == 3 ? null : {};
    if (passing == null) turn = hands.indexWhere((h) => h.contains(0));
  }

  static int worth(int c) => cardSuit(c) == 2 ? 1 : c == queen ? 13 : 0;
  @override
  bool get over => total.any((t) => t >= goal);
  @override
  List<int> get turns => over ? const [] : passing != null ? [for (var s = 0; s < 4; s++) if (!passing!.containsKey(s)) s] : [turn];
  @override
  List<int> playable(int s) {
    final h = hands[s];
    if (trick.isEmpty) {
      if (h.contains(0)) return [0];
      final l = h.where((c) => broken || cardSuit(c) != 2).toList();
      return l.isEmpty ? [...h] : l;
    }
    final l = h.where((c) => cardSuit(c) == led).toList();
    if (l.isNotEmpty) return l;
    if (h.length == 13) {
      final safe = h.where((c) => worth(c) == 0).toList();
      if (safe.isNotEmpty) return safe;
    }
    return [...h];
  }

  @override
  List<String> moves(int seat) {
    if (passing == null) return [for (final c in playable(seat)) 'c$c'];
    final h = [...hands[seat]]..sort((a, b) => _bad(b).compareTo(_bad(a)));
    return ['p${h.take(3).join(',')}'];
  }

  int _bad(int c) => c == queen ? 60 : cardSuit(c) == 3 && cardRank(c) > 10 ? 50 : cardRank(c) + (cardSuit(c) == 2 ? 6 : 0);
  @override
  bool play(int seat, String m) {
    if (!turns.contains(seat)) return false;
    if (passing case final p?) {
      if (!m.startsWith('p')) return false;
      final l = [for (final x in m.substring(1).split(',')) int.tryParse(x) ?? -1];
      if (l.length != 3 || l.toSet().length != 3 || !l.every(hands[seat].contains)) return false;
      p[seat] = l;
      if (p.length == 4) {
        final d = const [1, 3, 2][round % 4];
        for (var s = 0; s < 4; s++) {
          hands[s].removeWhere(p[s]!.contains);
        }
        for (var s = 0; s < 4; s++) {
          hands[(s + d) % 4] = [...hands[(s + d) % 4], ...p[s]!]..sort();
        }
        got = {for (var s = 0; s < 4; s++) (s + d) % 4: p[s]!};
        passing = null;
        turn = hands.indexWhere((h) => h.contains(0));
      }
      return true;
    }
    final c = int.tryParse(m.substring(1)) ?? -1;
    if (m[0] != 'c' || !playable(seat).contains(c)) return false;
    got = {};
    if (cardSuit(c) == 2) broken = true;
    note = '';
    final w = lay(seat, c);
    if (w >= 0) {
      final n = before.values.fold(0, (a, c) => a + worth(c));
      points[w] += n;
      if (n > 0) note = '+$n';
      if (hands[0].isEmpty) {
        final moon = points.indexOf(26);
        for (var s = 0; s < 4; s++) {
          total[s] += moon < 0 ? points[s] : s == moon ? 0 : 26;
        }
        note = moon < 0 ? 'The round is over' : 'Shot the moon!';
        round++;
        if (!over) _deal();
      }
    }
    return true;
  }

  Map<int, List<int>> got = {};
  @override
  String bot(int seat, int level, math.Random r) {
    if (passing != null) return moves(seat).first;
    final l = playable(seat);
    if (level == 0) return 'c${l[r.nextInt(l.length)]}';
    if (trick.isEmpty) {
      l.sort((a, b) => cardRank(a).compareTo(cardRank(b)));
      return 'c${l.firstWhere((c) => cardSuit(c) != 3 || cardRank(c) < 10, orElse: () => l.first)}';
    }
    if (cardSuit(l.first) != led) {
      l.sort((a, b) => _bad(b).compareTo(_bad(a)));
      return 'c${l.first}';
    }
    final top = trick.values.where((c) => cardSuit(c) == led).map(cardRank).reduce(math.max), pain = trick.values.fold(0, (a, c) => a + worth(c));
    l.sort((a, b) => cardRank(b).compareTo(cardRank(a)));
    final under = l.where((c) => cardRank(c) < top).toList();
    if (under.isNotEmpty) return 'c${under.contains(queen) ? queen : under.first}';
    // Last with nothing in it: get rid of a high one.
    final safe = l.where((c) => c != queen).toList();
    if (safe.isEmpty) return 'c${l.first}';
    return 'c${trick.length == 3 && pain == 0 ? safe.first : safe.last}';
  }

  @override
  List<int> get scores => [for (final t in total) 200 - t];
}

/// Two teams across the table, to 250 points. "b4" bids, "c12" plays.
class Spades extends TrickGame {
  Spades(int seed, {this.goal = 250}) : super(4, seed) {
    _deal();
  }
  final int goal;
  final List<int> total = [0, 0], bags = [0, 0];
  List<int> bids = [-1, -1, -1, -1];
  int starter = 0, round = 0;
  bool broken = false;
  void _deal() {
    final d = newDeck(r);
    hands = [for (var s = 0; s < 4; s++) d.sublist(s * 13, s * 13 + 13)..sort()];
    bids = [-1, -1, -1, -1];
    took = [0, 0, 0, 0];
    broken = false;
    starter = (starter + 1) % 4;
    turn = starter;
    round++;
  }

  bool get bidding => bids.contains(-1);
  @override
  bool get over => round > 12 || total.any((t) => t >= goal || t <= -goal);
  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  int strength(int c) => cardSuit(c) == 3 ? 20 + cardRank(c) : cardSuit(c) == led ? cardRank(c) : -1;
  @override
  List<int> playable(int s) {
    final h = hands[s];
    final l = trick.isEmpty ? h.where((c) => broken || cardSuit(c) != 3).toList() : h.where((c) => cardSuit(c) == led).toList();
    return l.isEmpty ? [...h] : l;
  }

  @override
  List<String> moves(int seat) => bidding ? [for (var i = 0; i < 14; i++) 'b$i'] : [for (final c in playable(seat)) 'c$c'];
  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    final x = int.parse(m.substring(1));
    note = '';
    if (m[0] == 'b') {
      bids[seat] = x;
      note = x == 0 ? 'Nil' : 'Bid $x';
      turn = bidding ? (seat + 1) % 4 : starter;
      return true;
    }
    if (cardSuit(x) == 3) broken = true;
    lay(seat, x);
    if (hands.every((h) => h.isEmpty)) {
      for (var t = 0; t < 2; t++) {
        final a = t, b = t + 2;
        for (final s in [a, b]) {
          if (bids[s] == 0) total[t] += took[s] == 0 ? 50 : -50;
        }
        final bid = bids[a] + bids[b], n = [for (final s in [a, b]) if (bids[s] > 0) took[s]].fold(0, (p, q) => p + q);
        if (bid > 0) {
          if (n >= bid) {
            total[t] += bid * 10 + n - bid;
            bags[t] += n - bid;
            if (bags[t] >= 10) {
              bags[t] -= 10;
              total[t] -= 100;
            }
          } else {
            total[t] -= bid * 10;
          }
        }
      }
      note = 'The round is over';
      if (!over) _deal();
    }
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    if (bidding) {
      final h = hands[seat];
      var n = 0.0;
      for (var s = 0; s < 4; s++) {
        final l = h.where((c) => cardSuit(c) == s).toList();
        for (final c in l) {
          final k = cardRank(c);
          if (s == 3) {
            n += k >= 10 ? 1 : l.length > 4 ? 0.55 : 0.3;
          } else {
            n += k == 12 ? 0.95 : k == 11 ? (l.length < 5 ? 0.75 : 0.4) : k == 10 && l.length > 2 && l.length < 5 ? 0.35 : 0;
          }
        }
      }
      return 'b${math.max(1, (n + (level == 0 ? r.nextDouble() * 2 - 1 : 0)).round())}';
    }
    final l = playable(seat);
    if (level == 0) return 'c${l[r.nextInt(l.length)]}';
    final mate = (seat + 2) % 4, need = math.max(0, bids[seat]) + math.max(0, bids[mate]) - took[seat] - took[mate];
    l.sort((a, b) => cardRank(a).compareTo(cardRank(b)));
    if (trick.isEmpty) return 'c${need > 0 ? l.last : l.first}';
    final best = trick.values.map(strength).reduce(math.max), w = trick.keys.firstWhere((s) => strength(trick[s]!) == best);
    final over_ = l.where((c) => strength(c) > best).toList()..sort((a, b) => strength(a).compareTo(strength(b)));
    if (w == mate && (trick.length == 3 || best % 20 > 9)) return 'c${l.first}';
    if (over_.isEmpty || need <= 0) {
      final low = l.where((c) => strength(c) < best).toList();
      return 'c${low.isEmpty ? l.first : low.first}';
    }
    return 'c${trick.length == 3 ? over_.first : over_.last}';
  }

  @override
  List<int> get scores => [for (var s = 0; s < 4; s++) 1000 + total[s % 2]];
}

// ---------------------------------------------------------------- cribbage

int cribPoints(List<int> hand, int up, {bool crib = false}) {
  final l = [...hand, up];
  int low(int c) => (cardRank(c) + 1) % 13;
  int v(int c) => math.min(10, low(c) + 1);
  var n = 0;
  for (var m = 1; m < 1 << l.length; m++) {
    final p = [for (var i = 0; i < l.length; i++) if (m >> i & 1 == 1) l[i]];
    if (p.fold(0, (a, c) => a + v(c)) == 15) n += 2;
    if (p.length == 2 && low(p[0]) == low(p[1])) n += 2;
  }
  final k = List.filled(14, 0);
  for (final c in l) {
    k[low(c)]++;
  }
  var run = 0, times = 1;
  for (var i = 0; i < 14; i++) {
    if (k[i] > 0) {
      run++;
      times *= k[i];
    } else {
      if (run >= 3) n += run * times;
      run = 0;
      times = 1;
    }
  }
  if (hand.length == 4 && hand.every((c) => cardSuit(c) == cardSuit(hand[0]))) {
    if (cardSuit(up) == cardSuit(hand[0])) {
      n += 5;
    } else if (!crib) {
      n += 4;
    }
  }
  if (hand.any((c) => cardRank(c) == 9 && cardSuit(c) == cardSuit(up))) n++;
  return n;
}

/// For two, to 61. "d1,2" puts two cards in the crib, then "c12" or "go" up to 31.
class Cribbage extends CardGame {
  Cribbage(int seed, {this.goal = 61}) : super(2, seed) {
    _deal();
  }
  final int goal;
  final List<int> total = [0, 0];
  List<int> crib = [], line = [];
  late List<List<int>> kept;
  final Set<int> _put = {};
  int dealer = 0, up = -1, count = 0, lastBy = -1;
  bool going = false;
  List<String> counted = [];
  void _deal() {
    final d = newDeck(r);
    hands = [for (var s = 0; s < 2; s++) d.sublist(s * 6, s * 6 + 6)..sort(byRank)];
    _up = d[20];
    up = -1;
    crib = [];
    line = [];
    _put.clear();
    count = 0;
    going = false;
  }

  late int _up;
  static int value(int c) => math.min(10, (cardRank(c) + 1) % 13 + 1);
  @override
  bool get over => total.any((t) => t >= goal);
  @override
  List<int> get turns => over ? const [] : up < 0 ? [for (var s = 0; s < 2; s++) if (!_put.contains(s)) s] : [turn];
  @override
  List<String> moves(int seat) {
    if (up < 0) return [for (var a = 0; a < 6; a++) for (var b = a + 1; b < 6; b++) 'd${hands[seat][a]},${hands[seat][b]}'];
    final l = [for (final c in hands[seat]) if (count + value(c) <= 31) 'c$c'];
    return l.isEmpty ? ['go'] : l;
  }

  void _add(int s, int n, String why) {
    if (n <= 0 || over) return;
    total[s] += n;
    note = note.isEmpty ? '$why: +$n' : '$note, $why: +$n';
  }

  @override
  bool play(int seat, String m) {
    if (!turns.contains(seat)) return false;
    if (up < 0) {
      final l = m.startsWith('d') ? [for (final x in m.substring(1).split(',')) int.tryParse(x) ?? -1] : const <int>[];
      if (l.length != 2 || l[0] == l[1] || !l.every(hands[seat].contains)) return false;
      hands[seat].removeWhere(l.contains);
      crib.addAll(l);
      _put.add(seat);
      if (_put.length == 2) {
        crib.sort();
        up = _up;
        kept = [for (final h in hands) [...h]];
        turn = 1 - dealer;
        note = '';
        counted = [];
        if (cardRank(up) == 9) _add(dealer, 2, 'A jack turned up');
      }
      return true;
    }
    if (!moves(seat).contains(m)) return false;
    note = '';
    if (m == 'go') {
      if (going || hands[1 - seat].every((c) => count + value(c) > 31)) {
        _add(lastBy, 1, 'Last card');
        _fresh();
      } else {
        going = true;
        note = 'Go';
      }
      turn = 1 - seat;
      if (going) return true;
      _check();
      return true;
    }
    final c = int.parse(m.substring(1));
    hands[seat].remove(c);
    line.add(c);
    count += value(c);
    lastBy = seat;
    if (count == 15) _add(seat, 2, 'Fifteen');
    var same = 1;
    while (same < line.length && cardRank(line[line.length - 1 - same]) == cardRank(c)) {
      same++;
    }
    if (same > 1) _add(seat, same * (same - 1), same == 2 ? 'A pair' : same == 3 ? 'Three' : 'Four');
    for (var n = line.length; n >= 3; n--) {
      final l = [for (final x in line.skip(line.length - n)) (cardRank(x) + 1) % 13]..sort();
      if ([for (var i = 1; i < n; i++) l[i] == l[i - 1] + 1].every((x) => x)) {
        _add(seat, n, 'A run');
        break;
      }
    }
    if (count == 31) {
      _add(seat, 2, 'Thirty-one');
      _fresh();
    }
    if (!going) turn = 1 - seat;
    _check();
    return true;
  }

  void _fresh() {
    line = [];
    count = 0;
    going = false;
  }

  void _check() {
    if (over || hands.any((h) => h.isNotEmpty)) {
      if (!over && hands[turn].isEmpty && line.isEmpty) turn = 1 - turn;
      return;
    }
    if (line.isNotEmpty) _add(lastBy, 1, 'Last card');
    final o = 1 - dealer;
    for (final (s, h, name) in [(o, kept[o], 'hand'), (dealer, kept[dealer], 'hand'), (dealer, crib, 'crib')]) {
      if (over) break;
      final n = cribPoints(h, up, crib: name == 'crib');
      total[s] += n;
      counted.add('$s:$name:$n');
    }
    dealer = o;
    if (!over) _deal();
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat);
    if (level == 0 || l.length == 1) return l[r.nextInt(l.length)];
    if (up < 0) {
      double rate(String m) {
        final d = m.substring(1).split(',').map(int.parse).toList(), h = [...hands[seat]]..removeWhere(d.contains);
        var v = 0.0;
        for (var c = 0; c < 52; c += 3) {
          if (!hands[seat].contains(c)) v += cribPoints(h, c);
        }
        final give = (value(d[0]) + value(d[1]) == 15 ? 2 : 0) + (cardRank(d[0]) == cardRank(d[1]) ? 2 : 0) + (d.any((c) => value(c) == 5) ? 2 : 0);
        return v / 16 + (dealer == seat ? give : -give);
      }

      return l.reduce((a, b) => rate(a) >= rate(b) ? a : b);
    }
    double rate(String m) {
      if (m == 'go') return 0;
      final c = int.parse(m.substring(1)), n = count + value(c);
      return (n == 15 || n == 31 ? 20.0 : 0) + (line.isNotEmpty && cardRank(line.last) == cardRank(c) ? 15 : 0) - (n == 5 || n == 21 ? 6 : 0) + value(c) * 0.3;
    }

    return l.reduce((a, b) => rate(a) >= rate(b) ? a : b);
  }

  @override
  List<int> get scores => [...total];
}

// ---------------------------------------------------------------- truco

/// Three cards each, two of three tricks, and points that can be raised: "truco"
/// for 2, then 3 and 4. For two or four (teams), to 15. Cards are 1 to 7 and 10
/// to 12 of four suits.
class Truco extends CardGame {
  Truco(super.seats, super.seed, {this.goal = 15}) {
    _deal();
  }
  final int goal;
  final List<int> total = [0, 0];

  /// Cards as suit * 10 + place: swords, clubs, cups, coins.
  static const faces = [1, 2, 3, 4, 5, 6, 7, 10, 11, 12], suits = ['⚔', '♣', '🏆', '●'];
  static String name(int c) => '${faces[c % 10]}${suits[c ~/ 10]}';
  static int power(int c) {
    final f = faces[c % 10], s = c ~/ 10;
    if (f == 1 && s == 0) return 14;
    if (f == 1 && s == 1) return 13;
    if (f == 7 && s == 0) return 12;
    if (f == 7 && s == 3) return 11;
    return const {3: 10, 2: 9, 1: 8, 12: 7, 11: 6, 10: 5, 7: 4, 6: 3, 5: 2, 4: 1}[f]!;
  }

  Map<int, int> trick = {}, before = {};
  List<int> won = [];
  int stake = 1, starter = 0, leader = 0;

  /// Who raised last, and a raise that waits for an answer.
  int raiser = -1;
  bool asking = false;
  int _asker = 0;
  void _deal() {
    final d = List.generate(40, (i) => i)..shuffle(r);
    hands = [for (var s = 0; s < seats; s++) d.sublist(s * 3, s * 3 + 3)..sort((a, b) => power(b).compareTo(power(a)))];
    trick = {};
    won = [];
    stake = 1;
    raiser = -1;
    asking = false;
    turn = leader = starter;
    starter = (starter + 1) % seats;
  }

  int team(int s) => s % 2;
  @override
  bool get over => total.any((t) => t >= goal);
  @override
  List<int> get turns => over ? const [] : [turn];
  static const _next = ['Truco', 'Retruco', 'Vale cuatro'];
  String get nextRaise => _next[math.min(2, stake - 1)];
  @override
  List<String> moves(int seat) => asking
      ? ['yes', 'no', if (stake < 3) 'truco']
      : [for (final c in hands[seat]) 'c$c', if (stake < 4 && raiser != team(seat)) 'truco', 'fold'];
  void _win(int t, String why) {
    total[t] += stake;
    note = '$why: +$stake';
    if (!over) _deal();
  }

  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    note = '';
    if (asking) {
      if (m == 'no') {
        _win(1 - team(seat), 'Didn\'t want it');
        return true;
      }
      stake++;
      if (m == 'truco') {
        note = '$nextRaise!';
        raiser = team(seat);
        final a = turn;
        turn = _back;
        _back = a;
        return true;
      }
      asking = false;
      note = 'I want it';
      turn = _asker;
      return true;
    }
    if (m == 'fold') {
      _win(1 - team(seat), 'Gave up the hand');
      return true;
    }
    if (m == 'truco') {
      note = '$nextRaise!';
      raiser = team(seat);
      asking = true;
      _asker = _back = seat;
      turn = (seat + 1) % seats;
      return true;
    }
    final c = int.parse(m.substring(1));
    hands[seat].remove(c);
    if (trick.isEmpty) leader = seat;
    trick[seat] = c;
    if (trick.length < seats) {
      turn = (seat + 1) % seats;
      return true;
    }
    final best = trick.values.map(power).reduce(math.max), w = [for (final e in trick.entries) if (power(e.value) == best) e.key];
    final t = w.map(team).toSet().length == 1 ? team(w.first) : -1;
    before = trick;
    trick = {};
    won.add(t);
    turn = t < 0 ? leader : w.first;
    leader = turn;
    // Two tricks win. A draw counts for whoever won the first one.
    for (final k in const [0, 1]) {
      final n = won.where((x) => x == k).length;
      if (n == 2 || (n == 1 && won.contains(-1) && won.length >= 2)) {
        _win(k, 'The hand is won');
        return true;
      }
    }
    if (won.length == 3) _win(won.firstWhere((x) => x >= 0, orElse: () => team((starter + seats - 1) % seats)), 'The hand is won');
    return true;
  }

  int _back = 0;
  @override
  String bot(int seat, int level, math.Random r) {
    final h = hands[seat], good = h.isEmpty ? (trick[seat] == null ? 7 : power(trick[seat]!)) / 14 : h.map(power).fold(0, (a, b) => a + b) / h.length / 14 + (won.contains(team(seat)) ? 0.25 : 0);
    if (asking) return good > 0.62 && r.nextInt(3) == 0 && stake < 3 ? 'truco' : good > const [0.3, 0.45, 0.42][level] + stake * 0.05 || r.nextInt(12) == 0 ? 'yes' : 'no';
    final l = moves(seat);
    if (l.contains('truco') && (good > 0.66 || r.nextInt(level == 2 ? 14 : 30) == 0) && r.nextBool()) return 'truco';
    final c = [...h]..sort((a, b) => power(a).compareTo(power(b)));
    if (level == 0) return 'c${c[r.nextInt(c.length)]}';
    if (trick.isEmpty) return 'c${won.isEmpty ? c[c.length ~/ 2] : c.last}';
    final best = trick.entries.reduce((a, b) => power(a.value) >= power(b.value) ? a : b);
    if (team(best.key) == team(seat)) return 'c${c.first}';
    return 'c${c.firstWhere((x) => power(x) > power(best.value), orElse: () => c.first)}';
  }

  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) total[team(s)]];
  @override
  int get turnSeconds => 25;
}

// ---------------------------------------------------------------- big two

/// Get rid of your cards: singles, pairs, threes and five-card hands, each higher
/// than the last. 2 is the highest rank, spades the highest suit. Three rounds.
class BigTwo extends CardGame {
  BigTwo(super.seats, super.seed) : total = List.filled(seats, 0) {
    _deal();
  }
  final List<int> total;
  List<int> table = [];
  int tableBy = -1, round = 0;
  static const rounds = 3;
  static int power(int c) => (cardRank(c) + 12) % 13 * 4 + cardSuit(c);
  void _deal() {
    final d = newDeck(r), n = seats == 2 ? 17 : 52 ~/ seats > 17 ? 17 : 52 ~/ seats;
    hands = [for (var s = 0; s < seats; s++) d.sublist(s * n, s * n + n)..sort((a, b) => power(a).compareTo(power(b)))];
    table = [];
    final low = hands.expand((h) => h).reduce((a, b) => power(a) < power(b) ? a : b);
    turn = tableBy = hands.indexWhere((h) => h.contains(low));
  }

  /// How strong a hand is, null when it isn't one.
  static (int, int)? worth(List<int> l) {
    final p = l.map(power).toList()..sort(), k = l.map(cardRank).toSet();
    if (l.isEmpty || l.length == 4 || l.length > 5) return null;
    if (l.length < 4) return k.length == 1 ? (0, p.last) : null;
    final n = {for (final x in k) x: l.where((c) => cardRank(c) == x).length}, flush = l.map(cardSuit).toSet().length == 1;
    final o = [for (final x in k) (x + 12) % 13]..sort(), run = k.length == 5 && o.last - o.first == 4;
    if (run && flush) return (5, p.last);
    if (n.values.contains(4)) return (4, (n.entries.firstWhere((e) => e.value == 4).key + 12) % 13);
    if (n.values.contains(3) && n.values.contains(2)) return (3, (n.entries.firstWhere((e) => e.value == 3).key + 12) % 13);
    if (flush) return (2, p.last);
    return run ? (1, p.last) : null;
  }

  bool beats(List<int> l) {
    final a = worth(l);
    if (a == null) return false;
    if (table.isEmpty) return true;
    final b = worth(table)!;
    return l.length == table.length && (a.$1 > b.$1 || (a.$1 == b.$1 && a.$2 > b.$2));
  }

  @override
  bool get over => round >= rounds;
  @override
  List<int> get turns => over ? const [] : [turn];

  List<List<int>> plays(int s) {
    final h = hands[s], out = <List<int>>[], by = <int, List<int>>{};
    for (final c in h) {
      (by[cardRank(c)] ??= []).add(c);
    }
    final n = table.length;
    if (n == 0 || n == 1) out.addAll([for (final c in h) [c]]);
    if (n == 0 || n == 2) out.addAll([for (final l in by.values) for (var a = 0; a < l.length; a++) for (var b = a + 1; b < l.length; b++) [l[a], l[b]]]);
    if (n == 0 || n == 3) out.addAll([for (final l in by.values) if (l.length >= 3) l.take(3).toList()]);
    if (n == 0 || n == 5) {
      for (final t in by.values.where((l) => l.length >= 3)) {
        for (final p in by.values.where((l) => l.length >= 2 && l != t)) {
          out.add([...t.take(3), ...p.take(2)]);
        }
        if (t.length == 4) out.addAll([for (final c in h) if (!t.contains(c)) [...t, c]].take(1));
      }
      for (var k = 0; k < 9; k++) {
        final l = [for (var i = 0; i < 5; i++) by[(k + i + 1) % 13]];
        if (l.every((x) => x != null)) out.add([for (final x in l) x!.last]);
      }
      for (var s = 0; s < 4; s++) {
        final l = h.where((c) => cardSuit(c) == s).toList();
        for (var i = 0; i + 5 <= l.length; i++) {
          out.add(l.sublist(i, i + 5));
        }
      }
    }
    return out.where(beats).toList();
  }

  @override
  List<String> moves(int seat) => [if (table.isNotEmpty) 'pass', for (final l in plays(seat)) 'p${l.join(',')}'];
  @override
  bool play(int seat, String m) {
    if (over || seat != turn) return false;
    if (m == 'pass') {
      if (table.isEmpty) return false;
      note = 'Pass';
    } else {
      final l = m.startsWith('p') ? [for (final x in m.substring(1).split(',')) int.tryParse(x) ?? -1] : const <int>[];
      if (l.toSet().length != l.length || !l.every(hands[seat].contains) || !beats(l)) return false;
      table = l..sort((a, b) => power(a).compareTo(power(b)));
      tableBy = seat;
      hands[seat].removeWhere(l.contains);
      note = '';
      if (hands[seat].isEmpty) {
        var got = 0;
        for (var s = 0; s < seats; s++) {
          final n = hands[s].length, x = n >= 13 ? n * 3 : n >= 10 ? n * 2 : n;
          total[s] -= x;
          got += x;
        }
        total[seat] += got;
        note = 'Out! +$got';
        round++;
        if (!over) _deal();
        return true;
      }
    }
    turn = (turn + 1) % seats;
    if (turn == tableBy) table = [];
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = plays(seat);
    if (l.isEmpty) return 'pass';
    if (level == 0) return table.isNotEmpty && r.nextInt(4) == 0 ? 'pass' : 'p${l[r.nextInt(l.length)].join(',')}';
    final h = hands[seat], danger = [for (var s = 0; s < seats; s++) if (s != seat) hands[s].length].reduce(math.min) < 4;
    double rate(List<int> p) {
      var v = p.length * (table.isEmpty ? 4.0 : 1) - p.map(power).reduce(math.max) * (danger ? -0.1 : 0.35);
      // Breaking a pair or three costs something.
      for (final c in p) {
        final n = h.where((x) => cardRank(x) == cardRank(c)).length, used = p.where((x) => cardRank(x) == cardRank(c)).length;
        if (n > used) v -= 2;
      }
      return p.length == h.length ? 1000 : v;
    }

    final best = l.reduce((a, b) => rate(a) >= rate(b) ? a : b);
    if (table.isNotEmpty && !danger && level == 2 && power(best.last) > 46 && h.length > 6 && best.length < 3) return 'pass';
    return 'p${best.join(',')}';
  }

  @override
  List<int> get scores => [for (final t in total) 500 + t];
}

// ---------------------------------------------------------------- bluff

/// Cards go face down as the next rank, true or not. "p1,2" plays, "call" says
/// it's a lie, "ok" lets it go.
class Bluff extends CardGame {
  Bluff(super.seats, super.seed) {
    final d = newDeck(r);
    hands = List.generate(seats, (_) => []);
    for (final (i, c) in d.indexed) {
      hands[i % seats].add(c);
    }
    for (final h in hands) {
      h.sort(byRank);
    }
  }
  int rank = 0, by = -1, count = 0;
  List<int> pile = [], lastCards = [];
  final Set<int> _ok = {};

  /// The last call: who called, who played, the cards.
  (int, int, List<int>)? called;
  bool get asking => by >= 0;
  @override
  bool get over => (hands.any((h) => h.isEmpty) && !asking) || count > 400;
  @override
  List<int> get turns => over ? const [] : asking ? [for (var s = 0; s < seats; s++) if (s != by && !_ok.contains(s)) s] : [turn];
  @override
  List<String> moves(int seat) => asking ? ['ok', 'call'] : [for (final c in hands[seat]) 'p$c'];
  @override
  bool play(int seat, String m) {
    if (!turns.contains(seat)) return false;
    count++;
    if (asking) {
      if (m == 'call') {
        final lie = lastCards.any((c) => cardRank(c) != rank), loser = lie ? by : seat;
        called = (seat, by, lastCards);
        note = lie ? 'It was a lie!' : 'It was true';
        hands[loser] = [...hands[loser], ...pile]..sort(byRank);
        pile = [];
        _go();
      } else if (m == 'ok') {
        _ok.add(seat);
        if (_ok.length == seats - 1) {
          called = null;
          note = '';
          _go();
        }
      } else {
        return false;
      }
      return true;
    }
    final l = m.startsWith('p') ? [for (final x in m.substring(1).split(',')) int.tryParse(x) ?? -1] : const <int>[];
    if (l.isEmpty || l.length > 4 || l.toSet().length != l.length || !l.every(hands[seat].contains)) return false;
    hands[seat].removeWhere(l.contains);
    pile.addAll(l);
    lastCards = l;
    by = seat;
    _ok.clear();
    note = '${l.length} × ${kCardRanks[rank]}';
    return true;
  }

  void _go() {
    turn = (by + 1) % seats;
    by = -1;
    rank = (rank + 1) % 13;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final h = hands[seat];
    if (asking) {
      final mine = h.where((c) => cardRank(c) == rank).length;
      if (mine + lastCards.length > 4) return 'call';
      final p = 0.04 + lastCards.length * 0.06 + mine * 0.08 + (hands[by].isEmpty ? 0.5 : hands[by].length < 3 ? 0.15 : 0) - (pile.length > 14 ? 0.05 : 0);
      return r.nextDouble() < p * const [1.3, 1.0, 0.9][level] ? 'call' : 'ok';
    }
    final l = h.where((c) => cardRank(c) == rank).toList();
    if (l.isNotEmpty) return 'p${l.join(',')}';
    // A lie: the card that won't be needed for the longest time.
    final far = [...h]..sort((a, b) => ((cardRank(b) - rank) % 13).compareTo((cardRank(a) - rank) % 13));
    return 'p${far.take(level > 0 && h.length > 6 && r.nextInt(4) == 0 ? 2 : 1).join(',')}';
  }

  @override
  List<int> get scores => [for (final h in hands) 60 - h.length];
  @override
  int get turnSeconds => asking ? 8 : 30;
}

// ---------------------------------------------------------------- old zombie

/// Pairs go away; the zombie has none. "d<n>" draws card n from the next player.
class OldZombie extends CardGame {
  OldZombie(super.seats, super.seed) : place = List.filled(seats, 0) {
    // 52 is the zombie.
    final d = [...newDeck(r), 52]..shuffle(r);
    hands = List.generate(seats, (_) => []);
    for (final (i, c) in d.indexed) {
      hands[i % seats].add(c);
    }
    for (var s = 0; s < seats; s++) {
      _pairs(s);
    }
    _fix();
  }
  final List<int> place;
  int out = 0, count = 0;
  List<int> lastPair = [];
  void _pairs(int s) {
    final h = hands[s]..sort(byRankZ);
    lastPair = [];
    for (var i = 0; i + 1 < h.length;) {
      if (h[i] < 52 && h[i + 1] < 52 && cardRank(h[i]) == cardRank(h[i + 1])) {
        lastPair = [h.removeAt(i), h.removeAt(i)];
      } else {
        i++;
      }
    }
    h.shuffle(r);
  }

  static int byRankZ(int a, int b) => a == 52 ? 1 : b == 52 ? -1 : byRank(a, b);
  List<int> get left => [for (var s = 0; s < seats; s++) if (hands[s].isNotEmpty) s];
  int from(int s) {
    for (var k = 1; k < seats; k++) {
      if (hands[(s + k) % seats].isNotEmpty) return (s + k) % seats;
    }
    return s;
  }

  void _fix() {
    for (var s = 0; s < seats; s++) {
      if (hands[s].isEmpty && place[s] == 0) place[s] = ++out;
    }
    for (var k = 0; k < seats && hands[turn].isEmpty; k++) {
      turn = (turn + 1) % seats;
    }
  }

  @override
  bool get over => left.length < 2;
  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  List<String> moves(int seat) => [for (var i = 0; i < hands[from(seat)].length; i++) 'd$i'];
  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    final o = from(seat), c = hands[o].removeAt(int.parse(m.substring(1)));
    hands[seat].add(c);
    drawn = c;
    _pairs(seat);
    note = lastPair.isEmpty ? '' : 'A pair of ${kCardRanks[cardRank(lastPair.first)]}';
    turn = (seat + 1) % seats;
    _fix();
    return true;
  }

  int drawn = -1;
  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) place[s] == 0 ? 0 : seats + 1 - place[s]];
  @override
  int get turnSeconds => 15;
}

// ---------------------------------------------------------------- legions

/// A field of 3 by 3. Cards have a strength on each side; a stronger side takes
/// the card next to it. Five cards each, best of three. "card:square".
class Legions extends TableGame {
  Legions(int seed) : super(2, seed) {
    _deal();
  }
  static const names = ['Scout', 'Archer', 'Guard', 'Lancer', 'Raider', 'Knight', 'Mage', 'Giant', 'Wyvern', 'Warlord'];
  late List<List<(int, List<int>)>> hands;

  /// Each square: (owner, card).
  List<(int, (int, List<int>))?> at = List.filled(9, null);
  int turn = 0, starter = 0, last = -1;
  final List<int> won = [0, 0];
  List<int> flipped = [];
  void _deal() {
    (int, List<int>) card() {
      final k = r.nextInt(10), sum = 14 + k, l = [1, 1, 1, 1];
      for (var i = 0; i < sum - 4; i++) {
        final j = r.nextInt(4);
        if (l[j] < 10) l[j]++;
      }
      return (k, l);
    }

    // Both sides are about as strong.
    hands = [<(int, List<int>)>[], <(int, List<int>)>[]];
    for (var i = 0; i < 5; i++) {
      final a = card(), sum = a.$2.fold(0, (x, y) => x + y);
      var b = card();
      while ((b.$2.fold(0, (x, y) => x + y) - sum).abs() > 1) {
        b = card();
      }
      hands[0].add(a);
      hands[1].add(b);
    }
    at = List.filled(9, null);
    turn = starter;
  }

  @override
  bool get over => won.contains(2);
  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  List<String> moves(int seat) => [for (var c = 0; c < hands[seat].length; c++) for (var i = 0; i < 9; i++) if (at[i] == null) '$c:$i'];

  /// The squares a card would take: sides are top, right, bottom, left.
  List<int> takes(int seat, List<int> s, int i) => [
        for (final (d, side, other) in [if (i > 2) (-3, 0, 2), if (i % 3 < 2) (1, 1, 3), if (i < 6) (3, 2, 0), if (i % 3 > 0) (-1, 3, 1)])
          if (at[i + d] case final x? when x.$1 != seat && x.$2.$2[other] < s[side]) i + d,
      ];
  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    final x = m.split(':').map(int.parse).toList(), c = hands[seat].removeAt(x[0]);
    at[x[1]] = (seat, c);
    flipped = takes(seat, c.$2, x[1]);
    for (final i in flipped) {
      at[i] = (seat, at[i]!.$2);
    }
    last = x[1];
    note = flipped.isEmpty ? '' : 'Took ${flipped.length}';
    turn = 1 - seat;
    if (!at.contains(null)) {
      final n = [for (var s = 0; s < 2; s++) at.where((a) => a!.$1 == s).length + hands[s].length];
      final w = n[0] == n[1] ? -1 : n[0] > n[1] ? 0 : 1;
      if (w >= 0) won[w]++;
      note = w < 0 ? 'A draw: once more' : '${n[w]} to ${n[1 - w]}';
      starter = 1 - starter;
      if (!over) _deal();
    }
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat)..shuffle(r);
    if (level == 0) return l.first;
    double rate(String m) {
      final x = m.split(':').map(int.parse).toList(), c = hands[seat][x[0]].$2, i = x[1];
      var v = takes(seat, c, i).length * 10.0;
      for (final (ok, d, side) in [(i > 2, -3, 0), (i % 3 < 2, 1, 1), (i < 6, 3, 2), (i % 3 > 0, -1, 3)]) {
        // Open weak sides get attacked; strong sides at the wall are wasted.
        if (ok && at[i + d] == null) v += (c[side] - 6) * (level == 2 ? 1.0 : 0.4);
        if (!ok) v -= c[side] * (level == 2 ? 0.35 : 0.1);
      }
      return v;
    }

    return l.reduce((a, b) => rate(a) >= rate(b) ? a : b);
  }

  @override
  List<int> get scores => [for (var s = 0; s < 2; s++) won[s] * 10 + (over ? 0 : at.where((a) => a?.$1 == s).length)];
}
