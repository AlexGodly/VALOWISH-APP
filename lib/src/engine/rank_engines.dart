// Rank-up prediction engines (7.0). Each engine reads the RR you earned in your
// recent ranked matches (newest first) and estimates how many matches it takes
// to gain `need` RR. "All engines" combines them into one consensus.
import 'dart:math' as math;

class RankEstimate {
  const RankEstimate({required this.id, required this.name, required this.about, this.matches, this.low, this.high, this.perMatch = 0, this.chance50, this.confidence = 0});
  final String id, name, about;
  /// Matches to reach the target; null = not climbing at this pace.
  final int? matches;
  /// A range when the engine has one (simulation, consensus).
  final int? low, high;
  final double perMatch;
  /// Chance (0..1) to get there within 50 matches, when the engine knows it.
  final double? chance50;
  /// 0..1: how much history the engine had to work with.
  final double confidence;
}

const kRankEngines = [
  ('current', 'Current form', 'Average RR of your last 6 ranked matches. The default: simple and quick to react.'),
  ('weighted', 'Weighted form', 'Your last 20 matches, newer ones counting more. Steadier than current form.'),
  ('winloss', 'Win rate × RR', 'Your win rate over 20 matches times your average RR per win and per loss.'),
  ('trend', 'Trend', 'Fits a line through your RR gains: shows if you are climbing faster or slowing down.'),
  ('streak', 'Streak & momentum', 'Leans on your current win or loss streak, the way Riot\'s RR sizes follow streaks.'),
  ('montecarlo', 'Simulation', 'Plays your season 3,000 times with your own match results, at random. Gives a range and a chance.'),
  ('all', 'All engines', 'Every engine together: the middle answer, with the full range.'),
];

int? _matchesFor(double perMatch, int need) => need <= 0 ? 0 : (perMatch <= 0.05 ? null : (need / perMatch).ceil());

double _avg(Iterable<num> l) => l.isEmpty ? 0 : l.fold<num>(0, (a, b) => a + b) / l.length;

RankEstimate rankEstimate(String engine, List<int> earned, int need, {int seed = 7}) {
  final name = kRankEngines.firstWhere((e) => e.$1 == engine, orElse: () => kRankEngines.first);
  RankEstimate est(double per, double conf, {int? low, int? high, double? chance, int? matches, bool useMatches = false}) => RankEstimate(
      id: name.$1, name: name.$2, about: name.$3, perMatch: per, matches: useMatches ? matches : _matchesFor(per, need), low: low, high: high, chance50: chance, confidence: conf.clamp(0, 1).toDouble());
  final l20 = earned.take(20).toList();
  switch (engine) {
    case 'weighted':
      var sum = 0.0, w = 0.0;
      for (var i = 0; i < l20.length; i++) {
        final k = math.pow(0.85, i).toDouble();
        sum += l20[i] * k;
        w += k;
      }
      return est(w == 0 ? 0 : sum / w, l20.length / 20);
    case 'winloss':
      final wins = l20.where((e) => e > 0), losses = l20.where((e) => e < 0);
      final rate = l20.isEmpty ? 0.5 : wins.length / l20.length;
      final aw = wins.isEmpty ? 18.0 : _avg(wins).toDouble(), al = losses.isEmpty ? 16.0 : -_avg(losses).toDouble();
      return est(rate * aw - (1 - rate) * al, l20.length / 20);
    case 'trend':
      // Least squares on cumulative RR (oldest → newest), then project forward.
      final xs = l20.reversed.toList();
      if (xs.length < 3) return est(_avg(xs).toDouble(), xs.length / 20);
      final n = xs.length;
      final mx = (n - 1) / 2, my = _avg(xs);
      var sxy = 0.0, den = 0.0;
      for (var i = 0; i < n; i++) {
        sxy += (i - mx) * (xs[i] - my);
        den += (i - mx) * (i - mx);
      }
      final slope = den == 0 ? 0.0 : sxy / den;
      var per = my + slope * (n - 1 - mx); // gain expected next match
      // Walk forward with the slope, capped so one hot streak can't explode it.
      var got = 0.0;
      int? m;
      for (var k = 1; k <= 400; k++) {
        got += (per + slope * k).clamp(-30.0, 30.0);
        if (got >= need) {
          m = k;
          break;
        }
      }
      per = per.clamp(-30.0, 30.0);
      return est(per, n / 20, matches: need <= 0 ? 0 : m, useMatches: true);
    case 'streak':
      var streak = 0;
      final first = earned.isEmpty ? 0 : earned.first.sign;
      for (final e in earned) {
        if (e.sign == first && e != 0) {
          streak++;
        } else {
          break;
        }
      }
      final base = _avg(earned.take(6)).toDouble();
      // Streaks lift (or sink) the next games a little, fading after five.
      final boost = first == 0 ? 0.0 : first * math.min(streak, 5) * 1.2;
      return est(base + boost, math.min(earned.length, 6) / 6);
    case 'montecarlo':
      if (l20.isEmpty) return est(0, 0);
      final rnd = math.Random(seed);
      final runs = <int>[];
      var hit50 = 0;
      for (var r = 0; r < 3000; r++) {
        var got = 0, k = 0;
        while (got < need && k < 300) {
          got += l20[rnd.nextInt(l20.length)];
          k++;
        }
        if (got >= need) {
          runs.add(k);
          if (k <= 50) hit50++;
        }
      }
      if (runs.length < 300) return est(_avg(l20).toDouble(), l20.length / 20, chance: hit50 / 3000, matches: null, useMatches: true);
      runs.sort();
      return est(_avg(l20).toDouble(), l20.length / 20,
          matches: need <= 0 ? 0 : runs[runs.length ~/ 2], useMatches: true, low: runs[(runs.length * 0.1).floor()], high: runs[(runs.length * 0.9).floor()], chance: hit50 / 3000);
    case 'all':
      final all = [for (final e in kRankEngines) if (e.$1 != 'all') rankEstimate(e.$1, earned, need, seed: seed)];
      final ok = [for (final e in all) if (e.matches != null) e.matches!]..sort();
      final per = _avg(all.map((e) => e.perMatch)).toDouble();
      final chance = all.firstWhere((e) => e.id == 'montecarlo').chance50;
      if (ok.length * 2 < all.length) return est(per, _avg(all.map((e) => e.confidence)).toDouble(), chance: chance, matches: null, useMatches: true);
      return est(per, _avg(all.map((e) => e.confidence)).toDouble(), matches: ok[ok.length ~/ 2], useMatches: true, low: ok.first, high: ok.last, chance: chance);
    default:
      final l6 = earned.take(6).toList();
      return est(_avg(l6).toDouble(), l6.length / 6);
  }
}
