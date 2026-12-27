// 25.0: the pack and single sounds (assets/sounds/packs). One-shots keep a
// ready player each; the two loops (the pack waiting to be peeled and the
// last card waiting to be flipped) can be faded while they play. Volumes
// follow the same mix as the original opening.
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;

import '../data/store_prefs.dart';

/// 32.0: VALOWISH's sounds never take the phone's "audio focus". By default
/// each player asked for it, and Android then paused the sound that was
/// playing before: sounds cut each other off. Call before any player is made.
Future<void> initSounds() async {
  try {
    await AudioPlayer.global.setAudioContext(AudioContext(
      android: const AudioContextAndroid(contentType: AndroidContentType.sonification, usageType: AndroidUsageType.game, audioFocus: AndroidAudioFocus.none),
      iOS: AudioContextIOS(category: AVAudioSessionCategory.playback, options: const {AVAudioSessionOptions.mixWithOthers}),
    ));
  } catch (_) {}
}

class PackSfx {
  PackSfx._();
  static final PackSfx instance = PackSfx._();

  /// Muted from the sound button on the opening screens.
  static bool muted = false;

  final Map<String, AudioPlayer> _one = {};
  final Map<String, Future<void>> _loaded = {};
  final Map<String, AudioPlayer> _loops = {};
  final Map<String, double> _loopVol = {};
  final _r = math.Random();

  bool get _on => !muted && StorePrefs.instance.on('reveal.sound');

  /// 27.9: phones keep at most 6 one-shot players (each is a system media
  /// player; low-end phones closed the app when packs made a dozen at once).
  static int get _cap => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) ? 6 : 40;
  final List<String> _recent = [];

  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Over about 5 seconds: too long for Android's sound pool (it cuts them).
  static const _long = {
    'card-anticipate', 'card-spin-v1', 'card-spin-v2', 'card-spin-v3', 'case-reveal-ancient', 'case-spin', 'case-spin-mobile', //
    'crate-open', 'crate-open-epic', 'pack-opening', 'pack-pre-opening',
  };

  /// 32.0: on Android every short sound plays from the sound pool: at once,
  /// over each other, and without a media player each.
  static bool _pooled(String name) => _android && !_long.contains(name);

  AudioPlayer _player(Map<String, AudioPlayer> m, String name, {bool loop = false}) {
    if (identical(m, _one) && !_pooled(name)) {
      _recent
        ..remove(name)
        ..add(name);
      while (_recent.length > _cap) {
        final old = _recent.removeAt(0);
        final p = _one.remove(old);
        _loaded.remove(old);
        if (p != null) {
          p.dispose().catchError((_) {});
        }
      }
    }
    return _make(m, name, loop: loop);
  }

  AudioPlayer _make(Map<String, AudioPlayer> m, String name, {bool loop = false}) => m.putIfAbsent(name, () {
        final p = AudioPlayer();
        // Short sounds use the low-latency player; long ones the normal one
        // (the low-latency player cuts long sounds short on Android).
        if (!loop && _pooled(name)) p.setPlayerMode(PlayerMode.lowLatency);
        p.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.stop);
        return p;
      });

  static const kPack = ['pack-opened', 'pack-shuffle', 'card-whoosh', 'card-slide-4', 'card-slide-5', 'card-slide-6', 'win-fail', 'win-small', 'win-big', 'win-huge', 'god-pack-rise', 'god-pack-hit'];
  static const kSingle = ['card-spin-v1', 'card-spin-v2', 'card-spin-v3', 'card-spin-win-normal', 'card-spin-win-grand', 'chime1', 'chime2', 'chime3', 'god-pack-hit'];
  static const kCase = ['case-unlock', 'case-unlock-quick', 'case-reveal-rare', 'case-reveal-mythical', 'case-reveal-legendary', 'case-reveal-ancient'];
  static const kCrate = ['crate-open', 'crate-open-epic', 'crate-card', 'crate-card-gold', 'crate-card-prism', 'crate-results', 'click-confirm'];
  static const kSpin = ['case-unlock', 'click-confirm', 'win-fail', 'card-spin-win-normal', 'card-spin-win-grand', 'case-reveal-rare', 'case-reveal-mythical', 'case-reveal-legendary', 'case-reveal-ancient'];

  /// 27.1: loads sounds ahead, so the first play starts at once instead of
  /// waiting for the file (the delay you could hear on crates and others).
  void preload(Iterable<String> names) {
    var media = 0;
    for (final n in names) {
      if (!_pooled(n) && ++media > _cap) continue;
      _loaded.putIfAbsent(n, () async {
        try {
          await _player(_one, n).setSource(AssetSource('sounds/packs/$n.mp3'));
        } catch (_) {}
      });
    }
  }

  /// Plays a sound once. [rate] speeds it up (the single spin stretches its
  /// sound to the spin's length).
  Future<void> play(String name, double volume, {double rate = 1, Duration? from}) async {
    if (!_on) return;
    try {
      if (_pooled(name)) {
        // The pool can't seek: load once, then every play is a fresh start.
        preload([name]);
        from = null;
      }
      final p = _player(_one, name);
      final ready = _loaded[name];
      if (ready != null && from == null) {
        // Already loaded: rewind and go.
        await ready;
        await p.stop();
        await p.setVolume(volume.clamp(0.0, 1.0));
        if (rate != 1) await p.setPlaybackRate(rate);
        await p.resume();
        return;
      }
      await p.stop();
      await p.setVolume(volume.clamp(0.0, 1.0));
      await p.play(AssetSource('sounds/packs/$name.mp3'), position: from);
      if (rate != 1) await p.setPlaybackRate(rate);
    } catch (_) {
      // No audio device: the opening still works.
    }
  }

  /// 31.0: frees every player when the app goes to the background, so the
  /// phone isn't holding media players for a closed app.
  void releaseAll() {
    for (final p in [..._one.values, ..._loops.values]) {
      p.dispose().catchError((_) {});
    }
    _one.clear();
    _loops.clear();
    _loaded.clear();
    _recent.clear();
  }

  Future<void> stop(String name) async {
    try {
      await _one[name]?.stop();
    } catch (_) {}
  }

  /// One of the three card slides, never the same twice in a row.
  String? _lastSlide;
  /// 32.0: a page of the collection book turning.
  void page() => play(_r.nextBool() ? 'page-turn-1' : 'page-turn-2', 0.8);

  void slide() {
    const all = ['card-slide-4', 'card-slide-5', 'card-slide-6'];
    final pick = ([...all]..remove(_lastSlide))[_r.nextInt(2)];
    _lastSlide = pick;
    play(pick, 0.5);
  }

  /// One of the three spin sounds, never the same twice in a row.
  String? _lastSpin;
  void spin(Duration length) {
    const all = ['card-spin-v1', 'card-spin-v2', 'card-spin-v3'];
    const secs = {'card-spin-v1': 5.376, 'card-spin-v2': 4.824, 'card-spin-v3': 5.136};
    final pick = ([...all]..remove(_lastSpin))[_r.nextInt(2)];
    _lastSpin = pick;
    final rate = (secs[pick]! * 1000 / math.max(1, length.inMilliseconds)).clamp(1.0, 1.28);
    play(pick, 0.15, rate: rate);
  }

  void stopSpin() {
    for (final n in ['card-spin-v1', 'card-spin-v2', 'card-spin-v3']) {
      stop(n);
    }
  }

  /// The sound for what the last card turned out to be.
  void win(int level) => switch (level) {
        <= 0 => play('win-fail', 0.52),
        1 => play('win-small', 0.54),
        2 || 3 => play('win-big', 0.54),
        _ => play('win-huge', 0.58),
      };

  /// 27.1: one reel tick (cut from the case reel sound), played as each tile
  /// or wheel segment passes the pointer, so the sound always matches the
  /// movement. Three players, so fast ticks overlap.
  final List<AudioPlayer> _ticks = [];
  int _tickN = 0;
  DateTime _tickAt = DateTime(2000);
  void preloadTicks() {
    if (_ticks.isNotEmpty) return;
    for (var i = 0; i < 3; i++) {
      final p = AudioPlayer()..setPlayerMode(PlayerMode.lowLatency)..setReleaseMode(ReleaseMode.stop);
      p.setSource(AssetSource('sounds/packs/reel-tick.mp3'));
      _ticks.add(p);
    }
  }

  void tick({double volume = 0.45}) {
    if (!_on) return;
    final now = DateTime.now();
    if (now.difference(_tickAt).inMilliseconds < 28) return;
    _tickAt = now;
    try {
      if (_ticks.isEmpty) preloadTicks();
      final p = _ticks[_tickN++ % _ticks.length];
      p.stop().then((_) => p.setVolume(volume)).then((_) => p.resume());
    } catch (_) {}
  }

  // ---------------------------------------------------------------- cases and crates

  /// A case reveal by rarity: rare, mythical, legendary, then the knife-and-
  /// gloves one for the very top.
  void caseReveal(int level) => play(switch (level) {
        <= 1 => 'case-reveal-rare',
        2 => 'case-reveal-mythical',
        3 => 'case-reveal-legendary',
        _ => 'case-reveal-ancient',
      }, 0.07);

  /// A crate card turning over: basic, gold or prism.
  void crateCard(int level) => play(level >= 4 ? 'crate-card-prism' : (level >= 3 ? 'crate-card-gold' : 'crate-card'), 0.5);

  // ---------------------------------------------------------------- loops

  /// Starts a sound whose volume can change while it plays. [repeat] false
  /// plays it once (the peel sound grows louder as you peel).
  Future<void> loop(String name, double volume, {bool repeat = true}) async {
    if (!_on) return;
    try {
      final p = _player(_loops, name, loop: true);
      await p.setReleaseMode(repeat ? ReleaseMode.loop : ReleaseMode.stop);
      _loopVol[name] = volume;
      await p.setVolume(volume.clamp(0.0, 1.0));
      if (p.state != PlayerState.playing) await p.play(AssetSource('sounds/packs/$name.mp3'));
    } catch (_) {}
  }

  /// Changes a playing loop's volume (only when it moved enough to matter).
  void fade(String name, double volume) {
    final p = _loops[name];
    if (p == null || p.state != PlayerState.playing) return;
    final v = volume.clamp(0.0, 1.0);
    if (((_loopVol[name] ?? -1) - v).abs() < 0.03) return;
    _loopVol[name] = v;
    try {
      p.setVolume(v);
    } catch (_) {}
  }

  Future<void> stopLoop(String name) async {
    try {
      await _loops[name]?.stop();
    } catch (_) {}
  }

  Future<void> stopAll() async {
    for (final p in [..._one.values, ..._loops.values]) {
      try {
        await p.stop();
      } catch (_) {}
    }
  }
}
