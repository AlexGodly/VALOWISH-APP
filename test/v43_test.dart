import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/card_book.dart';
import 'package:valowish/src/data/card_rules.dart';
import 'package:valowish/src/data/catalog.dart';
import 'package:valowish/src/data/drop_plan.dart';
import 'package:valowish/src/data/monthly_packs.dart';
import 'package:valowish/src/data/online.dart';
import 'package:valowish/src/data/discover_data.dart' show plainText;
import 'package:valowish/src/data/settings_file.dart';
import 'package:valowish/src/data/store_prefs.dart';
import 'package:valowish/src/data/tab_layout.dart';
import 'package:valowish/src/data/tcg_book.dart';
import 'package:valowish/src/ui/collectors.dart' show bgArt, cardShape, encodeBg, parseBg, shapedArt;
import 'package:valowish/src/ui/profile_extra.dart' show valorantStreak;

/// VALOWISH 43.0: the new economy, packs from every game, drops and bans.
class Cards extends Catalog {
  Item _it(String kind, int i) => Item(id: kind == 'skins' ? 's$i' : '$kind:$i', kind: kind, name: '$kind $i', weapon: ['Vandal', 'Phantom', 'Operator', 'Sheriff', 'Ghost'][i % 5], tierName: ['Select Edition', 'Deluxe Edition', 'Premium Edition', 'Exclusive Edition', 'Ultra Edition'][i % 5], icon: 'https://x/$kind$i.png');
  late final Map<String, List<Item>> all = {for (final k in ['skins', ...kAccessoryKinds]) k: [for (var i = 0; i < 210; i++) _it(k, i)]};
  @override
  List<Item> kind(String k) => all[k] ?? const [];
  @override
  Item item(String id) => id.startsWith('s') && !id.contains(':') ? all['skins']![int.parse(id.substring(1))] : all[id.split(':').first]![int.parse(id.split(':').last)];
}

AppData player(int seed, [Map<String, dynamic> more = const {}]) => AppData()..root = {'cardBook': <String, dynamic>{'seed': seed, ...more}, 'minigames': <String, dynamic>{'coins': 100000000}};

const games = ['pokemon', 'digimon', 'yugioh', 'onepiece', 'lorcana', 'mtg'];
Map mix() => {
      'games': {
        for (final g in games)
          g: {'img': 'https://x/{id}.jpg', 'rarities': [['Common', 1], ['Rare', 3], ['Secret', 6]], 'sets': [], 'cards': [for (var i = 0; i < 130; i++) ['$g$i', '$g $i', -1, i % 20 == 0 ? 2 : i % 4 == 0 ? 1 : 0, '']]},
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final c = Cards();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TcgBook.instance.setMix(mix());
    CardRules.instance.setForTest(const []);
  });

  test('cards are worth ten times more, and packs still know what is rare', () {
    final d = player(1), it = c.all['buddies']!.first;
    expect(baseCardPrice(d, it), 550);
    expect(cardPrice(d, it), inInclusiveRange(2200, 16500));
    expect(sellPrice(d, it), closeTo(cardPrice(d, it) * 0.1, 1));
  });

  test('packs mix every card game, only a few hold one', () {
    final d = player(2);
    for (final l in [monthlyPacks(d, c, singles: false), monthlyPacks(d, c, singles: true), monthlyBoxes(d, c, 'case'), monthlyBoxes(d, c, 'crate'), spinCollections(d, c), jackpots(d, c)]) {
      expect(l, isNotEmpty);
      final solo = l.where((p) => p.game != 'all').length;
      expect(solo, greaterThan(0));
      expect(solo * 4, lessThanOrEqualTo(l.length + 2));
      for (final p in l) {
        final from = {for (final id in p.cards) id.startsWith('tcg:') ? tcgGameOf(id) : 'valorant'};
        if (p.game != 'all') {
          expect(from, hasLength(1));
        } else {
          expect(from.length, greaterThan(4), reason: '${p.id} holds $from');
          final val = p.cards.where((id) => !id.startsWith('tcg:')).length;
          expect(val * 2, lessThan(p.cards.length), reason: 'not mostly VALORANT');
        }
        expect(p.tiers.first, 1);
        expect(p.price, greaterThan(1000));
      }
    }
  });

  test('two players get other packs, the Vault, bundles and drops are shared', () {
    final a = player(3), b = player(4);
    expect(monthlyPacks(a, c, singles: true).first.cards, isNot(monthlyPacks(b, c, singles: true).first.cards));
    expect([for (final x in CardBook(a).cardBundles(c)) x.items], [for (final x in CardBook(b).cardBundles(c)) x.items]);
    expect([for (final x in CardBook(a).gameBundles()) x.id], [for (final x in CardBook(b).gameBundles()) x.id]);
    expect(CardBook(a).cardBundles(c).every((x) => x.items.length == 8), isTrue);
    expect(tcgVaultItems(), hasLength(10));
    expect(tcgVaultItems().every((id) => TcgBook.instance.tier(id) >= 4), isTrue);
    expect(usualDrop(c, tcg: true, stock: 3).map((x) => x.stock).toSet(), {3});
    expect(usualDrop(c, tcg: true), hasLength(6));
  });

  test('the Vault and bundles cost far more than the daily store', () {
    final d = player(5), it = c.all['skins']![4], book = CardBook(d);
    expect(vaultPrice(d, it), greaterThanOrEqualTo(cardPrice(d, it) * 25));
    final x = book.cardBundles(c).first;
    expect(book.bundlePrice(c, x), x.items.fold<int>(0, (n, id) => n + cardPrice(d, cardItem(c, id))) * 10);
  });

  test('a match\'s XP is multiplied once', () {
    final d = player(6)..root['minigames']['coins'] = 0;
    final r = CardBook(d).addMatches([(id: 'm', won: false, kills: 0, start: 1, account: 'a', xp: 1000, queue: 'unrated', assists: 0, rounds: 0, plants: 0, party: 5, tier: 0, rr: 0, peak: 0, rrGain: 0, level: 400)]);
    // (2,000 for the mode + 1,000 XP) × 3 for a five-stack × 2 for level 400.
    expect(r.coins, 18000);
  });

  test('a card no longer listed anywhere but the light file keeps its name', () {
    expect(TcgBook.instance.item('tcg:pokemon:pokemon3')?.name, 'pokemon 3');
    expect(TcgBook.instance.knows('tcg:pokemon:nope'), isFalse);
    expect(TcgBook.instance.tier('tcg:pokemon:pokemon0'), 6);
  });

  group('special drops', () {
    Map drop(Map<String, dynamic> more) => {'kind': 'drop', 'id': 'd1', 'body': {'name': 'Winter', 'kind': 'pack', 'per': 2, 'price': 100, 'cards': [for (var i = 0; i < 4; i++) {'id': 'tcg:pokemon:pokemon$i', 'w': i + 1, 't': i == 0 ? 1 : 12}], ...more}};

    test('opens by its own odds, as often as it may', () {
      CardRules.instance.setForTest([drop({'limit': 2})]);
      final d = player(7), book = CardBook(d), p = dropPack(CardRules.instance.drops.single)!;
      expect(p.cards.first, 'tcg:pokemon:pokemon0');
      expect(p.chance(0), closeTo(0.1, 0.0001));
      expect(book.openDrop(p, 1)!.single, hasLength(2));
      expect(book.dropLeft(p.drop!), 1);
      expect(book.openDrop(p, 2), isNull);
      expect(book.openDrop(p, 1), isNotNull);
      expect(book.dropBlock(p, 1), contains('as often'));
      expect(book.coins, 100000000 - 200);
    });

    test('without duplicates you only get cards you don\'t have', () {
      CardRules.instance.setForTest([drop({'dupes': false})]);
      final book = CardBook(player(8)), p = dropPack(CardRules.instance.drops.single)!;
      final got = [...book.openDrop(p, 1)!.single, ...book.openDrop(p, 1)!.single];
      expect(got.toSet(), p.cards.toSet());
      expect(FreshPull.has(got.last), isTrue);
      expect(book.openDrop(p, 1), isNull);
      expect(book.dropBlock(p, 1), contains('every card'));
    });

    test('waits for its start and stops at its end', () {
      final now = DateTime.now().toUtc();
      CardRules.instance.setForTest([drop({'start': now.add(const Duration(hours: 1)).toIso8601String()})]);
      expect([CardRules.instance.drops.single.live, CardRules.instance.drops.single.soon], [false, true]);
      CardRules.instance.setForTest([drop({'end': now.subtract(const Duration(hours: 1)).toIso8601String()})]);
      expect(CardRules.instance.live, isEmpty);
    });
  });

  test('a banned card is paid, and comes back when it is allowed', () {
    final d = player(9, {'cards': {'s1': 3, 's2': 1}}), book = CardBook(d), had = book.coins;
    CardRules.instance.setForTest([{'kind': 'ban', 'id': 's1', 'body': {}}]);
    final worth = cardPrice(d, c.item('s1')) * 3;
    final (out, back, pay) = book.settleBans(c);
    expect([out, back, pay], [['s1'], <String>[], worth]);
    expect([book.count('s1'), book.count('s2'), book.coins], [0, 1, had + worth]);
    expect(book.settleBans(c).$3, 0);
    for (final p in monthlyPacks(d, c, singles: false)) {
      expect(p.cards, isNot(contains('s1')));
    }
    CardRules.instance.setForTest(const []);
    expect(book.settleBans(c).$2, ['s1']);
    expect([book.count('s1'), book.coins], [3, had + worth]);
  });

  test('a card game of your own is a card game like the others', () {
    CardRules.instance.setForTest([
      {'kind': 'game', 'id': 'own-abc', 'body': {'name': 'My game', 'color': '#ff4655'}},
      {'kind': 'card', 'id': 'one', 'body': {'game': 'own-abc', 'name': 'First', 'pic': 'https://x/one.png', 'tier': 6}},
    ]);
    final it = TcgBook.instance.item('tcg:own-abc:one')!;
    expect([it.name, it.icon, tcgGame('own-abc')?.name], ['First', 'https://x/one.png', 'My game']);
    expect(baseCardPrice(player(1), it), 15000);
    CardRules.instance.setForTest(const []);
    expect(tcgGame('own-abc'), isNull);
  });

  test('what a friend plays, in words', () {
    final v = {'sessionLoopState': 'INGAME', 'queueId': 'competitive', 'matchMap': '/Game/Maps/Ascent/Ascent', 'partySize': 3, 'maxPartySize': 5, 'partyOwnerMatchScoreAllyTeam': 7, 'partyOwnerMatchScoreEnemyTeam': 4};
    final a = valorantAct(v, mode: (q) => 'Competitive', map: (p) => 'Ascent');
    expect(FriendState('online', a).text, 'VALORANT, Competitive on Ascent, 7 - 4, party of 3 of 5');
    expect(valorantAct(null), isEmpty);
    expect(const FriendState('online', {'k': 'mp', 'g': 'Higher or lower', 'n': 2, 'm': 2, 'play': true}).full, isTrue);
    expect(const FriendState('idle', {}).text, 'Idle');
  });

  test('the VALORANT streak ends after a missed day', () {
    final now = DateTime.utc(2027, 1, 2, 12);
    expect(valorantStreak({'n': 5, 'day': '2027-01-01'}, now), 5);
    expect(valorantStreak({'n': 5, 'day': '2026-12-31'}, now), 0);
    expect(valorantStreak(null, now), 0);
  });

  test('a player card can be square, a banner or tall', () {
    final it = Item(id: 'playercards:x', kind: 'playercards', name: 'X', icon: 'tall', small: 'square', hero: 'wide');
    expect([shapedArt(it, 'x'), bgArt(it, 'playercards:x')], ['square', 'wide']);
    final raw = encodeBg('x', 0, 0, 1, 't');
    expect([cardShape(raw), parseBg(raw).id, shapedArt(it, raw), bgArt(it, raw)], ['t', 'x', 'tall', 'tall']);
    expect(encodeBg('x', 0, 0, 1), 'x');
  });

  test('a section goes into a file and comes back, and nothing else with it', () async {
    final p = StorePrefs.instance;
    await p.put('sound.click', false);
    final f = readFile(await sectionFile('sounds', 'SOUNDS'));
    expect([f.kind, f.section, f.title], ['settings', 'sounds', 'SOUNDS']);
    await p.put('sound.click', true);
    await p.put('live.score', true);
    (f.body['settings'] as Map)
      ..['live.score'] = false
      ..['sound.dock'] = 'no';
    await applySection(f);
    expect([p.on('sound.click'), p.on('live.score'), p.on('sound.dock')], [false, true, true]);
    await p.put('sound.click', true);
    expect(readFile('{"app":"other"}').ok, isFalse);
    expect(readFile('hello').ok, isFalse);
  });

  test('tab presets travel as a file and never take a name twice', () {
    final f = readFile(presetsFile([{'name': 'Mine', 'layout': TabLayout.bare}]));
    expect([f.kind, f.count], ['tab-presets', 1]);
    final l = presetsFrom(f, [{'name': 'mine'}]);
    expect(l.single['name'], 'Mine 2');
    expect(TabLayout.same(l.single['layout'] as Map, TabLayout.bare), isTrue);
    expect(presetsFrom(f, const [], room: 0), isEmpty);
  });

  test('the game\'s own marks never reach the screen', () {
    expect(plainText('EQUIP a <teal>smoke</>. <whitebold>FIRE</> to throw.'), 'EQUIP a smoke. FIRE to throw.');
    expect(plainText('2 < 3'), '2 < 3');
  });
}
