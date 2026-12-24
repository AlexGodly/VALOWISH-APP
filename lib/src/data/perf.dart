// 16.0: the Minigames switch and the performance modes (Settings), both kept on
// this device only.
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'store_prefs.dart';

/// Minigames (WishCoins, cards, the shop, collectors…) are off by default for
/// everyone. Off means nothing of it runs: no timers, no rewards, no card data.
bool minigamesOn() => StorePrefs.instance.on('minigames.enabled');
Future<void> setMinigames(bool on) => StorePrefs.instance.put('minigames.enabled', on);

/// 'auto' (balanced), 'potato' (lightest: for old laptops, PCs and phones) or
/// 'nasa' (uses as much as it wants for the best quality).
String perfMode() {
  final m = StorePrefs.instance.get<String>('perf.mode');
  return m == 'potato' || m == 'nasa' ? m : 'auto';
}

bool get potatoMode => perfMode() == 'potato';
bool get nasaMode => perfMode() == 'nasa';

/// Effects that run all the time (shimmers, glows, idle card animations) stop
/// in potato mode.
bool get liteEffects => potatoMode;

bool _applied = false;

bool get _desktop => !kIsWeb && (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.linux);

/// The current mode, for the few places that must rebuild when it changes.
final ValueNotifier<String> perfModeNotifier = ValueNotifier('auto');

/// How much decoded artwork stays in memory.
void applyPerf() {
  if (perfModeNotifier.value == perfMode() && _applied) return;
  _applied = true;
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
    default:
      // Desktops have the memory for a little more; phones stay lean.
      c
        ..maximumSizeBytes = (_desktop ? 96 : 48) << 20
        ..maximumSize = _desktop ? 300 : 200;
  }
  if (c.currentSizeBytes > c.maximumSizeBytes) c.clear();
}

/// The width card art is fetched at: smaller in potato mode, full in NASA mode.
int artWidth(int auto) => potatoMode ? (auto * 0.6).round() : nasaMode ? auto * 2 : auto;
