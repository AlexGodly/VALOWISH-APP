// Ratings on a skin page (stars, your rating and review, others' reviews) and
// the small "★ 4.2" badge for store cards. Switches on the Store Experience page.
import 'package:flutter/material.dart';

import '../data/ratings.dart';
import '../data/store_prefs.dart';
import 'theme.dart';
import 'widgets.dart';

class Stars extends StatelessWidget {
  const Stars(this.value, {super.key, this.size = 16, this.onTap});
  final double value;
  final double size;
  /// Tap the left half of a star for a half star, the right half for a whole one.
  final void Function(double stars)? onTap;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: onTap == null ? null : (d) => onTap!(d.localPosition.dx < size / 2 ? i - 0.5 : i.toDouble()),
            child: Icon(value >= i - 0.25 ? Icons.star_rounded : value >= i - 0.75 ? Icons.star_half_rounded : Icons.star_outline_rounded,
                size: size, color: VColors.gold),
          ),
      ]);
}

/// "★ 4.2 (12)" on a store card, when rated and switched on.
class RatingBadge extends StatelessWidget {
  const RatingBadge(this.id, {super.key, this.scope});
  final String id;
  /// daily · night · accessories: shown only when that store's switch is on.
  final String? scope;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Ratings.instance, StorePrefs.instance]),
        builder: (context, _) {
          final p = StorePrefs.instance;
          if (!p.on('rate.show') || !p.on('rate.cards')) return const SizedBox.shrink();
          if (scope != null && !p.on('rate.$scope')) return const SizedBox.shrink();
          Ratings.instance.load();
          final r = Ratings.instance.of(id);
          if (r == null || r.count == 0) {
            // In a store the switch is on: say so instead of showing nothing.
            if (scope == null) return const SizedBox.shrink();
            return Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.star_border_rounded, size: 13, color: VColors.muted),
              const SizedBox(width: 2),
              Text('NOT RATED', style: VText.m(9, color: VColors.muted)),
            ]);
          }
          return Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.star_rounded, size: 13, color: VColors.gold),
            const SizedBox(width: 2),
            Text('${r.average.toStringAsFixed(1)} (${r.count})', style: VText.m(9, color: VColors.gold)),
          ]);
        },
      );
}

/// The ratings section of a skin page.
class RatingSection extends StatefulWidget {
  const RatingSection({super.key, required this.id});
  final String id;
  @override
  State<RatingSection> createState() => _RatingSectionState();
}

class _RatingSectionState extends State<RatingSection> {
  List<Review>? reviews;
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    Ratings.instance.load();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final r = await Ratings.instance.reviews(widget.id);
      if (mounted) setState(() => reviews = r);
    } catch (_) {
      if (mounted) setState(() => error = 'Ratings are not available right now.');
    }
  }

  Future<void> _rate(AppScope s, double stars, Review? mine) async {
    final c = TextEditingController(text: mine?.text ?? '');
    var picked = stars;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(builder: (dc, set) => AlertDialog(
            title: const Text('YOUR RATING'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Stars(picked, size: 34, onTap: (v) => set(() => picked = v)),
              Text(picked == 0 ? 'Tap a star · left half for ½' : '${_fmtStars(picked)} ★', style: VText.m(11, color: VColors.gold)),
              const SizedBox(height: 10),
              TextField(controller: c, maxLength: 280, maxLines: 3, decoration: const InputDecoration(hintText: 'A short review (optional)')),
            ]),
            actions: [
              if (mine != null) TextButton(onPressed: () => Navigator.pop(dc, null), child: const Text('CANCEL')),
              if (mine == null) TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('CANCEL')),
              FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('SAVE')),
            ],
          )),
    );
    if (ok != true) return;
    setState(() => busy = true);
    try {
      await Ratings.instance.rate(widget.id, picked, c.text, s.cloud.displayName.isNotEmpty ? s.cloud.displayName : s.cloud.username,
          riotPuuid: s.data.isRiotProfile ? s.riot.active?.puuid : null);
      await _reload();
      showAppToast('Rating saved');
    } catch (e) {
      showAppToast(e is StateError ? e.message : 'Couldn\'t save your rating. Try again later.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([Ratings.instance, StorePrefs.instance]),
      builder: (context, _) {
        final p = StorePrefs.instance;
        if (!p.on('rate.show')) return const SizedBox.shrink();
        final sum = Ratings.instance.of(widget.id);
        final mine = reviews?.where((r) => r.mine).firstOrNull;
        final others = (reviews ?? const <Review>[]).where((r) => !r.mine).toList();
        final signedIn = s.cloud.user != null;
        if (signedIn) Ratings.instance.loadMine(riotPuuid: s.data.isRiotProfile ? s.riot.active?.puuid : null);
        // Your vote, even when it's older than the reviews shown here.
        final myStars = mine?.stars ?? Ratings.instance.mine[widget.id];
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text('RATINGS', style: VText.d(18, weight: FontWeight.w900)),
              const SizedBox(width: 10),
              if (sum != null && sum.count > 0) ...[
                Stars(sum.average),
                const SizedBox(width: 6),
                Text('${sum.average.toStringAsFixed(1)} · ${sum.count} rating${sum.count == 1 ? '' : 's'}', style: VText.m(11, color: VColors.gold)),
              ] else
                const Muted('Not rated yet', size: 11),
            ]),
            if (error != null) Muted(error!, size: 11),
            const SizedBox(height: 8),
            if (!signedIn)
              const Muted('Sign in to your VALOWISH account to rate it.', size: 12)
            else
              Row(children: [
                Text(myStars == null ? 'RATE IT' : 'YOUR RATING', style: VText.m(10)),
                const SizedBox(width: 8),
                Stars((myStars ?? 0).toDouble(), size: 26, onTap: busy ? null : (v) => _rate(s, v, mine)),
                const Spacer(),
                if (myStars != null)
                  TextButton(
                    onPressed: busy ? null : () async {
                      await Ratings.instance.remove(widget.id);
                      await _reload();
                    },
                    child: const Text('REMOVE'),
                  ),
              ]),
            if (mine != null && mine.text.isNotEmpty) Text('"${mine.text}"', style: VText.b(13, color: VColors.muted)),
            if (p.on('rate.others') && others.isNotEmpty) ...[
              const Divider(),
              for (final r in others.take(10))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Stars(r.stars.toDouble(), size: 13),
                      const SizedBox(width: 6),
                      Text(r.author.isEmpty ? 'VALOWISH player' : r.author, style: VText.m(10, color: VColors.text)),
                      const Spacer(),
                      if (r.at != null) Text('${r.at!.toLocal()}'.split(' ').first, style: VText.m(9)),
                    ]),
                    if (r.text.isNotEmpty) Text(r.text, style: VText.b(13)),
                  ]),
                ),
            ],
          ]),
        );
      },
    );
  }
}


/// 4 → "4", 4.5 → "4.5".
String _fmtStars(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
String fmtStars(double v) => _fmtStars(v);
