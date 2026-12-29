import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/data/accounts_sync.dart';
import 'package:valowish/src/data/match_stats.dart';
import 'package:valowish/src/data/riot_people.dart';
import 'package:valowish/src/ui/profile_parts.dart';

// VALOWISH 37.0: every Riot account on a profile, and who in a match is on VALOWISH.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String id(String c) => c * 36;

  test('a lobby is asked for in one call, and hidden players never', () async {
    final asked = <List<String>>[], p = RiotPeople.instance;
    p.ask = (l) async {
      asked.add(l);
      return {id('a'): {'l': 'sam', 'n': 'Sam', 'p': 'card', 'b': 'og'}};
    };
    p.hidden.add(id('c'));
    for (final x in [id('a'), id('b'), id('c'), 'short']) {
      expect(p.of(x), isNull);
    }
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(asked, [[id('a'), id('b')]]);
    expect(p.of(id('a'))?.link, 'sam');
    expect(p.of(id('b')), isNull);
    p.hidden.add(id('a'));
    expect(p.of(id('a')), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(asked.length, 1);
    p.ask = null;
  });

  test('stores refresh every store day, stats twice a day', () {
    final now = DateTime.utc(2026, 12, 28, 12);
    String at(int h) => now.add(Duration(hours: h)).toIso8601String();
    expect(AccountsSync.stale({}, now), (store: true, stats: true, pass: true, extras: true, mastery: true));
    expect(AccountsSync.stale({'store': {'dailyEnds': at(3)}, 'stats': {'at': at(-2)}}, now), (store: false, stats: false, pass: true, extras: true, mastery: true));
    expect(AccountsSync.stale({'store': {'dailyEnds': at(-1)}, 'stats': {'at': at(-13)}}, now), (store: true, stats: true, pass: true, extras: true, mastery: true));
  });

  test('no matches means no per-round numbers', () => expect(MyMatch.perRound(const []), (acs: 0, adr: 0)));

  for (final w in const [320.0, 1200.0]) {
    testWidgets('profile parts fit at $w', (t) async {
      t.view.physicalSize = Size(w, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var picked = '';
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(children: [
            TileGrid([for (var i = 0; i < 7; i++) ProfileTile('Kingdom Credits', ProfileTile.number('1,234,567'), icon: Icons.toll, color: Colors.amber, sub: 'on 4 accounts')]),
            ProfileTabs(const [('a', 'Home', Icons.home), ('b', 'Store', Icons.store), ('c', 'Skin lines', Icons.star)], value: 'a', onChanged: (v) => picked = v),
            const Row(children: [Expanded(child: RankPlate('Highest rank', icon: '', name: 'Ascendant 3', sub: 'Alex, 72 RR')), Expanded(child: RankPlate('Highest peak', icon: '', name: 'Radiant'))]),
            const MatchTile({'won': true, 'score': '13-9', 'map': 'Ascent', 'queue': 'competitive', 'date': '2026-12-27T10:00:00Z', 'k': 21, 'd': 14, 'a': 6, 'acs': 245, 'rr': 21}, who: 'Alex'),
            const ProgressLine(0.4),
          ]),
        ),
      ));
      await t.pump();
      expect(t.takeException(), isNull);
      await t.tap(find.text('Store'));
      expect(picked, 'b');
    });
  }
}
