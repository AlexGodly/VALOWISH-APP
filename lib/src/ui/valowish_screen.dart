// VALOWISH 36.0: the VALOWISH tab: your profile, friends, notifications, party
// and badges.
import 'package:flutter/material.dart';

import '../data/notices.dart';
import '../data/perf.dart' show minigamesOn;
import '../data/tab_layout.dart';
import '../data/vw_friends.dart';
import 'admin_screen.dart' show BadgesView;
import 'card_shop.dart' show CardCollection, pagePad;
import 'friends_list.dart';
import 'leaderboards.dart' show LeaderboardsScreen;
import 'market_tab.dart' show MarketTab;
import 'multiplayer_screen.dart' show MultiplayerScreen;
import 'notices_screen.dart' show NoticesScreen;
import 'page_tabs.dart';
import 'person.dart' show bgOf;
import 'profile_page.dart';
import 'profile_picture.dart' show PicArt, myBackground, myPicture;
import 'profile_screen.dart' show AccountScreen;
import 'profiles.dart' show valowishName;
import 'shell_tabs.dart';
import 'tab_host.dart';
import 'theme.dart';
import 'top_plates.dart';
import 'widgets.dart';

/// Opens one of the VALOWISH tabs from elsewhere.
final ValueNotifier<String?> valowishTabGo = ValueNotifier(null);

const kValowishPage = 7;

/// Your profile, from the top bar.
void openValowish(BuildContext context, [String tab = 'profile']) {
  valowishTabGo.value = tab;
  shellGo.value = kValowishPage;
}

class ValowishScreen extends StatefulWidget {
  const ValowishScreen({super.key, this.only});

  /// Just this tab, shown on another page.
  final String? only;
  @override
  State<ValowishScreen> createState() => _ValowishScreenState();
}

class _ValowishScreenState extends State<ValowishScreen> {
  late String tab = widget.only ?? TabLayout.start('VALOWISH', 'profile');

  void _go() {
    final t = valowishTabGo.value;
    if (t == null) return;
    valowishTabGo.value = null;
    if (mounted) setState(() => tab = t);
  }

  @override
  void initState() {
    super.initState();
    if (widget.only != null) return;
    valowishTabGo.addListener(_go);
    WidgetsBinding.instance.addPostFrameCallback((_) => _go());
  }

  @override
  void dispose() {
    valowishTabGo.removeListener(_go);
    super.dispose();
  }

  Widget _body(BuildContext context, AppScope s) {
    if (tab.contains(':')) return TabHost(tab);
    if (s.cloud.user == null || s.cloud.username.isEmpty) return const _LogIn();
    return switch (tab) {
      'friends' => ListView(
          key: const PageStorageKey('vw friends'),
          padding: pagePad(context, top: 14, bottom: ShellTabs.bottom(context) ? 180 : 60),
          children: const [ValowishFriendsView()],
        ),
      'notifications' => const NoticesScreen(embedded: true),
      'party' when minigamesOn() => const MultiplayerScreen(embedded: true),
      'badges' => const BadgesView(),
      'boards' => const LeaderboardsScreen(embedded: true),
      'cards' when minigamesOn() => const CardCollection(embedded: true),
      'market' when minigamesOn() => const MarketTab(),
      _ => ProfilePage(key: ValueKey('me ${s.cloud.username}'), link: s.cloud.username, embedded: true),
    };
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        if (widget.only != null) return _body(context, s);
        return ListenableBuilder(
          listenable: Listenable.merge([Notices.instance, VwFriends.instance]),
          builder: (context, _) {
            final tabs = TabLayout.arrange<TabInfo>(context, 'VALOWISH', [
              for (final t in TabLayout.catalog['VALOWISH']!)
                if (!const ['party', 'cards', 'market'].contains(t.id) || minigamesOn()) t,
            ], (t) => t, make: (t) => t);
            if (!tabs.any((t) => t.id == tab)) tab = tabs.firstOrNull?.id ?? 'profile';
            return TabbedPage(
              page: 'VALOWISH',
              tabs: [
                for (final t in tabs)
                  (id: t.id, label: t.label, icon: t.icon, count: t.id == 'notifications' ? Notices.instance.unread() : t.id == 'friends' && Notices.instance.ready ? VwFriends.instance.incoming.length : 0),
              ],
              tab: tab,
              onTab: (id) => setState(() => tab = id),
              child: _body(context, s),
            );
          },
        );
      });
}

class _LogIn extends StatelessWidget {
  const _LogIn();
  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 150),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.asset('assets/branding/valowish-mark-256.png', width: 74, filterQuality: FilterQuality.medium),
              const SizedBox(height: 16),
              Text('Your VALOWISH profile', textAlign: TextAlign.center, style: VText.d(30, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text('One profile with all your Riot accounts and your card collection, friends to trade and play with, and your data on every device. It\'s free.', textAlign: TextAlign.center, style: VText.b(15, color: VColors.muted)),
              const SizedBox(height: 20),
              FilledButton(
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16)),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen())),
                child: Text('Log in or create an account', style: VText.d(17, weight: FontWeight.w900, color: Colors.white)),
              ),
            ]),
          ),
        ),
      );
}

/// The top bar's VALOWISH part: your picture, and your name where it fits.
class ValowishChip extends StatelessWidget {
  const ValowishChip({super.key, required this.name});
  final bool name;
  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final on = s.cloud.user != null && s.cloud.username.isNotEmpty;
        final h = MediaQuery.sizeOf(context).width < 420 ? 44.0 : 56.0;
        // 42.0: your background, or the W while you have none.
        final bg = on ? myBackground(s) : '';
        return Tooltip(
          message: on ? 'My VALOWISH profile' : 'Log in to VALOWISH',
          child: TopPlate(
            left: true,
            height: h,
            accent: VColors.gold,
            tint: const Color(0xFF3A2F63),
            onTap: () => openValowish(context),
            art: bg.isNotEmpty
                ? IgnorePointer(child: bgOf(context, bg))
                : Align(alignment: const Alignment(0.8, 0), child: Opacity(opacity: 0.3, child: Image.asset('assets/branding/valowish-mark-256.png', height: h * 0.9, color: Colors.white, filterQuality: FilterQuality.medium))),
            child: Padding(
              padding: EdgeInsets.fromLTRB(h * 0.15, 0, plateSlant(h) + (name ? 14 : 4), 0),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                PlatePic(
                  size: h * 0.74,
                  color: VColors.gold,
                  child: on ? PicArt(pfp: myPicture(s), fallback: const Icon(Icons.person, color: Colors.white70)) : const Padding(padding: EdgeInsets.all(8), child: FittedBox(child: Icon(Icons.person_outline, color: Colors.white70))),
                ),
                if (name) ...[
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220, minWidth: 96),
                    child: Text((on ? valowishName(s) : 'Log in').toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(23, weight: FontWeight.w900, spacing: 0.5, color: Colors.white).copyWith(shadows: kPlateShadow)),
                  ),
                ],
              ]),
            ),
          ),
        );
      });
}
