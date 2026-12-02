import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'battlepass_screen.dart';
import 'collection_screen.dart';
import 'plan_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import 'store_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Store · Battle Pass · Collection · Plan · Profile, plus Settings.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int index = 0;

  static const _tabs = [
    (Icons.storefront_outlined, Icons.storefront, 'STORE'),
    (Icons.military_tech_outlined, Icons.military_tech, 'BATTLE PASS'),
    (Icons.grid_view_outlined, Icons.grid_view, 'COLLECTION'),
    (Icons.track_changes_outlined, Icons.track_changes, 'PLAN'),
    (Icons.person_outline, Icons.person, 'PROFILE'),
  ];
  static const _pages = [StoreScreen(), BattlePassScreen(), CollectionScreen(), PlanScreen(), ProfileScreen()];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 840;
    final appBar = AppBar(
      title: Row(children: [
        Image.asset('assets/branding/valowish-mark-256.png', height: 26, filterQuality: FilterQuality.medium),
        const SizedBox(width: 8),
        Image.asset('assets/branding/valowish-wordmark.png', height: 22, filterQuality: FilterQuality.medium),
        const SizedBox(width: 10),
        Text(_tabs[index].$3, style: const TextStyle(color: VColors.muted, fontSize: 12, letterSpacing: 2, fontWeight: FontWeight.w600)),
      ]),
      actions: [
        Live(builder: (context, s) => Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Center(child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(border: Border.all(color: const Color(0xFF55422C))),
                child: Text('◆ ${vpText(s.data.vp)}', style: const TextStyle(color: VColors.gold, fontWeight: FontWeight.w800, fontSize: 12)),
              )),
            )),
        IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()))),
      ],
    );
    final body = Column(children: [
      Live(builder: (context, s) {
        final u = s.updater;
        if (!u.bannerVisible) return const SizedBox.shrink();
        return Container(
          width: double.infinity,
          color: const Color(0x22FF4655),
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(children: [
            const Icon(Icons.system_update, color: VColors.red, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text('${u.latestName} is out', style: const TextStyle(fontWeight: FontWeight.w800))),
            TextButton(onPressed: () => launchUrl(Uri.parse(u.url), mode: LaunchMode.externalApplication), child: const Text('DOWNLOAD')),
            TextButton(onPressed: u.dismiss, child: const Text('LATER')),
          ]),
        );
      }),
      Expanded(child: IndexedStack(index: index, children: _pages)),
    ]);
    if (wide) {
      return Scaffold(
        appBar: appBar,
        body: Row(children: [
          NavigationRail(
            selectedIndex: index,
            labelType: NavigationRailLabelType.all,
            onDestinationSelected: (i) => setState(() => index = i),
            destinations: [for (final t in _tabs) NavigationRailDestination(icon: Icon(t.$1), selectedIcon: Icon(t.$2), label: Text(t.$3))],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1200), child: body))),
        ]),
      );
    }
    return Scaffold(
      appBar: appBar,
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: [for (final t in _tabs) NavigationDestination(icon: Icon(t.$1), selectedIcon: Icon(t.$2), label: t.$3)],
      ),
    );
  }
}
