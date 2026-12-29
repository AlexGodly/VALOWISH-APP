import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/data/app_icon_marks.dart';
import 'package:valowish/src/data/multiplayer.dart';
import 'package:valowish/src/data/people.dart';
import 'package:valowish/src/data/tcg_book.dart';
import 'package:valowish/src/ui/app_icon.dart';
import 'dart:typed_data';

MpTicket t(String code, {int at = 0, bool any = true, String game = 'mini:a', int n = 1, int size = 4, int fee = 0}) => MpTicket(user: code, code: code, game: game, any: any, fee: fee, size: size, n: n, at: at);

void main() {
  test('every icon draws inside its square, in every colour', () {
    expect(kIconMarks.length, 24);
    for (final m in kIconMarks) {
      for (final d in [m.$4, m.$5]) {
        final b = parseIconPath(d).getBounds();
        expect(b.isEmpty, false, reason: m.$1);
        expect(b.left >= -30 && b.top >= -30 && b.right <= 158 && b.bottom <= 158, true, reason: '${m.$1} $b');
      }
    }
    expect({for (final m in kIconMarks) m.$1}.length, 24);
    expect(kIconVariants.where((v) => v.$2.isNotEmpty).length, 8);
    for (final l in ['valorant', 'dark', 'light']) {
      expect(kIconVariants.any((v) => v.$1 == 'theme_$l'), true);
    }
  });

  test('the Windows icon file says where each size is', () {
    final f = packIco({16: Uint8List(16 * 16 * 4), 32: Uint8List(32 * 32 * 4)}, Uint8List(10));
    final d = ByteData.sublistView(f);
    expect(d.getUint16(2, Endian.little), 1);
    expect(d.getUint16(4, Endian.little), 3);
    final at = d.getUint32(6 + 12, Endian.little);
    expect(at, 6 + 48);
    expect(d.getUint32(at, Endian.little), 40);
    expect(d.getInt32(at + 8, Endian.little), 32);
    final last = 6 + 32;
    expect(d.getUint32(last + 8, Endian.little) + d.getUint32(last + 12, Endian.little), f.length);
  });

  test('Marvel Snap pictures are cut to the card', () {
    final u = snapPicture('https://marvelsnapzone.com/x/hulk.webp?v=1294#a');
    expect(u, contains('cw=720'));
    expect(u, isNot(contains('%23a')));
    expect(snapGlow(u), contains('w=16'));
  });

  test('looking for players: everyone works out the same match', () {
    final l = [t('A', at: 1), t('B', at: 2), t('C', at: 3, any: false, game: 'mini:z')];
    // A was first: B goes there. A changes to the game C wants, then C goes too.
    expect(mpMatch(l, 'A'), (join: '', game: 'mini:z', fee: -1));
    expect(mpMatch(l, 'B').join, 'A');
    expect(mpMatch(l, 'C').join, '');
    final m = [t('A', at: 1, game: 'mini:z'), t('B', at: 2), t('C', at: 3, any: false, game: 'mini:z')];
    expect(mpMatch(m, 'C').join, 'A');
    // Another fee, or no room: they wait, or meet each other.
    expect(mpMatch([t('A', at: 1), t('B', at: 2, fee: 500)], 'B').join, '');
    expect(mpMatch([t('A', at: 1, n: 3), t('B', at: 2, n: 2), t('C', at: 3)], 'C').join, 'A');
    expect(mpMatch([t('A', at: 1, n: 3), t('B', at: 2, n: 2), t('C', at: 3, n: 2)], 'C').join, 'B');
    expect(mpMatch([t('A', at: 1)], 'A'), (join: '', game: '', fee: -1));
  });

  test('a match against bots costs up to 5,000, and the bots play on every device alike', () {
    final mp = Mp.offline('alex', isHost: true);
    var paid = -1;
    mp.pay = (f) => paid = f;
    mp.botBase = (_) => 10;
    mp.setFee(5000);
    mp.setGame('mini:wordle', 'Agent Wordle');
    mp.onPlayers({'alex': MpPlayer('alex', host: true, ready: true, joined: 1)});
    mp.setMode('bots');
    expect(mp.bots.length, 3);
    expect(mp.players.length, 4);
    expect(mp.entry, 5000);
    mp.setFormat('coop');
    expect(mp.hostStart(), isNull);
    expect(paid, 5000);
    expect(mp.pot, 10000);
    expect(mp.teams['alex'], 0);
    expect(mp.teams[mp.bots.first], 1);
    mp.startAt = DateTime.now().millisecondsSinceEpoch - 1000;
    mp.submit(50, final_: true);
    // You're done, so the bots are too.
    expect(mp.playing, false);
    expect(mp.last!.winners, ['alex']);
    expect(mp.last!.scores[mp.bots.first]! > 0, true);
    mp.leave();
    int s(double sec, {bool end = false}) => mpBotScore('bot:pixel', seed: 9, gamble: false, base: 10, level: 1, sec: sec, end: end);
    expect(s(20), s(20));
    expect(s(5) <= s(30) && s(30) <= s(0, end: true), true);
    final chips = mpBotScore('bot:pixel', seed: 9, gamble: true, base: 0, level: 1, sec: 180);
    expect(chips >= 0, true);
    expect(nameOf('bot:pixel'), 'Pixel (bot)');
  });

  test('people come before bots, and teams are even', () {
    final mp = Mp.offline('alex', isHost: true);
    mp.onPlayers({'alex': MpPlayer('alex', host: true, ready: true, joined: 1)});
    mp.setGame('mini:wordle', 'Agent Wordle');
    mp.setMode('bots');
    mp.onPlayers({for (final (i, n) in ['alex', 'sam', 'kim'].indexed) n: MpPlayer(n, host: i == 0, ready: true, joined: i)});
    expect(mp.people.length, 3);
    expect(mp.bots.length, 1);
    mp.setMode('friends');
    expect(mp.bots, isEmpty);
    mp.leave();
    expect(mpTeams(['a', 'b', 'c', 'd'], 'teams').values.where((x) => x == 0).length, 2);
    expect(mpTeams(['a'], 'ffa'), isEmpty);
  });
}
