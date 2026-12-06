import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../platform/crash_log.dart';

import 'battlepass_screen.dart';
import 'collection_screen.dart';
import 'discover_screen.dart';
import 'icons.dart';
import 'live_screen.dart';
import 'plan_screen.dart';
import 'profile_screen.dart';
import 'profiles.dart';
import 'settings_screen.dart';
import 'shell_tabs.dart';
import 'store_tabs.dart';
import 'theme.dart';
import 'widgets.dart';

/// Store · Live · Battle Pass · Collection · Plan · Profile, with Settings top right.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int index = 0;
  bool dockHidden = false;
  bool accountNoteHidden = false;

  /// "Only on this device" can be hidden for a week; it comes back until there's an account.
  void _hideAccountNote() {
    setState(() => accountNoteHidden = true);
    SharedPreferences.getInstance().then((p) => p.setInt('valowish_account_note_until', DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch));
  }

  static const _tabs = [
    (VGlyph.store, 'Store'),
    (VGlyph.live, 'Live'),
    (VGlyph.battlepass, 'Battle Pass'),
    (VGlyph.collection, 'Collection'),
    (VGlyph.discover, 'Discover'),
    (VGlyph.plan, 'Plan'),
    (VGlyph.profile, 'Profile'),
  ];
  List<Widget> get _pages => [const StoreTabs(), LiveScreen(visible: index == 1), const BattlePassScreen(), const CollectionScreen(), const DiscoverScreen(), const PlanScreen(), const ProfileScreen()];

  void _go(int i) {
    CrashLog.instance.setScreen(_tabs[i].$2);
    setState(() {
      index = i;
      dockHidden = false;
    });
  }

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final until = p.getInt('valowish_account_note_until') ?? 0;
      if (mounted && until > DateTime.now().millisecondsSinceEpoch) setState(() => accountNoteHidden = true);
    });
    CrashLog.instance.setScreen(_tabs[index].$2);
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
          Image.asset('assets/branding/valowish-mark-256.png', height: 24, filterQuality: FilterQuality.medium),
          const SizedBox(width: 8),
          Image.asset('assets/branding/valowish-wordmark.png', height: 20, filterQuality: FilterQuality.medium),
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
                      IconButton(tooltip: 'Hide for a week', icon: const Icon(Icons.close, size: 18), onPressed: _hideAccountNote),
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
              TextButton(onPressed: () => launchUrl(Uri.parse(u.url), mode: LaunchMode.externalApplication), child: const Text('DOWNLOAD')),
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
          child: IndexedStack(index: index, children: _pages),
        ),
      ),
    ]);
    if (wide) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: VBackground(
          child: Row(children: [
            _Rail(index: index, onTap: _go, tabs: _tabs),
            Expanded(child: Column(children: [
              header,
              Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1180), child: pages))),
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
          ShellTabRows(page: _tabs[index].$2),
          _Dock(index: index, onTap: _go, tabs: _tabs),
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
            child: Row(children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(child: _DockItem(glyph: tabs[i].$1, label: tabs[i].$2, active: i == index, onTap: () => onTap(i))),
            ]),
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({required this.glyph, required this.label, required this.active, required this.onTap});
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
              width: active ? 54 : 44,
              height: 42,
              decoration: ShapeDecoration(
                shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(topRight: Radius.circular(10), bottomLeft: Radius.circular(10))),
                color: active ? VColors.red : Colors.transparent,
                shadows: active ? [BoxShadow(color: VColors.red.withValues(alpha: 0.45), blurRadius: 16)] : const [],
              ),
              child: Center(child: VIcon(glyph, size: 24, active: active, color: active ? Colors.white : VColors.muted)),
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
          Image.asset('assets/branding/valowish-mark-256.png', height: 30),
          const SizedBox(height: 26),
          for (var i = 0; i < tabs.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SizedBox(height: 56, child: _DockItem(glyph: tabs[i].$1, label: tabs[i].$2, active: i == index, onTap: () => onTap(i))),
            ),
        ]),
      ),
    );
  }
}
