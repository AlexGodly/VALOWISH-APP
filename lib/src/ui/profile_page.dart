// VALOWISH 36.0: one profile for each person: Overview, VALORANT (every Riot
// account they show, with its stores, loadout, collection, skin lines, lists,
// rank and matches) and Cards. The same page for everyone, for you (with
// nothing left out) and for the one link you share.
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/json_util.dart';
import '../data/minigames.dart' show MiniStats;
import '../data/people.dart';
import '../data/perf.dart';
import '../data/prices.dart';
import '../data/share_profile.dart';
import '../data/tcg_book.dart';
import '../data/vw_friends.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckTitle;
import 'card_market.dart' show marketReady, openGift, openTradeOffer;
import 'card_shop.dart' show CoinAmount, CollectCard, ensureCardData, openCardViewer, pagePad;
import 'collectors.dart';
import 'cosmetics.dart' show itemColor;
import 'icons.dart';
import 'multiplayer_screen.dart' show inviteToParty;
import 'net_image.dart';
import 'notices_screen.dart' show agoText;
import 'person.dart' show bgOf;
import 'profile_picture.dart';
import 'profiles.dart' show valowishName;
import 'share_profile_screen.dart';
import 'shared_profile_view.dart';
import 'skin_page.dart' show openSkin;
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';

/// Opens a profile by username, or by a link's code.
Future<void> openProfile(BuildContext context, String link, {String tab = '', String focus = ''}) {
  final l = link.trim().replaceFirst('@', '');
  if (l.isEmpty) return Future.value();
  return Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'Profile'), builder: (_) => ProfilePage(link: l, tab: tab, focus: focus)));
}

/// Loaded a moment ago: opening it again shows at once and asks nothing.
final Map<String, (Map, DateTime)> _recent = {};

/// Pull to refresh on the VALOWISH tab.
final ValueNotifier<int> profileReload = ValueNotifier(0);

Future<Map?> loadProfile(String link, {bool own = false}) async {
  final r = await Supabase.instance.client.rpc('vw_profile', params: {'link': link, 'own': own});
  if (r is! Map) return null;
  if (_recent.length > 12) _recent.remove(_recent.keys.first);
  _recent['$own $link'] = (r, DateTime.now());
  return r;
}

const _tabs = [('overview', 'Overview', Icons.dashboard_outlined), ('valorant', 'VALORANT', Icons.gps_fixed), ('cards', 'Cards', Icons.style_outlined)];

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.link, this.tab = '', this.focus = '', this.embedded = false, this.preview = false});
  final String link, tab, focus;

  /// Inside the VALOWISH tab: without its own top bar.
  final bool embedded;

  /// Your own profile the way everyone else sees it.
  final bool preview;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  Map? data;
  bool loaded = false, failed = false;
  late String tab = widget.tab.isEmpty ? 'overview' : widget.tab;

  bool _isMe(AppScope s) => !widget.preview && s.cloud.user != null && s.cloud.username.isNotEmpty && s.cloud.username.toLowerCase() == widget.link.toLowerCase();

  @override
  void initState() {
    super.initState();
    VwFriends.instance.load();
    profileReload.addListener(_load);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final had = _recent['${_isMe(AppScope.of(context))} ${widget.link}'];
      if (had == null) {
        _load();
      } else {
        setState(() => _show(had.$1));
        if (DateTime.now().difference(had.$2) > const Duration(minutes: 2)) _load();
      }
    });
  }

  @override
  void dispose() {
    profileReload.removeListener(_load);
    super.dispose();
  }

  void _show(Map? r) {
    if (r?['username'] != null) People.instance.learn('${r!['username']}', name: '${r['name'] ?? ''}', pfp: '${r['pfp'] ?? ''}');
    data = r;
    loaded = true;
    failed = false;
    if (tab == 'overview' && widget.tab.isEmpty && (r?['focus'] != null || r?['riotOnly'] == true)) tab = 'valorant';
  }

  @override
  void didUpdateWidget(ProfilePage old) {
    super.didUpdateWidget(old);
    if (old.link != widget.link) _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final me = _isMe(AppScope.of(context));
    try {
      final r = await loadProfile(widget.link, own: me);
      if (!mounted) return;
      setState(() => _show(r));
    } catch (_) {
      if (mounted) {
        setState(() {
          loaded = true;
          failed = data == null;
        });
      }
    }
  }

  /// Only real accounts; your own lists count for someone without one.
  Map _accounts(Map d) {
    final a = asMap(asMap(d['share'])['accounts']);
    final riot = {for (final e in a.entries) if (e.key.isNotEmpty) e.key: e.value};
    return riot.isNotEmpty ? riot : a;
  }

  String _name(AppScope s, Map d) {
    if (_isMe(s)) return valowishName(s);
    final n = '${d['name'] ?? ''}';
    if (n.isNotEmpty) return n;
    if (d['username'] != null) return '${d['username']}';
    final a = _accounts(d);
    return a.isEmpty ? 'VALOWISH player' : '${asMap(a.values.first)['riotId'] ?? 'VALOWISH player'}'.split('#').first;
  }

  @override
  Widget build(BuildContext context) {
    final body = Live(builder: (context, s) {
      final d = data;
      if (!loaded) return const Center(child: CircularProgressIndicator());
      if (d == null && !failed && _isMe(s)) {
        return _Message(
          icon: Icons.cloud_sync_outlined,
          title: 'Not saved yet',
          text: 'Your profile shows here once your data is saved to your account.',
          action: 'SAVE IT NOW',
          onTap: () async {
            await s.cloud.syncNow();
            await _load();
          },
        );
      }
      if (d == null) {
        return _Message(
          icon: failed ? Icons.cloud_off_outlined : Icons.person_off_outlined,
          title: failed ? 'Couldn\'t load this profile' : 'No profile here',
          text: failed ? 'Check your connection and try again.' : 'The link was replaced, or nobody uses this username.',
          action: failed ? 'TRY AGAIN' : null,
          onTap: _load,
        );
      }
      if (d['private'] == true) return ListView(padding: pagePad(context, top: 12, bottom: widget.embedded ? 180 : 80), children: [_hero(s, d), const SizedBox(height: 14), _actions(s, d), const _Message(icon: Icons.lock_outline, title: 'This profile is private', text: 'Only its owner can see what\'s on it.')]);
      ensureCardData(s);
      return ListenableBuilder(
        listenable: Listenable.merge([s.catalog, TcgBook.instance, VwFriends.instance]),
        builder: (context, _) {
          final cards = d['cards'] is Map && minigamesOn() ? asMap(d['cards']) : null;
          final head = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_hero(s, d), const SizedBox(height: 12), _actions(s, d), const SizedBox(height: 12), _bar(), const SizedBox(height: 14)]);
          if (tab == 'cards' && cards != null) {
            return CollectorProfile(username: '${d['username'] ?? ''}', name: _name(s, d), data: cards, header: head, isMe: _isMe(s), onReload: _load);
          }
          return ListView(padding: pagePad(context, top: 12, bottom: widget.embedded ? 180 : 80), children: [
            head,
            ...switch (tab) {
              'valorant' => _valorant(s, d),
              'cards' => [_Message(icon: Icons.style_outlined, title: minigamesOn() ? 'No cards to show' : 'Minigames are off', text: minigamesOn() ? (_isMe(s) ? 'Open a pack in Minigames and your cards show here.' : 'They keep their cards hidden, or haven\'t started collecting.') : 'Turn Minigames on in Settings to see card collections.')],
              _ => _overview(s, d, cards),
            },
          ]);
        },
      );
    });
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.preview ? 'WHAT OTHERS SEE' : 'PROFILE'),
        actions: [
          if (data?['username'] != null) IconButton(tooltip: 'Copy the link', icon: const Icon(Icons.link), onPressed: () => _share(copy: true)),
        ],
      ),
      body: body,
    );
  }

  // ---------------------------------------------------------------- top

  Widget _hero(AppScope s, Map d) {
    final me = _isMe(s);
    final narrow = MediaQuery.sizeOf(context).width < 560;
    final cards = asMap(d['cards']);
    final u = '${d['username'] ?? ''}', name = _name(s, d);
    final lvl = cards['xp'] is num ? MiniStats.levelFor((cards['xp'] as num).toInt()) : 0;
    final bg = me ? myBackground(s) : '${d['bg'] ?? ''}';
    return Container(
      height: narrow ? 236 : 300,
      decoration: ShapeDecoration(
        shape: cutShape(cut: 18, side: BorderSide(color: VColors.red.withValues(alpha: 0.65), width: 1.4)),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A1016), Color(0xFF10161D), Color(0xFF160E12)]),
        shadows: [if (!liteEffects) BoxShadow(color: VColors.red.withValues(alpha: 0.14), blurRadius: 30)],
      ),
      clipBehavior: Clip.antiAlias,
      // The words sit on a picture, so this header stays dark on every theme.
      child: Stack(fit: StackFit.expand, children: [
        bgOf(context, bg),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x26000000), Color(0x33000000), Color(0xEB0A0D12)], stops: [0, 0.42, 1]))),
        Positioned(
          left: 18,
          right: 18,
          bottom: 16,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Stack(clipBehavior: Clip.none, children: [
              collectorPic(s, me ? myPicture(s) : '${d['pfp'] ?? ''}', size: narrow ? 80 : 108, border: VColors.red),
              if (me)
                Positioned(
                  right: -8,
                  bottom: -8,
                  child: Material(
                    color: VColors.red,
                    shape: const CircleBorder(),
                    child: InkWell(customBorder: const CircleBorder(), onTap: () => showEditProfile(context), child: const Padding(padding: EdgeInsets.all(7), child: Icon(Icons.edit, size: 15, color: Colors.white))),
                  ),
                ),
            ]),
            const SizedBox(width: 16),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(narrow ? 30 : 44, weight: FontWeight.w900, color: Colors.white).copyWith(shadows: const [Shadow(color: Color(0xDD000000), blurRadius: 10)]))),
                  if (lvl > 0) ...[
                    const SizedBox(width: 10),
                    Tooltip(
                      message: 'Minigames level',
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: ShapeDecoration(shape: cutShape(cut: 5), gradient: const LinearGradient(colors: [Color(0xFFE6C599), Color(0xFF9C6B12)])),
                        child: Text('LV $lvl', style: VText.b(12, weight: FontWeight.w900, color: Colors.black)),
                      ),
                    ),
                  ],
                ]),
                if (u.isNotEmpty && u != name) Text('@$u', style: VText.b(13, weight: FontWeight.w600, color: Colors.white70)),
                if (asList(d['badges']).isNotEmpty || d['joined'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: VwBadgeRow(data: d, compact: true, onDark: true)),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _actions(AppScope s, Map d) {
    final u = '${d['username'] ?? ''}'.toLowerCase();
    if (_isMe(s)) {
      final off = shareAll(s.data) && shareOf(s.data)['on'] == false;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(onPressed: () => showEditProfile(context), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('EDIT PROFILE')),
        OutlinedButton.icon(
          onPressed: () async {
            await openWhatPeopleSee(context);
            _load();
          },
          icon: Icon(off ? Icons.lock_outline : Icons.visibility_outlined, size: 18),
          label: Text(off ? 'PRIVATE' : 'WHAT PEOPLE SEE'),
        ),
        OutlinedButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfilePage(link: widget.link, preview: true))), icon: const Icon(Icons.preview_outlined, size: 18), label: const Text('PREVIEW')),
        OutlinedButton.icon(onPressed: _share, icon: const Icon(Icons.ios_share, size: 18), label: const Text('SHARE')),
      ]);
    }
    if (u.isEmpty || widget.preview || u == s.cloud.username.toLowerCase()) return const SizedBox.shrink();
    final cards = asMap(d['cards']);
    final pfp = '${d['pfp'] ?? ''}';
    final have = {for (final e in asMap(cards['cards']).entries) e.key: (e.value as num?)?.toInt() ?? 0}..removeWhere((k, v) => v <= 0);
    final games = minigamesOn() && marketReady(s) && d['cards'] is Map;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      FriendButton(u),
      if (games) FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: VColors.gold, foregroundColor: Colors.black), onPressed: () => openTradeOffer(context, u, have, pfp: pfp), icon: const Icon(Icons.swap_horiz, size: 18), label: const Text('OFFER A TRADE')),
      if (games) OutlinedButton.icon(onPressed: () => openGift(context, u, pfp: pfp), icon: const Icon(Icons.card_giftcard, size: 18), label: const Text('SEND A GIFT')),
      if (minigamesOn() && s.cloud.user != null) OutlinedButton.icon(onPressed: () => inviteToParty(context, u), icon: const Icon(Icons.groups, size: 18), label: const Text('INVITE TO PARTY')),
      OutlinedButton.icon(onPressed: _share, icon: const Icon(Icons.ios_share, size: 18), label: const Text('SHARE')),
    ]);
  }

  void _share({bool copy = false}) {
    final s = AppScope.of(context);
    final base = _isMe(s) ? shareLink(s) : shareUrl('${data?['username'] ?? widget.link}');
    shareProfileLink(context, tab == 'overview' ? base : '$base?tab=$tab', name: _name(s, data ?? const {}), copy: copy, me: _isMe(s));
  }

  Widget _bar() => Container(
        padding: const EdgeInsets.all(4),
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 11, side: const BorderSide(color: VColors.line))),
        child: Row(children: [
          for (final t in _tabs)
            Expanded(
              child: Material(
                color: Colors.transparent,
                shape: cutShape(cut: 9),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => setState(() => tab = t.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
                    decoration: ShapeDecoration(color: tab == t.$1 ? VColors.red : Colors.transparent, shape: cutShape(cut: 9)),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(t.$3, size: 18, color: tab == t.$1 ? Colors.white : VColors.muted),
                        const SizedBox(width: 7),
                        Text(t.$2, style: VText.d(17, weight: FontWeight.w900, color: tab == t.$1 ? Colors.white : VColors.muted)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );

  // ---------------------------------------------------------------- VALORANT

  List<Widget> _valorant(AppScope s, Map d) {
    final acc = _accounts(d), me = _isMe(s);
    final any = acc.values.any((a) => asMap(a).entries.any((e) => e.key != 'value' && e.key != 'riotId' && (e.value is Map ? (e.value as Map).isNotEmpty : e.value is List ? (e.value as List).isNotEmpty : e.value != null)));
    if (acc.isEmpty || !any && acc.keys.every((k) => k.isEmpty)) {
      return [
        _Message(
          icon: Icons.gps_fixed,
          title: me ? 'No Riot account yet' : 'No VALORANT to show',
          text: me ? 'Add your Riot account and its store, loadout, collection and rank show here.' : 'They don\'t have a Riot account on VALOWISH, or keep it hidden.',
        ),
      ];
    }
    final share = {...asMap(d['share']), 'accounts': acc, 'name': _name(s, d), if (d['username'] != null) 'username': d['username']};
    final at = DateTime.tryParse('${d['updated_at'] ?? ''}');
    return [
      if (at != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Muted('${me ? 'Saved' : 'Updated'} ${agoText(at)}. Stores and ranks change when ${me ? 'you open' : 'they open'} VALOWISH.', size: 12)),
      SharedProfileView(key: ValueKey('v${widget.link}$_focus'), data: share, focus: _focus.isNotEmpty ? _focus : widget.focus.isNotEmpty ? widget.focus : d['focus'] == null ? null : '${d['focus']}', inProfile: true),
    ];
  }

  // ---------------------------------------------------------------- overview

  Widget _tile(String label, Widget value, IconData icon, Color c, {VoidCallback? onTap}) => Material(
        color: Colors.transparent,
        shape: cutShape(cut: 9, side: BorderSide(color: c.withValues(alpha: 0.4))),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.2), VColors.panel])),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
              child: Row(children: [
                Icon(icon, size: 22, color: c),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700, color: VColors.muted)), FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: value)])),
              ]),
            ),
          ),
        ),
      );

  Widget _strip(double h, double w, List<Widget> l) => SizedBox(
        height: h,
        child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: l.length, separatorBuilder: (_, __) => const SizedBox(width: 9), itemBuilder: (_, i) => SizedBox(width: w, child: l[i])),
      );

  Widget _skin(AppScope s, String id, {String? price}) {
    final it = s.catalog.item(id);
    final c = itemColor(it);
    final p = PriceBook.instance.price(id);
    final line = price ?? (p == null ? it.weapon : '${fmt(p.round())} VP');
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 11, side: BorderSide(color: c.withValues(alpha: 0.6))),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.28), VColors.panel2])),
        child: InkWell(
          onTap: it.known ? () => openSkin(context, id) : null,
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Center(child: it.icon.isEmpty ? const SizedBox() : webImage(it.icon, fit: BoxFit.contain))),
              const SizedBox(height: 6),
              Text(it.known ? it.name : 'Loading…', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
              Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700, color: VColors.gold)),
            ]),
          ),
        ),
      ),
    );
  }

  /// One Riot account at a glance.
  Widget _account(AppScope s, String id, Map a) {
    final g = asMap(a['gear']), r = asMap(asMap(a['stats'])['rank']);
    final card = s.catalog.item('playercards:${'${g['card'] ?? ''}'.toLowerCase()}');
    final rid = '${a['riotId'] ?? 'Riot account'}', i = rid.lastIndexOf('#');
    Widget rank(String label, String icon, String name) => Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 42, height: 42, child: icon.isEmpty ? const Icon(Icons.help_outline, color: Colors.white38) : webImage(icon)),
          const SizedBox(height: 2),
          Text(label, style: VText.b(11, color: Colors.white60)),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w800, color: Colors.white)),
        ]);
    return Material(
      color: const Color(0xFF10161D),
      shape: cutShape(cut: 13, side: const BorderSide(color: VColors.lineHi)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() {
          _focus = id;
          tab = 'valorant';
        }),
        child: SizedBox(
          height: 108,
          child: Stack(fit: StackFit.expand, children: [
            if (card.known && card.hero.isNotEmpty) webImage(card.hero, fit: BoxFit.cover),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xEB0A0F15), Color(0x990A0F15), Color(0xCC0A0F15)]))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(children: [
                Container(width: 62, height: 62, decoration: BoxDecoration(border: Border.all(color: VColors.red, width: 2)), child: card.known && card.small.isNotEmpty ? webImage(card.small, fit: BoxFit.cover) : const Center(child: VIcon(VGlyph.riot, size: 26, color: VColors.red))),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i < 0 ? rid : rid.substring(0, i), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(22, weight: FontWeight.w900, color: Colors.white)),
                    Text([if (i >= 0) rid.substring(i), if (g['level'] != null) 'Level ${g['level']}', if (a['region'] != null) '${a['region']}'.toUpperCase()].join('  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: Colors.white70)),
                  ]),
                ),
                if (r.isNotEmpty) ...[
                  rank('Now', '${r['icon'] ?? ''}', '${r['name'] ?? 'Unranked'}'),
                  const SizedBox(width: 14),
                  rank('Peak', '${r['peakIcon'] ?? ''}', '${r['peakName'] ?? 'None'}'),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  String _focus = '';

  List<Widget> _overview(AppScope s, Map d, Map? cards) {
    for (final k in const ['skins', 'playercards', 'sprays', 'buddies']) {
      s.catalog.ensure(k);
    }
    final acc = _accounts(d);
    final order = [for (final x in asList(asMap(d['share'])['order'])) '$x'].where(acc.containsKey).toList();
    final ids = [...order, ...acc.keys.where((k) => !order.contains(k))];
    final owned = <String>{}, favs = <String>{};
    var showValue = false;
    Map? today;
    for (final k in ids) {
      final a = asMap(acc[k]);
      owned.addAll([for (final x in asList(a['owned'])) '$x'].where((x) => !x.contains(':') && !s.catalog.item(x).isDefault));
      favs.addAll([for (final x in asList(a['favorites'])) '$x'].where((x) => !x.contains(':')));
      if (a['value'] == true) showValue = true;
      final st = asMap(a['store']);
      final ends = DateTime.tryParse('${st['dailyEnds'] ?? ''}');
      if (today == null && asList(st['daily']).isNotEmpty && ends != null && ends.isAfter(DateTime.now())) today = {'who': a['riotId'], 'l': st['daily']};
    }
    double price(String x) => PriceBook.instance.price(x)?.toDouble() ?? 0;
    final worth = owned.fold<double>(0, (a, x) => a + price(x));
    final best = owned.toList()..sort((a, b) => price(b).compareTo(price(a)));
    final have = {for (final e in asMap(cards?['cards']).entries) e.key: (e.value as num?)?.toInt() ?? 0}..removeWhere((k, v) => v <= 0);
    final top = [
      for (final id in have.keys)
        if (!id.startsWith('tcg:') || TcgBook.instance.loaded(tcgGameOf(id))) (id, cardPrice(s.data, cardItem(s.catalog, id))),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    var cardsWorth = 0;
    for (final x in top) {
      cardsWorth += x.$2 * have[x.$1]!;
    }
    final big = VText.d(23, weight: FontWeight.w900);
    void to(String t) => setState(() => tab = t);
    final tiles = <Widget>[
      if (owned.isNotEmpty) _tile('Skins', Text(fmt(owned.length), style: big), Icons.gps_fixed, VColors.red, onTap: () => to('valorant')),
      if (owned.isNotEmpty && showValue && worth > 0) _tile('Skin collection', Text('${fmt(worth.round())} VP', style: big), Icons.diamond_outlined, const VColor(0xFF4FB8E8), onTap: () => to('valorant')),
      if (have.isNotEmpty) _tile('Cards', Text(fmt(have.length), style: big), Icons.style, VColors.violet, onTap: () => to('cards')),
      if (cardsWorth > 0) _tile('Cards worth', CoinAmount(cardsWorth, size: 19), Icons.savings_outlined, VColors.green, onTap: () => to('cards')),
      if (cards?['coins'] is num) _tile('WishCoins', CoinAmount((cards!['coins'] as num).toInt(), size: 19), Icons.toll, VColors.gold, onTap: () => to('cards')),
      if (asMap(cards?['checkIn'])['n'] is num) _tile('Check-in streak', Text('${asMap(cards!['checkIn'])['n']} days', style: big), Icons.local_fire_department, VColors.amber, onTap: () => to('cards')),
    ];
    final riots = [for (final k in ids) if (k.isNotEmpty) k];
    if (tiles.isEmpty && riots.isEmpty && favs.isEmpty) {
      return [_Message(icon: Icons.auto_awesome_outlined, title: 'Nothing here yet', text: _isMe(s) ? 'Add a Riot account or open a pack in Minigames, and your profile fills up.' : 'They haven\'t added anything yet, or keep it hidden.')];
    }
    final fav = favs.toList()..sort((a, b) => price(b).compareTo(price(a)));
    final topCards = [for (final x in top.take(12)) cardItem(s.catalog, x.$1)];
    return [
      LayoutBuilder(builder: (context, c) {
        final per = c.maxWidth >= 900 ? tiles.length.clamp(1, 6) : c.maxWidth >= 520 ? 3 : 2;
        final w = (c.maxWidth - (per - 1) * 8) / per - 0.01;
        return Wrap(spacing: 8, runSpacing: 8, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
      }),
      if (riots.isNotEmpty) ...[
        const SizedBox(height: 20),
        DeckTitle(riots.length == 1 ? 'RIOT ACCOUNT' : 'RIOT ACCOUNTS', icon: Icons.sports_esports_outlined, color: VColors.red, sub: 'Tap one for its stores, collection and matches'),
        LayoutBuilder(builder: (context, c) {
          final per = c.maxWidth >= 860 && riots.length > 1 ? 2 : 1;
          final w = (c.maxWidth - (per - 1) * 10) / per - 0.01;
          return Wrap(spacing: 10, runSpacing: 10, children: [for (final k in riots) SizedBox(width: w, child: _account(s, k, asMap(acc[k])))]);
        }),
      ],
      if (today != null) ...[
        const SizedBox(height: 20),
        DeckTitle('IN THE STORE TODAY', icon: Icons.storefront_outlined, color: VColors.amber, sub: '${today['who'] ?? ''}'),
        _strip(158, 214, [for (final x in asList(today['l']).map(asMap)) _skin(s, '${x['id']}', price: x['price'] == null ? null : '${fmt((x['price'] as num?) ?? 0)} VP')]),
      ],
      if (fav.isNotEmpty) ...[
        const SizedBox(height: 20),
        DeckTitle('FAVORITE SKINS', icon: Icons.star_border, color: VColors.gold, sub: '${fav.length} favorite${fav.length == 1 ? '' : 's'}'),
        _strip(158, 214, [for (final x in fav.take(14)) _skin(s, x)]),
      ],
      if (best.isNotEmpty) ...[
        const SizedBox(height: 20),
        const DeckTitle('BEST SKINS', icon: Icons.diamond_outlined, color: VColor(0xFF4FB8E8), sub: 'The most expensive ones'),
        _strip(158, 214, [for (final x in best.take(14)) _skin(s, x)]),
      ],
      if (topCards.isNotEmpty) ...[
        const SizedBox(height: 20),
        const DeckTitle('BEST CARDS', icon: Icons.style_outlined, color: VColors.violet, sub: 'Worth the most WishCoins'),
        _strip(204, 146, [for (final (i, it) in topCards.indexed) CollectCard(item: it, count: have[it.id] ?? 0, onTap: () => openCardViewer(context, topCards, i, counts: have, owner: _isMe(s) ? '' : _name(s, d)))]),
      ],
    ];
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.text, this.action, this.onTap});
  final IconData icon;
  final String title, text;
  final String? action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 46, horizontal: 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 44, color: VColors.dim),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: Text(text, textAlign: TextAlign.center, style: VText.b(14, color: VColors.muted))),
            if (action != null) Padding(padding: const EdgeInsets.only(top: 14), child: FilledButton(onPressed: onTap, child: Text(action!))),
          ]),
        ),
      );
}

/// Add friend, Request sent, Accept or Friends, wherever someone is shown.
class FriendButton extends StatefulWidget {
  const FriendButton(this.username, {super.key});
  final String username;
  @override
  State<FriendButton> createState() => _FriendButtonState();
}

class _FriendButtonState extends State<FriendButton> {
  bool busy = false;

  Future<void> _do(Future<Object?> Function() f, [String? done]) async {
    setState(() => busy = true);
    try {
      final r = await f();
      if (mounted) {
        final m = r is String ? friendAnswer(r, widget.username) : done;
        if (m != null) toast(context, m);
      }
    } catch (_) {
      if (mounted) toast(context, 'That didn\'t go through. Check your connection and try again.');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: VwFriends.instance,
        builder: (context, _) {
          final f = VwFriends.instance, u = widget.username, n = nameOf(u);
          if (busy) return const FilledButton(onPressed: null, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)));
          if (f.isFriend(u)) {
            return OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: VColors.green, side: const BorderSide(color: VColors.green)),
              onPressed: () async {
                if (await confirm(context, title: 'REMOVE FRIEND?', message: '$n and you stop being VALOWISH friends. You can send a new request any time.', ok: 'REMOVE', danger: true)) await _do(() => f.remove(u).then((_) => null), 'Friend removed');
              },
              icon: const Icon(Icons.check, size: 18),
              label: const Text('FRIENDS'),
            );
          }
          if (f.isSent(u)) {
            return OutlinedButton.icon(
              onPressed: () async {
                if (await confirm(context, title: 'TAKE BACK THE REQUEST?', message: '$n won\'t see your friend request anymore.', ok: 'TAKE IT BACK')) await _do(() => f.remove(u).then((_) => null), 'Request taken back');
              },
              icon: const Icon(Icons.schedule, size: 18),
              label: const Text('REQUEST SENT'),
            );
          }
          if (f.isIncoming(u)) {
            return Wrap(spacing: 8, children: [
              FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: Colors.black), onPressed: () => _do(() => f.answer(u, true).then((_) => null), 'You and $n are friends now'), icon: const Icon(Icons.check, size: 18), label: const Text('ACCEPT')),
              OutlinedButton(onPressed: () => _do(() => f.answer(u, false).then((_) => null)), child: const Text('DENY')),
            ]);
          }
          return FilledButton.icon(
            onPressed: () => f.signedIn ? _do(() => f.send(u)) : toast(context, 'Log in to your VALOWISH account to add friends.'),
            icon: const Icon(Icons.person_add_alt_1, size: 18),
            label: const Text('ADD FRIEND'),
          );
        },
      );
}

/// What a friend request answered, in words.
String? friendAnswer(String r, String u) => switch (r) {
      'sent' => 'Request sent to ${nameOf(u)}',
      'accepted' => '${nameOf(u)} asked you first: you are friends now',
      'missing' => 'No VALOWISH user is called $u.',
      'self' => 'That\'s you.',
      'limit' => 'You have 200 requests waiting. Cancel some first.',
      'login' => 'Log in to your VALOWISH account first.',
      _ => null,
    };

/// A website link with ?gamer=<username or code> (&tab=, &riot=) opens a profile.
void openProfileFromStartLink(BuildContext context) {
  if (!kIsWeb) return;
  final q = Uri.base.queryParameters;
  final link = q['gamer'] ?? q['collector'];
  if (link == null || !RegExp(r'^[A-Za-z0-9_.]{3,40}$').hasMatch(link)) return;
  final tab = q['tab'] ?? (q['collector'] != null ? 'cards' : '');
  openProfile(context, q['collector'] != null ? link.toLowerCase() : link, tab: _tabs.any((t) => t.$1 == tab) ? tab : '', focus: q['riot'] ?? '');
}
