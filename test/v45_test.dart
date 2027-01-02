import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/anime_book.dart';
import 'package:valowish/src/data/card_book.dart';
import 'package:valowish/src/data/multiplayer.dart';
import 'package:valowish/src/data/share_profile.dart';
import 'package:valowish/src/data/together.dart';
import 'package:valowish/src/ui/profile_stats.dart';
import 'package:valowish/src/ui/wheel_reel.dart';

// VALOWISH 45: playing in the same round, the Stats tab, whole anime casts.
void main() {
  TgTable table(String game, String me, {String bank = 'house', List<String> who = const ['alex', 'sam', 'bot:pixel']}) => TgTable(game: game, seed: 987654, players: who, me: me, start: 10000, bank: bank);

  test('every device sees the same round', () {
    for (final g in kTogetherGames) {
      final a = table(g, 'alex'), b = table(g, 'sam');
      expect(a.rounds.length, b.rounds.length);
      expect(a.rounds.length >= 5, true, reason: '$g has ${a.rounds.length} rounds');
      expect(a.length <= 185000, true);
      for (final r in a.rounds) {
        expect([a.heads(r.i), a.die(r.i), a.spin(r.i), a.ball(r.i), a.card(r.i), a.crashAt(r.i), a.dealer(r.i), a.hand(r.i, 'sam', 3)], [b.heads(r.i), b.die(r.i), b.spin(r.i), b.ball(r.i), b.card(r.i), b.crashAt(r.i), b.dealer(r.i), b.hand(r.i, 'sam', 3)]);
      }
    }
  });

  test('the house pays a right call, and bots play on', () {
    final t = table('coin', 'alex');
    t.moves[0] = {'alex': TgMove(t.heads(0) ? 'heads' : 'tails', 500)};
    t.on({'u': 'sam', 'r': 0, 'p': t.heads(0) ? 'tails' : 'heads', 'a': 700}, 2000);
    expect(t.step(t.rounds.first.locked), 0);
    expect(t.moves[0]!.containsKey('bot:pixel'), true);
    expect(t.step(t.rounds.first.done), 1000);
    expect(t.results[0]!['alex'], 500);
    expect(t.results[0]!['sam'], -700);
    // Paid once.
    expect(t.step(t.rounds.first.done + 50), 0);
    // A bet after the coin is in the air doesn't count.
    t.on({'u': 'sam', 'r': 0, 'p': 'heads', 'a': 700}, 90000);
    expect(t.moves[0]!['sam']!.amount, 700);
  });

  test('against each other the nearest takes the pot, and a pot nobody won stays', () {
    final t = table('lucky', 'alex', bank: 'pot', who: const ['alex', 'sam']);
    final b = t.ball(0);
    t.moves[0] = {'alex': TgMove('n$b', 500), 'sam': TgMove('n${b > 50 ? 1 : 100}', 500)};
    expect(t.winners(0), ['alex']);
    expect(t.step(t.rounds[0].done), 1000);
    final c = table('coin', 'alex', bank: 'pot', who: const ['alex', 'sam']);
    final wrong = c.heads(0) ? 'tails' : 'heads';
    c.moves[0] = {'alex': TgMove(wrong, 500), 'sam': TgMove(wrong, 500)};
    expect(c.step(c.rounds[0].done), 0);
    expect(c.carry, 1000);
  });

  test('blackjack counts aces, and Hi-Lo pays more for the harder call', () {
    expect(tgTotal([14, 13]), 21);
    expect(tgTotal([14, 14, 9]), 21);
    expect(tgTotal([10, 9, 5]), 24);
    expect(TgTable.hiloPays(3, false) > TgTable.hiloPays(3, true), true);
    expect(TgTable.hiloPays(14, true), 0);
  });

  test('the first shot takes a target, whoever hears of it first', () {
    final a = TgRange(seed: 5, players: const ['alex', 'sam'], me: 'alex'), t = a.targets.first.born;
    expect(a.targets.length > 40, true);
    a.claim(0, t + 900, 'alex', true);
    expect(a.score('alex'), 2);
    a.claim(0, t + 700, 'sam', false);
    expect([a.score('alex'), a.score('sam')], [0, 1]);
    a.claim(0, t + 9000, 'alex', false);
    expect(a.score('sam'), 1);
  });

  test('a match in the same round runs from the lobby to the end', () {
    final mp = Mp.offline('alex', isHost: true);
    expect(mp.maxPlayers, 5);
    mp.onPlayers({'alex': MpPlayer('alex', host: true, ready: true, joined: 1)});
    mp.setGame('gamble:coin', 'Coin Flip');
    mp.setTogether('pot');
    mp.setMode('bots');
    expect(mp.asOne, true);
    expect(mp.hostStart(), isNull);
    expect(mp.table!.pot, true);
    mp.startAt = DateTime.now().millisecondsSinceEpoch - 1000;
    expect(mp.tgBet('heads', 500), true);
    expect(mp.tgBet('heads', 500), false);
    expect(mp.chips, 9500);
    mp.startAt = DateTime.now().millisecondsSinceEpoch - mp.table!.length;
    mp.stepTogether();
    expect(mp.playing, false);
    expect(mp.last!.done.length, 5);
    mp.setGame('gamble:mines', 'Mines');
    expect(mp.asOne, false);
    mp.leave();
  });

  test('someone with an older VALOWISH can\'t be in the same round', () {
    final mp = Mp.offline('alex', isHost: true);
    mp.onPlayers({'alex': MpPlayer('alex', host: true, ready: true, joined: 1), 'sam': MpPlayer('sam', ready: true, joined: 2, v: 0)});
    mp.setGame('mini:emoji', 'Emoji Agent');
    mp.setTogether('house');
    expect(mp.hostStart(), contains('newest'));
    mp.setTogether('');
    expect(mp.hostStart(), isNull);
    mp.leave();
  });

  test('the Stats tab: your order, and what you hide', () {
    final d = AppData()..root['share'] = {'stats': ['trades', 'level'], 'statsOff': ['gifts']};
    final l = ProfileLayout.mine(d);
    expect(l.stats.length, kProfileStats.length);
    expect(l.stats.indexOf('trades') < l.stats.indexOf('level'), true);
    expect(l.shownStats, isNot(contains('gifts')));
    final n = profileStats({'xp': 0, 'cards': {'a': 3, 'b': 1}, 'counts': {'sold': 4}, 'games': {'wordle': {'plays': 7}}});
    expect([n['cards'], n['dupes'], n['sold'], n['trades'], n['plays']], [2, 2, 4, 0, 7]);
    expect(n.containsKey('streak'), false);
  });

  test('a Rare Pirate token pays without the WishCoins, in the Vault too', () {
    final b = CardBook(AppData()..root = {'cardBook': <String, dynamic>{'seed': 5}});
    b.addTokens(rare: 2, pirate: 1);
    expect(b.canBuyStore(1000000), false);
    b.armToken('rare', true);
    b.armToken('pirate', true);
    expect(b.canBuyStore(1000000), true);
    expect(b.storeToken(1000000), 'rare');
    expect(b.storeToken(1000000, vault: true), 'rare');
    expect(b.payStore(1000000, 'x', vault: true), true);
    expect(b.rareTokens, 1);
  });

  test('free spins you don\'t use wait for you, and many spins go at once', () {
    String day(int back) => CardBook.dayKey(DateTime.now().toUtc().subtract(Duration(days: back)));
    CardBook book(Map w) => CardBook(AppData()..root = {'cardBook': <String, dynamic>{'seed': 5, 'wheel': w}});
    // Nothing used 3 days ago: that day's, the 2 after it, and today's.
    expect(book({'day': day(3), 'free': <String>[]}).dailySpins('wheel'), 4);
    expect(book({'day': day(3), 'free': <String>['wheel']}).dailySpins('wheel'), 3);
    expect(book({'day': day(900), 'free': <String>[]}).dailySpins('reel'), kFreeSpinsKept + 1);
    expect(book({}).dailySpins('wheel'), 1);
    final b = book({'day': day(1), 'free': <String>[], 'extra': 3});
    expect(b.freeSpins('wheel'), 5);
    expect(b.spinsCost('wheel', 7), 2 * kWheelSpinCost);
    expect(b.spinMany('wheel', 7, math.Random(1)), isNull);
    expect(b.freeSpins('wheel'), 5);
    final got = b.spinMany('wheel', 5, math.Random(1))!;
    expect(got.length, 5);
    expect(b.dailySpins('wheel'), 0);
    expect(b.extraSpins, got.fold<int>(0, (a, i) => a + kSpinPrizes[i].spins));
    expect(b.dailySpins('reel'), 2);
  });

  test('a show\'s first characters keep their rarity when the rest comes', () {
    expect([for (final i in [0, 2, 5, 11, 17, 24, 900]) animeTier(i)], [6, 5, 4, 3, 2, 1, 1]);
    expect(AnimeApi.perShow, 200);
  });
}
