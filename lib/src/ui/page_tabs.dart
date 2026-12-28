// VALOWISH 36.0: a page made of tabs: above the dock on phones, a row at the
// top on wider screens, with a number on the tabs that have something new.
import 'package:flutter/material.dart';

import 'shell_tabs.dart';
import 'theme.dart';

typedef PageTab = ({String id, String label, IconData icon, int count});

class TabbedPage extends StatelessWidget {
  const TabbedPage({super.key, required this.page, required this.tabs, required this.tab, required this.onTab, required this.child});
  final String page, tab;
  final List<PageTab> tabs;
  final ValueChanged<String> onTab;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (ShellTabs.bottom(context)) {
      ShellTabs.publish(page, [TabRowSpec([for (final t in tabs) TabEntry(t.id, t.label, t.icon, count: t.count > 0 ? t.count : null)], tab, onTab)]);
      return child;
    }
    ShellTabs.publish(page, const []);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 48,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), children: [
          for (final t in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                avatar: Icon(t.icon, size: 16, color: tab == t.id ? VColors.white : VColors.muted),
                showCheckmark: false,
                label: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(t.label.toUpperCase()),
                  if (t.count > 0) ...[const SizedBox(width: 7), CountMark(t.count, onRed: tab == t.id)],
                ]),
                selected: tab == t.id,
                onSelected: (_) => onTab(t.id),
              ),
            ),
        ]),
      ),
      Expanded(child: child),
    ]);
  }
}

/// How many are new.
class CountMark extends StatelessWidget {
  const CountMark(this.n, {super.key, this.onRed = false});
  final int n;
  final bool onRed;
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 17),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: ShapeDecoration(color: onRed ? VColors.white : VColors.red, shape: cutShape(cut: 4)),
        child: Text(n > 99 ? '99+' : '$n', textAlign: TextAlign.center, style: VText.b(10, weight: FontWeight.w900, color: onRed ? VColors.red : Colors.white)),
      );
}
