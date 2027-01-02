// 46.0: every table on the screen from start to end at three sizes, and a match
// over a connection that loses messages.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/games/board_list.dart';
import 'package:valowish/src/games/board_match.dart';
import 'package:valowish/src/games/game_files.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/catalog.dart';
import 'package:valowish/src/data/cloud.dart';
import 'package:valowish/src/data/game_content.dart';
import 'package:valowish/src/platform/updater.dart';
import 'package:valowish/src/riot/riot_accounts.dart';
import 'package:valowish/src/ui/widgets.dart';
import 'package:valowish/src/ui/board_page.dart';
import 'package:valowish/src/ui/games_skill.dart';
import 'package:valowish/src/ui/theme.dart';

final _words = WordBook((['act', 'an', 'are', 'as', 'at', 'ate', 'cat', 'do', 'dog', 'ear', 'eat', 'end', 'go', 'he', 'hen', 'in', 'is', 'it', 'me', 'net', 'no', 'not', 'on', 'one', 'or', 'red', 'seat', 'so', 'sun', 'tea', 'ten', 'the', 'tin', 'to', 'toe', 'ton', 'us', 'we']..sort()), (['an', 'at', 'cat', 'do', 'dog', 'eat', 'go', 'he', 'in', 'it', 'no', 'on', 'one', 'red', 'tea', 'ten', 'to', 'we']..sort()));
Future<BoardStuff?> _stuff() async => BoardStuff(words: _words, agents: {for (var i = 0; i < 26; i++) 'Agent$i': {'origin': 'Place ${i % 7}', 'year': '${2020 + i % 5}', 'gender': i.isEven ? 'Male' : 'Female'}});

void main() {
  setUpAll(() async {
    for (final (f, l) in const [('Barlow Condensed', ['BarlowCondensed-Bold', 'BarlowCondensed-Black']), ('DM Sans', ['DMSans-Regular', 'DMSans-Bold'])]) {
      final x = FontLoader(f);
      for (final n in l) {
        x.addFont(File('assets/fonts/$n.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      }
      await x.load();
    }
  });

  for (final info in kBoards.values) {
    for (final size in const [Size(1440, 900), Size(390, 780), Size(1024, 640)]) {
      testWidgets('${info.id} at ${size.width.round()}', (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final n = info.seats.last, r = math.Random(4), t = BoardTable(info: info, names: ['you', for (var i = 1; i < n; i++) 'bot:b$i'], me: 0, seed: 11, level: 1, stuff: _stuff);
        await tester.pump();
        final d = AppData();
        await tester.pumpWidget(AppScope(data: d, catalog: Catalog(), cloud: CloudSync(d), cloudAvailable: false, riot: RiotAccounts(), updater: Updater(), content: GameContent(), child: MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: ListenableBuilder(listenable: t, builder: (_, __) => t.g == null ? const SizedBox() : Column(children: [const SizedBox(height: 56), SeatBar(t, goal: info.goal), Expanded(child: boardView(info.id, t))])),
          ),
        )));
        await tester.pump(const Duration(milliseconds: 100));
        final g = t.g!;
        var k = 0, seen = 0;
        while (!g.over && k < 1500 && seen < 60) {
          final s = g.turns.contains(0) && r.nextBool() ? 0 : g.turns[r.nextInt(g.turns.length)];
          // Yours is looked at while it's your turn.
          if (s == 0 && k % 5 == 0) {
            await tester.pump(const Duration(milliseconds: 450));
            expect(tester.takeException(), isNull, reason: 'move $k, your turn');
            seen++;
          }
          final m = g.bot(s, 1, r);
          t.on({'k': 'mv', 'i': t.log.length, 's': s, 'v': m == 'wait' ? 't' : m});
          k++;
          if (k % 7 == 0) {
            await tester.pump(const Duration(milliseconds: 450));
            expect(tester.takeException(), isNull, reason: 'move $k');
            seen++;
          }
        }
        await tester.pump(const Duration(seconds: 3));
        expect(tester.takeException(), isNull, reason: 'at the end');
        await tester.pumpWidget(const SizedBox());
        t.dispose();
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }

  test('games of skill run for a while without trouble', () {
    for (final i in kSkills) {
      for (var seed = 0; seed < 4; seed++) {
        final g = i.make(math.Random(seed), _words), r = math.Random(seed + 9), rec = PictureRecorder(), c = Canvas(rec);
        for (var k = 0; k < 24000 && !g.over; k++) {
          g.time += 1 / 60;
          g.tick(1 / 60);
          if (g.limit > 0 && g.time >= g.limit) g.over = true;
          if (k % 40 == 5) {
            final a = Offset(r.nextDouble() * 100, r.nextDouble() * g.h), b = Offset(r.nextDouble() * 100, r.nextDouble() * g.h);
            g.down(a);
            g.move(Offset.lerp(a, b, 0.5)!);
            g.move(b);
            for (var q = 0; q < 20; q++) {
              g.time += 1 / 60;
              g.tick(1 / 60);
            }
            g.up(b, Offset(r.nextDouble() * 60 - 30, -60 - r.nextDouble() * 300));
          }
          if (k % 97 == 0) g.paint(c);
          if (k % 31 == 0) g.key([LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowDown][r.nextInt(4)]);
        }
        expect(g.score, greaterThanOrEqualTo(0));
        expect(g.over || i.id == 'bounce', isTrue, reason: '${i.id} never ended');
        // ignore: avoid_print
        print('${i.id}: ${g.score} points in ${g.time.round()} s');
        rec.endRecording().dispose();
      }
    }
  });

  testWidgets('a match with lost messages and a leader who leaves', (tester) async {
    var now = 1000000;
    BoardTable.clock = () => now;
    addTearDown(() => BoardTable.clock = () => DateTime.now().millisecondsSinceEpoch);
    for (final id in const ['four', 'ocho', 'society', 'holdem', 'pool']) {
      final info = kBoards[id]!, names = ['ann', 'ben', if (info.seats.contains(3) || info.seats.first > 2) 'bot:x', if (info.seats.first > 3) ...['bot:y', 'bot:z']], r = math.Random(3), box = <(int, Map<String, dynamic>)>[];
      var leader = 0;
      final tables = <BoardTable>[];
      for (var d = 0; d < 2; d++) {
        tables.add(BoardTable(info: info, names: names, me: d, seed: 99, level: 1, stuff: _stuff, leads: () => leader == d, away: (w) => leader == 1 && w == 'ann', send: (m) => box.add((d, m))));
      }
      await tester.pump(const Duration(milliseconds: 100));
      for (var k = 0; k < 6000 && !tables.every((t) => t.over); k++) {
        for (final t in tables) {
          if (t.myTurn && (leader == 0 || t.me == 1) && r.nextInt(3) == 0) t.play(t.g!.bot(t.me, 1, r));
        }
        now += 300;
        await tester.pump(const Duration(milliseconds: 300));
        final now2 = [...box];
        box.clear();
        for (final (from, m) in now2) {
          // One in six never arrives.
          if (r.nextInt(6) > 0) tables[1 - from].on(m);
        }
        if (k == 60) leader = 1;
      }
      expect(tables.every((t) => t.over), isTrue, reason: '$id: ${tables.map((t) => t.log.length)}');
      expect(tables[0].log, tables[1].log, reason: id);
      expect(tables[0].result, tables[1].result);
      for (final t in tables) {
        t.dispose();
      }
      await tester.pump(const Duration(seconds: 1));
    }
  });
}
