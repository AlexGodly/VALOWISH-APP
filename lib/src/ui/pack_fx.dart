// 26.0: the big reveal effects for the last card (packs.com's god-pack look):
// the card charging with purple energy and sparks while it waits, then a
// vortex burst and a full-screen lightning flash when it turns over.
// Animated WebPs with transparency in assets/fx, played once from the start.
import 'package:flutter/material.dart';

class PackFx {
  static const charge = 'assets/fx/border-fx.webp';
  static const sparks = 'assets/fx/energy-fx.webp';
  static const vortex = 'assets/fx/vortex-fx.webp';
  static const flash = 'assets/fx/shine-fx.webp';

  /// Starts an effect from its first frame (decoded animations are cached).
  static void restart(String asset) {
    try {
      PaintingBinding.instance.imageCache.evict(AssetImage(asset));
    } catch (_) {}
  }

  static void precache(BuildContext context) {
    for (final a in [charge, sparks, vortex, flash]) {
      precacheImage(AssetImage(a), context).catchError((_) {});
    }
  }
}

/// One effect, drawn without catching taps.
class FxImage extends StatelessWidget {
  const FxImage(this.asset, {super.key, this.fit = BoxFit.contain, this.opacity = 1});
  final String asset;
  final BoxFit fit;
  final double opacity;
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: Image.asset(asset, fit: fit, gaplessPlayback: true, filterQuality: FilterQuality.medium, errorBuilder: (a, b, c) => const SizedBox()),
        ),
      );
}
