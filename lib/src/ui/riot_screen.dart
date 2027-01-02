// VALOWISH 36.0: the Riot tab: everything of the Riot account you have open.
// Your info, stats, matches and rank, and its friends, chats, requests and mail.
import 'package:flutter/material.dart';

import '../data/tab_layout.dart';
import '../riot/riot_chat.dart';
import 'icons.dart';
import 'page_tabs.dart';
import 'profile_screen.dart';
import 'profiles.dart' show riotLive;
import 'riot_screens.dart' show riotSignIn;
import 'social_screen.dart';
import 'tab_host.dart';
import 'theme.dart';
import 'widgets.dart';

/// Opens one of the Riot tabs from elsewhere (a tapped message).
final ValueNotifier<String?> riotTabGo = ValueNotifier(null);

/// Unread chats and friend requests of the open Riot account.
int riotWaiting() => RiotChat.instance.unreadTotal + RiotChat.instance.requests.length;

const _short = {'myinfo': 'My info', 'riot': 'Riot page', 'stats': 'Stats', 'advanced': 'Advanced', 'tools': 'Rank', 'friends': 'Friends', 'find': 'Find', 'accounts': 'Accounts', 'servers': 'Servers'};

/// These are about an account; the others work without one.
const _needs = {'myinfo', 'riot', 'stats', 'advanced', 'matches', 'tools', 'friends', 'inbox', 'requests', 'mail'};
const _chat = {'friends', 'inbox', 'requests', 'find', 'mail'};

class RiotScreen extends StatefulWidget {
  const RiotScreen({super.key, this.visible = true, this.only});

  /// Just this tab, shown on another page.
  final String? only;
  final bool visible;
  @override
  State<RiotScreen> createState() => _RiotScreenState();
}

class _RiotScreenState extends State<RiotScreen> {
  late String tab = widget.only ?? TabLayout.start('Riot', 'myinfo');

  void _go() {
    final t = riotTabGo.value;
    if (t == null) return;
    riotTabGo.value = null;
    if (mounted) setState(() => tab = t);
  }

  @override
  void initState() {
    super.initState();
    if (widget.only != null) return;
    riotTabGo.addListener(_go);
    WidgetsBinding.instance.addPostFrameCallback((_) => _go());
  }

  @override
  void dispose() {
    riotTabGo.removeListener(_go);
    super.dispose();
  }

  Widget _body(AppScope s) {
    if (tab.contains(':')) return TabHost(tab);
    if (s.data.riotProfiles.isEmpty && s.riot.accounts.isEmpty && _needs.contains(tab)) return const _AddRiot();
    if (_chat.contains(tab)) return SocialScreen(tab, visible: widget.visible);
    return ProfileScreen(tab, visible: widget.visible, onOpenMatches: widget.only != null ? null : () => setState(() => tab = 'matches'));
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        if (widget.only != null) return _body(s);
        return ListenableBuilder(
          listenable: RiotChat.instance,
          builder: (context, _) {
            final c = RiotChat.instance;
            final tabs = TabLayout.arrange<TabInfo>(context, 'Riot', [
              for (final t in TabLayout.catalog['Riot']!)
                if (t.id != 'riot' || riotLive(s)) t,
            ], (t) => t, make: (t) => t);
            if (!tabs.any((t) => t.id == tab)) tab = tabs.firstOrNull?.id ?? 'myinfo';
            return TabbedPage(
              page: 'Riot',
              tabs: [
                for (final t in tabs)
                  (id: t.id, label: _short[t.id] ?? t.label, icon: t.icon, count: t.id == 'inbox' ? c.unreadTotal : t.id == 'requests' ? c.requests.length : 0),
              ],
              tab: tab,
              onTab: (id) => setState(() => tab = id),
              child: _body(s),
            );
          },
        );
      });
}

class _AddRiot extends StatelessWidget {
  const _AddRiot();
  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 150),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const VIcon(VGlyph.riot, size: 58, color: VColors.red, active: true),
              const SizedBox(height: 16),
              Text('Add your Riot account', textAlign: TextAlign.center, style: VText.d(30, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text('See your rank, matches and stats here, chat with your Riot friends, and get your real store. You can add as many accounts as you have.', textAlign: TextAlign.center, style: VText.b(15, color: VColors.muted)),
              const SizedBox(height: 20),
              FilledButton.icon(
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16)),
                onPressed: () => riotSignIn(context, newAccount: true),
                icon: const Icon(Icons.person_add_alt_1, size: 20),
                label: Text('Add Riot account', style: VText.d(17, weight: FontWeight.w900, color: Colors.white)),
              ),
            ]),
          ),
        ),
      );
}
