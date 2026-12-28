import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/data/card_book.dart';
import 'package:valowish/src/data/catalog.dart' show Item;
import 'package:valowish/src/data/monthly_packs.dart';
import 'package:valowish/src/data/tcg_book.dart';
import 'package:valowish/src/platform/crash_log.dart';
import 'package:valowish/src/ui/card_sources.dart';
import 'package:valowish/src/ui/compare_profiles.dart';
import 'package:valowish/src/ui/friends_selling.dart';
import 'package:valowish/src/ui/market_cards.dart';

MonthlyPack pack({bool single = false}) => MonthlyPack(id: 'x', month: '2026-12', index: 0, single: single, name: 'X', cards: [for (var i = 0; i < 100; i++) 'c$i'], tiers: List.filled(100, 1), weights: List.filled(100, 1.0), price: 1000, palette: (0, 0, 0), game: '');

// VALOWISH 39.1: where to get a card, friends who sell it, and crash reports.
void main() {
  poolTests();
  test('the chance of a card in one opening', () {
    expect(pack(single: true).chanceOf('c0'), closeTo(0.01, 1e-9));
    // The top card only comes in the last slot.
    expect(pack().chanceOf('c0'), closeTo(0.01, 1e-9));
    // A common one: six slots of 1 in 40, three of 1 in 50 and the last.
    expect(pack().chanceOf('c99'), closeTo(1 - 0.99 * 0.858992 * 0.941192, 1e-3));
    expect(pack().chanceOf('nope'), 0);
    expect(chanceText(0.25), '25%');
    expect(chanceText(0.015), '1.5%');
    expect(chanceText(0.0005), '1 in 2,000');
  });

  test('for sale first, then the best chance for the price, closed last', () {
    const l = [
      CardSource('vault', 'Vault', '', price: 10, closed: true),
      CardSource('packs', 'Pack', '', price: 1000, chance: 0.01),
      CardSource('singles', 'Single', '', price: 1000, chance: 0.1),
      CardSource('store', 'Store', '', price: 3000),
      CardSource('night', 'Night', '', price: 1500),
    ];
    expect([for (final x in sortSources(l)) x.title], ['Night', 'Store', 'Single', 'Pack', 'Vault']);
  });

  test('friends by price, both ways, the oldest first when equal', () {
    final m = CardMarket({'n': 9, 'friends': [
      {'id': 'a', 'price': 300, 'at': '2026-12-02'}, {'id': 'b', 'price': 100, 'at': '2026-12-02'}, {'id': 'c', 'price': 100, 'at': '2026-12-01'},
    ]});
    expect([for (final x in byPrice(m.friends)) x['id']], ['c', 'b', 'a']);
    expect([for (final x in byPrice(m.friends, down: true)) x['id']], ['a', 'c', 'b']);
  });

  test('the crash log keeps the last crash and its first steps', () {
    const log = '''
F/DEBUG ( 1): *** *** ***
F/DEBUG ( 1): signal 6 (SIGABRT), old one
F/DEBUG ( 2): *** *** ***
F/DEBUG ( 2): Build fingerprint: 'x'
F/DEBUG ( 2): signal 11 (SIGSEGV), code 1
F/DEBUG ( 2):     #00 pc 0001 /vendor/lib64/egl/libGLES_mali.so
F/DEBUG ( 2):     x0 0000''';
    final l = CrashLog.crashLines(log);
    expect(l.length, 2);
    expect(l.first, contains('signal 11'));
    expect(l.last, contains('mali'));
    expect(CrashLog.crashLines('nothing here'), isEmpty);
  });

  test('someone who shows nothing is not unranked', () {
    expect(ProfileSum(const {}).none, 'Not shown');
    expect(ProfileSum(const {'share': {'accounts': {'a': {'stats': {'combat': {'matches': 3}}}}}}).none, 'Unranked');
  });

  test('icons exist for every shop', () => expect(const CardSource('store', '', '').look.$1, isA<IconData>()));
}

/// A made-up card game with [n] cards, a few of them without a picture.
TcgGame game(String id, int n) => TcgGame(TcgGameInfo(id, id, 0xFF000000, cards: n), {
      'sets': [['s', 'Set']], 'rarities': [['Common', 1]], 'img': 'https://x/{id}.png', 'thumb': '',
      'cards': [for (var i = 0; i < n; i++) ['c${(i * 7919) % n}', 'Card $i', 0, 0, '$i', if (i % 9 == 0) 'none']],
    });

void poolTests() {
  test('a packed card game answers like before', () {
    final g = TcgGame(const TcgGameInfo('zz', 'ZZ', 0xFF000000), {
      'sets': [['b', 'Base']], 'rarities': [['Common', 1], ['Secret', 6]], 'img': 'https://x/{id}.png', 'thumb': 'https://t/{id}.png',
      'cards': [[12, 'Fire é', 0, 1, '4/102'], ['01NX-A', 'Yasuo', 0, 0, '', 'http://y/a.png#bottom'], ['01nx-a', 'Twin', -1, 9, '7'], [5, 'No art', 0, 0, '9', 'none']],
    });
    expect(g.length, 4);
    final a = g.itemAt(0);
    expect((a.id, a.name, a.icon, a.small, a.theme, a.tierName, a.weapon), ('tcg:zz:12', 'Fire é', 'https://x/12.png', 'https://t/12.png', 'Base', 'Secret', '4/102'));
    expect(g.make(1).icon, 'https://y/a.png#bottom');
    expect((g.setAt(2), g.rarityAt(2), g.tierAt(2)), ('', '', 3));
    expect((g.pictured(3), g.make(3).icon), (false, ''));
    // The exact code first, then whatever has the same letters.
    expect([for (final x in ['tcg:zz:12', 'tcg:zz:01NX-A', 'tcg:zz:01nx-a', 'tcg:zz:01Nx-A', 'tcg:zz:5', 'tcg:zz:6', 'tcg:yy:12']) g.indexOf(x)], [0, 1, 2, 2, 3, null, null]);
    expect(g.dealt, [1, 2, 0]);
  });
  test('packs are dealt from exactly the same cards as before', () {
      final a = game('zz', 300), b = game('ab', 200), val = [for (var i = 0; i < 50; i++) Item(id: 'a${100 + i}', kind: 'skins', name: 'S$i')];
      final before = [...val, ...a.all.where(collectible), ...b.all.where(collectible)]..sort((x, y) => x.id.compareTo(y.id));
      final now = PackPool(val, [a, b]);
      expect([for (final x in now) x.id], [for (final x in before) x.id]);
    });
}
