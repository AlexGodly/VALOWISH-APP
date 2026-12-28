// 13.1: VALOWISH badges and the "VALOWISH since" date, shown on Riot profiles
// connected to a VALOWISH account, on shared profiles and in Social.
// Owner (alexgodly): animated gold with a crown. OG (piesda): early member.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/json_util.dart';
import 'net_image.dart';
import 'theme.dart';

/// 18.0: badges made by admins (name, letters or a picture, colour,
/// description), loaded once per session.
class BadgeDefs extends ChangeNotifier {
  BadgeDefs._();
  static final BadgeDefs instance = BadgeDefs._();
  final Map<String, Map<String, dynamic>> defs = {};
  bool _loaded = false, _loading = false;

  Future<void> load({bool force = false}) async {
    if ((_loaded && !force) || _loading) return;
    _loading = true;
    try {
      final r = await Supabase.instance.client.rpc('vw_badge_list');
      defs
        ..clear()
        ..addAll({for (final x in (r is List ? r : const [])) if (x is Map) '${x['id']}': Map<String, dynamic>.from(x)});
      _loaded = true;
      notifyListeners();
    } catch (_) {
    } finally {
      _loading = false;
    }
  }

  String nameOf(String id) => defs[id] != null
      ? '${defs[id]!['name']}'
      : switch (id) {
          'owner' => 'Owner',
          'og' => 'OG',
          _ => id,
        };

  String descriptionOf(String id) => defs[id] != null
      ? '${defs[id]!['description'] ?? ''}'
      : switch (id) {
          'owner' => 'Made VALOWISH',
          'og' => 'One of the first VALOWISH users',
          _ => '',
        };
}

/// Any badge by id. 27.7: every badge (Owner and OG too) comes from the
/// admins' list with its style; the old Owner and OG designs only show until
/// the list has loaded.
Widget badgeChip(String id, {bool compact = false}) {
  return ListenableBuilder(
    listenable: BadgeDefs.instance,
    builder: (context, _) {
      BadgeDefs.instance.load();
      final d = BadgeDefs.instance.defs[id];
      if (d == null) {
        if (id == 'owner') return OwnerBadge(compact: compact);
        if (id == 'og') return OgBadge(compact: compact);
        return const SizedBox.shrink();
      }
      if (d['style'] is Map && (d['style'] as Map).isNotEmpty) return StyledBadge(def: d, compact: compact);
      final c = Color(int.tryParse('FF${'${d['color']}'.replaceFirst('#', '')}', radix: 16) ?? 0xFFFF4655);
      final icon = '${d['icon'] ?? ''}', label = '${d['label'] ?? ''}';
      final h = compact ? 20.0 : 26.0;
      return Tooltip(
        message: '${d['name']}${'${d['description'] ?? ''}'.isEmpty ? '' : ': ${d['description']}'}',
        child: Container(
          height: h,
          padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 9),
          decoration: ShapeDecoration(shape: cutShape(cut: 5, side: BorderSide(color: c)), color: c.withValues(alpha: 0.22)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon.isNotEmpty)
              Padding(padding: const EdgeInsets.only(right: 4), child: webImage(icon, width: h - 6, height: h - 6, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()))
            else if (label.isNotEmpty)
              Padding(padding: const EdgeInsets.only(right: 4), child: Text(label, style: VText.d(compact ? 11 : 13, weight: FontWeight.w900, color: c))),
            Text('${d['name']}'.toUpperCase(), style: VText.d(compact ? 11 : 13, weight: FontWeight.w900, color: Colors.white)),
          ]),
        ),
      );
    },
  );
}

String _since(Object? iso) {
  final t = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (t == null) return '';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${m[t.month - 1]} ${t.day}, ${t.year}';
}

/// Badges and join date from a shared profile or user card ({badges, joined}).
class VwBadgeRow extends StatelessWidget {
  const VwBadgeRow({super.key, required this.data, this.compact = false, this.onDark = false, this.all = false, this.onTap});
  final Map data;
  final bool compact, onDark;

  /// 18.0: only the badge the user chose to show (it comes first), unless
  /// [all] (the Badges tab).
  final bool all;

  /// 38.0: a tap on the badge (or on "+2"): all of them.
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final every = [for (final b in asList(data['badges'])) '$b'];
    final badges = all ? every : every.take(1).toList();
    final since = _since(data['joined']);
    if (badges.isEmpty && since.isEmpty) return const SizedBox.shrink();
    final more = !all && every.length > 1 ? Text('+${every.length - 1}', style: VText.b(compact ? 11 : 12, color: onDark ? Colors.white70 : VColors.muted, weight: FontWeight.w800)) : null;
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (onTap != null && badges.isNotEmpty)
        Semantics(
          button: true,
          label: 'All badges',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final b in badges) badgeChip(b, compact: compact),
                  if (more != null) ...[const SizedBox(width: 6), more],
                ]),
              ),
            ),
          ),
        )
      else ...[
        for (final b in badges) badgeChip(b, compact: compact),
        if (more != null) more,
      ],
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


// ---------------------------------------------------------------- 27.7 styled badges

Color? badgeHex(Object? v) {
  final t = '${v ?? ''}'.replaceFirst('#', '');
  if (t.length != 6) return null;
  final n = int.tryParse(t, radix: 16);
  return n == null ? null : Color(0xFF000000 | n);
}

/// Icons a badge can use, by name.
const kBadgeIcons = <String, IconData>{
  'workspace_premium': Icons.workspace_premium,
  'auto_awesome': Icons.auto_awesome,
  'star': Icons.star,
  'bolt': Icons.bolt,
  'diamond': Icons.diamond,
  'shield': Icons.shield,
  'verified': Icons.verified,
  'favorite': Icons.favorite,
  'local_fire_department': Icons.local_fire_department,
  'emoji_events': Icons.emoji_events,
  'military_tech': Icons.military_tech,
  'rocket_launch': Icons.rocket_launch,
  'pets': Icons.pets,
  'code': Icons.code,
  'brush': Icons.brush,
  'music_note': Icons.music_note,
  'sports_esports': Icons.sports_esports,
  'gps_fixed': Icons.gps_fixed,
  'celebration': Icons.celebration,
  'support_agent': Icons.support_agent,
  'handshake': Icons.handshake,
  'bug_report': Icons.bug_report,
  'visibility': Icons.visibility,
  'nightlight': Icons.nightlight,
  'wb_sunny': Icons.wb_sunny,
  'ac_unit': Icons.ac_unit,
  'eco': Icons.eco,
  'sailing': Icons.sailing,
  'redeem': Icons.redeem,
  'savings': Icons.savings,
  'casino': Icons.casino,
  'style': Icons.style,
  'collections_bookmark': Icons.collections_bookmark,
  'skull': Icons.dangerous,
  'flash_on': Icons.flash_on,
  'whatshot': Icons.whatshot,
  'stars': Icons.stars,
  'grade': Icons.grade,
  'crown': Icons.workspace_premium_outlined,
};

/// Badge animations.
const kBadgeAnims = [('none', 'None'), ('shine', 'Light sweep'), ('pulse', 'Pulsing glow'), ('shimmer', 'Moving gradient'), ('rainbow', 'Rainbow'), ('breathe', 'Breathing')];

/// A badge drawn from its style: {icon, iconColor, textColor, bg: [colours],
/// angle, border, glow, anim, text}. Without an icon name, the badge's
/// picture link or letters are used.
class StyledBadge extends StatefulWidget {
  const StyledBadge({super.key, required this.def, this.compact = false});
  final Map def;
  final bool compact;
  @override
  State<StyledBadge> createState() => _StyledBadgeState();
}

class _StyledBadgeState extends State<StyledBadge> with SingleTickerProviderStateMixin {
  AnimationController? _c;

  String get _anim => '${(widget.def['style'] as Map?)?['anim'] ?? 'none'}';

  void _sync() {
    final on = _anim != 'none';
    if (on && _c == null) {
      _c = AnimationController(vsync: this, duration: Duration(milliseconds: _anim == 'pulse' || _anim == 'breathe' ? 1800 : 2600))..repeat();
    } else if (!on && _c != null) {
      _c!.dispose();
      _c = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(StyledBadge old) {
    super.didUpdateWidget(old);
    if (old.def['style'] != widget.def['style']) {
      _c?.dispose();
      _c = null;
      _sync();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = Map<String, dynamic>.from((widget.def['style'] as Map?) ?? const {});
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final c = _c;
    if (c == null || reduce) return _paint(st, 0.35);
    return AnimatedBuilder(animation: c, builder: (context, _) => _paint(st, c.value));
  }

  Widget _paint(Map<String, dynamic> st, double t) {
    final d = widget.def;
    final compact = widget.compact;
    final h = compact ? 20.0 : 26.0;
    final base = badgeHex(d['color']) ?? const Color(0xFFFF4655);
    var bg = [for (final x in (st['bg'] is List ? st['bg'] as List : const [])) badgeHex(x)].whereType<Color>().toList();
    if (bg.isEmpty) bg = [base.withValues(alpha: 0.35), base.withValues(alpha: 0.18)];
    if (bg.length == 1) bg = [bg.first, bg.first];
    final textC = badgeHex(st['textColor']) ?? Colors.white;
    final iconC = badgeHex(st['iconColor']) ?? textC;
    final border = badgeHex(st['border']) ?? base;
    final glow = badgeHex(st['glow']);
    final angle = ((st['angle'] as num?) ?? 0).toDouble() * math.pi / 180;
    final anim = '${st['anim'] ?? 'none'}';
    final text = '${(st['text'] ?? '').toString().isNotEmpty ? st['text'] : d['name']}'.toUpperCase();
    final iconName = '${st['icon'] ?? ''}';
    final picture = '${d['icon'] ?? ''}', letters = '${d['label'] ?? ''}';

    // The background, moved by the animation.
    var colors = bg;
    if (anim == 'rainbow') {
      colors = [for (var i = 0; i < 4; i++) HSVColor.fromAHSV(1, ((t * 360) + i * 70) % 360, 0.75, 0.95).toColor()];
    }
    final dir = Offset(math.cos(angle), math.sin(angle));
    final slide = anim == 'shine' || anim == 'shimmer' ? (-1.6 + 3.2 * t) : 0.0;
    final gradient = LinearGradient(
      begin: Alignment(-dir.dx + (anim == 'shimmer' ? slide : 0), -dir.dy),
      end: Alignment(dir.dx + (anim == 'shimmer' ? slide : 0), dir.dy),
      colors: colors,
      tileMode: anim == 'shimmer' ? TileMode.mirror : TileMode.clamp,
    );
    final pulse = anim == 'pulse' || anim == 'breathe' ? (math.sin(t * math.pi * 2) + 1) / 2 : 0.5;
    final glowC = glow ?? (anim == 'pulse' ? border : null);
    Widget icon = const SizedBox.shrink();
    if (kBadgeIcons[iconName] != null) {
      icon = Padding(padding: const EdgeInsets.only(right: 4), child: Icon(kBadgeIcons[iconName], size: compact ? 13 : 16, color: iconC));
    } else if (picture.isNotEmpty) {
      icon = Padding(padding: const EdgeInsets.only(right: 4), child: webImage(picture, width: h - 6, height: h - 6, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()));
    } else if (letters.isNotEmpty) {
      icon = Padding(padding: const EdgeInsets.only(right: 4), child: Text(letters, style: VText.d(compact ? 11 : 13, weight: FontWeight.w900, color: iconC)));
    }
    Widget chip = Container(
      height: h,
      padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 10),
      decoration: ShapeDecoration(
        shape: cutShape(cut: 5, side: BorderSide(color: border, width: 1)),
        gradient: gradient,
        shadows: glowC == null ? null : [BoxShadow(color: glowC.withValues(alpha: 0.3 + 0.35 * pulse), blurRadius: 8 + 6 * pulse)],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        icon,
        Text(text, style: VText.d(compact ? 11 : 13, weight: FontWeight.w900, color: textC)),
      ]),
    );
    if (anim == 'shine') {
      // A bright band sweeping across.
      chip = ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (r) => LinearGradient(
          begin: Alignment(-1.6 + 3.2 * t - 0.35, -0.4),
          end: Alignment(-1.6 + 3.2 * t + 0.35, 0.4),
          colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.55), Colors.white.withValues(alpha: 0)],
        ).createShader(r),
        child: chip,
      );
    }
    if (anim == 'breathe') chip = Transform.scale(scale: 0.97 + 0.05 * pulse, child: chip);
    return Tooltip(message: '${d['name']}${'${d['description'] ?? ''}'.isEmpty ? '' : ': ${d['description']}'}', child: chip);
  }
}
