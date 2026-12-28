import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/notices.dart';
import 'package:valowish/src/data/people.dart';
import 'package:valowish/src/data/share_profile.dart';
import 'package:valowish/src/data/store_prefs.dart';
import 'package:valowish/src/data/tab_layout.dart';

// VALOWISH 36.0: one profile, names, the Riot and VALOWISH tabs, one set of lists.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorePrefs.instance.load();
    People.instance.forget();
  });

  test('names: length, look-alikes and hidden characters', () {
    expect(nameProblem('Alex'), isNull);
    expect(nameProblem('Adminton fan'), isNotNull);
    expect(nameProblem('V A L O W I S H'), isNotNull);
    expect(nameProblem('valowish official', admin: true), isNull);
    expect(nameProblem('x' * 25), isNotNull);
    expect(cleanName(' Al\u200bex\u202e '), 'Alex');
  });

  test('people are asked for together, once, and shown without the @', () async {
    final asked = <List<String>>[];
    People.instance.ask = (l) async {
      asked.add(l);
      return {'sam_01': {'n': 'Sam', 'p': 'card'}};
    };
    expect(nameOf('sam_01'), 'sam_01');
    expect(nameOf('@Bob.b'), 'bob.b');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(nameOf('sam_01'), 'Sam');
    expect(People.instance.pfp('sam_01'), 'card');
    expect(nameOf('bob.b'), 'bob.b');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(asked, [['sam_01', 'bob.b']]);
    People.instance.me('alex', 'Alex');
    expect(nameOf('alex'), 'Alex');
    People.instance.ask = null;
  });

  test('a notification says the name', () {
    People.instance.learn('sam_01', name: 'Sam');
    expect(Notices.words(Notice({'k': 'friend', 'from': 'sam_01', 'title': '@sam_01 wants to be friends'})).$1, 'Sam wants to be friends');
  });

  test('a layout from before keeps its order and hidden tabs', () {
    final m = TabLayout.upgrade({
      'main': 'profile,store,-social,live',
      'Store': 'daily,Profile:stats,Social:valowish',
      'Profile': 'matches,-stats,collector,badges,Store:night',
      'Social': 'inbox,friends,-valowish',
      'custom': '[{"id":"a","name":"Mine","icon":"star","tabs":"Profile:collector,Social:inbox"}]',
    });
    expect(m['main'], 'riot,store,valowish,live');
    expect(m['Store'], 'daily,Riot:stats,VALOWISH:friends');
    expect(m['Riot'], 'matches,-stats,Store:night,inbox,friends');
    expect('${m['custom']}', contains('VALOWISH:profile,Riot:inbox'));
    expect(TabLayout.upgrade(m), m);
  });

  AppData withRiot() {
    final d = AppData();
    d.root['wishlist'] = ['a', 'b'];
    d.root['riotProfiles'] = {'p1': {'riotId': 'Alex#1', 'data': <String, dynamic>{'wishlist': ['b']}}};
    return d;
  }

  test('older lists move into the Riot account, or go for good', () {
    final d = withRiot();
    expect(d.oldListsWaiting, isTrue);
    expect(d.ownLists['wishlist'], 2);
    d.moveOwnLists('p1');
    expect(d.oldListsWaiting, isFalse);
    d.switchProfile('p1');
    expect(d.wishlist, containsAll(['a', 'b']));

    final e = withRiot()..deleteOwnLists();
    expect(e.ownLists, isEmpty);
    expect(e.root['listsGone'], isNotNull);
    e.switchProfile('');
    expect(e.profileId, 'p1');
  });

  test('someone without a Riot account keeps their lists', () {
    final d = AppData()..root['wishlist'] = ['a'];
    expect(d.oldListsWaiting, isFalse);
    expect(d.profileId, '');
  });

  test('everything is shown after the notice, except what was hidden', () {
    final d = withRiot();
    d.root['share'] = {'on': true, 'id': 'abc', 'sections': {'matches': false}};
    expect(shareAll(d), isFalse);
    expect(shareSection(d, 'wallet'), isFalse);
    acceptProfile(d);
    expect(shareSection(d, 'wallet'), isTrue);
    expect(shareSection(d, 'purchases'), isTrue);
    expect(shareSection(d, 'matches'), isFalse);
    expect(shareOf(d)['byName'], isNot(true));
    showAllSections(d);
    expect(shareSection(d, 'matches'), isTrue);

    final off = withRiot()..root['share'] = {'on': false, 'id': 'abc'};
    acceptProfile(off);
    expect(shareOf(off)['on'], isFalse);
    final fresh = withRiot();
    acceptProfile(fresh);
    expect(shareOf(fresh)['on'], isTrue);
    expect(shareOf(fresh)['byName'], isTrue);
  });

  test('one picture and one background', () {
    final d = AppData()..root.addAll({'pfp': 'one', 'collectorPfp': 'two', 'collectorBg': 'bg'});
    oneLook(d);
    expect(d.root['collectorPfp'], 'one');
    expect(d.root['vwBg'], 'bg');
    d.root['pfp'] = 'x';
    oneLook(d);
    expect(d.root['collectorPfp'], 'one');
  });
}
