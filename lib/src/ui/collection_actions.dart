// Collection actions: long-press menus, selecting many items at once with
// batch actions (and undo), a multi-item picker for any cosmetic type, and the
// side-by-side skin compare.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../data/prices.dart';
import '../data/shop_history.dart';
import '../engine/engine.dart' show fmt;
import 'cosmetics.dart';
import 'skin_page.dart';
import 'custom_lists.dart' show showAddToCustom;
import 'theme.dart';
import 'widgets.dart';

/// Lists the actions can change; saved before every batch action for Undo.
const _undoKeys = ['wishlist', 'owned', 'priority', 'favorites', 'priorityViews', 'tierLists', 'buyingPlans', 'loadouts'];

Map<String, dynamic> _snapshot(AppData d) => {for (final k in _undoKeys) k: jsonDecode(jsonEncode(d.db[k]))};

void _restore(AppData d, Map<String, dynamic> snap) {
  for (final e in snap.entries) {
    d.db[e.key] = e.value;
  }
  d.save();
}

/// Runs [change] and shows "<label> · UNDO".
void undoable(AppData d, String label, void Function() change) {
  final snap = _snapshot(d);
  change();
  appMessengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(label),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(label: 'UNDO', onPressed: () => _restore(d, snap)),
    ));
}

void _removeAll(AppData d, String bucket, Iterable<String> ids) {
  final drop = ids.toSet();
  d.db[bucket] = d.ids(bucket).where((x) => !drop.contains(x)).toList();
  if (bucket == 'wishlist') d.db['priority'] = d.priority.where((x) => !drop.contains(x)).toList();
  d.save();
}

// ---------------------------------------------------------------- selection

/// The items picked for a batch action. While anything is picked, taps select
/// and a bar with the actions sits at the bottom of the screen.
class Selection extends ChangeNotifier {
  Selection._();
  static final Selection instance = Selection._();

  final Set<String> ids = {};
  /// What the list on screen shows (for "Select all").
  List<Item> visible = const [];
  OverlayEntry? _bar;

  bool get active => ids.isNotEmpty;
  bool has(String id) => ids.contains(id);

  void toggle(BuildContext context, String id) {
    if (!ids.remove(id)) ids.add(id);
    _sync(context);
  }

  void tap(BuildContext context, Item it, void Function(Item) open) {
    if (active) {
      toggle(context, it.id);
    } else {
      open(it);
    }
  }

  void hold(BuildContext context, Item it) {
    if (active) {
      toggle(context, it.id);
    } else {
      showItemActions(context, it);
    }
  }

  void start(BuildContext context, Iterable<String> first) {
    ids.addAll(first);
    _sync(context);
  }

  void selectAll(BuildContext context) {
    ids.addAll(visible.map((x) => x.id));
    _sync(context);
  }

  void clear() {
    ids.clear();
    _bar?.remove();
    _bar = null;
    notifyListeners();
  }

  void _sync(BuildContext context) {
    if (ids.isEmpty) {
      clear();
      return;
    }
    if (_bar == null) {
      final overlay = Overlay.maybeOf(context, rootOverlay: true);
      if (overlay != null) {
        _bar = OverlayEntry(builder: (_) => const _SelectionBar());
        overlay.insert(_bar!);
      }
    }
    notifyListeners();
  }
}

/// A selected item gets a red frame and a tick.
class Selectable extends StatelessWidget {
  const Selectable({super.key, required this.id, required this.child});
  final String id;
  final Widget child;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Selection.instance,
        child: child,
        builder: (context, child) {
          final on = Selection.instance.has(id);
          if (!Selection.instance.active) return child!;
          return Stack(children: [
            child!,
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: on ? VColors.red.withValues(alpha: 0.12) : Colors.transparent,
                    border: Border.all(color: on ? VColors.red : VColors.line, width: on ? 2 : 1),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 6,
              left: 6,
              child: IgnorePointer(
                child: Icon(on ? Icons.check_circle : Icons.radio_button_unchecked, color: on ? VColors.red : VColors.muted, size: 22),
              ),
            ),
          ]);
        },
      );
}

class _SelectionBar extends StatelessWidget {
  const _SelectionBar();
  @override
  Widget build(BuildContext context) {
    final sel = Selection.instance;
    final bottom = MediaQuery.paddingOf(context).bottom + (MediaQuery.sizeOf(context).width < 840 ? 140 : 16);
    return Positioned(
      left: 12,
      right: 12,
      bottom: bottom,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Material(
            color: const Color(0xF2141B22),
            shape: cutShape(cut: 12, side: const BorderSide(color: VColors.red)),
            elevation: 12,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: ListenableBuilder(
                listenable: sel,
                builder: (context, _) => Row(children: [
                  IconButton(tooltip: 'Stop selecting', icon: const Icon(Icons.close), onPressed: sel.clear),
                  Expanded(child: Text('${sel.ids.length} SELECTED', style: VText.d(16, weight: FontWeight.w900))),
                  TextButton(onPressed: () => sel.selectAll(context), child: const Text('ALL')),
                  FilledButton.icon(
                    onPressed: () => showBatchActions(context),
                    icon: const Icon(Icons.bolt, size: 18),
                    label: const Text('ACTIONS'),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Every action for the selected items.
Future<void> showBatchActions(BuildContext context) async {
  final nav = appNavigatorKey.currentContext ?? context;
  final s = AppScope.of(nav);
  final d = s.data;
  final ids = Selection.instance.ids.toList();
  final skins = ids.where((x) => s.catalog.item(x).kind == 'skins').toList();
  final locked = lockerLocked(s);
  Widget act(BuildContext c, IconData icon, String label, VoidCallback run, {bool enabled = true}) => ListTile(
        leading: Icon(icon, color: enabled ? VColors.red : VColors.muted),
        title: Text(label),
        enabled: enabled,
        onTap: () {
          Navigator.pop(c);
          run();
        },
      );
  await showModalBottomSheet<void>(
    context: nav,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4), child: Text('${ids.length} ITEMS', style: VText.d(20, weight: FontWeight.w900))),
          act(c, Icons.favorite, 'Add to Wishlist', () => undoable(d, 'Added to your Wishlist', () => d.addAll('wishlist', ids))),
          act(c, Icons.heart_broken_outlined, 'Remove from Wishlist', () => undoable(d, 'Removed from your Wishlist', () => _removeAll(d, 'wishlist', ids))),
          act(c, Icons.format_list_numbered, 'Add to Priority', () => undoable(d, 'Added to Priority', () {
                d.addAll('wishlist', ids);
                final p = d.priority;
                d.db['priority'] = [...p, ...ids.where((x) => !p.contains(x))];
                d.save();
              })),
          act(c, Icons.playlist_remove, 'Remove from Priority', () => undoable(d, 'Removed from Priority', () => _removeAll(d, 'priority', ids))),
          act(c, Icons.star_outline, 'Add to Favorites', () => undoable(d, 'Added to Favorites', () => d.addAll('favorites', ids))),
          act(c, Icons.star_border, 'Remove from Favorites', () => undoable(d, 'Removed from Favorites', () => _removeAll(d, 'favorites', ids))),
          act(c, Icons.check_circle_outline, locked ? 'Mark owned (Locker follows Riot)' : 'Mark owned', enabled: !locked,
              () => undoable(d, 'Marked as owned', () => d.addAll('owned', ids))),
          act(c, Icons.remove_circle_outline, 'Unmark owned', enabled: !locked, () => undoable(d, 'Removed from your Locker', () => _removeAll(d, 'owned', ids))),
          act(c, Icons.leaderboard_outlined, 'Add to a tier list…', () => addToTierList(nav, ids)),
          act(c, Icons.science_outlined, 'Add to a buying plan', () => undoable(d, 'Added to your buying plan', () => d.addToPlan(ids))),
          act(c, Icons.compare_arrows, 'Compare (2 or 3 skins)', enabled: skins.length >= 2 && skins.length <= 3, () => openCompare(nav, skins)),
          act(c, Icons.deselect, 'Clear the selection', Selection.instance.clear),
        ]),
      ),
    ),
  );
}

/// Long-press menu for one item.
Future<void> showItemActions(BuildContext context, Item it) {
  final s = AppScope.of(context);
  final d = s.data;
  final locked = lockerLocked(s);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) {
      Widget row(IconData icon, String label, VoidCallback run, {bool on = false, bool enabled = true}) => ListTile(
            leading: Icon(icon, color: on ? VColors.red : VColors.muted),
            title: Text(label),
            enabled: enabled,
            onTap: () {
              Navigator.pop(c);
              run();
            },
          );
      final wish = d.wishlist.contains(it.id), prio = d.priority.contains(it.id), fav = d.favorites.contains(it.id), own = d.owns(it.id);
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ListTile(
              leading: SizedBox(width: 72, child: Art(it, height: 30)),
              title: Text(it.name, style: VText.b(15, weight: FontWeight.w800)),
              subtitle: Text([it.weapon.isEmpty ? kKindNames[it.kind] ?? '' : it.weapon, priceLabel(d, it)].where((x) => x.isNotEmpty).join(' · '), style: VText.m(10)),
            ),
            const Divider(height: 1),
            row(Icons.open_in_new, 'Open', () => openSkin(context, it.id)),
            row(Icons.checklist, 'Select (pick more for batch actions)', () => Selection.instance.start(context, [it.id])),
            row(wish ? Icons.favorite : Icons.favorite_border, wish ? 'Remove from Wishlist' : 'Add to Wishlist', on: wish, () => d.toggle('wishlist', it.id)),
            row(Icons.format_list_numbered, prio ? 'Remove from Priority' : 'Add to Priority', on: prio, () {
              if (prio) {
                _removeAll(d, 'priority', [it.id]);
              } else {
                d.addAll('wishlist', [it.id]);
                d.db['priority'] = [...d.priority, it.id];
                d.save();
              }
            }),
            row(fav ? Icons.star : Icons.star_border, fav ? 'Remove from Favorites' : 'Add to Favorites', on: fav, () => d.toggle('favorites', it.id)),
            row(own ? Icons.check_circle : Icons.check_circle_outline, own ? 'Unmark owned' : 'Mark owned', on: own, enabled: !locked, () => d.toggle('owned', it.id)),
            row(Icons.leaderboard_outlined, 'Add to a tier list…', () => addToTierList(context, [it.id])),
            if (it.kind == 'skins' && it.weapon.isNotEmpty) row(Icons.view_quilt_outlined, 'Put in a loadout…', () => addToLoadout(context, it)),
            row(Icons.build_outlined, 'Add to Custom… (list, loadout, preset, plan)', () => showAddToCustom(context, it)),
            row(Icons.science_outlined, 'Add to a buying plan', () => d.addToPlan([it.id])),
            if (it.kind == 'skins') row(Icons.compare_arrows, 'Compare with…', () async {
              final other = await pickItems(context, title: 'COMPARE WITH', kinds: const ['skins'], max: 2);
              if (other != null && other.isNotEmpty && context.mounted) openCompare(context, [it.id, ...other]);
            }),
            row(Icons.sell_outlined, 'Set my price…', () async {
              final cur = asMap(d.db['prices'])[it.id];
              final v = await askText(context, title: 'MY PRICE FOR ${it.name.toUpperCase()}', initial: cur == null ? '' : '$cur', number: true, hint: 'VP · leave empty for the real price');
              if (v == null) return;
              final n = num.tryParse(v.replaceAll(',', '').trim());
              d.setCustomPrice(it.id, n == null || n < 0 ? null : n);
              showAppToast(n == null ? 'Back to the real price' : 'Price set to ${fmt(n)} VP');
            }),
            row(Icons.ios_share, 'Share', () {
              Clipboard.setData(ClipboardData(text: '${it.name}${it.edition.isEmpty ? '' : ' · ${it.edition}'} · ${priceLabel(d, it)}'));
              showAppToast('Copied: paste it anywhere to share');
            }),
          ]),
        ),
      );
    },
  );
}

/// Puts a skin on its weapon in one of your loadouts.
Future<void> addToLoadout(BuildContext context, Item it) async {
  final d = AppScope.of(context).data;
  final lists = d.records('loadouts');
  if (lists.isEmpty) {
    showAppToast('Create a loadout first (Collection → Loadouts).');
    return;
  }
  final id = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(title: Text('PUT ${it.name.toUpperCase()} IN…', style: VText.d(18, weight: FontWeight.w900))),
      for (final l in lists) ListTile(leading: const Icon(Icons.view_quilt_outlined), title: Text('${l['name']}'), onTap: () => Navigator.pop(c, '${l['id']}')),
    ])),
  );
  if (id == null) return;
  undoable(d, '${it.name} is in the loadout', () => d.setRecords('loadouts', [
        for (final l in lists)
          if (l['id'] == id) {...l, 'items': {...asMap(l['items']), it.weapon: it.id}..remove('${it.weapon}:chroma')} else l,
      ], 'Loadout updated'));
}

/// Puts items into a tier of one of your tier lists (or a new list).
Future<void> addToTierList(BuildContext context, List<String> ids) async {
  final d = AppScope.of(context).data;
  final lists = d.records('tierLists');
  if (lists.isEmpty) {
    showAppToast('Create a tier list first (Collection → Tier lists).');
    return;
  }
  final pick = await showModalBottomSheet<(String, int)>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4), child: Text('ADD ${ids.length} TO…', style: VText.d(20, weight: FontWeight.w900))),
          for (final l in lists) ...[
            Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 4), child: Text('${l['name']}'.toUpperCase(), style: VText.m(11, color: VColors.text))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final (i, t) in asList(l['tiers']).whereType<Map>().indexed)
                  ActionChip(label: Text('${t['label']}'), onPressed: () => Navigator.pop(c, ('${l['id']}', i))),
              ]),
            ),
          ],
          const SizedBox(height: 12),
        ]),
      ),
    ),
  );
  if (pick == null) return;
  undoable(d, 'Added to the tier list', () {
    final next = [
      for (final l in lists)
        if (l['id'] != pick.$1)
          l
        else
          {
            ...l,
            'tiers': [
              for (final (i, t) in asList(l['tiers']).whereType<Map>().indexed)
                {
                  ...Map<String, dynamic>.from(t),
                  'items': [
                    ...[for (final x in asList(t['items'])) '$x'].where((x) => !ids.contains(x)),
                    if (i == pick.$2) ...ids,
                  ],
                },
            ],
          },
    ];
    d.setRecords('tierLists', next, 'Added to tier list');
  });
}

// ---------------------------------------------------------------- multi picker

const kKindTabs = [
  ('skins', 'Skins'), ('buddies', 'Buddies'), ('playercards', 'Cards'), ('sprays', 'Sprays'),
  ('playertitles', 'Titles'), ('flex', 'Flex'), ('agents', 'Agents'), ('bundles', 'Bundles'),
];

/// Pick one or many items of any kind. Search, a source (all, wishlist,
/// owned, priority), a weapon, then tick and add. Returns null when cancelled.
Future<List<String>?> pickItems(BuildContext context, {String title = 'ADD ITEMS', List<String> kinds = const ['skins'], int max = 999, Set<String> already = const {}, String weapon = ''}) {
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: VColors.bg,
    builder: (c) => FractionallySizedBox(heightFactor: 0.94, child: _MultiPicker(title: title, kinds: kinds, max: max, already: already, weapon: weapon)),
  );
}

class _MultiPicker extends StatefulWidget {
  const _MultiPicker({required this.title, required this.kinds, required this.max, required this.already, this.weapon = ''});
  final String title, weapon;
  final List<String> kinds;
  final int max;
  final Set<String> already;
  @override
  State<_MultiPicker> createState() => _MultiPickerState();
}

class _MultiPickerState extends State<_MultiPicker> {
  late String kind = widget.kinds.first;
  late String weapon = widget.weapon;
  String q = '', source = 'all';
  final List<String> picked = [];
  /// The same sort and filters as Collection (tiers, collections, price…).
  final BrowserPrefs filters = BrowserPrefs();

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      s.catalog.ensure(kind);
      final query = q.trim().toLowerCase();
      final pool = s.catalog.kind(kind).where((x) {
        if (x.isDefault && kind == 'skins') return false;
        if (weapon.isNotEmpty && x.weapon != weapon) return false;
        if (source == 'wishlist' && !d.wishlist.contains(x.id)) return false;
        if (source == 'owned' && !d.owns(x.id)) return false;
        if (source == 'priority' && !d.priority.contains(x.id)) return false;
        return query.isEmpty || '${x.name} ${x.weapon}'.toLowerCase().contains(query);
      }).toList();
      final shown = applyBrowser(pool, filters, d, weaponOrder: s.catalog.weapons).take(250).toList();
      pool
        ..clear()
        ..addAll(shown);
      return Padding(
        padding: EdgeInsets.only(left: 12, right: 12, top: 12, bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(widget.title, style: VText.d(20, weight: FontWeight.w900))),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ]),
          Row(children: [
            Expanded(child: TextField(decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search), isDense: true), onChanged: (v) => setState(() => q = v))),
            const SizedBox(width: 6),
            Badge(
              isLabelVisible: filters.filterCount > 0,
              label: Text('${filters.filterCount}'),
              child: IconButton.outlined(
                tooltip: 'Sort & filter',
                icon: const Icon(Icons.tune),
                onPressed: () async {
                  await showFilterSheet(context, filters, kind == 'skins' ? s.catalog.weaponList : const [], skins: kind == 'skins');
                  if (mounted) setState(() {});
                },
              ),
            ),
          ]),
          const SizedBox(height: 6),
          if (widget.kinds.length > 1)
            SizedBox(
              height: 38,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final k in kKindTabs.where((k) => widget.kinds.contains(k.$1)))
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(k.$2), selected: kind == k.$1, onSelected: (_) => setState(() {
                        kind = k.$1;
                        weapon = '';
                      }))),
              ]),
            ),
          SizedBox(
            height: 38,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final x in const [('all', 'All'), ('wishlist', 'Wishlist'), ('priority', 'Priority'), ('owned', 'Owned')])
                Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(x.$2), selected: source == x.$1, onSelected: (_) => setState(() => source = x.$1))),
              if (kind == 'skins') ...[
                const VerticalDivider(),
                for (final w in ['', ...s.catalog.weapons])
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(w.isEmpty ? 'Any weapon' : w), selected: weapon == w, onSelected: (_) => setState(() => weapon = w))),
              ],
            ]),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: pool.isEmpty
                ? Center(child: Muted(s.catalog.has(kind) ? 'Nothing matches.' : 'Loading…'))
                : GridView.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 170, crossAxisSpacing: 6, mainAxisSpacing: 6, childAspectRatio: 1.1),
                    itemCount: pool.length,
                    itemBuilder: (c, i) {
                      final x = pool[i];
                      final on = picked.contains(x.id);
                      final had = widget.already.contains(x.id);
                      return InkWell(
                        onTap: had ? null : widget.max == 1 ? () => Navigator.pop(context, [x.id]) : () => setState(() {
                          if (on) {
                            picked.remove(x.id);
                          } else if (picked.length < widget.max) {
                            picked.add(x.id);
                          }
                        }),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: on ? VColors.red.withValues(alpha: 0.15) : VColors.panel,
                            border: Border.all(color: on ? VColors.red : VColors.line, width: on ? 2 : 1),
                          ),
                          child: Opacity(
                            opacity: had ? 0.4 : 1,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Row(children: [
                                Icon(on ? Icons.check_circle : Icons.radio_button_unchecked, size: 16, color: on ? VColors.red : VColors.muted),
                                const Spacer(),
                                if (d.owns(x.id)) const Icon(Icons.check, size: 14, color: VColors.green),
                                if (d.wishlist.contains(x.id)) const Icon(Icons.favorite, size: 14, color: VColors.red),
                              ]),
                              Expanded(child: Art(x, height: 46)),
                              Text(x.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(10, weight: FontWeight.w700)),
                            ]),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                if (picked.isNotEmpty) TextButton(onPressed: () => setState(picked.clear), child: const Text('CLEAR')),
                TextButton(onPressed: () => setState(() {
                  for (final x in pool) {
                    if (picked.length >= widget.max) break;
                    if (!picked.contains(x.id) && !widget.already.contains(x.id)) picked.add(x.id);
                  }
                }), child: const Text('ALL SHOWN')),
                const Spacer(),
                FilledButton(onPressed: picked.isEmpty ? null : () => Navigator.pop(context, picked), child: Text('ADD (${picked.length})')),
              ]),
            ),
          ),
        ]),
      );
    });
  }
}

// ---------------------------------------------------------------- compare

Future<void> openCompare(BuildContext context, List<String> ids) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CompareScreen(ids: ids.take(3).toList()), settings: const RouteSettings(name: 'Compare')));

/// Two or three skins side by side, with the best value in each row marked.
class CompareScreen extends StatefulWidget {
  const CompareScreen({super.key, required this.ids});
  final List<String> ids;
  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  late List<String> ids = [...widget.ids];

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final items = [for (final id in ids) s.catalog.item(id)];
      final puuid = d.isRiotProfile ? d.profileId : '';
      if (puuid.isNotEmpty) ShopHistory.instance.load(puuid);
      // (label, value per item, numeric value for "best", lower is better?)
      final rows = <(String, List<String>, List<num?>, bool)>[
        ('Weapon', [for (final x in items) x.weapon], const [], false),
        ('Tier', [for (final x in items) x.editionInfo?.name ?? '—'], [for (final x in items) x.editionInfo?.rank], false),
        ('Price', [for (final x in items) priceLabel(d, x)], [for (final x in items) priceOf(d, x)], true),
        ('Radianite to max', [for (final x in items) PriceBook.instance.rpToMax(x) == null ? '—' : '${fmt(PriceBook.instance.rpToMax(x)!)} RP'],
            [for (final x in items) PriceBook.instance.rpToMax(x)], true),
        ('Levels', [for (final x in items) '${x.levels.length}'], [for (final x in items) x.levels.length], false),
        ('Variants', [for (final x in items) '${x.chromas.length}'], [for (final x in items) x.chromas.length], false),
        ('In the daily rotation', [for (final x in items) switch (PriceBook.instance.inRotation(x.id)) { true => 'Yes', false => 'No', _ => '?' }], const [], false),
        if (puuid.isNotEmpty)
          ('Seen in your store', [for (final x in items) '${ShopHistory.instance.seen(puuid, x.id).count}×'],
              [for (final x in items) ShopHistory.instance.seen(puuid, x.id).count], false),
        ('Owned', [for (final x in items) d.owns(x.id) ? 'Yes' : 'No'], const [], false),
        ('Wishlist', [for (final x in items) d.priority.contains(x.id) ? 'Priority #${d.priority.indexOf(x.id) + 1}' : d.wishlist.contains(x.id) ? 'Yes' : 'No'], const [], false),
      ];
      final w = MediaQuery.sizeOf(context).width;
      return Scaffold(
        appBar: AppBar(title: const Text('COMPARE'), actions: [
          if (ids.length < 3)
            IconButton(
              tooltip: 'Add a skin',
              icon: const Icon(Icons.add),
              onPressed: () async {
                final more = await pickItems(context, title: 'ADD TO COMPARE', kinds: const ['skins'], max: 3 - ids.length, already: ids.toSet());
                if (more != null) setState(() => ids = [...ids, ...more].take(3).toList());
              },
            ),
        ]),
        body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 60), children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: w >= 700 ? 160 : 92),
            for (final x in items)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: InkWell(
                    onTap: () => openSkin(context, x.id),
                    child: Panel(
                      padding: const EdgeInsets.all(8),
                      child: Column(children: [
                        SizedBox(height: w >= 700 ? 90 : 56, child: Art(x, height: w >= 700 ? 80 : 50)),
                        const SizedBox(height: 6),
                        Text(x.name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w800)),
                        if (ids.length > 2)
                          IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 16), onPressed: () => setState(() => ids.remove(x.id))),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          for (final r in rows)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: VColors.line))),
              child: Row(children: [
                SizedBox(width: w >= 700 ? 160 : 92, child: Text(r.$1.toUpperCase(), style: VText.m(10))),
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: Builder(builder: (context) {
                      final nums = r.$3.whereType<num>().toList();
                      final best = nums.length > 1 && r.$3[i] != null && r.$3[i] == (r.$4 ? nums.reduce((a, b) => a < b ? a : b) : nums.reduce((a, b) => a > b ? a : b));
                      return Text(r.$2[i], textAlign: TextAlign.center, style: VText.b(13, weight: best ? FontWeight.w900 : FontWeight.w500, color: best ? VColors.green : VColors.text));
                    }),
                  ),
              ]),
            ),
          const SizedBox(height: 10),
          const Muted('Green marks the best in each row (cheapest price and Radianite, most levels, variants and sightings, highest tier).', size: 11),
        ]),
      );
    });
  }
}
