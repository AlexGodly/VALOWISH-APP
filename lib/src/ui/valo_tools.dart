// VALORANT-style tool buttons and panels used on skin pages and in Quick
// actions: angular cut corners, thin red edges, uppercase mono labels.
import 'package:flutter/material.dart';

import 'theme.dart';

/// One angular tool: an icon in a cut-corner tile with its label under it.
class VTool extends StatelessWidget {
  const VTool({super.key, required this.icon, required this.label, this.onTap, this.on = false, this.size = 54});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool on;
  final double size;

  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    final edge = on ? VColors.red : VColors.red.withValues(alpha: off ? 0.15 : 0.45);
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: size,
              height: size,
              decoration: ShapeDecoration(
                color: on ? VColors.red : VColors.red.withValues(alpha: off ? 0.04 : 0.10),
                shape: cutShape(cut: size * 0.24, side: BorderSide(color: edge, width: 1.2)),
                shadows: on ? [BoxShadow(color: VColors.red.withValues(alpha: 0.45), blurRadius: 14)] : null,
              ),
              child: Stack(children: [
                Center(child: Icon(icon, size: size * 0.44, color: on ? VColors.white : (off ? VColors.dim : VColors.red))),
                // HUD tick in the uncut corner.
                Positioned(left: 5, top: 5, child: Container(width: 6, height: 1.5, color: on ? VColors.white70 : edge)),
                Positioned(left: 5, top: 5, child: Container(width: 1.5, height: 6, color: on ? VColors.white70 : edge)),
              ]),
            ),
            const SizedBox(height: 7),
            Text(label,
                textAlign: TextAlign.center, maxLines: 2, style: VText.b(12, weight: FontWeight.w600, color: off ? VColors.dim : (on ? VColors.red : VColors.text))),
          ]),
        ),
      ),
    );
  }
}

/// A panel with a red left edge, cut corners and an optional "// TITLE" header.
class VPanel extends StatelessWidget {
  const VPanel({super.key, this.title, required this.child, this.padding = const EdgeInsets.all(12), this.accent = VColors.red});
  final String? title;
  final Widget child;
  final EdgeInsets padding;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 14, side: const BorderSide(color: VColors.line))),
      child: Stack(children: [
        Positioned(left: 0, top: 14, bottom: 14, child: Container(width: 3, color: accent)),
        Padding(
          padding: padding,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            if (title != null) ...[
              Row(children: [
                Text(title!, style: VText.d(18, weight: FontWeight.w900)),
                const SizedBox(width: 8),
                Expanded(child: Container(height: 1, color: VColors.line)),
              ]),
              const SizedBox(height: 10),
            ],
            child,
          ]),
        ),
      ]),
    );
  }
}

/// A stat tile: accent icon, big display value, mono label.
class VStat extends StatelessWidget {
  const VStat({super.key, required this.icon, required this.color, required this.value, required this.label});
  final IconData icon;
  final Color color;
  final String value, label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 10, side: BorderSide(color: color.withValues(alpha: 0.35)))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color, size: 18),
          const Spacer(),
          Container(width: 14, height: 2, color: color),
        ]),
        const SizedBox(height: 10),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: VText.d(22, weight: FontWeight.w900))),
        const SizedBox(height: 2),
        Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted, weight: FontWeight.w600)),
      ]),
    );
  }
}
