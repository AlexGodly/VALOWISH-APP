// VALOWISH 36.0: one profile for each person: Overview, VALORANT (every Riot
// account they show, with its stores, loadout, collection, skin lines, lists,
// rank and matches) and Cards. The same page for everyone, for you (with
// nothing left out) and for the one link you share.
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/accounts_sync.dart';
import '../data/card_book.dart';
import '../data/json_util.dart';
import '../data/live_link.dart';
import '../data/minigames.dart' show MiniStats;
import '../data/people.dart';
import '../data/perf.dart';
import '../data/prices.dart';
import '../data/ratings.dart' show Ratings;
import '../data/riot_live.dart' show newerStore, storeMap;
import '../data/share_profile.dart';
import '../data/store_prefs.dart';
import '../data/tcg_book.dart';
import '../data/vw_friends.dart';
import '../engine/engine.dart' show fmt;
import 'badge_sheet.dart';
import 'card_deck.dart' show DeckTitle;
import 'card_market.dart' show marketReady, openGift, openTradeOffer;
import 'card_shop.dart' show CoinAmount, CollectCard, ensureCardData, openCardViewer, pagePad;
import 'collectors.dart';
import 'multiplayer_screen.dart' show inviteToParty;
import 'compare_profiles.dart';
import 'net_image.dart';
import 'notices_screen.dart' show agoText;
import 'online_ui.dart';
import 'person.dart' show bgOf;
import 'played_together.dart';
import 'profile_extra.dart';
import 'profile_stats.dart' show ProfileStats;
import 'profile_parts.dart';
import 'profile_picture.dart';
import 'profiles.dart' show valowishName;
import 'riot_screens.dart' show riotSignIn;
import 'edit_profile.dart' show RefreshAccounts, showEditProfile;
import 'friends_list.dart' show FriendsOf, blockPerson;
import 'share_profile_screen.dart' show shareProfileLink;
import 'shared_profile_view.dart';
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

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

const kTabIcons = <String, IconData>{'overview': Icons.dashboard_outlined, 'valorant': Icons.gps_fixed, 'cards': Icons.style_outlined, 'stats': Icons.query_stats, 'friends': Icons.group_outlined, 'badges': Icons.military_tech_outlined, 'rankings': Icons.leaderboard_outlined};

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
  bool loaded = false, failed = false, _opened = false;
  late String tab = widget.tab.isEmpty ? 'overview' : widget.tab;

  /// 38.0: the tabs and sections they chose, in their order.
  ProfileLayout layout = ProfileLayout(const {});

  bool _isMe(AppScope s) => !widget.preview && s.cloud.user != null && s.cloud.username.isNotEmpty && s.cloud.username.toLowerCase() == widget.link.toLowerCase();

  @override
  void initState() {
    super.initState();
    VwFriends.instance.load();
    profileReload.addListener(_load);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fresh = Timer(const Duration(seconds: 2), _keepFresh);
      final had = _recent['${_isMe(AppScope.of(context))} ${widget.link}'];
      if (had == null) {
        _load();
      } else {
        setState(() => _show(had.$1));
        if (DateTime.now().difference(had.$2) > const Duration(minutes: 2)) _load();
      }
    });
  }

  Timer? _fresh;

  /// 42.1: your profile open means everything on it is read again as it gets
  /// old, on the website through the app on your phone or computer.
  void _keepFresh() {
    if (!mounted) return;
    final s = AppScope.of(context);
    if (_isMe(s) && WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused && (ModalRoute.of(context)?.isCurrent ?? true)) {
      unawaited(AccountsSync.run(s, watching: true).then((_) {}, onError: (_) {}));
    }
    _fresh = Timer(const Duration(minutes: 3), _keepFresh);
  }

  @override
  void dispose() {
    _fresh?.cancel();
    profileReload.removeListener(_load);
    _watch?.stop();
    _scroll.dispose();
    super.dispose();
  }

  void _show(Map? r) {
    if (r?['username'] != null) People.instance.learn('${r!['username']}', name: '${r['name'] ?? ''}', pfp: '${r['pfp'] ?? ''}', badge: '${asList(r['badges']).firstOrNull ?? ''}');
    data = r;
    _follow(r);
    loaded = true;
    failed = false;
    final first = !_opened;
    _opened = true;
    layout = ProfileLayout(asMap(r?['layout'] ?? asMap(r?['share'])['layout']));
    if (r?['focus'] != null || r?['riotOnly'] == true) {
      if (first && widget.tab.isEmpty) tab = 'valorant';
    } else if (first && widget.tab.isEmpty || !layout.shownTabs.contains(tab)) {
      tab = layout.home;
    }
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

  /// What this session read from Riot itself, when it is newer than what is saved.
  Map<String, dynamic> _now(AppScope s, String k, Map live) {
    final w = s.riot.walletFor(k), st = s.riot.storeFor == k ? s.riot.store : null, sm = st == null ? null : storeMap(st, s.catalog);
    return {
      if (w != null) 'wallet': {'vp': w.vp, 'kc': w.kingdom, 'rad': w.radianite},
      if (sm != null && newerStore(sm, asMap(live['store']))) 'store': sm,
    };
  }

  /// Your card numbers as they are right now.
  Map<String, dynamic> _myCards(AppScope s) {
    final book = CardBook(s.data), st = MiniStats(s.data), mg = st.raw, cb = asMap(s.data.root['cardBook']);
    return {
      'xp': st.xp,
      'coins': st.coins,
      'earned': st.earned,
      'unique': book.unique,
      'packs': (cb['packs'] as num?)?.toInt() ?? 0,
      // The same map until a card changes, so the tab isn't worked out again.
      'cards': cb['cards'] ?? const <String, dynamic>{},
      for (final k in const ['recent', 'checkIn', 'playStreak']) if (cb[k] != null) k: cb[k],
      for (final k in const ['games', 'streak', 'counts']) if (mg[k] != null) k: mg[k],
    };
  }

  ProfileWatch? _watch;

  /// Someone else's page follows what they save while it is open.
  void _follow(Map? r) {
    final u = '${r?['username'] ?? ''}';
    if (_watch?.username == u) return;
    _watch?.stop();
    _watch = u.isEmpty || _isMe(AppScope.of(context)) ? null : ProfileWatch(u, () {
            if (mounted && WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) _load();
          });
  }

  /// 42.0: your own comes from this device's data: what you change, and a new
  /// store or rank, is there at once. Everyone else's is what the server sent.
  Map? _live(AppScope s, Map? d) {
    if (d == null || d['riotOnly'] == true || !_isMe(s)) return d;
    layout = ProfileLayout.mine(s.data);
    if (!layout.shownTabs.contains(tab)) tab = layout.home;
    final sh = asMap(d['share']);
    return {
      ...d,
      if (s.cloud.lastSync.isNotEmpty) 'updated_at': s.cloud.lastSync,
      'share': {...sh, 'accounts': ownAccounts(s.data, now: (k, live) => _now(s, k, live)), 'order': shareOf(s.data)['order'] ?? sh['order'], if (!shareSection(s.data, 'ratings')) 'ratings': null else if (Ratings.instance.mine.isNotEmpty) 'ratings': {...Ratings.instance.mine}},
      if (d['cards'] is Map || CardBook(s.data).unique > 0) 'cards': ownCards(s.data, {...asMap(d['cards']), 'username': d['username'], ..._myCards(s)}),
    };
  }

  @override
  Widget build(BuildContext context) {
    final body = Live(builder: (context, s) {
      final d = _live(s, data);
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
      if (d['blocked'] == true) {
        final u = '${d['username'] ?? ''}';
        return ListView(padding: pagePad(context, top: 12, bottom: widget.embedded ? 180 : 80), children: [
          _hero(s, d),
          _Message(
            icon: Icons.block,
            title: 'You blocked ${_name(s, d)}',
            text: 'They can\'t open your profile or send you anything. They weren\'t told.',
            action: 'UNBLOCK',
            onTap: () async {
              try {
                await VwFriends.instance.block(u, false);
                await _load();
              } catch (_) {
                if (mounted) toast(this.context, 'That didn\'t go through. Check your connection and try again.');
              }
            },
          ),
        ]);
      }
      ensureCardData(s);
      return ListenableBuilder(
        listenable: Listenable.merge([s.catalog, TcgBook.instance, VwFriends.instance, Ratings.instance]),
        builder: (context, _) {
          final cards = d['cards'] is Map && minigamesOn() ? asMap(d['cards']) : null;
          final head = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_hero(s, d), if (!_isMe(s) && '${d['username'] ?? ''}'.isNotEmpty && !layout.blocksOff.contains('head.status') && VwFriends.instance.isFriend('${d['username']}'.toLowerCase())) DoingNow('${d['username']}'.toLowerCase(), big: true), const SizedBox(height: 12), _actions(s, d), ..._hidden(s), const SizedBox(height: 12), if (layout.shownTabs.length > 1 || d['riotOnly'] == true) ...[_bar(), const SizedBox(height: 14)]]);
          if (tab == 'cards' && cards != null) {
            return CollectorProfile(username: '${d['username'] ?? ''}', name: _name(s, d), data: cards, header: head, isMe: _isMe(s), onReload: _load);
          }
          return ListView(controller: _scroll, padding: pagePad(context, top: 12, bottom: widget.embedded ? 180 : 80), children: [
            head,
            ...switch (tab) {
              '' => [_Message(icon: Icons.person_outline, title: _isMe(s) ? 'Only your name and picture show' : 'Nothing else to see', text: _isMe(s) ? 'You hid every tab. Bring them back in Edit profile.' : 'They keep the rest of their profile to themselves.')],
              'valorant' => _valorant(s, d),
              'friends' => [
                  '${d['username'] ?? ''}'.isEmpty
                      ? const _Message(icon: Icons.group_outlined, title: 'No friends to show', text: 'This page doesn\'t say who they are.')
                      : FriendsOf('${d['username']}', key: ValueKey('fr${d['username']}'), name: _name(s, d), me: _isMe(s)),
                ],
              'stats' => [
                  cards == null
                      ? _Message(icon: Icons.query_stats, title: minigamesOn() ? 'No stats to show' : 'Minigames are off', text: minigamesOn() ? (_isMe(s) ? 'Play a minigame and your numbers show here.' : 'They keep their cards and stats hidden, or haven\'t started playing.') : 'Turn Minigames on in Settings to see these numbers.')
                      : ProfileStats(data: cards, layout: layout, me: _isMe(s), name: _name(s, d), onEdit: _isMe(s) ? () => _edit(s, 'layout') : null),
                ],
              'badges' => [_badges(s, d)],
              'rankings' => [
                  '${d['username'] ?? ''}'.isEmpty ? const _Message(icon: Icons.leaderboard_outlined, title: 'No rankings to show', text: 'This page doesn\'t say who they are.') : ProfileRankings('${d['username']}', key: ValueKey('rk${d['username']}'), name: _name(s, d), me: _isMe(s)),
                ],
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
        title: Text(widget.preview ? 'What others see' : 'Profile'),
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
    bool has(String k) => !layout.blocksOff.contains(k);
    final lvl = has('head.level') && cards['xp'] is num ? MiniStats.levelFor((cards['xp'] as num).toInt()) : 0;
    final (all, badges) = _badgesOf(s, d);
    final bg = me ? myBackground(s) : '${d['bg'] ?? ''}';
    // 43.0: folded to a strip, as it was, or opened to see the whole picture.
    final size = StorePrefs.instance.get<int>('profile.head'), w = MediaQuery.sizeOf(context).width;
    final height = size == 0 ? (narrow ? 112.0 : 136.0) : size == 2 ? (w * (narrow ? 1.05 : 0.5)).clamp(300.0, narrow ? 460.0 : 680.0) : (narrow ? 236.0 : 300.0);
    final strip = size == 0;
    final pic = strip ? (narrow ? 64.0 : 84.0) : (narrow ? 80.0 : 108.0);
    void resize(int to) => setState(() => StorePrefs.instance.put('profile.head', to));
    Widget fold(IconData icon, String tip, int to) => Tooltip(
          message: tip,
          child: Material(
            color: const Color(0x99000000),
            shape: cutShape(cut: 6, side: const BorderSide(color: Color(0x55FFFFFF))),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: () => resize(to), child: Padding(padding: const EdgeInsets.all(7), child: Icon(icon, size: 20, color: Colors.white))),
          ),
        );
    final picture = collectorPic(s, me ? myPicture(s) : '${d['pfp'] ?? ''}', size: pic, border: VColors.red);
    return AnimatedContainer(
      duration: Duration(milliseconds: liteEffects ? 0 : 260),
      curve: Curves.easeOutCubic,
      height: height,
      decoration: ShapeDecoration(
        shape: cutShape(cut: 18, side: BorderSide(color: VColors.red.withValues(alpha: 0.65), width: 1.4)),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A1016), Color(0xFF10161D), Color(0xFF160E12)]),
        shadows: [if (!liteEffects) BoxShadow(color: VColors.red.withValues(alpha: 0.14), blurRadius: 30)],
      ),
      clipBehavior: Clip.antiAlias,
      // The words sit on a picture, so this header stays dark on every theme.
      child: Stack(fit: StackFit.expand, children: [
        bgOf(context, bg),
        DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: const [Color(0x1A000000), Color(0x26000000), Color(0xEB0A0D12)], stops: [0, size == 2 ? 0.62 : 0.42, 1]))),
        Positioned(
          right: 12,
          top: 12,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (size > 0) fold(Icons.unfold_less, 'Make it smaller', size - 1),
            if (size > 0 && size < 2) const SizedBox(width: 7),
            if (size < 2) fold(Icons.unfold_more, size == 0 ? 'Make it bigger' : 'See the whole background', size + 1),
          ]),
        ),
        Positioned(
          left: strip ? 14 : 18,
          right: strip ? (size > 0 && size < 2 ? 96 : 58) : 18,
          bottom: strip ? 14 : 16,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (u.isNotEmpty && has('head.status')) WithStatus(u.toLowerCase(), me: me, size: 17, onTap: me ? () => chooseStatus(context) : null, child: picture) else picture,
            const SizedBox(width: 16),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(strip ? (narrow ? 23 : 30) : (narrow ? 26 : 37), weight: FontWeight.w900, color: Colors.white).copyWith(shadows: const [Shadow(color: Color(0xDD000000), blurRadius: 10)]))),
                  if (lvl > 0) ...[
                    const SizedBox(width: 9),
                    Tooltip(
                      message: 'VALOWISH Level',
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(7, 1, 7, 2),
                        decoration: ShapeDecoration(shape: cutShape(cut: 4), gradient: const LinearGradient(colors: [Color(0xFFE6C599), Color(0xFF9C6B12)])),
                        child: Text('Lv. $lvl', semanticsLabel: 'VALOWISH Level $lvl', style: VText.b(12, weight: FontWeight.w900, color: Colors.black)),
                      ),
                    ),
                  ],
                ]),
                if (u.isNotEmpty && u != name && !(strip && narrow)) Text('@$u', style: VText.b(12.5, weight: FontWeight.w600, color: Colors.white70)),
                if (has('head.badges') && (badges.isNotEmpty || d['joined'] != null))
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Wrap(spacing: 7, runSpacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      if (has('head.badges') && (badges.isNotEmpty || d['joined'] != null))
                        VwBadgeRow(
                          data: {'badges': badges, if (!strip) 'joined': d['joined']},
                          compact: true,
                          onDark: true,
                          onTap: () => showBadges(
                            context,
                            name: name,
                            badges: badges,
                            picture: collectorPic(s, me ? myPicture(s) : '${d['pfp'] ?? ''}', size: 54, border: VColors.red),
                            hidden: all == null ? 0 : all.length - badges.length,
                            onEdit: me && !widget.preview ? () => _edit(s) : null,
                          ),
                        ),
                    ]),
                  ),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }

  /// All your badges (null for someone else), and the ones that show. Yours
  /// follow what you just chose, before the server has it.
  (List<String>?, List<String>) _badgesOf(AppScope s, Map d) {
    final all = _isMe(s) ? MyBadges.instance.of(s.cloud.username) : null;
    return (all, all != null ? shownBadges(s.data, all) : [for (final b in asList(d['badges'])) '$b']);
  }

  Widget _badges(AppScope s, Map d) {
    final (all, badges) = _badgesOf(s, d);
    return ProfileBadges(key: ValueKey('bd${d['username']}'), badges: badges, name: _name(s, d), me: _isMe(s), hidden: all == null ? 0 : all.length - badges.length, onEdit: _isMe(s) ? () => _edit(s) : null);
  }

  /// The buttons under the header. On a phone the first two and a menu, in one row.
  Widget _actions(AppScope s, Map d) {
    final u = '${d['username'] ?? ''}'.toLowerCase();
    final narrow = MediaQuery.sizeOf(context).width < 560;
    Widget label(String t) => FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1));
    if (_isMe(s)) {
      void preview() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfilePage(link: widget.link, preview: true)));
      final edit = FilledButton.icon(onPressed: () => _edit(s), icon: const Icon(Icons.edit_outlined, size: 18), label: label('EDIT PROFILE'));
      final share = OutlinedButton.icon(onPressed: _share, icon: const Icon(Icons.ios_share, size: 18), label: label('SHARE'));
      if (narrow) {
        return Row(children: [
          Expanded(child: edit),
          const SizedBox(width: 8),
          Expanded(child: share),
          const SizedBox(width: 8),
          _menu([
            (Icons.visibility_outlined, 'What to show', () => _edit(s, 'show')),
            (Icons.lock_outline, 'Privacy', () => _edit(s, 'privacy')),
            (Icons.preview_outlined, 'Preview', preview),
          ]),
        ]);
      }
      return Wrap(spacing: 8, runSpacing: 8, children: [
        edit,
        OutlinedButton.icon(onPressed: () => _edit(s, 'show'), icon: const Icon(Icons.visibility_outlined, size: 18), label: const Text('What to show')),
        OutlinedButton.icon(onPressed: preview, icon: const Icon(Icons.preview_outlined, size: 18), label: const Text('Preview')),
        share,
      ]);
    }
    if (u.isEmpty || widget.preview || u == s.cloud.username.toLowerCase()) return const SizedBox.shrink();
    final cards = asMap(d['cards']);
    final pfp = '${d['pfp'] ?? ''}';
    final have = {for (final e in asMap(cards['cards']).entries) e.key: (e.value as num?)?.toInt() ?? 0}..removeWhere((k, v) => v <= 0);
    final games = minigamesOn() && marketReady(s) && d['cards'] is Map;
    final party = minigamesOn() && s.cloud.user != null;
    void offer() => openTradeOffer(context, u, have, pfp: pfp);
    void gift() => openGift(context, u, pfp: pfp);
    // 39.0: you and them side by side.
    void compare() => openCompareProfiles(context, d);
    final canCompare = s.cloud.user != null && d['private'] != true;
    void invite() => inviteToParty(context, u);
    final gold = FilledButton.styleFrom(backgroundColor: VColors.gold, foregroundColor: Colors.black);
    if (narrow) {
      // Accept and Deny need the room.
      final asked = VwFriends.instance.isIncoming(u);
      return Row(children: [
        Expanded(child: FriendButton(u)),
        const SizedBox(width: 8),
        if (!asked) ...[
          Expanded(
            child: games
                ? FilledButton.icon(style: gold, onPressed: offer, icon: const Icon(Icons.swap_horiz, size: 18), label: label('TRADE'))
                : OutlinedButton.icon(onPressed: _share, icon: const Icon(Icons.ios_share, size: 18), label: label('SHARE')),
          ),
          if (games || party || s.cloud.user != null) const SizedBox(width: 8),
        ],
        if (asked || games || party || s.cloud.user != null)
          _menu([
            if (canCompare) (Icons.compare_arrows, 'Compare with me', compare),
            if (asked && games) (Icons.swap_horiz, 'Offer a trade', offer),
            if (games) (Icons.card_giftcard, 'Send a gift', gift),
            if (party) (Icons.groups, 'Invite to party', invite),
            if (asked || games) (Icons.ios_share, 'Share', _share),
            if (s.cloud.user != null) (Icons.block, 'Block', () => _block(u)),
          ]),
      ]);
    }
    return Wrap(spacing: 8, runSpacing: 8, children: [
      FriendButton(u),
      if (games) FilledButton.icon(style: gold, onPressed: offer, icon: const Icon(Icons.swap_horiz, size: 18), label: const Text('Offer a trade')),
      if (games) OutlinedButton.icon(onPressed: gift, icon: const Icon(Icons.card_giftcard, size: 18), label: const Text('Send a gift')),
      if (party) OutlinedButton.icon(onPressed: invite, icon: const Icon(Icons.groups, size: 18), label: const Text('Invite to party')),
      if (canCompare) OutlinedButton.icon(onPressed: compare, icon: const Icon(Icons.compare_arrows, size: 18), label: const Text('Compare with me')),
      OutlinedButton.icon(onPressed: _share, icon: const Icon(Icons.ios_share, size: 18), label: const Text('Share')),
      if (s.cloud.user != null) _menu([(Icons.block, 'Block', () => _block(u))]),
    ]);
  }

  /// Opens Edit profile, then shows the profile the way it is now.
  Future<void> _edit(AppScope s, [String part = 'look']) async {
    await showEditProfile(context, tab: part);
    if (!mounted) return;
    if (s.cloud.user != null) await s.cloud.syncNow().then((_) {}, onError: (_) {});
    await _load();
  }

  Future<void> _block(String u) async {
    if (await blockPerson(context, u)) await _load();
  }

  /// On your own profile: that it's private, or how much of it you hide.
  List<Widget> _hidden(AppScope s) {
    if (!_isMe(s)) return const [];
    final off = shareOf(s.data)['on'] == false, n = hiddenParts(s.data);
    // 41.0, once: what everyone sees on it.
    final note = !off && !StorePrefs.instance.on('profile.note41') && s.riot.accounts.isNotEmpty;
    if (!off && n == 0 && !note) return const [];
    return [
      if (note) ...[
        const SizedBox(height: 10),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Everyone can see your VALORANT tab', style: VText.d(19, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Muted('Your stores, collection, rank and matches show on your profile, like the rest of it. Hide any part, an account or the whole profile whenever you want.', size: 13),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton(onPressed: () => setState(() => StorePrefs.instance.put('profile.note41', true)), child: const Text('OK')),
              OutlinedButton(
                onPressed: () {
                  StorePrefs.instance.put('profile.note41', true);
                  _edit(s, 'show');
                },
                child: const Text('Choose what shows'),
              ),
            ]),
          ]),
        ),
      ],
      if (off || n > 0) ...[
      const SizedBox(height: 10),
      InkWell(
        onTap: () => _edit(s, off ? 'privacy' : 'show'),
        child: Row(children: [
          Icon(off ? Icons.lock_outline : Icons.visibility_off_outlined, size: 17, color: off ? VColors.amber : VColors.muted),
          const SizedBox(width: 8),
          Expanded(child: Text(off ? 'Private: only you can see this' : 'You hide $n thing${n == 1 ? '' : 's'}, here and for everyone', style: VText.b(13, weight: FontWeight.w700, color: off ? VColors.amber : VColors.muted))),
          Text('Change', style: VText.b(13, weight: FontWeight.w800, color: VColors.red)),
        ]),
      ),
      ],
    ];
  }

  Widget _menu(List<(IconData, String, VoidCallback)> items) => PopupMenuButton<int>(
        tooltip: 'More',
        onSelected: (i) => items[i].$3(),
        itemBuilder: (_) => [
          for (final (i, x) in items.indexed)
            PopupMenuItem(value: i, child: Row(children: [Icon(x.$1, size: 20, color: VColors.red), const SizedBox(width: 12), Text(x.$2, style: VText.b(15, weight: FontWeight.w700))])),
        ],
        child: Container(
          width: 46,
          height: 44,
          decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 9, side: const BorderSide(color: VColors.lineHi))),
          child: const Icon(Icons.more_horiz, size: 22),
        ),
      );

  void _share({bool copy = false}) {
    final s = AppScope.of(context);
    final base = _isMe(s) ? shareLink(s) : shareUrl('${data?['username'] ?? widget.link}');
    shareProfileLink(context, tab == 'overview' ? base : '$base?tab=$tab', name: _name(s, data ?? const {}), copy: copy, me: _isMe(s));
  }

  final _barKey = GlobalKey();
  final _scroll = ScrollController();

  Widget _bar() => KeyedSubtree(
        key: _barKey,
        child: PremiumTabs([for (final k in layout.shownTabs) PTab(k, kProfileTabs.firstWhere((x) => x.$1 == k).$2, kTabIcons[k])], value: tab, onChanged: (v) => setState(() => tab = v)),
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
      SharedProfileView(key: ValueKey('v${widget.link}$_focus$_opens'), section: _section, data: share, focus: _focus.isNotEmpty ? _focus : widget.focus.isNotEmpty ? widget.focus : d['focus'] == null ? null : '${d['focus']}', inProfile: true),
    ];
  }

  // ---------------------------------------------------------------- overview

  Widget _strip(double h, double w, List<Widget> l) => SizedBox(
        height: h,
        child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: l.length, separatorBuilder: (_, __) => const SizedBox(width: 9), itemBuilder: (_, i) => SizedBox(width: w, child: l[i])),
      );

  String _priceOf(String id) {
    final p = PriceBook.instance.price(id);
    return p == null ? '' : vpLine(p);
  }

  /// Opens the VALORANT tab on an account, at its top.
  void _view(String id, {String section = ''}) {
    setState(() {
      _focus = id;
      _section = section;
      _opens++;
      tab = 'valorant';
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (section.isNotEmpty) return; // The tab goes to that part itself.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _barKey.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
    });
  }

  void _matches(String id, Map a) => openLatestMatches(context, id, '${a['riotId'] ?? ''}', saved: () => _view(id, section: 'matches'));

  /// One Riot account at a glance, with what you can open.
  Widget _account(String id, Map a) {
    Widget b(IconData icon, String t, VoidCallback f, Color c) => Expanded(
          child: InkWell(
            onTap: f,
            child: SizedBox(
              height: 44,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 18, color: c),
                const SizedBox(width: 8),
                Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(t, style: VText.d(16, weight: FontWeight.w900, color: Colors.white)))),
              ]),
            ),
          ),
        );
    final matches = id.length == 36 && a['noMatches'] != true;
    return AccountPlate(
      a,
      height: 104,
      onTap: () => _view(id),
      foot: DecoratedBox(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF2A3441)))),
        child: Row(children: [
          if (matches) ...[b(Icons.sports_esports_outlined, 'Latest matches', () => _matches(id, a), VColors.green), const SizedBox(width: 1, height: 26, child: ColoredBox(color: Color(0xFF2A3441)))],
          b(Icons.person_search_outlined, 'View account', () => _view(id), VColors.red),
        ]),
      ),
    );
  }

  String _section = '';
  int _opens = 0, _shownMatches = 5;
  bool _unfold = false;

  String _focus = '';

  /// An account's daily store, and its Night Market while it is open.
  List<Widget> _store(String id, Map st, String name, double card) {
    final at = DateTime.now();
    final ends = DateTime.tryParse('${st['dailyEnds'] ?? ''}');
    final left = ends?.difference(at);
    final open = left != null && !left.isNegative;
    final nEnds = DateTime.tryParse('${st['nightEnds'] ?? ''}');
    final night = open || nEnds != null && nEnds.isAfter(at) ? asList(st['night']).map(asMap).toList() : const <Map>[];
    Widget line(IconData icon, Color c, String t, String sub) => InkWell(
          onTap: () => _view(id),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8, top: 2),
            child: Row(children: [
              Icon(icon, size: 17, color: c),
              const SizedBox(width: 8),
              Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14.5, weight: FontWeight.w800))),
              const SizedBox(width: 10),
              Text(sub, style: VText.b(12.5, weight: FontWeight.w700, color: VColors.muted)),
            ]),
          ),
        );
    Widget offer(Map x) {
      final off = (x['off'] as num? ?? 0) > 0;
      return ItemCard('${x['id']}', line: x['price'] is num ? vpLine(x['price'] as num) : null, was: off && x['base'] is num ? fmt(x['base'] as num) : null, off: off ? '-${x['off']}%' : null);
    }

    return [
      line(Icons.schedule, open ? VColors.amber : VColors.muted, name.isEmpty ? 'Today' : name, open ? '${left.inHours} h ${left.inMinutes % 60} min left' : ends == null ? 'saved earlier' : 'ended ${agoText(ends)}'),
      _strip(158, card, [for (final x in asList(st['daily']).map(asMap)) offer(x)]),
      if (night.isNotEmpty) ...[
        const SizedBox(height: 12),
        line(Icons.nightlight_round, VColors.violet, 'Night Market', name),
        _strip(158, card, [for (final x in night) offer(x)]),
      ],
    ];
  }

  /// How a total is split over the accounts.
  void _split(String label, Map<String, num> m, String Function(String) who, {String unit = '', IconData? icon, String image = '', required Color color}) {
    final l = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final all = l.fold<num>(0, (t, e) => t + e.value);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DeckTitle(label.toUpperCase(), icon: icon ?? Icons.account_balance_wallet_outlined, color: color, sub: '${fmt(all.round())}$unit on ${l.length} accounts'),
            ProfileRows([
              for (final e in l)
                InkWell(
                  onTap: () {
                    Navigator.pop(c);
                    _view(e.key);
                  },
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      if (image.isNotEmpty) ...[SizedBox(width: 20, height: 20, child: webImage(image)), const SizedBox(width: 10)],
                      Expanded(child: Text(who(e.key), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w800))),
                      Text('${fmt(e.value.round())}$unit', style: VText.d(20, weight: FontWeight.w900)),
                    ]),
                    const SizedBox(height: 7),
                    ProgressLine(all == 0 ? 0 : e.value / all, color: color, height: 6),
                  ]),
                ),
            ]),
          ]),
        ),
      ),
    );
  }

  List<Widget> _overview(AppScope s, Map d, Map? cards) {
    for (final k in const ['skins', 'playercards', 'sprays', 'buddies']) {
      s.catalog.ensure(k);
    }
    final acc = _accounts(d);
    final order = [for (final x in asList(asMap(d['share'])['order'])) '$x'].where(acc.containsKey).toList();
    final ids = <String>[...order, for (final k in acc.keys) if (!order.contains(k)) '$k'];
    final riots = [for (final k in ids) if (k.isNotEmpty) k];
    final several = riots.length > 1;
    double price(String x) => PriceBook.instance.price(x)?.toDouble() ?? 0;
    // Every account counts, not only the first: who owns what, and each one's share.
    // With its tag when two accounts have the same name.
    String riotId(String k) => '${asMap(acc[k])['riotId'] ?? _name(s, d)}';
    final names = [for (final k in ids) riotId(k).split('#').first.toLowerCase()];
    String who(String k) {
      final n = riotId(k).split('#').first;
      return names.where((x) => x == n.toLowerCase()).length > 1 ? riotId(k) : n;
    }

    final owners = <String, List<String>>{}, favs = <String>{};
    final skins = <String, num>{}, worth = <String, num>{}, vp = <String, num>{}, rad = <String, num>{}, kc = <String, num>{};
    final played = <(DateTime, String, Map)>[];
    (String, Map)? now, peak;
    for (final k in ids) {
      final a = asMap(acc[k]);
      final own = {for (final x in asList(a['owned'])) '$x'}.where((x) => !x.contains(':') && !s.catalog.item(x).isDefault).toList();
      for (final x in own) {
        (owners[x] ??= []).add(who(k));
      }
      if (own.isNotEmpty) skins[k] = own.length;
      if (own.isNotEmpty && a['value'] == true) worth[k] = own.fold<double>(0, (t, x) => t + price(x));
      favs.addAll([for (final x in asList(a['favorites'])) '$x'].where((x) => !x.contains(':')));
      final w = asMap(a['wallet']);
      if (w['vp'] is num) vp[k] = w['vp'] as num;
      if (w['rad'] is num) rad[k] = w['rad'] as num;
      if (w['kc'] is num) kc[k] = w['kc'] as num;
      final stats = asMap(a['stats']), r = asMap(stats['rank']);
      num n(Map m, String x) => m[x] as num? ?? 0;
      if (n(r, 'tier') >= 3 && (now == null || n(r, 'tier') > n(now.$2, 'tier') || n(r, 'tier') == n(now.$2, 'tier') && n(r, 'rr') > n(now.$2, 'rr'))) now = (k, r);
      if (n(r, 'peakTier') >= 3 && (peak == null || n(r, 'peakTier') > n(peak.$2, 'peakTier'))) peak = (k, r);
      if (a['noMatches'] != true) {
        for (final m in asList(stats['matches']).map(asMap)) {
          final at = DateTime.tryParse('${m['date'] ?? ''}');
          if (at != null) played.add((at, k, m));
        }
      }
    }
    played.sort((a, b) => b.$1.compareTo(a.$1));
    final best = owners.keys.toList()..sort((a, b) => price(b).compareTo(price(a)));
    final have = {for (final e in asMap(cards?['cards']).entries) e.key: (e.value as num?)?.toInt() ?? 0}..removeWhere((k, v) => v <= 0);
    final top = [
      for (final id in have.keys)
        if (TcgBook.instance.knows(id)) (id, cardPrice(s.data, cardItem(s.catalog, id))),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    var cardsWorth = 0;
    for (final x in top) {
      cardsWorth += x.$2 * have[x.$1]!;
    }
    void to(String t) => setState(() => tab = t);
    num total(Map<String, num> m) => m.values.fold<num>(0, (a, b) => a + b);
    // A number for all accounts; a tap shows each account's part.
    Widget sum(String label, Map<String, num> m, Color c, {IconData? icon, String image = '', String unit = ''}) => ProfileTile(
          label,
          ProfileTile.number('${fmt(total(m).round())}$unit'),
          icon: icon,
          image: image,
          color: c,
          sub: m.length > 1 ? 'on ${m.length} accounts' : several ? who(m.keys.first) : '',
          onTap: () => m.length > 1 ? _split(label, m, who, unit: unit, icon: icon, image: image, color: c) : _view(m.keys.first),
        );
    final streak = asMap(cards?['checkIn'])['n'];
    // 43.1: the VALORANT streak is here now, next to the check-in one.
    final daysPlayed = layout.blocksOff.contains('head.streak') ? 0 : valorantStreak(cards?['playStreak']);
    final tiles = <Widget>[
      if (vp.isNotEmpty) sum('VP', vp, VColors.red, image: kVpIcon),
      if (rad.isNotEmpty) sum('Radianite', rad, const VColor(0xFF7FE0D0), image: kRadIcon),
      if (kc.isNotEmpty) sum('Credits', kc, VColors.gold, image: kKcIcon),
      if (skins.isNotEmpty) sum('Skins', skins, VColors.red, icon: Icons.gps_fixed),
      if (total(worth) > 0) sum('Skin collection', worth, const VColor(0xFF4FB8E8), icon: Icons.diamond_outlined, unit: ' VP'),
      if (have.isNotEmpty) ProfileTile('Cards', ProfileTile.number(fmt(have.length)), icon: Icons.style, color: VColors.violet, onTap: () => to('cards')),
      if (cardsWorth > 0) ProfileTile('Cards worth', CoinAmount(cardsWorth, size: 19), icon: Icons.savings_outlined, color: VColors.green, onTap: () => to('cards')),
      if (cards?['coins'] is num) ProfileTile('WishCoins', CoinAmount((cards!['coins'] as num).toInt(), size: 19), icon: Icons.toll, color: VColors.gold, onTap: () => to('cards')),
      if (streak is num) ProfileTile('Check-in streak', ProfileTile.number('$streak day${streak == 1 ? '' : 's'}'), icon: Icons.local_fire_department, color: VColors.amber, onTap: () => to('cards')),
      if (daysPlayed > 0) ProfileTile('VALORANT streak', ProfileTile.number('$daysPlayed day${daysPlayed == 1 ? '' : 's'}'), icon: Icons.local_fire_department, color: const VColor(0xFFFF6B3D), sub: 'a match every day'),
    ];
    if (tiles.isEmpty && riots.isEmpty && favs.isEmpty) {
      return [_Message(icon: Icons.auto_awesome_outlined, title: 'Nothing here yet', text: _isMe(s) ? 'Add a Riot account or open a pack in Minigames, and your profile fills up.' : 'They haven\'t added anything yet, or keep it hidden.')];
    }
    final ended = _isMe(s) ? [for (final a in s.riot.accounts) if (a.needsSignIn && acc.containsKey(a.puuid)) a] : const [];
    // Today's stores first, then the ones that were saved earlier.
    bool today(String k) => DateTime.tryParse('${asMap(asMap(acc[k])['store'])['dailyEnds'] ?? ''}')?.isAfter(DateTime.now()) == true;
    final saved = <String>[for (final k in ids) if (asList(asMap(asMap(acc[k])['store'])['daily']).isNotEmpty) k];
    // Yesterday's store is nobody's store: only today's shows.
    final stores = saved.where(today).toList(), waiting = [for (final k in ids) if (!today(k) && asMap(asMap(acc[k])['store']).isNotEmpty) k];
    final fav = favs.toList()..sort((a, b) => price(b).compareTo(price(a)));
    final topCards = [for (final x in top.take(12)) cardItem(s.catalog, x.$1)];
    // Folded accounts wait behind one line, with their stores.
    final folded = [for (final k in riots) if (several && layout.fold.contains(k)) k], showAll = _unfold || folded.length == riots.length;
    final front = [for (final k in riots) if (showAll || !folded.contains(k)) k];
    final storesIn = [for (final k in stores) if (showAll || !folded.contains(k)) k];
    Widget more(int n, String what) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: OutlinedButton.icon(onPressed: () => setState(() => _unfold = !_unfold), icon: Icon(_unfold ? Icons.unfold_less : Icons.unfold_more, size: 18), label: Text(_unfold ? 'Show fewer' : 'Show $n more $what${n == 1 ? '' : 's'}')),
        );
    // 38.0: each section by its name, so they can be in any order or left out.
    final parts = <String, List<Widget>>{
      'totals': [
        if (tiles.isNotEmpty) TileGrid(tiles, tablet: 3, wide: tiles.length > 6 ? 5 : tiles.length.clamp(1, 6)),
      ],
      'ranks': [
        if (now != null || peak != null) ...[
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (now case final x?) Expanded(child: RankPlate(several ? 'Highest rank' : 'Current rank', icon: '${x.$2['icon'] ?? ''}', name: '${x.$2['name'] ?? ''}', sub: [if (several) who(x.$1), '${x.$2['rr'] ?? 0} RR'].join(', '), onTap: () => _view(x.$1, section: 'ranked'))),
              if (now != null && peak != null) const SizedBox(width: 9),
              if (peak case final x?) Expanded(child: RankPlate(several ? 'Highest peak' : 'Peak rank', icon: '${x.$2['peakIcon'] ?? ''}', name: '${x.$2['peakName'] ?? ''}', sub: several ? who(x.$1) : '${x.$2['peakSeason'] ?? ''}', color: VColors.gold, onTap: () => _view(x.$1, section: 'ranked'))),
            ]),
          ),
        ],
      ],
      'accounts': [
        if (riots.isNotEmpty) ...[
          DeckTitle(several ? 'RIOT ACCOUNTS' : 'RIOT ACCOUNT', icon: Icons.sports_esports_outlined, color: VColors.red, sub: 'Their matches, or everything else about them'),
          LayoutBuilder(builder: (context, c) {
            final per = c.maxWidth >= 860 && several ? 2 : 1;
            final w = (c.maxWidth - (per - 1) * 10) / per - 0.01;
            return Wrap(spacing: 10, runSpacing: 10, children: [for (final k in front) SizedBox(width: w, child: _account(k, asMap(acc[k])))]);
          }),
          if (folded.isNotEmpty && folded.length < riots.length) more(folded.length, 'ACCOUNT'),
        ],
      ],
      'stores': [
        if (stores.isEmpty && waiting.isNotEmpty) ...[
          const DeckTitle('DAILY STORE', icon: Icons.storefront_outlined, color: VColors.amber),
          StoreWaiting(me: _isMe(s)),
        ],
        if (stores.isNotEmpty) ...[
          DeckTitle(several && stores.length > 1 ? 'DAILY STORES' : 'DAILY STORE', icon: Icons.storefront_outlined, color: VColors.amber, sub: stores.length > 1 ? 'What each account can buy today' : 'What this account can buy today'),
          LayoutBuilder(builder: (context, c) {
            final two = c.maxWidth >= 1000 && stores.length > 1;
            final w = two ? (c.maxWidth - 22) / 2 - 0.01 : c.maxWidth;
            return Wrap(spacing: 22, runSpacing: 16, children: [
              for (final k in storesIn) SizedBox(width: w, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _store(k, asMap(asMap(acc[k])['store']), several ? riotId(k) : '', two ? (w - 27) / 4 : 214))),
            ]);
          }),
          if (waiting.isNotEmpty && several) Padding(padding: const EdgeInsets.only(top: 12), child: StoreWaiting(me: _isMe(s), who: [for (final k in waiting) riotId(k)].join(', '))),
          if (stores.any(folded.contains) && folded.length < riots.length) more(stores.where(folded.contains).length, 'STORE'),
        ],
      ],
      'matches': [
        if (played.isNotEmpty) ...[
          DeckTitle('LATEST MATCHES', icon: Icons.sports_esports_outlined, color: VColors.green, sub: several ? 'From every account together' : 'Newest first'),
          LayoutBuilder(builder: (context, c) {
            final per = c.maxWidth >= 860 ? 2 : 1, w = (c.maxWidth - (per - 1) * 9) / per - 0.01;
            return Wrap(spacing: 9, runSpacing: 9, children: [
              for (final x in played.take(per == 2 ? _shownMatches + 1 : _shownMatches)) SizedBox(width: w, child: MatchTile(x.$3, who: several ? who(x.$2) : '', onTap: () => _matches(x.$2, asMap(acc[x.$2])))),
            ]);
          }),
          if (played.length > _shownMatches + 1) Padding(padding: const EdgeInsets.only(top: 10), child: Center(child: OutlinedButton(onPressed: () => setState(() => _shownMatches += 10), child: const Text('Show more matches')))),
        ],
      ],
      'favorites': [
        if (fav.isNotEmpty) ...[
          DeckTitle('FAVORITE SKINS', icon: Icons.star_border, color: VColors.gold, sub: '${fav.length} favorite${fav.length == 1 ? '' : 's'}'),
          _strip(158, 214, [for (final x in fav.take(14)) ItemCard(x, line: _priceOf(x))]),
        ],
      ],
      'skins': [
        if (best.isNotEmpty) ...[
          const DeckTitle('BEST SKINS', icon: Icons.diamond_outlined, color: VColor(0xFF4FB8E8), sub: 'The most expensive ones'),
          _strip(several ? 174 : 158, 214, [for (final x in best.take(14)) ItemCard(x, line: _priceOf(x), note: several ? 'On ${owners[x]!.join(', ')}' : '')]),
        ],
      ],
      'cards': [
        if (topCards.isNotEmpty) ...[
          const DeckTitle('BEST CARDS', icon: Icons.style_outlined, color: VColors.violet, sub: 'Worth the most WishCoins'),
          _strip(204, 146, [for (final (i, it) in topCards.indexed) CollectCard(item: it, count: have[it.id] ?? 0, onTap: () => openCardViewer(context, topCards, i, counts: have, owner: _isMe(s) ? '' : _name(s, d), who: _isMe(s) ? '' : '${d['username'] ?? ''}'))]),
        ],
      ],
    };
    final shown = [for (final b in layout.shownBlocks) if (parts[b]?.isNotEmpty ?? false) b];
    return [
      for (final a in ended)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: VColors.amber.withValues(alpha: 0.12),
            shape: cutShape(cut: 10, side: BorderSide(color: VColors.amber.withValues(alpha: 0.6))),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => riotSignIn(context, newAccount: true),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  const Icon(Icons.lock_clock_outlined, color: VColors.amber),
                  const SizedBox(width: 12),
                  Expanded(child: Text('${a.riotId} needs you to sign in again. Until then it shows what was saved last.', style: VText.b(14, weight: FontWeight.w700))),
                  const Icon(Icons.chevron_right, color: VColors.amber),
                ]),
              ),
            ),
          ),
        ),
      if (_isMe(s) && several) RefreshAccounts(onDone: () => s.cloud.syncNow().then((_) => _load(), onError: (_) {})),
      if (shown.isEmpty) _Message(icon: Icons.view_agenda_outlined, title: 'Nothing on this tab', text: _isMe(s) ? 'Its sections are hidden or still empty. Edit profile brings them back.' : 'Its owner keeps it empty.'),
      for (final (i, b) in shown.indexed) ...[if (i > 0) SizedBox(height: b == 'ranks' && shown[i - 1] == 'totals' ? 9 : 20), ...parts[b]!],
      // 39.0: the matches you and a friend were both in.
      if (!_isMe(s) && !widget.preview && riots.isNotEmpty) PlayedTogether(theirs: riots, name: _name(s, d)),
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
                if (await confirm(context, title: 'Remove friend?', message: '$n and you stop being VALOWISH friends. You can send a new request any time.', ok: 'Remove', danger: true)) await _do(() => f.remove(u).then((_) => null), 'Friend removed');
              },
              icon: const Icon(Icons.check, size: 18),
              label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Friends', maxLines: 1)),
            );
          }
          if (f.isSent(u)) {
            return OutlinedButton.icon(
              onPressed: () async {
                if (await confirm(context, title: 'Take back the request?', message: '$n won\'t see your friend request anymore.', ok: 'Take it back')) await _do(() => f.remove(u).then((_) => null), 'Request taken back');
              },
              icon: const Icon(Icons.schedule, size: 18),
              label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Request sent', maxLines: 1)),
            );
          }
          if (f.isIncoming(u)) {
            return Wrap(spacing: 8, children: [
              FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: Colors.black), onPressed: () => _do(() => f.answer(u, true).then((_) => null), 'You and $n are friends now'), icon: const Icon(Icons.check, size: 18), label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Accept', maxLines: 1))),
              OutlinedButton(onPressed: () => _do(() => f.answer(u, false).then((_) => null)), child: const Text('Deny')),
            ]);
          }
          return FilledButton.icon(
            onPressed: () => f.signedIn ? _do(() => f.send(u)) : toast(context, 'Log in to your VALOWISH account to add friends.'),
            icon: const Icon(Icons.person_add_alt_1, size: 18),
            label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Add friend', maxLines: 1)),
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
      'blocked' => '${nameOf(u)} isn\'t taking requests.',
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
  openProfile(context, q['collector'] != null ? link.toLowerCase() : link, tab: kTabIcons.containsKey(tab) ? tab : '', focus: q['riot'] ?? '');
}
