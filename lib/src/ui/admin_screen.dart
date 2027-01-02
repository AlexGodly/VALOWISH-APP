// 18.0: the admin section (alexgodly and the admins he adds), gift codes and
// badges. Users are read straight from the VALOWISH accounts: nothing is
// copied. Passwords can't be read by anyone (they're one-way hashes); an admin
// can set a new one.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide LaunchMode;
import 'package:url_launcher/url_launcher.dart';

import '../data/card_book.dart';
import '../data/card_rules.dart';
import '../data/catalog.dart' show Item;
import '../data/json_util.dart';
import '../data/minigames.dart' show MiniStats, eventText;
import '../data/store_prefs.dart';
import '../engine/engine.dart' show fmt;
import 'card_shop.dart' show CollectCard;
import 'badge_sheet.dart' show BadgeChoice;
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';
import 'wishcoin.dart' show WishCoin;
import 'pack_rip.dart' show sfxPlay, PackCardFace, TiltCard, showTiltCard;
import '../data/monthly_packs.dart' show PackRarity;
import '../data/tcg_book.dart' show cardItem, kTcgGames, tcgGame, tcgGameOf, TcgBook;
import 'wheel_reel.dart' show TokenIcon, tokenName;
import 'admin_activity.dart';
import 'admin_badges.dart';
import 'admin_drops.dart';
import 'admin_cards.dart';
import 'admin_limited.dart';
import 'admin_sets.dart';
import 'admin_users.dart';
import 'card_deck.dart' show DeckTitle;
import 'profile_parts.dart' show ProfileTile, TileGrid;
import '../data/notices.dart';
import 'premium_tabs.dart';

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
  book.addTokens(luck: n('luck'), pirate: n('pirate'), rare: n('rare'), keys: n('keys'), tickets: n('tickets'), free: n('free'), limited: n('limited'));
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
      'tokens': {for (final k in const ['luck', 'pirate', 'rare', 'free', 'keys', 'tickets', 'limited']) if ((r[k] as num? ?? 0) > 0) k: r[k]},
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
      more: {for (final k in const ['rare', 'keys', 'tickets', 'free', 'limited']) k: n(k)}, message: '${r['message'] ?? ''}'.trim()),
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
                Text('${cards.length} card${cards.length == 1 ? '' : 's'} added', style: VText.d(16, weight: FontWeight.w800)),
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
class BadgesView extends StatelessWidget {
  const BadgesView({super.key});
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: const [
        ScreenTitle('Badges', eyebrow: 'yours, next to your name'),
        Muted('The first one shows next to your name everywhere. A tap on it on your profile shows the others. What you switch off, nobody sees.', size: 13.5),
        SizedBox(height: 12),
        BadgeChoice(title: false),
      ]);
}

// ---------------------------------------------------------------- admin

Future<void> openAdmin(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminScreen()));

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});
  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  String tab = 'home', only = '';
  static const _tabs = [
    ('home', 'Overview', Icons.dashboard_outlined, 'Everything at a glance'),
    ('users', 'Users', Icons.people_outline, 'Find anyone, their level, coins and badges'),
    ('activity', 'Activity', Icons.history, 'What people do, and what admins changed'),
    ('shop', 'Limited drop', Icons.local_fire_department_outlined, 'The cards every player can buy, day by day'),
    ('special', 'Special drops', Icons.auto_awesome, 'Your own packs, cases and crates with your own odds'),
    ('cards', 'Cards', Icons.style_outlined, 'Ban cards, and choose how their pictures show'),
    ('games', 'Card games', Icons.casino_outlined, 'Card games and cards of your own'),
    ('drops', 'Sent drops', Icons.campaign_outlined, 'Messages, codes and prizes for everyone or a few'),
    ('codes', 'Gift codes', Icons.redeem, 'Codes with WishCoins, XP, tokens, cards and badges'),
    ('sets', 'Code sets', Icons.confirmation_number_outlined, 'Many different codes at once, with the same prize'),
    ('badges', 'Badges', Icons.military_tech_outlined, 'Design them, and see who has them'),
    ('market', 'Market', Icons.storefront, 'Everyone\'s WishCoins, sales and what is for sale'),
    ('app', 'App settings', Icons.tune, 'A message for everyone, WishCoin events and links'),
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
      'activity' => const ActivityAdminTab(),
      'codes' => const _CodesTab(),
      'sets' => const CodeSetsAdminTab(),
      'market' => const MarketAdminTab(),
      'badges' => const BadgesAdminTab(),
      'users' => UsersAdminTab(key: ValueKey('users $only'), only: only),
      'shop' => const LimitedDropAdmin(),
      'special' => const SpecialDropsAdmin(),
      'cards' => const CardRulesAdmin(),
      'games' => const CardGamesAdmin(),
      'app' => const _AppSettingsTab(),
      _ => _OverviewTab(go: (t, [o = '']) => setState(() {
            tab = t;
            only = o;
          })),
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
          child: Icon(cur.$3, color: VColors.white),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(cur.$2.toUpperCase(), style: VText.d(23, weight: FontWeight.w900)),
            Text(cur.$4, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
          ]),
        ),
        if (s.cloud.username.isNotEmpty) Badge2('@${s.cloud.username}', VColors.gold, small: true),
      ]),
    );
    void open(String t) => setState(() {
          tab = t;
          only = '';
        });
    Widget navItem((String, String, IconData, String) t) {
      final on = tab == t.$1;
      return Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Stack(children: [
          if (on) const Positioned.fill(child: TabPlate()),
          Material(
            color: Colors.transparent,
            shape: cutShape(cut: 8),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => open(t.$1),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                child: Row(children: [
                  Icon(t.$3, size: 20, color: on ? Colors.white : VColors.muted),
                  const SizedBox(width: 12),
                  Text(t.$2, style: VText.d(16.5, weight: FontWeight.w800, color: on ? Colors.white : VColors.text)),
                ]),
              ),
            ),
          ),
        ]),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('ADMIN')),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        header,
        if (!wide)
          Padding(padding: const EdgeInsets.fromLTRB(12, 9, 12, 7), child: PremiumTabs([for (final t in _tabs) PTab(t.$1, t.$2, t.$3)], value: tab, onChanged: open)),
        Expanded(
          child: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(
                    width: 220,
                    padding: const EdgeInsets.all(12),
                    decoration: const BoxDecoration(border: Border(right: BorderSide(color: VColors.line))),
                    child: ListView(children: [for (final t in _tabs) navItem(t)]),
                  ),
                  Expanded(child: Padding(padding: const EdgeInsets.only(top: 10), child: content)),
                ])
              : content,
        ),
      ]),
    );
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

  Future<void> _edit([Map? existing, bool copy = false]) async {
    final r = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _CodeEditor(existing: existing, copy: copy)));
    if (r == true) _load();
  }

  String q = '', show = 'all';

  /// 'open', 'used' (nobody else can redeem it) or 'over'.
  static String _state(Map c) {
    final max = (c['max_uses'] as num?)?.toInt() ?? 1, uses = (c['uses'] as num?)?.toInt() ?? 0;
    if (DateTime.tryParse('${c['expires'] ?? ''}')?.isBefore(DateTime.now()) ?? false) return 'over';
    return max > 0 && uses >= max ? 'used' : 'open';
  }

  Future<void> _delete(Map c) async {
    if (!await confirm(context, title: 'Delete ${c['code']}?', message: 'Nobody can redeem it after this.', ok: 'DELETE', danger: true)) return;
    try {
      await _db.rpc('vw_admin_delete_code', params: {'k': '${c['code']}'});
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final words = q.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    final l = codes == null ? null : [for (final c in codes!) if ((show == 'all' || _state(c) == show) && words.every('${c['code']} ${c['note']} ${rewardText(asMap(c['reward']))}'.toLowerCase().contains)) c];
    int n(String k) => codes?.where((c) => _state(c) == k).length ?? 0;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
      Row(children: [
        Expanded(child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search codes, prizes and notes', isDense: true))),
        const SizedBox(width: 9),
        SizedBox(height: 48, child: FilledButton.icon(onPressed: _edit, icon: const Icon(Icons.add, size: 19), label: const Text('NEW'))),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 7, runSpacing: 7, children: [
        for (final (k, t) in const [('all', 'All'), ('open', 'Working'), ('used', 'Used up'), ('over', 'Ended')])
          PremiumChip(showCheckmark: false, label: Text(k == 'all' || codes == null ? t : '$t ${n(k)}'), selected: show == k, onSelected: (_) => setState(() => show = k)),
      ]),
      const SizedBox(height: 12),
      if (l == null)
        const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
      else if (l.isEmpty)
        Padding(padding: const EdgeInsets.all(26), child: Center(child: Muted(codes!.isEmpty ? 'No gift codes yet. Make one and share it anywhere.' : 'No code matches.')))
      else
        LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth >= 860 ? 2 : 1, w = (box.maxWidth - (cols - 1) * 10) / cols - 0.01;
          return Wrap(spacing: 10, runSpacing: 10, children: [for (final c in l) SizedBox(width: w, child: _card(c))]);
        }),
    ]);
  }

  Widget _card(Map<String, dynamic> c) {
    final st = _state(c), max = (c['max_uses'] as num?)?.toInt() ?? 1, uses = (c['uses'] as num?)?.toInt() ?? 0;
    final ends = DateTime.tryParse('${c['expires'] ?? ''}')?.toLocal();
    final color = switch (st) { 'open' => VColors.green, 'used' => VColors.amber, _ => VColors.muted };
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 11, side: BorderSide(color: st == 'open' ? VColors.violet.withValues(alpha: 0.6) : VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _edit(c),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 11, 5, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${c['code']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(21, weight: FontWeight.w900, spacing: 0.6))),
              IconButton(
                tooltip: 'Copy code',
                icon: const Icon(Icons.copy, size: 19),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: '${c['code']}'));
                  toast(context, 'Code copied');
                },
              ),
              PopupMenuButton<String>(
                tooltip: 'More',
                icon: const Icon(Icons.more_vert, color: VColors.muted),
                onSelected: (v) => switch (v) { 'edit' => _edit(c), 'who' => _redeemers('${c['code']}'), 'copy' => _edit(c, true), _ => _delete(c) },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'who', child: Text('Who redeemed it')),
                  PopupMenuItem(value: 'copy', child: Text('Make one like it')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ]),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(rewardText(asMap(c['reward'])), maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(14.5, weight: FontWeight.w800)),
                if ('${c['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${c['note']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted))),
                const SizedBox(height: 10),
                if (max > 0) ...[
                  ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: (uses / max).clamp(0.0, 1.0), minHeight: 6, backgroundColor: VColors.line, color: color)),
                  const SizedBox(height: 6),
                ],
                Row(children: [
                  Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '${switch (st) { 'open' => 'Working', 'used' => 'Used up', _ => 'Ended' }}, ${max == 0 ? '${fmt(uses)} redeemed, no limit' : '${fmt(uses)} of ${fmt(max)} redeemed'}${ends == null ? '' : ', ${st == 'over' ? 'since' : 'until'} ${ends.day}/${ends.month}/${ends.year}'}',
                      maxLines: 2,
                      style: VText.b(13, color: VColors.muted),
                    ),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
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
    if (!await confirm(context, title: 'Take back @$u?', message: '@$u will be able to redeem ${widget.code} again, and the code gets one use back. What they already got stays theirs.', ok: 'TAKE BACK', danger: true)) return;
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
      title: Text('${widget.code}, $total redeemed'),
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
      if ((r['luck'] as num? ?? 0) > 0) '${r['luck']} ${tokenName('luck', (r['luck'] as num).toInt())}',
      if ((r['pirate'] as num? ?? 0) > 0) '${r['pirate']} ${tokenName('pirate', (r['pirate'] as num).toInt())}',
      for (final k in const ['rare', 'free', 'keys', 'tickets', 'limited'])
        if ((r[k] as num? ?? 0) > 0) '${r[k]} ${tokenName(k, (r[k] as num).toInt())}',
      if (asList(r['cards']).isNotEmpty) '${asList(r['cards']).length} cards',
      if (asList(r['pictures']).isNotEmpty) '${asList(r['pictures']).length} pictures',
      if (asList(r['badges']).isNotEmpty) '${asList(r['badges']).length} badges',
      if ('${r['message'] ?? ''}'.isNotEmpty) 'a message',
    ].join(', ');

/// 42.0: a set of codes with the same prize: a new one, or [existing]. Answers
/// its number, null when nothing was saved.
Future<int?> openSetEditor(BuildContext context, {Map? existing, bool copy = false}) =>
    Navigator.of(context).push<int>(MaterialPageRoute(builder: (_) => _CodeEditor(existing: existing, copy: copy, set: true)));

class _CodeEditor extends StatefulWidget {
  const _CodeEditor({this.existing, this.copy = false, this.set = false});

  /// Many codes at once instead of one.
  final bool set;
  final Map? existing;

  /// 40.0: a new code with the same prizes.
  final bool copy;
  bool get isNew => existing == null || copy;
  @override
  State<_CodeEditor> createState() => _CodeEditorState();
}

class _CodeEditorState extends State<_CodeEditor> {
  late final Map r = asMap(widget.existing?['reward']);
  late final code = TextEditingController(text: widget.isNew ? '' : '${widget.existing?['code'] ?? ''}');
  late final coinsC = TextEditingController(text: '${r['coins'] ?? ''}');
  late final xpC = TextEditingController(text: '${r['xp'] ?? ''}');
  late final luckC = TextEditingController(text: '${r['luck'] ?? ''}');
  late final pirateC = TextEditingController(text: '${r['pirate'] ?? ''}');
  late final rareC = TextEditingController(text: '${r['rare'] ?? ''}');
  late final keysC = TextEditingController(text: '${r['keys'] ?? ''}');
  late final ticketsC = TextEditingController(text: '${r['tickets'] ?? ''}');
  late final limitedC = TextEditingController(text: '${r['limited'] ?? ''}');
  late final freeC = TextEditingController(text: '${r['free'] ?? ''}');
  late final uses = TextEditingController(text: '${widget.existing?['max_uses'] ?? 1}');
  late final note = TextEditingController(text: '${widget.existing?['note'] ?? ''}');
  late final message = TextEditingController(text: '${r['message'] ?? ''}');
  late List<String> cards = [for (final x in asList(r['cards'])) '$x'];
  late List<String> pictures = [for (final x in asList(r['pictures'])) '$x'];
  late Set<String> badges = {for (final x in asList(r['badges'])) '$x'};
  DateTime? expires;
  late bool anyone = (widget.existing?['max_uses'] as num?)?.toInt() == 0;
  late final title = TextEditingController(text: widget.copy ? '' : '${widget.existing?['name'] ?? ''}');
  late final prefix = TextEditingController(text: '${widget.existing?['prefix'] ?? ''}');
  final count = TextEditingController(text: '50');
  late int each = (widget.existing?['each'] as num?)?.toInt() ?? 1;
  bool busy = false;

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

  Map<String, dynamic> get _reward => {
        if (_n(coinsC) > 0) 'coins': _n(coinsC),
        if (_n(xpC) > 0) 'xp': _n(xpC),
        if (_n(luckC) > 0) 'luck': _n(luckC),
        if (_n(pirateC) > 0) 'pirate': _n(pirateC),
        if (_n(rareC) > 0) 'rare': _n(rareC),
        if (_n(keysC) > 0) 'keys': _n(keysC),
        if (_n(ticketsC) > 0) 'tickets': _n(ticketsC),
        if (_n(freeC) > 0) 'free': _n(freeC),
        if (_n(limitedC) > 0) 'limited': _n(limitedC),
        if (cards.isNotEmpty) 'cards': cards,
        if (pictures.isNotEmpty) 'pictures': pictures,
        if (badges.isNotEmpty) 'badges': badges.toList(),
        if (message.text.trim().isNotEmpty) 'message': message.text.trim(),
      };

  Future<void> _save() async {
    if (busy) return;
    final reward = _reward;
    final k = code.text.trim().toUpperCase(), pre = prefix.text.trim().toUpperCase(), n = _n(count);
    if (widget.set) {
      if (title.text.trim().isEmpty) return toast(context, 'Give the set a name, so you know it later.');
      if (reward.isEmpty) return toast(context, 'Add a prize first.');
      if (widget.isNew && !RegExp(r'^[A-Z0-9]{0,8}$').hasMatch(pre)) return toast(context, 'The start of the codes is up to 8 letters or numbers.');
      if (widget.isNew && (n < 1 || n > 1000)) return toast(context, 'A set has 1 to 1,000 codes.');
    } else if (!RegExp(r'^[A-Z0-9-]{4,32}$').hasMatch(k)) {
      return toast(context, 'Codes are 4 to 32 letters, numbers or dashes.');
    }
    setState(() => busy = true);
    try {
      final ends = expires?.toUtc().toIso8601String() ?? '';
      if (widget.set) {
        final id = await _db.rpc('vw_admin_set_save', params: {
          'b': {
            if (!widget.isNew) 'id': widget.existing!['id'],
            if (widget.isNew) ...{'prefix': pre, 'n': n},
            'name': title.text.trim(),
            'reward': reward,
            'expires': ends,
            'each': each,
            'note': note.text.trim(),
            'off': widget.isNew ? false : widget.existing!['off'] == true,
          },
        });
        if (mounted) Navigator.pop(context, (id as num).toInt());
        return;
      }
      await _db.rpc('vw_admin_save_code', params: {
        'c': {'code': k, 'reward': reward, 'max_uses': anyone ? 0 : _n(uses).clamp(1, 1000000), 'expires': ends, 'note': note.text.trim()},
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        toast(context, _err(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.set ? (widget.isNew ? 'NEW CODE SET' : 'EDIT THE SET') : widget.isNew ? 'NEW GIFT CODE' : 'Edit ${widget.existing!['code']}'), actions: [
          Padding(padding: const EdgeInsets.only(right: 10), child: FilledButton(onPressed: busy ? null : _save, child: Text(widget.set && widget.isNew ? 'MAKE THEM' : 'SAVE'))),
        ]),
        body: ListenableBuilder(
          listenable: BadgeDefs.instance,
          builder: (context, _) => Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 860), child: ListView(padding: const EdgeInsets.all(16), children: [
            if (widget.set) ...[
              TextField(controller: title, maxLength: 60, decoration: const InputDecoration(labelText: 'Name of the set', hintText: 'New Year giveaway')),
              if (widget.isNew) ...[
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: TextField(controller: count, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'How many codes', helperText: 'Up to 1,000'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: prefix, maxLength: 8, textCapitalization: TextCapitalization.characters, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'They start with', hintText: 'Nothing', counterText: ''))),
                ]),
                const SizedBox(height: 7),
                Wrap(spacing: 7, runSpacing: 7, children: [for (final v in const [10, 25, 50, 100, 250, 500, 1000]) PremiumChip(label: Text(fmt(v)), selected: _n(count) == v, onSelected: (_) => setState(() => count.text = '$v'))]),
                const SizedBox(height: 9),
                Text('They look like ${prefix.text.trim().isEmpty ? '' : '${prefix.text.trim().toUpperCase()}-'}7KXM-Q2WP. Each one works once.', style: VText.b(13.5, color: VColors.muted)),
              ],
              const SizedBox(height: 16),
              Text('What each code gives', style: VText.d(19, weight: FontWeight.w900)),
              const SizedBox(height: 9),
            ] else
            TextField(
              controller: code,
              enabled: widget.isNew,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Code',
                suffixIcon: IconButton(
                  tooltip: 'Random code',
                  icon: const Icon(Icons.casino_outlined),
                  onPressed: !widget.isNew ? null : () => setState(() => code.text = 'VW-${DateTime.now().microsecondsSinceEpoch.toRadixString(36).toUpperCase().substring(4)}'),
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
            TextField(controller: limitedC, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Limited Tokens (one more Limited pack each)', prefixIcon: Padding(padding: const EdgeInsets.all(12), child: TokenIcon.of('limited', size: 20)))),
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
            Text('BADGES', style: VText.d(16, weight: FontWeight.w800)),
            const SizedBox(height: 4),
            if (BadgeDefs.instance.defs.isEmpty) const Muted('Make badges in the Badges tab to add them to codes.', size: 12),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final b in BadgeDefs.instance.defs.keys)
                PremiumChip(
                  label: Text(BadgeDefs.instance.nameOf(b)),
                  selected: badges.contains(b),
                  onSelected: (v) => setState(() => v ? badges.add(b) : badges.remove(b)),
                ),
            ]),
            const SizedBox(height: 12),
            if (widget.set) ...[
              Text('HOW MANY ONE PERSON CAN REDEEM', style: VText.d(16, weight: FontWeight.w800)),
              const SizedBox(height: 6),
              Wrap(spacing: 7, runSpacing: 7, children: [for (final v in const [1, 2, 3, 5, 10, 0]) PremiumChip(label: Text(v == 0 ? 'No limit' : '$v'), selected: each == v, onSelected: (_) => setState(() => each = v))]),
            ] else ...[
            Text('WHO CAN REDEEM IT', style: VText.d(16, weight: FontWeight.w800)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, children: [
              PremiumChip(label: const Text('Anyone (no limit)'), selected: anyone, onSelected: (_) => setState(() => anyone = true)),
              PremiumChip(label: const Text('A limited number of people'), selected: !anyone, onSelected: (_) => setState(() => anyone = false)),
            ]),
            if (!anyone) ...[
              const SizedBox(height: 6),
              TextField(controller: uses, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'How many people can redeem it')),
            ],
            const Padding(padding: EdgeInsets.only(top: 4), child: Muted('Each account can redeem a code once.', size: 12)),
            ],
            const SizedBox(height: 12),
            Text('HOW LONG IT WORKS', style: VText.d(16, weight: FontWeight.w800)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              PremiumChip(label: const Text('Forever'), selected: expires == null, onSelected: (_) => setState(() => expires = null)),
              for (final d in const [1, 7, 30])
                PremiumChip(label: Text('$d day${d == 1 ? '' : 's'}'), selected: false, onSelected: (_) => setState(() => expires = DateTime.now().add(Duration(days: d)))),
              OutlinedButton.icon(
                icon: const Icon(Icons.event, size: 18),
                label: Text(expires == null ? 'PICK AN END DATE' : 'Until ${expires!.toLocal().toString().substring(0, 16)}'),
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
            TextField(controller: note, maxLength: 120, decoration: const InputDecoration(labelText: 'Note (only admins see it)')),
          ]))),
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
                  for (final k in widget.kinds) Padding(padding: const EdgeInsets.only(right: 6), child: PremiumChip(label: Text(_kindLabel(k)), selected: kind == k, onSelected: (_) => setState(() => kind = k))),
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
                    Positioned.fill(child: CollectCard(item: it, menu: false, onTap: () => setState(() => on ? picked.remove(it.id) : picked.add(it.id)))),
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
              subtitle: const Text('Users, drops, cards, codes, badges, the market and app settings. Off: hidden on this device.', style: TextStyle(fontSize: 11, color: VColors.muted)),
            ),
            if (on) FilledButton.icon(onPressed: () => openAdmin(context), icon: const Icon(Icons.admin_panel_settings_outlined), label: const Text('OPEN ADMIN')),
          ]);
        },
      );
}


// ---------------------------------------------------------------- overview

class _OverviewTab extends StatefulWidget {
  const _OverviewTab({required this.go});
  final void Function(String tab, [String only]) go;
  @override
  State<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<_OverviewTab> {
  Map? stats;
  Map<String, dynamic>? drop;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<dynamic>([_db.rpc('vw_admin_stats'), _db.rpc('vw_admin_drop', params: {'d': CardBook.dayKey()})]);
      if (mounted) {
        setState(() {
          stats = asMap(r[0]);
          drop = asMap(r[1]);
          error = null;
        });
      }
      AppSettings.instance.load(force: true);
    } catch (e) {
      if (mounted) setState(() => error = _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = stats;
    Widget tile(String label, String key, IconData icon, Color c, {String tab = '', String only = ''}) => ProfileTile(label, ProfileTile.number(st == null ? '…' : fmt((st[key] as num?)?.toInt() ?? 0)), icon: icon, color: c, onTap: tab.isEmpty ? null : () => widget.go(tab, only));
    final sold = asMap(drop?['buyers']).values.fold<int>(0, (n, x) => n + asList(x).length);
    final picked = asMap(drop?['plan']).isNotEmpty;
    Widget act(IconData i, String t, VoidCallback f, {bool main = false}) => main ? FilledButton.icon(onPressed: f, icon: Icon(i, size: 19), label: Text(t)) : OutlinedButton.icon(onPressed: f, icon: Icon(i, size: 19), label: Text(t));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
        if (error != null) ...[Panel(accent: VColors.red, child: Row(children: [Expanded(child: Text(error!)), TextButton(onPressed: _load, child: const Text('TRY AGAIN'))])), const SizedBox(height: 12)],
        Wrap(spacing: 8, runSpacing: 8, children: [
          act(Icons.campaign_outlined, 'SEND A DROP', () => openDropEditor(context), main: true),
          act(Icons.redeem, 'GIFT CODES', () => widget.go('codes')),
          act(Icons.confirmation_number_outlined, 'MANY CODES AT ONCE', () => widget.go('sets')),
          act(Icons.chat_bubble_outline, 'MESSAGE ON TOP OF THE APP', () => widget.go('app')),
          act(Icons.local_fire_department_outlined, 'EDIT TODAY\'S DROP', () => widget.go('shop')),
        ]),
        if (st != null) ...[
          const SizedBox(height: 16),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('New users in 30 days', style: VText.d(19, weight: FontWeight.w900))),
                Builder(builder: (_) {
                  final now = (st['new7'] as num?)?.toInt() ?? 0, was = (st['new7b'] as num?)?.toInt() ?? 0;
                  return Text(now == was ? 'Same as the week before' : now > was ? '${now - was} more than the week before' : '${was - now} fewer than the week before', style: VText.b(13, weight: FontWeight.w700, color: now >= was ? VColors.green : VColors.amber));
                }),
              ]),
              const SizedBox(height: 12),
              DayBars([for (final x in asList(st['joins'])) (x as num?)?.toInt() ?? 0], what: 'joined'),
            ]),
          ),
        ],
        const SizedBox(height: 18),
        const DeckTitle('PEOPLE', icon: Icons.people_outline, color: VColors.red),
        TileGrid([
          tile('Users', 'users', Icons.people_outline, VColors.red, tab: 'users'),
          tile('New this week', 'new7', Icons.person_add_alt, VColors.green, tab: 'users', only: 'new'),
          tile('Signed in this week', 'active7', Icons.login, const VColor(0xFF4FB8E8), tab: 'users'),
          tile('Used it today', 'saved1', Icons.today_outlined, VColors.green, tab: 'activity'),
          tile('Riot accounts', 'riot', Icons.sports_esports_outlined, VColors.red, tab: 'users', only: 'riot'),
          tile('Admins', 'admins', Icons.admin_panel_settings_outlined, VColors.gold, tab: 'users', only: 'admins'),
        ], phone: 2, tablet: 3, wide: 6),
        const SizedBox(height: 20),
        const DeckTitle('REWARDS', icon: Icons.card_giftcard, color: VColors.violet),
        TileGrid([
          tile('Gift codes', 'codes', Icons.redeem, VColors.violet, tab: 'codes'),
          tile('Code sets', 'sets', Icons.confirmation_number_outlined, VColors.violet, tab: 'sets'),
          tile('Codes in sets', 'setcodes', Icons.confirmation_number_outlined, VColors.violet, tab: 'sets'),
          tile('Codes redeemed', 'redeems', Icons.card_giftcard, VColors.violet, tab: 'activity'),
          tile('Badges', 'badges', Icons.military_tech_outlined, VColors.gold, tab: 'badges'),
          tile('Badges given', 'given', Icons.workspace_premium_outlined, VColors.gold, tab: 'badges'),
        ], phone: 2, tablet: 3, wide: 6),
        const SizedBox(height: 20),
        const DeckTitle('CARDS', icon: Icons.style_outlined, color: VColors.amber),
        TileGrid([
          ProfileTile('Sold from today\'s drop', ProfileTile.number(drop == null ? '…' : fmt(sold)), icon: Icons.local_fire_department_outlined, color: VColors.amber, onTap: () => widget.go('shop')),
          ProfileTile('Today\'s drop', ProfileTile.number(drop == null ? '…' : picked ? 'Edited' : 'Usual', size: 19), icon: Icons.edit_calendar_outlined, color: VColors.amber, onTap: () => widget.go('shop')),
          tile('Market listings', 'listings', Icons.storefront, const VColor(0xFF4FB8E8), tab: 'market'),
          tile('Trades', 'trades', Icons.swap_horiz, const VColor(0xFF4FB8E8)),
          tile('Share links', 'shares', Icons.link, VColors.green),
        ], phone: 2, tablet: 3, wide: 5),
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

  /// 42.0: a line on top of the app for everyone: {id, text, color, link,
  /// until}. Null when there is none or it's over.
  Map<String, dynamic>? get banner {
    try {
      final m = asMap(jsonDecode(values['banner'] ?? '{}')), until = DateTime.tryParse('${m['until'] ?? ''}');
      return '${m['text'] ?? ''}'.trim().isEmpty || (until != null && until.isBefore(DateTime.now())) ? null : m;
    } catch (_) {
      return null;
    }
  }

  /// 40.0: a WishCoin event: everything you earn, times this, until then.
  void _event() {
    double x = 1;
    DateTime? until;
    try {
      final m = asMap(jsonDecode(values['event'] ?? '{}'));
      x = (m['x'] as num?)?.toDouble() ?? 1;
      until = DateTime.tryParse('${m['until'] ?? ''}');
    } catch (_) {}
    MiniStats.setEvent(x, until);
  }

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    _loaded = true;
    try {
      final r = asMap(await _db.rpc('vw_settings'));
      values = {for (final e in r.entries) '${e.key}': '${e.value ?? ''}'};
      _event();
      // 43.0: cards admins banned, cropped or made: asked only after a change.
      CardRules.instance.load(values['content'] ?? '');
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
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
        ListenableBuilder(listenable: AppSettings.instance, builder: (context, _) => _BannerPanel(key: ValueKey(AppSettings.instance.values['banner']), save: (v) => _save('banner', v))),
        const SizedBox(height: 12),
        ListenableBuilder(listenable: AppSettings.instance, builder: (context, _) => _EventPanel(save: (v) => _save('event', v))),
        const SizedBox(height: 12),
        Panel(
          accent: const VColor(0xFF5865F2),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.discord, color: VColor(0xFF5865F2)),
              const SizedBox(width: 8),
              Text('DISCORD SERVER', style: VText.d(18, weight: FontWeight.w900)),
            ]),
            const SizedBox(height: 4),
            const Muted('Shows in Settings, About, for everyone. Leave it empty to hide the button.', size: 13),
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

/// Double WishCoins for a weekend, and so on.
class _EventPanel extends StatefulWidget {
  const _EventPanel({required this.save});
  final Future<void> Function(String value) save;
  @override
  State<_EventPanel> createState() => _EventPanelState();
}

class _EventPanelState extends State<_EventPanel> {
  double x = 2;
  int days = 1;

  @override
  Widget build(BuildContext context) {
    final on = MiniStats.eventNow > 1, until = MiniStats.eventUntil?.toLocal();
    return Panel(
      accent: VColors.gold,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const WishCoin(size: 24),
          const SizedBox(width: 9),
          Expanded(child: Text('WISHCOIN EVENT', style: VText.d(19, weight: FontWeight.w900))),
          if (on) const Badge2('ON NOW', VColors.gold, small: true),
        ]),
        const SizedBox(height: 5),
        Text(
          on
              ? 'Every player earns ${eventText(MiniStats.eventNow)} the WishCoins and XP until ${until!.day}/${until.month} at ${until.hour}:${until.minute.toString().padLeft(2, '0')}.'
              : 'Every player earns more WishCoins and XP from games, matches and check-ins. Selling and gifts stay the same. Apps notice it the next time they open.',
          style: VText.b(13.5, color: on ? VColors.text : VColors.muted),
        ),
        const SizedBox(height: 12),
        if (on)
          OutlinedButton.icon(
            onPressed: () async {
              if (await confirm(context, title: 'END THE EVENT?', message: 'Everyone earns the usual amounts again.', ok: 'END IT')) widget.save('');
            },
            icon: const Icon(Icons.stop_circle_outlined, size: 19),
            label: const Text('END IT NOW'),
          )
        else ...[
          Wrap(spacing: 7, runSpacing: 7, children: [for (final v in const [1.5, 2.0, 3.0, 5.0]) PremiumChip(showCheckmark: false, label: Text('${eventText(v)} coins and XP'), selected: x == v, onSelected: (_) => setState(() => x = v))]),
          const SizedBox(height: 8),
          Wrap(spacing: 7, runSpacing: 7, children: [for (final d in const [1, 2, 3, 7]) PremiumChip(showCheckmark: false, label: Text('$d day${d == 1 ? '' : 's'}'), selected: days == d, onSelected: (_) => setState(() => days = d))]),
          const SizedBox(height: 11),
          FilledButton.icon(
            onPressed: () async {
              final end = DateTime.now().add(Duration(days: days));
              if (!await confirm(context, title: 'START THE EVENT?', message: 'Every player earns ${eventText(x)} the WishCoins and XP for $days day${days == 1 ? '' : 's'}.', ok: 'START')) return;
              widget.save(jsonEncode({'x': x, 'until': end.toUtc().toIso8601String()}));
            },
            icon: const Icon(Icons.play_arrow, size: 20),
            label: const Text('START IT'),
          ),
        ],
      ]),
    );
  }
}

/// At the top of Minigames while an event is on.
class EventBanner extends StatelessWidget {
  const EventBanner({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: AppSettings.instance, builder: (context, _) => _banner());

  Widget _banner() {
    final x = MiniStats.eventNow, t = MiniStats.eventUntil?.toLocal();
    if (x <= 1 || t == null) return const SizedBox.shrink();
    final left = t.difference(DateTime.now());
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      decoration: ShapeDecoration(
        shape: cutShape(cut: 11, side: const BorderSide(color: VColors.gold)),
        gradient: LinearGradient(colors: [VColors.gold.withValues(alpha: 0.3), VColors.panel]),
      ),
      child: Row(children: [
        const WishCoin(size: 30),
        const SizedBox(width: 13),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${eventText(x).toUpperCase()} WishCoins and XP', style: VText.d(20, weight: FontWeight.w900)),
            Text('For everything you earn, ${left.inDays > 0 ? '${left.inDays} day${left.inDays == 1 ? '' : 's'} left' : left.inHours > 0 ? '${left.inHours} h left' : '${left.inMinutes + 1} min left'}', style: VText.b(13.5, color: VColors.muted)),
          ]),
        ),
      ]),
    );
  }
}

const kBannerColors = {'red': VColors.red, 'gold': VColors.gold, 'green': VColors.green, 'violet': VColors.violet, 'blue': VColor(0xFF4FB8E8)};

/// 42.0: write the line on top of the app.
class _BannerPanel extends StatefulWidget {
  const _BannerPanel({super.key, required this.save});
  final Future<void> Function(String value) save;
  @override
  State<_BannerPanel> createState() => _BannerPanelState();
}

class _BannerPanelState extends State<_BannerPanel> {
  late final Map<String, dynamic> now = AppSettings.instance.banner ?? const {};
  late final text = TextEditingController(text: '${now['text'] ?? ''}'), link = TextEditingController(text: '${now['link'] ?? ''}');
  late String color = '${now['color'] ?? 'red'}';
  int days = 3;

  @override
  void dispose() {
    text.dispose();
    link.dispose();
    super.dispose();
  }

  Map<String, dynamic> get _m => {
        'id': DateTime.now().millisecondsSinceEpoch.toRadixString(36),
        'text': text.text.trim(),
        'color': color,
        if (link.text.trim().isNotEmpty) 'link': link.text.trim(),
        if (days > 0) 'until': DateTime.now().add(Duration(days: days)).toUtc().toIso8601String(),
      };

  @override
  Widget build(BuildContext context) {
    final on = now.isNotEmpty, until = DateTime.tryParse('${now['until'] ?? ''}')?.toLocal();
    return Panel(
      accent: kBannerColors[color] ?? VColors.red,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.chat_bubble_outline, color: kBannerColors[color]),
          const SizedBox(width: 9),
          Expanded(child: Text('MESSAGE ON TOP OF THE APP', style: VText.d(19, weight: FontWeight.w900))),
          if (on) Badge2('ON NOW', kBannerColors[color] ?? VColors.red, small: true),
        ]),
        const SizedBox(height: 5),
        Text(on ? 'Everyone sees it${until == null ? '' : ' until ${until.day}/${until.month} at ${until.hour}:${until.minute.toString().padLeft(2, '0')}'}, until they close it.' : 'One line everyone sees the next time they open VALOWISH: maintenance, news, a giveaway. They can close it.', style: VText.b(13.5, color: VColors.muted)),
        const SizedBox(height: 11),
        TextField(controller: text, maxLength: 160, minLines: 1, maxLines: 3, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Message')),
        TextField(controller: link, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Link it opens (optional)', hintText: 'https://…')),
        const SizedBox(height: 11),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final e in kBannerColors.entries)
            InkWell(onTap: () => setState(() => color = e.key), child: Container(width: 40, height: 34, decoration: ShapeDecoration(color: e.value, shape: cutShape(cut: 7, side: BorderSide(color: color == e.key ? VColors.text : Colors.transparent, width: 2))))),
          const SizedBox(width: 8),
          for (final d in const [1, 3, 7, 0]) PremiumChip(label: Text(d == 0 ? 'Until I stop it' : '$d day${d == 1 ? '' : 's'}'), selected: days == d, onSelected: (_) => setState(() => days = d)),
        ]),
        if (text.text.trim().isNotEmpty) ...[const SizedBox(height: 13), AppBannerLine(_m, onClose: () {})],
        const SizedBox(height: 13),
        Row(children: [
          if (on) Expanded(child: OutlinedButton(onPressed: () => widget.save(''), child: const Text('TAKE IT OFF'))),
          if (on) const SizedBox(width: 9),
          Expanded(
            child: FilledButton(
              onPressed: text.text.trim().isEmpty
                  ? null
                  : () async {
                      final l = link.text.trim();
                      if (l.isNotEmpty && Uri.tryParse(l)?.scheme != 'https') return toast(context, 'The link starts with https://');
                      if (await confirm(context, title: 'SHOW IT TO EVERYONE?', message: text.text.trim(), ok: 'SHOW IT')) widget.save(jsonEncode(_m));
                    },
              child: Text(on ? 'CHANGE IT' : 'SHOW IT'),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// The line itself.
class AppBannerLine extends StatelessWidget {
  const AppBannerLine(this.m, {super.key, required this.onClose});
  final Map m;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) {
    final c = kBannerColors['${m['color']}'] ?? VColors.red, link = '${m['link'] ?? ''}';
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 9, side: BorderSide(color: c)),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: LinearGradient(colors: [c.withValues(alpha: 0.42), VColors.panel])),
        child: InkWell(
          onTap: link.isEmpty ? null : () => launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 5, 4, 5),
            child: Row(children: [
              Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text('${m['text']}', style: VText.b(14, weight: FontWeight.w700)))),
              if (link.isNotEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.open_in_new, size: 18)),
              IconButton(tooltip: 'Close', visualDensity: VisualDensity.compact, onPressed: onClose, icon: const Icon(Icons.close, size: 19)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// On top of every page, until it's closed or over.
class AppBanner extends StatelessWidget {
  const AppBanner({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([AppSettings.instance, StorePrefs.instance]),
        builder: (context, _) {
          final m = AppSettings.instance.banner;
          if (m == null || StorePrefs.instance.get<String>('banner.closed') == '${m['id']}') return const SizedBox.shrink();
          return Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 6), child: AppBannerLine(m, onClose: () => StorePrefs.instance.put('banner.closed', '${m['id']}')));
        },
      );
}
