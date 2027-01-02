import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../riot/riot_client.dart';
import 'player_profile.dart' show openPlayerProfile;
import 'profiles.dart' show RiotNeeded;
import 'theme.dart';
import 'widgets.dart';

/// Find any player (9.0): type their Riot ID (Name#TAG) and open their profile:
/// rank, peak, matches, agents and their VALOWISH page when they share one.
/// The last searches stay on this device.
Future<void> showFindPlayer(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FindPlayerScreen()));

class FindPlayerScreen extends StatefulWidget {
  const FindPlayerScreen({super.key, this.embedded = false, this.showTitle = true, this.bottomPad = 120});
  /// Shown inside a page (Social → Find) with no app bar of its own.
  final bool embedded, showTitle;
  final double bottomPad;
  @override
  State<FindPlayerScreen> createState() => _FindPlayerScreenState();
}

class _FindPlayerScreenState extends State<FindPlayerScreen> {
  static const _key = 'player_search_recent';
  final _c = TextEditingController();
  List<Map<String, String>> recent = [];
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      try {
        final l = jsonDecode(p.getString(_key) ?? '[]') as List;
        if (mounted) setState(() => recent = [for (final x in l.whereType<Map>()) {for (final e in x.entries) '${e.key}': '${e.value}'}]);
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _remember(Map<String, String> m) async {
    recent = [m, ...recent.where((x) => x['puuid'] != m['puuid'])].take(12).toList();
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(recent));
    if (mounted) setState(() {});
  }

  Future<void> _search() async {
    final s = AppScope.of(context);
    final a = s.riot.active ?? (s.riot.accounts.isEmpty ? null : s.riot.accounts.first);
    final raw = _c.text.trim();
    final i = raw.lastIndexOf('#');
    if (i <= 0 || i == raw.length - 1) {
      setState(() => error = 'Type the full Riot ID, like Name#TAG.');
      return;
    }
    if (a == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final m = await s.riot.client.lookupRiotId(a, raw.substring(0, i), raw.substring(i + 1));
      if (!mounted) return;
      if (m == null) {
        setState(() => error = 'No player is called $raw. Check the spelling and the tag.');
      } else {
        await _remember(m);
        if (!mounted) return;
        await openPlayerProfile(context, person: true, puuid: m['puuid']!, name: m['name']!, tag: m['tag']!);
      }
    } catch (e) {
      if (mounted) setState(() => error = 'Riot didn\'t answer the search. Try again in a moment.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final body = Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: EdgeInsets.fromLTRB(16, widget.embedded ? 12 : 16, 16, widget.embedded ? widget.bottomPad : 16), children: [
            if (widget.embedded && widget.showTitle) const ScreenTitle('Find a player', eyebrow: 'ANY RIOT ID'),
            if (s.riot.accounts.isEmpty)
              const RiotNeeded(title: 'Find a player', why: 'Players are looked up through your Riot account.')
            else ...[
              Panel(
                accent: VColors.red,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Any player, by Riot ID', style: VText.d(20, weight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  const Muted('Their rank, peak, matches and agents, plus their VALOWISH page when they share one. Players on another region show what Riot shares from yours.', size: 12),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _c,
                        autofocus: !widget.embedded,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => busy ? null : _search(),
                        decoration: const InputDecoration(prefixIcon: Icon(Icons.person_search), hintText: 'Name#TAG', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: busy ? null : _search, child: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Search')),
                  ]),
                  if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: VText.b(12, color: VColors.amber))),
                ]),
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: Text('Recent', style: VText.m(11, color: VColors.muted, spacing: 2))),
                if (recent.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      setState(() => recent = []);
                      (await SharedPreferences.getInstance()).remove(_key);
                    },
                    child: const Text('Clear'),
                  ),
              ]),
              if (recent.isEmpty) const Muted('Players you look up show here.', size: 12),
              for (final r in recent)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: VColors.panel,
                    shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      leading: const Icon(Icons.history, color: VColors.muted),
                      title: Text.rich(TextSpan(children: [
                        TextSpan(text: r['name'] ?? '', style: VText.d(17, weight: FontWeight.w800)),
                        TextSpan(text: ' #${r['tag'] ?? ''}', style: VText.b(12, color: VColors.muted)),
                      ])),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => openPlayerProfile(context, person: true, puuid: r['puuid'] ?? '', name: r['name'] ?? '', tag: r['tag'] ?? ''),
                      onLongPress: () async {
                        setState(() => recent.remove(r));
                        (await SharedPreferences.getInstance()).setString(_key, jsonEncode(recent));
                      },
                    ),
                  ),
                ),
            ],
          ]),
        ),
      );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: Text('Find a player', style: VText.d(22, weight: FontWeight.w900))),
      body: body,
    );
  }
}
