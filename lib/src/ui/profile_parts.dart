// VALOWISH 37.0: the pieces a profile is made of, the same on Overview, VALORANT
// and Cards: colored tiles, item cards, tabs with icons, rank plates and matches.
import 'package:flutter/material.dart';

import '../data/catalog.dart' show Item;
import '../data/json_util.dart';
import '../data/perf.dart' show liteEffects;
import '../engine/engine.dart' show fmt;
import 'cosmetics.dart' show itemColor;
import 'match_screen.dart' show queueName;
import 'net_image.dart';
import 'notices_screen.dart' show agoText;
import 'skin_page.dart' show openSkin;
import 'theme.dart';
import 'widgets.dart';

/// A number with its name, on a soft color.
class ProfileTile extends StatelessWidget {
  const ProfileTile(this.label, this.value, {super.key, this.icon, this.image = '', required this.color, this.sub = '', this.onTap, this.small = false});
  final String label, sub, image;
  final Widget value;
  final IconData? icon;
  final Color color;
  final VoidCallback? onTap;
  final bool small;

  static Widget number(String t, {double size = 23}) => Text(t, style: VText.d(size, weight: FontWeight.w900));

  @override
  Widget build(BuildContext context) {
    final mark = image.isNotEmpty ? SizedBox(width: small ? 18 : 24, height: small ? 18 : 24, child: webImage(image)) : icon != null ? Icon(icon, size: small ? 17 : 22, color: color) : null;
    final name = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700, color: VColors.muted));
    final v = FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: value);
    final under = sub.isEmpty ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w600, color: VColors.muted));
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 9, side: BorderSide(color: color.withValues(alpha: 0.4))),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color.withValues(alpha: 0.2), VColors.panel])),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: small ? const EdgeInsets.fromLTRB(11, 9, 9, 9) : const EdgeInsets.fromLTRB(12, 11, 12, 11),
            child: small
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [if (mark != null) ...[mark, const SizedBox(width: 6)], Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: name))]),
                    const SizedBox(height: 3),
                    v,
                    if (under != null) under,
                  ])
                : Row(children: [
                    if (mark != null) ...[mark, const SizedBox(width: 10)],
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, v, if (under != null) under])),
                  ]),
          ),
        ),
      ),
    );
  }
}

/// Tiles in equal columns: [phone] on a phone, [wide] on a big screen.
class TileGrid extends StatelessWidget {
  const TileGrid(this.tiles, {super.key, this.phone = 2, this.tablet = 3, this.wide = 6});
  final List<Widget> tiles;
  final int phone, tablet, wide;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final max = c.maxWidth >= 900 ? wide : c.maxWidth >= 520 ? tablet : phone;
        final rows = <Widget>[];
        for (var i = 0; i < tiles.length; i += max) {
          final l = tiles.sublist(i, (i + max).clamp(0, tiles.length));
          if (rows.isNotEmpty) rows.add(const SizedBox(height: 8));
          rows.add(IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // A last row that isn't full keeps the same width, unless it is the only one.
              for (var k = 0; k < (tiles.length < max ? l.length : max); k++) ...[if (k > 0) const SizedBox(width: 8), Expanded(child: k < l.length ? l[k] : const SizedBox())],
            ]),
          ));
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
      });
}

/// The big tabs of a profile page.
class ProfileTabs extends StatelessWidget {
  const ProfileTabs(this.tabs, {super.key, required this.value, required this.onChanged});
  final List<(String, String, IconData)> tabs;
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 11, side: const BorderSide(color: VColors.line))),
        child: LayoutBuilder(builder: (context, c) {
          Widget one((String, String, IconData) t) {
            final on = value == t.$1;
            return Builder(builder: (context) => Material(
              color: Colors.transparent,
              shape: cutShape(cut: 8),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  onChanged(t.$1);
                  // Only the bar moves, not the page.
                  final bar = Scrollable.maybeOf(context, axis: Axis.horizontal), box = context.findRenderObject();
                  if (bar != null && box != null) bar.position.ensureVisible(box, alignment: 0.5, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 13),
                  decoration: ShapeDecoration(color: on ? VColors.red : Colors.transparent, shape: cutShape(cut: 8)),
                  child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(t.$3, size: 17, color: on ? Colors.white : VColors.muted),
                    const SizedBox(width: 7),
                    Flexible(child: Text(t.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(16, weight: FontWeight.w900, color: on ? Colors.white : VColors.text))),
                  ]),
                ),
              ),
            ));
          }

          // Few enough to share the width: no scrolling.
          if (c.maxWidth / tabs.length >= 128) return Row(children: [for (final t in tabs) Expanded(child: one(t))]);
          return SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
              // The one you pick moves into the middle.
              for (final t in tabs)
                one(t),
            ]));
        }),
      );
}

/// A cosmetic's picture in its own shape: a title as its words, a player card
/// whole on its own banner, anything else as it is.
class ItemArt extends StatelessWidget {
  const ItemArt(this.it, {super.key, this.tall = false});
  final Item it;
  final bool tall;
  @override
  Widget build(BuildContext context) {
    if (it.kind == 'playertitles' || it.kind == 'titles') {
      return Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(it.known ? it.name.toUpperCase() : 'TITLE', maxLines: 1, style: VText.d(19, weight: FontWeight.w900, color: VColors.gold))),
      );
    }
    if (it.icon.isEmpty) return Center(child: Icon(Icons.image_outlined, color: itemColor(it).withValues(alpha: 0.5)));
    if (tall) return Center(child: webImage(it.icon, fit: BoxFit.cover));
    if (it.kind == 'playercards') {
      return ClipRect(
        child: Stack(fit: StackFit.expand, children: [
          if (it.hero.isNotEmpty) ...[webImage(it.hero, fit: BoxFit.cover), const ColoredBox(color: Color(0x99080C11))],
          Center(child: webImage(it.icon, fit: BoxFit.contain)),
        ]),
      );
    }
    return Center(child: webImage(it.icon, fit: BoxFit.contain));
  }
}

/// Any cosmetic as a card in its edition color.
class ItemCard extends StatelessWidget {
  const ItemCard(this.id, {super.key, this.line, this.was, this.off, this.number, this.note = '', this.tall = false});
  final String id, note;

  /// Under the name (a price); the weapon when null.
  final String? line;
  final String? was, off;
  final int? number;
  final bool tall;

  @override
  Widget build(BuildContext context) {
    final it = AppScope.of(context).catalog.item(id);
    final c = itemColor(it);
    final under = line ?? (it.weapon.isNotEmpty && !id.contains(':') ? it.weapon : '');
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 11, side: BorderSide(color: c.withValues(alpha: 0.6))),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.28), VColors.panel2])),
        child: InkWell(
          onTap: it.known ? () => openSkin(context, id) : null,
          child: Stack(fit: StackFit.expand, children: [
            Padding(
              padding: EdgeInsets.fromLTRB(tall ? 7 : 11, tall ? 7 : 11, tall ? 7 : 11, 9),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: ItemArt(it, tall: tall)),
                const SizedBox(height: 6),
                Text(it.known ? it.name : 'Loading…', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                if (under.isNotEmpty || was != null)
                  Row(children: [
                    Flexible(child: Text(under, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700, color: line == null ? VColors.muted : VColors.gold))),
                    if (was != null) ...[const SizedBox(width: 6), Text(was!, style: VText.b(12, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough))],
                  ]),
                if (note.isNotEmpty) Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
              ]),
            ),
            if (number != null)
              Positioned(
                left: 0,
                top: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  color: number! <= 3 ? VColors.red : const Color(0xE6101720),
                  child: Text('$number', style: VText.d(16, weight: FontWeight.w900, color: Colors.white)),
                ),
              ),
            if (off != null)
              Positioned(
                right: 8,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: ShapeDecoration(color: VColors.green, shape: cutShape(cut: 4)),
                  child: Text(off!, style: VText.d(14, weight: FontWeight.w900, color: Colors.black)),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Item cards in columns, a page at a time so long lists stay light.
class ItemGrid extends StatefulWidget {
  const ItemGrid(this.count, this.builder, {super.key, this.tall = false, this.big = false, this.page = 36});
  final int count, page;
  final Widget Function(int i) builder;
  final bool tall, big;
  @override
  State<ItemGrid> createState() => _ItemGridState();
}

class _ItemGridState extends State<ItemGrid> {
  late int shown = widget.page;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final cols = (box.maxWidth / (widget.tall ? 128 : widget.big ? 236 : 176)).floor().clamp(widget.tall ? 3 : 2, 8);
        final n = widget.count < shown ? widget.count : shown;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GridView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 9, crossAxisSpacing: 9, mainAxisExtent: widget.tall ? 214 : widget.big ? 166 : 146),
            itemCount: n,
            itemBuilder: (_, i) => widget.builder(i),
          ),
          if (widget.count > n)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: OutlinedButton(onPressed: () => setState(() => shown += widget.page * 2), child: Text('SHOW ${(widget.count - n).clamp(0, widget.page * 2)} MORE OF ${widget.count - n}')),
            ),
        ]);
      });
}

/// A rank with its icon.
class RankPlate extends StatelessWidget {
  const RankPlate(this.label, {super.key, required this.icon, required this.name, this.sub = '', this.color = VColors.red, this.onTap});
  final String label, icon, name, sub;
  final Color color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        shape: cutShape(cut: 11, side: BorderSide(color: color.withValues(alpha: 0.5))),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color.withValues(alpha: 0.24), VColors.panel])),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
              child: Row(children: [
                SizedBox(width: 46, height: 46, child: icon.isEmpty ? const Icon(Icons.help_outline, color: VColors.muted, size: 30) : webImage(icon)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700, color: VColors.muted)),
                    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(name, maxLines: 1, style: VText.d(20, weight: FontWeight.w900))),
                    if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w600, color: VColors.muted)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// One finished match: its map behind, the agent, the score and the rank rating.
class MatchTile extends StatelessWidget {
  const MatchTile(this.m, {super.key, this.who = '', this.onTap});
  final Map m;

  /// Whose match, when several accounts are together.
  final String who;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final won = m['won'];
    final c = won == true ? VColors.green : won == false ? VColors.red : VColors.muted;
    final at = DateTime.tryParse('${m['date'] ?? ''}');
    final rr = m['rr'] as num?;
    final q = '${m['queue'] ?? ''}';
    return Material(
      color: const Color(0xFF10161D),
      shape: cutShape(cut: 11, side: BorderSide(color: c.withValues(alpha: 0.45))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 78,
          child: Stack(fit: StackFit.expand, children: [
            if ('${m['mapArt'] ?? ''}'.isNotEmpty) webImage('${m['mapArt']}', fit: BoxFit.cover),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xF00A0F15), Color(0xA60A0F15), Color(0xE00A0F15)]))),
            Row(children: [
              Container(width: 5, color: c),
              const SizedBox(width: 10),
              SizedBox(width: 50, height: 50, child: '${m['agentIcon'] ?? ''}'.isEmpty ? const Icon(Icons.person_outline, color: Colors.white38) : webImage('${m['agentIcon']}')),
              const SizedBox(width: 11),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: won == true ? 'Victory' : won == false ? 'Defeat' : 'Match', style: VText.d(19, weight: FontWeight.w900, color: won == null ? Colors.white : c)),
                      TextSpan(text: '  ${m['score'] ?? ''}', style: VText.d(19, weight: FontWeight.w900, color: Colors.white)),
                    ]),
                    maxLines: 1,
                  ),
                  Text([if (who.isNotEmpty) who, '${m['map'] ?? ''}', if (at != null) agoText(at), if (q.isNotEmpty) _nice(queueName(q))].where((x) => x.isNotEmpty).join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: Colors.white70)),
                ]),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 86,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  FittedBox(fit: BoxFit.scaleDown, child: Text('${m['k'] ?? 0} / ${m['d'] ?? 0} / ${m['a'] ?? 0}', style: VText.d(18, weight: FontWeight.w900, color: Colors.white))),
                  Text('${m['acs'] ?? 0} ACS', maxLines: 1, style: VText.b(12, color: Colors.white70)),
                ]),
              ),
              if (rr != null)
                SizedBox(
                  width: 58,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if ('${m['tierIcon'] ?? ''}'.isNotEmpty) SizedBox(width: 27, height: 27, child: webImage('${m['tierIcon']}')),
                    Text('${rr >= 0 ? '+' : ''}$rr', style: VText.d(16, weight: FontWeight.w900, color: rr >= 0 ? VColors.green : VColors.red)),
                  ]),
                )
              else
                const SizedBox(width: 14),
            ]),
          ]),
        ),
      ),
    );
  }

  static String _nice(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();
}

/// A bar that says how far along something is.
class ProgressLine extends StatelessWidget {
  const ProgressLine(this.value, {super.key, this.color = VColors.red, this.height = 7});
  final double value, height;
  final Color color;
  @override
  Widget build(BuildContext context) => ClipPath(
        clipper: ShapeBorderClipper(shape: cutShape(cut: height / 2)),
        child: SizedBox(
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            const ColoredBox(color: VColors.panel2),
            FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: value.clamp(0, 1).toDouble(), child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [color.withValues(alpha: 0.65), color])))),
          ]),
        ),
      );
}

/// Rows of a list (acts, agents, maps, purchases) on one panel.
class ProfileRows extends StatelessWidget {
  const ProfileRows(this.rows, {super.key});
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Column(children: [
          for (final (i, r) in rows.indexed) ...[if (i > 0) const Divider(height: 1, color: VColors.line), Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: r)],
        ]),
      );
}

/// Nothing to show, and why.
class ProfileEmpty extends StatelessWidget {
  const ProfileEmpty(this.icon, this.title, this.text, {super.key});
  final IconData icon;
  final String title, text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        child: Column(children: [
          Icon(icon, size: 42, color: VColors.dim),
          const SizedBox(height: 10),
          Text(title, textAlign: TextAlign.center, style: VText.d(22, weight: FontWeight.w900)),
          const SizedBox(height: 3),
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: Text(text, textAlign: TextAlign.center, style: VText.b(14, color: VColors.muted))),
        ]),
      );
}

/// A Riot account's player card, banner, name and rank.
class AccountPlate extends StatelessWidget {
  const AccountPlate(this.a, {super.key, this.on = false, this.onTap, this.height = 96, this.ranks = true, this.name = '', this.foot});
  final Map a;

  /// Buttons under the plate.
  final Widget? foot;
  final bool on, ranks;
  final VoidCallback? onTap;
  final double height;
  final String name;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final g = asMap(a['gear']), r = asMap(asMap(a['stats'])['rank']);
    final card = s.catalog.item('playercards:${'${g['card'] ?? ''}'.toLowerCase()}');
    final rid = name.isNotEmpty ? name : '${a['riotId'] ?? 'Riot account'}', i = rid.lastIndexOf('#');
    final level = g['level'] is num && (g['level'] as num) > 0 ? g['level'] : null;
    final at = DateTime.tryParse('${a['at'] ?? ''}');
    final pic = height * 0.6;
    Widget rank(String label, String icon, String name) => SizedBox(
          width: 74,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            SizedBox(width: height * 0.38, height: height * 0.38, child: icon.isEmpty ? const Icon(Icons.help_outline, color: Colors.white38) : webImage(icon)),
            FittedBox(fit: BoxFit.scaleDown, child: Text(name, maxLines: 1, style: VText.b(12, weight: FontWeight.w800, color: Colors.white))),
            Text(label, style: VText.b(11, color: Colors.white60)),
          ]),
        );
    return Material(
      color: const Color(0xFF10161D),
      shape: cutShape(cut: 13, side: BorderSide(color: on ? VColors.red : VColors.lineHi, width: on ? 1.8 : 1)),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            if (card.known && card.hero.isNotEmpty) webImage(card.hero, fit: BoxFit.cover),
            DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [const Color(0xEB0A0F15), const Color(0x990A0F15), on ? const Color(0xCC3A0F16) : const Color(0xCC0A0F15)]))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: Row(children: [
                Container(
                  width: pic,
                  height: pic,
                  decoration: BoxDecoration(border: Border.all(color: VColors.red, width: 2)),
                  child: card.known && card.small.isNotEmpty ? webImage(card.small, fit: BoxFit.cover) : const ColoredBox(color: Color(0xFF151C25), child: Icon(Icons.person_outline, color: Colors.white38)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(i < 0 ? rid : rid.substring(0, i), maxLines: 1, style: VText.d(21, weight: FontWeight.w900, color: Colors.white))),
                    Text([if (i >= 0) rid.substring(i), if (a['region'] != null) '${a['region']}'.toUpperCase()].join('  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: Colors.white70)),
                    if (level != null) Text('Level $level', maxLines: 1, style: VText.b(12, color: Colors.white70)),
                    if (at != null && height >= 100) Text('Updated ${agoText(at)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11.5, color: Colors.white54)),
                  ]),
                ),
                if (r.isNotEmpty) ...[
                  rank('Now', '${r['icon'] ?? ''}', '${r['name'] ?? 'Unranked'}'),
                  if (ranks) rank('Peak', '${r['peakIcon'] ?? ''}', '${r['peakName'] ?? 'None'}'),
                ],
              ]),
            ),
            if (on && !liteEffects) const Positioned(left: 0, right: 0, bottom: 0, height: 3, child: ColoredBox(color: VColors.red)),
          ]),
        ),
        ),
        if (foot != null) foot!,
      ]),
    );
  }
}

String vpLine(num? v) => v == null ? '' : '${fmt(v.round())} VP';
