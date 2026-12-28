// Someone's VALOWISH page inside the app (8.0), the same page as the website's
// /gamer/<username> link: banner and card, rank and peak, stats grid, RR history,
// acts, agents, matches, stores with a month calendar, the current loadout by weapon,
// one tab per item kind with search, sorters and edition filters, and Lists with
// sub tabs (priority list numbered). Only what its owner chose to share.
import 'package:flutter/material.dart';
import '../data/vw_friends.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/bundle_book.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../data/perf.dart' show minigamesOn;
import '../data/prices.dart';
import '../engine/engine.dart' show fmt;
import 'bundle_page.dart' show bundleContents, openBundle;
import 'cosmetics.dart' show itemColor;
import 'net_image.dart';
import 'collectors.dart' show CollectorProfile;
import 'person.dart';
import 'skin_page.dart' show openSkin;
import 'vw_badges.dart';
import 'theme.dart';
import 'widgets.dart';

const kVpIcon = 'https://media.valorant-api.com/currencies/85ad13f7-3d1b-5128-9eb2-7cd8ee0b5741/displayicon.png';
const kKcIcon = 'https://media.valorant-api.com/currencies/85ca954a-41f2-ce94-9b45-8ca3dd39a00d/displayicon.png';
const kRadIcon = 'https://media.valorant-api.com/currencies/e59aa87c-4cbf-517a-5983-6e81511be9b7/displayicon.png';

/// Opens a page by its link (username or random code).
void openProfileLink(BuildContext context, String link) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileLinkScreen(link: link)));

/// 12.1: one Riot account's own page, by its own link (/riot/<code>).
void openRiotPageLink(BuildContext context, String code) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileLinkScreen(link: code, riot: true)));

Future<Map?> loadRiotPage(String code) async {
  final r = await Supabase.instance.client.rpc('shared_riot_page', params: {'share_id': code});
  return r is Map && r['accounts'] is Map ? r : null;
}

/// Opens any VALOWISH link: /gamer/<name or code> or /riot/<code>.
bool openAnyProfileLink(BuildContext context, String text) {
  final m = RegExp(r'/(gamer|riot)/([^/?#\s]+)').firstMatch(text);
  if (m == null) return false;
  final id = Uri.decodeComponent(m.group(2)!);
  m.group(1) == 'riot' ? openRiotPageLink(context, id) : openProfileLink(context, id);
  return true;
}

Future<Map?> loadSharedProfile(String link) async {
  final r = await Supabase.instance.client.rpc('shared_profile', params: {'share_id': link});
  return r is Map && r['accounts'] is Map ? r : null;
}

/// The page of the VALOWISH user who owns this Riot account, if they share it.
final Map<String, Future<Map?>> _byRiot = {};
Future<Map?> sharedProfileForRiot(String puuid, {bool fresh = false}) {
  if (fresh) _byRiot.remove(puuid);
  return _byRiot.putIfAbsent(puuid, () async {
      try {
        final r = await Supabase.instance.client.rpc('shared_profile_for_riot', params: {'riot_puuid': puuid});
        return r is Map && r['accounts'] is Map ? r : null;
      } catch (_) {
        _byRiot.remove(puuid);
        return null;
      }
    });
}

final Map<String, Future<Map?>> _badgesByRiot = {};

/// Badges and join date of the VALOWISH account a Riot account is connected to.
Future<Map?> riotBadges(String puuid) => _badgesByRiot.putIfAbsent(puuid, () async {
      try {
        final r = await Supabase.instance.client.rpc('vw_riot_badges', params: {'riot_puuid': puuid});
        return r is Map ? r : null;
      } catch (_) {
        _badgesByRiot.remove(puuid);
        return null;
      }
    });

Future<List<Map>> searchValowishUsers(String q) async {
  final r = await Supabase.instance.client.rpc('search_valowish_users', params: {'q': q});
  return [for (final x in (r as List? ?? const [])) if (x is Map) x];
}

class ProfileLinkScreen extends StatefulWidget {
  const ProfileLinkScreen({super.key, required this.link, this.riot = false});
  final String link;
  /// A Riot account's own page (/riot/<code>) instead of a VALOWISH profile.
  final bool riot;
  @override
  State<ProfileLinkScreen> createState() => _ProfileLinkScreenState();
}

class _ProfileLinkScreenState extends State<ProfileLinkScreen> {
  Map? data;
  String? error;

  @override
  void initState() {
    super.initState();
    VwFriends.instance.load();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = widget.riot ? await loadRiotPage(widget.link) : await loadSharedProfile(widget.link);
      // 35.0: no page, but a collector profile: that one opens instead.
      if (r == null && !widget.riot && minigamesOn()) {
        final p = await personOf(widget.link);
        if (p != null && p['collector'] == true && mounted) {
          Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => CollectorProfile(username: widget.link.toLowerCase())));
          return;
        }
      }
      if (!mounted) return;
      setState(() => r == null
          ? error = widget.riot ? 'This page isn\'t shared anymore, or the link was replaced.' : 'This profile isn\'t shared, or this username doesn\'t use its name as a link.'
          : data = r);
    } catch (e) {
      setState(() => error = 'Couldn\'t load this profile. Check your connection.');
    }
  }

  String _riotTitle() {
    final acc = asMap(data?['accounts']);
    final a = acc.isEmpty ? const {} : asMap(acc.values.first);
    return '${a['riotId'] ?? 'Riot account'}';
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final mine = !widget.riot && s.cloud.username.isNotEmpty && s.cloud.username.toLowerCase() == widget.link.toLowerCase();
    final vf = VwFriends.instance;
    final u = '${data?['username'] ?? widget.link}'.toLowerCase();
    return Scaffold(
      appBar: AppBar(title: Text(widget.riot ? _riotTitle() : '@${data?['username'] ?? widget.link}'), actions: [
        if (!mine && data?['username'] != null && vf.signedIn)
          ListenableBuilder(
            listenable: vf,
            builder: (context, _) {
              final state = vf.isFriend(u) ? 'friends' : vf.isSent(u) ? 'sent' : vf.isIncoming(u) ? 'incoming' : '';
              return TextButton.icon(
              onPressed: () async {
                try {
                  if (state == 'friends' || state == 'sent') {
                    if (!await confirm(context, title: state == 'friends' ? 'REMOVE @$u?' : 'CANCEL REQUEST?', message: state == 'friends' ? 'You stop being VALOWISH friends.' : 'Your request to @$u is withdrawn.', ok: 'YES', danger: true)) return;
                    await vf.remove(u);
                  } else if (state == 'incoming') {
                    await vf.answer(u, true);
                  } else {
                    await vf.send(u);
                  }
                } catch (_) {
                  if (context.mounted) toast(context, 'That didn\'t go through. Try again.');
                }
                if (mounted) setState(() {});
              },
              icon: Icon(switch (state) { 'friends' => Icons.check, 'sent' => Icons.schedule, 'incoming' => Icons.check_circle_outline, _ => Icons.person_add_alt_1 }, size: 18),
              label: Text(switch (state) { 'friends' => 'FRIENDS', 'sent' => 'REQUEST SENT', 'incoming' => 'ACCEPT', _ => 'ADD FRIEND' }),
            );
            },
          ),
      ]),
      body: error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(30), child: Muted(error!)))
          : data == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [SharedProfileView(data: data!)]),
    );
  }
}

/// The page itself (no scroll of its own: put it in a list).
class SharedProfileView extends StatefulWidget {
  const SharedProfileView({super.key, required this.data, this.focus});
  final Map data;
  /// Opens on this Riot account (from a player profile).
  final String? focus;
  @override
  State<SharedProfileView> createState() => _SharedProfileViewState();
}

const _kinds = [
  ('skins', 'Skins', ['skins']),
  ('buddies', 'Buddies', ['buddies']),
  ('sprays', 'Sprays', ['sprays']),
  ('cards', 'Cards', ['playercards']),
  ('titles', 'Titles', ['playertitles', 'titles']),
  ('flex', 'Flex', ['flex', 'flexes']),
  ('agents', 'Agents', ['agents']),
  ('bundles', 'Bundles', ['bundles']),
];

class _SharedProfileViewState extends State<SharedProfileView> {
  String acc = '', tab = 'overview', sub = '', q = '', sort = 'edition';
  // 18.0: pick several editions and weapons at once.
  final Set<String> editions = {}, weapons = {};
  String? calMonth, calDay;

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
      final tabs = <(String, String)>[
        ('overview', 'Home'),
        if (a['store'] is Map && (asMap(a['store']).keys.any((k) => ['daily', 'night', 'accessories', 'bundles'].contains(k))) || a['calendar'] != null) ('store', 'Store'),
        if (asList(asMap(a['gearSnapshot'])['guns']).isNotEmpty || asList(a['gearPresets']).isNotEmpty || asList(a['loadouts']).isNotEmpty) ('loadout', 'Loadout'),
        for (final k in _kinds)
          if (k.$1 == 'bundles' ? _bundles(s, a, owned).isNotEmpty : owned.any((id) => k.$3.contains(kindOf(id)))) (k.$1, k.$2),
        if (['wishlist', 'priority', 'plans', 'favorites', 'tierLists', 'customLists'].any((k) => a[k] != null) || asMap(d['ratings']).isNotEmpty) ('lists', 'Lists'),
        if (a['purchases'] != null) ('purchases', 'Purchases'),
      ];
      if (!tabs.any((t) => t.$1 == tab)) tab = 'overview';
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (keys.length > 1)
          SizedBox(
            height: 58,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final k in keys) Padding(padding: const EdgeInsets.only(right: 6), child: _accChip(s, k, asMap(accs[k]), k == acc)),
            ]),
          ),
        const SizedBox(height: 8),
        if (asList(d['badges']).isNotEmpty || d['joined'] != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: VwBadgeRow(data: d)),
        _hero(s, a, owned),
        _statsGrid(asMap(asMap(a['stats'])['combat'])),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final t in tabs)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: CutChip(
                    label: t.$2.toUpperCase(),
                    selected: tab == t.$1,
                    onTap: () => setState(() {
                          tab = t.$1;
                          sub = '';
                          q = '';
                          editions.clear();
                          weapons.clear();
                        })),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        ..._body(s, a, owned, kindOf),
        if (d['updated_at'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Center(child: Text('UPDATED ${DateTime.tryParse('${d['updated_at']}')?.toLocal().toString().substring(0, 16) ?? ''}', style: VText.m(8))),
          ),
      ]);
    });
  }

  Item _card(AppScope s, Map a) {
    final g = asMap(a['gear']);
    return s.catalog.item('playercards:${'${g['card'] ?? ''}'.toLowerCase()}');
  }

  Widget _accChip(AppScope s, String k, Map a, bool on) {
    final c = _card(s, a);
    final g = asMap(a['gear']);
    final r = asMap(asMap(a['stats'])['rank']);
    return Material(
      color: on ? VColors.red.withValues(alpha: 0.18) : VColors.panel,
      shape: cutShape(cut: 8, side: BorderSide(color: on ? VColors.red : VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() {
          acc = k;
          tab = 'overview';
          sub = '';
        }),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
          child: Row(children: [
            SizedBox(width: 40, height: 40, child: c.known && c.small.isNotEmpty ? webImage(c.small, fit: BoxFit.cover) : const ColoredBox(color: VColors.panel2, child: Icon(Icons.person, color: VColors.muted))),
            const SizedBox(width: 8),
            Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(k.isEmpty ? '${widget.data['name'] ?? 'VALOWISH'}' : '${a['riotId'] ?? 'Riot account'}', style: VText.b(13, weight: FontWeight.w800)),
              Text([if (g['level'] != null) 'LV ${g['level']}', if (a['region'] != null) '${a['region']}'.toUpperCase()].join(' · ').ifEmpty(k.isEmpty ? 'VALOWISH PROFILE' : 'RIOT ACCOUNT'), style: VText.m(8)),
            ]),
            if ('${r['icon'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 8), child: SizedBox(width: 26, height: 26, child: webImage('${r['icon']}'))),
          ]),
        ),
      ),
    );
  }

  Widget _hero(AppScope s, Map a, List<String> owned) {
    final g = asMap(a['gear']);
    final card = _card(s, a);
    final title = '${g['title'] ?? ''}'.isEmpty ? null : s.catalog.item('playertitles:${'${g['title']}'.toLowerCase()}');
    final r = asMap(asMap(a['stats'])['rank']);
    final id = '${a['riotId'] ?? (acc.isEmpty ? widget.data['name'] ?? 'VALOWISH' : 'VALORANT player')}';
    final i = id.lastIndexOf('#');
    var vp = 0, skins = 0;
    for (final x in owned.where((x) => !x.contains(':'))) {
      final it = s.catalog.item(x);
      if (it.isDefault) continue;
      skins++;
      vp += (PriceBook.instance.price(x) ?? 0).round();
    }
    final chips = [
      if (a['value'] == true && skins > 0) ('COLLECTION', '◈ ${fmt(vp)}', '≈ \$${fmt((vp * 0.00909).round())}'),
      if (skins > 0) ('SKINS', fmt(skins), 'OWNED'),
      if (owned.isNotEmpty) ('ITEMS', fmt(owned.length), 'ALL KINDS'),
      if (asList(a['favorites']).isNotEmpty) ('FAVORITES', '${asList(a['favorites']).length}', ''),
    ];
    final w = asMap(a['wallet']);
    return CutClip(
      cut: 14,
      child: Stack(children: [
        Positioned.fill(child: card.known && card.hero.isNotEmpty ? webImage(card.hero, fit: BoxFit.cover) : const ColoredBox(color: VColors.panel2)),
        // 35.0: the VALOWISH profile has its own background.
        if (acc.isEmpty && '${widget.data['username'] ?? ''}'.isNotEmpty) Positioned.fill(child: PersonBg('${widget.data['username']}')),
        const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColor(0xF20A0F15), VColor(0x990A0F15)])))),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (acc.isEmpty && '${widget.data['username'] ?? ''}'.isNotEmpty)
                Padding(padding: const EdgeInsets.only(right: 12, bottom: 8), child: PersonPic('${widget.data['username']}', size: 80, border: VColors.red))
              else if (card.known && card.small.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 12, bottom: 8),
                  child: SizedBox(
                    width: 80,
                    height: 80,
                    child: Stack(clipBehavior: Clip.none, children: [
                      Positioned.fill(child: Container(decoration: BoxDecoration(border: Border.all(color: VColors.red, width: 2)), child: webImage(card.small, fit: BoxFit.cover))),
                      if (g['level'] != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: -9,
                          child: Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 7), color: const VColor(0xF0000000), child: Text('${g['level']}', style: VText.m(10, color: VColors.text)))),
                        ),
                    ]),
                  ),
                ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(text: (i < 0 ? id : id.substring(0, i)).toUpperCase(), style: VText.d(26, weight: FontWeight.w900)),
                    if (i >= 0) TextSpan(text: ' #${id.substring(i + 1)}', style: VText.b(12, color: VColors.muted)),
                  ])),
                  Text([if (a['region'] != null) '${a['region']}'.toUpperCase(), if (title != null && title.known) title.name].join(' · '), style: VText.m(10)),
                ]),
              ),
            ]),
            if (r.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  for (final x in [('RANK', '${r['icon'] ?? ''}', '${r['name'] ?? 'Unranked'}', (r['tier'] as num? ?? 0) >= 3 ? '${r['rr'] ?? 0} RR' : ''), ('PEAK', '${r['peakIcon'] ?? ''}', '${r['peakName'] ?? '—'}', '${r['peakSeason'] ?? ''}')])
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: const VColor(0xB30A0F15), border: Border.all(color: VColors.white12)),
                        child: Row(children: [
                          SizedBox(width: 38, height: 38, child: x.$2.isEmpty ? const Icon(Icons.help_outline, color: VColors.muted) : webImage(x.$2)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(x.$1, style: VText.m(8, color: x.$1 == 'PEAK' ? VColors.gold : VColors.muted)),
                              Text(x.$3.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                              if (x.$4.isNotEmpty) Text(x.$4, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8)),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                ]),
              ),
            if (w.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 8), child: _wallet(w)),
            if (chips.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final c in chips)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: const VColor(0xB30A0F15), border: Border.all(color: VColors.white12)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.$1, style: VText.m(7)),
                        Text(c.$2, style: VText.d(17, weight: FontWeight.w900)),
                        if (c.$3.isNotEmpty) Text(c.$3, style: VText.m(8, color: VColors.green)),
                      ]),
                    ),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _statsGrid(Map c) {
    if (c.isEmpty) return const SizedBox();
    final x = [('K/D', '${c['kd']}'), ('KDA', '${c['kda']}'), ('HS%', '${c['hs']}%'), ('ACS', '${c['acs']}'), ('ADR', '${c['adr']}'), ('WIN RATE', '${c['winrate']}%'), ('MATCHES', '${c['matches']}')];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: LayoutBuilder(builder: (context, box) {
        final cols = box.maxWidth > 600 ? 7 : 4;
        final w = (box.maxWidth - (cols - 1) * 4) / cols;
        return Wrap(spacing: 4, runSpacing: 4, children: [
          for (final e in x)
            Container(
              width: w,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: VColors.panel, border: Border.all(color: VColors.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.$1, style: VText.m(8)),
                FittedBox(fit: BoxFit.scaleDown, child: Text(e.$2, style: VText.d(20, weight: FontWeight.w900))),
              ]),
            ),
        ]);
      }),
    );
  }

  Widget _subTabs(List<(String, String)> subs) {
    if (subs.isEmpty) return const SizedBox();
    if (!subs.any((x) => x.$1 == sub)) sub = subs.first.$1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CutTabs(tabs: subs, value: sub, onChanged: (v) => setState(() => sub = v)),
    );
  }

  Widget _block(String title, String count, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(title.toUpperCase(), style: VText.d(18, weight: FontWeight.w900))),
              if (count.isNotEmpty) Text(count, style: VText.m(10)),
            ]),
            const SizedBox(height: 8),
            child,
          ]),
        ),
      );

  Widget _grid(AppScope s, List ids, {String Function(String id)? sub, bool big = false, bool numbered = false, bool tall = false}) {
    final l = [for (final x in ids) '$x'].where((x) => x.isNotEmpty).toList();
    if (l.isEmpty) return const Muted('Nothing here.', size: 12);
    return LayoutBuilder(builder: (context, box) {
      final cols = (box.maxWidth / (big ? 170 : tall ? 100 : 120)).floor().clamp(2, 8);
      return GridView.count(
        crossAxisCount: cols,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: tall ? 0.62 : (big ? 1.1 : 0.95),
        children: [
          for (var i = 0; i < l.length; i++)
            Builder(builder: (context) {
              final it = s.catalog.item(l[i]);
              final c = itemColor(it);
              // Tap any item for its page (videos, variants, levels, price).
              return GestureDetector(onTap: it.known ? () => openSkin(context, l[i]) : null, child: Container(
                decoration: ShapeDecoration(
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.18), VColors.panel2]),
                  shape: cutShape(cut: 8, side: BorderSide(color: c.withValues(alpha: 0.35))),
                ),
                child: Stack(children: [
                  Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 3, color: c)),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Center(child: it.icon.isEmpty ? const SizedBox() : webImage(tall && it.icon.isNotEmpty ? it.icon : it.icon, fit: tall ? BoxFit.cover : BoxFit.contain))),
                      const SizedBox(height: 4),
                      Text(it.known ? it.name : 'Loading…', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(11, weight: FontWeight.w700)),
                      if (sub != null) Text(sub(l[i]), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(9, color: VColors.gold)) else if (it.weapon.isNotEmpty && !l[i].contains(':')) Text(it.weapon, style: VText.m(8)),
                    ]),
                  ),
                  if (numbered)
                    Positioned(
                      left: 0,
                      top: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        color: i < 3 ? VColors.red : const VColor(0xE6000000),
                        child: Text('#${i + 1}', style: VText.d(14, weight: FontWeight.w900, color: VColors.white)),
                      ),
                    ),
                ]),
              ));
            }),
        ],
      );
    });
  }

  /// Search, sort, and edition and weapon filters (pick several) for item tabs.
  Widget _tools(AppScope s, List<String> ids, {bool editions = true}) {
    final eds = <String>{for (final x in ids) s.catalog.item(x).edition}..remove('');
    final guns = <String>{for (final x in ids) s.catalog.item(x).weapon}..remove('');
    final gunList = guns.toList()..sort();
    Widget chip(String label, bool on, VoidCallback tap) => Padding(padding: const EdgeInsets.only(right: 6), child: CutChip(label: label, selected: on, onTap: tap));
    void flip(Set<String> set, String v) => setState(() => set.contains(v) ? set.remove(v) : set.add(v));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search skins, weapons and editions', isDense: true)),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final o in const [('edition', 'EDITION'), ('price', 'PRICE'), ('cheap', 'CHEAPEST'), ('name', 'A–Z'), ('weapon', 'WEAPON')])
              if (o.$1 != 'weapon' || editions) chip('SORT ${o.$2}', sort == o.$1, () => setState(() => sort = o.$1)),
          ]),
        ),
        if (editions && eds.length > 1) ...[
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              chip('ALL TIERS', this.editions.isEmpty, () => setState(this.editions.clear)),
              for (final e in const ['Ultra', 'Exclusive', 'Premium', 'Deluxe', 'Select'])
                if (eds.contains(e)) chip(e.toUpperCase(), this.editions.contains(e), () => flip(this.editions, e)),
            ]),
          ),
        ],
        if (editions && gunList.length > 1) ...[
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              chip('ALL WEAPONS', weapons.isEmpty, () => setState(weapons.clear)),
              for (final g in gunList) chip(g.toUpperCase(), weapons.contains(g), () => flip(weapons, g)),
            ]),
          ),
        ],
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
    return p == null ? '' : '◈ ${fmt(p.round())}';
  }

  List<Widget> _body(AppScope s, Map a, List<String> owned, String Function(String) kindOf) {
    final out = <Widget>[];
    final st = asMap(a['store']);
    final stats = asMap(a['stats']);
    switch (tab) {
      case 'store':
        final subs = [
          if (st['daily'] != null) ('daily', 'Daily'),
          if (st['night'] != null) ('night', 'Night Market'),
          if (st['bundles'] != null) ('bundles', 'Bundles'),
          if (st['accessories'] != null) ('acc', 'Accessories'),
          if (a['calendar'] != null) ('cal', 'Calendar'),
        ];
        out.add(_subTabs(subs));
        List<Map> rows(String k) => asList(st[k]).map(asMap).toList();
        String subOf(List<Map> l, String id, {String cur = 'VP'}) {
          Map x = const {};
          for (final y in l) {
            if ('${y['id']}' == id) {
              x = y;
              break;
            }
          }
          return x.isEmpty ? '' : '${cur == 'VP' ? '◈ ' : ''}${fmt((x['price'] as num?) ?? 0)}${cur == 'KC' ? ' KC' : ''}${x['off'] != null ? '  −${x['off']}%' : ''}';
        }
        switch (sub) {
          case 'daily':
            final left = DateTime.tryParse('${st['dailyEnds'] ?? ''}')?.difference(DateTime.now());
            out.add(_block('Daily Store', left != null && !left.isNegative ? 'RESETS IN ${left.inHours}H ${left.inMinutes % 60}M' : '${st['day'] ?? ''}',
                _grid(s, [for (final x in rows('daily')) x['id']], big: true, sub: (id) => subOf(rows('daily'), id))));
          case 'night':
            out.add(_block('Night Market', '', _grid(s, [for (final x in rows('night')) x['id']], big: true, sub: (id) => subOf(rows('night'), id))));
          case 'bundles':
            out.add(_block('Featured bundles', '', _grid(s, [for (final x in rows('bundles')) x['id']], big: true, sub: (id) => subOf(rows('bundles'), id))));
          case 'acc':
            out.add(_block('Accessories', '', _grid(s, [for (final x in rows('accessories')) x['id']], sub: (id) => subOf(rows('accessories'), id, cur: 'KC'))));
          case 'cal':
            out.add(_block('Store calendar', '${asList(a['calendar']).length} DAYS', _calendar(s, asList(a['calendar']).map(asMap).toList())));
        }
      case 'loadout':
        final gs = asMap(a['gearSnapshot']);
        final subs = [
          if (asList(gs['guns']).isNotEmpty) ('now', 'Current'),
          if (asList(a['gearPresets']).isNotEmpty) ('presets', 'My Gear presets'),
          if (asList(a['loadouts']).isNotEmpty) ('saved', 'Saved loadouts'),
        ];
        out.add(_subTabs(subs));
        if (sub == 'now') out.add(_block('Current loadout', '', _guns(s, asList(gs['guns']).map(asMap).toList())));
        if (sub == 'presets') {
          for (final p in asList(a['gearPresets']).map(asMap)) {
            out.add(_block(p['name'] == null ? 'Preset' : '${p['name']}', '', _guns(s, [for (final e in asMap(p['guns']).entries) {'weapon': asMap(e.value)['weapon'] ?? e.key, ...asMap(e.value)}])));
          }
        }
        if (sub == 'saved') {
          for (final l in asList(a['loadouts']).map(asMap)) {
            out.add(_block('${l['name'] ?? 'Loadout'}', '', _grid(s, [for (final v in asMap(l['slots'] ?? l['items']).values) ...(v is List ? v : [v])].whereType<String>().toList())));
          }
        }
      case 'lists':
        final ratings = asMap(widget.data['ratings']);
        final subs = [
          if (a['priority'] != null) ('priority', 'Priority'),
          if (a['wishlist'] != null) ('wishlist', 'Wishlist'),
          if (a['plans'] != null) ('plans', 'Plans'),
          if (a['favorites'] != null) ('favorites', 'Favorites'),
          if (a['tierLists'] != null) ('tiers', 'Tier lists'),
          if (a['customLists'] != null) ('lists', 'My lists'),
          if (ratings.isNotEmpty) ('ratings', 'Ratings'),
        ];
        out.add(_subTabs(subs));
        switch (sub) {
          case 'priority':
            final l = [for (final x in asList(a['priority'])) '$x'];
            var total = 0;
            for (final x in l) {
              total += (PriceBook.instance.price(x) ?? 0).round();
            }
            out.add(_block('Priority list', '${l.length} · ◈ ${fmt(total)}', _grid(s, l, numbered: true, sub: _price)));
          case 'wishlist':
            final l = [for (final x in asList(a['wishlist'])) '$x'];
            out.add(_tools(s, l));
            out.add(_block('Wishlist', '${l.length}', _grid(s, _apply(s, l), sub: _price)));
          case 'favorites':
            final l = [for (final x in asList(a['favorites'])) '$x'];
            out.add(_tools(s, l));
            out.add(_block('Favorites', '${l.length}', _grid(s, _apply(s, l))));
          case 'plans':
            for (final p in asList(a['plans']).map(asMap)) {
              out.add(_block('${p['name'] ?? 'Plan'}', '', _grid(s, asList(p['items'] ?? p['ids']), numbered: true, sub: _price)));
            }
          case 'tiers':
            for (final t in asList(a['tierLists']).map(asMap)) {
              out.add(_block('${t['name'] ?? 'Tier list'}', '', Column(children: [
                for (final r in asList(t['tiers']).map(asMap))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(
                        width: 44,
                        constraints: const BoxConstraints(minHeight: 44),
                        alignment: Alignment.center,
                        color: _hex('${r['color'] ?? ''}') ?? VColors.red,
                        child: Text('${r['label'] ?? r['name'] ?? ''}', style: VText.d(18, weight: FontWeight.w900, color: VColors.black)),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Wrap(spacing: 4, runSpacing: 4, children: [
                          for (final id in asList(r['items'])) SizedBox(width: 56, height: 40, child: webImage(s.catalog.item('$id').icon)),
                        ]),
                      ),
                    ]),
                  ),
              ])));
            }
          case 'lists':
            for (final l in asList(a['customLists']).map(asMap)) {
              out.add(_block('${l['name'] ?? 'List'}', '${asList(l['items'] ?? l['ids']).length}', _grid(s, asList(l['items'] ?? l['ids']))));
            }
          case 'ratings':
            final r = ratings.entries.toList()..sort((x, y) => ((y.value as num?) ?? 0).compareTo((x.value as num?) ?? 0));
            out.add(_block('Ratings', '${r.length}', _grid(s, [for (final e in r.take(120)) e.key], sub: (id) => '${'★' * ((ratings[id] as num?) ?? 0).round()} ${ratings[id]}')));
        }
      case 'purchases':
        var ps = asList(a['purchases']).map(asMap).toList();
        out.add(TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search purchases', isDense: true)));
        out.add(const SizedBox(height: 6));
        out.add(SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final o in const [('date', 'NEWEST'), ('price', 'PRICE'), ('name', 'A–Z')])
              Padding(padding: const EdgeInsets.only(right: 6), child: CutChip(label: o.$2, selected: (sort == 'edition' ? 'date' : sort) == o.$1, onTap: () => setState(() => sort = o.$1))),
          ]),
        ));
        out.add(const SizedBox(height: 8));
        String nameOf(Map p) => '${p['name'] ?? s.catalog.item('${p['itemId']}').name}';
        if (q.isNotEmpty) ps = ps.where((p) => nameOf(p).toLowerCase().contains(q.toLowerCase())).toList();
        switch (sort) {
          case 'price':
            ps.sort((x, y) => ((y['price'] as num?) ?? 0).compareTo((x['price'] as num?) ?? 0));
          case 'name':
            ps.sort((x, y) => nameOf(x).compareTo(nameOf(y)));
          default:
            ps.sort((x, y) => '${y['date']}'.compareTo('${x['date']}'));
        }
        final total = ps.where((p) => p['currency'] != 'kc').fold<num>(0, (t, p) => t + ((p['price'] as num?) ?? 0));
        out.add(_block('Purchases', '${ps.length} · ◈ ${fmt(total.round())}', Column(children: [
          for (final p in ps.take(150))
            Builder(builder: (context) {
              final it = s.catalog.item('${p['itemId']}');
              final card = it.kind == 'playercards';
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: VColors.panel2, border: Border(left: BorderSide(color: itemColor(it), width: 3))),
                child: Row(children: [
                  SizedBox(width: card ? 40 : 76, height: card ? 60 : 40, child: it.icon.isEmpty ? const SizedBox() : webImage(card && it.icon.isNotEmpty ? it.icon : it.icon, fit: card ? BoxFit.cover : BoxFit.contain)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(nameOf(p), maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700)),
                      Text('${'${p['date']}'.split('T').first}${p['source'] != null ? ' · ${'${p['source']}'.toUpperCase()}' : ''}', style: VText.m(9)),
                    ]),
                  ),
                  Text('${fmt((p['price'] as num?) ?? 0)} ${p['currency'] == 'kc' ? 'KC' : 'VP'}', style: VText.m(11, color: VColors.gold)),
                ]),
              );
            }),
        ])));
      case 'overview':
        final subs = [
          if (stats['rank'] != null || stats['rrHistory'] != null || stats['acts'] != null) ('ranked', 'Ranked'),
          if (stats['matches'] != null) ('matches', 'Matches'),
          if (asMap(stats['combat']).isNotEmpty || stats['premier'] != null) ('agents', 'Agents & maps'),
          if (a['wallet'] != null || a['passes'] != null || a['missions'] != null) ('progress', 'Progress'),
        ];
        out.add(_subTabs(subs));
        switch (sub) {
          case 'ranked':
            final h = asList(stats['rrHistory']).map(asMap).toList();
            if (h.isNotEmpty) {
              out.add(_block('RR history', 'LAST ${h.length} MATCHES', Wrap(spacing: 6, runSpacing: 6, children: [
                for (final x in h)
                  Container(
                    width: 66,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(color: VColors.panel2, border: Border(top: BorderSide(color: ((x['earned'] as num?) ?? 0) >= 0 ? VColors.green : VColors.red, width: 3))),
                    child: Column(children: [
                      if ('${x['icon'] ?? ''}'.isNotEmpty) SizedBox(width: 26, height: 26, child: webImage('${x['icon']}')),
                      Text('${((x['earned'] as num?) ?? 0) >= 0 ? '+' : ''}${x['earned'] ?? 0}', style: VText.d(17, weight: FontWeight.w900, color: ((x['earned'] as num?) ?? 0) >= 0 ? VColors.green : VColors.red)),
                      Text('${x['map'] ?? ''}'.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(7)),
                    ]),
                  ),
              ])));
            }
            final acts = asList(stats['acts']).map(asMap).toList();
            if (acts.isNotEmpty) {
              out.add(_block('Act history', '', Column(children: [
                for (final x in acts)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: SizedBox(width: 34, height: 34, child: '${x['icon'] ?? ''}'.isEmpty ? const Icon(Icons.help_outline) : webImage('${x['icon']}')),
                    title: Text('${x['name']}', style: VText.b(13, weight: FontWeight.w700)),
                    subtitle: Text('${x['tierName'] ?? 'Unranked'}${x['peakName'] != null && x['peakName'] != x['tierName'] ? ' · peak ${x['peakName']}' : ''}', style: VText.m(9)),
                    trailing: Text('${x['wins']}W ${((x['games'] as num?) ?? 0) - ((x['wins'] as num?) ?? 0)}L${(x['games'] as num? ?? 0) > 0 ? ' · ${(((x['wins'] as num? ?? 0) * 100) / (x['games'] as num)).round()}%' : ''}', style: VText.m(10)),
                  ),
              ])));
            }
          case 'matches':
            for (final m in asList(stats['matches']).map(asMap)) {
              final won = m['won'];
              out.add(Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Container(
                  decoration: BoxDecoration(border: Border(left: BorderSide(color: won == true ? VColors.green : won == false ? VColors.red : VColors.muted, width: 4))),
                  child: Stack(children: [
                    if ('${m['mapArt'] ?? ''}'.isNotEmpty) Positioned.fill(child: Opacity(opacity: 0.35, child: webImage('${m['mapArt']}', fit: BoxFit.cover))),
                    Container(
                      padding: const EdgeInsets.all(10),
                      color: VColors.panel.withValues(alpha: 0.75),
                      child: Row(children: [
                        if ('${m['agentIcon'] ?? ''}'.isNotEmpty) SizedBox(width: 40, height: 40, child: webImage('${m['agentIcon']}')),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${m['map'] ?? 'Match'}', style: VText.b(14, weight: FontWeight.w800)),
                            Text('${m['queue'] ?? ''} · ${'${m['date'] ?? ''}'.split('T').first}'.toUpperCase(), style: VText.m(8)),
                          ]),
                        ),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text('${m['score'] ?? ''}', style: VText.b(14, weight: FontWeight.w800)),
                          Text('${m['k']}/${m['d']}/${m['a']} · ${m['acs']} ACS', style: VText.m(9)),
                        ]),
                        if (m['rr'] != null) ...[
                          const SizedBox(width: 8),
                          if ('${m['tierIcon'] ?? ''}'.isNotEmpty) SizedBox(width: 24, height: 24, child: webImage('${m['tierIcon']}')),
                          Text(' ${(m['rr'] as num) >= 0 ? '+' : ''}${m['rr']}', style: VText.d(16, weight: FontWeight.w900, color: (m['rr'] as num) >= 0 ? VColors.green : VColors.red)),
                        ],
                      ]),
                    ),
                  ]),
                ),
              ));
            }
          case 'agents':
            final c = asMap(stats['combat']);
            for (final k in const [('agents', 'Top agents'), ('maps', 'Maps')]) {
              final l = asList(c[k.$1]).map(asMap).toList();
              if (l.isEmpty) continue;
              out.add(_block(k.$2, '', Column(children: [
                for (final x in l)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: '${x['icon'] ?? ''}'.isEmpty ? null : SizedBox(width: 34, height: 34, child: webImage('${x['icon']}')),
                    title: Text('${x['name']}', style: VText.b(13, weight: FontWeight.w700)),
                    subtitle: Text('${x['games']} MATCHES', style: VText.m(8)),
                    trailing: Text('${x['winrate']}% WR · ${x['kd']} K/D', style: VText.m(10)),
                  ),
              ])));
            }
            final p = asMap(stats['premier']);
            if (p.isNotEmpty) out.add(_block('Premier', '${p['name'] ?? ''}', Text('Division ${p['division'] ?? '—'} · ${p['points'] ?? 0} points · ${p['wins'] ?? 0}W–${((p['games'] as num?) ?? 0) - ((p['wins'] as num?) ?? 0)}L', style: VText.b(13))));
          case 'progress':
            final w = asMap(a['wallet']);
            if (w.isNotEmpty) {
              out.add(_block('Wallet', '', _wallet(w, big: true)));
            }
            for (final p in asList(a['passes']).map(asMap)) {
              final lv = (p['level'] as num? ?? 0), max = (p['levels'] as num? ?? 0);
              out.add(_block('${p['name'] ?? 'Battle pass'}', 'LEVEL $lv${max > 0 ? ' / $max' : ''}', LinearProgressIndicator(value: max == 0 ? 0 : (lv / max).clamp(0, 1).toDouble(), minHeight: 6, color: VColors.red, backgroundColor: VColors.panel2)));
            }
            final ms = asList(a['missions']).map(asMap).toList();
            if (ms.isNotEmpty) {
              out.add(_block('Missions', '${ms.where((m) => m['done'] == true).length}/${ms.length} DONE', Column(children: [
                for (final m in ms)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(child: Text('${m['title']}', style: VText.b(12, weight: FontWeight.w700))),
                        Text(m['done'] == true ? '✓ DONE' : '${m['progress']}/${m['target']}', style: VText.m(9)),
                      ]),
                      const SizedBox(height: 3),
                      LinearProgressIndicator(
                          value: m['done'] == true ? 1 : ((m['target'] as num? ?? 0) == 0 ? 0 : ((m['progress'] as num? ?? 0) / (m['target'] as num)).clamp(0, 1).toDouble()),
                          minHeight: 4,
                          color: m['done'] == true ? VColors.green : VColors.red,
                          backgroundColor: VColors.panel2),
                    ]),
                  ),
              ])));
            }
        }
        if (subs.isEmpty) out.add(const Padding(padding: EdgeInsets.all(30), child: Center(child: Muted('Nothing shared on Home. Try another tab.'))));
      case 'bundles':
        final all = _bundles(s, a, owned);
        final subs = [('some', 'Owned some'), ('complete', 'Complete'), ('bought', 'Bought')].where((x) => all.any((b) => _bundleIn(b, x.$1))).toList();
        out.add(_subTabs(subs));
        final l = all.where((b) => _bundleIn(b, sub) && (q.isEmpty || b.$1.name.toLowerCase().contains(q.toLowerCase()))).toList();
        out.add(TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search bundles', isDense: true)));
        out.add(const SizedBox(height: 8));
        out.add(_block('Bundles', '${l.length}', Column(children: [
          for (final b in l)
            InkWell(
              onTap: () => openBundle(context, b.$1.id),
              child: Container(
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(color: VColors.panel2, border: Border.all(color: b.$2 == b.$3 && b.$3 > 0 ? VColors.green : VColors.line)),
                child: Row(children: [
                  SizedBox(width: 130, height: 64, child: b.$1.icon.isEmpty ? const SizedBox() : webImage(b.$1.hero.isNotEmpty ? b.$1.hero : b.$1.icon, fit: BoxFit.cover)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(b.$1.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      if (b.$3 > 0)
                        LinearProgressIndicator(value: b.$2 / b.$3, minHeight: 4, color: b.$2 == b.$3 ? VColors.green : VColors.red, backgroundColor: VColors.panel),
                      const SizedBox(height: 2),
                      Text([if (b.$3 > 0) '${b.$2}/${b.$3} SKINS OWNED', if (b.$4) 'BOUGHT'].join(' · '), style: VText.m(8, color: b.$4 ? VColors.gold : VColors.muted)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                ]),
              ),
            ),
        ])));
      default:
        final k = _kinds.firstWhere((k) => k.$1 == tab);
        final all = owned.where((id) => k.$3.contains(kindOf(id)) && !s.catalog.item(id).isDefault).toList();
        out.add(_tools(s, all, editions: k.$1 == 'skins'));
        final l = _apply(s, all);
        out.add(_block(k.$2, '${l.length}${l.length != all.length ? ' OF ${all.length}' : ''}', _grid(s, l, tall: k.$1 == 'cards', sub: k.$1 == 'skins' ? _price : null)));
    }
    return out;
  }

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

  Widget _wallet(Map w, {bool big = false}) {
    Widget one(String icon, String value, String label, Color color) => Container(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: big ? 10 : 6),
          decoration: BoxDecoration(color: const VColor(0xB30A0F15), border: Border.all(color: color.withValues(alpha: 0.4))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: big ? 26 : 18, height: big ? 26 : 18, child: webImage(icon)),
            const SizedBox(width: 6),
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(value, style: VText.d(big ? 20 : 15, weight: FontWeight.w900)),
              Text(label, style: VText.m(7, color: color)),
            ]),
          ]),
        );
    return Wrap(spacing: 6, runSpacing: 6, children: [
      if (w['vp'] != null) one(kVpIcon, fmt(w['vp'] ?? 0), 'VALORANT POINTS', VColors.red),
      if (w['rad'] != null) one(kRadIcon, fmt(w['rad'] ?? 0), 'RADIANITE', const VColor(0xFF7FE0D0)),
      if (w['kc'] != null) one(kKcIcon, fmt(w['kc'] ?? 0), 'KINGDOM CREDITS', VColors.gold),
    ]);
  }

  Widget _guns(AppScope s, List<Map> guns) {
    if (guns.isEmpty) return const Muted('Empty.', size: 12);
    return Column(children: [
      for (final g in guns)
        Builder(builder: (context) {
          final it = s.catalog.item('${g['skin'] ?? ''}'.toLowerCase());
          final ci = it.chromas.indexWhere((c) => c.id.toLowerCase() == '${g['chroma'] ?? ''}'.toLowerCase());
          final art = ci > 0 && it.chromas[ci].render.isNotEmpty ? it.chromas[ci].render : it.icon;
          final b = '${g['buddy'] ?? ''}'.isEmpty ? null : s.catalog.item('${g['buddy']}'.contains(':') ? '${g['buddy']}' : 'buddies:${g['buddy']}');
          return Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: VColors.panel2, border: Border(bottom: BorderSide(color: itemColor(it), width: 3))),
            child: Row(children: [
              SizedBox(width: 120, height: 44, child: art.isEmpty ? const Icon(Icons.gps_fixed, color: VColors.muted) : webImage(art)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(it.known && !it.isDefault ? it.name : 'Standard', style: VText.b(13, weight: FontWeight.w700)),
                  Text('${it.weapon.isNotEmpty ? it.weapon : g['weapon'] ?? ''}${ci > 0 ? ' · variant ${ci + 1}' : ''}'.toUpperCase(), style: VText.m(8)),
                ]),
              ),
              if (b != null && b.icon.isNotEmpty) SizedBox(width: 28, height: 28, child: webImage(b.icon)),
            ]),
          );
        }),
    ]);
  }

  Widget _calendar(AppScope s, List<Map> cal) {
    if (cal.isEmpty) return const Muted('No days yet.', size: 12);
    final byDay = {for (final d in cal) '${d['day']}'.substring(0, 10): d};
    final months = {for (final d in cal) '${d['day']}'.substring(0, 7)}.toList()..sort((a, b) => b.compareTo(a));
    final m = calMonth != null && months.contains(calMonth) ? calMonth! : months.first;
    final y = int.parse(m.substring(0, 4)), mo = int.parse(m.substring(5, 7));
    final first = DateTime.utc(y, mo, 1), days = DateTime.utc(y, mo + 1, 0).day, lead = (first.weekday + 6) % 7;
    final mi = months.indexOf(m);
    final sel = calDay != null ? byDay[calDay] : null;
    const names = ['JANUARY', 'FEBRUARY', 'MARCH', 'APRIL', 'MAY', 'JUNE', 'JULY', 'AUGUST', 'SEPTEMBER', 'OCTOBER', 'NOVEMBER', 'DECEMBER'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        IconButton(onPressed: mi + 1 < months.length ? () => setState(() => calMonth = months[mi + 1]) : null, icon: const Icon(Icons.chevron_left)),
        Expanded(child: Center(child: Text('${names[mo - 1]} $y', style: VText.d(18, weight: FontWeight.w900)))),
        IconButton(onPressed: mi > 0 ? () => setState(() => calMonth = months[mi - 1]) : null, icon: const Icon(Icons.chevron_right)),
      ]),
      GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 3,
        crossAxisSpacing: 3,
        childAspectRatio: 0.8,
        children: [
          for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S']) Center(child: Text(d, style: VText.m(9))),
          for (var i = 0; i < lead; i++) const SizedBox(),
          for (var day = 1; day <= days; day++)
            Builder(builder: (context) {
              final key = '$m-${day.toString().padLeft(2, '0')}';
              final o = byDay[key];
              return InkWell(
                onTap: o == null ? null : () => setState(() => calDay = calDay == key ? null : key),
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(color: calDay == key ? VColors.red.withValues(alpha: 0.2) : VColors.panel2, border: Border.all(color: calDay == key ? VColors.red : VColors.line)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('$day', style: VText.m(8, color: o == null ? VColors.dim : VColors.text)),
                    if (o != null)
                      Expanded(
                        child: GridView.count(
                          crossAxisCount: 2,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: EdgeInsets.zero,
                          children: [for (final id in asList(o['daily']).take(4)) webImage(s.catalog.item('$id').icon)],
                        ),
                      ),
                  ]),
                ),
              );
            }),
        ],
      ),
      const SizedBox(height: 10),
      if (sel != null) ...[
        Text(calDay!, style: VText.m(10)),
        const SizedBox(height: 6),
        _grid(s, asList(sel['daily']), big: true, sub: _price),
        if (sel['night'] != null) ...[const SizedBox(height: 8), Text('NIGHT MARKET', style: VText.m(10)), const SizedBox(height: 6), _grid(s, asList(sel['night']))],
      ] else
        const Muted('Tap a day to see its store.', size: 11),
    ]);
  }

  Color? _hex(String h) {
    final v = int.tryParse(h.replaceFirst('#', ''), radix: 16);
    return v == null ? null : Color(0xFF000000 | v);
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
