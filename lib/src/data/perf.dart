// 16.0: the Minigames switch and the performance modes (Settings), both kept on
// this device only.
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
        ..maximumSizeBytes = 512 << 20
        ..maximumSize = 2000;
    case 'full':
      c
        ..maximumSizeBytes = fullPowerMb(perfRam) * 1024 * 1024
        ..maximumSize = 20000;
    default:
      // Desktops have the memory for a little more; phones stay lean.
      c
        ..maximumSizeBytes = (_desktop ? 96 : 48) << 20
        ..maximumSize = _desktop ? 300 : 200;
  }
  if (c.currentSizeBytes > c.maximumSizeBytes) c.clear();
}
