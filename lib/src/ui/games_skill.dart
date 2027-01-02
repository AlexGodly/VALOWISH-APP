// VALOWISH 46.0: games of skill, each one drawn by hand: bowling, mini golf,
// archery, darts, hoops and more. Everyone in a match gets the same run.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';

import '../data/multiplayer.dart' show Mp, mpLive, mpRng;
import '../games/discs.dart';
import '../games/game_files.dart';
import '../games/party.dart' show letterWorth;
import 'board_page.dart' show HowLines;
import 'boards_grid.dart' show Fitted;
import 'minigames_screen.dart' show MiniGameDef, confirmLeaveRun, miniDef, showRunResult;
import 'pack_rip.dart' show sfxPlay;
import 'puzzle_page.dart' show PuzzleLoad;
import 'theme.dart';

/// A game on a canvas that is 100 wide.
abstract class Skill {
  Skill(this.r);
  final math.Random r;

  /// How wide for every 1 high.
  double get ratio => 0.8;
  double get h => 100 / ratio;
  int score = 0;
  bool over = false;

  /// What to do now, and what is left.
  String hint = '', left = '';
  double time = 0;

  /// Seconds the whole run takes, 0 when it ends by itself.
  double get limit => 0;
  void tick(double dt) {}
  void down(Offset p) {}
  void move(Offset p) {}
  void up(Offset p, Offset speed) {}
  bool key(LogicalKeyboardKey k) => false;
  void paint(Canvas c);

  /// Words that float up where something happened.
  final List<(Offset, String, Color, double)> pops = [];
  void pop(Offset o, String t, [Color c = Colors.white]) {
    pops.add((o, t, c, time));
    if (pops.length > 12) pops.removeAt(0);
  }
}

class SkillInfo {
  const SkillInfo(this.id, this.title, this.sub, this.icon, this.how, this.make, {this.worth = 0.1, this.section = 'Duels and arcade', this.words = false});
  final String id, title, sub, section;
  final IconData icon;
  final List<String> how;
  final Skill Function(math.Random r, WordBook? words) make;

  /// What a point is worth when WishCoins are counted.
  final double worth;
  final bool words;
}

final kSkills = <SkillInfo>[
  SkillInfo('bowling', 'Bowling', 'Ten frames, strikes and spares', Icons.sports_handball, const ['Drag the ball sideways to where you want to start.', 'Drag back from it to aim, and let go to roll.', 'The lane pulls a little to one side. It changes with every frame.'], (r, _) => Bowling(r), worth: 0.3),
  SkillInfo('golf', 'Mini Golf', 'Nine holes, as few strokes as you can', Icons.golf_course, const ['Drag back from the ball and let go to putt.', 'Sand slows the ball down. Water costs a stroke.', 'The fewer strokes, the more points.'], (r, _) => MiniGolf(r), worth: 0.13),
  SkillInfo('archery', 'Archery', 'Ten arrows, and mind the wind', Icons.adjust, const ['Hold to draw the bow and drag to aim. Let go to shoot.', 'Your hand is steady for a moment, then it starts to shake.', 'The wind carries the arrow, more over a longer distance.'], (r, _) => Archery(r), worth: 0.55),
  SkillInfo('darts', 'Darts', 'Fifteen darts, stop the lines', Icons.my_location, const ['Tap to stop the line that goes across, then the one that goes up and down.', 'The dart lands where they cross. The thin rings count twice and three times.', 'They get faster every round.'], (r, _) => Darts(r), worth: 0.09),
  SkillInfo('skee', 'Skee Ball', 'Roll it into the high rings', Icons.sports_volleyball_outlined, const ['Move to aim, hold to build up power, let go to roll.', 'The small rings are worth more, and the corners 100.', 'Nine balls.'], (r, _) => Skee(r), worth: 0.16),
  SkillInfo('hoops', 'Hoops', '45 seconds of free throws', Icons.sports_basketball, const ['Swipe up towards the hoop to throw.', 'Three in a row and the ball is on fire: every basket counts 3.', 'After a while the hoop starts to move.'], (r, _) => Hoops(r), worth: 0.9),
  SkillInfo('cups', 'Cup Pong', 'Land the ball in the cups', Icons.sports_bar_outlined, const ['Drag back from the ball and let go. How far you drag is how far it flies.', 'A cup is gone once you hit it. Clear them all for a new set.', 'Fifteen balls.'], (r, _) => Cups(r), worth: 0.35),
  SkillInfo('bounce', 'Bounce', 'Keep the ball inside the ring', Icons.blur_circular, const ['Drag around the ring to move your paddle.', 'Every bounce is a point, and the ball gets faster.', 'Pick up the stars for 5 more.'], (r, _) => Bounce(r), worth: 0.9),
  SkillInfo('bubbles', 'Bubble Bay', 'Three of a colour pop', Icons.bubble_chart, const ['Aim and let go to shoot your bubble. It bounces off the sides.', 'Three or more of a colour pop, and what hangs on them falls.', 'New rows come down. Two minutes, or until they reach you.'], (r, _) => Bubbles(r), worth: 0.045),
  SkillInfo('plox', 'Plox', 'Drop pairs, connect four of a colour', Icons.view_agenda, const ['Pairs fall from the top. Move and turn them before they land.', 'Four or more of a colour that touch are cleared.', 'When that makes others fall and clear, it counts for much more.'], (r, _) => Plox(r), worth: 0.03),
  SkillInfo('pairs', 'Match It', 'Take the free pairs off the pile', Icons.filter_none, const ['Tap two tiles with the same picture to take them away.', 'A tile is free when nothing lies on it and its left or right side is open.', 'Clear the pile before the time is up. A hint costs 10 seconds.'], (r, _) => Pairs(r), worth: 0.06, section: 'Puzzles'),
  SkillInfo('wordbox', 'Wordbox', 'Connect letters into words', Icons.apps, const ['Drag from letter to letter, in any direction, to make a word.', 'Every letter counts once in a word. Three letters or more.', 'Longer words are worth a lot more. Two minutes.'], (r, w) => Wordbox(r, w!), worth: 0.45, section: 'Words', words: true),
];

final kSkillGames = <MiniGameDef>[
  for (final s in kSkills) MiniGameDef(s.id, s.title, s.sub, s.icon, VColors.amber, s.section, mode: 'skill', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => SkillPage(s)))),
];

class SkillPage extends StatelessWidget {
  const SkillPage(this.info, {super.key});
  final SkillInfo info;
  @override
  Widget build(BuildContext context) => info.words ? PuzzleLoad<WordBook>(load: GameFiles.instance.words, builder: (w) => _SkillRun(info, w)) : _SkillRun(info, null);
}

class _SkillRun extends StatefulWidget {
  const _SkillRun(this.info, this.words);
  final SkillInfo info;
  final WordBook? words;
  @override
  State<_SkillRun> createState() => _SkillRunState();
}

class _SkillRunState extends State<_SkillRun> with SingleTickerProviderStateMixin {
  late final Ticker ticker;
  final frame = ValueNotifier<int>(0);
  late Skill g = _new();
  Duration _last = Duration.zero;
  bool done = false, started = false;
  int _score = 0;
  Offset _at = Offset.zero, _was = Offset.zero;
  double _downAt = 0;
  final _trail = <(double, Offset)>[];

  Skill _new() => widget.info.make(mpRng(), widget.words);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
    ticker = createTicker((t) {
      final dt = math.min(0.05, (t - _last).inMicroseconds / 1e6);
      _last = t;
      if (done || Mp.instance.intro) return;
      // Alone, the time starts with your first touch.
      if (!started && !Mp.instance.playing) return;
      g.time += dt;
      g.tick(dt);
      if (g.limit > 0 && g.time >= g.limit) g.over = true;
      if (g.score != _score) {
        _score = g.score;
        mpLive(widget.info.id, g.score);
      }
      frame.value++;
      if (g.over) _end();
    })
      ..start();
  }

  bool _begin() {
    if (started || Mp.instance.playing) return false;
    setState(() => started = true);
    return true;
  }

  bool _key(KeyEvent e) => e is! KeyUpEvent && mounted && !done && ModalRoute.of(context)?.isCurrent != false && started | Mp.instance.playing && g.key(e.logicalKey);

  Future<void> _end() async {
    done = true;
    setState(() {});
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;
    final pay = (g.score * widget.info.worth).round();
    await showRunResult(context,
        game: widget.info.id,
        title: widget.info.title,
        score: g.score,
        pay: pay,
        again: () => setState(() {
              g = _new();
              done = started = false;
              _score = 0;
            }));
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    ticker.dispose();
    frame.dispose();
    super.dispose();
  }

  void _how() => showDialog<void>(
        context: context,
        builder: (c) => Dialog(
          backgroundColor: VColors.panel,
          shape: cutShape(cut: 16, side: BorderSide(color: miniDef(widget.info.id).tint)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('How to play', style: VText.d(28, weight: FontWeight.w900)),
                const SizedBox(height: 12),
                HowLines(widget.info.how, miniDef(widget.info.id).tint),
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Got it'))),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final tint = miniDef(widget.info.id).tint, busy = started && !done;
    return PopScope(
      canPop: !busy,
      onPopInvokedWithResult: (did, _) async {
        if (did || !await confirmLeaveRun(context) || !context.mounted) return;
        setState(() => done = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) Navigator.pop(context);
        });
      },
      child: Scaffold(
        appBar: AppBar(titleSpacing: 0, title: Text(widget.info.title), actions: [IconButton(tooltip: 'How to play', onPressed: _how, icon: const Icon(Icons.help_outline)), const SizedBox(width: 6)]),
        body: DecoratedBox(
          decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.8), radius: 1.2, colors: [Color.alphaBlend(tint.withValues(alpha: 0.18), VColors.bg), VColors.bg])),
          child: SafeArea(
            top: false,
            child: Column(children: [
              SizedBox(
                height: 58,
                child: ValueListenableBuilder(
                  valueListenable: frame,
                  builder: (_, __, ___) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    SizedBox(width: 130, child: Text(g.limit > 0 ? '${math.max(0, (g.limit - g.time).ceil())} s' : g.left, textAlign: TextAlign.right, style: VText.d(21, weight: FontWeight.w800, color: g.limit > 0 && g.limit - g.time < 10 ? VColors.red : VColors.white70))),
                    SizedBox(width: 130, child: Text('${g.score}', textAlign: TextAlign.center, style: VText.d(42, weight: FontWeight.w900, color: VColors.gold))),
                    SizedBox(width: 130, child: Text(g.limit > 0 ? g.left : 'points', style: VText.d(21, weight: FontWeight.w800, color: VColors.white70))),
                  ]),
                ),
              ),
              Expanded(
                child: Fitted(
                  ratio: g.ratio,
                  most: g.ratio > 1 ? 1000 : 700,
                  build_: (s) {
                    final k = s.width / 100;
                    return Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) {
                        if (done || Mp.instance.intro) return;
                        if (_begin()) return;
                        started = true;
                        _at = _was = e.localPosition / k;
                        _downAt = g.time;
                        _trail
                          ..clear()
                          ..add((g.time, _at));
                        g.down(_at);
                      },
                      onPointerHover: (e) => done ? null : g.move(e.localPosition / k),
                      onPointerMove: (e) {
                        if (done || _trail.isEmpty) return;
                        _at = e.localPosition / k;
                        _trail.add((g.time, _at));
                        _trail.removeWhere((x) => g.time - x.$1 > 0.12 && _trail.length > 2);
                        g.move(_at);
                      },
                      onPointerUp: (e) {
                        if (done || _trail.isEmpty) return;
                        final a = _trail.first, d = g.time - a.$1, all = math.max(0.03, g.time - _downAt);
                        g.up(e.localPosition / k, d > 0.02 ? (_at - a.$2) / d : (_at - _was) / all);
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Stack(children: [
                          CustomPaint(size: s, painter: _SkillPaint(g, k, frame)),
                          if (!started && !Mp.instance.playing)
                            Positioned.fill(
                              child: ColoredBox(
                                color: const Color(0xAA06080C),
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(18),
                                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                                      Container(width: 76, height: 76, decoration: const BoxDecoration(color: VColors.red, shape: BoxShape.circle), child: const Icon(Icons.play_arrow, size: 50, color: Colors.white)),
                                      const SizedBox(height: 14),
                                      Text('Tap to start', style: VText.d(30, weight: FontWeight.w900, color: Colors.white)),
                                      const SizedBox(height: 10),
                                      ConstrainedBox(constraints: const BoxConstraints(maxWidth: 400), child: Text(widget.info.how.join('\n'), textAlign: TextAlign.center, style: VText.b(14.5, color: Colors.white70))),
                                    ]),
                                  ),
                                ),
                              ),
                            ),
                        ]),
                      ),
                    );
                  },
                ),
              ),
              if (g is Plox) _PloxKeys(g as Plox),
              SizedBox(height: 40, child: ValueListenableBuilder(valueListenable: frame, builder: (_, __, ___) => Text(g.hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w700)))),
            ]),
          ),
        ),
      ),
    );
  }
}

class _SkillPaint extends CustomPainter {
  _SkillPaint(this.g, this.k, Listenable f) : super(repaint: f);
  final Skill g;
  final double k;
  @override
  void paint(Canvas c, Size s) {
    c.save();
    c.scale(k);
    g.paint(c);
    for (final (o, t, col, at) in g.pops) {
      final a = (g.time - at) / 1.1;
      if (a >= 1) continue;
      label(c, t, o - Offset(0, a * 9), 7.5, col.withValues(alpha: 1 - a * a));
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_SkillPaint o) => true;
}

void label(Canvas c, String t, Offset o, double z, Color col) {
  final p = TextPainter(text: TextSpan(text: t, style: VText.d(z, weight: FontWeight.w900, color: col, spacing: 0.1)), textDirection: TextDirection.ltr)..layout();
  p.paint(c, o - Offset(p.width / 2, p.height / 2));
}

void ball(Canvas c, Offset o, double r, Color col, {bool shadow = true}) {
  if (shadow) c.drawCircle(o + Offset(r * 0.2, r * 0.45), r, Paint()..color = const Color(0x55000000));
  c.drawCircle(o, r, Paint()..shader = RadialGradient(center: const Alignment(-0.4, -0.5), radius: 1.05, colors: [Color.lerp(col, Colors.white, 0.6)!, col, Color.lerp(col, Colors.black, 0.45)!], stops: const [0, 0.45, 1]).createShader(Rect.fromCircle(center: o, radius: r)));
}

void _fill(Canvas c, double w, double h, List<Color> l) => c.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: l).createShader(Rect.fromLTWH(0, 0, w, h)));

void _pullLine(Canvas c, Offset o, Offset v, double hard) {
  final d = v / math.max(0.001, v.distance), p = Paint()
    ..strokeWidth = 0.7
    ..color = Colors.white;
  for (var q = 5.0; q < 14 + 40 * hard; q += 4) {
    c.drawLine(o + d * q, o + d * (q + 2.2), p);
  }
  c.drawLine(o - d * 4, o - d * (4 + 16 * hard), Paint()
    ..strokeWidth = 1.8
    ..strokeCap = StrokeCap.round
    ..color = Color.lerp(VColors.green, VColors.red, hard)!);
}

// ---------------------------------------------------------------- bowling

class Bowling extends Skill {
  Bowling(super.r) {
    _rack();
  }
  @override
  double get ratio => 0.62;
  static const _w = 40.0, _l = 190.0;
  List<Disc> pins = [];
  final List<List<int>> frames = [];
  double x = 20, pull = 0;
  Offset? _from;
  Offset aim = Offset.zero;
  bool rolling = false, _slide = false;
  Disc? bowl;
  double _rest = 0;
  final _down = <Disc>{}, _gone = <Disc>{};

  void _rack() {
    pins = [for (var row = 0; row < 4; row++) for (var i = 0; i <= row; i++) Disc(20 + (i * 2 - row) * 4.3, 172 + row * 7.0, 2.1, 1)];
    _down.clear();
    _gone.clear();
    pull = (r.nextDouble() - 0.5) * 0.011;
    frames.add([]);
    _say();
  }

  void _say() {
    left = 'Frame ${math.min(10, frames.length)}';
    hint = pull.abs() < 0.0012 ? 'The lane is straight' : 'The lane pulls ${pull > 0 ? 'right' : 'left'}${pull.abs() > 0.0037 ? ', a lot' : ''}';
  }

  /// The far end is smaller.
  Offset at(double px, double py) {
    final t = py / _l, s = 1 / (1 + t * 1.75), y = h * 0.93 - (1 - s) / (1 - 1 / 2.75) * h * 0.74;
    return Offset(50 + (px - _w / 2) * 2.25 * s, y);
  }

  double size(double py) => 2.25 / (1 + py / _l * 1.75);

  static List<int> count(List<List<int>> f) {
    final all = [for (final x in f) ...x], out = <int>[];
    var i = 0, sum = 0;
    for (var n = 0; n < math.min(10, f.length); n++) {
      if (f[n].isEmpty) break;
      int roll(int k) => k < all.length ? all[k] : 0;
      if (roll(i) == 10) {
        sum += 10 + roll(i + 1) + roll(i + 2);
        i++;
      } else {
        sum += roll(i) + roll(i + 1) + (roll(i) + roll(i + 1) == 10 ? roll(i + 2) : 0);
        i += 2;
      }
      out.add(sum);
    }
    return out;
  }

  @override
  void down(Offset p) {
    if (rolling || bowl != null) return;
    _from = p;
    _slide = false;
    aim = Offset.zero;
  }

  @override
  void move(Offset p) {
    final f = _from;
    if (f == null || rolling) return;
    final d = f - p;
    if (!_slide && aim == Offset.zero && d.dx.abs() > 3 && d.dx.abs() > d.dy.abs() * 1.6) _slide = true;
    if (_slide) {
      x = (20 + (p.dx - 50) / 2.25).clamp(4.0, _w - 4);
    } else {
      aim = d.dy < -3 ? Offset(d.dx, d.dy) : Offset.zero;
    }
  }

  @override
  void up(Offset p, Offset speed) {
    _from = null;
    if (_slide || aim == Offset.zero) return;
    final hard = math.min(1.0, (aim.distance - 3) / 26), dir = aim / aim.distance, v = 1.5 + 1.9 * hard;
    bowl = Disc(x, 6, 3.7, 0, mass: 5)
      ..vx = dir.dx * 0.34 * v
      ..vy = -dir.dy * v;
    aim = Offset.zero;
    rolling = true;
    _rest = 0;
    sfxPlay('hit_1', volume: 0.3);
  }

  double _steps = 0;
  final _world = DiscWorld(w: _w, h: 260, slow: 0.0042, open: true);
  @override
  void tick(double dt) {
    final b = bowl;
    if (b == null) return;
    _steps += dt * 120;
    for (; _steps >= 1; _steps--) {
      if (b.on) b.vx += pull * (b.vy > 0 ? 1 : 0);
      _world.run([b, for (final p in pins) if (p.on) p], most: 1, every: 99, keep: true, onHit: (p, q) {
        for (final d in [p, q]) {
          if (d.kind == 1 && _down.add(d)) sfxPlay('hit_2', volume: 0.25);
        }
      });
    }
    final still = !b.on || b.y > 215 || (b.vx == 0 && b.vy == 0);
    if (still && pins.every((p) => !p.on || (p.vx == 0 && p.vy == 0))) _rest += dt;
    if (_rest < 0.5) return;
    final fell = [for (final p in pins) if ((_down.contains(p) || !p.on) && _gone.add(p)) p], n = fell.length;
    for (final p in fell) {
      p.on = false;
    }
    final f = frames.last..add(n), standing = pins.where((p) => p.on).length, last = frames.length == 10;
    pop(const Offset(50, 40), f.length == 1 && n == 10 ? 'Strike!' : standing == 0 ? 'Spare!' : '$n', VColors.gold);
    if (standing == 0) sfxPlay('reveal_burst_5', volume: 0.35);
    score = count(frames).lastOrNull ?? 0;
    bowl = null;
    rolling = false;
    if (last) {
      final more = f.length == 1 || (f.length == 2 && f[0] + f[1] >= 10);
      if (!more) {
        over = true;
      } else if (standing == 0) {
        pins = [for (var row = 0; row < 4; row++) for (var i = 0; i <= row; i++) Disc(20 + (i * 2 - row) * 4.3, 172 + row * 7.0, 2.1, 1)];
        _down.clear();
        _gone.clear();
      }
    } else if (standing == 0 || f.length == 2) {
      _rack();
    }
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, h, const [Color(0xFF1B1430), Color(0xFF0D0B16)]);
    final a = at(0, 0), b = at(_w, 0), d = at(_w, 205), e = at(0, 205);
    Path quad(Offset p, Offset q, Offset r, Offset s) => Path()
      ..moveTo(p.dx, p.dy)
      ..lineTo(q.dx, q.dy)
      ..lineTo(r.dx, r.dy)
      ..lineTo(s.dx, s.dy)
      ..close();
    c.drawPath(quad(a - const Offset(9, 0), b + const Offset(9, 0), d + const Offset(3.5, 0), e - const Offset(3.5, 0)), Paint()..color = const Color(0xFF05060A));
    c.drawPath(quad(a, b, d, e), Paint()..shader = LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: const [Color(0xFFE2B071), Color(0xFFB57F45)]).createShader(Rect.fromPoints(e, b)));
    for (var i = 1; i < 10; i++) {
      c.drawLine(at(i * 4.0, 0), at(i * 4.0, 205), Paint()
        ..strokeWidth = 0.15
        ..color = const Color(0x44502C10));
    }
    for (var i = -2; i < 3; i++) {
      final m = at(20 + i * 6.0, 62 - i.abs() * 6.0);
      c.drawPath(quad(m + const Offset(0, -3), m + const Offset(1.3, 1.4), m + const Offset(0, 0.7), m + const Offset(-1.3, 1.4)), Paint()..color = const Color(0xFF7A3B1E));
    }
    final l = <(double, void Function())>[
      for (final p in pins)
        if (p.on)
          (p.y, () {
            final o = at(p.x, p.y), z = size(p.y) * 2.1, fell = _down.contains(p);
            c.save();
            c.translate(o.dx, o.dy);
            if (fell) c.rotate(p.x > 20 ? 1.3 : -1.3);
            c.drawOval(Rect.fromCenter(center: const Offset(0, 0), width: z * 2, height: z * 0.7), Paint()..color = const Color(0x66000000));
            final body = Path()
              ..moveTo(-z * 0.55, 0)
              ..cubicTo(-z * 1.25, -z * 2.2, -z * 0.45, -z * 3, -z * 0.42, -z * 4)
              ..cubicTo(-z * 0.75, -z * 5.6, z * 0.75, -z * 5.6, z * 0.42, -z * 4)
              ..cubicTo(z * 0.45, -z * 3, z * 1.25, -z * 2.2, z * 0.55, 0)
              ..close();
            c.drawPath(body, Paint()..shader = const LinearGradient(colors: [Color(0xFFFFFFFF), Color(0xFFC9C3B8)]).createShader(Rect.fromLTWH(-z, -z * 5, z * 2, z * 5)));
            c.drawRect(Rect.fromLTWH(-z * 0.44, -z * 3.8, z * 0.88, z * 0.38), Paint()..color = VColors.red);
            c.restore();
          }),
      if (bowl case final b? when b.on) (b.y, () => ball(c, at(b.x, b.y) - Offset(0, size(b.y) * 2.8), size(b.y) * 3.7, const Color(0xFF3D6BFF))),
    ]..sort((p, q) => q.$1.compareTo(p.$1));
    for (final x in l) {
      x.$2();
    }
    if (bowl == null && !over) {
      final o = at(x, 6) - const Offset(0, 6);
      if (aim != Offset.zero) _pullLine(c, o, Offset(aim.dx * 0.34, aim.dy), math.min(1.0, (aim.distance - 3) / 26));
      ball(c, o, 8, const Color(0xFF3D6BFF));
      for (final q in const [Offset(-1.5, -3), Offset(1.5, -3), Offset(0, 0)]) {
        c.drawCircle(o + q, 0.9, Paint()..color = const Color(0xFF0A1430));
      }
    }
    // The card.
    final sums = count(frames);
    for (var i = 0; i < 10; i++) {
      final box = Rect.fromLTWH(3 + i * 9.45, 3, 8.9, 13), f = i < frames.length ? frames[i] : const <int>[];
      c.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(1)), Paint()..color = i == frames.length - 1 ? const Color(0xFF3A3152) : const Color(0xAA0B0D14));
      String mark(int k) => f[k] == 10 && (k == 0 || i == 9) ? 'X' : k > 0 && f[k] + f[k - 1] == 10 && f[k - 1] != 10 ? '/' : f[k] == 0 ? '-' : '${f[k]}';
      label(c, [for (var k = 0; k < f.length; k++) mark(k)].join(' '), box.topCenter + const Offset(0, 4), 4.6, Colors.white);
      if (i < sums.length) label(c, '${sums[i]}', box.bottomCenter - const Offset(0, 3.6), 5, VColors.gold);
    }
  }
}

// ---------------------------------------------------------------- mini golf

class MiniGolf extends Skill {
  MiniGolf(super.r) {
    order = [for (var i = 0; i < kGolfHoles.length; i++) i];
    _tee();
  }
  @override
  double get ratio => 1.5;
  late final List<int> order;
  int n = 0, strokes = 0;
  late Disc putt;
  Offset? _from;
  Offset aim = Offset.zero;
  Film film = [];
  double at = 0;
  (bool, bool) _end = (false, false);
  (double, double) _safe = (0, 0);
  GolfHole get hole => kGolfHoles[order[n]];
  static const _k = 100 / 168;
  Offset _p(double x, double y) => Offset((x + 4) * _k, (y + 4) * _k) + const Offset(0, 1);

  void _tee() {
    putt = Disc(hole.start.$1, hole.start.$2, kGolfBall, 0);
    strokes = 0;
    _say();
  }

  void _say() {
    left = 'Hole ${n + 1} of 9';
    hint = 'Par ${hole.par}. ${strokes == 0 ? 'Drag back from the ball to putt' : '$strokes stroke${strokes == 1 ? '' : 's'} so far'}';
  }

  @override
  void down(Offset p) {
    if (film.isEmpty) _from = p;
  }

  @override
  void move(Offset p) {
    if (_from != null) aim = _from! - p;
  }

  @override
  void up(Offset p, Offset speed) {
    final a = aim;
    _from = null;
    aim = Offset.zero;
    if (film.isNotEmpty || a.distance < 2.5) return;
    final v = a / a.distance * math.min(1.0, (a.distance - 2) / 30) * kGolfMost;
    _safe = (putt.x, putt.y);
    final (f, won, wet) = golfRoll(hole, putt, v.dx, v.dy);
    strokes++;
    film = f;
    at = 0;
    _end = (won, wet);
    sfxPlay('hit_1', volume: 0.35);
  }

  @override
  void tick(double dt) {
    if (film.isEmpty) return;
    at += dt * 60 * math.max(1, film.length / 170);
    if (at < film.length + (_end.$1 ? 40 : 4)) return;
    film = [];
    if (_end.$1) {
      final got = math.max(10, 50 - (strokes - 1) * 10);
      score += got;
      pop(_p(hole.cup.$1, hole.cup.$2), strokes == 1 ? 'Hole in one! +$got' : '+$got', VColors.gold);
      sfxPlay(strokes == 1 ? 'reveal_burst_5' : 'coin', volume: 0.5);
      _next();
      return;
    }
    if (_end.$2) {
      strokes++;
      putt.x = _safe.$1;
      putt.y = _safe.$2;
      pop(_p(putt.x, putt.y), 'Splash! +1 stroke', const Color(0xFF7FD0FF));
    }
    if (strokes >= 7) {
      pop(const Offset(50, 30), 'On to the next one');
      return _next();
    }
    _say();
  }

  void _next() {
    if (n == 8) {
      over = true;
      left = 'Done';
      return;
    }
    n++;
    _tee();
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, h, const [Color(0xFF7A5533), Color(0xFF553820)]);
    final hl = hole, g = Rect.fromPoints(_p(0, 0), _p(160, 100));
    c.drawRect(g, Paint()..color = const Color(0xFF2F9A4E));
    for (var i = 0; i < 8; i += 2) {
      c.drawRect(Rect.fromPoints(_p(i * 20, 0), _p(i * 20 + 20, 100)), Paint()..color = const Color(0xFF2B9048));
    }
    for (final (x1, y1, x2, y2) in hl.sand) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromPoints(_p(x1, y1), _p(x2, y2)), const Radius.circular(3)), Paint()..color = const Color(0xFFE9CF8F));
    }
    for (final (x1, y1, x2, y2) in hl.water) {
      final q = Rect.fromPoints(_p(x1, y1), _p(x2, y2));
      c.drawRRect(RRect.fromRectAndRadius(q, const Radius.circular(3)), Paint()..color = const Color(0xFF2E8FD0));
      for (var i = 0; i < 3; i++) {
        c.drawLine(Offset(q.left + 2, q.top + 3 + i * 5 + math.sin(time * 2 + i)), Offset(q.right - 2, q.top + 3 + i * 5 + math.sin(time * 2 + i + 1)), Paint()
          ..strokeWidth = 0.4
          ..color = const Color(0x77FFFFFF));
      }
    }
    for (final w in hl.rails) {
      c.drawLine(_p(w.ax, w.ay) + const Offset(0.4, 0.8), _p(w.bx, w.by) + const Offset(0.4, 0.8), Paint()
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x66000000));
      c.drawLine(_p(w.ax, w.ay), _p(w.bx, w.by), Paint()
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFB98352));
    }
    final cup = _p(hl.cup.$1, hl.cup.$2);
    c.drawCircle(cup, kGolfCup * _k, Paint()..color = const Color(0xFF0B1410));
    final f = film.isEmpty ? null : film[math.min(film.length - 1, at.floor())].first, o = f == null ? _p(putt.x, putt.y) : _p(f.$1, f.$2);
    if (aim.distance > 2.5) _pullLine(c, o, aim, math.min(1.0, (aim.distance - 2) / 30));
    if (f == null || f.$3) ball(c, o, kGolfBall * _k * 1.1, Colors.white);
    c.drawLine(cup, cup - const Offset(0, 13), Paint()
      ..strokeWidth = 0.5
      ..color = const Color(0xFFEDEDED));
    c.drawPath(
        Path()
          ..moveTo(cup.dx, cup.dy - 13)
          ..lineTo(cup.dx + 7, cup.dy - 10.6)
          ..lineTo(cup.dx, cup.dy - 8.2)
          ..close(),
        Paint()..color = VColors.red);
  }
}

// ---------------------------------------------------------------- archery

class Archery extends Skill {
  Archery(super.r) {
    _next();
  }
  @override
  double get ratio => 0.86;
  int n = 0;
  double wind = 0, far = 0, hold = -1;
  Offset aim = const Offset(50, 60), _grab = Offset.zero;

  /// The arrow on its way: where it lands, and since when.
  (Offset, double)? fly;
  final List<Offset> stuck = [];
  static const _mid = Offset(50, 52);
  double get size => 40 - far * 14;

  void _next() {
    if (n == 10) {
      over = true;
      return;
    }
    if (n % 3 == 0 || n == 9) {
      far = n ~/ 3 / 2 * 0.95;
      stuck.clear();
    }
    wind = ((r.nextDouble() * 2 - 1) * 10).roundToDouble() / 10;
    left = '${10 - n} left';
    hint = wind == 0 ? 'No wind' : 'Wind ${wind > 0 ? 'to the right' : 'to the left'}: ${(wind.abs() * 10).round()}';
  }

  Offset get sway {
    final t = time, shake = hold < 0 ? 1.0 : hold < 1.2 ? 1 - hold * 0.62 : 0.26 + (hold - 1.2) * 0.9;
    return Offset(math.sin(t * 1.7) * 4 + math.sin(t * 3.9) * 2, math.cos(t * 1.3) * 4 + math.sin(t * 4.7) * 1.6) * math.min(2.2, shake);
  }

  @override
  void down(Offset p) {
    if (fly != null) return;
    hold = 0;
    _grab = aim - p;
  }

  @override
  void move(Offset p) {
    if (hold >= 0) aim = Offset((p.dx + _grab.dx).clamp(0, 100), (p.dy + _grab.dy).clamp(0, h));
  }

  @override
  void up(Offset p, Offset speed) {
    if (hold < 0 || fly != null) return;
    final weak = math.max(0.0, 0.45 - hold) * 30;
    fly = (aim + sway + Offset(wind * (5 + far * 9), weak + far * 1.5), time);
    hold = -1;
    sfxPlay('card_whoosh', volume: 0.6);
  }

  @override
  void tick(double dt) {
    if (hold >= 0) hold += dt;
    final f = fly;
    if (f == null || time - f.$2 < 0.5) return;
    if (time - f.$2 < 1.3) {
      if (!stuck.contains(f.$1)) {
        stuck.add(f.$1);
        final d = (f.$1 - _mid).distance / size, got = d > 1 ? 0 : (10 - d * 10).ceil().clamp(1, 10);
        score += got;
        pop(f.$1 - const Offset(0, 8), got == 10 ? 'Bullseye!' : got == 0 ? 'Miss' : '+$got', got > 8 ? VColors.gold : Colors.white);
        sfxPlay(got > 0 ? 'hit_2' : 'lose', volume: 0.35);
      }
      return;
    }
    fly = null;
    n++;
    _next();
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, h, const [Color(0xFF6DB6E8), Color(0xFFCDE9F5)]);
    c.drawCircle(const Offset(16, 92), 42, Paint()..color = const Color(0xFF7DB36A));
    c.drawCircle(const Offset(88, 98), 46, Paint()..color = const Color(0xFF6BA458));
    c.drawRect(Rect.fromLTWH(0, 82, 100, h), Paint()..color = const Color(0xFF5A9448));
    for (final x in const [-1, 1]) {
      c.drawLine(_mid + Offset(x * size * 0.5, size * 0.6), _mid + Offset(x * size * 0.95, size * 1.55), Paint()
        ..strokeWidth = 2
        ..color = const Color(0xFF6B4526));
    }
    const ring = [Color(0xFFF5F2EA), Color(0xFF22252C), Color(0xFF3E8FD8), Color(0xFFD93B3B), Color(0xFFF5C93A)];
    c.drawCircle(_mid + const Offset(1, 2), size * 1.04, Paint()..color = const Color(0x55000000));
    for (var i = 0; i < 10; i++) {
      c.drawCircle(_mid, size * (1 - i * 0.1), Paint()..color = ring[i ~/ 2]);
      c.drawCircle(_mid, size * (1 - i * 0.1), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.2
        ..color = const Color(0x77555555));
    }
    void arrow(Offset o, double z) {
      c.drawLine(o, o + Offset(-3 * z, 9 * z), Paint()
        ..strokeWidth = 0.9 * z
        ..color = const Color(0xFF3B2A1A));
      c.drawLine(o + Offset(-2.4 * z, 7 * z), o + Offset(-3.3 * z, 10 * z), Paint()
        ..strokeWidth = 2.4 * z
        ..color = VColors.red);
      c.drawCircle(o, 0.6, Paint()..color = const Color(0xFF111111));
    }

    for (final s in stuck) {
      arrow(s, 1);
    }
    if (fly case final f? when time - f.$2 < 0.5) {
      final t = (time - f.$2) / 0.5;
      arrow(Offset.lerp(Offset(50, h), f.$1, Curves.easeOut.transform(t))! - Offset(0, math.sin(t * math.pi) * 9), 3.2 - 2.2 * t);
    }
    if (fly == null && !over) {
      final o = aim + sway, p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = hold >= 0 ? VColors.red : const Color(0xFF15181D);
      c.drawCircle(o, hold >= 0 ? 4.5 : 6, p);
      for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
        c.drawLine(o + d * 3, o + d * 8.5, p);
      }
      c.drawCircle(o, 0.6, Paint()..color = p.color);
    }
    // The wind.
    c.drawRRect(RRect.fromLTRBR(34, 3, 66, 14, const Radius.circular(5)), Paint()..color = const Color(0xAA15181D));
    if (wind != 0) {
      final a = Offset(50 - wind * 12, 8.5), b = Offset(50 + wind * 12, 8.5), s = wind.sign, p = Paint()
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = Colors.white;
      c.drawLine(a, b, p);
      c.drawLine(b, b + Offset(-2.4 * s, -2.2), p);
      c.drawLine(b, b + Offset(-2.4 * s, 2.2), p);
    }
  }
}

// ---------------------------------------------------------------- darts

class Darts extends Skill {
  Darts(super.r) {
    _off = -r.nextDouble() * 5;
    _say();
  }
  @override
  double get ratio => 0.86;
  static const ring = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5], _mid = Offset(50, 58), _r = 42.0;
  int n = 0, step = 0;
  double x = 0;
  final List<Offset> stuck = [];
  double _off = 0;
  double get _speed => 1.5 + n ~/ 3 * 0.32;
  double get _swing => math.sin((time - _off) * _speed * 2.1) * 46;
  void _say() {
    left = '${15 - n} darts left';
    hint = step == 0 ? 'Tap to stop the line' : 'And the other one';
  }

  /// What a place on the board is worth.
  static (int, String) worth(Offset o) {
    final d = o.distance / _r;
    if (d < 0.05) return (50, 'Bullseye! 50');
    if (d < 0.11) return (25, '25');
    if (d > 1) return (0, 'Miss');
    final v = ring[(((math.atan2(o.dx, -o.dy) / (2 * math.pi)) * 20).round() % 20 + 20) % 20];
    if (d > 0.93) return (v * 2, 'Double $v');
    if (d > 0.56 && d < 0.64) return (v * 3, 'Triple $v');
    return (v, '$v');
  }

  @override
  void down(Offset p) {
    if (over) return;
    if (step == 0) {
      x = _swing;
      step = 1;
      _off = time - 0.35;
      sfxPlay('reveal_tap', volume: 0.3);
    } else {
      final o = Offset(x, _swing);
      final (v, t) = worth(o);
      stuck.add(o);
      score += v;
      pop(_mid + o - const Offset(0, 6), t, v > 24 ? VColors.gold : Colors.white);
      sfxPlay(v == 0 ? 'lose' : 'hit_2', volume: 0.35);
      step = 0;
      n++;
      _off = time - r.nextDouble() * 3;
      if (n == 15) over = true;
      if (n % 3 == 0 && !over) _clear = time + 0.9;
    }
    _say();
  }

  double _clear = -1;
  @override
  void tick(double dt) {
    if (_clear > 0 && time > _clear) {
      _clear = -1;
      stuck.clear();
    }
  }

  @override
  bool key(LogicalKeyboardKey k) {
    if (k != LogicalKeyboardKey.space) return false;
    down(Offset.zero);
    return true;
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, h, const [Color(0xFF3B2418), Color(0xFF1A100B)]);
    c.drawCircle(_mid + const Offset(1, 2.5), _r * 1.17, Paint()..color = const Color(0x77000000));
    c.drawCircle(_mid, _r * 1.16, Paint()..color = const Color(0xFF14161A));
    void wedge(int i, double a, double b, Color col) {
      final s = (i - 0.5) / 20 * 2 * math.pi - math.pi / 2, w = math.pi / 10;
      c.drawPath(
          Path()
            ..arcTo(Rect.fromCircle(center: _mid, radius: _r * b), s, w, true)
            ..arcTo(Rect.fromCircle(center: _mid, radius: _r * a), s + w, -w, false)
            ..close(),
          Paint()..color = col);
    }

    for (var i = 0; i < 20; i++) {
      final e = i.isEven, base = e ? const Color(0xFF1D2026) : const Color(0xFFEBDFC4), hot = e ? const Color(0xFFD23B3B) : const Color(0xFF2F8E4E);
      wedge(i, 0.1, 0.56, base);
      wedge(i, 0.56, 0.64, hot);
      wedge(i, 0.64, 0.93, base);
      wedge(i, 0.93, 1, hot);
      final a = i / 20 * 2 * math.pi - math.pi / 2;
      label(c, '${ring[i]}', _mid + Offset(math.cos(a), math.sin(a)) * _r * 1.085, 5.4, Colors.white);
    }
    c.drawCircle(_mid, _r * 0.11, Paint()..color = const Color(0xFF2F8E4E));
    c.drawCircle(_mid, _r * 0.05, Paint()..color = const Color(0xFFD23B3B));
    for (final s in stuck) {
      final o = _mid + s;
      c.drawLine(o, o + const Offset(4, 7), Paint()
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFC7CCD4));
      c.drawPath(
          Path()
            ..moveTo(o.dx + 3.4, o.dy + 6)
            ..lineTo(o.dx + 8, o.dy + 8.5)
            ..lineTo(o.dx + 5, o.dy + 12)
            ..close(),
          Paint()..color = const Color(0xFF3FA9F5));
    }
    if (over) return;
    final p = Paint()
      ..strokeWidth = 0.8
      ..color = VColors.gold, q = step == 0 ? _swing : x;
    c.drawLine(Offset(50 + q, 8), Offset(50 + q, h - 6), p);
    if (step == 1) c.drawLine(Offset(3, 58 + _swing), Offset(97, 58 + _swing), p);
  }
}

// ---------------------------------------------------------------- skee ball

class Skee extends Skill {
  Skee(super.r) {
    _say();
  }
  @override
  double get ratio => 0.64;
  static const rings = [(Offset(50, 72), 21.0, 10), (Offset(50, 66), 14.0, 20), (Offset(50, 49), 7.2, 30), (Offset(50, 34), 6.0, 40), (Offset(50, 21), 5.0, 50), (Offset(19, 20), 4.6, 100), (Offset(81, 20), 4.6, 100)];
  int n = 0;
  double x = 50, hold = -1;
  (double, double, double, Offset)? roll;
  void _say() {
    left = '${9 - n} left';
    hint = 'Aim, hold for power, and let go';
  }

  /// Back and forth, so holding longer isn't better.
  double get power {
    final t = hold * 0.95 % 2;
    return t < 1 ? t : 2 - t;
  }

  @override
  void move(Offset p) {
    if (roll == null) x = p.dx.clamp(8.0, 92.0);
  }

  @override
  void down(Offset p) {
    if (roll != null || over) return;
    move(p);
    hold = 0;
  }

  @override
  void up(Offset p, Offset speed) {
    if (hold < 0) return;
    final v = power, off = (r.nextDouble() - 0.5) * 3;
    roll = (x, v, time, Offset(50 + (x - 50) * 0.95 + off, 90 - v * 82));
    hold = -1;
    sfxPlay('hit_1', volume: 0.3);
  }

  @override
  void tick(double dt) {
    if (hold >= 0) hold += dt;
    final b = roll;
    if (b == null || time - b.$3 < 1.25) return;
    var best = 0;
    for (final (o, rad, v) in rings) {
      if ((b.$4 - o).distance < rad && v > best) best = v;
    }
    score += best;
    pop(b.$4, best == 0 ? 'Nothing' : '+$best', best >= 50 ? VColors.gold : Colors.white);
    sfxPlay(best == 0 ? 'lose' : best >= 50 ? 'reveal_burst_3' : 'coin', volume: 0.45);
    roll = null;
    n++;
    if (n == 9) over = true;
    _say();
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, h, const [Color(0xFF2B1650), Color(0xFF110A22)]);
    c.drawRRect(RRect.fromLTRBR(4, 4, 96, 97, const Radius.circular(6)), Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF6B45B8), Color(0xFF3D2675)]).createShader(const Rect.fromLTWH(4, 4, 92, 93)));
    c.drawPath(
        Path()
          ..moveTo(10, 97)
          ..lineTo(90, 97)
          ..lineTo(98, h)
          ..lineTo(2, h)
          ..close(),
        Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: const [Color(0xFF9C6A3A), Color(0xFFD9A262)]).createShader(Rect.fromLTWH(0, 97, 100, h - 97)));
    for (final (o, rad, v) in rings) {
      c.drawCircle(o, rad, Paint()..color = const Color(0xFF1A0F33));
      c.drawCircle(o, rad, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = v >= 100 ? VColors.gold : v >= 40 ? VColors.red : const Color(0xFFEDE6FF));
      label(c, '$v', o + Offset(0, v == 10 ? 17.5 : v == 20 ? 10.5 : 0), v >= 30 ? 5 : 4.5, Colors.white);
    }
    if (roll case final b?) {
      final t = (time - b.$3) / 1.1, ramp = Offset(b.$1, 97);
      final o = t < 0.45 ? Offset.lerp(Offset(b.$1, h - 10), ramp, t / 0.45)! : Offset.lerp(ramp, b.$4, ((t - 0.45) / 0.55).clamp(0, 1))! - Offset(0, math.sin(((t - 0.45) / 0.55).clamp(0.0, 1.0) * math.pi) * 12);
      ball(c, o, 5.2 - math.min(1, t) * 1.8, const Color(0xFFC98A4B));
    } else if (!over) {
      ball(c, Offset(x, h - 10), 5.2, const Color(0xFFC98A4B));
      c.drawLine(Offset(x, h - 18), Offset(50 + (x - 50) * 0.97, 99), Paint()
        ..strokeWidth = 0.5
        ..color = const Color(0x99FFFFFF));
    }
    if (hold >= 0) {
      c.drawRRect(RRect.fromLTRBR(92.5, 102, 97, h - 4, const Radius.circular(2)), Paint()..color = const Color(0xAA000000));
      final y = h - 4 - (h - 106) * power;
      c.drawRRect(RRect.fromLTRBR(92.5, y, 97, h - 4, const Radius.circular(2)), Paint()..color = Color.lerp(VColors.green, VColors.red, power)!);
    }
  }
}

// ---------------------------------------------------------------- hoops

class Hoops extends Skill {
  Hoops(super.r) {
    _spot();
  }
  @override
  double get ratio => 0.66;
  @override
  double get limit => 45;
  int run = 0, made = 0;
  double bx = 50;
  (Offset, Offset, double, bool)? shot;
  double _sink = -1;
  void _spot() => bx = 30 + r.nextDouble() * 40;
  double get hx => made < 6 ? 50 : 50 + math.sin(time * (made < 14 ? 1.1 : 1.8)) * 19;
  static const _hy = 44.0;
  Offset get _ball => Offset(bx, h - 15);

  @override
  void up(Offset p, Offset speed) {
    if (shot != null || speed.dy > -40) return;
    // Swipes are all sizes: what counts most is the direction.
    final f = (-speed.dy / 260).clamp(0.55, 1.5), vy = -(150 + 58 * f);
    // Straight at the hoop goes in: this long until it comes down to it.
    final up = h - 15 - _hy, t = -vy / 155 + math.sqrt(math.max(0, vy * vy / 155 - 2 * up) / 155);
    shot = (_ball, Offset((speed.dx / -speed.dy) * up / t, vy), time, false);
    sfxPlay('card_whoosh', volume: 0.35);
  }

  @override
  void tick(double dt) {
    hint = run >= 3 ? 'On fire: every basket counts 3' : 'Swipe up towards the hoop';
    left = run > 1 ? '$run in a row' : 'points';
    if (_sink > 0 && time > _sink) _sink = -1;
    final s = shot;
    if (s == null) return;
    var (o, v, t0, done) = s;
    final was = o;
    v += Offset(0, 155 * dt);
    o += v * dt;
    if (!done && v.dy > 0 && was.dy <= _hy && o.dy > _hy) {
      final d = (o.dx - hx).abs();
      if (d < 7.2) {
        final n = run >= 3 ? 3 : 2;
        score += n;
        made++;
        run++;
        done = true;
        v = Offset(0, 40);
        _sink = time + 0.35;
        pop(Offset(hx, _hy - 12), d < 2 ? 'Swish! +$n' : '+$n', VColors.gold);
        sfxPlay('coin', volume: 0.45);
      } else if (d < 13) {
        v = Offset((o.dx - hx).sign * 26, -46);
        o = Offset(o.dx, _hy);
        sfxPlay('hit_1', volume: 0.35);
      }
    }
    if (o.dy > h + 8 || time - t0 > 4 || o.dx < -12 || o.dx > 112) {
      if (!done) run = 0;
      shot = null;
      _spot();
      return;
    }
    shot = (o, v, t0, done);
  }

  void _orange(Canvas c, Offset o, double rad) {
    if (run >= 3) c.drawCircle(o, rad * 1.5, Paint()..shader = const RadialGradient(colors: [Color(0xCCFF8A1F), Color(0x00FF3B1F)]).createShader(Rect.fromCircle(center: o, radius: rad * 1.5)));
    ball(c, o, rad, const Color(0xFFE67A2E));
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = rad * 0.07
      ..color = const Color(0xFF3A1C0A);
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(time * 3);
    c.drawLine(Offset(-rad, 0), Offset(rad, 0), p);
    c.drawLine(Offset(0, -rad), Offset(0, rad), p);
    c.drawArc(Rect.fromCircle(center: Offset(-rad * 1.25, 0), radius: rad), -0.9, 1.8, false, p);
    c.drawArc(Rect.fromCircle(center: Offset(rad * 1.25, 0), radius: rad), math.pi - 0.9, 1.8, false, p);
    c.restore();
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, h, const [Color(0xFF28303F), Color(0xFF14181F)]);
    c.drawRect(Rect.fromLTWH(0, h - 42, 100, 42), Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: const [Color(0xFF9C6232), Color(0xFFC98847)]).createShader(Rect.fromLTWH(0, h - 42, 100, 42)));
    c.drawLine(Offset(0, h - 42), Offset(100, h - 42), Paint()
      ..strokeWidth = 0.8
      ..color = Colors.white54);
    final x = hx, sh = shot;
    c.drawRRect(RRect.fromLTRBR(x - 21, 9, x + 21, 40, const Radius.circular(2)), Paint()..color = const Color(0xFFEDF1F5));
    c.drawRRect(RRect.fromLTRBR(x - 21, 9, x + 21, 40, const Radius.circular(2)), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = const Color(0xFFD93B3B));
    c.drawRect(Rect.fromLTRB(x - 8, 22, x + 8, 36), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = const Color(0xFFD93B3B));
    final up = sh != null && sh.$2.dy < 0 || sh != null && sh.$1.dy < _hy - 2;
    void drawBall() {
      if (sh == null) return _orange(c, _ball, 9);
      final k = ((h - 15 - sh.$1.dy) / (h - 15 - _hy)).clamp(0.0, 1.0);
      _orange(c, sh.$1, 9 - 3.4 * k);
    }

    if (!up) drawBall();
    final net = Paint()
      ..strokeWidth = 0.45
      ..color = const Color(0xDDFFFFFF), swing = _sink > 0 ? math.sin(time * 40) * 1.2 : 0.0;
    for (var i = 0; i <= 6; i++) {
      final a = x - 7.5 + i * 2.5;
      c.drawLine(Offset(a, _hy), Offset(x + (a - x) * 0.55 + swing, _hy + 12), net);
      if (i < 6) c.drawLine(Offset(a, _hy), Offset(x + (a + 2.5 - x) * 0.78 + swing, _hy + 6), net);
    }
    c.drawLine(Offset(x - 8, _hy), Offset(x + 8, _hy), Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFFF6B2C));
    if (up) drawBall();
  }
}

// ---------------------------------------------------------------- cup pong

class Cups extends Skill {
  Cups(super.r) {
    _set();
    _say();
  }
  @override
  double get ratio => 0.66;
  int n = 0, clean = 0;
  final cups = <Offset>[];
  (Offset, double, Offset)? shot;

  /// On the table: x is across (0 to 100), y how far (0 near, 100 far).
  void _set() {
    cups.clear();
    for (var row = 0; row < 4; row++) {
      for (var i = 0; i <= row; i++) {
        cups.add(Offset(50 + (i * 2 - row) * 8.2, 62 + row * 11.0));
      }
    }
  }

  Offset at(Offset p) {
    final t = p.dy / 100, s = 1 / (1 + t * 0.95);
    return Offset(50 + (p.dx - 50) * s * 1.02, h * 0.9 - (1 - s) / (1 - 1 / 1.95) * h * 0.58);
  }

  double size(double y) => 1 / (1 + y / 100 * 0.95);
  void _say() {
    left = '${15 - n} left';
    hint = 'Drag back from the ball and let go to throw';
  }

  Offset? _from;
  Offset aim = Offset.zero;
  double get _hard => ((aim.distance - 3) / 30).clamp(0.0, 1.0);
  @override
  void down(Offset p) => _from = shot == null ? p : null;
  @override
  void move(Offset p) => aim = _from == null ? Offset.zero : _from! - p;
  @override
  void up(Offset p, Offset speed) {
    final a = aim, hard = _hard;
    _from = null;
    aim = Offset.zero;
    if (shot != null || over || a.dy > -3 || a.distance < 4) return;
    final dist = 30 + hard * 90, by = at(const Offset(50, -2)).dy, y = at(Offset(50, dist)).dy;
    shot = (Offset(50 + a.dx / -a.dy * (by - y) / (size(dist) * 1.02), dist), time, Offset(r.nextDouble() - 0.5, r.nextDouble() - 0.5));
    sfxPlay('card_whoosh', volume: 0.3);
  }

  @override
  void tick(double dt) {
    final s = shot;
    if (s == null || time - s.$2 < 0.75) return;
    final o = s.$1 + s.$3 * 1.6, hit = cups.where((x) => Offset((x.dx - o.dx) / 7.6, (x.dy - o.dy) / 6.2).distance < 1).firstOrNull;
    if (hit != null) {
      cups.remove(hit);
      clean++;
      final got = 10 + math.min<int>(20, (clean - 1) * 5);
      score += got;
      pop(at(hit) - const Offset(0, 9), '+$got', VColors.gold);
      sfxPlay('coin', volume: 0.45);
      if (cups.isEmpty) {
        score += 50;
        pop(const Offset(50, 40), 'All of them! +50', VColors.gold);
        sfxPlay('reveal_burst_5', volume: 0.4);
        _set();
      }
    } else {
      clean = 0;
      pop(at(o), 'Miss');
    }
    shot = null;
    n++;
    if (n == 15) over = true;
    _say();
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, h, const [Color(0xFF241B2E), Color(0xFF120D18)]);
    final a = at(const Offset(-2, -8)), b = at(const Offset(102, -8)), d = at(const Offset(102, 108)), e = at(const Offset(-2, 108)), t = Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo(d.dx, d.dy)
      ..lineTo(e.dx, e.dy)
      ..close();
    c.drawPath(t, Paint()..shader = LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: const [Color(0xFF2E8B6F), Color(0xFF1B5A48)]).createShader(Rect.fromPoints(e, b)));
    c.drawPath(t, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white70);
    c.drawLine(at(const Offset(50, -8)), at(const Offset(50, 108)), Paint()
      ..strokeWidth = 0.4
      ..color = Colors.white38);
    for (final x in [...cups]..sort((p, q) => q.dy.compareTo(p.dy))) {
      final o = at(x), z = size(x.dy) * 7.4;
      c.drawOval(Rect.fromCenter(center: o + Offset(0, z * 0.35), width: z * 1.9, height: z * 0.8), Paint()..color = const Color(0x55000000));
      c.drawPath(
          Path()
            ..moveTo(o.dx - z, o.dy - z * 1.5)
            ..lineTo(o.dx - z * 0.68, o.dy + z * 0.3)
            ..quadraticBezierTo(o.dx, o.dy + z * 0.62, o.dx + z * 0.68, o.dy + z * 0.3)
            ..lineTo(o.dx + z, o.dy - z * 1.5)
            ..close(),
          Paint()..shader = const LinearGradient(colors: [Color(0xFFFF6B6B), Color(0xFFD92B2B), Color(0xFF9C1A1A)]).createShader(Rect.fromCenter(center: o, width: z * 2, height: z * 2)));
      final lip = Rect.fromCenter(center: o - Offset(0, z * 1.5), width: z * 2, height: z * 0.72);
      c.drawOval(lip, Paint()..color = const Color(0xFF5A0F14));
      c.drawOval(lip, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = z * 0.14
        ..color = Colors.white);
    }
    if (shot case final s?) {
      final q = (time - s.$2) / 0.75, p = Offset.lerp(const Offset(50, -2), s.$1, q)!;
      ball(c, at(p) - Offset(0, math.sin(q * math.pi) * 34 + 6 * q), 4.4 * size(p.dy), const Color(0xFFFFF1D0), shadow: false);
      c.drawOval(Rect.fromCenter(center: at(p), width: 5, height: 2), Paint()..color = const Color(0x55000000));
    } else if (!over) {
      if (aim.dy < -3) _pullLine(c, at(const Offset(50, -2)), aim, _hard);
      ball(c, at(const Offset(50, -2)), 4.4, const Color(0xFFFFF1D0));
    }
  }
}

// ---------------------------------------------------------------- bounce

class Bounce extends Skill {
  Bounce(super.r) {
    final a = r.nextDouble() * 6.28;
    v = Offset(math.cos(a), math.sin(a)) * 34;
    hint = 'Drag around the ring to move your paddle';
    left = '';
  }
  @override
  double get ratio => 1;
  static const _mid = Offset(50, 50), rad = 43.0;
  Offset o = _mid, v = Offset.zero;
  double paddle = math.pi / 2, want = math.pi / 2;
  double get wide => math.max(0.3, 0.62 - score * 0.006);
  Offset? star;
  double _star = 3, _out = -1;
  @override
  void down(Offset p) => move(p);
  @override
  void move(Offset p) => want = (p - _mid).direction;
  @override
  bool key(LogicalKeyboardKey k) {
    if (k == LogicalKeyboardKey.arrowLeft) want = paddle + 0.5;
    if (k == LogicalKeyboardKey.arrowRight) want = paddle - 0.5;
    return k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight;
  }

  static double _turn(double a) => math.atan2(math.sin(a), math.cos(a));
  @override
  void tick(double dt) {
    paddle = _turn(paddle + _turn(want - paddle).clamp(-9 * dt, 9 * dt));
    o += v * dt;
    _star -= dt;
    if (_star < 0 && star == null) {
      final a = r.nextDouble() * 6.28, d = r.nextDouble() * 26;
      star = _mid + Offset(math.cos(a), math.sin(a)) * d;
    }
    if (star != null && (o - star!).distance < 6) {
      pop(star!, '+5', VColors.gold);
      score += 5;
      star = null;
      _star = 4 + r.nextDouble() * 4;
      sfxPlay('coin', volume: 0.45);
    }
    if (_out > 0) {
      if (time > _out) over = true;
      return;
    }
    final d = o - _mid;
    if (d.distance < rad - 3 || d.dx * v.dx + d.dy * v.dy < 0) return;
    final off = _turn(d.direction - paddle);
    if (off.abs() > wide + 0.05) {
      _out = time + 0.6;
      pop(_mid, 'Out!', VColors.red);
      sfxPlay('lose', volume: 0.5);
      return;
    }
    score++;
    // Where it hits the paddle turns it.
    final speed = math.min(118.0, 34 + score * 1.15), back = _mid - o, a = back.direction + off / wide * 0.75 + (r.nextDouble() - 0.5) * 0.16;
    v = Offset(math.cos(a), math.sin(a)) * speed;
    o = _mid + d / d.distance * (rad - 3.1);
    sfxPlay('reveal_tap', volume: 0.35);
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, 100, const [Color(0xFF10182B), Color(0xFF090D17)]);
    for (var i = 1; i < 5; i++) {
      c.drawCircle(_mid, rad * i / 5, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.25
        ..color = const Color(0x3355AAFF));
    }
    c.drawCircle(_mid, rad + 1.4, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = const Color(0x6655AAFF));
    final arc = Rect.fromCircle(center: _mid, radius: rad + 1.4);
    for (final (w, col) in const [(6.5, Color(0x3340E0C0)), (3.2, Color(0xFF40E0C0))]) {
      c.drawArc(arc, paddle - wide, wide * 2, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..color = col);
    }
    if (star case final s?) {
      final p = Path();
      for (var i = 0; i < 10; i++) {
        final a = time * 1.5 + i * math.pi / 5, q = s + Offset(math.cos(a), math.sin(a)) * (i.isEven ? 4.2 : 1.9);
        i == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
      }
      c.drawPath(p..close(), Paint()..color = VColors.gold);
    }
    for (var i = 1; i < 6; i++) {
      c.drawCircle(o - v * 0.018 * i.toDouble(), 2.8 - i * 0.4, Paint()..color = const Color(0xFFFF4655).withValues(alpha: 0.3 - i * 0.05));
    }
    ball(c, o, 3, const Color(0xFFFF4655), shadow: false);
  }
}

// ---------------------------------------------------------------- bubbles

class Bubbles extends Skill {
  Bubbles(super.r) {
    for (var y = 0; y < 6; y++) {
      for (var x = 0; x < _n(y); x++) {
        at[(x, y)] = r.nextInt(5);
      }
    }
    next = r.nextInt(5);
    _load();
    hint = 'Aim, and let go to shoot';
  }
  @override
  double get ratio => 0.7;
  @override
  double get limit => 120;
  static const w = 11, d = 100 / 11.5, _colors = [Color(0xFFFF4D5E), Color(0xFF3DA5FF), Color(0xFF3ED07F), Color(0xFFFFC93A), Color(0xFFB77BFF)];
  int shift = 0, shots = 0, cur = 0, next = 0;
  final Map<(int, int), int> at = {};
  Offset aim = const Offset(50, 40);
  (Offset, Offset, int)? fly;
  final List<(Offset, int, double)> falls = [];
  double _down = 0;
  int _n(int y) => (y + shift).isOdd ? w - 1 : w;
  Offset mid(int x, int y) => Offset((x + 0.5 + ((y + shift).isOdd ? 0.5 : 0)) * d + d * 0.25, (y + 0.5) * d * 0.87 + 2 - _down);
  Offset get gun => Offset(50, h - 9);
  void _load() {
    cur = next;
    final l = at.values.toSet().toList()..sort();
    next = l.isEmpty ? r.nextInt(5) : l[r.nextInt(l.length)];
    left = '${6 - shots % 6} until a new row';
  }

  Iterable<(int, int)> near(int x, int y) sync* {
    final o = (y + shift).isOdd ? 0 : -1;
    for (final (dx, dy) in [(-1, 0), (1, 0), (o, -1), (o + 1, -1), (o, 1), (o + 1, 1)]) {
      yield (x + dx, y + dy);
    }
  }

  @override
  void move(Offset p) => aim = p;
  @override
  void down(Offset p) => aim = p;
  @override
  void up(Offset p, Offset speed) {
    aim = p;
    if (fly != null || over) return;
    var v = p - gun;
    if (v.dy > -4) return;
    v = v / v.distance;
    fly = (gun, v * 190, cur);
    _load();
    sfxPlay('reveal_tap', volume: 0.3);
  }

  void _land(Offset o, int c) {
    // The free place closest to where it stopped.
    (int, int)? best;
    var top = double.infinity;
    for (var y = 0; y < 20; y++) {
      for (var x = 0; x < _n(y); x++) {
        if (at.containsKey((x, y)) || (y > 0 && !near(x, y).any(at.containsKey))) continue;
        final e = (mid(x, y) - o).distance;
        if (e < top) (best, top) = ((x, y), e);
      }
    }
    if (best == null) return;
    at[best] = c;
    final g = {best}, q = [best];
    while (q.isNotEmpty) {
      final a = q.removeLast();
      for (final b in near(a.$1, a.$2)) {
        if (at[b] == c && g.add(b)) q.add(b);
      }
    }
    if (g.length >= 3) {
      for (final b in g) {
        falls.add((mid(b.$1, b.$2), c, time));
        at.remove(b);
      }
      final held = <(int, int)>{for (var x = 0; x < _n(0); x++) if (at.containsKey((x, 0))) (x, 0)}, l = held.toList();
      while (l.isNotEmpty) {
        final a = l.removeLast();
        for (final b in near(a.$1, a.$2)) {
          if (at.containsKey(b) && held.add(b)) l.add(b);
        }
      }
      final loose = at.keys.where((b) => !held.contains(b)).toList();
      for (final b in loose) {
        falls.add((mid(b.$1, b.$2), at.remove(b)!, time));
      }
      final got = g.length * 10 + loose.length * 20;
      score += got;
      pop(mid(best.$1, best.$2), '+$got', loose.length > 2 ? VColors.gold : Colors.white);
      sfxPlay(loose.length > 2 ? 'reveal_burst_3' : 'coin', volume: 0.35);
      if (at.isEmpty) {
        score += 500;
        pop(const Offset(50, 40), 'All clear! +500', VColors.gold);
        shots = 5;
      }
    } else {
      sfxPlay('hit_1', volume: 0.2);
    }
    shots++;
    if (shots % 6 == 0) {
      final all = {for (final e in at.entries) (e.key.$1, e.key.$2 + 1): e.value};
      shift++;
      at
        ..clear()
        ..addAll(all);
      for (var x = 0; x < _n(0); x++) {
        at[(x, 0)] = r.nextInt(5);
      }
      _down = d * 0.87;
    }
    left = '${6 - shots % 6} until a new row';
    if (at.keys.any((k) => mid(k.$1, k.$2).dy + _down > h - 22)) over = true;
  }

  @override
  void tick(double dt) {
    _down = math.max(0, _down - dt * 30);
    falls.removeWhere((f) => time - f.$3 > 0.7);
    final f = fly;
    if (f == null) return;
    var (o, v, c) = f;
    for (var i = 0; i < 6; i++) {
      o += v * dt / 6;
      if (o.dx < d / 2 && v.dx < 0 || o.dx > 100 - d / 2 && v.dx > 0) v = Offset(-v.dx, v.dy);
      if (o.dy < d * 0.45 || at.keys.any((k) => (mid(k.$1, k.$2) - o).distance < d * 0.86)) {
        fly = null;
        _land(o, c);
        return;
      }
    }
    fly = (o, v, c);
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, h, const [Color(0xFF0E5C82), Color(0xFF0A2540)]);
    for (var i = 0; i < 12; i++) {
      final y = h - (time * (4 + i % 3 * 2) + i * 19) % h;
      c.drawCircle(Offset(6 + i * 8.0 + math.sin(time + i) * 2, y), 0.7 + i % 3 * 0.5, Paint()..color = const Color(0x22FFFFFF));
    }
    c.drawLine(Offset(0, h - 20), Offset(100, h - 20), Paint()
      ..strokeWidth = 0.4
      ..color = const Color(0x66FF4655));
    for (final e in at.entries) {
      ball(c, mid(e.key.$1, e.key.$2), d * 0.47, _colors[e.value], shadow: false);
    }
    for (final (o, k, t) in falls) {
      final a = (time - t) / 0.7;
      ball(c, o + Offset(math.sin(o.dx) * 6 * a, 60 * a * a), d * 0.47 * (1 - a * 0.5), _colors[k].withValues(alpha: 1 - a), shadow: false);
    }
    if (fly == null && !over) {
      // The way it goes, with its bounces.
      var o = gun, v = aim - gun;
      if (v.dy < -4) {
        v = v / v.distance;
        for (var i = 0; i < 34; i++) {
          o += v * 3.4;
          if (o.dx < d / 2 && v.dx < 0 || o.dx > 100 - d / 2 && v.dx > 0) v = Offset(-v.dx, v.dy);
          if (o.dy < 2 || at.keys.any((k) => (mid(k.$1, k.$2) - o).distance < d * 0.8)) break;
          c.drawCircle(o, 0.7, Paint()..color = Colors.white70);
        }
      }
    }
    c.drawCircle(gun, d * 0.72, Paint()..color = const Color(0x55000000));
    if (!over) ball(c, gun, d * 0.5, _colors[cur], shadow: false);
    ball(c, gun + const Offset(17, 2), d * 0.33, _colors[next], shadow: false);
    label(c, 'Next', gun + const Offset(28, 2), 4.2, Colors.white70);
    if (fly case final f?) ball(c, f.$1, d * 0.47, _colors[f.$3], shadow: false);
  }
}

// ---------------------------------------------------------------- plox

class Plox extends Skill {
  Plox(super.r) {
    next = (r.nextInt(5), r.nextInt(5));
    _deal();
    hint = 'Arrows, or the buttons';
  }
  @override
  double get ratio => 0.72;
  @override
  double get limit => 180;
  static const w = 6, ht = 12, _q = 11.0, _colors = [Color(0xFFFF4D5E), Color(0xFF3DA5FF), Color(0xFF3ED07F), Color(0xFFFFC93A), Color(0xFFB77BFF)];
  final List<int> at = List.filled(w * ht, -1);
  (int, int) cur = (0, 0), next = (0, 0);

  /// The first one's place, and where the second is: up, right, down, left.
  int x = 2, turn = 0, level = 0;
  double y = 0, _wait = 0;
  bool live = false, fast = false;
  int chain = 0;
  final List<(int, int, double)> gone = [];
  static const _d = [(0, -1), (1, 0), (0, 1), (-1, 0)];

  void _deal() {
    cur = next;
    next = (r.nextInt(5), r.nextInt(5));
    x = 2;
    y = 0;
    turn = 0;
    live = true;
    fast = false;
    chain = 0;
    if (at[2] >= 0) {
      live = false;
      over = true;
    }
  }

  bool _free(int cx, int cy) => cx >= 0 && cx < w && cy < ht && (cy < 0 || at[cy * w + cx] < 0);
  bool _fits(int nx, double ny, int t) {
    final a = ny.ceil();
    return _free(nx, a) && _free(nx + _d[t].$1, a + _d[t].$2);
  }

  void left_() => live && _fits(x - 1, y, turn) ? x-- : null;
  void right() => live && _fits(x + 1, y, turn) ? x++ : null;
  void spin() {
    if (!live) return;
    final t = (turn + 1) % 4;
    for (final k in const [0, -1, 1]) {
      if (_fits(x + k, y, t)) {
        x += k;
        turn = t;
        return;
      }
    }
    if (_fits(x, y - 1, t)) {
      y -= 1;
      turn = t;
    }
  }

  void drop() => fast = live;
  @override
  bool key(LogicalKeyboardKey k) {
    if (k == LogicalKeyboardKey.arrowLeft) {
      left_();
    } else if (k == LogicalKeyboardKey.arrowRight) {
      right();
    } else if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.space) {
      spin();
    } else if (k == LogicalKeyboardKey.arrowDown) {
      drop();
    } else {
      return false;
    }
    return true;
  }

  Offset? _from;
  bool _moved = false;
  @override
  void down(Offset p) {
    _from = p;
    _moved = false;
  }

  @override
  void move(Offset p) {
    final f = _from;
    if (f == null) return;
    if ((p.dx - f.dx).abs() > _q * 0.8) {
      p.dx > f.dx ? right() : left_();
      _from = Offset(p.dx, f.dy);
      _moved = true;
    } else if (p.dy - f.dy > _q * 2) {
      drop();
      _moved = true;
    }
  }

  @override
  void up(Offset p, Offset speed) {
    if (!_moved && _from != null) spin();
    _from = null;
  }

  @override
  void tick(double dt) {
    level = time ~/ 25;
    left = 'Speed ${level + 1}';
    gone.removeWhere((g) => time - g.$3 > 0.35);
    if (_wait > 0) {
      _wait -= dt;
      if (_wait <= 0) _settle();
      return;
    }
    if (!live) return;
    final by = dt * (fast ? 42 : 1.9 + level * 0.75), ny = y + by;
    if (_fits(x, ny, turn)) {
      y = ny;
      return;
    }
    final a = y.ceil();
    final (dx, dy) = _d[turn];
    // Each falls on its own from here.
    final two = [(x, a, cur.$1), (x + dx, a + dy, cur.$2)]..sort((p, q) => q.$2.compareTo(p.$2));
    for (final (cx, cy, col) in two) {
      var b = math.max(0, cy);
      if (at[b * w + cx] >= 0) {
        over = true;
        return;
      }
      while (b + 1 < ht && at[(b + 1) * w + cx] < 0) {
        b++;
      }
      at[b * w + cx] = col;
    }
    live = false;
    sfxPlay('hit_1', volume: 0.25);
    _settle();
  }

  void _settle() {
    for (var cx = 0; cx < w; cx++) {
      final l = [for (var cy = ht - 1; cy >= 0; cy--) if (at[cy * w + cx] >= 0) at[cy * w + cx]];
      for (var k = 0; k < ht; k++) {
        at[(ht - 1 - k) * w + cx] = k < l.length ? l[k] : -1;
      }
    }
    final seen = <int>{}, clear = <int>{};
    for (var i = 0; i < at.length; i++) {
      if (at[i] < 0 || seen.contains(i)) continue;
      final g = {i}, q = [i];
      while (q.isNotEmpty) {
        final a = q.removeLast();
        for (final b in [if (a % w > 0) a - 1, if (a % w < w - 1) a + 1, a - w, a + w]) {
          if (b >= 0 && b < at.length && at[b] == at[i] && g.add(b)) q.add(b);
        }
      }
      seen.addAll(g);
      if (g.length >= 4) clear.addAll(g);
    }
    if (clear.isEmpty) return _deal();
    chain++;
    final got = clear.length * 10 * const [1, 1, 4, 9, 16, 25, 36][math.min(6, chain)];
    score += got;
    pop(Offset(_ox + (clear.first % w + 0.5) * _q, _oy + (clear.first ~/ w) * _q), chain > 1 ? '$chain chain! +$got' : '+$got', chain > 1 ? VColors.gold : Colors.white);
    sfxPlay(chain > 1 ? 'reveal_burst_3' : 'coin', volume: 0.35);
    for (final i in clear) {
      gone.add((i, at[i], time));
      at[i] = -1;
    }
    _wait = 0.38;
  }

  static const _ox = 6.0, _oy = 3.5;
  void _blob(Canvas c, double cx, double cy, int k, {double z = 1, double a = 1}) {
    final o = Offset(_ox + (cx + 0.5) * _q, _oy + (cy + 0.5) * _q);
    ball(c, o, _q * 0.46 * z, _colors[k].withValues(alpha: a), shadow: false);
    if (a < 1) return;
    for (final s in const [-1, 1]) {
      c.drawCircle(o + Offset(s * 1.7, -0.5), 1.35, Paint()..color = Colors.white);
      c.drawCircle(o + Offset(s * 1.5, -0.2), 0.65, Paint()..color = const Color(0xFF14161B));
    }
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, h, const [Color(0xFF2B1F4D), Color(0xFF130D26)]);
    c.drawRRect(RRect.fromLTRBR(_ox - 1, _oy - 1, _ox + w * _q + 1, _oy + ht * _q + 1, const Radius.circular(2)), Paint()..color = const Color(0xCC0B0814));
    for (var i = 1; i < w; i++) {
      c.drawLine(Offset(_ox + i * _q, _oy), Offset(_ox + i * _q, _oy + ht * _q), Paint()
        ..strokeWidth = 0.15
        ..color = const Color(0x33FFFFFF));
    }
    // Blobs of a colour hold on to each other.
    for (var i = 0; i < at.length; i++) {
      if (at[i] < 0) continue;
      final o = Offset(_ox + (i % w + 0.5) * _q, _oy + (i ~/ w + 0.5) * _q), p = Paint()
        ..strokeWidth = _q * 0.55
        ..color = Color.lerp(_colors[at[i]], Colors.black, 0.25)!;
      if (i % w < w - 1 && at[i + 1] == at[i]) c.drawLine(o, o + const Offset(_q, 0), p);
      if (i + w < at.length && at[i + w] == at[i]) c.drawLine(o, o + const Offset(0, _q), p);
    }
    for (var i = 0; i < at.length; i++) {
      if (at[i] >= 0) _blob(c, (i % w).toDouble(), (i ~/ w).toDouble(), at[i]);
    }
    for (final (i, k, t) in gone) {
      final a = (time - t) / 0.35;
      _blob(c, (i % w).toDouble(), (i ~/ w).toDouble(), k, z: 1 + a * 0.5, a: math.max(0, 0.99 - a));
    }
    c.save();
    c.clipRect(Rect.fromLTRB(0, _oy - 1, 100, h));
    if (live) {
      final (dx, dy) = _d[turn];
      // Where it will land.
      for (final (px, k, under) in [(x, cur.$1, dy > 0), (x + dx, cur.$2, dy < 0)]) {
        var b = 0;
        while (b < ht && at[b * w + px] < 0) {
          b++;
        }
        c.drawCircle(Offset(_ox + (px + 0.5) * _q, _oy + (b - (under ? 1.5 : 0.5)) * _q), _q * 0.16, Paint()..color = _colors[k].withValues(alpha: 0.6));
      }
      _blob(c, x.toDouble(), y, cur.$1);
      _blob(c, x + dx.toDouble(), y + dy, cur.$2);
    }
    c.restore();
    label(c, 'Next', const Offset(86, 10), 6, Colors.white70);
    for (final (i, k) in [next.$2, next.$1].indexed) {
      ball(c, Offset(86, 21 + i * _q), _q * 0.46, _colors[k], shadow: false);
    }
  }
}

class _PloxKeys extends StatelessWidget {
  const _PloxKeys(this.g);
  final Plox g;
  @override
  Widget build(BuildContext context) {
    Widget b(IconData i, String tip, VoidCallback f) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Tooltip(
            message: tip,
            child: Material(
              color: VColors.raised,
              shape: cutShape(cut: 9, side: const BorderSide(color: VColors.lineHi)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTapDown: (_) {
                  HapticFeedback.selectionClick();
                  f();
                },
                onTap: () {},
                child: SizedBox(width: 68, height: 54, child: Icon(i, size: 28)),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [b(Icons.arrow_back, 'Left', g.left_), b(Icons.rotate_right, 'Turn', g.spin), b(Icons.arrow_downward, 'Drop', g.drop), b(Icons.arrow_forward, 'Right', g.right)]),
    );
  }
}

// ---------------------------------------------------------------- match it

class Pairs extends Skill {
  Pairs(super.r) {
    _lay();
    hint = 'Tap two free tiles that are the same';
  }
  @override
  double get ratio => 1.25;
  @override
  double get limit => 300 - _lost;
  double _lost = 0;

  /// Tiles: place in half tiles, layer, and picture.
  final List<(int, int, int, int)> tiles = [];
  int pick = -1, run = 0;
  double _last = -9, _hint = -1;
  (int, int)? show;
  static const _tw = 8.1, _th = 10.6;
  static const _icons = [Icons.star, Icons.favorite, Icons.bolt, Icons.eco, Icons.ac_unit, Icons.anchor, Icons.pets, Icons.diamond, Icons.local_fire_department, Icons.water_drop, Icons.nightlight_round, Icons.wb_sunny, Icons.music_note, Icons.key, Icons.cake, Icons.rocket_launch, Icons.sports_esports, Icons.umbrella, Icons.local_florist, Icons.icecream, Icons.emoji_events, Icons.extension, Icons.flight, Icons.camera_alt];
  static const _c = [Color(0xFFD9A400), Color(0xFFD92B4B), Color(0xFF7A4BD9), Color(0xFF2E9B4E), Color(0xFF2F8FD0), Color(0xFF1E4F8A), Color(0xFF8A5A32), Color(0xFF17A2B8)];

  static bool open((int, int, int, int) t, List<(int, int, int, int)> all) {
    var l = false, rr = false;
    for (final o in all) {
      if (identical(o, t) || o == t) continue;
      final dx = o.$1 - t.$1, dy = (o.$2 - t.$2).abs();
      if (o.$3 == t.$3 + 1 && dx.abs() < 2 && dy < 2) return false;
      if (o.$3 == t.$3 && dy < 2) {
        if (dx == -2) l = true;
        if (dx == 2) rr = true;
      }
    }
    return !l || !rr;
  }

  void _lay() {
    final spots = <(int, int, int)>[
      for (var y = 0; y < 6; y++) for (var x = (y == 0 || y == 5) ? 1 : 0; x < ((y == 0 || y == 5) ? 10 : 11); x++) (x * 2, y * 2, 0),
      for (var y = 1; y < 5; y++) for (var x = 2; x < 9; x++) (x * 2, y * 2, 1),
      for (var y = 0; y < 2; y++) for (var x = 0; x < 4; x++) (7 + x * 2, 4 + y * 2, 2),
      (10, 5, 3),
      (0 - 2, 5, 0),
    ];
    if (spots.length.isOdd) spots.removeLast();
    // Taken away in pairs first, so there is always a way.
    for (var go = 0; go < 200; go++) {
      final l = [for (final (x, y, z) in spots) (x, y, z, 0)], out = <(int, int, int, int)>[];
      var k = 0;
      while (l.isNotEmpty) {
        final f = [for (final t in l) if (open(t, l)) t];
        if (f.length < 2) break;
        f.shuffle(r);
        for (final t in f.take(2)) {
          l.remove(t);
          out.add((t.$1, t.$2, t.$3, k % 24));
        }
        k++;
      }
      if (l.isEmpty) {
        tiles.addAll(out..sort((a, b) => a.$3 != b.$3 ? a.$3.compareTo(b.$3) : a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1)));
        break;
      }
    }
    left = '${tiles.length} tiles left';
  }

  Offset _at((int, int, int, int) t) => Offset(9.2 + t.$1 * _tw / 2 - t.$3 * 1.1, 6 + t.$2 * _th / 2 - t.$3 * 1.3);
  List<int> get _free => [for (var i = 0; i < tiles.length; i++) if (open(tiles[i], tiles)) i];

  (int, int)? _pair() {
    final f = _free;
    for (var a = 0; a < f.length; a++) {
      for (var b = a + 1; b < f.length; b++) {
        if (tiles[f[a]].$4 == tiles[f[b]].$4) return (f[a], f[b]);
      }
    }
    return null;
  }

  @override
  void down(Offset p) {
    if (Rect.fromLTRB(84, h - 9, 99, h - 1).contains(p)) {
      show = _pair();
      _hint = time + 1.6;
      _lost += 10;
      return;
    }
    for (var i = tiles.length - 1; i >= 0; i--) {
      if (!(_at(tiles[i]) & const Size(_tw, _th)).contains(p)) continue;
      if (!open(tiles[i], tiles)) {
        hint = 'That one isn\'t free yet';
        return;
      }
      if (pick < 0 || pick == i) {
        pick = pick == i ? -1 : i;
      } else if (tiles[pick].$4 == tiles[i].$4) {
        run = time - _last < 4 ? run + 1 : 0;
        _last = time;
        final got = 10 + math.min<int>(20, run * 2), o = _at(tiles[i]);
        score += got;
        pop(o, '+$got', run > 2 ? VColors.gold : const Color(0xFF17191E));
        sfxPlay('coin', volume: 0.35);
        final a = tiles[pick], b = tiles[i];
        tiles
          ..remove(a)
          ..remove(b);
        pick = -1;
        show = null;
        left = '${tiles.length} tiles left';
        hint = 'Tap two free tiles that are the same';
        if (tiles.isEmpty) {
          score += 200 + (limit - time).round() * 2;
          pop(const Offset(50, 40), 'All gone!', VColors.gold);
          over = true;
        } else if (_pair() == null) {
          _mix();
        }
      } else {
        pick = i;
      }
      return;
    }
    pick = -1;
  }

  /// No pair is free: the pictures change places.
  void _mix() {
    for (var go = 0; go < 60; go++) {
      final k = [for (final t in tiles) t.$4]..shuffle(r);
      for (var i = 0; i < tiles.length; i++) {
        tiles[i] = (tiles[i].$1, tiles[i].$2, tiles[i].$3, k[i]);
      }
      if (_pair() != null) {
        pop(const Offset(50, 40), 'No pair was free: mixed', VColors.red);
        return;
      }
    }
    over = true;
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, h, const [Color(0xFF1E6B5A), Color(0xFF0E3A31)]);
    if (_hint > 0 && time > _hint) show = null;
    for (final (i, t) in tiles.indexed) {
      final o = _at(t), box = RRect.fromRectAndRadius(o & const Size(_tw - 0.3, _th - 0.3), const Radius.circular(1)), free = open(t, tiles), up = i == pick || show?.$1 == i || show?.$2 == i;
      c.drawRRect(box.shift(const Offset(1.1, 1.3)), Paint()..color = const Color(0xFF8A7448));
      c.drawRRect(box.shift(const Offset(0.5, 0.6)), Paint()..color = const Color(0xFFC9B27E));
      c.drawRRect(box, Paint()..color = up ? const Color(0xFFFFE07A) : free ? const Color(0xFFFFFAEC) : const Color(0xFFCFC6B0));
      c.drawRRect(box, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = up ? 0.6 : 0.2
        ..color = up ? VColors.red : const Color(0x88564A30));
      final ic = _icons[t.$4], tp = TextPainter(text: TextSpan(text: String.fromCharCode(ic.codePoint), style: TextStyle(fontFamily: ic.fontFamily, package: ic.fontPackage, fontSize: 5.6, color: _c[t.$4 % 8].withValues(alpha: free ? 1 : 0.6))), textDirection: TextDirection.ltr)..layout();
      tp.paint(c, o + Offset((_tw - 0.3 - tp.width) / 2, (_th - 0.3 - tp.height) / 2));
    }
    c.drawRRect(RRect.fromLTRBR(84, h - 9, 99, h - 1, const Radius.circular(2)), Paint()..color = const Color(0xAA0B1713));
    label(c, 'Hint', Offset(91.5, h - 5), 4.6, VColors.gold);
  }
}

// ---------------------------------------------------------------- wordbox

class Wordbox extends Skill {
  Wordbox(super.r, this.book) {
    const dice = ['aaeegn', 'abbjoo', 'achops', 'affkps', 'aoottw', 'cimotu', 'deilrx', 'delrvy', 'distty', 'eeghnw', 'eeinsu', 'ehrtvw', 'eiosst', 'elrtty', 'himnuq', 'hlnnrz'];
    final l = [...dice]..shuffle(r);
    at = [for (final d in l) d[r.nextInt(6)]];
    hint = 'Drag over the letters';
    left = '0 words';
  }
  final WordBook book;
  late final List<String> at;
  @override
  double get ratio => 0.86;
  @override
  double get limit => 120;
  final List<int> path = [];
  final List<(String, int)> found = [];
  (String, Color, double) _said = ('', Colors.white, -9);
  static const _q = 23.0, _ox = 4.0, _oy = 17.0;
  static const points = [0, 0, 0, 1, 2, 4, 7, 11, 16, 22, 30];
  String get word => path.map((i) => at[i] == 'q' ? 'qu' : at[i]).join();
  int _cell(Offset p, {double part = 0.42}) {
    for (var i = 0; i < 16; i++) {
      if ((p - Offset(_ox + (i % 4 + 0.5) * _q, _oy + (i ~/ 4 + 0.5) * _q)).distance < _q * part) return i;
    }
    return -1;
  }

  bool _on = false;
  @override
  void down(Offset p) {
    path.clear();
    _on = true;
    final i = _cell(p, part: 0.6);
    if (i >= 0) path.add(i);
  }

  @override
  void move(Offset p) {
    if (!_on) return;
    final i = _cell(p);
    if (i < 0) return;
    if (path.isEmpty) {
      path.add(i);
    } else if (path.length > 1 && i == path[path.length - 2]) {
      path.removeLast();
    } else if (!path.contains(i) && (i % 4 - path.last % 4).abs() < 2 && (i ~/ 4 - path.last ~/ 4).abs() < 2) {
      path.add(i);
      sfxPlay('reveal_tap', volume: 0.15);
    }
  }

  @override
  void up(Offset p, Offset speed) {
    _on = false;
    final w = word;
    path.clear();
    if (w.length < 3) return;
    if (found.any((f) => f.$1 == w)) {
      _said = ('Already found', Colors.white70, time);
    } else if (!book.has(w)) {
      _said = ('"$w" isn\'t a word here', VColors.red, time);
      sfxPlay('lose', volume: 0.25);
    } else {
      final n = points[math.min(10, w.length)];
      found.insert(0, (w, n));
      score += n;
      _said = ('${w.toUpperCase()} +$n', VColors.gold, time);
      left = '${found.length} word${found.length == 1 ? '' : 's'}';
      sfxPlay('coin', volume: 0.4);
    }
  }

  @override
  void paint(Canvas c) {
    _fill(c, 100, h, const [Color(0xFF1D2C4A), Color(0xFF0E1526)]);
    final w = path.isNotEmpty ? word.toUpperCase() : time - _said.$3 < 1.6 ? _said.$1 : '';
    label(c, w, const Offset(50, 8.5), 9, path.isNotEmpty ? Colors.white : _said.$2);
    Offset mid(int i) => Offset(_ox + (i % 4 + 0.5) * _q, _oy + (i ~/ 4 + 0.5) * _q);
    for (var i = 0; i < 16; i++) {
      final on = path.contains(i), b = RRect.fromRectAndRadius(Rect.fromCenter(center: mid(i), width: _q * 0.88, height: _q * 0.88), const Radius.circular(4));
      c.drawRRect(b.shift(const Offset(0, 1.2)), Paint()..color = const Color(0x88000000));
      c.drawRRect(b, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: on ? const [Color(0xFFFFE28A), Color(0xFFE6A93A)] : const [Color(0xFFFBF3E0), Color(0xFFD8C7A0)]).createShader(b.outerRect));
      label(c, at[i] == 'q' ? 'Qu' : at[i].toUpperCase(), mid(i), 14, const Color(0xFF1C2230));
      label(c, '${letterWorth(at[i])}', mid(i) + const Offset(7.4, 7), 3.4, const Color(0xFF6B5A38));
    }
    for (var i = 1; i < path.length; i++) {
      c.drawLine(mid(path[i - 1]), mid(path[i]), Paint()
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xAAFF4655));
    }
  }
}
