// 14.1: Collectors. Search VALOWISH users, or pick one of your VALOWISH
// friends, to see their WishCoins, level, best scores and card collection.
// Read live from their account; anyone can hide theirs.
import 'dart:async';
import 'dart:math' as math;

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
import 'profile_picture.dart' show PicArt, collectorPicture, setCollectorPicture, myPicture, PicturePicker, PictureAdjust;
import 'profiles.dart' show orderedRiotProfiles;
import 'leaderboards.dart' show showCollectorRanks;
import '../data/identity.dart';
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
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: VColors.bg, border: Border.all(color: border ?? VColors.lineHi, width: 1.5)),
    // 27.2: with its crop.
    child: PicArt(pfp: pfp, fallback: Icon(Icons.person, color: VColors.muted, size: size * 0.6)),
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

  /// 18.0.1: the collector's chosen card behind their header.


  Widget _hero(BuildContext context, AppScope s, Map d, String bg, {required String uname, required int lvl, required bool isMe}) {
    final b = parseBg(bg);
    final it = b.id.isEmpty ? null : cardItem(s.catalog, b.id);
    final url = it == null ? '' : bgArt(it);
    final narrow = MediaQuery.sizeOf(context).width < 560;
    return Container(
      height: narrow ? 210 : 250,
      decoration: ShapeDecoration(
        shape: cutShape(cut: 18, side: BorderSide(color: VColors.gold.withValues(alpha: 0.6), width: 1.4)),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFF2B2210), VColors.panel, VColor(0xFF15110A)]),
        shadows: [BoxShadow(color: VColors.gold.withValues(alpha: 0.15), blurRadius: 30)],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        if (url.isNotEmpty) Positioned.fill(child: BgImage(item: it!, url: url, bg: b)),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColors.black.withValues(alpha: 0.05), VColors.black.withValues(alpha: 0.35), VColors.panel.withValues(alpha: 0.97)], stops: const [0, 0.45, 1]),
            ),
          ),
        ),
        Positioned(
          left: 18,
          right: 18,
          bottom: 16,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Container(
              decoration: BoxDecoration(boxShadow: [BoxShadow(color: VColors.gold.withValues(alpha: 0.45), blurRadius: 18)]),
              // 27.2: the collector picture (yours can be changed from here).
              child: Stack(clipBehavior: Clip.none, children: [
                collectorPic(s, isMe ? collectorPicture(s) : '${d['cpfp'] ?? d['pfp'] ?? ''}', size: narrow ? 72 : 88, border: VColors.gold),
                if (isMe)
                  Positioned(
                    right: -8,
                    bottom: -8,
                    child: Material(
                      color: VColors.red,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => showCollectorPictureChoice(context),
                        child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.edit, size: 15, color: VColors.white)),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text('@$uname', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(narrow ? 26 : 32, weight: FontWeight.w900).copyWith(shadows: const [Shadow(color: VColors.black87, blurRadius: 8)]))),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: ShapeDecoration(shape: cutShape(cut: 5), gradient: const LinearGradient(colors: [VColors.gold, VColor(0xFF9C6B12)])),
                    child: Text('LV $lvl', style: VText.b(11, weight: FontWeight.w900, color: VColors.black)),
                  ),
                ]),
                Text(isMe ? 'YOUR COLLECTOR PROFILE' : 'COLLECTOR', style: VText.m(9, color: VColors.gold)),
                if (asList(d['badges']).isNotEmpty || d['joined'] != null) Padding(padding: const EdgeInsets.only(top: 4), child: VwBadgeRow(data: d, compact: true)),
              ]),
            ),
          ]),
        ),
        // 27.6: their stats.
        Positioned(
          left: 10,
          top: 8,
          child: Row(children: [
            _heroIcon(Icons.query_stats, 'Stats', () => showCollectorStats(context, s, d, uname, isMe: isMe)),
            const SizedBox(width: 8),
            // 27.8: their leaderboard ranks.
            _heroIcon(Icons.emoji_events_outlined, 'Ranks', () => showCollectorRanks(context, uname)),
          ]),
        ),
        if (it != null && it.known)
          Positioned(
            right: 12,
            top: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: VColors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(10)),
              child: Text(it.name, style: VText.b(10, color: VColors.white70)),
            ),
          ),
      ]),
    );
  }

  Widget _heroIcon(IconData icon, String tip, VoidCallback onTap) => Tooltip(
        message: tip,
        child: Material(
          color: VColors.black.withValues(alpha: 0.5),
          shape: CircleBorder(side: BorderSide(color: VColors.gold.withValues(alpha: 0.6))),
          child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: Padding(padding: const EdgeInsets.all(8), child: Icon(icon, size: 20, color: VColors.gold))),
        ),
      );

  Widget _tile(String label, Widget value, IconData icon, Color c) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: ShapeDecoration(
          shape: cutShape(cut: 8, side: BorderSide(color: c.withValues(alpha: 0.35))),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.14), VColors.panel]),
        ),
        child: Row(children: [
          Icon(icon, size: 20, color: c),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: VText.m(8)), FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: value)])),
        ]),
      );

  Widget _compare(String label, int n, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: ShapeDecoration(color: c.withValues(alpha: 0.1), shape: cutShape(cut: 6, side: BorderSide(color: c.withValues(alpha: 0.4)))),
        child: Row(children: [
          Text(fmt(n), style: VText.d(20, weight: FontWeight.w900, color: c)),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: VText.m(9))),
        ]),
      );

  Widget _section(String title, Color c) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Container(width: 4, height: 18, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Text(title, style: VText.d(18, weight: FontWeight.w900)),
        ]),
      );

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
            // 24.0.1: a clean, premium header: the background full-bleed, the
            // picture and name on it, then stat tiles and the actions.
            _hero(context, s, d, isMe ? '${s.data.root['collectorBg'] ?? d['bg'] ?? ''}' : '${d['bg'] ?? ''}', uname: uname, lvl: lvl, isMe: isMe),
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, c) {
              final tiles = <Widget>[
                _tile('LEVEL', Text('$lvl', style: VText.d(22, weight: FontWeight.w900)), Icons.military_tech, VColors.gold),
                _tile('WISHCOINS', CoinAmount((d['coins'] as num?)?.toInt() ?? 0, size: 18), Icons.toll, VColors.amber),
                _tile('CARDS', Text(fmt(cards.length), style: VText.d(22, weight: FontWeight.w900)), Icons.style, VColors.red),
                _tile('WORTH', Text(fmt(value), style: VText.d(22, weight: FontWeight.w900)), Icons.diamond_outlined, const VColor(0xFF4FB8E8)),
                _tile('PACKS', Text('${d['packs'] ?? 0}', style: VText.d(22, weight: FontWeight.w900)), Icons.inventory_2_outlined, VColors.violet),
                _tile('STREAK', Text('${asMap(d['checkIn'])['n'] ?? 0}d', style: VText.d(22, weight: FontWeight.w900)), Icons.local_fire_department, VColors.green),
              ];
              final per = c.maxWidth >= 900 ? 6 : c.maxWidth >= 520 ? 3 : 2;
              final w = (c.maxWidth - (per - 1) * 8) / per;
              return Wrap(spacing: 8, runSpacing: 8, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
            }),
            if (!isMe) ...[
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _compare('YOU BOTH HAVE', both, VColors.green)),
                const SizedBox(width: 8),
                Expanded(child: _compare('ONLY THEY HAVE', theyOnly, VColors.red)),
              ]),
            ],
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (isMe)
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: VColors.gold, foregroundColor: VColors.black),
                  onPressed: () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CollectorBackgroundPicker()));
                    if (mounted) setState(() {});
                  },
                  icon: const Icon(Icons.wallpaper, size: 18),
                  label: const Text('BACKGROUND'),
                ),
              if (!isMe && marketReady(s))
                FilledButton.icon(onPressed: () => openTradeOffer(context, uname, cards), icon: const Icon(Icons.swap_horiz, size: 18), label: const Text('OFFER A TRADE')),
              if (!isMe && marketReady(s))
                OutlinedButton.icon(onPressed: () => openGift(context, uname), icon: const Icon(Icons.card_giftcard, size: 18), label: const Text('SEND A GIFT')),
              OutlinedButton.icon(onPressed: () => openProfileLink(context, uname), icon: const Icon(Icons.person_outline, size: 18), label: const Text('VALOWISH PROFILE')),
              OutlinedButton.icon(onPressed: () => shareCollector(context, uname), icon: const Icon(Icons.share_outlined, size: 18), label: const Text('SHARE')),
            ]),
            const SizedBox(height: 18),
            _section(isMe ? 'YOUR CARDS ON THE MARKET' : 'ON THE MARKET', VColors.gold),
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
              _section('LATEST CARDS', VColors.red),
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
            const SizedBox(height: 18),
            _section('COLLECTION', const VColor(0xFF4FB8E8)),
            const SizedBox(height: 6),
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


}


/// The art a card shows as a background: the wide banner for player cards.
String bgArt(Item it) => it.kind == 'playercards' && it.hero.isNotEmpty ? it.hero : it.icon;

const kBackgroundPrice = 500;

/// 18.0.1: pick one of your collected cards as your collector profile's
/// background. Each new one costs 500 WishCoins once; switching back is free.
class CollectorBackgroundPicker extends StatefulWidget {
  const CollectorBackgroundPicker({super.key});
  @override
  State<CollectorBackgroundPicker> createState() => _CollectorBackgroundPickerState();
}

class _CollectorBackgroundPickerState extends State<CollectorBackgroundPicker> {
  String q = '', sort = 'rarity', show = 'all';
  Set<String> kinds = {};

  List<String> _unlocked(AppScope s) => [for (final x in asList(s.data.root['collectorBgs'])) '$x'];

  Future<void> _pick(AppScope s, Item it) async {
    final book = CardBook(s.data);
    final have = _unlocked(s);
    if (!have.contains(it.id)) {
      if (book.coins < kBackgroundPrice) {
        toast(context, 'A background costs ${fmt(kBackgroundPrice)} WishCoins. You have ${fmt(book.coins)}.');
        return;
      }
      final ok = await confirm(context, title: 'USE AS BACKGROUND?', message: '${it.name} as your collector profile background for ${fmt(kBackgroundPrice)} WishCoins. It stays unlocked, so you can switch back to it for free.', ok: 'UNLOCK');
      if (!ok || !mounted) return;
      if (!book.stats.spend(kBackgroundPrice, 'Collector background: ${it.name}')) return;
      s.data.root['collectorBgs'] = [...have, it.id];
    }
    s.data.root['collectorBg'] = it.id;
    s.data.save();
    if (!mounted) return;
    // 24.0.1: then crop and move it.
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CollectorBackgroundAdjust()));
    if (!mounted) return;
    toast(context, 'Background changed to ${it.name}');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        final have = _unlocked(s).toSet();
        final cur = parseBg('${s.data.root['collectorBg'] ?? ''}').id;
        String kindOf(String id) => id.startsWith('tcg:') ? 'tcg' : (id.contains(':') ? id.split(':').first : 'skins');
        final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
        final all = <Item>[];
        for (final id in book.cards.keys) {
          if (kinds.isNotEmpty && !kinds.contains(kindOf(id))) continue;
          if (show == 'unlocked' && !have.contains(id)) continue;
          if (show == 'locked' && have.contains(id)) continue;
          final it = cardItem(s.catalog, id);
          if (!it.known || bgArt(it).isEmpty) continue;
          final hay = '${it.name} ${it.weapon} ${it.edition}'.toLowerCase();
          if (!words.every(hay.contains)) continue;
          all.add(it);
        }
        all.sort((a, b) => switch (sort) {
              'name' => a.name.compareTo(b.name),
              'za' => b.name.compareTo(a.name),
              'copies' => book.count(b.id).compareTo(book.count(a.id)),
              _ => (b.editionInfo?.rank ?? -1).compareTo(a.editionInfo?.rank ?? -1),
            });
        final kindNames = {for (final k in kCardKinds) k.$1: k.$2, 'tcg': 'Card games'};
        final present = {for (final id in book.cards.keys) kindOf(id)}.where(kindNames.containsKey).toList();
        final w = MediaQuery.sizeOf(context).width;
        return Scaffold(
          appBar: AppBar(title: const Text('PROFILE BACKGROUND'), actions: [
            if (cur.isNotEmpty)
              TextButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CollectorBackgroundAdjust())),
                icon: const Icon(Icons.crop, size: 18),
                label: const Text('CROP & MOVE'),
              ),
            if (cur.isNotEmpty)
              TextButton(
                onPressed: () {
                  s.data.root.remove('collectorBg');
                  s.data.save();
                  Navigator.pop(context);
                },
                child: const Text('REMOVE'),
              ),
          ]),
          body: CustomScrollView(slivers: [
            SliverPadding(
              padding: pagePad(context, top: 12, bottom: 0),
              sliver: SliverList.list(children: [
                Muted('Use any card you collected as the background of your collector profile. Each new background costs ${fmt(kBackgroundPrice)} WishCoins once; switching back to one you unlocked is free.', size: 12),
                const SizedBox(height: 10),
                TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search your cards', isDense: true), onChanged: (v) => setState(() => q = v)),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  MultiPickButton(label: 'Kinds', options: [for (final k in present) kindNames[k]!], selected: {for (final k in kinds) kindNames[k] ?? k}, onChanged: (v) => setState(() => kinds = {for (final e in kindNames.entries) if (v.contains(e.value)) e.key})),
                  for (final o in const [('all', 'All'), ('unlocked', 'Unlocked'), ('locked', 'Not unlocked')])
                    ChoiceChip(visualDensity: VisualDensity.compact, label: Text(o.$2), selected: show == o.$1, onSelected: (_) => setState(() => show = o.$1)),
                  PopupMenuButton<String>(
                    tooltip: 'Sort',
                    initialValue: sort,
                    onSelected: (v) => setState(() => sort = v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'rarity', child: Text('Rarest first')),
                      PopupMenuItem(value: 'name', child: Text('A to Z')),
                      PopupMenuItem(value: 'za', child: Text('Z to A')),
                      PopupMenuItem(value: 'copies', child: Text('Most copies')),
                    ],
                    child: const Padding(padding: EdgeInsets.all(8), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.sort, size: 18), SizedBox(width: 4), Text('SORT')])),
                  ),
                ]),
                const SizedBox(height: 10),
                if (all.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Muted('No cards match. Collect cards in Minigames to use them here.')),
              ]),
            ),
            SliverPadding(
              padding: pagePad(context, top: 0, bottom: 40),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: w >= 900 ? 320 : 240, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 16 / 9),
                itemCount: all.length,
                itemBuilder: (context, i) {
                  final it = all[i];
                  final on = cur == it.id, owned = have.contains(it.id);
                  return Material(
                    color: VColors.panel2,
                    shape: cutShape(cut: 8, side: BorderSide(color: on ? VColors.gold : VColors.line, width: on ? 2 : 1)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _pick(s, it),
                      child: Stack(fit: StackFit.expand, children: [
                        webImage(bgArt(it), fit: it.kind == 'playercards' || it.kind.startsWith('tcg:') ? BoxFit.cover : BoxFit.contain, cacheWidth: 640),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            color: const VColor(0xCC000000),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            child: Row(children: [
                              Expanded(child: Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.white, weight: FontWeight.w700))),
                              if (on)
                                const Icon(Icons.check_circle, color: VColors.gold, size: 16)
                              else if (owned)
                                Text('FREE', style: VText.m(9, color: VColors.green))
                              else
                                CoinAmount(kBackgroundPrice, size: 11, color: VColors.white),
                            ]),
                          ),
                        ),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ]),
        );
      });
}


// ---------------------------------------------------------------- 24.0.1 crop & move

/// A collector background: the card id, where it's centred (-1..1) and its zoom.
/// Saved as "id@x,y,zoom" so other players see the same crop.
({String id, double x, double y, double z}) parseBg(String raw) {
  final i = raw.indexOf('@');
  if (i < 0) return (id: raw, x: 0.0, y: 0.0, z: 1.0);
  final p = raw.substring(i + 1).split(',');
  double at(int k, double d) => k < p.length ? (double.tryParse(p[k]) ?? d) : d;
  return (id: raw.substring(0, i), x: at(0, 0).clamp(-1.0, 1.0), y: at(1, 0).clamp(-1.0, 1.0), z: at(2, 1).clamp(1.0, 4.0));
}

String encodeBg(String id, double x, double y, double z) =>
    (x == 0 && y == 0 && z == 1) ? id : '$id@${x.toStringAsFixed(2)},${y.toStringAsFixed(2)},${z.toStringAsFixed(2)}';

class BgImage extends StatelessWidget {
  const BgImage({super.key, required this.item, required this.url, required this.bg});
  final Item item;
  final String url;
  final ({String id, double x, double y, double z}) bg;
  @override
  Widget build(BuildContext context) {
    final cover = item.kind == 'playercards' || item.kind.startsWith('tcg:') || bg.z > 1 || bg.x != 0 || bg.y != 0;
    final a = Alignment(bg.x, bg.y);
    return ClipRect(
      child: Transform.scale(
        scale: bg.z,
        alignment: a,
        child: webImage(url, fit: cover ? BoxFit.cover : BoxFit.contain, alignment: a, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
      ),
    );
  }
}

class CollectorBackgroundAdjust extends StatefulWidget {
  const CollectorBackgroundAdjust({super.key});
  @override
  State<CollectorBackgroundAdjust> createState() => _CollectorBackgroundAdjustState();
}

class _CollectorBackgroundAdjustState extends State<CollectorBackgroundAdjust> {
  double x = 0, y = 0, z = 1, startZ = 1;
  String id = '';
  bool ready = false;

  void _load(AppScope s) {
    if (ready) return;
    final b = parseBg('${s.data.root['collectorBg'] ?? ''}');
    id = b.id;
    x = b.x;
    y = b.y;
    z = b.z;
    ready = true;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    _load(s);
    final it = cardItem(s.catalog, id);
    final url = bgArt(it);
    final w = math.min(MediaQuery.sizeOf(context).width - 32, 760.0);
    final h = w * 0.42;
    return Scaffold(
      appBar: AppBar(title: const Text('CROP & MOVE'), actions: [
        TextButton(onPressed: () => setState(() {
          x = 0;
          y = 0;
          z = 1;
        }), child: const Text('RESET')),
        TextButton(
          onPressed: () {
            s.data.root['collectorBg'] = encodeBg(id, x, y, z);
            s.data.save();
            Navigator.pop(context);
          },
          child: const Text('SAVE'),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Muted('Drag the picture to move it, pinch or use the slider to zoom. This is how your profile header looks to everyone.', size: 12),
        const SizedBox(height: 12),
        Center(
          child: GestureDetector(
            onScaleStart: (_) => startZ = z,
            onScaleUpdate: (d) => setState(() {
              // Moving right shows more of the left side, like dragging a photo.
              x = (x - d.focalPointDelta.dx / (w / 2) / z).clamp(-1.0, 1.0);
              y = (y - d.focalPointDelta.dy / (h / 2) / z).clamp(-1.0, 1.0);
              if (d.pointerCount > 1) z = (startZ * d.scale).clamp(1.0, 4.0);
            }),
            child: Container(
              width: w,
              height: h,
              decoration: ShapeDecoration(shape: cutShape(cut: 14, side: const BorderSide(color: VColors.gold, width: 1.5)), color: VColors.panel),
              clipBehavior: Clip.antiAlias,
              child: Stack(children: [
                if (url.isNotEmpty) Positioned.fill(child: BgImage(item: it, url: url, bg: (id: id, x: x, y: y, z: z))),
                Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.panel.withValues(alpha: 0.96), VColors.panel.withValues(alpha: 0.75), VColors.panel.withValues(alpha: 0.35)]))))),
                Positioned(
                  left: 16,
                  top: 16,
                  child: IgnorePointer(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('@${s.cloud.username}', style: VText.d(22, weight: FontWeight.w900)),
                    Text(it.name, style: VText.b(12, color: VColors.muted)),
                  ])),
                ),
                const Positioned(right: 10, bottom: 10, child: IgnorePointer(child: Icon(Icons.open_with, color: VColors.white70))),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(children: [
          const Icon(Icons.zoom_out, color: VColors.muted),
          Expanded(child: Slider(value: z, min: 1, max: 4, onChanged: (v) => setState(() => z = v))),
          const Icon(Icons.zoom_in, color: VColors.muted),
          SizedBox(width: 48, child: Text('${z.toStringAsFixed(1)}×', style: VText.b(13, weight: FontWeight.w800))),
        ]),
        Row(children: [
          const SizedBox(width: 60, child: Text('Left/right')),
          Expanded(child: Slider(value: x, min: -1, max: 1, onChanged: (v) => setState(() => x = v))),
        ]),
        Row(children: [
          const SizedBox(width: 60, child: Text('Up/down')),
          Expanded(child: Slider(value: y, min: -1, max: 1, onChanged: (v) => setState(() => y = v))),
        ]),
      ]),
    );
  }
}



/// 27.2: choose the collector profile's picture: your VALOWISH picture, one of
/// your Riot accounts' cards, or any card you collected (with filters), then
/// crop and move it.
Future<void> showCollectorPictureChoice(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: VColors.bg,
      isScrollControlled: true,
      builder: (c) => Live(builder: (c, s) {
        final cur = '${s.data.root['collectorPfp'] ?? ''}';
        final riot = <(String, String)>[];
        for (final e in orderedRiotProfiles(s)) {
          final card = Identities.of(s, e.key).card;
          if (card.isNotEmpty && !riot.any((x) => x.$1 == card)) riot.add((card, '${(e.value as Map?)?['riotId'] ?? 'Riot account'}'));
        }
        Widget opt({required Widget pic, required String title, required String sub, required bool on, required VoidCallback tap}) => ListTile(
              onTap: tap,
              leading: SizedBox(width: 48, height: 48, child: pic),
              title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(sub, style: const TextStyle(fontSize: 11, color: VColors.muted)),
              trailing: on ? const Icon(Icons.check_circle, color: VColors.red) : null,
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('COLLECTOR PICTURE', style: VText.d(22, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  opt(
                    pic: PicArt(pfp: myPicture(s), fallback: Image.asset('assets/branding/valowish-mark-256.png')),
                    title: 'My VALOWISH picture',
                    sub: 'Follows the picture in your VALOWISH tab',
                    on: cur.isEmpty,
                    tap: () {
                      setCollectorPicture(s, '');
                      Navigator.pop(c);
                    },
                  ),
                  if (riot.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8, bottom: 4), child: Text('RIOT ACCOUNTS', style: VText.m(10))),
                  for (final r in riot)
                    opt(
                      pic: PicArt(pfp: r.$1),
                      title: r.$2.split('#').first,
                      sub: 'The card this Riot account has on',
                      on: cur.split('@').first == r.$1,
                      tap: () {
                        setCollectorPicture(s, r.$1);
                        Navigator.pop(c);
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => PictureAdjust(pfp: r.$1, onSave: (v) => setCollectorPicture(s, v))));
                      },
                    ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(c);
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PicturePicker(collector: true)));
                    },
                    icon: const Icon(Icons.collections_bookmark_outlined, size: 18),
                    label: const Text('A CARD FROM MY COLLECTION'),
                  ),
                  if (cur.isNotEmpty)
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(c);
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => PictureAdjust(pfp: cur, onSave: (v) => setCollectorPicture(s, v))));
                      },
                      icon: const Icon(Icons.crop, size: 18),
                      label: const Text('CROP & MOVE'),
                    ),
                ]),
              ),
            ]),
          ),
        );
      }),
    );


/// 27.6: a collector's stats: level, XP, cards, duplicates, streaks, plays
/// and everything they've traded. Yours come from this device (always up to
/// date); others' from their profile.
Future<void> showCollectorStats(BuildContext context, AppScope s, Map d, String uname, {required bool isMe}) {
  int xp, unique, dupes, copies, streak, plays, checkIn;
  Map counts;
  if (isMe) {
    final st = MiniStats(s.data), book = CardBook(s.data);
    xp = st.xp;
    unique = book.unique;
    dupes = book.duplicates;
    copies = book.cards.values.fold(0, (a, n) => a + n);
    streak = st.streak;
    plays = asMap(st.raw['games']).values.fold<int>(0, (a, g) => a + ((asMap(g)['plays'] as num?)?.toInt() ?? 0));
    counts = asMap(st.raw['counts']);
    final ci = book.checkIn;
    checkIn = ci.claimed ? ci.day : ci.day - 1;
  } else {
    xp = (d['xp'] as num?)?.toInt() ?? 0;
    final cards = asMap(d['cards']);
    unique = 0;
    dupes = 0;
    copies = 0;
    for (final v in cards.values) {
      final n = (v as num?)?.toInt() ?? 0;
      if (n > 0) unique++;
      if (n > 1) dupes += n - 1;
      copies += n;
    }
    final sk = asMap(d['streak']);
    final last = '${sk['day'] ?? ''}';
    final today = MiniStats.today();
    final y = DateTime.now().subtract(const Duration(days: 1));
    final yesterday = '${y.year}-${y.month.toString().padLeft(2, '0')}-${y.day.toString().padLeft(2, '0')}';
    streak = last == today || last == yesterday ? (sk['n'] as num?)?.toInt() ?? 0 : 0;
    plays = asMap(d['games']).values.fold<int>(0, (a, g) => a + ((asMap(g)['plays'] as num?)?.toInt() ?? 0));
    counts = asMap(d['counts']);
    final ck = asMap(d['checkIn']);
    final cl = '${ck['day'] ?? ''}';
    checkIn = cl == today || cl == yesterday ? (ck['n'] as num?)?.toInt() ?? 0 : 0;
  }
  int c(String k) => (counts[k] as num?)?.toInt() ?? 0;
  final lvl = MiniStats.levelFor(xp);
  final next = MiniStats.xpFor(lvl + 1), cur = MiniStats.xpFor(lvl);
  final groups = <(String, Color, List<(IconData, String, String)>)>[
    ('PROGRESS', VColors.gold, [
      (Icons.military_tech, 'Level', '$lvl'),
      (Icons.bolt, 'XP', fmt(xp)),
      (Icons.local_fire_department, 'Day streak', '$streak'),
      (Icons.event_available, 'Check-in streak', '$checkIn'),
    ]),
    ('COLLECTION', VColors.green, [
      (Icons.collections_bookmark_outlined, 'Cards', fmt(unique)),
      (Icons.copy_all, 'Duplicates', fmt(dupes)),
      (Icons.style_outlined, 'Copies in all', fmt(copies)),
    ]),
    ('PLAYING', VColors.violet, [
      (Icons.sports_esports_outlined, 'Minigame plays', fmt(plays)),
      (Icons.casino_outlined, 'Gambling plays', fmt(c('gamble'))),
      (Icons.sports_esports, 'VALORANT games', fmt(c('valorant'))),
    ]),
    ('TRADING', const VColor(0xFF4FB8E8), [
      (Icons.sell_outlined, 'Quick sold', fmt(c('sold'))),
      (Icons.storefront_outlined, 'Sold to players', fmt(c('market'))),
      (Icons.shopping_bag_outlined, 'Bought from players', fmt(c('bought'))),
      (Icons.swap_horiz, 'Trades', fmt(c('trades'))),
      (Icons.card_giftcard, 'Gifts sent', fmt(c('gifts'))),
      (Icons.redeem, 'Gifts received', fmt(c('giftsIn'))),
    ]),
  ];
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: VColors.bg,
    builder: (ctx) => FractionallySizedBox(
      heightFactor: 0.88,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 30), children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: ShapeDecoration(
            gradient: const LinearGradient(colors: [VColor(0xFF2B2210), VColors.panel]),
            shape: cutShape(cut: 14, side: BorderSide(color: VColors.gold.withValues(alpha: 0.6))),
          ),
          child: Row(children: [
            SizedBox(
              width: 64,
              height: 64,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox.expand(child: CircularProgressIndicator(value: next == cur ? 0 : (xp - cur) / (next - cur), strokeWidth: 5, backgroundColor: VColors.line, color: VColors.gold)),
                Text('$lvl', style: VText.d(24, weight: FontWeight.w900, color: VColors.gold)),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('@$uname', style: VText.d(24, weight: FontWeight.w900)),
                Text('${fmt(next - xp)} XP to level ${lvl + 1}', style: VText.b(12, color: VColors.muted)),
              ]),
            ),
          ]),
        ),
        for (final g in groups) ...[
          const SizedBox(height: 16),
          Row(children: [
            Container(width: 4, height: 16, decoration: BoxDecoration(color: g.$2, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 8),
            Text(g.$1, style: VText.d(16, weight: FontWeight.w900)),
          ]),
          const SizedBox(height: 8),
          LayoutBuilder(builder: (context, box) {
            final per = box.maxWidth >= 640 ? 3 : 2;
            final w = (box.maxWidth - 8 * (per - 1)) / per;
            return Wrap(spacing: 8, runSpacing: 8, children: [
              for (final x in g.$3)
                Container(
                  width: w,
                  padding: const EdgeInsets.all(12),
                  decoration: ShapeDecoration(
                    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [g.$2.withValues(alpha: 0.16), VColors.panel]),
                    shape: cutShape(cut: 8, side: BorderSide(color: g.$2.withValues(alpha: 0.35))),
                  ),
                  child: Row(children: [
                    Icon(x.$1, color: g.$2, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(x.$2.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8)),
                        Text(x.$3, style: VText.d(20, weight: FontWeight.w900)),
                      ]),
                    ),
                  ]),
                ),
            ]);
          }),
        ],
        if (!isMe && d['counts'] == null) ...[
          const SizedBox(height: 14),
          const Muted('Some counts show once this collector opens the new version.', size: 11),
        ],
      ]),
    ),
  );
}
