import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/accounts_sync.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/big_store.dart';
import 'package:valowish/src/data/cloud.dart';
import 'package:valowish/src/data/minigames.dart';
import 'package:valowish/src/data/multiplayer.dart';
import 'package:valowish/src/data/rewards.dart';

// VALOWISH 42.1: everything you do earns.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('old lists are kept on the device before they go', () async {
    SharedPreferences.setMockInitialValues({});
    final d = AppData();
    await d.load();
    d.keepOld({'wishlist': <String>[]});
    expect(BigStore.instance.getString(AppData.kOldLists), isNull);
    d.keepOld({'wishlist': ['a', 'b'], 'name': 'x'});
    await BigStore.instance.flush();
    expect(BigStore.instance.getString(AppData.kOldLists), contains('"wishlist":["a","b"]'));
  });

  test('old lists that come back never pause syncing', () {
    final ids = [for (var i = 0; i < 50; i++) 'x$i'];
    final remote = {'wishlist': ids, 'listsGone': 'a', 'riotProfiles': {'p': {}}};
    expect(CloudSync.lossOf(remote, {'wishlist': [], 'listsGone': 'a', 'riotProfiles': {'p': {}}}).removed, 0);
    expect(CloudSync.lossOf(remote, {'wishlist': [], 'riotProfiles': {'p': {}}}).removed, 50);
    expect(CloudSync.lossOf(remote, {'wishlist': [], 'listsGone': 'a'}).removed, 50);
  });

  test('stats with a part missing are read again sooner', () {
    final now = DateTime.utc(2026, 12, 29, 12);
    Map live(Map stats) => {'stats': {'at': now.subtract(const Duration(hours: 4)).toIso8601String(), ...stats}};
    const all = {'rank': {'tier': 3}, 'combat': {'kd': 1}, 'matches': [1]};
    expect(AccountsSync.stale(live(all), now).stats, false);
    expect(AccountsSync.stale(live({'rank': {'tier': 3}, 'noGames': true}), now).stats, false);
    expect(AccountsSync.stale(live({'rank': {'tier': 3}}), now).stats, true);
    expect(AccountsSync.stale(live({'combat': {'kd': 1}, 'matches': [1]}), now).stats, true);
  });

  test('the score so far counts when the time runs out', () {
    final mp = Mp.offline('alex', isHost: true)..setGame('mini:range', 'Shooting Range');
    mp.onPlayers({'alex': MpPlayer('alex', host: true, ready: true, joined: 1), 'sam': MpPlayer('sam', ready: true, joined: 2)});
    mp.hostStart();
    var told = 0;
    mp.addListener(() => told++);
    mp.submit(35);
    expect(told, greaterThan(0));
    expect(mp.myScore, 35);
    mp.leaveMatch();
    expect(mp.scores['alex'], 35);
    expect(mp.finished, contains('alex'));
  });

  test('leaving a match keeps the score, and ends it when nobody plays', () {
    final mp = Mp.offline('alex', isHost: true)..setGame('mini:wordle', 'Agent Wordle');
    mp.onPlayers({'alex': MpPlayer('alex', host: true, ready: true, joined: 1), 'sam': MpPlayer('sam', ready: true, joined: 2)});
    mp.hostStart();
    mp.startAt = DateTime.now().millisecondsSinceEpoch - 1000;
    mp.submit(4);
    expect(mp.stillPlaying, ['sam']);
    mp.onScore({'u': 'sam', 's': 2, 'f': true, 'm': mp.seed});
    expect(mp.stillPlaying, isEmpty);
    mp.leaveMatch();
    expect(mp.playing, false);
    expect(mp.last!.winners, ['alex']);
    expect(mp.inRoom, true);
  });

  test('made things and what is in them are counted, whatever they are', () {
    expect(sizeOf(['a', 'b']), (0, 2));
    expect(sizeOf([{'name': 'x', 'items': ['a', 'b', 'c']}, {'name': 'y', 'items': []}]), (2, 3));
    expect(sizeOf([{'name': 't', 'tiers': [{'label': 'S', 'items': ['a']}, {'label': 'A', 'items': ['b', 'c']}]}]), (1, 3));
    expect(sizeOf({'a': 'note', 'b': ''}), (0, 1));
    expect(rewardName('somethingNew'), 'Something new');
  });

  test('what was there is paid once, new things later, and nothing twice', () {
    final d = AppData()..root = ensureShape({'wishlist': ['a', 'b', 'c'], 'customLists': [{'id': '1', 'name': 'x', 'items': ['a', 'b']}]});
    final r = Rewards.instance..attach(d, ready: () => true);
    final t = DateTime(2027, 1, 5, 12);
    r.pay(at: t);
    final s = MiniStats(d), before = s.coins;
    expect(s.coinLog.any((x) => '${x['why']}' == 'Wishlist, from before' && x['n'] == 45), true);
    expect(before >= 45 + 100 + 30, true);
    expect(s.xp >= 450 + 1000 + 300, true);
    // Nothing new: nothing paid.
    d.save();
    r.pay(at: t);
    expect(MiniStats(d).coins, before);
    // Out and in again doesn't pay; one more does.
    d.root['wishlist'] = <dynamic>['a'];
    d.save();
    r.pay(at: t);
    d.root['wishlist'] = <dynamic>['a', 'b', 'c', 'd'];
    d.save();
    r.pay(at: t);
    expect(MiniStats(d).coinLog.where((x) => x['why'] == 'Wishlist').single['n'], 15);
    // A feature that doesn't exist yet counts too.
    d.root['holograms'] = <dynamic>['h1', 'h2'];
    d.save();
    r.pay(at: t);
    expect(MiniStats(d).coinLog.where((x) => x['why'] == 'Holograms').single['n'], 30);
  });

  test('players and pages, once each a day', () {
    final d = AppData()..root = ensureShape(null);
    final r = Rewards.instance..attach(d, ready: () => true);
    final t = DateTime(2027, 1, 6, 12);
    r.pay(at: t);
    r.player('p1');
    r.player('p1');
    r.pay(at: t);
    r.player('p1');
    r.pay(at: t);
    expect(MiniStats(d).coinLog.where((x) => x['why'] == 'Checking players').single['n'], kPlayerPays.$1);
    for (var i = 0; i < 500; i++) {
      r.page();
    }
    r.pay(at: t);
    expect(MiniStats(d).coinLog.where((x) => x['why'] == 'Looking around VALOWISH').single['n'], kPagesADay * kPagePays.$1);
  });
}
