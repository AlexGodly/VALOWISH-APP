// 16.0: the Minigames switch and the performance modes (Settings), both kept on
// this device only.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'store_prefs.dart';

/// Minigames (WishCoins, cards, the shop, collectors…) are on for everyone
/// since 34.0. Off means nothing of it runs: no timers, no rewards, no card data.
bool minigamesOn() => StorePrefs.instance.on('minigames.enabled');
Future<void> setMinigames(bool on) => StorePrefs.instance.put('minigames.enabled', on);

/// 17.0: tap to reveal in the WishCoin shop and packs. Off by default.
bool mgRevealOn() => StorePrefs.instance.on('minigames.reveal');

/// 34.0: full power is for computers and the website.
bool get fullPowerPossible => kIsWeb || _desktop;

/// 'auto' (balanced), 'potato' (lightest: for old laptops, PCs and phones),
/// 'nasa' (uses as much as it wants for the best quality) or 'full' (34.0: as
/// much of the memory you say this computer has as it needs).
String perfMode() {
  final m = StorePrefs.instance.get<String>('perf.mode');
  if (m == 'full') return fullPowerPossible ? 'full' : 'nasa';
  return m == 'potato' || m == 'nasa' ? m : 'auto';
}

bool get potatoMode => perfMode() == 'potato';
bool get fullPower => perfMode() == 'full';
bool get nasaMode => perfMode() == 'nasa' || fullPower;

/// The memory you said this computer has, in GB.
int get perfRam => StorePrefs.instance.get<int>('perf.ram').clamp(2, 512);

/// How much of it pictures may use in full power mode, in MB: about a fifth.
/// A browser tab can't go much over 2 GB.
int fullPowerMb(int ramGb, {bool web = kIsWeb}) => (ramGb * 1024 * 0.2).round().clamp(400, web ? 2048 : 16384);

/// Effects that run all the time (shimmers, glows, idle card animations) stop
/// in potato mode.
bool get liteEffects => potatoMode;

/// A line of Android's memory table, in MB (0 when it can't be read).
int _memInfo(String name) {
  if (kIsWeb || !Platform.isAndroid) return 0;
  try {
    for (final l in File('/proc/meminfo').readAsLinesSync()) {
      if (l.startsWith('$name:')) return (int.tryParse(l.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0) ~/ 1024;
    }
  } catch (_) {}
  return 0;
}

/// 39.1: the phone's memory in MB (0 on anything that isn't Android), and how
/// much of it is free now.
final int phoneRamMb = _memInfo('MemTotal');
int freeMb() => _memInfo('MemAvailable');

/// A phone with 4 GB or less: fewer pictures stay in memory.
bool get smallPhone => phoneRamMb > 0 && phoneRamMb < 4400;

String _applied = '';

bool get _desktop => !kIsWeb && (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.linux);

/// The current mode, for the few places that must rebuild when it changes.
final ValueNotifier<String> perfModeNotifier = ValueNotifier('auto');

/// How much decoded artwork stays in memory.
void applyPerf() {
  final now = '${perfMode()}|$perfRam';
  if (now == _applied) return;
  _applied = now;
  perfModeNotifier.value = perfMode();
  final c = PaintingBinding.instance.imageCache;
  switch (perfMode()) {
    case 'potato':
      c
        ..maximumSizeBytes = 24 << 20
        ..maximumSize = 80;
    case 'nasa':
      c
        ..maximumSizeBytes = (smallPhone ? 96 : phoneRamMb > 0 ? 256 : 512) << 20
        ..maximumSize = smallPhone ? 300 : 2000;
    case 'full':
      c
        ..maximumSizeBytes = fullPowerMb(perfRam) * 1024 * 1024
        ..maximumSize = 20000;
    default:
      // Desktops have the memory for a little more; phones stay lean.
      c
        ..maximumSizeBytes = (_desktop ? 96 : smallPhone ? 32 : 48) << 20
        ..maximumSize = _desktop ? 300 : 200;
  }
  if (c.currentSizeBytes > c.maximumSizeBytes) c.clear();
}
