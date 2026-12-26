import 'dart:math' as math;
import 'playbook_screen.dart' show openPlaybookStartLink;
import 'minigames_extra.dart' show openTasteFromStartLink;
import 'skin_cup.dart' show openCupFromStartLink;
import 'card_market.dart' show openCollectorFromStartLink;
import 'share_links.dart' show openShareFromStartLink;
import 'admin_screen.dart' show AdminState, openAdmin;
import 'card_shop.dart' show autoClaimMatches;
import '../config.dart';
import 'dart:async' show Timer;
import '../data/minigames.dart' show MiniStats;
import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import '../data/perf.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:shared_preferences/shared_preferences.dart';
import '../platform/background_service.dart';
import '../platform/chat_watch.dart';
import '../platform/discord_rpc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/store_prefs.dart';
import '../platform/notifications.dart';
import '../riot/instalocker.dart';
import '../riot/live_match.dart' show LiveWatch;
import '../platform/crash_log.dart';
import '../platform/updater.dart';

import 'battlepass_screen.dart';
import 'refresh.dart';
import 'wordmark.dart';
import 'collection_screen.dart';
import 'discover_screen.dart';
import 'icons.dart';
import 'live_screen.dart';
import 'plan_screen.dart';
import 'profile_screen.dart';
import 'profiles.dart';
import 'settings_screen.dart';
import 'social_screen.dart';
import 'friends_screen.dart' show ChatScreen;
import '../riot/riot_chat.dart';
import 'shell_tabs.dart';
import 'minigames_screen.dart' show MinigamesScreen;
import 'store_tabs.dart';
import 'theme.dart';
import 'welcome_screen.dart';
import 'widgets.dart';

/// Store · Live · Battle Pass · Collection · Plan · Profile, with Settings top right.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  LiveWatch? _watch;
  bool _fg = true;

  /// Match found while you are on another tab: jump to Live and/or notify.
  void _syncWatch() {
    if (!mounted) return;
    final s = AppScope.of(context);
    final p = StorePrefs.instance;
    final insta = Instalocker.active;
    // The Instalocker watches on every tab; open-game and notification only off the Live tab.
    final want = _fg && riotLive(s) && p.on('live.autoDetect') && (insta || (index != 1 && (p.on('live.openGame') || p.on('live.notify'))));
    if (!want) {
      _watch?.stop();
      return;
    }
    _watch ??= LiveWatch(s.riot, onMatch: (id) async {
      if (!mounted) return;
      final sc = AppScope.of(context);
      if (Instalocker.active) {
        try {
          final agent = await Instalocker.run(sc.riot.client, sc.riot.active!, id);
          if (agent != null && mounted) toast(context, 'Instalocker: ${sc.content.named('agents', agent)?.name ?? 'agent'} ${StorePrefs.instance.on('insta.lock') ? 'locked' : 'picked'}');
        } catch (e) {
          if (mounted) toast(context, 'Instalocker: $e');
        }
      }
      if (!mounted) return;
      if (StorePrefs.instance.on('live.notify') && index != 1) AppNotifications.instance.show('match', 'Match found', 'Agent select has started. Open Live to see the lobby.', force: true);
      if (StorePrefs.instance.on('live.openGame') && index != 1) _go(1);
    });
    _watch!.start(fast: insta);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _fg = state == AppLifecycleState.resumed;
    // 9.0: the open chat never notifies while you're looking at it.
    ChatWatch.instance.appVisible = _fg;
    BackgroundService.screen(visible: _fg, account: ChatWatch.instance.openAccount, friend: ChatWatch.instance.openFriend);
    _syncWatch();
  }

  int index = 0;
  bool dockHidden = false;

  void _shellGo() {
    final i = shellGo.value;
    if (i == null || i < 0 || i >= _shown.length) return;
    shellGo.value = null;
    _go(i);
  }
  bool accountNoteHidden = false;

  /// 9.0: a tapped message or friend notification opens that account's chat.
  Future<void> _tapped() async {
    final t = AppNotifications.tapped.value;
    if (t == null || !mounted) return;
    AppNotifications.tapped.value = null;
    final parts = t.split(':');
    if (parts.length < 3 || (parts[0] != 'chat' && parts[0] != 'friend')) return;
    final s = AppScope.of(context);
    final acc = parts[1], friend = parts[2];
    if (acc.isNotEmpty && s.riot.active?.puuid != acc && s.riot.accounts.any((a) => a.puuid == acc)) await activateProfile(s, acc);
    if (!mounted) return;
    socialTabGo.value = parts[0] == 'chat' ? 'inbox' : 'friends';
    _go(_tabs.indexWhere((x) => x.$2 == 'Social'));
    if (parts[0] != 'chat') return;
    // Open the conversation once the chat for that account knows the friend.
    final c = RiotChat.instance;
    if (!c.connected && !c.connecting && s.riot.active != null) c.connect(s.riot.client, s.riot.active!);
    for (var i = 0; i < 30 && mounted; i++) {
      final f = c.friends[friend];
      if (c.connected && c.forPuuid == acc && f != null) {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChatScreen(friend: f)));
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  /// "Only on this device" can be hidden for a week; it comes back until there's an account.
  /// Hide the "no account" note for a while, or for good (-1). Settings can bring it back.
  Future<void> _hideAccountNote() async {
    final days = await showModalBottomSheet<int>(
      context: context,
      builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const ListTile(title: Text('HIDE THIS NOTE', style: TextStyle(fontWeight: FontWeight.w800))),
        ListTile(leading: const Icon(Icons.today), title: const Text('Remind me in 1 day'), onTap: () => Navigator.pop(c, 1)),
        ListTile(leading: const Icon(Icons.date_range), title: const Text('Remind me in 1 week'), onTap: () => Navigator.pop(c, 7)),
        ListTile(leading: const Icon(Icons.calendar_month), title: const Text('Remind me in 1 month'), onTap: () => Navigator.pop(c, 30)),
        ListTile(leading: const Icon(Icons.block), title: const Text('Don\'t show again'), subtitle: const Text('You can turn it back on in Settings'),
            onTap: () => Navigator.pop(c, -1)),
      ])),
    );
    if (days == null) return;
    setState(() => accountNoteHidden = true);
    final p = await SharedPreferences.getInstance();
    await p.setInt('valowish_account_note_until', days < 0 ? 8640000000000000 : DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch);
  }

  static const _tabs = [
    (VGlyph.store, 'Store'),
    (VGlyph.live, 'Live'),
    (VGlyph.battlepass, 'Battle Pass'),
    (VGlyph.collection, 'Collection'),
    (VGlyph.discover, 'Discover'),
    (VGlyph.plan, 'Plan'),
    (VGlyph.profile, 'Profile'),
    (VGlyph.social, 'Social'),
  ];
  /// 19.1: Minigames has its own tab at the end while Minigames are on.
  List<(VGlyph, String)> get _shown => [..._tabs, if (minigamesOn()) (VGlyph.minigames, 'Minigames')];
  List<Widget> get _pages => [
        const StoreTabs(), LiveScreen(visible: index == 1), const BattlePassScreen(), const CollectionScreen(), const DiscoverScreen(),
        const PlanScreen(), ProfileScreen(visible: index == 6), SocialScreen(visible: index == 7), const MinigamesScreen(embedded: true),
      ];

  void _prefsChanged() {
    if (!mounted) return;
    setState(() {
      if (index >= _shown.length) index = 0;
    });
  }

  void _go(int i) {
    CrashLog.instance.setScreen(_shown[i].$2);
    // 10.0: "Playing VALOWISH · In Store" on Discord.
    DiscordRpc.instance.screen = _shown[i].$2;
    setState(() {
      index = i;
      dockHidden = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncWatch());
  }

  /// 14.1: a few Minigames coins for using the app (counted while it's open in front).
  Timer? _usage;

  @override
  void dispose() {
    _usage?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    StorePrefs.instance.removeListener(_syncWatch);
    _watch?.stop();
    shellGo.removeListener(_shellGo);
    AppNotifications.tapped.removeListener(_tapped);
    StorePrefs.instance.removeListener(_prefsChanged);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    StorePrefs.instance.addListener(_syncWatch);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncWatch());
    shellGo.addListener(_shellGo);
    _usage = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted || !_fg || !minigamesOn()) return;
      // 17.0: played matches are claimed by themselves.
      autoClaimMatches(context, AppScope.of(context));
      try {
        MiniStats(AppScope.of(context).data).usageMinute();
      } catch (_) {}
    });
    AppNotifications.tapped.addListener(_tapped);
    StorePrefs.instance.addListener(_prefsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _tapped());
    // 13.0: a World Cup link (…/app/?cup=…) opens it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !kIsWeb) return;
      openCupFromStartLink(context);
      openPlaybookStartLink(context);
      openTasteFromStartLink(context);
      openCollectorFromStartLink(context);
      openShareFromStartLink(context);
    });
    SharedPreferences.getInstance().then((p) {
      final until = p.getInt('valowish_account_note_until') ?? 0;
      if (mounted && until > DateTime.now().millisecondsSinceEpoch) setState(() => accountNoteHidden = true);
    });
    // 9.0, once: players who were on the VALOWISH profile move to their first Riot
    // account, since the VALOWISH profile now lives in Settings.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final p = await SharedPreferences.getInstance();
      if (!mounted || p.getBool('profile_moved_v9') == true) return;
      final s = AppScope.of(context);
      if (s.riot.accounts.isEmpty) return;
      await p.setBool('profile_moved_v9', true);
      if (s.data.profileId.isEmpty && !StorePrefs.instance.on('profile.showValowish')) await activateProfile(s, s.riot.accounts.first.puuid);
    });
    // New players: create an account, log in or continue without one (once).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && shouldWelcome(AppScope.of(context))) showWelcome(context);
    });
    CrashLog.instance.setScreen(_shown[index.clamp(0, _shown.length - 1)].$2);
    DiscordRpc.instance.screen = _shown[index.clamp(0, _shown.length - 1)].$2;
    ChatWatch.instance.appVisible = true;
    final crash = CrashLog.instance.lastSessionCrash;
    if (crash != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        showAppToast('VALOWISH closed unexpectedly last time. A crash report is saved in Settings → Crash reports.');
        CrashLog.instance.lastSessionCrash = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 840;
    final phoneWallet = MediaQuery.of(context).size.width < 700;
    final headerBar = SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
        child: Row(children: [
          // 18.0.1: admins open the admin section from the logo.
          Live(builder: (context, s) {
            AdminState.instance.check(s);
            return ListenableBuilder(
              listenable: AdminState.instance,
              builder: (context, _) {
                final admin = AdminState.instance.shown;
                return InkWell(
                  onTap: admin ? () => openAdmin(context) : null,
                  customBorder: cutShape(cut: 6),
                  child: Tooltip(
                    message: admin ? 'Admin' : 'VALOWISH',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Image.asset('assets/branding/valowish-mark-256.png', height: 24, filterQuality: FilterQuality.medium),
                        const SizedBox(width: 8),
                        const ValowishWordmark(height: 16),
                        if (admin) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.admin_panel_settings, size: 14, color: VColors.red)),
                      ]),
                    ),
                  ),
                );
              },
            );
          }),
          const Spacer(),
          const ProfileChip(),
          const SizedBox(width: 6),
          // Wide screens: the wallet sits in the top bar. Phones: its own row below.
          if (!phoneWallet) Live(builder: (context, s) => const WalletBar(size: 17)),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
            icon: const VIcon(VGlyph.settings, size: 22, color: VColors.text),
          ),
        ]),
      ),
    );
    final header = Column(mainAxisSize: MainAxisSize.min, children: [
      headerBar,
      // Without a VALOWISH account, everything lives only on this device: say so plainly.
      Live(builder: (context, s) => s.cloudAvailable && s.cloud.user == null && !accountNoteHidden
          ? Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Material(
                color: const Color(0x22E6A817),
                shape: cutShape(cut: 8, side: const BorderSide(color: VColors.amber)),
                child: InkWell(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen())),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    child: Row(children: [
                      const Icon(Icons.cloud_off_outlined, color: VColors.amber, size: 20),
                      const SizedBox(width: 10),
                      Expanded(child: Text('Your lists are only on this device. Create a free VALOWISH account to keep them on every device.',
                          style: VText.b(12, color: VColors.text))),
                      IconButton(tooltip: 'Hide this note', icon: const Icon(Icons.close, size: 18), onPressed: _hideAccountNote),
                    ]),
                  ),
                ),
              ),
            )
          : const SizedBox.shrink()),
      // The wallet row folds away while you scroll down, like the dock.
      if (phoneWallet)
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: dockHidden
              ? const SizedBox(width: double.infinity)
              : Padding(padding: const EdgeInsets.fromLTRB(16, 2, 16, 6), child: Live(builder: (context, s) => const WalletBar(size: 19, wide: true))),
        ),
    ]);
    final pages = Column(children: [
      Live(builder: (context, s) {
        final u = s.updater;
        if (u.popupWanted) {
          u.popupShown = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) showUpdatePopup(context);
          });
        }
        if (!u.bannerVisible) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Panel(
            accent: VColors.red,
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('UPDATE AVAILABLE', style: VText.m(10, color: VColors.red)),
                Text(u.latestName.toUpperCase(), style: VText.d(17, weight: FontWeight.w800)),
              ])),
              TextButton(onPressed: () => showUpdatePopup(context), child: const Text('UPDATE')),
              TextButton(onPressed: u.dismiss, child: Text('LATER', style: VText.d(14, color: VColors.muted, weight: FontWeight.w700))),
            ]),
          ),
        );
      }),
      Expanded(
        child: NotificationListener<UserScrollNotification>(
          // The dock hides while you scroll down and comes back when you scroll up.
          onNotification: (n) {
            if (n.metrics.axis != Axis.vertical) return false;
            final hide = n.direction == ScrollDirection.reverse ? true : n.direction == ScrollDirection.forward ? false : dockHidden;
            if (hide != dockHidden) setState(() => dockHidden = hide);
            return false;
          },
          // Pages you aren't looking at stay alive but stop animating.
          child: IndexedStack(index: index, children: [
            for (final (i, p) in _pages.indexed)
              TickerMode(
                enabled: i == index,
                // Pull down on any page to reload what it shows (Live and the Battle Pass have their own).
                child: i == 1 || i == 2
                    ? p
                    : RefreshIndicator(
                        color: VColors.red,
                        backgroundColor: VColors.panel,
                        notificationPredicate: (n) => n.metrics.axis == Axis.vertical && n.depth <= 3,
                        onRefresh: () => refreshEverything(context, page: i),
                        child: p,
                      ),
              ),
          ]),
        ),
      ),
    ]);
    if (wide) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: VBackground(
          child: Row(children: [
            _Rail(index: index, onTap: _go, tabs: _shown),
            Expanded(child: Column(children: [
              header,
              Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1720), child: pages))),
            ])),
          ]),
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBody: true,
      body: VBackground(child: Column(children: [header, Expanded(child: pages)])),
      bottomNavigationBar: AnimatedSlide(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        offset: dockHidden ? const Offset(0, 1.4) : Offset.zero,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // The page's own tabs (and sub-tabs) as icon rows above the dock.
          ShellTabRows(page: _shown[index.clamp(0, _shown.length - 1)].$2),
          _Dock(index: index, onTap: _go, tabs: _shown),
        ]),
      ),
    );
  }
}

/// Floating, icon-only dock. The active tab sits on a cut-corner red block.
class _Dock extends StatelessWidget {
  const _Dock({required this.index, required this.onTap, required this.tabs});
  final int index;
  final ValueChanged<int> onTap;
  final List<(VGlyph, String)> tabs;
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: cutShape(cut: 14, side: const BorderSide(color: VColors.lineHi)),
            color: const Color(0xF20D1218),
            shadows: const [BoxShadow(color: Color(0xAA000000), blurRadius: 24, offset: Offset(0, 8))],
          ),
          child: SizedBox(
            height: 64,
            // 11.0: ten tabs: on narrow phones the dock scrolls sideways and keeps
            // the open tab in view.
            child: LayoutBuilder(builder: (context, box) {
              // 19.1: every tab fits on one line; icons shrink a little on narrow phones.
              if (box.maxWidth / tabs.length >= 34) {
                final per = box.maxWidth / tabs.length;
                return Row(children: [
                  for (var i = 0; i < tabs.length; i++)
                    Expanded(child: _DockItem(glyph: tabs[i].$1, label: tabs[i].$2, active: i == index, onTap: () => onTap(i), room: per)),
                ]);
              }
              final key = GlobalKey();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final c = key.currentContext;
                if (c != null) Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 250));
              });
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(children: [
                  for (var i = 0; i < tabs.length; i++)
                    SizedBox(
                      key: i == index ? key : null,
                      width: 58,
                      child: _DockItem(glyph: tabs[i].$1, label: tabs[i].$2, active: i == index, onTap: () => onTap(i)),
                    ),
                ]),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({required this.glyph, required this.label, required this.active, required this.onTap, this.room = 60});
  final double room;
  final VGlyph glyph;
  final String label;
  final bool active;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: onTap,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: math.min(active ? 54 : 44, room - 4),
              height: 42,
              decoration: ShapeDecoration(
                shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(topRight: Radius.circular(10), bottomLeft: Radius.circular(10))),
                color: active ? VColors.red : Colors.transparent,
                shadows: active ? [BoxShadow(color: VColors.red.withValues(alpha: 0.45), blurRadius: 16)] : const [],
              ),
              child: Center(child: VIcon(glyph, size: math.min(24, room * 0.52), active: active, color: active ? Colors.white : VColors.muted)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Desktop: the same icons down the left edge.
class _Rail extends StatelessWidget {
  const _Rail({required this.index, required this.onTap, required this.tabs});
  final int index;
  final ValueChanged<int> onTap;
  final List<(VGlyph, String)> tabs;
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 84,
      decoration: const BoxDecoration(color: Color(0xF20B1015), border: Border(right: BorderSide(color: VColors.line))),
      child: SafeArea(
        right: false,
        child: Column(children: [
          const SizedBox(height: 18),
          ListenableBuilder(
            listenable: AdminState.instance,
            builder: (context, _) => InkWell(
              onTap: AdminState.instance.shown ? () => openAdmin(context) : null,
              child: Tooltip(message: AdminState.instance.shown ? 'Admin' : 'VALOWISH', child: Image.asset('assets/branding/valowish-mark-256.png', height: 30)),
            ),
          ),
          const SizedBox(height: 22),
          Expanded(
            child: SingleChildScrollView(
              child: Column(children: [
                for (var i = 0; i < tabs.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: SizedBox(height: 54, child: _DockItem(glyph: tabs[i].$1, label: tabs[i].$2, active: i == index, onTap: () => onTap(i))),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The update popup: what's new, and one tap to update. Android downloads the
/// APK inside VALOWISH and opens the installer; computers download the
/// installer; iPhone opens the release page.
Future<void> showUpdatePopup(BuildContext context) async {
  final u = AppScope.of(context).updater;
  final android = !kIsWeb && Platform.isAndroid;
  if (u.popupOpen) return;
  u.popupOpen = true;
  try {
    await _updateDialog(context, u, android);
  } finally {
    u.popupOpen = false;
    u.popupShown = true;
  }
}

Future<void> _updateDialog(BuildContext context, Updater u, bool android) {
  return showDialog<void>(
    context: context,
    builder: (c) => ListenableBuilder(
      listenable: u,
      builder: (c, _) => AlertDialog(
        title: Text('UPDATE AVAILABLE', style: VText.d(24, weight: FontWeight.w900)),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(u.latestName.toUpperCase(), style: VText.d(18, color: VColors.red, weight: FontWeight.w800)),
            Text('You have $kAppVersionLabel', style: VText.m(10)),
            const SizedBox(height: 10),
            if (u.notes.trim().isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: SingleChildScrollView(child: Text(u.notes.replaceAll(RegExp(r'[#*`]'), '').trim(), style: VText.b(12, color: VColors.muted))),
              ),
            if (u.progress != null) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: u.progress! / 100, minHeight: 6, color: VColors.red),
              const SizedBox(height: 4),
              Text('Downloading… ${u.progress}%', style: VText.m(10)),
            ],
            if (u.installError.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(u.installError, style: VText.b(12, color: VColors.red)),
            ],
            const SizedBox(height: 10),
            Text('This shows again until you update. Turn it off or change how often VALOWISH checks in Settings → Updates.', style: VText.b(11, color: VColors.dim)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('LATER')),
          FilledButton(
            onPressed: u.progress != null ? null : () {
              if (android && u.asset.isNotEmpty) {
                u.installAndroid();
              } else {
                launchUrl(Uri.parse(u.asset.isNotEmpty ? u.asset : u.url), mode: LaunchMode.externalApplication);
                Navigator.pop(c);
              }
            },
            child: Text(android && u.asset.isNotEmpty ? 'UPDATE NOW' : 'DOWNLOAD'),
          ),
        ],
      ),
    ),
  );
}
