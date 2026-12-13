// Rating items one after another: "Rate your items" (My Gear) and "Rate
// everything" (Collection), where you choose what to rate. Items you already
// rated (with this VALOWISH account or this Riot account) are left out, and
// SKIP and RATE sit right under the stars.
import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/ratings.dart';
import 'cosmetics.dart';
import 'ratings_view.dart';
import 'theme.dart';
import 'widgets.dart';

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
  int stars = 0;
  final tags = <String>{};
  final review = TextEditingController();
  final skipped = <String>{};
  bool sending = false;
  int done = 0;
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
              Text('$ratedCount / $total RATED', style: VText.d(16, weight: FontWeight.w900, color: VColors.red)),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(value: total == 0 ? 0 : ratedCount / total, minHeight: 6, backgroundColor: VColors.line, color: VColors.red),
                ),
              ),
              if (skipped.isNotEmpty) TextButton(onPressed: () => setState(skipped.clear), child: Text('${skipped.length} SKIPPED · BRING BACK')),
            ]);
        if (pool.isEmpty) {
          return Center(child: Padding(padding: const EdgeInsets.all(24), child: Muted(widget.ownedOnly ? 'Nothing owned here yet.' : 'Loading the catalog…')));
        }
        if (queue.isEmpty) {
          return ListView(padding: const EdgeInsets.all(24), children: [
            progress(),
            const SizedBox(height: 30),
            const Icon(Icons.emoji_events_outlined, size: 48, color: VColors.gold),
            const SizedBox(height: 8),
            Text(unrated.isEmpty ? 'EVERYTHING HERE IS RATED' : 'ALL DONE · ${skipped.length} SKIPPED', textAlign: TextAlign.center, style: VText.d(22, weight: FontWeight.w900)),
            if (skipped.isNotEmpty) Center(child: TextButton(onPressed: () => setState(skipped.clear), child: const Text('RATE THE SKIPPED ONES'))),
          ]);
        }
        final it = queue.first;
        final sum = Ratings.instance.of(it.id);
        Future<void> send() async {
          setState(() => sending = true);
          try {
            final text = [if (tags.isNotEmpty) tags.map((t) => '#${t.replaceAll(' ', '')}').join(' '), review.text.trim()].where((x) => x.isNotEmpty).join('\n');
            await Ratings.instance.rate(it.id, stars, text, s.cloud.displayName.isNotEmpty ? s.cloud.displayName : s.cloud.username, riotPuuid: riot);
            done++;
            showAppToast('Rated ${it.name}');
            if (mounted) setState(_reset);
          } catch (e) {
            showAppToast(e is StateError ? e.message : 'Couldn\'t save your rating. Try again later.');
          } finally {
            if (mounted) setState(() => sending = false);
          }
        }

        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
          progress(),
          const SizedBox(height: 12),
          Container(
            height: 180,
            decoration: ShapeDecoration(shape: cutShape(cut: 14, side: BorderSide(color: itemColor(it).withValues(alpha: 0.6))), color: VColors.panel2),
            child: Center(child: Art(it, height: 140)),
          ),
          const SizedBox(height: 8),
          Text(it.name.toUpperCase(), textAlign: TextAlign.center, style: VText.d(22, weight: FontWeight.w900)),
          Text([kKindNames[it.kind] ?? it.kind, if (it.weapon.isNotEmpty) it.weapon, if (sum != null) 'COMMUNITY ${sum.average.toStringAsFixed(1)} ★ · ${sum.count}'].join(' · ').toUpperCase(),
              textAlign: TextAlign.center, style: VText.m(10)),
          const SizedBox(height: 10),
          Center(child: Stars(stars.toDouble(), size: 40, onTap: (v) => setState(() => stars = v))),
          const SizedBox(height: 10),
          // Right under the stars, so you never have to scroll to them.
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                onPressed: sending ? null : () => setState(() {
                  skipped.add(it.id);
                  _reset();
                }),
                icon: const Icon(Icons.skip_next),
                label: const Text('SKIP'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                onPressed: stars == 0 || sending || !signedIn ? null : send,
                icon: sending ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check),
                label: Text(stars == 0 ? 'PICK STARS' : 'RATE $stars ★'),
              ),
            ),
          ]),
          if (!signedIn) const Padding(padding: EdgeInsets.only(top: 6), child: Muted('Log in to your VALOWISH account (Settings → Account) to send ratings.', size: 11)),
          const SizedBox(height: 14),
          Text('TAGS AND REVIEW (OPTIONAL)', style: VText.m(10)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final t in kTags) FilterChip(label: Text(t), selected: tags.contains(t), onSelected: (v) => setState(() => v ? tags.add(t) : tags.remove(t))),
          ]),
          const SizedBox(height: 10),
          TextField(controller: review, maxLines: 3, maxLength: 280, decoration: const InputDecoration(hintText: 'Your review (optional)')),
          const Muted('One vote per VALOWISH account and per Riot account. Rating an item again changes your vote.', size: 10),
        ]);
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
      appBar: AppBar(title: const Text('RATE EVERYTHING')),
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
                    child: FilterChip(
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
            SegmentedButton<bool>(
              segments: const [ButtonSegment(value: true, label: Text('WHAT I OWN')), ButtonSegment(value: false, label: Text('EVERYTHING'))],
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
