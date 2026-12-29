// VALOWISH 41.0: the lobby look shared by Multiplayer and Live's party, after
// VALORANT's own lobby: tall banners, a play menu, one big button.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/perf.dart';
import 'net_image.dart';
import 'theme.dart';

/// The lobby's sky, cut by the two gold bands. Always dark, on every theme.
class LobbyBackdrop extends StatelessWidget {
  const LobbyBackdrop({super.key, required this.child, this.art = '', this.tint = const Color(0xFF1C6E7D)});
  final Widget child;
  final String art;
  final Color tint;
  @override
  Widget build(BuildContext context) => ClipPath(
        clipper: ShapeBorderClipper(shape: cutShape(cut: 18)),
        child: Stack(children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(tint, const Color(0xFF0B1220), 0.62)!, const Color(0xFF0C1826), Color.lerp(tint, const Color(0xFF07101B), 0.72)!]),
              ),
            ),
          ),
          if (art.isNotEmpty) Positioned.fill(child: Opacity(opacity: 0.28, child: webImage(art, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
          const Positioned.fill(child: CustomPaint(painter: _Bands())),
          child,
        ]),
      );
}

class _Bands extends CustomPainter {
  const _Bands();
  @override
  void paint(Canvas canvas, Size z) {
    final s = math.min(math.min(z.height, 620.0), z.width * 0.62);
    final dark = Paint()..color = const Color(0xD90A0D12), gold = Paint()..color = const Color(0xFFC9A866);
    final line = Paint()
      ..color = const Color(0xFFC9A866)
      ..strokeWidth = 1.4;
    // Top left.
    canvas.drawPath(Path()..addPolygon([Offset.zero, Offset(s * 0.5, 0), Offset(0, s * 0.5)], true), dark);
    canvas.drawLine(Offset(s * 0.5, 0), Offset(0, s * 0.5), line);
    canvas.drawPath(Path()..addPolygon([Offset(s * 0.42, 0), Offset(s * 0.5, 0), Offset(s * 0.42, s * 0.08), Offset(s * 0.34, s * 0.08)], true), gold);
    canvas.drawPath(Path()..addPolygon([Offset(s * 0.13, s * 0.29), Offset(s * 0.21, s * 0.29), Offset(0, s * 0.5), Offset(0, s * 0.42)], true), gold);
    // Bottom right.
    final x = z.width, y = z.height;
    canvas.drawPath(Path()..addPolygon([Offset(x, y), Offset(x - s * 0.34, y), Offset(x, y - s * 0.34)], true), dark);
    canvas.drawLine(Offset(x - s * 0.34, y), Offset(x, y - s * 0.34), line);
    canvas.drawPath(Path()..addPolygon([Offset(x - s * 0.34, y), Offset(x - s * 0.26, y), Offset(x - s * 0.19, y - s * 0.07), Offset(x - s * 0.27, y - s * 0.07)], true), gold);
  }

  @override
  bool shouldRepaint(_Bands old) => false;
}

Path _pennant(Size z, [double inset = 0]) {
  final tip = z.width * 0.42;
  return Path()
    ..moveTo(inset, inset == 0 ? 0 : z.height * 0.35)
    ..lineTo(inset, z.height - tip - inset * 0.4)
    ..lineTo(z.width / 2, z.height - inset * 1.4)
    ..lineTo(z.width - inset, z.height - tip - inset * 0.4)
    ..lineTo(z.width - inset, inset == 0 ? 0 : z.height * 0.35);
}

class _PennantClip extends CustomClipper<Path> {
  const _PennantClip();
  @override
  Path getClip(Size size) => _pennant(size)..close();
  @override
  bool shouldReclip(_PennantClip old) => false;
}

class _PennantLines extends CustomPainter {
  const _PennantLines(this.color, this.strong);
  final Color color;
  final bool strong;
  @override
  void paint(Canvas canvas, Size z) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strong ? 2 : 1.2
      ..color = color;
    canvas.drawPath(_pennant(z), p);
    canvas.drawPath(_pennant(z, 6), p..color = color.withValues(alpha: color.a * 0.45));
    canvas.drawRect(Rect.fromLTWH(0, 0, z.width, 3), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PennantLines old) => old.color != color || old.strong != strong;
}

/// One tall banner: someone in the party, or an empty place with a plus.
class LobbyBanner extends StatelessWidget {
  const LobbyBanner({super.key, this.art, this.name = '', this.line = '', this.status = '', this.statusColor = const Color(0xFF39D9A7), this.badge = '', this.top, this.corner, this.accent = const Color(0xFFDDE5EA), this.onTap});
  final Widget? art;
  final String name, line, status, badge;
  final Color statusColor, accent;
  final Widget? top, corner;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final empty = art == null;
    return Semantics(
      button: onTap != null,
      label: empty ? 'Invite someone' : '$name, $status',
      child: Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
        ClipPath(
          clipper: const _PennantClip(),
          child: Material(
            color: empty ? const Color(0xB3121B24) : const Color(0xFF121B24),
            child: InkWell(
              onTap: onTap,
              child: empty
                  ? Center(
                      child: Transform.rotate(
                        angle: math.pi / 4,
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(border: Border.all(color: Colors.white38), color: Colors.black26),
                          child: Transform.rotate(angle: math.pi / 4, child: const Icon(Icons.add, size: 17, color: Colors.white)),
                        ),
                      ),
                    )
                  : LayoutBuilder(builder: (context, box) {
                      final small = box.maxWidth < 104;
                      return Stack(fit: StackFit.expand, children: [
                        art!,
                        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0x00000000), Color(0xE6060A10), Color(0xF2060A10)], stops: [0, 0.42, 0.68, 1]))),
                        Positioned(
                          left: 6,
                          right: 6,
                          bottom: box.maxWidth * 0.36,
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            if (status.isNotEmpty) ...[
                              FittedBox(child: Text(status, style: VText.b(small ? 12 : 13, weight: FontWeight.w900, color: statusColor))),
                              Container(height: 2, margin: const EdgeInsets.symmetric(vertical: 5), color: statusColor),
                            ],
                            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(small ? 15 : 18, weight: FontWeight.w900, color: Colors.white)),
                            if (line.isNotEmpty) Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w600, color: const Color(0xFFE6C599))),
                            if (top != null) Padding(padding: const EdgeInsets.only(top: 5), child: top),
                          ]),
                        ),
                      ]);
                    }),
            ),
          ),
        ),
        IgnorePointer(child: CustomPaint(painter: _PennantLines(empty ? Colors.white30 : accent, !empty))),
        if (badge.isNotEmpty)
          Positioned(
            left: 0,
            right: 0,
            top: -10,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: const ShapeDecoration(color: Color(0xFF2B2018), shape: StadiumBorder(side: BorderSide(color: Color(0xFFE6C599)))),
                child: Text(badge, style: VText.b(12, weight: FontWeight.w800, color: const Color(0xFFF3E3C6))),
              ),
            ),
          ),
        if (corner != null) Positioned(right: 0, top: 4, child: corner!),
      ]),
    );
  }
}

/// The banners side by side like the game's lobby: the first one (you) in the
/// middle, the others behind it on both sides.
class LobbyBanners extends StatelessWidget {
  const LobbyBanners({super.key, required this.children, required this.height});
  final List<Widget> children;
  final double height;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final rings = (children.length / 2).floor();
        final wanted = height * 0.42;
        final w = math.min(wanted, box.maxWidth / (1 + (rings == 0 ? 0 : 2 * (1.06 + (rings - 1) * 0.56))));
        // Too many for a phone: a row that scrolls.
        if (w < 78) {
          final bw = math.min(118.0, box.maxWidth * 0.3);
          return SizedBox(
            height: height + 14,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
              itemCount: children.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) => SizedBox(width: bw, child: children[i]),
            ),
          );
        }
        final h = math.min(height, w * 2.55);
        final mid = box.maxWidth / 2;
        final placed = <Widget>[];
        for (var i = children.length - 1; i >= 0; i--) {
          final ring = (i + 1) ~/ 2, side = i.isOdd ? -1 : 1;
          final x = ring == 0 ? 0.0 : side * (w * 1.06 + (ring - 1) * w * 0.56);
          final drop = ring == 0 ? 0.0 : 14.0 + ring * 12;
          placed.add(Positioned(left: mid + x - w / 2, top: 12 + drop, width: w, height: h - drop - ring * 6, child: children[i]));
        }
        return SizedBox(height: h + 14, child: Stack(clipBehavior: Clip.none, children: placed));
      });
}

/// The picked mode with its picture; opens the play menu.
class LobbyMode extends StatelessWidget {
  const LobbyMode({super.key, required this.title, required this.sub, this.art, this.icon = '', this.onTap, this.height = 104});
  final String title, sub, icon;
  final Widget? art;
  final VoidCallback? onTap;
  final double height;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: Material(
          color: const Color(0xFF16202B),
          shape: Border.all(color: Colors.white30),
          clipBehavior: Clip.hardEdge,
          child: InkWell(
            onTap: onTap,
            child: Stack(fit: StackFit.expand, children: [
              if (art != null) art!,
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x1A000000), Color(0xD9080C12)]))),
              Positioned(
                left: 12,
                right: 10,
                bottom: 8,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (icon.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 8, bottom: 3), child: SizedBox.square(dimension: 26, child: webImage(icon))),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(title.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(22, weight: FontWeight.w900, color: Colors.white)),
                      if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w600, color: Colors.white70)),
                    ]),
                  ),
                  if (onTap != null) const Icon(Icons.unfold_more, size: 20, color: Colors.white70),
                ]),
              ),
            ]),
          ),
        ),
      );
}

/// A line of the lobby's menu: what it is, what it's set to, and an icon.
class LobbyRow extends StatelessWidget {
  const LobbyRow({super.key, required this.label, this.value = '', this.icon, this.trailing, this.onTap, this.danger = false});
  final String label, value;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;
  @override
  Widget build(BuildContext context) {
    final on = onTap != null || trailing != null;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: const Color(0xFA111922),
        clipBehavior: Clip.hardEdge,
        shape: const Border.fromBorderSide(BorderSide(color: Colors.white12)),
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: danger ? const Color(0xFFFF4655) : Colors.white70, width: 2))),
            padding: const EdgeInsets.fromLTRB(12, 5, 10, 5),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700, color: on ? Colors.white : Colors.white70)),
                  if (value.isNotEmpty) Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w600, color: const Color(0xFFE6C599))),
                ]),
              ),
              if (trailing != null) trailing! else if (icon != null) Icon(icon, size: 20, color: danger ? const Color(0xFFFF4655) : Colors.white70),
            ]),
          ),
        ),
      ),
    );
  }
}

/// FIND MATCH: the one big button, in its double frame.
class LobbyButton extends StatelessWidget {
  const LobbyButton({super.key, required this.label, this.sub = '', required this.onTap, this.color = const Color(0xFFFF4655), this.busy = false});
  final String label, sub;
  final VoidCallback? onTap;
  final Color color;
  final bool busy;
  @override
  Widget build(BuildContext context) {
    final on = onTap != null && !busy;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(border: Border.all(color: on ? Colors.white60 : Colors.white24), boxShadow: [if (on && !liteEffects) BoxShadow(color: color.withValues(alpha: 0.3), blurRadius: 24)]),
          child: Material(
            color: on ? color : const Color(0xFF26313C),
            child: InkWell(
              onTap: on ? onTap : null,
              child: SizedBox(
                height: 52,
                width: double.infinity,
                child: Center(
                  child: busy
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : FittedBox(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text(label, style: VText.d(24, weight: FontWeight.w900, color: on ? Colors.white : Colors.white54)))),
                ),
              ),
            ),
          ),
        ),
      ),
      if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(sub, textAlign: TextAlign.center, style: VText.b(13, weight: FontWeight.w700, color: Colors.white70))),
    ]);
  }
}

/// One thing to pick in the play menu.
class PlayChoice<T> {
  const PlayChoice(this.value, this.title, {this.sub = '', this.on = false, this.locked = false, this.image = '', this.icon});
  final T value;
  final String title, sub, image;
  final bool on, locked;
  final IconData? icon;
}

/// The game's play menu: headings with the modes under them, in its frame.
Future<T?> showPlayMenu<T>(BuildContext context, List<(String, List<PlayChoice<T>>)> groups, {double width = 440}) => showDialog<T>(
      context: context,
      builder: (c) => LobbyDialog(
        width: width,
        child: _PlayMenu<T>(groups),
      ),
    );

/// The choices, with a search when there are many (42.1).
class _PlayMenu<T> extends StatefulWidget {
  const _PlayMenu(this.groups);
  final List<(String, List<PlayChoice<T>>)> groups;
  @override
  State<_PlayMenu<T>> createState() => _PlayMenuState<T>();
}

class _PlayMenuState<T> extends State<_PlayMenu<T>> {
  String q = '';

  @override
  Widget build(BuildContext c) {
    final many = widget.groups.fold<int>(0, (a, g) => a + g.$2.length) > 12;
    final groups = q.isEmpty
        ? widget.groups
        : [
            for (final (name, l) in widget.groups) (name, name.toLowerCase().contains(q) ? l : [for (final x in l) if ('${x.title} ${x.sub}'.toLowerCase().contains(q)) x]),
          ];
    final none = groups.every((g) => g.$2.isEmpty);
    final list = ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 18), shrinkWrap: !many, children: [
          if (none) Padding(padding: const EdgeInsets.symmetric(vertical: 50), child: Text('Nothing called "$q"', textAlign: TextAlign.center, style: VText.b(15, color: Colors.white70, weight: FontWeight.w700))),
          for (final (name, l) in groups)
            if (l.isNotEmpty) ...[
              Padding(padding: const EdgeInsets.fromLTRB(4, 14, 0, 8), child: Text(name.toUpperCase(), style: VText.d(24, weight: FontWeight.w900, color: Colors.white))),
              for (final x in l)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: x.on ? const Color(0xFF33414E) : const Color(0xFF222D38),
                    clipBehavior: Clip.hardEdge,
                    child: InkWell(
                      onTap: x.locked ? null : () => Navigator.pop(c, x.value),
                      child: Stack(children: [
                        if (x.image.isNotEmpty) Positioned.fill(child: Opacity(opacity: x.locked ? 0.15 : 0.4, child: webImage(x.image, fit: BoxFit.cover, alignment: const Alignment(0, -0.35), errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          child: Row(children: [
                            if (x.icon != null) Padding(padding: const EdgeInsets.only(right: 12), child: Icon(x.icon, size: 20, color: Colors.white70)),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(x.title, style: VText.b(15, weight: FontWeight.w800, color: x.locked ? Colors.white38 : Colors.white)),
                                if (x.sub.isNotEmpty) Text(x.sub, style: VText.b(12, color: x.locked ? Colors.white30 : Colors.white70)),
                              ]),
                            ),
                            if (x.on) const Icon(Icons.check, color: Colors.white) else if (x.locked) const Icon(Icons.lock, size: 17, color: Colors.white38),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
            ],
        ]);
    if (!many) return list;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
        child: TextField(
          style: VText.b(15, color: Colors.white, weight: FontWeight.w700),
          cursorColor: Colors.white,
          onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
          onSubmitted: (_) {
            final first = [for (final g in groups) for (final x in g.$2) if (!x.locked) x].firstOrNull;
            if (q.isNotEmpty && first != null) Navigator.pop(c, first.value);
          },
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: const Color(0xFF1B2631),
            hintText: 'Search games',
            hintStyle: VText.b(15, color: Colors.white54),
            prefixIcon: const Icon(Icons.search, size: 20, color: Colors.white70),
            enabledBorder: const OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: Color(0xFF4A5B68))),
            focusedBorder: const OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: Colors.white, width: 1.4)),
          ),
        ),
      ),
      Expanded(child: list),
    ]);
  }
}

/// The frame of the lobby's windows, with a title and the crossed close button.
class LobbyDialog extends StatelessWidget {
  const LobbyDialog({super.key, required this.child, this.title = '', this.width = 440});
  final Widget child;
  final String title;
  final double width;
  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width, maxHeight: MediaQuery.sizeOf(context).height * 0.86),
          child: DecoratedBox(
            decoration: BoxDecoration(color: const Color(0xFF0F1A25), border: Border.all(color: const Color(0xFF6E7F8C), width: 1.4)),
            child: Theme(
              data: ThemeData.dark().copyWith(splashColor: Colors.white12),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (title.isEmpty) Center(child: Container(width: 92, height: 5, color: const Color(0xFF6E7F8C))),
                if (title.isNotEmpty)
                  Container(
                    color: const Color(0xFF3D4A54),
                    padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
                    child: Row(children: [
                      Expanded(child: Text(title.toUpperCase(), style: VText.d(24, weight: FontWeight.w900, color: Colors.white))),
                      IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
                    ]),
                  ),
                Flexible(child: child),
              ]),
            ),
          ),
        ),
      );
}
