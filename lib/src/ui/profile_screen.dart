import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/tab_layout.dart';
import '../data/bridge.dart' show priceOf;
import '../data/catalog.dart';
import '../data/game_content.dart' show ContractDef;
import '../data/pass_book.dart';
import '../data/cloud.dart';
import '../engine/engine.dart' show fmt;
import 'profile_tools.dart';
import 'profiles.dart';
import 'cosmetics.dart';
import 'riot_screens.dart';
import 'shell_tabs.dart';
import '../data/perf.dart' show minigamesOn;
import 'tab_host.dart';
import 'collectors.dart' show CollectorProfile, collectorPic, MyCollectorButton;
import 'person.dart' show bgOf;
import 'profile_picture.dart' show myBackground, myPicture;
import '../riot/riot_client.dart' show RiotAccount;
import 'skin_sheets.dart';
import 'admin_screen.dart' show BadgesView;
import 'player_profile.dart' show openPlayerProfile, PlayerProfileScreen;
import 'share_profile_screen.dart';
import '../data/identity.dart';
import 'profile_tools.dart' show RankPair;
import 'theme.dart';
import 'widgets.dart';
import 'my_info_screen.dart';
import 'net_image.dart';
import 'server_status_screen.dart';
import 'stats_screen.dart';

/// Profile: My Info (with the overview) · Purchases · Riot accounts · Server status. On phones the tabs sit
/// above the dock like the other pages.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.visible = true, this.only});

  /// 34.0: just this tab, shown on another page.
  final String? only;
  final bool visible;
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late String tab = widget.only ?? TabLayout.start('Profile', 'myinfo');

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final riot = riotLive(s) ? s.riot.active : null;
      final tabs = TabLayout.arrange(context, 'Profile', [
        ('myinfo', 'MY INFO', Icons.person_outline),
        // 17.0: your own Riot profile, the way others see it.
        if (riot != null) ('riot', 'RIOT PROFILE', Icons.badge_outlined),
        // 18.0: your badges, and the one you show.
        if (s.cloud.user != null) ('badges', 'BADGES', Icons.military_tech_outlined),
        ('stats', 'STATISTICS', Icons.bar_chart),
        // 11.0.1: the tracker.gg-style stats, next to Statistics.
        ('advanced', 'ADVANCED STATS', Icons.insights),
        ('matches', 'MATCHES', Icons.sports_esports_outlined),
        ('tools', 'RANK & TOOLS', Icons.military_tech_outlined),
        ('purchases', 'PURCHASES', Icons.receipt_long_outlined),
        // 34.0: your collector profile, next to your Riot accounts.
        if (s.cloud.user != null && minigamesOn()) ('collector', 'COLLECTOR PROFILE', Icons.style_outlined),
        ('accounts', 'RIOT ACCOUNTS', Icons.switch_account_outlined),
        ('servers', 'SERVER STATUS', Icons.dns_outlined),
      ], (t) => TabInfo(t.$1, t.$2, t.$3), make: (t) => (t.id, t.label.toUpperCase(), t.icon));
      if (tab.contains(':') && !tabs.any((t) => t.$1 == tab)) tab = tabs.first.$1;
      final Widget body = switch (tab) {
        _ when tab.contains(':') => TabHost(tab),
        'collector' when s.cloud.username.isNotEmpty && minigamesOn() => CollectorProfile(key: ValueKey('me ${s.cloud.username}'), username: s.cloud.username, embedded: true),
        'purchases' => const PurchasesView(),
        'accounts' => const _AccountsTab(),
        'servers' => ServerStatusScreen(embedded: true, region: riot?.region),
        'matches' => const MyInfoTab(matches: true),
        'stats' => const StatisticsView(),
        'advanced' => StatsScreen(visible: widget.visible),
        'tools' => const ProfileToolsView(),
        'badges' => const BadgesView(),
        'riot' when riot != null => PlayerProfileScreen(
            key: ValueKey(riot.puuid),
            puuid: riot.puuid,
            name: riot.gameName,
            tag: riot.tagLine,
          ),
        _ => MyInfoTab(top: _overview(context, s, riot), onOpenMatches: () => setState(() => tab = 'matches')),
      };
      if (widget.only != null) return body;
      if (ShellTabs.bottom(context)) {
        ShellTabs.publish('Profile', [
          TabRowSpec([for (final t in tabs) TabEntry(t.$1, t.$1 == 'accounts' ? 'Accounts' : t.$1 == 'collector' ? 'Collector' : t.$1 == 'servers' ? 'Servers' : t.$1 == 'myinfo' ? 'My Info' : t.$1 == 'tools' ? 'Rank' : t.$1 == 'stats' ? 'Stats' : t.$1 == 'advanced' ? 'Advanced' : t.$1 == 'riot' ? 'Riot' : t.$1 == 'badges' ? 'Badges' : t.$2[0] + t.$2.substring(1).toLowerCase(), t.$3)], tab,
              (id) => setState(() => tab = id)),
        ]);
        return body;
      }
      ShellTabs.publish('Profile', const []);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), children: [
            for (final t in tabs)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  avatar: Icon(t.$3, size: 16, color: tab == t.$1 ? VColors.white : VColors.muted),
                  showCheckmark: false,
                  label: Text(t.$2),
                  selected: tab == t.$1,
                  onSelected: (_) => setState(() => tab = t.$1),
                ),
              ),
          ]),
        ),
        Expanded(child: body),
      ]);
    });
  }

  /// The overview part of My Info: your name and your collection counts.
  List<Widget> _overview(BuildContext context, AppScope s, RiotAccount? riot) {
    final d = s.data;
    Widget stat(String label, String value) => Expanded(child: StatTile(value, label));
    return [
      ScreenTitle(riot?.gameName ?? (d.name.isEmpty ? 'Profile' : d.name), eyebrow: riot != null ? 'riot · ${riot.riotId}' : 'profile',
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            const MyCollectorButton(),
            IconButton(tooltip: 'Share profile', icon: const Icon(Icons.ios_share, color: VColors.muted), onPressed: () => openShareProfile(context)),
            if (riotLive(s))
              IconButton(
                tooltip: 'My player profile and tracker.gg',
                icon: const Icon(Icons.person_search_outlined, color: VColors.muted),
                onPressed: () {
                  final a = s.riot.active!;
                  final i = a.riotId.lastIndexOf('#');
                  openPlayerProfile(context, puuid: a.puuid, name: i < 0 ? a.riotId : a.riotId.substring(0, i), tag: i < 0 ? '' : a.riotId.substring(i + 1));
                },
              ),
            IconButton(tooltip: 'Edit VALOWISH name', icon: const Icon(Icons.edit_outlined, color: VColors.muted), onPressed: () async {
              final v = await askText(context, title: 'YOUR NAME', initial: d.name);
              if (v != null) d.setName(v);
            }),
          ])),
      if (riot != null) ...[
        Builder(builder: (context) {
          WidgetsBinding.instance.addPostFrameCallback((_) => Identities.refresh(s));
          s.catalog.ensure('playercards');
          s.catalog.ensure('playertitles');
          final ident = Identities.of(s, riot.puuid);
          final card = ident.card.isEmpty ? null : s.catalog.item('playercards:${ident.card}');
          final title = ident.title.isEmpty ? null : s.catalog.item('playertitles:${ident.title}');
          return CutClip(
            cut: 14,
            child: SizedBox(
              height: 118,
              child: Stack(fit: StackFit.expand, children: [
                if (card != null && card.known && card.hero.isNotEmpty) webImage(card.hero, fit: BoxFit.cover) else const ColoredBox(color: VColors.panel2),
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColor(0xF00A0F15), VColor(0x660A0F15)]))),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(border: Border.all(color: VColors.red, width: 2)),
                      child: card != null && card.known && card.small.isNotEmpty ? webImage(card.small, fit: BoxFit.cover) : const Icon(Icons.person, size: 40, color: VColors.muted),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text.rich(TextSpan(children: [
                          TextSpan(text: riot.gameName.toUpperCase(), style: VText.d(24, weight: FontWeight.w900)),
                          TextSpan(text: ' #${riot.riotId.split('#').last}', style: VText.b(13, color: VColors.muted)),
                        ]), maxLines: 1, overflow: TextOverflow.ellipsis),
                        if (title != null && title.known) Text(title.name, style: VText.b(12, color: VColors.gold)),
                        Text([if (ident.level > 0) 'LEVEL ${ident.level}', riot.region.toUpperCase()].join(' · '), style: VText.m(10)),
                      ]),
                    ),
                    RankPair(puuid: riot.puuid, size: 30),
                  ]),
                ),
              ]),
            ),
          );
        }),
        const SizedBox(height: 10),
      ] else ...[
        // 35.0: your VALOWISH picture and background.
        CutClip(
          cut: 14,
          child: SizedBox(
            height: 132,
            child: Stack(fit: StackFit.expand, children: [
              const ColoredBox(color: Color(0xFF10151C)),
              bgOf(context, myBackground(s)),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColor(0xE00A0F15), VColor(0x4D0A0F15)]))),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  collectorPic(s, myPicture(s), size: 88, border: VColors.red),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(valowishName(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(28, weight: FontWeight.w900, color: Colors.white)),
                      if (s.cloud.username.isNotEmpty && s.cloud.displayName.isNotEmpty) Text('@${s.cloud.username}', style: VText.b(14, color: Colors.white70)),
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 10),
      ],
      Row(children: [
        stat('OWNED', fmt(d.owned.length)),
        const SizedBox(width: 8),
        stat('WISHLIST', fmt(d.wishlist.length)),
        const SizedBox(width: 8),
        stat('FAVORITES', fmt(d.favorites.length)),
      ]),
    ];
  }
}


/// Purchases: the ones VALOWISH saw on your Riot account plus the ones you recorded.
/// Which store a purchase came from: daily, accessories, night, bundles or other.
String purchaseStoreOf(Map r, Item it) {
  final src = '${r['source'] ?? ''}';
  if (src == 'night' || src == 'accessories' || src == 'battlepass') return src;
  if ('${r['itemId'] ?? ''}'.startsWith('battlepass:')) return 'battlepass';
  if (src == 'bundle' || src == 'bundles' || it.kind == 'bundles') return 'bundles';
  if (src == 'daily' || '${r['storeDate'] ?? ''}'.isNotEmpty) return 'daily';
  return 'other';
}

const kPurchaseStores = [
  ('all', 'ALL', Icons.receipt_long_outlined, VColors.text),
  ('daily', 'DAILY STORE', Icons.storefront, VColors.red),
  ('accessories', 'ACCESSORIES', Icons.style_outlined, VColors.gold),
  ('night', 'NIGHT MARKET', Icons.nightlight_round, VColors.violet),
  ('bundles', 'BUNDLES', Icons.inventory_2_outlined, VColor(0xFF4AA3DF)),
  ('battlepass', 'BATTLE PASS', Icons.military_tech_outlined, VColor(0xFF6FD27C)),
  ('other', 'OTHER', Icons.more_horiz, VColors.muted),
];

const kMonthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Monday 00:00 of this week (local time).
DateTime startOfWeek(DateTime now) => DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));

/// Purchase history: Profile → Purchases and Store → Purchases.
class PurchasesView extends StatefulWidget {
  const PurchasesView({super.key, this.initialStore = 'all'});
  final String initialStore;
  @override
  State<PurchasesView> createState() => _PurchasesViewState();
}

class _PurchasesViewState extends State<PurchasesView> {
  bool _checked = false;
  late String store = widget.initialStore;
  String q = '', source = 'all', period = 'all', sort = 'newest';
  final Set<String> kinds = {}, editions = {};
  bool byMonth = true;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final riot = riotLive(s) ? s.riot.active : null;
    if (riot != null && !_checked && !riot.needsSignIn) {
      _checked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => s.riot.loadOwnedExtras(s.catalog));
    }
    final detected = riot == null ? const <Map<String, dynamic>>[] : s.riot.detectedFor(riot.puuid);
    final recorded = d.purchases;
    // One list, newest first. A purchase you recorded that Riot also showed is listed once.
    final rows = <({DateTime date, Map<String, dynamic> r, bool fromRiot})>[];
    for (final r in recorded) {
      // Purchases VALOWISH saw on your Riot account are saved (and synced) with ids starting "riot-".
      rows.add((date: DateTime.tryParse('${r['date']}') ?? DateTime(2000), r: r, fromRiot: '${r['id']}'.startsWith('riot-')));
    }
    for (final r in detected) {
      final dt = DateTime.tryParse('${r['date']}') ?? DateTime(2000);
      final dup = recorded.any((x) => x['itemId'] == r['itemId'] && ((DateTime.tryParse('${x['date']}') ?? DateTime(2000)).difference(dt).inDays.abs() <= 2));
      if (!dup) rows.add((date: dt, r: r, fromRiot: true));
    }
    rows.sort((a, b) => b.date.compareTo(a.date));
    // Filters.
    final now = DateTime.now();
    final query = q.toLowerCase();
    final shown = rows.where((x) {
      final it = s.catalog.item('${x.r['itemId']}');
      if (store != 'all' && purchaseStoreOf(x.r, it) != store) return false;
      if (source == 'riot' && !x.fromRiot) return false;
      if (source == 'recorded' && (x.fromRiot || (x.r['logged'] == true && !'${x.r['id']}'.startsWith('riot-')))) return false;
      if (source == 'logged' && x.r['logged'] != true) return false;
      if (kinds.isNotEmpty && !kinds.contains(it.kind)) return false;
      if (editions.isNotEmpty && !editions.contains(it.editionInfo?.name ?? '')) return false;
      final dt = x.date.toLocal();
      if (period == 'month' && (dt.year != now.year || dt.month != now.month)) return false;
      if (period == '30' && now.difference(dt).inDays > 30) return false;
      if (period == 'year' && dt.year != now.year) return false;
      if (period.startsWith('y:') && '${dt.year}' != period.substring(2)) return false;
      if (period == 'week' && dt.isBefore(startOfWeek(now))) return false;
      if (period.startsWith('ym:') && '${dt.year}-${dt.month.toString().padLeft(2, '0')}' != period.substring(3)) return false;
      if (query.isNotEmpty && !'${x.r['name'] ?? it.name} ${it.weapon}'.toLowerCase().contains(query)) return false;
      return true;
    }).toList();
    num priceOfRow(({DateTime date, Map<String, dynamic> r, bool fromRiot}) x) => (x.r['price'] as num?) ?? -1;
    String nameOf(({DateTime date, Map<String, dynamic> r, bool fromRiot}) x) => '${x.r['name'] ?? s.catalog.item('${x.r['itemId']}').name}';
    switch (sort) {
      case 'oldest':
        shown.sort((a, b) => a.date.compareTo(b.date));
      case 'price-desc':
        shown.sort((a, b) => priceOfRow(b).compareTo(priceOfRow(a)));
      case 'price-asc':
        shown.sort((a, b) => priceOfRow(a).compareTo(priceOfRow(b)));
      case 'name':
        shown.sort((a, b) => nameOf(a).compareTo(nameOf(b)));
      case 'edition':
        shown.sort((a, b) => (s.catalog.item('${b.r['itemId']}').editionInfo?.rank ?? -1).compareTo(s.catalog.item('${a.r['itemId']}').editionInfo?.rank ?? -1));
    }
    num spent = 0, kc = 0;
    num logged = 0;
    for (final x in shown) {
      if (x.r['logged'] == true && x.r['currency'] != 'kc') logged += (x.r['price'] as num?) ?? 0;
      if (x.r['currency'] == 'kc') {
        kc += (x.r['price'] as num?) ?? 0;
      } else {
        spent += (x.r['price'] as num?) ?? 0;
      }
    }
    final years = {for (final x in rows) x.date.toLocal().year}.toList()..sort((a, b) => b.compareTo(a));
    final kindsHere = {for (final x in rows) s.catalog.item('${x.r['itemId']}').kind}.where((k) => k.isNotEmpty).toList();
    final editionsHere = {for (final x in rows) s.catalog.item('${x.r['itemId']}').editionInfo?.name}.whereType<String>().toList()
      ..sort((a, b) => (editionNamed(a)?.rank ?? 0).compareTo(editionNamed(b)?.rank ?? 0));
    final filtered = store != 'all' || source != 'all' || period != 'all' || kinds.isNotEmpty || editions.isNotEmpty || q.isNotEmpty;
    Widget chip(String label, bool on, VoidCallback tap) => Padding(
          padding: const EdgeInsets.only(right: 6, bottom: 6),
          child: FilterChip(label: Text(label), selected: on, showCheckmark: false, onSelected: (_) => setState(tap)),
        );
    final list = <Widget>[];
    String? month;
    for (final x in shown.take(300)) {
      final m = '${x.date.toLocal().year}-${x.date.toLocal().month.toString().padLeft(2, '0')}';
      if (byMonth && (sort == 'newest' || sort == 'oldest') && m != month) {
        month = m;
        final inMonth = shown.where((y) => '${y.date.toLocal().year}-${y.date.toLocal().month.toString().padLeft(2, '0')}' == m && y.r['currency'] != 'kc');
        list.add(Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
          child: Row(children: [
            Expanded(child: Text(_monthName(x.date.toLocal()), style: VText.d(16, weight: FontWeight.w900))),
            Text(vpText(inMonth.fold<num>(0, (a, y) => a + ((y.r['price'] as num?) ?? 0))), style: VText.m(10, color: VColors.gold)),
          ]),
        ));
      }
      list.add(Padding(padding: const EdgeInsets.only(bottom: 6), child: _PurchaseRow(r: x.r, fromRiot: x.fromRiot, date: x.date)));
    }
    // Per store: count and VP, over every purchase (not just the filtered ones).
    final perStore = <String, (int, num)>{};
    for (final x in rows) {
      final k = purchaseStoreOf(x.r, s.catalog.item('${x.r['itemId']}'));
      final vp = x.r['currency'] == 'kc' ? 0 : ((x.r['price'] as num?) ?? 0);
      for (final key in ['all', k]) {
        final c = perStore[key] ?? (0, 0);
        perStore[key] = (c.$1 + 1, c.$2 + vp);
      }
    }
    // VP spent this week (from Monday), this month and this year.
    num thisMonth = 0, thisWeek = 0, thisYear = 0;
    final weekStart = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));
    for (final x in rows) {
      if (x.r['currency'] == 'kc') continue;
      final dt = x.date.toLocal();
      final v = (x.r['price'] as num?) ?? 0;
      if (dt.year == now.year) thisYear += v;
      if (dt.year == now.year && dt.month == now.month) thisMonth += v;
      if (!dt.isBefore(weekStart)) thisWeek += v;
    }
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final totalVp = (perStore['all'] ?? (0, 0)).$2;
    Widget storeTile((String, String, IconData, Color) k) {
      final on = store == k.$1;
      final c = perStore[k.$1] ?? (0, 0);
      final share = k.$1 == 'all' || totalVp <= 0 ? null : c.$2 / totalVp;
      return Material(
        color: on ? k.$4.withValues(alpha: 0.16) : VColors.panel,
        shape: cutShape(cut: 9, side: BorderSide(color: on ? k.$4 : VColors.line, width: on ? 1.5 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => store = k.$1),
          child: SizedBox(
            height: 74,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(color: k.$4.withValues(alpha: on ? 0.3 : 0.14), shape: cutShape(cut: 6)),
                  child: Icon(k.$3, size: 19, color: k.$4),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(k.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(14, weight: FontWeight.w900, color: on ? VColors.text : VColors.dim)),
                    Text('${fmt(c.$2)} VP', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(16, weight: FontWeight.w800, color: c.$2 > 0 ? VColors.gold : VColors.muted)),
                    Text('${c.$1} PURCHASE${c.$1 == 1 ? '' : 'S'}${share == null || share == 0 ? '' : ' · ${(share * 100).round()}%'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(10, color: VColors.text)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    // Where the VP went: one bar split by store.
    Widget shareBar() {
      final parts = [for (final k in kPurchaseStores) if (k.$1 != 'all' && (perStore[k.$1]?.$2 ?? 0) > 0) (k, perStore[k.$1]!.$2)];
      if (parts.isEmpty || totalVp <= 0) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(height: 10, child: Row(children: [for (final p in parts) Expanded(flex: (p.$2 * 1000 / totalVp).round().clamp(1, 1000), child: ColoredBox(color: p.$1.$4))])),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 12, runSpacing: 4, children: [
            for (final p in parts)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 8, height: 8, color: p.$1.$4),
                const SizedBox(width: 5),
                Text('${p.$1.$2} ${(p.$2 * 100 / totalVp).round()}%', style: VText.m(10, color: VColors.text)),
              ]),
          ]),
        ]),
      );
    }

    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
      Row(children: [
        Text('// ', style: VText.m(11, color: VColors.red)),
        Expanded(child: Text('PURCHASE HISTORY', style: VText.d(24, weight: FontWeight.w900))),
        if (riot != null)
          s.riot.extrasBusy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : IconButton(tooltip: 'Check my Riot account', icon: const Icon(Icons.refresh, color: VColors.muted), onPressed: () => s.riot.checkPurchases(s.catalog)),
      ]),
      const SizedBox(height: 6),
      // Totals: logged purchases count too.
      Row(children: [
        Expanded(child: StatTile(vpText(spent), filtered ? 'SPENT · SHOWN' : 'SPENT IN TOTAL', color: VColors.gold)),
        const SizedBox(width: 6),
        Expanded(child: StatTile('${shown.length}', filtered ? 'OF ${rows.length} PURCHASES' : 'PURCHASES')),
        const SizedBox(width: 6),
        Expanded(child: StatTile(vpText(thisMonth), 'THIS MONTH')),
        if (wide) ...[
          const SizedBox(width: 6),
          Expanded(child: StatTile(vpText(thisWeek), 'THIS WEEK')),
          const SizedBox(width: 6),
          Expanded(child: StatTile(vpText(thisYear), 'THIS YEAR ${now.year}')),
          const SizedBox(width: 6),
          Expanded(child: StatTile(spent > 0 ? vpText((spent / shown.where((x) => x.r['currency'] != 'kc').length.clamp(1, 1 << 30)).round()) : '—', 'AVERAGE')),
          if (kc > 0) ...[const SizedBox(width: 6), Expanded(child: StatTile('${fmt(kc)} KC', 'KINGDOM CREDITS'))],
        ],
      ]),
      if (!wide) ...[
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: StatTile(vpText(thisWeek), 'THIS WEEK')),
          const SizedBox(width: 6),
          Expanded(child: StatTile(vpText(thisYear), 'THIS YEAR ${now.year}')),
        ]),
      ],
      if (logged > 0 || (!wide && kc > 0))
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text([if (logged > 0) '${vpText(logged)} OF IT LOGGED BY HAND', if (!wide && kc > 0) '${fmt(kc)} KC'].join(' · '), style: VText.m(9)),
        ),
      const SizedBox(height: 10),
      Text('BY STORE', style: VText.m(10, color: VColors.text, spacing: 1.5)),
      const SizedBox(height: 6),
      LayoutBuilder(builder: (context, box) {
        // Every store fits on one or two rows, each tile wide enough for its text.
        final n = kPurchaseStores.length;
        final perRow = (box.maxWidth / 170).floor().clamp(2, n);
        final rows = (n / perRow).ceil();
        final cols = (n / rows).ceil();
        final w = (box.maxWidth - 6 * (cols - 1)) / cols;
        return Wrap(spacing: 6, runSpacing: 6, children: [for (final k in kPurchaseStores) SizedBox(width: w, child: storeTile(k))]);
      }),
      shareBar(),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: () => logPurchaseDialog(context),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('LOG A PURCHASE'),
      ),
      const SizedBox(height: 8),
      if (riot != null)
        Muted(s.riot.watching(riot.puuid)
            ? 'Items that appear on ${riot.riotId} are added here automatically. Riot doesn\'t share older purchases, so they start from when VALOWISH first read this account.'
            : 'VALOWISH starts watching ${riot.riotId} now: anything you buy in the game from here on shows up automatically.', size: 11)
      else
        const Muted('Sign in with Riot and the things you buy in the game show up here by themselves. Purchases you confirm in the Daily Store show up too.', size: 11),
      const SizedBox(height: 10),
      if (rows.isNotEmpty) ...[
        TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search purchases', isDense: true),
          onChanged: (v) => setState(() => q = v.trim()),
        ),
        const SizedBox(height: 8),
        // Periods wrap on their own lines; the sort sits on its own row so it never covers them.
        Wrap(children: [
          for (final p in [('all', 'All time'), ('week', 'This week'), ('month', 'This month'), ('30', 'Last 30 days'), ('year', 'This year'), for (final y in years) ('y:$y', '$y')])
            chip(p.$2, period == p.$1 || (p.$1.startsWith('y:') && period.startsWith('ym:${p.$1.substring(2)}')), () => period = p.$1),
        ]),
        // A year picked: its months (only months with purchases).
        if (period.startsWith('y:') || period.startsWith('ym:'))
          Builder(builder: (context) {
            final y = period.startsWith('y:') ? period.substring(2) : period.substring(3, 7);
            final months = {for (final x in rows) if ('${x.date.toLocal().year}' == y) x.date.toLocal().month}.toList()..sort();
            return Wrap(children: [
              Padding(padding: const EdgeInsets.only(right: 6, top: 8), child: Text('$y ·', style: VText.m(10))),
              chip('Whole year', period == 'y:$y', () => period = 'y:$y'),
              for (final m in months) chip(kMonthShort[m - 1], period == 'ym:$y-${m.toString().padLeft(2, '0')}', () => period = 'ym:$y-${m.toString().padLeft(2, '0')}'),
            ]);
          }),
        Row(children: [
          Text('SORT', style: VText.m(10)),
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            tooltip: 'Sort',
            initialValue: sort,
            onSelected: (v) => setState(() => sort = v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'newest', child: Text('Newest first')),
              PopupMenuItem(value: 'oldest', child: Text('Oldest first')),
              PopupMenuItem(value: 'price-desc', child: Text('Price: high to low')),
              PopupMenuItem(value: 'price-asc', child: Text('Price: low to high')),
              PopupMenuItem(value: 'name', child: Text('Name A–Z')),
              PopupMenuItem(value: 'edition', child: Text('Tier')),
            ],
            child: Chip(
              avatar: const Icon(Icons.sort, size: 16, color: VColors.red),
              label: Text(switch (sort) {
                'oldest' => 'OLDEST FIRST',
                'price-desc' => 'PRICE HIGH → LOW',
                'price-asc' => 'PRICE LOW → HIGH',
                'name' => 'NAME A–Z',
                'edition' => 'TIER',
                _ => 'NEWEST FIRST',
              }),
            ),
          ),
        ]),
        Wrap(children: [
          chip('All sources', source == 'all', () => source = 'all'),
          chip('From Riot', source == 'riot', () => source = 'riot'),
          chip('Recorded', source == 'recorded', () => source = 'recorded'),
          chip('Logged by hand', source == 'logged', () => source = 'logged'),
          for (final k in kindsHere) chip(kKindNames[k] ?? k, kinds.contains(k), () => kinds.contains(k) ? kinds.remove(k) : kinds.add(k)),
          for (final e in editionsHere) chip(e, editions.contains(e), () => editions.contains(e) ? editions.remove(e) : editions.add(e)),
          chip('Group by month', byMonth, () => byMonth = !byMonth),
          if (filtered)
            ActionChip(
              avatar: const Icon(Icons.close, size: 14),
              label: const Text('Clear'),
              onPressed: () => setState(() {
                store = 'all';
                source = 'all';
                period = 'all';
                kinds.clear();
                editions.clear();
              }),
            ),
        ]),
      ],
      if (rows.isEmpty) const Muted('No purchases yet. LOG A PURCHASE adds ones VALOWISH didn\'t record.') else if (shown.isEmpty) const Muted('No purchases match these filters.'),
      ...list,
    ]);
  }
}

String _monthName(DateTime d) {
  const m = ['JANUARY', 'FEBRUARY', 'MARCH', 'APRIL', 'MAY', 'JUNE', 'JULY', 'AUGUST', 'SEPTEMBER', 'OCTOBER', 'NOVEMBER', 'DECEMBER'];
  return '${m[d.month - 1]} ${d.year}';
}

bool _passesAsked = false;
void _loadPasses(AppScope s) {
  if (_passesAsked) return;
  _passesAsked = true;
  s.content.ensurePasses().then((_) => PassBook.instance.set(s.content.contracts, s.catalog, agents: s.content.agentNames));
}

class _PurchaseRow extends StatelessWidget {
  const _PurchaseRow({required this.r, required this.fromRiot, required this.date});
  final Map<String, dynamic> r;
  final bool fromRiot;
  final DateTime date;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final it = s.catalog.item('${r['itemId']}');
    final price = r['price'] as num?;
    final st = kPurchaseStores.firstWhere((k) => k.$1 == purchaseStoreOf(r, it), orElse: () => kPurchaseStores.last);
    final bp = '${r['itemId']}'.startsWith('battlepass:');
    // Accessories need their kind loaded to show their real name and picture.
    if (!it.known && it.kind.isNotEmpty) s.catalog.ensure(it.kind);
    if (bp && !PassBook.instance.loaded) _loadPasses(s);
    // A battle pass shows one of its skins (8.0), not just a badge.
    String passArt = '';
    if (bp) {
      final uuid = '${r['itemId']}'.split(':').elementAtOrNull(1) ?? '';
      final pass = PassBook.instance.passes.where((p) => p.uuid == uuid).firstOrNull;
      if (pass != null) {
        final items = [for (final i in PassBook.instance.itemsOf(pass)) s.catalog.item(i)];
        // The last skin is usually the pass's headline (final tier) skin.
        passArt = items.where((x) => x.kind == 'skins' && x.icon.isNotEmpty).map((x) => x.icon).lastOrNull ?? '';
      }
    }
    final art = InkWell(
      onTap: bp ? null : () => showSkin(context, '${r['itemId']}'),
      child: bp
          ? SizedBox(
              height: 54,
              child: Stack(children: [
                Positioned.fill(child: passArt.isEmpty ? const Center(child: Icon(Icons.military_tech, size: 36, color: VColor(0xFF6FD27C))) : webImage(passArt, fit: BoxFit.contain)),
                if (passArt.isNotEmpty) const Positioned(right: 0, bottom: 0, child: Icon(Icons.military_tech, size: 18, color: VColor(0xFF6FD27C))),
              ]),
            )
          : it.kind == 'playercards' && it.icon.isNotEmpty
              // Player cards: the tall card, as the game shows it.
              ? Align(alignment: Alignment.centerLeft, child: SizedBox(width: 52, height: 120, child: ClipRRect(child: webImage(it.icon, fit: BoxFit.cover))))
              : it.kind == 'playertitles'
                  ? Container(
                      height: 54,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: const BoxDecoration(gradient: LinearGradient(colors: [VColor(0xFF2A3440), VColor(0xFF151C24)])),
                      child: Text(it.known ? it.name.toUpperCase() : 'TITLE', textAlign: TextAlign.center, maxLines: 2, style: VText.d(15, weight: FontWeight.w900, color: VColors.gold)),
                    )
                  : SizedBox(height: 54, child: Art(it, height: 54)),
    );
    final kindLabel = bp ? (('${r['name'] ?? ''}').toLowerCase().contains('event') ? 'Event Pass' : 'Battle Pass') : (kKindNames[it.kind] ?? '');
    final rawName = '${r['name'] ?? ''}';
    final shownName = it.known ? it.name : (rawName.isNotEmpty && !rawName.startsWith('Saved cosmetic') ? rawName : (bp ? 'Battle Pass' : 'Loading ${kindLabel.toLowerCase()}…'));
    final info = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(bp ? (rawName.isEmpty ? 'Battle Pass' : rawName) : shownName, softWrap: true, style: VText.d(17, weight: FontWeight.w800)),
      const SizedBox(height: 4),
      Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (kindLabel.isNotEmpty) Text(kindLabel.toUpperCase(), style: VText.m(10, color: VColors.text)),
        if (it.weapon.isNotEmpty && it.kind == 'skins') Text(it.weapon.toUpperCase(), style: VText.m(10)),
        EditionChip(it, size: 10),
        if (st.$1 != 'other') Text(st.$2, style: VText.m(10, color: st.$4)),
        Text(fromRiot ? 'FROM RIOT ACCOUNT' : r['manual'] == true ? 'LOGGED BY HAND' : r['logged'] == true ? 'LOGGED' : 'RECORDED',
            style: VText.m(10, color: fromRiot ? VColors.green : r['logged'] == true ? VColors.gold : VColors.muted)),
      ]),
      const SizedBox(height: 4),
      Text([
        date.toLocal().toString().substring(0, 10),
        if ('${r['from'] ?? ''}'.isNotEmpty) '${r['from']}',
        if ('${r['storeDate'] ?? ''}'.isNotEmpty) 'from store ${r['storeDate']}',
        if (r['logged'] == true) 'VP unchanged',
        if (!fromRiot && !bp && !d.owns(r['itemId'])) 'no longer in Locker',
      ].join(' · '), softWrap: true, style: VText.b(12, color: VColors.muted)),
    ]);
    final priceText = price == null
        ? const SizedBox.shrink()
        : Text(r['currency'] == 'kc' ? '${fmt(price)} KC' : '${fmt(price)} VP', style: VText.d(20, weight: FontWeight.w900, color: VColors.gold));
    final tools = Row(mainAxisSize: MainAxisSize.min, children: [
        if (r['logged'] == true && !fromRiot)
          IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined, size: 18, color: VColors.muted), onPressed: () => logPurchaseDialog(context, edit: r)),
        if (!fromRiot)
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'undo') {
                final ok = await confirm(context, title: 'UNDO THIS PURCHASE?', ok: 'UNDO PURCHASE',
                    message: 'Takes it out of your Locker, adds the VP back and puts it back on the lists it was on.');
                if (ok) d.revertPurchase('${r['id']}');
              } else {
                final ok = await confirm(context, title: 'DELETE THIS RECORD?', ok: 'DELETE',
                    message: 'Only the history entry is removed. Your Locker and VP stay as they are.');
                if (ok) d.deletePurchaseRecord('${r['id']}');
              }
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'undo', child: Text('Undo purchase')), PopupMenuItem(value: 'delete', child: Text('Delete record'))],
          ),
    ]);
    return Panel(
      padding: const EdgeInsets.all(12),
      accent: st.$4,
      // On phones: picture, price and actions on top, the full name and details
      // underneath (never squeezed into a narrow column). Wide: one row.
      child: LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 620) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Expanded(child: Align(alignment: Alignment.centerLeft, child: art)), const SizedBox(width: 8), priceText, tools]),
            const SizedBox(height: 8),
            info,
          ]);
        }
        return Row(children: [
          SizedBox(width: 130, child: art),
          const SizedBox(width: 12),
          Expanded(child: info),
          const SizedBox(width: 8),
          priceText,
          tools,
        ]);
      }),
    );
  }
}

/// Riot accounts in your order: drag to reorder; the profile switcher follows it.
class _AccountsTab extends StatelessWidget {
  const _AccountsTab();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.riot;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
      Text('RIOT ACCOUNTS', style: VText.d(24, weight: FontWeight.w900)),
      Text(r.accounts.length > 1 ? 'DRAG TO REORDER · THE PROFILE SWITCHER USES THIS ORDER' : 'ADD MORE ACCOUNTS TO SWITCH BETWEEN THEM', style: VText.m(10)),
      const SizedBox(height: 8),
      if (r.accounts.isEmpty) const Muted('No Riot account yet. Signing in fills your store, Locker and purchases automatically.'),
      ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorder: (from, to) => r.reorder(from, to > from ? to - 1 : to),
        children: [
          for (final (i, a) in r.accounts.indexed)
            Padding(
              key: ValueKey(a.puuid),
              padding: const EdgeInsets.only(bottom: 8),
              child: Builder(builder: (context) {
                final st = riotAccountState(s, a);
                final current = a.puuid == r.active?.puuid && s.data.profileId == a.puuid;
                return Panel(
                  accent: current ? VColors.red : null,
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                  child: Row(children: [
                    Text('${i + 1}', style: VText.d(20, weight: FontWeight.w900, color: VColors.muted)),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(a.riotId, style: VText.d(17, weight: FontWeight.w900), overflow: TextOverflow.ellipsis),
                      Text('${a.region.toUpperCase()} · ${st.status}${current ? ' · ACTIVE' : ''}', style: VText.m(9, color: st.color), overflow: TextOverflow.ellipsis),
                    ])),
                    if (!current) TextButton(onPressed: () => activateProfile(s, a.puuid), child: const Text('USE')),
                    ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.drag_handle, color: VColors.muted))),
                  ]),
                );
              }),
            ),
        ],
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RiotAccountsScreen())),
        icon: const Icon(Icons.settings_outlined, size: 18),
        label: const Text('MANAGE RIOT ACCOUNTS'),
      ),
      const SizedBox(height: 16),
      const LinkedRiotAccounts(),
    ]);
  }
}

class CloudCard extends StatefulWidget {
  const CloudCard({super.key, this.startSigningUp = false, this.onSignedIn});
  /// Open on "Create account" instead of "Log in".
  final bool startSigningUp;
  /// Called once the account is signed in (the welcome screen closes then).
  final VoidCallback? onSignedIn;
  @override
  State<CloudCard> createState() => _CloudCardState();
}

class _CloudCardState extends State<CloudCard> {
  final email = TextEditingController(), password = TextEditingController(), contact = TextEditingController();
  late bool signingUp = widget.startSigningUp;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    contact.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() fn) async {
    setState(() {
      busy = true;
      error = null;
    });
    final e = await fn();
    if (mounted) {
      setState(() {
        busy = false;
        error = e;
      });
    }
    if (e == null && mounted && AppScope.of(context).cloud.user != null) widget.onSignedIn?.call();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = s.cloud;
    if (!s.cloudAvailable) {
      return const Panel(child: Muted('Cloud sync is unavailable right now. Your data is saved on this device.'));
    }
    final color = switch (c.status) {
      'synced' => const VColor(0xFF6FD27C),
      'conflict' || 'offline' => const VColor(0xFFE6A817),
      _ => VColors.muted,
    };
    return Panel(
      accent: c.user != null ? color : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Eyebrow('valowish cloud'),
        const SizedBox(height: 4),
        if (c.user != null) ...[
          if (c.displayName.isNotEmpty) ...[
            Text(c.displayName, style: VText.d(24, weight: FontWeight.w900)),
            Text('@${c.username}', style: VText.m(11, color: VColors.text)),
          ] else
            Text(c.username.isEmpty ? 'Signed in' : c.username, style: const TextStyle(fontWeight: FontWeight.w900)),
          if (c.contactEmail.isNotEmpty) Text(c.contactEmail, style: VText.m(10)),
          const SizedBox(height: 4),
          Text(c.message, style: TextStyle(color: color, fontSize: 12)),
          const Muted('Saved in the cloud: every profile, Riot accounts included, with their wishlists, priority, notes, plans and purchases. Log in on any device to get them back. Riot itself you sign in to once per device.', size: 11),
          const SizedBox(height: 10),
          if (c.status == 'conflict') ...[
            FilledButton(onPressed: () => c.resolveConflict(keepDevice: false), child: const Text('USE THE CLOUD COPY')),
            const SizedBox(height: 6),
            OutlinedButton(onPressed: () async {
              final ok = await confirm(context, title: 'KEEP THIS DEVICE\'S COPY?', ok: 'KEEP DEVICE COPY',
                  message: 'This device\'s data replaces the cloud copy, removing the items it doesn\'t have.');
              if (ok) c.resolveConflict(keepDevice: true);
            }, child: const Text('KEEP THIS DEVICE\'S COPY')),
            const SizedBox(height: 6),
          ],
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: c.status == 'checking' ? null : () => c.syncNow(), child: const Text('SYNC NOW'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: () => c.signOut(), child: const Text('LOG OUT'))),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (label, title, hint, initial, fn) in [
              (c.displayName.isEmpty ? 'SET NAME' : 'CHANGE NAME', 'YOUR NAME', 'Shown above your username, e.g. Alex (empty = none)', c.displayName, c.changeDisplayName),
              ('CHANGE USERNAME', 'NEW USERNAME', '3–20 letters, numbers, _ or .', c.username, c.changeUsername),
              (c.contactEmail.isEmpty ? 'ADD EMAIL' : 'CHANGE EMAIL', 'EMAIL (OPTIONAL)', 'Leave empty to remove it', c.contactEmail, c.changeContactEmail),
            ])
              TextButton(
                onPressed: () async {
                  final v = await askText(context, title: title, hint: hint, initial: initial);
                  if (v == null) return;
                  final e = await fn(v);
                  if (context.mounted) toast(context, e ?? 'Saved');
                },
                child: Text(label),
              ),
            TextButton(
              onPressed: () async {
                final v = await askText(context, title: 'NEW PASSWORD', hint: 'At least six characters');
                if (v == null) return;
                final e = await c.changePassword(v);
                if (context.mounted) toast(context, e ?? 'Password changed');
              },
              child: const Text('CHANGE PASSWORD'),
            ),
          ]),
        ] else ...[
          const Text('KEEP YOUR DATA ON EVERY DEVICE', style: TextStyle(fontWeight: FontWeight.w900)),
          const Text('Without a VALOWISH account, your wishlists, priority, notes and plans (for every profile, Riot accounts included) are saved only on this device. '
              'Uninstall the app or change phones and they\'re gone.', style: TextStyle(color: VColor(0xFFE6A817), fontSize: 12)),
          const Muted('Log in or create a free account here. It\'s the same account as the website.', size: 11),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: false, label: Text('LOG IN')), ButtonSegment(value: true, label: Text('CREATE ACCOUNT'))],
            selected: {signingUp},
            onSelectionChanged: (v) => setState(() => signingUp = v.first),
          ),
          const SizedBox(height: 10),
          TextField(controller: email, autofillHints: const [AutofillHints.username],
              decoration: InputDecoration(labelText: 'Username', helperText: signingUp ? '3–20 letters, numbers, _ or .' : 'Older accounts can use their email', isDense: true)),
          const SizedBox(height: 8),
          TextField(controller: password, obscureText: true, autofillHints: [signingUp ? AutofillHints.newPassword : AutofillHints.password],
              decoration: const InputDecoration(labelText: 'Password', isDense: true)),
          if (signingUp) ...[
            const SizedBox(height: 8),
            TextField(controller: contact, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'Email (optional)', helperText: 'No confirmation email. You can add or change it later.', isDense: true)),
          ],
          if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: VColor(0xFFFF7B84), fontSize: 12))),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: busy ? null : () => _run(() => signingUp ? c.signUp(email.text, password.text, contactEmail: contact.text) : c.signIn(email.text, password.text)),
            child: Text(signingUp ? 'CREATE ACCOUNT' : 'LOG IN'),
          ),
        ],
      ]),
    );
  }
}

String syncLabel(CloudSync c) => c.user == null ? 'LOCAL' : c.status.toUpperCase();


/// The VALOWISH account on its own page: what it keeps, and log in or sign up.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('VALOWISH ACCOUNT')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
          Text('YOUR DATA, ON EVERY DEVICE', style: VText.d(26, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          for (final (icon, text) in const [
            (Icons.favorite_border, 'Wishlists, priority, favorites, tier lists, loadouts, notes and plans'),
            (Icons.switch_account_outlined, 'Every profile, including each Riot account\'s own lists'),
            (Icons.history, 'Purchases, reviewed stores and your buying rules'),
            (Icons.language, 'The same account as the VALOWISH website'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Icon(icon, color: VColors.gold, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text(text, style: VText.b(14))),
              ]),
            ),
          const SizedBox(height: 8),
          const CloudCard(),
          const SizedBox(height: 18),
          const LinkedRiotAccounts(),
        ]),
      );
}

/// Every Riot account saved with this VALOWISH account: its status, how much
/// is saved, and Delete data / Unlink. Both shrink the cloud copy too.
class LinkedRiotAccounts extends StatelessWidget {
  const LinkedRiotAccounts({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final profiles = d.riotProfiles;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String day(String iso) {
      final x = DateTime.tryParse(iso);
      return x == null ? '' : '${months[x.month - 1]} ${x.day}, ${x.year}';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Eyebrow('linked riot accounts · ${profiles.length}'),
      const SizedBox(height: 6),
      if (profiles.isEmpty)
        const Panel(child: Muted('No Riot accounts yet. Sign in with Riot from the profile switcher and its lists are saved here.'))
      else
        for (final e in profiles.entries)
          Builder(builder: (context) {
            final p = e.value is Map ? Map<String, dynamic>.from(e.value as Map) : <String, dynamic>{};
            final data = p['data'] is Map ? Map<String, dynamic>.from(p['data'] as Map) : <String, dynamic>{};
            int n(String k) => (data[k] as List?)?.length ?? 0;
            final here = s.riot.accounts.where((a) => a.puuid == e.key).toList();
            final signedHere = here.isNotEmpty && !here.first.needsSignIn;
            final saved = n('wishlist') + n('priority') + n('favorites') + n('owned') + n('purchases');
            final bytes = utf8.encode(jsonEncode(data)).length;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                accent: signedHere ? VColors.green : null,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const Icon(Icons.person_outline, color: VColors.red),
                    const SizedBox(width: 8),
                    Expanded(child: Text('${p['riotId'] ?? 'Riot account'}', style: VText.d(20, weight: FontWeight.w900))),
                    if ('${p['region'] ?? ''}'.isNotEmpty) TagChip('${p['region']}'.toUpperCase()),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    [
                      signedHere ? 'Signed in on this device' : here.isNotEmpty ? 'Sign-in expired on this device' : 'Not signed in on this device',
                      if ('${p['lastSeen'] ?? ''}'.isNotEmpty) 'last used ${day('${p['lastSeen']}')}${p['device'] != null ? ' on ${p['device']}' : ''}',
                      if ('${p['createdAt'] ?? ''}'.isNotEmpty) 'linked ${day('${p['createdAt']}')}',
                    ].join(' · '),
                    style: VText.b(12, color: signedHere ? VColors.green : VColors.muted),
                  ),
                  const SizedBox(height: 4),
                  Text('${n('wishlist')} wishlisted · ${n('owned')} in Locker · ${n('priority')} priority · ${n('purchases')} purchases · ${(bytes / 1024).toStringAsFixed(1)} KB saved',
                      style: VText.m(10)),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: OutlinedButton.icon(
                      onPressed: saved == 0 ? null : () async {
                        final ok = await confirm(context, title: 'DELETE THIS ACCOUNT\'S DATA?', ok: 'DELETE DATA',
                            message: 'Empties ${p['riotId']}\'s wishlist, Locker, priority, notes, plans and purchases on every device and in the cloud. '
                                'The account stays linked. This can\'t be undone.');
                        if (ok) {
                          d.clearRiotProfileData(e.key);
                          if (context.mounted) toast(context, 'Data deleted');
                        }
                      },
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: const Text('DELETE DATA'),
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: VColors.red, side: const BorderSide(color: VColors.red)),
                      onPressed: () async {
                        final ok = await confirm(context, title: 'UNLINK ${'${p['riotId'] ?? 'THIS ACCOUNT'}'.toUpperCase()}?', ok: 'UNLINK',
                            message: 'Removes this Riot account and all its data from your VALOWISH account, the cloud and every device, '
                                'and signs it out here. You can sign in with it again later; it starts empty. This can\'t be undone.');
                        if (!ok) return;
                        if (here.isNotEmpty) await s.riot.remove(e.key);
                        d.deleteRiotProfile(e.key);
                        if (context.mounted) toast(context, 'Unlinked');
                      },
                      icon: const Icon(Icons.link_off, size: 18),
                      label: const Text('UNLINK'),
                    )),
                  ]),
                ]),
              ),
            );
          }),
      if (s.cloud.user == null && profiles.isNotEmpty)
        const Muted('Not logged in: these are saved on this device only. Log in above to keep them in the cloud.', size: 11),
    ]);
  }
}


/// Logs a purchase VALOWISH didn't record: any item, date, price and store.
Future<void> logPurchaseDialog(BuildContext context, {Map<String, dynamic>? edit}) async {
  final s = AppScope.of(context);
  String? id = edit == null ? null : '${edit['itemId']}';
  String? passName;
  if (id == null) {
    // A battle pass or an item.
    final what = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.style_outlined), title: const Text('An item'), subtitle: const Text('Skin, bundle, buddy, card, spray, title or flex'), onTap: () => Navigator.pop(c, 'item')),
          ListTile(leading: const Icon(Icons.military_tech_outlined, color: VColor(0xFF6FD27C)), title: const Text('A battle pass'), subtitle: const Text('1,000 VP by default'), onTap: () => Navigator.pop(c, 'bp')),
        ]),
      ),
    );
    if (what == null || !context.mounted) return;
    if (what == 'bp') {
      // Which battle pass exactly (every battle pass and event pass).
      await s.content.ensurePasses();
      PassBook.instance.set(s.content.contracts, s.catalog, agents: s.content.agentNames);
      if (!context.mounted) return;
      final pass = await showModalBottomSheet<ContractDef>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (c) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          builder: (c, ctl) => ListView(controller: ctl, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            Text('WHICH BATTLE PASS?', style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 8),
            if (PassBook.instance.passes.isEmpty) const Muted('Battle passes are loading. Try again in a moment.'),
            for (final p in s.content.passesNewestFirst(PassBook.instance.passes))
              Builder(builder: (_) {
                final items = [for (final i in PassBook.instance.itemsOf(p)) s.catalog.item(i)];
                final art = items.where((x) => x.kind == 'skins' && x.icon.isNotEmpty).map((x) => x.icon).firstOrNull ?? '';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox(width: 72, height: 36, child: art.isEmpty ? const Icon(Icons.military_tech, color: VColor(0xFF6FD27C)) : webImage(art, fit: BoxFit.contain)),
                  title: Text(PassBook.label(p), style: VText.b(14, weight: FontWeight.w700)),
                  subtitle: Text(p.relationType == 'Event' ? 'EVENT PASS · ${items.length} items' : 'BATTLE PASS · ${items.length} items', style: VText.m(9)),
                  onTap: () => Navigator.pop(c, p),
                );
              }),
          ]),
        ),
      );
      if (pass == null || !context.mounted) return;
      id = 'battlepass:${pass.uuid}:${DateTime.now().millisecondsSinceEpoch}';
      passName = PassBook.label(pass);
    } else {
      id = await pickSkin(context, title: 'WHAT DID YOU BUY?', kinds: const ['skins', 'bundles', 'buddies', 'playercards', 'sprays', 'playertitles', 'flex']);
    }
  }
  if (id == null || !context.mounted) return;
  final bp = id.startsWith('battlepass:');
  final it = s.catalog.item(id);
  final name = TextEditingController(text: edit != null ? '${edit['name'] ?? it.name}' : bp ? (passName ?? 'Battle Pass') : it.name);
  final price = TextEditingController(text: edit != null ? '${edit['price'] ?? ''}' : bp ? '1000' : '${priceOf(s.data, it) ?? ''}');
  var date = edit == null ? DateTime.now() : (DateTime.tryParse('${edit['date']}')?.toLocal() ?? DateTime.now());
  var where = edit != null ? purchaseStoreOf(edit, it) : bp ? 'battlepass' : it.kind == 'bundles' ? 'bundles' : it.kind == 'skins' ? 'daily' : 'accessories';
  var kc = edit?['currency'] == 'kc', locker = edit == null && !bp && !s.data.owns(id);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(
      title: Text(edit != null ? 'EDIT PURCHASE' : bp ? 'LOG A BATTLE PASS' : 'LOG ${it.name.toUpperCase()}'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 70, child: bp ? const Icon(Icons.military_tech, size: 60, color: VColor(0xFF6FD27C)) : Art(it, height: 66)),
        if (bp || edit != null) TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: price, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: kc ? 'Kingdom Credits' : 'VP paid'))),
          const SizedBox(width: 8),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: false, label: Text('VP')), ButtonSegment(value: true, label: Text('KC'))],
            selected: {kc},
            onSelectionChanged: (v) => set(() => kc = v.first),
          ),
        ]),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.event, size: 18),
          label: Text('BOUGHT ON ${date.toString().substring(0, 10)}'),
          onPressed: () async {
            final d = await showDatePicker(context: c, initialDate: date, firstDate: DateTime(2020, 6), lastDate: DateTime.now());
            if (d != null) set(() => date = d);
          },
        ),
        const SizedBox(height: 10),
        Text('WHERE FROM', style: VText.m(10)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final k in kPurchaseStores.skip(1))
            ChoiceChip(label: Text(k.$2), selected: where == k.$1, showCheckmark: false, onSelected: (_) => set(() => where = k.$1)),
        ]),
        if (edit == null && !bp && !s.data.owns(id!))
          SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('Add it to my Locker'), value: locker, onChanged: (v) => set(() => locker = v)),
        const Muted('Logged purchases count in your totals. Your VP balance stays as it is.', size: 11),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('CANCEL')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(edit != null ? 'SAVE' : 'LOG IT')),
      ],
    )),
  );
  final n = num.tryParse(price.text.replaceAll(RegExp(r'[,\s]'), '')) ?? 0;
  final label = name.text.trim();
  price.dispose();
  name.dispose();
  if (ok != true) return;
  final when = DateTime(date.year, date.month, date.day, 12);
  if (edit != null) {
    s.data.editLoggedPurchase('${edit['id']}', name: label.isEmpty ? it.name : label, price: n, date: when, currency: kc ? 'kc' : 'vp', source: where == 'other' ? '' : where);
    if (context.mounted) toast(context, 'Purchase updated');
    return;
  }
  s.data.logPastPurchase(id, bp ? (label.isEmpty ? 'Battle Pass' : label) : it.name, n, when, currency: kc ? 'kc' : 'vp', source: where == 'other' ? '' : where, addToLocker: locker && !bp);
  if (context.mounted) toast(context, '${bp ? 'Battle pass' : it.name} logged');
}
