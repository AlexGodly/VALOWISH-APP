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

/// Icons a badge can use, by name, in the groups of the badge maker.
const kBadgeIconGroups = <String, Map<String, IconData>>{
  'Prestige': {
    'workspace_premium': Icons.workspace_premium,
    'crown': Icons.workspace_premium_outlined,
    'emoji_events': Icons.emoji_events,
    'military_tech': Icons.military_tech,
    'diamond': Icons.diamond,
    'star': Icons.star,
    'stars': Icons.stars,
    'grade': Icons.grade,
    'auto_awesome': Icons.auto_awesome,
    'verified': Icons.verified,
    'verified_user': Icons.verified_user,
    'shield': Icons.shield,
    'gpp_good': Icons.gpp_good,
    'local_police': Icons.local_police,
    'castle': Icons.castle,
    'fort': Icons.fort,
    'looks_one': Icons.looks_one,
    'thumb_up': Icons.thumb_up,
    'trending_up': Icons.trending_up,
    'hotel_class': Icons.hotel_class,
  },
  'Game': {
    'sports_esports': Icons.sports_esports,
    'videogame_asset': Icons.videogame_asset,
    'gps_fixed': Icons.gps_fixed,
    'my_location': Icons.my_location,
    'center_focus': Icons.center_focus_strong,
    'skull': Icons.dangerous,
    'colorize': Icons.colorize,
    'hardware': Icons.hardware,
    'construction': Icons.construction,
    'swords': Icons.sports_martial_arts,
    'kabaddi': Icons.sports_kabaddi,
    'casino': Icons.casino,
    'style': Icons.style,
    'extension': Icons.extension,
    'flag': Icons.flag,
    'sports_score': Icons.sports_score,
    'timer': Icons.timer,
    'headset': Icons.headset_mic,
    'keyboard': Icons.keyboard,
    'mouse': Icons.mouse,
    'smart_toy': Icons.smart_toy,
    'visibility': Icons.visibility,
    'visibility_off': Icons.visibility_off,
    'map': Icons.map,
  },
  'Energy': {
    'bolt': Icons.bolt,
    'flash_on': Icons.flash_on,
    'local_fire_department': Icons.local_fire_department,
    'whatshot': Icons.whatshot,
    'rocket_launch': Icons.rocket_launch,
    'speed': Icons.speed,
    'electric_bolt': Icons.electric_bolt,
    'flare': Icons.flare,
    'blur_on': Icons.blur_on,
    'cyclone': Icons.cyclone,
    'volcano': Icons.volcano,
    'tsunami': Icons.tsunami,
    'storm': Icons.thunderstorm,
    'science': Icons.science,
    'biotech': Icons.biotech,
    'all_inclusive': Icons.all_inclusive,
  },
  'Nature': {
    'nightlight': Icons.nightlight,
    'wb_sunny': Icons.wb_sunny,
    'ac_unit': Icons.ac_unit,
    'eco': Icons.eco,
    'local_florist': Icons.local_florist,
    'spa': Icons.spa,
    'park': Icons.park,
    'forest': Icons.forest,
    'water_drop': Icons.water_drop,
    'cloud': Icons.cloud,
    'pets': Icons.pets,
    'cruelty_free': Icons.cruelty_free,
    'flutter_dash': Icons.flutter_dash,
    'hive': Icons.hive,
    'landscape': Icons.landscape,
    'public': Icons.public,
    'dark_mode': Icons.dark_mode,
    'grass': Icons.grass,
  },
  'People': {
    'favorite': Icons.favorite,
    'handshake': Icons.handshake,
    'support_agent': Icons.support_agent,
    'groups': Icons.groups,
    'diversity': Icons.diversity_3,
    'psychology': Icons.psychology,
    'mood': Icons.mood,
    'sick': Icons.sick,
    'theater': Icons.theater_comedy,
    'celebration': Icons.celebration,
    'cake': Icons.cake,
    'redeem': Icons.redeem,
    'volunteer': Icons.volunteer_activism,
    'campaign': Icons.campaign,
    'school': Icons.school,
    'waving_hand': Icons.waving_hand,
    'front_hand': Icons.front_hand,
    'face': Icons.face_retouching_natural,
  },
  'Makers': {
    'code': Icons.code,
    'terminal': Icons.terminal,
    'bug_report': Icons.bug_report,
    'brush': Icons.brush,
    'palette': Icons.palette,
    'draw': Icons.draw,
    'music_note': Icons.music_note,
    'mic': Icons.mic,
    'videocam': Icons.videocam,
    'photo_camera': Icons.photo_camera,
    'movie': Icons.movie,
    'live_tv': Icons.live_tv,
    'edit_note': Icons.edit_note,
    'translate': Icons.translate,
    'build': Icons.build,
    'lightbulb': Icons.lightbulb,
  },
  'Things': {
    'savings': Icons.savings,
    'toll': Icons.toll,
    'key': Icons.key,
    'lock': Icons.lock,
    'collections_bookmark': Icons.collections_bookmark,
    'inventory': Icons.inventory_2,
    'shopping_bag': Icons.shopping_bag,
    'storefront': Icons.storefront,
    'sailing': Icons.sailing,
    'anchor': Icons.anchor,
    'flight': Icons.flight,
    'motorcycle': Icons.two_wheeler,
    'car': Icons.directions_car,
    'pizza': Icons.local_pizza,
    'ramen': Icons.ramen_dining,
    'coffee': Icons.coffee,
    'icecream': Icons.icecream,
    'soccer': Icons.sports_soccer,
    'basketball': Icons.sports_basketball,
    'hourglass': Icons.hourglass_full,
    'bookmark': Icons.bookmark,
    'push_pin': Icons.push_pin,
  },
};

final kBadgeIcons = <String, IconData>{for (final g in kBadgeIconGroups.values) ...g};

/// Badge animations.
const kBadgeAnims = [
  ('none', 'None'),
  ('shine', 'Light sweep'),
  ('pulse', 'Pulsing glow'),
  ('shimmer', 'Moving gradient'),
  ('rainbow', 'Rainbow'),
  ('breathe', 'Breathing'),
  // 42.0
  ('sparkle', 'Sparkles'),
  ('neon', 'Neon flicker'),
  ('chase', 'Light around the edge'),
  ('float', 'Floating'),
  ('icon', 'Icon swings'),
];
const kBadgeShapes = [('cut', 'VALOWISH'), ('hex', 'Pointed'), ('slant', 'Slanted'), ('ribbon', 'Ribbon'), ('ticket', 'Ticket'), ('round', 'Rounded'), ('pill', 'Pill'), ('square', 'Square')];
const kBadgePatterns = [('none', 'Plain'), ('gloss', 'Glass'), ('stripes', 'Stripes'), ('dots', 'Dots'), ('grid', 'Grid'), ('rays', 'Rays'), ('scan', 'Scan lines')];

/// The outline of a badge.
class BadgeShape extends ShapeBorder {
  const BadgeShape(this.kind, {this.line = Colors.transparent, this.width = 0, this.inner = false});
  final String kind;
  final Color line;
  final double width;

  /// A second, thinner line inside the first.
  final bool inner;

  Path path(Rect r) {
    final w = r.width, h = r.height, x = r.left, y = r.top;
    Path poly(List<(double, double)> p) => Path()..addPolygon([for (final o in p) Offset(x + o.$1, y + o.$2)], true);
    switch (kind) {
      case 'pill':
        return Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(h / 2)));
      case 'round':
        return Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(h * 0.26)));
      case 'square':
        return Path()..addRect(r);
      case 'hex':
        return poly([(h * 0.32, 0), (w - h * 0.32, 0), (w, h / 2), (w - h * 0.32, h), (h * 0.32, h), (0, h / 2)]);
      case 'slant':
        return poly([(h * 0.34, 0), (w, 0), (w - h * 0.34, h), (0, h)]);
      case 'ribbon':
        return poly([(0, 0), (w, 0), (w - h * 0.28, h / 2), (w, h), (0, h), (h * 0.28, h / 2)]);
      case 'ticket':
        final bite = h * 0.2;
        return Path.combine(
          PathOperation.difference,
          Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(h * 0.12))),
          Path()
            ..addOval(Rect.fromCircle(center: Offset(x, y + h / 2), radius: bite))
            ..addOval(Rect.fromCircle(center: Offset(x + w, y + h / 2), radius: bite)),
        );
      default:
        final c = h * 0.2;
        return poly([(0, 0), (w - c, 0), (w, c), (w, h), (c, h), (0, h - c)]);
    }
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => path(rect);
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => path(rect);
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (width <= 0) return;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = line;
    canvas.drawPath(path(rect.deflate(width / 2)), p);
    if (inner) {
      canvas.drawPath(
          path(rect.deflate(width + 1.8)),
          p
            ..strokeWidth = 0.8
            ..color = line.withValues(alpha: 0.65));
    }
  }

  @override
  ShapeBorder scale(double t) => this;
}

/// What is drawn over the background: a pattern, sparkles, a light on the edge.
class _BadgeLayer extends CustomPainter {
  _BadgeLayer({required this.pattern, required this.shape, required this.t, required this.anim, required this.light});
  final String pattern, anim;
  final BadgeShape shape;
  final double t;
  final Color light;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size, w = size.width, h = size.height;
    canvas.save();
    canvas.clipPath(shape.path(r));
    final p = Paint()..color = Colors.white.withValues(alpha: 0.13);
    switch (pattern) {
      case 'gloss':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h * 0.48), Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: 0.42), Colors.white.withValues(alpha: 0.06)]).createShader(Rect.fromLTWH(0, 0, w, h * 0.48)));
      case 'stripes':
        for (var x = -h; x < w + h; x += 9) {
          canvas.drawPath(
            Path()
              ..moveTo(x, h)
              ..lineTo(x + h, 0)
              ..lineTo(x + h + 4, 0)
              ..lineTo(x + 4, h)
              ..close(),
            p,
          );
        }
      case 'dots':
        for (var x = 3.0; x < w; x += 6) {
          for (var y = 3.0; y < h; y += 6) {
            canvas.drawCircle(Offset(x, y), 1, p..color = Colors.white.withValues(alpha: 0.2));
          }
        }
      case 'grid':
        for (var x = 0.0; x < w; x += 6) {
          canvas.drawRect(Rect.fromLTWH(x, 0, 0.7, h), p);
        }
        for (var y = 0.0; y < h; y += 6) {
          canvas.drawRect(Rect.fromLTWH(0, y, w, 0.7), p);
        }
      case 'rays':
        final c = Offset(h * 0.55, h / 2);
        for (var i = 0; i < 12; i++) {
          final a = i * math.pi / 6;
          canvas.drawPath(
            Path()
              ..moveTo(c.dx, c.dy)
              ..lineTo(c.dx + math.cos(a) * w * 1.5, c.dy + math.sin(a) * w * 1.5)
              ..lineTo(c.dx + math.cos(a + 0.24) * w * 1.5, c.dy + math.sin(a + 0.24) * w * 1.5)
              ..close(),
            p,
          );
        }
      case 'scan':
        for (var y = 0.0; y < h; y += 3) {
          canvas.drawRect(Rect.fromLTWH(0, y, w, 1), Paint()..color = Colors.black.withValues(alpha: 0.2));
        }
    }
    if (anim == 'sparkle') {
      for (var i = 0; i < 6; i++) {
        final life = (t + i / 6) % 1, a = math.sin(life * math.pi);
        final at = Offset(w * ((i * 0.37 + 0.09) % 1), h * ((i * 0.61 + 0.18) % 1)), z = h * 0.17 * a;
        final q = Paint()..color = light.withValues(alpha: 0.95 * a);
        canvas.drawPath(
          Path()
            ..moveTo(at.dx, at.dy - z)
            ..quadraticBezierTo(at.dx, at.dy, at.dx + z, at.dy)
            ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy + z)
            ..quadraticBezierTo(at.dx, at.dy, at.dx - z, at.dy)
            ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy - z),
          q,
        );
      }
    }
    canvas.restore();
    if (anim == 'chase') {
      for (final m in shape.path(r.deflate(0.8)).computeMetrics()) {
        final len = m.length, part = len * 0.24, from = t * len;
        final q = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.9
          ..strokeCap = StrokeCap.round
          ..color = light;
        canvas.drawPath(m.extractPath(from, math.min(from + part, len)), q);
        if (from + part > len) canvas.drawPath(m.extractPath(0, from + part - len), q);
      }
    }
  }

  @override
  bool shouldRepaint(_BadgeLayer old) => old.t != t || old.pattern != pattern || old.anim != anim || old.light != light || old.shape.kind != shape.kind;
}

/// A badge drawn from its style: {icon, iconColor, textColor, textColor2, bg:
/// [colours], angle, border, width, inner, glow, anim, speed, text, shape,
/// pattern, side, caps, font}. Without an icon name, the badge's picture link or
/// letters are used.
class StyledBadge extends StatefulWidget {
  const StyledBadge({super.key, required this.def, this.compact = false, this.scale = 1});
  final Map def;
  final bool compact;

  /// Bigger, for the badge maker.
  final double scale;
  @override
  State<StyledBadge> createState() => _StyledBadgeState();
}

class _StyledBadgeState extends State<StyledBadge> with SingleTickerProviderStateMixin {
  AnimationController? _c;

  Map get _style => (widget.def['style'] as Map?) ?? const {};
  String get _anim => '${_style['anim'] ?? 'none'}';

  void _sync() {
    final on = _anim != 'none';
    final speed = ((_style['speed'] as num?) ?? 1).toDouble().clamp(0.25, 4.0);
    final ms = switch (_anim) { 'pulse' || 'breathe' || 'icon' => 1800, 'float' || 'sparkle' || 'chase' => 2400, _ => 2600 };
    if (on && _c == null) {
      _c = AnimationController(vsync: this, duration: Duration(milliseconds: (ms / speed).round()))..repeat();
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
    final was = (old.def['style'] as Map?) ?? const {};
    if (was['anim'] != _style['anim'] || was['speed'] != _style['speed']) {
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
    final st = Map<String, dynamic>.from(_style);
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final c = _c;
    if (c == null || reduce) return _paint(st, 0.35);
    return AnimatedBuilder(animation: c, builder: (context, _) => _paint(st, c.value));
  }

  Widget _paint(Map<String, dynamic> st, double t) {
    final d = widget.def, compact = widget.compact, z = widget.scale;
    final h = (compact ? 20.0 : 26.0) * z, size = (compact ? 11.0 : 13.0) * z;
    final base = badgeHex(d['color']) ?? const Color(0xFFFF4655);
    var bg = [for (final x in (st['bg'] is List ? st['bg'] as List : const [])) badgeHex(x)].whereType<Color>().toList();
    if (bg.isEmpty) bg = [base.withValues(alpha: 0.35), base.withValues(alpha: 0.18)];
    if (bg.length == 1) bg = [bg.first, bg.first];
    final textC = badgeHex(st['textColor']) ?? Colors.white, text2 = badgeHex(st['textColor2']);
    final iconC = badgeHex(st['iconColor']) ?? textC;
    final border = badgeHex(st['border']) ?? base;
    final glow = badgeHex(st['glow']);
    final angle = ((st['angle'] as num?) ?? 0).toDouble() * math.pi / 180;
    final anim = '${st['anim'] ?? 'none'}', side = '${st['side'] ?? 'left'}', font = '${st['font'] ?? 'bold'}';
    var text = '${(st['text'] ?? '').toString().isNotEmpty ? st['text'] : d['name']}';
    if (st['caps'] != false) text = text.toUpperCase();
    final iconName = '${st['icon'] ?? ''}';
    final picture = '${d['icon'] ?? ''}', letters = '${d['label'] ?? ''}';

    // The background, moved by the animation.
    var colors = bg;
    if (anim == 'rainbow') {
      colors = [for (var i = 0; i < 4; i++) HSVColor.fromAHSV(1, ((t * 360) + i * 70) % 360, 0.75, 0.95).toColor()];
    }
    final dir = Offset(math.cos(angle), math.sin(angle));
    final slide = anim == 'shimmer' ? (-1.6 + 3.2 * t) : 0.0;
    final gradient = LinearGradient(
      begin: Alignment(-dir.dx + slide, -dir.dy),
      end: Alignment(dir.dx + slide, dir.dy),
      colors: colors,
      tileMode: anim == 'shimmer' ? TileMode.mirror : TileMode.clamp,
    );
    // Neon: mostly on, with a stutter now and then.
    final neon = (t > 0.62 && t < 0.65) || (t > 0.69 && t < 0.71) ? 0.25 : 1.0;
    final pulse = anim == 'pulse' || anim == 'breathe' ? (math.sin(t * math.pi * 2) + 1) / 2 : anim == 'neon' ? neon : 0.5;
    final glowC = glow ?? (anim == 'pulse' || anim == 'neon' ? border : null);
    final gap = 4.0 * z, mark = (compact ? 13.0 : 16.0) * z;
    Widget? icon;
    if (kBadgeIcons[iconName] != null) {
      icon = Icon(kBadgeIcons[iconName], size: mark, color: iconC);
    } else if (picture.isNotEmpty) {
      icon = webImage(picture, width: h - 6 * z, height: h - 6 * z, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink());
    } else if (letters.isNotEmpty) {
      icon = Text(letters, style: VText.d(size, weight: FontWeight.w900, color: iconC));
    }
    if (icon != null && anim == 'icon') icon = Transform.rotate(angle: math.sin(t * math.pi * 2) * 0.35, child: icon);
    final only = side == 'only' && icon != null;
    final style = switch (font) {
      'wide' => VText.d(size, weight: FontWeight.w900, spacing: 1.6 * z, color: textC),
      'thin' => VText.b(size - 0.5 * z, weight: FontWeight.w600, color: textC),
      'italic' => VText.d(size, weight: FontWeight.w900, color: textC).copyWith(fontStyle: FontStyle.italic),
      _ => VText.d(size, weight: FontWeight.w900, color: textC),
    };
    Widget words = Text(text, maxLines: 1, style: style);
    if (text2 != null) {
      words = ShaderMask(blendMode: BlendMode.srcIn, shaderCallback: (r) => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [textC, text2]).createShader(r), child: words);
    }
    final kind = '${st['shape'] ?? 'cut'}';
    final shape = BadgeShape(kind, line: anim == 'neon' ? border.withValues(alpha: neon) : border, width: ((st['width'] as num?) ?? 1).toDouble() * (z > 1 ? z * 0.8 : 1), inner: st['inner'] == true && !compact);
    final edge = switch (kind) { 'hex' || 'slant' => 4.0, 'ribbon' => 6.0, 'ticket' => 3.0, 'pill' => 2.0, _ => 0.0 } * z;
    final pattern = '${st['pattern'] ?? 'none'}';
    Widget chip = Container(
      height: h,
      padding: EdgeInsets.symmetric(horizontal: (only ? 5.0 : compact ? 7.0 : 10.0) * z + edge),
      decoration: ShapeDecoration(
        shape: shape,
        gradient: gradient,
        shadows: glowC == null ? null : [BoxShadow(color: glowC.withValues(alpha: anim == 'neon' ? 0.75 * neon : 0.3 + 0.35 * pulse), blurRadius: (8 + 6 * pulse) * z)],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null && side != 'right') icon,
        if (icon != null && side != 'right' && !only) SizedBox(width: gap),
        if (!only) words,
        if (icon != null && (side == 'right' || side == 'both')) ...[SizedBox(width: gap), icon],
      ]),
    );
    if (pattern != 'none' || anim == 'sparkle' || anim == 'chase') {
      final layer = _BadgeLayer(pattern: pattern, shape: shape, t: t, anim: anim, light: glow ?? Colors.white);
      chip = CustomPaint(foregroundPainter: layer, child: chip);
    }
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
    if (anim == 'float') chip = Transform.translate(offset: Offset(0, math.sin(t * math.pi * 2) * 1.6 * z), child: chip);
    return Tooltip(message: '${d['name']}${'${d['description'] ?? ''}'.isEmpty ? '' : ': ${d['description']}'}', child: chip);
  }
}
