import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/big_store.dart';
import 'package:valowish/src/data/multiplayer.dart';
import 'package:valowish/src/data/notices.dart';
import 'package:valowish/src/platform/notice_peek.dart';

Map<String, MpPlayer> _party(List<MpPlayer> l) => {for (final p in l) p.name: p};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('big data moves out of the preferences and is kept', () async {
    const key = 'valowish_test_big';
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final dir = await Directory.systemTemp.createTemp('vwbig');
    final big = [for (final k in const ['valowish_data_v2', 'chat_log_v1_a', key]) if (BigStore.isBig(k)) k];
    expect(big, isNotEmpty);
    final k = big.first, v = jsonEncode({'x': 'é' * 50000});
    await p.setString(k, v);
    await p.setBool('small', true);
    final b = BigStore.instance;
    await b.open(dir, p);
    expect(b.getString(k), v);
    expect(p.getString(k), isNull);
    expect(p.getBool('small'), true);
    await b.setString(k, 'new');
    await b.flush();
    await b.open(dir, p);
    expect(b.getString(k), 'new');
    await dir.delete(recursive: true);
  });

  test('a match in a party: ready, pay, win, and stay together', () {
    final mp = Mp.offline('alex', isHost: true);
    var coins = 5000;
    mp.pay = (f) => coins -= f;
    mp.collect = (w) => coins += w;
    mp.refund = (w) => coins += w;
    mp.setGame('mini:wordle', 'Agent Wordle');
    mp.setFee(1000);
    mp.onPlayers(_party([MpPlayer('alex', host: true, ready: true, joined: 1), MpPlayer('sam', joined: 2)]));
    expect(mp.hostStart(), isNotNull);
    mp.onPlayers(_party([MpPlayer('alex', host: true, ready: true, joined: 1), MpPlayer('sam', ready: true, joined: 2)]));
    expect(mp.hostStart(), isNull);
    expect(mp.playing, true);
    expect(coins, 4000);
    expect(mp.pot, 2000);
    mp.startAt = DateTime.now().millisecondsSinceEpoch - 1000;
    mp.onScore({'u': 'sam', 's': 3, 'f': true, 'm': mp.seed});
    mp.onScore({'u': 'sam', 's': 9, 'f': false, 'm': mp.seed});
    expect(mp.scores['sam'], 3);
    mp.submit(8, final_: true);
    expect(mp.playing, false);
    expect(coins, 6000);
    expect(mp.last!.winners, ['alex']);
    expect(mp.last!.change, 1000);
    expect(mp.wins['alex'], 1);
    // The next game, with another fee.
    mp.setGame('gamble:coin', 'Coin Flip');
    mp.setFee(0);
    expect(mp.players.length, 2);
    mp.leave();
  });

  test('ready is taken back when the leader changes the game or the fee', () {
    final mp = Mp.offline('sam');
    mp.onCfg({'game': 'mini:wordle', 'name': 'Agent Wordle', 'fee': 500, 'max': 4, 'state': 'lobby'});
    mp.setReady(true);
    mp.onCfg({'game': 'mini:wordle', 'name': 'Agent Wordle', 'fee': 500, 'max': 5, 'state': 'lobby'});
    expect(mp.ready, true);
    mp.onCfg({'game': 'mini:wordle', 'name': 'Agent Wordle', 'fee': 25000, 'max': 5, 'state': 'lobby'});
    expect(mp.ready, false);
    // Never charged for something you didn't say ready to.
    var paid = 0;
    mp.pay = (f) => paid = f;
    mp.onStart({'seed': 1, 'game': 'mini:wordle', 'fee': 25000, 'players': ['alex', 'sam']});
    expect(mp.playing, false);
    expect(paid, 0);
    mp.leave();
  });

  test('nobody scored: everyone gets the entry back', () {
    final mp = Mp.offline('alex', isHost: true);
    var back = 0;
    mp.refund = (f) => back = f;
    mp.setGame('mini:wordle', 'Agent Wordle');
    mp.setFee(700);
    mp.onPlayers(_party([MpPlayer('alex', host: true, ready: true, joined: 1), MpPlayer('sam', ready: true, joined: 2)]));
    mp.hostStart();
    mp.startAt = 0;
    mp.onScore({'u': 'sam', 's': 0, 'f': true, 'm': mp.seed});
    mp.startAt = DateTime.now().millisecondsSinceEpoch - 1000;
    if (mp.playing) mp.submit(0, final_: true);
    expect(back, 700);
    expect(mp.last!.change, 0);
    mp.leave();
  });

  test('what the phone says while VALOWISH is closed', () {
    final now = DateTime.now().toUtc();
    final r = {
      'inbox': [
        {'id': 9, 't': 'sold', 'from': 'sam', 'note': 'Sold Ace to @sam', 'coins': 500, 'at': now.toIso8601String()},
        {'id': 8, 't': 'party', 'from': 'sam', 'note': '', 'coins': 0, 'title': 'Agent Wordle', 'at': now.subtract(const Duration(hours: 1)).toIso8601String()},
        {'id': 7, 't': 'gift', 'from': 'sam', 'note': 'Gift from @sam', 'coins': 20, 'at': now.toIso8601String()},
      ],
      'trades': [
        {'id': 'a', 'from': 'sam'}
      ],
      'casts': [
        {'id': 3, 'title': 'Happy new year', 'body': 'Claim it'}
      ],
    };
    expect([for (final x in peekWords(r)) x.$1], ['sold', 'gift', 'trade', 'drop']);
    expect([for (final x in peekWords(r, seen: {'i9', 'ta'}, off: {'drop'})) x.$1], ['gift']);
  });

  test('banner words', () {
    expect(Notices.words(Notice({'k': 'sold', 'from': 'sam', 'name': 'Reaver Vandal', 'coins': 12500})), ('@sam bought Reaver Vandal', 'You got 12,500 WishCoins'));
    expect(Notices.words(Notice({'k': 'gift', 'from': 'sam', 'coins': 5, 'body': 'gg'})).$2, '5 WishCoins: "gg"');
  });
}
