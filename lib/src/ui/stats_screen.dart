// 11.0: the Stats tab, laid out like a tracker.gg profile. Two sources: VALOWISH
// works every number out from your Riot matches (default), or your public
// tracker.gg profile with its percentiles.

import 'dart:async';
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
import 'profile_tools.dart' show RankBadge, rankName;
import 'theme.dart';
import 'widgets.dart';

/// Modes you can filter by, in tracker.gg's order ('' = every mode).
const _kModes = [
  ('competitive', 'Competitive'),
  ('premier', 'Premier'),
  ('unrated', 'Unrated'),
  ('swiftplay', 'Swiftplay'),
  ('spikerush', 'Spike Rush'),
  ('deathmatch', 'Deathmatch'),
  ('hurm', 'Team Deathmatch'),
  ('', 'All modes'),
];

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key, this.visible = true});
  final bool visible;
  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  String mode = 'competitive';
  String period = 'act';
  String source = 'riot';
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
        period = p.getString('stats.period') ?? period;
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
      if (!kIsWeb) {
        await s.content.ensureMatchData();
        await CareerStats.instance.load(s.riot, mode, weaponName: (id) => _weaponName(s, id));
        if (s.riot.rankInfo == null && !s.riot.profileBusy) unawaited(s.riot.loadProfile(s.content));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([CareerStats.instance, TrackerGg.instance, DiscoverData.instance]),
      builder: (context, _) => Live(builder: (context, s) {
        final a = s.riot.active;
        final pad = EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.sizeOf(context).width < 900 ? 120 : 40);
        if (a == null || !s.data.isRiotProfile) {
          return ListView(padding: pad, children: [
            const ScreenTitle('ADVANCED STATS', eyebrow: 'LIKE TRACKER.GG'),
            Panel(
              accent: VColors.red,
              child: Text(a == null ? 'Add a Riot account (Profile → Accounts) to see your stats.' : 'Switch to a Riot account to see its stats.', style: VText.b(13)),
            ),
          ]);
        }
        _ensureLoaded(s);
        final head = <Widget>[
          ScreenTitle('ADVANCED STATS', eyebrow: a.riotId.toUpperCase()),
          CutTabs(
            tabs: const [('riot', 'From Riot (VALOWISH)'), ('tracker', 'tracker.gg')],
            value: source,
            onChanged: (v) async {
              setState(() => source = v);
              await _pref('stats.source.${a.puuid}', v);
            },
          ),
          const SizedBox(height: 12),
        ];
        return ListView(padding: pad, children: [
          ...head,
          if (source == 'riot') ..._riot(context, s, a) else ..._tracker(context, s, a),
        ]);
      }),
    );
  }

  // ---------------------------------------------------------------- from Riot

  List<Widget> _riot(BuildContext context, AppScope s, RiotAccount a) {
    final cs = CareerStats.instance;
    final dd = DiscoverData.instance;
    final actStart = s.riot.act?.actStart;
    final all = cs.lines(a.puuid).where((x) => mode.isEmpty || x.queue == mode).toList()..sort((p, q) => q.start.compareTo(p.start));
    final lines = period == 'act' && actStart != null ? all.where((x) => x.start.isAfter(actStart)).toList() : all;
    final t = StatTotals(lines);
    final rank = s.riot.profileFor == a.puuid ? s.riot.rankInfo : null;
    String mapName(String path) => dd.mapByUrl(path)?.name ?? s.content.named('maps', path)?.name ?? 'Map';
    String agentName(String id) => dd.agent(id)?.name ?? s.content.named('agents', id)?.name ?? 'Agent';

    final out = <Widget>[
      _filters(s, a),
      const SizedBox(height: 12),
      if (kIsWeb)
        Panel(
          accent: VColors.amber,
          child: Text('Your stats are worked out from Riot, which the web app can\'t reach. Open VALOWISH on your phone or computer once: the matches it works out stay there. The tracker.gg tab works here once you connect it in the app.',
              style: VText.b(13)),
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
    if (lines.isEmpty) {
      out.add(Panel(
        child: Text(cs.busy
            ? 'Working out your matches…'
            : period == 'act'
                ? 'No ${_modeName(mode)} matches this act yet. Pick "All loaded" to see older ones, or load more.'
                : 'No ${_modeName(mode)} matches loaded yet.',
            style: VText.b(13)),
      ));
      out.add(const SizedBox(height: 10));
      out.add(_more(s, a));
      return out;
    }

    final hours = t.playMs / 3600000;
    out.addAll([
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
        final wide = box.maxWidth >= 900;
        final left = [_accuracy(t), const SizedBox(height: 12), _sides(t), const SizedBox(height: 12), _clutches(t)];
        final right = [_roles(t), const SizedBox(height: 12), _agents(context, t, agentName)];
        if (!wide) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...left, const SizedBox(height: 12), ...right]);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 340, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
        ]);
      }),
      const SizedBox(height: 12),
      _maps(context, t, mapName),
      const SizedBox(height: 12),
      _weapons(context, t),
      const SizedBox(height: 12),
      _matches(context, s, a, lines, mapName, agentName),
      const SizedBox(height: 10),
      _more(s, a),
      const SizedBox(height: 8),
      const Muted('Worked out on this device from your Riot matches. KAST counts a round with a kill, an assist, surviving, or a trade (your killer died within 5 seconds). Clutches are rounds won as the last player alive on your team.', size: 11),
    ]);
    return out;
  }

  Widget _filters(AppScope s, RiotAccount a) => Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final m in _kModes)
          ChoiceChip(
            label: Text(m.$2),
            selected: mode == m.$1,
            onSelected: (_) {
              setState(() => mode = m.$1);
              _pref('stats.mode', m.$1);
            },
          ),
        const SizedBox(width: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'act', label: Text('This act')),
            ButtonSegment(value: 'all', label: Text('All loaded')),
          ],
          selected: {period},
          onSelectionChanged: (v) {
            setState(() => period = v.first);
            _pref('stats.period', v.first);
          },
        ),
      ]);

  Widget _more(AppScope s, RiotAccount a) {
    final cs = CareerStats.instance;
    if (kIsWeb) return const SizedBox.shrink();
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
      Muted('${_thousands(t.shots)} hits over ${t.matches} matches', size: 11),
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

  Widget _clutches(StatTotals t) => _Section('Clutches', child: Column(children: [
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
    return _Section('Top agents', child: _Table(
      heads: const ['AGENT', 'TIME', 'MATCHES', 'WIN %', 'K/D', 'ADR', 'ACS', 'DDΔ', 'KAST'],
      flex: const [3, 1, 1, 1, 1, 1, 1, 1, 1],
      keepOnPhone: const {0, 2, 3, 4},
      rows: [
        for (final e in rows)
          [
            Row(children: [
              SizedBox(width: 28, height: 28, child: (dd.agent(e.key)?.icon ?? '').isEmpty ? const Icon(Icons.person, size: 20) : webImage(dd.agent(e.key)!.icon)),
              const SizedBox(width: 8),
              Expanded(child: Text(agentName(e.key), overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800))),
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
    return _Section('Top maps', child: LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth >= 1000 ? 4 : box.maxWidth >= 640 ? 3 : 2;
      final w = (box.maxWidth - 8 * (cols - 1)) / cols;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in maps)
          SizedBox(
            width: w,
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: cutShape(cut: 10)),
              child: Stack(children: [
                Positioned.fill(child: (dd.mapByUrl(e.key)?.listImage ?? '').isEmpty ? const ColoredBox(color: VColors.raised) : webImage(dd.mapByUrl(e.key)!.listImage, fit: BoxFit.cover)),
                const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xEE0B1015), Color(0x660B1015)])))),
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(mapName(e.key).toUpperCase(), style: VText.d(20, weight: FontWeight.w900)),
                    Text('${(e.value.winRate * 100).toStringAsFixed(0)}% win · ${e.value.wins}W ${e.value.losses}L',
                        style: VText.b(12, weight: FontWeight.w800, color: e.value.winRate >= .5 ? VColors.green : VColors.red)),
                    const SizedBox(height: 4),
                    ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: e.value.winRate, minHeight: 5, backgroundColor: const Color(0x55FFFFFF), color: VColors.green)),
                    const SizedBox(height: 4),
                    Text('ATK ${_pct(e.value.attackWins, e.value.attackRounds)} · DEF ${_pct(e.value.defenseWins, e.value.defenseRounds)} · K/D ${e.value.kd.toStringAsFixed(2)}',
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
    final rows = t.weapons.take(10).toList();
    String icon(String n) => dd.weapons.where((w) => w.name.toLowerCase() == n.toLowerCase()).firstOrNull?.icon ?? '';
    return _Section('Top weapons', child: _Table(
      heads: const ['WEAPON', 'KILLS', 'HEADSHOT %', 'BODY %', 'LEGS %', 'DAMAGE'],
      flex: const [3, 1, 1, 1, 1, 1],
      keepOnPhone: const {0, 1, 2},
      rows: [
        for (final e in rows)
          [
            Row(children: [
              SizedBox(width: 64, height: 22, child: icon(e.key).isEmpty ? const SizedBox() : webImage(icon(e.key), fit: BoxFit.contain)),
              const SizedBox(width: 8),
              Expanded(child: Text(e.key, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800))),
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

  Widget _matches(BuildContext context, AppScope s, RiotAccount a, List<MatchLine> lines, String Function(String) mapName, String Function(String) agentName) {
    final dd = DiscoverData.instance;
    final shown = lines.take(30).toList();
    String day(DateTime d) {
      const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      final l = d.toLocal();
      return '${l.day} ${m[l.month - 1]}';
    }

    return _Section('Matches', trailing: Muted('${lines.length} shown above · newest 30 here', size: 11), child: Column(children: [
      for (final x in shown)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: kIsWeb ? null : () => _open(context, s, a, x.id),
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
                        Muted('${day(x.start)} · ${_modeName(x.queue)}${x.place > 0 ? ' · #${x.place}' : ''}${x.matchMvp ? ' · MVP' : x.teamMvp ? ' · Team MVP' : ''}', size: 11),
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
                      SizedBox(width: 56, child: _cell(kd.toStringAsFixed(2), color: kd >= 1 ? VColors.green : VColors.red)),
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

  List<Widget> _tracker(BuildContext context, AppScope s, RiotAccount a) {
    final prof = TrackerGg.instance.profile(a.puuid);
    final out = <Widget>[];
    out.add(Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(prof == null ? 'CONNECT TRACKER.GG' : 'TRACKER.GG · ${a.riotId}', style: VText.d(18, weight: FontWeight.w900)),
        const SizedBox(height: 4),
        Muted(
          prof == null
              ? 'VALOWISH opens your public tracker.gg profile for ${a.riotId} on this device and keeps its stats here, with tracker.gg\'s percentiles. Your profile has to be public: sign in on tracker.gg with this Riot account once.'
              : 'Updated ${_ago(prof.at)}. Press update to get tracker.gg\'s newest numbers.',
          size: 12,
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (!kIsWeb)
            FilledButton.icon(
              onPressed: () => _connect(context, a),
              icon: Icon(prof == null ? Icons.link : Icons.refresh, size: 18),
              label: Text(prof == null ? 'CONNECT TRACKER.GG' : 'UPDATE FROM TRACKER.GG'),
            ),
          OutlinedButton.icon(
            onPressed: () => launchUrl(Uri.parse(TrackerGg.profileUrl(a.riotId)), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('OPEN ON TRACKER.GG'),
          ),
          if (prof != null)
            TextButton(onPressed: () => TrackerGg.instance.forget(a.puuid), child: const Text('DISCONNECT')),
        ]),
        if (kIsWeb) const Padding(padding: EdgeInsets.only(top: 8), child: Muted('Connecting needs the VALOWISH app: browsers don\'t let one site read another.', size: 11)),
      ]),
    ));
    if (prof == null) return out;
    out.add(const SizedBox(height: 12));
    final overview = prof.of('season').firstOrNull ?? prof.of('playlist').firstOrNull ?? prof.segments.first;
    const big = ['damagePerRound', 'kDRatio', 'headshotsPercentage', 'matchesWinPct'];
    final bigStats = [for (final k in big) overview.stat(k)].whereType<TrackerStat>().toList();
    final rest = overview.stats.where((x) => !big.contains(x.key) && x.display.isNotEmpty && x.display != 'null').toList();
    final rankStat = overview.stat('rank');
    final peakStat = overview.stat('peakRank');
    out.addAll([
      if (rankStat != null || peakStat != null)
        Panel(
          child: Row(children: [
            for (final r in [rankStat, peakStat].whereType<TrackerStat>())
              Expanded(
                child: Row(children: [
                  if (r.icon.isNotEmpty) SizedBox(width: 44, height: 44, child: webImage(r.icon)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.name.toUpperCase(), style: VText.m(10)),
                      Text(r.display, style: VText.d(20, weight: FontWeight.w900)),
                    ]),
                  ),
                ]),
              ),
          ]),
        ),
      if (rankStat != null || peakStat != null) const SizedBox(height: 12),
      if (bigStats.isNotEmpty) _grid(context, 4, [for (final x in bigStats) _BigStat(x.name, x.display, VColors.text, sub: x.top)]),
      const SizedBox(height: 8),
      _grid(context, 6, [for (final x in rest.where((x) => x.key != 'rank' && x.key != 'peakRank')) _SmallStat(x.name, x.display, sub: x.top)]),
    ]);
    for (final type in const [('agent', 'Top agents'), ('map', 'Top maps'), ('weapon', 'Top weapons')]) {
      final segs = prof.of(type.$1).toList();
      if (segs.isEmpty) continue;
      final keys = <String>[];
      for (final sg in segs) {
        for (final st in sg.stats) {
          if (!keys.contains(st.key) && keys.length < 6) keys.add(st.key);
        }
      }
      String nameOf(String k) => segs.expand((x) => x.stats).firstWhere((x) => x.key == k).name.toUpperCase();
      out.addAll([
        const SizedBox(height: 12),
        _Section(type.$2, child: _Table(
          heads: [type.$1.toUpperCase(), for (final k in keys) nameOf(k)],
          flex: [3, for (final _ in keys) 1],
          keepOnPhone: const {0, 1, 2, 3},
          rows: [
            for (final sg in segs.take(12))
              [
                Row(children: [
                  if (sg.image.isNotEmpty) SizedBox(width: type.$1 == 'weapon' ? 56 : 28, height: 24, child: webImage(sg.image, fit: BoxFit.contain)),
                  if (sg.image.isNotEmpty) const SizedBox(width: 8),
                  Expanded(child: Text(sg.name, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800))),
                ]),
                for (final k in keys) _cell(sg.stat(k)?.display ?? '—'),
              ],
          ],
        )),
      ]);
    }
    out.addAll([
      const SizedBox(height: 10),
      const Muted('Numbers and percentiles from tracker.gg. VALOWISH isn\'t made by tracker.gg.', size: 11),
    ]);
    return out;
  }

  Future<void> _connect(BuildContext context, RiotAccount a) async {
    final body = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => _TrackerPage(riotId: a.riotId)));
    if (body == null) return;
    final err = await TrackerGg.instance.save(a.puuid, a.riotId, body);
    if (!context.mounted) return;
    if (err != null) {
      toast(context, err);
    } else {
      toast(context, 'tracker.gg connected for ${a.riotId}');
    }
  }
}

String _modeName(String q) {
  for (final m in _kModes) {
    if (m.$1 == q) return m.$2;
  }
  final n = Queues.instance.name(q);
  return n.isEmpty ? (q.isEmpty ? 'Custom' : q) : n;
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
        final cols = [for (var i = 0; i < heads.length; i++) if (!narrow || keepOnPhone.contains(i)) i];
        if (rows.isEmpty) return const Muted('Nothing yet.', size: 12);
        Widget line(List<Widget> cells, {bool head = false}) => Container(
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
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
/// reads the profile numbers the page loads and returns them.
class _TrackerPage extends StatefulWidget {
  const _TrackerPage({required this.riotId});
  final String riotId;
  @override
  State<_TrackerPage> createState() => _TrackerPageState();
}

class _TrackerPageState extends State<_TrackerPage> {
  WebViewEnvironment? _env;
  bool _ready = false, _reading = false, _done = false;
  String _note = 'Opening tracker.gg…';

  @override
  void initState() {
    super.initState();
    riotWebEnvironment().then((e) {
      if (mounted) setState(() {
        _env = e;
        _ready = true;
      });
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
        const r = await fetch(api, {credentials: 'include', headers: {'Accept': 'application/json'}});
        return await r.text();
      ''', arguments: {'api': TrackerGg.apiUrl(widget.riotId)});
      final body = '${r?.value ?? ''}';
      if (body.trimLeft().startsWith('{')) {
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
            child: !_ready
                ? const Center(child: CircularProgressIndicator())
                : InAppWebView(
                    webViewEnvironment: _env,
                    initialUrlRequest: URLRequest(url: WebUri(TrackerGg.profileUrl(widget.riotId))),
                    initialSettings: InAppWebViewSettings(javaScriptEnabled: true, useHybridComposition: true, transparentBackground: false),
                    onLoadStop: (c, u) => _read(c),
                    onUpdateVisitedHistory: (c, u, _) => Future.delayed(const Duration(seconds: 2), () => _read(c)),
                  ),
          ),
        ]),
      );
}
