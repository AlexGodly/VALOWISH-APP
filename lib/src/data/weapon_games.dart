// VALOWISH 32.0: the rules of Shooting Range and Spike Timer, apart from the
// screens, so they can be tested. All times are milliseconds since the start.
import 'dart:math' as math;

class RangeTarget {
  RangeTarget(this.x, this.y, this.born, this.face, this.spin);

  /// Where it hangs, 0..1 across and down the range.
  final double x, y;
  final int born, face, spin;

  /// Pops up fast, then shrinks away.
  double scale(int t) {
    final a = (t - born) / RangeGame.life;
    if (a <= 0 || a >= 1) return 0;
    if (a < 0.1) return 0.4 + a / 0.1 * 0.6;
    return 1 - (a - 0.1) / 0.9 * 0.5;
  }
}

/// What one shot did. [kill] is the kill's place in the streak, 1 to 5 (5 is
/// the ace), or 0 for a miss.
class RangeShot {
  const RangeShot(this.kill, {this.head = false});
  final int kill;
  final bool head;
  bool get hit => kill > 0;
  bool get ace => kill == 5;

  /// Its sound. The 5th kill's sound is the ace.
  String get sound => ace ? 'ace' : 'kill_$kill';
}

class RangeGame {
  RangeGame(this.r, {this.faces = 1});
  static const length = 30000, life = 1500;
  final math.Random r;
  int faces;
  final List<RangeTarget> targets = [];
  int hits = 0, shots = 0, heads = 0, streak = 0, best = 0, aces = 0, _next = 0, _lastFace = -1;

  bool finished(int t) => t >= length;
  int get accuracy => shots == 0 ? 0 : hits * 100 ~/ shots;
  int get score => hits * 2 + heads * 2 + accuracy ~/ 5;

  /// A target's radius on a range of this size.
  static double radius(double w, double h) => math.max(30, math.min(w, h) * 0.095);

  void tick(int t, double w, double h) {
    targets.removeWhere((x) => t - x.born >= life);
    if (t < _next || finished(t)) return;
    // Not on top of another one, so every tap has one clear target.
    final rad = radius(w, h);
    var x = 0.5, y = 0.5;
    for (var k = 0; k < 12; k++) {
      x = 0.12 + r.nextDouble() * 0.76;
      y = 0.12 + r.nextDouble() * 0.72;
      if (targets.every((o) => math.sqrt(math.pow((o.x - x) * w, 2) + math.pow((o.y - y) * h, 2)) > rad * 2.2)) break;
    }
    var f = r.nextInt(math.max(1, faces));
    if (f == _lastFace && faces > 1) f = (f + 1) % faces;
    _lastFace = f;
    targets.add(RangeTarget(x, y, t, f, r.nextBool() ? 1 : -1));
    // They come faster as the clock runs down.
    _next = t + math.max(330, 750 - t ~/ 60);
  }

  RangeShot shoot(double px, double py, int t, double w, double h) {
    shots++;
    final rad = radius(w, h);
    RangeTarget? got;
    var d = double.infinity;
    for (final x in targets) {
      final dist = math.sqrt(math.pow(x.x * w - px, 2) + math.pow(x.y * h - py, 2));
      // A small margin: a fingertip covers more than a mouse pointer.
      if (dist <= rad * x.scale(t) + 6 && dist < d) {
        got = x;
        d = dist;
      }
    }
    if (got == null) {
      streak = 0;
      return const RangeShot(0);
    }
    targets.remove(got);
    hits++;
    streak++;
    best = math.max(best, streak);
    final head = d <= rad * got.scale(t) * 0.45;
    if (head) heads++;
    final k = (streak - 1) % 5 + 1;
    if (k == 5) aces++;
    return RangeShot(k, head: head);
  }
}

enum SpikePhase { ready, armed, defused, detonated }

class SpikeGame {
  SpikeGame(this.r) {
    _aim();
  }
  static const tries = 5;

  /// This long after the target time the spike goes off by itself.
  static const fuse = 700;
  final math.Random r;
  int target = 0, score = 0, _nextBeep = 0;
  final List<int> diffs = [];
  final List<bool> blown = [];
  SpikePhase phase = SpikePhase.ready;

  bool get over => diffs.length >= tries;
  void _aim() => target = 3000 + r.nextInt(5000);

  /// The time between beeps: one a second when planted, faster and faster.
  static int gap(int t) => (1000 - t ~/ 8).clamp(130, 1000);

  void plant() {
    if (over || phase == SpikePhase.armed) return;
    if (phase != SpikePhase.ready) _aim();
    phase = SpikePhase.armed;
    _nextBeep = 900;
  }

  /// Moves the clock on: true when a beep is due now. Goes off when it's time.
  bool tick(int t) {
    if (phase != SpikePhase.armed) return false;
    if (t >= target + fuse) {
      _end(t, true);
      return false;
    }
    if (t < _nextBeep) return false;
    _nextBeep = t + gap(t);
    return true;
  }

  void defuse(int t) {
    if (phase == SpikePhase.armed) _end(t, t >= target + fuse);
  }

  void _end(int t, bool boom) {
    final d = boom ? fuse : t - target;
    diffs.add(d);
    blown.add(boom);
    if (!boom) score += math.max(0, 100 - d.abs() ~/ 10);
    phase = boom ? SpikePhase.detonated : SpikePhase.defused;
  }

  String get verdict {
    if (diffs.isEmpty || phase == SpikePhase.armed) return '';
    if (blown.last) return 'DETONATED';
    final d = diffs.last.abs();
    return d < 50 ? 'PERFECT DEFUSE' : d < 200 ? 'DEFUSED' : diffs.last < 0 ? 'TOO EARLY' : 'CLOSE CALL';
  }
}
