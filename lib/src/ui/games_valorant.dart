// VALOWISH 46.0: the VALORANT puzzles of the day: a scrambled agent, a slice of a
// map, a close-up of a skin and an agent made of dots; and every agent ranked by
// you, next to what everyone thinks.
import 'dart:math' as math;
import 'dart:typed_data' show ByteData;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../data/catalog.dart';
import '../data/discover_data.dart';
import '../data/json_util.dart';
import '../data/minigames.dart';
import '../data/multiplayer.dart' show mpLive;
import 'card_shop.dart' show pageMax, pagePad;
import 'game_stage.dart' show FaceTile;
import 'minigames_screen.dart' show collectionOf;
import 'net_image.dart';
import 'pack_rip.dart' show sfxPlay;
import 'premium_tabs.dart';
import 'puzzle_page.dart';
import 'theme.dart';
import 'widgets.dart';

List<AgentInfo> playableAgents() => DiscoverData.instance.agents.where((a) => a.icon.isNotEmpty).toList()..sort((a, b) => a.name.compareTo(b.name));

/// Every agent's face to pick from, with a search.
class FacePicker extends StatefulWidget {
  const FacePicker({super.key, required this.agents, required this.used, required this.onPick});
  final List<AgentInfo> agents;
  final Set<String> used;
  final ValueChanged<AgentInfo>? onPick;
  @override
  State<FacePicker> createState() => _FacePickerState();
}

class _FacePickerState extends State<FacePicker> {
  final q = TextEditingController();
  @override
  void dispose() {
    q.dispose();
    super.dispose();
  }

  void _pick(AgentInfo a) {
    if (widget.onPick == null || widget.used.contains(a.id)) return;
    setState(q.clear);
    widget.onPick!(a);
  }

  @override
  Widget build(BuildContext context) {
    final t = q.text.trim().toLowerCase(), l = [...widget.agents.where((a) => a.name.toLowerCase().contains(t))]..sort((a, b) => a.name.compareTo(b.name));
    return Column(children: [
      TextField(
        controller: q,
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Type an agent', isDense: true),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => l.length == 1 ? _pick(l.first) : null,
      ),
      const SizedBox(height: 10),
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          final n = (box.maxWidth / 78).floor().clamp(4, 9);
          return GridView.count(
            crossAxisCount: n,
            mainAxisSpacing: 7,
            crossAxisSpacing: 7,
            childAspectRatio: 0.8,
            children: [for (final a in l) FaceTile(a.icon, a.name, mark: widget.used.contains(a.id) ? false : null, onTap: widget.onPick == null ? null : () => _pick(a))],
          );
        }),
      ),
    ]);
  }
}

/// A picture to recognise: a few tries, more of it after each miss.
class GuessPicture<T> extends StatelessWidget {
  const GuessPicture({super.key, required this.picture, required this.picker, required this.tries, required this.used, this.note = ''});
  final Widget picture, picker;
  final int tries, used;
  final String note;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final pic = Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < tries; i++) Container(width: 30, height: 7, margin: const EdgeInsets.all(3), transform: Matrix4.skewX(-0.35), color: i < used ? VColors.red : VColors.lineHi),
          ]),
          SizedBox(height: 26, child: Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14.5, color: VColors.amber, weight: FontWeight.w700))),
          Expanded(child: Center(child: picture)),
        ]);
        return box.maxWidth >= 860
            ? Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1240), child: Padding(padding: const EdgeInsets.fromLTRB(24, 4, 24, 20), child: Row(children: [Expanded(flex: 6, child: pic), const SizedBox(width: 24), Expanded(flex: 5, child: picker)]))))
            : Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: Column(children: [Expanded(flex: 11, child: pic), const SizedBox(height: 10), Expanded(flex: 9, child: picker)]));
      });
}

String _marks(int misses, int tries, bool won) => '${'🟥' * misses}${won ? '🟩' : ''}${'⬛' * math.max(0, tries - misses - (won ? 1 : 0))}';

// ---------------------------------------------------------------- pixels

/// A picture's pixels, for the games that take it apart.
class Pixels {
  Pixels(this.image, this.bytes);
  final ui.Image image;
  final ByteData bytes;
  Color at(int x, int y) {
    final i = (y * image.width + x) * 4;
    return Color.fromARGB(bytes.getUint8(i + 3), bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
  }

  int alpha(int x, int y) => bytes.getUint8((y * image.width + x) * 4 + 3);

  static Future<Pixels?> of(String url, {int width = 512}) async {
    try {
      final d = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 25));
      final codec = await ui.instantiateImageCodec(d.bodyBytes, targetWidth: width), im = (await codec.getNextFrame()).image;
      final b = await im.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      return b == null ? null : Pixels(im, b);
    } catch (e) {
      debugPrint('Pixels: $e');
      return null;
    }
  }
}

// ---------------------------------------------------------------- scrambled agent

class ScrambledAgent extends StatefulWidget {
  const ScrambledAgent(this.run, this.agents, {super.key});
  final PuzzleRun run;
  final List<AgentInfo> agents;
  @override
  State<ScrambledAgent> createState() => _ScrambledAgentState();
}

class _ScrambledAgentState extends State<ScrambledAgent> {
  static const tries = 4, grid = 7;
  PuzzleRun get run => widget.run;
  late final List<AgentInfo> ags = widget.agents.where((a) => a.portrait.isNotEmpty).toList();
  late final AgentInfo secret = ags[run.pick(ags.length)];
  late final List<String> misses = [for (final x in (run.saved?['g'] as List? ?? const [])) '$x'];
  Pixels? px;
  Rect crop = Rect.zero;

  /// Which piece lies at each place, and the order they go home in.
  late final List<int> mix, home;

  @override
  void initState() {
    super.initState();
    final r = math.Random(secret.name.length * 31 + run.day);
    mix = List.generate(grid * grid, (i) => i)..shuffle(r);
    home = List.generate(grid * grid, (i) => i)..shuffle(r);
    Pixels.of(secret.portrait).then((x) {
      if (!mounted || x == null) return;
      setState(() {
        px = x;
        // Only the top half of the agent, without empty edges.
        final w = x.image.width, h = x.image.height;
        var l = w, r = 0, t = h;
        for (var y = 0; y < h; y += 4) {
          for (var c = 0; c < w; c += 4) {
            if (x.alpha(c, y) < 60) continue;
            l = math.min(l, c);
            r = math.max(r, c);
            t = math.min(t, y);
          }
        }
        final s = math.min((r - l).toDouble(), (h - t).toDouble()) * 0.85, mid = (l + r) / 2;
        crop = Rect.fromLTWH((mid - s / 2).clamp(0, math.max(0.0, w - s)), t.toDouble(), s, s);
      });
    });
  }

  void _guess(AgentInfo a) {
    if (run.over) return;
    final won = a.id == secret.id;
    if (!won) {
      setState(() => misses.add(a.id));
      sfxPlay('lose', volume: 0.4);
    } else {
      sfxPlay('hit_3');
    }
    run.keep({'g': misses});
    if (won || misses.length >= tries) {
      setState(() {});
      run.finish(score: won ? 100 - misses.length * 20 : 0, won: won, answer: 'It was ${secret.name}', share: _marks(misses.length, tries, won));
      setState(() {});
    }
    mpLive('decode', won ? 100 - misses.length * 20 : 0);
  }

  @override
  Widget build(BuildContext context) {
    final fixed = run.over ? grid * grid : misses.length * 11, now = [...mix];
    for (final i in home.take(fixed)) {
      final at = now.indexOf(i), had = now[i];
      now[i] = i;
      now[at] = had;
    }
    return GuessPicture(
      tries: tries,
      used: misses.length,
      note: run.over ? 'It was ${secret.name}' : misses.isEmpty ? '' : 'More pieces went home',
      picture: px == null
          ? const CircularProgressIndicator(strokeWidth: 3)
          : AspectRatio(
              aspectRatio: 1,
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: ShapeDecoration(shape: cutShape(cut: 18, side: BorderSide(color: run.color, width: 1.5)), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(run.color.withValues(alpha: 0.4), VColors.panel), VColors.panel])),
                child: CustomPaint(painter: _Pieces(px!.image, crop, now, grid)),
              ),
            ),
      picker: FacePicker(agents: ags, used: misses.toSet(), onPick: run.over ? null : _guess),
    );
  }
}

class _Pieces extends CustomPainter {
  _Pieces(this.im, this.crop, this.at, this.n);
  final ui.Image im;
  final Rect crop;
  final List<int> at;
  final int n;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / n, k = crop.width / n, p = Paint()..filterQuality = FilterQuality.high;
    for (var i = 0; i < n * n; i++) {
      final j = at[i], home = i == j;
      canvas.drawImageRect(im, Rect.fromLTWH(crop.left + j % n * k, crop.top + j ~/ n * k, k, k), Rect.fromLTWH(i % n * s, i ~/ n * s, s + 0.4, s + 0.4), p);
      if (!home) canvas.drawRect(Rect.fromLTWH(i % n * s, i ~/ n * s, s, s), Paint()..color = const Color(0x33000000)..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(_Pieces old) => true;
}

// ---------------------------------------------------------------- a slice of a map

class MapSlice extends StatefulWidget {
  const MapSlice(this.run, this.maps, {super.key});
  final PuzzleRun run;
  final List<MapInfo> maps;
  @override
  State<MapSlice> createState() => _MapSliceState();
}

class _MapSliceState extends State<MapSlice> {
  static const tries = 3;
  PuzzleRun get run => widget.run;
  late final MapInfo secret = widget.maps[run.pick(widget.maps.length)];
  late final math.Random _r = math.Random(run.daily ? run.day * 17 + 3 : run.rng.nextInt(1 << 30));
  late final Alignment spot = Alignment(_r.nextDouble() * 1.6 - 0.8, _r.nextDouble() * 1.2 - 0.6);
  late final List<String> misses = [for (final x in (run.saved?['g'] as List? ?? const [])) '$x'];

  void _guess(MapInfo m) {
    if (run.over) return;
    final won = m.id == secret.id;
    sfxPlay(won ? 'hit_3' : 'lose', volume: won ? 0.8 : 0.4);
    setState(() => won ? null : misses.add(m.id));
    run.keep({'g': misses});
    mpLive('mapslice', won ? 100 - misses.length * 25 : 0);
    if (won || misses.length >= tries) setState(() => run.finish(score: won ? 100 - misses.length * 25 : 0, won: won, answer: 'It was ${secret.name}', share: _marks(misses.length, tries, won)));
  }

  @override
  Widget build(BuildContext context) => GuessPicture(
        tries: tries,
        used: misses.length,
        note: run.over ? 'It was ${secret.name}' : misses.isEmpty ? '' : 'A bit more of it',
        picture: AspectRatio(
          aspectRatio: 16 / 10,
          child: Container(
            clipBehavior: Clip.antiAlias,
            foregroundDecoration: ShapeDecoration(shape: cutShape(cut: 18, side: BorderSide(color: run.color, width: 1.5))),
            decoration: ShapeDecoration(shape: cutShape(cut: 18), color: VColors.panel),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: run.over ? 1 : const [6.5, 4.2, 2.6, 1.0][misses.length]),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeInOutCubic,
              builder: (context, z, child) => Transform.scale(scale: z, alignment: spot, child: child),
              child: webImage(secret.splash, fit: BoxFit.cover, filterQuality: FilterQuality.high),
            ),
          ),
        ),
        picker: SingleChildScrollView(
          child: Wrap(spacing: 9, runSpacing: 9, children: [
            for (final m in [...widget.maps]..sort((a, b) => a.name.compareTo(b.name)))
              PremiumChip(
                label: Text(m.name, style: VText.d(19, weight: FontWeight.w800, color: misses.contains(m.id) ? VColors.dim : VColors.text)),
                selected: run.over && m.id == secret.id,
                selectedColor: VColors.green,
                onSelected: misses.contains(m.id) || run.over ? null : (_) => _guess(m),
              ),
          ]),
        ),
      );
}

// ---------------------------------------------------------------- a close-up of a skin

class SkinCloseUp extends StatefulWidget {
  const SkinCloseUp(this.run, this.skins, {super.key});
  final PuzzleRun run;
  final List<Item> skins;
  @override
  State<SkinCloseUp> createState() => _SkinCloseUpState();
}

class _SkinCloseUpState extends State<SkinCloseUp> {
  static const tries = 4;
  PuzzleRun get run => widget.run;
  late final Item secret = widget.skins[run.pick(widget.skins.length)];
  late final List<String> misses = [for (final x in (run.saved?['g'] as List? ?? const [])) '$x'];
  late final Map<String, Item> byId = {for (final x in widget.skins) x.id: x};
  final q = TextEditingController();
  Pixels? px;
  Offset spot = const Offset(0.5, 0.5);

  @override
  void initState() {
    super.initState();
    Pixels.of(secret.icon, width: 512).then((x) {
      if (!mounted || x == null) return;
      // A place on the gun itself, never the empty space around it.
      final r = math.Random(run.daily ? run.day * 29 + 7 : secret.id.hashCode), w = x.image.width, h = x.image.height;
      var at = const Offset(0.5, 0.5);
      for (var t = 0; t < 200; t++) {
        final a = 0.2 + r.nextDouble() * 0.6, b = 0.25 + r.nextDouble() * 0.5;
        if ([for (final (dx, dy) in const [(0.0, 0.0), (0.03, 0.0), (-0.03, 0.0), (0.0, 0.05), (0.0, -0.05)]) x.alpha(((a + dx) * w).round().clamp(0, w - 1), ((b + dy) * h).round().clamp(0, h - 1))].every((v) => v > 200)) {
          at = Offset(a, b);
          break;
        }
      }
      setState(() {
        px = x;
        spot = at;
      });
    });
  }

  @override
  void dispose() {
    q.dispose();
    super.dispose();
  }

  void _guess(Item it) {
    if (run.over) return;
    final won = it.id == secret.id;
    sfxPlay(won ? 'hit_3' : 'lose', volume: won ? 0.8 : 0.4);
    setState(() {
      q.clear();
      if (!won) misses.add(it.id);
    });
    run.keep({'g': misses});
    mpLive('closeup', won ? 100 - misses.length * 20 : 0);
    if (won || misses.length >= tries) setState(() => run.finish(score: won ? 100 - misses.length * 20 : 0, won: won, answer: 'It was the ${secret.name}', share: _marks(misses.length, tries, won)));
  }

  @override
  Widget build(BuildContext context) {
    final t = q.text.trim().toLowerCase();
    // After the first miss only skins of the right weapon are left.
    final pool = misses.isEmpty ? widget.skins : widget.skins.where((x) => x.weapon == secret.weapon);
    final l = pool.where((x) => t.isNotEmpty || misses.isNotEmpty).where((x) => x.name.toLowerCase().contains(t) && !misses.contains(x.id)).take(60).toList();
    final note = run.over ? 'It was the ${secret.name}' : switch (misses.length) { 0 => '', 1 => 'It is a ${secret.weapon}', 2 => 'A ${secret.weapon}, ${secret.edition} Edition', _ => 'The name starts with "${collectionOf(secret).split(' ').first}"' };
    return GuessPicture(
      tries: tries,
      used: misses.length,
      note: note,
      picture: px == null
          ? const CircularProgressIndicator(strokeWidth: 3)
          : AspectRatio(
              aspectRatio: 16 / 10,
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: ShapeDecoration(shape: cutShape(cut: 18, side: BorderSide(color: run.color, width: 1.5)), gradient: RadialGradient(radius: 0.9, colors: [Color.alphaBlend(run.color.withValues(alpha: 0.3), VColors.raised), VColors.panel])),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: run.over ? 1 : const [9.0, 6.0, 3.8, 2.3, 1.0][misses.length]),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeInOutCubic,
                  builder: (context, z, _) => CustomPaint(painter: _Zoom(px!.image, spot, z)),
                ),
              ),
            ),
      picker: Column(children: [
        TextField(controller: q, enabled: !run.over, decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: misses.isEmpty ? 'Type a skin' : 'Which ${secret.weapon} skin?', isDense: true), onChanged: (_) => setState(() {}), onSubmitted: (_) => l.length == 1 ? _guess(l.first) : null),
        const SizedBox(height: 8),
        Expanded(
          child: l.isEmpty
              ? Center(child: Text(t.isEmpty ? 'Type a collection or a weapon' : 'No skin with that name', style: VText.b(14.5, color: VColors.muted)))
              : ListView.builder(
                  itemCount: l.length,
                  itemExtent: 58,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: VColors.panel,
                      shape: cutShape(cut: 7, side: const BorderSide(color: VColors.line)),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(onTap: () => _guess(l[i]), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Align(alignment: Alignment.centerLeft, child: Text(l[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15.5, weight: FontWeight.w600))))),
                    ),
                  ),
                ),
        ),
      ]),
    );
  }
}

class _Zoom extends CustomPainter {
  _Zoom(this.im, this.spot, this.z);
  final ui.Image im;
  final Offset spot;
  final double z;
  @override
  void paint(Canvas canvas, Size size) {
    final fit = math.min(size.width * 0.92 / im.width, size.height * 0.8 / im.height), s = fit * z, w = im.width * s, h = im.height * s;
    // From the spot in the middle to the whole gun in the middle.
    final k = ((z - 1) / 1.3).clamp(0.0, 1.0), cx = ui.lerpDouble(0.5, spot.dx, k)!, cy = ui.lerpDouble(0.5, spot.dy, k)!;
    canvas.drawImageRect(im, Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()), Rect.fromLTWH(size.width / 2 - w * cx, size.height / 2 - h * cy, w, h), Paint()..filterQuality = FilterQuality.high);
  }

  @override
  bool shouldRepaint(_Zoom old) => old.z != z || old.im != im;
}

// ---------------------------------------------------------------- an agent of dots

class DotAgent extends StatefulWidget {
  const DotAgent(this.run, this.agents, {super.key});
  final PuzzleRun run;
  final List<AgentInfo> agents;
  @override
  State<DotAgent> createState() => _DotAgentState();
}

class _DotAgentState extends State<DotAgent> with SingleTickerProviderStateMixin {
  static const tries = 5, _dots = [130, 300, 620, 1200, 2200];
  PuzzleRun get run => widget.run;
  late final List<AgentInfo> ags = widget.agents.where((a) => a.portrait.isNotEmpty).toList();
  late final AgentInfo secret = ags[run.pick(ags.length)];
  late final List<String> misses = [for (final x in (run.saved?['g'] as List? ?? const [])) '$x'];

  /// Each dot: x and y from -1 to 1, how deep it lies, and its colour.
  List<(double, double, double, Color)> dots = const [];
  double angle = 0, held = 0;
  late final Ticker _tick = createTicker((t) {
    setState(() => angle = t.inMilliseconds / 2600 + held);
  });

  @override
  void initState() {
    super.initState();
    _tick.start();
    Pixels.of(secret.portrait, width: 360).then((x) {
      if (!mounted || x == null) return;
      final r = math.Random(run.daily ? run.day : secret.name.hashCode), w = x.image.width, h = x.image.height, out = <(double, double, double, Color)>[];
      // How far the agent reaches on each row, to make it round.
      final left = List.filled(h, w), right = List.filled(h, 0);
      var top = h, foot = 0;
      for (var y = 0; y < h; y++) {
        for (var c = 0; c < w; c += 2) {
          if (x.alpha(c, y) < 120) continue;
          left[y] = math.min(left[y], c);
          right[y] = math.max(right[y], c);
          top = math.min(top, y);
          foot = math.max(foot, y);
        }
      }
      final mid = [for (var y = top; y < foot; y++) if (right[y] > left[y]) (left[y] + right[y]) / 2].fold(0.0, (a, b) => a + b) / math.max(1, foot - top), k = (foot - top) / 2;
      for (var t = 0; t < 60000 && out.length < _dots.last; t++) {
        final c = r.nextInt(w), y = top + r.nextInt(math.max(1, foot - top));
        if (x.alpha(c, y) < 120) continue;
        final half = math.max(1, (right[y] - left[y]) / 2), e = ((c - (left[y] + right[y]) / 2) / half).clamp(-1.0, 1.0);
        out.add(((c - mid) / k, (y - top - k) / k, math.sqrt(1 - e * e) * half / k * 0.45 * (r.nextBool() ? 1 : -1), x.at(c, y)));
      }
      setState(() => dots = out);
    });
  }

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  void _guess(AgentInfo a) {
    if (run.over) return;
    final won = a.id == secret.id;
    sfxPlay(won ? 'hit_3' : 'lose', volume: won ? 0.8 : 0.4);
    setState(() => won ? null : misses.add(a.id));
    run.keep({'g': misses});
    mpLive('dots', won ? 100 - misses.length * 18 : 0);
    if (won || misses.length >= tries) setState(() => run.finish(score: won ? 100 - misses.length * 18 : 0, won: won, answer: 'It was ${secret.name}', share: _marks(misses.length, tries, won)));
  }

  @override
  Widget build(BuildContext context) => GuessPicture(
        tries: tries,
        used: misses.length,
        note: run.over ? 'It was ${secret.name}' : misses.isEmpty ? 'Drag to turn it' : 'More dots',
        picture: dots.isEmpty
            ? const CircularProgressIndicator(strokeWidth: 3)
            : GestureDetector(
                onHorizontalDragUpdate: (d) => held += d.delta.dx / 90,
                child: RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _DotPainter(dots, run.over ? _dots.last : _dots[misses.length], run.over ? 0 : angle, run.color, run.over))),
              ),
        picker: FacePicker(agents: ags, used: misses.toSet(), onPick: run.over ? null : _guess),
      );
}

class _DotPainter extends CustomPainter {
  _DotPainter(this.dots, this.n, this.a, this.color, this.own);
  final List<(double, double, double, Color)> dots;
  final int n;
  final double a;
  final Color color;
  final bool own;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), k = math.min(size.height / 2.1, size.width / 1.7), s = math.sin(a), q = math.cos(a), p = Paint();
    for (final (x, y, z, col) in dots.take(n)) {
      final rx = x * q + z * s, rz = z * q - x * s, near = 1 / (1.9 - rz * 0.8);
      p.color = own ? col : Color.lerp(color, Colors.white, 0.35)!.withValues(alpha: (0.35 + near * 0.6).clamp(0.2, 1.0));
      canvas.drawCircle(c + Offset(rx * k * near * 1.9, y * k), (n > 900 ? 1.9 : 2.7) * near * 1.9, p);
    }
  }

  @override
  bool shouldRepaint(_DotPainter old) => true;
}

// ---------------------------------------------------------------- every agent ranked

class AgentRanking extends StatefulWidget {
  const AgentRanking({super.key});
  @override
  State<AgentRanking> createState() => _AgentRankingState();
}

class _AgentRankingState extends State<AgentRanking> {
  /// Everyone's average of each agent, and how many players it is from.
  Map<String, double> all = {};
  int people = 0;
  String tab = 'mine';
  bool loading = true, saving = false;

  static const _bands = [(6, 'S', VColor(0xFFFF4655)), (2, 'A', VColor(0xFFF2B33D)), (-2, 'B', VColor(0xFF3FD18B)), (-6, 'C', VColor(0xFF4FB8E8)), (-99, 'D', VColor(0xFF84909A))];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = asMap(await Supabase.instance.client.rpc('vw_agent_tiers'));
      if (!mounted) return;
      setState(() {
        people = (r['n'] as num?)?.toInt() ?? 0;
        all = {for (final e in asMap(r['avg']).entries) e.key: (e.value as num).toDouble()};
      });
    } catch (e) {
      debugPrint('agent tiers: $e');
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _share(Map<String, dynamic> mine) async {
    setState(() => saving = true);
    try {
      await Supabase.instance.client.rpc('vw_agent_tiers_save', params: {'v': mine});
      await _load();
      if (mounted) toast(context, 'Your ranking counts in everyone\'s average now');
    } catch (_) {
      if (mounted) toast(context, 'Your ranking is saved here. It couldn\'t be shared right now.');
    }
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        DiscoverData.instance.ensureAgents();
        final st = MiniStats(s.data), mine = st.part('agentTiers'), ags = playableAgents(), on = s.cloud.user != null;
        final v = tab == 'mine' ? {for (final e in mine.entries) if (e.value is num) e.key: (e.value as num).toDouble()} : all;
        void set(String id, double x) => st.putPart('agentTiers', {...mine, id: x.round()});
        final wide = MediaQuery.sizeOf(context).width >= 900;
        return Scaffold(
          appBar: AppBar(title: const Text('Agent Ranking')),
          body: ListView(padding: pagePad(context, top: 8), children: [
            PremiumTabs(const [PTab('mine', 'My ranking', Icons.person), PTab('all', 'Everyone', Icons.groups)], value: tab, onChanged: (t) => setState(() => tab = t)),
            const SizedBox(height: 14),
            if (tab == 'all')
              Text(loading ? 'Getting everyone\'s ranking' : people == 0 ? 'Nobody has shared a ranking yet. Yours can be the first.' : 'The average of $people ${people == 1 ? 'player' : 'players'}', style: VText.b(15, color: VColors.muted)),
            for (final (from, name, c) in _bands)
              if ([for (final a in ags) if (v[a.id] case final x? when x >= from && !_bands.takeWhile((b) => b.$1 != from).any((b) => x >= b.$1)) a] case final l when l.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  clipBehavior: Clip.antiAlias,
                  decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(side: BorderSide(color: c.withValues(alpha: 0.6)))),
                  child: IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Container(width: 62, color: c, alignment: Alignment.center, child: Text(name, style: VText.d(38, weight: FontWeight.w900, color: Colors.black))),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Wrap(spacing: 7, runSpacing: 7, children: [
                            for (final a in l..sort((x, y) => v[y.id]!.compareTo(v[x.id]!)))
                              SizedBox(width: 66, height: 84, child: FaceTile(a.icon, '${v[a.id]! > 0 ? '+' : ''}${v[a.id]!.toStringAsFixed(tab == 'all' ? 1 : 0)}')),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                ),
            if (tab == 'mine') ...[
              const SizedBox(height: 18),
              Row(children: [
                Expanded(child: Text('Move each agent from -10 to +10', style: VText.d(22, weight: FontWeight.w900))),
                FilledButton.icon(onPressed: !on || saving || mine.length < 5 ? null : () => _share(mine), icon: const Icon(Icons.publish, size: 18), label: Text(on ? 'Share mine' : 'Log in to share')),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 10, runSpacing: 8, children: [
                for (final a in ags)
                  SizedBox(
                    width: wide ? (MediaQuery.sizeOf(context).width.clamp(0, pageMax(context)) - 70) / 2 : double.infinity,
                    child: Row(children: [
                      SizedBox(width: 46, height: 46, child: webImage(a.icon)),
                      const SizedBox(width: 8),
                      SizedBox(width: 88, child: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w700))),
                      Expanded(child: Slider(min: -10, max: 10, divisions: 20, value: ((mine[a.id] as num?) ?? 0).toDouble(), onChanged: (x) => set(a.id, x))),
                      SizedBox(width: 38, child: Text(mine[a.id] == null ? '' : '${(mine[a.id] as num) > 0 ? '+' : ''}${mine[a.id]}', textAlign: TextAlign.right, style: VText.d(21, weight: FontWeight.w900, color: ((mine[a.id] as num?) ?? 0) > 0 ? VColors.green : ((mine[a.id] as num?) ?? 0) < 0 ? VColors.red : VColors.muted))),
                    ]),
                  ),
              ]),
            ],
          ]),
        );
      });
}
