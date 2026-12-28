// Bundle editing (Settings → Bundle editing): fix a bundle's contents and
// prices when VALOWISH has them wrong or missing. Contents are shared with the
// website (bundleContents), prices and free items live in bundleEdits.
import 'package:flutter/material.dart';

import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../engine/engine.dart' show fmt;
import 'collection_actions.dart' show pickItems;
import 'cosmetics.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

bool bundleEditingOn(AppData d) => asMap(d.db['preferences'])['bundleEditing'] == true;

void setBundleEditing(AppData d, bool on) {
  d.db['preferences'] = {...asMap(d.db['preferences']), 'bundleEditing': on};
  d.save();
}

/// Your contents for a bundle (empty = not edited).
List<String> editedContents(AppData d, String bundleId) => [for (final x in asList(asMap(d.db['bundleContents'])[bundleId])) '$x'];

/// Your prices and free items for a bundle.
Map<String, dynamic> bundleEdit(AppData d, String bundleId) => asMap(asMap(d.db['bundleEdits'])[bundleId]);

void _saveEdit(AppData d, String bundleId, List<String> items, Map<String, dynamic> edit) {
  final contents = asMap(d.db['bundleContents']);
  final edits = asMap(d.db['bundleEdits']);
  if (items.isEmpty) {
    contents.remove(bundleId);
  } else {
    contents[bundleId] = items;
  }
  if (edit.isEmpty) {
    edits.remove(bundleId);
  } else {
    edits[bundleId] = edit;
  }
  d.db['bundleContents'] = contents;
  d.db['bundleEdits'] = edits;
  d.save();
}

const List<String> kBundleKinds = ['skins', 'buddies', 'playercards', 'sprays', 'playertitles', 'flex'];

Future<void> openBundleEditor(BuildContext context, Item bundle, {required List<(String, int?, bool)> current}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => BundleEditor(bundle: bundle, current: current)));

/// Edit one bundle: its items, each item's price, free items and the bundle price.
class BundleEditor extends StatefulWidget {
  const BundleEditor({super.key, required this.bundle, required this.current});
  final Item bundle;
  /// What the bundle page shows now: item id, price, included free.
  final List<(String, int?, bool)> current;
  @override
  State<BundleEditor> createState() => _BundleEditorState();
}

class _BundleEditorState extends State<BundleEditor> {
  String group = 'all';

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      for (final k in kBundleKinds) {
        s.catalog.ensure(k);
      }
      final b = widget.bundle;
      final items = editedContents(d, b.id);
      final edit = bundleEdit(d, b.id);
      final prices = asMap(edit['prices']);
      final free = {for (final x in asList(edit['free'])) '$x'};
      final edited = items.isNotEmpty;
      final custom = customPriceOf(d, b);
      final base = (edit['base'] as num?)?.round();
      void save(List<String> next, Map<String, dynamic> e) => _saveEdit(d, b.id, next, e);
      Map<String, dynamic> with_(String key, Object? v) {
        final e = {...edit};
        if (v == null || (v is Map && v.isEmpty) || (v is List && v.isEmpty)) {
          e.remove(key);
        } else {
          e[key] = v;
        }
        return e;
      }

      int? priceFor(String id) {
        final p = prices[id];
        if (p is num) return p.round();
        for (final c in widget.current) {
          if (c.$1 == id) return c.$2;
        }
        return priceOf(d, s.catalog.item(id))?.round();
      }

      final lines = [for (final id in items) s.catalog.item(id)];
      final shown = lines.where((it) => group == 'all' || (group == 'skins' ? it.kind == 'skins' : it.kind != 'skins')).toList();
      final sum = [for (final it in lines) if (!free.contains(it.id)) priceFor(it.id) ?? 0].fold<int>(0, (a, v) => a + v);
      final unknown = lines.where((it) => !free.contains(it.id) && priceFor(it.id) == null).length;

      Future<void> setPrice(Item it) async {
        final cur = prices[it.id];
        final v = await askText(context, title: 'PRICE OF ${it.name.toUpperCase()} (VP)', initial: cur == null ? '' : '$cur', hint: 'Empty = VALOWISH\'s price', number: true);
        if (v == null) return;
        final n = num.tryParse(v.replaceAll(',', '').trim());
        final next = {...prices};
        if (n == null || n < 0) {
          next.remove(it.id);
        } else {
          next[it.id] = n.round();
        }
        save(items, with_('prices', next));
      }

      return Scaffold(
        backgroundColor: VColors.bg,
        appBar: AppBar(title: Text('EDIT ${b.name.toUpperCase()}'), actions: [
          if (edited || edit.isNotEmpty)
            TextButton(
              onPressed: () async {
                if (!await confirm(context, title: 'RESET THIS BUNDLE?', message: 'Goes back to the contents and prices VALOWISH found.', ok: 'RESET', danger: true)) return;
                save(const [], const {});
              },
              child: const Text('RESET'),
            ),
        ]),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
          Panel(
            accent: VColors.gold,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('PRICES', style: VText.m(10)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: _priceBox('BUNDLE PRICE', custom == null ? 'VALOWISH\'S' : '${fmt(custom)} VP', () async {
                  final v = await askText(context, title: 'BUNDLE PRICE (VP)', initial: custom == null ? '' : '$custom', hint: 'Empty = real price', number: true);
                  if (v == null) return;
                  final n = num.tryParse(v.replaceAll(',', '').trim());
                  d.setCustomPrice(b.id, n == null || n < 0 ? null : n);
                })),
                const SizedBox(width: 8),
                Expanded(child: _priceBox('PRICE WITHOUT DISCOUNT', base == null ? 'NOT SET' : '${fmt(base)} VP', () async {
                  final v = await askText(context, title: 'FULL PRICE (VP)', initial: base == null ? '' : '$base', hint: 'Shown struck through · empty = none', number: true);
                  if (v == null) return;
                  final n = num.tryParse(v.replaceAll(',', '').trim());
                  save(items, with_('base', n == null || n <= 0 ? null : n.round()));
                })),
              ]),
              const SizedBox(height: 8),
              Text(
                lines.isEmpty
                    ? 'Add items to see what they add up to.'
                    : 'ITEMS ADD UP TO ${fmt(sum)} VP${unknown > 0 ? ' · $unknown WITHOUT A PRICE' : ''}${custom != null && sum > custom ? ' · BUNDLE SAVES ${fmt(sum - custom)} VP' : ''}',
                style: VText.m(10, color: VColors.text),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Text('CONTENTS · ${items.length}', style: VText.d(20, weight: FontWeight.w900))),
            FilledButton.icon(
              onPressed: () async {
                final picked = await pickItems(context, title: 'ADD TO ${b.name.toUpperCase()}', kinds: kBundleKinds, already: items.toSet());
                if (picked == null || picked.isEmpty) return;
                final start = edited ? items : [for (final c in widget.current) c.$1];
                save([...start, ...picked.where((x) => !start.contains(x))], edit);
              },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('ADD ITEMS'),
            ),
          ]),
          const SizedBox(height: 6),
          if (!edited)
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(widget.current.isEmpty ? 'VALOWISH doesn\'t know what\'s in this bundle. Add its items.' : 'You haven\'t changed the contents yet. Start from the ${widget.current.length} items VALOWISH shows, or add your own.',
                    style: VText.b(13)),
                if (widget.current.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () {
                      final p = {...prices};
                      for (final c in widget.current) {
                        if (c.$2 != null && p[c.$1] == null) p[c.$1] = c.$2;
                      }
                      final f = {...free, for (final c in widget.current) if (c.$3) c.$1};
                      save([for (final c in widget.current) c.$1], with_('prices', p)..addAll(f.isEmpty ? {} : {'free': f.toList()}));
                    },
                    icon: const Icon(Icons.copy_all, size: 18),
                    label: const Text('START FROM THESE ITEMS'),
                  ),
                ],
              ]),
            ),
          if (edited) ...[
            Wrap(spacing: 6, children: [
              for (final g in const [('all', 'ALL'), ('skins', 'SKINS'), ('acc', 'ACCESSORIES')])
                PremiumChip(label: Text(g.$2), selected: group == g.$1, onSelected: (_) => setState(() => group = g.$1)),
            ]),
            const SizedBox(height: 8),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: group == 'all',
              onReorder: (a, z) {
                if (group != 'all') return;
                final next = [...items];
                final x = next.removeAt(a);
                next.insert(z > a ? z - 1 : z, x);
                save(next, edit);
              },
              children: [
                for (final it in shown)
                  Padding(
                    key: ValueKey('be-${it.id}'),
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Panel(
                      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                      child: Row(children: [
                        SizedBox(width: 80, height: 44, child: Art(it, height: 44)),
                        const SizedBox(width: 10),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                          Text('${kKindNames[it.kind] ?? it.kind}${it.weapon.isEmpty ? '' : ' · ${it.weapon}'}', style: VText.m(9)),
                          const SizedBox(height: 4),
                          Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            ActionChip(
                              avatar: const Icon(Icons.sell_outlined, size: 14),
                              label: Text(free.contains(it.id) ? 'INCLUDED' : priceFor(it.id) == null ? 'SET PRICE' : '${fmt(priceFor(it.id)!)} VP${prices[it.id] is num ? ' · YOURS' : ''}'),
                              onPressed: () => setPrice(it),
                            ),
                            PremiumChip(
                              label: const Text('FREE IN BUNDLE'),
                              selected: free.contains(it.id),
                              onSelected: (v) {
                                final f = {...free};
                                v ? f.add(it.id) : f.remove(it.id);
                                save(items, with_('free', f.toList()));
                              },
                            ),
                          ]),
                        ])),
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.close, color: VColors.muted),
                          onPressed: () {
                            final p = {...prices}..remove(it.id);
                            final f = {...free}..remove(it.id);
                            save([for (final x in items) if (x != it.id) x], with_('prices', p)..remove('free')..addAll(f.isEmpty ? {} : {'free': f.toList()}));
                          },
                        ),
                        if (group == 'all') const SizedBox(width: 28),
                      ]),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          const Muted('Your edits replace what VALOWISH found for this bundle on every device. Reset to go back.', size: 11),
        ]),
      );
    });
  }

  Widget _priceBox(String label, String value, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: VColors.panel2, border: Border.all(color: VColors.line)),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: VText.m(8)),
              Text(value, style: VText.d(18, weight: FontWeight.w900, color: VColors.gold)),
            ])),
            const Icon(Icons.edit, size: 16, color: VColors.muted),
          ]),
        ),
      );
}
