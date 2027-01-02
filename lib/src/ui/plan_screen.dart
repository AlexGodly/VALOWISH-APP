// Plan: everything about spending VP, in sub-tabs so nothing needs a long
// scroll. Priority plan (with a simulated balance that never touches your real
// VP), the VP / RP calculator, the monthly planner and budget, the buying
// simulator, savings goals, bundle reserves, money spent and insights.
// Everything except the simulated balance is saved to your VALOWISH account.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/tab_layout.dart';
import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../data/pass_book.dart';
import '../data/prices.dart';
import '../engine/engine.dart' show fmt, uid;
import 'collection_actions.dart';
import 'insights.dart';
import 'rank_row.dart';
import 'collection_tools.dart';
import 'cosmetics.dart';
import 'profiles.dart';
import 'shell_tabs.dart';
import 'tab_host.dart';
import 'skin_page.dart';
import 'skin_sheets.dart';
import 'battle_passes_page.dart' show PassInsights;
import 'skin_lines.dart';
import 'net_image.dart';
import 'theme.dart';
import 'widgets.dart';
import 'profile_screen.dart' show PurchasesView, loadPasses, passArtOf, purchaseName;
import 'premium_tabs.dart';

const _tabs = [
  ('priority', 'Priority plan', Icons.format_list_numbered),
  ('calc', 'Calculator', Icons.calculate_outlined),
  ('monthly', 'Monthly', Icons.calendar_month),
  ('simulator', 'Simulator', Icons.science_outlined),
  ('goals', 'Saving goals', Icons.savings_outlined),
  ('reserves', 'Bundle reserves', Icons.inventory_2_outlined),
  ('spent', 'Money spent', Icons.payments_outlined),
  ('purchases', 'Purchases', Icons.receipt_long_outlined),
  ('insights', 'Insights', Icons.insights_outlined),
];

/// Lets another tab jump to the calculator with an amount filled in.
final ValueNotifier<({String tab, num? need})?> planJump = ValueNotifier(null);

class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key, this.only});

  /// 34.0: just this tab, shown on another page.
  final String? only;
  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  late String tab = widget.only ?? TabLayout.start('Plan', 'priority');
  num? calcNeed;

  @override
  void initState() {
    super.initState();
    if (widget.only != null) return;
    planJump.addListener(_jump);
    // 34.0: the page may only be built by the jump itself.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _jump();
    });
  }

  @override
  void dispose() {
    planJump.removeListener(_jump);
    super.dispose();
  }

  void _jump() {
    final j = planJump.value;
    if (j == null) return;
    setState(() {
      tab = j.tab;
      calcNeed = j.need;
    });
    planJump.value = null;
  }

  @override
  Widget build(BuildContext context) {
    final tabs = TabLayout.arrange(context, 'Plan', _tabs, (t) => TabInfo(t.$1, t.$2, t.$3), make: (t) => (t.id, t.label, t.icon));
    if (tab.contains(':') && !tabs.any((t) => t.$1 == tab)) tab = tabs.first.$1;
    final Widget body = switch (tab) {
      _ when tab.contains(':') => TabHost(tab),
      'calc' => VpCalculator(key: ValueKey('calc$calcNeed'), initialNeed: calcNeed),
      'monthly' => const _MonthlyTab(),
      'simulator' => const _SimulatorTab(),
      'goals' => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: const [GoalsPanel()]),
      'reserves' => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: const [BundleReservePanel()]),
      'spent' => const _MoneySpentTab(),
      'purchases' => const PurchasesView(),
      'insights' => const _InsightsTab(),
      _ => const _PriorityPlanTab(),
    };
    if (widget.only != null) return body;
    if (ShellTabs.bottom(context)) {
      ShellTabs.publish('Plan', [
        TabRowSpec([for (final t in tabs) TabEntry(t.$1, t.$2, t.$3)], tab, (id) => setState(() => tab = id)),
      ]);
      return body;
    }
    ShellTabs.publish('Plan', const []);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        child: PremiumTabs([for (final t in tabs) PTab(t.$1, t.$2, t.$3)], value: tab, onChanged: (id) => setState(() => tab = id)),
      ),
      Expanded(child: body),
    ]);
  }
}

/// Quick-add VP for simulations: your preset amounts (edit them), plus any
/// amount you type. Presets are saved in preferences.vpQuickAdd (synced with
/// the website).
const kVpQuickAddDefaults = [1000, 2500, 5000, 10000];

List<num> vpQuickAdd(AppData d) {
  final v = [for (final x in asList(asMap(d.db['preferences'])['vpQuickAdd'])) if (x is num && x != 0) x];
  return v.isEmpty ? kVpQuickAddDefaults : v;
}

void setVpQuickAdd(AppData d, List<num>? values) {
  final prefs = asMap(d.db['preferences']);
  if (values == null) {
    prefs.remove('vpQuickAdd');
  } else {
    prefs['vpQuickAdd'] = values;
  }
  d.db['preferences'] = prefs;
  d.save();
}

class VpQuickAdd extends StatelessWidget {
  const VpQuickAdd({super.key, required this.current, required this.onSet, this.amounts, this.onSaveAmounts, this.editorTitle, this.max});
  final num current;
  final ValueChanged<num> onSet;
  /// Own amounts (a saving goal's) instead of the shared quick adds; saved with [onSaveAmounts] (null = reset).
  final List<num>? amounts;
  final void Function(List<num>? values)? onSaveAmounts;
  final String? editorTitle;
  /// The highest value (a goal's target).
  final num? max;

  @override
  Widget build(BuildContext context) {
    final d = AppScope.of(context).data;
    final presets = amounts ?? vpQuickAdd(d);
    num clamp(num v) => v < 0 ? 0 : (max != null && v > max! ? max! : v);
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      for (final add in presets)
        ActionChip(
          label: Text(add < 0 ? '−${fmt(-add)}' : '+${fmt(add)}', style: TextStyle(color: add < 0 ? const VColor(0xFFFF7B84) : null)),
          onPressed: () => onSet(clamp(current + add)),
        ),
      ActionChip(
        avatar: const Icon(Icons.edit_outlined, size: 16),
        label: const Text('Custom'),
        onPressed: () async {
          final r = await _askCustom(context, current);
          if (r != null) onSet(clamp(r));
        },
      ),
      IconButton(
        tooltip: 'Edit quick-add amounts',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.tune, size: 18),
        onPressed: () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => _QuickAddEditor(initial: amounts, onSave: onSaveAmounts, title: editorTitle)),
      ),
    ]);
  }
}

/// Add or remove any amount of VP.
Future<num?> _askCustom(BuildContext context, num current) {
  final ctl = TextEditingController();
  var minus = false;
  return showDialog<num>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      num? n() => num.tryParse(ctl.text.replaceAll(',', '').replaceAll(' ', ''));
      final v = n();
      final result = v == null ? null : (minus ? current - v : current + v);
      return AlertDialog(
        title: const Text('Add custom VP'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          PremiumSwitch<bool>(
            segments: const [ButtonSegment(value: false, label: Text('Add'), icon: Icon(Icons.add)), ButtonSegment(value: true, label: Text('Remove'), icon: Icon(Icons.remove))],
            selected: {minus},
            onSelectionChanged: (x) => set(() => minus = x.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: ctl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9, ]'))],
            decoration: const InputDecoration(labelText: 'VP', hintText: 'e.g. 1375', suffixText: 'VP'),
            onChanged: (_) => set(() {}),
            onSubmitted: (_) => Navigator.pop(c, result),
          ),
          const SizedBox(height: 10),
          Text(result == null ? 'Simulated now: ${fmt(current)} VP' : '${fmt(current)} → ${fmt(result < 0 ? 0 : result)} VP', style: VText.m(12, color: VColors.muted)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: result == null ? null : () => Navigator.pop(c, result), child: Text(minus ? 'Remove' : 'Add')),
        ],
      );
    }),
  );
}

/// Edit the quick-add presets: add, remove, reorder, reset.
class _QuickAddEditor extends StatefulWidget {
  const _QuickAddEditor({this.initial, this.onSave, this.title});
  /// A goal's own amounts; null edits the shared quick adds.
  final List<num>? initial;
  final void Function(List<num>? values)? onSave;
  final String? title;
  @override
  State<_QuickAddEditor> createState() => _QuickAddEditorState();
}

class _QuickAddEditorState extends State<_QuickAddEditor> {
  late List<num> values;
  /// The next amount removes VP (e.g. −1,000) instead of adding it.
  bool minus = false;
  final ctl = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    values = [...(widget.initial ?? vpQuickAdd(AppScope.of(context).data))];
  }

  void _save() => widget.onSave != null ? widget.onSave!([...values]) : setVpQuickAdd(AppScope.of(context).data, [...values]);

  void _add() {
    final raw = num.tryParse(ctl.text.replaceAll(',', '').replaceAll(' ', '').replaceAll('−', '-'));
    if (raw == null || raw == 0) return;
    final n = minus ? -raw.abs() : raw;
    if (values.contains(n)) {
      toast(context, '${fmt(n)} is already there.');
      return;
    }
    if (values.length >= 12) {
      toast(context, 'Up to 12 amounts.');
      return;
    }
    setState(() {
      values.add(n);
      ctl.clear();
    });
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final d = AppScope.of(context).data;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.title ?? 'Quick-add amounts', style: VText.d(22, weight: FontWeight.w900)),
        Muted(
            widget.onSave != null
                ? 'This goal\'s +VP and −VP buttons. Negative amounts take VP away. Synced with the website.'
                : 'The +VP and −VP buttons in the Priority plan and the Buying Simulator. Negative amounts take VP away (e.g. −1,000 or −6,000). Synced with the website.',
            size: 11),
        const SizedBox(height: 10),
        ReorderableListView(
          shrinkWrap: true,
          buildDefaultDragHandles: false,
          physics: const NeverScrollableScrollPhysics(),
          onReorder: (a, b) {
            setState(() {
              if (b > a) b--;
              values.insert(b, values.removeAt(a));
            });
            _save();
          },
          children: [
            for (final (i, v) in values.indexed)
              ListTile(
                key: ValueKey('q$v'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_indicator, color: VColors.muted)),
                title: Text(v < 0 ? '−${fmt(-v)} VP' : '+${fmt(v)} VP', style: VText.d(18, color: v < 0 ? const VColor(0xFFFF7B84) : VColors.gold)),
                trailing: IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: values.length <= 1
                      ? null
                      : () {
                          setState(() => values.removeAt(i));
                          _save();
                        },
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Row(children: [
          SizedBox(
            width: 104,
            child: PremiumSwitch<bool>(
              compact: true,
              segments: const [ButtonSegment(value: false, label: Text('+')), ButtonSegment(value: true, label: Text('−'))],
              selected: {minus},
              onSelectionChanged: (x) => setState(() => minus = x.first),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: ctl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9, \-−]'))],
              decoration: InputDecoration(hintText: minus ? 'Amount to take away, e.g. 1000' : 'New amount, e.g. 1375', suffixText: 'VP', isDense: true),
              onSubmitted: (_) => _add(),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)), onPressed: _add, icon: const Icon(Icons.add, size: 18), label: Text(minus ? 'Add −VP amount' : 'Add +VP amount')),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ActionChip(
            avatar: const Icon(Icons.inventory_2_outlined, size: 16),
            label: const Text('Use VP pack sizes'),
            onPressed: () {
              final packs = {for (final x in CalcSettings.of(d).packs) x.vp}.toList()..sort();
              setState(() => values = <num>[...packs.take(8)]);
              _save();
            },
          ),
          ActionChip(
            avatar: const Icon(Icons.restart_alt, size: 16),
            label: const Text('Reset'),
            onPressed: () {
              setState(() => values = widget.onSave != null ? [100, 500, 1000] : [...kVpQuickAddDefaults]);
              widget.onSave != null ? widget.onSave!(null) : setVpQuickAdd(d, null);
            },
          ),
        ]),
      ]),
    );
  }
}


/// "+N VP added to your balance": what that costs in money, with a shortcut
/// to the calculator. Used by the Priority plan and the Buying Simulator.
class _AddedVp extends StatelessWidget {
  const _AddedVp({required this.real, required this.simulated});
  final num real, simulated;
  @override
  Widget build(BuildContext context) {
    final d = AppScope.of(context).data;
    final added = (simulated - real).ceil();
    if (added <= 0) return const SizedBox.shrink();
    final cfg = CalcSettings.of(d);
    final best = packPlans(cfg.packs, added);
    final perVp = cfg.packs.map((p) => p.price / p.vp).reduce(math.min);
    final plan = best.isEmpty ? null : best.first;
    final packs = plan == null
        ? ''
        : (plan.counts.entries.toList()..sort((a, b) => cfg.packs[b.key].vp.compareTo(cfg.packs[a.key].vp)))
            .map((e) => '${e.value} × ${fmt(cfg.packs[e.key].vp)}')
            .join(' + ');
    final leftOver = plan == null ? 0 : plan.vp - added;
    Widget big(String label, String value, Color color, {String? sub}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: VText.m(9)),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: VText.d(28, color: color, weight: FontWeight.w900))),
          if (sub != null) Text(sub, style: VText.m(9, color: VColors.muted)),
        ]);
    return Container(
      decoration: ShapeDecoration(
        shape: cutShape(cut: 14, side: BorderSide(color: VColors.violet.withValues(alpha: 0.6))),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColors.violet.withValues(alpha: 0.20), VColors.panel2]),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.add_card, color: VColors.violet, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text('VP added for this simulation', style: VText.m(10, color: VColors.text))),
          Text('${fmt(real)} → ${fmt(simulated)} VP', style: VText.m(10, color: VColors.muted)),
        ]),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: big('ADDED', '+${fmt(added)} VP', VColors.violet, sub: 'on top of your ${fmt(real)} VP')),
          Container(width: 1, height: 52, color: VColors.line, margin: const EdgeInsets.symmetric(horizontal: 12)),
          Expanded(
            child: big('YOU\'D PAY', plan == null ? '≈ ${_money(added * perVp, cfg.currency)}' : _money(plan.price, cfg.currency), VColors.gold,
                sub: plan == null ? 'at your best rate' : '$packs VP${leftOver > 0 ? ' · ${fmt(leftOver)} VP extra' : ''}'),
          ),
        ]),
        const SizedBox(height: 8),
        Text('≈ ${_money(added * perVp, cfg.currency)} at your best pack rate · prices from the VP Calculator settings (${cfg.currency})', style: VText.m(9, color: VColors.dim)),
        const SizedBox(height: 10),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: VColors.violet, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(42)),
          onPressed: () => planJump.value = (tab: 'calc', need: added),
          icon: const Icon(Icons.calculate_outlined, size: 18),
          label: Text('Calculate ${fmt(added)} VP'),
        ),
      ]),
    );
  }
}

/// The balance a Riot profile really has, else the tracked VP.
num _balance(AppScope s) {
  final w = s.data.isRiotProfile ? s.riot.walletFor(s.data.profileId) : null;
  return w?.vp ?? s.data.vp;
}

String _money(num v, String cur) => '${v.toStringAsFixed(2)} $cur';

// ---------------------------------------------------------------- Priority plan

class _PriorityPlanTab extends StatefulWidget {
  const _PriorityPlanTab();
  @override
  State<_PriorityPlanTab> createState() => _PriorityPlanTabState();
}

class _PriorityPlanTabState extends State<_PriorityPlanTab> {
  /// 43.1: drag to reorder, move to the top or bottom, take out or add skins.
  Widget _edit(AppScope s, AppData d) {
    final l = [for (final i in d.priority) if (!i.contains(':') && !d.owns(i)) i];
    void put(List<String> to, String moved) => d.orderPriority(to, moved);
    void move(String id, int to) => put([...l]..remove(id)..insert(to, id), id);
    Future<void> add() async {
      final r = await pickItems(context, title: 'ADD TO PRIORITY', already: {...d.priority, ...d.owned});
      final add = [for (final id in r ?? const <String>[]) if (!d.priority.contains(id) && !d.owns(id)) id];
      if (add.isEmpty || !mounted) return;
      for (final id in add) {
        d.toggle('priority', id);
      }
      // New skins start at the bottom: move them up from there.
      put([...l, ...add], add.first);
    }

    final narrow = MediaQuery.sizeOf(context).width < 620;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        child: Row(children: [
          Expanded(child: Muted(l.isEmpty ? 'Nothing in it yet.' : narrow ? 'Hold a skin by its handle to move it.' : 'Drag a skin by its handle to move it. The order is saved as you go.', size: 13)),
          OutlinedButton.icon(onPressed: add, icon: const Icon(Icons.add, size: 18), label: const Text('Add')),
          const SizedBox(width: 8),
          FilledButton(onPressed: () => setState(() => editing = false), child: const Text('Done')),
        ]),
      ),
      if (l.isEmpty)
        const Padding(padding: EdgeInsets.all(16), child: EmptyPlate('Your Priority list is empty. Add the skins you want most.'))
      else
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
            buildDefaultDragHandles: false,
            itemCount: l.length,
            onReorder: (from, to) => put([...l]..removeAt(from)..insert(to > from ? to - 1 : to, l[from]), l[from]),
            itemBuilder: (context, i) {
              final it = s.catalog.item(l[i]), p = priceOf(d, it);
              return Padding(
                key: ValueKey(l[i]),
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  color: VColors.panel,
                  shape: cutShape(cut: 9, side: const BorderSide(color: VColors.line)),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                    child: Row(children: [
                      ReorderableDragStartListener(index: i, child: const MouseRegion(cursor: SystemMouseCursors.grab, child: Padding(padding: EdgeInsets.all(9), child: Icon(Icons.drag_indicator, color: VColors.muted)))),
                      SizedBox(width: 34, child: Text('${i + 1}', textAlign: TextAlign.center, style: VText.d(18, weight: FontWeight.w900, color: i < 3 ? VColors.gold : VColors.text))),
                      SizedBox(width: narrow ? 74 : 110, child: Art(it, height: 38)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)),
                          Text(p == null ? 'Price unknown' : '${fmt(p)} VP', style: VText.b(12.5, color: VColors.muted)),
                        ]),
                      ),
                      if (!narrow) ...[
                        _editButton('To the top', Icons.vertical_align_top, i == 0 ? null : () => move(l[i], 0)),
                        _editButton('To the bottom', Icons.vertical_align_bottom, i == l.length - 1 ? null : () => move(l[i], l.length - 1)),
                        _editButton('Take out', Icons.close, () => d.toggle('priority', l[i])),
                      ] else
                        PopupMenuButton<String>(
                          tooltip: 'More',
                          onSelected: (v) => v == 'top' ? move(l[i], 0) : v == 'end' ? move(l[i], l.length - 1) : d.toggle('priority', l[i]),
                          itemBuilder: (_) => [
                            if (i > 0) const PopupMenuItem(value: 'top', child: Text('To the top')),
                            if (i < l.length - 1) const PopupMenuItem(value: 'end', child: Text('To the bottom')),
                            const PopupMenuItem(value: 'out', child: Text('Take out')),
                          ],
                        ),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
    ]);
  }

  /// Simulation only: what your VP would cover. Never saved.
  num? simVp;
  bool all = false;
  bool coveredOnly = true;
  /// 43.1: changing the order of your Priority list right here.
  bool editing = false;

  /// Off: only your Priority list. On: the rest of your Wishlist after it.
  bool withWishlist = false;
  // 18.0: filters (several weapons and editions at once); ranks stay the
  // full plan's, with each skin's rank among its weapon too.
  Set<String> wf = {}, ef = {};

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      if (editing) return _edit(s, d);
      final real = _balance(s);
      final vp = simVp ?? real;
      final targets = [...d.priority, if (withWishlist) ...d.wishlist.where((i) => !d.priority.contains(i))].where((i) => !i.contains(':') && !d.owns(i)).toList();
      final have = d.isRiotProfile ? s.riot.ownedUpgrades : const <String>{};
      num running = 0, total = 0;
      var covered = 0, unknown = 0;
      int rpAll = 0, rpCovered = 0;
      final rows = <Widget>[];
      final perWeapon = <String, int>{};
      for (var i = 0; i < targets.length; i++) {
        final it = s.catalog.item(targets[i]);
        perWeapon[it.weapon] = (perWeapon[it.weapon] ?? 0) + 1;
        final shown = (wf.isEmpty || wf.contains(it.weapon)) && (ef.isEmpty || ef.contains(it.edition));
        final p = priceOf(d, it);
        if (p == null) unknown++;
        total += p ?? 0;
        running += p ?? 0;
        final ok = vp > 0 && p != null && running <= vp;
        if (ok) covered = i + 1;
        final rp = PriceBook.instance.rpToMax(it, have: have) ?? 0;
        rpAll += rp;
        if (ok) rpCovered += rp;
        if (shown && (all || rows.length < 30)) rows.add(_PlanRow(rank: i + 1, item: it, price: p, ok: ok, running: running, weaponRank: wf.isEmpty ? null : perWeapon[it.weapon]));
      }
      final rpShown = coveredOnly ? rpCovered : rpAll;
      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Muted(simVp == null ? 'Your VP' : 'Simulated VP, not saved', size: 13),
                VpText(vpText(vp), size: 34, color: simVp == null ? VColors.gold : VColors.violet),
                Muted(vp <= 0 ? 'Enter your VP to see what you can afford.' : covered == 0 ? 'Not enough for your #1 yet.' : 'Covers your top $covered of ${targets.length}.'),
              ])),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                FilledButton.tonal(
                  onPressed: () async {
                    final v = await askText(context, title: 'Simulate VP', initial: '${vp.round()}', number: true, hint: 'Only for this plan, your VP stays the same');
                    final n = num.tryParse((v ?? '').replaceAll(',', ''));
                    if (n != null && n >= 0) setState(() => simVp = n);
                  },
                  child: const Text('Simulate'),
                ),
                if (simVp != null) TextButton(onPressed: () => setState(() => simVp = null), child: const Text('Use my VP')),
                if (simVp == null && !d.isRiotProfile)
                  TextButton(
                    onPressed: () async {
                      final v = await askText(context, title: 'VP balance', initial: d.vp > 0 ? '${d.vp.round()}' : '', number: true, hint: 'e.g. 4250');
                      final n = num.tryParse((v ?? '').replaceAll(',', ''));
                      if (n != null && n >= 0) d.setVp(n);
                    },
                    child: const Text('Edit my VP'),
                  ),
              ]),
            ]),
            const SizedBox(height: 6),
            VpQuickAdd(current: vp, onSet: (n) => setState(() => simVp = n)),
            if (simVp != null && simVp! > real) ...[
              const SizedBox(height: 10),
              _AddedVp(real: real, simulated: simVp!),
            ],
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: StatTile(vpText(total), unknown > 0 ? 'Total VP · $unknown unpriced' : 'TOTAL VP')),
          const SizedBox(width: 8),
          Expanded(child: StatTile(vpText(math.max(0, total - vp)), 'STILL NEEDED')),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              onTap: () => setState(() => coveredOnly = !coveredOnly),
              child: StatTile('${fmt(rpShown)} RP', coveredOnly ? 'RP TO MAX · COVERED ▾' : 'RP TO MAX · ALL ▾'),
            ),
          ),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(child: Muted(withWishlist ? 'Your Priority list, then the rest of your Wishlist. Tap a skin to open it.' : 'Your Priority list, in order. Tap a skin to open it.', size: 12)),
          TextButton.icon(onPressed: () => setState(() => editing = true), icon: const Icon(Icons.edit_outlined, size: 17), label: const Text('Edit')),
          TextButton.icon(
            onPressed: total - vp > 0 ? () => planJump.value = (tab: 'calc', need: total - vp) : null,
            icon: const Icon(Icons.calculate_outlined, size: 16),
            label: const Text('VP to add'),
          ),
        ]),
        // 18.0: filter the plan.
        Builder(builder: (context) {
          final weapons = {for (final id in targets) s.catalog.item(id).weapon}.where((w) => w.isNotEmpty).toList()..sort();
          final eds = {for (final id in targets) s.catalog.item(id).edition}.where((e) => e.isNotEmpty).toList();
          // 18.0.2: the same weapon pictures and edition icons as Collection's filters.
          final guns = [for (final x in s.catalog.weaponList) if (weapons.contains(x.name)) x];
          final edInfo = [for (final ed in kEditions.values) if (eds.contains(ed.name)) ed];
          Future<void> sheet() => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (c) => StatefulBuilder(builder: (c, set) {
                  void both(VoidCallback f) {
                    setState(f);
                    set(() {});
                  }

                  final groups = <String, List<Weapon>>{};
                  for (final x in guns) {
                    groups.putIfAbsent(x.category, () => []).add(x);
                  }
                  return SafeArea(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.8),
                      child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
                        Row(children: [
                          Expanded(child: Text('Filter the plan', style: VText.d(22, weight: FontWeight.w900))),
                          TextButton(onPressed: () => both(() {
                                wf = {};
                                ef = {};
                              }), child: const Text('Reset')),
                          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
                        ]),
                        if (guns.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          const Eyebrow('weapon'),
                          for (final g in groups.entries) ...[
                            Padding(padding: const EdgeInsets.only(top: 8, bottom: 4), child: Text(kCategoryNames[g.key] ?? g.key, style: VText.b(11, color: VColors.muted))),
                            Wrap(spacing: 6, runSpacing: 6, children: [
                              for (final x in g.value) WeaponPick(weapon: x, selected: wf.contains(x.name), onTap: () => both(() => wf.contains(x.name) ? wf.remove(x.name) : wf.add(x.name))),
                            ]),
                          ],
                        ],
                        if (edInfo.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          const Eyebrow('tier'),
                          const SizedBox(height: 6),
                          Wrap(spacing: 6, runSpacing: 6, children: [
                            for (final ed in edInfo)
                              PremiumChip(
                                avatar: webImage(ed.icon, width: 16, height: 16, errorBuilder: (_, __, ___) => Icon(Icons.diamond, size: 14, color: Color(ed.color))),
                                label: Text(ed.name),
                                selected: ef.contains(ed.name),
                                selectedColor: Color(ed.color).withValues(alpha: 0.25),
                                onSelected: (v) => both(() => v ? ef.add(ed.name) : ef.remove(ed.name)),
                              ),
                          ]),
                        ],
                      ]),
                    ),
                  );
                }),
              );
          final n = wf.length + ef.length;
          return Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, side: BorderSide(color: n > 0 ? VColors.red : VColors.line), foregroundColor: n > 0 ? VColors.red : VColors.text),
                  onPressed: guns.isEmpty && edInfo.isEmpty ? null : sheet,
                  icon: const Icon(Icons.tune, size: 16),
                  label: Text(n == 0 ? 'Filters' : 'Filters · $n'),
                ),
                for (final x in guns.where((g) => wf.contains(g.name)))
                  Padding(padding: const EdgeInsets.only(left: 6), child: InputChip(
                    visualDensity: VisualDensity.compact,
                    avatar: x.icon.isEmpty ? null : webImage(x.icon, width: 28, height: 14, fit: BoxFit.contain),
                    label: Text(x.name),
                    onDeleted: () => setState(() => wf.remove(x.name)),
                  )),
                for (final ed in edInfo.where((e) => ef.contains(e.name)))
                  Padding(padding: const EdgeInsets.only(left: 6), child: InputChip(
                    visualDensity: VisualDensity.compact,
                    avatar: webImage(ed.icon, width: 16, height: 16, errorBuilder: (_, __, ___) => Icon(Icons.diamond, size: 14, color: Color(ed.color))),
                    label: Text(ed.name),
                    onDeleted: () => setState(() => ef.remove(ed.name)),
                  )),
              ]),
            ),
          );
        }),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Add the rest of my Wishlist after Priority'),
          subtitle: Text('${d.wishlist.where((i) => !i.contains(':') && !d.priority.contains(i) && !d.owns(i)).length} wished skins aren\'t in Priority', style: VText.m(10)),
          value: withWishlist,
          onChanged: (v) => setState(() => withWishlist = v),
        ),
        const SizedBox(height: 6),
        if (rows.isEmpty) EmptyPlate(withWishlist ? 'Add skins to your Wishlist or Priority in Collection.' : 'Your Priority list is empty. Add skins to it in Collection.') else ...rows,
        if (targets.length > 30)
          Center(child: TextButton(onPressed: () => setState(() => all = !all), child: Text(all ? 'Show the top 30' : 'Show all ${targets.length}'))),
      ]);
    });
  }
}

/// A small button of the Priority plan's edit mode.
Widget _editButton(String tip, IconData icon, VoidCallback? f) => IconButton(tooltip: tip, visualDensity: VisualDensity.compact, onPressed: f, icon: Icon(icon, size: 20));

/// One ranked skin: full rank, full name, full edition and price, covered tick. Tap opens the skin.
class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.rank, required this.item, required this.price, required this.ok, required this.running, this.weaponRank});
  final int rank;
  final int? weaponRank;
  final Item item;
  final num? price;
  final bool ok;
  final num running;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: RankRow(
          rank: rank,
          item: item,
          price: price == null ? 'PRICE UNKNOWN' : '${fmt(price!)} VP',
          accent: ok ? VColors.green : null,
          extra: [if (weaponRank != null) '#$weaponRank ${item.weapon.toUpperCase()}', if (ok) 'covered'].join(' · '),
          onTap: () => openSkin(context, item.id),
          trailing: [
            const SizedBox(width: 6),
            Icon(ok ? Icons.check_circle : Icons.radio_button_unchecked, size: 18, color: ok ? VColors.green : VColors.line),
          ],
        ),
      );
}

// ---------------------------------------------------------------- VP / RP calculator

/// A VP pack: what you pay and the VP you get.
class VpPack {
  const VpPack(this.vp, this.price);
  final int vp;
  final num price;
  Map<String, dynamic> toJson() => {'vp': vp, 'price': price};
}

/// Region templates. Prices change: edit them to match your store.
const Map<String, (String, List<VpPack>)> vpTemplates = {
  'NA': ('USD', [VpPack(475, 4.99), VpPack(1000, 9.99), VpPack(2050, 19.99), VpPack(3650, 34.99), VpPack(5350, 49.99), VpPack(11000, 99.99)]),
  'EU': ('EUR', [VpPack(475, 4.99), VpPack(1000, 9.99), VpPack(2050, 19.99), VpPack(3650, 34.99), VpPack(5350, 49.99), VpPack(11000, 99.99)]),
};

/// VP to Radianite exchanges in the game's store (editable).
const List<(int, int)> rpDefaults = [(40, 160), (95, 380), (150, 600), (220, 880)];

/// The calculator's saved settings (in your VALOWISH account preferences).
class CalcSettings {
  CalcSettings(this.currency, this.packs, this.rp, this.template);
  String currency;
  List<VpPack> packs;
  List<(int, int)> rp;
  String template;

  static CalcSettings of(AppData d) {
    final m = asMap(asMap(d.db['preferences'])['vpCalc']);
    final t = '${m['template'] ?? 'NA'}';
    final base = vpTemplates[t] ?? vpTemplates['NA']!;
    final packs = [
      for (final p in asList(m['packs']))
        if (p is Map && p['vp'] is num && p['price'] is num) VpPack((p['vp'] as num).toInt(), p['price'] as num),
    ];
    final rp = [
      for (final p in asList(m['rp']))
        if (p is Map && p['rp'] is num && p['vp'] is num) ((p['rp'] as num).toInt(), (p['vp'] as num).toInt()),
    ];
    return CalcSettings('${m['currency'] ?? base.$1}', packs.isEmpty ? base.$2 : packs, rp.isEmpty ? rpDefaults : rp, t);
  }

  void save(AppData d) {
    final prefs = asMap(d.db['preferences']);
    prefs['vpCalc'] = {
      ...asMap(prefs['vpCalc']),
      'template': template,
      'currency': currency,
      'packs': [for (final p in packs) p.toJson()],
      'rp': [for (final r in rp) {'rp': r.$1, 'vp': r.$2}],
    };
    d.db['preferences'] = prefs;
    d.save();
  }
}

/// Saved calculations (newest first, up to 30) and your own price templates,
/// both kept in preferences.vpCalc so they sync with the website.
List<Map<String, dynamic>> calcHistory(AppData d) => [for (final h in asList(asMap(asMap(d.db['preferences'])['vpCalc'])['history'])) if (h is Map) Map<String, dynamic>.from(h)];
List<Map<String, dynamic>> calcMyTemplates(AppData d) => [for (final h in asList(asMap(asMap(d.db['preferences'])['vpCalc'])['myTemplates'])) if (h is Map) Map<String, dynamic>.from(h)];
void _putCalc(AppData d, String key, Object value) {
  final prefs = asMap(d.db['preferences']);
  prefs['vpCalc'] = {...asMap(prefs['vpCalc']), key: value};
  d.db['preferences'] = prefs;
  d.save();
}

/// The text a result is shared or copied as.
String planText(PackPlan p, CalcSettings cfg, List<VpPack> packs, int need) {
  final lines = <String>['VALOWISH VP calculator', 'Need ${fmt(need)} VP → pay ${_money(p.price, cfg.currency)} for ${fmt(p.vp)} VP'];
  for (final e in (p.counts.entries.toList()..sort((a, b) => cfg.packs[b.key].vp.compareTo(cfg.packs[a.key].vp)))) {
    lines.add('${e.value} × ${fmt(cfg.packs[e.key].vp)} VP · ${_money(packs[e.key].price * e.value, cfg.currency)}');
  }
  lines.add('${fmt(math.max(0, p.vp - need))} VP left over');
  return lines.join('\n');
}

/// One way to buy: how many of each pack.
class PackPlan {
  PackPlan(this.counts, this.vp, this.price);
  final Map<int, int> counts; // pack index → count
  final int vp;
  final num price;
}

/// Cheapest mix of packs that gives at least [need] VP. Exact search over VP
/// in steps of the packs' common divisor.
List<PackPlan> packPlans(List<VpPack> packs, int need) {
  if (packs.isEmpty || need <= 0) return const [];
  int gcd(int a, int b) => b == 0 ? a : gcd(b, a % b);
  final g = packs.map((p) => p.vp).reduce(gcd);
  final maxVp = packs.map((p) => p.vp).reduce(math.max);
  final limit = ((need + maxVp) / g).ceil();
  final cost = List<double>.filled(limit + 1, double.infinity);
  final from = List<int>.filled(limit + 1, -1);
  cost[0] = 0;
  for (var v = 1; v <= limit; v++) {
    for (var i = 0; i < packs.length; i++) {
      final u = packs[i].vp ~/ g;
      if (u <= v && cost[v - u] + packs[i].price < cost[v] - 1e-9) {
        cost[v] = cost[v - u] + packs[i].price.toDouble();
        from[v] = i;
      }
    }
  }
  PackPlan build(int v) {
    final counts = <int, int>{};
    var x = v;
    while (x > 0 && from[x] >= 0) {
      counts[from[x]] = (counts[from[x]] ?? 0) + 1;
      x -= packs[from[x]].vp ~/ g;
    }
    return PackPlan(counts, v * g, cost[v]);
  }
  final start = (need / g).ceil();
  // Minimum payment.
  var best = -1;
  for (var v = start; v <= limit; v++) {
    if (cost[v].isFinite && (best < 0 || cost[v] < cost[best] - 1e-9)) best = v;
  }
  if (best < 0) return const [];
  final minPay = build(best);
  // Best value: lowest price per VP among mixes up to 40% dearer.
  var value = best;
  for (var v = start; v <= limit; v++) {
    if (cost[v].isFinite && cost[v] <= cost[best] * 1.4 && cost[v] / v < cost[value] / value - 1e-12) value = v;
  }
  // Lowest unit price: only the pack with the lowest price per VP.
  var unit = 0;
  for (var i = 1; i < packs.length; i++) {
    if (packs[i].price / packs[i].vp < packs[unit].price / packs[unit].vp) unit = i;
  }
  final n = (need / packs[unit].vp).ceil();
  return [minPay, build(value), PackPlan({unit: n}, n * packs[unit].vp, n * packs[unit].price)];
}

/// Most VP a budget buys.
PackPlan? bestForBudget(List<VpPack> packs, num budget) {
  if (packs.isEmpty || budget <= 0) return null;
  final cheapest = packs.map((p) => p.price / p.vp).reduce(math.min);
  final top = (budget / cheapest).floor();
  // Walk down from the most VP the cheapest rate allows until a mix fits.
  for (var need = top; need > 0; need -= math.max(1, top ~/ 80)) {
    final p = packPlans(packs, need);
    if (p.isNotEmpty && p.first.price <= budget + 1e-9) return p.first;
  }
  return null;
}

class VpCalculator extends StatefulWidget {
  const VpCalculator({super.key, this.initialNeed, this.initialMode = 'need', this.initialRp});
  final num? initialNeed;
  /// need · budget · rp
  final String initialMode;
  final num? initialRp;
  @override
  State<VpCalculator> createState() => _VpCalculatorState();
}

class _VpCalculatorState extends State<VpCalculator> {
  late String mode = widget.initialMode; // need · budget · rp
  late final TextEditingController amount = TextEditingController(text: widget.initialNeed == null ? '' : '${widget.initialNeed!.ceil()}');
  late final TextEditingController rpNeed = TextEditingController(text: widget.initialRp == null ? '' : '${widget.initialRp!.ceil()}');
  num discount = 0;
  int result = 0;
  bool useRpZero = false, useVpZero = false;
  String itemQuery = '';

  num _parse(String v) {
    // Advanced input: "1775+2175*2-500".
    final clean = v.replaceAll(',', '').replaceAll(' ', '');
    if (clean.isEmpty) return 0;
    try {
      num total = 0;
      for (final m in RegExp(r'([+-]?)([0-9.]+(?:\*[0-9.]+)*)').allMatches(clean)) {
        num term = 1;
        for (final f in m.group(2)!.split('*')) {
          term *= num.parse(f);
        }
        total += m.group(1) == '-' ? -term : term;
      }
      return total;
    } catch (_) {
      return num.tryParse(clean) ?? 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final cfg = CalcSettings.of(d);
      final cur = cfg.currency;
      final packs = [for (final p in cfg.packs) VpPack(p.vp, p.price * (1 - discount / 100))];
      final balance = _balance(s);
      final w = d.isRiotProfile ? s.riot.walletFor(d.profileId) : null;
      Widget planCard(PackPlan p, int need) {
        final left = p.vp - need;
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: planText(p, cfg, packs, need)));
                  showAppToast('Result copied: paste it anywhere to share');
                },
                icon: const Icon(Icons.ios_share, size: 16),
                label: const Text('Share'),
              ),
              TextButton.icon(
                onPressed: () {
                  final h = calcHistory(d)..insert(0, {
                    'at': DateTime.now().toUtc().toIso8601String(),
                    'mode': mode,
                    'input': amount.text.trim(),
                    'discount': discount,
                    'need': need,
                    'vp': p.vp,
                    'price': p.price,
                    'currency': cur,
                  });
                  _putCalc(d, 'history', h.take(30).toList());
                  showAppToast('Saved to history');
                },
                icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                label: const Text('Save'),
              ),
            ]),
            Row(children: [
              Expanded(child: Text(_money(p.price, cur), style: VText.d(30, color: VColors.gold, weight: FontWeight.w900))),
              CurrencyAmount(Currency.vp, p.vp, size: 18),
            ]),
            Muted('${fmt(left < 0 ? 0 : left)} VP left over · ${(p.price / p.vp * 1000).toStringAsFixed(2)} $cur per 1,000 VP', size: 11),
            const Divider(),
            for (final e in (p.counts.entries.toList()..sort((a, b) => cfg.packs[b.key].vp.compareTo(cfg.packs[a.key].vp))))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Text('${e.value} ×', style: VText.d(16, weight: FontWeight.w800)),
                  const SizedBox(width: 8),
                  CurrencyAmount(Currency.vp, cfg.packs[e.key].vp, size: 14),
                  const Spacer(),
                  Text(_money(packs[e.key].price * e.value, cur), style: VText.m(12, color: VColors.text)),
                ]),
              ),
          ]),
        );
      }

      final children = <Widget>[];
      if (mode == 'history') {
        final hist = calcHistory(d);
        children.addAll([
          Row(children: [
            Expanded(child: Eyebrow('Saved calculations · ${hist.length}')),
            if (hist.isNotEmpty) TextButton(onPressed: () => _putCalc(d, 'history', const []), child: const Text('Clear all')),
          ]),
          if (hist.isEmpty) const EmptyPlate('Nothing saved yet. Tap Save on a result to keep it here (up to 30).'),
          for (final (i, h) in hist.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Panel(
                padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(h['mode'] == 'budget' ? Icons.account_balance_wallet_outlined : Icons.calculate_outlined, color: VColors.red),
                  title: Text(h['mode'] == 'budget' ? 'Budget ${h['input']} ${h['currency'] ?? ''}' : 'Need ${fmt(h['need'] as num? ?? 0)} VP', style: VText.d(16, weight: FontWeight.w800)),
                  subtitle: Text(
                      'Pay ${_money(h['price'] as num? ?? 0, '${h['currency'] ?? ''}')} for ${fmt(h['vp'] as num? ?? 0)} VP · ${'${h['at'] ?? ''}'.split('T').first}${(h['discount'] as num? ?? 0) > 0 ? ' · ${h['discount']}% off' : ''}',
                      style: VText.m(10)),
                  onTap: () => setState(() {
                    mode = h['mode'] == 'budget' ? 'budget' : 'need';
                    amount.text = '${h['input'] ?? h['need'] ?? ''}';
                    discount = h['discount'] as num? ?? 0;
                  }),
                  trailing: IconButton(tooltip: 'Remove', icon: const Icon(Icons.close, size: 18), onPressed: () => _putCalc(d, 'history', calcHistory(d)..removeAt(i))),
                ),
              ),
            ),
        ]);
      } else if (mode == 'rp') {
        final needRp = _parse(rpNeed.text).round();
        final haveRp = useRpZero ? 0 : (w?.radianite ?? 0);
        final haveVp = useVpZero ? 0 : balance;
        final missingRp = math.max(0, needRp - haveRp);
        final ex = [for (final r in cfg.rp) VpPack(r.$1, r.$2)];
        final plans = packPlans(ex, missingRp);
        final vpCost = plans.isEmpty ? 0 : plans.first.price.round();
        final vpMissing = math.max(0, vpCost - haveVp);
        children.addAll([
          TextField(controller: rpNeed, keyboardType: TextInputType.text, decoration: const InputDecoration(labelText: 'RP needed', hintText: 'e.g. 120 or 40*3'), onChanged: (_) => setState(() {})),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Use my RP (${fmt(w?.radianite ?? 0)})'), value: !useRpZero, onChanged: (v) => setState(() => useRpZero = !v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Use my VP (${fmt(balance)})'), value: !useVpZero, onChanged: (v) => setState(() => useVpZero = !v)),
          if (missingRp > 0 && plans.isNotEmpty) ...[
            Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${fmt(missingRp)} RP missing', style: VText.d(20, weight: FontWeight.w900)),
              Muted('Cheapest exchange: ${fmt(vpCost)} VP for ${fmt(plans.first.vp)} RP', size: 12),
              for (final e in plans.first.counts.entries) Text('${e.value} × ${cfg.rp[e.key].$1} RP for ${fmt(cfg.rp[e.key].$2)} VP', style: VText.m(12, color: VColors.text)),
              const SizedBox(height: 6),
              Text(vpMissing > 0 ? 'You need ${fmt(vpMissing)} more VP for that.' : 'Your VP covers it.', style: VText.b(13, color: vpMissing > 0 ? VColors.red : VColors.green)),
            ])),
            if (vpMissing > 0) ...[
              const SizedBox(height: 8),
              FilledButton(onPressed: () => setState(() { mode = 'need'; amount.text = '$vpMissing'; }), child: const Text('Calculate that VP')),
            ],
          ] else if (needRp > 0)
            const Muted('You already have enough Radianite.'),
        ]);
      } else {
        final value = _parse(amount.text);
        children.addAll([
          TextField(
            controller: amount,
            keyboardType: TextInputType.text,
            decoration: InputDecoration(
              labelText: mode == 'need' ? 'VP needed' : 'My budget ($cur)',
              hintText: mode == 'need' ? 'e.g. 1775+2175 or 1775*2' : 'e.g. 50',
              suffixIcon: IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(() => amount.clear())),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (mode == 'budget')
              for (final add in const [10, 50, 100]) ActionChip(label: Text('+$add $cur'), onPressed: () => setState(() => amount.text = '${value + add}')),
            if (mode == 'need') ...[
              ActionChip(avatar: const Icon(Icons.account_balance_wallet_outlined, size: 16), label: Text('Minus my ${fmt(balance)} VP'),
                  onPressed: () => setState(() => amount.text = '${math.max(0, value - balance).round()}')),
              if (s.riot.store != null && riotLive(s))
                ActionChip(avatar: const Icon(Icons.storefront, size: 16), label: const Text('Today\'s store'), onPressed: () {
                  final ids = d.storeSlots.where((x) => x.isNotEmpty);
                  setState(() => amount.text = '${ids.fold<num>(0, (a, id) => a + (priceOf(d, s.catalog.item(id)) ?? 0)).round()}');
                }),
            ],
          ]),
          const SizedBox(height: 8),
          Row(children: [
            const Muted('Gift card discount', size: 12),
            const SizedBox(width: 8),
            for (final p in const [0, 5, 8, 10])
              Padding(padding: const EdgeInsets.only(right: 4), child: PremiumChip(label: Text(p == 0 ? 'None' : '$p%'), selected: discount == p, onSelected: (_) => setState(() => discount = p))),
          ]),
          const SizedBox(height: 10),
        ]);
        if (mode == 'need' && value > 0) {
          final plans = packPlans(packs, value.ceil());
          if (plans.isNotEmpty) {
            children.addAll([
              PremiumSwitch<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Min payment')),
                  ButtonSegment(value: 1, label: Text('Best value')),
                  ButtonSegment(value: 2, label: Text('Unit price')),
                ],
                selected: {result},
                onSelectionChanged: (v) => setState(() => result = v.first),
              ),
              const SizedBox(height: 8),
              planCard(plans[result], value.ceil()),
            ]);
          }
        } else if (mode == 'budget' && value > 0) {
          final p = bestForBudget(packs, value);
          children.add(p == null ? const Muted('That budget doesn\'t buy any pack.') : planCard(p, p.vp));
        }
      }
      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
        Row(children: [
          Expanded(
            child: PremiumSwitch<String>(
              segments: const [
                ButtonSegment(value: 'need', label: Text('VP needed')),
                ButtonSegment(value: 'budget', label: Text('Budget')),
                ButtonSegment(value: 'rp', label: Text('RP')),
                ButtonSegment(value: 'history', label: Text('History')),
              ],
              selected: {mode},
              onSelectionChanged: (v) => setState(() => mode = v.first),
            ),
          ),
          IconButton(tooltip: 'Prices and packs', icon: const Icon(Icons.tune), onPressed: () => _editSettings(context, d, cfg)),
        ]),
        const SizedBox(height: 10),
        ...children,
        const SizedBox(height: 18),
        const Eyebrow('What an item costs'),
        TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search a skin or bundle', isDense: true),
          onChanged: (v) => setState(() => itemQuery = v.trim().toLowerCase()),
        ),
        if (itemQuery.length >= 2)
          for (final it in [...s.catalog.kind('skins'), ...s.catalog.kind('bundles')]
              .where((x) => !x.isDefault && x.name.toLowerCase().contains(itemQuery) && (priceOf(d, x) ?? 0) > 0)
              .take(6))
            Builder(builder: (context) {
              final vp = priceOf(d, it)!;
              final best = packPlans(packs, vp.ceil());
              final perVp = packs.map((p) => p.price / p.vp).reduce(math.min);
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 60, child: Art(it, height: 24)),
                title: Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${fmt(vp)} VP · ≈ ${_money(vp * perVp, cur)} at the best rate', style: VText.m(10)),
                trailing: best.isEmpty ? null : Text('pay ${_money(best.first.price, cur)}', style: VText.m(11, color: VColors.gold)),
                onTap: () => setState(() {
                  mode = 'need';
                  amount.text = '${vp.ceil()}';
                }),
              );
            }),
        const SizedBox(height: 18),
        Eyebrow('VP prices · ${cfg.template} · $cur'),
        const SizedBox(height: 4),
        for (final (i, p) in cfg.packs.indexed)
          Builder(builder: (context) {
            final base = cfg.packs.first.price / cfg.packs.first.vp;
            final save = (1 - (p.price / p.vp) / base) * 100;
            return Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Panel(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                cut: 10,
                child: Row(children: [
                  SizedBox(width: 104, child: CurrencyAmount(Currency.vp, p.vp, size: 21)),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_money(packs[i].price, cur), style: VText.d(20, weight: FontWeight.w900, color: VColors.gold)),
                      Text('${(p.price / p.vp * 1000).toStringAsFixed(2)} $cur per 1,000 VP', style: VText.b(12.5, color: VColors.muted)),
                    ]),
                  ),
                  if (save >= 0.5) TagChip('Save ${save.round()}%', color: VColors.green),
                ]),
              ),
            );
          }),
        const Muted('Pack prices change by region and over time. Tap the settings button to match your store.', size: 11),
      ]);
    });
  }

  Future<void> _editSettings(BuildContext context, AppData d, CalcSettings cfg) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(c).bottom),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                Text('Price settings', style: VText.d(22, weight: FontWeight.w900)),
                const SizedBox(height: 8),
                Wrap(spacing: 6, children: [
                  for (final t in vpTemplates.keys)
                    PremiumChip(label: Text('$t · ${vpTemplates[t]!.$1}'), selected: cfg.template == t, onSelected: (_) {
                      set(() {
                        cfg.template = t;
                        cfg.currency = vpTemplates[t]!.$1;
                        cfg.packs = [...vpTemplates[t]!.$2];
                      });
                      cfg.save(d);
                    }),
                  PremiumChip(label: const Text('My own'), selected: cfg.template == 'custom', onSelected: (_) {
                    set(() => cfg.template = 'custom');
                    cfg.save(d);
                  }),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  const Expanded(child: Eyebrow('My templates')),
                  TextButton.icon(
                    onPressed: () async {
                      final name = await askText(c, title: 'Save these prices as', hint: 'e.g. Turkey (Eneba)');
                      if (name == null || name.trim().isEmpty) return;
                      _putCalc(d, 'myTemplates', [
                        ...calcMyTemplates(d).where((t) => t['name'] != name.trim()),
                        {'name': name.trim(), 'currency': cfg.currency, 'packs': [for (final p in cfg.packs) p.toJson()]},
                      ]);
                      set(() {});
                    },
                    icon: const Icon(Icons.save_outlined, size: 16),
                    label: const Text('Save current'),
                  ),
                ]),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final t in calcMyTemplates(d))
                    InputChip(
                      label: Text('${t['name']} · ${t['currency']}'),
                      selected: cfg.template == 'my:${t['name']}',
                      onPressed: () {
                        set(() {
                          cfg.template = 'my:${t['name']}';
                          cfg.currency = '${t['currency'] ?? cfg.currency}';
                          cfg.packs = [
                            for (final p in asList(t['packs']))
                              if (p is Map && p['vp'] is num && p['price'] is num) VpPack((p['vp'] as num).toInt(), p['price'] as num),
                          ];
                          if (cfg.packs.isEmpty) cfg.packs = [...vpTemplates['NA']!.$2];
                        });
                        cfg.save(d);
                      },
                      onDeleted: () {
                        _putCalc(d, 'myTemplates', calcMyTemplates(d).where((x) => x['name'] != t['name']).toList());
                        set(() {});
                      },
                    ),
                  if (calcMyTemplates(d).isEmpty) const Muted('Save your own pack prices (for example a gift card shop) to switch back to them in one tap.', size: 11),
                ]),
                const SizedBox(height: 8),
                TextFormField(
                  initialValue: cfg.currency,
                  decoration: const InputDecoration(labelText: 'Currency code (USD, EUR, TRY, MAD…)'),
                  onChanged: (v) {
                    cfg.currency = v.trim().toUpperCase();
                    cfg.template = 'custom';
                    cfg.save(d);
                  },
                ),
                const SizedBox(height: 12),
                const Eyebrow('VP packs'),
                for (var i = 0; i < cfg.packs.length; i++)
                  Row(children: [
                    Expanded(child: TextFormField(
                      key: ValueKey('vp$i${cfg.template}'),
                      initialValue: '${cfg.packs[i].vp}',
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'VP'),
                      onChanged: (v) {
                        final n = int.tryParse(v);
                        if (n == null || n <= 0) return;
                        cfg.packs[i] = VpPack(n, cfg.packs[i].price);
                        cfg.template = 'custom';
                        cfg.save(d);
                      },
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: TextFormField(
                      key: ValueKey('p$i${cfg.template}'),
                      initialValue: '${cfg.packs[i].price}',
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: 'Price (${cfg.currency})'),
                      onChanged: (v) {
                        final n = num.tryParse(v.replaceAll(',', '.'));
                        if (n == null || n <= 0) return;
                        cfg.packs[i] = VpPack(cfg.packs[i].vp, n);
                        cfg.template = 'custom';
                        cfg.save(d);
                      },
                    )),
                    IconButton(icon: const Icon(Icons.delete_outline), onPressed: cfg.packs.length <= 1 ? null : () {
                      set(() => cfg.packs.removeAt(i));
                      cfg.save(d);
                    }),
                  ]),
                TextButton.icon(onPressed: () {
                  set(() => cfg.packs.add(const VpPack(1000, 9.99)));
                  cfg.save(d);
                }, icon: const Icon(Icons.add), label: const Text('Add a pack')),
                const SizedBox(height: 8),
                const Eyebrow('Radianite exchanges (VP → RP)'),
                for (var i = 0; i < cfg.rp.length; i++)
                  Row(children: [
                    Expanded(child: TextFormField(
                      initialValue: '${cfg.rp[i].$1}',
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'RP'),
                      onChanged: (v) {
                        final n = int.tryParse(v);
                        if (n == null || n <= 0) return;
                        cfg.rp[i] = (n, cfg.rp[i].$2);
                        cfg.save(d);
                      },
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: TextFormField(
                      initialValue: '${cfg.rp[i].$2}',
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'VP'),
                      onChanged: (v) {
                        final n = int.tryParse(v);
                        if (n == null || n <= 0) return;
                        cfg.rp[i] = (cfg.rp[i].$1, n);
                        cfg.save(d);
                      },
                    )),
                  ]),
                const SizedBox(height: 10),
                OutlinedButton(onPressed: () {
                  final prefs = asMap(d.db['preferences']);
                  final old = asMap(prefs['vpCalc']);
                  prefs['vpCalc'] = {if (old['history'] != null) 'history': old['history'], if (old['myTemplates'] != null) 'myTemplates': old['myTemplates']};
                  d.db['preferences'] = prefs;
                  d.save();
                  Navigator.pop(c);
                }, child: const Text('Reset to defaults')),
              ]),
            ),
          ),
        );
      }),
    );
    if (mounted) setState(() {});
  }
}

// ---------------------------------------------------------------- Monthly planner + budget

String _monthKey(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}';
const _monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

class _MonthlyTab extends StatefulWidget {
  const _MonthlyTab();
  @override
  State<_MonthlyTab> createState() => _MonthlyTabState();
}

class _MonthlyTabState extends State<_MonthlyTab> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  Set<String>? picked; // unsaved selection
  String query = '';
  bool selectedOnly = false;
  String cur = 'VP'; // shown currency
  String view = 'plan'; // plan · history
  String histFilter = 'all'; // all · planned · confirmed
  Map<String, num>? rates;
  final Set<String> compare = {};

  @override
  void initState() {
    super.initState();
    Rates.get().then((r) {
      if (mounted) setState(() => rates = r);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final utc = asMap(d.db['preferences'])['monthTz'] == 'utc';
      String keyOf(DateTime t) => _monthKey(utc ? t.toUtc() : t.toLocal());
      final key = _monthKey(month);
      final plans = d.records('monthPlans');
      final plan = plans.where((p) => p['month'] == key).firstOrNull ?? {'month': key, 'items': <String>[]};
      final saved = {for (final x in asList(plan['items'])) '$x'};
      final sel = picked ?? saved;
      final prefsM = asMap(d.db['preferences']);
      // A month's budget: its own when you set one, otherwise the default for every month.
      final defaultBudget = (prefsM['monthDefaultBudget'] as num?) ?? 0;
      bool ownBudget(Map p) => p['budgetOwn'] == true || ((p['budget'] as num?) ?? 0) > 0;
      num budgetOf(Map p) => ownBudget(p) ? ((p['budget'] as num?) ?? 0) : defaultBudget;
      // Battle pass bought that month (VP), simulated like a purchase.
      num bpOf(Map p) => (p['bp'] as num?) ?? 0;
      final bpDefault = (prefsM['bpPrice'] as num?) ?? 1000;
      // Simulation options: carry last month's unspent budget, and count skins
      // planned in earlier months as covered (bought then).
      final carryVp = prefsM['monthCarryVp'] == true;
      final carryCovered = prefsM['monthCarryCovered'] == true;
      final prevKey = _monthKey(DateTime(month.year, month.month - 1));
      final prevPlan = plans.where((p) => p['month'] == prevKey).firstOrNull;
      // VP purchases per month, and when each item was bought.
      final spentIn = <String, num>{};
      final boughtIn = <String, String>{};
      for (final p in d.purchases) {
        final at = DateTime.tryParse('${p['date'] ?? ''}');
        if (at == null) continue;
        final m = keyOf(at);
        if ('${p['currency'] ?? 'VP'}' == 'VP') spentIn[m] = (spentIn[m] ?? 0) + ((p['price'] as num?) ?? 0);
        final id = '${p['itemId'] ?? ''}';
        if (id.isNotEmpty && (boughtIn[id] == null || m.compareTo(boughtIn[id]!) < 0)) boughtIn[id] = m;
      }
      // Skins planned in an earlier month: covered there.
      final coveredIn = <String, String>{};
      if (carryCovered) {
        for (final p in plans) {
          final m = '${p['month']}';
          if (m.compareTo(key) >= 0) continue;
          for (final x in asList(p['items'])) {
            final id = '$x';
            if (coveredIn[id] == null || m.compareTo(coveredIn[id]!) < 0) coveredIn[id] = m;
          }
        }
      }
      // Month by month from the first plan: what's left after the selected
      // skins are simulated as bought (at their price, even if you bought them
      // later) plus what you really spent, carries into the next month.
      num carried = 0;
      if (carryVp && (prevPlan != null || plans.any((p) => '${p['month']}'.compareTo(prevKey) < 0))) {
        final planned0 = [for (final p in plans) '${p['month']}'].where((m) => m.compareTo(key) < 0).toList()..sort();
        // Every month from the first plan up to last month, with or without a plan.
        final months = <String>[];
        if (planned0.isNotEmpty) {
          final f = planned0.first.split('-').map(int.parse).toList();
          for (var t = DateTime(f[0], f[1]); _monthKey(t).compareTo(key) < 0; t = DateTime(t.year, t.month + 1)) {
            months.add(_monthKey(t));
          }
        }
        final simBought = <String>{};
        num carry = 0;
        String? last;
        for (final m in months) {
          final p = plans.where((x) => x['month'] == m).firstOrNull ?? const <String, dynamic>{};
          num sim = bpOf(p);
          for (final x in asList(p['items'])) {
            final id = '$x';
            if (simBought.contains(id)) continue;
            // Bought for real before this month, or bought this month (already in the spend).
            final b = boughtIn[id];
            if (b != null && b.compareTo(m) <= 0) {
              simBought.add(id);
              continue;
            }
            if (b == null && d.owns(id)) continue; // owned from the start
            sim += priceOf(d, s.catalog.item(id)) ?? 0;
            simBought.add(id);
          }
          carry = math.max(0, budgetOf(p) + carry - sim - (spentIn[m] ?? 0));
          last = m;
        }
        carried = last == prevKey ? carry : 0;
      }
      final budget = budgetOf(plan) + carried;
      num planned = bpOf(plan);
      for (final id in sel) {
        if (!d.owns(id) && !coveredIn.containsKey(id)) planned += priceOf(d, s.catalog.item(id)) ?? 0;
      }
      // Confirmed spending: purchases recorded or detected this month.
      num confirmed = 0;
      final confirmedList = <Map<String, dynamic>>[];
      final seen = <String>{};
      final detected = d.isRiotProfile ? s.riot.detectedFor(d.profileId) : const <Map<String, dynamic>>[];
      for (final p in [...d.purchases, ...detected]) {
        final at = DateTime.tryParse('${p['date'] ?? ''}');
        if (at == null || keyOf(at) != key) continue;
        if (!seen.add('${p['itemId']}')) continue;
        if ('${p['currency'] ?? 'VP'}' != 'VP' && p['currency'] != null) continue;
        confirmed += (p['price'] as num?) ?? 0;
        confirmedList.add(p);
      }
      final cfg = CalcSettings.of(d);
      final perVp = cfg.packs.map((p) => p.price / p.vp).reduce(math.min);
      final alertOn = asMap(d.db['preferences'])['monthAlert'] == true;
      String money(num vp) {
        if (cur == 'VP') return vpText(vp);
        final inCfg = vp * perVp;
        if (cur == cfg.currency) return '≈ ${_money(inCfg, cur)}';
        final x = rates == null ? null : Rates.convert(rates!, inCfg, cfg.currency, cur);
        return x == null ? '…' : '≈ ${_money(x, cur)}';
      }
      final balance = _balance(s);
      final extra = math.max(0, planned - balance);
      final remaining = budget - planned - confirmed;
      final used = budget <= 0 ? 0.0 : ((planned + confirmed) / budget).clamp(0, 1).toDouble();
      // Like the Priority plan: your Priority list only, unless you add the
      // wishlist yourself (so random wished skins don't pile up at the end).
      final withWish = prefsM['monthWithWishlist'] == true;
      final candidates = [...d.priority, if (withWish) ...d.wishlist.where((x) => !d.priority.contains(x)), ...sel.where((x) => !d.priority.contains(x) && !(withWish && d.wishlist.contains(x)))]
          .where((id) => !id.contains(':') && !d.owns(id) && !coveredIn.containsKey(id))
          .where((id) => !selectedOnly || sel.contains(id))
          .where((id) => query.isEmpty || s.catalog.item(id).name.toLowerCase().contains(query.toLowerCase()))
          .toList();
      final lastDay = DateTime(month.year, month.month + 1, 0).day;
      void save() {
        final next = [for (final p in plans) if (p['month'] != key) p, {...plan, 'items': sel.toList()}];
        d.setRecords('monthPlans', next, 'Monthly plan saved');
        setState(() => picked = null);
        if (alertOn && budget > 0 && remaining < 0) showAppToast('This plan is ${fmt(-remaining)} VP over your monthly budget');
      }

      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
        Row(children: [
          IconButton(icon: const Icon(Icons.chevron_left), onPressed: () { if (picked != null) save(); setState(() { month = DateTime(month.year, month.month - 1); picked = null; }); }),
          Expanded(child: Text('${_monthNames[month.month - 1]} 1 – ${_monthNames[month.month - 1]} $lastDay ${month.year}', textAlign: TextAlign.center, style: VText.d(20, weight: FontWeight.w900))),
          IconButton(icon: const Icon(Icons.chevron_right), onPressed: () { if (picked != null) save(); setState(() { month = DateTime(month.year, month.month + 1); picked = null; }); }),
          IconButton(
            tooltip: 'Budget settings',
            icon: Icon(alertOn ? Icons.notifications_active_outlined : Icons.notifications_none),
            onPressed: () {
              final prefs = asMap(d.db['preferences']);
              prefs['monthAlert'] = !alertOn;
              d.db['preferences'] = prefs;
              d.save();
              showAppToast(!alertOn ? 'Over-budget alert on' : 'Over-budget alert off');
            },
          ),
        ]),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final c in {'VP', cfg.currency, 'USD', 'EUR', ...[for (final x in asList(asMap(d.db['preferences'])['monthCurrencies'])) '$x']})
              Padding(padding: const EdgeInsets.only(right: 6), child: PremiumChip(label: Text(c), selected: cur == c, onSelected: (_) => setState(() => cur = c))),
            ActionChip(
              avatar: const Icon(Icons.add, size: 16),
              label: const Text('Currency'),
              onPressed: () async {
                final v = await askText(context, title: 'Add a currency', hint: 'KRW, JPY, TRY, BRL, MAD…');
                final code = (v ?? '').trim().toUpperCase();
                if (code.length != 3) return;
                if (rates != null && rates![code] == null) {
                  showAppToast('$code isn\'t in the exchange rates');
                  return;
                }
                final prefs = asMap(d.db['preferences']);
                prefs['monthCurrencies'] = {...asList(prefs['monthCurrencies']).map((x) => '$x'), code}.toList();
                d.db['preferences'] = prefs;
                d.save();
                setState(() => cur = code);
              },
            ),
            const SizedBox(width: 6),
            PremiumChip(
              label: Text(utc ? 'Month in UTC' : 'Month in local time'),
              selected: utc,
              onSelected: (_) {
                final prefs = asMap(d.db['preferences']);
                prefs['monthTz'] = utc ? 'local' : 'utc';
                d.db['preferences'] = prefs;
                d.save();
              },
            ),
          ]),
        ),
        const SizedBox(height: 6),
        if (alertOn && budget > 0 && remaining < 0) ...[
          Panel(accent: VColors.red, child: Row(children: [
            const Icon(Icons.warning_amber_rounded, color: VColors.red),
            const SizedBox(width: 8),
            Expanded(child: Text('Over budget by ${money(-remaining)} this month.', style: VText.b(13, weight: FontWeight.w700))),
          ])),
          const SizedBox(height: 8),
        ],
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: StatTile(money(extra), 'ADDITIONAL VP NEEDED')),
              const SizedBox(width: 8),
              Expanded(child: StatTile(money(planned), 'PLANNED')),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: StatTile(money(confirmed), 'CONFIRMED SPENDING')),
              const SizedBox(width: 8),
              Expanded(child: StatTile(budget <= 0 ? 'NO BUDGET' : money(remaining), remaining < 0 && budget > 0 ? 'OVER BUDGET' : 'BUDGET LEFT')),
            ]),
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: used, minHeight: 8, color: remaining < 0 ? VColors.red : VColors.green, backgroundColor: VColors.line)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: Muted('VP balance ${fmt(balance)} · Budget ${budget <= 0 ? 'not set' : '${fmt(budget)} VP'}${carried > 0 ? ' (incl. ${fmt(carried)} VP left from ${_monthNames[(month.month + 10) % 12]})' : ''} (covers planned + confirmed)', size: 11)),
              TextButton(
                onPressed: () => _budgetDialog(context, d, plans, plan, saved, ownBudget(plan), (plan['budget'] as num?) ?? 0, defaultBudget),
                child: const Text('Set budget'),
              ),
            ]),
            Text(ownBudget(plan) ? 'This month has its own budget' : defaultBudget > 0 ? 'Using the default budget (${fmt(defaultBudget)} VP)' : 'No default budget set',
                style: VText.m(9, color: ownBudget(plan) ? VColors.gold : VColors.muted)),
            const SizedBox(height: 8),
            // Battle pass: counts as bought this month; next month it can be planned again.
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
              decoration: ShapeDecoration(
                color: bpOf(plan) > 0 ? VColors.gold.withValues(alpha: 0.10) : VColors.panel2,
                shape: cutShape(cut: 8, side: BorderSide(color: bpOf(plan) > 0 ? VColors.gold : VColors.line)),
              ),
              child: Row(children: [
                Icon(Icons.military_tech_outlined, color: bpOf(plan) > 0 ? VColors.gold : VColors.muted),
                const SizedBox(width: 8),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Battle pass', style: VText.d(15, weight: FontWeight.w900)),
                  Text(bpOf(plan) > 0 ? 'Bought this month · ${money(bpOf(plan))}' : 'Tap to count it as bought this month (${fmt(bpDefault)} VP)', style: VText.m(9)),
                ])),
                IconButton(
                  tooltip: 'Battle pass price',
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: () async {
                    final v = await askText(context, title: 'Battle pass price (VP)', initial: '${(bpOf(plan) > 0 ? bpOf(plan) : bpDefault).round()}', number: true);
                    final n = num.tryParse((v ?? '').replaceAll(',', ''));
                    if (n == null || n <= 0) return;
                    d.db['preferences'] = {...asMap(d.db['preferences']), 'bpPrice': n};
                    if (bpOf(plan) > 0) {
                      d.setRecords('monthPlans', [for (final p in plans) if (p['month'] != key) p, {...plan, 'items': saved.toList(), 'bp': n}], 'Battle pass price set');
                    } else {
                      d.save();
                    }
                  },
                ),
                Switch(
                  value: bpOf(plan) > 0,
                  onChanged: (v) {
                    final next = {...plan, 'items': saved.toList()};
                    if (v) {
                      next['bp'] = bpDefault;
                    } else {
                      next.remove('bp');
                    }
                    d.setRecords('monthPlans', [for (final p in plans) if (p['month'] != key) p, next], v ? 'Battle pass planned' : 'Battle pass removed');
                  },
                ),
              ]),
            ),
            if (extra > 0)
              Align(alignment: Alignment.centerLeft, child: FilledButton.tonalIcon(
                onPressed: () => planJump.value = (tab: 'calc', need: extra),
                icon: const Icon(Icons.calculate_outlined, size: 18),
                label: const Text('Calculate VP to add'),
              )),
          ]),
        ),
        const SizedBox(height: 8),
        Panel(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Column(children: [
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Carry last month\'s remaining VP'),
              subtitle: Text(carryVp
                  ? (carried > 0 ? '+${fmt(carried)} VP from ${_monthNames[(month.month + 10) % 12]} added to this month\'s budget' : 'Nothing left over from ${_monthNames[(month.month + 10) % 12]}')
                  : 'Unspent budget from the month before adds to this one', style: VText.m(10)),
              value: carryVp,
              onChanged: (v) {
                d.db['preferences'] = {...asMap(d.db['preferences']), 'monthCarryVp': v};
                d.save();
              },
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Count skins planned earlier as covered'),
              subtitle: Text(carryCovered
                  ? '${coveredIn.length} skin${coveredIn.length == 1 ? '' : 's'} covered by earlier months (simulated as bought then)'
                  : 'A skin you planned last month counts as bought then, so it leaves this month\'s list', style: VText.m(10)),
              value: carryCovered,
              onChanged: (v) {
                d.db['preferences'] = {...asMap(d.db['preferences']), 'monthCarryCovered': v};
                d.save();
              },
            ),
          ]),
        ),
        const SizedBox(height: 12),
        PremiumSwitch<String>(
          segments: const [ButtonSegment(value: 'plan', label: Text('Skins')), ButtonSegment(value: 'wishlist', label: Text('Wishlist')), ButtonSegment(value: 'history', label: Text('History'))],
          selected: {view},
          onSelectionChanged: (v) => setState(() => view = v.first),
        ),
        const SizedBox(height: 8),
        if (view == 'wishlist') ...[
          Row(children: [
            Expanded(child: Muted('Wished skins as candidates for this month. Pick 2 or 3 to compare them.', size: 11)),
            FilledButton.tonalIcon(
              onPressed: compare.length < 2 ? null : () => openCompare(context, compare.toList()),
              icon: const Icon(Icons.compare_arrows, size: 18),
              label: Text('Compare (${compare.length})'),
            ),
          ]),
          for (final id in d.wishlist.where((x) => !x.contains(':') && !d.owns(x)))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Panel(
                padding: const EdgeInsets.fromLTRB(2, 6, 4, 6),
                child: Row(children: [
                  Checkbox(
                    value: compare.contains(id),
                    onChanged: (v) => setState(() {
                      if (v == true && compare.length < 3) {
                        compare.add(id);
                      } else {
                        compare.remove(id);
                      }
                    }),
                  ),
                  InkWell(onTap: () => showSkin(context, id), child: SizedBox(width: 110, height: 44, child: Art(s.catalog.item(id), height: 44))),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.catalog.item(id).name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700)),
                    Text('${s.catalog.item(id).weapon} · ${money(priceOf(d, s.catalog.item(id)) ?? 0)}', style: VText.m(10)),
                  ])),
                  sel.contains(id)
                      ? const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.event_available, color: VColors.green))
                      : IconButton(
                          tooltip: 'Plan it this month',
                          icon: const Icon(Icons.add_circle_outline),
                          onPressed: () => setState(() => picked = {...sel, id}),
                        ),
                ]),
              ),
            ),
          if (picked != null)
            Panel(accent: VColors.gold, child: Row(children: [
              const Expanded(child: Text('Changes not saved yet')),
              TextButton(onPressed: () => setState(() => picked = null), child: const Text('Undo')),
              FilledButton(onPressed: save, child: Text('Save plan (${sel.length})')),
            ])),
        ] else if (view == 'history') ...[
          Wrap(spacing: 6, children: [
            for (final f in const [('all', 'All'), ('planned', 'Planned'), ('confirmed', 'Confirmed spending')])
              PremiumChip(label: Text(f.$2), selected: histFilter == f.$1, onSelected: (_) => setState(() => histFilter = f.$1)),
          ]),
          if (histFilter != 'confirmed')
            for (final id in sel.where((x) => !d.owns(x)))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 60, child: Art(s.catalog.item(id), height: 24)),
                title: Text(s.catalog.item(id).name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('Planned', style: VText.m(10, color: VColors.gold)),
                trailing: Text(money(priceOf(d, s.catalog.item(id)) ?? 0), style: VText.m(12, color: VColors.text)),
              ),
          if (histFilter != 'planned')
            for (final p in confirmedList)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 60, child: Art(s.catalog.item('${p['itemId']}'), height: 24)),
                title: Text(s.catalog.item('${p['itemId']}').name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('Confirmed · ${'${p['date'] ?? ''}'.split('T').first}', style: VText.m(10, color: VColors.green)),
                trailing: Text(money((p['price'] as num?) ?? 0), style: VText.m(12, color: VColors.text)),
              ),
          if (sel.isEmpty && confirmedList.isEmpty) const EmptyPlate('Nothing planned or bought this month yet.'),
        ] else ...[
        // The title on its own line so the filter buttons never cover it.
        Text('Skins to plan for', style: VText.d(18, weight: FontWeight.w900)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          PremiumChip(label: const Text('All'), selected: !selectedOnly, onSelected: (_) => setState(() => selectedOnly = false)),
          PremiumChip(label: Text('Selected ${sel.length}'), selected: selectedOnly, onSelected: (_) => setState(() => selectedOnly = true)),
          PremiumChip(
            label: const Text('+ Wishlist'),
            tooltip: 'Priority only by default; add your wishlist under it',
            selected: withWish,
            onSelected: (v) {
              d.db['preferences'] = {...asMap(d.db['preferences']), 'monthWithWishlist': v};
              d.save();
            },
          ),
          TextButton.icon(onPressed: sel.isEmpty ? null : () => setState(() => picked = {}), icon: const Icon(Icons.clear_all, size: 18), label: const Text('Clear')),
        ]),
        if (coveredIn.isNotEmpty) ...[
          const SizedBox(height: 6),
          Panel(
            accent: VColors.green,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Covered by earlier months · ${coveredIn.length}', style: VText.m(10)),
              const SizedBox(height: 4),
              for (final e in coveredIn.entries.where((e) => !d.owns(e.key)))
                Row(children: [
                  SizedBox(width: 56, child: Art(s.catalog.item(e.key), height: 20)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(s.catalog.item(e.key).name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12))),
                  Text('Planned ${_monthNames[(int.tryParse(e.key.isEmpty ? '' : e.value.split('-').last) ?? 1) - 1]}'.toUpperCase(), style: VText.m(9, color: VColors.green)),
                ]),
            ]),
          ),
        ],
        TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search your wishlist'), onChanged: (v) => setState(() => query = v)),
        const SizedBox(height: 6),
        if (candidates.isEmpty) EmptyPlate(withWish ? 'Your Priority and Wishlist skins show up here.' : 'Your Priority skins show up here. Tap + Wishlist to add wished skins.'),
        for (final id in candidates)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: sel.contains(id),
            onChanged: (v) => setState(() => picked = {...sel}..removeWhere((x) => x == id)..addAll(v == true ? [id] : const [])),
            secondary: SizedBox(width: 70, child: Art(s.catalog.item(id), height: 28)),
            title: Text(s.catalog.item(id).name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${s.catalog.item(id).weapon} · ${priceLabel(d, s.catalog.item(id))}', style: VText.m(10)),
          ),
        if (picked != null) ...[
          const SizedBox(height: 8),
          Panel(accent: VColors.gold, child: Row(children: [
            const Expanded(child: Text('Changes not saved yet')),
            TextButton(onPressed: () => setState(() => picked = null), child: const Text('Undo')),
            FilledButton(onPressed: save, child: Text('Save plan (${sel.length})')),
          ])),
        ],
        ],
      ]);
    });
  }
}

// ---------------------------------------------------------------- Buying simulator (the website's)

class _SimulatorTab extends StatelessWidget {
  const _SimulatorTab();
  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final plans = d.records('buyingPlans');
      final activeId = '${asMap(d.db['preferences'])['activeBuyingPlan'] ?? ''}';
      final p = plans.where((x) => x['id'] == activeId).firstOrNull ?? plans.firstOrNull;
      void savePlans(List<Map<String, dynamic>> next, String label) => d.setRecords('buyingPlans', next, label);
      void setActive(String id) {
        final prefs = asMap(d.db['preferences'])..['activeBuyingPlan'] = id;
        d.db['preferences'] = prefs;
        d.save();
      }
      Future<void> create() async {
        final n = await askText(context, title: 'New buying plan', hint: 'Next purchases');
        if (n == null || n.trim().isEmpty) return;
        final id = uid();
        savePlans([...plans, {'id': id, 'name': n.trim(), 'items': <String>[], 'balanceOverride': null, 'createdAt': DateTime.now().toUtc().toIso8601String()}], 'Buying plan created');
        setActive(id);
      }

      if (p == null) {
        return ListView(padding: const EdgeInsets.all(16), children: [
          const ScreenTitle('Buying Simulator', eyebrow: 'vp planning'),
          const Muted('Put the cosmetics you want in buying order and see the VP each step needs. Your Priority list and real VP stay untouched.'),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: create, icon: const Icon(Icons.add), label: const Text('Create your first plan')),
        ]);
      }
      final items = [for (final x in asList(p['items'])) '$x'];
      final balance = p['balanceOverride'] is num ? p['balanceOverride'] as num : _balance(s);
      num total = 0, spent = 0;
      var unknown = 0, owned = 0;
      final rows = <Widget>[];
      for (var i = 0; i < items.length; i++) {
        final it = s.catalog.item(items[i]);
        final isOwned = d.owns(items[i]);
        final price = isOwned ? 0 : priceOf(d, it);
        if (isOwned) owned++;
        if (price == null) unknown++;
        total += price ?? 0;
        spent += price ?? 0;
        rows.add(ListTile(
          key: ValueKey(items[i]),
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: SizedBox(width: 70, child: Art(it, height: 28)),
          title: Text('#${i + 1}  ${it.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(isOwned ? 'Owned · skipped' : price == null ? 'Price unknown' : '${fmt(price)} VP · ${fmt(spent)} VP so far${spent > balance ? ' · ${fmt(spent - balance)} short' : ''}',
              style: VText.m(10, color: spent > balance && !isOwned ? VColors.red : VColors.muted)),
          onTap: () => openSkin(context, it.id),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () =>
                savePlans([for (final x in plans) x['id'] == p['id'] ? {...x, 'items': [...items]..removeAt(i)} : x], 'Removed from plan')),
            ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
          ]),
        ));
      }
      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
        Row(children: [
          Expanded(
            child: DropdownButton<String>(
              isExpanded: true,
              value: '${p['id']}',
              items: [for (final x in plans) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}'))],
              onChanged: (v) => v == null ? null : setActive(v),
            ),
          ),
          IconButton(tooltip: 'New plan', icon: const Icon(Icons.add), onPressed: create),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'rename') {
                final n = await askText(context, title: 'Rename', initial: '${p['name']}');
                if (n != null && n.trim().isNotEmpty) savePlans([for (final x in plans) x['id'] == p['id'] ? {...x, 'name': n.trim()} : x], 'Plan renamed');
              } else if (v == 'duplicate') {
                final id = uid();
                savePlans([...plans, {...p, 'id': id, 'name': '${p['name']} (copy)'}], 'Plan duplicated');
                setActive(id);
              } else if (v == 'delete' && context.mounted) {
                if (await confirm(context, title: 'Delete ${p['name']}?', message: 'Only this plan goes. Your lists and VP stay.', ok: 'Delete')) {
                  savePlans(plans.where((x) => x['id'] != p['id']).toList(), 'Plan deleted');
                }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('Rename')),
              PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
              PopupMenuItem(value: 'delete', child: Text('Delete plan')),
            ],
          ),
        ]),
        Row(children: [
          Expanded(child: StatTile(vpText(total), unknown > 0 ? 'VP needed · $unknown unpriced' : 'VP NEEDED')),
          const SizedBox(width: 8),
          Expanded(child: InkWell(
            onTap: () async {
              final v = await askText(context, title: 'Simulated balance', initial: '${balance.round()}', number: true, hint: 'Only for this plan');
              final n = num.tryParse((v ?? '').replaceAll(',', ''));
              if (n != null && n >= 0) savePlans([for (final x in plans) x['id'] == p['id'] ? {...x, 'balanceOverride': n} : x], 'Simulated balance set');
            },
            child: StatTile(vpText(balance), p['balanceOverride'] is num ? 'SIMULATED BALANCE ✎' : 'YOUR BALANCE ✎'),
          )),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: StatTile(vpText(math.max(0, total - balance)), 'ADDITIONAL VP')),
          const SizedBox(width: 8),
          Expanded(child: StatTile(vpText(math.max(0, balance - total)), 'Left if bought · $owned owned')),
        ]),
        const SizedBox(height: 8),
        VpQuickAdd(current: balance, onSet: (n) => savePlans([for (final x in plans) x['id'] == p['id'] ? {...x, 'balanceOverride': n} : x], 'Simulated balance ${fmt(n)} VP')),
        if (p['balanceOverride'] is num) ...[
          const SizedBox(height: 8),
          _AddedVp(real: _balance(s), simulated: balance),
          TextButton(onPressed: () => savePlans([for (final x in plans) x['id'] == p['id'] ? {...x, 'balanceOverride': null} : x], 'Using your balance'), child: const Text('Use my real balance')),
        ],
        if (total - balance > 0)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => planJump.value = (tab: 'calc', need: total - balance),
              icon: const Icon(Icons.calculate_outlined, size: 16),
              label: Text('Calculate ${fmt(total - balance)} VP'),
            ),
          ),
        const SizedBox(height: 8),
        Row(children: [
          Text('Purchase order  ${items.length}', style: VText.d(18, weight: FontWeight.w900)),
          const Spacer(),
          FilledButton.icon(
            onPressed: () async {
              // 12.0: the same picker as lists and tier lists (types, owned/wishlist,
              // weapons, sort & filter), and several at once.
              final picked = await pickItems(context,
                  title: 'Add to ${p['name']}'.toUpperCase(), kinds: const ['skins', 'bundles', 'buddies', 'playercards', 'sprays', 'playertitles', 'flex'], already: items.toSet());
              if (picked == null || picked.isEmpty) return;
              final add = [for (final id in picked) if (!items.contains(id)) id];
              if (add.isEmpty) return;
              savePlans([for (final x in plans) x['id'] == p['id'] ? {...x, 'items': [...items, ...add]} : x], add.length == 1 ? 'Added to plan' : 'Added ${add.length} to plan');
            },
            icon: const Icon(Icons.add),
            label: const Text('Add'),
          ),
        ]),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorder: (a, b) {
            final next = [...items];
            final x = next.removeAt(a);
            next.insert(b > a ? b - 1 : b, x);
            savePlans([for (final y in plans) y['id'] == p['id'] ? {...y, 'items': next} : y], 'Plan reordered');
          },
          children: rows,
        ),
      ]);
    });
  }
}

// ---------------------------------------------------------------- Money spent

/// Daily exchange rates (free, no key), cached for a day on this device.
class Rates {
  static Map<String, num>? _cache;
  static Future<Map<String, num>> get() async {
    if (_cache != null) return _cache!;
    final p = await SharedPreferences.getInstance();
    try {
      final saved = jsonDecode(p.getString('valowish_fx_v1') ?? '{}') as Map;
      final at = DateTime.tryParse('${saved['at'] ?? ''}');
      if (at != null && DateTime.now().difference(at).inHours < 24) {
        return _cache = {for (final e in (saved['rates'] as Map).entries) '${e.key}': e.value as num};
      }
    } catch (_) {}
    try {
      final r = await http.get(Uri.parse('https://open.er-api.com/v6/latest/USD')).timeout(const Duration(seconds: 12));
      final j = jsonDecode(r.body) as Map;
      final rates = {for (final e in (j['rates'] as Map).entries) '${e.key}': e.value as num};
      await p.setString('valowish_fx_v1', jsonEncode({'at': DateTime.now().toIso8601String(), 'rates': rates}));
      return _cache = rates;
    } catch (_) {
      return const {'USD': 1};
    }
  }

  static num? convert(Map<String, num> r, num amount, String from, String to) {
    final a = r[from.toUpperCase()], b = r[to.toUpperCase()];
    if (a == null || b == null || a == 0) return null;
    return amount / a * b;
  }
}

class _MoneySpentTab extends StatefulWidget {
  const _MoneySpentTab();
  @override
  State<_MoneySpentTab> createState() => _MoneySpentTabState();
}

class _MoneySpentTabState extends State<_MoneySpentTab> with _SpentExtras {
  String show = '';
  /// Period (8.4): all, week, month, year, y:YYYY, ym:YYYY-MM. Sort: newest, oldest, amount.
  String period = 'all', sort = 'newest', q = '';

  @override
  void initState() {
    super.initState();
    Rates.get().then((r) {
      if (mounted) setState(() => rates = r);
    });
  }

  Future<void> _add(AppData d, CalcSettings cfg, [Map<String, dynamic>? edit]) async {
    final paid = TextEditingController(text: edit == null ? '' : '${edit['amount']}');
    final vp = TextEditingController(text: edit == null ? '' : '${edit['vp']}');
    final cur = TextEditingController(text: '${edit?['currency'] ?? cfg.currency}');
    final where = TextEditingController(text: '${edit?['where'] ?? ''}');
    var date = DateTime.tryParse('${edit?['date'] ?? ''}') ?? DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(
            title: Text(edit == null ? 'Log a top-up' : 'Edit top-up'),
            content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Wrap(spacing: 6, children: [
                for (final p in cfg.packs)
                  ActionChip(label: Text('${fmt(p.vp)} VP'), onPressed: () => set(() {
                    vp.text = '${p.vp}';
                    paid.text = '${p.price}';
                  })),
              ]),
              TextField(controller: paid, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'What you paid')),
              TextField(controller: cur, decoration: const InputDecoration(labelText: 'Currency (USD, EUR, TRY…)')),
              TextField(controller: vp, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'VP received')),
              TextField(controller: where, decoration: const InputDecoration(labelText: 'Where (Riot store, Eneba, gift card…)')),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text('${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}'),
                onPressed: () async {
                  final p = await showDatePicker(context: c, initialDate: date, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 1)));
                  if (p != null) set(() => date = p);
                },
              ),
            ])),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
            ],
          )),
    );
    if (ok != true) return;
    final amount = num.tryParse(paid.text.replaceAll(',', '.'));
    final got = int.tryParse(vp.text.replaceAll(',', ''));
    if (amount == null || amount < 0) return;
    final rec = {'id': edit?['id'] ?? uid(), 'amount': amount, 'currency': cur.text.trim().toUpperCase(), 'vp': got ?? 0, 'where': where.text.trim(), 'date': date.toIso8601String()};
    final list = d.records('topups');
    d.setRecords('topups', edit == null ? [rec, ...list] : [for (final x in list) x['id'] == edit['id'] ? rec : x], edit == null ? 'Top-up logged' : 'Top-up edited');
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final cfg = CalcSettings.of(d);
      final everything = d.records('topups')..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
      final target = show.isEmpty ? cfg.currency : show;
      final now = DateTime.now();
      final weekStart = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));
      bool inPeriod(Map t, String p) {
        final dt = (DateTime.tryParse('${t['date']}') ?? DateTime(2000)).toLocal();
        return switch (p) {
          'week' => !dt.isBefore(weekStart),
          'month' => dt.year == now.year && dt.month == now.month,
          'year' => dt.year == now.year,
          _ when p.startsWith('y:') => '${dt.year}' == p.substring(2),
          _ when p.startsWith('ym:') => '${dt.year}-${dt.month.toString().padLeft(2, '0')}' == p.substring(3),
          _ => true,
        };
      }

      num moneyOf(Iterable<Map> l) {
        num sum = 0;
        for (final t in l) {
          final x = rates == null ? null : Rates.convert(rates!, (t['amount'] as num?) ?? 0, '${t['currency']}', target);
          sum += x ?? 0;
        }
        return sum;
      }

      final list = everything.where((t) => inPeriod(t, period) && (q.isEmpty || '${t['where']} ${t['currency']} ${t['amount']} ${t['vp']}'.toLowerCase().contains(q.toLowerCase()))).toList();
      if (sort == 'oldest') list.sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
      if (sort == 'amount') list.sort((a, b) => (Rates.convert(rates ?? const {'USD': 1}, (b['amount'] as num?) ?? 0, '${b['currency']}', target) ?? 0).compareTo(Rates.convert(rates ?? const {'USD': 1}, (a['amount'] as num?) ?? 0, '${a['currency']}', target) ?? 0));
      final years = {for (final t in everything) (DateTime.tryParse('${t['date']}') ?? DateTime(2000)).toLocal().year}.toList()..sort((a, b) => b.compareTo(a));
      final perCur = <String, num>{};
      num vp = 0, converted = 0;
      var missing = false;
      for (final t in list) {
        final c = '${t['currency']}';
        final a = (t['amount'] as num?) ?? 0;
        perCur[c] = (perCur[c] ?? 0) + a;
        vp += (t['vp'] as num?) ?? 0;
        final x = rates == null ? null : Rates.convert(rates!, a, c, target);
        if (x == null) {
          missing = true;
        } else {
          converted += x;
        }
      }
      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
        Panel(
          accent: VColors.gold,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Muted('Real money spent on VP', size: 13),
            Text(rates == null ? '…' : _money(converted, target), style: VText.d(34, color: VColors.gold, weight: FontWeight.w900)),
            Muted('${period == 'all' ? '' : 'In this period · '}${fmt(vp)} VP from ${list.length} top-up${list.length == 1 ? '' : 's'}'
                '${vp > 0 && rates != null ? ' · ${(converted / vp * 1000).toStringAsFixed(2)} $target per 1,000 VP' : ''}'
                '${missing ? ' · some currencies could not be converted' : ''}', size: 11),
            const SizedBox(height: 6),
            Wrap(spacing: 6, children: [
              for (final c in {cfg.currency, 'USD', 'EUR', ...perCur.keys})
                PremiumChip(label: Text(c), selected: target == c, onSelected: (_) => setState(() => show = c)),
            ]),
            if (perCur.length > 1) ...[
              const SizedBox(height: 6),
              Muted('Per currency: ${perCur.entries.map((e) => _money(e.value, e.key)).join(' · ')}', size: 11),
            ],
          ]),
        ),
        const SizedBox(height: 8),
        // Spent in total, this year, this month and this week.
        if (rates != null)
          Row(children: [
            for (final x in [('all', 'TOTAL'), ('year', 'THIS YEAR'), ('month', 'THIS MONTH'), ('week', 'THIS WEEK')])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(onTap: () => setState(() => period = x.$1), child: StatTile(_money(moneyOf(everything.where((t) => inPeriod(t, x.$1))), target), x.$2, color: period == x.$1 ? VColors.gold : VColors.text)),
                ),
              ),
          ]),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final p in [('all', 'All time'), ('week', 'This week'), ('month', 'This month'), ('year', 'This year'), for (final y in years) ('y:$y', '$y')])
              Padding(padding: const EdgeInsets.only(right: 6), child: PremiumChip(visualDensity: VisualDensity.compact, label: Text(p.$2), selected: period == p.$1 || (p.$1.startsWith('y:') && period.startsWith('ym:${p.$1.substring(2)}')), onSelected: (_) => setState(() => period = p.$1))),
          ]),
        ),
        if (period.startsWith('y:') || period.startsWith('ym:'))
          Builder(builder: (context) {
            final y = period.startsWith('y:') ? period.substring(2) : period.substring(3, 7);
            final months = {for (final t in everything) if ('${(DateTime.tryParse('${t['date']}') ?? DateTime(2000)).toLocal().year}' == y) (DateTime.tryParse('${t['date']}') ?? DateTime(2000)).toLocal().month}.toList()..sort();
            const short = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  Padding(padding: const EdgeInsets.only(right: 6), child: PremiumChip(visualDensity: VisualDensity.compact, label: Text('Whole $y'), selected: period == 'y:$y', onSelected: (_) => setState(() => period = 'y:$y'))),
                  for (final m in months)
                    Padding(padding: const EdgeInsets.only(right: 6), child: PremiumChip(visualDensity: VisualDensity.compact, label: Text(short[m - 1]), selected: period == 'ym:$y-${m.toString().padLeft(2, '0')}', onSelected: (_) => setState(() => period = 'ym:$y-${m.toString().padLeft(2, '0')}'))),
                ]),
              ),
            );
          }),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search top-ups (store, currency…)', isDense: true), onChanged: (v) => setState(() => q = v.trim()))),
          const SizedBox(width: 8),
          DropdownButton<String>(
            value: sort,
            items: const [DropdownMenuItem(value: 'newest', child: Text('Newest')), DropdownMenuItem(value: 'oldest', child: Text('Oldest')), DropdownMenuItem(value: 'amount', child: Text('Amount'))],
            onChanged: (v) => setState(() => sort = v ?? 'newest'),
          ),
        ]),
        const SizedBox(height: 10),
        if (rates != null) ..._accounts(d, target),
        const SizedBox(height: 10),
        // The button first, then the switch between your top-ups (money in) and your purchases (in money).
        FilledButton.icon(onPressed: () => _add(d, cfg), icon: const Icon(Icons.add), label: const Text('Log a top-up')),
        const SizedBox(height: 8),
        PremiumSwitch<String>(
          segments: [
            ButtonSegment(value: 'topups', icon: const Icon(Icons.payments_outlined, size: 18), label: Text('Top-ups · ${list.length}')),
            const ButtonSegment(value: 'purchases', icon: Icon(Icons.receipt_long_outlined, size: 18), label: Text('Purchases in money')),
          ],
          selected: {spentView},
          onSelectionChanged: (v) => setState(() => spentView = v.first),
        ),
        const SizedBox(height: 6),
        const Muted('Rates: open.er-api.com, refreshed daily. Saved to your VALOWISH account, so the website shows the same.', size: 11),
        const SizedBox(height: 8),
        if (spentView == 'purchases') ...[
          if (rates != null && everything.fold<num>(0, (a, t) => a + ((t['vp'] as num?) ?? 0)) > 0)
            // Valued at your all-time average price per VP; the period picks which purchases.
            ..._purchaseValues(s, d, moneyOf(everything) / everything.fold<num>(0, (a, t) => a + ((t['vp'] as num?) ?? 0)), target, (p) => inPeriod(p, period))
          else
            const Muted('Log your top-ups first: your purchases are valued at your average price per VP.'),
        ] else ...[
          if (list.isEmpty) const EmptyPlate('No top-ups yet. Log a top-up adds what you paid and the VP you got.'),
          for (final t in list)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.payments_outlined, color: VColors.gold),
              title: Text('${_money((t['amount'] as num?) ?? 0, '${t['currency']}')} → ${fmt((t['vp'] as num?) ?? 0)} VP'),
              subtitle: Text('${'${t['date']}'.split('T').first}${'${t['where']}'.isEmpty ? '' : ' · ${t['where']}'}', style: VText.m(10)),
              onTap: () => _add(d, cfg, t),
              trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
                if (await confirm(context, title: 'Delete this top-up?', message: 'It leaves your money-spent totals.', ok: 'Delete')) {
                  d.setRecords('topups', list.where((x) => x['id'] != t['id']).toList(), 'Top-up deleted');
                }
              }),
            ),
        ],
      ]);
    });
  }
}

mixin _SpentExtras on State<_MoneySpentTab> {
  Map<String, num>? rates;
  String spentView = 'topups';
  bool showAllValues = false;

  /// Totals for every profile (each Riot account keeps its own top-ups).
  List<Widget> _accounts(AppData d, String target) {
    final rows = <(String, num, num)>[];
    void add(String name, Object? data) {
      num money = 0, vp = 0;
      for (final t in asList(asMap(data)['topups'])) {
        if (t is! Map) continue;
        money += Rates.convert(rates!, (t['amount'] as num?) ?? 0, '${t['currency']}', target) ?? 0;
        vp += (t['vp'] as num?) ?? 0;
      }
      if (money > 0 || vp > 0) rows.add((name, money, vp));
    }
    final root = Map<String, dynamic>.from(d.root)..remove('riotProfiles');
    if (d.riotProfiles.isEmpty) add('Your lists', root);
    for (final e in d.riotProfiles.entries) {
      add('${asMap(e.value)['riotId'] ?? 'Riot account'}', asMap(e.value)['data']);
    }
    if (rows.length < 2) return const [];
    final all = rows.fold<num>(0, (a, r) => a + r.$2);
    return [
      const SizedBox(height: 10),
      const Eyebrow('Per account'),
      for (final r in rows)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.person_outline, color: VColors.muted),
          title: Text(r.$1),
          subtitle: Text('${fmt(r.$3)} VP${r.$3 > 0 ? ' · ${(r.$2 / r.$3 * 1000).toStringAsFixed(2)} $target per 1,000 VP' : ''}', style: VText.m(10)),
          trailing: Text(_money(r.$2, target), style: VText.d(16, color: VColors.gold, weight: FontWeight.w800)),
        ),
      Muted('All accounts: ${_money(all, target)}', size: 11),
    ];
  }

  /// What each recorded purchase cost in real money, at your average price per VP.
  List<Widget> _purchaseValues(AppScope s, AppData d, num perVp, String target, bool Function(Map) keep) {
    final detected = d.isRiotProfile ? s.riot.detectedFor(d.profileId) : const <Map<String, dynamic>>[];
    final seen = <String>{};
    final list = [
      for (final p in [...d.purchases, ...detected])
        if ((p['price'] as num? ?? 0) > 0 && ('${p['currency'] ?? 'VP'}' == 'VP') && keep(p) && seen.add('${p['itemId']}')) p,
    ]..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
    if (list.isEmpty) return const [];
    final total = list.fold<num>(0, (a, p) => a + (p['price'] as num));
    // 43.1: Battle Passes with their own name and one of their skins, and
    // every other item once its list is here.
    bool pass(Map p) => '${p['itemId']}'.startsWith('battlepass:');
    if (list.any(pass) && !PassBook.instance.loaded) loadPasses(s);
    for (final p in list) {
      final it = s.catalog.item('${p['itemId']}');
      if (!pass(p) && !it.known && it.kind.isNotEmpty) s.catalog.ensure(it.kind);
    }
    Widget picture(Map p) {
      if (!pass(p)) return Art(s.catalog.item('${p['itemId']}'), height: 24);
      final art = passArtOf(s, '${p['itemId']}');
      return art.isEmpty ? const Icon(Icons.military_tech, color: VColor(0xFF6FD27C)) : webImage(art, height: 24, fit: BoxFit.contain);
    }

    return [
      const SizedBox(height: 10),
      Eyebrow('Your purchases in money · ${_money(total * perVp, target)}'),
      for (final p in list.take(showAllValues ? list.length : 6))
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: SizedBox(width: 60, child: picture(p)),
          title: Text(purchaseName(s, p), maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${fmt(p['price'] as num)} VP · ${'${p['date'] ?? ''}'.split('T').first}', style: VText.m(10)),
          trailing: Text('≈ ${_money((p['price'] as num) * perVp, target)}', style: VText.m(12, color: VColors.text)),
        ),
      if (list.length > 6)
        TextButton(onPressed: () => setState(() => showAllValues = !showAllValues), child: Text(showAllValues ? 'Show less' : 'Show all ${list.length}')),
      const Muted('At your average price per VP from the top-ups above.', size: 11),
    ];
  }
}

// ---------------------------------------------------------------- Insights (the website's)

class _InsightsTab extends StatelessWidget {
  const _InsightsTab();
  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final skins = s.catalog.kind('skins').where((x) => !x.isDefault).toList();
      final ownedSkins = skins.where((x) => d.owns(x.id)).length;
      final entries = [('WISHLIST', d.wishlist.length), ('OWNED', d.owned.length), ('PRIORITY', d.priority.length), ('FAVORITES', d.favorites.length)];
      final maxN = math.max(1, entries.map((e) => e.$2).reduce(math.max));
      final byWeapon = <String, int>{};
      for (final id in d.wishlist) {
        final w = s.catalog.item(id).weapon;
        if (w.isNotEmpty) byWeapon[w] = (byWeapon[w] ?? 0) + 1;
      }
      final top = byWeapon.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      final spent = d.purchases.fold<num>(0, (a, p) => a + ((p['price'] as num?) ?? 0));
      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in entries) SizedBox(width: 160, child: StatTile(fmt(e.$2), e.$1)),
          SizedBox(width: 160, child: StatTile(vpText(spent), 'RECORDED PURCHASES')),
          SizedBox(width: 160, child: StatTile(skins.isEmpty ? '—' : '${(ownedSkins / skins.length * 100).toStringAsFixed(1)}%', 'SKINS COLLECTED')),
        ]),
        const SizedBox(height: 14),
        const CompletionSection(),
        const SizedBox(height: 14),
        const SkinLinesInsights(),
        const SizedBox(height: 12),
        const PassInsights(),
        const SizedBox(height: 12),
        const WishlistProgress(),
        const SizedBox(height: 12),
        Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Collection distribution', style: VText.d(18, weight: FontWeight.w900)),
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                SizedBox(width: 90, child: Text(e.$1, style: VText.m(10))),
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: e.$2 / maxN, minHeight: 10, color: VColors.red, backgroundColor: VColors.line))),
                const SizedBox(width: 8),
                Text('${e.$2}', style: VText.d(14)),
              ]),
            ),
          const Muted('These records are kept in VALOWISH: your Locker can also be filled from your Riot account on its profile.', size: 11),
        ])),
        const SizedBox(height: 12),
        if (top.isNotEmpty)
          Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Most wished weapons', style: VText.d(18, weight: FontWeight.w900)),
            for (final e in top.take(6)) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(e.key), trailing: Text('${e.value}', style: VText.d(16))),
          ])),
      ]);
    });
  }
}


/// SET BUDGET: this month only, every month (default), or back to the default.
Future<void> _budgetDialog(BuildContext context, AppData d, List<Map<String, dynamic>> plans, Map<String, dynamic> plan, Set<String> saved,
    bool own, num current, num def) async {
  final ctl = TextEditingController(text: own && current > 0 ? '${current.round()}' : def > 0 ? '${def.round()}' : '');
  final key = '${plan['month']}';
  final what = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Monthly VP budget'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: ctl, autofocus: true, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'VP', hintText: 'e.g. 5000')),
        const SizedBox(height: 8),
        Muted(def > 0 ? 'Default for every month: ${fmt(def)} VP.' : 'No default budget yet.', size: 11),
        const Muted('A month with its own budget keeps it when the default changes.', size: 11),
      ]),
      actions: [
        if (own) TextButton(onPressed: () => Navigator.pop(c, 'default'), child: const Text('Use the default')),
        TextButton(onPressed: () => Navigator.pop(c, 'all'), child: const Text('Every month')),
        FilledButton(onPressed: () => Navigator.pop(c, 'month'), child: const Text('This month only')),
      ],
    ),
  );
  final n = num.tryParse(ctl.text.replaceAll(RegExp(r'[,\s]'), ''));
  ctl.dispose();
  if (what == null) return;
  final others = [for (final p in plans) if (p['month'] != key) p];
  if (what == 'default') {
    final next = {...plan, 'items': saved.toList()}..remove('budget')..remove('budgetOwn');
    d.setRecords('monthPlans', [...others, next], 'Month uses the default budget');
    return;
  }
  if (n == null || n < 0) return;
  if (what == 'all') {
    d.db['preferences'] = {...asMap(d.db['preferences']), 'monthDefaultBudget': n};
    final next = {...plan, 'items': saved.toList()}..remove('budget')..remove('budgetOwn');
    d.setRecords('monthPlans', [...others, next], 'Default monthly budget set');
  } else {
    d.setRecords('monthPlans', [...others, {...plan, 'items': saved.toList(), 'budget': n, 'budgetOwn': true}], 'Budget set for this month');
  }
}
