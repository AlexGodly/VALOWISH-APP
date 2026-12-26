import 'dart:convert';
// Profile (4.0): Statistics from your recent matches, and the profile tools —
// Ranked Rewind, Rank-up Calculator, Leaderboard, Premier, Rank History, VCT.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/store_prefs.dart';

import '../data/discover_data.dart';
import '../data/match_stats.dart';
import '../engine/engine.dart' show fmt;
import '../engine/rank_engines.dart';
import '../data/json_util.dart';
import '../riot/riot_client.dart';
import '../riot/riot_profile.dart';
import 'vct_screen.dart' show openVct;
import 'match_screen.dart' show queueName;
import 'net_image.dart';
import 'player_profile.dart' show openPlayerProfile;
import 'profiles.dart' show riotLive;
import '../data/share_profile.dart' show refreshShareRiot;
import 'theme.dart';
import 'widgets.dart';

// ---------------------------------------------------------------- shared bits

ProfileApi profileApi(AppScope s) => ProfileApi(s.riot.client);

String weaponNameOf(AppScope s, String id) {
  for (final w in s.catalog.weaponList) {
    if (w.id.toLowerCase() == id) return w.name;
  }
  return 'Weapon';
}

/// Your recent matches as MyMatch (cached per match by MyMatch.of).
List<MyMatch> myMatches(AppScope s) {
  final a = s.riot.active;
  if (a == null) return const [];
  return [for (final m in s.riot.matches) MyMatch.of(m, a.puuid, weaponName: (id) => weaponNameOf(s, id))].whereType<MyMatch>().toList();
}

/// A rank's logo and name, e.g. "Diamond 3 · 72 RR".
class RankBadge extends StatelessWidget {
  const RankBadge({super.key, required this.tier, this.rr, this.size = 28, this.label = true});
  final int tier;
  final int? rr;
  final double size;
  final bool label;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.content.ensureRanks();
    final t = s.content.rank(tier);
    final name = t == null || tier < 3 ? 'Unranked' : _title(t.name);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(width: size, height: size, child: t == null || t.icon.isEmpty ? Icon(Icons.help_outline, size: size * 0.8, color: VColors.muted) : webImage(t.icon)),
      if (label) ...[
        const SizedBox(width: 6),
        Flexible(child: Text('$name${rr != null && tier >= 3 ? ' · $rr RR' : ''}', overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700))),
      ],
    ]);
  }
}

String _title(String s) => s.split(' ').map((w) => w.isEmpty ? w : '${w[0]}${w.substring(1).toLowerCase()}').join(' ');

String rankName(AppScope s, int tier) {
  final t = s.content.rank(tier);
  return t == null || tier < 3 ? 'Unranked' : _title(t.name);
}

Widget _need(String text) => Padding(padding: const EdgeInsets.all(24), child: Center(child: Muted(text)));

// ---------------------------------------------------------------- statistics

class StatisticsView extends StatefulWidget {
  const StatisticsView({super.key});
  @override
  State<StatisticsView> createState() => _StatisticsViewState();
}

class _StatisticsViewState extends State<StatisticsView> {
  String queue = '';

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureAgents();
    DiscoverData.instance.ensureMaps();
    // Once per launch: sync rank, acts, stats and Premier to your VALOWISH
    // account, so the website's Statistics page and your profile link match.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _synced) return;
      final s = AppScope.of(context);
      if (!riotLive(s) || s.cloud.user == null) return;
      _synced = true;
      refreshShareRiot(s).catchError((_) {});
    });
  }

  static bool _synced = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DiscoverData.instance,
      builder: (context, _) => Live(builder: (context, s) {
        final a = riotLive(s) ? s.riot.active : null;
        if (a == null) return _need('Sign in with your Riot account to see your statistics.');
        if (s.riot.matches.isEmpty && !s.riot.profileBusy) {
          WidgetsBinding.instance.addPostFrameCallback((_) => s.riot.loadProfile(s.content));
        }
        final all = myMatches(s);
        final queues = {for (final m in all) m.match.queue}.where((q) => q.isNotEmpty).toList();
        final l = queue.isEmpty ? all : all.where((m) => m.match.queue == queue).toList();
        final dd = DiscoverData.instance;
        int sum(int Function(MyMatch) f) => l.fold(0, (x, m) => x + f(m));
        final wins = l.where((m) => m.won == true).length, losses = l.where((m) => m.won == false).length;
        final k = sum((m) => m.kills), d = sum((m) => m.deaths), as = sum((m) => m.assists), rounds = sum((m) => m.rounds);
        final shots = sum((m) => m.shots), head = sum((m) => m.head);
        String f2(num v) => v.toStringAsFixed(2);
        // Agents.
        final byAgent = <String, List<MyMatch>>{};
        for (final m in l) {
          byAgent.putIfAbsent(m.agent.toLowerCase(), () => []).add(m);
        }
        final agents = byAgent.entries.toList()..sort((x, y) => y.value.length.compareTo(x.value.length));
        // Maps.
        final byMap = <String, List<MyMatch>>{};
        for (final m in l) {
          byMap.putIfAbsent(m.match.map, () => []).add(m);
        }
        final maps = byMap.entries.toList()..sort((x, y) => y.value.length.compareTo(x.value.length));
        final maxAcs = maps.isEmpty ? 1.0 : maps.map((e) => e.value.fold<double>(0, (x, m) => x + m.acs) / e.value.length).reduce(math.max).clamp(1, 9999);
        Widget tile(String label, String value, {String sub = ''}) => Panel(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: VText.b(12, color: VColors.muted)),
                const SizedBox(height: 4),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(value, style: VText.d(26, weight: FontWeight.w900)),
                  if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 6, bottom: 3), child: Text(sub, style: VText.b(12, color: VColors.muted))),
                ]),
              ]),
            );
        final wide = MediaQuery.sizeOf(context).width >= 760;
        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
          Panel(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(children: [
              const Icon(Icons.bar_chart, color: VColors.red),
              const SizedBox(width: 8),
              Expanded(child: Text('From your last ${l.length} matches', style: VText.b(14, weight: FontWeight.w700))),
              PopupMenuButton<String>(
                initialValue: queue,
                onSelected: (v) => setState(() => queue = v),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: '', child: Text('All modes')),
                  for (final q in queues) PopupMenuItem(value: q, child: Text(queueName(q))),
                ],
                child: Chip(label: Text(queue.isEmpty ? 'ALL' : queueName(queue).toUpperCase()), avatar: const Icon(Icons.unfold_more, size: 16)),
              ),
            ]),
          ),
          const SizedBox(height: 10),
          if (l.isEmpty)
            _need(s.riot.profileBusy ? 'Loading your matches…' : 'No matches to count yet.')
          else ...[
            GridView.count(
              crossAxisCount: wide ? 3 : 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: wide ? 2.6 : 1.9,
              children: [
                tile('Win Rate', '${(100 * wins / math.max(1, wins + losses)).round()}%', sub: '(${wins}W · ${losses}L)'),
                tile('K/D', d == 0 ? '$k' : f2(k / d)),
                tile('KDA', d == 0 ? '${k + as}' : f2((k + as) / d)),
                tile('Headshots', shots == 0 ? '—' : '${(100 * head / shots).round()}%'),
                tile('ACS', rounds == 0 ? '—' : '${(sum((m) => m.score) / rounds).round()}'),
                tile('ADR', rounds == 0 ? '—' : '${(sum((m) => m.damage) / rounds).round()}'),
              ],
            ),
            const SizedBox(height: 18),
            Text('Agents', style: VText.d(22, weight: FontWeight.w900)),
            const SizedBox(height: 8),
            for (final e in agents)
              Builder(builder: (_) {
                final ag = dd.agent(e.key);
                final ms = e.value;
                final w = ms.where((m) => m.won == true).length;
                final kk = ms.fold<int>(0, (x, m) => x + m.kills), dk = ms.fold<int>(0, (x, m) => x + m.deaths);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Panel(
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      SizedBox(width: 40, height: 40, child: ag == null || ag.icon.isEmpty ? const Icon(Icons.person) : webImage(ag.icon)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(ag?.name ?? 'Agent', style: VText.b(15, weight: FontWeight.w800)),
                          Text('${ms.length} match${ms.length == 1 ? '' : 'es'} · ${(100 * w / ms.length).round()}% won', style: VText.b(12, color: VColors.muted)),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(dk == 0 ? '$kk' : (kk / dk).toStringAsFixed(2), style: VText.d(18, weight: FontWeight.w900)),
                        Text('K/D', style: VText.m(9)),
                      ]),
                    ]),
                  ),
                );
              }),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(child: Text('Maps', style: VText.d(22, weight: FontWeight.w900))),
              Text(queue.isEmpty ? 'ALL MODES' : queueName(queue).toUpperCase(), style: VText.m(10)),
            ]),
            const SizedBox(height: 8),
            for (final e in maps)
              Builder(builder: (_) {
                final mi = dd.mapByUrl(e.key);
                final ms = e.value;
                final w = ms.where((m) => m.won == true).length;
                final acs = ms.fold<double>(0, (x, m) => x + m.acs) / ms.length;
                var atkR = 0, atkW = 0, defR = 0, defW = 0;
                for (final m in ms) {
                  for (final r in m.roundList) {
                    if (r.attack == true) {
                      atkR++;
                      if (r.won) atkW++;
                    } else if (r.attack == false) {
                      defR++;
                      if (r.won) defW++;
                    }
                  }
                }
                final agentsUsed = {for (final m in ms) m.agent.toLowerCase()}.toList();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Panel(
                    padding: const EdgeInsets.all(10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        CutClip(cut: 4, child: SizedBox(width: 84, height: 46, child: mi == null || mi.listImage.isEmpty ? const ColoredBox(color: VColors.panel2) : webImage(mi.listImage, fit: BoxFit.cover)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(mi?.name ?? 'Map', style: VText.b(15, weight: FontWeight.w800)),
                            Text('${ms.length} match${ms.length == 1 ? '' : 'es'} · ${(100 * w / ms.length).round()}% won', style: VText.b(12, color: VColors.muted)),
                          ]),
                        ),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text('${acs.round()}', style: VText.d(18, weight: FontWeight.w900)),
                          Text('ACS', style: VText.m(9)),
                        ]),
                      ]),
                      const SizedBox(height: 8),
                      CutClip(cut: 2, child: LinearProgressIndicator(value: acs / maxAcs, minHeight: 4, color: VColors.red, backgroundColor: VColors.line)),
                      const SizedBox(height: 6),
                      Row(children: [
                        for (final ag in agentsUsed.take(5))
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: SizedBox(width: 22, height: 22, child: dd.agent(ag)?.icon.isNotEmpty == true ? webImage(dd.agent(ag)!.icon) : const SizedBox()),
                          ),
                        const Spacer(),
                        Text('Attack ${atkR == 0 ? '—' : '${(100 * atkW / atkR).round()}%'} · Defense ${defR == 0 ? '—' : '${(100 * defW / defR).round()}%'}',
                            style: VText.b(12, color: VColors.muted)),
                      ]),
                    ]),
                  ),
                );
              }),
          ],
        ]);
      }),
    );
  }
}

// ---------------------------------------------------------------- tools list

class ProfileToolsView extends StatefulWidget {
  const ProfileToolsView({super.key});
  @override
  State<ProfileToolsView> createState() => _ProfileToolsViewState();
}

class _ProfileToolsViewState extends State<ProfileToolsView> {
  List<CompUpdate>? today;
  bool asked = false;

  Future<void> _loadToday(AppScope s, RiotAccount a) async {
    asked = true;
    try {
      final h = await profileApi(s).rankedHistory(a);
      final now = DateTime.now();
      if (mounted) setState(() => today = h.where((m) => m.start.year == now.year && m.start.month == now.month && m.start.day == now.day).toList());
    } catch (_) {
      if (mounted) setState(() => today = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final a = riotLive(s) ? s.riot.active : null;
      if (a == null) return _need('Sign in with your Riot account to use the profile tools.');
      if (!asked) _loadToday(s, a);
      final rank = s.riot.rankInfo;
      final t = today ?? const <CompUpdate>[];
      final rrToday = t.fold<int>(0, (x, m) => x + m.earned);
      Widget tool(IconData icon, String title, String sub, VoidCallback onTap, {Color color = VColors.text}) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Panel(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: Icon(icon, color: color, size: 30),
                title: Text(title, style: VText.b(15, weight: FontWeight.w800)),
                subtitle: Text(sub, style: VText.b(12, color: VColors.muted)),
                trailing: const Icon(Icons.chevron_right),
                onTap: onTap,
              ),
            ),
          );
      void push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
        Text('Rank', style: VText.d(22, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        if (rank != null)
          Panel(
            child: Row(children: [
              Expanded(child: Column(children: [Text('Current', style: VText.b(12, color: VColors.muted)), const SizedBox(height: 6), RankBadge(tier: rank.tier, size: 54, label: false), const SizedBox(height: 4), Text(rankName(s, rank.tier), style: VText.b(14, weight: FontWeight.w800)), Text('${rank.rr} RR', style: VText.b(12, color: VColors.muted))])),
              Container(width: 1, height: 100, color: VColors.line),
              Expanded(child: Column(children: [Text('Peak', style: VText.b(12, color: VColors.muted)), const SizedBox(height: 6), RankBadge(tier: rank.peakTier, size: 54, label: false), const SizedBox(height: 4), Text(rankName(s, rank.peakTier), style: VText.b(14, weight: FontWeight.w800))])),
            ]),
          ),
        const SizedBox(height: 8),
        tool(Icons.history, 'Rank History', 'Every act, peak and act rank badge', () => push(const RankHistoryScreen())),
        tool(Icons.calculate_outlined, 'Rank-Up Calculator', rank == null ? 'How many wins to your next rank' : '${math.max(0, 100 - rank.rr)} RR to ${rankName(s, rank.tier + 1)}',
            () => push(const RankCalculatorScreen())),
        tool(rrToday >= 0 ? Icons.trending_up : Icons.trending_down, 'Ranked Rewind',
            today == null ? 'Your RR, day by day' : '${rrToday >= 0 ? '+' : ''}$rrToday RR today · ${t.where((m) => m.won).length}W · ${t.where((m) => !m.won).length}L',
            () => push(const RankedRewindScreen()), color: rrToday > 0 ? VColors.green : rrToday < 0 ? VColors.red : VColors.text),
        tool(Icons.leaderboard_outlined, 'Leaderboard', 'The top players of your region this act', () => push(const LeaderboardScreen())),
        const SizedBox(height: 10),
        Text('VCT & Premier', style: VText.d(22, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        tool(Icons.shield_outlined, 'Premier', 'Your team, matches, crests and requirements', () => push(const PremierScreen())),
        tool(Icons.emoji_events_outlined, 'VCT', 'Live matches, upcoming and results', () => openVct(context)),
      ]);
    });
  }
}

// ---------------------------------------------------------------- ranked rewind

class RankedRewindScreen extends StatefulWidget {
  const RankedRewindScreen({super.key});
  @override
  State<RankedRewindScreen> createState() => _RankedRewindScreenState();
}

class _RankedRewindScreenState extends State<RankedRewindScreen> {
  List<CompUpdate>? games;
  String? error;
  final Set<String> open = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (games == null && error == null) _load();
  }

  Future<void> _load() async {
    final s = AppScope.of(context);
    final a = s.riot.active;
    if (a == null) return;
    DiscoverData.instance.ensureMaps();
    try {
      final g = await profileApi(s).rankedHistoryLong(a, pages: 5);
      if (mounted) setState(() => games = g);
    } catch (e) {
      if (mounted) setState(() => error = e is RiotException ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final byDay = <String, List<CompUpdate>>{};
    for (final g in games ?? const <CompUpdate>[]) {
      final l = g.start.toLocal();
      byDay.putIfAbsent('${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}', () => []).add(g);
    }
    final now = DateTime.now();
    final todayKey = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    Widget day(String key, List<CompUpdate> list, {bool today = false}) {
      final rr = list.fold<int>(0, (x, m) => x + m.earned);
      final w = list.where((m) => m.won).length;
      final d = DateTime.parse(key);
      final first = list.isEmpty ? null : list.last, last = list.isEmpty ? null : list.first;
      final isOpen = today || open.contains(key);
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Panel(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InkWell(
              onTap: today ? null : () => setState(() => open.contains(key) ? open.remove(key) : open.add(key)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(today ? 'Today' : '${days[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}', style: VText.d(18, weight: FontWeight.w900)),
                    Text(list.isEmpty ? 'No ranked matches yet' : '${w}W · ${list.length - w}L · ${list.length} match${list.length == 1 ? '' : 'es'}', style: VText.b(12, color: VColors.muted)),
                  ]),
                ),
                Text('${rr > 0 ? '+' : rr == 0 ? '±' : ''}$rr', style: VText.d(28, weight: FontWeight.w900, color: rr > 0 ? VColors.green : rr < 0 ? VColors.red : VColors.text)),
                Text(' RR', style: VText.b(12, color: VColors.muted)),
                if (!today) Icon(isOpen ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
              ]),
            ),
            if (first != null && last != null) ...[
              const SizedBox(height: 8),
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 4, children: [
                Text('Start', style: VText.b(11, color: VColors.muted)),
                RankBadge(tier: first.tierBefore, rr: first.rrBefore, size: 20),
                const Icon(Icons.arrow_forward, size: 14, color: VColors.muted),
                Text('End', style: VText.b(11, color: VColors.muted)),
                RankBadge(tier: last.tierAfter, rr: last.rrAfter, size: 20),
              ]),
            ],
            if (isOpen)
              for (final m in list)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(children: [
                    RankBadge(tier: m.tierAfter, size: 26, label: false),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(DiscoverData.instance.mapByUrl(m.mapId)?.name ?? 'Match', style: VText.b(14, weight: FontWeight.w800)),
                        Text('${TimeOfDay.fromDateTime(m.start.toLocal()).format(context)} · ${rankName(s, m.tierAfter)} ${m.rrAfter} RR', style: VText.b(11, color: VColors.muted)),
                      ]),
                    ),
                    Text('${m.earned > 0 ? '+' : ''}${m.earned}', style: VText.d(16, weight: FontWeight.w900, color: m.earned > 0 ? VColors.green : m.earned < 0 ? VColors.red : VColors.text)),
                  ]),
                ),
          ]),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('RANKED REWIND')),
      body: ListenableBuilder(
        listenable: DiscoverData.instance,
        builder: (context, _) => games == null
            ? (error != null ? _need(error!) : const Center(child: CircularProgressIndicator()))
            : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
                day(todayKey, byDay[todayKey] ?? const [], today: true),
                const SizedBox(height: 8),
                Text('Previous days', style: VText.d(20, weight: FontWeight.w900)),
                const SizedBox(height: 8),
                for (final e in byDay.entries.where((e) => e.key != todayKey)) day(e.key, e.value),
                if (byDay.isEmpty) _need('No ranked matches in your recent history.'),
              ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- rank-up calculator

class RankCalculatorScreen extends StatefulWidget {
  const RankCalculatorScreen({super.key});
  @override
  State<RankCalculatorScreen> createState() => _RankCalculatorScreenState();
}

class _RankCalculatorScreenState extends State<RankCalculatorScreen> {
  List<CompUpdate>? games;
  int? target;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (games == null) _load();
  }

  Future<void> _load() async {
    final s = AppScope.of(context);
    final a = s.riot.active;
    if (a == null) return;
    s.content.ensureRanks();
    try {
      final g = await profileApi(s).rankedHistory(a);
      if (mounted) setState(() => games = g);
    } catch (_) {
      if (mounted) setState(() => games = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final rank = s.riot.rankInfo;
      final ranks = [for (final r in s.content.ranks) if (r.tier >= 3) r];
      if (rank == null || games == null) return Scaffold(appBar: AppBar(title: const Text('RANK-UP CALCULATOR')), body: const Center(child: CircularProgressIndicator()));
      final cur = rank.tier, rr = rank.rr;
      final tgt = target ?? math.min(cur + 1, ranks.isEmpty ? cur + 1 : ranks.last.tier);
      // Immortal and up don't reset at 100: their RR keeps adding up.
      final need = tgt <= cur ? 0 : (tgt - cur) * 100 - rr;
      final engine = '${asMap(s.data.db['preferences'])['rankEngine'] ?? 'current'}';
      final earned = [for (final g in games!) g.earned];
      final recent = games!.take(6).toList();
      final wins = recent.where((m) => m.earned > 0).toList(), losses = recent.where((m) => m.earned < 0).toList();
      final avgWin = wins.isEmpty ? 18.0 : wins.fold<int>(0, (x, m) => x + m.earned) / wins.length;
      final avgLoss = losses.isEmpty ? 16.0 : -losses.fold<int>(0, (x, m) => x + m.earned) / losses.length;
      final perMatch = recent.isEmpty ? 0.0 : recent.fold<int>(0, (x, m) => x + m.earned) / recent.length;
      final rate = recent.isEmpty ? 0.0 : wins.length / recent.length;
      var streak = 0;
      for (final m in games!) {
        if (m.earned > 0) {
          streak++;
        } else {
          break;
        }
      }
      String matchesAt(double p) {
        final exp = p * avgWin - (1 - p) * avgLoss;
        if (exp <= 0) return "Won't climb";
        return '${(need / exp).ceil()} matches';
      }

      return Scaffold(
        appBar: AppBar(title: const Text('RANK-UP CALCULATOR')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
          Row(children: [
            Expanded(child: Text('Target rank', style: VText.d(20, weight: FontWeight.w900))),
            DropdownButton<int>(
              value: tgt,
              items: [for (final r in ranks) if (r.tier > cur) DropdownMenuItem(value: r.tier, child: Text(rankName(s, r.tier)))],
              onChanged: (v) => setState(() => target = v),
            ),
          ]),
          const SizedBox(height: 8),
          Panel(
            child: Row(children: [
              Expanded(child: Column(children: [Text('Now', style: VText.b(12, color: VColors.muted)), RankBadge(tier: cur, size: 54, label: false), Text(rankName(s, cur), style: VText.b(14, weight: FontWeight.w800)), Text('$rr RR', style: VText.b(12, color: VColors.muted))])),
              const Icon(Icons.arrow_forward, color: VColors.muted),
              Expanded(child: Column(children: [Text('Target', style: VText.b(12, color: VColors.muted)), RankBadge(tier: tgt, size: 54, label: false), Text(rankName(s, tgt), style: VText.b(14, weight: FontWeight.w800)), Text('$need RR to go', style: VText.b(12, color: VColors.muted))])),
            ]),
          ),
          const SizedBox(height: 10),
          const SizedBox(height: 14),
          Text('Prediction engine', style: VText.d(20, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in kRankEngines)
              CutChip(
                label: e.$2.toUpperCase(),
                selected: engine == e.$1,
                onTap: () {
                  final prefs = Map<String, dynamic>.from(asMap(s.data.db['preferences']));
                  prefs['rankEngine'] = e.$1;
                  s.data.db['preferences'] = prefs;
                  s.data.save();
                },
              ),
          ]),
          const SizedBox(height: 6),
          Muted(kRankEngines.firstWhere((e) => e.$1 == engine, orElse: () => kRankEngines.first).$3, size: 11),
          const SizedBox(height: 10),
          Builder(builder: (context) {
            final e = rankEstimate(engine, earned, need);
            final climbing = e.matches != null;
            return Panel(
              accent: climbing ? VColors.green : VColors.red,
              child: Column(children: [
                Text(e.name.toUpperCase(), style: VText.m(10)),
                const SizedBox(height: 4),
                Text(
                    earned.isEmpty
                        ? 'No ranked matches yet'
                        : !climbing
                            ? 'Not climbing at this pace'
                            : need <= 0
                                ? 'Already there'
                                : e.low != null && e.high != null && e.low != e.high
                                    ? '${e.matches} matches · ${e.low}–${e.high}'
                                    : '${e.matches} matches',
                    textAlign: TextAlign.center,
                    style: VText.d(26, weight: FontWeight.w900, color: climbing ? VColors.text : VColors.red)),
                const SizedBox(height: 6),
                Text(
                    earned.isEmpty
                        ? 'Play a few ranked matches and come back.'
                        : 'About ${e.perMatch >= 0 ? '+' : ''}${e.perMatch.toStringAsFixed(1)} RR a match to reach ${rankName(s, tgt)}${e.chance50 != null ? ' · ${(e.chance50! * 100).round()}% chance within 50 matches' : ''}.',
                    textAlign: TextAlign.center,
                    style: VText.b(13, color: VColors.muted)),
                const SizedBox(height: 8),
                ClipRRect(
                  child: LinearProgressIndicator(value: e.confidence, minHeight: 4, color: e.confidence > 0.7 ? VColors.green : e.confidence > 0.4 ? VColors.amber : VColors.red, backgroundColor: VColors.panel2),
                ),
                const SizedBox(height: 3),
                Text('CONFIDENCE ${(e.confidence * 100).round()}% · ${earned.length} MATCHES READ', style: VText.m(8)),
                if (streak >= 2) ...[
                  const SizedBox(height: 8),
                  Text('🔥 $streak wins in a row at about +${avgWin.round()} RR a win', style: VText.b(13, weight: FontWeight.w700)),
                ],
              ]),
            );
          }),
          if (engine == 'all') ...[
            const SizedBox(height: 10),
            Panel(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (final x in kRankEngines)
                  if (x.$1 != 'all')
                    Builder(builder: (context) {
                      final e = rankEstimate(x.$1, earned, need);
                      return ListTile(
                        dense: true,
                        title: Text(x.$2, style: VText.b(14, weight: FontWeight.w700)),
                        subtitle: Text('${e.perMatch >= 0 ? '+' : ''}${e.perMatch.toStringAsFixed(1)} RR / match', style: VText.m(9)),
                        trailing: Text(e.matches == null ? "Won't climb" : '${e.matches}${e.low != null && e.high != null && e.low != e.high ? ' (${e.low}–${e.high})' : ''}',
                            style: VText.b(13, weight: FontWeight.w800, color: e.matches == null ? VColors.red : VColors.text)),
                      );
                    }),
              ]),
            ),
          ],
          const SizedBox(height: 14),
          Text('Your form', style: VText.d(20, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: StatTile('${(rate * 100).round()}%', 'WIN RATE')),
            const SizedBox(width: 6),
            Expanded(child: StatTile('+${avgWin.round()}', 'AVG WIN', color: VColors.green)),
            const SizedBox(width: 6),
            Expanded(child: StatTile('-${avgLoss.round()}', 'AVG LOSS', color: VColors.red)),
            const SizedBox(width: 6),
            Expanded(child: StatTile(perMatch.toStringAsFixed(1), 'PER MATCH')),
          ]),
          const SizedBox(height: 14),
          Text('At other win rates', style: VText.d(20, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (final p in const [0.45, 0.5, 0.55, 0.6, 0.65])
                ListTile(dense: true, title: Text('${(p * 100).round()}% wins', style: VText.b(14, weight: FontWeight.w700)), trailing: Text(matchesAt(p), style: VText.b(13, color: VColors.muted))),
            ]),
          ),
          const SizedBox(height: 8),
          const Muted('An estimate from your recent RR: Riot sizes every win and loss by your hidden MMR, so it shifts as you play. Immortal and Radiant use the leaderboard thresholds.', size: 11),
        ]),
      );
    });
  }
}

// ---------------------------------------------------------------- leaderboard

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key});
  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  Leaderboard? board;
  String? error;
  String query = '';
  bool busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (board == null && error == null && !busy) _load();
  }

  Future<void> _load({bool more = false}) async {
    final s = AppScope.of(context);
    final a = s.riot.active;
    final act = s.riot.act?.actId ?? '';
    if (a == null || act.isEmpty) {
      setState(() => error = 'Open My Info once so VALOWISH knows the current act.');
      return;
    }
    setState(() => busy = true);
    try {
      final start = more ? (board?.entries.length ?? 0) : 0;
      final b = await profileApi(s).leaderboard(a, act, start: start, size: 100, query: query);
      if (!mounted) return;
      setState(() => board = more && board != null ? Leaderboard(entries: [...board!.entries, ...b.entries], thresholds: b.thresholds, total: b.total) : b);
    } catch (e) {
      if (mounted) setState(() => error = e is RiotException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.content.ensureRanks();
    s.catalog.ensure('playercards');
    final b = board;
    return Scaffold(
      appBar: AppBar(title: const Text('LEADERBOARD')),
      body: b == null
          ? (error != null ? _need(error!) : const Center(child: CircularProgressIndicator()))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
              Text('Tier thresholds', style: VText.d(20, weight: FontWeight.w900)),
              const SizedBox(height: 8),
              Panel(
                child: Row(children: [
                  for (final t in (b.thresholds.keys.where((k) => k >= 24).toList()..sort((x, y) => y.compareTo(x))))
                    Expanded(
                      child: Column(children: [
                        RankBadge(tier: t, size: 36, label: false),
                        Text(rankName(s, t), textAlign: TextAlign.center, style: VText.b(12, weight: FontWeight.w800)),
                        Text('${b.thresholds[t]!.$1} RR', style: VText.b(11, color: VColors.muted)),
                        Text('from #${b.thresholds[t]!.$2 + 1}', style: VText.b(10, color: VColors.muted)),
                      ]),
                    ),
                ]),
              ),
              const Padding(padding: EdgeInsets.only(top: 4), child: Muted('Current bars — Riot moves them during the act.', size: 11)),
              const SizedBox(height: 10),
              TextField(
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Find a player (name)', isDense: true),
                onSubmitted: (v) {
                  query = v.trim();
                  board = null;
                  _load();
                },
              ),
              const SizedBox(height: 8),
              for (final e in b.entries)
                InkWell(
                  onTap: e.anonymized || e.puuid.isEmpty ? null : () => openPlayerProfile(context, puuid: e.puuid, name: e.name, tag: e.tag, card: e.card),
                  child: Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 6)),
                  child: Row(children: [
                    SizedBox(width: 44, child: Text('#${e.rank}', style: VText.d(15, weight: FontWeight.w900))),
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: e.card.isEmpty ? const Icon(Icons.person, color: VColors.muted) : webImage(s.catalog.item('playercards:${e.card.toLowerCase()}').icon, fit: BoxFit.cover),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text.rich(TextSpan(children: [
                          TextSpan(text: e.anonymized ? 'Secret Agent' : e.name, style: VText.b(14, weight: FontWeight.w800)),
                          if (!e.anonymized && e.tag.isNotEmpty) TextSpan(text: '#${e.tag}', style: VText.b(12, color: VColors.muted)),
                        ]), maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text('${e.wins} wins', style: VText.b(11, color: VColors.muted)),
                      ]),
                    ),
                    RankBadge(tier: e.tier, size: 24, label: false),
                    const SizedBox(width: 8),
                    Text('${fmt(e.rr)} RR', style: VText.d(14, weight: FontWeight.w900)),
                  ]),
                ),
                ),
              if (b.entries.length < b.total && query.isEmpty)
                Center(child: OutlinedButton(onPressed: busy ? null : () => _load(more: true), child: Text(busy ? 'LOADING…' : 'LOAD 100 MORE'))),
            ]),
    );
  }
}

// ---------------------------------------------------------------- premier

class PremierScreen extends StatefulWidget {
  const PremierScreen({super.key});
  @override
  State<PremierScreen> createState() => _PremierScreenState();
}

class _PremierScreenState extends State<PremierScreen> {
  PremierInfo? info;
  Map<String, (String, String)> names = {};
  String? error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (info == null && error == null) _load();
  }

  Future<void> _load() async {
    final s = AppScope.of(context);
    final a = s.riot.active;
    if (a == null) return;
    try {
      final p = await profileApi(s).premier(a);
      final members = [for (final m in (p.roster?['members'] as List? ?? const []).whereType<Map>()) '${m['puuid']}'];
      final n = members.isEmpty ? <String, (String, String)>{} : await profileApi(s).names(a, members).catchError((_) => <String, (String, String)>{});
      if (mounted) {
        setState(() {
          info = p;
          names = n;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e is RiotException ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = info;
    return Scaffold(
      appBar: AppBar(title: const Text('PREMIER')),
      body: p == null
          ? (error != null ? _need(error!) : const Center(child: CircularProgressIndicator()))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: p.inTeam ? _team(s, p) : _noTeam(p)),
    );
  }

  List<Widget> _noTeam(PremierInfo p) {
    final e = p.eligibility ?? const {};
    bool ok(String k) => e[k] != false;
    final reqs = [
      ('Verified account', 'Verify your account (phone number) in your Riot account settings.', ok('accountVerificationStatus')),
      ('Ranked placements done', 'Finish your ranked placement matches.', ok('rankedPlacementCompletionStatus')),
      ('Match limit not reached', 'You played the most Premier matches allowed for now.', ok('rankedPlayCountRequirementStatus')),
      ('No active restrictions', 'A penalty or restriction keeps this account out of Premier right now.', ok('restrictedStatus') && e['isRestricted'] != true),
    ];
    return [
      const SizedBox(height: 30),
      const Icon(Icons.groups_outlined, size: 44, color: VColors.muted),
      const SizedBox(height: 8),
      Center(child: Text('Not in a Premier team', style: VText.d(20, weight: FontWeight.w900))),
      const Padding(
          padding: EdgeInsets.all(8),
          child: Muted('Join or create a team in VALORANT to see its standing, members and matches here. Premier may not be available in every region.')),
      const SizedBox(height: 10),
      Text('Requirements', style: VText.d(20, weight: FontWeight.w900)),
      const SizedBox(height: 8),
      Panel(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (final r in reqs)
            ListTile(
              leading: Icon(r.$3 ? Icons.check_circle : Icons.cancel, color: r.$3 ? VColors.green : VColors.red),
              title: Text(r.$1, style: VText.b(14, weight: FontWeight.w700)),
              subtitle: r.$3 ? null : Text(r.$2, style: VText.b(12, color: VColors.muted)),
            ),
        ]),
      ),
      const Padding(padding: EdgeInsets.only(top: 6), child: Muted('Riot checks these before you can play Premier.', size: 11)),
    ];
  }

  List<Widget> _team(AppScope s, PremierInfo p) {
    final r = p.roster!;
    final season = (r['season'] as Map?) ?? const {};
    final members = [for (final m in (r['members'] as List? ?? const []).whereType<Map>()) m];
    final crests = ((p.crests?['seasons'] as Map?) ?? const {}).values.whereType<Map>().toList();
    Widget kv(String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: VText.m(9)),
          Text(v, style: VText.d(16, weight: FontWeight.w900)),
        ]);
    return [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.shield, size: 40, color: VColors.gold),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r['name'] ?? 'Team'}', style: VText.d(22, weight: FontWeight.w900)),
                Text('#${r['tag'] ?? ''}', style: VText.b(12, color: VColors.muted)),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(border: Border.all(color: VColors.line)),
              child: Text(season['isEnrolled'] == true ? 'Enrolled' : 'Not enrolled', style: VText.m(9, color: VColors.text)),
            ),
          ]),
          const Divider(height: 22),
          Wrap(spacing: 26, runSpacing: 12, children: [
            kv('POINTS', '${season['points'] ?? 0}'),
            kv('RECORD', '${season['wins'] ?? 0}W – ${((season['gamesPlayed'] as num?) ?? 0) - ((season['wins'] as num?) ?? 0)}L'),
            kv('DIVISION', '${season['division'] ?? '—'}'),
            kv('CONFERENCE', '${season['conference'] ?? '—'}'.replaceAll('_', ' ')),
          ]),
        ]),
      ),
      const SizedBox(height: 14),
      Text('Team matches', style: VText.d(20, weight: FontWeight.w900)),
      const SizedBox(height: 8),
      if (p.matches.isEmpty) const Panel(child: Muted('No matches yet. Your team\'s matches this season show up here.')),
      for (final m in p.matches.take(20))
        Panel(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            Expanded(child: Text('${m['kind']}'.toUpperCase(), style: VText.m(10, color: VColors.text))),
            Text('${DateTime.tryParse('${m['startTime']}')?.toLocal().toString().substring(0, 16) ?? ''}', style: VText.b(12, color: VColors.muted)),
            const SizedBox(width: 10),
            Text('${((m['leaguePointsEarned'] as num?) ?? 0) >= 0 ? '+' : ''}${m['leaguePointsEarned'] ?? 0}', style: VText.d(15, weight: FontWeight.w900)),
          ]),
        ),
      const SizedBox(height: 14),
      Text('Members (${members.length})', style: VText.d(20, weight: FontWeight.w900)),
      const SizedBox(height: 8),
      Panel(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (final m in members)
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(names['${m['puuid']}'] == null ? 'Player' : '${names['${m['puuid']}']!.$1}#${names['${m['puuid']}']!.$2}', style: VText.b(14, weight: FontWeight.w700)),
              trailing: Text(m['puuid'] == s.riot.active?.puuid ? 'You' : m['role'] == 'OWNER' ? 'Owner' : '', style: VText.b(12, color: VColors.muted)),
            ),
        ]),
      ),
      if (crests.isNotEmpty) ...[
        const SizedBox(height: 14),
        Text('Crests', style: VText.d(20, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        for (final c in crests)
          Panel(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              const Icon(Icons.workspace_premium, color: VColors.gold),
              const SizedBox(width: 10),
              Expanded(child: Text('${c['rosterName'] ?? ''} · ${c['conference'] ?? ''}'.replaceAll('_', ' '), style: VText.b(13, weight: FontWeight.w700))),
              Text('${c['points'] ?? 0} pts', style: VText.b(12, color: VColors.muted)),
            ]),
          ),
      ],
    ];
  }
}

// ---------------------------------------------------------------- rank history

class RankHistoryScreen extends StatefulWidget {
  const RankHistoryScreen({super.key, this.puuid, this.title = 'RANK HISTORY'});
  final String? puuid;
  final String title;
  @override
  State<RankHistoryScreen> createState() => _RankHistoryScreenState();
}

class _RankHistoryScreenState extends State<RankHistoryScreen> {
  RankProfile? rank;
  Map<String, SeasonInfo> seasons = {};
  String? error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (rank == null && error == null) _load();
  }

  Future<void> _load() async {
    final s = AppScope.of(context);
    final a = s.riot.active;
    if (a == null) return;
    try {
      final api = profileApi(s);
      final r = await api.rankProfile(a, puuid: widget.puuid, currentAct: s.riot.act?.actId ?? '');
      final ss = await api.seasons(a).catchError((_) => <String, SeasonInfo>{});
      if (mounted) {
        setState(() {
          rank = r;
          seasons = ss;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e is RiotException ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.content.ensureRanks();
    String actName(String id) {
      final i = seasons[id.toLowerCase()];
      if (i == null) return 'Act';
      return i.parent.isEmpty ? i.name : '${i.parent} · ${i.name}';
    }

    final acts = [...?rank?.acts]..sort((x, y) => (seasons[y.seasonId.toLowerCase()]?.start ?? DateTime(2000)).compareTo(seasons[x.seasonId.toLowerCase()]?.start ?? DateTime(2000)));
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: rank == null
          ? (error != null ? _need(error!) : const Center(child: CircularProgressIndicator()))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
              Panel(
                child: Row(children: [
                  Expanded(child: Column(children: [Text('Current', style: VText.b(12, color: VColors.muted)), RankBadge(tier: rank!.tier, size: 54, label: false), Text(rankName(s, rank!.tier), style: VText.b(14, weight: FontWeight.w800)), Text('${rank!.rr} RR', style: VText.b(12, color: VColors.muted))])),
                  Expanded(child: Column(children: [Text('Peak · ${actName(rank!.peakSeason)}', textAlign: TextAlign.center, style: VText.b(12, color: VColors.muted)), RankBadge(tier: rank!.peakTier, size: 54, label: false), Text(rankName(s, rank!.peakTier), style: VText.b(14, weight: FontWeight.w800))])),
                ]),
              ),
              const SizedBox(height: 14),
              Text('Every act', style: VText.d(20, weight: FontWeight.w900)),
              const SizedBox(height: 8),
              for (final act in acts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Panel(
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      RankBadge(tier: act.tier, size: 34, label: false),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(actName(act.seasonId), style: VText.b(14, weight: FontWeight.w800)),
                          Text('${rankName(s, act.tier)}${act.tier >= 3 ? ' · ${act.rr} RR' : ''} · ${act.wins}W of ${act.games}', style: VText.b(12, color: VColors.muted)),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('PEAK', style: VText.m(8)),
                        RankBadge(tier: act.peakTier, size: 24, label: false),
                      ]),
                    ]),
                  ),
                ),
              if (acts.isEmpty) const Muted('No ranked acts yet.'),
            ]),
    );
  }
}


/// Everyone's current and peak rank, looked up once (10 minutes) and shared by
/// Live, the party, matches and profiles, so a rank never shows "Unranked" by mistake.
class RankCache {
  static final Map<String, (DateTime, Future<RankProfile?>)> _m = {};
  static final Map<String, RankProfile> _good = {};
  static final Map<String, ValueNotifier<RankProfile?>> _watch = {};
  static int _running = 0;
  static final List<Completer<void>> _wait = [];

  /// Riot rate-limits rank lookups, so at most 4 run at once (a full lobby is 10).
  static Future<T> _slot<T>(Future<T> Function() run) async {
    while (_running >= 4) {
      final c = Completer<void>();
      _wait.add(c);
      await c.future;
    }
    _running++;
    try {
      return await run();
    } finally {
      _running--;
      if (_wait.isNotEmpty) _wait.removeAt(0).complete();
    }
  }

  // 17.0: ranks are remembered on this device (tier, RR, peak), so they show
  // at once on the next launch while a fresh lookup runs.
  static Map<String, dynamic>? _disk;
  static Map<String, dynamic> get _stored {
    if (_disk != null) return _disk!;
    try {
      final raw = StorePrefs.instance.get<String>('rank.cache');
      _disk = raw.isEmpty ? {} : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      _disk = {};
    }
    return _disk!;
  }

  static RankProfile? _fromDisk(String puuid) {
    final v = _stored[puuid];
    if (v is! List || v.length < 3) return null;
    return RankProfile(tier: (v[0] as num).toInt(), rr: (v[1] as num).toInt(), peakTier: (v[2] as num).toInt(), peakSeason: '', acts: const []);
  }

  static Timer? _save;
  static void _remember(String puuid, RankProfile r) {
    _stored[puuid] = [r.tier, r.rr, r.peakTier];
    // Keep the newest 400.
    if (_stored.length > 400) _stored.remove(_stored.keys.first);
    _save?.cancel();
    _save = Timer(const Duration(seconds: 3), () => StorePrefs.instance.put('rank.cache', jsonEncode(_stored)));
  }

  /// The last known rank right away (memory, then this device), or null.
  static RankProfile? known(String puuid) => _good[puuid] ?? _fromDisk(puuid);

  /// Updates when a fresh rank comes in; failed lookups retry by themselves
  /// (after 4, 12 and 30 seconds), so a rank never stays on "?".
  static ValueNotifier<RankProfile?> watch(AppScope s, String puuid) {
    final n = _watch.putIfAbsent(puuid, () => ValueNotifier(known(puuid)));
    of(s, puuid).then((r) {
      if (r != null) n.value = r;
    });
    return n;
  }

  static Future<RankProfile?> of(AppScope s, String puuid, {int attempt = 0}) {
    final hit = _m[puuid];
    if (hit != null && DateTime.now().difference(hit.$1) < const Duration(minutes: 10)) return hit.$2;
    final a = s.riot.active;
    if (a == null || puuid.isEmpty) return Future.value(known(puuid));
    Future<RankProfile?> load() async {
      for (var i = 0; i < 2; i++) {
        try {
          final act = await s.riot.currentActId(a);
          final r = await _slot(() => ProfileApi(s.riot.client).rankProfile(a, puuid: puuid, currentAct: act));
          _good[puuid] = r;
          _remember(puuid, r);
          _watch[puuid]?.value = r;
          return r;
        } catch (_) {
          await Future.delayed(Duration(milliseconds: 1200 * (i + 1)));
        }
      }
      // Failed: show the last known rank and try again soon, by itself.
      _m.remove(puuid);
      if (attempt < 3) {
        Future.delayed(Duration(seconds: const [4, 12, 30][attempt]), () => of(s, puuid, attempt: attempt + 1));
      }
      return known(puuid);
    }

    final f = load();
    _m[puuid] = (DateTime.now(), f);
    return f;
  }
}

/// Current and peak rank icons (and names), always both: Live, party, matches.
class RankPair extends StatelessWidget {
  const RankPair({super.key, required this.puuid, this.fallbackTier = 0, this.size = 22, this.names = true, this.vertical = false, this.peak = true});
  final String puuid;
  final int fallbackTier;
  final double size;
  final bool names, vertical, peak;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.content.ensureRanks();
    return ValueListenableBuilder<RankProfile?>(
      valueListenable: RankCache.watch(s, puuid),
      builder: (context, r, _) {
        final loading = r == null && puuid.isNotEmpty;
        // The game's own number (party, presence, match) wins when Riot's rank lookup came back empty.
        final cur = (r == null || r.tier < 3) && fallbackTier >= 3 ? fallbackTier : (r?.tier ?? fallbackTier);
        final peak = math.max(r?.peakTier ?? 0, cur);
        Widget one(String label, int tier, {int? rr}) {
          final t = s.content.rank(tier);
          final w = names ? (size * 2.6).clamp(60.0, 86.0) : null;
          return SizedBox(width: w, child: Column(crossAxisAlignment: vertical ? CrossAxisAlignment.end : CrossAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: size,
              height: size,
              child: loading && fallbackTier < 3
                  ? const Padding(padding: EdgeInsets.all(4), child: CircularProgressIndicator(strokeWidth: 1.5))
                  : t == null || t.icon.isEmpty || tier < 3
                      ? Icon(Icons.help_outline, size: size * 0.8, color: VColors.muted)
                      : webImage(t.icon),
            ),
            if (names) ...[
              const SizedBox(height: 2),
              // The full rank name always fits: it scales down instead of being cut.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(tier < 3 ? 'UNRANKED' : rankName(s, tier).toUpperCase(), maxLines: 1, softWrap: false, style: VText.b(10, weight: FontWeight.w800, color: tier < 3 ? VColors.muted : VColors.text)),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(rr != null && tier >= 3 ? '$label · $rr RR' : label, maxLines: 1, softWrap: false, style: VText.m(7, color: label == 'PEAK' ? VColors.gold : VColors.muted)),
              ),
            ],
          ]));
        }

        final kids = [one('NOW', cur, rr: r?.rr), if (this.peak) ...[const SizedBox(width: 4, height: 4), one('PEAK', peak)]];
        return vertical ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: kids) : Row(mainAxisSize: MainAxisSize.min, children: kids);
      },
    );
  }
}
