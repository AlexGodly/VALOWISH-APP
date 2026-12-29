import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/data/account_progress.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/card_book.dart';
import 'package:valowish/src/data/catalog.dart';
import 'package:valowish/src/data/live_link.dart' show Often;
import 'package:valowish/src/data/multiplayer.dart';
import 'package:valowish/src/data/notices.dart' show onceEach;
import 'package:valowish/src/data/share_profile.dart' show ownAccounts;
import 'package:valowish/src/riot/riot_profile.dart' show MasteryAgent;
import 'package:valowish/src/ui/net_image.dart';
import 'package:valowish/src/ui/premium_tabs.dart';
import 'package:valowish/src/ui/vw_badges.dart';
import 'package:valowish/src/ui/wheel_reel.dart';

MpTicket t(String c, {int at = 1, int fee = 1000, int upTo = 0}) => MpTicket(user: c, code: c, game: 'mini:x', any: true, fee: fee, size: 4, n: 1, at: at, upTo: upTo);

void main() {
  test('3,000, 4,000 and 5,000 together are as likely as nothing', () {
    double w(String id) => kSpinPrizes.firstWhere((p) => p.id == id).weight;
    expect(w('c3k') + w('c4k') + w('c5k'), w('none'));
    expect(w('c3k') > w('c4k') && w('c4k') > w('c5k'), true);
  });

  test('the Warden is above the Phantom', () {
    Weapon g(String n, int cost) => Weapon(id: n, name: n, category: 'rifles', cost: cost);
    final l = inGameOrder([g('Vandal', 2900), g('Warden', 2700), g('Phantom', 2900), g('Bulldog', 2050), g('Newgun', 1), g('Guardian', 2250)]);
    expect([for (final w in l) w.name], ['Bulldog', 'Guardian', 'Warden', 'Phantom', 'Vandal', 'Newgun']);
    expect([for (final w in l) w.order], [0, 1, 2, 3, 4, 5]);
  });

  test('gun skins have a sharp copy', () {
    expect(hdCopy('https://media.valorant-api.com/weaponskinchromas/89be9866-4807-6235-2a95-499cd23828df/fullrender.png'), endsWith('/hd/skins/89be9866-4807-6235-2a95-499cd23828df.webp'));
    expect(hdCopy('https://media.valorant-api.com/weaponskinlevels/89be9866-4807-6235-2a95-499cd23828df/displayicon.png'), isNull);
  });

  test('accessories fit in a few letters', () {
    final p = packExtras(['sprays:0a1b2c3d-0000', 'sprays:ffffffff-1111', 'sprays:0a1b2c3d-0000', 'buddies:12345678-9', 'skins1', 'other:12345678-9']);
    expect(p, {'sprays': '0a1b2c3dffffffff', 'buddies': '12345678'});
  });

  test('any entry: the one with a set entry decides, up to the limit', () {
    // A takes up to 5,000 and B wants 5,000: A changes, then B comes.
    expect(mpMatch([t('A', upTo: 5000), t('B', at: 2, fee: 5000)], 'A').fee, 5000);
    expect(mpMatch([t('A', upTo: 5000), t('B', at: 2, fee: 5000)], 'B').join, '');
    expect(mpMatch([t('A', upTo: 5000, fee: 5000), t('B', at: 2, fee: 5000)], 'B').join, 'A');
    // Too much for A.
    expect(mpMatch([t('A', upTo: 5000), t('B', at: 2, fee: 25000)], 'B').join, '');
    // B takes any and A has a set entry: B just comes.
    expect(mpMatch([t('A', fee: 500), t('B', at: 2, upTo: 5000)], 'B').join, 'A');
    // Both take any: 1,000.
    expect(mpMatch([t('A', upTo: 5000), t('B', at: 2, upTo: 25000)], 'B').join, 'A');
  });

  test('a match gives more XP the better you play, and for winning', () {
    int x({int score = 10, int place = 0, bool won = true, bool people = false}) => mpXp(score: score, base: 10, place: place, of: 4, won: won, gamble: false, people: people);
    int g(int chips) => mpXp(score: chips, base: 10, place: 1, of: 4, won: false, gamble: true, people: false);
    expect(g(kMpChips), 500, reason: 'finishing without playing');
    expect(g(kMpChips * 2), greaterThan(g(kMpChips ~/ 2)));
    expect(x(), greaterThan(x(won: false)));
    expect(x(score: 12), greaterThan(x()));
    expect(x(place: 2, won: false), lessThan(x(place: 1, won: false)));
    expect(x(people: true), greaterThan(x()));
    expect(x(score: 0, won: false, place: 3), 500);
  });

  test('bots add to the pot, more the better they are', () {
    expect([for (var l = 0; l < 3; l++) mpBotPot(1000, l)], [400, 1000, 2500]);
    expect(mpBotPot(0, 0) > 0, true);
  });

  testWidgets('every badge look can be drawn', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Wrap(children: [
        for (final s in kBadgeShapes) for (final p in kBadgePatterns) StyledBadge(def: {'name': 'Tester', 'style': {'icon': 'star', 'bg': ['#FF4655', '#112233'], 'shape': s.$1, 'pattern': p.$1, 'inner': true, 'width': 2, 'textColor2': '#FFFFFF', 'glow': '#FF4655'}}),
        for (final a in kBadgeAnims) for (final side in ['left', 'both', 'only']) StyledBadge(def: {'name': 'Tester', 'style': {'icon': 'bolt', 'bg': ['#FF4655'], 'anim': a.$1, 'speed': 2, 'side': side}}),
      ]),
    ));
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.takeException(), isNull);
    expect(kBadgeIcons.length, greaterThan(120));
  });

  testWidgets('the switch shares its width, also inside a dialog', (tester) async {
    var v = 'a';
    Widget sw() => StatefulBuilder(builder: (c, set) => PremiumSwitch<String>(segments: const [ButtonSegment(value: 'a', label: Text('One')), ButtonSegment(value: 'b', label: Text('Another one')), ButtonSegment(value: 'c', icon: Icon(Icons.star))], selected: {v}, onSelectionChanged: (x) => set(() => v = x.first)));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AlertDialog(content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [sw(), Row(children: [const Spacer(), sw()])])))));
    await tester.tap(find.text('Another one').first);
    await tester.pumpAndSettle();
    expect(v, 'b');
    expect(tester.takeException(), isNull);
  });

  testWidgets('tabs: a tap picks one, narrow or wide', (tester) async {
    for (final w in [360.0, 1400.0]) {
      tester.view.physicalSize = Size(w, 800);
      tester.view.devicePixelRatio = 1;
      var v = '0';
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(builder: (c, set) => PremiumTabs([for (var i = 0; i < 7; i++) PTab('$i', 'Tab number $i', Icons.star, count: i)], value: v, onChanged: (x) => set(() => v = x))))));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Tab number 6'));
      await tester.tap(find.text('Tab number 6'));
      await tester.pumpAndSettle();
      expect(v, '6');
      expect(tester.takeException(), isNull);
    }
    addTearDown(tester.view.reset);
  });

  test('someone who accepted is in the notifications once', () {
    Map<String, dynamic> n(String u, int at) => {'k': 'friend', 'from': u, 'title': '@$u accepted your friend request', 'at': at};
    final l = onceEach([n('a', 3), n('b', 3), n('a', 2), {'k': 'gift', 'from': 'a', 'title': 'x'}, {'k': 'gift', 'from': 'a', 'title': 'x'}, n('a', 1)]);
    expect(l.length, 4);
    expect(l.first['at'], 3);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  test('every account is dealt its own shop', () {
    CardBook of(String user) => CardBook(AppData()..root['cardBook'] = {'seed': 5})..tieTo(user);
    final a = of('user-a'), b = of('user-b');
    expect(a.who == b.who, false);
    expect(of('user-a').who, a.who, reason: 'the same on every device');
    expect(a.monthGames.join() == b.monthGames.join(), false);
  });

  test('agent mastery is kept small, best first', () {
    final l = packMastery([
      MasteryAgent(agent: 'aaaaaaaa-1', lifetime: 3, act: 1, points: 50),
      MasteryAgent(agent: 'bbbbbbbb-1', lifetime: 9, act: 2, points: 10, lastAct: 4),
      MasteryAgent(agent: 'cccccccc-1', lifetime: 0, act: 0, points: 0),
    ]);
    expect(l, [
      ['bbbbbbbb', 9, 2, 10, 4],
      ['aaaaaaaa', 3, 1, 50, 0],
    ]);
  });

  test('your own profile leaves out what you hide, for one account too, at once', () {
    final d = AppData()
      ..root['riotProfiles'] = {
        'p1': {'riotId': 'A#1', 'data': {'owned': ['x1', 'sprays:s1'], 'wishlist': ['w']}},
        'p2': {'riotId': 'B#2', 'data': {'owned': ['x2']}},
      }
      ..root['riotLive'] = {
        'p1': {'store': {'daily': [1], 'night': [2]}, 'wallet': {'vp': 5}},
        'p2': {'store': {'daily': [3]}, 'wallet': {'vp': 6}},
      }
      ..root['share'] = {
        'sections': {'sprays': false},
        'accSections': {'p1': {'wallet': false, 'daily': false}},
      };
    var a = ownAccounts(d);
    expect((a['p1'] as Map)['owned'], ['x1']);
    expect((a['p1'] as Map).containsKey('wallet'), false);
    expect(((a['p1'] as Map)['store'] as Map).keys, ['night']);
    expect((a['p2'] as Map)['wallet'], {'vp': 6});
    // A new store is there the moment it is written.
    ((d.root['riotLive'] as Map)['p2'] as Map)['store'] = {'daily': [9]};
    a = ownAccounts(d);
    expect(((a['p2'] as Map)['store'] as Map)['daily'], [9]);
    d.root['share'] = {'accounts': {'p2': false}};
    expect(ownAccounts(d).keys, ['p1']);
  });

  test('many saves in a row are answered once now and once later, with a limit', () async {
    var n = 0;
    final o = Often(() => n++, gap: const Duration(milliseconds: 60), perHour: 2);
    for (var i = 0; i < 20; i++) {
      o();
    }
    expect(n, 1);
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(n, 2);
    o();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(n, 2, reason: 'twice an hour');
    o.stop();
  });
}
