import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/anime_book.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/card_book.dart';
import 'package:valowish/src/data/monthly_packs.dart';
import 'package:valowish/src/data/prints.dart';
import 'package:valowish/src/data/tcg_book.dart';
import 'package:valowish/src/ui/wheel_reel.dart';

Map game(int n) => {'img': 'https://x/{id}.jpg', 'rarities': [['Common', 1]], 'sets': [], 'cards': [for (var i = 0; i < n; i++) ['$i', 'Card $i', -1, 0, '']]};

// VALOWISH 43.1: print numbers, anime shows, card game switches, Limited Tokens.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  AppData data(Map<String, dynamic> cb) => AppData()..root = {'cardBook': <String, dynamic>{'seed': 5, ...cb}};

  test('a copy keeps its number when it leaves and comes back', () {
    final b = CardBook(data({'cards': {'a': 3, 'b': 1}, 'prints': {'a': [2, 40, 7]}}));
    expect(b.prints('a'), [2, 7, 40]);
    expect(b.removeCard('a'), 'a#40');
    Prints.picked['a'] = 2;
    expect(b.removeCard('a'), 'a#2');
    expect(b.count('a'), 1);
    b.addCards(['a#2', 'c#1', 'd']);
    expect(b.prints('a'), [2, 7]);
    expect(b.prints('c'), [1]);
    expect(b.count('d'), 1);
    expect(b.removeCard('b'), 'b');
    expect(b.removeCards(['a', 'a', 'd']), ['a#7', 'a#2', 'd']);
    expect(b.has('a'), isFalse);
    expect(b.unnumbered(10), isEmpty);
  });

  test('cards without a number ask for one, oldest first', () {
    final b = CardBook(data({'cards': {'a': 3, 'b': 1, 'c': 1}, 'prints': {'a': [1], 'c': [4]}, 'got': {'a': '2026-05-01', 'b': '2026-04-01'}}));
    expect(b.unnumbered(10), {'b': 1, 'a': 2});
    expect(b.nextOut('a'), isNull);
    expect(taggedCards(['a', 'a', 'b'], {'a': [3]}), ['a#3', 'a', 'b']);
  });

  test('low numbers are worth more once there are 10 copies', () {
    expect(printBonus(1, 9), 1);
    expect(printBonus(1, 1000), 2);
    expect(printBonus(5, 1000), 1.5);
    expect(printBonus(60, 1000), closeTo(1.1, 0.001));
    expect(printBonus(101, 100000), 1);
    expect(printBonus(1, 10), lessThan(printBonus(1, 100)));
  });

  test('switched off games stay off and new ones are on', () {
    TcgBook.instance.setMix({'games': {for (final g in ['pokemon', 'digimon', 'yugioh']) g: game(20)}});
    final b = CardBook(data({'tcg': {'v': 40, 'on': true, 'all': false, 'games': ['pokemon', 'yugioh']}}));
    expect(b.dealGames, ['pokemon', 'yugioh']);
    expect(b.animeOn, isTrue);
    b.switchGames(['digimon'], true);
    expect(b.dealGames, ['digimon', 'pokemon', 'yugioh']);
    b.switchGames(['yugioh', CardBook.kAnimeAll], false);
    expect(b.dealGames, ['digimon', 'pokemon']);
    expect(b.gameOn('ani-21'), isFalse);
    expect(b.soloGames, isNot(contains('yugioh')));
    expect(b.soloGames, contains('pokemon'));
    // Cards of a game that is off stay in the collection.
    b.addCards(['tcg:yugioh:1']);
    expect([for (final k in b.kinds) k.$1], contains('tcg:yugioh'));
    b.removeCard('tcg:yugioh:1');
    expect([for (final k in b.kinds) k.$1], isNot(contains('tcg:yugioh')));
  });

  test('anime shows are card games of their own', () {
    TcgBook.instance.setShows({'cover': 'https://s4.anilist.co/c/', 'shows': [for (var i = 1; i <= 30; i++) [i, 'Show $i', '#ff8800', 'b$i.jpg']]});
    final t = TcgBook.instance;
    expect(t.shows.length, 30);
    expect(tcgGame('ani-7')!.name, 'Show 7');
    expect(t.animeNow.length, TcgBook.kAnimeDealt);
    expect(t.animeCover('ani-7'), 'https://s4.anilist.co/c/b7.jpg');
    final g = TcgGame(tcgGame('ani-7')!, AnimeApi.asGame('Show 7', [for (var i = 0; i < 25; i++) (id: 100 + i, name: 'Hero $i', picture: 'https://s4.anilist.co/h$i.png')]));
    expect(g.itemAt(0).id, 'tcg:ani-7:100');
    expect(g.tierAt(0), 6);
    expect(g.tierAt(24), 1);
    expect(g.itemAt(3).small, 'https://s4.anilist.co/h3.png');
  });

  test('a Limited Token opens one more once the month is used', () {
    final b = CardBook(data({}));
    b.addTokens(limited: 1);
    for (var i = 0; i < kLimitedOpensPerMonth; i++) {
      b.countLimited('skin');
    }
    expect(b.limitedLeft(''), 0);
    expect(b.takeLimited(), isTrue);
    expect(b.takeLimited(), isFalse);
    final p = kSpinPrizes.firstWhere((x) => x.limited > 0);
    expect(p.rarity, 'Rare');
  });
}
