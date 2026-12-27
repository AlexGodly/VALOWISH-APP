// VALOWISH 34.0: shows any page's tab anywhere: inside another page, or inside
// a main tab you made yourself.
import 'package:flutter/material.dart';

import '../data/perf.dart' show minigamesOn;
import '../data/tab_layout.dart';
import 'battlepass_screen.dart';
import 'collection_screen.dart';
import 'discover_screen.dart';
import 'live_screen.dart';
import 'minigames_screen.dart' show MinigamesScreen;
import 'plan_screen.dart';
import 'profile_screen.dart';
import 'shell_tabs.dart';
import 'social_screen.dart';
import 'store_tabs.dart';
import 'tab_editor.dart' show addTabsTo;
import 'theme.dart';
import 'tool_pages.dart';
import 'widgets.dart';

/// One tab ('Store:bundles', 'Main:live'…) on its own, without its page's bar.
class TabHost extends StatelessWidget {
  TabHost(this.id) : super(key: ValueKey('host $id'));
  final String id;
  @override
  Widget build(BuildContext context) {
    final i = id.indexOf(':');
    final page = i < 0 ? '' : id.substring(0, i), tab = id.substring(i + 1);
    final visible = TickerMode.of(context);
    if (isToolPage(tab) && (page == 'Main' || page == 'Collection')) return ToolPage(tab);
    return switch (page) {
      'Store' => StoreTabs(only: tab),
      'Collection' => CollectionScreen(only: tab),
      'Discover' => DiscoverScreen(only: tab),
      'Plan' => PlanScreen(only: tab),
      'Profile' => ProfileScreen(only: tab, visible: visible),
      'Social' => SocialScreen(only: tab, visible: visible),
      'Main' => switch (tab) {
          'live' => LiveScreen(visible: visible),
          'battlepass' => const BattlePassScreen(),
          'minigames' when minigamesOn() => const MinigamesScreen(embedded: true),
          _ => const SizedBox.shrink(),
        },
      _ => const SizedBox.shrink(),
    };
  }
}

/// A main tab you made.
class CustomTabPage extends StatefulWidget {
  const CustomTabPage(this.page, {super.key});

  /// 'custom:…'
  final String page;
  @override
  State<CustomTabPage> createState() => _CustomTabPageState();
}

class _CustomTabPageState extends State<CustomTabPage> {
  String tab = '';

  @override
  Widget build(BuildContext context) {
    final tabs = TabLayout.arrange<TabInfo>(context, widget.page, const [], (t) => t, make: (t) => t);
    final bottom = ShellTabs.bottom(context);
    if (!tabs.any((t) => t.id == tab)) tab = tabs.firstOrNull?.id ?? '';
    ShellTabs.publish(widget.page, !bottom || tabs.length < 2
        ? const []
        : [TabRowSpec([for (final t in tabs) TabEntry(t.id, t.label, t.icon)], tab, (id) => setState(() => tab = id))]);
    if (tabs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(TabLayout.custom(widget.page)?.iconData ?? Icons.star_outline, size: 46, color: VColors.muted),
            const SizedBox(height: 12),
            Text(TabLayout.pageName(widget.page).toUpperCase(), style: VText.d(26, weight: FontWeight.w900)),
            const SizedBox(height: 6),
            const Muted('This tab is empty. Add any tab of VALOWISH to it.'),
            const SizedBox(height: 14),
            FilledButton.icon(onPressed: () => addTabsTo(context, widget.page), icon: const Icon(Icons.add), label: const Text('ADD TABS')),
          ]),
        ),
      );
    }
    final body = TabHost(tab);
    if (bottom || tabs.length < 2) return body;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), children: [
          for (final t in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                avatar: Icon(t.icon, size: 16, color: tab == t.id ? VColors.white : VColors.muted),
                showCheckmark: false,
                label: Text(t.label.toUpperCase()),
                selected: tab == t.id,
                onSelected: (_) => setState(() => tab = t.id),
              ),
            ),
        ]),
      ),
      Expanded(child: body),
    ]);
  }
}
