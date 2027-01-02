// Activity History: every collection change with filters, undo and redo —
// the website's History page.
import 'package:flutter/material.dart';

import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

const kHistoryTypes = [
  ('all', 'All activity'),
  ('wishlist', 'Wishlist'),
  ('owned', 'Owned'),
  ('bought', 'Bought'),
  ('priority', 'Priority'),
  ('favorites', 'Favorites'),
  ('price', 'Prices'),
  ('buyingPlans', 'Buying plans'),
  ('bundleReserve', 'Bundle Reserve'),
];

IconData _icon(String type) => switch (type) {
      'wishlist' => Icons.favorite_border,
      'owned' => Icons.inventory_2_outlined,
      'bought' => Icons.shopping_bag_outlined,
      'priority' => Icons.format_list_numbered,
      'favorites' => Icons.star_border,
      'price' => Icons.sell_outlined,
      'buyingPlans' => Icons.science_outlined,
      'bundleReserve' => Icons.savings_outlined,
      _ => Icons.history,
    };

void openActivityHistory(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(
      settings: const RouteSettings(name: 'Activity History'),
      builder: (_) => const ActivityHistoryScreen(),
    ));

class ActivityHistoryScreen extends StatefulWidget {
  const ActivityHistoryScreen({super.key});
  @override
  State<ActivityHistoryScreen> createState() => _ActivityHistoryScreenState();
}

class _ActivityHistoryScreenState extends State<ActivityHistoryScreen> {
  String filter = 'all';
  int page = 1;
  static const per = 20;

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final rows = d.history.where((h) => filter == 'all' || h['type'] == filter).toList();
      final pages = rows.isEmpty ? 1 : (rows.length / per).ceil();
      page = page.clamp(1, pages);
      final shown = rows.skip((page - 1) * per).take(per).toList();
      return Scaffold(
        appBar: AppBar(title: const Text('Activity history'), actions: [
          IconButton(
            tooltip: d.canUndo ? 'Undo: ${d.undoLabel}' : 'Nothing to undo',
            icon: const Icon(Icons.undo),
            onPressed: d.canUndo ? () => showAppToast('Undone: ${d.undo()}') : null,
          ),
          IconButton(
            tooltip: d.canRedo ? 'Redo: ${d.redoLabel}' : 'Nothing to redo',
            icon: const Icon(Icons.redo),
            onPressed: d.canRedo ? () => showAppToast('Redone: ${d.redo()}') : null,
          ),
        ]),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
          const Muted('Your collection actions on this profile. Undo and redo step through the last 50 changes made on this device.', size: 12),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final t in kHistoryTypes)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: PremiumChip(
                    label: Text(t.$2),
                    selected: filter == t.$1,
                    onSelected: (_) => setState(() {
                      filter = t.$1;
                      page = 1;
                    }),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          if (shown.isEmpty)
            const Panel(child: Padding(padding: EdgeInsets.all(24), child: Center(child: Muted('NO ACTIVITY YET'))))
          else
            Panel(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (final (i, h) in shown.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    leading: CircleAvatar(
                      radius: 18,
                      backgroundColor: VColors.red.withValues(alpha: 0.12),
                      child: Icon(_icon('${h['type']}'), size: 18, color: VColors.red),
                    ),
                    title: Text('${h['label'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      [
                        if ('${h['skinId'] ?? ''}'.isNotEmpty && s.catalog.item('${h['skinId']}').name.isNotEmpty) s.catalog.item('${h['skinId']}').name,
                        '${h['type'] ?? 'change'}'.toUpperCase(),
                      ].join(' · '),
                      style: VText.m(10),
                    ),
                    trailing: Text(_when('${h['time'] ?? ''}'), style: VText.m(10)),
                    onTap: '${h['skinId'] ?? ''}'.isEmpty ? null : () => openSkinFromHistory(context, '${h['skinId']}'),
                  ),
                ],
              ]),
            ),
          if (pages > 1)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(onPressed: page > 1 ? () => setState(() => page--) : null, icon: const Icon(Icons.chevron_left)),
                Text('Page $page / $pages', style: VText.m(11, color: VColors.text)),
                IconButton(onPressed: page < pages ? () => setState(() => page++) : null, icon: const Icon(Icons.chevron_right)),
              ]),
            ),
          const SizedBox(height: 16),
          if (d.history.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: VColors.red),
                onPressed: () async {
                  final ok = await confirm(context, title: 'Clear history?', message: 'This removes the activity list on every device. Your collection stays as it is.', ok: 'Clear');
                  if (ok) d.clearHistory();
                },
                icon: const Icon(Icons.delete_outline),
                label: const Text('Clear history'),
              ),
            ),
        ]),
      );
    });
  }

  String _when(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return '';
    final now = DateTime.now();
    final diff = now.difference(t);
    if (diff.inMinutes < 1) return 'now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  }
}

void openSkinFromHistory(BuildContext context, String id) => openSkin(context, id);
