import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/card_book.dart';
import 'package:valowish/src/data/catalog.dart';
import 'package:valowish/src/data/drop_plan.dart';
import 'package:valowish/src/data/minigames.dart';
import 'package:valowish/src/data/store_prefs.dart';
import 'package:valowish/src/data/tab_layout.dart';
import 'package:valowish/src/data/tcg_book.dart';
import 'package:valowish/src/ui/friends_with.dart';
import 'package:valowish/src/ui/leaderboards.dart';
import 'package:valowish/src/ui/special_dock.dart';

class Skins extends Catalog {
  final all = [for (var i = 0; i < 80; i++) Item(id: 'skins:$i', kind: 'skins', name: 'Skin $i', weapon: 'Vandal', tierName: 'Ultra Edition', icon: 'x')];
  @override
  List<Item> kind(String k) => k == 'skins' ? all : const [];
}

AppData player(int seed) => AppData()..root = {'cardBook': <String, dynamic>{'seed': seed}};

List<String> shown(String page) => [for (final (id, on) in TabLayout.of(page)) if (on) id];

// VALOWISH 40.0: your own shop, the slanted dock, presets, drops.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('VALOWISH takes the middle of the dock whenever it can', () {
    expect(middleStart(9, 4), 3);
    expect(middleStart(9, 1), 0);
    expect(middleStart(9, 7), 6);
    expect(middleStart(9, 0), 3);
    expect(middleStart(5, -1), 1);
    expect(middleStart(3, 2), 0);
    expect(middleStart(2, 1), -1);
    expect(SpecialDock.fits(400, 9), isTrue);
    expect(SpecialDock.fits(340, 14), isFalse);
  });

  test('every player gets other card games, the same ones all month', () {
    final a = CardBook(player(1)).monthGames, b = CardBook(player(2)).monthGames;
    expect(a, CardBook(player(1)).monthGames);
    expect(a, isNot(b));
    expect(a.toSet().length, a.length);
    expect(a.length, lessThanOrEqualTo(10));
  });

  test('every card game is on until you choose otherwise', () {
    final d = player(3)..root['cardBook']['tcg'] = {'on': false, 'games': ['pokemon']};
    final book = CardBook(d);
    expect(book.tcgOn, isTrue);
    expect(book.tcgGames.length, kTcgGames.length);
    expect(book.dealGames.length, lessThanOrEqualTo(8));
    book.setTcg(games: ['pokemon', 'yugioh']);
    expect(book.tcgGames, ['pokemon', 'yugioh']);
    expect(book.dealGames.toSet().difference({'pokemon', 'yugioh'}), isEmpty);
    book.setTcg(on: false);
    expect(book.tcgOn, isFalse);
    expect(book.dealGames, isEmpty);
    book.setTcg(on: true, games: [for (final g in kTcgGames) g.id]);
    expect(book.tcgAll, isTrue);
  });

  test('the Vault differs between players', () {
    final c = Skins();
    final a = vaultItems(c, player(1)), b = vaultItems(c, player(2));
    expect(a, hasLength(10));
    expect(a, vaultItems(c, player(1)));
    expect(a, isNot(b));
  });

  test('a preset is arranged without touching your tabs', () {
    TabLayout.equip(TabLayout.standard);
    final before = TabLayout.snapshot();
    TabLayout.beginDraft(TabLayout.bare);
    expect(shown('main'), ['store']);
    TabLayout.save('main', [('riot', true), ('store', false)]);
    TabLayout.setFlag('tabs.labels', true);
    TabLayout.addCustom('Mine', 'star');
    // The app behind the editor keeps your real tabs.
    expect(TabLayout.shownNow, contains('valowish'));
    final p = TabLayout.endDraft();
    expect(TabLayout.snapshot(), before);
    TabLayout.equip(p);
    expect(shown('main').first, 'riot');
    expect(StorePrefs.instance.on('tabs.labels'), isTrue);
    expect(TabLayout.customs.single.name, 'Mine');
    TabLayout.equip(TabLayout.standard);
  });

  test('hidden tabs stop only when you ask, inside and out', () {
    TabLayout.equip(TabLayout.standard);
    TabLayout.save('Riot', [for (final (id, _) in TabLayout.of('Riot')) (id, id != 'inbox')]);
    expect(TabLayout.stopped('Riot', 'inbox'), isFalse);
    TabLayout.setFlag('tabs.offInner', true);
    expect(TabLayout.stopped('Riot', 'inbox'), isTrue);
    expect(TabLayout.stopped('Riot', 'friends'), isFalse);
    // Shown on another page: it still runs.
    TabLayout.save('Discover', [...TabLayout.of('Discover'), ('Riot:inbox', true)]);
    expect(TabLayout.stopped('Riot', 'inbox'), isFalse);
    TabLayout.equip(TabLayout.standard);
    TabLayout.save('main', [for (final (id, on) in TabLayout.of('main')) (id, on && id != 'riot')]);
    expect(TabLayout.stopped('Riot', 'friends'), isFalse);
    TabLayout.setFlag('tabs.off', true);
    expect(TabLayout.stopped('Riot', 'friends'), isTrue);
    TabLayout.equip(TabLayout.standard);
  });

  test('an admin can pick the drop, and a day without one keeps the usual cards', () async {
    final c = Skins();
    final p = DropPlan.instance;
    p.ask = (_) async => {'plan': {'valorant': [{'id': 'skins:7', 'stock': 40, 'price': 900}]}, 'sold': {'skins:7': {'n': 3, 'me': true}}};
    await p.load(force: true);
    expect(p.today(c), [(id: 'skins:7', stock: 40, price: 900)]);
    expect(p.soldOf('skins:7'), 3);
    expect(p.mine('skins:7'), isTrue);
    p.ask = (_) async => {'plan': <String, dynamic>{}, 'sold': <String, dynamic>{}};
    await p.load(force: true);
    expect(p.picked(false), isNull);
    expect(p.today(c), usualDrop(c));
    expect(p.today(c), hasLength(6));
    p.ask = null;
  });

  test('a WishCoin event pays more for playing, not for selling', () {
    final d = player(5), st = MiniStats(d);
    MiniStats.setEvent(2, DateTime.now().add(const Duration(hours: 1)));
    final a = st.coins;
    st.earn(100, 'x', selling: true);
    final plain = st.coins - a;
    st.earn(100, 'x');
    expect(st.coins - a - plain, 2 * plain);
    MiniStats.setEvent(2, DateTime.now().subtract(const Duration(hours: 1)));
    expect(MiniStats.eventNow, 1);
    MiniStats.setEvent(1, null);
  });

  test('four leaderboards, level first', () => expect([for (final b in leaderboardList()) b.$1], ['level', 'wishcoins', 'rank', 'worth']));

  test('friends who have a card, in words', () {
    expect(friendsWithText(const []), 'None of your friends has it yet');
    expect(friendsWithText(const [(user: 'a', count: 1)]), 'One friend has it');
    expect(friendsWithText(const [(user: 'a', count: 2), (user: 'b', count: 1)]), '2 friends have it, 3 in all');
  });
}
