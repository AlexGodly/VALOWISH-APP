// Rating items one after another: "Rate your items" (My Gear) and "Rate
// everything" (Collection), where you choose what to rate. Items you already
// rated (with this VALOWISH account or this Riot account) are left out, and
// SKIP and RATE sit right under the stars. BACK returns to the previous item
// (rated or skipped) and MY RATINGS lists what you rated so you can change it.
import 'package:flutter/material.dart';

import '../data/catalog.dart';
import '../data/ratings.dart';
import 'cosmetics.dart';
import 'ratings_view.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

const List<(String, String, IconData)> kRateKinds = [
  ('skins', 'Weapon skins', Icons.gps_fixed),
  ('buddies', 'Gun buddies', Icons.attachment),
  ('playercards', 'Player cards', Icons.badge_outlined),
  ('sprays', 'Sprays', Icons.format_paint_outlined),
  ('playertitles', 'Titles', Icons.title),
  ('flex', 'Flex', Icons.emoji_objects_outlined),
  ('bundles', 'Bundles', Icons.inventory_2_outlined),
];

/// One item at a time: art, name, stars, SKIP / RATE, then tags and a review.
class RateQueue extends StatefulWidget {
  const RateQueue({super.key, required this.kinds, this.ownedOnly = true, this.weapon = ''});
  final Set<String> kinds;
  final bool ownedOnly;
  /// Only skins of this weapon ('' = every weapon).
  final String weapon;
  @override
  State<RateQueue> createState() => _RateQueueState();
}

class _RateQueueState extends State<RateQueue> {
  double stars = 0;
  final tags = <String>{};
  final review = TextEditingController();
  final skipped = <String>{};
  bool sending = false;
  int done = 0;
  /// Items rated or skipped in this session, newest last (for BACK).
  final history = <String>[];
  /// The item shown instead of the next one in the queue (going back, or
  /// changing a rating from MY RATINGS).
  String? current;
  bool showRated = false;
  static const kTags = ['Clean', 'Flashy', 'Great sound', 'Great finisher', 'Worth it', 'Overrated', 'Underrated', 'Classic'];

  @override
  void dispose() {
    review.dispose();
    super.dispose();
  }

  void _reset() {
    stars = 0;
    tags.clear();
    review.clear();
  }

  void _open(String id) {
    _reset();
    current = id;
    stars = Ratings.instance.mine[id] ?? 0;
    skipped.remove(id);
    showRated = false;
  }

  void _back() {
    if (history.isEmpty) return;
    final id = history.removeLast();
    setState(() => _open(id));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    for (final k in widget.kinds) {
      s.catalog.ensure(k);
    }
    final signedIn = s.cloud.user != null;
    final riot = s.data.isRiotProfile ? s.riot.active?.puuid : null;
    if (signedIn) Ratings.instance.loadMine(riotPuuid: riot);
    return ListenableBuilder(
      listenable: Ratings.instance,
      builder: (context, _) {
        final pool = <Item>[
          for (final k in widget.kinds)
            for (final it in widget.ownedOnly ? [for (final id in s.data.owned) s.catalog.item(id)].where((x) => x.kind == k) : s.catalog.kind(k))
              if (!it.isDefault && (widget.weapon.isEmpty || k != 'skins' || it.weapon == widget.weapon)) it,
        ];
        final unrated = pool.where((x) => !Ratings.instance.rated(x.id)).toList();
        final queue = unrated.where((x) => !skipped.contains(x.id)).toList();
        final total = pool.length, ratedCount = total - unrated.length;
        Widget progress() => Row(children: [
              Text.rich(TextSpan(children: [TextSpan(text: '$ratedCount', style: VText.d(26, weight: FontWeight.w900, color: VColors.red)), TextSpan(text: '/$total rated', style: VText.b(14, weight: FontWeight.w700, color: VColors.muted))])),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(value: total == 0 ? 0 : ratedCount / total, minHeight: 6, backgroundColor: VColors.line, color: VColors.red),
                ),
              ),
              if (skipped.isNotEmpty) TextButton(onPressed: () => setState(skipped.clear), child: Text('Bring back ${skipped.length} skipped')),
            ]);
        final ratedItems = pool.where((x) => Ratings.instance.rated(x.id)).toList();
        Widget modes() => PremiumSwitch<bool>(
              segments: [
                ButtonSegment(value: false, icon: const Icon(Icons.star_half, size: 16), label: Text('To rate ${unrated.length}')),
                ButtonSegment(value: true, icon: const Icon(Icons.edit_note, size: 16), label: Text('My ratings ${ratedItems.length}')),
              ],
              selected: {showRated},
              onSelectionChanged: (v) => setState(() {
                showRated = v.first;
                if (showRated) current = null;
              }),
            );
        if (pool.isEmpty) {
          return Center(child: Padding(padding: const EdgeInsets.all(24), child: Muted(widget.ownedOnly ? 'Nothing owned here yet.' : 'Loading the catalog…')));
        }
        if (showRated) {
          // Everything you rated here, with your stars; tap one to change it.
          return ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 60 + MediaQuery.paddingOf(context).bottom), children: [
            progress(),
            const SizedBox(height: 10),
            modes(),
            const SizedBox(height: 10),
            if (ratedItems.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: EmptyPlate('You haven\'t rated anything here yet.'))),
            for (final r in ratedItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  color: VColors.panel2,
                  shape: cutShape(cut: 10, side: BorderSide(color: itemColor(r).withValues(alpha: 0.45))),
                  child: InkWell(
                    customBorder: cutShape(cut: 10),
                    onTap: () => setState(() => _open(r.id)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: Row(children: [
                        SizedBox(width: 72, height: 40, child: Art(r, height: 40)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(14, weight: FontWeight.w800)),
                            Text(kKindNames[r.kind] ?? r.kind, style: VText.b(12, color: VColors.muted)),
                          ]),
                        ),
                        Stars(Ratings.instance.mine[r.id] ?? 0, size: 16),
                        const SizedBox(width: 6),
                        const Icon(Icons.edit_outlined, size: 18, color: VColors.muted),
                      ]),
                    ),
                  ),
                ),
              ),
          ]);
        }
        if (queue.isEmpty && current == null) {
          return ListView(padding: const EdgeInsets.all(24), children: [
            progress(),
            const SizedBox(height: 10),
            modes(),
            if (history.isNotEmpty) Center(child: TextButton.icon(onPressed: _back, icon: const Icon(Icons.undo), label: const Text('Back to the last one'))),
            const SizedBox(height: 30),
            const Icon(Icons.emoji_events_outlined, size: 48, color: VColors.gold),
            const SizedBox(height: 8),
            Text(unrated.isEmpty ? 'Everything here is rated' : 'All done, ${skipped.length} skipped', textAlign: TextAlign.center, style: VText.d(22, weight: FontWeight.w900)),
            if (skipped.isNotEmpty) Center(child: TextButton(onPressed: () => setState(skipped.clear), child: const Text('Rate the skipped ones'))),
          ]);
        }
        final it = current != null ? s.catalog.item(current!) : queue.first;
        final changing = Ratings.instance.rated(it.id);
        final sum = Ratings.instance.of(it.id);
        Future<void> send() async {
          setState(() => sending = true);
          try {
            final text = [if (tags.isNotEmpty) tags.map((t) => '#${t.replaceAll(' ', '')}').join(' '), review.text.trim()].where((x) => x.isNotEmpty).join('\n');
            await Ratings.instance.rate(it.id, stars, text, s.cloud.displayName.isNotEmpty ? s.cloud.displayName : s.cloud.username, riotPuuid: riot);
            done++;
            showAppToast(changing ? 'Changed your rating of ${it.name}' : 'Rated ${it.name}');
            if (mounted) {
              setState(() {
                history.remove(it.id);
                history.add(it.id);
                current = null;
                _reset();
              });
            }
          } catch (e) {
            showAppToast(e is StateError ? e.message : 'Couldn\'t save your rating. Try again later.');
          } finally {
            if (mounted) setState(() => sending = false);
          }
        }

        // The item on a stage in its own colour, the stars next to it on a computer.
        final stage = Container(
          decoration: ShapeDecoration(
            shape: cutShape(cut: 16, side: BorderSide(color: itemColor(it).withValues(alpha: 0.7), width: 1.4)),
            gradient: RadialGradient(radius: 0.9, colors: [Color.alphaBlend(itemColor(it).withValues(alpha: 0.34), VColors.panel), VColors.panel2]),
          ),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(children: [
            Expanded(child: AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: SizedBox.expand(key: ValueKey(it.id), child: Art(it, height: 300)))),
            const SizedBox(height: 10),
            Text(it.name.toUpperCase(), maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.d(26, weight: FontWeight.w900)),
            Text(it.weapon.isNotEmpty ? it.weapon : kKindNames[it.kind] ?? it.kind, style: VText.b(13, weight: FontWeight.w700, color: VColors.muted)),
            if (sum != null) Text('${sum.average.toStringAsFixed(1)} stars from ${sum.count} rating${sum.count == 1 ? '' : 's'}', style: VText.b(13, weight: FontWeight.w700, color: VColors.gold)),
          ]),
        );
        final controls = <Widget>[
          if (changing)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: ShapeDecoration(shape: cutShape(cut: 6, side: BorderSide(color: VColors.gold.withValues(alpha: 0.6))), color: VColors.gold.withValues(alpha: 0.08)),
              child: Row(children: [
                const Icon(Icons.edit_note, size: 18, color: VColors.gold),
                const SizedBox(width: 6),
                Expanded(child: Text('You gave this ${fmtStars(Ratings.instance.mine[it.id] ?? 0)} stars. Pick new ones to change it.', style: VText.b(13, weight: FontWeight.w700, color: VColors.gold))),
              ]),
            ),
          const SizedBox(height: 10),
          Center(child: Stars(stars, size: 46, onTap: (v) => setState(() => stars = v))),
          Center(child: Text(stars == 0 ? 'Tap a star, or its left side for a half' : '${fmtStars(stars)} stars', style: VText.b(13, weight: FontWeight.w700, color: VColors.gold))),
          const SizedBox(height: 10),
          // Right under the stars, so you never have to scroll to them.
          Row(children: [
            SizedBox(
              width: 52,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), padding: EdgeInsets.zero),
                onPressed: sending || history.isEmpty ? null : _back,
                child: const Tooltip(message: 'Back to the previous item', child: Icon(Icons.undo)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                onPressed: sending ? null : () => setState(() {
                  if (!changing) skipped.add(it.id);
                  history.remove(it.id);
                  history.add(it.id);
                  current = null;
                  _reset();
                }),
                icon: Icon(changing ? Icons.close : Icons.skip_next),
                label: Text(changing ? 'Keep' : 'Skip'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                onPressed: stars == 0 || sending || !signedIn ? null : send,
                icon: sending ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check),
                label: Text(stars == 0 ? 'Pick stars' : changing ? 'Change to ${fmtStars(stars)}' : 'Rate ${fmtStars(stars)}'),
              ),
            ),
          ]),
          if (!signedIn) const Padding(padding: EdgeInsets.only(top: 6), child: Muted('Log in to your VALOWISH account (Settings → Account) to send ratings.', size: 12)),
          const SizedBox(height: 14),
          Text('Tags and review, if you want', style: VText.d(18, weight: FontWeight.w800)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final t in kTags) PremiumChip(label: Text(t), selected: tags.contains(t), onSelected: (v) => setState(() => v ? tags.add(t) : tags.remove(t))),
          ]),
          const SizedBox(height: 10),
          TextField(controller: review, maxLines: 3, maxLength: 280, decoration: const InputDecoration(hintText: 'Your review (optional)')),
          const Muted('One vote per VALOWISH account and per Riot account. Rating an item again changes your vote.', size: 12),
        ];
        return LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 900;
          final side = wide ? ((box.maxWidth - 1180) / 2).clamp(24.0, 600.0) : 16.0;
          return ListView(padding: EdgeInsets.fromLTRB(side, 16, side, 60 + MediaQuery.paddingOf(context).bottom), children: [
            progress(),
            const SizedBox(height: 12),
            modes(),
            const SizedBox(height: 14),
            if (wide)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 11, child: SizedBox(height: 460, child: stage)),
                const SizedBox(width: 24),
                Expanded(flex: 9, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: controls)),
              ])
            else ...[SizedBox(height: 280, child: stage), ...controls],
          ]);
        });
      },
    );
  }
}

/// Collection → Rate everything: choose what to rate, then go one by one.
class RateEverythingScreen extends StatefulWidget {
  const RateEverythingScreen({super.key});
  @override
  State<RateEverythingScreen> createState() => _RateEverythingScreenState();
}

class _RateEverythingScreenState extends State<RateEverythingScreen> {
  final kinds = <String>{'skins'};
  bool owned = true;
  int key = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: VColors.bg,
      appBar: AppBar(title: const Text('Rate everything')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final k in kRateKinds)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: PremiumChip(
                      avatar: Icon(k.$3, size: 16),
                      label: Text(k.$2.toUpperCase()),
                      selected: kinds.contains(k.$1),
                      onSelected: (v) => setState(() {
                        v ? kinds.add(k.$1) : kinds.remove(k.$1);
                        key++;
                      }),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 6),
            PremiumSwitch<bool>(
              segments: const [ButtonSegment(value: true, label: Text('What I own')), ButtonSegment(value: false, label: Text('Everything'))],
              selected: {owned},
              onSelectionChanged: (v) => setState(() {
                owned = v.first;
                key++;
              }),
            ),
          ]),
        ),
        Expanded(
          child: kinds.isEmpty
              ? const Center(child: Muted('Pick at least one category to rate.'))
              : RateQueue(key: ValueKey(key), kinds: kinds.toSet(), ownedOnly: owned),
        ),
      ]),
    );
  }
}
