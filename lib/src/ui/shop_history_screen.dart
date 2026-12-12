// Shop History for the active Riot profile: a month calendar of recorded
// stores, the selected day's offers, this month's numbers and full statistics.
import 'package:flutter/material.dart';

import '../data/catalog.dart';
import '../data/shop_history.dart';
import 'cosmetics.dart';
import 'profiles.dart';
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _short = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String niceDay(String date) {
  final d = DateTime.parse(date);
  return '${_short[d.month - 1]} ${d.day}, ${d.year}';
}

class ShopHistoryScreen extends StatefulWidget {
  const ShopHistoryScreen({super.key});
  @override
  State<ShopHistoryScreen> createState() => _ShopHistoryScreenState();
}

class _ShopHistoryScreenState extends State<ShopHistoryScreen> {
  late DateTime month;
  late String selected;
  bool list = false;
  String tab = 'daily'; // daily · accessories · bundles · night

  @override
  void initState() {
    super.initState();
    final now = DateTime.now().toUtc();
    month = DateTime.utc(now.year, now.month);
    selected = utcDay(now);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ShopHistory.instance,
      builder: (context, _) => Live(builder: (context, s) {
        final a = riotLive(s) ? s.riot.active : null;
        return Scaffold(
          appBar: AppBar(title: const Text('SHOP HISTORY'), actions: [
            IconButton(
              tooltip: list ? 'Calendar' : 'List of days',
              icon: Icon(list ? Icons.calendar_month : Icons.view_list),
              onPressed: () => setState(() => list = !list),
            ),
          ]),
          body: a == null
              ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Muted('Shop History is kept per Riot account. Switch to a Riot profile to see it.')))
              : Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 'daily', label: Text('DAILY')),
                          ButtonSegment(value: 'accessories', label: Text('ACCESSORIES')),
                          ButtonSegment(value: 'bundles', label: Text('BUNDLES')),
                          ButtonSegment(value: 'night', label: Text('NIGHT MARKET')),
                        ],
                        selected: {tab},
                        onSelectionChanged: (v) => setState(() => tab = v.first),
                      ),
                    ),
                  ),
                  Expanded(child: _body(context, s, a.puuid, a.riotId)),
                ]),
        );
      }),
    );
  }

  List<String> _ids(ShopDay d) => switch (tab) { 'accessories' => d.accessories, 'bundles' => d.bundles, 'night' => d.night, _ => d.daily };

  Widget _body(BuildContext context, AppScope s, String puuid, String riotId) {
    ShopHistory.instance.load(puuid);
    if (list) return _list(context, s, puuid);
    final h = ShopHistory.instance;
    final days = {for (final d in h.days(puuid)) d.date: d};
    final wish = s.data.wishlist.toSet();
    final first = DateTime.utc(month.year, month.month);
    final lead = (first.weekday + 6) % 7; // Monday first
    final inMonth = DateTime.utc(month.year, month.month + 1, 0).day;
    final today = utcDay(DateTime.now());
    final from = utcDay(first), to = utcDay(DateTime.utc(month.year, month.month, inMonth));
    final m = h.stats(puuid, from: from, to: to, wishlist: wish);
    final day = days[selected];
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final calendar = <Widget>[
      const SizedBox(height: 12),
      Row(children: [
        IconButton(onPressed: () => setState(() => month = DateTime.utc(month.year, month.month - 1)), icon: const Icon(Icons.chevron_left)),
        Expanded(child: Text('${_months[month.month - 1].toUpperCase()} ${month.year}', textAlign: TextAlign.center, style: VText.d(16, weight: FontWeight.w900))),
        IconButton(onPressed: () => setState(() => month = DateTime.utc(month.year, month.month + 1)), icon: const Icon(Icons.chevron_right)),
        TextButton(
          onPressed: () => setState(() {
            final n = DateTime.now().toUtc();
            month = DateTime.utc(n.year, n.month);
            selected = today;
          }),
          child: const Text('TODAY'),
        ),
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
          final hit = rec != null && _ids(rec).any(wish.contains);
          final sel = date == selected;
          return InkWell(
            onTap: () => setState(() => selected = date),
            child: Container(
              margin: const EdgeInsets.all(2),
              decoration: ShapeDecoration(
                color: sel ? VColors.red.withValues(alpha: 0.18) : null,
                shape: cutShape(cut: 6, side: BorderSide(color: sel ? VColors.red : (date == today ? VColors.lineHi : Colors.transparent))),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('${i - lead + 1}', style: VText.b(12, color: rec != null ? VColors.text : VColors.dim, weight: FontWeight.w700)),
                const SizedBox(height: 3),
                Container(width: hit ? 8 : 5, height: hit ? 8 : 5,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: rec == null ? Colors.transparent : hit ? VColors.red : VColors.muted)),
              ]),
            ),
          );
        },
      ),
      const Padding(padding: EdgeInsets.only(top: 4), child: Muted('Date basis: UTC (the store resets at 00:00 UTC). A red dot is a day with a wishlisted skin.', size: 10)),
    ];
    final dayPart = <Widget>[
      Text('STORE ON ${niceDay(selected).toUpperCase()}', style: VText.d(18, weight: FontWeight.w900)),
      const SizedBox(height: 8),
      if (day == null)
        const Panel(child: Muted('No store recorded that day.'))
      else if (_ids(day).isEmpty)
        Panel(child: Muted(switch (tab) { 'night' => 'No Night Market that day.', 'bundles' => 'No bundles recorded that day.', 'accessories' => 'No accessories recorded that day.', _ => 'No daily offers recorded that day.' }))
      else if (tab == 'bundles')
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final b in day.bundles) ActionChip(label: Text(s.catalog.item(b).known ? s.catalog.item(b).name : 'Bundle'), onPressed: () => openSkin(context, b)),
        ])
      else
        _offers(context, s, puuid, _ids(day), day.date, night: tab == 'night'),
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
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ShopStatsScreen(puuid: puuid, riotId: riotId))),
        icon: const Icon(Icons.bar_chart),
        label: const Text('VIEW DETAILED STATISTICS'),
      ),
    ];
    // A small calendar: at most 380 wide. On desktop it sits beside the selected day.
    final calBox = ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...calendar, const SizedBox(height: 12), ...monthPart]));
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
      Text(riotId, style: VText.m(11)),
      const SizedBox(height: 8),
      Panel(
        accent: VColors.green,
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          const Icon(Icons.history_toggle_off, color: VColors.green),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('AUTOMATIC STORE HISTORY', style: VText.d(16, weight: FontWeight.w800)),
            const Muted('Recorded every time this account\'s store loads, and right after each daily reset: in the background on Android, while VALOWISH is open elsewhere.', size: 11),
          ])),
          const TagChip('Active', color: VColors.green),
        ]),
      ),
      const SizedBox(height: 12),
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

  /// Every recorded day, newest first, with its offers in one row.
  Widget _list(BuildContext context, AppScope s, String puuid) {
    final days = ShopHistory.instance.days(puuid);
    final wish = s.data.wishlist.toSet();
    if (days.isEmpty) return const Center(child: Muted('No store recorded yet for this account.'));
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 40),
      itemCount: days.length,
      itemBuilder: (context, i) {
        final day = days[i];
        final ids = _ids(day);
        final hit = ids.any(wish.contains);
        if (ids.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: InkWell(
            onTap: () => setState(() {
              selected = day.date;
              final d = DateTime.parse(day.date);
              month = DateTime.utc(d.year, d.month);
              list = false;
            }),
            child: Panel(
              accent: hit ? VColors.red : null,
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                SizedBox(width: 92, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(niceDay(day.date).toUpperCase(), style: VText.m(10, color: VColors.text)),
                  if (day.night.isNotEmpty) Text('NIGHT MARKET', style: VText.m(8, color: VColors.violet)),
                  if (hit) Text('WISHLIST', style: VText.m(8, color: VColors.red)),
                ])),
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
                  ),
              ]),
            ),
          ),
        );
      },
    );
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

class ShopStatsScreen extends StatefulWidget {
  const ShopStatsScreen({super.key, required this.puuid, required this.riotId});
  final String puuid, riotId;
  @override
  State<ShopStatsScreen> createState() => _ShopStatsScreenState();
}

class _ShopStatsScreenState extends State<ShopStatsScreen> {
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

      return Scaffold(
        appBar: AppBar(title: const Text('STORE STATISTICS')),
        body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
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
          if (gaps.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('YOUR WISHLIST IN THE SHOP', style: VText.d(18, weight: FontWeight.w900)),
            const Muted('Days since each wishlisted skin was last in your daily store.', size: 11),
            const SizedBox(height: 6),
            for (final g in gaps.take(15))
              CosmeticRow(item: g.$1, onTap: () => openSkin(context, g.$1.id), trailing: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(g.$2 == null ? 'NEVER' : '${g.$2}d', style: VText.m(11, color: g.$2 == null ? VColors.muted : VColors.text)),
              )),
          ],
          const SizedBox(height: 16),
          Text('HOW RECORDS WERE CAPTURED', style: VText.d(18, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          Panel(child: Text('${st.app} opened in the app · ${st.auto} automatic', style: VText.b(13))),
          const SizedBox(height: 10),
          const Muted('Store rotations are random: these numbers describe your past stores, they don\'t predict the next one.', size: 11),
        ]))),
      );
    });
  }
}
