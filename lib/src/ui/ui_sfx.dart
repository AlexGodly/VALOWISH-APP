// 27.0: a sound for every tap and click, by finger or mouse:
//   dock    the main tabs (the dock and the side rail)
//   tab     tabs and sub-tabs everywhere
//   switch  the account switcher (tap and swipe)
//   click   every other button, tile, switch or card you can press
// Each kind has its own switch on Settings › Sounds (all on by default).
//
// One listener over the whole app: when a press lifts without moving, it asks
// what's under the finger. A [SfxTag] picks the special sounds; otherwise
// anything that reacts to a tap clicks. Nothing else runs.
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../data/store_prefs.dart';

class UiSfx {
  UiSfx._();
  static final UiSfx instance = UiSfx._();

  /// Sound settings: (key, title, description).
  static const kinds = [
    ('sound.click', 'Clicks', 'Every button, tile, card and switch you press'),
    ('sound.tab', 'Tabs and sub-tabs', 'A lighter tick when you change tabs'),
    ('sound.dock', 'Main tabs', 'The dock and the side rail'),
    ('sound.switch', 'Account switcher', 'Tapping it and swiping to the next account'),
    ('reveal.sound', 'Openings and reveals', 'Packs, singles, cases, crates, wheel, reel, jackpot and store reveals'),
    ('sound.splash', 'Start-up music', 'Calm music while VALOWISH starts'),
  ];

  static const _file = {'click': 'click-confirm', 'tab': 'click-tab', 'dock': 'click-tab', 'switch': 'click-confirm', 'swipe': 'card-slide-5'};
  static const _vol = {'click': 1.0, 'tab': 0.55, 'dock': 0.55, 'switch': 1.0, 'swipe': 0.6};
  static const _pref = {'click': 'sound.click', 'tab': 'sound.tab', 'dock': 'sound.dock', 'switch': 'sound.switch', 'swipe': 'sound.switch'};

  final Map<String, Future<List<AudioPlayer>>> _pool = {};
  final Map<String, int> _next = {};
  DateTime _last = DateTime(2000);

  /// 27.2.3: four ready players per sound, each set up in order (mode, then
  /// release mode, then the file) so a fast second tap always has one free.
  // Kinds that share a file share players (dock and tab, switch and click).
  Future<List<AudioPlayer>> _players(String kind) => _pool.putIfAbsent('${_file[kind]}', () async {
        final out = <AudioPlayer>[];
        for (var i = 0; i < 3; i++) {
          final p = AudioPlayer();
          try {
            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) await p.setPlayerMode(PlayerMode.lowLatency);
            await p.setReleaseMode(ReleaseMode.stop);
            await p.setSource(AssetSource('sounds/packs/${_file[kind]}.mp3'));
          } catch (_) {}
          out.add(p);
        }
        return out;
      });

  /// 31.0: frees the players when the app goes to the background.
  void releaseAll() {
    final all = _pool.values.toList();
    _pool.clear();
    for (final f in all) {
      f.then((l) {
        for (final p in l) {
          p.dispose().catchError((_) {});
        }
      }).catchError((_) {});
    }
  }

  /// Loads the click sounds ahead so the very first tap isn't late.
  void warmUp() {
    for (final k in const ['click', 'tab', 'dock']) {
      if (on(k)) _players(k);
    }
  }

  bool on(String kind) => StorePrefs.instance.on(_pref[kind] ?? 'sound.click');

  /// Plays a UI sound. Every tap gets its own player (a free one first), so
  /// quick taps never cut or swallow each other.
  Future<void> play(String kind) async {
    if (!on(kind)) return;
    final now = DateTime.now();
    if (now.difference(_last).inMilliseconds < 25) return;
    _last = now;
    try {
      final list = await _players(kind);
      AudioPlayer? p;
      for (var k = 0; k < list.length; k++) {
        final c = list[((_next[kind] ?? 0) + k) % list.length];
        if (c.state != PlayerState.playing) {
          p = c;
          break;
        }
      }
      final i = (_next[kind] ?? 0) % list.length;
      _next[kind] = i + 1;
      p ??= list[i];
      // 27.5 fix: no seek (Android's low-latency player can't seek, which
      // silenced every click): stop rewinds, resume plays from the start.
      await p.stop();
      await p.setVolume(_vol[kind] ?? 1);
      await p.resume();
    } catch (_) {}
  }
}

/// Marks a part of the screen with its own tap sound ('tab', 'dock',
/// 'switch', or 'none' for silence).
class SfxTag extends SingleChildRenderObjectWidget {
  const SfxTag(this.kind, {super.key, super.child});
  final String kind;
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSfxTag(kind);
  @override
  void updateRenderObject(BuildContext context, _RenderSfxTag renderObject) => renderObject.kind = kind;
}

class _RenderSfxTag extends RenderProxyBox {
  _RenderSfxTag(this.kind);
  String kind;
}

/// Wraps the app: listens for taps and plays the right click.
class ClickSounds extends StatefulWidget {
  const ClickSounds({super.key, required this.child});
  final Widget child;
  @override
  State<ClickSounds> createState() => _ClickSoundsState();
}

class _ClickSoundsState extends State<ClickSounds> {
  final Map<int, (Offset, DateTime)> _down = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => UiSfx.instance.warmUp());
  }

  void _up(PointerUpEvent e) {
    final d = _down.remove(e.pointer);
    if (d == null) return;
    if ((e.position - d.$1).distance > 14 || DateTime.now().difference(d.$2).inMilliseconds > 700) return;
    final kind = _kindAt(e.position, View.of(context).viewId);
    if (kind != null && kind != 'none') UiSfx.instance.play(kind);
  }

  /// What sound a tap at [pos] makes: a tag's kind, 'click' for anything that
  /// takes a tap, or null.
  static String? _kindAt(Offset pos, int viewId) {
    final r = HitTestResult();
    WidgetsBinding.instance.hitTestInView(r, pos, viewId);
    // 27.9 fix: a tag can sit inside the button (dock items, tab bars), so a
    // tag found before the tappable part is kept until the tap is confirmed.
    var tappable = false;
    String? tag;
    for (final e in r.path) {
      final t = e.target;
      if (t is _RenderSfxTag) {
        if (tappable) return t.kind;
        tag ??= t.kind;
        continue;
      }
      // Material tab bars count as tabs.
      if (tappable && t.runtimeType.toString() == '_TabLabelBarRenderer') return tag ?? 'tab';
      if (tappable) {
        if (tag != null) return tag;
        continue;
      }
      if (t is RenderSemanticsGestureHandler && t.onTap != null) tappable = true;
      if (t is RenderSemanticsAnnotations && t.properties.onTap != null) tappable = true;
      if (t is RenderMouseRegion && t.cursor == SystemMouseCursors.click) tappable = true;
      if (tappable && tag != null) return tag;
    }
    return tappable ? (tag ?? 'click') : null;
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          if (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryButton) return;
          _down[e.pointer] = (e.position, DateTime.now());
        },
        onPointerUp: _up,
        onPointerCancel: (e) => _down.remove(e.pointer),
        child: widget.child,
      );
}

/// 27.0: calm music while VALOWISH starts (assets/sounds/splash_music.mp3),
/// fading in, and out when the app opens. Off with Settings › Sounds ›
/// Start-up music. Nothing plays if the track isn't in the app.
class SplashMusic {
  static AudioPlayer? _p;

  static Future<void> start() async {
    if (!StorePrefs.instance.on('sound.splash')) return;
    try {
      final p = _p = AudioPlayer();
      await p.setReleaseMode(ReleaseMode.loop);
      await p.setVolume(0);
      await p.play(AssetSource('sounds/splash_music.mp3'));
      for (var i = 1; i <= 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        if (_p != p) return;
        await p.setVolume(0.03 * i);
      }
    } catch (_) {
      _p = null;
    }
  }

  static Future<void> stop() async {
    final p = _p;
    _p = null;
    if (p == null) return;
    try {
      for (var i = 9; i >= 0; i--) {
        await p.setVolume(0.03 * i);
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      await p.stop();
      await p.dispose();
    } catch (_) {}
  }
}
