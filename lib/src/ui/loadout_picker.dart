// Picking a weapon's skin for a loadout: every skin of that weapon with
// sorters and filters, then the variant and upgrade level before saving.
import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../data/catalog.dart';
import 'cosmetics.dart';
import 'item_sorting.dart';
import 'net_image.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

/// What was picked: the skin, its variant (null = base colour) and level (null = highest).
typedef SkinChoice = ({String id, String? chroma, int? level});

Future<SkinChoice?> pickLoadoutSkin(BuildContext context, {required String weapon, String? current, String? chroma, int? level, String action = 'USE IN LOADOUT', bool allowSame = false}) {
  return showModalBottomSheet<SkinChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: VColors.bg,
    builder: (c) => _LoadoutSkinSheet(weapon: weapon, current: current, chroma: chroma, level: level, action: action, allowSame: allowSame),
  );
}

class _LoadoutSkinSheet extends StatefulWidget {
  const _LoadoutSkinSheet({required this.weapon, this.current, this.chroma, this.level, required this.action, this.allowSame = false});
  final String weapon, action;
  final bool allowSame;
  final String? current, chroma;
  final int? level;
  @override
  State<_LoadoutSkinSheet> createState() => _LoadoutSkinSheetState();
}

class _LoadoutSkinSheetState extends State<_LoadoutSkinSheet> {
  late String? skin = widget.current;
  late String? chroma = widget.chroma;
  late int? level = widget.level;
  String q = '';
  bool grid = true;
  final ItemFilter filter = ItemFilter();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    s.catalog.ensure('skins');
    final all = s.catalog.skinsOf(widget.weapon);
    final shown = filter.apply(d, all, query: q);
    final it = skin == null ? null : s.catalog.item(skin!);
    final ch = it == null || it.chromas.isEmpty ? null : it.chromas.where((c) => c.id == chroma).firstOrNull ?? it.chromas.first;
    final changed = widget.allowSame || skin != widget.current || chroma != widget.chroma || level != widget.level;
    void select(Item x) => setState(() {
          skin = x.id;
          chroma = null;
          level = null;
        });
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.94,
      builder: (c, ctl) => ListView(controller: ctl, padding: const EdgeInsets.fromLTRB(16, 0, 16, 30), children: [
        Text('${widget.weapon.toUpperCase()} · pick a skin', style: VText.d(22, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        if (it != null) ...[
          Container(
            height: 150,
            decoration: ShapeDecoration(shape: cutShape(cut: 12, side: BorderSide(color: itemColor(it).withValues(alpha: 0.6))), color: VColors.panel2),
            child: Center(child: ch != null && ch.render.isNotEmpty ? webImage(ch.render, height: 120, errorBuilder: (_, __, ___) => Art(it, height: 120)) : Art(it, height: 120)),
          ),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text(it.name, style: VText.d(18, weight: FontWeight.w800))),
            Text(d.owns(it.id) ? 'Owned' : priceLabel(d, it), style: VText.m(10, color: d.owns(it.id) ? VColors.green : VColors.gold)),
          ]),
          if (it.chromas.length > 1) ...[
            const SizedBox(height: 10),
            Text('Variant', style: VText.m(10)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (i, x) in it.chromas.indexed)
                PremiumChip(
                  avatar: x.swatch.isEmpty ? null : ClipOval(child: webImage(x.swatch, width: 18, height: 18, fit: BoxFit.cover)),
                  label: Text(i == 0 ? 'Base' : x.name.split('\n').last.replaceAll(RegExp(r'^.*\(|\)$'), '').toUpperCase()),
                  selected: (chroma ?? it.chromas.first.id) == x.id,
                  onSelected: (_) => setState(() => chroma = i == 0 ? null : x.id),
                ),
            ]),
          ],
          if (it.levels.length > 1) ...[
            const SizedBox(height: 10),
            Text('Level', style: VText.m(10)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (var i = 0; i < it.levels.length; i++)
                PremiumChip(
                  label: Text(i == it.levels.length - 1 ? 'Level ${i + 1} · max' : 'Level ${i + 1}'),
                  selected: (level ?? it.levels.length) == i + 1,
                  onSelected: (_) => setState(() => level = i == it.levels.length - 1 ? null : i + 1),
                ),
            ]),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: changed ? () => Navigator.pop(context, (id: it.id, chroma: chroma, level: level)) : null,
            icon: const Icon(Icons.check, size: 18),
            label: Text(changed ? widget.action : 'No changes'),
          ),
          const SizedBox(height: 16),
        ],
        Row(children: [
          Expanded(child: Text('${widget.weapon.toUpperCase()} skins', style: VText.d(16, weight: FontWeight.w900))),
          IconButton(tooltip: grid ? 'List' : 'Grid', icon: Icon(grid ? Icons.view_list : Icons.grid_view), onPressed: () => setState(() => grid = !grid)),
        ]),
        TextField(decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Search skins'), onChanged: (v) => setState(() => q = v)),
        const SizedBox(height: 6),
        ItemFilterBar(filter: filter, items: all, onChanged: () => setState(() {}), flags: const ['owned', 'wishlist', 'favorites', 'variants']),
        const SizedBox(height: 4),
        countLine(shown.length, all.length, 'skins'),
        const SizedBox(height: 8),
        if (!s.catalog.has('skins'))
          const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
        else if (shown.isEmpty)
          const Padding(padding: EdgeInsets.all(20), child: Center(child: EmptyPlate('No skin matches these filters.')))
        else if (grid)
          GridView.count(
            crossAxisCount: MediaQuery.sizeOf(context).width >= 700 ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.25,
            children: [
              for (final x in shown)
                InkWell(
                  onTap: () => select(x),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(color: VColors.panel2, border: Border.all(color: x.id == skin ? VColors.red : itemColor(x).withValues(alpha: 0.35), width: x.id == skin ? 2 : 1)),
                    child: Column(children: [
                      Expanded(child: Art(x, height: 60)),
                      Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(9, color: VColors.text)),
                      Text([d.owns(x.id) ? 'Owned' : priceLabel(d, x), if (x.chromas.length > 1) '${x.chromas.length} VARIANTS'].join(' · '),
                          style: VText.m(8, color: d.owns(x.id) ? VColors.green : VColors.gold)),
                    ]),
                  ),
                ),
            ],
          )
        else
          for (final x in shown)
            CosmeticRow(
              item: x,
              onTap: () => select(x),
              trailing: x.id == skin ? const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.radio_button_checked, color: VColors.red)) : null,
            ),
      ]),
    );
  }
}
