// Someone's VALOWISH page inside the app (8.0), the same page as the website's
// /gamer/<username> link: banner and card, rank and peak, stats grid, RR history,
// acts, agents, matches, stores with a month calendar, the current loadout by weapon,
// one tab per item kind with search, sorters and edition filters, and Lists with
// sub tabs (priority list numbered). Only what its owner chose to share.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/bundle_book.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../data/pass_book.dart' show PassBook;
import '../data/prices.dart';
import '../engine/engine.dart' show fmt;
import 'bundle_page.dart' show bundleContents, openBundle;
import 'badge_sheet.dart' show showBadges;
import 'card_deck.dart' show DeckPill, DeckTitle;
import 'cosmetics.dart' show itemColor, kKindNames;
import 'net_image.dart';
import 'player_profile.dart' show openPlayerProfile;
import 'profile_page.dart' show openProfile;
import 'profile_parts.dart';
import 'profile_screen.dart' show kMonthShort, kPurchaseStores, loadPasses, passArtOf, purchaseName, purchaseStoreOf;
import 'skin_lines.dart' show SkinLineCard, SkinLines;
import 'skin_page.dart' show openSkin;
import 'vw_badges.dart';
import 'theme.dart';
import 'widgets.dart';

const kVpIcon = 'https://media.valorant-api.com/currencies/85ad13f7-3d1b-5128-9eb2-7cd8ee0b5741/displayicon.png';
const kKcIcon = 'https://media.valorant-api.com/currencies/85ca954a-41f2-ce94-9b45-8ca3dd39a00d/displayicon.png';
const kRadIcon = 'https://media.valorant-api.com/currencies/e59aa87c-4cbf-517a-5983-6e81511be9b7/displayicon.png';

/// Opens any VALOWISH link, the ones made before 36.0 too.
bool openAnyProfileLink(BuildContext context, String text) {
  final m = RegExp(r'/(gamer|riot|collector)/([^/?#\s]+)').firstMatch(text);
  if (m == null) return false;
  final id = Uri.decodeComponent(m.group(2)!);
  openProfile(context, id, tab: m.group(1) == 'collector' ? 'cards' : '');
  return true;
}

Future<List<Map>> searchValowishUsers(String q) async {
  final r = await Supabase.instance.client.rpc('search_valowish_users', params: {'q': q});
  return [for (final x in (r as List? ?? const [])) if (x is Map) x];
}

/// The page itself (no scroll of its own: put it in a list).
class SharedProfileView extends StatefulWidget {
  const SharedProfileView({super.key, required this.data, this.focus, this.inProfile = false, this.section = ''});

  /// Opens on this part ('matches').
  final String section;

  /// Under the header of a profile, which already has the badges.
  final bool inProfile;
  final Map data;
  /// Opens on this Riot account (from a player profile).
  final String? focus;
  @override
  State<SharedProfileView> createState() => _SharedProfileViewState();
}

const _kinds = [
  ('skins', 'Skins', ['skins'], Icons.gps_fixed),
  ('buddies', 'Buddies', ['buddies'], Icons.key_outlined),
  ('sprays', 'Sprays', ['sprays'], Icons.brush_outlined),
  ('cards', 'Player cards', ['playercards'], Icons.portrait),
  ('titles', 'Titles', ['playertitles', 'titles'], Icons.title),
  ('flex', 'Flex', ['flex', 'flexes'], Icons.back_hand_outlined),
  ('agents', 'Agents', ['agents'], Icons.groups_2_outlined),
  ('bundles', 'Bundles', ['bundles'], Icons.inventory_2_outlined),
];
const _blue = VColor(0xFF4FB8E8);
const _teal = VColor(0xFF7FE0D0);

class _SharedProfileViewState extends State<SharedProfileView> {
  String acc = '', tab = 'overview', sub = '', q = '', sort = 'edition';
  // 18.0: pick several editions and weapons at once.
  final Set<String> editions = {}, weapons = {};
  String? calMonth, calDay;
  int _lines = 20;
  List<Widget> _numbers = const [];

  List<String> get _keys {
    final accs = asMap(widget.data['accounts']);
    final order = [for (final x in asList(widget.data['order'])) '$x'].where(accs.containsKey).toList();
    return [...order, ...accs.keys.map((k) => '$k').where((k) => !order.contains(k) && k.isNotEmpty), if (!order.contains('') && accs.containsKey('')) ''];
  }

  @override
  void initState() {
    super.initState();
    final f = widget.focus ?? '${widget.data['focus'] ?? ''}';
    final keys = _keys;
    acc = keys.contains(f) ? f : (keys.isEmpty ? '' : keys.first);
    sub = widget.section;
    // Asked for one part (matches, rank): go there, past the header.
    if (sub.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _subsKey.currentContext;
        if (mounted && c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 320), curve: Curves.easeOut);
      });
    }
    SkinLines.instance.ensure().then((_) {
      if (mounted) setState(() {});
    });
  }

  ScrollController? _plates;
  final _subsKey = GlobalKey();

  @override
  void dispose() {
    _plates?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    for (final k in const ['skins', 'playercards', 'sprays', 'buddies', 'flex', 'playertitles', 'bundles']) {
      s.catalog.ensure(k);
    }
    return Live(builder: (context, s) {
      final d = widget.data;
      final accs = asMap(d['accounts']);
      final keys = _keys;
      final a = asMap(accs[acc]);
      final owned = [for (final x in asList(a['owned'])) '$x'];
      String kindOf(String id) => id.contains(':') ? id.split(':').first : 'skins';
      final tabs = <(String, String, IconData)>[
        ('overview', 'Home', Icons.home_outlined),
        if (a['store'] is Map && (asMap(a['store']).keys.any((k) => ['daily', 'night', 'accessories', 'bundles'].contains(k))) || a['calendar'] != null) ('store', 'Store', Icons.storefront_outlined),
        if (asList(asMap(a['gearSnapshot'])['guns']).isNotEmpty || asList(a['gearPresets']).isNotEmpty || asList(a['loadouts']).isNotEmpty) ('loadout', 'Loadout', Icons.view_quilt_outlined),
        for (final k in _kinds)
          if (k.$1 == 'bundles' ? _bundles(s, a, owned).isNotEmpty : owned.any((id) => k.$3.contains(kindOf(id)))) (k.$1, k.$2, k.$4),
        if (owned.any((id) => !id.contains(':'))) ('lines', 'Skin lines', Icons.collections_bookmark_outlined),
        if (['wishlist', 'priority', 'plans', 'favorites', 'tierLists', 'customLists'].any((k) => a[k] != null) || asMap(d['ratings']).isNotEmpty) ('lists', 'Lists', Icons.format_list_numbered),
        if (a['purchases'] != null) ('purchases', 'Purchases', Icons.receipt_long_outlined),
      ];
      if (!tabs.any((t) => t.$1 == tab)) tab = 'overview';
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (keys.length > 1) ...[
          SizedBox(
            height: 88,
            child: ListView.separated(
              controller: _plates ??= ScrollController(initialScrollOffset: (keys.indexOf(acc) * 277.0 - 70).clamp(0, double.infinity).toDouble()),
              scrollDirection: Axis.horizontal,
              itemCount: keys.length,
              separatorBuilder: (_, __) => const SizedBox(width: 9),
              itemBuilder: (_, n) => SizedBox(
                width: 268,
                child: AccountPlate(asMap(accs[keys[n]]), name: keys[n].isEmpty ? '${d['name'] ?? 'VALOWISH'}' : '', height: 88, ranks: false, on: keys[n] == acc, onTap: () => _pick(keys[n])),
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (!widget.inProfile && (asList(d['badges']).isNotEmpty || d['joined'] != null)) Padding(padding: const EdgeInsets.only(bottom: 10), child: VwBadgeRow(data: d, onTap: () => showBadges(context, name: '${d['name'] ?? d['username'] ?? 'VALOWISH'}', badges: [for (final b in asList(d['badges'])) '$b']))),
        if (!(widget.inProfile && acc.isEmpty)) ..._hero(s, a, owned),
        ProfileTabs(tabs, value: tab, onChanged: (v) => setState(() => _tab(v))),
        const SizedBox(height: 16),
        KeyedSubtree(key: ValueKey('$acc $tab $sub'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _body(s, a, owned, kindOf))),
      ]);
    });
  }

  void _tab(String v) {
    tab = v;
    sub = '';
    q = '';
    _lines = 20;
    editions.clear();
    weapons.clear();
  }

  void _pick(String k) => setState(() {
        acc = k;
        _tab('overview');
      });

  Item _card(AppScope s, Map a) {
    final g = asMap(a['gear']);
    return s.catalog.item('playercards:${'${g['card'] ?? ''}'.toLowerCase()}');
  }

  /// The account on top: its banner, ranks, balances and numbers.
  List<Widget> _hero(AppScope s, Map a, List<String> owned) {
    final g = asMap(a['gear']);
    final card = _card(s, a);
    final title = '${g['title'] ?? ''}'.isEmpty ? null : s.catalog.item('playertitles:${'${g['title']}'.toLowerCase()}');
    final r = asMap(asMap(a['stats'])['rank']), w = asMap(a['wallet']), c = asMap(asMap(a['stats'])['combat']);
    final id = '${a['riotId'] ?? (acc.isEmpty ? widget.data['name'] ?? 'VALOWISH' : 'VALORANT player')}';
    final i = id.lastIndexOf('#');
    final level = g['level'] is num && (g['level'] as num) > 0 ? g['level'] : null;
    var vp = 0, skins = 0;
    for (final x in owned.where((x) => !x.contains(':'))) {
      if (s.catalog.item(x).isDefault) continue;
      skins++;
      vp += (PriceBook.instance.price(x) ?? 0).round();
    }
    final wide = MediaQuery.sizeOf(context).width >= 700;
    ProfileTile tile(String l, String v, IconData? icon, Color c, {String image = '', String sub = '', VoidCallback? onTap}) => ProfileTile(l, ProfileTile.number(v, size: 21), icon: icon, image: image, color: c, sub: sub, small: true, onTap: onTap);
    _numbers = [
      TileGrid([
        if (w['vp'] != null) tile('VP', fmt(w['vp'] ?? 0), null, VColors.red, image: kVpIcon),
        if (w['rad'] != null) tile('Radianite', fmt(w['rad'] ?? 0), null, _teal, image: kRadIcon),
        if (w['kc'] != null) tile('Credits', fmt(w['kc'] ?? 0), null, VColors.gold, image: kKcIcon),
        if (skins > 0) tile('Skins', fmt(skins), Icons.gps_fixed, VColors.red, onTap: () => setState(() => _tab('skins'))),
        if (a['value'] == true && skins > 0) tile('Collection', '${fmt(vp)} VP', Icons.diamond_outlined, _blue),
        if (asList(a['favorites']).isNotEmpty) tile('Favorites', fmt(asList(a['favorites']).length), Icons.star_border, VColors.gold, onTap: () => setState(() {
              _tab('lists');
              sub = 'favorites';
            })),
        if (c.isNotEmpty) ...[
          tile('K/D', '${c['kd']}', Icons.my_location, VColors.green),
          tile('KDA', '${c['kda']}', Icons.handshake_outlined, VColors.green),
          tile('Headshots', '${c['hs']}%', Icons.adjust, VColors.violet),
          tile('Win rate', '${c['winrate']}%', Icons.emoji_events_outlined, VColors.amber),
          tile(wide ? 'Combat score' : 'ACS', '${c['acs']}', Icons.bolt, VColors.amber),
          if ((c['adr'] as num? ?? 0) > 0) tile(wide ? 'Damage / round' : 'ADR', '${c['adr']}', Icons.local_fire_department_outlined, VColors.red),
        ],
      ], phone: 3, tablet: 4, wide: 6),
      if (c.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: Text(c['matches'] == 1 ? 'Numbers from the last match' : 'Numbers from the last ${c['matches']} matches', style: VText.b(12, color: VColors.muted))),
      const SizedBox(height: 16),
    ];
    final ranks = [
      if (r.isNotEmpty) RankPlate('Current rank', icon: '${r['icon'] ?? ''}', name: '${r['name'] ?? 'Unranked'}', sub: (r['tier'] as num? ?? 0) >= 3 ? '${r['rr'] ?? 0} RR' : ''),
      if (r.isNotEmpty) RankPlate('Peak rank', icon: '${r['peakIcon'] ?? ''}', name: '${r['peakName'] ?? 'None'}', sub: '${r['peakSeason'] ?? ''}', color: VColors.gold),
    ];
    return [
      Container(
        height: card.known && card.hero.isNotEmpty ? (wide ? 190 : 148) : 96,
        decoration: ShapeDecoration(color: const Color(0xFF10161D), shape: cutShape(cut: 15, side: BorderSide(color: VColors.red.withValues(alpha: 0.55)))),
        clipBehavior: Clip.antiAlias,
        child: Stack(fit: StackFit.expand, children: [
          if (card.known && card.hero.isNotEmpty) webImage(card.hero, fit: BoxFit.cover),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x1A000000), Color(0xE60A0F15)]))),
          Positioned(
            left: 15,
            right: 15,
            bottom: 14,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (card.known && card.small.isNotEmpty) ...[
                Container(width: wide ? 92 : 72, height: wide ? 92 : 72, decoration: BoxDecoration(border: Border.all(color: VColors.red, width: 2)), child: webImage(card.small, fit: BoxFit.cover)),
                const SizedBox(width: 13),
              ],
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: i < 0 ? id : id.substring(0, i), style: VText.d(wide ? 36 : 28, weight: FontWeight.w900, color: Colors.white)),
                      if (i >= 0) TextSpan(text: '  ${id.substring(i)}', style: VText.b(14, color: Colors.white70)),
                    ])),
                  ),
                  if (title != null && title.known) Text(title.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w700, color: VColors.gold)),
                  Text([if (level != null) 'Level $level', if (a['region'] != null) '${a['region']}'.toUpperCase()].join('  '), style: VText.b(13, color: Colors.white70)),
                ]),
              ),
              if (acc.length == 36 && a['noMatches'] != true)
                FilledButton.icon(
                  onPressed: () => openLatestMatches(context, acc, id, saved: () => setState(() {
                        _tab('overview');
                        sub = 'matches';
                      })),
                  icon: const Icon(Icons.sports_esports_outlined, size: 18),
                  label: Text(wide ? 'LATEST MATCHES' : 'MATCHES'),
                ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 9),
      if (ranks.isNotEmpty) ...[IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: ranks[0]), const SizedBox(width: 9), Expanded(child: ranks[1])])), const SizedBox(height: 9)],
      const SizedBox(height: 5),
    ];
  }

  Widget _subTabs(List<(String, String, IconData)> subs) {
    if (subs.isEmpty) return const SizedBox();
    if (!subs.any((x) => x.$1 == sub)) sub = subs.first.$1;
    if (subs.length < 2) return const SizedBox();
    return Padding(
      key: _subsKey,
      padding: const EdgeInsets.only(bottom: 16),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [for (final t in subs) Padding(padding: const EdgeInsets.only(right: 8), child: DeckPill(icon: t.$3, label: t.$2, on: sub == t.$1, onTap: () => setState(() => sub = t.$1)))]),
      ),
    );
  }

  Widget _block(String title, String count, Widget child, {IconData icon = Icons.auto_awesome_outlined, Color color = VColors.red}) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [DeckTitle(title.toUpperCase(), icon: icon, color: color, sub: count), child]),
      );

  Widget _grid(AppScope s, List ids, {String Function(String id)? sub, bool big = false, bool numbered = false, bool tall = false}) {
    final l = [for (final x in ids) '$x'].where((x) => x.isNotEmpty).toList();
    if (l.isEmpty) return const ProfileEmpty(Icons.inbox_outlined, 'Nothing here', 'There is nothing in this list yet.');
    return ItemGrid(l.length, (i) {
      final t = sub?.call(l[i]) ?? '';
      return ItemCard(l[i], line: t.isEmpty ? null : t, number: numbered ? i + 1 : null, tall: tall);
    }, tall: tall, big: big);
  }

  /// Search, sort, and edition and weapon filters (pick several) for item tabs.
  Widget _tools(AppScope s, List<String> ids, {bool editions = true}) {
    final eds = <String>{for (final x in ids) s.catalog.item(x).edition}..remove('');
    final guns = <String>{for (final x in ids) s.catalog.item(x).weapon}..remove('');
    final gunList = guns.toList()..sort();
    void flip(Set<String> set, String v) => setState(() => set.contains(v) ? set.remove(v) : set.add(v));
    const sorts = [('edition', 'Edition'), ('price', 'Most expensive'), ('cheap', 'Cheapest'), ('name', 'A to Z'), ('weapon', 'Weapon')];
    Widget menu<T>(IconData icon, String label, bool on, List<PopupMenuEntry<T>> items, void Function(T v) pick) => PopupMenuButton<T>(
          onSelected: pick,
          itemBuilder: (_) => items,
          tooltip: label,
          child: IgnorePointer(child: DeckPill(icon: icon, label: label, on: on, onTap: () {})),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search by name, weapon or edition')),
        const SizedBox(height: 9),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            menu<String>(Icons.sort, sorts.firstWhere((x) => x.$1 == sort, orElse: () => sorts.first).$2, sort != 'edition', [for (final o in sorts) if (o.$1 != 'weapon' || editions) CheckedPopupMenuItem(value: o.$1, checked: sort == o.$1, child: Text(o.$2))], (v) => setState(() => sort = v)),
            if (editions && gunList.length > 1) ...[
              const SizedBox(width: 8),
              menu<String>(Icons.gps_fixed, weapons.isEmpty ? 'All weapons' : weapons.length == 1 ? weapons.first : '${weapons.length} weapons', weapons.isNotEmpty, [
                const PopupMenuItem(value: '', child: Text('All weapons')),
                for (final g in gunList) CheckedPopupMenuItem(value: g, checked: weapons.contains(g), child: Text(g)),
              ], (v) => v.isEmpty ? setState(weapons.clear) : flip(weapons, v)),
            ],
            if (editions && eds.length > 1)
              for (final e in const ['Ultra', 'Exclusive', 'Premium', 'Deluxe', 'Select'])
                if (eds.contains(e)) Padding(padding: const EdgeInsets.only(left: 8), child: DeckPill(icon: Icons.diamond_outlined, label: e, on: this.editions.contains(e), onTap: () => flip(this.editions, e))),
          ]),
        ),
      ]),
    );
  }

  List<String> _apply(AppScope s, List<String> ids) {
    const rank = {'Ultra': 0, 'Exclusive': 1, 'Premium': 2, 'Deluxe': 3, 'Select': 4};
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    var l = ids.where((x) {
      final it = s.catalog.item(x);
      final hay = '${it.name} ${it.weapon} ${it.edition}'.toLowerCase();
      return words.every(hay.contains) && (editions.isEmpty || editions.contains(it.edition)) && (weapons.isEmpty || weapons.contains(it.weapon));
    }).toList();
    int byName(String a, String b) => s.catalog.item(a).name.compareTo(s.catalog.item(b).name);
    double pr(String x) => PriceBook.instance.price(x)?.toDouble() ?? 0;
    switch (sort) {
      case 'price':
        l.sort((a, b) => pr(b).compareTo(pr(a)) != 0 ? pr(b).compareTo(pr(a)) : byName(a, b));
      case 'cheap':
        l.sort((a, b) => pr(a).compareTo(pr(b)) != 0 ? pr(a).compareTo(pr(b)) : byName(a, b));
      case 'name':
        l.sort(byName);
      case 'weapon':
        l.sort((a, b) => s.catalog.item(a).weapon.compareTo(s.catalog.item(b).weapon) != 0 ? s.catalog.item(a).weapon.compareTo(s.catalog.item(b).weapon) : byName(a, b));
      default:
        l.sort((a, b) => (rank[s.catalog.item(a).edition] ?? 9) - (rank[s.catalog.item(b).edition] ?? 9) != 0 ? (rank[s.catalog.item(a).edition] ?? 9) - (rank[s.catalog.item(b).edition] ?? 9) : byName(a, b));
    }
    return l;
  }

  String _price(String id) {
    final p = PriceBook.instance.price(id);
    return p == null ? '' : vpLine(p);
  }

  List<Widget> _body(AppScope s, Map a, List<String> owned, String Function(String) kindOf) {
    final out = <Widget>[];
    final st = asMap(a['store']);
    final stats = asMap(a['stats']);
    TextField search(String hint) => TextField(onChanged: (v) => setState(() => q = v), decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: hint));
    switch (tab) {
      case 'store':
        final subs = [
          if (st['daily'] != null) ('daily', 'Daily', Icons.storefront_outlined),
          if (asList(st['night']).isNotEmpty) ('night', 'Night Market', Icons.nightlight_round),
          if (asList(st['bundles']).isNotEmpty) ('bundles', 'Bundles', Icons.inventory_2_outlined),
          if (asList(st['accessories']).isNotEmpty) ('acc', 'Accessories', Icons.style_outlined),
          if (a['calendar'] != null) ('cal', 'Calendar', Icons.calendar_month),
        ];
        out.add(_subTabs(subs));
        Widget offers(String k, {String cur = 'VP', bool big = true}) {
          final l = asList(st[k]).map(asMap).toList();
          if (l.isEmpty) return const ProfileEmpty(Icons.storefront_outlined, 'No offers saved', 'They show here after this account\'s store was opened in VALOWISH.');
          return ItemGrid(l.length, (i) {
            final x = l[i];
            final off = (x['off'] as num? ?? 0) > 0;
            return ItemCard('${x['id']}', line: '${fmt((x['price'] as num?) ?? 0)} $cur', was: off && x['base'] != null ? fmt(x['base'] as num) : null, off: off ? '-${x['off']}%' : null);
          }, big: big);
        }

        switch (sub) {
          case 'daily':
            out.add(_block('Daily store', _left(st), offers('daily'), icon: Icons.storefront_outlined));
          case 'night':
            out.add(_block('Night Market', 'Six skins at a discount', offers('night'), icon: Icons.nightlight_round, color: VColors.violet));
          case 'bundles':
            out.add(_block('Featured bundles', 'In the store now', offers('bundles'), icon: Icons.inventory_2_outlined, color: _blue));
          case 'acc':
            out.add(_block('Accessories', 'This week, for Kingdom Credits', offers('accessories', cur: 'KC', big: false), icon: Icons.style_outlined, color: VColors.gold));
          case 'cal':
            out.add(_block('Store calendar', '${asList(a['calendar']).length} days saved', _calendar(s, asList(a['calendar']).map(asMap).toList()), icon: Icons.calendar_month, color: _teal));
        }
      case 'loadout':
        final gs = asMap(a['gearSnapshot']);
        out.add(_subTabs([
          if (asList(gs['guns']).isNotEmpty) ('now', 'Equipped now', Icons.check_circle_outline),
          if (asList(a['gearPresets']).isNotEmpty) ('presets', 'Presets', Icons.bookmarks_outlined),
          if (asList(a['loadouts']).isNotEmpty) ('saved', 'Saved loadouts', Icons.view_quilt_outlined),
        ]));
        if (sub == 'now') out.add(_guns(s, asList(gs['guns']).map(asMap).toList()));
        if (sub == 'presets') {
          for (final p in asList(a['gearPresets']).map(asMap)) {
            final l = [for (final e in asMap(p['guns']).entries) {'weapon': asMap(e.value)['weapon'] ?? e.key, ...asMap(e.value)}];
            out.add(_block(p['name'] == null ? 'Preset' : '${p['name']}', '${l.length} weapons', _guns(s, l, grouped: false), icon: Icons.bookmarks_outlined, color: _blue));
          }
        }
        if (sub == 'saved') {
          for (final l in asList(a['loadouts']).map(asMap)) {
            final ids = [for (final v in asMap(l['slots'] ?? l['items']).values) ...(v is List ? v : [v])].whereType<String>().toList();
            out.add(_block('${l['name'] ?? 'Loadout'}', '${ids.length} items', _grid(s, ids), icon: Icons.view_quilt_outlined, color: _blue));
          }
        }
      case 'lines':
        final have = {for (final x in owned) if (!x.contains(':')) x};
        final all = [for (final l in SkinLines.instance.lines(s.catalog)) (l, l.items.where((x) => have.contains(x.id)).length)];
        final started = [for (final x in all) if (x.$2 > 0) x]..sort((x, y) => (y.$2 / y.$1.items.length).compareTo(x.$2 / x.$1.items.length));
        final done = started.where((x) => x.$2 == x.$1.items.length).length;
        out.addAll([
          TileGrid([
            ProfileTile('Started', ProfileTile.number('${started.length} of ${all.length}'), icon: Icons.collections_bookmark_outlined, color: VColors.red),
            ProfileTile('Complete', ProfileTile.number('$done'), icon: Icons.verified_outlined, color: VColors.green),
          ], phone: 2, tablet: 2, wide: 2),
          const SizedBox(height: 12),
          search('Search skin lines'),
          const SizedBox(height: 12),
        ]);
        final hits = [for (final x in started) if (q.isEmpty || x.$1.name.toLowerCase().contains(q.toLowerCase())) x];
        if (hits.isEmpty) out.add(ProfileEmpty(Icons.collections_bookmark_outlined, all.isEmpty ? 'Loading skin lines' : 'No skin lines', q.isEmpty ? 'A skin line shows here once this account owns a skin of it.' : 'Nothing matches "$q".'));
        for (final x in hits.take(_lines)) {
          out.add(SkinLineCard(line: x.$1, owned: x.$2, have: have));
        }
        if (hits.length > _lines) out.add(OutlinedButton(onPressed: () => setState(() => _lines += 20), child: Text('SHOW MORE OF ${hits.length - _lines}')));
      case 'lists':
        final ratings = asMap(widget.data['ratings']);
        out.add(_subTabs([
          if (a['priority'] != null) ('priority', 'Priority', Icons.format_list_numbered),
          if (a['wishlist'] != null) ('wishlist', 'Wishlist', Icons.favorite_border),
          if (a['plans'] != null) ('plans', 'Plans', Icons.savings_outlined),
          if (a['favorites'] != null) ('favorites', 'Favorites', Icons.star_border),
          if (a['tierLists'] != null) ('tiers', 'Tier lists', Icons.leaderboard_outlined),
          if (a['customLists'] != null) ('lists', 'My lists', Icons.playlist_add_check),
          if (ratings.isNotEmpty) ('ratings', 'Ratings', Icons.star_rate_outlined),
        ]));
        num worth(List<String> l) => l.fold<num>(0, (t, x) => t + (PriceBook.instance.price(x) ?? 0));
        List<String> ids(Object? v) => [for (final x in asList(v)) '$x'];
        String many(int n, String what) => '$n $what${n == 1 ? '' : 's'}';
        switch (sub) {
          case 'priority':
            final l = ids(a['priority']);
            out.add(_block('Priority list', '${many(l.length, 'item')}, ${vpLine(worth(l))}', _grid(s, l, numbered: true, sub: _price), icon: Icons.format_list_numbered));
          case 'wishlist':
            final l = ids(a['wishlist']);
            out.add(_tools(s, l));
            out.add(_block('Wishlist', '${many(l.length, 'item')}, ${vpLine(worth(l))}', _grid(s, _apply(s, l), sub: _price), icon: Icons.favorite_border, color: const VColor(0xFFFF6FB5)));
          case 'favorites':
            final l = ids(a['favorites']);
            out.add(_tools(s, l));
            out.add(_block('Favorites', many(l.length, 'item'), _grid(s, _apply(s, l)), icon: Icons.star_border, color: VColors.gold));
          case 'plans':
            for (final p in asList(a['plans']).map(asMap)) {
              final l = ids(p['items'] ?? p['ids']);
              out.add(_block('${p['name'] ?? 'Plan'}', '${many(l.length, 'item')}, ${vpLine(worth(l))}', _grid(s, l, numbered: true, sub: _price), icon: Icons.savings_outlined, color: VColors.green));
            }
          case 'tiers':
            for (final t in asList(a['tierLists']).map(asMap)) {
              out.add(_block('${t['name'] ?? 'Tier list'}', '', Column(children: [
                for (final r in asList(t['tiers']).map(asMap))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: VColors.panel,
                      shape: cutShape(cut: 9, side: const BorderSide(color: VColors.line)),
                      clipBehavior: Clip.antiAlias,
                      child: IntrinsicHeight(
                        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Container(width: 54, constraints: const BoxConstraints(minHeight: 62), alignment: Alignment.center, color: _hex('${r['color'] ?? ''}') ?? VColors.red, child: FittedBox(child: Padding(padding: const EdgeInsets.all(6), child: Text('${r['label'] ?? r['name'] ?? ''}', style: VText.d(22, weight: FontWeight.w900, color: Colors.black))))),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Wrap(spacing: 8, runSpacing: 8, children: [
                                for (final id in asList(r['items']))
                                  Tooltip(message: s.catalog.item('$id').name, child: InkWell(onTap: () => openSkin(context, '$id'), child: SizedBox(width: 82, height: 46, child: webImage(s.catalog.item('$id').icon, fit: BoxFit.contain)))),
                              ]),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
              ]), icon: Icons.leaderboard_outlined, color: VColors.amber));
            }
          case 'lists':
            for (final l in asList(a['customLists']).map(asMap)) {
              final x = ids(l['items'] ?? l['ids']);
              out.add(_block('${l['name'] ?? 'List'}', many(x.length, 'item'), _grid(s, x), icon: Icons.playlist_add_check, color: _teal));
            }
          case 'ratings':
            final r = ratings.entries.toList()..sort((x, y) => ((y.value as num?) ?? 0).compareTo((x.value as num?) ?? 0));
            out.add(_block('Ratings', many(r.length, 'rating'), _grid(s, [for (final e in r) e.key], sub: (id) => '${'★' * ((ratings[id] as num?) ?? 0).round()} ${ratings[id]}'), icon: Icons.star_rate_outlined, color: VColors.gold));
        }
      case 'purchases':
        var ps = asList(a['purchases']).map(asMap).toList();
        // Their real names and pictures need their kinds loaded.
        for (final k in {for (final p in ps) s.catalog.item('${p['itemId']}').kind}) {
          if (k.isNotEmpty && k != 'battlepass') s.catalog.ensure(k);
        }
        if (!PassBook.instance.loaded && ps.any((p) => '${p['itemId']}'.startsWith('battlepass:'))) loadPasses(s);
        String nameOf(Map p) => purchaseName(s, p);
        num sum(String cur) => ps.where((p) => (p['currency'] == 'kc') == (cur == 'kc')).fold<num>(0, (t, p) => t + ((p['price'] as num?) ?? 0));
        out.addAll([
          TileGrid([
            ProfileTile('Purchases', ProfileTile.number(fmt(ps.length)), icon: Icons.receipt_long_outlined, color: _blue),
            ProfileTile('VP spent', ProfileTile.number(fmt(sum('vp').round())), image: kVpIcon, color: VColors.red),
            if (sum('kc') > 0) ProfileTile('Credits spent', ProfileTile.number(fmt(sum('kc').round())), image: kKcIcon, color: VColors.gold),
          ], phone: 2, tablet: 3, wide: 3),
          const SizedBox(height: 12),
          search('Search purchases'),
          const SizedBox(height: 9),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final o in const [('date', 'Newest', Icons.schedule), ('price', 'Most expensive', Icons.trending_up), ('name', 'A to Z', Icons.sort_by_alpha)])
                Padding(padding: const EdgeInsets.only(right: 8), child: DeckPill(icon: o.$3, label: o.$2, on: (sort == 'price' || sort == 'name' ? sort : 'date') == o.$1, onTap: () => setState(() => sort = o.$1))),
            ]),
          ),
          const SizedBox(height: 12),
        ]);
        if (q.isNotEmpty) ps = ps.where((p) => nameOf(p).toLowerCase().contains(q.toLowerCase())).toList();
        switch (sort) {
          case 'price':
            ps.sort((x, y) => ((y['price'] as num?) ?? 0).compareTo((x['price'] as num?) ?? 0));
          case 'name':
            ps.sort((x, y) => nameOf(x).compareTo(nameOf(y)));
          default:
            ps.sort((x, y) => '${y['date']}'.compareTo('${x['date']}'));
        }
        if (ps.isEmpty) {
          out.add(const ProfileEmpty(Icons.receipt_long_outlined, 'No purchases', 'Nothing matches, or nothing was bought yet.'));
        } else {
          out.add(ProfileRows([
            for (final p in ps.take(_lines * 2))
              _purchase(s, p),
          ]));
          if (ps.length > _lines * 2) out.add(Padding(padding: const EdgeInsets.only(top: 10), child: OutlinedButton(onPressed: () => setState(() => _lines += 20), child: Text('SHOW MORE OF ${ps.length - _lines * 2}'))));
        }
      case 'overview':
        out.addAll(_numbers);
        final combat = asMap(stats['combat']);
        // Without saved matches the tab is last and says why it's empty.
        final played = asList(stats['matches']).isNotEmpty, mt = ('matches', 'Matches', Icons.sports_esports_outlined);
        final subs = [
          if (played) mt,
          if (asList(stats['rrHistory']).isNotEmpty || asList(stats['acts']).isNotEmpty) ('ranked', 'Ranked', Icons.military_tech_outlined),
          if (asList(combat['agents']).isNotEmpty || asList(combat['maps']).isNotEmpty || stats['premier'] != null) ('agents', 'Agents and maps', Icons.groups_2_outlined),
          if (a['passes'] != null || asList(a['missions']).isNotEmpty) ('progress', 'Progress', Icons.trending_up),
          if (!played && acc.length == 36 && a['noMatches'] != true) mt,
        ];
        out.add(_subTabs(subs));
        switch (sub) {
          case 'ranked':
            final h = asList(stats['rrHistory']).map(asMap).toList();
            if (h.isNotEmpty) {
              final net = h.fold<num>(0, (t, x) => t + ((x['earned'] as num?) ?? 0));
              out.add(_block('Rank rating', '${net >= 0 ? '+' : ''}$net RR over the last ${h.length} ranked matches', SizedBox(
                height: 116,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: h.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final x = h[i], e = (x['earned'] as num?) ?? 0, c = e >= 0 ? VColors.green : VColors.red;
                    return Container(
                      width: 92,
                      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                      decoration: ShapeDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.26), VColors.panel]), shape: cutShape(cut: 9, side: BorderSide(color: c.withValues(alpha: 0.5)))),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        SizedBox(width: 34, height: 34, child: '${x['icon'] ?? ''}'.isEmpty ? const Icon(Icons.help_outline, color: VColors.muted) : webImage('${x['icon']}')),
                        Text('${e >= 0 ? '+' : ''}$e', style: VText.d(22, weight: FontWeight.w900, color: c)),
                        Text('${x['map'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)),
                      ]),
                    );
                  },
                ),
              ), icon: Icons.show_chart, color: VColors.green));
            }
            final acts = asList(stats['acts']).map(asMap).toList();
            if (acts.isNotEmpty) {
              out.add(_block('Acts', 'Rank, wins and losses in every act', ProfileRows([
                for (final x in acts)
                  Builder(builder: (_) {
                    final n = (x['games'] as num?) ?? 0, w = (x['wins'] as num?) ?? 0;
                    return _statRow('${x['icon'] ?? ''}', '${x['tierName'] ?? 'Unranked'}', '${x['name']}${x['peakName'] != null && x['peakName'] != x['tierName'] ? ', peak ${x['peakName']}' : ''}', '$w W  ${n - w} L', n == 0 ? null : w / n);
                  }),
              ]), icon: Icons.military_tech_outlined, color: VColors.gold));
            }
          case 'matches':
            final l = asList(stats['matches']).map(asMap).toList();
            if (l.isEmpty) out.add(const ProfileEmpty(Icons.sports_esports_outlined, 'No matches saved', 'They show here after this account played and was opened in VALOWISH.'));
            if (l.isNotEmpty) {
              final id = '${a['riotId'] ?? ''}';
              out.add(_block('Latest matches', '${l.where((m) => m['won'] == true).length} won, ${l.where((m) => m['won'] == false).length} lost', Column(children: [
                for (final m in l) Padding(padding: const EdgeInsets.only(bottom: 8), child: MatchTile(m, onTap: s.riot.active == null || acc.length != 36 ? null : () => openLatestMatches(context, acc, id, saved: () {}))),
              ]), icon: Icons.sports_esports_outlined));
            }
          case 'agents':
            for (final k in const [('agents', 'Agents', Icons.groups_2_outlined, VColors.violet), ('maps', 'Maps', Icons.map_outlined, _teal)]) {
              final l = asList(combat[k.$1]).map(asMap).toList();
              if (l.isEmpty) continue;
              out.add(_block(k.$2, combat['matches'] == 1 ? 'From the last match' : 'Most played in the last ${combat['matches']} matches', ProfileRows([
                for (final x in l) _statRow('${x['icon'] ?? ''}', '${x['name']}', '${x['games']} match${x['games'] == 1 ? '' : 'es'}, ${x['kd']} K/D', '${x['winrate']}%', ((x['winrate'] as num?) ?? 0) / 100, blank: k.$1 == 'maps' ? Icons.map_outlined : Icons.person_outline),
              ]), icon: k.$3, color: k.$4));
            }
            final p = asMap(stats['premier']);
            if (p.isNotEmpty) {
              out.add(_block('Premier', '${p['name'] ?? ''}${'${p['tag'] ?? ''}'.isEmpty ? '' : ' #${p['tag']}'}', TileGrid([
                ProfileTile('Division', ProfileTile.number('${p['division'] ?? ''}'.isEmpty ? 'None' : '${p['division']}'), icon: Icons.shield_outlined, color: VColors.gold),
                ProfileTile('Points', ProfileTile.number('${p['points'] ?? 0}'), icon: Icons.bolt, color: VColors.amber),
                ProfileTile('Record', ProfileTile.number('${p['wins'] ?? 0} W  ${((p['games'] as num?) ?? 0) - ((p['wins'] as num?) ?? 0)} L'), icon: Icons.emoji_events_outlined, color: VColors.green),
              ], phone: 3, tablet: 3, wide: 3), icon: Icons.emoji_events_outlined, color: VColors.gold));
            }
          case 'progress':
            for (final p in asList(a['passes']).map(asMap)) {
              final lv = (p['level'] as num? ?? 0), max = (p['levels'] as num? ?? 0);
              out.add(_block('${p['name'] ?? 'Battle Pass'}', 'Level $lv${max > 0 ? ' of $max' : ''}', ProgressLine(max == 0 ? 0 : lv / max, height: 11), icon: Icons.military_tech_outlined, color: VColors.violet));
            }
            final ms = asList(a['missions']).map(asMap).toList();
            if (ms.isNotEmpty) {
              out.add(_block('Missions', '${ms.where((m) => m['done'] == true).length} of ${ms.length} done', ProfileRows([
                for (final m in ms)
                  Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text('${m['title']}', style: VText.b(14, weight: FontWeight.w700))),
                      const SizedBox(width: 8),
                      Text(m['done'] == true ? 'Done' : '${m['progress']} of ${m['target']}', style: VText.b(13, weight: FontWeight.w700, color: m['done'] == true ? VColors.green : VColors.muted)),
                    ]),
                    const SizedBox(height: 7),
                    ProgressLine(m['done'] == true ? 1 : (m['target'] as num? ?? 0) == 0 ? 0 : (m['progress'] as num? ?? 0) / (m['target'] as num), color: m['done'] == true ? VColors.green : VColors.red),
                  ]),
              ]), icon: Icons.flag_outlined, color: VColors.amber));
            }
        }
        if (subs.isEmpty) out.add(const ProfileEmpty(Icons.query_stats, 'No stats yet', 'Rank, matches and agents show here after this account was opened in VALOWISH. Its other tabs may have more.'));
      case 'bundles':
        final all = _bundles(s, a, owned);
        out.add(_subTabs([('some', 'Started', Icons.hourglass_bottom), ('complete', 'Complete', Icons.verified_outlined), ('bought', 'Bought', Icons.shopping_bag_outlined)].where((x) => all.any((b) => _bundleIn(b, x.$1))).toList()));
        out.addAll([search('Search bundles'), const SizedBox(height: 14)]);
        final l = all.where((b) => _bundleIn(b, sub) && (q.isEmpty || b.$1.name.toLowerCase().contains(q.toLowerCase()))).toList();
        out.add(_block('Bundles', '${l.length} bundle${l.length == 1 ? '' : 's'}', LayoutBuilder(builder: (context, c) {
          final per = c.maxWidth >= 1000 ? 3 : c.maxWidth >= 640 ? 2 : 1;
          final w = (c.maxWidth - (per - 1) * 9) / per - 0.01;
          return Wrap(spacing: 9, runSpacing: 9, children: [
            for (final b in l.take(_lines * 2))
              SizedBox(
                width: w,
                child: Material(
                  color: const Color(0xFF10161D),
                  shape: cutShape(cut: 12, side: BorderSide(color: b.$2 == b.$3 && b.$3 > 0 ? VColors.green : VColors.lineHi)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => openBundle(context, b.$1.id),
                    child: SizedBox(
                      height: 104,
                      child: Stack(fit: StackFit.expand, children: [
                        if (b.$1.icon.isNotEmpty) webImage(b.$1.hero.isNotEmpty ? b.$1.hero : b.$1.icon, fit: BoxFit.cover),
                        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x1A000000), Color(0xEB0A0F15)]))),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                              Expanded(child: Text(b.$1.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(21, weight: FontWeight.w900, color: Colors.white))),
                              Text([if (b.$3 > 0) '${b.$2} of ${b.$3} skins', if (b.$4) 'bought'].join(', '), style: VText.b(12.5, weight: FontWeight.w700, color: Colors.white70)),
                            ]),
                            if (b.$3 > 0) ...[const SizedBox(height: 7), ProgressLine(b.$2 / b.$3, height: 6, color: b.$2 == b.$3 ? VColors.green : VColors.red)],
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ]);
        }), icon: Icons.inventory_2_outlined, color: _blue));
        if (l.length > _lines * 2) out.add(OutlinedButton(onPressed: () => setState(() => _lines += 20), child: Text('SHOW MORE OF ${l.length - _lines * 2}')));
      default:
        final k = _kinds.firstWhere((k) => k.$1 == tab);
        final all = owned.where((id) => k.$3.contains(kindOf(id)) && !s.catalog.item(id).isDefault).toList();
        out.add(_tools(s, all, editions: k.$1 == 'skins'));
        final l = _apply(s, all);
        out.add(_block(k.$2, l.length == all.length ? '${fmt(all.length)} owned' : '${fmt(l.length)} of ${fmt(all.length)}', KeyedSubtree(key: ValueKey('$q $sort $editions $weapons'), child: _grid(s, l, tall: k.$1 == 'cards', sub: k.$1 == 'skins' ? _price : null)), icon: k.$4));
    }
    return out;
  }

  /// One purchase: what it is, where it came from and what it cost.
  Widget _purchase(AppScope s, Map p) {
    final id = '${p['itemId']}', it = s.catalog.item(id), bp = id.startsWith('battlepass:');
    final st = kPurchaseStores.firstWhere((k) => k.$1 == purchaseStoreOf(p, it), orElse: () => kPurchaseStores.last);
    final c = bp ? const VColor(0xFF6FD27C) : itemColor(it);
    final kind = bp ? ('${p['name'] ?? ''}'.toLowerCase().contains('event') ? 'Event Pass' : 'Battle Pass') : it.kind == 'skins' && it.weapon.isNotEmpty ? it.weapon : kKindNames[it.kind] ?? '';
    final price = p['price'] as num?;
    final at = DateTime.tryParse('${p['date'] ?? ''}')?.toLocal();
    final store = st.$1 == 'other' ? '' : st.$2[0] + st.$2.substring(1).toLowerCase();
    return InkWell(
      onTap: !bp && it.known ? () => openSkin(context, it.id) : null,
      child: Row(children: [
        Container(
          width: 108,
          height: it.kind == 'playercards' ? 96 : 62,
          padding: EdgeInsets.all(it.kind == 'playercards' ? 2 : 5),
          decoration: ShapeDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.34), VColors.panel2]), shape: cutShape(cut: 7, side: BorderSide(color: c.withValues(alpha: 0.55)))),
          clipBehavior: Clip.antiAlias,
          child: bp
              ? ListenableBuilder(
                  listenable: PassBook.instance,
                  builder: (context, _) {
                    final art = passArtOf(s, id);
                    return Stack(children: [
                      Positioned.fill(child: art.isEmpty ? Center(child: Icon(Icons.military_tech, size: 34, color: c)) : webImage(art, fit: BoxFit.contain)),
                      if (art.isNotEmpty) Positioned(right: 0, bottom: 0, child: Icon(Icons.military_tech, size: 17, color: c)),
                    ]);
                  },
                )
              : ItemArt(it),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(purchaseName(s, p), maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(children: [
                if (kind.isNotEmpty) TextSpan(text: '$kind  ', style: VText.b(12.5, weight: FontWeight.w700, color: c)),
                if (store.isNotEmpty && store.toLowerCase() != kind.toLowerCase()) TextSpan(text: store, style: VText.b(12.5, weight: FontWeight.w700, color: st.$4)),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (at != null) Text('${at.day} ${kMonthShort[at.month - 1]} ${at.year}', style: VText.b(12.5, color: VColors.muted)),
          ]),
        ),
        // Without a saved price there is nothing to say (passes, gifts, titles).
        if (price != null && price > 0) ...[const SizedBox(width: 8), Text('${fmt(price)} ${p['currency'] == 'kc' ? 'KC' : 'VP'}', style: VText.d(18, weight: FontWeight.w900, color: VColors.gold))],
      ]),
    );
  }

  String _left(Map st) {
    final left = DateTime.tryParse('${st['dailyEnds'] ?? ''}')?.difference(DateTime.now());
    if (left != null && !left.isNegative) return 'New skins in ${left.inHours} h ${left.inMinutes % 60} min';
    return '${st['day'] ?? ''}'.isEmpty ? 'The last store saved' : 'The last store saved, ${st['day']}';
  }

  /// An icon, a name, a number and how good it is.
  Widget _statRow(String icon, String title, String sub, String value, double? part, {IconData blank = Icons.help_outline}) => Row(children: [
        SizedBox(width: 44, height: 44, child: icon.isEmpty ? Icon(blank, color: VColors.muted) : webImage(icon)),
        const SizedBox(width: 13),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(19, weight: FontWeight.w900))),
              const SizedBox(width: 8),
              Text(value, style: VText.d(18, weight: FontWeight.w900, color: part == null ? VColors.muted : part >= 0.5 ? VColors.green : VColors.red)),
            ]),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: VColors.muted)),
            if (part != null) Padding(padding: const EdgeInsets.only(top: 6), child: ProgressLine(part, height: 5, color: part >= 0.5 ? VColors.green : VColors.red)),
          ]),
        ),
      ]);

  /// The bundles they own skins from (from Riot's real contents), plus bundles they bought.
  /// (bundle, skins owned, skins in it, bought)
  List<(Item, int, int, bool)> _bundles(AppScope s, Map a, List<String> owned) {
    s.catalog.ensure('bundles');
    BundleBook.instance.load();
    final have = owned.toSet();
    final bought = {
      for (final p in asList(a['purchases']).map(asMap))
        if ('${p['itemId']}'.startsWith('bundles:')) '${p['itemId']}'.toLowerCase(),
    };
    final out = <(Item, int, int, bool)>[];
    for (final b in s.catalog.kind('bundles')) {
      final lines = bundleContents(s, b, own: false).lines.where((l) => l.item.kind == 'skins').toList();
      final n = lines.where((l) => have.contains(l.item.id)).length;
      final isBought = bought.contains(b.id.toLowerCase());
      if (n == 0 && !isBought) continue;
      out.add((b, n, lines.length, isBought));
    }
    out.sort((x, y) => (y.$3 == 0 ? 0 : y.$2 / y.$3).compareTo(x.$3 == 0 ? 0 : x.$2 / x.$3));
    return out;
  }

  bool _bundleIn((Item, int, int, bool) b, String sub) => switch (sub) {
        'complete' => b.$3 > 0 && b.$2 == b.$3,
        'bought' => b.$4,
        _ => b.$2 > 0,
      };

  static const _types = [
    ('Sidearms', ['Classic', 'Shorty', 'Frenzy', 'Ghost', 'Bandit', 'Sheriff']),
    ('SMGs and shotguns', ['Stinger', 'Spectre', 'Bucky', 'Judge']),
    ('Rifles', ['Bulldog', 'Guardian', 'Phantom', 'Vandal']),
    ('Snipers and machine guns', ['Marshal', 'Outlaw', 'Operator', 'Ares', 'Odin']),
    ('Melee', ['Melee']),
  ];

  /// Weapons with their skin and buddy, by type.
  Widget _guns(AppScope s, List<Map> guns, {bool grouped = true}) {
    if (guns.isEmpty) return const ProfileEmpty(Icons.gps_fixed, 'Nothing equipped', 'This loadout is empty.');
    String weapon(Map g) {
      final it = s.catalog.item('${g['skin'] ?? ''}'.toLowerCase());
      if (it.weapon.isNotEmpty) return it.weapon;
      final w = '${g['weapon'] ?? ''}';
      return s.catalog.weaponList.where((x) => x.id.toLowerCase() == w.toLowerCase()).firstOrNull?.name ?? (w.length > 20 ? 'Weapon' : w);
    }

    Widget one(Map g) {
      final it = s.catalog.item('${g['skin'] ?? ''}'.toLowerCase());
      final ci = it.chromas.indexWhere((c) => c.id.toLowerCase() == '${g['chroma'] ?? ''}'.toLowerCase());
      final art = ci > 0 && it.chromas[ci].render.isNotEmpty ? it.chromas[ci].render : it.icon;
      final b = '${g['buddy'] ?? ''}'.isEmpty ? null : s.catalog.item('${g['buddy']}'.contains(':') ? '${g['buddy']}' : 'buddies:${g['buddy']}');
      final c = itemColor(it);
      return Material(
        color: Colors.transparent,
        shape: cutShape(cut: 11, side: BorderSide(color: c.withValues(alpha: 0.6))),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.28), VColors.panel2])),
          child: InkWell(
            onTap: it.known ? () => openSkin(context, it.id) : null,
            child: Stack(fit: StackFit.expand, children: [
              Padding(
                padding: const EdgeInsets.all(11),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Center(child: art.isEmpty ? const Icon(Icons.gps_fixed, color: VColors.muted) : webImage(art, fit: BoxFit.contain))),
                  const SizedBox(height: 6),
                  Text(it.known && !it.isDefault ? it.name : 'Standard ${weapon(g)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                  Text('${weapon(g)}${ci > 0 ? ', variant ${ci + 1}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700, color: VColors.muted)),
                ]),
              ),
              if (b != null && b.icon.isNotEmpty) Positioned(right: 7, top: 7, child: Tooltip(message: b.name, child: SizedBox(width: 34, height: 34, child: webImage(b.icon)))),
            ]),
          ),
        ),
      );
    }

    Widget grid(List<Map> l) => ItemGrid(l.length, (i) => one(l[i]));
    if (!grouped) return grid(guns);
    final left = [...guns], parts = <Widget>[];
    for (final t in _types) {
      final l = [for (final w in t.$2) ...left.where((g) => weapon(g).toLowerCase() == w.toLowerCase())];
      if (l.isEmpty) continue;
      left.removeWhere(l.contains);
      parts.add(_block(t.$1, '${l.length} weapon${l.length == 1 ? '' : 's'}', grid(l), icon: t.$1 == 'Melee' ? Icons.colorize : Icons.gps_fixed, color: t.$1 == 'Rifles' ? VColors.red : t.$1 == 'Melee' ? VColors.gold : _blue));
    }
    if (left.isNotEmpty) parts.add(_block('Other', '', grid(left), icon: Icons.gps_fixed, color: _blue));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: parts);
  }

  Widget _calendar(AppScope s, List<Map> cal) {
    if (cal.isEmpty) return const ProfileEmpty(Icons.calendar_month, 'No days saved', 'Every day this account\'s store was seen shows here.');
    final byDay = {for (final d in cal) '${d['day']}'.substring(0, 10): d};
    final months = {for (final d in cal) '${d['day']}'.substring(0, 7)}.toList()..sort((a, b) => b.compareTo(a));
    final m = calMonth != null && months.contains(calMonth) ? calMonth! : months.first;
    final y = int.parse(m.substring(0, 4)), mo = int.parse(m.substring(5, 7));
    final first = DateTime.utc(y, mo, 1), days = DateTime.utc(y, mo + 1, 0).day, lead = (first.weekday + 6) % 7;
    final mi = months.indexOf(m);
    // The newest day of the month is open until you pick one.
    final newest = (byDay.keys.where((k) => k.startsWith(m)).toList()..sort()).last;
    final day = calDay != null && calDay!.startsWith(m) && byDay.containsKey(calDay) ? calDay! : newest;
    final sel = byDay[day]!;
    const names = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 700;
      final grid = Panel(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconButton(tooltip: 'Month before', onPressed: mi + 1 < months.length ? () => setState(() => calMonth = months[mi + 1]) : null, icon: const Icon(Icons.chevron_left)),
            Expanded(child: Center(child: Text('${names[mo - 1]} $y', style: VText.d(21, weight: FontWeight.w900)))),
            IconButton(tooltip: 'Month after', onPressed: mi > 0 ? () => setState(() => calMonth = months[mi - 1]) : null, icon: const Icon(Icons.chevron_right)),
          ]),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 5,
            crossAxisSpacing: 5,
            childAspectRatio: wide ? 1.15 : 0.82,
            children: [
              for (final d in const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su']) Center(child: Text(d, style: VText.b(12, weight: FontWeight.w700, color: VColors.muted))),
              for (var i = 0; i < lead; i++) const SizedBox(),
              for (var n = 1; n <= days; n++)
                Builder(builder: (context) {
                  final key = '$m-${n.toString().padLeft(2, '0')}';
                  final o = byDay[key], on = day == key;
                  return Material(
                    color: o == null ? Colors.transparent : on ? VColors.red.withValues(alpha: 0.28) : VColors.panel2,
                    shape: cutShape(cut: 6, side: BorderSide(color: on ? VColors.red : o == null ? VColors.line.withValues(alpha: 0.5) : VColors.lineHi)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: o == null ? null : () => setState(() => calDay = key),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(child: Text('$n', style: VText.b(12, weight: FontWeight.w800, color: o == null ? VColors.dim : VColors.text))),
                            if (o != null && asList(o['night']).isNotEmpty) const Icon(Icons.nightlight_round, size: 11, color: VColors.violet),
                          ]),
                          if (o != null)
                            Expanded(
                              child: GridView.count(crossAxisCount: 2, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero, childAspectRatio: 1.35, children: [for (final id in asList(o['daily']).take(4)) webImage(s.catalog.item('$id').icon)]),
                            ),
                        ]),
                      ),
                    ),
                  );
                }),
            ],
          ),
        ]),
      );
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(alignment: Alignment.centerLeft, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820), child: grid)),
        const SizedBox(height: 18),
        _block('${int.parse(day.substring(8, 10))} ${names[int.parse(day.substring(5, 7)) - 1]}', 'That day\'s store', _grid(s, asList(sel['daily']), big: true, sub: _price), icon: Icons.storefront_outlined),
        if (asList(sel['night']).isNotEmpty) _block('Night Market', 'That day', _grid(s, asList(sel['night'])), icon: Icons.nightlight_round, color: VColors.violet),
      ]);
    });
  }

  Color? _hex(String h) {
    final v = int.tryParse(h.replaceFirst('#', ''), radix: 16);
    return v == null ? null : Color(0xFF000000 | v);
  }
}

/// An account's Riot page on its matches. Without a Riot account of your own (or
/// on the website without your phone), Riot can't be asked: [saved] shows the
/// ones on the profile.
void openLatestMatches(BuildContext context, String puuid, String riotId, {required VoidCallback saved}) {
  if (AppScope.of(context).riot.active == null) return saved();
  final i = riotId.lastIndexOf('#');
  openPlayerProfile(context, puuid: puuid, name: i < 0 ? riotId : riotId.substring(0, i), tag: i < 0 ? '' : riotId.substring(i + 1));
}
