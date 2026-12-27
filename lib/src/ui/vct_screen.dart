// Rank & Tools → VCT (4.0.1): VALORANT esports like the official site — live
// matches with their map score, upcoming matches and results, by league.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'esports_screen.dart' show openEsports;
import 'net_image.dart';
import 'theme.dart';
import 'widgets.dart';

void openVct(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VctScreen()));

class VctTeam {
  VctTeam(Map j)
      : name = '${j['name'] ?? 'TBD'}',
        code = '${j['code'] ?? ''}',
        image = '${j['image'] ?? ''}',
        wins = ((j['result'] as Map?)?['gameWins'] as num?)?.toInt() ?? 0,
        outcome = '${(j['result'] as Map?)?['outcome'] ?? ''}',
        record = j['record'] is Map ? '${(j['record'] as Map)['wins'] ?? 0}-${(j['record'] as Map)['losses'] ?? 0}' : '';
  final String name, code, image, outcome, record;
  final int wins;
}

class VctMatch {
  VctMatch(Map e)
      : id = '${(e['match'] as Map?)?['id'] ?? ''}',
        start = DateTime.tryParse('${e['startTime'] ?? ''}')?.toLocal(),
        state = '${e['state'] ?? ''}',
        block = '${e['blockName'] ?? ''}',
        league = '${(e['league'] as Map?)?['name'] ?? ''}',
        leagueImage = '${(e['league'] as Map?)?['image'] ?? ''}',
        bestOf = (((e['match'] as Map?)?['strategy'] as Map?)?['count'] as num?)?.toInt() ?? 0,
        teams = [for (final t in (((e['match'] as Map?)?['teams'] as List?) ?? const []).whereType<Map>()) VctTeam(t)];
  final String id, state, block, league, leagueImage;
  final DateTime? start;
  final int bestOf;
  final List<VctTeam> teams;
  bool get live => state == 'inProgress';
  bool get done => state == 'completed';
}

class VctScreen extends StatefulWidget {
  const VctScreen({super.key});
  @override
  State<VctScreen> createState() => _VctScreenState();
}

class _VctScreenState extends State<VctScreen> {
  static const _key = '0TvQnueqKa5mxJntVWt0w4LpLfEkrV1Ta8rQBb9Z';
  List<VctMatch>? matches;
  String? error;
  String tab = 'live', league = '';
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    // Live scores refresh every 30 seconds while this page is open.
    _t = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await http.get(Uri.parse('https://esports-api.service.valorantesports.com/persisted/val/getSchedule?hl=en-US&sport=val'), headers: {'x-api-key': _key}).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
      final ev = (((j['data'] as Map?)?['schedule'] as Map?)?['events'] as List? ?? const []).whereType<Map>().where((e) => e['type'] == null || e['type'] == 'match');
      final l = [for (final e in ev) VctMatch(e)];
      if (mounted) {
        setState(() {
          matches = l;
          error = null;
          if (tab == 'live' && !l.any((m) => m.live) && matches != null) tab = 'upcoming';
        });
      }
    } catch (e) {
      if (mounted && matches == null) setState(() => error = 'Couldn\'t load VCT matches ($e).');
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = matches ?? const <VctMatch>[];
    final leagues = {for (final m in all) if (m.league.isNotEmpty) m.league}.toList()..sort();
    final inLeague = all.where((m) => league.isEmpty || m.league == league).toList();
    final list = switch (tab) {
      'live' => inLeague.where((m) => m.live).toList(),
      'upcoming' => inLeague.where((m) => !m.live && !m.done).toList(),
      _ => inLeague.where((m) => m.done).toList().reversed.toList(),
    };
    return Scaffold(
      appBar: AppBar(title: const Text('VCT'), actions: [
        TextButton.icon(onPressed: () => openEsports(context), icon: const Icon(Icons.inventory_2_outlined, size: 16), label: const Text('VCT COLLECTION')),
      ]),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
          CutTabs(
            tabs: [('live', 'Live ${all.where((m) => m.live).length}'), ('upcoming', 'Upcoming'), ('results', 'Results')],
            value: tab,
            onChanged: (v) => setState(() => tab = v),
          ),
          const SizedBox(height: 10),
          if (leagues.length > 1)
            SizedBox(
              height: 38,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                Padding(padding: const EdgeInsets.only(right: 6), child: CutChip(label: 'ALL', selected: league.isEmpty, onTap: () => setState(() => league = ''))),
                for (final l in leagues) Padding(padding: const EdgeInsets.only(right: 6), child: CutChip(label: l.toUpperCase(), selected: league == l, onTap: () => setState(() => league = l))),
              ]),
            ),
          const SizedBox(height: 10),
          if (error != null) Panel(accent: VColors.amber, child: Text(error!, style: VText.b(13))),
          if (matches == null && error == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (matches != null && list.isEmpty)
            Padding(padding: const EdgeInsets.all(30), child: Center(child: Muted(tab == 'live' ? 'No VCT match is live right now.' : 'Nothing here right now.'))),
          for (final m in list) _MatchCard(m: m),
        ]),
      ),
    );
  }
}

class _MatchCard extends StatelessWidget {
  const _MatchCard({required this.m});
  final VctMatch m;
  @override
  Widget build(BuildContext context) {
    final t = m.start;
    String two(int v) => v.toString().padLeft(2, '0');
    final when = t == null ? '' : '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
    Widget team(VctTeam? x, {bool right = false}) => Expanded(
          child: Row(mainAxisAlignment: right ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
            if (!right) SizedBox(width: 34, height: 34, child: x == null || x.image.isEmpty ? const Icon(Icons.shield_outlined, color: VColors.muted) : webImage(x.image)),
            if (!right) const SizedBox(width: 8),
            Flexible(
              child: Column(crossAxisAlignment: right ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
                Text(x?.code.isNotEmpty == true ? x!.code : (x?.name ?? 'TBD'), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: VText.d(18, weight: FontWeight.w900, color: x?.outcome == 'loss' ? VColors.muted : VColors.text)),
                Text(x?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(10, color: VColors.muted)),
              ]),
            ),
            if (right) const SizedBox(width: 8),
            if (right) SizedBox(width: 34, height: 34, child: x == null || x.image.isEmpty ? const Icon(Icons.shield_outlined, color: VColors.muted) : webImage(x.image)),
          ]),
        );
    final a = m.teams.isNotEmpty ? m.teams[0] : null, b = m.teams.length > 1 ? m.teams[1] : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: VColors.panel,
        shape: cutShape(cut: 10, side: BorderSide(color: m.live ? VColors.red : VColors.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: m.id.isEmpty ? null : () => launchUrl(Uri.parse('https://valorantesports.com/match/${m.id}'), mode: LaunchMode.externalApplication),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              Row(children: [
                if (m.leagueImage.isNotEmpty) SizedBox(width: 18, height: 18, child: webImage(m.leagueImage)),
                if (m.leagueImage.isNotEmpty) const SizedBox(width: 6),
                Expanded(child: Text('${m.league}${m.block.isNotEmpty ? ' · ${m.block}' : ''}'.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(9))),
                if (m.live)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: ShapeDecoration(color: VColors.red, shape: cutShape(cut: 4)),
                    child: Text('LIVE', style: VText.m(9, color: VColors.white)),
                  )
                else
                  Text(when, style: VText.m(9)),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                team(a),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Column(children: [
                    Text(m.live || m.done ? '${a?.wins ?? 0} : ${b?.wins ?? 0}' : 'VS', style: VText.d(24, weight: FontWeight.w900, color: m.live ? VColors.red : VColors.text)),
                    if (m.bestOf > 0) Text('BO${m.bestOf}', style: VText.m(9)),
                  ]),
                ),
                team(b, right: true),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
