// VALOWISH 36.0: the VALOWISH tab: your profile, friends, notifications, party
// and badges.
import 'package:flutter/material.dart';

import '../data/notices.dart';
import '../data/perf.dart' show minigamesOn;
import '../data/tab_layout.dart';
import '../data/vw_friends.dart';
import 'admin_screen.dart' show BadgesView;
import 'collectors.dart' show collectorPic;
import 'friends_list.dart';
import 'multiplayer_screen.dart' show MultiplayerScreen;
import 'notices_screen.dart' show NoticesScreen;
import 'page_tabs.dart';
import 'profile_page.dart';
import 'profile_picture.dart' show myPicture;
import 'profile_screen.dart' show AccountScreen;
import 'profiles.dart' show valowishName;
import 'shell_tabs.dart';
import 'tab_host.dart';
import 'theme.dart';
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
    final wide = MediaQuery.sizeOf(context).width;
    return switch (tab) {
      'friends' => ListView(
          key: const PageStorageKey('vw friends'),
          padding: EdgeInsets.fromLTRB(wide > 900 ? (wide - 860) / 2 : 16, 14, wide > 900 ? (wide - 860) / 2 : 16, ShellTabs.bottom(context) ? 180 : 60),
          children: const [ValowishFriendsView()],
        ),
      'notifications' => const NoticesScreen(embedded: true),
      'party' when minigamesOn() => const MultiplayerScreen(embedded: true),
      'badges' => const BadgesView(),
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
                if (t.id != 'party' || minigamesOn()) t,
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
                child: Text('LOG IN OR CREATE AN ACCOUNT', style: VText.d(17, weight: FontWeight.w900, color: Colors.white)),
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
        final h = MediaQuery.sizeOf(context).width < 420 ? 44.0 : 50.0;
        return Tooltip(
          message: on ? 'My VALOWISH profile' : 'Log in to VALOWISH',
          child: Material(
            color: name ? VColors.panel : Colors.transparent,
            shape: cutShape(cut: 10, side: name ? BorderSide(color: VColors.gold.withValues(alpha: 0.7), width: 1.2) : BorderSide.none),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => openValowish(context),
              child: SizedBox(
                height: h,
                child: Padding(
                  padding: name ? const EdgeInsets.fromLTRB(4, 4, 13, 4) : EdgeInsets.zero,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (on)
                      collectorPic(s, myPicture(s), size: name ? h - 8 : h - 2, border: VColors.gold)
                    else
                      Container(
                        width: name ? h - 8 : h - 2,
                        height: name ? h - 8 : h - 2,
                        padding: const EdgeInsets.all(9),
                        decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 8, side: const BorderSide(color: VColors.lineHi))),
                        child: const FittedBox(child: Icon(Icons.person_outline, color: VColors.muted)),
                      ),
                    if (name) ...[
                      const SizedBox(width: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 190),
                        child: Text(on ? valowishName(s) : 'Log in', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(19, weight: FontWeight.w900)),
                      ),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        );
      });
}
