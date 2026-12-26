// 26.0: the big reveal effects for the last card (packs.com's god-pack look):
// the card charging with purple energy and sparks while it waits, then a
// vortex burst and a full-screen lightning flash when it turns over.
// Animated WebPs with transparency in assets/fx, played once from the start.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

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

/// One effect, drawn without catching taps. The effects are light on black,
/// so they're added onto what's behind them (like a screen blend): black
/// disappears and the light glows, at full quality.
class FxImage extends StatelessWidget {
  const FxImage(this.asset, {super.key, this.fit = BoxFit.contain, this.opacity = 1});
  final String asset;
  final BoxFit fit;
  final double opacity;
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: _PlusBlend(
          child: Opacity(
            opacity: opacity.clamp(0.0, 1.0),
            child: Image.asset(asset, fit: fit, gaplessPlayback: true, filterQuality: FilterQuality.high, errorBuilder: (a, b, c) => const SizedBox()),
          ),
        ),
      );
}

class _PlusBlend extends SingleChildRenderObjectWidget {
  const _PlusBlend({super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPlusBlend();
}

class _RenderPlusBlend extends RenderProxyBox {
  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    context.canvas.saveLayer(offset & size, Paint()..blendMode = BlendMode.plus);
    super.paint(context, offset);
    context.canvas.restore();
  }
}
