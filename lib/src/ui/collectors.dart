// 14.1: Collectors. Search VALOWISH users, or pick one of your VALOWISH
// friends, to see their WishCoins, level, best scores and card collection.
// Read live from their account; anyone can hide theirs.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/catalog.dart' show Item;
import '../data/json_util.dart';
import '../data/minigames.dart';
import '../data/vw_friends.dart';
import '../engine/engine.dart' show fmt;
import 'card_market.dart';
import 'card_shop.dart';
import 'shared_profile_view.dart' show openProfileLink;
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) takeDeliveries(context, AppScope.of(context));
    });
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

          final me = s.cloud.user != null ? s.cloud.username : '';
          return ListView(padding: pagePad(context, top: 16, bottom: 40), children: [
            if (me.isNotEmpty) ...[
              Material(
                color: VColors.panel,
                shape: cutShape(cut: 10, side: const BorderSide(color: VColors.gold, width: 1.2)),
                child: ListTile(
                  leading: const Icon(Icons.badge_outlined, color: VColors.gold),
                  title: Text('MY COLLECTOR PROFILE', style: VText.d(17, weight: FontWeight.w900)),
                  subtitle: Text('See it the way others do · @$me', style: VText.b(12, color: VColors.muted)),
                  trailing: IconButton(tooltip: 'Copy my link', icon: const Icon(Icons.link), onPressed: () => shareCollector(context, me)),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectorProfile(username: me))),
                ),
              ),
              const SizedBox(height: 12),
            ],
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
  String kind = 'all', show = 'all', weapon = '', edition = '', sort = 'rarity';
  List<Map<String, dynamic>>? listings;

  // Worked out once per load (and again only when a card game finishes
  // downloading), never on every frame: big collections stay smooth.
  Map<String, int> cards = const {};
  String _sig = '';
  int value = 0, both = 0, theyOnly = 0;
  final Map<String, List<Item>> _byKind = {};
  final Map<String, int> _kindCount = {};
  List<String> cardGames = const [];

  @override
  void initState() {
    super.initState();
    loadCollector(widget.username).then((r) {
      if (!mounted) return;
      setState(() {
        data = r;
        loaded = true;
        cards = {for (final e in asMap(r?['cards']).entries) '${e.key}': (e.value as num?)?.toInt() ?? 0}..removeWhere((k, v) => v <= 0);
        cardGames = {for (final id in cards.keys) if (id.startsWith('tcg:')) tcgGameOf(id)}.where((g) => tcgGame(g) != null).toList();
      });
    });
    marketOf(widget.username).then((r) {
      if (mounted) setState(() => listings = r);
    }).catchError((_) {
      if (mounted) setState(() => listings = const []);
    });
  }

  void _compute(AppScope s) {
    final sig = '${TcgBook.instance.games.length}|${s.catalog.kind('skins').length}|${CardBook(s.data).unique}';
    if (sig == _sig) return;
    _sig = sig;
    _byKind.clear();
    _kindCount.clear();
    final mine = CardBook(s.data).cards;
    var v = 0, b = 0, t = 0;
    for (final e in cards.entries) {
      if (mine.containsKey(e.key)) {
        b++;
      } else {
        t++;
      }
      final tcg = e.key.startsWith('tcg:');
      // Skins are saved by their bare uuid (no "skins:" in front).
      final k = tcg ? 'tcg:${tcgGameOf(e.key)}' : (e.key.contains(':') ? e.key.split(':').first : 'skins');
      _kindCount[k] = (_kindCount[k] ?? 0) + 1;
      // Card games not downloaded on this device are left out of the worth.
      if (tcg && !TcgBook.instance.loaded(tcgGameOf(e.key))) continue;
      v += cardPrice(s.data, cardItem(s.catalog, e.key)) * e.value;
    }
    value = v;
    both = b;
    theyOnly = t;
  }

  List<Item> _items(AppScope s, String k) => _byKind.putIfAbsent(k, () {
        final out = <Item>[];
        for (final id in cards.keys) {
          final tcg = id.startsWith('tcg:');
          if (k == 'all') {
            if (tcg && !TcgBook.instance.loaded(tcgGameOf(id))) continue;
          } else if (k == 'val') {
            if (tcg) continue;
          } else if (k.startsWith('tcg:') ? !id.startsWith('$k:') : (tcg || (id.contains(':') ? id.split(':').first : 'skins') != k)) {
            continue;
          }
          final it = cardItem(s.catalog, id);
          if (it.known) out.add(it);
        }
        out.sort((a, b) => (b.editionInfo?.rank ?? -1).compareTo(a.editionInfo?.rank ?? -1));
        return out;
      });

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    ensureCardData(s);
    final d = data;
    return Scaffold(
      appBar: AppBar(title: Text('@${widget.username}'), actions: [
        IconButton(tooltip: 'Copy link', icon: const Icon(Icons.link), onPressed: () => shareCollector(context, widget.username)),
      ]),
      body: !loaded
          ? const Center(child: CircularProgressIndicator())
          : d == null
              ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Muted('This collection is hidden, or this user hasn\'t started collecting yet.')))
              : ListenableBuilder(
                  listenable: Listenable.merge([s.catalog, TcgBook.instance]),
                  builder: (context, _) {
                    _compute(s);
                    return _profile(context, s, d);
                  },
                ),
    );
  }

  Widget _profile(BuildContext context, AppScope s, Map d) {
    if (kind.startsWith('tcg:')) TcgBook.instance.ensure(kind.substring(4));
    final xp = (d['xp'] as num?)?.toInt() ?? 0;
    final lvl = MiniStats.levelFor(xp);
    final mine = CardBook(s.data).cards;
    final cols = gridCols(context, 165, min: 3);
    // 17.0: filters on top of the kind: what they have that you don't (or
    // the other way round), weapon and edition for skins.
    final mineAll = CardBook(s.data).cards;
    final ofKind = _items(s, kind).where((it) {
      if (show == 'theyonly' && mineAll.containsKey(it.id)) return false;
      if (show == 'both' && !mineAll.containsKey(it.id)) return false;
      if (show == 'dupes' && (cards[it.id] ?? 0) < 2) return false;
      if (weapon.isNotEmpty && it.weapon != weapon) return false;
      if (edition.isNotEmpty && it.edition != edition) return false;
      return true;
    }).toList();
    // 18.0: sorting.
    if (sort != 'rarity') {
      ofKind.sort((a, b) => switch (sort) {
            'name' => a.name.compareTo(b.name),
            'price' => cardPrice(s.data, b).compareTo(cardPrice(s.data, a)),
            'cheap' => cardPrice(s.data, a).compareTo(cardPrice(s.data, b)),
            'copies' => (cards[b.id] ?? 0).compareTo(cards[a.id] ?? 0),
            _ => 0,
          });
    }
    final weapons = kind == 'skins' || kind == 'val' ? ({for (final it in _items(s, kind)) if (it.kind == 'skins' && it.weapon.isNotEmpty) it.weapon}.toList()..sort()) : const <String>[];
    final games = asMap(d['games']);
    final best = [for (final e in games.entries) (e.key, (asMap(e.value)['best'] as num?)?.toInt() ?? 0)]..sort((a, b) => b.$2.compareTo(a.$2));
    final recent = [for (final x in asList(d['recent'])) '$x'].where(cards.containsKey).take(8).toList();
    final uname = '${d['username'] ?? widget.username}';
    final isMe = s.cloud.user != null && s.cloud.username == uname;
    final l = listings;
    final notLoaded = cardGames.where((g) => !TcgBook.instance.loaded(g)).length;
    return CustomScrollView(slivers: [
      SliverPadding(
        padding: pagePad(context, top: 16, bottom: 16),
        sliver: SliverToBoxAdapter(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Panel(
              accent: VColors.gold,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  collectorPic(s, '${d['pfp'] ?? ''}', size: 64, border: VColors.gold),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('@$uname', style: VText.d(24, weight: FontWeight.w900)),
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
                if (!isMe) Text('You both have $both card${both == 1 ? '' : 's'} · they have $theyOnly you don\'t', style: VText.b(12, color: VColors.muted)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(onPressed: () => openProfileLink(context, uname), icon: const Icon(Icons.person_outline, size: 18), label: const Text('VALOWISH PROFILE')),
                  OutlinedButton.icon(onPressed: () => shareCollector(context, uname), icon: const Icon(Icons.share_outlined, size: 18), label: const Text('SHARE')),
                  if (!isMe && marketReady(s))
                    FilledButton.icon(onPressed: () => openTradeOffer(context, uname, cards), icon: const Icon(Icons.swap_horiz, size: 18), label: const Text('OFFER A TRADE')),
                  if (!isMe && marketReady(s))
                    OutlinedButton.icon(onPressed: () => openGift(context, uname), icon: const Icon(Icons.card_giftcard, size: 18), label: const Text('SEND A GIFT')),
                ]),
              ]),
            ),
            const SizedBox(height: 14),
            Text(isMe ? 'YOUR CARDS ON THE MARKET' : 'ON THE MARKET', style: VText.m(10)),
            const SizedBox(height: 6),
            if (l == null)
              const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())
            else if (l.isEmpty)
              Muted(isMe ? 'Nothing listed. Sell a card from your collection or the Player Market.' : 'Nothing for sale right now.')
            else
              SizedBox(
                height: 230,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final x in l)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: SizedBox(
                        width: 140,
                        child: listingCard(context, s, x, () => marketOf(widget.username).then((r) {
                              if (mounted) setState(() => listings = r);
                            }), showSeller: false),
                      ),
                    ),
                ]),
              ),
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
                        child: CollectCard(item: cardItem(s.catalog, id), count: cards[id] ?? 0, onTap: () => openCardViewer(context, [for (final x in recent) cardItem(s.catalog, x)], i, counts: cards, owner: uname)),
                      ),
                    ),
                ]),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final k in [('all', 'All cards'), if (cardGames.isNotEmpty) ('val', 'All VALORANT'), ...kCardKinds, for (final g in cardGames) ('tcg:$g', tcgGame(g)!.name)])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('${k.$2} ${k.$1 == 'all' ? cards.length : k.$1 == 'val' ? kCardKinds.fold<int>(0, (a, x) => a + (_kindCount[x.$1] ?? 0)) : _kindCount[k.$1] ?? 0}'),
                      selected: kind == k.$1,
                      onSelected: (_) => setState(() {
                        kind = k.$1;
                        weapon = '';
                        edition = '';
                      }),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (k, lbl) in [('all', 'All'), if (!isMe) ('theyonly', 'You don\'t have'), if (!isMe) ('both', 'You both have'), ('dupes', 'Duplicates')])
                ChoiceChip(label: Text(lbl), selected: show == k, onSelected: (_) => setState(() => show = k)),
              if (weapons.isNotEmpty)
                PopupMenuButton<String>(
                  onSelected: (v) => setState(() => weapon = v),
                  itemBuilder: (_) => [const PopupMenuItem(value: '', child: Text('All weapons')), for (final x in weapons) PopupMenuItem(value: x, child: Text(x))],
                  child: Chip(avatar: const Icon(Icons.arrow_drop_down, size: 18), label: Text(weapon.isEmpty ? 'Weapon' : weapon)),
                ),
              DropdownButton<String>(
                value: sort,
                isDense: true,
                onChanged: (v) => setState(() => sort = v!),
                items: const [
                  DropdownMenuItem(value: 'rarity', child: Text('Rarest first')),
                  DropdownMenuItem(value: 'price', child: Text('Most WishCoins')),
                  DropdownMenuItem(value: 'cheap', child: Text('Fewest WishCoins')),
                  DropdownMenuItem(value: 'copies', child: Text('Most copies')),
                  DropdownMenuItem(value: 'name', child: Text('Name')),
                ],
              ),
              if (kind == 'skins' || kind == 'val')
                PopupMenuButton<String>(
                  onSelected: (v) => setState(() => edition = v),
                  itemBuilder: (_) => [const PopupMenuItem(value: '', child: Text('All editions')), for (final x in kPackOdds.keys) PopupMenuItem(value: x, child: Text(x))],
                  child: Chip(avatar: const Icon(Icons.arrow_drop_down, size: 18), label: Text(edition.isEmpty ? 'Edition' : edition)),
                ),
            ]),
            const SizedBox(height: 8),
            if (kind == 'all' && notLoaded > 0) Muted('Cards from $notLoaded card game${notLoaded == 1 ? '' : 's'} show up once you open ${notLoaded == 1 ? 'its' : 'their'} tab.', size: 12),
            if (ofKind.isEmpty) const Muted('No cards of this kind yet.'),
          ]),
        ),
      ),
      SliverPadding(
        padding: pagePad(context, top: 0, bottom: 80),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 0.72),
          delegate: SliverChildBuilderDelegate(
            (c, i) {
              final it = ofKind[i];
              return CollectCard(
                item: it,
                count: cards[it.id] ?? 0,
                onTap: () => openCardViewer(context, ofKind, i, counts: cards, owner: uname),
                tag: isMe || mine.containsKey(it.id) ? null : Container(margin: const EdgeInsets.only(left: 4), padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), color: VColors.red, child: Text('YOU DON\'T HAVE', style: VText.b(7, weight: FontWeight.w900))),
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

