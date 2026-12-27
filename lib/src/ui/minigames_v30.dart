// VALOWISH 30.0: premium Agents, Maps, Skins, Weapons and Ranks minigames:
// VALORANT sound slots, the game header, the run result, sharper skins and
// the headshot marker.

import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/perf.dart';
import '../data/store_prefs.dart';
import 'pack_rip.dart' show PackMusic;
import 'theme.dart';

// ---------------------------------------------------------------- sound slots

/// VALORANT's own sounds, when their files are in assets/sounds/valorant/
/// (spike_plant, spike_beep, spike_defuse, spike_explode, headshot, kill_1 to
/// kill_5, ace). A missing one plays [fallback] instead.
class ValSfx {
  static Map<String, String>? _files;

  static Future<void> init() async {
    if (_files != null) return;
    try {
      final m = await AssetManifest.loadFromAssetBundle(rootBundle);
      _files = {
        for (final a in m.listAssets())
          if (a.startsWith('assets/sounds/valorant/') && !a.endsWith('.txt')) a.split('/').last.split('.').first: a.substring('assets/'.length),
      };
      _pics = {for (final a in m.listAssets()) if (a.startsWith('assets/images/valorant/') && !a.endsWith('.txt')) a.split('/').last.split('.').first: a};
    } catch (_) {
      _files = {};
      _pics = {};
    }
  }

  static Map<String, String> _pics = {};

  /// A VALORANT picture from assets/images/valorant/, if it's there.
  static String? pic(String name) => _pics[name];

  static bool has(String name) => _files?.containsKey(name) ?? false;

  // 30.0.2: two players per sound, each always playing the same file. Reusing
  // one low-latency player for different files went silent on Android after
  // the first sound.
  static final Map<String, List<AudioPlayer>> _byName = {};
  static final Map<String, int> _turn = {};

  static void play(String name, {double volume = 0.8, VoidCallback? fallback}) {
    if (PackMusic.muted || !StorePrefs.instance.on('reveal.sound')) return;
    final f = _files?[name];
    if (f == null) {
      fallback?.call();
      return;
    }
    try {
      final l = _byName.putIfAbsent(name, () => [AudioPlayer(), AudioPlayer()]);
      final k = (_turn[name] ?? 0) % l.length;
      _turn[name] = k + 1;
      final p = l[k];
      () async {
        try {
          await p.stop();
          await p.setVolume(volume);
          await p.play(AssetSource(f), volume: volume);
        } catch (_) {
          fallback?.call();
        }
      }();
    } catch (_) {
      fallback?.call();
    }
  }
}

// ---------------------------------------------------------------- game header

class GameTopBar extends StatelessWidget {
  const GameTopBar({super.key, required this.section, required this.color, required this.chips, this.progress});
  final String section;
  final Color color;
  final List<Widget> chips;
  final double? progress;
  @override
  Widget build(BuildContext context) => Container(
        decoration: ShapeDecoration(
          shape: cutShape(cut: 12, side: BorderSide(color: color.withValues(alpha: 0.6), width: 1.3)),
          gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [Color.alphaBlend(color.withValues(alpha: 0.22), VColors.panel), VColors.panel]),
        ),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: ShapeDecoration(color: color, shape: cutShape(cut: 4)),
              child: Text(section.toUpperCase(), style: VText.m(8, color: Colors.white)),
            ),
            const SizedBox(width: 8),
            Expanded(child: Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.end, children: chips)),
          ]),
          if (progress != null) ...[
            const SizedBox(height: 8),
            TweenAnimationBuilder<double>(
              tween: Tween(end: progress!.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 350),
              builder: (context, v, _) => Container(
                height: 6,
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(4)),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(widthFactor: v.clamp(0.0, 1.0), child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), gradient: LinearGradient(colors: [color.withValues(alpha: 0.6), color])))),
                ),
              ),
            ),
          ],
        ]),
      );
}

/// A stat in the game header.
Widget hudChip(IconData icon, String text, Color c, {bool pulse = false}) => AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: ShapeDecoration(
        color: pulse ? c.withValues(alpha: 0.3) : Colors.black.withValues(alpha: 0.35),
        shape: StadiumBorder(side: BorderSide(color: c.withValues(alpha: 0.7))),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: c),
        const SizedBox(width: 5),
        Text(text, style: VText.b(12, weight: FontWeight.w900)),
      ]),
    );

/// The answer letter tile (A, B, C…), or a tick or cross once answered.
Widget answerBadge(int i, {bool? right, Color color = VColors.red}) => AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: right == null ? color.withValues(alpha: 0.16) : (right ? VColors.green : VColors.red),
        shape: cutShape(cut: 6, side: BorderSide(color: right == null ? color.withValues(alpha: 0.6) : Colors.transparent)),
      ),
      child: right == null ? Text(String.fromCharCode(65 + i), style: VText.d(14, weight: FontWeight.w900, color: Colors.white)) : Icon(right ? Icons.check : Icons.close, size: 17, color: Colors.black),
    );

/// A short horizontal shake for a wrong answer.
class Shake extends StatelessWidget {
  const Shake({super.key, required this.child, required this.on});
  final Widget child;
  final bool on;
  @override
  Widget build(BuildContext context) => !on || liteEffects
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 380),
          builder: (context, t, c) => Transform.translate(offset: Offset(math.sin(t * math.pi * 6) * 7 * (1 - t), 0), child: c),
          child: child,
        );
}

// ---------------------------------------------------------------- kill banner

/// VALORANT's kill banner for the [kill]th kill in a row (1 to 5 bars).
class KillBanner extends StatelessWidget {
  const KillBanner({super.key, required this.kill, this.size = 140});
  final int kill;
  final double size;
  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/images/valorant/kill_banner_${kill.clamp(1, 5)}.png',
        width: size,
        height: size * 400 / 312,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
      );
}

// ---------------------------------------------------------------- headshot marker

/// The headshot marker where a target was hit in the head: VALORANT's own
/// icon when its file is in assets/images/valorant/headshot.png, otherwise a
/// drawn one.
class HeadshotMarker extends StatelessWidget {
  const HeadshotMarker({super.key, this.size = 46, this.head = true});
  final double size;
  final bool head;
  @override
  Widget build(BuildContext context) {
    final pic = head ? ValSfx.pic('headshot') : null;
    if (pic != null) return Image.asset(pic, width: size, height: size, filterQuality: FilterQuality.high);
    return CustomPaint(size: Size.square(size), painter: _MarkerPainter(head));
  }
}

class _MarkerPainter extends CustomPainter {
  _MarkerPainter(this.head);
  final bool head;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final col = head ? const Color(0xFFFF4655) : Colors.white;
    final p = Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.12
      ..strokeCap = StrokeCap.round;
    // A head and shoulders in a diamond, with corner ticks.
    final d = Path()
      ..moveTo(c.dx, c.dy - r)
      ..lineTo(c.dx + r, c.dy)
      ..lineTo(c.dx, c.dy + r)
      ..lineTo(c.dx - r, c.dy)
      ..close();
    canvas.drawPath(d, Paint()..color = Colors.black.withValues(alpha: 0.45));
    canvas.drawPath(d, p);
    if (head) {
      canvas.drawCircle(c + Offset(0, -r * 0.16), r * 0.24, Paint()..color = col);
      final body = Path()
        ..moveTo(c.dx - r * 0.38, c.dy + r * 0.42)
        ..quadraticBezierTo(c.dx, c.dy - r * 0.02, c.dx + r * 0.38, c.dy + r * 0.42)
        ..close();
      canvas.drawPath(body, Paint()..color = col);
    } else {
      canvas.drawCircle(c, r * 0.16, Paint()..color = col);
    }
  }

  @override
  bool shouldRepaint(_MarkerPainter o) => o.head != head;
}
