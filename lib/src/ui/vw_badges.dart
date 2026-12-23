// 13.1: VALOWISH badges and the "VALOWISH since" date, shown on Riot profiles
// connected to a VALOWISH account, on shared profiles and in Social.
// Owner (alexgodly): animated gold with a crown. OG (piesda): early member.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/json_util.dart';
import 'theme.dart';

String _since(Object? iso) {
  final t = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (t == null) return '';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${m[t.month - 1]} ${t.day}, ${t.year}';
}

/// Badges and join date from a shared profile or user card ({badges, joined}).
class VwBadgeRow extends StatelessWidget {
  const VwBadgeRow({super.key, required this.data, this.compact = false, this.onDark = false});
  final Map data;
  final bool compact, onDark;
  @override
  Widget build(BuildContext context) {
    final badges = [for (final b in asList(data['badges'])) '$b'];
    final since = _since(data['joined']);
    if (badges.isEmpty && since.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      for (final b in badges)
        if (b == 'owner') OwnerBadge(compact: compact) else if (b == 'og') OgBadge(compact: compact),
      if (since.isNotEmpty)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.event_available_outlined, size: compact ? 12 : 14, color: onDark ? Colors.white70 : VColors.muted),
          const SizedBox(width: 4),
          Text(compact ? 'Since $since' : 'VALOWISH since $since', style: VText.b(compact ? 11 : 12, color: onDark ? Colors.white70 : VColors.muted, weight: FontWeight.w600)),
        ]),
    ]);
  }
}

/// The owner's badge: gold, with a light sweep across it and a crown.
class OwnerBadge extends StatefulWidget {
  const OwnerBadge({super.key, this.compact = false});
  final bool compact;
  @override
  State<OwnerBadge> createState() => _OwnerBadgeState();
}

class _OwnerBadgeState extends State<OwnerBadge> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat();

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final h = widget.compact ? 20.0 : 26.0;
    return Tooltip(
      message: 'Made VALOWISH',
      child: AnimatedBuilder(
        animation: c,
        builder: (context, child) {
          final t = reduce ? 0.35 : c.value;
          return Container(
            height: h,
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 7 : 10),
            decoration: ShapeDecoration(
              shape: cutShape(cut: 5, side: const BorderSide(color: Color(0xFFFFE8A3), width: 1)),
              gradient: LinearGradient(
                begin: Alignment(-1.6 + 3.2 * t, -0.4),
                end: Alignment(-0.6 + 3.2 * t, 0.4),
                colors: const [Color(0xFFB8860B), Color(0xFFFFF4C2), Color(0xFFD4A017), Color(0xFF8C6200)],
                stops: const [0, 0.35, 0.6, 1],
                tileMode: TileMode.mirror,
              ),
              shadows: [BoxShadow(color: const Color(0xFFF0B232).withValues(alpha: 0.35 + 0.25 * math.sin(t * math.pi * 2).abs()), blurRadius: 10)],
            ),
            child: child,
          );
        },
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.workspace_premium, size: widget.compact ? 13 : 16, color: const Color(0xFF3A2600)),
          const SizedBox(width: 4),
          Text('OWNER', style: VText.d(widget.compact ? 11 : 13, weight: FontWeight.w900, color: const Color(0xFF2B1C00))),
        ]),
      ),
    );
  }
}

/// An early VALOWISH member.
class OgBadge extends StatelessWidget {
  const OgBadge({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'One of the first VALOWISH users',
        child: Container(
          height: compact ? 20 : 26,
          padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 10),
          decoration: ShapeDecoration(
            shape: cutShape(cut: 5, side: const BorderSide(color: Color(0xFF9EF0E1))),
            gradient: const LinearGradient(colors: [Color(0xFF0E6E66), Color(0xFF6C4BD8)]),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.auto_awesome, size: compact ? 12 : 15, color: Colors.white),
            const SizedBox(width: 4),
            Text('OG', style: VText.d(compact ? 11 : 13, weight: FontWeight.w900, color: Colors.white)),
          ]),
        ),
      );
}
