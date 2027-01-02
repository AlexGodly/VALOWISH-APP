// 46.0: every table game is played from start to end by bots, twice with the same
// seed: the second time only from the moves, and it has to end the same.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/games/boards.dart';
import 'package:valowish/src/games/cards.dart';
import 'package:valowish/src/games/daily.dart';
import 'package:valowish/src/games/discs.dart';
import 'package:valowish/src/games/game_files.dart';
import 'package:valowish/src/games/logic.dart';
import 'package:valowish/src/games/party.dart';
import 'package:valowish/src/games/races.dart';
import 'package:valowish/src/games/table_game.dart';

final _words = WordBook((['cat', 'cats', 'at', 'act', 'tea', 'eat', 'ate', 'seat', 'rate', 'tear', 'ear', 'era', 'are', 'on', 'no', 'not', 'ton', 'one', 'toe', 'an', 'ant', 'tan', 'as', 'is', 'it', 'in', 'tin', 'nit', 'sit', 'its', 'do', 'dog', 'god', 'go', 'to', 'he', 'the', 'hen', 'ten', 'net', 'red', 'end', 'den', 'us', 'use', 'sue', 'we', 'wet', 'me', 'met', 'be', 'bet', 'by', 'my', 'up', 'put', 'of', 'if', 'or', 'for', 'so', 'ox', 'axe']..sort()), (['cat', 'at', 'tea', 'eat', 'on', 'no', 'not', 'an', 'it', 'in', 'do', 'dog', 'go', 'to', 'the', 'ten', 'red', 'we', 'me', 'be', 'or', 'so']..sort()));
final _facts = {for (var i = 0; i < 26; i++) 'Agent$i': {'role': 'R${i % 4}', 'origin': 'O${i % 7}', 'year': '${2020 + i % 5}', 'name': 'N${i % 2}'}};

final Map<String, (List<int>, TableGame Function(int seats, int seed))> games = {
  'chess': ([2], (n, s) => Chess(s)), 'checkers': ([2], (n, s) => Checkers(s)), 'reversi': ([2], (n, s) => Reversi(s)), 'four': ([2], (n, s) => FourInARow(s)),
  'dots': ([2, 4], DotsBoxes.new), 'mancala': ([2], (n, s) => Mancala(s)), 'go': ([2], (n, s) => GoGame(s)), 'sea': ([2], (n, s) => SeaBattle(s)),
  'backgammon': ([2], (n, s) => Backgammon(s)), 'ludo': ([2, 4], Ludo.new), 'dominoes': ([2, 4], Dominoes.new), 'conquest': ([2, 5], Conquest.new), 'corner': ([2, 4], CornerBlocks.new),
  'mines': ([2, 4], Minefield.new), 'dice': ([2, 4], DiceParty.new), 'bingo': ([2, 8], Bingo.new), 'tycoon': ([2, 4], Tycoon.new),
  'ocho': ([2, 5], Ocho.new), 'holdem': ([2, 6], Holdem.new), 'gin': ([2], (n, s) => GinRummy(s)), 'gofish': ([2, 5], GoFish.new), 'hearts': ([4], (n, s) => Hearts(s)), 'spades': ([4], (n, s) => Spades(s)),
  'cribbage': ([2], (n, s) => Cribbage(s)), 'truco': ([2, 4], Truco.new), 'bigtwo': ([2, 4], BigTwo.new), 'bluff': ([3, 5], Bluff.new), 'zombie': ([2, 6], OldZombie.new), 'legions': ([2], (n, s) => Legions(s)),
  'werewolf': ([5, 8], Werewolf.new), 'society': ([5, 8], Society.new), 'island': ([4, 8], Island.new), 'rockcard': ([3, 6], RockCard.new), 'deep': ([3, 6], DeepThoughts.new), 'draw': ([2, 4], DrawTogether.new),
  'guesswho': ([2], (n, s) => GuessWho(s, _facts.keys.toList(), _facts)), 'words': ([2, 3], (n, s) => WordBoard(n, s, _words)), 'bigwords': ([2, 4], (n, s) => WordBoard(n, s, _words, n: 11)),
  'monsters': ([2], (n, s) => MatchMonsters(s)), 'brawl': ([2, 6], Brawlbots.new), 'blitz': ([2], (n, s) => BlitzLeague(s)), 'dungeon': ([1, 4], DungeonTales.new),
  'pool': ([2], (n, s) => Pool(s)), 'carrom': ([2, 4], Carrom.new), 'slide': ([2, 4], SlideDiscs.new), 'soccer': ([2], (n, s) => TableSoccer(s)),
};

void main() {
  for (final e in games.entries) {
    for (final n in e.value.$1) {
      for (final level in const [0, 1]) {
        test('${e.key} for $n, bots at $level', () {
          final seed = 7 + n * 13 + level, r = math.Random(seed), g = e.value.$2(n, seed), log = <(int, String)>[];
          var waits = 0;
          while (!g.over) {
            expect(g.turns, isNotEmpty);
            final s = g.turns[r.nextInt(g.turns.length)];
            expect(g.moves(s), isNotEmpty);
            var m = g.bot(s, level, r);
            if (m == 'wait') {
              if (waits++ < 400) continue;
              waits = 0;
              m = 't';
            }
            expect(g.play(s, m), isTrue, reason: 'move ${log.length} of $s: $m');
            log.add((s, m));
            expect(log.length, lessThan(9000));
          }
          expect(g.turns, isEmpty);
          expect(g.scores.length, n);
          expect(g.winners, isNotEmpty);
          expect(g.play(0, log.last.$2), isFalse);
          final h = e.value.$2(n, seed);
          for (final (s, m) in log) {
            expect(h.play(s, m), isTrue);
          }
          expect(h.scores, g.scores);
          // ignore: avoid_print
          print('${e.key} $n: ${log.length} moves, ${g.scores}');
        }, timeout: const Timeout(Duration(minutes: 3)));
      }
    }
  }

  test('chess knows its moves', () {
    int count(Chess g, int d) => d == 0 ? 1 : g.legal().fold(0, (a, m) => a + count((g.clone() as Chess)..play(g.turn, Chess.text(m)), d - 1));
    expect(count(Chess(1), 3), 8902);
    final g = Chess(1);
    for (final m in ['53-45', '12-28', '54-38', '3-39']) {
      expect(g.play(g.turn, m), isTrue);
    }
    expect(g.over, isTrue);
    expect(g.winners, [1]);
  });

  test('poker hands in order', () {
    int c(int rank, int suit) => suit * 13 + rank - 2;
    final hands = [
      [c(2, 0), c(5, 1), c(9, 2), c(11, 3), c(13, 0), c(7, 1), c(3, 2)],
      [c(2, 0), c(2, 1), c(9, 2), c(11, 3), c(13, 0), c(7, 1), c(3, 2)],
      [c(2, 0), c(2, 1), c(9, 2), c(9, 3), c(13, 0), c(7, 1), c(3, 2)],
      [c(2, 0), c(2, 1), c(2, 2), c(9, 3), c(13, 0), c(7, 1), c(4, 2)],
      [c(14, 0), c(2, 1), c(3, 2), c(4, 3), c(5, 0), c(9, 1), c(9, 2)],
      [c(2, 0), c(5, 0), c(9, 0), c(11, 0), c(13, 0), c(7, 1), c(3, 2)],
      [c(2, 0), c(2, 1), c(2, 2), c(9, 3), c(9, 0), c(7, 1), c(3, 2)],
      [c(2, 0), c(2, 1), c(2, 2), c(2, 3), c(13, 0), c(7, 1), c(3, 2)],
      [c(5, 0), c(6, 0), c(7, 0), c(8, 0), c(9, 0), c(7, 1), c(3, 2)],
    ];
    final l = hands.map(pokerRank).toList();
    expect([...l]..sort(), l);
    expect(hands.map(pokerName).toList(), kPokerHands);
  });

  test('the best cribbage hand is 29', () {
    expect(cribPoints([3, 13 + 3, 26 + 3, 39 + 9], 39 + 3), 29);
  });

  test('puzzles can be solved', () {
    for (final n in const [26, 32, 40]) {
      final (p, full) = makeSudoku(math.Random(n), n);
      expect(solveSudoku(p), 1);
      expect(p.where((x) => x != 0).length, lessThan(n + 8));
      expect(full.toSet().length, 9);
    }
    for (final n in const [5, 8, 13]) {
      for (var s = 0; s < 8; s++) {
        final p = DominoPuzzle.make(math.Random(s), n), at = <int, int>{};
        for (final (i, (a, b)) in p.solution.indexed) {
          at[a] = p.tiles[i].$1;
          at[b] = p.tiles[i].$2;
        }
        expect(p.solved(at), isTrue);
      }
    }
  });

  test('a day has one number everywhere', () {
    expect(dayNumber(DateTime(2027, 1, 2, 23, 59)), 1);
    expect(daySeed('five', 1), isNot(daySeed('five', 2)));
    expect(daySeed('five', 1), lessThan(1 << 31));
  });
}
