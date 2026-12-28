import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/catalog.dart';
import 'package:valowish/src/data/who_buys.dart';
import 'package:valowish/src/platform/alerts.dart';
import 'package:valowish/src/platform/store_check.dart';
import 'package:valowish/src/riot/riot_accounts.dart';
import 'package:valowish/src/riot/riot_client.dart';
import 'package:valowish/src/ui/compare_profiles.dart';
import 'package:valowish/src/ui/market_cards.dart';
import 'package:valowish/src/ui/market_tab.dart';
import 'package:valowish/src/ui/played_together.dart';
import 'package:valowish/src/ui/riot_ui.dart';
import 'package:valowish/src/ui/widgets.dart';

RiotAccount acc(String id, String name, {bool ended = false}) => RiotAccount(puuid: id, gameName: name, tagLine: 'EUW', region: 'eu', accessToken: 'x', idToken: 'x', entitlementsToken: 'x', expiresAt: ended ? 0 : DateTime.now().millisecondsSinceEpoch + 3600000);

MatchDetail match(String id, {bool won = true, bool against = false}) => MatchDetail.fromJson({
      'matchInfo': {'matchId': id, 'mapId': '/Game/Maps/Ascent/Ascent', 'queueID': 'competitive', 'gameStartMillis': 1790000000000, 'gameLengthMillis': 1000},
      'teams': [
        {'teamId': 'Blue', 'won': won, 'roundsWon': won ? 13 : 7, 'roundsPlayed': 20},
        {'teamId': 'Red', 'won': !won, 'roundsWon': won ? 7 : 13, 'roundsPlayed': 20},
      ],
      'players': [
        {'subject': 'me', 'gameName': 'Me', 'tagLine': '1', 'teamId': 'Blue', 'characterId': 'jett', 'stats': {'kills': 20, 'deaths': 10, 'assists': 1, 'score': 4000, 'roundsPlayed': 20}},
        {'subject': 'sam', 'gameName': 'Sam', 'tagLine': '1', 'teamId': against ? 'Red' : 'Blue', 'characterId': 'sova', 'stats': {'kills': 10, 'deaths': 10, 'assists': 1, 'score': 3000, 'roundsPlayed': 20}},
      ],
    });

// VALOWISH 39.0: the market, the card page, matches and your accounts.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the market asks for exactly what the filters say', () {
    final f = MarketFilter(q: ' reaver ', sort: 'deal', kinds: {'skins'})
      ..missing = true
      ..seller = 'sam';
    expect(f.active, 3);
    expect(f.ask(coins: 900, lim: 60, off: 0), {
      'q': 'reaver', 'kinds': ['skins'], 'sort': 'deal', 'opts': {'seller': 'sam', 'missing': true}, 'lim': 60, 'off': 0,
    });
    f.afford = true;
    expect((f.ask(coins: 900, lim: 60, off: 0)['opts'] as Map)['max'], 900);
    f.max = 500;
    expect((f.ask(coins: 900, lim: 60, off: 0)['opts'] as Map)['max'], 500);
    f.clear();
    expect(f.active, 0);
  });

  test('above or below the usual price', () {
    expect(offUsual(800, 1000), -20);
    expect(offUsual(1500, 1000), 50);
    expect(offUsual(1500, null), isNull);
    expect(offUsual(1500, 0), isNull);
  });

  test('labels read like a sentence', () {
    expect(softCase('WIN RATE THIS ACT'), 'Win rate this act');
    expect(softCase('YOUR WISHCOINS'), 'Your WishCoins');
    expect(softCase('RR TOTAL (COMPETITIVE)'), 'RR total (competitive)');
    expect(softCase('Win rate, 3 won'), 'Win rate, 3 won');
  });

  test('a player over their matches', () {
    final f = PlayerForm.of([match('a'), match('b', won: false), match('c')], 'me');
    expect((f.games, f.wins, f.decided, f.winRate), (3, 2, 3, '67%'));
    expect(f.kd, 2.0);
    expect(f.acs, 200);
    expect(f.agents.single, ('jett', 3));
    expect(PlayerForm.of(const [], 'me').winRate, '–');
  });

  test('who should buy it: the best account first', () {
    const l = [
      Buyer(puuid: 'own', name: 'Own', owns: true, where: 'daily', vp: 9000),
      Buyer(puuid: 'no', name: 'No', vp: 9999, known: true),
      Buyer(puuid: 'short', name: 'Short', where: 'daily', price: 1775, vp: 1000),
      Buyer(puuid: 'rich', name: 'Rich', where: 'daily', price: 1775, vp: 5000),
      Buyer(puuid: 'night', name: 'Night', where: 'night', price: 1100, vp: 1200),
    ];
    expect([for (final b in rankBuyers(l, normal: 1775)) b.puuid], ['night', 'rich', 'short', 'no', 'own']);
    expect(l[2].missing(1775), 775);
    expect(l[1].missing(null), isNull);
  });

  test('a skin is only in a store that is still open', () {
    final now = DateTime.utc(2026, 12, 28, 12);
    final st = {
      'daily': [{'id': 'a', 'price': 1775}], 'dailyEnds': '2026-12-29T00:00:00Z',
      'night': [{'id': 'b', 'price': 900}], 'nightEnds': '2026-12-20T00:00:00Z',
      'bundles': [{'id': 'bundles:x'}],
    };
    expect(offerIn(st, 'a', now: now), ('daily', 1775));
    expect(offerIn(st, 'b', now: now), ('', null));
    expect(offerIn(st, 'c', bundle: 'bundles:x', now: now), ('bundle', null));
    expect(offerIn(st, 'a', now: now.add(const Duration(days: 1))), ('', null));
  });

  test('wishlists of every account count, and the alert names the account', () {
    final d = AppData()
      ..root['riotProfiles'] = {
        'p1': {'riotId': 'One#1', 'data': {'wishlist': ['a'], 'priority': ['b']}},
        'p2': {'riotId': 'Two#2', 'data': {'wishlist': ['c']}},
      };
    expect(AccountAlerts.wanted(d), containsAll(['a', 'b', 'c']));
    expect(AccountAlerts.wishAlert(['Reaver Vandal'], 'Two#2'), ('Reaver Vandal is in your store', 'On Two#2'));
    expect(AccountAlerts.wishAlert(['A', 'B'], 'Two#2', night: true), ('2 wishlist skins in your Night Market', 'A, B, on Two#2'));
    expect(AccountAlerts.standard('premium'), isTrue);
    expect(AccountAlerts.standard('premium', main: false), isFalse);
    expect(AccountAlerts.standard('wishlist', main: false), isTrue);
  });

  test('every other signed-in account is checked, once a day', () async {
    final riot = RiotAccounts()
      ..accounts = [acc('p1', 'One'), acc('p2', 'Two'), acc('p3', 'Three', ended: true), acc('p4', 'Four')]
      ..activeId = 'p1';
    await AccountAlerts.instance.load();
    final asked = <String>[];
    Future<int> check({String only = ''}) => checkOtherStores(AppData(), Catalog(), riot, only: only, pause: Duration.zero, read: (a) async {
          asked.add(a.puuid);
          return Storefront(const [], 1000, const [], null, DateTime.now());
        });
    expect(await check(), 2);
    expect(asked, ['p2', 'p4']);
    expect(await check(), 0);
    expect(await check(only: 'p2'), 1);
    expect(AccountAlerts.instance.lastResult('p4'), isNotEmpty);
  });

  test('played together: as a team and against each other', () {
    SharedMatch s(String at, bool team, bool won) => SharedMatch({'id': at, 'date': at, 'team': team, 'won': won, 'k': 20, 'd': 10, 'ek': 10, 'ed': 10});
    final d = Duo([s('2026-12-01T00:00:00Z', true, true), s('2026-12-03T00:00:00Z', true, false), s('2026-12-02T00:00:00Z', false, true)]);
    expect((d.wins, d.losses, d.against, d.rate), (1, 1, 1, '50%'));
    expect((d.mine, d.theirs), (2.0, 1.0));
    expect(d.l.first.id, '2026-12-03T00:00:00Z');
  });

  test('a profile summed over its accounts', () {
    final p = ProfileSum({
      'cards': {'cards': {'x': 2, 'y': 0}},
      'share': {'accounts': {
        'a': {'owned': ['s1', 's2', 'sprays:z'], 'stats': {'rank': {'tier': 20, 'rr': 10, 'peakTier': 22}, 'combat': {'matches': 10, 'winrate': 60, 'kd': 1.0}}},
        'b': {'owned': ['s2', 's3'], 'gear': {'level': 90}, 'stats': {'rank': {'tier': 20, 'rr': 50, 'peakTier': 21}, 'combat': {'matches': 30, 'winrate': 40, 'kd': 2.0}}},
      }},
    });
    expect(p.skins, {'s1', 's2', 's3'});
    expect((p.rank['rr'], p.peak['peakTier'], p.level), (50, 22, 90));
    expect(p.winrate, 45);
    expect(p.kd, 1.75);
    expect(p.cards, {'x': 2});
  });

  testWidgets('two numbers side by side fit a small phone', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Column(children: [VersusRow('Cards worth, in WishCoins', '10,955,687', '3,321,552', 10955687, 3321552), VersusRow('K/D', '–', '–', 0, 0)]))));
    expect(t.takeException(), isNull);
  });
}
