// Someone's VALOWISH page inside the app (8.0), the same page as the website's
// /gamer/<username> link: banner and card, rank and peak, stats grid, RR history,
// acts, agents, matches, stores with a month calendar, the current loadout by weapon,
// one tab per item kind with search, sorters and edition filters, and Lists with
// sub tabs (priority list numbered). Only what its owner chose to share.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/account_progress.dart' show unpackExtras;
import '../data/bundle_book.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../data/pass_book.dart' show PassBook;
import '../data/prices.dart';
import '../data/store_prefs.dart';
import '../engine/engine.dart' show fmt;
import 'bundle_page.dart' show bundleContents, openBundle;
import 'badge_sheet.dart' show showBadges;
import 'card_deck.dart' show DeckTitle;
import 'battlepass_screen.dart' show passReward, PassReward;
import 'cosmetics.dart' show itemColor, kKindNames;
import 'item_tools.dart';
import 'loadout_tools.dart' show presetToLoadout;
import 'my_gear_screen.dart' show GearBoard, gearToVirtual, loadoutToVirtual;
import 'net_image.dart';
import 'premium_tabs.dart';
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
  String acc = '', tab = 'overview', sub = '', q = '', sort = 'date', rated = '';

  /// 42.0: what is searched, sorted and filtered, for every list of items.
  final ItemQuery f = ItemQuery();

  /// The priority list weapon by weapon, and the weapon that is open ('' all).
  bool _byGun = false;
  String _gun = '';

  /// Which preset or loadout is open.
  int _set = 0;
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
    for (final k in const ['skins', 'playercards', 'sprays', 'buddies', 'flex', 'playertitles', 'bundles', 'agents']) {
      s.catalog.ensure(k);
    }
    return Live(builder: (context, s) {
      final d = widget.data;
      final accs = asMap(d['accounts']);
      final keys = _keys;
      final a = asMap(accs[acc]);
      // 42.0: with the accessories the account owns.
      final owned = {for (final x in asList(a['owned'])) '$x', ..._extras(s, a)}.toList();
      String kindOf(String id) => id.contains(':') ? id.split(':').first : 'skins';
      final marks = asMap(a['checkpoints']);
      final tabs = <(String, String, IconData)>[
        ('overview', 'Home', Icons.home_outlined),
        if (asList(a['passes']).isNotEmpty || asList(a['missions']).isNotEmpty || marks['m'] != null) ('progress', 'Battle pass', Icons.military_tech_outlined),
        if (a['store'] is Map && (asMap(a['store']).keys.any((k) => ['daily', 'night', 'accessories', 'bundles'].contains(k))) || a['calendar'] != null) ('store', 'Store', Icons.storefront_outlined),
        if (asList(asMap(a['gearSnapshot'])['guns']).isNotEmpty || asList(a['gearPresets']).isNotEmpty || asList(a['loadouts']).isNotEmpty) ('loadout', 'Loadout', Icons.view_quilt_outlined),
        if (owned.isNotEmpty || _bundles(s, a, owned).isNotEmpty) ('collection', 'Collection', Icons.collections_bookmark_outlined),
        if (asList(a['mastery']).isNotEmpty) ('mastery', 'Agents', Icons.groups_2_outlined),
        if (asList(a['priority']).isNotEmpty) ('priority', 'Priority', Icons.format_list_numbered),
        if (asMap(d['ratings']).isNotEmpty) ('ratings', 'Ratings', Icons.star_outline),
        if (['wishlist', 'plans', 'favorites', 'tierLists', 'customLists'].any((k) => asList(a[k]).isNotEmpty)) ('lists', 'Lists', Icons.playlist_add_check),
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
    sort = 'date';
    rated = '';
    _set = 0;
    f.reset(v == 'priority' ? 'list' : v == 'ratings' ? 'stars' : 'edition');
  }

  String? _exOf;
  int _exN = -1;
  Set<String> _ex = const {};

  /// Its accessories, found again only when the account or the catalog changes.
  Set<String> _extras(AppScope s, Map a) {
    final x = asMap(a['extras']);
    if (x.isEmpty) return const {};
    final n = [for (final k in const ['sprays', 'playercards', 'buddies', 'flex', 'playertitles', 'agents']) s.catalog.kind(k).length].fold(0, (t, v) => t + v);
    if (_exOf != '$x' || _exN != n) {
      _exOf = '$x';
      _exN = n;
      _ex = unpackExtras(s.catalog, x);
    }
    return _ex;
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
    // 42.1: every Riot account has the same parts, except what is hidden.
    final riot = acc.length == 36, hides = {for (final x in asList(a['hides'])) '$x'};
    ProfileTile tile(String l, String v, IconData? icon, Color c, {String image = '', String sub = '', VoidCallback? onTap}) => ProfileTile(l, ProfileTile.number(v, size: 21), icon: icon, image: image, color: c, sub: sub, small: true, onTap: onTap);
    _numbers = [
      TileGrid([
        if (w['vp'] != null) tile('VP', fmt(w['vp'] ?? 0), null, VColors.red, image: kVpIcon),
        if (w['rad'] != null) tile('Radianite', fmt(w['rad'] ?? 0), null, _teal, image: kRadIcon),
        if (w['kc'] != null) tile('Credits', fmt(w['kc'] ?? 0), null, VColors.gold, image: kKcIcon),
        if (skins > 0) tile('Skins', fmt(skins), Icons.gps_fixed, VColors.red, onTap: () => setState(() => _tab('collection'))),
        if (a['value'] == true && skins > 0) tile('Collection', '${fmt(vp)} VP', Icons.diamond_outlined, _blue),
        if (asList(a['favorites']).isNotEmpty) tile('Favorites', fmt(asList(a['favorites']).length), Icons.star_border, VColors.gold, onTap: () => setState(() {
              _tab('lists');
              sub = 'favorites';
            })),
        if (c.isEmpty && riot && !hides.contains('combat')) ...[
          tile('K/D', '-', Icons.my_location, VColors.green),
          tile('KDA', '-', Icons.handshake_outlined, VColors.green),
          tile('Headshots', '-', Icons.adjust, VColors.violet),
          tile('Win rate', '-', Icons.emoji_events_outlined, VColors.amber),
          tile(wide ? 'Combat score' : 'ACS', '-', Icons.bolt, VColors.amber),
          tile(wide ? 'Damage / round' : 'ADR', '-', Icons.local_fire_department_outlined, VColors.red),
        ],
        if (c.isNotEmpty) ...[
          tile('K/D', '${c['kd']}', Icons.my_location, VColors.green),
          tile('KDA', '${c['kda']}', Icons.handshake_outlined, VColors.green),
          tile('Headshots', '${c['hs']}%', Icons.adjust, VColors.violet),
          tile('Win rate', '${c['winrate']}%', Icons.emoji_events_outlined, VColors.amber),
          tile(wide ? 'Combat score' : 'ACS', '${c['acs']}', Icons.bolt, VColors.amber),
          tile(wide ? 'Damage / round' : 'ADR', '${c['adr'] ?? '-'}', Icons.local_fire_department_outlined, VColors.red),
        ],
      ], phone: 3, tablet: 4, wide: 6),
      if (c.isEmpty && riot && !hides.contains('combat')) Padding(padding: const EdgeInsets.only(top: 7), child: Text(asMap(a['stats'])['noGames'] == true ? 'No matches lately' : 'These fill in once this account\'s matches are read', style: VText.b(12, color: VColors.muted))),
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
                  label: Text(wide ? 'Latest matches' : 'Matches'),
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

  Widget _subTabs(List<(String, String, IconData)> subs, {Map<String, int> counts = const {}, Color color = VColors.red}) {
    if (subs.isEmpty) return const SizedBox();
    if (!subs.any((x) => x.$1 == sub)) sub = subs.first.$1;
    if (subs.length < 2) return const SizedBox();
    return Padding(
      key: _subsKey,
      padding: const EdgeInsets.only(bottom: 16),
      child: PremiumTabs(
        [for (final t in subs) PTab(t.$1, t.$2, t.$3, count: counts[t.$1] ?? 0)],
        value: sub,
        sub: true,
        counts: true,
        color: color,
        onChanged: (v) => setState(() {
          sub = v;
          q = '';
          _lines = 20;
          _set = 0;
          f.reset();
        }),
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

  /// Search, sorter and filters for a list, then what fits.
  List<Widget> _browse(AppScope s, String title, IconData icon, Color color, List<String> ids,
      {String note = '', String hint = 'Search by name, weapon or edition', List<String> sorts = const ['edition', 'price', 'cheap', 'weapon', 'name', 'za'], num Function(String)? rate, String Function(String)? line, Widget Function(String)? mark, bool tall = false, bool numbered = false, bool tools = true}) {
    final own = widget.data['username'] != null && widget.data['username'] == s.cloud.username;
    final l = tools ? f.apply(s, ids, rate: rate) : ids;
    // A place in the list stays with its item, however it's sorted.
    final place = numbered ? {for (final (i, x) in ids.indexed) x: i + 1} : const <String, int>{};
    return [
      if (tools && ids.length > 3) ItemTools(ids: ids, query: f, shown: l.length, onChanged: () => setState(() {}), sorts: sorts, rate: rate, compare: !own, hint: hint, color: color),
      _block(title, '${l.length == ids.length ? '${fmt(ids.length)} item${ids.length == 1 ? '' : 's'}' : '${fmt(l.length)} of ${fmt(ids.length)}'}${note.isEmpty ? '' : ', $note'}',
          l.isEmpty
              ? ProfileEmpty(Icons.search_off, ids.isEmpty ? 'Nothing here' : 'Nothing fits', ids.isEmpty ? 'There is nothing in this list yet.' : 'Try other words, or clear the filters.')
              : ItemGrid(key: ValueKey(f.key), l.length, (i) {
                  final t = line?.call(l[i]) ?? '';
                  return ItemCard(l[i], line: t.isEmpty ? null : t, number: place[l[i]], tall: tall, mark: mark?.call(l[i]));
                }, tall: tall),
          icon: icon, color: color),
    ];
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
        bool on(String k) => DateTime.tryParse('${st[k] ?? ''}')?.isAfter(DateTime.now()) ?? false;
        final now = on('dailyEnds');
        final subs = [
          if (st['daily'] != null) ('daily', 'Daily', Icons.storefront_outlined),
          if (asList(st['night']).isNotEmpty && (now || on('nightEnds'))) ('night', 'Night Market', Icons.nightlight_round),
          if (now && asList(st['bundles']).isNotEmpty) ('bundles', 'Bundles', Icons.inventory_2_outlined),
          if (now && asList(st['accessories']).isNotEmpty) ('acc', 'Accessories', Icons.style_outlined),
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
            out.add(_block('Daily store', _left(st), now ? offers('daily') : StoreWaiting(me: widget.data['username'] != null && widget.data['username'] == s.cloud.username), icon: Icons.storefront_outlined));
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
        final gear = asMap(a['gear']), who = '${a['riotId'] ?? ''}'.split('#').first, lv = (gear['level'] as num?)?.toInt() ?? 0;
        final game = StorePrefs.instance.get<String>('profile.gear') == 'game';
        // Each one in the shape Riot gives: name, gear, its cards.
        final sets = <(String, Map Function(), List<Map> Function())>[
          if (sub == 'now') ('Equipped now', () => gearToVirtual(s, {...gear, ...gs}), () => asList(gs['guns']).map(asMap).toList()),
          if (sub == 'presets')
            for (final p in asList(a['gearPresets']).map(asMap))
              ('${p['name'] ?? 'Preset'}', () => loadoutToVirtual(s, presetToLoadout(s, p)), () => [for (final e in asMap(p['guns']).entries) {'weapon': asMap(e.value)['weapon'] ?? e.key, ...asMap(e.value)}]),
          if (sub == 'saved')
            for (final l in asList(a['loadouts']).map(asMap))
              ('${l['name'] ?? 'Loadout'}', () => loadoutToVirtual(s, {...l, 'items': l['items'] ?? l['slots']}), () {
                final lo = loadoutToVirtual(s, {...l, 'items': l['items'] ?? l['slots']});
                return [for (final g in asList(lo['Guns']).map(asMap)) if (!s.catalog.item('${g['SkinID']}').isDefault) {'weapon': g['ID'], 'skin': g['SkinID'], 'chroma': g['ChromaID'], 'buddy': g['CharmID'] ?? ''}];
              }),
        ];
        if (_set >= sets.length) _set = 0;
        out.add(Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Wrap(spacing: 12, runSpacing: 10, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(sets.isEmpty ? 'Loadout' : sets[_set].$1, style: VText.d(25, weight: FontWeight.w900)),
            PremiumSwitch<String>(
              segments: const [
                ButtonSegment(value: 'game', icon: Icon(Icons.sports_esports_outlined), label: Text('In-game view')),
                ButtonSegment(value: 'cards', icon: Icon(Icons.grid_view), label: Text('Cards')),
              ],
              selected: {game ? 'game' : 'cards'},
              onSelectionChanged: (v) => setState(() => StorePrefs.instance.put('profile.gear', v.first)),
            ),
          ]),
        ));
        if (sets.length > 1) {
          out.add(Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final (i, x) in sets.indexed)
                  Padding(padding: const EdgeInsets.only(right: 7), child: PremiumChip(avatar: const Icon(Icons.bookmark_outline), label: Text(x.$1), selected: i == _set, onSelected: (_) => setState(() => _set = i))),
              ]),
            ),
          ));
        }
        if (sets.isNotEmpty) {
          out.add(game && s.catalog.weaponList.length > 5
              ? GearBoard(key: ValueKey('$acc $sub $_set'), lo: sets[_set].$2(), name: who, level: lv)
              : _guns(s, sets[_set].$3(), grouped: sub == 'now'));
        }
      case 'progress':
        out.addAll(_progress(s, a));
      case 'priority':
        final l = [for (final x in asList(a['priority'])) '$x'].where((x) => x.isNotEmpty).toList();
        final total = l.fold<num>(0, (t, x) => t + (PriceBook.instance.price(x) ?? 0)), vp = asMap(a['wallet'])['vp'] as num?;
        final first = l.isEmpty ? 0 : PriceBook.instance.price(l.first) ?? 0;
        out.addAll([
          if (l.isNotEmpty)
            TopPick(
              id: l.first,
              title: 'First on the list',
              line: first > 0 ? '${fmt(first)} VP' : 'No price yet',
              onTap: () => openSkin(context, l.first),
              below: vp == null || first <= 0
                  ? null
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      ProgressLine(vp / first, height: 9, color: vp >= first ? VColors.green : VColors.red),
                      const SizedBox(height: 6),
                      Text(vp >= first ? 'Enough VP for it already' : '${fmt(first - vp)} VP to go', style: VText.b(13, weight: FontWeight.w700, color: vp >= first ? VColors.green : VColors.muted)),
                    ]),
            ),
          TileGrid([
            ProfileTile('On the list', ProfileTile.number(fmt(l.length)), icon: Icons.format_list_numbered, color: VColors.red),
            ProfileTile('All of it', ProfileTile.number('${fmt(total)} VP'), image: kVpIcon, color: VColors.gold),
            if (vp != null) ProfileTile('VP now', ProfileTile.number(fmt(vp)), image: kVpIcon, color: VColors.green),
          ], phone: vp == null ? 2 : 3, tablet: 3, wide: 3),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: PremiumSwitch<bool>(
                segments: const [
                  ButtonSegment(value: false, icon: Icon(Icons.format_list_numbered), label: Text('Whole list')),
                  ButtonSegment(value: true, icon: Icon(Icons.gps_fixed), label: Text('By weapon')),
                ],
                selected: {_byGun},
                onSelectionChanged: (v) => setState(() {
                  _byGun = v.first;
                  _gun = '';
                }),
              ),
            ),
          ),
          if (_byGun) ..._guns2(s, l) else ..._browse(s, 'Priority list', Icons.format_list_numbered, VColors.red, l, numbered: true, line: _price, sorts: const ['list', 'price', 'cheap', 'edition', 'weapon', 'name']),
        ]);
      case 'mastery':
        out.addAll(_mastery(s, asList(a['mastery'])));
      case 'ratings':
        out.addAll(_ratings(s, asMap(widget.data['ratings'])));
      case 'collection':
        final bundles = _bundles(s, a, owned);
        final by = <String, List<String>>{};
        for (final id in owned) {
          final k = _kinds.where((k) => k.$3.contains(kindOf(id))).firstOrNull;
          if (k != null && k.$1 != 'bundles' && !s.catalog.item(id).isDefault) by.putIfAbsent(k.$1, () => []).add(id);
        }
        out.add(_subTabs([
          for (final k in _kinds)
            if (k.$1 == 'bundles' ? bundles.isNotEmpty : by.containsKey(k.$1)) (k.$1, k.$2, k.$4),
          if (by.containsKey('skins')) ('lines', 'Skin lines', Icons.collections_bookmark_outlined),
        ], counts: {for (final e in by.entries) e.key: e.value.length, 'bundles': bundles.length}));
        if (sub == 'lines') {
          out.addAll(_skinLines(s, owned));
        } else if (sub == 'bundles') {
          out.addAll(_bundleList(s, bundles));
        } else if (_kinds.where((k) => k.$1 == sub).firstOrNull case final k?) {
          // Yours, before the app on a phone or computer has read them once.
          if (sub == 'skins' && asMap(a['extras']).isEmpty && acc.length == 36 && widget.data['username'] == s.cloud.username) {
            out.add(const Padding(
              padding: EdgeInsets.only(bottom: 14),
              child: Muted('Your buddies, sprays, player cards, titles and flex show here after VALOWISH 42 was opened once on your phone or computer.', size: 13),
            ));
          }
          final skins = k.$1 == 'skins';
          out.addAll(_browse(s, k.$2, k.$4, switch (k.$1) { 'cards' => _blue, 'sprays' => VColors.green, 'titles' => VColors.gold, 'buddies' => VColors.amber, 'flex' => VColors.violet, _ => VColors.red }, by[k.$1] ?? const [],
              note: skins ? vpLine((by[k.$1] ?? const []).fold<num>(0, (t, x) => t + (PriceBook.instance.price(x) ?? 0))) : '',
              hint: skins ? 'Search by name, weapon or edition' : 'Search ${k.$2.toLowerCase()}',
              sorts: skins ? const ['edition', 'price', 'cheap', 'weapon', 'name', 'za'] : const ['name', 'za'],
              tall: k.$1 == 'cards',
              line: skins ? _price : null));
        }
      case 'lists':
        out.add(_subTabs([
          if (asList(a['wishlist']).isNotEmpty) ('wishlist', 'Wishlist', Icons.favorite_border),
          if (asList(a['plans']).isNotEmpty) ('plans', 'Plans', Icons.savings_outlined),
          if (asList(a['favorites']).isNotEmpty) ('favorites', 'Favorites', Icons.star_border),
          if (asList(a['tierLists']).isNotEmpty) ('tiers', 'Tier lists', Icons.leaderboard_outlined),
          if (asList(a['customLists']).isNotEmpty) ('lists', 'My lists', Icons.playlist_add_check),
        ]));
        num worth(List<String> l) => l.fold<num>(0, (t, x) => t + (PriceBook.instance.price(x) ?? 0));
        List<String> ids(Object? v) => [for (final x in asList(v)) '$x'];
        String many(int n, String what) => '$n $what${n == 1 ? '' : 's'}';
        switch (sub) {
          case 'wishlist':
            final l = ids(a['wishlist']);
            out.addAll(_browse(s, 'Wishlist', Icons.favorite_border, const VColor(0xFFFF6FB5), l, note: vpLine(worth(l)), line: _price));
          case 'favorites':
            final l = ids(a['favorites']);
            out.addAll(_browse(s, 'Favorites', Icons.star_border, VColors.gold, l));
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
                Padding(padding: const EdgeInsets.only(right: 8), child: PremiumChip(avatar: Icon(o.$3), label: Text(o.$2), selected: sort == o.$1, onSelected: (_) => setState(() => sort = o.$1))),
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
          if (ps.length > _lines * 2) out.add(Padding(padding: const EdgeInsets.only(top: 10), child: OutlinedButton(onPressed: () => setState(() => _lines += 20), child: Text('Show more (${ps.length - _lines * 2} left)'))));
        }
      case 'overview':
        out.addAll(_numbers);
        final combat = asMap(stats['combat']);
        // 42.1: the same tabs in the same order for every Riot account; only what
        // someone hides is left out.
        final hides = {for (final x in asList(a['hides'])) '$x'}, riot = acc.length == 36;
        final hasRanked = asList(stats['rrHistory']).isNotEmpty || asList(stats['acts']).isNotEmpty;
        final hasAgents = asList(combat['agents']).isNotEmpty || asList(combat['maps']).isNotEmpty;
        final subs = [
          if (asList(stats['matches']).isNotEmpty || riot && a['noMatches'] != true) ('matches', 'Matches', Icons.sports_esports_outlined),
          if (hasRanked || riot && !(hides.contains('rank') && hides.contains('ranked'))) ('ranked', 'Ranked', Icons.military_tech_outlined),
          if (hasAgents || stats['premier'] != null || riot && !hides.contains('combat')) ('agents', 'Agents and maps', Icons.groups_2_outlined),
        ];
        out.add(_subTabs(subs));
        switch (sub) {
          case 'ranked':
            if (!hasRanked) out.add(ProfileEmpty(Icons.military_tech_outlined, stats['rank'] is Map ? 'No ranked matches' : 'Not read yet', stats['rank'] is Map ? 'Acts and rank rating show here after a ranked match.' : 'The rank shows here once Riot answers for this account.'));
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
            if (!hasAgents) out.add(ProfileEmpty(Icons.groups_2_outlined, stats['noGames'] == true ? 'No matches lately' : 'Not read yet', stats['noGames'] == true ? 'Agents and maps show here after the next match.' : 'Agents and maps show here once this account\'s matches are read.'));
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
        }
        if (subs.isEmpty) out.add(const ProfileEmpty(Icons.query_stats, 'No stats yet', 'Rank, matches and agents show here after this account was opened in VALOWISH. Its other tabs may have more.'));
    }
    return out;
  }

  List<Widget> _skinLines(AppScope s, List<String> owned) {
    final out = <Widget>[];
    TextField search(String hint) => TextField(onChanged: (v) => setState(() => q = v), decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: hint));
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
    if (hits.length > _lines) out.add(OutlinedButton(onPressed: () => setState(() => _lines += 20), child: Text('Show more (${hits.length - _lines} left)')));
    return out;
  }

  List<Widget> _bundleList(AppScope s, List<(Item, int, int, bool)> all) {
    final out = <Widget>[];
    TextField search(String hint) => TextField(onChanged: (v) => setState(() => q = v), decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: hint));
    const shows = [('some', 'Started', Icons.hourglass_bottom), ('complete', 'Complete', Icons.verified_outlined), ('bought', 'Bought', Icons.shopping_bag_outlined)];
    final can = [for (final x in shows) if (all.any((b) => _bundleIn(b, x.$1))) x];
    if (!can.any((x) => x.$1 == rated)) rated = can.firstOrNull?.$1 ?? 'some';
    if (can.length > 1) out.add(Padding(padding: const EdgeInsets.only(bottom: 12), child: Align(alignment: Alignment.centerLeft, child: PremiumSwitch<String>(color: _blue, segments: [for (final x in can) ButtonSegment(value: x.$1, icon: Icon(x.$3), label: Text(x.$2))], selected: {rated}, onSelectionChanged: (v) => setState(() => rated = v.first)))));
    out.addAll([search('Search bundles'), const SizedBox(height: 14)]);
    final l = all.where((b) => _bundleIn(b, rated) && (q.isEmpty || b.$1.name.toLowerCase().contains(q.toLowerCase()))).toList();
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
    if (l.length > _lines * 2) out.add(OutlinedButton(onPressed: () => setState(() => _lines += 20), child: Text('Show more (${l.length - _lines * 2} left)')));
    return out;
  }

  /// What they think of what they rated.
  List<Widget> _ratings(AppScope s, Map ratings) {
    num of(String id) => (ratings[id] as num?) ?? 0;
    final all = [for (final e in ratings.entries) if (((e.value as num?) ?? 0) > 0) '${e.key}'];
    String kind(String id) => id.contains(':') ? id.split(':').first : 'skins';
    final kinds = <String, int>{};
    for (final x in all) {
      kinds[kind(x)] = (kinds[kind(x)] ?? 0) + 1;
    }
    if (rated.isNotEmpty && !kinds.containsKey(rated)) rated = '';
    final l = [for (final x in all) if (rated.isEmpty || kind(x) == rated) x];
    final avg = l.isEmpty ? 0.0 : l.fold<num>(0, (t, x) => t + of(x)) / l.length;
    final counts = [for (var n = 5; n >= 1; n--) l.where((x) => of(x).floor().clamp(1, 5) == n).length];
    final most = counts.fold(1, (m, x) => x > m ? x : m);
    const names = {'skins': 'Skins', 'buddies': 'Buddies', 'sprays': 'Sprays', 'playercards': 'Cards', 'playertitles': 'Titles', 'flex': 'Flex', 'bundles': 'Bundles', 'agents': 'Agents'};
    return [
      if (kinds.length > 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: PremiumTabs(
            [PTab('', 'All', Icons.star_outline, count: all.length), for (final e in names.entries) if (kinds.containsKey(e.key)) PTab(e.key, e.value, _kinds.where((k) => k.$3.contains(e.key)).firstOrNull?.$4, count: kinds[e.key]!)],
            value: rated,
            sub: true,
            counts: true,
            color: VColors.gold,
            onChanged: (v) => setState(() {
              rated = v;
              f.reset('stars');
            }),
          ),
        ),
      Panel(
        padding: const EdgeInsets.all(18),
        child: Row(children: [
          Column(children: [
            Text(avg.toStringAsFixed(1), style: VText.d(50, weight: FontWeight.w900, color: VColors.gold)),
            StarsLine((avg * 2).round() / 2),
            const SizedBox(height: 5),
            Text('${fmt(l.length)} rated', style: VText.b(13, weight: FontWeight.w700, color: VColors.muted)),
          ]),
          const SizedBox(width: 22),
          Expanded(
            child: Column(children: [
              for (final (i, n) in counts.indexed)
                InkWell(
                  onTap: n == 0
                      ? null
                      : () => setState(() {
                            final on = f.stars.contains(5 - i);
                            f.stars.clear();
                            if (!on) f.stars.add(5 - i);
                          }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      SizedBox(width: 14, child: Text('${5 - i}', style: VText.b(13, weight: FontWeight.w800))),
                      const Icon(Icons.star, size: 14, color: VColors.gold),
                      const SizedBox(width: 9),
                      Expanded(child: ProgressLine(n / most, height: 9, color: VColors.gold)),
                      SizedBox(width: 40, child: Text(fmt(n), textAlign: TextAlign.end, style: VText.b(13, weight: FontWeight.w700, color: VColors.muted))),
                    ]),
                  ),
                ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      ..._browse(s, 'Ratings', Icons.star_outline, VColors.gold, l, rate: of, sorts: const ['stars', 'low', 'edition', 'price', 'weapon', 'name'], mark: (id) => StarsLine(of(id), size: 15)),
    ];
  }

  /// The priority list, ranked again inside each weapon.
  List<Widget> _guns2(AppScope s, List<String> ids) {
    final by = <String, List<String>>{};
    for (final id in ids) {
      by.putIfAbsent(s.catalog.item(id).weapon, () => []).add(id);
    }
    by.remove('');
    final names = [for (final w in s.catalog.weapons) if (by.containsKey(w)) w, for (final w in by.keys) if (!s.catalog.weapons.contains(w)) w];
    if (!names.contains(_gun)) _gun = '';
    final place = {for (final e in by.entries) for (final (i, x) in e.value.indexed) x: i + 1}, whole = {for (final (i, x) in ids.indexed) x: i + 1};
    final own = widget.data['username'] != null && widget.data['username'] == s.cloud.username;
    final from = _gun.isEmpty ? ids : by[_gun]!;
    final fits = f.apply(s, from).toSet(), order = f.apply(s, from);
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Wrap(spacing: 7, runSpacing: 7, children: [
          PremiumChip(label: Text('Every weapon  ${names.length}'), selected: _gun.isEmpty, onSelected: (_) => setState(() => _gun = '')),
          for (final w in names) PremiumChip(label: Text('$w  ${by[w]!.length}'), selected: _gun == w, onSelected: (_) => setState(() => _gun = _gun == w ? '' : w)),
        ]),
      ),
      ItemTools(ids: from, query: f, shown: fits.length, onChanged: () => setState(() {}), sorts: const ['list', 'price', 'cheap', 'edition', 'name'], compare: !own, color: VColors.red),
      if (fits.isEmpty) const ProfileEmpty(Icons.search_off, 'Nothing fits', 'Try other words, or clear the filters.'),
      for (final w in _gun.isEmpty ? names : [_gun])
        if ([for (final x in order) if (s.catalog.item(x).weapon == w) x] case final l when l.isNotEmpty)
          _block(w, '${l.length == by[w]!.length ? '' : '${l.length} of '}${by[w]!.length} skin${by[w]!.length == 1 ? '' : 's'}, ${vpLine(by[w]!.fold<num>(0, (t, x) => t + (PriceBook.instance.price(x) ?? 0)))}',
              ItemGrid(key: ValueKey('$w ${f.key}'), l.length, (i) => ItemCard(l[i], number: place[l[i]], line: [if (_price(l[i]).isNotEmpty) _price(l[i]), '#${whole[l[i]]} overall'].join(', '))),
              icon: Icons.gps_fixed),
    ];
  }

  /// Agent mastery: every agent they played, its lifetime and act level.
  List<Widget> _mastery(AppScope s, List all) {
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    final agents = s.catalog.kind('agents');
    var l = <(Item, int, int, int, int)>[
      for (final m in all)
        if (m is List && m.length >= 4)
          if (agents.where((x) => x.uuid.toLowerCase().startsWith('${m[0]}')).firstOrNull case final it?) (it, n(m[1]), n(m[2]), n(m[3]), m.length > 4 ? n(m[4]) : 0),
    ];
    if (l.isEmpty) return const [ProfileEmpty(Icons.groups_2_outlined, 'Loading the agents', 'They show in a moment.')];
    final points = l.fold(0, (t, x) => t + x.$4), best = l.reduce((a, b) => b.$2 > a.$2 ? b : a);
    switch (sort) {
      case 'act':
        l.sort((a, b) => b.$3 != a.$3 ? b.$3.compareTo(a.$3) : b.$2.compareTo(a.$2));
      case 'points':
        l.sort((a, b) => b.$4.compareTo(a.$4));
      case 'name':
        l.sort((a, b) => a.$1.name.compareTo(b.$1.name));
      default:
        l.sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : b.$4.compareTo(a.$4));
    }
    final total = l.length, top = l.fold(1, (m, x) => x.$2 > m ? x.$2 : m);
    if (q.isNotEmpty) l = [for (final x in l) if (x.$1.name.toLowerCase().contains(q.toLowerCase())) x];
    return [
      TileGrid([
        ProfileTile('Best agent', ProfileTile.number(best.$1.name), image: best.$1.icon, color: VColors.red),
        ProfileTile('Highest level', ProfileTile.number('${best.$2}'), icon: Icons.military_tech_outlined, color: VColors.gold),
        ProfileTile('Agents played', ProfileTile.number('$total'), icon: Icons.groups_2_outlined, color: VColors.violet),
        ProfileTile('Mastery points', ProfileTile.number(fmt(points)), icon: Icons.bolt, color: VColors.green),
      ], phone: 2, tablet: 4, wide: 4),
      const SizedBox(height: 14),
      TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search agents')),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in const [('date', 'Lifetime level', Icons.military_tech_outlined), ('act', 'This act', Icons.trending_up), ('points', 'Points', Icons.bolt), ('name', 'A to Z', Icons.sort_by_alpha)])
          PremiumChip(avatar: Icon(o.$3), label: Text(o.$2), selected: sort == o.$1, onSelected: (_) => setState(() => sort = o.$1)),
      ]),
      const SizedBox(height: 16),
      if (l.isEmpty) ProfileEmpty(Icons.search_off, 'Nobody fits', 'No agent matches "$q".'),
      LayoutBuilder(builder: (context, c) {
        final per = (c.maxWidth / 320).floor().clamp(1, 5), w = (c.maxWidth - (per - 1) * 10) / per - 0.01;
        return Wrap(spacing: 10, runSpacing: 10, children: [
          for (final (it, life, act, pts, _) in l)
            SizedBox(
              width: w,
              child: Material(
                color: VColors.panel,
                shape: cutShape(cut: 12, side: BorderSide(color: life == top ? VColors.gold : VColors.lineHi)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => openSkin(context, it.id),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      SizedBox(width: 68, height: 68, child: it.icon.isEmpty ? const Icon(Icons.person_outline, color: VColors.muted) : webImage(it.icon, fit: BoxFit.contain)),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [
                            Expanded(child: Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(21, weight: FontWeight.w900))),
                            Text.rich(TextSpan(children: [
                              TextSpan(text: 'Lv. ', style: VText.b(12, weight: FontWeight.w700, color: VColors.muted)),
                              TextSpan(text: '$life', style: VText.d(25, weight: FontWeight.w900, color: life == top ? VColors.gold : VColors.text)),
                            ])),
                          ]),
                          const SizedBox(height: 5),
                          ProgressLine(life / top, height: 7, color: life == top ? VColors.gold : VColors.red),
                          const SizedBox(height: 6),
                          Text('Level $act this act, ${fmt(pts)} points', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: VColors.muted)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]);
      }),
      const SizedBox(height: 22),
    ];
  }

  bool _askedPass = false;

  /// The battle pass, this week's missions and today's checkpoints.
  List<Widget> _progress(AppScope s, Map a) {
    if (!_askedPass) {
      _askedPass = true;
      s.content.ensureBattlePassData().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    }
    final passes = asList(a['passes']).map(asMap).toList(), marks = asMap(a['checkpoints']);
    final missions = asList(a['missions']).map(asMap).toList();
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    final out = <Widget>[];
    for (final (i, p) in passes.indexed) {
      final lv = n(p['level']), max = n(p['levels']), left = n(p['left']), need = n(p['need']), xp = n(p['xp']);
      final ends = DateTime.tryParse('${p['ends'] ?? ''}'), days = ends == null ? 0 : (ends.difference(DateTime.now()).inHours / 24).ceil();
      final done = max > 0 && lv >= max, name = '${p['name'] ?? 'Battle Pass'}'.replaceFirst(' // ', ', ');
      final c = p['event'] == true ? VColors.amber : VColors.violet;
      if (i > 0) {
        if (i == 1) out.add(DeckTitle('Other passes', icon: Icons.history, color: c));
        out.add(Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Panel(
            padding: const EdgeInsets.fromLTRB(15, 12, 15, 13),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14.5, weight: FontWeight.w800))),
                const SizedBox(width: 10),
                Text(done ? 'Finished' : 'Level $lv${max > 0 ? ' of $max' : ''}', style: VText.d(17, weight: FontWeight.w900, color: done ? VColors.green : VColors.text)),
              ]),
              const SizedBox(height: 9),
              ProgressLine(max == 0 ? 0 : lv / max, height: 7, color: done ? VColors.green : c),
            ]),
          ),
        ));
        continue;
      }
      final def = s.content.contract('${p['id'] ?? ''}');
      final next = def == null ? const <PassReward>[] : [for (final l in def.levels.skip(lv).take(6)) passReward(s, l)];
      final total = n(p['total']), part = total > 0 ? 1 - left / total : (max == 0 ? 0.0 : lv / max);
      out.add(Container(
        margin: const EdgeInsets.only(bottom: 18),
        padding: const EdgeInsets.all(18),
        decoration: ShapeDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.38), VColors.panel, VColors.panel]),
          shape: cutShape(cut: 15, side: BorderSide(color: c.withValues(alpha: 0.65))),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800, color: VColors.muted)),
                Text.rich(TextSpan(children: [
                  TextSpan(text: done ? 'Finished' : 'Level $lv', style: VText.d(42, weight: FontWeight.w900)),
                  if (max > 0 && !done) TextSpan(text: '  of $max', style: VText.d(20, weight: FontWeight.w800, color: VColors.muted)),
                ])),
              ]),
            ),
            if (days > 0) Text('$days day${days == 1 ? '' : 's'} left', style: VText.d(19, weight: FontWeight.w900, color: VColors.gold)),
          ]),
          const SizedBox(height: 12),
          ProgressLine(done ? 1 : part, height: 13, color: done ? VColors.green : c),
          const SizedBox(height: 9),
          if (!done && need > 0) Text('${fmt(xp)} of ${fmt(need)} XP to level ${lv + 1}', style: VText.b(13.5, weight: FontWeight.w700)),
          if (!done && left > 0) ...[
            const SizedBox(height: 13),
            TileGrid([
              ProfileTile('Done', ProfileTile.number('${(part * 100).floor()}%'), icon: Icons.trending_up, color: c, small: true),
              ProfileTile('XP to the end', ProfileTile.number(fmt(left)), icon: Icons.bolt, color: VColors.amber, small: true),
              if (days > 0) ProfileTile('XP a day to finish', ProfileTile.number(fmt((left / days).ceil())), icon: Icons.today_outlined, color: VColors.green, small: true),
            ], phone: 3, tablet: 3, wide: 3),
          ],
          if (next.isNotEmpty) ...[
            const SizedBox(height: 15),
            Text('Next rewards', style: VText.d(18, weight: FontWeight.w900)),
            const SizedBox(height: 8),
            SizedBox(
              height: 118,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: next.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, k) {
                  final x = next[k];
                  return SizedBox(
                    width: 138,
                    child: Material(
                      color: VColors.panel2.withValues(alpha: 0.85),
                      shape: cutShape(cut: 9, side: BorderSide(color: k == 0 ? c : VColors.line)),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: x.itemId == null ? null : () => openSkin(context, x.itemId!),
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Expanded(child: x.isTitle || x.art.isEmpty ? Center(child: FittedBox(child: Text(x.name, style: VText.d(16, weight: FontWeight.w900, color: VColors.gold)))) : webImage(x.art, fit: BoxFit.contain)),
                            const SizedBox(height: 6),
                            Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, weight: FontWeight.w700)),
                            Text('Level ${lv + k + 1}', style: VText.b(12, weight: FontWeight.w700, color: VColors.muted)),
                          ]),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ]),
      ));
    }

    // Today: four checkpoints of four rounds won each. They start again every day.
    final got = asList(marks['m']);
    if (got.isNotEmpty) {
      final today = '${marks['day']}' == DateTime.now().toUtc().toIso8601String().substring(0, 10);
      final m = [for (var i = 0; i < 4; i++) today && i < got.length ? n(got[i]).clamp(0, 4) : 0];
      final full = m.where((x) => x >= 4).length;
      out.insert(passes.isEmpty ? 0 : 1, _block('Daily checkpoints', today ? '$full of 4 done, ${m.fold(0, (t, x) => t + x)} of 16 rounds won today' : 'Nothing seen yet today', TileGrid([
        for (final (i, x) in m.indexed)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
            decoration: ShapeDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [(x >= 4 ? VColors.green : VColors.red).withValues(alpha: x == 0 ? 0.05 : 0.26), VColors.panel]),
              shape: cutShape(cut: 10, side: BorderSide(color: x >= 4 ? VColors.green : x > 0 ? VColors.red : VColors.line)),
            ),
            child: Column(children: [
              Icon(x >= 4 ? Icons.check_circle : Icons.flag_outlined, size: 26, color: x >= 4 ? VColors.green : x > 0 ? VColors.red : VColors.muted),
              const SizedBox(height: 6),
              Text('Checkpoint ${i + 1}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, weight: FontWeight.w700)),
              const SizedBox(height: 7),
              Row(children: [for (var k = 0; k < 4; k++) Expanded(child: Container(height: 6, margin: EdgeInsets.only(right: k == 3 ? 0 : 4), color: k < x ? (x >= 4 ? VColors.green : VColors.red) : VColors.panel2))]),
            ]),
          ),
      ], phone: 2, tablet: 4, wide: 4), icon: Icons.today_outlined, color: VColors.green));
    }

    Widget list(List<Map> l) => ProfileRows([
          for (final m in l)
            Row(children: [
              Icon(m['done'] == true ? Icons.check_circle : Icons.radio_button_unchecked, size: 22, color: m['done'] == true ? VColors.green : VColors.muted),
              const SizedBox(width: 13),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text('${m['title']}', style: VText.b(14.5, weight: FontWeight.w700))),
                    const SizedBox(width: 8),
                    Text(m['done'] == true ? 'Done' : '${fmt(n(m['progress']))} of ${fmt(n(m['target']))}', style: VText.b(13.5, weight: FontWeight.w800, color: m['done'] == true ? VColors.green : VColors.text)),
                  ]),
                  const SizedBox(height: 7),
                  ProgressLine(m['done'] == true ? 1 : n(m['target']) == 0 ? 0 : n(m['progress']) / n(m['target']), color: m['done'] == true ? VColors.green : VColors.red),
                  if (n(m['xp']) > 0) Padding(padding: const EdgeInsets.only(top: 5), child: Text('${fmt(n(m['xp']))} XP', style: VText.b(12.5, weight: FontWeight.w700, color: VColors.gold))),
                ]),
              ),
            ]),
        ]);
    // Before 42.0 a profile didn't say which are daily.
    final daily = [for (final m in missions) if ('${m['type'] ?? ''}'.toLowerCase().contains('daily')) m], weekly = [for (final m in missions) if (!daily.contains(m)) m];
    final at = passes.isEmpty ? 0 : 1 + (got.isNotEmpty ? 1 : 0);
    final weeks = asList(marks['weeks']).map(asList).where((w) => w.length >= 4).toList();
    final refill = DateTime.tryParse('${marks['refill'] ?? ''}'), wait = refill?.difference(DateTime.now());
    out.insertAll(at.clamp(0, out.length), [
      if (daily.isNotEmpty) _block('Daily missions', '${daily.where((m) => m['done'] == true).length} of ${daily.length} done', list(daily), icon: Icons.wb_sunny_outlined, color: VColors.gold),
      if (weekly.isNotEmpty)
        _block('Weekly missions', ['${weekly.where((m) => m['done'] == true).length} of ${weekly.length} done', if (wait != null && !wait.isNegative) 'new ones in ${wait.inDays > 0 ? '${wait.inDays} day${wait.inDays == 1 ? '' : 's'}' : '${wait.inHours + 1} h'}'].join(', '), list(weekly), icon: Icons.flag_outlined, color: VColors.amber),
      if (weeks.isNotEmpty)
        _block('Every week of the act', '${weeks.where((w) => '${w[3]}'.isEmpty && n(w[0]) >= n(w[1])).length} of ${weeks.length} finished', TileGrid([
          for (final (i, w) in weeks.indexed)
            ProfileTile(
              'Week ${i + 1}',
              ProfileTile.number('${w[3]}'.isNotEmpty ? 'Locked' : n(w[0]) >= n(w[1]) ? 'Done' : '${w[0]} of ${w[1]}', size: 19),
              icon: '${w[3]}'.isNotEmpty ? Icons.lock_outline : n(w[0]) >= n(w[1]) ? Icons.check_circle : Icons.flag_outlined,
              color: '${w[3]}'.isNotEmpty ? VColors.muted : n(w[0]) >= n(w[1]) ? VColors.green : VColors.amber,
              sub: '${w[3]}'.length == 10 ? 'From ${int.parse('${w[3]}'.substring(8))} ${kMonthShort[int.parse('${w[3]}'.substring(5, 7)) - 1]}' : '${fmt(n(w[2]))} XP',
              small: true,
            ),
        ], phone: 3, tablet: 4, wide: 6), icon: Icons.calendar_month, color: _teal),
    ]);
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
    return 'New at the last reset';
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
    ('Rifles', ['Bulldog', 'Guardian', 'Warden', 'Phantom', 'Vandal']),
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
    // A gun Riot adds later goes to its own kind, never to a pile of its own.
    final kinds = {for (final w in s.catalog.weaponList) w.name.toLowerCase(): w.category.toLowerCase()};
    const of = {'Sidearms': ['sidearms'], 'SMGs and shotguns': ['smgs', 'shotguns'], 'Rifles': ['rifles'], 'Snipers and machine guns': ['snipers', 'machineguns'], 'Melee': ['melee']};
    for (final t in _types) {
      final named = {for (final w in t.$2) w.toLowerCase()};
      final l = [
        for (final w in t.$2) ...left.where((g) => weapon(g).toLowerCase() == w.toLowerCase()),
        ...left.where((g) => !named.contains(weapon(g).toLowerCase()) && of[t.$1]!.contains(kinds[weapon(g).toLowerCase()])),
      ];
      if (l.isEmpty) continue;
      left.removeWhere(l.contains);
      parts.add(_block(t.$1, '${l.length} weapon${l.length == 1 ? '' : 's'}', grid(l), icon: t.$1 == 'Melee' ? Icons.colorize : Icons.gps_fixed, color: t.$1 == 'Rifles' ? VColors.red : t.$1 == 'Melee' ? VColors.gold : _blue));
    }
    if (left.isNotEmpty) parts.add(_block('More weapons', '', grid(left), icon: Icons.gps_fixed, color: _blue));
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
