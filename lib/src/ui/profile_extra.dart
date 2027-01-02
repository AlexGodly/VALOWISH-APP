// VALOWISH 43.0: the Badges and Rankings tabs of a profile, and the VALORANT
// play streak.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/json_util.dart';
import '../engine/engine.dart' show fmt;
import 'badge_sheet.dart' show BadgeTile;
import 'card_deck.dart' show DeckTitle;
import 'leaderboards.dart';
import 'premium_tabs.dart';
import 'profile_parts.dart' show ProfileEmpty;
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';

/// Days in a row with a VALORANT match, 0 once a day was missed.
int valorantStreak(Object? saved, [DateTime? now]) {
  final m = asMap(saved), day = '${m['day'] ?? ''}', t = (now ?? DateTime.now()).toUtc();
  final live = day == CardBook.dayKey(t) || day == CardBook.dayKey(t.subtract(const Duration(days: 1)));
  return live ? (m['n'] as num?)?.toInt() ?? 0 : 0;
}

/// The streak as a small plate: a flame and how many days.
class StreakPlate extends StatelessWidget {
  const StreakPlate(this.days, {super.key});
  final int days;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'A VALORANT match every day for $days day${days == 1 ? '' : 's'}',
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 3, 9, 3),
          decoration: ShapeDecoration(color: const Color(0xB3000000), shape: cutShape(cut: 5, side: const BorderSide(color: Color(0xCCFF8A3D)))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.local_fire_department, size: 16, color: Color(0xFFFF8A3D)),
            const SizedBox(width: 4),
            Text('$days day${days == 1 ? '' : 's'}', style: VText.b(13, weight: FontWeight.w800, color: Colors.white)),
          ]),
        ),
      );
}

/// Every badge someone shows, with a search and a sort.
class ProfileBadges extends StatefulWidget {
  const ProfileBadges({super.key, required this.badges, required this.name, this.me = false, this.hidden = 0, this.onEdit});
  final List<String> badges;
  final String name;
  final bool me;
  final int hidden;
  final VoidCallback? onEdit;
  @override
  State<ProfileBadges> createState() => _ProfileBadgesState();
}

class _ProfileBadgesState extends State<ProfileBadges> {
  String q = '', sort = 'own';

  @override
  void initState() {
    super.initState();
    BadgeDefs.instance.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: BadgeDefs.instance,
        builder: (context, _) {
          final defs = BadgeDefs.instance;
          final l = [for (final b in widget.badges) if ('${defs.nameOf(b)} ${defs.descriptionOf(b)}'.toLowerCase().contains(q)) b];
          if (sort == 'az') l.sort((a, b) => defs.nameOf(a).toLowerCase().compareTo(defs.nameOf(b).toLowerCase()));
          if (sort == 'za') l.sort((a, b) => defs.nameOf(b).toLowerCase().compareTo(defs.nameOf(a).toLowerCase()));
          final n = widget.badges.length;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DeckTitle('BADGES',
                icon: Icons.military_tech_outlined,
                color: VColors.gold,
                sub: '$n badge${n == 1 ? '' : 's'}${widget.hidden > 0 ? ', ${widget.hidden} hidden' : ''}',
                trailing: widget.onEdit == null ? null : OutlinedButton.icon(onPressed: widget.onEdit, icon: const Icon(Icons.tune, size: 18), label: const Text('Order'))),
            if (n == 0)
              ProfileEmpty(Icons.military_tech_outlined, 'No badges yet', widget.me ? 'Badges you get from drops, codes and events show here.' : '${widget.name} has no badges to show.')
            else ...[
              if (n > 1) ...[
                TextField(onChanged: (v) => setState(() => q = v.trim().toLowerCase()), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search badges')),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (k, t) in [('own', widget.me ? 'Your order' : 'Their order'), ('az', 'A to Z'), ('za', 'Z to A')]) PremiumChip(showCheckmark: false, label: Text(t), selected: sort == k, onSelected: (_) => setState(() => sort = k)),
                ]),
                const SizedBox(height: 14),
              ],
              LayoutBuilder(builder: (context, box) {
                final cols = (box.maxWidth / 330).floor().clamp(1, 5), w = (box.maxWidth - 10 * (cols - 1)) / cols - 0.01;
                return Wrap(spacing: 10, runSpacing: 10, children: [for (final b in l) SizedBox(width: w, child: BadgeTile(b))]);
              }),
              if (l.isEmpty) const Padding(padding: EdgeInsets.all(26), child: Center(child: EmptyPlate('No badge has that name.'))),
            ],
          ]);
        },
      );
}

/// Someone's place on every leaderboard.
class ProfileRankings extends StatefulWidget {
  const ProfileRankings(this.username, {super.key, required this.name, this.me = false});
  final String username, name;
  final bool me;
  @override
  State<ProfileRankings> createState() => _ProfileRankingsState();
}

class _ProfileRankingsState extends State<ProfileRankings> {
  /// Kept a minute, so switching tabs doesn't ask again.
  static final Map<String, (DateTime, List<Map>)> _kept = {};
  List<Map>? l;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final k = _kept[widget.username];
    if (k != null && DateTime.now().difference(k.$1).inSeconds < 60) {
      l = k.$2;
      return;
    }
    try {
      final r = await Supabase.instance.client.rpc('vw_collector_ranks', params: {'uname': widget.username});
      final x = [for (final m in asList(r)) if (m is Map) m];
      _kept[widget.username] = (DateTime.now(), x);
      if (mounted) setState(() => l = x);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final boards = leaderboardList(), have = {for (final x in l ?? const <Map>[]) '${x['board']}': x};
    final on = [for (final b in boards) if (have.containsKey(b.$1)) b]..sort((a, b) => ((have[a.$1]!['rank'] as num?) ?? 1e9).compareTo((have[b.$1]!['rank'] as num?) ?? 1e9));
    final best = on.firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DeckTitle('RANKINGS',
          icon: Icons.leaderboard_outlined,
          color: VColors.violet,
          sub: best == null ? 'Places on every VALOWISH leaderboard' : 'Best place: number ${fmt((have[best.$1]!['rank'] as num?) ?? 0)} in ${best.$2}',
          trailing: OutlinedButton(onPressed: () => showLeaderboards(context), child: const Text('All boards'))),
      if (failed)
        const ProfileEmpty(Icons.cloud_off_outlined, 'That didn\'t load', 'Check your connection and open this tab again.')
      else if (l == null)
        const Padding(padding: EdgeInsets.all(50), child: Center(child: CircularProgressIndicator()))
      else if (on.isEmpty)
        ProfileEmpty(Icons.leaderboard_outlined, 'Not on a leaderboard', widget.me ? 'Play, collect and earn, and your places show here. What you hide on your profile stays off the boards.' : '${widget.name} isn\'t on any leaderboard, or keeps it hidden.')
      else
        LayoutBuilder(builder: (context, box) {
          final cols = (box.maxWidth / 330).floor().clamp(1, 4), w = (box.maxWidth - 12 * (cols - 1)) / cols - 0.01;
          return Wrap(spacing: 12, runSpacing: 12, children: [for (final b in on) SizedBox(width: w, child: BoardPlace(b, have[b.$1]!))]);
        }),
    ]);
  }
}
