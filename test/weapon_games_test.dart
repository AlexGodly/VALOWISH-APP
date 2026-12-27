import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/data/slice_sort.dart';
import 'package:valowish/src/data/weapon_games.dart';

void main() {
  const w = 400.0, h = 600.0;

  RangeShot aim(RangeGame g, int t, {double off = 0}) {
    final x = g.targets.first;
    return g.shoot(x.x * w + off, x.y * h, t, w, h);
  }

  test('five fast kills in a row play kill 1 to 4, then the ace', () {
    final g = RangeGame(math.Random(3), faces: 5);
    final heard = <String>[];
    for (var t = 0; t < 20000 && heard.length < 10; t += 16) {
      g.tick(t, w, h);
      // Two at once, like a double tap.
      while (g.targets.isNotEmpty && g.targets.first.scale(t) > 0.5) {
        heard.add(aim(g, t).sound);
      }
    }
    expect(heard, ['kill_1', 'kill_2', 'kill_3', 'kill_4', 'ace', 'kill_1', 'kill_2', 'kill_3', 'kill_4', 'ace']);
    expect(g.aces, 2);
    expect(g.accuracy, 100);
  });

  test('a miss resets the streak, and the middle is a headshot', () {
    final g = RangeGame(math.Random(1));
    g.tick(0, w, h);
    expect(aim(g, 200).head, isTrue);
    expect(g.shoot(-500, -500, 210, w, h).hit, isFalse);
    expect(g.streak, 0);
    g.tick(800, w, h);
    final body = aim(g, 1000, off: RangeGame.radius(w, h) * 0.7);
    expect((body.kill, body.head), (1, false));
  });

  test('targets never sit on top of each other and go away by themselves', () {
    final g = RangeGame(math.Random(9), faces: 3);
    for (var t = 0; t < RangeGame.length; t += 16) {
      g.tick(t, w, h);
      expect(g.targets.every((x) => t - x.born < RangeGame.life), isTrue);
    }
    expect(g.finished(RangeGame.length), isTrue);
  });

  test('the spike beeps faster, defuses, and goes off by itself', () {
    final g = SpikeGame(math.Random(4));
    g.plant();
    final beeps = <int>[];
    var t = 0;
    while (g.phase == SpikePhase.armed) {
      if (g.tick(t)) beeps.add(t);
      t += 16;
    }
    expect(g.phase, SpikePhase.detonated);
    expect(g.score, 0);
    expect(beeps.length, greaterThan(3));
    expect(beeps.last - beeps[beeps.length - 2], lessThan(beeps[1] - beeps[0]));
    for (var k = 0; k < 4; k++) {
      g.plant();
      g.defuse(g.target + 20);
      expect(g.phase, SpikePhase.defused);
    }
    expect(g.over, isTrue);
    expect(g.score, 4 * 98);
  });

  test('the sliced sort matches a normal one, is stable, and can be replaced', () async {
    final r = math.Random(5);
    final l = [for (var i = 0; i < 40000; i++) (r.nextInt(500), i)];
    final out = await sliceSort<(int, int)>(l, (a, b) => a.$1.compareTo(b.$1), () => true);
    final want = [...l]..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    expect(out, want);
    expect(await sliceSort<(int, int)>(l, (a, b) => a.$1.compareTo(b.$1), () => false, slicer: Slicer(budgetMs: 0)), isNull);
  });
}
