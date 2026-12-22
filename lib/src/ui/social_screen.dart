// Social (7.0): a main tab for Friends, Inbox, friend Requests, Riot Messages
// and VALOWISH friends. VALOWISH friends are added by username, and their full
// profile opens right here — the same page as their website link, showing only
// what they chose to share.
import 'package:flutter/material.dart';

import '../data/json_util.dart';
import '../data/share_profile.dart';
import '../riot/riot_chat.dart';
import 'dart:async';

import '../config.dart' show kWebsiteUrl;
import 'friends_screen.dart';
import 'player_profile.dart' show openMyProfile;
import 'shared_profile_view.dart';
import 'shell_tabs.dart';
import 'mailbox_screen.dart';
import 'net_image.dart';
import 'share_profile_screen.dart' show openShareProfile;
import 'profiles.dart' show RiotNeeded;
import 'find_player.dart' show showFindPlayer;
import 'theme.dart';
import 'widgets.dart';

class SocialScreen extends StatefulWidget {
  const SocialScreen({super.key, required this.visible});
  final bool visible;
  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends State<SocialScreen> {
  String tab = 'friends';

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final riot = s.riot.active != null && !s.riot.active!.needsSignIn;
      return ListenableBuilder(
        listenable: RiotChat.instance,
        builder: (context, _) {
          final c = RiotChat.instance;
          final tabs = [
            ('friends', 'Friends', Icons.people_alt_outlined, 0),
            ('inbox', 'Inbox', Icons.forum_outlined, c.unreadTotal),
            ('requests', 'Requests', Icons.person_add_alt_1, c.requests.length),
            ('mail', 'Riot Mail', Icons.mail_outline, 0),
            ('valowish', 'VALOWISH', null, 0),
          ];
          final needsRiot = tab != 'valowish';
          // Phones: the sub tabs sit above the dock while Social is open (8.3).
          final bottom = ShellTabs.bottom(context);
          if (widget.visible) {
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
                                ? Image.asset('assets/branding/valowish-mark-256.png', width: 20, height: 20, color: tab == t.$1 ? Colors.white : VColors.muted, colorBlendMode: BlendMode.srcIn)
                                : Icon(t.$3, size: 20, color: tab == t.$1 ? Colors.white : VColors.muted),
                            if (t.$4 > 0)
                              Positioned(
                                right: -10,
                                top: -6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  decoration: ShapeDecoration(color: tab == t.$1 ? Colors.white : VColors.red, shape: cutShape(cut: 3)),
                                  child: Text('${t.$4}', style: VText.b(9, weight: FontWeight.w800, color: tab == t.$1 ? VColors.red : Colors.white)),
                                ),
                              ),
                          ]),
                          const SizedBox(height: 3),
                          FittedBox(child: Text(t.$2.toUpperCase(), maxLines: 1, style: VText.d(12, weight: FontWeight.w800, color: tab == t.$1 ? Colors.white : VColors.muted))),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          );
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
              child: ScreenTitle('Social',
                  eyebrow: 'friends · chat · messages',
                  trailing: OutlinedButton.icon(onPressed: () => showFindPlayer(context), icon: const Icon(Icons.person_search, size: 18), label: const Text('FIND A PLAYER'))),
            ),
            if (!bottom) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: bar),
            Expanded(child: ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, bottom ? 180 : 60), children: body)),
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
  String q = '';
  List<Map>? results;
  bool searching = false;
  Timer? _deb;

  List<String> _list(AppScope s) => [for (final x in asList(s.data.root['vwFriends'])) '$x'];

  void _save(AppScope s, List<String> l) {
    s.data.root['vwFriends'] = l;
    s.data.save();
    setState(() {});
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
    super.dispose();
  }

  Widget _userRow(AppScope s, String u, {Map? info, required bool added}) {
    final card = '${info?['card'] ?? ''}'.isEmpty ? null : s.catalog.item('playercards:${'${info!['card']}'.toLowerCase()}');
    final l = _list(s);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: VColors.panel,
        shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openProfileLink(context, u),
          child: Stack(children: [
            if (card != null && card.known && card.hero.isNotEmpty) Positioned.fill(child: Opacity(opacity: 0.25, child: webImage(card.hero, fit: BoxFit.cover))),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                SizedBox(
                  width: 44,
                  height: 44,
                  child: card != null && card.known && card.small.isNotEmpty
                      ? webImage(card.small, fit: BoxFit.cover)
                      : Container(color: VColors.red, alignment: Alignment.center, child: Text(u[0].toUpperCase(), style: VText.d(20, weight: FontWeight.w900, color: Colors.white))),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('@$u', style: VText.b(14, weight: FontWeight.w800)),
                    Text(
                        [if ('${info?['name'] ?? ''}'.isNotEmpty) '${info!['name']}', if ((info?['accounts'] as num? ?? 0) > 0) '${info!['accounts']} Riot account${info['accounts'] == 1 ? '' : 's'}', 'Tap to open their profile'].join(' · '),
                        style: VText.b(11, color: VColors.muted)),
                  ]),
                ),
                if (added)
                  IconButton(tooltip: 'Remove', icon: const Icon(Icons.close, size: 18, color: VColors.muted), onPressed: () => _save(s, [for (final x in l) if (x != u) x]))
                else if (s.cloud.user != null && u != s.cloud.username.toLowerCase())
                  FilledButton(onPressed: () => _save(s, [...l, u]), child: const Text('ADD')),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = _list(s);
    final sh = shareOf(s.data);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('YOUR PAGE', style: VText.d(20, weight: FontWeight.w900)),
          const SizedBox(height: 4),
          Muted(
              sh['on'] == true
                  ? (sh['byName'] == true ? 'Anyone can find you by your username @${s.cloud.username} and at ${kWebsiteUrl}gamer/${s.cloud.username}.' : 'Your page uses a random link: people can\'t find you by username. Choose "My username" in Share profile.')
                  : 'Your page is off: nobody can see your profile. Turn it on in Share profile.',
              size: 12),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: () => openShareProfile(context), icon: const Icon(Icons.tune, size: 16), label: const Text('SHARE SETTINGS')),
            if (sh['on'] == true)
              FilledButton.icon(
                onPressed: () => openMyProfile(context),
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: const Text('VIEW MY PAGE'),
              ),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      TextField(
        onChanged: _search,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.person_search),
          hintText: 'Search VALOWISH users by username',
          isDense: true,
          suffixIcon: searching ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))) : null,
        ),
      ),
      const SizedBox(height: 4),
      const Muted('Only people whose link is their username show up.', size: 10),
      if (results != null) ...[
        const SizedBox(height: 10),
        Text('RESULTS ${results!.length}', style: VText.d(16, weight: FontWeight.w900)),
        const SizedBox(height: 6),
        if (results!.isEmpty) Muted('Nobody found for "$q".', size: 12),
        for (final r in results!) _userRow(s, '${r['username']}', info: r, added: l.contains('${r['username']}')),
        if (q.length >= 3 && !results!.any((r) => r['username'] == q) && s.cloud.user != null && !l.contains(q))
          TextButton.icon(onPressed: () => _save(s, [...l, q]), icon: const Icon(Icons.person_add_alt_1, size: 16), label: Text('ADD @$q ANYWAY')),
      ],
      if (s.cloud.user == null) const Padding(padding: EdgeInsets.only(top: 6), child: Muted('Log in to your VALOWISH account to add friends.', size: 11)),
      const SizedBox(height: 12),
      Text('VALOWISH FRIENDS ${l.length}', style: VText.d(18, weight: FontWeight.w900)),
      const SizedBox(height: 6),
      if (l.isEmpty) const Muted('Search above and add friends who use VALOWISH to see their collection, store, loadouts and lists, if they share them.', size: 12),
      for (final u in l) _userRow(s, u, added: true),
    ]);
  }
}
