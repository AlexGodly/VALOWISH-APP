// Store History for the active Riot profile: Calendar, List, Statistics and
// Wish records, with store, source, wishes-only and search filters, jump to a
// date and export as PDF.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter/material.dart';
import '../data/json_util.dart';

import '../data/catalog.dart';
import '../data/shop_history.dart';
import '../platform/history_pdf.dart';
import '../platform/pdf_pictures.dart';
import 'bundle_page.dart' show BundlePage, bundleContents;
import 'cosmetics.dart';
import 'net_image.dart';
import 'profiles.dart';
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';

String _howLabel(String how) => switch (how) { 'auto' => 'AUTOMATIC', 'restored' => 'RESTORED', _ => 'OPENED IN THE APP' };

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _short = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String niceDay(String date) {
  final d = DateTime.parse(date);
  return '${_short[d.month - 1]} ${d.day}, ${d.year}';
}

/// One wishlisted item (8.4): when you wished for it, when it first showed up in
/// a store (Daily Store, Night Market, Accessories, or inside a bundle) and when
/// you bought it. Everything is worked out by itself, and anything can be edited.
class WishRecord {
  WishRecord(this.id, this.wished, this.seen, this.bought, {this.via = '', this.estimated = false, this.edited = false, this.status = 'auto', this.current = false});
  final String id;
  final DateTime wished;
  final DateTime? seen, bought;
  /// Where it was seen: 'Daily Store', 'Night Market', 'Accessories' or 'Bundle: <name>'.
  final String via;
  /// No wished date was recorded: it starts on the day wish records began.
  final bool estimated;
  final bool edited;
  /// 'auto' (from the dates) or a status you set.
  final String status;
  /// On your wishlist right now.
  final bool current;
  bool get inBundle => via.startsWith('Bundle');
  String get state => status != 'auto' ? status : bought != null ? 'bought' : seen != null ? 'seen' : 'waiting';
  int? get daysToSeen => seen == null ? null : seen!.difference(DateTime.utc(wished.year, wished.month, wished.day)).inDays.clamp(0, 1 << 30);
  int? get daysToBought => bought == null ? null : bought!.difference(wished).inDays;
  int get waiting => DateTime.now().difference(wished).inDays;
}

/// Wish records started on this day: older wishes without a date start here.
final kWishRecordsStart = DateTime.utc(2026, 12, 12);

/// Built from your wishlist, its history, this account's Store History (daily,
/// Night Market, accessories and bundles) and your purchases, plus your edits.
List<WishRecord> wishRecords(AppScope s, String puuid) {
  final d = s.data;
  final wishedAt = <String, DateTime>{};
  final kept = d.wishedAt;
  for (final e in kept.entries) {
    final t = DateTime.tryParse('${e.value}');
    if (t != null) wishedAt[e.key] = t;
  }
  // History is newest first: keep the latest time each item was added.
  for (final h in d.history) {
    if ((h['type'] == 'wishlist' || h['type'] == 'priority') && '${h['label']}'.startsWith('Added')) {
      final t = DateTime.tryParse('${h['time']}');
      final id = '${h['skinId']}';
      if (t != null && id.isNotEmpty) wishedAt.putIfAbsent(id, () => t);
    }
  }
  final current = {...d.wishlist, ...d.priority};
  final estimated = <String>{};
  // Everything on your wishlist counts, even with no recorded date.
  for (final id in current) {
    if (!wishedAt.containsKey(id)) {
      wishedAt[id] = kWishRecordsStart;
      estimated.add(id);
    }
  }
  final edits = d.wishEdits;
  final days = ShopHistory.instance.days(puuid).reversed.toList(); // oldest first
  // Skins inside each bundle seen in a store, read once.
  final bundleSkins = <String, (String, Set<String>)>{};
  (String, Set<String>) contentsOf(String b) => bundleSkins.putIfAbsent(b, () {
        final it = s.catalog.item(b.startsWith('bundles:') ? b : 'bundles:$b');
        return (it.known ? it.name : 'Bundle', {for (final l in bundleContents(s, it).lines) l.item.id});
      });
  DateTime? when(String? v) => v == null || v.isEmpty ? null : DateTime.tryParse(v);
  final out = <WishRecord>[];
  for (final e in wishedAt.entries) {
    final id = e.key;
    final ed = Map<String, dynamic>.from(edits[id] as Map? ?? const {});
    final wished = when(ed['wished'] as String?) ?? e.value;
    final start = utcDay(wished);
    DateTime? seen;
    var via = '';
    for (final day in days) {
      if (day.date.compareTo(start) < 0) continue;
      if (day.daily.contains(id)) {
        (seen, via) = (day.day, 'Daily Store');
      } else if (day.night.contains(id)) {
        (seen, via) = (day.day, 'Night Market');
      } else if (day.accessories.contains(id)) {
        (seen, via) = (day.day, 'Accessories');
      } else {
        for (final b in day.bundles) {
          final c = contentsOf(b);
          if (c.$2.contains(id)) {
            (seen, via) = (day.day, 'Bundle: ${c.$1}');
            break;
          }
        }
      }
      if (seen != null) break;
    }
    DateTime? bought;
    for (final p in d.purchases) {
      if (p['itemId'] != id) continue;
      final t = DateTime.tryParse('${p['date']}');
      if (t != null && !t.isBefore(wished) && (bought == null || t.isBefore(bought))) bought = t;
    }
    if (ed.containsKey('seen')) {
      seen = when(ed['seen'] as String?);
      via = seen == null ? '' : '${ed['via'] ?? 'Set by you'}';
    }
    if (ed.containsKey('bought')) bought = when(ed['bought'] as String?);
    out.add(WishRecord(id, wished, seen, bought,
        via: via, estimated: estimated.contains(id) && !ed.containsKey('wished'), edited: ed.isNotEmpty, status: '${ed['status'] ?? 'auto'}', current: current.contains(id)));
  }
  out.sort((a, b) => b.wished.compareTo(a.wished));
  return out;
}

class ShopHistoryScreen extends StatefulWidget {
  const ShopHistoryScreen({super.key, this.initialTab = 0, this.embedded = false});
  final int initialTab;
  /// Shown as the Store's own tab (no page of its own).
  final bool embedded;
  @override
  State<ShopHistoryScreen> createState() => _ShopHistoryScreenState();
}

class _ShopHistoryScreenState extends State<ShopHistoryScreen> with SingleTickerProviderStateMixin {
  late DateTime month;
  late String selected;
  late final TabController tabs = TabController(length: 4, vsync: this, initialIndex: widget.initialTab)..addListener(() => setState(() {}));
  String tab = 'all'; // all · daily · accessories · bundles · night
  bool wishesOnly = false;
  /// Wish records: only skins on your wishlist now (default all).
  bool recordsNowOnly = false;
  String source = 'all'; // all · app · auto
  String query = '';
  bool bigRecords = true;
  bool exporting = false;
  bool _backfilled = false;
  final Set<String> openDays = {};

  @override
  void initState() {
    super.initState();
    final now = DateTime.now().toUtc();
    month = DateTime.utc(now.year, now.month);
    selected = utcDay(now);
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  void _jump(DateTime d) => setState(() {
        month = DateTime.utc(d.year, d.month);
        selected = utcDay(d);
        tabs.index = 0;
      });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ShopHistory.instance,
      builder: (context, _) => Live(builder: (context, s) {
        final acc = riotLive(s) ? s.riot.active : null;
        // 9.0 web app: no Riot sign-in there; the Riot profile's synced days show.
        final a = acc != null
            ? (puuid: acc.puuid, riotId: acc.riotId)
            : kIsWeb && s.data.isRiotProfile
                ? (puuid: s.data.profileId, riotId: '${asMap(s.data.riotProfiles[s.data.profileId])['riotId'] ?? ''}')
                : null;
        if (a != null) {
          ShopHistory.instance.load(a.puuid);
          if (acc != null && !_backfilled && s.data.profileId == a.puuid) {
            _backfilled = true;
            ShopHistory.instance.backfill(a.puuid, s.data.storeChecks).then((n) {
              if (n > 0 && mounted) toast(context, '$n day${n == 1 ? '' : 's'} restored from your store purchase history');
            });
          }
        }
        final actions = [
          IconButton(tooltip: 'Jump to today', icon: const Icon(Icons.my_location), onPressed: () => _jump(DateTime.now().toUtc())),
          IconButton(
            tooltip: 'Go to a date',
            icon: const Icon(Icons.edit_calendar_outlined),
            onPressed: () async {
              final all = a == null ? const <ShopDay>[] : ShopHistory.instance.days(a.puuid);
              final now = DateTime.now();
              final d = await showDatePicker(context: context, initialDate: DateTime.parse('${selected}T12:00:00'),
                  firstDate: all.isEmpty ? DateTime(now.year - 1) : all.last.day.subtract(const Duration(days: 1)), lastDate: now.add(const Duration(days: 1)));
              if (d != null) _jump(DateTime.utc(d.year, d.month, d.day));
            },
          ),
          IconButton(
            tooltip: 'Export as PDF',
            icon: exporting ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.picture_as_pdf_outlined),
            onPressed: a == null || exporting ? null : () => _export(context, s, a.puuid, a.riotId),
          ),
        ];
        final days = a == null ? const <ShopDay>[] : ShopHistory.instance.days(a.puuid);
        final viewBar = TabBar(controller: tabs, isScrollable: true, tabAlignment: TabAlignment.start, tabs: const [
          Tab(icon: Icon(Icons.calendar_month, size: 18), text: 'CALENDAR'),
          Tab(icon: Icon(Icons.view_list, size: 18), text: 'LIST'),
          Tab(icon: Icon(Icons.bar_chart, size: 18), text: 'STATISTICS'),
          Tab(icon: Icon(Icons.favorite_border, size: 18), text: 'WISH RECORDS'),
        ]);
        // Everything above the days scrolls away with them, so the page keeps
        // the whole screen for what you scroll through (it comes back when you
        // scroll up).
        final header = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.embedded) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 8, 0),
              child: Row(children: [
                Text('// ', style: VText.m(11, color: VColors.red)),
                Expanded(child: Text('STORE HISTORY', style: VText.d(22, weight: FontWeight.w900))),
                ...actions,
              ]),
            ),
            viewBar,
          ],
          if (a != null) ...[
            _StoreTypeTabs(
              selected: tab,
              counts: {
                'all': days.length,
                'daily': days.where((d) => d.daily.isNotEmpty).length,
                'night': days.where((d) => d.night.isNotEmpty).length,
                'accessories': days.where((d) => d.accessories.isNotEmpty).length,
                'bundles': days.where((d) => d.bundles.isNotEmpty).length,
              },
              onSelect: (t) => setState(() => tab = t),
            ),
            if (tabs.index < 2) _filters(context),
          ],
        ]);
        final content = NestedScrollView(
          floatHeaderSlivers: true,
          headerSliverBuilder: (context, _) => [SliverToBoxAdapter(child: header)],
          body: a == null
              ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Muted('Store History is kept per Riot account. Switch to a Riot profile to see it.')))
              : switch (tabs.index) {
                  0 => _calendarTab(context, s, a.puuid, a.riotId),
                  1 => _list(context, s, a.puuid),
                  2 => ShopStatsView(puuid: a.puuid, riotId: a.riotId),
                  _ => _records(context, s, a.puuid),
                },
        );
        if (widget.embedded) return content;
        return Scaffold(
          appBar: AppBar(title: const Text('STORE HISTORY'), actions: actions, bottom: viewBar),
          body: content,
        );
      }),
    );
  }

  Widget _filters(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Search skins, accessories, bundles'),
              onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            ),
          ),
          const SizedBox(width: 8),
          FilterChip(avatar: const Icon(Icons.favorite, size: 14, color: VColors.red), label: const Text('WISHES ONLY'), selected: wishesOnly, onSelected: (v) => setState(() => wishesOnly = v)),
        ]),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final o in const [('all', 'ALL DAYS'), ('app', 'OPENED IN THE APP'), ('auto', 'AUTOMATIC'), ('restored', 'RESTORED')])
              Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(o.$2), selected: source == o.$1, onSelected: (_) => setState(() => source = o.$1))),
            const Tooltip(
              message: 'Store Simulator days arrive with the Store Simulator. Everything here is your real store.',
              child: Chip(avatar: Icon(Icons.verified, size: 14, color: VColors.green), label: Text('REAL STORE')),
            ),
          ]),
        ),
      ]),
    );
  }

  List<String> _ids(ShopDay d) => switch (tab) { 'accessories' => d.accessories, 'bundles' => d.bundles, 'night' => d.night, 'all' => [...d.daily, ...d.night, ...d.accessories, ...d.bundles], _ => d.daily };

  /// The day passes the filters: source, wishes only and search.
  bool _keep(AppScope s, ShopDay d, Set<String> wish) {
    if (source != 'all' && source != d.how) return false;
    final ids = _ids(d);
    if (ids.isEmpty) return false;
    if (wishesOnly && !ids.any(wish.contains)) return false;
    if (query.isNotEmpty && !ids.any((id) => s.catalog.item(id).name.toLowerCase().contains(query) || s.catalog.item(id).weapon.toLowerCase().contains(query))) return false;
    return true;
  }

  Widget _calendarTab(BuildContext context, AppScope s, String puuid, String riotId) {
    final h = ShopHistory.instance;
    final wish = {...s.data.wishlist, ...s.data.priority};
    final days = {for (final d in h.days(puuid)) d.date: d};
    final first = DateTime.utc(month.year, month.month);
    final lead = (first.weekday + 6) % 7; // Monday first
    final inMonth = DateTime.utc(month.year, month.month + 1, 0).day;
    final today = utcDay(DateTime.now());
    final from = utcDay(first), to = utcDay(DateTime.utc(month.year, month.month, inMonth));
    final m = h.stats(puuid, from: from, to: to, wishlist: wish);
    final day = days[selected];
    final matching = days.values.where((d) => d.date.compareTo(from) >= 0 && d.date.compareTo(to) <= 0 && _keep(s, d, wish)).length;
    final filtered = wishesOnly || query.isNotEmpty || source != 'all';
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final calendar = <Widget>[
      Row(children: [
        IconButton(tooltip: 'Previous month', onPressed: () => setState(() => month = DateTime.utc(month.year, month.month - 1)), icon: const Icon(Icons.chevron_left)),
        Expanded(child: Column(children: [
          Text('${_months[month.month - 1].toUpperCase()} ${month.year}', textAlign: TextAlign.center, style: VText.d(16, weight: FontWeight.w900)),
          Text(filtered ? '$matching of ${m.days} days match' : '${m.days} day${m.days == 1 ? '' : 's'} recorded', style: VText.m(10)),
        ])),
        IconButton(tooltip: 'Next month', onPressed: () => setState(() => month = DateTime.utc(month.year, month.month + 1)), icon: const Icon(Icons.chevron_right)),
      ]),
      Row(children: [for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S']) Expanded(child: Center(child: Text(w, style: VText.m(10))))]),
      const SizedBox(height: 4),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, childAspectRatio: 1.25),
        itemCount: lead + inMonth,
        itemBuilder: (c, i) {
          if (i < lead) return const SizedBox.shrink();
          final date = utcDay(DateTime.utc(month.year, month.month, i - lead + 1));
          final rec = days[date];
          final match = rec != null && _keep(s, rec, wish);
          final hit = rec != null && _ids(rec).any(wish.contains);
          final sel = date == selected;
          return InkWell(
            onTap: () => setState(() => selected = date),
            child: Opacity(
              opacity: rec != null && filtered && !match ? 0.3 : 1,
              child: Container(
                margin: const EdgeInsets.all(2),
                decoration: ShapeDecoration(
                  color: sel ? VColors.red.withValues(alpha: 0.18) : (filtered && match ? VColors.gold.withValues(alpha: 0.12) : null),
                  shape: cutShape(cut: 6, side: BorderSide(color: sel ? VColors.red : (date == today ? VColors.lineHi : Colors.transparent))),
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('${i - lead + 1}', style: VText.b(12, color: rec != null ? VColors.text : VColors.dim, weight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(width: hit ? 8 : 5, height: hit ? 8 : 5,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: rec == null ? Colors.transparent : hit ? VColors.red : VColors.muted)),
                    if (rec != null && rec.night.isNotEmpty) ...[
                      const SizedBox(width: 2),
                      Container(width: 5, height: 5, decoration: const BoxDecoration(shape: BoxShape.circle, color: VColors.violet)),
                    ],
                  ]),
                ]),
              ),
            ),
          );
        },
      ),
      const Padding(
        padding: EdgeInsets.only(top: 4),
        child: Muted('UTC days (the store resets at 00:00 UTC). Red: a wished skin · violet: Night Market that day.', size: 10),
      ),
    ];
    // Previous / next recorded day (8.1): arrows, or swipe the day left and right.
    final recorded = days.keys.toList()..sort();
    void step(int dir) {
      String? to;
      if (dir < 0) {
        to = recorded.lastWhere((x) => x.compareTo(selected) < 0, orElse: () => '');
      } else {
        to = recorded.firstWhere((x) => x.compareTo(selected) > 0, orElse: () => '');
      }
      if (to.isEmpty) {
        toast(context, dir < 0 ? 'No earlier store recorded.' : 'No later store recorded.');
        return;
      }
      final d = DateTime.parse('${to}T12:00:00Z');
      setState(() {
        selected = to!;
        month = DateTime.utc(d.year, d.month);
      });
    }

    Widget section(String title, IconData icon, Color color, Widget body) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(title, style: VText.d(16, weight: FontWeight.w900)),
            ]),
            const SizedBox(height: 6),
            body,
          ]),
        );
    Widget bundles(ShopDay day) => Column(children: [
          for (final b in day.bundles) Padding(padding: const EdgeInsets.only(bottom: 10), child: HistoryBundleCard(id: b)),
        ]);
    final dayPart = <Widget>[
      Row(children: [
        IconButton(tooltip: 'Previous day', onPressed: () => step(-1), icon: const Icon(Icons.chevron_left)),
        Expanded(child: Text('STORE ON ${niceDay(selected).toUpperCase()}', textAlign: TextAlign.center, style: VText.d(18, weight: FontWeight.w900))),
        IconButton(tooltip: 'Next day', onPressed: () => step(1), icon: const Icon(Icons.chevron_right)),
      ]),
      if (day != null) Center(child: TagChip(_howLabel(day.how), color: day.how == 'auto' ? VColors.green : day.how == 'restored' ? VColors.gold : VColors.muted)),
      const Center(child: Muted('Swipe left or right for the next or previous day.', size: 10)),
      const SizedBox(height: 8),
      GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (e) {
          final v = e.primaryVelocity ?? 0;
          if (v.abs() < 250) return;
          step(v < 0 ? 1 : -1);
        },
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (day == null)
            const Panel(child: Muted('No store recorded that day.'))
          else if (tab == 'all') ...[
            if (day.daily.isNotEmpty) section('DAILY STORE', Icons.storefront, VColors.red, _offers(context, s, puuid, day.daily, day.date)),
            if (day.accessories.isNotEmpty) section('ACCESSORIES', Icons.style_outlined, VColors.gold, _offers(context, s, puuid, day.accessories, day.date)),
            if (day.night.isNotEmpty) section('NIGHT MARKET', Icons.nightlight_round, VColors.violet, _offers(context, s, puuid, day.night, day.date, night: true)),
            if (day.bundles.isNotEmpty) section('BUNDLES', Icons.inventory_2_outlined, const VColor(0xFF4AA3DF), bundles(day)),
            if (_ids(day).isEmpty) const Panel(child: Muted('Nothing recorded that day.')),
          ] else if (_ids(day).isEmpty)
            Panel(child: Muted(switch (tab) { 'night' => 'No Night Market that day.', 'bundles' => 'No bundles recorded that day.', 'accessories' => 'No accessories recorded that day.', _ => 'No daily offers recorded that day.' }))
          else if (tab == 'bundles')
            bundles(day)
          else
            _offers(context, s, puuid, _ids(day), day.date, night: tab == 'night'),
        ]),
      ),
    ];
    final monthPart = <Widget>[
      Text('THIS MONTH', style: VText.d(18, weight: FontWeight.w900)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: StatTile('${m.days}', 'Days')),
        const SizedBox(width: 6),
        Expanded(child: StatTile('${m.unique}', 'Skins')),
        const SizedBox(width: 6),
        Expanded(child: StatTile('${m.wishlistHits}', 'Hits')),
      ]),
    ];
    final calBox = ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...calendar, const SizedBox(height: 12), ...monthPart]));
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
      Text(riotId, style: VText.m(11)),
      const SizedBox(height: 4),
      if (wide)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 380, child: calBox),
          const SizedBox(width: 24),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: dayPart)),
        ])
      else ...[
        Center(child: calBox),
        const SizedBox(height: 14),
        ...dayPart,
      ],
    ]);
  }

  /// Every matching day, newest first, grouped by month with its count.
  Widget _list(BuildContext context, AppScope s, String puuid) {
    final wish = {...s.data.wishlist, ...s.data.priority};
    final days = ShopHistory.instance.days(puuid).where((d) => _keep(s, d, wish)).toList();
    if (days.isEmpty) return Center(child: Muted(ShopHistory.instance.days(puuid).isEmpty ? 'No store recorded yet for this account.' : 'No day matches these filters.'));
    final perMonth = <String, int>{};
    for (final d in days) {
      perMonth[d.date.substring(0, 7)] = (perMonth[d.date.substring(0, 7)] ?? 0) + 1;
    }
    final rows = <Widget>[];
    String? lastMonth;
    for (final day in days) {
      final mk = day.date.substring(0, 7);
      if (mk != lastMonth) {
        lastMonth = mk;
        final dt = DateTime.parse('$mk-01');
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
          child: Row(children: [
            Text('${_months[dt.month - 1].toUpperCase()} ${dt.year}', style: VText.d(16, weight: FontWeight.w900)),
            const Spacer(),
            Text('${perMonth[mk]} DAY${perMonth[mk] == 1 ? '' : 'S'}', style: VText.m(10)),
          ]),
        ));
      }
      final ids = _ids(day);
      final hit = ids.any(wish.contains);
      final open = openDays.contains(day.date);
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Panel(
          accent: hit ? VColors.red : (open ? VColors.lineHi : null),
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InkWell(
              onTap: () => setState(() => open ? openDays.remove(day.date) : openDays.add(day.date)),
              child: Row(children: [
                SizedBox(width: 92, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(niceDay(day.date).toUpperCase(), style: VText.m(10, color: VColors.text)),
                  Text(_howLabel(day.how), style: VText.m(8, color: day.how == 'auto' ? VColors.green : day.how == 'restored' ? VColors.gold : VColors.muted)),
                  if (day.night.isNotEmpty) Text('NIGHT MARKET', style: VText.m(8, color: VColors.violet)),
                  if (hit) Text('WISHLIST', style: VText.m(8, color: VColors.red)),
                ])),
                if (!open)
                  for (final id in ids.take(tab == 'night' ? 6 : 4))
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Tooltip(
                          message: s.catalog.item(id).name,
                          child: Container(
                            height: 46,
                            decoration: BoxDecoration(
                              color: VColors.panel2,
                              border: Border.all(color: wish.contains(id) ? VColors.red : itemColor(s.catalog.item(id)).withValues(alpha: 0.5)),
                            ),
                            child: Art(s.catalog.item(id), height: 30),
                          ),
                        ),
                      ),
                    )
                else
                  Expanded(child: Text('${ids.length} ${switch (tab) { 'night' => 'NIGHT MARKET OFFERS', 'accessories' => 'ACCESSORIES', 'bundles' => 'BUNDLES', 'all' => 'OFFERS', _ => 'DAILY OFFERS' }}', style: VText.m(10))),
                AnimatedRotation(turns: open ? 0.5 : 0, duration: const Duration(milliseconds: 200), child: const Icon(Icons.expand_more, color: VColors.muted)),
              ]),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: !open
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        _offers(context, s, puuid, ids, day.date, night: tab == 'night'),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(onPressed: () => _jump(day.day), icon: const Icon(Icons.calendar_month, size: 16), label: const Text('SEE IN THE CALENDAR')),
                        ),
                      ]),
                    ),
            ),
          ]),
        ),
      ));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 40), children: rows);
  }

  Widget _records(BuildContext context, AppScope s, String puuid) {
    final all = wishRecords(s, puuid);
    // Currently wished only, or every item you ever wished for (8.3).
    final recs = recordsNowOnly ? all.where((r) => r.current).toList() : all;
    final switcher = CutTabs(
      tabs: [('now', 'Wished now ${all.where((r) => r.current).length}'), ('all', 'All ${all.length}')],
      value: recordsNowOnly ? 'now' : 'all',
      onChanged: (v) => setState(() => recordsNowOnly = v == 'now'),
    );
    if (recs.isEmpty && all.isNotEmpty) {
      return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
        switcher,
        const Padding(padding: EdgeInsets.all(24), child: Center(child: Muted('None of the skins you wished for is on your wishlist now.'))),
      ]);
    }
    if (recs.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: Muted('Wish records start when you add a skin to your wishlist: VALOWISH then notes when it shows up in your store and when you buy it.')));
    }
    final seen = recs.where((r) => r.daysToSeen != null).toList();
    final bought = recs.where((r) => r.bought != null).length;
    final inBundles = recs.where((r) => r.inBundle).length;
    final guessed = recs.where((r) => r.estimated).length;
    final waits = seen.map((r) => r.daysToSeen!).toList()..sort();
    final avg = waits.isEmpty ? null : waits.reduce((a, b) => a + b) / waits.length;
    final stillWaiting = recs.where((r) => r.seen == null).map((r) => r.waiting).fold<int>(0, (a, b) => a > b ? a : b);
    final longest = [if (waits.isNotEmpty) waits.last, stillWaiting].fold<int>(0, (a, b) => a > b ? a : b);
    String d(num? v) => v == null ? '—' : '${v is double ? v.toStringAsFixed(1) : v}d';
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
      switcher,
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        SizedBox(width: 160, child: StatTile(d(avg), 'AVG WAIT')),
        SizedBox(width: 160, child: StatTile('$bought', 'BOUGHT ($bought ${bought == 1 ? 'TIME' : 'TIMES'})')),
        SizedBox(width: 160, child: StatTile(d(waits.isEmpty ? null : waits.first), 'FASTEST')),
        SizedBox(width: 160, child: StatTile(d(longest), 'LONGEST WAIT')),
        SizedBox(width: 160, child: StatTile('${seen.length}', 'SEEN')),
        SizedBox(width: 160, child: StatTile('$inBundles', 'SEEN IN A BUNDLE')),
      ]),
      const SizedBox(height: 6),
      const Muted('Wait: days from adding an item to your wishlist until it showed up in your store (Daily Store, Night Market, Accessories, or inside a bundle like Run It Back). Tap the pencil to change any record.', size: 11),
      if (guessed > 0)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Muted('$guessed wished before wish records existed (no date was kept): they count from ${niceDay(utcDay(kWishRecordsStart))}. Edit one to set its real date.', size: 11),
        ),
      const SizedBox(height: 10),
      Row(children: [
        Text('RECORDS  ${recs.length}', style: VText.d(18, weight: FontWeight.w900)),
        const Spacer(),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [ButtonSegment(value: true, icon: Icon(Icons.view_agenda_outlined, size: 16)), ButtonSegment(value: false, icon: Icon(Icons.view_headline, size: 16))],
          selected: {bigRecords},
          onSelectionChanged: (v) => setState(() => bigRecords = v.first),
        ),
      ]),
      const SizedBox(height: 8),
      for (final r in recs)
        Builder(builder: (context) {
          final it = s.catalog.item(r.id);
          if (!it.known && it.kind.isNotEmpty) s.catalog.ensure(it.kind);
          final status = switch (r.state) {
            'bought' => ('BOUGHT', VColors.green),
            'seen' => (r.inBundle ? 'SEEN IN A BUNDLE' : 'SEEN', VColors.gold),
            _ => ('WAITING ${r.waiting}d', VColors.muted),
          };
          if (!bigRecords) {
            return CosmeticRow(item: it, onTap: () => openSkin(context, r.id), onLongPress: () => _editWish(context, s, r), trailing: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(r.daysToSeen == null ? status.$1 : '${r.daysToSeen}d', style: VText.m(11, color: status.$2)),
            ));
          }
          String day(DateTime? t) => t == null ? '—' : niceDay(utcDay(t));
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              onTap: () => openSkin(context, r.id),
              child: Panel(
                accent: status.$2,
                child: Row(children: [
                  SizedBox(width: 90, height: 56, child: Art(it, height: 44)),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(it.name, style: VText.d(16, weight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Wrap(spacing: 12, runSpacing: 4, children: [
                      _fact('WISHED', '${day(r.wished)}${r.estimated ? ' *' : ''}'),
                      _fact('SEEN', day(r.seen)),
                      if (r.via.isNotEmpty) _fact('WHERE', r.via.toUpperCase()),
                      _fact('BOUGHT', day(r.bought)),
                      _fact('DAYS WAITED', r.daysToSeen == null ? '${r.waiting}+' : '${r.daysToSeen}'),
                    ]),
                    if (r.estimated || r.edited || !r.current)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                            [if (r.estimated) '* no wished date kept: counted from ${niceDay(utcDay(kWishRecordsStart))}', if (r.edited) 'EDITED BY YOU', if (!r.current) 'NO LONGER ON YOUR WISHLIST'].join(' · '),
                            style: VText.m(8, color: VColors.muted)),
                      ),
                  ])),
                  Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    TagChip(status.$1, color: status.$2),
                    IconButton(tooltip: 'Edit this record', visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => _editWish(context, s, r)),
                  ]),
                ]),
              ),
            ),
          );
        }),
    ]);
  }

  /// Edit a wish record: wished, seen and bought dates, and the status. Empty = worked out by itself.
  Future<void> _editWish(BuildContext context, AppScope s, WishRecord r) async {
    final it = s.catalog.item(r.id);
    final e = Map<String, dynamic>.from(s.data.wishEdits[r.id] as Map? ?? const {});
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        String shown(String k, DateTime? auto) {
          if (e.containsKey(k)) return e[k] == null || '${e[k]}'.isEmpty ? 'Not yet' : niceDay(utcDay(DateTime.parse('${e[k]}')));
          return auto == null ? 'Not yet (automatic)' : '${niceDay(utcDay(auto))} (automatic)';
        }

        Future<void> pick(String k, DateTime? current) async {
          final d = await showDatePicker(context: c, initialDate: current ?? DateTime.now(), firstDate: DateTime(2020, 6), lastDate: DateTime.now());
          if (d != null) set(() => e[k] = DateTime.utc(d.year, d.month, d.day, 12).toIso8601String());
        }

        Widget row(String k, String label, DateTime? auto) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(label, style: VText.b(13, weight: FontWeight.w700)),
              subtitle: Text(shown(k, auto), style: VText.m(10)),
              trailing: Wrap(children: [
                IconButton(tooltip: 'Pick a date', icon: const Icon(Icons.edit_calendar_outlined, size: 20), onPressed: () => pick(k, auto)),
                if (k != 'wished') IconButton(tooltip: 'Not yet', icon: const Icon(Icons.block, size: 20), onPressed: () => set(() => e[k] = '')),
                IconButton(tooltip: 'Automatic', icon: const Icon(Icons.auto_mode, size: 20), onPressed: () => set(() => e.remove(k))),
              ]),
            );
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('EDIT WISH RECORD', style: VText.d(20, weight: FontWeight.w900)),
              Text(it.known ? it.name : r.id, style: VText.b(13, color: VColors.muted)),
              const SizedBox(height: 8),
              row('wished', 'Wished on', r.estimated ? null : r.wished),
              row('seen', 'First seen in your store', r.seen),
              row('bought', 'Bought on', r.bought),
              const SizedBox(height: 6),
              Text('STATUS', style: VText.m(10)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, children: [
                for (final st in const [('auto', 'Automatic'), ('waiting', 'Waiting'), ('seen', 'Seen'), ('bought', 'Bought')])
                  CutChip(label: st.$2.toUpperCase(), selected: '${e['status'] ?? 'auto'}' == st.$1, onTap: () => set(() => e['status'] = st.$1)),
              ]),
              const SizedBox(height: 6),
              const Muted('Automatic dates come from your Store History (Daily Store, Night Market, Accessories and bundles), counting from the wished date, and from your purchases.', size: 10),
              const SizedBox(height: 12),
              Row(children: [
                TextButton(
                    onPressed: () {
                      final all = s.data.wishEdits..remove(r.id);
                      s.data.db['wishEdits'] = all;
                      s.data.save();
                      Navigator.pop(c);
                    },
                    child: const Text('RESET ALL')),
                const Spacer(),
                FilledButton(
                    onPressed: () {
                      final all = s.data.wishEdits;
                      if (e.isEmpty || (e.length == 1 && e['status'] == 'auto')) {
                        all.remove(r.id);
                      } else {
                        all[r.id] = Map<String, dynamic>.from(e)..removeWhere((k, v) => k == 'status' && v == 'auto');
                      }
                      s.data.db['wishEdits'] = all;
                      s.data.save();
                      Navigator.pop(c);
                    },
                    child: const Text('SAVE')),
              ]),
            ]),
          ),
        );
      }),
    );
    if (mounted) setState(() {});
  }

  Widget _fact(String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(k, style: VText.m(8)),
        Text(v, style: VText.b(12, weight: FontWeight.w700)),
      ]);

  /// The days that match the filters, as a PDF to keep or share.
  Future<void> _export(BuildContext context, AppScope s, String puuid, String riotId) async {
    setState(() => exporting = true);
    try {
      final wish = {...s.data.wishlist, ...s.data.priority};
      final days = ShopHistory.instance.days(puuid).where((d) => _keep(s, d, wish)).toList();
      final what = switch (tab) { 'night' => 'Night Market', 'accessories' => 'Accessories', 'bundles' => 'Bundles', 'all' => 'Every store', _ => 'Daily Store' };
      if (context.mounted) toast(context, 'Making the PDF…');
      String urlOf(String id) {
        final it = s.catalog.item(id);
        return it.kind.contains('bundle') ? (it.hero.isNotEmpty ? it.hero : it.icon) : (it.icon.isNotEmpty ? it.icon : it.hero);
      }
      // 13.0: every picture at once (8 at a time), each only once.
      final byUrl = await pdfPictures([for (final d in days) for (final id in _ids(d)) urlOf(id)]);
      Future<Uint8List?> picFor(String id) async => byUrl[urlOf(id)];
      String section(ShopDay d, String id) => d.night.contains(id)
          ? 'Night Market'
          : d.accessories.contains(id)
              ? 'Accessories'
              : d.bundles.contains(id)
                  ? 'Bundles'
                  : 'Daily Store';
      final rows = <(String, String, String, List<PdfOffer>)>[];
      for (final d in days) {
        final how = d.how == 'auto' ? 'Recorded automatically' : d.how == 'restored' ? 'Restored from purchases' : 'Recorded in the app';
        final groups = <String, List<String>>{};
        for (final id in _ids(d)) {
          groups.putIfAbsent(section(d, id), () => []).add(id);
        }
        for (final g in groups.entries) {
          rows.add((niceDay(d.date), how, g.key, [
            for (final id in g.value)
              PdfOffer(
                name: s.catalog.item(id).known ? s.catalog.item(id).name : 'Unknown item',
                detail: s.catalog.item(id).edition,
                wished: wish.contains(id),
                image: await picFor(id),
                wide: g.key == 'Bundles',
              ),
          ]));
        }
      }
      final bytes = await buildStoreHistoryPdfInBackground(
        title: 'VALOWISH · Store History · $what',
        subtitle: '$riotId · ${days.length} day${days.length == 1 ? '' : 's'}${wishesOnly ? ' · wishes only' : ''}${query.isEmpty ? '' : ' · "$query"'}',
        rows: rows,
      );
      final msg = await saveOrSharePdf(bytes, 'VALOWISH-store-history-${utcDay(DateTime.now())}');
      if (context.mounted) toast(context, msg);
    } catch (e) {
      if (context.mounted) toast(context, 'Couldn\'t export: $e');
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Widget _offers(BuildContext context, AppScope s, String puuid, List<String> ids, String date, {bool night = false}) {
    return GridView.count(
      crossAxisCount: MediaQuery.sizeOf(context).width >= 700 ? 4 : 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
      childAspectRatio: 1.0,
      children: [
        for (final id in ids)
          Builder(builder: (context) {
            final before = ShopHistory.instance.seen(puuid, id, before: date);
            final it = s.catalog.item(id);
            return CosmeticCard(
              item: it,
              onTap: () => openSkin(context, id),
              badges: [
                if (s.data.wishlist.contains(id)) const Icon(Icons.favorite, color: VColors.red, size: 18),
                if (before.count == 0) const TagChip('First record!', color: VColors.gold)
                else TagChip('Seen ${before.count + 1}× · last ${niceDay(before.last!)}'),
              ],
            );
          }),
      ],
    );
  }
}

/// Opens the statistics on their own (from older links).
/// The four stores of Store History as angular VALORANT tabs with their colour,
/// icon and the number of days recorded.
class _StoreTypeTabs extends StatelessWidget {
  const _StoreTypeTabs({required this.selected, required this.counts, required this.onSelect});
  final String selected;
  final Map<String, int> counts;
  final ValueChanged<String> onSelect;

  static const kinds = [
    ('all', 'ALL', Icons.dashboard_outlined, VColors.text),
    ('daily', 'DAILY STORE', Icons.storefront, VColors.red),
    ('accessories', 'ACCESSORIES', Icons.style_outlined, VColors.gold),
    ('night', 'NIGHT MARKET', Icons.nightlight_round, VColors.violet),
    ('bundles', 'BUNDLES', Icons.inventory_2_outlined, VColor(0xFF4AA3DF)),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 700;
    Widget one((String, String, IconData, Color) k) {
      final on = selected == k.$1;
      return InkWell(
        onTap: () => onSelect(k.$1),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: ShapeDecoration(
            color: on ? k.$4.withValues(alpha: 0.18) : VColors.panel,
            shape: cutShape(cut: 10, side: BorderSide(color: on ? k.$4 : VColors.line, width: on ? 1.5 : 1)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(k.$3, size: 18, color: on ? k.$4 : VColors.muted),
              const Spacer(),
              Container(width: 14, height: 2, color: on ? k.$4 : VColors.line),
            ]),
            const SizedBox(height: 6),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(k.$2, style: VText.d(15, weight: FontWeight.w900, color: on ? VColors.text : VColors.muted))),
            Text('${counts[k.$1] ?? 0} DAYS', style: VText.m(9, color: on ? k.$4 : VColors.muted)),
          ]),
        ),
      );
    }

    if (!wide) {
      // Phones: one compact row, so the days get the room.
      Widget small((String, String, IconData, Color) k) {
        final on = selected == k.$1;
        return InkWell(
          onTap: () => onSelect(k.$1),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
            decoration: ShapeDecoration(
              color: on ? k.$4.withValues(alpha: 0.18) : VColors.panel,
              shape: cutShape(cut: 7, side: BorderSide(color: on ? k.$4 : VColors.line, width: on ? 1.5 : 1)),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(k.$3, size: 16, color: on ? k.$4 : VColors.muted),
              const SizedBox(height: 2),
              FittedBox(fit: BoxFit.scaleDown, child: Text(k.$2, style: VText.d(11, weight: FontWeight.w900, color: on ? VColors.text : VColors.muted))),
              Text('${counts[k.$1] ?? 0}D', style: VText.m(8, color: on ? k.$4 : VColors.muted)),
            ]),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: Row(children: [
          for (var i = 0; i < kinds.length; i++) ...[
            if (i > 0) const SizedBox(width: 5),
            Expanded(child: small(kinds[i])),
          ],
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(children: [for (final k in kinds) Expanded(child: Padding(padding: const EdgeInsets.only(right: 6), child: one(k)))]),
    );
  }
}

class ShopStatsScreen extends StatelessWidget {
  const ShopStatsScreen({super.key, required this.puuid, required this.riotId});
  final String puuid, riotId;
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('STORE STATISTICS')), body: ShopStatsView(puuid: puuid, riotId: riotId));
}

class ShopStatsView extends StatefulWidget {
  const ShopStatsView({super.key, required this.puuid, required this.riotId});
  final String puuid, riotId;
  @override
  State<ShopStatsView> createState() => _ShopStatsViewState();
}

class _ShopStatsViewState extends State<ShopStatsView> {
  /// Your wishlist in the shop: 'seen', 'never' or 'all'.
  String wishView = 'seen';
  int period = 30; // days; 0 = all time

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final now = DateTime.now().toUtc();
      final from = period == 0 ? null : utcDay(now.subtract(Duration(days: period - 1)));
      final wish = s.data.wishlist.toSet();
      final st = ShopHistory.instance.stats(widget.puuid, from: from, to: utcDay(now), wishlist: wish,
          weaponOf: (id) => s.catalog.item(id).weapon, editionOf: (id) => s.catalog.item(id).edition);
      final all = ShopHistory.instance.days(widget.puuid);
      final range = from == null ? (all.isEmpty ? 'No records yet' : '${niceDay(all.last.date)} – ${niceDay(all.first.date)}') : '${niceDay(from)} – ${niceDay(utcDay(now))}';
      // Wishlisted skins: how long since last seen.
      final gaps = <(Item, int?)>[];
      for (final id in wish) {
        final seen = ShopHistory.instance.seen(widget.puuid, id);
        gaps.add((s.catalog.item(id), seen.last == null ? null : now.difference(DateTime.parse('${seen.last}T00:00:00Z')).inDays));
      }
      final seenCount = gaps.where((g) => g.$2 != null).length, neverCount = gaps.length - seenCount;
      // Seen, never seen, or both (8.2.1): picked right on this page.
      if (wishView == 'seen') gaps.removeWhere((g) => g.$2 == null);
      if (wishView == 'never') gaps.removeWhere((g) => g.$2 != null);
      gaps.sort((a, b) => (b.$2 ?? 1 << 30).compareTo(a.$2 ?? 1 << 30));
      Widget bars(Map<String, int> m, Color Function(String) color) {
        if (m.isEmpty) return const Muted('Nothing recorded yet.');
        final total = m.values.fold<int>(0, (a, b) => a + b);
        final e = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        return Column(children: [
          for (final x in e)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                SizedBox(width: 90, child: Text(x.key, style: VText.b(12))),
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: x.value / total, minHeight: 10, backgroundColor: VColors.line, color: color(x.key)))),
                SizedBox(width: 70, child: Text('${x.value} · ${(100 * x.value / total).round()}%', textAlign: TextAlign.right, style: VText.m(10))),
              ]),
            ),
        ]);
      }

      // Days recorded per month (newest first).
      final perMonth = <String, int>{};
      for (final d in all) {
        perMonth[d.date.substring(0, 7)] = (perMonth[d.date.substring(0, 7)] ?? 0) + 1;
      }
      return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
          Text(widget.riotId, style: VText.m(11)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, children: [
            for (final p in const [7, 30, 90, 0])
              ChoiceChip(label: Text(p == 0 ? 'ALL TIME' : 'LAST $p DAYS'), selected: period == p, onSelected: (_) => setState(() => period = p)),
          ]),
          const SizedBox(height: 4),
          Muted(range, size: 11),
          const SizedBox(height: 12),
          Text('OVERVIEW', style: VText.d(18, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final t in [
              ('${st.days}', 'Recorded days'),
              ('${st.offers}', 'Total offers'),
              ('${st.unique}', 'Unique skins'),
              ('${st.wishlistHits}', 'Wishlist hits'),
              ('${(st.hitRate * 100).round()}%', 'Days with a hit'),
            ])
              SizedBox(width: 150, child: StatTile(t.$1, t.$2)),
          ]),
          const SizedBox(height: 16),
          Text('WEAPON DISTRIBUTION', style: VText.d(18, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          bars(st.byWeapon, (_) => VColors.red),
          const SizedBox(height: 16),
          Text('TIER DISTRIBUTION', style: VText.d(18, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          bars(st.byEdition, (e) => Color(editionNamed(e)?.color ?? 0xFF6B7682)),
          if (st.mostSeen.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('MOST SEEN', style: VText.d(18, weight: FontWeight.w900)),
            const SizedBox(height: 6),
            for (final e in st.mostSeen)
              CosmeticRow(item: s.catalog.item(e.key), onTap: () => openSkin(context, e.key), trailing: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text('${e.value}×', style: VText.d(16, color: VColors.gold)),
              )),
          ],
          if (seenCount + neverCount > 0) ...[
            const SizedBox(height: 16),
            Text('YOUR WISHLIST IN THE SHOP', style: VText.d(18, weight: FontWeight.w900)),
            const Muted('Days since each wishlisted skin was last in your daily store.', size: 11),
            const SizedBox(height: 8),
            CutTabs(
              tabs: [('seen', 'Seen $seenCount'), ('never', 'Never seen $neverCount'), ('all', 'Both ${seenCount + neverCount}')],
              value: wishView,
              onChanged: (v) => setState(() => wishView = v),
            ),
            const SizedBox(height: 6),
            if (gaps.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Muted(wishView == 'never' ? 'Every wishlisted skin has been in your store.' : 'None of your wishlisted skins has been in your store yet.', size: 12)),
            for (final g in gaps.take(15))
              CosmeticRow(item: g.$1, onTap: () => openSkin(context, g.$1.id), trailing: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(g.$2 == null ? 'NEVER' : '${g.$2}d', style: VText.m(11, color: g.$2 == null ? VColors.muted : VColors.text)),
              )),
          ],
          if (perMonth.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('DAYS RECORDED PER MONTH', style: VText.d(18, weight: FontWeight.w900)),
            const SizedBox(height: 8),
            for (final e in perMonth.entries.take(12))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  SizedBox(width: 90, child: Text('${_short[int.parse(e.key.substring(5)) - 1]} ${e.key.substring(0, 4)}', style: VText.b(12))),
                  Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(
                    value: e.value / DateTime.utc(int.parse(e.key.substring(0, 4)), int.parse(e.key.substring(5)) + 1, 0).day,
                    minHeight: 10, backgroundColor: VColors.line, color: VColors.green))),
                  SizedBox(width: 70, child: Text('${e.value} / ${DateTime.utc(int.parse(e.key.substring(0, 4)), int.parse(e.key.substring(5)) + 1, 0).day}', textAlign: TextAlign.right, style: VText.m(10))),
                ]),
              ),
          ],
          const SizedBox(height: 16),
          Text('HOW RECORDS WERE CAPTURED', style: VText.d(18, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          Panel(child: Text('${st.app} opened in the app · ${st.auto} automatic', style: VText.b(13))),
          const SizedBox(height: 10),
          const Muted('Store rotations are random: these numbers describe your past stores, they don\'t predict the next one.', size: 11),
        ])));
    });
  }
}


/// A bundle in Store History, shown like the Store's Bundles tab (8.2): the whole
/// banner, its name and price, what you own, and every item with its price.
class HistoryBundleCard extends StatefulWidget {
  const HistoryBundleCard({super.key, required this.id});
  final String id;
  @override
  State<HistoryBundleCard> createState() => _HistoryBundleCardState();
}

class _HistoryBundleCardState extends State<HistoryBundleCard> {
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final id = widget.id;
    final item = s.catalog.item(id.startsWith('bundles:') ? id : 'bundles:$id');
    final c = bundleContents(s, item);
    final owned = c.lines.where((l) => s.data.owns(l.item.id)).length;
    final header = InkWell(
      onTap: () => setState(() => open = !open),
      child: Row(children: [
        SizedBox(
          width: 150,
          height: 84,
          child: item.icon.isNotEmpty ? webImage(item.icon, fit: BoxFit.cover, cacheWidth: 600, errorBuilder: (_, __, ___) => const SizedBox.shrink()) : const ColoredBox(color: VColors.raised),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.known ? item.name.toUpperCase() : 'BUNDLE', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(17, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            Wrap(spacing: 10, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (c.price != null) CurrencyAmount(Currency.vp, c.price!, size: 13, color: VColors.gold),
              if (c.lines.isNotEmpty) Text('$owned/${c.lines.length} OWNED', style: VText.m(10, color: owned == c.lines.length ? VColors.green : VColors.muted)),
            ]),
          ]),
        ),
        IconButton(tooltip: 'Open the bundle', icon: const Icon(Icons.open_in_new, size: 18), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BundlePage(id: item.id)))),
        Icon(open ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
        const SizedBox(width: 6),
      ]),
    );
    // Folded by default and never wider than a phone-sized card, even on desktop.
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Panel(
          padding: EdgeInsets.zero,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            header,
            if (open) ...[
              AspectRatio(
                aspectRatio: 1.78,
                child: item.icon.isNotEmpty ? webImage(item.icon, fit: BoxFit.cover, cacheWidth: 1400, errorBuilder: (_, __, ___) => const SizedBox.shrink()) : const ColoredBox(color: VColors.raised),
              ),
              if (c.lines.isNotEmpty)
                SizedBox(
                  height: 96,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(8),
                    itemCount: c.lines.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (context, i) {
                      final l = c.lines[i];
                      final mine = s.data.owns(l.item.id);
                      return InkWell(
                        onTap: () => openSkin(context, l.item.id),
                        child: Container(
                          width: 120,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(color: VColors.panel2, border: Border.all(color: mine ? VColors.green : VColors.line)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(child: Center(child: l.item.icon.isEmpty ? const SizedBox() : webImage(l.item.icon, fit: BoxFit.contain))),
                            Text(l.item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(10, weight: FontWeight.w700)),
                            Text(mine ? 'OWNED' : (l.included ? 'INCLUDED' : (l.price ?? l.basePrice) == null ? '' : '${l.price ?? l.basePrice} VP'), style: VText.m(8, color: mine ? VColors.green : VColors.gold)),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ]),
        ),
      ),
    );
  }
}
