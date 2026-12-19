import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/engine/rank_engines.dart';

void main() {
  final climbing = [22, -15, 20, 18, -14, 21, 19, -16, 23, 17, -12, 20, 18, -15, 22, 19, -13, 21, 20, -14];
  final falling = [-20, -18, 12, -19, -21, 10, -17, -20, 11, -22];

  test('every engine climbs on a winning history', () {
    for (final e in kRankEngines) {
      final r = rankEstimate(e.$1, climbing, 100);
      expect(r.matches, isNotNull, reason: e.$1);
      expect(r.matches!, inInclusiveRange(1, 60), reason: e.$1);
    }
  });

  test('no engine climbs on a losing history', () {
    for (final e in kRankEngines.where((e) => e.$1 != 'montecarlo' && e.$1 != 'all')) {
      expect(rankEstimate(e.$1, falling, 100).matches, isNull, reason: e.$1);
    }
  });

  test('simulation gives a range and a chance, and is repeatable', () {
    final a = rankEstimate('montecarlo', climbing, 100), b = rankEstimate('montecarlo', climbing, 100);
    expect(a.matches, b.matches);
    expect(a.low! <= a.matches! && a.matches! <= a.high!, isTrue);
    expect(a.chance50, greaterThan(0.9));
  });

  test('all engines: consensus inside the range', () {
    final r = rankEstimate('all', climbing, 100);
    expect(r.low! <= r.matches! && r.matches! <= r.high!, isTrue);
  });

  test('empty history and reached target', () {
    expect(rankEstimate('current', const [], 100).matches, isNull);
    expect(rankEstimate('weighted', climbing, 0).matches, 0);
  });
}
