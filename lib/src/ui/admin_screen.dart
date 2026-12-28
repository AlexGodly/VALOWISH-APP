// 18.0: the admin section (alexgodly and the admins he adds), gift codes and
// badges. Users are read straight from the VALOWISH accounts: nothing is
// copied. Passwords can't be read by anyone (they're one-way hashes); an admin
// can set a new one.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/catalog.dart' show Item;
import '../data/json_util.dart';
import '../data/store_prefs.dart';
import '../engine/engine.dart' show fmt;
import 'card_shop.dart' show CollectCard, CoinAmount;
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';
import 'wishcoin.dart' show WishCoin;
import 'pack_rip.dart' show sfxPlay, PackCardFace, TiltCard, showTiltCard;
import '../data/monthly_packs.dart' show PackRarity;
import '../data/tcg_book.dart' show cardItem, kTcgGames, tcgGame, tcgGameOf, TcgBook;
import 'wheel_reel.dart' show TokenIcon, tokenName;
import 'admin_badges.dart';
import 'admin_drops.dart';
import '../data/notices.dart';
import 'collectors.dart' show collectorPic, parseBg, BgImage, bgArt;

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

  void ping() => notifyListeners();

  /// Admins can switch the admin section off on a device.
  bool get shown => isAdmin && StorePrefs.instance.on('admin.on');
}

// ---------------------------------------------------------------- redeem

/// 35.0: adds a prize (a gift code's or a drop's) to your account.
/// Badges are given by the server.
Map<String, dynamic> applyReward(AppScope s, Map reward, String why) {
  final r = asMap(reward);
  final book = CardBook(s.data);
  int n(String k) => (r[k] as num?)?.toInt() ?? 0;
  book.addTokens(luck: n('luck'), pirate: n('pirate'), rare: n('rare'), keys: n('keys'), tickets: n('tickets'), free: n('free'));
  if (n('coins') > 0) book.stats.transfer(n('coins'), why);
  if (n('xp') > 0) book.stats.earn(0, why, xp: n('xp'), boost: false);
  book.addCards([for (final x in asList(r['cards'])) '$x']);
  for (final p in asList(r['pictures'])) {
    book.unlockPicture('$p'.toLowerCase(), 0, why);
  }
  if (asList(r['badges']).isNotEmpty) BadgeDefs.instance.load(force: true);
  return r;
}

/// What a prize holds, for the notifications.
Map<String, dynamic> rewardNotice(Map r) => {
      'coins': r['coins'],
      'xp': r['xp'],
      'cards': asList(r['cards']),
      'pictures': asList(r['pictures']),
      'badges': asList(r['badges']),
      'tokens': {for (final k in const ['luck', 'pirate', 'rare', 'free', 'keys', 'tickets']) if ((r[k] as num? ?? 0) > 0) k: r[k]},
    };

Future<void> showReward(BuildContext context, Map r, {required String heading, required String code}) {
  int n(String k) => (r[k] as num?)?.toInt() ?? 0;
  List<String> l(String k) => [for (final x in asList(r[k])) '$x'];
  sfxPlay('hit_3');
  return showDialog<void>(
    context: context,
    barrierColor: VColors.black.withValues(alpha: 0.85),
    builder: (_) => _RewardReveal(
      heading: heading, code: code, coinsN: n('coins'), xp: n('xp'), cards: l('cards'), pics: l('pictures'), badges: l('badges'), luck: n('luck'), pirate: n('pirate'),
      more: {for (final k in const ['rare', 'keys', 'tickets', 'free']) k: n(k)}, message: '${r['message'] ?? ''}'.trim()),
  );
}

/// Redeems a gift code: WishCoins, XP, cards, VALOWISH pictures and badges.
/// 19.1: a premium code box, then a reward reveal. 35.0: a drop's code goes
/// straight in with [known].
Future<void> redeemCode(BuildContext context, {String? known}) async {
  final s = AppScope.of(context);
  if (s.cloud.user == null) {
    toast(context, 'Log in to your VALOWISH account to redeem codes.');
    return;
  }
  final typed = known ?? await showDialog<String>(context: context, barrierColor: VColors.black.withValues(alpha: 0.8), builder: (_) => const _RedeemBox());
  if (typed == null || typed.trim().isEmpty || !context.mounted) return;
  final code = typed.trim().toUpperCase();
  try {
    final r = applyReward(s, asMap(await _db.rpc('vw_redeem', params: {'code': code})), 'Gift code $code');
    // 35.0: kept in Notifications, so you can look back at what you got.
    Notices.instance.add('code', {'title': code, 'body': '${r['message'] ?? ''}'.trim(), 'read': true, ...rewardNotice(r)}, quiet: true);
    if (context.mounted) await showReward(context, r, heading: 'CODE REDEEMED', code: code);
  } catch (e) {
    if (context.mounted) toast(context, _err(e));
  }
}

class _RedeemBox extends StatefulWidget {
  const _RedeemBox();
  @override
  State<_RedeemBox> createState() => _RedeemBoxState();
}

class _RedeemBoxState extends State<_RedeemBox> with SingleTickerProviderStateMixin {
  final ctl = TextEditingController();
  late final AnimationController pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat(reverse: true);

  @override
  void dispose() {
    ctl.dispose();
    pulse.dispose();
    super.dispose();
  }

  void _send() {
    final v = ctl.text.trim();
    if (v.isNotEmpty) Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Container(
            decoration: ShapeDecoration(
              shape: cutShape(cut: 18, side: BorderSide(color: VColors.gold.withValues(alpha: 0.7), width: 1.5)),
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFF2B2210), VColors.panel, VColor(0xFF15110A)]),
              shadows: [BoxShadow(color: VColors.gold.withValues(alpha: 0.25), blurRadius: 40)],
            ),
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedBuilder(
                animation: pulse,
                builder: (context, child) => Transform.scale(scale: 1 + pulse.value * 0.06, child: child),
                child: Container(
                  width: 74,
                  height: 74,
                  decoration: ShapeDecoration(
                    shape: cutShape(cut: 12),
                    gradient: const LinearGradient(colors: [VColors.gold, VColor(0xFF9C6B12)]),
                    shadows: [BoxShadow(color: VColors.gold.withValues(alpha: 0.6), blurRadius: 24)],
                  ),
                  child: const Icon(Icons.card_giftcard, color: VColors.black, size: 40),
                ),
              ),
              const SizedBox(height: 14),
              Text('REDEEM A CODE', style: VText.d(28, weight: FontWeight.w900, spacing: 2)),
              const SizedBox(height: 4),
              const Muted('Got a gift code? Type it in for WishCoins, XP, tokens, cards, pictures or badges.', size: 12),
              const SizedBox(height: 18),
              TextField(
                controller: ctl,
                autofocus: true,
                textAlign: TextAlign.center,
                textCapitalization: TextCapitalization.characters,
                style: VText.d(24, weight: FontWeight.w900, spacing: 4, color: VColors.gold),
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: 'XXXX-XXXX',
                  hintStyle: VText.d(24, weight: FontWeight.w900, spacing: 4, color: VColors.dim),
                  filled: true,
                  fillColor: VColors.black.withValues(alpha: 0.35),
                  border: OutlineInputBorder(borderSide: BorderSide(color: VColors.gold.withValues(alpha: 0.5))),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: VColors.gold.withValues(alpha: 0.4))),
                  focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: VColors.gold, width: 2)),
                  suffixIcon: IconButton(
                    tooltip: 'Paste',
                    icon: const Icon(Icons.content_paste),
                    onPressed: () async {
                      final d = await Clipboard.getData('text/plain');
                      if (d?.text != null) setState(() => ctl.text = d!.text!.trim().toUpperCase());
                    },
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)), child: const Text('CANCEL'))),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: _send,
                    style: FilledButton.styleFrom(backgroundColor: VColors.gold, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
                    icon: const Icon(Icons.redeem),
                    label: const Text('REDEEM'),
                  ),
                ),
              ]),
            ]),
          ),
        ),
      );
}

class _RewardReveal extends StatelessWidget {
  const _RewardReveal({this.heading = 'CODE REDEEMED', required this.code, required this.coinsN, required this.xp, required this.cards, required this.pics, required this.badges, this.luck = 0, this.pirate = 0, this.more = const {}, this.message = ''});
  final Map<String, int> more;
  final String heading, code;

  /// 27.2.1: the message the admin wrote for whoever claims the code.
  final String message;
  final int coinsN, xp, luck, pirate;
  final List<String> cards, pics, badges;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    const gift = PackRarity('Gift', 0xFFFFC23D, 3);
    final empty = more.values.every((v) => v <= 0) && message.isEmpty && coinsN == 0 && xp == 0 && luck == 0 && pirate == 0 && cards.isEmpty && pics.isEmpty && badges.isEmpty;
    Widget row(Widget icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [icon, const SizedBox(width: 8), Text(text, style: VText.d(20, weight: FontWeight.w900))]),
        );
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.6, end: 1),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutBack,
        builder: (context, v, child) => Transform.scale(scale: v, child: child),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            decoration: ShapeDecoration(
              shape: cutShape(cut: 18, side: const BorderSide(color: VColors.gold, width: 1.5)),
              gradient: const RadialGradient(center: Alignment(0, -0.6), radius: 1.2, colors: [VColor(0xFF3A2C0E), VColors.panel]),
              shadows: [BoxShadow(color: VColors.gold.withValues(alpha: 0.35), blurRadius: 50)],
            ),
            padding: const EdgeInsets.all(22),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.auto_awesome, color: VColors.gold, size: 40),
              const SizedBox(height: 6),
              Text(heading, textAlign: TextAlign.center, style: VText.d(30, weight: FontWeight.w900, spacing: 2, color: VColors.gold)),
              Text(code, style: VText.m(11)),
              if (message.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: ShapeDecoration(
                    shape: cutShape(cut: 10, side: BorderSide(color: VColors.gold.withValues(alpha: 0.5))),
                    color: VColors.gold.withValues(alpha: 0.08),
                  ),
                  child: Column(children: [
                    const Icon(Icons.format_quote_rounded, color: VColors.gold, size: 22),
                    const SizedBox(height: 4),
                    Text(message, textAlign: TextAlign.center, style: VText.b(15, weight: FontWeight.w600)),
                  ]),
                ),
              ],
              const SizedBox(height: 14),
              if (coinsN > 0) row(const WishCoin(size: 24), '+${fmt(coinsN)}'),
              if (xp > 0) row(const Icon(Icons.trending_up, color: VColors.green), '+${fmt(xp)} XP'),
              if (luck > 0) row(const TokenIcon.luck(size: 24), '+$luck Luck token${luck == 1 ? '' : 's'}'),
              if (pirate > 0) row(const TokenIcon.pirate(size: 24), '+$pirate Pirate token${pirate == 1 ? '' : 's'}'),
              for (final e in more.entries)
                if (e.value > 0) row(TokenIcon.of(e.key, size: 24), '+${e.value} ${tokenName(e.key, e.value)}'),
              if (pics.isNotEmpty) row(const Icon(Icons.account_circle, color: VColors.violet), '${pics.length} picture${pics.length == 1 ? '' : 's'} unlocked'),
              if (badges.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [for (final b in badges) badgeChip(b)])),
              if (cards.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('${cards.length} CARD${cards.length == 1 ? '' : 'S'} ADDED', style: VText.m(10)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 140,
                  child: ListView(scrollDirection: Axis.horizontal, shrinkWrap: true, children: [
                    for (final id in cards)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () => showTiltCard(context, cardItem(s.catalog, id), gift),
                          child: TiltCard(child: PackCardFace(item: cardItem(s.catalog, id), rarity: gift, width: 98)),
                        ),
                      ),
                  ]),
                ),
              ],
              if (empty) const Muted('There was nothing in it.'),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  style: FilledButton.styleFrom(backgroundColor: VColors.gold, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
                  child: const Text('AWESOME'),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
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
  String tab = 'home';

  static const _tabs = [
    ('home', 'Overview', Icons.dashboard_outlined, 'Users, codes, badges and the market at a glance'),
    ('users', 'Users', Icons.people_outline, 'Find anyone, change passwords and usernames, give badges'),
    ('drops', 'Drops', Icons.campaign_outlined, 'Send messages, codes and prizes to everyone, some users or a badge'),
    ('codes', 'Gift codes', Icons.redeem, 'Make codes with WishCoins, XP, tokens, cards and badges'),
    ('badges', 'Badges', Icons.military_tech_outlined, 'Design badges and edit Owner and OG'),
    ('app', 'App settings', Icons.tune, 'Settings every app reads'),
  ];

  // 27.7: a premium console: a header, a side menu on wide screens and pill
  // tabs on phones.
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final cur = _tabs.firstWhere((t) => t.$1 == tab);
    final content = switch (tab) {
      'drops' => const DropsAdminTab(),
      'codes' => const _CodesTab(),
      'badges' => const BadgesAdminTab(),
      'users' => const _UsersTab(),
      'app' => const _AppSettingsTab(),
      _ => _OverviewTab(go: (t) => setState(() => tab = t)),
    };
    final header = Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [VColors.red.withValues(alpha: 0.28), VColors.panel, VColors.bg], stops: const [0, 0.55, 1]),
        border: const Border(bottom: BorderSide(color: VColors.line)),
      ),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: ShapeDecoration(gradient: const LinearGradient(colors: [VColors.red, VColor(0xFF7A1F2B)]), shape: cutShape(cut: 8)),
          child: const Icon(Icons.admin_panel_settings, color: VColors.white),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ADMIN CONSOLE', style: VText.d(22, weight: FontWeight.w900)),
            Text('${cur.$2} · ${cur.$4}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)),
          ]),
        ),
        if (s.cloud.username.isNotEmpty) Badge2('@${s.cloud.username}', VColors.gold, small: true),
      ]),
    );
    Widget navItem((String, String, IconData, String) t, {bool rail = false}) {
      final on = tab == t.$1;
      return Padding(
        padding: rail ? const EdgeInsets.only(bottom: 6) : const EdgeInsets.only(right: 6),
        child: Material(
          color: on ? VColors.red.withValues(alpha: 0.18) : (rail ? Colors.transparent : VColors.panel),
          shape: cutShape(cut: 8, side: BorderSide(color: on ? VColors.red : (rail ? Colors.transparent : VColors.line))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => tab = t.$1),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: rail ? 12 : 9),
              child: Row(mainAxisSize: rail ? MainAxisSize.max : MainAxisSize.min, children: [
                Icon(t.$3, size: 19, color: on ? VColors.red : VColors.muted),
                const SizedBox(width: 10),
                Text(t.$2, style: VText.b(13, weight: FontWeight.w800, color: on ? VColors.white : VColors.text)),
              ]),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('ADMIN')),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        header,
        if (!wide)
          SizedBox(
            height: 54,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 9, 12, 7), children: [for (final t in _tabs) navItem(t)]),
          ),
        Expanded(
          child: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(
                    width: 220,
                    padding: const EdgeInsets.all(12),
                    decoration: const BoxDecoration(border: Border(right: BorderSide(color: VColors.line))),
                    child: ListView(children: [for (final t in _tabs) navItem(t, rail: true)]),
                  ),
                  Expanded(child: Padding(padding: const EdgeInsets.only(top: 10), child: content)),
                ])
              : content,
        ),
      ]),
    );
  }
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

  /// 28.5: set a user's level and WishCoins.
  Future<void> _editWallet(String id, String name, int level, int coinsNow) async {
    final lv = TextEditingController(text: '$level');
    final co = TextEditingController(text: '$coinsNow');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) {
          final l = int.tryParse(lv.text.trim());
          final c = int.tryParse(co.text.replaceAll(RegExp(r'[ ,]'), '').trim());
          final valid = l != null && l >= 1 && l <= 5000 && c != null && c >= 0 && c <= 2000000000;
          Widget quick(String label, VoidCallback f) => ActionChip(label: Text(label), onPressed: () => setD(f));
          return AlertDialog(
            title: Text('LEVEL AND WISHCOINS · @$name'),
            content: SizedBox(
              width: 380,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Now level $level with ${fmt(coinsNow)} WishCoins.', style: VText.b(12, color: VColors.muted)),
                const SizedBox(height: 14),
                TextField(
                  controller: lv,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Level (1 to 5,000)', prefixIcon: Icon(Icons.military_tech_outlined)),
                  onChanged: (_) => setD(() {}),
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  quick('−10', () => lv.text = '${math.max(1, (l ?? level) - 10)}'),
                  quick('−1', () => lv.text = '${math.max(1, (l ?? level) - 1)}'),
                  quick('+1', () => lv.text = '${(l ?? level) + 1}'),
                  quick('+10', () => lv.text = '${(l ?? level) + 10}'),
                ]),
                const SizedBox(height: 14),
                TextField(
                  controller: co,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'WishCoins', prefixIcon: Icon(Icons.toll_outlined)),
                  onChanged: (_) => setD(() {}),
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  quick('+1K', () => co.text = '${(c ?? coinsNow) + 1000}'),
                  quick('+10K', () => co.text = '${(c ?? coinsNow) + 10000}'),
                  quick('+100K', () => co.text = '${(c ?? coinsNow) + 100000}'),
                  quick('0', () => co.text = '0'),
                ]),
                const SizedBox(height: 12),
                Text('Their app uses the new values the next time it opens the shop, the market or Minigames.', style: VText.m(9)),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('CANCEL')),
              FilledButton(onPressed: valid ? () => Navigator.pop(d, true) : null, child: const Text('SAVE')),
            ],
          );
        },
      ),
    );
    final l = int.tryParse(lv.text.trim()), c = int.tryParse(co.text.trim());
    lv.dispose();
    co.dispose();
    if (ok != true || l == null || c == null) return;
    await _run(() => _db.rpc('vw_admin_set_wallet', params: {'target': id, 'coins_': c, 'level_': l}), '@$name is now level $l with ${fmt(c)} WishCoins');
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
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: const Text('Edit level and WishCoins'),
              subtitle: Text('Now level ${u['level'] ?? 1} · ${fmt((u['coins'] as num?)?.toInt() ?? 0)} WishCoins'),
              onTap: () async {
                Navigator.pop(c);
                await _editWallet(id, name, (u['level'] as num?)?.toInt() ?? 1, (u['coins'] as num?)?.toInt() ?? 0);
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
                var bq = '';
                await showDialog<void>(
                  context: context,
                  builder: (d) => StatefulBuilder(
                    builder: (d, setD) {
                      final list = [for (final e in BadgeDefs.instance.defs.entries) if (bq.isEmpty || '${e.value['name']} ${e.key}'.toLowerCase().contains(bq)) e.key];
                      return AlertDialog(
                        title: Text('BADGES · @$name'),
                        content: SizedBox(
                          width: 400,
                          height: 460,
                          child: Column(children: [
                            TextField(
                              autofocus: true,
                              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search badges', isDense: true),
                              onChanged: (v) => setD(() => bq = v.trim().toLowerCase()),
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: BadgeDefs.instance.defs.isEmpty
                                  ? const Center(child: Muted('Make a badge first, in the Badges tab.'))
                                  : list.isEmpty
                                      ? const Center(child: Muted('No badge matches.'))
                                      : ListView(children: [
                                          for (final b in list)
                                            CheckboxListTile(
                                              value: have.contains(b),
                                              title: Row(children: [badgeChip(b, compact: true)]),
                                              subtitle: Text(BadgeDefs.instance.descriptionOf(b), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                                              onChanged: (v) async {
                                                setD(() => v == true ? have.add(b) : have.remove(b));
                                                await _run(() => _db.rpc('vw_admin_give_badge', params: {'target': id, 'badge': b, 'on_': v == true}), v == true ? 'Badge given' : 'Badge taken back');
                                              },
                                            ),
                                        ]),
                            ),
                          ]),
                        ),
                        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('DONE'))],
                      );
                    },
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
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    clipBehavior: Clip.antiAlias,
                    decoration: ShapeDecoration(
                      color: VColors.panel,
                      shape: cutShape(cut: 10, side: BorderSide(color: u['admin'] == true ? VColors.red.withValues(alpha: 0.6) : VColors.line)),
                    ),
                    // 27.7: their VALOWISH background behind, picture in front.
                    child: Stack(children: [
                      if ('${u['bg'] ?? ''}'.isNotEmpty)
                        Positioned.fill(
                          child: Builder(builder: (context) {
                            final b = parseBg('${u['bg']}');
                            final it = cardItem(AppScope.of(context).catalog, b.id);
                            final url = bgArt(it);
                            if (!it.known || url.isEmpty) return const SizedBox.shrink();
                            return Opacity(opacity: 0.35, child: BgImage(item: it, url: url, bg: b));
                          }),
                        ),
                      Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.panel.withValues(alpha: 0.92), VColors.panel.withValues(alpha: 0.55)])))),
                      ListTile(
                      leading: collectorPic(AppScope.of(context), '${u['pfp'] ?? ''}', size: 46, border: u['admin'] == true ? VColors.red : VColors.lineHi),
                      onTap: () => _user(u),
                      title: Row(children: [
                        Flexible(child: Text('${u['name'] ?? ''}'.isNotEmpty ? '${u['name']}' : '@${u['username']}', overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800))),
                        if (u['admin'] == true) const Padding(padding: EdgeInsets.only(left: 6), child: Badge2('ADMIN', VColors.red, small: true)),
                        const SizedBox(width: 6),
                        Flexible(child: VwBadgeRow(data: {'badges': u['badges']}, compact: true, all: true)),
                      ]),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('@${u['username']} · ${u['email']}', style: VText.b(11, color: VColors.muted)),
                        if (asList(u['riot']).isNotEmpty) Text('Riot: ${asList(u['riot']).join(', ')}', style: VText.b(11, color: VColors.text)),
                        if (u['level'] != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(children: [
                              Text('LEVEL ${u['level']}', style: VText.b(11, weight: FontWeight.w900, color: VColors.gold)),
                              const SizedBox(width: 10),
                              CoinAmount((u['coins'] as num?)?.toInt() ?? 0, size: 12),
                            ]),
                          ),
                        Text('Joined ${'${u['joined'] ?? ''}'.split('T').first}${u['lastSeen'] == null ? '' : ' · last sign-in ${'${u['lastSeen']}'.split('T').first}'}', style: VText.m(9)),
                      ]),
                      trailing: IconButton(tooltip: 'Copy email', icon: const Icon(Icons.copy, size: 18), onPressed: () => Clipboard.setData(ClipboardData(text: '${u['email']}'))),
                    ),
                    ]),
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
                rewardText(asMap(c['reward'])),
                (c['max_uses'] as num? ?? 1) == 0 ? '${c['uses']} redeemed · anyone can redeem' : '${c['uses']} of ${c['max_uses']} used',
                c['expires'] == null ? 'never ends' : (DateTime.tryParse('${c['expires']}')?.isBefore(DateTime.now()) ?? false) ? 'ENDED ${'${c['expires']}'.split('T').first}' : 'until ${'${c['expires']}'.split('T').first}',
                if ('${c['note'] ?? ''}'.isNotEmpty) '${c['note']}',
              ].join(' · ')),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Copy code', icon: const Icon(Icons.copy, size: 18), onPressed: () {
                  Clipboard.setData(ClipboardData(text: '${c['code']}'));
                  toast(context, 'Code copied');
                }),
                IconButton(tooltip: 'Who redeemed it', icon: const Icon(Icons.people_outline), onPressed: () => _redeemers('${c['code']}')),
                IconButton(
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
              ]),
            ),
          ),
    ]);
  }

  Future<void> _redeemers(String k) async {
    final changed = await showDialog<bool>(context: context, builder: (_) => _Redeemers(code: k));
    if (changed == true) _load();
  }
}

/// 25.0: who redeemed a code, searchable by username. Admins can take a
/// redemption back so that account can redeem the code again.
class _Redeemers extends StatefulWidget {
  const _Redeemers({required this.code});
  final String code;
  @override
  State<_Redeemers> createState() => _RedeemersState();
}

class _RedeemersState extends State<_Redeemers> {
  final q = TextEditingController();
  List<Map<String, dynamic>>? users;
  int total = 0;
  bool changed = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('vw_admin_code_users', params: {'k': widget.code, 'q': q.text.trim()});
      final l = [for (final x in (r is List ? r : const [])) if (x is Map) Map<String, dynamic>.from(x)];
      if (!mounted) return;
      setState(() {
        users = l;
        if (q.text.trim().isEmpty) total = l.length;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => users = const []);
      toast(context, _err(e));
    }
  }

  void _search(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _remove(String u) async {
    if (!await confirm(context, title: 'TAKE BACK @$u?', message: '@$u will be able to redeem ${widget.code} again, and the code gets one use back. What they already got stays theirs.', ok: 'TAKE BACK', danger: true)) return;
    try {
      await _db.rpc('vw_admin_remove_code_use', params: {'k': widget.code, 'uname': u});
      changed = true;
      if (q.text.trim().isNotEmpty) total = math.max(0, total - 1);
      await _load();
      if (mounted) toast(context, '@$u can redeem ${widget.code} again');
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  String _when(String? iso) {
    final t = DateTime.tryParse(iso ?? '')?.toLocal();
    if (t == null) return '';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    if (d.inDays < 30) return '${d.inDays} d ago';
    return '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final l = users;
    return AlertDialog(
      title: Text('${widget.code} · $total REDEEMED'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(children: [
          TextField(
            controller: q,
            onChanged: _search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Search a username',
              suffixIcon: q.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() {
                    q.clear();
                    _load();
                  })),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: l == null
                ? const Center(child: CircularProgressIndicator())
                : l.isEmpty
                    ? Center(child: Muted(q.text.trim().isEmpty ? 'Nobody has redeemed it yet.' : 'Nobody matching "${q.text.trim()}" redeemed it.'))
                    : ListView.builder(
                        itemCount: l.length,
                        itemBuilder: (_, i) {
                          final u = '${l[i]['u']}';
                          return ListTile(
                            dense: true,
                            leading: const Icon(Icons.person_outline, size: 18),
                            title: Text('@$u'),
                            subtitle: Text('Redeemed ${_when(l[i]['at'] as String?)}'),
                            trailing: TextButton.icon(
                              onPressed: () => _remove(u),
                              icon: const Icon(Icons.undo, size: 16),
                              label: const Text('TAKE BACK'),
                              style: TextButton.styleFrom(foregroundColor: VColors.red),
                            ),
                          );
                        },
                      ),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context, changed), child: const Text('CLOSE'))],
    );
  }
}

String rewardText(Map r) => [
      if ((r['coins'] as num? ?? 0) > 0) '${fmt((r['coins'] as num).toInt())} WishCoins',
      if ((r['xp'] as num? ?? 0) > 0) '${fmt((r['xp'] as num).toInt())} XP',
      if ((r['luck'] as num? ?? 0) > 0) '${r['luck']} Luck tokens',
      if ((r['pirate'] as num? ?? 0) > 0) '${r['pirate']} Pirate tokens',
      for (final k in const ['rare', 'free', 'keys', 'tickets'])
        if ((r[k] as num? ?? 0) > 0) '${r[k]} ${tokenName(k, (r[k] as num).toInt())}',
      if (asList(r['cards']).isNotEmpty) '${asList(r['cards']).length} cards',
      if (asList(r['pictures']).isNotEmpty) '${asList(r['pictures']).length} pictures',
      if (asList(r['badges']).isNotEmpty) '${asList(r['badges']).length} badges',
      if ('${r['message'] ?? ''}'.isNotEmpty) 'a message',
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
  late final luckC = TextEditingController(text: '${r['luck'] ?? ''}');
  late final pirateC = TextEditingController(text: '${r['pirate'] ?? ''}');
  late final rareC = TextEditingController(text: '${r['rare'] ?? ''}');
  late final keysC = TextEditingController(text: '${r['keys'] ?? ''}');
  late final ticketsC = TextEditingController(text: '${r['tickets'] ?? ''}');
  late final freeC = TextEditingController(text: '${r['free'] ?? ''}');
  late final uses = TextEditingController(text: '${widget.existing?['max_uses'] ?? 1}');
  late final note = TextEditingController(text: '${widget.existing?['note'] ?? ''}');
  late final message = TextEditingController(text: '${r['message'] ?? ''}');
  late List<String> cards = [for (final x in asList(r['cards'])) '$x'];
  late List<String> pictures = [for (final x in asList(r['pictures'])) '$x'];
  late Set<String> badges = {for (final x in asList(r['badges'])) '$x'};
  DateTime? expires;
  late bool anyone = (widget.existing?['max_uses'] as num?)?.toInt() == 0;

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
      if (!k.startsWith('tcg:')) s.catalog.ensure(k);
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
            if (_n(luckC) > 0) 'luck': _n(luckC),
            if (_n(pirateC) > 0) 'pirate': _n(pirateC),
            if (_n(rareC) > 0) 'rare': _n(rareC),
            if (_n(keysC) > 0) 'keys': _n(keysC),
            if (_n(ticketsC) > 0) 'tickets': _n(ticketsC),
            if (_n(freeC) > 0) 'free': _n(freeC),
            if (cards.isNotEmpty) 'cards': cards,
            if (pictures.isNotEmpty) 'pictures': pictures,
            if (badges.isNotEmpty) 'badges': badges.toList(),
            if (message.text.trim().isNotEmpty) 'message': message.text.trim(),
          },
          'max_uses': anyone ? 0 : _n(uses).clamp(1, 1000000),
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
            Row(children: [
              Expanded(child: TextField(controller: luckC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Luck tokens', prefixIcon: Padding(padding: EdgeInsets.all(12), child: TokenIcon.luck(size: 20))))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: pirateC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Pirate tokens', prefixIcon: Padding(padding: EdgeInsets.all(12), child: TokenIcon.pirate(size: 20))))),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: rareC, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Rare Pirate tokens', prefixIcon: Padding(padding: const EdgeInsets.all(12), child: TokenIcon.of('rare', size: 20))))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: freeC, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Free Tokens', prefixIcon: Padding(padding: const EdgeInsets.all(12), child: TokenIcon.of('free', size: 20))))),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: keysC, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Keys (cases, crates)', prefixIcon: Padding(padding: const EdgeInsets.all(12), child: TokenIcon.of('keys', size: 20))))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: ticketsC, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Tickets (Spin, Jackpot)', prefixIcon: Padding(padding: const EdgeInsets.all(12), child: TokenIcon.of('tickets', size: 20))))),
            ]),
            const SizedBox(height: 10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.style_outlined),
              title: Text(cards.isEmpty ? 'Cards: none' : 'Cards: ${cards.length}'),
              subtitle: const Text('Any card: VALORANT skins, buddies, player cards, sprays, titles, flex, and every card game'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickItems('CARDS IN THIS CODE', ['skins', 'buddies', 'playercards', 'sprays', 'playertitles', 'flex', for (final g in kTcgGames) 'tcg:${g.id}'], (x) => cards = x, cards),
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
            Text('WHO CAN REDEEM IT', style: VText.m(10)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, children: [
              ChoiceChip(label: const Text('Anyone (no limit)'), selected: anyone, onSelected: (_) => setState(() => anyone = true)),
              ChoiceChip(label: const Text('A limited number of people'), selected: !anyone, onSelected: (_) => setState(() => anyone = false)),
            ]),
            if (!anyone) ...[
              const SizedBox(height: 6),
              TextField(controller: uses, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'How many people can redeem it')),
            ],
            const Padding(padding: EdgeInsets.only(top: 4), child: Muted('Each account can redeem a code once.', size: 11)),
            const SizedBox(height: 12),
            Text('HOW LONG IT WORKS', style: VText.m(10)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              ChoiceChip(label: const Text('Forever'), selected: expires == null, onSelected: (_) => setState(() => expires = null)),
              for (final d in const [1, 7, 30])
                ChoiceChip(label: Text('$d day${d == 1 ? '' : 's'}'), selected: false, onSelected: (_) => setState(() => expires = DateTime.now().add(Duration(days: d)))),
              OutlinedButton.icon(
                icon: const Icon(Icons.event, size: 18),
                label: Text(expires == null ? 'PICK AN END DATE' : 'UNTIL ${expires!.toLocal().toString().substring(0, 16)}'),
                onPressed: () async {
                  final d = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 3650)), initialDate: expires ?? DateTime.now().add(const Duration(days: 7)));
                  if (d == null || !context.mounted) return;
                  final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 23, minute: 59));
                  setState(() => expires = DateTime(d.year, d.month, d.day, t?.hour ?? 23, t?.minute ?? 59));
                },
              ),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: message,
              maxLength: 300,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(labelText: 'Message for whoever claims it', hintText: 'Shown when the code is redeemed', prefixIcon: Icon(Icons.chat_bubble_outline)),
            ),
            const SizedBox(height: 10),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (only admins see it)')),
          ]),
        ),
      );
}

/// 35.0: the same picker for drops.
Future<List<String>?> pickPrizeItems(BuildContext context, String title, List<String> kinds, List<String> start) {
  final s = AppScope.of(context);
  for (final k in kinds) {
    if (!k.startsWith('tcg:')) s.catalog.ensure(k);
  }
  return Navigator.of(context).push<List<String>>(MaterialPageRoute(builder: (_) => _ItemPicker(title: title, kinds: kinds, start: start)));
}

/// Pick any VALORANT or card-game cards for a gift code. 21.0: card games are
/// downloaded only when their chip is picked.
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
      listenable: Listenable.merge([s.catalog, TcgBook.instance]),
      builder: (context, _) {
        final ql = q.toLowerCase();
        final List<Item> l;
        var loading = false;
        if (kind.startsWith('tcg:')) {
          final g = TcgBook.instance.games[tcgGameOf(kind)];
          if (g == null) {
            loading = !TcgBook.instance.failed.contains(tcgGameOf(kind));
            TcgBook.instance.ensure(tcgGameOf(kind));
            l = const [];
          } else {
            final out = <Item>[];
            for (var i = 0; i < g.length && out.length < 300; i++) {
              if (ql.isEmpty || g.nameAt(i).toLowerCase().contains(ql)) out.add(g.make(i));
            }
            l = out;
          }
        } else {
          l = s.catalog.kind(kind).where((x) => collectible(x) && (ql.isEmpty || x.name.toLowerCase().contains(ql))).take(300).toList();
        }
        return Scaffold(
          appBar: AppBar(title: Text('${widget.title} (${picked.length})'), actions: [TextButton(onPressed: () => Navigator.pop(context, picked), child: const Text('DONE'))]),
          body: Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search'), onChanged: (v) => setState(() => q = v))),
            if (widget.kinds.length > 1)
              SizedBox(
                height: 40,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                  for (final k in widget.kinds) Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(_kindLabel(k)), selected: kind == k, onSelected: (_) => setState(() => kind = k))),
                ]),
              ),
            if (loading) const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
            if (!loading && l.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Muted('No cards here. Try another search.')),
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
                    if (on) const Positioned(top: 6, right: 6, child: IgnorePointer(child: CircleAvatar(radius: 12, backgroundColor: VColors.green, child: Icon(Icons.check, size: 16, color: VColors.black)))),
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

String _kindLabel(String k) => switch (k) {
      'skins' => 'Skins',
      'buddies' => 'Buddies',
      'playercards' => 'Player cards',
      'sprays' => 'Sprays',
      'playertitles' => 'Titles',
      'flex' => 'Flex',
      _ => tcgGame(tcgGameOf(k))?.name ?? k,
    };

/// Settings › Admin (only shown to admins).
class AdminSettings extends StatelessWidget {
  const AdminSettings({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: StorePrefs.instance,
        builder: (context, _) {
          final on = StorePrefs.instance.on('admin.on');
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: on,
              onChanged: (v) {
                StorePrefs.instance.put('admin.on', v);
                AdminState.instance.ping();
              },
              title: const Text('Admin section', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Users, gift codes, badges and app settings. Tap the VALOWISH logo at the top to open it. Off: hidden on this device.', style: TextStyle(fontSize: 11, color: VColors.muted)),
            ),
            if (on) FilledButton.icon(onPressed: () => openAdmin(context), icon: const Icon(Icons.admin_panel_settings_outlined), label: const Text('OPEN ADMIN')),
          ]);
        },
      );
}


// ---------------------------------------------------------------- overview

class _OverviewTab extends StatefulWidget {
  const _OverviewTab({required this.go});
  final void Function(String tab) go;
  @override
  State<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<_OverviewTab> {
  Map? stats;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = asMap(await _db.rpc('vw_admin_stats'));
      if (mounted) setState(() => stats = r);
    } catch (e) {
      if (mounted) setState(() => error = _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = stats;
    final w = MediaQuery.sizeOf(context).width;
    final cols = w >= 1100 ? 4 : w >= 640 ? 3 : 2;
    Widget tile(String label, String key, IconData icon, Color c, {String? tab}) => Material(
          color: VColors.panel,
          shape: cutShape(cut: 10, side: BorderSide(color: c.withValues(alpha: 0.5))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: tab == null ? null : () => widget.go(tab),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, color: c, size: 22),
                const SizedBox(height: 6),
                Text(st == null ? '…' : fmt((st[key] as num?)?.toInt() ?? 0), style: VText.d(28, weight: FontWeight.w900)),
                Text(label.toUpperCase(), style: VText.m(9)),
              ]),
            ),
          ),
        );
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 80), children: [
        if (error != null) Panel(accent: VColors.red, child: Muted(error!)),
        GridView.count(
          crossAxisCount: cols,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.6,
          children: [
            tile('Users', 'users', Icons.people_outline, VColors.red, tab: 'users'),
            tile('New this week', 'new7', Icons.person_add_alt, VColors.green, tab: 'users'),
            tile('Signed in this week', 'active7', Icons.login, const VColor(0xFF4FB8E8), tab: 'users'),
            tile('Linked Riot accounts', 'riot', Icons.sports_esports_outlined, VColors.red),
            tile('Admins', 'admins', Icons.admin_panel_settings_outlined, VColors.gold, tab: 'users'),
            tile('Gift codes', 'codes', Icons.redeem, VColors.violet, tab: 'codes'),
            tile('Codes redeemed', 'redeems', Icons.card_giftcard, VColors.violet, tab: 'codes'),
            tile('Badges', 'badges', Icons.military_tech_outlined, VColors.gold, tab: 'badges'),
            tile('Badges given', 'given', Icons.workspace_premium_outlined, VColors.gold, tab: 'badges'),
            tile('Market listings', 'listings', Icons.storefront, const VColor(0xFF4FB8E8)),
            tile('Trades', 'trades', Icons.swap_horiz, const VColor(0xFF4FB8E8)),
            tile('Share links', 'shares', Icons.link, VColors.green),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(onPressed: () => widget.go('codes'), icon: const Icon(Icons.add), label: const Text('NEW GIFT CODE')),
          OutlinedButton.icon(onPressed: () => widget.go('badges'), icon: const Icon(Icons.military_tech_outlined), label: const Text('MAKE A BADGE')),
          OutlinedButton.icon(onPressed: () => widget.go('app'), icon: const Icon(Icons.tune), label: const Text('APP SETTINGS')),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- app settings

/// Settings everyone's app reads (vw_settings), changed here by admins.
class AppSettings extends ChangeNotifier {
  AppSettings._();
  static final AppSettings instance = AppSettings._();
  Map<String, String> values = {};
  bool _loaded = false;

  String get discord => values['discord'] ?? '';

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    _loaded = true;
    try {
      final r = asMap(await _db.rpc('vw_settings'));
      values = {for (final e in r.entries) '${e.key}': '${e.value ?? ''}'};
      notifyListeners();
    } catch (_) {
      _loaded = false;
    }
  }
}

class _AppSettingsTab extends StatefulWidget {
  const _AppSettingsTab();
  @override
  State<_AppSettingsTab> createState() => _AppSettingsTabState();
}

class _AppSettingsTabState extends State<_AppSettingsTab> {
  final discord = TextEditingController();

  @override
  void initState() {
    super.initState();
    AppSettings.instance.load(force: true).then((_) {
      if (mounted) setState(() => discord.text = AppSettings.instance.discord);
    });
  }

  Future<void> _save(String k, String v) async {
    try {
      await _db.rpc('vw_admin_set_setting', params: {'k': k, 'v': v});
      await AppSettings.instance.load(force: true);
      if (mounted) toast(context, 'Saved for everyone');
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 80), children: [
        Panel(
          accent: const VColor(0xFF5865F2),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.discord, color: VColor(0xFF5865F2)),
              const SizedBox(width: 8),
              Text('DISCORD SERVER', style: VText.d(18, weight: FontWeight.w900)),
            ]),
            const SizedBox(height: 4),
            const Muted('Shows in Settings › About for everyone. Leave it empty to hide the button.', size: 11),
            const SizedBox(height: 8),
            TextField(controller: discord, decoration: const InputDecoration(labelText: 'Invite link', hintText: 'https://discord.gg/…')),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () {
                  final v = discord.text.trim();
                  if (v.isNotEmpty && !RegExp(r'^https://(discord\.gg|discord\.com/invite)/[A-Za-z0-9-]+/?$').hasMatch(v)) {
                    toast(context, 'Use a Discord invite link, like https://discord.gg/abc123');
                    return;
                  }
                  _save('discord', v);
                },
                child: const Text('SAVE'),
              ),
            ),
          ]),
        ),
      ]);
}
