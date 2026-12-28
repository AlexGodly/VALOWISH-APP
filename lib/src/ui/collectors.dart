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
import '../data/perf.dart' show minigamesOn, potatoMode;
import '../data/store_prefs.dart';
import '../data/vw_friends.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart';
import 'card_market.dart';
import 'card_shop.dart';
import 'collection_book.dart';
import 'icons.dart';
import 'look.dart' show vivid;
import 'pack_sfx.dart';
import 'player_profile.dart' show openPlayerProfile;
import 'shared_profile_view.dart' show openProfileLink;
import '../data/tcg_book.dart';
import 'net_image.dart';
import 'sharp_image.dart';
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

/// A collector's profile. [embedded]: inside a tab, without its own top bar.
class CollectorProfile extends StatefulWidget {
  const CollectorProfile({super.key, required this.username, this.embedded = false});
  final String username;
  final bool embedded;
  @override
  State<CollectorProfile> createState() => _CollectorProfileState();
}

class _CollectorProfileState extends State<CollectorProfile> {
  Map? data;
  bool loaded = false;
  final f = DeckFilter();
  String market = 'new';
  List<Map<String, dynamic>>? listings;

  // Worked out once per load (and again only when a card game finishes
  // downloading), never on every frame: big collections stay smooth.
  Map<String, int> cards = const {};
  String _sig = '', _key = '';
  int value = 0, both = 0, theyOnly = 0, dupes = 0;
  List<Item> _items = const [];

  /// 34.0: pages and the book, like My collection.
  int _page = 0, _bookPage = 0;
  GlobalKey<CollectionBookState> _book = GlobalKey();
  String get _view => StorePrefs.instance.get<String>('collector.view');

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    loadCollector(widget.username).then((r) {
      if (!mounted) return;
      setState(() {
        data = r;
        loaded = true;
        cards = {for (final e in asMap(r?['cards']).entries) '${e.key}': (e.value as num?)?.toInt() ?? 0}..removeWhere((k, v) => v <= 0);
        _sig = '';
      });
    });
    marketOf(widget.username).then((r) {
      if (mounted) setState(() => listings = r);
    }).catchError((_) {
      if (mounted) setState(() => listings = const []);
    });
  }

  void _compute(AppScope s) {
    final sig = '${TcgBook.instance.games.length}|${s.catalog.kind('skins').length}|${CardBook(s.data).unique}|${cards.length}';
    if (sig != _sig) {
      _sig = sig;
      final mine = CardBook(s.data).cards;
      var v = 0, b = 0, t = 0, d = 0;
      for (final e in cards.entries) {
        mine.containsKey(e.key) ? b++ : t++;
        if (e.value > 1) d++;
        // Card games not downloaded on this device are left out of the worth.
        if (e.key.startsWith('tcg:') && !TcgBook.instance.loaded(tcgGameOf(e.key))) continue;
        v += cardPrice(s.data, cardItem(s.catalog, e.key)) * e.value;
      }
      value = v;
      both = b;
      theyOnly = t;
      dupes = d;
    }
    final key = '${f.key}|$sig';
    if (key != _key) {
      final first = _key.isEmpty;
      _key = key;
      _items = f.apply(s, cards, mine: CardBook(s.data).cards);
      _page = 0;
      if (!first) {
        _bookPage = math.min(1, _bookPage);
        _book = GlobalKey();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    ensureCardData(s);
    final d = data;
    final body = !loaded
        ? const Center(child: CircularProgressIndicator())
        : d == null
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Muted('This collection is hidden, or this user hasn\'t started collecting yet.')))
            : ListenableBuilder(
                listenable: Listenable.merge([s.catalog, TcgBook.instance]),
                builder: (context, _) {
                  _compute(s);
                  return _profile(context, s, d);
                },
              );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: Text('@${widget.username}'), actions: [
        IconButton(tooltip: 'Copy link', icon: const Icon(Icons.link), onPressed: () => shareCollector(context, widget.username)),
      ]),
      body: body,
    );
  }

  /// 18.0.1: the collector's chosen card behind their header.
  Widget _hero(BuildContext context, AppScope s, Map d, String bg, {required String uname, required int lvl, required bool isMe}) {
    final b = parseBg(bg);
    final it = b.id.isEmpty ? null : cardItem(s.catalog, b.id);
    final url = it == null ? '' : bgArt(it);
    final narrow = MediaQuery.sizeOf(context).width < 560;
    return Container(
      height: narrow ? 230 : 300,
      decoration: ShapeDecoration(
        shape: cutShape(cut: 18, side: BorderSide(color: VColors.gold.withValues(alpha: 0.6), width: 1.4)),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2B2210), Color(0xFF10161D), Color(0xFF15110A)]),
        shadows: [BoxShadow(color: VColors.gold.withValues(alpha: 0.15), blurRadius: 30)],
      ),
      clipBehavior: Clip.antiAlias,
      // The words sit on a picture, so this header stays dark on every theme.
      child: Stack(children: [
        if (url.isNotEmpty) Positioned.fill(child: BgImage(item: it!, url: url, bg: b)),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x40000000), Color(0x33000000), Color(0xE60A0D12)], stops: [0, 0.45, 1]),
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
                collectorPic(s, isMe ? collectorPicture(s) : '${d['cpfp'] ?? d['pfp'] ?? ''}', size: narrow ? 76 : 104, border: VColors.gold),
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
                        child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.edit, size: 15, color: Colors.white)),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text('@$uname', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(narrow ? 28 : 40, weight: FontWeight.w900, color: Colors.white).copyWith(shadows: const [Shadow(color: Color(0xDD000000), blurRadius: 10)]))),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: ShapeDecoration(shape: cutShape(cut: 5), gradient: const LinearGradient(colors: [Color(0xFFE6C599), Color(0xFF9C6B12)])),
                    child: Text('LV $lvl', style: VText.b(12, weight: FontWeight.w900, color: Colors.black)),
                  ),
                ]),
                if (asList(d['badges']).isNotEmpty || d['joined'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: VwBadgeRow(data: d, compact: true, onDark: true)),
              ]),
            ),
          ]),
        ),
        Positioned(
          left: 10,
          top: 10,
          child: Row(children: [
            // 27.6: their stats. 27.8: their leaderboard ranks.
            _heroIcon(const Icon(Icons.query_stats, size: 20, color: _gold), 'Stats', () => showCollectorStats(context, s, d, uname, isMe: isMe)),
            const SizedBox(width: 8),
            _heroIcon(const Icon(Icons.emoji_events_outlined, size: 20, color: _gold), 'Ranks', () => showCollectorRanks(context, uname)),
            const SizedBox(width: 8),
            // 34.0: their other profiles.
            _heroIcon(Image.asset('assets/branding/valowish-mark-256.png', width: 20, height: 20, filterQuality: FilterQuality.medium), 'VALOWISH profile', () => openProfileLink(context, uname)),
            const SizedBox(width: 8),
            _heroIcon(const VIcon(VGlyph.riot, size: 20, color: _gold), 'Riot profiles', () => showCollectorRiots(context, s, uname, isMe: isMe)),
          ]),
        ),
        if (it != null && it.known && !narrow)
          Positioned(
            right: 12,
            top: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: const Color(0x73000000), borderRadius: BorderRadius.circular(10)),
              child: Text(it.name, style: VText.b(11, color: Colors.white70)),
            ),
          ),
      ]),
    );
  }

  static const _gold = Color(0xFFE6C599);

  Widget _heroIcon(Widget icon, String tip, VoidCallback onTap) => Tooltip(
        message: tip,
        child: Material(
          color: const Color(0x99000000),
          shape: CircleBorder(side: BorderSide(color: _gold.withValues(alpha: 0.6))),
          child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: Padding(padding: const EdgeInsets.all(9), child: SizedBox(width: 20, height: 20, child: Center(child: icon)))),
        ),
      );

  Widget _tile(String label, Widget value, IconData icon, Color c) => Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: ShapeDecoration(
          shape: cutShape(cut: 9, side: BorderSide(color: c.withValues(alpha: 0.4))),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.2), VColors.panel]),
        ),
        child: Row(children: [
          Icon(icon, size: 22, color: c),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: VText.b(11, weight: FontWeight.w700, color: VColors.muted)), FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: value)])),
        ]),
      );

  /// You and them: how the two collections overlap, and a tap filters them.
  Widget _compare(String label, int n, Color c, String show) => Expanded(
        child: Material(
          color: c.withValues(alpha: f.show == show ? 0.24 : 0.1),
          shape: cutShape(cut: 8, side: BorderSide(color: c.withValues(alpha: f.show == show ? 1 : 0.4))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => f.show = f.show == show ? '' : show),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                Text(fmt(n), style: VText.d(22, weight: FontWeight.w900, color: c)),
                const SizedBox(width: 9),
                Expanded(child: Text(label, style: VText.b(12, weight: FontWeight.w700))),
              ]),
            ),
          ),
        ),
      );

  Widget _card(BuildContext c, List<Item> l, int i, String uname, bool isMe) {
    final it = l[i];
    return CollectCard(
      key: ValueKey(it.id),
      item: it,
      count: cards[it.id] ?? 0,
      onTap: () {
        final a = math.max(0, i - 200), b = math.min(l.length, i + 201);
        openCardViewer(context, l.sublist(a, b), i - a, counts: cards, owner: isMe ? '' : uname);
      },
    );
  }

  Widget _profile(BuildContext context, AppScope s, Map d) {
    final xp = (d['xp'] as num?)?.toInt() ?? 0;
    final lvl = MiniStats.levelFor(xp);
    final cols = gridCols(context, 165, min: 3);
    final uname = '${d['username'] ?? widget.username}';
    final isMe = s.cloud.user != null && s.cloud.username == uname;
    final recent = [for (final x in asList(d['recent'])) '$x'].where(cards.containsKey).where((id) => cardItem(s.catalog, id).known).take(24).toList();
    final games = {for (final id in cards.keys) if (id.startsWith('tcg:')) tcgGameOf(id)}.where((g) => tcgGame(g) != null);
    final waiting = games.where((g) => !TcgBook.instance.loaded(g)).toList();
    final l = _items;
    final view = _view;
    final perPage = cols * math.max<int>(4, (24 / cols).ceil());
    final int pages = math.max<int>(1, (l.length / perPage).ceil());
    final int page = _page.clamp(0, pages - 1);
    final int from = view == 'pages' ? page * perPage : 0;
    final int shown = view == 'pages' ? math.min(perPage, l.length - from) : l.length;
    final pic = '${d['cpfp'] ?? d['pfp'] ?? ''}';
    Widget pager() => PageBarControl(
          page: page,
          pages: pages,
          onPage: (p) {
            PackSfx.instance.page();
            setState(() => _page = p);
          },
        );
    return CustomScrollView(slivers: [
      SliverPadding(
        padding: pagePad(context, top: widget.embedded ? 8 : 16, bottom: 12),
        sliver: SliverToBoxAdapter(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // 24.0.1: a clean, premium header: the background full-bleed, the
            // picture and name on it, then stat tiles and the actions.
            _hero(context, s, d, isMe ? '${s.data.root['collectorBg'] ?? d['bg'] ?? ''}' : '${d['bg'] ?? ''}', uname: uname, lvl: lvl, isMe: isMe),
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, c) {
              final tiles = <Widget>[
                _tile('WishCoins', CoinAmount((d['coins'] as num?)?.toInt() ?? 0, size: 18), Icons.toll, VColors.amber),
                _tile('Cards', Text(fmt(cards.length), style: VText.d(22, weight: FontWeight.w900)), Icons.style, VColors.red),
                _tile('Worth', Text(fmt(value), style: VText.d(22, weight: FontWeight.w900)), Icons.diamond_outlined, const VColor(0xFF4FB8E8)),
                _tile('Duplicates', Text(fmt(dupes), style: VText.d(22, weight: FontWeight.w900)), Icons.copy_all, VColors.gold),
                _tile('Packs opened', Text('${d['packs'] ?? 0}', style: VText.d(22, weight: FontWeight.w900)), Icons.inventory_2_outlined, VColors.violet),
                _tile('Check-in streak', Text('${asMap(d['checkIn'])['n'] ?? 0} days', style: VText.d(22, weight: FontWeight.w900)), Icons.local_fire_department, VColors.green),
              ];
              final per = c.maxWidth >= 900 ? 6 : c.maxWidth >= 520 ? 3 : 2;
              final w = (c.maxWidth - (per - 1) * 8) / per - 0.01;
              return Wrap(spacing: 8, runSpacing: 8, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
            }),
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
              if (isMe) OutlinedButton.icon(onPressed: () => showCollectorPictureChoice(context), icon: const Icon(Icons.account_box_outlined, size: 18), label: const Text('PICTURE')),
              if (!isMe && marketReady(s))
                FilledButton.icon(onPressed: () => openTradeOffer(context, uname, cards, pfp: pic), icon: const Icon(Icons.swap_horiz, size: 18), label: const Text('OFFER A TRADE')),
              if (!isMe && marketReady(s))
                OutlinedButton.icon(onPressed: () => openGift(context, uname, pfp: pic), icon: const Icon(Icons.card_giftcard, size: 18), label: const Text('SEND A GIFT')),
              OutlinedButton.icon(onPressed: () => shareCollector(context, uname), icon: const Icon(Icons.share_outlined, size: 18), label: const Text('SHARE')),
              if (widget.embedded) OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh, size: 18), label: const Text('REFRESH')),
            ]),
            const SizedBox(height: 22),
            ..._marketPart(s, isMe, uname),
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 20),
              DeckTitle('LATEST CARDS', icon: Icons.fiber_new_outlined, color: VColors.red, sub: isMe ? 'The newest cards in your collection' : 'The newest cards in this collection'),
              _Strip(
                height: 196,
                children: [
                  for (final (i, id) in recent.indexed)
                    SizedBox(
                      width: 139,
                      child: CollectCard(item: cardItem(s.catalog, id), count: cards[id] ?? 0, onTap: () => openCardViewer(context, [for (final x in recent) cardItem(s.catalog, x)], i, counts: cards, owner: isMe ? '' : uname)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 22),
            DeckTitle(
              'COLLECTION',
              icon: Icons.collections_bookmark_outlined,
              color: const VColor(0xFF4FB8E8),
              sub: '${fmt(l.length)} of ${fmt(cards.length)} cards shown',
            ),
            if (!isMe) ...[
              Row(children: [_compare('you don\'t have', theyOnly, VColors.red, 'missing'), const SizedBox(width: 8), _compare('you both have', both, VColors.green, 'both')]),
              const SizedBox(height: 10),
            ],
            DeckBar(
              f: f,
              counts: cards,
              color: const VColor(0xFF4FB8E8),
              onChanged: () => setState(() {}),
              quick: [('dupes', 'Duplicates', Icons.copy_all, dupes)],
            ),
            const SizedBox(height: 10),
            DeckViews(view: view, onView: (v) => setState(() => StorePrefs.instance.put('collector.view', v))),
            if (f.kind.isEmpty && waiting.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(child: Muted('${waiting.length} card game${waiting.length == 1 ? '' : 's'} not loaded on this device yet.', size: 12)),
                  TextButton(
                    onPressed: () {
                      for (final g in waiting) {
                        TcgBook.instance.ensure(g);
                      }
                    },
                    child: const Text('LOAD THEM'),
                  ),
                ]),
              ),
          ]),
        ),
      ),
      if (l.isEmpty)
        SliverPadding(
          padding: pagePad(context, top: 20, bottom: 120),
          sliver: SliverToBoxAdapter(
            child: Center(child: f.kind.startsWith('tcg:') && !TcgBook.instance.loaded(f.kind.substring(4)) ? const CircularProgressIndicator() : const Muted('No cards match.')),
          ),
        )
      else if (view == 'book')
        SliverPadding(
          padding: pagePad(context, top: 0),
          sliver: SliverToBoxAdapter(
            child: Column(children: [
              CollectionBook(
                key: _book,
                title: '@$uname',
                subtitle: '${fmt(l.length)} cards',
                color: VColors.gold,
                count: l.length,
                version: _key,
                initialPage: _bookPage,
                maxHeight: math.max(420, MediaQuery.sizeOf(context).height * 0.82),
                card: (c, i) => _card(c, l, i, uname, isMe),
                onPage: (p) => setState(() => _bookPage = p),
              ),
              const SizedBox(height: 8),
              PageBarControl(page: _bookPage, pages: bookPages(l.length), label: (p) => bookLabel(p, l.length), onPage: (p) => _book.currentState?.goTo(p)),
              TextButton.icon(
                onPressed: () async {
                  final p = await openBookScreen(context, title: '@$uname', subtitle: '${fmt(l.length)} cards', color: VColors.gold, count: l.length, page: _bookPage, card: (c, i) => _card(c, l, i, uname, isMe));
                  if (!mounted) return;
                  setState(() {
                    _bookPage = p;
                    _book = GlobalKey();
                  });
                },
                icon: const Icon(Icons.fullscreen),
                label: const Text('FULL SCREEN'),
              ),
            ]),
          ),
        )
      else ...[
        if (view == 'pages') SliverPadding(padding: pagePad(context, top: 0, bottom: 4), sliver: SliverToBoxAdapter(child: pager())),
        SliverPadding(
          padding: pagePad(context, top: 0, bottom: view == 'pages' ? 8 : 120),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 0.72),
            delegate: SliverChildBuilderDelegate((c, i) => _card(c, l, from + i, uname, isMe), childCount: shown),
          ),
        ),
        if (view == 'pages') SliverPadding(padding: pagePad(context, top: 0), sliver: SliverToBoxAdapter(child: pager())),
      ],
    ]);
  }

  List<Widget> _marketPart(AppScope s, bool isMe, String uname) {
    final l = listings;
    int price(Map x) => (x['price'] as num?)?.toInt() ?? 0;
    final list = [...?l];
    if (market == 'cheap') list.sort((a, b) => price(a).compareTo(price(b)));
    if (market == 'price') list.sort((a, b) => price(b).compareTo(price(a)));
    if (market == 'name') list.sort((a, b) => cardItem(s.catalog, '${a['card']}').name.compareTo(cardItem(s.catalog, '${b['card']}').name));
    const sorts = [('new', 'Newest first'), ('cheap', 'Lowest price'), ('price', 'Highest price'), ('name', 'Name')];
    final total = list.fold<int>(0, (a, x) => a + price(x));
    return [
      DeckTitle(
        isMe ? 'YOUR CARDS ON THE MARKET' : 'ON THE MARKET',
        icon: Icons.storefront_outlined,
        sub: l == null ? 'Loading' : l.isEmpty ? (isMe ? 'Nothing listed' : 'Nothing for sale right now') : '${l.length} card${l.length == 1 ? '' : 's'} · ${fmt(total)} WishCoins in all',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (list.length > 1)
            PopupMenuButton<String>(
              tooltip: 'Sort',
              initialValue: market,
              onSelected: (v) => setState(() => market = v),
              itemBuilder: (_) => [for (final x in sorts) PopupMenuItem(value: x.$1, child: Text(x.$2))],
              child: IgnorePointer(child: DeckPill(icon: Icons.sort, label: sorts.firstWhere((x) => x.$1 == market).$2, compact: MediaQuery.sizeOf(context).width < 520, onTap: () {})),
            ),
          if (isMe && marketReady(s)) ...[
            const SizedBox(width: 8),
            DeckPill(icon: Icons.sell_outlined, label: 'Sell cards', color: VColors.gold, on: true, compact: MediaQuery.sizeOf(context).width < 520, onTap: () => openMultiSell(context, _load)),
          ],
        ]),
      ),
      if (l == null)
        const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator(minHeight: 2))
      else if (list.isNotEmpty)
        _Strip(
          height: 268,
          children: [
            for (final x in list)
              SizedBox(
                width: 164,
                child: listingCard(context, s, x, () => marketOf(widget.username).then((r) {
                      if (mounted) setState(() => listings = r);
                    }), showSeller: false),
              ),
          ],
        ),
    ];
  }
}

/// A row of cards that scrolls sideways, on a quiet shelf.
class _Strip extends StatelessWidget {
  const _Strip({required this.height, required this.children});
  final double height;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
        height: height + 20,
        decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 12, side: const BorderSide(color: VColors.line))),
        clipBehavior: Clip.antiAlias,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(10),
          itemCount: children.length,
          separatorBuilder: (_, __) => const SizedBox(width: 9),
          itemBuilder: (_, i) => children[i],
        ),
      );
}

/// 34.0: the Riot accounts behind a collector profile: pick one to open its
/// Riot profile. Others' accounts show only if they share them on their page.
Future<void> showCollectorRiots(BuildContext context, AppScope s, String uname, {required bool isMe}) {
  final Future<List<(String, String, String)>> list = isMe
      ? Future.value([for (final e in orderedRiotProfiles(s)) (e.key, '${asMap(e.value)['riotId'] ?? ''}', '${asMap(e.value)['region'] ?? ''}')])
      : Supabase.instance.client.rpc('vw_collector_riots', params: {'uname': uname}).then((r) => [for (final x in asList(r)) if (x is Map) ('${x['puuid']}', '${x['riotId'] ?? ''}', '${x['region'] ?? ''}')]);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: VColors.bg,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DeckTitle('RIOT PROFILES', icon: Icons.sports_esports_outlined, color: VColors.red, sub: isMe ? 'Your Riot accounts' : 'The Riot accounts @$uname shows'),
          Flexible(
            child: FutureBuilder<List<(String, String, String)>>(
              future: list,
              builder: (c, snap) {
                if (snap.hasError) return const Padding(padding: EdgeInsets.all(12), child: Muted('These can\'t be loaded right now. Try again later.'));
                final l = snap.data;
                if (l == null) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
                if (l.isEmpty) return Padding(padding: const EdgeInsets.all(12), child: Muted(isMe ? 'No Riot account yet. Add one in Profile, Riot accounts.' : '@$uname doesn\'t show any Riot account.'));
                return ListView(shrinkWrap: true, children: [
                  for (final a in l)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: VColors.panel,
                        shape: cutShape(cut: 9, side: const BorderSide(color: VColors.lineHi)),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: const VIcon(VGlyph.riot, size: 24, color: VColors.red),
                          title: Text(a.$2.isEmpty ? 'Riot account' : a.$2, style: VText.d(18, weight: FontWeight.w900)),
                          subtitle: a.$3.isEmpty ? null : Text(a.$3.toUpperCase(), style: VText.b(12, color: VColors.muted)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () {
                            Navigator.pop(c);
                            final i = a.$2.lastIndexOf('#');
                            openPlayerProfile(context, puuid: a.$1, name: i < 0 ? a.$2 : a.$2.substring(0, i), tag: i < 0 ? '' : a.$2.substring(i + 1));
                          },
                        ),
                      ),
                    ),
                ]);
              },
            ),
          ),
        ]),
      ),
    ),
  );
}

/// 34.0: your collector profile from anywhere: open it, change it, share it.
class MyCollectorButton extends StatelessWidget {
  const MyCollectorButton({super.key, this.onDark = false});
  final bool onDark;
  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        if (!minigamesOn() || s.cloud.user == null || s.cloud.username.isEmpty) return const SizedBox.shrink();
        void push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
        return PopupMenuButton<String>(
          tooltip: 'My collector profile',
          icon: Icon(Icons.style_outlined, color: onDark ? Colors.white : VColors.gold),
          onSelected: (v) => switch (v) {
            'open' => push(CollectorProfile(username: s.cloud.username)),
            'picture' => showCollectorPictureChoice(context),
            'background' => push(const CollectorBackgroundPicker()),
            _ => shareCollector(context, s.cloud.username),
          },
          itemBuilder: (_) => [
            for (final (v, l, i) in const [('open', 'Open my collector profile', Icons.style_outlined), ('picture', 'Edit the picture', Icons.account_box_outlined), ('background', 'Edit the background', Icons.wallpaper), ('share', 'Share it', Icons.share_outlined)])
              PopupMenuItem(value: v, child: Row(children: [Icon(i, size: 19, color: VColors.gold), const SizedBox(width: 12), Text(l)])),
          ],
        );
      });
}

/// The art a card shows as a background: the wide banner for player cards.
String bgArt(Item it) => it.kind == 'playercards' && it.hero.isNotEmpty ? it.hero : it.icon;

const kBackgroundPrice = 500;

/// 18.0.1: pick one of your collected cards as your collector profile's
/// background. Each new one costs 500 WishCoins once; switching back is free.
class CollectorBackgroundPicker extends StatefulWidget {
  const CollectorBackgroundPicker({super.key, this.vw = false});

  /// 35.0: for your VALOWISH profile instead of the collector one.
  final bool vw;
  @override
  State<CollectorBackgroundPicker> createState() => _CollectorBackgroundPickerState();
}

class _CollectorBackgroundPickerState extends State<CollectorBackgroundPicker> {
  String get _field => widget.vw ? 'vwBg' : 'collectorBg';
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
      final ok = await confirm(context, title: 'USE AS BACKGROUND?', message: '${it.name} as your ${widget.vw ? 'VALOWISH' : 'collector profile'} background for ${fmt(kBackgroundPrice)} WishCoins. It stays unlocked, so you can switch back to it for free.', ok: 'UNLOCK');
      if (!ok || !mounted) return;
      if (!book.stats.spend(kBackgroundPrice, 'Collector background: ${it.name}')) return;
      s.data.root['collectorBgs'] = [...have, it.id];
    }
    s.data.root[_field] = it.id;
    s.data.save();
    if (!mounted) return;
    // 24.0.1: then crop and move it.
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectorBackgroundAdjust(vw: widget.vw)));
    if (!mounted) return;
    toast(context, 'Background changed to ${it.name}');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        final have = _unlocked(s).toSet();
        final cur = parseBg('${s.data.root[_field] ?? ''}').id;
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
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectorBackgroundAdjust(vw: widget.vw))),
                icon: const Icon(Icons.crop, size: 18),
                label: const Text('CROP & MOVE'),
              ),
            if (cur.isNotEmpty)
              TextButton(
                onPressed: () {
                  s.data.root.remove(_field);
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
                Muted('Use any card you collected as the background of your ${widget.vw ? 'VALOWISH' : 'collector'} profile. Each new background costs ${fmt(kBackgroundPrice)} WishCoins once; switching back to one you unlocked is free.', size: 12),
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

/// 35.0: the large copy of a background (2560 wide), made on GitHub within the
/// hour after someone picks it. Until then the picture is sharpened here.
String hdBackground(String id) => 'https://alexgodly.github.io/VALOWISH/data/hd/bg/${id.replaceAll(':', '_').toLowerCase()}.webp';

/// 34.0: a collector background, sharp at any size. The picture is asked for at
/// the size of the box in real pixels (enlarged with a clean filter and
/// sharpened when the original is smaller), and pictures that were never made
/// for a wide header (cards, skins, buddies) stand crisp on a soft backdrop of
/// themselves instead of being stretched across it.
class BgImage extends StatelessWidget {
  const BgImage({super.key, required this.item, required this.url, required this.bg, this.live = false});
  final Item item;
  final String url;
  final ({String id, double x, double y, double z}) bg;

  /// While you move it on the crop page.
  final bool live;

  Widget _none(BuildContext _, Object __, StackTrace? ___) => const SizedBox.shrink();

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final moved = bg.z > 1 || bg.x != 0 || bg.y != 0;
    return ClipRect(
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth.isFinite ? box.maxWidth : 600.0, h = box.maxHeight.isFinite ? box.maxHeight : 250.0;
        // A faint strip behind a row in a list: the plain picture is enough.
        if (h < 110 || potatoMode) {
          final a = Alignment(bg.x, bg.y);
          return Transform.scale(scale: bg.z, alignment: a, child: SizedBox(width: w, height: h, child: webImage(url, fit: BoxFit.cover, alignment: a, errorBuilder: _none)));
        }
        if (item.kind == 'playercards' || moved || live) return SharpCover(url: url, hd: hdBackground(item.id), x: bg.x, y: bg.y, z: bg.z, live: live);
        final card = item.kind.startsWith('tcg:');
        final narrow = w <= 560;
        final artH = h * (card ? (narrow ? 0.64 : 0.92) : 0.8);
        final artW = card ? artH * 0.717 : math.min(w * 0.62, h * 1.9);
        final c = vivid(cardColor(item));
        return Stack(fit: StackFit.expand, children: [
          DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(c, Colors.black, 0.75)!, Color.lerp(c, Colors.black, 0.35)!]))),
          if (card) SharpCover(url: url, soft: true),
          if (card) const ColoredBox(color: Color(0x59000000)),
          if (!card)
            DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(narrow ? 0 : 0.6, -0.1), radius: 0.9, colors: [c.withValues(alpha: 0.65), c.withValues(alpha: 0)]))),
          Align(
            alignment: Alignment(narrow ? (card ? 0.92 : 0) : 0.82, card ? (narrow ? -0.75 : 0) : -0.25),
            child: Container(
              width: artW,
              height: artH,
              decoration: card ? BoxDecoration(borderRadius: BorderRadius.circular(artW * 0.045), boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 24, offset: Offset(0, 8))]) : null,
              clipBehavior: card ? Clip.antiAlias : Clip.none,
              child: webImage(url, fit: BoxFit.contain, filterQuality: FilterQuality.high, cacheWidth: (artW * dpr * 1.25).round().clamp(160, 2560), errorBuilder: _none),
            ),
          ),
        ]);
      }),
    );
  }
}

class CollectorBackgroundAdjust extends StatefulWidget {
  const CollectorBackgroundAdjust({super.key, this.vw = false});
  final bool vw;
  @override
  State<CollectorBackgroundAdjust> createState() => _CollectorBackgroundAdjustState();
}

class _CollectorBackgroundAdjustState extends State<CollectorBackgroundAdjust> {
  String get _field => widget.vw ? 'vwBg' : 'collectorBg';
  double x = 0, y = 0, z = 1, startZ = 1;
  String id = '';
  bool ready = false, moving = false;

  void _load(AppScope s) {
    if (ready) return;
    final b = parseBg('${s.data.root[_field] ?? ''}');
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
            s.data.root[_field] = encodeBg(id, x, y, z);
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
            onScaleStart: (_) => setState(() {
              startZ = z;
              moving = true;
            }),
            onScaleEnd: (_) => setState(() => moving = false),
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
                if (url.isNotEmpty) Positioned.fill(child: BgImage(item: it, url: url, bg: (id: id, x: x, y: y, z: z), live: moving)),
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
          Expanded(child: Slider(value: z, min: 1, max: 4, onChangeStart: (_) => setState(() => moving = true), onChangeEnd: (_) => setState(() => moving = false), onChanged: (v) => setState(() => z = v))),
          const Icon(Icons.zoom_in, color: VColors.muted),
          SizedBox(width: 48, child: Text('${z.toStringAsFixed(1)}×', style: VText.b(13, weight: FontWeight.w800))),
        ]),
        Row(children: [
          const SizedBox(width: 60, child: Text('Left/right')),
          Expanded(child: Slider(value: x, min: -1, max: 1, onChangeStart: (_) => setState(() => moving = true), onChangeEnd: (_) => setState(() => moving = false), onChanged: (v) => setState(() => x = v))),
        ]),
        Row(children: [
          const SizedBox(width: 60, child: Text('Up/down')),
          Expanded(child: Slider(value: y, min: -1, max: 1, onChangeStart: (_) => setState(() => moving = true), onChangeEnd: (_) => setState(() => moving = false), onChanged: (v) => setState(() => y = v))),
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
