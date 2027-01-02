// VALOWISH 39.0: the matches you and someone else were both in: how many you won
// as a team, how each of you did, and the last time. Riot is only asked when you
// want to see it, with pauses, and what it answered is kept on this device.
import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/big_store.dart';
import '../data/discover_data.dart';
import '../data/json_util.dart';
import '../riot/riot_client.dart';
import '../riot/riot_profile.dart';
import 'card_deck.dart' show DeckTitle;
import 'notices_screen.dart' show agoText;
import 'match_details.dart' show openMatchDetails;
import 'profile_parts.dart' show MatchTile, ProfileTile, TileGrid;
import 'profile_tools.dart' show profileApi;
import 'riot_ui.dart';
import 'theme.dart';
import 'widgets.dart';

/// What is kept of a match you shared.
class SharedMatch {
  SharedMatch(this.j);
  final Map j;
  String get id => '${j['id']}';
  DateTime get at => DateTime.tryParse('${j['date']}') ?? DateTime(2020);
  bool get team => j['team'] == true;
  bool? get won => j['won'] as bool?;
  int _n(String k) => (j[k] as num?)?.toInt() ?? 0;

  static Map<String, dynamic>? of(AppScope s, MatchDetail m, String me, Set<String> them) {
    final a = m.player(me), b = m.players.where((p) => them.contains(p.puuid)).firstOrNull;
    if (a == null || b == null) return null;
    return {...matchMap(s, m, me), 'id': m.id, 'team': a.team == b.team && m.teamRounds.length > 1, 'ek': b.kills, 'ed': b.deaths, 'eacs': b.acs.round()};
  }
}

/// Everything you two played, from what is kept.
class Duo {
  Duo(List<SharedMatch> all) : l = all..sort((a, b) => b.at.compareTo(a.at));
  final List<SharedMatch> l;
  Iterable<SharedMatch> get together => l.where((m) => m.team);
  int get wins => together.where((m) => m.won == true).length;
  int get losses => together.where((m) => m.won == false).length;
  int get against => l.where((m) => !m.team).length;
  static double _kd(int k, int d) => d == 0 ? k.toDouble() : k / d;
  double get mine => _kd(l.fold(0, (a, m) => a + m._n('k')), l.fold(0, (a, m) => a + m._n('d')));
  double get theirs => _kd(l.fold(0, (a, m) => a + m._n('ek')), l.fold(0, (a, m) => a + m._n('ed')));
  String get rate => wins + losses == 0 ? '–' : '${(wins / (wins + losses) * 100).round()}%';
}

/// Reads which matches both of you were in, for each of [mine] and [theirs].
/// Lists first (two small questions), then only the matches you shared.
Future<List<Map>> findShared(AppScope s, List<String> theirs, List<Map> had, {void Function(int done, int all)? step}) async {
  final a = s.riot.active;
  if (a == null) return had;
  final api = ProfileApi(s.riot.client), them = theirs.toSet();
  final mine = await profileApi(s).matchIds(a, a.puuid, count: 20);
  final other = <String>{};
  for (final t in theirs.take(3)) {
    other.addAll(await api.matchIds(a, t, count: 20));
    await Future<void>.delayed(const Duration(milliseconds: 350));
  }
  final known = {for (final m in had) '${m['id']}'};
  final todo = [for (final id in mine) if (other.contains(id) && !known.contains(id)) id];
  final out = [...had];
  for (final (i, id) in todo.indexed) {
    step?.call(i, todo.length);
    final j = SharedMatch.of(s, MatchDetail.fromJson(await s.riot.client.matchJson(a, id)), a.puuid, them);
    if (j != null) out.add(j);
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  return out;
}

class PlayedTogether extends StatefulWidget {
  const PlayedTogether({super.key, required this.theirs, required this.name, this.compact = false});

  /// Their Riot accounts.
  final List<String> theirs;
  final String name;

  /// On a Riot page: only a line until you ask.
  final bool compact;
  @override
  State<PlayedTogether> createState() => _PlayedTogetherState();
}

class _PlayedTogetherState extends State<PlayedTogether> {
  static const _store = 'valowish_duos_v1';
  List<Map> had = const [];
  bool busy = false, looked = false;
  String error = '';
  (int, int)? at;

  String _key(AppScope s) => '${s.riot.active?.puuid ?? ''}|${([...widget.theirs]..sort()).join(',')}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      DiscoverData.instance
        ..ensureAgents()
        ..ensureMaps();
      _read();
    });
  }

  void _read() {
    try {
      final j = jsonDecode(BigStore.instance.getString(_store) ?? '{}');
      setState(() => had = [for (final x in asList(asMap(j)[_key(AppScope.of(context))])) if (x is Map) x]);
    } catch (_) {}
  }

  Future<void> _look() async {
    final s = AppScope.of(context);
    setState(() {
      busy = true;
      error = '';
      at = null;
    });
    try {
      final l = await findShared(s, widget.theirs, had, step: (i, n) => mounted ? setState(() => at = (i, n)) : null);
      final j = Map<String, dynamic>.from(asMap(jsonDecode(BigStore.instance.getString(_store) ?? '{}')));
      l.sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
      final key = _key(s);
      j.remove(key);
      if (l.isNotEmpty) j[key] = l.take(60).toList();
      // The last 40 people, so it never grows without end.
      while (j.length > 40) {
        j.remove(j.keys.first);
      }
      await BigStore.instance.setString(_store, jsonEncode(j));
      if (mounted) setState(() => had = l);
    } catch (e) {
      if (mounted) setState(() => error = e is RiotException ? e.message : 'Riot didn\'t answer. Try again in a few minutes.');
    }
    if (mounted) {
      setState(() {
        busy = false;
        looked = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), a = s.riot.active;
    if (widget.theirs.isEmpty || a == null || a.needsSignIn && had.isEmpty) return const SizedBox.shrink();
    final d = Duo([for (final m in had) SharedMatch(m)]);
    final button = OutlinedButton.icon(
      onPressed: busy || a.needsSignIn ? null : _look,
      icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(d.l.isEmpty ? Icons.search : Icons.refresh, size: 18),
      label: Text(busy ? (at == null ? 'Looking…' : 'Match ${at!.$1 + 1} of ${at!.$2}') : d.l.isEmpty ? 'Look for matches' : 'Check again'),
    );
    if (d.l.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Panel(
          child: Row(children: [
            const Icon(Icons.group_outlined, color: VColors.violet, size: 28),
            const SizedBox(width: 13),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Played together', style: VText.d(19, weight: FontWeight.w900)),
                Text(error.isNotEmpty ? error : looked ? 'Not in your last 20 matches.' : 'See the matches you and ${widget.name} were both in.', style: VText.b(13.5, color: error.isNotEmpty ? VColors.amber : VColors.muted)),
              ]),
            ),
            const SizedBox(width: 10),
            button,
          ]),
        ),
      );
    }
    final kd = '${d.mine.toStringAsFixed(2)} / ${d.theirs.toStringAsFixed(2)}';
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DeckTitle('PLAYED TOGETHER', icon: Icons.group_outlined, color: VColors.violet, sub: 'You and ${widget.name}, ${d.l.length} match${d.l.length == 1 ? '' : 'es'}', trailing: button),
        if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(error, style: VText.b(13.5, color: VColors.amber))),
        TileGrid([
          ProfileTile('Won as a team', ProfileTile.number(d.rate), icon: Icons.emoji_events_outlined, color: VColors.green, sub: '${d.wins} won, ${d.losses} lost'),
          ProfileTile('K/D, you and them', ProfileTile.number(kd), icon: Icons.gps_fixed, color: VColors.red),
          ProfileTile('Last time', ProfileTile.number(agoText(d.l.first.at), size: 20), icon: Icons.schedule, color: VColors.gold),
          ProfileTile('Against each other', ProfileTile.number('${d.against}'), icon: Icons.compare_arrows, color: VColors.violet),
        ], phone: 2, tablet: 4, wide: 4),
        const SizedBox(height: 10),
        for (final m in d.l.take(widget.compact ? 2 : 4)) Padding(padding: const EdgeInsets.only(bottom: 8), child: MatchTile(m.j, who: m.team ? 'Same team' : 'Against', onTap: () => _open(s, m.id))),
      ]),
    );
  }

  Future<void> _open(AppScope s, String id) async {
    final a = s.riot.active;
    if (a == null) return;
    try {
      final m = MatchDetail.fromJson(await s.riot.client.matchJson(a, id));
      if (mounted) openMatchDetails(context, m, me: a.puuid);
    } catch (_) {
      if (mounted) toast(context, 'Riot didn\'t answer. Try again in a moment.');
    }
  }
}
