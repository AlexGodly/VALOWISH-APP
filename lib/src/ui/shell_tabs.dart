// Tabs of a page, shown on phones as icon rows just above the dock (sub-tabs
// above the tabs). They slide away with the dock when you scroll down and come
// back when you scroll up. Pages publish their rows; the shell draws them.

import 'package:flutter/material.dart';

import 'theme.dart';
import 'ui_sfx.dart' show SfxTag;
import 'premium_tabs.dart';

class TabEntry {
  const TabEntry(this.id, this.label, this.icon, {this.count, this.action = false, this.color, this.asset});
  final String id, label;
  final IconData icon;
  /// A picture instead of the icon (the VALOWISH mark).
  final String? asset;
  final int? count;
  /// Opens something (a screen) instead of switching tabs.
  final bool action;
  final Color? color;
}

class TabRowSpec {
  const TabRowSpec(this.entries, this.selected, this.onSelect);
  final List<TabEntry> entries;
  final String selected;
  final ValueChanged<String> onSelect;
  String get signature => '$selected|${entries.map((e) => '${e.id}:${e.count}').join(',')}';
}

/// Ask the shell to open a main tab (0 Store … 3 Collection, 4 Discover, 5 Plan, 6 Profile).
final ValueNotifier<int?> shellGo = ValueNotifier(null);

/// Ask Collection to open one of its tabs ('priority', 'wishlist'…).
final ValueNotifier<String?> collectionJump = ValueNotifier(null);

class ShellTabs {
  static final Map<String, ValueNotifier<List<TabRowSpec>>> _rows = {};
  static final Map<String, String> _sig = {};
  /// The newest rows each page published, so a tap always reaches the page as
  /// it is now (a rebuilt page publishes the same tabs with new callbacks).
  static final Map<String, List<TabRowSpec>> _latest = {};

  /// Runs the newest callback for a row of a page.
  static void select(String page, int row, String id) {
    final rows = _latest[page] ?? of(page).value;
    if (row < rows.length) rows[row].onSelect(id);
  }

  static ValueNotifier<List<TabRowSpec>> of(String page) => _rows.putIfAbsent(page, () => ValueNotifier(const []));

  /// Phones show page tabs above the dock; wider screens keep them at the top.
  static bool bottom(BuildContext context) => MediaQuery.sizeOf(context).width < 840;

  /// Call from build: the rows are handed to the shell after the frame.
  static void publish(String page, List<TabRowSpec> rows) {
    final sig = rows.map((r) => r.signature).join('#');
    final n = of(page);
    _latest[page] = List.of(rows);
    // Same tabs and selection: nothing to redraw (the callbacks only call setState on the page).
    if (_sig[page] == sig) return;
    _sig[page] = sig;
    WidgetsBinding.instance.addPostFrameCallback((_) => n.value = List.of(rows));
  }
}

/// The icon rows the shell shows above the dock.
class ShellTabRows extends StatelessWidget {
  const ShellTabRows({super.key, required this.page});
  final String page;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<TabRowSpec>>(
        valueListenable: ShellTabs.of(page),
        builder: (context, rows, _) {
          if (rows.isEmpty) return const SizedBox.shrink();
          return Column(mainAxisSize: MainAxisSize.min, children: [
            // Sub-tabs on top, then the page tabs, then the dock.
            for (final (i, r) in rows.reversed.indexed) _Row(spec: r, sub: i < rows.length - 1, page: page, row: rows.length - 1 - i),
          ]);
        },
      );
}

/// 42.0: a page's row as it looks above the dock, for the tab editor.
class TabRowLook extends StatelessWidget {
  const TabRowLook(this.entries, {super.key});
  final List<TabEntry> entries;
  @override
  Widget build(BuildContext context) => _Row(spec: TabRowSpec(entries, entries.firstOrNull?.id ?? '', (_) {}), sub: false, page: ' look', row: 0);
}

class _Row extends StatelessWidget {
  const _Row({required this.spec, required this.sub, required this.page, required this.row});
  final TabRowSpec spec;
  final bool sub;
  final String page;
  final int row;
  @override
  Widget build(BuildContext context) {
    return Container(
      height: sub ? 42 : 48,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      decoration: ShapeDecoration(
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xF51A232D), VColor(0xF5101720)]),
        shape: cutShape(cut: 9, side: BorderSide(color: sub ? VColors.line : VColors.lineHi)),
        shadows: const [BoxShadow(color: VShadow(0x99000000), blurRadius: 14, offset: Offset(0, 4))],
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        children: [
          for (final e in spec.entries)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: _Tab(entry: e, selected: !e.action && e.id == spec.selected, sub: sub, onTap: () => ShellTabs.select(page, row, e.id)),
            ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.entry, required this.selected, required this.sub, required this.onTap});
  final TabEntry entry;
  final bool selected, sub;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final color = entry.color ?? (sub ? VColors.gold : VColors.red);
    return SfxTag('tab', child: Tooltip(
      message: entry.label,
      child: Stack(fit: StackFit.passthrough, children: [
        if (selected) Positioned.fill(child: TabPlate(sub: sub, color: color, cut: 6)),
        Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          customBorder: cutShape(cut: 6),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: selected ? 10 : 9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (entry.asset != null)
                Image.asset(entry.asset!, width: sub ? 18 : 21, height: sub ? 18 : 21, color: selected ? (sub ? color : Colors.white) : entry.action ? VColors.text : VColors.muted, colorBlendMode: BlendMode.srcIn)
              else
                Icon(entry.icon, size: sub ? 18 : 21, color: selected ? (sub ? color : Colors.white) : entry.action ? VColors.text : VColors.muted),
              // Only the open tab spells its name out; the rest are icons.
              if (!selected && (entry.count ?? 0) > 0) ...[
                const SizedBox(width: 4),
                Text('${entry.count}', style: VText.d(13, weight: FontWeight.w900, color: VColors.red)),
              ],
              if (selected) ...[
                const SizedBox(width: 6),
                Text(entry.label, style: VText.d(sub ? 14 : 15, weight: FontWeight.w900, color: sub ? VColors.text : Colors.white)),
                if ((entry.count ?? 0) > 0) ...[const SizedBox(width: 7), TabCount(entry.count!, on: !sub, quiet: true)],
              ],
            ]),
          ),
        ),
      ),
      ]),
    ));
  }
}
