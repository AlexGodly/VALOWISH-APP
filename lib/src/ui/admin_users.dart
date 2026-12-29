// VALOWISH 40.0, Admin › Users: everyone with a VALOWISH account, sorted and
// filtered, and one page of what you can do for each of them.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/json_util.dart';
import '../data/tcg_book.dart' show cardItem;
import '../engine/engine.dart' show fmt;
import 'admin_drops.dart' show openDropEditor;
import 'card_shop.dart' show CoinAmount;
import 'collectors.dart' show collectorPic, parseBg, BgImage, bgArt;
import 'notices_screen.dart' show agoText;
import 'person.dart' show openPerson;
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

SupabaseClient get _db => Supabase.instance.client;
String _err(Object e) => e is PostgrestException ? e.message : 'That didn\'t go through. Check your connection and try again.';

class UsersAdminTab extends StatefulWidget {
  const UsersAdminTab({super.key, this.only = ''});

  /// The filter to open on, from the overview.
  final String only;
  @override
  State<UsersAdminTab> createState() => _UsersAdminTabState();
}

class _UsersAdminTabState extends State<UsersAdminTab> {
  final q = TextEditingController();
  List<Map<String, dynamic>>? users;
  int total = 0, page = 0;
  late String only = widget.only;
  String sort = 'joined';
  String? error;
  Timer? _soon;
  int _req = 0;
  static const per = 50;
  static const _sorts = {'joined': 'Newest', 'seen': 'Last sign-in', 'level': 'Highest level', 'coins': 'Most WishCoins', 'name': 'Username'};
  static const _filters = {'': 'Everyone', 'new': 'New this week', 'admins': 'Admins', 'banned': 'Suspended', 'riot': 'With Riot', 'noriot': 'Without Riot', 'away': 'Away a month'};

  @override
  void initState() {
    super.initState();
    BadgeDefs.instance.load(force: true);
    _load();
  }

  @override
  void dispose() {
    _soon?.cancel();
    q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final n = ++_req;
    try {
      final r = asMap(await _db.rpc('vw_admin_people', params: {'q': q.text.trim(), 'sort': sort, 'only_': only, 'lim': per, 'off': page * per}));
      if (!mounted || n != _req) return;
      setState(() {
        users = [for (final x in asList(r['l'])) if (x is Map) asMap(x)];
        total = (r['n'] as num?)?.toInt() ?? 0;
        error = null;
      });
    } catch (e) {
      if (mounted && n == _req) {
        setState(() {
          users ??= const [];
          error = _err(e);
        });
      }
    }
  }

  void _again() {
    page = 0;
    setState(() => users = null);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = users, pages = math.max(1, (total / per).ceil());
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
      TextField(
        controller: q,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: 'Search username, email, name or Riot ID',
          isDense: true,
          suffixIcon: q.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    q.clear();
                    _again();
                  }),
        ),
        onChanged: (_) {
          setState(() {});
          _soon?.cancel();
          _soon = Timer(const Duration(milliseconds: 450), _again);
        },
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final e in _filters.entries)
            Padding(
              padding: const EdgeInsets.only(right: 7),
              child: PremiumChip(
                showCheckmark: false,
                label: Text(e.value),
                selected: only == e.key,
                onSelected: (_) {
                  only = e.key;
                  _again();
                },
              ),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: Text(l == null ? 'Loading' : '${fmt(total)} user${total == 1 ? '' : 's'}', style: VText.d(19, weight: FontWeight.w900))),
        PopupMenuButton<String>(
          tooltip: 'Sort',
          onSelected: (v) {
            sort = v;
            _again();
          },
          itemBuilder: (_) => [for (final e in _sorts.entries) CheckedPopupMenuItem(value: e.key, checked: sort == e.key, child: Text(e.value))],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 7, side: const BorderSide(color: VColors.lineHi))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.sort, size: 18, color: VColors.muted), const SizedBox(width: 7), Text(_sorts[sort]!, style: VText.b(13.5, weight: FontWeight.w800))]),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      if (error != null) ...[Panel(accent: VColors.red, child: Row(children: [Expanded(child: Text(error!)), TextButton(onPressed: _again, child: const Text('TRY AGAIN'))])), const SizedBox(height: 10)],
      if (l == null)
        const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
      else if (l.isEmpty && error == null)
        const Padding(padding: EdgeInsets.all(30), child: Center(child: Muted('Nobody matches.')))
      else
        LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth >= 1000 ? 2 : 1, w = (box.maxWidth - (cols - 1) * 9) / cols - 0.01;
          return Wrap(spacing: 9, runSpacing: 9, children: [for (final u in l) SizedBox(width: w, child: UserPlate(u, onTap: () => _open(u)))]);
        }),
      if (pages > 1)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(tooltip: 'Page before', onPressed: page == 0 ? null : () => _page(-1), icon: const Icon(Icons.chevron_left)),
            Text('Page ${page + 1} of $pages', style: VText.b(14, weight: FontWeight.w700)),
            IconButton(tooltip: 'Next page', onPressed: page + 1 >= pages ? null : () => _page(1), icon: const Icon(Icons.chevron_right)),
          ]),
        ),
    ]);
  }

  void _page(int by) {
    page += by;
    setState(() => users = null);
    _load();
  }

  Future<void> _open(Map<String, dynamic> u) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => UserAdminPage(u)));
    if (mounted) _load();
  }
}

/// A user on their own background: picture, name, level and WishCoins.
class UserPlate extends StatelessWidget {
  const UserPlate(this.u, {super.key, this.onTap, this.big = false});
  final Map<String, dynamic> u;
  final VoidCallback? onTap;
  final bool big;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), admin = u['admin'] == true;
    final b = parseBg('${u['bg'] ?? ''}');
    final it = b.id.isEmpty ? null : cardItem(s.catalog, b.id);
    final url = it == null || !it.known ? '' : bgArt(it);
    final riot = asList(u['riot']);
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 11, side: BorderSide(color: admin ? VColors.red.withValues(alpha: 0.7) : VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(children: [
          if (it != null && url.isNotEmpty) Positioned.fill(child: Opacity(opacity: 0.35, child: BgImage(item: it, url: url, bg: b))),
          Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.panel.withValues(alpha: 0.94), VColors.panel.withValues(alpha: 0.6)])))),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
            child: Row(children: [
              collectorPic(s, '${u['pfp'] ?? ''}', size: big ? 66 : 52, border: admin ? VColors.red : VColors.lineHi),
              const SizedBox(width: 13),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text('${u['name'] ?? ''}'.isNotEmpty ? '${u['name']}' : '${u['username']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(big ? 25 : 19, weight: FontWeight.w900))),
                    if (admin) const Padding(padding: EdgeInsets.only(left: 7), child: Badge2('ADMIN', VColors.red, small: true)),
                    if (u['banned'] != null) const Padding(padding: EdgeInsets.only(left: 7), child: Badge2('SUSPENDED', VColors.amber, small: true)),
                    const SizedBox(width: 7),
                    Flexible(child: VwBadgeRow(data: {'badges': u['badges']}, compact: true, all: big)),
                  ]),
                  Text('@${u['username']}${riot.isEmpty ? '' : ', ${riot.join(', ')}'}', maxLines: big ? 3 : 1, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
                  const SizedBox(height: 4),
                  Row(children: [
                    Text('Level ${u['level'] ?? 1}', style: VText.b(13.5, weight: FontWeight.w900, color: VColors.gold)),
                    const SizedBox(width: 11),
                    CoinAmount((u['coins'] as num?)?.toInt() ?? 0, size: 14),
                    const Spacer(),
                    if (!big && u['lastSeen'] != null) Flexible(flex: 4, child: Text(agoText(DateTime.tryParse('${u['lastSeen']}')?.toLocal() ?? DateTime.now()), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: VColors.muted))),
                  ]),
                ]),
              ),
              if (onTap != null) const Icon(Icons.chevron_right, color: VColors.muted),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// One user: everything an admin can change.
class UserAdminPage extends StatefulWidget {
  const UserAdminPage(this.u, {super.key});
  final Map<String, dynamic> u;
  @override
  State<UserAdminPage> createState() => _UserAdminPageState();
}

class _UserAdminPageState extends State<UserAdminPage> {
  late Map<String, dynamic> u = widget.u;
  String get id => '${u['id']}';
  String get name => '${u['username']}';

  Future<void> _run(Future<void> Function() f, String done) async {
    try {
      await f();
      if (mounted) toast(context, done);
      await _load();
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  Future<void> _load([String? as_]) async {
    try {
      final r = asMap(await _db.rpc('vw_admin_people', params: {'q': as_ ?? name, 'sort': 'name', 'only_': '', 'lim': 50, 'off': 0}));
      final m = [for (final x in asList(r['l'])) if (x is Map && '${x['id']}' == id) asMap(x)].firstOrNull;
      if (m != null && mounted) setState(() => u = m);
    } catch (_) {}
  }

  Future<void> _password() async {
    final pw = await askText(context, title: 'NEW PASSWORD FOR @$name', hint: 'At least 6 characters');
    if (pw == null || pw.isEmpty) return;
    await _run(() => _db.rpc('vw_admin_set_password', params: {'target': id, 'pw': pw}), 'Password changed for @$name');
  }

  Future<void> _username() async {
    final v = (await askText(context, title: 'NEW USERNAME FOR @$name', initial: name) ?? '').trim();
    if (v.isEmpty || v.toLowerCase() == name) return;
    try {
      await _db.rpc('vw_admin_set_username', params: {'target': id, 'uname': v});
      if (mounted) toast(context, 'Username changed to @${v.toLowerCase()}');
      await _load(v.toLowerCase());
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  /// 42.0: the name people see. Empty: only the username.
  Future<void> _name() async {
    final was = '${u['name'] ?? ''}';
    final v = await askText(context, title: 'NEW NAME FOR @$name', initial: was, hint: 'Up to 24 letters. Empty: only @$name');
    if (v == null || v.trim() == was) return;
    await _run(() => _db.rpc('vw_admin_set_name', params: {'target': id, 'name_': v.trim()}), v.trim().isEmpty ? '@$name goes by the username now' : '@$name is called ${v.trim()} now');
  }

  Future<void> _suspend() async {
    if (u['banned'] != null) {
      if (!await confirm(context, title: 'LET @$name BACK IN?', message: 'They can log in again right away.', ok: 'LET THEM IN')) return;
      return _run(() => _db.rpc('vw_admin_suspend', params: {'target': id, 'days': 0}), '@$name can log in again');
    }
    final days = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(title: Text('SUSPEND @$name FOR'), children: [
        for (final (n, t) in const [(1, 'A day'), (7, 'A week'), (30, 'A month'), (36500, 'Until I lift it')]) SimpleDialogOption(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13), onPressed: () => Navigator.pop(c, n), child: Text(t, style: VText.b(15, weight: FontWeight.w700))),
      ]),
    );
    if (days == null || !mounted) return;
    if (!await confirm(context, title: 'SUSPEND @$name?', message: 'They are signed out of VALOWISH on every device and can\'t log in until then. Nothing of theirs is deleted.', ok: 'SUSPEND', danger: true)) return;
    await _run(() => _db.rpc('vw_admin_suspend', params: {'target': id, 'days': days}), '@$name is suspended');
  }

  Future<void> _signOut() async {
    if (!await confirm(context, title: 'SIGN @$name OUT EVERYWHERE?', message: 'Every device asks for the password again within the hour.', ok: 'SIGN OUT')) return;
    await _run(() => _db.rpc('vw_admin_sign_out', params: {'target': id}), '@$name is signed out everywhere');
  }

  Future<void> _admin() async {
    final on = u['admin'] == true;
    if (!await confirm(context, title: on ? 'REMOVE @$name AS ADMIN?' : 'MAKE @$name AN ADMIN?', message: on ? 'They can\'t open Admin anymore.' : 'They can change users, codes, drops, badges and settings for everyone.', ok: on ? 'REMOVE' : 'MAKE ADMIN', danger: true)) return;
    await _run(() => _db.rpc('vw_admin_set_admin', params: {'target': id, 'on_': !on}), on ? '@$name isn\'t an admin anymore' : '@$name is an admin now');
  }

  /// 28.5: level and WishCoins.
  Future<void> _wallet() async {
    final level = (u['level'] as num?)?.toInt() ?? 1, now = (u['coins'] as num?)?.toInt() ?? 0;
    final r = await showDialog<(int, int)>(context: context, builder: (_) => _Wallet(name: name, level: level, coins: now));
    if (r == null) return;
    await _run(() => _db.rpc('vw_admin_set_wallet', params: {'target': id, 'coins_': r.$2, 'level_': r.$1}), '@$name is now level ${r.$1} with ${fmt(r.$2)} WishCoins');
  }

  Future<void> _badges() async {
    await showDialog<void>(context: context, builder: (_) => _GiveBadges(id: id, name: name, have: {for (final b in asList(u['badges'])) '$b'}));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    Widget act(IconData i, String t, String sub, VoidCallback f, {Color color = VColors.red}) => Material(
          color: VColors.panel,
          shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: f,
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Row(children: [
                Icon(i, size: 23, color: color),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t, style: VText.b(15, weight: FontWeight.w800)),
                    if (sub.isNotEmpty) Text(sub, style: VText.b(12.5, color: VColors.muted)),
                  ]),
                ),
                const Icon(Icons.chevron_right, size: 20, color: VColors.muted),
              ]),
            ),
          ),
        );
    String day(Object? iso) {
      final t = DateTime.tryParse('${iso ?? ''}')?.toLocal();
      return t == null ? 'never' : '${t.day}/${t.month}/${t.year}';
    }

    return Scaffold(
      appBar: AppBar(title: Text('@$name')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 50), children: [
            UserPlate(u, big: true),
            const SizedBox(height: 12),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: SelectableText('${u['email']}', style: VText.b(14, weight: FontWeight.w700))),
                  IconButton(
                    tooltip: 'Copy email',
                    icon: const Icon(Icons.copy, size: 18),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: '${u['email']}'));
                      toast(context, 'Email copied');
                    },
                  ),
                ]),
                Text('Joined ${day(u['joined'])}, last signed in ${day(u['lastSeen'])}', style: VText.b(13, color: VColors.muted)),
              ]),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, box) {
              final cols = box.maxWidth >= 640 ? 2 : 1, w = (box.maxWidth - (cols - 1) * 9) / cols - 0.01;
              final all = [
                act(Icons.person_outline, 'Open their profile', 'As every player sees it', () => openPerson(context, name)),
                act(Icons.card_giftcard, 'Send a prize or a message', 'WishCoins, XP, cards, badges, only to them', () => openDropEditor(context, users: [name]), color: VColors.gold),
                act(Icons.account_balance_wallet_outlined, 'Level and WishCoins', 'Level ${u['level'] ?? 1}, ${fmt((u['coins'] as num?)?.toInt() ?? 0)} WishCoins', _wallet, color: VColors.gold),
                act(Icons.military_tech_outlined, 'Badges', asList(u['badges']).isEmpty ? 'None yet' : asList(u['badges']).map((b) => BadgeDefs.instance.nameOf('$b')).join(', '), _badges, color: VColors.violet),
                act(Icons.badge_outlined, 'Name', '${u['name'] ?? ''}'.isEmpty ? 'None: people see @$name' : '${u['name']}', _name),
                act(Icons.password, 'New password', 'The one they have can\'t be seen by anyone', _password),
                act(Icons.alternate_email, 'Username', '@$name, what they log in with', _username),
                act(Icons.admin_panel_settings_outlined, u['admin'] == true ? 'Remove as admin' : 'Make admin', u['admin'] == true ? 'They can open these pages now' : 'They could open these pages too', _admin),
                act(Icons.logout, 'Sign out everywhere', 'For a lost phone or a shared password', _signOut),
                if (u['admin'] != true || u['banned'] != null) act(u['banned'] != null ? Icons.lock_open : Icons.block, u['banned'] != null ? 'Let them back in' : 'Suspend', u['banned'] != null ? 'Suspended${(DateTime.tryParse('${u['banned']}')?.year ?? 0) > DateTime.now().year + 5 ? '' : ' until ${day(u['banned'])}'}' : 'They can\'t log in for a while', _suspend),
              ];
              return Wrap(spacing: 9, runSpacing: 9, children: [for (final x in all) SizedBox(width: w, child: x)]);
            }),
          ]),
        ),
      ),
    );
  }
}

class _Wallet extends StatefulWidget {
  const _Wallet({required this.name, required this.level, required this.coins});
  final String name;
  final int level, coins;
  @override
  State<_Wallet> createState() => _WalletState();
}

class _WalletState extends State<_Wallet> {
  late final lv = TextEditingController(text: '${widget.level}'), co = TextEditingController(text: '${widget.coins}');

  @override
  void dispose() {
    lv.dispose();
    co.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = int.tryParse(lv.text), c = int.tryParse(co.text);
    final ok = l != null && l >= 1 && l <= 5000 && c != null && c >= 0 && c <= 2000000000;
    Widget quick(String t, VoidCallback f) => ActionChip(label: Text(t), onPressed: () => setState(f));
    Widget box(TextEditingController t, String label, IconData i) => TextField(
          controller: t,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: label, prefixIcon: Icon(i)),
          onChanged: (_) => setState(() {}),
        );
    return AlertDialog(
      title: Text('LEVEL AND WISHCOINS OF @${widget.name}'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            box(lv, 'Level (1 to 5,000)', Icons.military_tech_outlined),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final n in const [-10, -1, 1, 10]) quick(n > 0 ? '+$n' : '$n', () => lv.text = '${((l ?? widget.level) + n).clamp(1, 5000)}')]),
            const SizedBox(height: 14),
            box(co, 'WishCoins', Icons.toll_outlined),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final n in const [1000, 10000, 100000]) quick('+${fmt(n)}', () => co.text = '${(c ?? widget.coins) + n}'),
              quick('0', () => co.text = '0'),
            ]),
            const SizedBox(height: 12),
            const Muted('Their app uses the new values the next time it opens the shop, the market or Minigames.', size: 12.5),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
        FilledButton(onPressed: ok ? () => Navigator.pop(context, (l, c)) : null, child: const Text('SAVE')),
      ],
    );
  }
}

class _GiveBadges extends StatefulWidget {
  const _GiveBadges({required this.id, required this.name, required this.have});
  final String id, name;
  final Set<String> have;
  @override
  State<_GiveBadges> createState() => _GiveBadgesState();
}

class _GiveBadgesState extends State<_GiveBadges> {
  late final have = {...widget.have};
  String q = '';

  Future<void> _set(String b, bool on) async {
    setState(() => on ? have.add(b) : have.remove(b));
    try {
      await _db.rpc('vw_admin_give_badge', params: {'target': widget.id, 'badge': b, 'on_': on});
    } catch (e) {
      if (!mounted) return;
      setState(() => on ? have.remove(b) : have.add(b));
      toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = [for (final e in BadgeDefs.instance.defs.entries) if ('${e.value['name']} ${e.key}'.toLowerCase().contains(q)) e.key];
    return AlertDialog(
      title: Text('BADGES OF @${widget.name}'),
      content: SizedBox(
        width: 400,
        height: 460,
        child: Column(children: [
          TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search badges', isDense: true), onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
          const SizedBox(height: 8),
          Expanded(
            child: l.isEmpty
                ? Center(child: Muted(BadgeDefs.instance.defs.isEmpty ? 'Make a badge first, in Badges.' : 'No badge matches.'))
                : ListView(children: [
                    for (final b in l)
                      CheckboxListTile(
                        value: have.contains(b),
                        title: Row(children: [Flexible(child: badgeChip(b, compact: true))]),
                        subtitle: BadgeDefs.instance.descriptionOf(b).isEmpty ? null : Text(BadgeDefs.instance.descriptionOf(b), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                        onChanged: (v) => _set(b, v == true),
                      ),
                  ]),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('DONE'))],
    );
  }
}
