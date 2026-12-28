// Advanced stats (Profile → Advanced stats), laid out like a tracker.gg profile.
// Pick the mode and the act at the top: they stay the same in every section and
// for both sources. VALOWISH works every number out from your Riot matches
// (default), or your public tracker.gg profile with its Tracker Score and
// percentiles.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/career_stats.dart';
import '../data/discover_data.dart';
import '../data/queues.dart';
import '../data/tracker_gg.dart';
import '../riot/riot_client.dart';
import '../riot/riot_web_auth.dart' show riotWebEnvironment;
import 'match_details.dart';
import 'net_image.dart';
import 'player_profile.dart' show openPlayerProfile;
import 'profile_tools.dart' show RankBadge, rankName;
import 'riot_screens.dart' show WebPageGone;
import 'theme.dart';
import 'widgets.dart';

/// Modes, in tracker.gg's order ('' = every mode).
const _kModes = [
  ('competitive', 'Competitive'),
  ('premier', 'Premier'),
  ('unrated', 'Unrated'),
  ('swiftplay', 'Swiftplay'),
  ('spikerush', 'Spike Rush'),
  ('deathmatch', 'Deathmatch'),
  ('hurm', 'Team Deathmatch'),
  ('custom', 'Customs'),
  ('', 'All modes'),
];

const _kSections = [
  ('overview', 'Overview', Icons.dashboard_outlined),
  ('performance', 'Performance', Icons.show_chart),
  ('activity', 'Activity', Icons.calendar_view_month),
  ('playtime', 'Playtime', Icons.timer_outlined),
  ('agents', 'Agents', Icons.person_outline),
  ('maps', 'Maps', Icons.map_outlined),
  ('weapons', 'Weapons', Icons.gps_fixed),
  ('teammates', 'Teammates', Icons.groups_outlined),
  ('encounters', 'Encounters', Icons.people_alt_outlined),
  ('matches', 'Matches', Icons.sports_esports_outlined),
];

/// One day of play for the Activity calendar.
class _Day {
  int matches = 0, wins = 0, losses = 0, kills = 0, deaths = 0, ms = 0;
}

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key, this.visible = true});
  final bool visible;
  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  String mode = 'competitive';
  /// Act id; '' = every act; null = the current act.
  String? act;
  String source = 'riot';
  String section = 'overview';
  String metric = 'acs';
  String activity = 'time';
  String _loadedFor = '';

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureMaps();
    DiscoverData.instance.ensureAgents();
    DiscoverData.instance.ensureWeapons();
    Queues.instance.ensure();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        mode = p.getString('stats.mode') ?? mode;
        section = p.getString('stats.section') ?? section;
        if (!_kSections.any((x) => x.$1 == section)) section = 'overview';
      });
    });
  }

  Future<void> _pref(String k, String v) async => (await SharedPreferences.getInstance()).setString(k, v);

  String _weaponName(AppScope s, String id) {
    for (final w in s.catalog.weaponList) {
      if (w.id.toLowerCase() == id) return w.name;
    }
    return 'Weapon';
  }

  void _ensureLoaded(AppScope s) {
    final a = s.riot.active;
    if (a == null || !widget.visible) return;
    final key = '${a.puuid}|$mode';
    if (_loadedFor == key) return;
    _loadedFor = key;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await CareerStats.instance.restore(a.puuid);
      await TrackerGg.instance.restore(a.puuid, a.riotId);
      final p = await SharedPreferences.getInstance();
      if (mounted) setState(() => source = p.getString('stats.source.${a.puuid}') ?? 'riot');
      if (!kIsWeb || a.linked) {
        unawaited(CareerStats.instance.loadActs(s.riot));
        await s.content.ensureMatchData();
        await CareerStats.instance.load(s.riot, mode, weaponName: (id) => _weaponName(s, id));
        if (s.riot.rankInfo == null && !s.riot.profileBusy) unawaited(s.riot.loadProfile(s.content));
      }
    });
  }

  List<({String id, String name, DateTime start, DateTime end, bool active})> _acts(RiotAccount a) => CareerStats.instance.acts[a.puuid] ?? const [];

  String _actId(RiotAccount a) {
    if (act != null) return act!;
    final acts = _acts(a);
    return acts.where((x) => x.active).firstOrNull?.id ?? acts.firstOrNull?.id ?? '';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([CareerStats.instance, TrackerGg.instance, DiscoverData.instance]),
      builder: (context, _) => Live(builder: (context, s) {
        final a = s.riot.active;
        final phone = MediaQuery.sizeOf(context).width < 900;
        final pad = EdgeInsets.fromLTRB(16, 8, 16, phone ? 140 : 40);
        if (a == null || !s.data.isRiotProfile) {
          return ListView(padding: pad, children: [
            const ScreenTitle('ADVANCED STATS', eyebrow: 'LIKE TRACKER.GG'),
            Panel(
              accent: VColors.red,
              child: Text(a == null ? 'Add a Riot account (Riot → Accounts) to see your stats.' : 'Switch to a Riot account to see its stats.', style: VText.b(13)),
            ),
          ]);
        }
        _ensureLoaded(s);
        final actId = _actId(a);
        return ListView(padding: pad, children: [
          ScreenTitle('ADVANCED STATS', eyebrow: a.riotId.toUpperCase()),
          CutTabs(
            tabs: const [('riot', 'VALOWISH (from Riot)'), ('tracker', 'tracker.gg')],
            value: source,
            onChanged: (v) async {
              setState(() => source = v);
              await _pref('stats.source.${a.puuid}', v);
            },
          ),
          const SizedBox(height: 10),
          _filters(s, a, actId),
          const SizedBox(height: 10),
          _sectionBar(),
          const SizedBox(height: 12),
          if (source == 'riot') ..._riot(context, s, a, actId) else ..._tracker(context, s, a, actId),
        ]);
      }),
    );
  }

  // ---------------------------------------------------------------- shared filters

  Widget _filters(AppScope s, RiotAccount a, String actId) {
    final acts = _acts(a);
    return Panel(
      padding: const EdgeInsets.all(10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          SizedBox(width: 40, child: Text('MODE', style: VText.m(9))),
          Expanded(
            child: SizedBox(
              height: 36,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final m in _kModes)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(m.$2),
                      selected: mode == m.$1,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => mode = m.$1);
                        _pref('stats.mode', m.$1);
                      },
                    ),
                  ),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          SizedBox(width: 40, child: Text('ACT', style: VText.m(9))),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                isDense: true,
                value: acts.any((x) => x.id == actId) ? actId : '',
                items: [
                  for (final x in acts)
                    DropdownMenuItem(value: x.id, child: Text('${x.name}${x.active ? ' · current' : ''}', style: VText.b(13, weight: FontWeight.w700))),
                  DropdownMenuItem(value: '', child: Text(source == 'riot' ? 'Every act (all loaded matches)' : 'Every act', style: VText.b(13, weight: FontWeight.w700))),
                ],
                onChanged: (v) => setState(() => act = v ?? ''),
              ),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _sectionBar() => SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final x in _kSections)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                avatar: Icon(x.$3, size: 16, color: section == x.$1 ? VColors.white : VColors.muted),
                label: Text(x.$2),
                selected: section == x.$1,
                showCheckmark: false,
                onSelected: (_) {
                  setState(() => section = x.$1);
                  _pref('stats.section', x.$1);
                },
              ),
            ),
        ]),
      );

  // ---------------------------------------------------------------- VALOWISH (from Riot)

  List<MatchLine> _lines(RiotAccount a, String actId) {
    final the = _acts(a).where((x) => x.id == actId).firstOrNull;
    return CareerStats.instance.lines(a.puuid).where((x) {
      if (mode == 'custom') {
        if (x.queue.isNotEmpty && x.queue != 'custom') return false;
      } else if (mode.isNotEmpty && x.queue != mode) {
        return false;
      }
      if (the != null && (x.start.isBefore(the.start) || x.start.isAfter(the.end))) return false;
      return true;
    }).toList()
      ..sort((p, q) => q.start.compareTo(p.start));
  }

  List<Widget> _riot(BuildContext context, AppScope s, RiotAccount a, String actId) {
    final cs = CareerStats.instance;
    final dd = DiscoverData.instance;
    final lines = _lines(a, actId);
    final t = StatTotals(lines);
    String mapName(String path) => dd.mapByUrl(path)?.name ?? s.content.named('maps', path)?.name ?? 'Map';
    String agentName(String id) => dd.agent(id)?.name ?? s.content.named('agents', id)?.name ?? 'Agent';
    final out = <Widget>[
      if (kIsWeb && !a.linked)
        Panel(
          accent: VColors.amber,
          child: Text('VALOWISH works these out from Riot, which the web app can\'t reach. Open the app on your phone or computer. The tracker.gg tab works here with what you connected in the app.', style: VText.b(13)),
        ),
      if (cs.error.isNotEmpty) Panel(accent: VColors.amber, padding: const EdgeInsets.all(12), child: Text(cs.error, style: VText.b(13, color: VColors.amber))),
      if (cs.busy)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 10),
            Expanded(child: Muted(cs.progress, size: 12)),
          ]),
        ),
    ];
    if (section == 'playtime') {
      out.add(_playtime(context, s, a, agentName));
      return out;
    }
    if (lines.isEmpty) {
      out.addAll([
        Panel(child: Text(cs.busy ? 'Working out your matches…' : 'No ${_modeName(mode)} matches in this act loaded yet. Load older matches or pick another act.', style: VText.b(13))),
        const SizedBox(height: 10),
        _more(s, a),
      ]);
      return out;
    }
    out.addAll(switch (section) {
      'performance' => _riotPerformance(context, lines, t),
      'activity' => [_activity(context, _daysFromLines(lines))],
      'playtime' => [_playtime(context, s, a, agentName)],
      'agents' => [_agents(context, t, agentName), const SizedBox(height: 12), _roles(t)],
      'maps' => [_maps(context, t, mapName)],
      'weapons' => [_weapons(context, t)],
      'teammates' => [_people(context, lines, mates: true)],
      'encounters' => [_people(context, lines, mates: false)],
      'matches' => [_matches(context, s, a, lines, mapName, agentName)],
      _ => _riotOverview(context, s, a, t),
    });
    out.addAll([
      const SizedBox(height: 12),
      _more(s, a),
      const SizedBox(height: 8),
      Muted('${lines.length} match${lines.length == 1 ? '' : 'es'} worked out on this device from Riot. KAST counts a round with a kill, an assist, surviving, or a trade (your killer died within 5 seconds). Clutches are rounds won as the last player alive on your team.', size: 11),
    ]);
    return out;
  }

  List<Widget> _riotOverview(BuildContext context, AppScope s, RiotAccount a, StatTotals t) {
    final rank = s.riot.profileFor == a.puuid ? s.riot.rankInfo : null;
    final hours = t.playMs / 3600000;
    return [
      _Hero(
        rank: rank,
        peakInMatches: t.peakTier,
        showRank: mode == 'competitive' || mode == 'premier' || mode.isEmpty,
        summary: '${t.matches} match${t.matches == 1 ? '' : 'es'} · ${hours < 1 ? '${(hours * 60).round()} min' : '${hours.toStringAsFixed(1)} h'} played · ${t.wins}W ${t.losses}L${t.draws > 0 ? ' ${t.draws}D' : ''}',
      ),
      const SizedBox(height: 12),
      _grid(context, 4, [
        _BigStat('Damage/Round', t.adr.toStringAsFixed(1), t.adr >= 150 ? VColors.green : VColors.text),
        _BigStat('K/D Ratio', t.kd.toStringAsFixed(2), t.kd >= 1 ? VColors.green : VColors.red),
        _BigStat('Headshot %', '${(t.hs * 100).toStringAsFixed(1)}%', VColors.gold),
        _BigStat('Win %', '${(t.winRate * 100).toStringAsFixed(1)}%', t.winRate >= .5 ? VColors.green : VColors.red),
      ]),
      const SizedBox(height: 8),
      _grid(context, 6, [
        _SmallStat('Wins', '${t.wins}'),
        _SmallStat('KAST', '${(t.kast * 100).toStringAsFixed(1)}%'),
        _SmallStat('DDΔ/Round', '${t.ddDelta >= 0 ? '+' : ''}${t.ddDelta.toStringAsFixed(0)}', color: t.ddDelta >= 0 ? VColors.green : VColors.red),
        _SmallStat('Kills', '${t.kills}'),
        _SmallStat('Deaths', '${t.deaths}'),
        _SmallStat('Assists', '${t.assists}'),
        _SmallStat('ACS', t.acs.toStringAsFixed(1)),
        _SmallStat('KAD Ratio', t.kad.toStringAsFixed(2)),
        _SmallStat('Kills/Round', t.kpr.toStringAsFixed(2)),
        _SmallStat('First Bloods', '${t.firstKills}'),
        _SmallStat('Flawless Rounds', '${t.flawless}'),
        _SmallStat('Aces', '${t.aces}'),
        _SmallStat('Clutches', '${t.clutchesWon}'),
        _SmallStat('First Deaths', '${t.firstDeaths}'),
        _SmallStat('Econ Rating', t.econ.toStringAsFixed(0)),
        _SmallStat('Most Kills (Match)', '${t.mostKills}'),
        _SmallStat('Plants', '${t.plants}'),
        _SmallStat('Defuses', '${t.defuses}'),
        _SmallStat('Match MVPs', '${t.mvps}'),
        _SmallStat('Team MVPs', '${t.teamMvps}'),
        _SmallStat('2K / 3K', '${t.multi(0)} / ${t.multi(1)}'),
        _SmallStat('4K', '${t.multi(2)}'),
        _SmallStat('Damage', _thousands(t.damage)),
        _SmallStat('Rounds', '${t.rounds}'),
      ]),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, box) {
        final left = [_accuracy(t), const SizedBox(height: 12), _sides(t)];
        final right = [_clutches(t), const SizedBox(height: 12), _roles(t)];
        if (box.maxWidth < 900) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...left, const SizedBox(height: 12), ...right]);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
        ]);
      }),
    ];
  }

  List<Widget> _riotPerformance(BuildContext context, List<MatchLine> lines, StatTotals t) {
    final chron = lines.reversed.take(60).toList();
    double v(MatchLine x) {
      final shots = x.head + x.body + x.legs;
      return switch (metric) {
        'kd' => x.deaths == 0 ? x.kills.toDouble() : x.kills / x.deaths,
        'adr' => x.rounds == 0 ? 0 : x.damage / x.rounds,
        'hs' => shots == 0 ? 0 : x.head * 100 / shots,
        'kast' => x.rounds == 0 ? 0 : x.kast * 100 / x.rounds,
        'dd' => x.rounds == 0 ? 0 : (x.damage - x.received) / x.rounds,
        _ => x.rounds == 0 ? 0 : x.score / x.rounds,
      };
    }

    final pts = [for (final x in chron) v(x)];
    final recent = lines.take(10).map(v).toList(), before = lines.skip(10).map(v).toList();
    double avg(List<double> l) => l.isEmpty ? 0 : l.reduce((a, b) => a + b) / l.length;
    const metrics = [('acs', 'ACS'), ('kd', 'K/D'), ('adr', 'Damage/Round'), ('hs', 'Headshot %'), ('kast', 'KAST %'), ('dd', 'DDΔ/Round')];
    final key = metrics.any((m) => m.$1 == metric) ? metric : 'acs';
    final label = metrics.firstWhere((m) => m.$1 == key).$2;
    String f(double x) => key == 'kd' ? x.toStringAsFixed(2) : x.toStringAsFixed(key == 'hs' || key == 'kast' ? 1 : 0);
    return [
      _Section('Performance over your matches', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final m in metrics)
            ChoiceChip(label: Text(m.$2), selected: key == m.$1, showCheckmark: false, visualDensity: VisualDensity.compact, onSelected: (_) => setState(() => metric = m.$1)),
        ]),
        const SizedBox(height: 12),
        SizedBox(height: 180, child: CustomPaint(painter: _LineChart(pts, wins: [for (final x in chron) x.won], color: VColors.red))),
        const SizedBox(height: 6),
        const Muted('Oldest on the left, newest on the right · green dots are wins, red losses', size: 11),
        const SizedBox(height: 12),
        _grid(context, 3, [
          _BigStat('$label · last 10', f(avg(recent)), VColors.text),
          _BigStat('$label · before', before.isEmpty ? '—' : f(avg(before)), VColors.muted),
          _BigStat('Trend', before.isEmpty ? '—' : '${avg(recent) >= avg(before) ? '▲' : '▼'} ${f((avg(recent) - avg(before)).abs())}',
              before.isEmpty ? VColors.muted : avg(recent) >= avg(before) ? VColors.green : VColors.red),
        ]),
      ])),
      const SizedBox(height: 12),
      _Section('Opening duels and multi-kills', child: _grid(context, 6, [
        _SmallStat('First Bloods', '${t.firstKills}'),
        _SmallStat('First Deaths', '${t.firstDeaths}'),
        _SmallStat('FB / FD', t.firstDeaths == 0 ? '${t.firstKills}' : (t.firstKills / t.firstDeaths).toStringAsFixed(2), color: t.firstKills >= t.firstDeaths ? VColors.green : VColors.red),
        _SmallStat('2K', '${t.multi(0)}'),
        _SmallStat('3K', '${t.multi(1)}'),
        _SmallStat('4K', '${t.multi(2)}'),
        _SmallStat('Aces', '${t.aces}'),
        _SmallStat('Econ Rating', t.econ.toStringAsFixed(0)),
        _SmallStat('Damage Taken/Round', t.rounds == 0 ? '—' : (t.received / t.rounds).toStringAsFixed(0)),
      ])),
      const SizedBox(height: 12),
      _clutches(t),
    ];
  }

  Widget _more(AppScope s, RiotAccount a) {
    final cs = CareerStats.instance;
    if (kIsWeb && !a.linked) return const SizedBox.shrink();
    return Wrap(spacing: 8, runSpacing: 8, children: [
      OutlinedButton.icon(
        onPressed: cs.busy ? null : () => cs.load(s.riot, mode, weaponName: (id) => _weaponName(s, id)),
        icon: const Icon(Icons.refresh, size: 18),
        label: const Text('CHECK FOR NEW MATCHES'),
      ),
      if (cs.hasMore(a.puuid, mode))
        OutlinedButton.icon(
          onPressed: cs.busy ? null : () => cs.load(s.riot, mode, older: true, weaponName: (id) => _weaponName(s, id)),
          icon: const Icon(Icons.history, size: 18),
          label: const Text('LOAD 20 OLDER MATCHES'),
        ),
    ]);
  }

  // ---------------------------------------------------------------- activity (both sources)

  Map<DateTime, _Day> _daysFromLines(List<MatchLine> lines) {
    final out = <DateTime, _Day>{};
    for (final x in lines) {
      final l = x.start.toLocal();
      final d = out.putIfAbsent(DateTime(l.year, l.month, l.day), _Day.new);
      d.matches++;
      if (x.won == true) d.wins++;
      if (x.won == false) d.losses++;
      d.kills += x.kills;
      d.deaths += x.deaths;
      d.ms += x.lengthMs;
    }
    return out;
  }

  Map<DateTime, _Day> _daysFromTracker(TrackerProfile p) {
    final out = <DateTime, _Day>{};
    for (final m in p.matches) {
      if (m.at == null) continue;
      final l = m.at!.toLocal();
      final d = out.putIfAbsent(DateTime(l.year, l.month, l.day), _Day.new);
      d.matches++;
      final r = m.result.toLowerCase();
      if (r.contains('vic') || r == 'win') d.wins++;
      if (r.contains('def') || r == 'loss') d.losses++;
      d.kills += (m.stat('kills')?.value ?? 0).round();
      d.deaths += (m.stat('deaths')?.value ?? 0).round();
      d.ms += ((m.stat('timePlayed')?.value ?? 0) * 1000).round();
    }
    return out;
  }

  /// A GitHub-style calendar of the last 26 weeks: playtime, K/D or win ratio per day.
  Widget _activity(BuildContext context, Map<DateTime, _Day> days) {
    final today = DateTime.now();
    final end = DateTime(today.year, today.month, today.day);
    final start = end.subtract(Duration(days: 7 * 26 - 1 + (end.weekday % 7)));
    double val(_Day d) => switch (activity) {
          'kd' => d.deaths == 0 ? d.kills.toDouble() : d.kills / d.deaths,
          'win' => d.wins + d.losses == 0 ? 0.5 : d.wins / (d.wins + d.losses),
          _ => d.ms > 0 ? d.ms / 3600000 : d.matches * 0.6,
        };
    final maxTime = days.values.isEmpty ? 1.0 : days.values.map(val).reduce(math.max);
    Color colorOf(_Day? d) {
      if (d == null || d.matches == 0) return VColors.raised;
      final v = val(d);
      if (activity == 'time') return Color.lerp(const VColor(0xFF3A1D24), VColors.red, (v / (maxTime == 0 ? 1 : maxTime)).clamp(0.15, 1))!;
      final t = activity == 'kd' ? ((v - 0.5) / 1.0).clamp(0.0, 1.0) : v.clamp(0.0, 1.0);
      return Color.lerp(VColors.red, VColors.green, t)!;
    }

    String tip(DateTime day, _Day? d) {
      final when = '${_day(day)} ${day.year}';
      if (d == null || d.matches == 0) return '$when · no matches';
      final h = d.ms / 3600000;
      return '$when · ${d.matches} match${d.matches == 1 ? '' : 'es'} · ${h < 1 ? '${(h * 60).round()} min' : '${h.toStringAsFixed(1)} h'} · '
          'K/D ${(d.deaths == 0 ? d.kills : d.kills / d.deaths).toStringAsFixed(2)} · ${d.wins}W ${d.losses}L';
    }

    final cols = <List<DateTime>>[];
    for (var d = start; !d.isAfter(end); d = d.add(const Duration(days: 1))) {
      if (cols.isEmpty || d.weekday % 7 == 0) cols.add([]);
      cols.last.add(d);
    }
    final played = days.values.where((d) => d.matches > 0).toList();
    final total = played.fold<int>(0, (a, d) => a + d.ms);
    var streak = 0, best = 0;
    for (var d = start; !d.isAfter(end); d = d.add(const Duration(days: 1))) {
      streak = (days[d]?.matches ?? 0) > 0 ? streak + 1 : 0;
      best = math.max(best, streak);
    }
    final busiest = days.entries.isEmpty ? null : days.entries.reduce((a, b) => a.value.matches >= b.value.matches ? a : b);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return _Section('Activity', trailing: Muted('last 26 weeks', size: 11), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final m in const [('time', 'Playtime'), ('kd', 'K/D'), ('win', 'Win ratio')])
          ChoiceChip(label: Text(m.$2), selected: activity == m.$1, showCheckmark: false, visualDensity: VisualDensity.compact, onSelected: (_) => setState(() => activity = m.$1)),
      ]),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, box) {
        final cell = ((box.maxWidth - 28) / cols.length - 3).clamp(8.0, 16.0);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Column(children: [
              SizedBox(height: 16),
              for (final l in const ['', 'Mon', '', 'Wed', '', 'Fri', ''])
                SizedBox(height: cell + 3, width: 26, child: Text(l, style: VText.b(9, color: VColors.muted))),
            ]),
            for (final c in cols)
              Column(children: [
                SizedBox(
                  height: 16,
                  width: cell + 3,
                  child: c.any((d) => d.day <= 7) ? Text(months[c.firstWhere((d) => d.day <= 7).month - 1], overflow: TextOverflow.visible, softWrap: false, style: VText.b(9, color: VColors.muted)) : null,
                ),
                for (final d in c)
                  Tooltip(
                    message: tip(d, days[d]),
                    child: Container(
                      width: cell,
                      height: cell,
                      margin: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(color: colorOf(days[d]), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
              ]),
          ]),
        );
      }),
      const SizedBox(height: 8),
      Muted(activity == 'time' ? 'Darker to brighter red: more time played that day.' : 'Red to green: ${activity == 'kd' ? 'K/D from 0.5 to 1.5' : 'win ratio from 0% to 100%'}. Hold or hover a day for its numbers.', size: 11),
      const SizedBox(height: 12),
      _grid(context, 4, [
        _SmallStat('Days played', '${played.length}'),
        _SmallStat('Time played', total == 0 ? '—' : '${(total / 3600000).toStringAsFixed(1)} h'),
        _SmallStat('Longest streak', '$best day${best == 1 ? '' : 's'}'),
        _SmallStat('Busiest day', busiest == null ? '—' : '${_day(busiest.key)} · ${busiest.value.matches}'),
      ]),
    ]));
  }

  // ---------------------------------------------------------------- playtime

  /// Time in VALORANT: in total, by mode, by act and by agent (every mode, whatever
  /// the filters say). Counts the matches VALOWISH has worked out.
  Widget _playtime(BuildContext context, AppScope s, RiotAccount a, String Function(String) agentName) {
    final cs = CareerStats.instance;
    final dd = DiscoverData.instance;
    final all = cs.lines(a.puuid);
    final total = all.fold<int>(0, (t, x) => t + x.lengthMs);
    String hrs(int ms) {
      final h = ms / 3600000;
      return h < 1 ? '${(ms / 60000).round()} min' : '${h.toStringAsFixed(h < 10 ? 1 : 0)} h';
    }

    Map<String, (int, int)> group(String Function(MatchLine) key) {
      final m = <String, (int, int)>{};
      for (final x in all) {
        final k = key(x);
        final v = m[k] ?? (0, 0);
        m[k] = (v.$1 + x.lengthMs, v.$2 + 1);
      }
      return Map.fromEntries(m.entries.toList()..sort((p, q) => q.value.$1.compareTo(p.value.$1)));
    }

    final acts = _acts(a);
    String actOf(MatchLine x) => acts.where((t) => !x.start.isBefore(t.start) && !x.start.isAfter(t.end)).firstOrNull?.name ?? 'Older act';
    final byMode = group((x) => x.queue.isEmpty ? 'custom' : x.queue);
    final byAct = group(actOf);
    final byAgent = group((x) => x.agent);
    Widget bars(Map<String, (int, int)> m, String Function(String) label, {Widget Function(String)? lead}) {
      if (m.isEmpty) return const Muted('Nothing yet.', size: 12);
      final most = m.values.first.$1 == 0 ? 1 : m.values.first.$1;
      return Column(children: [
        for (final e in m.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              if (lead != null) ...[lead(e.key), const SizedBox(width: 8)],
              SizedBox(width: 130, child: Text(label(e.key), overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w800))),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(value: e.value.$1 / most, minHeight: 10, backgroundColor: VColors.line, color: VColors.red),
                ),
              ),
              SizedBox(
                width: 112,
                child: Text('${hrs(e.value.$1)} · ${e.value.$2}', textAlign: TextAlign.right, style: VText.b(12, weight: FontWeight.w700)),
              ),
            ]),
          ),
      ]);
    }

    final first = all.isEmpty ? null : all.map((x) => x.start).reduce((p, q) => p.isBefore(q) ? p : q);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(
        accent: VColors.red,
        child: Wrap(spacing: 28, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.end, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('TIME IN VALORANT', style: VText.m(10)),
            Text(hrs(total), style: VText.d(44, weight: FontWeight.w900)),
          ]),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('MATCHES', style: VText.m(10)),
            Text('${all.length}', style: VText.d(28, weight: FontWeight.w900)),
          ]),
          if (all.isNotEmpty)
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('AVERAGE MATCH', style: VText.m(10)),
              Text(hrs(total ~/ all.length), style: VText.d(28, weight: FontWeight.w900)),
            ]),
          if (first != null) Muted('Since ${_day(first)} ${first.year}', size: 12),
        ]),
      ),
      const SizedBox(height: 12),
      _Section('By game mode', trailing: const Muted('time · matches', size: 11), child: bars(byMode, _modeName)),
      const SizedBox(height: 12),
      _Section('By act', trailing: const Muted('time · matches', size: 11), child: bars(byAct, (k) => k)),
      const SizedBox(height: 12),
      _Section('By agent', trailing: const Muted('time · matches', size: 11), child: bars(byAgent, agentName,
          lead: (id) => SizedBox(width: 26, height: 26, child: (dd.agent(id)?.icon ?? '').isEmpty ? const Icon(Icons.person, size: 18) : webImage(dd.agent(id)!.icon)))),
      const SizedBox(height: 12),
      if (!kIsWeb || (s.riot.active?.linked ?? false))
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          OutlinedButton.icon(
            onPressed: cs.busy ? null : () => _loadAll(s),
            icon: const Icon(Icons.all_inclusive, size: 18),
            label: const Text('LOAD MY WHOLE MATCH HISTORY'),
          ),
          if (cs.busy) Muted(cs.progress, size: 11),
        ]),
      const SizedBox(height: 6),
      Muted('Counts the ${all.length} matches VALOWISH has worked out on this device (every mode). Riot only gives your recent match history, so very old matches may be missing.', size: 11),
    ]);
  }

  /// Every mode, 20 at a time, until Riot has no more (up to 400 matches).
  Future<void> _loadAll(AppScope s) async {
    final cs = CareerStats.instance;
    final a = s.riot.active;
    if (a == null) return;
    await cs.load(s.riot, '', weaponName: (id) => _weaponName(s, id));
    for (var i = 0; i < 20 && cs.hasMore(a.puuid, '') && cs.lines(a.puuid).length < 400 && mounted; i++) {
      await cs.load(s.riot, '', older: true, weaponName: (id) => _weaponName(s, id));
    }
  }

  // ---------------------------------------------------------------- sections from Riot

  Widget _accuracy(StatTotals t) {
    Widget bar(String label, int v, Color c) {
      final p = t.shots == 0 ? 0.0 : v / t.shots;
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(width: 46, child: Text(label, style: VText.m(10))),
          Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: p, minHeight: 10, backgroundColor: VColors.line, color: c))),
          SizedBox(width: 110, child: Text('${(p * 100).toStringAsFixed(1)}% · ${_thousands(v)}', textAlign: TextAlign.right, style: VText.b(12, weight: FontWeight.w700))),
        ]),
      );
    }

    return _Section('Accuracy', child: Column(children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CustomPaint(size: const Size(46, 96), painter: _BodyPainter(t.shots == 0 ? 0 : t.head / t.shots, t.shots == 0 ? 0 : t.body / t.shots, t.shots == 0 ? 0 : t.legs / t.shots)),
        const SizedBox(width: 14),
        Expanded(child: Column(children: [bar('HEAD', t.head, VColors.gold), bar('BODY', t.body, VColors.text), bar('LEGS', t.legs, VColors.muted)])),
      ]),
      Align(alignment: Alignment.centerLeft, child: Muted('${_thousands(t.shots)} hits over ${t.matches} matches', size: 11)),
    ]));
  }

  Widget _sides(StatTotals t) {
    Widget side(String label, int won, int all, Color c) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: VText.m(10)),
            const SizedBox(height: 2),
            Text(all == 0 ? '—' : '${(won / all * 100).toStringAsFixed(0)}%', style: VText.d(28, color: c, weight: FontWeight.w900)),
            Muted('$won of $all rounds', size: 11),
          ]),
        );
    return _Section('Round win % by side', child: Row(children: [
      side('ATTACK', t.attackWins, t.attackRounds, VColors.red),
      side('DEFENSE', t.defenseWins, t.defenseRounds, VColors.green),
    ]));
  }

  Widget _clutches(StatTotals t) => _Section('Clutches', trailing: Muted('${t.clutchesWon} won of ${t.clutchTries}', size: 11), child: Column(children: [
        for (var vs = 1; vs <= 5; vs++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              SizedBox(width: 44, child: Text('1v$vs', style: VText.d(16, weight: FontWeight.w900))),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(value: t.clutchTry(vs) == 0 ? 0 : t.clutchWon(vs) / t.clutchTry(vs), minHeight: 8, backgroundColor: VColors.line, color: VColors.violet),
                ),
              ),
              SizedBox(width: 90, child: Text('${t.clutchWon(vs)} of ${t.clutchTry(vs)}', textAlign: TextAlign.right, style: VText.b(12, weight: FontWeight.w700))),
            ]),
          ),
      ]));

  Widget _roles(StatTotals t) {
    final dd = DiscoverData.instance;
    final byRole = t.by((x) => dd.agent(x.agent)?.role ?? 'Other');
    const order = ['Duelist', 'Initiator', 'Controller', 'Sentinel'];
    return _Section('Roles', child: LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth >= 560 ? 4 : 2;
      final w = (box.maxWidth - 8 * (cols - 1)) / cols;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final r in order)
          SizedBox(
            width: w,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: ShapeDecoration(color: VColors.raised, shape: cutShape(cut: 8)),
              child: Builder(builder: (context) {
                final x = byRole[r];
                final icon = dd.agents.where((g) => g.role == r).firstOrNull?.roleIcon ?? '';
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (icon.isNotEmpty) SizedBox(width: 18, height: 18, child: webImage(icon)),
                    if (icon.isNotEmpty) const SizedBox(width: 6),
                    Expanded(child: Text(r.toUpperCase(), style: VText.d(16, weight: FontWeight.w900))),
                  ]),
                  const SizedBox(height: 6),
                  if (x == null)
                    const Muted('Not played', size: 11)
                  else ...[
                    Text('${(x.winRate * 100).toStringAsFixed(0)}% win', style: VText.b(13, weight: FontWeight.w800, color: x.winRate >= .5 ? VColors.green : VColors.red)),
                    Muted('${x.matches} match${x.matches == 1 ? '' : 'es'} · KDA ${x.kad.toStringAsFixed(2)}', size: 11),
                    Muted('${x.wins}W ${x.losses}L · ADR ${x.adr.toStringAsFixed(0)}', size: 11),
                  ],
                ]);
              }),
            ),
          ),
      ]);
    }));
  }

  Widget _agents(BuildContext context, StatTotals t, String Function(String) agentName) {
    final dd = DiscoverData.instance;
    final rows = t.by((x) => x.agent).entries.toList();
    return _Section('Agents', child: _Table(
      heads: const ['AGENT', 'TIME', 'MATCHES', 'WIN %', 'K/D', 'ADR', 'ACS', 'DDΔ', 'KAST'],
      flex: const [3, 1, 1, 1, 1, 1, 1, 1, 1],
      keepOnPhone: const {0, 2, 3, 4},
      rows: [
        for (final e in rows)
          [
            Row(children: [
              SizedBox(width: 30, height: 30, child: (dd.agent(e.key)?.icon ?? '').isEmpty ? const Icon(Icons.person, size: 20) : webImage(dd.agent(e.key)!.icon)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(agentName(e.key), overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                  Text(dd.agent(e.key)?.role ?? '', style: VText.b(10, color: VColors.muted)),
                ]),
              ),
            ]),
            _cell('${(e.value.playMs / 3600000).toStringAsFixed(1)}h'),
            _cell('${e.value.matches}'),
            _cell('${(e.value.winRate * 100).toStringAsFixed(0)}%', color: e.value.winRate >= .5 ? VColors.green : VColors.red),
            _cell(e.value.kd.toStringAsFixed(2)),
            _cell(e.value.adr.toStringAsFixed(0)),
            _cell(e.value.acs.toStringAsFixed(0)),
            _cell('${e.value.ddDelta >= 0 ? '+' : ''}${e.value.ddDelta.toStringAsFixed(0)}'),
            _cell('${(e.value.kast * 100).toStringAsFixed(0)}%'),
          ],
      ],
    ));
  }

  Widget _maps(BuildContext context, StatTotals t, String Function(String) mapName) {
    final dd = DiscoverData.instance;
    final maps = t.by((x) => x.map).entries.toList();
    return _Section('Maps', child: LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth >= 1000 ? 3 : box.maxWidth >= 600 ? 2 : 1;
      final w = (box.maxWidth - 8 * (cols - 1)) / cols;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in maps)
          SizedBox(
            width: w,
            height: 132,
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: cutShape(cut: 10)),
              child: Stack(children: [
                Positioned.fill(child: (dd.mapByUrl(e.key)?.listImage ?? '').isEmpty ? const ColoredBox(color: VColors.raised) : webImage(dd.mapByUrl(e.key)!.listImage, fit: BoxFit.cover)),
                const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColor(0xF00B1015), VColor(0x770B1015)])))),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(mapName(e.key).toUpperCase(), style: VText.d(22, weight: FontWeight.w900))),
                      Text('${(e.value.winRate * 100).toStringAsFixed(0)}%', style: VText.d(24, weight: FontWeight.w900, color: e.value.winRate >= .5 ? VColors.green : VColors.red)),
                    ]),
                    Text('${e.value.matches} match${e.value.matches == 1 ? '' : 'es'} · ${e.value.wins}W ${e.value.losses}L', style: VText.b(12, weight: FontWeight.w700)),
                    const Spacer(),
                    ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: e.value.winRate, minHeight: 5, backgroundColor: const VColor(0x55FFFFFF), color: VColors.green)),
                    const SizedBox(height: 6),
                    Text('ATK ${_pct(e.value.attackWins, e.value.attackRounds)} · DEF ${_pct(e.value.defenseWins, e.value.defenseRounds)} · K/D ${e.value.kd.toStringAsFixed(2)} · ACS ${e.value.acs.toStringAsFixed(0)}',
                        style: VText.b(11, color: VColors.text)),
                  ]),
                ),
              ]),
            ),
          ),
      ]);
    }));
  }

  Widget _weapons(BuildContext context, StatTotals t) {
    final dd = DiscoverData.instance;
    final rows = t.weapons.take(16).toList();
    String icon(String n) => dd.weapons.where((w) => w.name.toLowerCase() == n.toLowerCase()).firstOrNull?.icon ?? '';
    final most = rows.isEmpty ? 1 : math.max(1, rows.first.value[0]);
    return _Section('Weapons', child: _Table(
      heads: const ['WEAPON', 'KILLS', 'HEADSHOT %', 'BODY %', 'LEGS %', 'DAMAGE'],
      flex: const [3, 1, 1, 1, 1, 1],
      keepOnPhone: const {0, 1, 2},
      rows: [
        for (final e in rows)
          [
            Row(children: [
              SizedBox(width: 70, height: 24, child: icon(e.key).isEmpty ? const SizedBox() : webImage(icon(e.key), fit: BoxFit.contain)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.key, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: e.value[0] / most, minHeight: 3, backgroundColor: VColors.line, color: VColors.red)),
                ]),
              ),
            ]),
            _cell('${e.value[0]}'),
            _cell(_pct(e.value[1], e.value[1] + e.value[2] + e.value[3]), color: VColors.gold),
            _cell(_pct(e.value[2], e.value[1] + e.value[2] + e.value[3])),
            _cell(_pct(e.value[3], e.value[1] + e.value[2] + e.value[3])),
            _cell(_thousands(e.value[4])),
          ],
      ],
    ));
  }

  /// Teammates (with you) or Encounters (against you): the players you met most and
  /// how those matches went. Tap one for their profile.
  Widget _people(BuildContext context, List<MatchLine> lines, {required bool mates}) {
    final dd = DiscoverData.instance;
    final by = <String, List<MatchLine>>{};
    final names = <String, String>{};
    final agents = <String, Map<String, int>>{};
    for (final x in lines) {
      for (final p in x.players) {
        if (p.$3 != mates) continue;
        names[p.$1] = p.$2;
        by.putIfAbsent(p.$1, () => []).add(x);
        final a = agents.putIfAbsent(p.$1, () => {});
        a[p.$4] = (a[p.$4] ?? 0) + 1;
      }
    }
    final have = lines.where((x) => x.players.isNotEmpty).length;
    final rows = by.entries.where((e) => e.value.length >= 2).toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
    String topAgent(String id) {
      final a = agents[id];
      if (a == null || a.isEmpty) return '';
      return a.entries.reduce((x, y) => x.value >= y.value ? x : y).key;
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (have < lines.length)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Muted('${lines.length - have} match${lines.length - have == 1 ? ' was' : 'es were'} worked out before VALOWISH kept who played. Check for new matches or load older ones to fill them in.', size: 11),
        ),
      _Section(mates ? 'Teammates' : 'Encounters', trailing: Muted(mates ? 'played with you 2+ times' : 'played against you 2+ times', size: 11), child: rows.isEmpty
          ? const Muted('Nobody twice yet in these matches.', size: 12)
          : _Table(
              heads: const ['PLAYER', 'MATCHES', 'WIN %', 'W - L', 'LAST'],
              flex: const [3, 1, 1, 1, 1],
              keepOnPhone: const {0, 1, 2},
              rows: [
                for (final e in rows.take(30))
                  [
                    InkWell(
                      onTap: () {
                        final id = names[e.key] ?? '';
                        final i = id.lastIndexOf('#');
                        openPlayerProfile(context, puuid: e.key, name: i < 0 ? id : id.substring(0, i), tag: i < 0 ? '' : id.substring(i + 1));
                      },
                      child: Row(children: [
                        if ((dd.agent(topAgent(e.key))?.icon ?? '').isNotEmpty) ...[
                          SizedBox(width: 26, height: 26, child: webImage(dd.agent(topAgent(e.key))!.icon)),
                          const SizedBox(width: 8),
                        ],
                        Expanded(child: Text((names[e.key] ?? '').isEmpty ? 'Hidden player' : names[e.key]!, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800))),
                      ]),
                    ),
                    _cell('${e.value.length}'),
                    _cell(_pct(e.value.where((x) => x.won == true).length, e.value.length),
                        color: e.value.where((x) => x.won == true).length * 2 >= e.value.length ? VColors.green : VColors.red),
                    _cell('${e.value.where((x) => x.won == true).length} - ${e.value.where((x) => x.won == false).length}'),
                    _cell(_day(e.value.first.start)),
                  ],
              ],
            )),
      const SizedBox(height: 8),
      Muted(mates ? 'Win % is how your matches together went.' : 'Win % is how your matches against them went.', size: 11),
    ]);
  }

  Widget _matches(BuildContext context, AppScope s, RiotAccount a, List<MatchLine> lines, String Function(String) mapName, String Function(String) agentName) {
    final dd = DiscoverData.instance;
    final shown = lines.take(60).toList();
    return _Section('Matches', trailing: Muted('${lines.length}', size: 11), child: Column(children: [
      for (final x in shown)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: kIsWeb && !a.linked ? null : () => _open(context, s, a, x.id),
              child: Container(
                padding: const EdgeInsets.fromLTRB(0, 8, 10, 8),
                decoration: BoxDecoration(
                  color: VColors.raised,
                  border: Border(left: BorderSide(width: 4, color: x.won == true ? VColors.green : x.won == false ? VColors.red : VColors.muted)),
                ),
                child: LayoutBuilder(builder: (context, box) {
                  final wide = box.maxWidth >= 640;
                  final kd = x.deaths == 0 ? x.kills.toDouble() : x.kills / x.deaths;
                  final shots = x.head + x.body + x.legs;
                  return Row(children: [
                    const SizedBox(width: 10),
                    SizedBox(width: 34, height: 34, child: (dd.agent(x.agent)?.icon ?? '').isEmpty ? const Icon(Icons.person) : webImage(dd.agent(x.agent)!.icon)),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${mapName(x.map)} · ${agentName(x.agent)}', overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                        Muted('${_day(x.start)} · ${_modeName(x.queue)}${x.place > 0 ? ' · #${x.place}' : ''}${x.matchMvp ? ' · MVP' : x.teamMvp ? ' · Team MVP' : ''}', size: 11),
                      ]),
                    ),
                    SizedBox(
                      width: 64,
                      child: Text('${x.my} : ${x.other}', textAlign: TextAlign.center,
                          style: VText.d(18, weight: FontWeight.w900, color: x.won == true ? VColors.green : x.won == false ? VColors.red : VColors.text)),
                    ),
                    if (x.tier >= 3) Padding(padding: const EdgeInsets.only(right: 6), child: RankBadge(tier: x.tier, size: 22, label: false)),
                    SizedBox(width: 78, child: Text('${x.kills} / ${x.deaths} / ${x.assists}', textAlign: TextAlign.right, style: VText.b(12, weight: FontWeight.w800))),
                    if (wide) ...[
                      SizedBox(width: 56, child: _cell(kd.toStringAsFixed(2), color: kd >= 1 ? VColors.green : VColors.red, label: 'K/D')),
                      SizedBox(width: 56, child: _cell(x.rounds == 0 ? '—' : (x.damage / x.rounds).toStringAsFixed(0), label: 'ADR')),
                      SizedBox(width: 56, child: _cell(x.rounds == 0 ? '—' : (x.score / x.rounds).toStringAsFixed(0), label: 'ACS')),
                      SizedBox(width: 56, child: _cell(_pct(x.head, shots), label: 'HS%')),
                    ],
                  ]);
                }),
              ),
            ),
          ),
        ),
    ]));
  }

  Future<void> _open(BuildContext context, AppScope s, RiotAccount a, String id) async {
    try {
      final m = MatchDetail.fromJson(await s.riot.client.matchJson(a, id));
      if (context.mounted) await Navigator.of(context).push(MaterialPageRoute(builder: (_) => MatchDetailsScreen(match: m, me: a.puuid)));
    } catch (e) {
      if (context.mounted) toast(context, 'Couldn\'t open the match: $e');
    }
  }

  // ---------------------------------------------------------------- tracker.gg

  List<Widget> _tracker(BuildContext context, AppScope s, RiotAccount a, String actId) {
    final tg = TrackerGg.instance;
    final prof = tg.profile(a.puuid, mode: mode, act: actId);
    final actName = _acts(a).where((x) => x.id == actId).firstOrNull?.name ?? 'every act';
    final out = <Widget>[
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('TRACKER.GG · ${_modeName(mode).toUpperCase()} · ${actName.toUpperCase()}', style: VText.d(18, weight: FontWeight.w900))),
            if (prof != null) Muted('Updated ${_ago(prof.at)}', size: 11),
          ]),
          const SizedBox(height: 4),
          if (prof == null)
            Muted(
              tg.connected(a.puuid)
                  ? 'Not loaded for ${_modeName(mode)} in $actName yet. VALOWISH opens your tracker.gg profile and reads these numbers.'
                  : 'VALOWISH opens your public tracker.gg profile for ${a.riotId} on this device and keeps its numbers here, with tracker.gg\'s Tracker Score and percentiles. Your profile has to be public: sign in on tracker.gg with this Riot account once.',
              size: 12,
            ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (!kIsWeb)
              FilledButton.icon(
                onPressed: () => _connect(context, a, actId),
                icon: Icon(prof == null ? Icons.download : Icons.refresh, size: 18),
                label: Text(prof == null ? 'GET FROM TRACKER.GG' : 'UPDATE'),
              ),
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse(TrackerGg.profileUrl(a.riotId)), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('OPEN ON TRACKER.GG'),
            ),
            if (tg.connected(a.puuid)) TextButton(onPressed: () => tg.forget(a.puuid), child: const Text('DISCONNECT')),
          ]),
          if (kIsWeb) const Padding(padding: EdgeInsets.only(top: 8), child: Muted('Getting new numbers needs the VALOWISH app: browsers don\'t let one site read another.', size: 11)),
        ]),
      ),
      const SizedBox(height: 12),
    ];
    if (section == 'playtime') {
      final dd = DiscoverData.instance;
      out.addAll([
        const Muted('Playtime by mode, act and agent comes from your Riot matches.', size: 11),
        const SizedBox(height: 8),
        _playtime(context, s, a, (id) => dd.agent(id)?.name ?? s.content.named('agents', id)?.name ?? 'Agent'),
      ]);
      return out;
    }
    if (section == 'encounters' || section == 'teammates') {
      out.addAll([
        const Muted('tracker.gg doesn\'t share who you played with or against with apps, so VALOWISH works this out from your Riot matches (same mode and act).', size: 11),
        const SizedBox(height: 8),
        _people(context, _lines(a, actId), mates: section == 'teammates'),
      ]);
      return out;
    }
    if (prof == null) return out;
    out.addAll(switch (section) {
      'performance' => _trkPerformance(context, prof),
      'activity' => [_activity(context, _daysFromTracker(prof)), const SizedBox(height: 6), Muted('From the ${prof.matches.length} matches tracker.gg sent.', size: 11)],
      'agents' => [_trkTable(context, prof, 'agent', 'Agents')],
      'maps' => [_trkMaps(context, prof)],
      'weapons' => [_trkTable(context, prof, 'weapon', 'Weapons')],
      'matches' => [_trkMatches(context, prof)],
      _ => _trkOverview(context, prof),
    });
    out.addAll([const SizedBox(height: 10), const Muted('Numbers, Tracker Score and percentiles from tracker.gg. VALOWISH isn\'t made by tracker.gg.', size: 11)]);
    return out;
  }

  TrackerSegment? _overviewSeg(TrackerProfile p) =>
      p.of('season').where((x) => x.playlist == mode || mode.isEmpty).firstOrNull ?? p.of('season').firstOrNull ?? p.of('playlist').firstOrNull;

  double? _avgScore(TrackerProfile p) {
    final l = [for (final m in p.matches) if (m.stat('trnPerformanceScore')?.value case final double v) v];
    return l.isEmpty ? null : l.reduce((a, b) => a + b) / l.length;
  }

  List<Widget> _trkOverview(BuildContext context, TrackerProfile p) {
    final ov = _overviewSeg(p);
    if (ov == null) return [const Muted('tracker.gg sent no overview for this mode and act.', size: 12)];
    const big = ['damagePerRound', 'kDRatio', 'headshotsPercentage', 'matchesWinPct'];
    final bigStats = [for (final k in big) ov.stat(k)].whereType<TrackerStat>().toList();
    final rank = ov.stat('rank'), peak = ov.stat('peakRank');
    final score = ov.stat('trnPerformanceScore');
    final avg = _avgScore(p);
    final rest = ov.stats.where((x) => !big.contains(x.key) && !{'rank', 'peakRank', 'trnPerformanceScore'}.contains(x.key) && x.display.isNotEmpty && x.display != 'null').toList();
    final groups = <String, List<TrackerStat>>{};
    for (final x in rest) {
      groups.putIfAbsent(x.category.isEmpty ? 'Stats' : x.category, () => []).add(x);
    }
    return [
      Panel(
        accent: VColors.red,
        child: Wrap(spacing: 24, runSpacing: 14, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final r in [rank, peak].whereType<TrackerStat>())
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (r.icon.isNotEmpty) SizedBox(width: 52, height: 52, child: webImage(r.icon)),
              const SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.name.toUpperCase(), style: VText.m(10)),
                Text(r.display, style: VText.d(22, weight: FontWeight.w900)),
              ]),
            ]),
          if (score != null || avg != null)
            _ScoreBadge(score: score?.value ?? avg!, label: score != null ? 'TRACKER SCORE' : 'TRACKER SCORE · AVG OF ${p.matches.length} MATCHES', top: score?.top ?? ''),
        ]),
      ),
      const SizedBox(height: 12),
      if (bigStats.isNotEmpty) _grid(context, 4, [for (final x in bigStats) _BigStat(x.name, x.display, VColors.text, sub: x.top)]),
      for (final g in groups.entries) ...[
        const SizedBox(height: 12),
        _Section(g.key, child: _grid(context, 6, [for (final x in g.value) _SmallStat(x.name, x.display, sub: x.top)])),
      ],
      ..._trkRoles(context, p),
    ];
  }

  List<Widget> _trkRoles(BuildContext context, TrackerProfile p) {
    final roles = p.of('role').toList();
    if (roles.isEmpty) return const [];
    return [
      const SizedBox(height: 12),
      _Section('Roles', child: _grid(context, 4, [
        for (final r in roles)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: ShapeDecoration(color: VColors.raised, shape: cutShape(cut: 8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                if (r.image.isNotEmpty) SizedBox(width: 18, height: 18, child: webImage(r.image)),
                if (r.image.isNotEmpty) const SizedBox(width: 6),
                Expanded(child: Text(r.name.toUpperCase(), style: VText.d(16, weight: FontWeight.w900))),
              ]),
              const SizedBox(height: 4),
              for (final k in const ['matchesWinPct', 'kDRatio', 'kDARatio', 'matchesPlayed'])
                if (r.stat(k) case final TrackerStat st) Muted('${st.name}: ${st.display}', size: 11),
            ]),
          ),
      ])),
    ];
  }

  List<Widget> _trkPerformance(BuildContext context, TrackerProfile p) {
    final ms = p.matches.reversed.toList();
    if (ms.isEmpty) return [const Muted('tracker.gg sent no matches for this mode and act.', size: 12)];
    const metrics = [('trnPerformanceScore', 'Tracker Score'), ('kdRatio', 'K/D'), ('damagePerRound', 'Damage/Round'), ('headshotsPercentage', 'Headshot %'), ('scorePerRound', 'ACS')];
    final key = metrics.any((m) => m.$1 == metric) ? metric : 'trnPerformanceScore';
    final pts = [for (final m in ms) m.stat(key)?.value ?? 0.0];
    bool? won(TrackerMatch m) {
      final r = m.result.toLowerCase();
      return r.contains('vic') || r == 'win' ? true : r.contains('def') || r == 'loss' ? false : null;
    }

    final avg = _avgScore(p);
    return [
      if (avg != null) ...[
        Panel(child: _ScoreBadge(score: avg, label: 'TRACKER SCORE · AVERAGE OF ${p.matches.length} MATCHES', top: '')),
        const SizedBox(height: 12),
      ],
      _Section('Performance over your matches', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final m in metrics)
            ChoiceChip(label: Text(m.$2), selected: key == m.$1, showCheckmark: false, visualDensity: VisualDensity.compact, onSelected: (_) => setState(() => metric = m.$1)),
        ]),
        const SizedBox(height: 12),
        SizedBox(height: 180, child: CustomPaint(painter: _LineChart(pts, wins: [for (final m in ms) won(m)], color: VColors.gold))),
        const SizedBox(height: 6),
        const Muted('Oldest on the left, newest on the right · green dots are wins, red losses', size: 11),
      ])),
    ];
  }

  Widget _trkTable(BuildContext context, TrackerProfile p, String type, String title) {
    final segs = p.of(type).toList();
    if (segs.isEmpty) return Muted('tracker.gg sent no $title for this mode and act.', size: 12);
    final keys = <String>[];
    for (final sg in segs) {
      for (final st in sg.stats) {
        if (!keys.contains(st.key) && keys.length < 7) keys.add(st.key);
      }
    }
    String nameOf(String k) => segs.expand((x) => x.stats).firstWhere((x) => x.key == k).name.toUpperCase();
    return _Section(title, child: _Table(
      heads: [type.toUpperCase(), for (final k in keys) nameOf(k)],
      flex: [3, for (final _ in keys) 1],
      keepOnPhone: const {0, 1, 2, 3},
      rows: [
        for (final sg in segs.take(24))
          [
            Row(children: [
              if (sg.image.isNotEmpty) SizedBox(width: type == 'weapon' ? 64 : 30, height: 26, child: webImage(sg.image, fit: BoxFit.contain)),
              if (sg.image.isNotEmpty) const SizedBox(width: 8),
              Expanded(child: Text(sg.name, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800))),
            ]),
            for (final k in keys) _cell(sg.stat(k)?.display ?? '—'),
          ],
      ],
    ));
  }

  Widget _trkMaps(BuildContext context, TrackerProfile p) {
    final segs = p.of('map').toList();
    if (segs.isEmpty) return const Muted('tracker.gg sent no Maps for this mode and act.', size: 12);
    return _Section('Maps', child: LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth >= 1000 ? 3 : box.maxWidth >= 600 ? 2 : 1;
      final w = (box.maxWidth - 8 * (cols - 1)) / cols;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final sg in segs)
          SizedBox(
            width: w,
            height: 120,
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: cutShape(cut: 10)),
              child: Stack(children: [
                Positioned.fill(child: sg.image.isEmpty ? const ColoredBox(color: VColors.raised) : webImage(sg.image, fit: BoxFit.cover)),
                const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColor(0xF00B1015), VColor(0x770B1015)])))),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(sg.name.toUpperCase(), style: VText.d(22, weight: FontWeight.w900)),
                    if (sg.stat('matchesWinPct') case final TrackerStat st) Text('${st.display} win', style: VText.b(13, weight: FontWeight.w800, color: VColors.green)),
                    const Spacer(),
                    Text([
                      for (final k in const ['matchesWon', 'matchesLost', 'kDRatio', 'damagePerRound'])
                        if (sg.stat(k) case final TrackerStat st) '${st.name} ${st.display}',
                    ].join(' · '), style: VText.b(11)),
                  ]),
                ),
              ]),
            ),
          ),
      ]);
    }));
  }

  Widget _trkMatches(BuildContext context, TrackerProfile p) {
    if (p.matches.isEmpty) return const Muted('tracker.gg sent no matches for this mode and act.', size: 12);
    return _Section('Matches', trailing: Muted('${p.matches.length}', size: 11), child: Column(children: [
      for (final m in p.matches)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Container(
            padding: const EdgeInsets.fromLTRB(0, 8, 10, 8),
            decoration: BoxDecoration(
              color: VColors.raised,
              border: Border(left: BorderSide(width: 4, color: m.result.toLowerCase().contains('vic') ? VColors.green : m.result.toLowerCase().contains('def') ? VColors.red : VColors.muted)),
            ),
            child: Row(children: [
              const SizedBox(width: 10),
              if (m.agentImage.isNotEmpty) SizedBox(width: 34, height: 34, child: webImage(m.agentImage)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${m.map}${m.mode.isEmpty ? '' : ' · ${m.mode}'}', overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                  Muted([if (m.at != null) _day(m.at!), m.result].where((x) => x.isNotEmpty).join(' · '), size: 11),
                ]),
              ),
              if (m.stat('trnPerformanceScore') case final TrackerStat st)
                Padding(padding: const EdgeInsets.only(right: 10), child: _ScoreBadge(score: st.value ?? 0, label: '', top: '', small: true)),
              SizedBox(
                width: 84,
                child: Text('${m.stat('kills')?.display ?? '—'} / ${m.stat('deaths')?.display ?? '—'} / ${m.stat('assists')?.display ?? '—'}',
                    textAlign: TextAlign.right, style: VText.b(12, weight: FontWeight.w800)),
              ),
            ]),
          ),
        ),
    ]));
  }

  Future<void> _connect(BuildContext context, RiotAccount a, String actId) async {
    final body = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => _TrackerPage(riotId: a.riotId, urls: TrackerGg.apiUrls(a.riotId, mode: mode, act: actId))));
    if (body == null) return;
    final err = await TrackerGg.instance.save(a.puuid, a.riotId, body, mode: mode, act: actId);
    if (!context.mounted) return;
    toast(context, err ?? 'tracker.gg numbers updated for ${_modeName(mode)}');
  }
}

String _modeName(String q) {
  for (final m in _kModes) {
    if (m.$1 == q) return m.$2;
  }
  if (q.isEmpty) return 'Custom';
  final n = Queues.instance.name(q);
  return n.isEmpty ? q : n;
}

String _day(DateTime d) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final l = d.toLocal();
  return '${l.day} ${m[l.month - 1]}';
}

String _pct(int a, int b) => b == 0 ? '—' : '${(a / b * 100).toStringAsFixed(0)}%';

String _thousands(int n) {
  final s = '$n';
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
}

Widget _cell(String v, {Color color = VColors.text, String? label}) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(v, textAlign: TextAlign.right, style: VText.b(12, weight: FontWeight.w700, color: color)),
        if (label != null) Text(label, style: VText.m(8, spacing: 1)),
      ],
    );

Widget _grid(BuildContext context, int maxCols, List<Widget> tiles) => LayoutBuilder(builder: (context, box) {
      final cols = math.max(2, math.min(maxCols, (box.maxWidth / 150).floor()));
      final w = (box.maxWidth - 6 * (cols - 1)) / cols;
      return Wrap(spacing: 6, runSpacing: 6, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
    });

/// tracker.gg's Tracker Score (0–1000) as a coloured badge.
class _ScoreBadge extends StatelessWidget {
  const _ScoreBadge({required this.score, required this.label, required this.top, this.small = false});
  final double score;
  final String label, top;
  final bool small;
  @override
  Widget build(BuildContext context) {
    final c = score >= 800 ? VColors.gold : score >= 600 ? VColors.green : score >= 400 ? VColors.text : VColors.red;
    final badge = Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 8 : 14, vertical: small ? 4 : 8),
      decoration: ShapeDecoration(color: c.withValues(alpha: 0.14), shape: cutShape(cut: small ? 5 : 8, side: BorderSide(color: c))),
      child: Text(score.round().toString(), style: VText.d(small ? 16 : 32, weight: FontWeight.w900, color: c)),
    );
    if (small) return badge;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      badge,
      const SizedBox(width: 10),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: VText.m(10)),
        if (top.isNotEmpty) Text(top, style: VText.b(12, weight: FontWeight.w800, color: VColors.gold)),
        Text('out of 1,000', style: VText.b(11, color: VColors.muted)),
      ]),
    ]);
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, {required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(title.toUpperCase(), style: VText.d(18, weight: FontWeight.w900))),
            if (trailing != null) trailing!,
          ]),
          const SizedBox(height: 10),
          child,
        ]),
      );
}

class _BigStat extends StatelessWidget {
  const _BigStat(this.label, this.value, this.color, {this.sub = ''});
  final String label, value, sub;
  final Color color;
  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        cut: 10,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: VText.b(12, color: VColors.muted)),
          const SizedBox(height: 2),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: VText.d(34, color: color, weight: FontWeight.w900))),
          if (sub.isNotEmpty) Text(sub, style: VText.b(11, color: VColors.gold, weight: FontWeight.w700)),
        ]),
      );
}

class _SmallStat extends StatelessWidget {
  const _SmallStat(this.label, this.value, {this.color = VColors.text, this.sub = ''});
  final String label, value, sub;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 6, side: const BorderSide(color: VColors.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: VText.d(20, color: color, weight: FontWeight.w900))),
          if (sub.isNotEmpty) Text(sub, style: VText.b(10, color: VColors.gold, weight: FontWeight.w700)),
        ]),
      );
}

/// Current and peak rank with the period summary.
class _Hero extends StatelessWidget {
  const _Hero({required this.rank, required this.peakInMatches, required this.showRank, required this.summary});
  final RankInfo? rank;
  final int peakInMatches;
  final bool showRank;
  final String summary;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = rank;
    final peak = math.max(r?.peakTier ?? 0, peakInMatches);
    Widget one(String label, int tier, String sub) => Expanded(
          child: Row(children: [
            RankBadge(tier: tier, size: 52, label: false),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: VText.m(10)),
                Text(rankName(s, tier).toUpperCase(), overflow: TextOverflow.ellipsis, style: VText.d(22, weight: FontWeight.w900)),
                if (sub.isNotEmpty) Muted(sub, size: 11),
              ]),
            ),
          ]),
        );
    return Panel(
      accent: VColors.red,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (showRank)
          Row(children: [
            one('CURRENT RATING', r?.tier ?? 0, r == null ? '' : '${r.rr} RR${r.lastChange == null ? '' : ' · last ${r.lastChange! >= 0 ? '+' : ''}${r.lastChange}'}'),
            const SizedBox(width: 12),
            one('PEAK RATING', peak, ''),
          ]),
        if (showRank) const SizedBox(height: 10),
        Text(summary, style: VText.b(13, weight: FontWeight.w700)),
      ]),
    );
  }
}

/// A table that drops columns on phones (keeps [keepOnPhone]).
class _Table extends StatelessWidget {
  const _Table({required this.heads, required this.flex, required this.rows, this.keepOnPhone = const {}});
  final List<String> heads;
  final List<int> flex;
  final List<List<Widget>> rows;
  final Set<int> keepOnPhone;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final narrow = box.maxWidth < 620;
        final cols = [for (var i = 0; i < heads.length; i++) if (!narrow || keepOnPhone.isEmpty || keepOnPhone.contains(i)) i];
        if (rows.isEmpty) return const Muted('Nothing yet.', size: 12);
        Widget line(List<Widget> cells, {bool head = false}) => Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: head ? VColors.lineHi : VColors.line))),
              child: Row(children: [
                for (final i in cols)
                  Expanded(
                    flex: flex[i],
                    child: Align(alignment: i == 0 ? Alignment.centerLeft : Alignment.centerRight, child: cells[i]),
                  ),
              ]),
            );
        return Column(children: [
          line([for (final h in heads) Text(h, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(9, spacing: 1))], head: true),
          for (final r in rows) line(r),
        ]);
      });
}

/// A line over matches, with a dot per match (green win, red loss).
class _LineChart extends CustomPainter {
  _LineChart(this.values, {required this.wins, required this.color});
  final List<double> values;
  final List<bool?> wins;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final lo = values.reduce(math.min), hi = values.reduce(math.max);
    final span = hi - lo == 0 ? 1 : hi - lo;
    final grid = Paint()..color = VColors.line;
    for (var i = 0; i <= 3; i++) {
      final y = 8 + (size.height - 16) * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    Offset at(int i) => Offset(values.length == 1 ? size.width / 2 : size.width * i / (values.length - 1), 8 + (size.height - 16) * (1 - (values[i] - lo) / span));
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    final fill = Path.from(path)
      ..lineTo(at(values.length - 1).dx, size.height)
      ..lineTo(at(0).dx, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0)]).createShader(Offset.zero & size));
    canvas.drawPath(path, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2);
    for (var i = 0; i < values.length; i++) {
      final w = i < wins.length ? wins[i] : null;
      canvas.drawCircle(at(i), 3.2, Paint()..color = w == true ? VColors.green : w == false ? VColors.red : VColors.muted);
    }
    final tp = TextPainter(text: TextSpan(text: hi.toStringAsFixed(hi.abs() < 10 ? 2 : 0), style: VText.b(10, color: VColors.muted)), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, const Offset(2, 0));
    final bp = TextPainter(text: TextSpan(text: lo.toStringAsFixed(lo.abs() < 10 ? 2 : 0), style: VText.b(10, color: VColors.muted)), textDirection: TextDirection.ltr)..layout();
    bp.paint(canvas, Offset(2, size.height - bp.height));
  }

  @override
  bool shouldRepaint(_LineChart o) => o.values != values;
}

/// The body figure with head, body and leg hit shares.
class _BodyPainter extends CustomPainter {
  _BodyPainter(this.h, this.b, this.l);
  final double h, b, l;
  @override
  void paint(Canvas canvas, Size size) {
    Color c(double v) => Color.lerp(VColors.line, VColors.gold, (v * 2).clamp(0, 1))!;
    final w = size.width, ht = size.height;
    canvas.drawCircle(Offset(w / 2, ht * .1), ht * .085, Paint()..color = c(h));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * .18, ht * .22, w * .64, ht * .38), const Radius.circular(4)), Paint()..color = c(b));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * .22, ht * .62, w * .24, ht * .38), const Radius.circular(3)), Paint()..color = c(l));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * .54, ht * .62, w * .24, ht * .38), const Radius.circular(3)), Paint()..color = c(l));
  }

  @override
  bool shouldRepaint(_BodyPainter o) => o.h != h || o.b != b || o.l != l;
}

/// tracker.gg in a browser view: shows the page (so you can pass its check), then
/// asks tracker.gg for each section from inside it and returns them together.
class _TrackerPage extends StatefulWidget {
  const _TrackerPage({required this.riotId, required this.urls});
  final String riotId;
  final Map<String, String> urls;
  @override
  State<_TrackerPage> createState() => _TrackerPageState();
}

class _TrackerPageState extends State<_TrackerPage> {
  WebViewEnvironment? _env;
  bool _ready = false, _reading = false, _done = false, _gone = false;
  String _note = 'Opening tracker.gg…';

  @override
  void initState() {
    super.initState();
    riotWebEnvironment().then((e) {
      if (mounted) {
        setState(() {
          _env = e;
          _ready = true;
        });
      }
    });
  }

  Future<void> _read(InAppWebViewController c) async {
    if (_reading || _done) return;
    final url = (await c.getUrl())?.toString() ?? '';
    if (!url.contains('tracker.gg/valorant/profile')) return;
    _reading = true;
    if (mounted) setState(() => _note = 'Reading your stats…');
    try {
      final r = await c.callAsyncJavaScript(functionBody: '''
        const out = {};
        await Promise.all(Object.entries(urls).map(async ([k, u]) => {
          try {
            const r = await fetch(u, {credentials: 'include', headers: {'Accept': 'application/json'}});
            out[k] = await r.text();
          } catch (e) { out[k] = ''; }
        }));
        return JSON.stringify(out);
      ''', arguments: {'urls': widget.urls});
      final body = '${r?.value ?? ''}';
      Map? j;
      try {
        j = jsonDecode(body) as Map;
      } catch (_) {}
      final prof = '${j?['profile'] ?? ''}'.trimLeft();
      if (j != null && prof.startsWith('{')) {
        _done = true;
        if (mounted) Navigator.of(context).pop(body);
        return;
      }
      if (mounted) setState(() => _note = 'tracker.gg is checking your browser. Finish the check on the page, VALOWISH tries again.');
    } catch (_) {
      if (mounted) setState(() => _note = 'Couldn\'t read the stats yet. Finish any check on the page, VALOWISH tries again.');
    } finally {
      _reading = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('TRACKER.GG · ${widget.riotId}')),
        body: Column(children: [
          Container(width: double.infinity, color: VColors.panel2, padding: const EdgeInsets.all(12), child: Text(_note, style: VText.b(12))),
          Expanded(
            child: _gone
                ? WebPageGone(onRetry: () => setState(() => _gone = false))
                : !_ready
                ? const Center(child: CircularProgressIndicator())
                : InAppWebView(
                    webViewEnvironment: _env,
                    initialUrlRequest: URLRequest(url: WebUri(TrackerGg.profileUrl(widget.riotId))),
                    initialSettings: InAppWebViewSettings(javaScriptEnabled: true, useHybridComposition: true, transparentBackground: false, useOnRenderProcessGone: true),
                    onRenderProcessGone: (c, _) {
                      if (mounted) setState(() => _gone = true);
                    },
                    onLoadStop: (c, u) => _read(c),
                    onUpdateVisitedHistory: (c, u, _) => Future.delayed(const Duration(seconds: 2), () => _read(c)),
                  ),
          ),
        ]),
      );
}
