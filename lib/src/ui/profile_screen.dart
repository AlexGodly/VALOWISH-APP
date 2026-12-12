import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/catalog.dart' show editionNamed;
import '../data/cloud.dart';
import '../engine/engine.dart' show fmt;
import 'match_screen.dart';
import 'profiles.dart';
import 'cosmetics.dart';
import 'riot_screens.dart';
import 'shell_tabs.dart';
import '../riot/riot_client.dart' show RiotAccount;
import 'skin_sheets.dart';
import 'theme.dart';
import 'widgets.dart';
import 'server_status_screen.dart';

/// Profile: Overview · Purchases · Matches · Riot accounts · Server status. On phones the tabs sit
/// above the dock like the other pages.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String tab = 'overview';

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final riot = riotLive(s) ? s.riot.active : null;
      final tabs = [
        ('overview', 'OVERVIEW', Icons.person_outline),
        ('purchases', 'PURCHASES', Icons.receipt_long_outlined),
        ('matches', 'MATCHES', Icons.sports_esports_outlined),
        ('accounts', 'RIOT ACCOUNTS', Icons.switch_account_outlined),
        ('servers', 'SERVER STATUS', Icons.dns_outlined),
      ];
      final Widget body = switch (tab) {
        'purchases' => const _PurchasesTab(),
        'matches' => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
            if (riot != null) const RiotProfileSection(rank: false) else const _NeedsRiot('Recent matches come from your Riot account.'),
          ]),
        'accounts' => const _AccountsTab(),
        'servers' => ServerStatusScreen(embedded: true, region: riot?.region),
        _ => _overview(context, s, riot),
      };
      if (ShellTabs.bottom(context)) {
        ShellTabs.publish('Profile', [
          TabRowSpec([for (final t in tabs) TabEntry(t.$1, t.$2.split(' ').first == 'RIOT' ? 'Accounts' : t.$1 == 'servers' ? 'Servers' : t.$2[0] + t.$2.substring(1).toLowerCase(), t.$3)], tab,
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
                  avatar: Icon(t.$3, size: 16, color: tab == t.$1 ? Colors.white : VColors.muted),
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

  Widget _overview(BuildContext context, AppScope s, RiotAccount? riot) {
    final d = s.data;
    Widget stat(String label, String value) => Expanded(child: StatTile(value, label));
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
      ScreenTitle(riot?.gameName ?? (d.name.isEmpty ? 'Profile' : d.name), eyebrow: riot != null ? 'riot · ${riot.riotId}' : 'profile',
          trailing: IconButton(tooltip: 'Edit VALOWISH name', icon: const Icon(Icons.edit_outlined, color: VColors.muted), onPressed: () async {
            final v = await askText(context, title: 'YOUR NAME', initial: d.name);
            if (v != null) d.setName(v);
          })),
      Row(children: [stat('OWNED', fmt(d.owned.length)), const SizedBox(width: 8), stat('WISHLIST', fmt(d.wishlist.length)), const SizedBox(width: 8), stat('VP', fmt(d.vp))]),
      if (riot != null) ...[
        const SizedBox(height: 16),
        const RiotProfileSection(matches: false),
      ],
      const SizedBox(height: 16),
      CloudCard(),
    ]);
  }
}

class _NeedsRiot extends StatelessWidget {
  const _NeedsRiot(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(text, style: VText.b(13)),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RiotAccountsScreen())), child: const Text('RIOT ACCOUNTS')),
        ]),
      );
}

/// Purchases: the ones VALOWISH saw on your Riot account plus the ones you recorded.
class _PurchasesTab extends StatefulWidget {
  const _PurchasesTab();
  @override
  State<_PurchasesTab> createState() => _PurchasesTabState();
}

class _PurchasesTabState extends State<_PurchasesTab> {
  bool _checked = false;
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
      rows.add((date: DateTime.tryParse('${r['date']}') ?? DateTime(2000), r: r, fromRiot: false));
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
      if (source == 'riot' && !x.fromRiot) return false;
      if (source == 'recorded' && x.fromRiot) return false;
      if (kinds.isNotEmpty && !kinds.contains(it.kind)) return false;
      if (editions.isNotEmpty && !editions.contains(it.editionInfo?.name ?? '')) return false;
      final dt = x.date.toLocal();
      if (period == 'month' && (dt.year != now.year || dt.month != now.month)) return false;
      if (period == '30' && now.difference(dt).inDays > 30) return false;
      if (period == 'year' && dt.year != now.year) return false;
      if (period.startsWith('y:') && '${dt.year}' != period.substring(2)) return false;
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
    for (final x in shown) {
      if (x.r['logged'] == true) continue;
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
    final filtered = source != 'all' || period != 'all' || kinds.isNotEmpty || editions.isNotEmpty || q.isNotEmpty;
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
        final inMonth = shown.where((y) => '${y.date.toLocal().year}-${y.date.toLocal().month.toString().padLeft(2, '0')}' == m && y.r['currency'] != 'kc' && y.r['logged'] != true);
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
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
      Row(children: [
        Expanded(child: Text('PURCHASE HISTORY', style: VText.d(24, weight: FontWeight.w900))),
        if (riot != null)
          s.riot.extrasBusy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : IconButton(tooltip: 'Check my Riot account', icon: const Icon(Icons.refresh, color: VColors.muted), onPressed: () => s.riot.checkPurchases(s.catalog)),
      ]),
      Text(
        '${shown.length}${filtered ? ' OF ${rows.length}' : ''} PURCHASE${shown.length == 1 ? '' : 'S'}'
        '${spent > 0 ? ' · ${vpText(spent)} SPENT' : ''}${kc > 0 ? ' · ${fmt(kc)} KC' : ''}'
        '${shown.isNotEmpty && spent > 0 ? ' · ${vpText((spent / shown.where((x) => x.r['currency'] != 'kc').length.clamp(1, 1 << 30)).round())} AVERAGE' : ''}',
        style: VText.m(10),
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
        Row(children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final p in [('all', 'All time'), ('month', 'This month'), ('30', 'Last 30 days'), ('year', 'This year'), for (final y in years.skip(1)) ('y:$y', '$y')])
                  chip(p.$2, period == p.$1, () => period = p.$1),
              ]),
            ),
          ),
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
            child: const Padding(padding: EdgeInsets.all(8), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.sort, size: 18), SizedBox(width: 4), Text('SORT')])),
          ),
        ]),
        Wrap(children: [
          chip('All sources', source == 'all', () => source = 'all'),
          chip('From Riot', source == 'riot', () => source = 'riot'),
          chip('Recorded', source == 'recorded', () => source = 'recorded'),
          for (final k in kindsHere) chip(kKindNames[k] ?? k, kinds.contains(k), () => kinds.contains(k) ? kinds.remove(k) : kinds.add(k)),
          for (final e in editionsHere) chip(e, editions.contains(e), () => editions.contains(e) ? editions.remove(e) : editions.add(e)),
          chip('Group by month', byMonth, () => byMonth = !byMonth),
          if (filtered)
            ActionChip(
              avatar: const Icon(Icons.close, size: 14),
              label: const Text('Clear'),
              onPressed: () => setState(() {
                source = 'all';
                period = 'all';
                kinds.clear();
                editions.clear();
              }),
            ),
        ]),
      ],
      if (rows.isEmpty) const Muted('No purchases yet.') else if (shown.isEmpty) const Muted('No purchases match these filters.'),
      ...list,
    ]);
  }
}

String _monthName(DateTime d) {
  const m = ['JANUARY', 'FEBRUARY', 'MARCH', 'APRIL', 'MAY', 'JUNE', 'JULY', 'AUGUST', 'SEPTEMBER', 'OCTOBER', 'NOVEMBER', 'DECEMBER'];
  return '${m[d.month - 1]} ${d.year}';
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
    return Panel(
      padding: const EdgeInsets.all(10),
      child: Row(children: [
        InkWell(
          onTap: () => showSkin(context, '${r['itemId']}'),
          child: SizedBox(width: 104, height: 46, child: Art(it, height: 46)),
        ),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${r['name'] ?? it.name}', style: const TextStyle(fontWeight: FontWeight.w800), maxLines: 2, overflow: TextOverflow.ellipsis),
          Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            EditionChip(it, size: 9),
            Text(fromRiot ? 'FROM RIOT ACCOUNT' : 'RECORDED', style: VText.m(8, color: fromRiot ? VColors.green : VColors.muted)),
          ]),
          Muted([
            date.toLocal().toString().substring(0, 10),
            if (price != null) r['currency'] == 'kc' ? '${fmt(price)} KC' : vpText(price),
            if ('${r['from'] ?? ''}'.isNotEmpty) '${r['from']}',
            if ('${r['storeDate'] ?? ''}'.isNotEmpty) 'from store ${r['storeDate']}',
            if (r['logged'] == true) 'logged (VP unchanged)',
            if (!fromRiot && !d.owns(r['itemId'])) 'no longer in Locker',
          ].join(' · '), size: 11),
        ])),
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
      ]),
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
  const CloudCard({super.key});
  @override
  State<CloudCard> createState() => _CloudCardState();
}

class _CloudCardState extends State<CloudCard> {
  final email = TextEditingController(), password = TextEditingController(), contact = TextEditingController();
  bool signingUp = false;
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
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = s.cloud;
    if (!s.cloudAvailable) {
      return const Panel(child: Muted('Cloud sync is unavailable right now. Your data is saved on this device.'));
    }
    final color = switch (c.status) {
      'synced' => const Color(0xFF6FD27C),
      'conflict' || 'offline' => const Color(0xFFE6A817),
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
              'Uninstall the app or change phones and they\'re gone.', style: TextStyle(color: Color(0xFFE6A817), fontSize: 12)),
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
          if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: Color(0xFFFF7B84), fontSize: 12))),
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
