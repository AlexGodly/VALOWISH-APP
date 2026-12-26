// 18.0: the admin section (alexgodly and the admins he adds), gift codes and
// badges. Users are read straight from the VALOWISH accounts: nothing is
// copied. Passwords can't be read by anyone (they're one-way hashes); an admin
// can set a new one.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/json_util.dart';
import '../data/store_prefs.dart';
import '../engine/engine.dart' show fmt;
import 'card_shop.dart' show coins, CollectCard;
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';

SupabaseClient get _db => Supabase.instance.client;

String _err(Object e) => e is PostgrestException ? e.message : 'That didn\'t go through. Check your connection and try again.';

/// Whether you're an admin: asked once per session, only when signed in and
/// the admin section is on (Settings › Admin), so other users never call it.
class AdminState extends ChangeNotifier {
  AdminState._();
  static final AdminState instance = AdminState._();
  bool isAdmin = false;
  String _for = '';

  Future<void> check(AppScope s) async {
    final u = s.cloud.user?.id ?? '';
    if (u.isEmpty) {
      if (isAdmin) {
        isAdmin = false;
        notifyListeners();
      }
      return;
    }
    if (u == _for) return;
    _for = u;
    try {
      final r = await _db.rpc('vw_is_admin');
      isAdmin = r == true;
    } catch (_) {
      isAdmin = false;
      _for = '';
    }
    notifyListeners();
  }

  /// Admins can switch the admin section off on a device.
  bool get shown => isAdmin && StorePrefs.instance.on('admin.on');
}

// ---------------------------------------------------------------- redeem

/// Redeems a gift code: WishCoins, XP, cards, VALOWISH pictures and badges.
Future<void> redeemCode(BuildContext context) async {
  final s = AppScope.of(context);
  if (s.cloud.user == null) {
    toast(context, 'Log in to your VALOWISH account to redeem codes.');
    return;
  }
  final code = await askText(context, title: 'REDEEM A CODE', hint: 'Gift code');
  if (code == null || code.trim().isEmpty || !context.mounted) return;
  try {
    final r = asMap(await _db.rpc('vw_redeem', params: {'code': code.trim()}));
    final book = CardBook(s.data);
    final c = (r['coins'] as num?)?.toInt() ?? 0, xp = (r['xp'] as num?)?.toInt() ?? 0;
    final cards = [for (final x in asList(r['cards'])) '$x'];
    final pics = [for (final x in asList(r['pictures'])) '$x'];
    final badges = [for (final x in asList(r['badges'])) '$x'];
    if (c > 0) book.stats.transfer(c, 'Gift code ${code.trim().toUpperCase()}');
    if (xp > 0) book.stats.earn(0, 'Gift code ${code.trim().toUpperCase()}', xp: xp, boost: false);
    book.addCards(cards);
    for (final p in pics) {
      book.unlockPicture(p.toLowerCase(), 0, 'Gift code');
    }
    if (badges.isNotEmpty) BadgeDefs.instance.load(force: true);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c2) => AlertDialog(
        title: const Text('CODE REDEEMED'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (c > 0) Text('+${coins(c)}'),
          if (xp > 0) Text('+${fmt(xp)} XP'),
          if (cards.isNotEmpty) Text('${cards.length} card${cards.length == 1 ? '' : 's'} added to your collection'),
          if (pics.isNotEmpty) Text('${pics.length} VALOWISH picture${pics.length == 1 ? '' : 's'} unlocked'),
          if (badges.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [for (final b in badges) badgeChip(b)]),
          ],
          if (c == 0 && xp == 0 && cards.isEmpty && pics.isEmpty && badges.isEmpty) const Text('This code had nothing in it.'),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(c2), child: const Text('NICE'))],
      ),
    );
  } catch (e) {
    if (context.mounted) toast(context, _err(e));
  }
}

// ---------------------------------------------------------------- badges tab

/// Profile › Badges: every badge you have, and the one you show across the app.
class BadgesView extends StatefulWidget {
  const BadgesView({super.key});
  @override
  State<BadgesView> createState() => _BadgesViewState();
}

class _BadgesViewState extends State<BadgesView> {
  List<String>? mine;

  @override
  void initState() {
    super.initState();
    BadgeDefs.instance.load();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('vw_my_badges');
      if (mounted) setState(() => mine = [for (final x in (r is List ? r : const [])) '$x']);
    } catch (_) {
      if (mounted) setState(() => mine = const []);
    }
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final shown = '${s.data.root['badge'] ?? ''}';
        final m = mine;
        return ListenableBuilder(
          listenable: BadgeDefs.instance,
          builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
            const ScreenTitle('Badges', eyebrow: 'yours, across all your Riot profiles'),
            if (s.cloud.user == null)
              const Panel(child: Muted('Log in to your VALOWISH account to get badges.'))
            else if (m == null)
              const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
            else if (m.isEmpty)
              const Panel(child: Muted('No badges yet. Badges come from VALOWISH events and gift codes.'))
            else ...[
              const Muted('Pick the one badge to show next to your name everywhere. Everyone can still see all of them here and on your profile.', size: 12),
              const SizedBox(height: 10),
              for (final b in m)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    accent: (shown.isEmpty ? m.first == b : shown == b) ? VColors.gold : null,
                    child: Row(children: [
                      badgeChip(b),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(BadgeDefs.instance.nameOf(b), style: VText.b(14, weight: FontWeight.w800)),
                        if (BadgeDefs.instance.descriptionOf(b).isNotEmpty) Muted(BadgeDefs.instance.descriptionOf(b), size: 12),
                      ])),
                      if (shown.isEmpty ? m.first == b : shown == b)
                        const Badge2('SHOWN', VColors.gold, small: true)
                      else
                        OutlinedButton(
                          onPressed: () {
                            s.data.root['badge'] = b;
                            s.data.save();
                            toast(context, '${BadgeDefs.instance.nameOf(b)} shows next to your name now');
                          },
                          child: const Text('SHOW THIS ONE'),
                        ),
                    ]),
                  ),
                ),
            ],
          ]),
        );
      });
}

// ---------------------------------------------------------------- admin

Future<void> openAdmin(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminScreen()));

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});
  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  String tab = 'users';

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('ADMIN')),
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Wrap(spacing: 6, children: [
              for (final t in const [('users', 'Users', Icons.people_outline), ('codes', 'Gift codes', Icons.redeem), ('badges', 'Badges', Icons.military_tech_outlined)])
                ChoiceChip(avatar: Icon(t.$3, size: 16), label: Text(t.$2), selected: tab == t.$1, onSelected: (_) => setState(() => tab = t.$1)),
            ]),
          ),
          Expanded(
            child: switch (tab) {
              'codes' => const _CodesTab(),
              'badges' => const _BadgesAdminTab(),
              _ => const _UsersTab(),
            },
          ),
        ]),
      );
}

class _UsersTab extends StatefulWidget {
  const _UsersTab();
  @override
  State<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<_UsersTab> {
  final q = TextEditingController();
  List<Map<String, dynamic>>? users;
  int total = 0, page = 0;
  static const per = 50;

  @override
  void initState() {
    super.initState();
    BadgeDefs.instance.load(force: true);
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('vw_admin_users', params: {'q': q.text.trim(), 'lim': per, 'off': page * per});
      final n = await _db.rpc('vw_admin_count');
      if (mounted) {
        setState(() {
          users = [for (final x in (r is List ? r : const [])) if (x is Map) Map<String, dynamic>.from(x)];
          total = (n as num?)?.toInt() ?? 0;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => users = const []);
        toast(context, _err(e));
      }
    }
  }

  Future<void> _run(Future<void> Function() f, String done) async {
    try {
      await f();
      if (mounted) toast(context, done);
      _load();
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  void _user(Map u) {
    final id = '${u['id']}', name = '${u['username']}';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('@$name', style: VText.d(24, weight: FontWeight.w900)),
            SelectableText('${u['email']}', style: VText.b(12, color: VColors.muted)),
            const SizedBox(height: 10),
            ListTile(
              leading: const Icon(Icons.password),
              title: const Text('Set a new password'),
              subtitle: const Text('Their current password can\'t be seen: it\'s stored as a one-way hash.'),
              onTap: () async {
                final pw = await askText(c, title: 'NEW PASSWORD FOR @$name', hint: 'At least 6 characters');
                if (pw == null || pw.isEmpty) return;
                await _run(() => _db.rpc('vw_admin_set_password', params: {'target': id, 'pw': pw}), 'Password changed for @$name');
              },
            ),
            ListTile(
              leading: const Icon(Icons.alternate_email),
              title: const Text('Change username'),
              onTap: () async {
                final un = await askText(c, title: 'NEW USERNAME FOR @$name', initial: name);
                if (un == null || un.trim().isEmpty) return;
                await _run(() => _db.rpc('vw_admin_set_username', params: {'target': id, 'uname': un.trim()}), 'Username changed to @${un.trim().toLowerCase()}');
              },
            ),
            ListTile(
              leading: const Icon(Icons.admin_panel_settings_outlined),
              title: Text(u['admin'] == true ? 'Remove admin' : 'Make admin'),
              onTap: () => _run(() => _db.rpc('vw_admin_set_admin', params: {'target': id, 'on_': u['admin'] != true}), u['admin'] == true ? '@$name isn\'t an admin anymore' : '@$name is an admin now'),
            ),
            ListTile(
              leading: const Icon(Icons.military_tech_outlined),
              title: const Text('Give or take badges'),
              onTap: () async {
                Navigator.pop(c);
                final have = {for (final b in asList(u['badges'])) '$b'};
                await showDialog<void>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: Text('BADGES · @$name'),
                    content: SizedBox(
                      width: 380,
                      child: ListView(shrinkWrap: true, children: [
                        if (BadgeDefs.instance.defs.isEmpty) const Muted('Make a badge first, in the Badges tab.'),
                        for (final b in BadgeDefs.instance.defs.keys)
                          CheckboxListTile(
                            value: have.contains(b),
                            title: Row(children: [badgeChip(b, compact: true)]),
                            onChanged: (v) async {
                              Navigator.pop(d);
                              await _run(() => _db.rpc('vw_admin_give_badge', params: {'target': id, 'badge': b, 'on_': v == true}), v == true ? 'Badge given' : 'Badge taken back');
                            },
                          ),
                      ]),
                    ),
                  ),
                );
              },
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = users;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: TextField(
          controller: q,
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Search username, email, name or Riot ID', suffixText: total > 0 ? '${fmt(total)} users' : null),
          onSubmitted: (_) {
            page = 0;
            _load();
          },
        ),
      ),
      Expanded(
        child: l == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 80), children: [
                for (final u in l)
                  Card(
                    color: VColors.panel,
                    child: ListTile(
                      onTap: () => _user(u),
                      title: Row(children: [
                        Flexible(child: Text('@${u['username']}', overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800))),
                        if (u['admin'] == true) const Padding(padding: EdgeInsets.only(left: 6), child: Badge2('ADMIN', VColors.red, small: true)),
                        const SizedBox(width: 6),
                        Flexible(child: VwBadgeRow(data: {'badges': u['badges']}, compact: true, all: true)),
                      ]),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${u['email']}${'${u['name'] ?? ''}'.isEmpty ? '' : ' · ${u['name']}'}', style: VText.b(11, color: VColors.muted)),
                        if (asList(u['riot']).isNotEmpty) Text('Riot: ${asList(u['riot']).join(', ')}', style: VText.b(11, color: VColors.text)),
                        Text('Joined ${'${u['joined'] ?? ''}'.split('T').first}${u['lastSeen'] == null ? '' : ' · last sign-in ${'${u['lastSeen']}'.split('T').first}'}', style: VText.m(9)),
                      ]),
                      trailing: IconButton(tooltip: 'Copy email', icon: const Icon(Icons.copy, size: 18), onPressed: () => Clipboard.setData(ClipboardData(text: '${u['email']}'))),
                    ),
                  ),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton(onPressed: page == 0 ? null : () => setState(() {
                        page--;
                        _load();
                      }), icon: const Icon(Icons.chevron_left)),
                  Text('Page ${page + 1} of ${((total + per - 1) / per).ceil().clamp(1, 1 << 20)}'),
                  IconButton(onPressed: (page + 1) * per >= total ? null : () => setState(() {
                        page++;
                        _load();
                      }), icon: const Icon(Icons.chevron_right)),
                ]),
              ]),
      ),
    ]);
  }
}

class _CodesTab extends StatefulWidget {
  const _CodesTab();
  @override
  State<_CodesTab> createState() => _CodesTabState();
}

class _CodesTabState extends State<_CodesTab> {
  List<Map<String, dynamic>>? codes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('vw_admin_codes');
      if (mounted) setState(() => codes = [for (final x in (r is List ? r : const [])) if (x is Map) Map<String, dynamic>.from(x)]);
    } catch (e) {
      if (mounted) setState(() => codes = const []);
    }
  }

  Future<void> _edit([Map? existing]) async {
    final r = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _CodeEditor(existing: existing)));
    if (r == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = codes;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 80), children: [
      FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('NEW GIFT CODE')),
      const SizedBox(height: 10),
      if (l == null)
        const Center(child: CircularProgressIndicator())
      else if (l.isEmpty)
        const Muted('No gift codes yet.')
      else
        for (final c in l)
          Card(
            color: VColors.panel,
            child: ListTile(
              onTap: () => _edit(c),
              title: SelectableText('${c['code']}', style: VText.d(18, weight: FontWeight.w900)),
              subtitle: Text([
                _rewardText(asMap(c['reward'])),
                '${c['uses']} of ${c['max_uses']} used',
                if (c['expires'] != null) 'until ${'${c['expires']}'.split('T').first}',
                if ('${c['note'] ?? ''}'.isNotEmpty) '${c['note']}',
              ].join(' · ')),
              trailing: IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (!await confirm(context, title: 'DELETE ${c['code']}?', message: 'Nobody can redeem it after this.', ok: 'DELETE', danger: true)) return;
                  try {
                    await _db.rpc('vw_admin_delete_code', params: {'k': '${c['code']}'});
                  } catch (_) {}
                  _load();
                },
              ),
            ),
          ),
    ]);
  }
}

String _rewardText(Map r) => [
      if ((r['coins'] as num? ?? 0) > 0) '${fmt((r['coins'] as num).toInt())} WishCoins',
      if ((r['xp'] as num? ?? 0) > 0) '${fmt((r['xp'] as num).toInt())} XP',
      if (asList(r['cards']).isNotEmpty) '${asList(r['cards']).length} cards',
      if (asList(r['pictures']).isNotEmpty) '${asList(r['pictures']).length} pictures',
      if (asList(r['badges']).isNotEmpty) '${asList(r['badges']).length} badges',
    ].join(', ');

class _CodeEditor extends StatefulWidget {
  const _CodeEditor({this.existing});
  final Map? existing;
  @override
  State<_CodeEditor> createState() => _CodeEditorState();
}

class _CodeEditorState extends State<_CodeEditor> {
  late final Map r = asMap(widget.existing?['reward']);
  late final code = TextEditingController(text: '${widget.existing?['code'] ?? ''}');
  late final coinsC = TextEditingController(text: '${r['coins'] ?? ''}');
  late final xpC = TextEditingController(text: '${r['xp'] ?? ''}');
  late final uses = TextEditingController(text: '${widget.existing?['max_uses'] ?? 1}');
  late final note = TextEditingController(text: '${widget.existing?['note'] ?? ''}');
  late List<String> cards = [for (final x in asList(r['cards'])) '$x'];
  late List<String> pictures = [for (final x in asList(r['pictures'])) '$x'];
  late Set<String> badges = {for (final x in asList(r['badges'])) '$x'};
  DateTime? expires;

  @override
  void initState() {
    super.initState();
    expires = DateTime.tryParse('${widget.existing?['expires'] ?? ''}');
    BadgeDefs.instance.load();
  }

  int _n(TextEditingController c) => int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  Future<void> _pickItems(String title, List<String> kinds, void Function(List<String>) set, List<String> start) async {
    final s = AppScope.of(context);
    for (final k in kinds) {
      s.catalog.ensure(k);
    }
    final r = await Navigator.of(context).push<List<String>>(MaterialPageRoute(builder: (_) => _ItemPicker(title: title, kinds: kinds, start: start)));
    if (r != null) setState(() => set(r));
  }

  Future<void> _save() async {
    final k = code.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9-]{4,32}$').hasMatch(k)) {
      toast(context, 'Codes are 4 to 32 letters, numbers or dashes.');
      return;
    }
    try {
      await _db.rpc('vw_admin_save_code', params: {
        'c': {
          'code': k,
          'reward': {
            if (_n(coinsC) > 0) 'coins': _n(coinsC),
            if (_n(xpC) > 0) 'xp': _n(xpC),
            if (cards.isNotEmpty) 'cards': cards,
            if (pictures.isNotEmpty) 'pictures': pictures,
            if (badges.isNotEmpty) 'badges': badges.toList(),
          },
          'max_uses': _n(uses).clamp(1, 1000000),
          'expires': expires?.toUtc().toIso8601String() ?? '',
          'note': note.text.trim(),
        },
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.existing == null ? 'NEW GIFT CODE' : 'EDIT ${widget.existing!['code']}'), actions: [TextButton(onPressed: _save, child: const Text('SAVE'))]),
        body: ListenableBuilder(
          listenable: BadgeDefs.instance,
          builder: (context, _) => ListView(padding: const EdgeInsets.all(16), children: [
            TextField(
              controller: code,
              enabled: widget.existing == null,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Code',
                suffixIcon: IconButton(
                  tooltip: 'Random code',
                  icon: const Icon(Icons.casino_outlined),
                  onPressed: widget.existing != null ? null : () => setState(() => code.text = 'VW-${DateTime.now().microsecondsSinceEpoch.toRadixString(36).toUpperCase().substring(4)}'),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: coinsC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'WishCoins'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: xpC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'XP'))),
            ]),
            const SizedBox(height: 10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.style_outlined),
              title: Text(cards.isEmpty ? 'Cards: none' : 'Cards: ${cards.length}'),
              subtitle: const Text('Any VALORANT card: skins, buddies, player cards, sprays, titles, flex'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickItems('CARDS IN THIS CODE', const ['skins', 'buddies', 'playercards', 'sprays', 'playertitles', 'flex'], (x) => cards = x, cards),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(pictures.isEmpty ? 'VALOWISH pictures: none' : 'VALOWISH pictures: ${pictures.length}'),
              subtitle: const Text('Player cards unlocked as pictures (not added as cards)'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickItems('PICTURES IN THIS CODE', const ['playercards'], (x) => pictures = [for (final id in x) id.split(':').last], [for (final p in pictures) 'playercards:$p']),
            ),
            const SizedBox(height: 6),
            Text('BADGES', style: VText.m(10)),
            const SizedBox(height: 4),
            if (BadgeDefs.instance.defs.isEmpty) const Muted('Make badges in the Badges tab to add them to codes.', size: 12),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final b in BadgeDefs.instance.defs.keys)
                FilterChip(
                  label: Text(BadgeDefs.instance.nameOf(b)),
                  selected: badges.contains(b),
                  onSelected: (v) => setState(() => v ? badges.add(b) : badges.remove(b)),
                ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextField(controller: uses, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'How many people can redeem it'))),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.event, size: 18),
                  label: Text(expires == null ? 'NO END DATE' : 'UNTIL ${expires!.toLocal().toString().split(' ').first}'),
                  onPressed: () async {
                    final d = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 3650)), initialDate: expires ?? DateTime.now().add(const Duration(days: 7)));
                    setState(() => expires = d);
                  },
                ),
              ),
            ]),
            const SizedBox(height: 10),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (only admins see it)')),
          ]),
        ),
      );
}

/// Pick any VALORANT items for a gift code.
class _ItemPicker extends StatefulWidget {
  const _ItemPicker({required this.title, required this.kinds, required this.start});
  final String title;
  final List<String> kinds, start;
  @override
  State<_ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<_ItemPicker> {
  late final picked = [...widget.start];
  String q = '';
  late String kind = widget.kinds.first;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: s.catalog,
      builder: (context, _) {
        final ql = q.toLowerCase();
        final l = s.catalog.kind(kind).where((x) => collectible(x) && (ql.isEmpty || x.name.toLowerCase().contains(ql))).take(300).toList();
        return Scaffold(
          appBar: AppBar(title: Text('${widget.title} (${picked.length})'), actions: [TextButton(onPressed: () => Navigator.pop(context, picked), child: const Text('DONE'))]),
          body: Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search'), onChanged: (v) => setState(() => q = v))),
            if (widget.kinds.length > 1)
              SizedBox(
                height: 40,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                  for (final k in widget.kinds) Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(k), selected: kind == k, onSelected: (_) => setState(() => kind = k))),
                ]),
              ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.all(16),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 150, childAspectRatio: 0.7, mainAxisSpacing: 8, crossAxisSpacing: 8),
                itemCount: l.length,
                itemBuilder: (c, i) {
                  final it = l[i];
                  final on = picked.contains(it.id);
                  return Stack(children: [
                    Positioned.fill(child: CollectCard(item: it, onTap: () => setState(() => on ? picked.remove(it.id) : picked.add(it.id)))),
                    if (on) const Positioned(top: 6, right: 6, child: IgnorePointer(child: CircleAvatar(radius: 12, backgroundColor: VColors.green, child: Icon(Icons.check, size: 16, color: Colors.black)))),
                  ]);
                },
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _BadgesAdminTab extends StatefulWidget {
  const _BadgesAdminTab();
  @override
  State<_BadgesAdminTab> createState() => _BadgesAdminTabState();
}

class _BadgesAdminTabState extends State<_BadgesAdminTab> {
  @override
  void initState() {
    super.initState();
    BadgeDefs.instance.load(force: true);
  }

  Future<void> _edit([Map? b]) async {
    final id = TextEditingController(text: '${b?['id'] ?? ''}');
    final name = TextEditingController(text: '${b?['name'] ?? ''}');
    final label = TextEditingController(text: '${b?['label'] ?? ''}');
    final icon = TextEditingController(text: '${b?['icon'] ?? ''}');
    final color = TextEditingController(text: '${b?['color'] ?? '#FF4655'}');
    final desc = TextEditingController(text: '${b?['description'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(b == null ? 'NEW BADGE' : 'EDIT BADGE'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: id, enabled: b == null, decoration: const InputDecoration(labelText: 'Id (a-z, 0-9, - or _)')),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
              TextField(controller: label, maxLength: 4, decoration: const InputDecoration(labelText: 'Letters or an emoji (up to 4)')),
              TextField(controller: icon, decoration: const InputDecoration(labelText: 'Logo picture link (optional, instead of letters)')),
              TextField(controller: color, decoration: const InputDecoration(labelText: 'Colour (#RRGGBB)')),
              TextField(controller: desc, maxLength: 200, decoration: const InputDecoration(labelText: 'Description')),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('CANCEL')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('SAVE')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _db.rpc('vw_admin_save_badge', params: {
        'b': {'id': id.text.trim().toLowerCase(), 'name': name.text.trim(), 'label': label.text.trim(), 'icon': icon.text.trim(), 'color': color.text.trim(), 'description': desc.text.trim()},
      });
      await BadgeDefs.instance.load(force: true);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: BadgeDefs.instance,
        builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 80), children: [
          FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('NEW BADGE')),
          const SizedBox(height: 10),
          const Muted('Built in: OWNER (alexgodly) and OG. Give badges from a user in the Users tab, or put them in gift codes.', size: 12),
          const SizedBox(height: 10),
          for (final b in BadgeDefs.instance.defs.values)
            Card(
              color: VColors.panel,
              child: ListTile(
                onTap: () => _edit(b),
                leading: badgeChip('${b['id']}'),
                title: Text('${b['name']}'),
                subtitle: Text('${b['description']}'),
                trailing: IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (!await confirm(context, title: 'DELETE ${b['name']}?', message: 'Everyone who has it loses it.', ok: 'DELETE', danger: true)) return;
                    try {
                      await _db.rpc('vw_admin_delete_badge', params: {'badge': '${b['id']}'});
                    } catch (_) {}
                    BadgeDefs.instance.load(force: true);
                  },
                ),
              ),
            ),
        ]),
      );
}

/// Settings › Admin (only shown to admins).
class AdminSettings extends StatelessWidget {
  const AdminSettings({super.key});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: StorePrefs.instance.on('admin.on'),
          onChanged: (v) => StorePrefs.instance.put('admin.on', v),
          title: const Text('Admin section', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Users, gift codes and badges. Off: hidden on this device.', style: TextStyle(fontSize: 11, color: VColors.muted)),
        ),
        if (StorePrefs.instance.on('admin.on')) FilledButton.icon(onPressed: () => openAdmin(context), icon: const Icon(Icons.admin_panel_settings_outlined), label: const Text('OPEN ADMIN')),
      ]);
}

