// Social (7.0): a main tab for Friends, Inbox, friend Requests, Riot Messages
// and VALOWISH friends. VALOWISH friends are added by username, and their full
// profile opens right here — the same page as their website link, showing only
// what they chose to share.
import 'package:flutter/material.dart';

import '../data/tab_layout.dart';
import '../data/json_util.dart';
import '../data/share_profile.dart';
import '../riot/riot_chat.dart';
import 'dart:async';

import '../config.dart' show kWebsiteUrl;
import 'friends_screen.dart';
import 'player_profile.dart' show openMyProfile;
import 'shared_profile_view.dart';
import 'shell_tabs.dart';
import '../data/perf.dart' show minigamesOn;
import 'collectors.dart' show CollectorProfile;
import 'tab_host.dart';
import 'mailbox_screen.dart';
import 'net_image.dart';
import 'share_profile_screen.dart' show openShareProfile;
import 'profiles.dart' show RiotNeeded;
import 'find_player.dart' show FindPlayerScreen;
import 'profile_picture.dart' show MyPictureCard, PicArt, pictureArt;
import 'person.dart';
import 'cosmetics.dart' show TagChip;
import 'profile_screen.dart' show kMonthShort;
import '../data/vw_friends.dart';
import 'vw_badges.dart';
import 'theme.dart';
import 'widgets.dart';

class SocialScreen extends StatefulWidget {
  const SocialScreen({super.key, required this.visible, this.only});

  /// 34.0: just this tab, shown on another page.
  final String? only;
  final bool visible;
  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

/// Opens a Social sub tab from elsewhere (a tapped notification, 9.0).
final ValueNotifier<String?> socialTabGo = ValueNotifier(null);

class _SocialScreenState extends State<SocialScreen> {
  late String tab = widget.only ?? TabLayout.start('Social', 'friends');

  void _tabGo() {
    final t = socialTabGo.value;
    if (t == null) return;
    socialTabGo.value = null;
    if (mounted) setState(() => tab = t);
  }

  @override
  void initState() {
    super.initState();
    if (widget.only != null) return;
    socialTabGo.addListener(_tabGo);
    WidgetsBinding.instance.addPostFrameCallback((_) => _tabGo());
  }

  @override
  void dispose() {
    socialTabGo.removeListener(_tabGo);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final riot = s.riot.active != null && !s.riot.active!.needsSignIn;
      return ListenableBuilder(
        listenable: RiotChat.instance,
        builder: (context, _) {
          final c = RiotChat.instance;
          final tabs = TabLayout.arrange(context, 'Social', [
            ('friends', 'Friends', Icons.people_alt_outlined, 0),
            ('inbox', 'Inbox', Icons.forum_outlined, c.unreadTotal),
            ('requests', 'Requests', Icons.person_add_alt_1, c.requests.length),
            // Find a player sits right after Requests.
            ('find', 'Find', Icons.person_search, 0),
            ('mail', 'Riot Mail', Icons.mail_outline, 0),
            ('valowish', 'VALOWISH', null, 0),
          ], (t) => TabInfo(t.$1, t.$2, t.$3 ?? Icons.favorite_border), make: (t) => (t.id, t.label, t.icon, 0));
          if (tab.contains(':') && !tabs.any((t) => t.$1 == tab)) tab = tabs.first.$1;
          final needsRiot = tab != 'valowish' && tab != 'find' && !tab.contains(':');
          // Phones: the sub tabs sit above the dock while Social is open (8.3).
          final bottom = ShellTabs.bottom(context);
          if (widget.visible && widget.only == null) {
            ShellTabs.publish('Social', !bottom
                ? const []
                : [
                    TabRowSpec([
                      for (final t in tabs) TabEntry(t.$1, t.$2, t.$3 ?? Icons.public, count: t.$4 > 0 ? t.$4 : null, asset: t.$3 == null ? 'assets/branding/valowish-mark-256.png' : null),
                    ], tab, (id) => setState(() => tab = id)),
                  ]);
          }
          final bar = Container(
            padding: const EdgeInsets.all(3),
            decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line))),
            child: Row(children: [
              for (final t in tabs)
                Expanded(
                  child: Material(
                    color: Colors.transparent,
                    shape: cutShape(cut: 8),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => setState(() => tab = t.$1),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                        decoration: ShapeDecoration(color: tab == t.$1 ? VColors.red : Colors.transparent, shape: cutShape(cut: 8)),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Stack(clipBehavior: Clip.none, children: [
                            t.$3 == null
                                ? Image.asset('assets/branding/valowish-mark-256.png', width: 20, height: 20, color: tab == t.$1 ? VColors.white : VColors.muted, colorBlendMode: BlendMode.srcIn)
                                : Icon(t.$3, size: 20, color: tab == t.$1 ? VColors.white : VColors.muted),
                            if (t.$4 > 0)
                              Positioned(
                                right: -10,
                                top: -6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  decoration: ShapeDecoration(color: tab == t.$1 ? VColors.white : VColors.red, shape: cutShape(cut: 3)),
                                  child: Text('${t.$4}', style: VText.b(9, weight: FontWeight.w800, color: tab == t.$1 ? VColors.red : VColors.white)),
                                ),
                              ),
                          ]),
                          const SizedBox(height: 3),
                          FittedBox(child: Text(t.$2.toUpperCase(), maxLines: 1, style: VText.d(12, weight: FontWeight.w800, color: tab == t.$1 ? VColors.white : VColors.muted))),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          );
          if (tab.contains(':')) {
            final page = TabHost(tab);
            return bottom ? page : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: bar), Expanded(child: page)]);
          }
          final body = <Widget>[
            if (needsRiot && !riot)
              const RiotNeeded(title: 'Friends and chat', why: 'Your Riot friends, chats and Riot Messages come from your Riot account.')
            else
              switch (tab) {
                'inbox' => const InboxView(),
                'requests' => const RequestsView(),
                'mail' => const MailboxView(padding: EdgeInsets.zero, embedded: true),
                'valowish' => const ValowishFriendsView(),
                _ => const FriendsView(showMail: false),
              },
          ];
          // Desktop: the sub tabs stay at the top while the page scrolls.
          // Phones: they sit above the dock (published to the shell above).
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: ScreenTitle('Social', eyebrow: tab == 'find' ? 'find a player by riot id' : 'friends · chat · messages'),
            ),
            if (!bottom && widget.only == null) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: bar),
            Expanded(
              child: tab == 'find'
                  ? FindPlayerScreen(embedded: true, showTitle: false, bottomPad: bottom ? 180 : 60)
                  : ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, bottom ? 180 : 60), children: body),
            ),
          ]);
        },
      );
    });
  }
}

/// VALOWISH friends: people you follow by their VALOWISH username.
class ValowishFriendsView extends StatefulWidget {
  const ValowishFriendsView({super.key});
  @override
  State<ValowishFriendsView> createState() => _ValowishFriendsViewState();
}

class _ValowishFriendsViewState extends State<ValowishFriendsView> {
  Future<List<Map>>? _myBadges;
  String q = '';
  String tab = 'friends';
  List<Map>? results;
  bool searching = false;
  Timer? _deb;
  final busy = <String>{};

  VwFriends get vf => VwFriends.instance;

  @override
  void initState() {
    super.initState();
    vf.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) vf.load(force: true, migrateFrom: AppScope.of(context).data);
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _search(String v) {
    q = v.trim().toLowerCase().replaceFirst('@', '');
    _deb?.cancel();
    if (q.length < 2) {
      setState(() => results = null);
      return;
    }
    _deb = Timer(const Duration(milliseconds: 400), () async {
      setState(() => searching = true);
      try {
        final r = await searchValowishUsers(q);
        if (mounted) setState(() => results = r);
      } catch (_) {
        if (mounted) setState(() => results = const []);
      }
      if (mounted) setState(() => searching = false);
    });
  }

  @override
  void dispose() {
    _deb?.cancel();
    vf.removeListener(_changed);
    super.dispose();
  }

  Future<void> _act(String u, Future<void> Function() f) async {
    setState(() => busy.add(u));
    try {
      await f();
    } catch (_) {
      if (mounted) toast(context, 'That didn\'t go through. Check your connection and try again.');
    }
    if (mounted) setState(() => busy.remove(u));
  }

  Future<void> _send(String u) => _act(u, () async {
        final r = await vf.send(u);
        if (!mounted) return;
        toast(context, switch (r) {
          'accepted' => '@$u asked you first: you are now friends.',
          'missing' => 'No VALOWISH user is called @$u.',
          'self' => 'That\'s you.',
          'limit' => 'You have 200 requests waiting. Cancel some first.',
          'login' => 'Log in to your VALOWISH account first.',
          _ => 'Request sent to @$u.',
        });
      });

  /// One user: their picture (a Valorant player card), card banner behind, name and actions.
  Widget _userRow(AppScope s, Map info, String kind) {
    final u = '${info['username'] ?? ''}';
    final pfp = '${info['pfp'] ?? info['card'] ?? ''}'.toLowerCase();
    final card = pfp.isEmpty || pfp.contains(':') ? null : s.catalog.item('playercards:${pfp.split('@').first}');
    final art = pictureArt(s, pfp);
    final name = '${info['name'] ?? ''}';
    final since = DateTime.tryParse('${info['since'] ?? ''}');
    final working = busy.contains(u);
    Widget act(IconData i, String tip, VoidCallback f, {Color? c}) => IconButton(tooltip: tip, onPressed: working ? null : f, icon: Icon(i, size: 20, color: c ?? VColors.muted));
    final actions = <Widget>[
      if (working) const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))),
      if (!working && kind == 'incoming') ...[
        act(Icons.check_circle, 'Accept', () => _act(u, () => vf.answer(u, true)), c: VColors.green),
        act(Icons.cancel_outlined, 'Decline', () => _act(u, () => vf.answer(u, false))),
      ],
      if (!working && kind == 'sent') act(Icons.close, 'Cancel request', () => _act(u, () => vf.remove(u))),
      if (!working && kind == 'friends')
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert, color: VColors.muted),
          onSelected: (v) async {
            if (v == 'open') openPerson(context, u);
            if (v == 'remove' && await confirm(context, title: 'REMOVE @$u?', message: 'You stop being VALOWISH friends. You can send a new request any time.', ok: 'REMOVE', danger: true)) {
              await _act(u, () => vf.remove(u));
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'open', child: Text('Open profiles')),
            PopupMenuItem(value: 'remove', child: Text('Remove friend')),
          ],
        ),
      if (!working && kind == 'search' && vf.signedIn && u != s.cloud.username.toLowerCase())
        if (vf.isFriend(u))
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: TagChip('FRIENDS', color: VColors.green))
        else if (vf.isSent(u))
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: TagChip('SENT', color: VColors.gold))
        else if (vf.isIncoming(u))
          FilledButton(onPressed: () => _act(u, () => vf.answer(u, true)), child: const Text('ACCEPT'))
        else
          FilledButton.icon(onPressed: () => _send(u), icon: const Icon(Icons.person_add_alt_1, size: 16), label: const Text('ADD')),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: VColors.panel,
        shape: cutShape(cut: 8, side: BorderSide(color: kind == 'incoming' ? VColors.red.withValues(alpha: 0.6) : VColors.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openPerson(context, u),
          child: SizedBox(
            height: 66,
            child: Stack(children: [
              if (card != null && card.known && card.hero.isNotEmpty) Positioned.fill(child: Opacity(opacity: 0.32, child: webImage(card.hero, fit: BoxFit.cover))),
              Positioned.fill(
                child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.panel.withValues(alpha: 0.95), VColors.panel.withValues(alpha: 0.35)]))),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                child: Row(children: [
                  SizedBox(
                    width: 50,
                    height: 50,
                    child: art.isNotEmpty
                        ? CutClip(cut: 6, child: PicArt(pfp: pfp))
                        : Container(color: VColors.red, alignment: Alignment.center, child: Text(u.isEmpty ? '?' : u[0].toUpperCase(), style: VText.d(22, weight: FontWeight.w900, color: VColors.white))),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Flexible(child: Text(name.isNotEmpty ? name : '@$u', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(17, weight: FontWeight.w900))),
                        if (asList(info['badges']).isNotEmpty) ...[const SizedBox(width: 6), VwBadgeRow(data: {'badges': info['badges']}, compact: true)],
                      ]),
                      Text(
                        [
                          if (name.isNotEmpty) '@$u',
                          if (kind == 'incoming') 'WANTS TO BE FRIENDS',
                          if (kind == 'sent') 'WAITING FOR AN ANSWER',
                          if (kind == 'friends' && since != null) 'FRIENDS SINCE ${since.day} ${kMonthShort[since.month - 1].toUpperCase()} ${since.year}',
                          if (kind == 'search' && (info['accounts'] as num? ?? 0) > 0) '${info['accounts']} RIOT ACCOUNT${info['accounts'] == 1 ? '' : 'S'}',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VText.m(9, color: kind == 'incoming' ? VColors.red : VColors.muted, spacing: 1),
                      ),
                    ]),
                  ),
                  ...actions,
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final sh = shareOf(s.data);
    final lists = {'friends': vf.friends, 'incoming': vf.incoming, 'sent': vf.sent};
    final shown = lists[tab]!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const MyPictureCard(),
      const SizedBox(height: 8),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('YOUR PAGE', style: VText.d(20, weight: FontWeight.w900)),
          // 17.0: your own VALOWISH badges.
          if (vf.signedIn)
            FutureBuilder<List<Map>>(
              future: _myBadges ??= searchValowishUsers(s.cloud.username).catchError((_) => <Map>[]),
              builder: (context, snap) {
                final me = (snap.data ?? const <Map>[]).where((x) => '${x['username']}'.toLowerCase() == s.cloud.username.toLowerCase()).firstOrNull;
                if (me == null || asList(me['badges']).isEmpty) return const SizedBox.shrink();
                return Padding(padding: const EdgeInsets.only(top: 6), child: VwBadgeRow(data: {'badges': me['badges']}));
              },
            ),
          const SizedBox(height: 4),
          Muted(
              sh['on'] == true
                  ? (sh['byName'] == true ? 'Anyone can find you by your username @${s.cloud.username} and at ${kWebsiteUrl}gamer/${s.cloud.username}.' : 'Your page uses a random link: people can\'t find you by username. Choose "My username" in Share profile.')
                  : 'Your page is off: nobody can see your profile. Turn it on in Share profile.',
              size: 12),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            // 34.0: your collector profile from here too.
            if (vf.signedIn && minigamesOn()) FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: VColors.gold, foregroundColor: VColors.black),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectorProfile(username: s.cloud.username))),
              icon: const Icon(Icons.style_outlined, size: 16),
              label: const Text('MY COLLECTOR PROFILE'),
            ),
            OutlinedButton.icon(onPressed: () => openShareProfile(context), icon: const Icon(Icons.tune, size: 16), label: const Text('SHARE SETTINGS')),
            if (sh['on'] == true) FilledButton.icon(onPressed: () => openMyProfile(context), icon: const Icon(Icons.visibility_outlined, size: 16), label: const Text('VIEW MY PAGE')),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      if (!vf.signedIn)
        const Panel(accent: VColors.amber, child: Muted('Log in to your VALOWISH account to add friends, see requests and send yours.', size: 12))
      else ...[
        TextField(
          onChanged: _search,
          // 12.1: paste a VALOWISH link (/gamer/… or a Riot account's /riot/…) to open it.
          onSubmitted: (v) => openAnyProfileLink(context, v.trim()),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.person_search),
            hintText: 'Search VALOWISH users, or paste a link',
            isDense: true,
            suffixIcon: searching ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))) : null,
          ),
        ),
        const SizedBox(height: 4),
        const Muted('Search lists people whose link is their username. You can also send a request to an exact username.', size: 10),
        if (results != null) ...[
          const SizedBox(height: 10),
          Text('RESULTS ${results!.length}', style: VText.d(16, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          if (results!.isEmpty) Muted('Nobody found for "$q".', size: 12),
          for (final r in results!) _userRow(s, r, 'search'),
          if (q.length >= 3 && !results!.any((r) => r['username'] == q) && !vf.isFriend(q) && !vf.isSent(q))
            TextButton.icon(onPressed: () => _send(q), icon: const Icon(Icons.person_add_alt_1, size: 16), label: Text('SEND A REQUEST TO @$q')),
        ],
        const SizedBox(height: 12),
        CutTabs(
          tabs: [
            ('friends', 'FRIENDS · ${vf.friends.length}'),
            ('incoming', 'INCOMING · ${vf.incoming.length}'),
            ('sent', 'SENT · ${vf.sent.length}'),
          ],
          value: tab,
          onChanged: (v) => setState(() => tab = v),
        ),
        const SizedBox(height: 8),
        if (vf.error != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(vf.error!, style: VText.b(12, color: VColors.amber))),
        if (vf.loading && !vf.loaded) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
        if (vf.loaded && shown.isEmpty)
          Muted(
              switch (tab) {
                'incoming' => 'No requests right now. When someone adds you, they show here.',
                'sent' => 'Requests you send wait here until they answer.',
                _ => 'Search above and add friends who use VALOWISH to see their collection, store, loadouts and lists, if they share them.',
              },
              size: 12),
        for (final m in shown) _userRow(s, m, tab),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(onPressed: vf.loading ? null : () => vf.load(force: true), icon: const Icon(Icons.refresh, size: 16), label: const Text('REFRESH')),
        ),
      ],
    ]);
  }
}
