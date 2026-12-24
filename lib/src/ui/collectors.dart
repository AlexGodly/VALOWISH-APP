// 14.1: Collectors. Search VALOWISH users, or pick one of your VALOWISH
// friends, to see their WishCoins, level, best scores and card collection.
// Read live from their account; anyone can hide theirs.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/json_util.dart';
import '../data/minigames.dart';
import '../data/vw_friends.dart';
import '../engine/engine.dart' show fmt;
import 'card_shop.dart';
import '../data/tcg_book.dart';
import 'net_image.dart';
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';

Future<List<Map>> searchCollectors(String q) async {
  try {
    final r = await Supabase.instance.client.rpc('vw_collector_search', params: {'q': q});
    return [for (final x in (r as List? ?? const [])) if (x is Map) x];
  } catch (_) {
    return const [];
  }
}

Future<Map?> loadCollector(String username) async {
  try {
    final r = await Supabase.instance.client.rpc('vw_collector', params: {'uname': username});
    return r is Map ? r : null;
  } catch (_) {
    return null;
  }
}

/// A user's picture: a player card id → its small art.
Widget collectorPic(AppScope s, String pfp, {double size = 44, Color? border}) {
  s.catalog.ensure('playercards');
  final card = pfp.isEmpty ? null : cardItem(s.catalog, 'playercards:${pfp.toLowerCase()}');
  final img = card == null ? '' : (card.small.isNotEmpty ? card.small : card.icon);
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: VColors.bg, border: Border.all(color: border ?? VColors.lineHi, width: 1.5)),
    child: img.isEmpty ? Icon(Icons.person, color: VColors.muted, size: size * 0.6) : webImage(img, fit: BoxFit.cover),
  );
}

class CollectorsScreen extends StatefulWidget {
  const CollectorsScreen({super.key});
  @override
  State<CollectorsScreen> createState() => _CollectorsScreenState();
}

class _CollectorsScreenState extends State<CollectorsScreen> {
  String q = '';
  List<Map>? results;
  Timer? wait;

  @override
  void initState() {
    super.initState();
    VwFriends.instance.load();
  }

  @override
  void dispose() {
    wait?.cancel();
    super.dispose();
  }

  void _search(String v) {
    q = v.trim();
    wait?.cancel();
    if (q.length < 2) {
      setState(() => results = null);
      return;
    }
    wait = Timer(const Duration(milliseconds: 350), () async {
      final r = await searchCollectors(q);
      if (mounted && v.trim() == q) setState(() => results = r);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('COLLECTORS')),
      body: ListenableBuilder(
        listenable: VwFriends.instance,
        builder: (context, _) {
          final vf = VwFriends.instance;
          Widget row(Map x, {String sub = ''}) {
            final u = '${x['username'] ?? ''}';
            final xp = (x['xp'] as num?)?.toInt() ?? 0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: VColors.panel,
                shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
                child: InkWell(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectorProfile(username: u))),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      collectorPic(s, '${x['pfp'] ?? x['card'] ?? ''}'),
                      const SizedBox(width: 10),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Flexible(child: Text('@$u', overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w800))),
                          if (asList(x['badges']).isNotEmpty) ...[const SizedBox(width: 6), VwBadgeRow(data: {'badges': x['badges']}, compact: true)],
                        ]),
                        Text(sub.isNotEmpty ? sub : 'Level ${MiniStats.levelFor(xp)} · ${fmt((x['unique'] as num?) ?? 0)} cards', style: VText.b(12, color: VColors.muted)),
                      ])),
                      if (x['coins'] != null) ...[CoinAmount((x['coins'] as num).toInt(), size: 13), const SizedBox(width: 4)],
                      const Icon(Icons.chevron_right, color: VColors.muted),
                    ]),
                  ),
                ),
              ),
            );
          }

          return ListView(padding: const EdgeInsets.all(16), children: [
            TextField(
              autofocus: false,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search VALOWISH users by username'),
              onChanged: _search,
            ),
            const SizedBox(height: 12),
            if (results != null) ...[
              Text('RESULTS', style: VText.m(10)),
              const SizedBox(height: 6),
              if (results!.isEmpty) const Muted('No collector found with that name (or they hid their collection).'),
              for (final x in results!) row(x),
              const SizedBox(height: 16),
            ],
            Row(children: [
              Expanded(child: Text('MY VALOWISH FRIENDS', style: VText.m(10))),
              if (vf.loading) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
            const SizedBox(height: 6),
            if (!vf.signedIn)
              const Muted('Log in to your VALOWISH account to see your friends here.')
            else if (vf.loaded && vf.friends.isEmpty)
              const Muted('No VALOWISH friends yet. Add some in Social, or search above.')
            else
              for (final x in vf.friends) row(x, sub: 'Friend · tap to see their collection'),
          ]);
        },
      ),
    );
  }
}

class CollectorProfile extends StatefulWidget {
  const CollectorProfile({super.key, required this.username});
  final String username;
  @override
  State<CollectorProfile> createState() => _CollectorProfileState();
}

class _CollectorProfileState extends State<CollectorProfile> {
  Map? data;
  bool loaded = false;
  String kind = 'skins';

  @override
  void initState() {
    super.initState();
    loadCollector(widget.username).then((r) {
      if (mounted) {
        setState(() {
          data = r;
          loaded = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    ensureCardData(s);
    final d = data;
    return Scaffold(
      appBar: AppBar(title: Text('@${widget.username}')),
      body: !loaded
          ? const Center(child: CircularProgressIndicator())
          : d == null
              ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Muted('This collection is hidden, or this user hasn\'t started collecting yet.')))
              : ListenableBuilder(
                  listenable: Listenable.merge([s.catalog, TcgBook.instance]),
                  builder: (context, _) => _profile(context, s, d),
                ),
    );
  }

  Widget _profile(BuildContext context, AppScope s, Map d) {
    final cards = {for (final e in asMap(d['cards']).entries) '${e.key}': (e.value as num?)?.toInt() ?? 0}..removeWhere((k, v) => v <= 0);
    // Their other card games load only when one of them is opened.
    final cardGames = {for (final id in cards.keys) if (id.startsWith('tcg:')) tcgGameOf(id)}.where((g) => tcgGame(g) != null).toList();
    if (kind.startsWith('tcg:')) TcgBook.instance.ensure(kind.substring(4));
    final xp = (d['xp'] as num?)?.toInt() ?? 0;
    final lvl = MiniStats.levelFor(xp);
    final mine = CardBook(s.data).cards;
    final w = MediaQuery.sizeOf(context).width;
    final cols = w >= 1100 ? 7 : w >= 800 ? 5 : w >= 560 ? 4 : 3;
    final ofKind = [for (final id in cards.keys) if (kind.startsWith('tcg:') ? id.startsWith('$kind:') : !id.startsWith('tcg:')) cardItem(s.catalog, id)].where((x) => x.kind == kind && x.known).toList()
      ..sort((a, b) => (b.editionInfo?.rank ?? -1).compareTo(a.editionInfo?.rank ?? -1));
    final games = asMap(d['games']);
    final best = [for (final e in games.entries) (e.key, (asMap(e.value)['best'] as num?)?.toInt() ?? 0)]..sort((a, b) => b.$2.compareTo(a.$2));
    final both = cards.keys.where(mine.containsKey).length;
    var value = 0;
    for (final e in cards.entries) {
      // Card games not downloaded on this device are left out of the worth.
      if (e.key.startsWith('tcg:') && !TcgBook.instance.loaded(tcgGameOf(e.key))) continue;
      value += cardPrice(s.data, cardItem(s.catalog, e.key)) * e.value;
    }
    final recent = [for (final x in asList(d['recent'])) '$x'].where(cards.containsKey).take(8).toList();
    return CustomScrollView(slivers: [
      SliverPadding(
        padding: const EdgeInsets.all(16),
        sliver: SliverToBoxAdapter(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Panel(
              accent: VColors.gold,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  collectorPic(s, '${d['pfp'] ?? ''}', size: 64, border: VColors.gold),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('@${d['username']}', style: VText.d(24, weight: FontWeight.w900)),
                    if (asList(d['badges']).isNotEmpty || d['joined'] != null) VwBadgeRow(data: d, compact: true),
                  ])),
                ]),
                const SizedBox(height: 12),
                Wrap(spacing: 18, runSpacing: 10, children: [
                  _stat('LEVEL', '$lvl'),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('WISHCOINS', style: VText.m(8)), CoinAmount((d['coins'] as num?)?.toInt() ?? 0, size: 18)]),
                  _stat('CARDS', fmt(cards.length)),
                  _stat('COLLECTION WORTH', fmt(value)),
                  _stat('PACKS OPENED', '${d['packs'] ?? 0}'),
                  _stat('CHECK-IN STREAK', '${asMap(d['checkIn'])['n'] ?? 0} days'),
                ]),
                const SizedBox(height: 8),
                Text('You both have $both card${both == 1 ? '' : 's'} · they have ${cards.keys.where((k) => !mine.containsKey(k)).length} you don\'t', style: VText.b(12, color: VColors.muted)),
              ]),
            ),
            if (best.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('BEST SCORES', style: VText.m(10)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final b in best.take(8)) Chip(label: Text('${_gameName(b.$1)} · ${b.$2}')),
              ]),
            ],
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('LATEST CARDS', style: VText.m(10)),
              const SizedBox(height: 6),
              SizedBox(
                height: 170,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final (i, id) in recent.indexed)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: SizedBox(
                        width: 120,
                        child: CollectCard(item: cardItem(s.catalog, id), count: cards[id] ?? 0, onTap: () => openCardViewer(context, [for (final x in recent) cardItem(s.catalog, x)], i, counts: cards, owner: '${d['username']}')),
                      ),
                    ),
                ]),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final k in [...kCardKinds, for (final g in cardGames) ('tcg:$g', tcgGame(g)!.name)])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('${k.$2} ${cards.keys.where((id) => k.$1.startsWith('tcg:') ? id.startsWith('${k.$1}:') : cardItem(s.catalog, id).kind == k.$1).length}'),
                      selected: kind == k.$1,
                      onSelected: (_) => setState(() => kind = k.$1),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            if (ofKind.isEmpty) const Muted('No cards of this kind yet.'),
          ]),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 80),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 0.72),
          delegate: SliverChildBuilderDelegate(
            (c, i) {
              final it = ofKind[i];
              return CollectCard(
                item: it,
                count: cards[it.id] ?? 0,
                onTap: () => openCardViewer(context, ofKind, i, counts: cards, owner: '${d['username']}'),
                tag: mine.containsKey(it.id) ? null : Container(margin: const EdgeInsets.only(left: 4), padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), color: VColors.red, child: Text('YOU DON\'T HAVE', style: VText.b(7, weight: FontWeight.w900))),
              );
            },
            childCount: ofKind.length,
          ),
        ),
      ),
    ]);
  }

  Widget _stat(String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(k, style: VText.m(8)), Text(v, style: VText.d(18, weight: FontWeight.w900))]);

  static String _gameName(String id) => const {
        'ability': 'Ability Master', 'agentGuess': 'Agent Guess', 'kitMaster': 'Kit Master', 'kitCheck': 'Kit Check', 'callout': 'Callout Rush', 'recon': 'Recon',
        'bounty': 'Bounty Hunter', 'ladder': 'Price Ladder', 'higher': 'Higher or Lower', 'bundle': 'Bundle Guess', 'tier': 'Tier Guess', 'fireRate': 'Fire Rate',
        'buddy': 'Buddy Match', 'daily': 'Daily five', 'quiz': 'Quiz Show',
      }[id] ??
      id;
}

