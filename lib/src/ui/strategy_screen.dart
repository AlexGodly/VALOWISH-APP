import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_data.dart';
import '../data/bridge.dart';
import '../engine/engine.dart' as eng;
import '../data/catalog.dart' show Weapon;
import 'cosmetics.dart' show WeaponPick;
import 'collection_actions.dart' show pickItems;
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

/// Purchase Rules and Purchase Phases: the same editor as the website's Daily Store tabs.
class StrategyScreen extends StatelessWidget {
  const StrategyScreen({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Purchase rules'),
          bottom: const PremiumTabBar(tabs: [
            ('Presets', Icons.bookmarks_outlined),
            ('Weapons', Icons.gps_fixed),
            ('Limits and budget', Icons.account_balance_wallet_outlined),
            ('Custom rules', Icons.rule),
            ('Phases', Icons.timeline),
          ]),
        ),
        body: Live(builder: (context, s) {
          final d = s.data;
          final p = d.activePreset;
          final warnings = eng.validate(eng.cleanPreset(p), d.vp);
          Widget page(List<Widget> children) => ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
                if (warnings.isNotEmpty) ...[_Warnings(warnings), const SizedBox(height: 12)],
                ...children,
              ]);
          return TabBarView(children: [
            page(_presetsTab(context, d, p)),
            page(_weaponsTab(context, d, p, s.catalog.weapons)),
            page(_limitsTab(context, d, p)),
            page(_rulesTab(context, d, p)),
            page(_phasesTab(context, s, p)),
          ]);
        }),
      ),
    );
  }
}

class _Warnings extends StatelessWidget {
  const _Warnings(this.items);
  final List<String> items;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: const VColor(0x14E6A817), border: Border.all(color: const VColor(0x66E6A817))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final w in items) Text('⚠ $w', style: const TextStyle(color: VColor(0xFFF2D79C), fontSize: 12)),
        ]),
      );
}

// ---- Small editing widgets ----

/// A text field that saves when you press enter or leave it, without losing the cursor on every rebuild.
class CommitField extends StatefulWidget {
  const CommitField({super.key, required this.initial, required this.onCommit, this.number = false, this.label, this.hint});
  final String initial;
  final void Function(String v) onCommit;
  final bool number;
  final String? label, hint;
  @override
  State<CommitField> createState() => _CommitFieldState();
}

class _CommitFieldState extends State<CommitField> {
  late final TextEditingController ctl = TextEditingController(text: widget.initial);
  final FocusNode focus = FocusNode();

  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      if (!focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(CommitField old) {
    super.didUpdateWidget(old);
    if (!focus.hasFocus && ctl.text != widget.initial) ctl.text = widget.initial;
  }

  void _commit() {
    if (ctl.text != widget.initial) widget.onCommit(ctl.text);
  }

  @override
  void dispose() {
    ctl.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: ctl,
        focusNode: focus,
        keyboardType: widget.number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, isDense: true),
        onSubmitted: (_) => _commit(),
      );
}

Widget _switch(AppData d, String path, bool value, String title, [String? sub]) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: (v) => d.setPresetPath(path, v),
      title: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      subtitle: sub == null ? null : Text(sub, style: const TextStyle(fontSize: 11, color: VColors.muted)),
    );

Widget _dropdown(AppData d, String path, String value, List<List<String>> options, {String? label}) {
  final has = options.any((o) => o[0] == value);
  return InputDecorator(
    decoration: InputDecoration(labelText: label, isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4)),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        isExpanded: true,
        value: has ? value : null,
        items: [for (final o in options) DropdownMenuItem(value: o[0], child: Text(o[1], overflow: TextOverflow.ellipsis))],
        onChanged: (v) {
          if (v != null) d.setPresetPath(path, v);
        },
      ),
    ),
  );
}

Widget _numField(AppData d, String path, num value, String label) => CommitField(
      key: ValueKey('${d.activePreset['id']}:$path'),
      initial: eng.fmtPlain(value),
      number: true,
      label: label,
      onCommit: (v) {
        final n = num.tryParse(v.replaceAll(',', '').trim());
        if (n != null && n.isFinite) d.setPresetPath(path, n);
      },
    );

Widget _textField(AppData d, String path, String value, String label, {String? hint}) => CommitField(
      key: ValueKey('${d.activePreset['id']}:$path'),
      initial: value,
      label: label,
      hint: hint,
      onCommit: (v) => d.setPresetPath(path, v),
    );

Widget _grid(List<Widget> children) => LayoutBuilder(builder: (c, box) {
      final cols = box.maxWidth > 760 ? 3 : box.maxWidth > 480 ? 2 : 1;
      final w = (box.maxWidth - (cols - 1) * 10) / cols;
      return Wrap(spacing: 10, runSpacing: 10, children: [for (final x in children) SizedBox(width: w, child: x)]);
    });

/// 11.0.2: weapons as pictures with their names.
Widget _weaponChips(List<String> all, List<String> selected, void Function(String w) onToggle) => Builder(builder: (context) {
      final byName = {for (final w in AppScope.of(context).catalog.weaponList) w.name.toLowerCase(): w};
      return Wrap(spacing: 6, runSpacing: 6, children: [
        for (final w in all)
          WeaponPick(
            weapon: byName[w.toLowerCase()] ?? Weapon(id: w, name: w, category: ''),
            selected: selected.any((x) => x.toLowerCase() == w.toLowerCase()),
            onTap: () => onToggle(w),
          ),
      ]);
    });

Widget _moveButtons({required VoidCallback? up, required VoidCallback? down, VoidCallback? copy, required VoidCallback onDelete}) => Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(tooltip: 'Move up', icon: const Icon(Icons.arrow_upward, size: 18), onPressed: up),
      IconButton(tooltip: 'Move down', icon: const Icon(Icons.arrow_downward, size: 18), onPressed: down),
      if (copy != null) IconButton(tooltip: 'Duplicate', icon: const Icon(Icons.copy, size: 18), onPressed: copy),
      IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline, size: 18, color: VColors.red), onPressed: onDelete),
    ]);

void _move(List list, int i, int dir) {
  final j = i + dir;
  if (j < 0 || j >= list.length) return;
  final t = list[i];
  list[i] = list[j];
  list[j] = t;
}

// ---- Presets / general ----

List<Widget> _presetsTab(BuildContext context, AppData d, Map<String, dynamic> p) {
  Future<void> rename() async {
    final v = await askText(context, title: 'Rename strategy', initial: p['name'] as String);
    if (v != null && v.trim().isNotEmpty) d.setPresetPath('name', v.trim().length > 60 ? v.trim().substring(0, 60) : v.trim());
  }

  Future<void> exportRules() async {
    await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert({
      'type': 'valowish-strategy', 'version': 1, 'exported': DateTime.now().toUtc().toIso8601String(), 'preset': p,
    })));
    if (context.mounted) toast(context, 'Rules copied — paste them into the website\'s Import rules or another device');
  }

  Future<void> importRules() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    try {
      final j = jsonDecode(clip?.text ?? '');
      final raw = j is Map && j['preset'] is Map ? j['preset'] : (j is Map && j['presets'] is List ? (j['presets'] as List).first : j);
      if (raw is! Map || !(raw.containsKey('thresholds') || raw.containsKey('rules') || raw.containsKey('budget'))) throw const FormatException();
      final np = eng.cleanPreset({...Map<String, dynamic>.from(raw), 'id': eng.uid()});
      np['name'] = d.uniquePresetName(np['name'] as String);
      d.addPreset(np);
      if (context.mounted) toast(context, 'Imported “${np['name']}”');
    } catch (_) {
      if (context.mounted) toast(context, 'Clipboard doesn\'t hold a VALOWISH strategy (export one first)');
    }
  }

  return [
    Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Eyebrow('strategy presets · ${d.presets.length}'),
      const SizedBox(height: 6),
      DropdownButton<String>(
        isExpanded: true,
        value: p['id'] as String,
        items: [for (final x in d.presets) DropdownMenuItem(value: x['id'] as String, child: Text(x['name'] as String, style: const TextStyle(color: VColors.gold, fontWeight: FontWeight.w900, fontSize: 18)))],
        onChanged: (v) {
          if (v != null) d.setActivePreset(v);
        },
      ),
      const Muted('Each preset has its own rules, weapon groups, limits, budget and phases. Your wishlist, Priority and Locker are shared.', size: 11),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton(onPressed: () {
          final np = eng.wishlistFirst()..['name'] = d.uniquePresetName('Wishlist First');
          d.addPreset(np);
        }, child: const Text('+ Wishlist first')),
        OutlinedButton(onPressed: () {
          final np = eng.blankPreset()..['name'] = d.uniquePresetName('Custom Strategy');
          d.addPreset(np);
        }, child: const Text('+ Blank')),
        OutlinedButton(onPressed: () {
          final np = eng.deepCopy(p) as Map<String, dynamic>;
          np['id'] = eng.uid();
          np['name'] = d.uniquePresetName('${p['name']} Copy');
          d.addPreset(np);
        }, child: const Text('Duplicate')),
        OutlinedButton(onPressed: rename, child: const Text('Rename')),
        OutlinedButton(onPressed: () async {
          final ok = await confirm(context, title: 'Reset “${p['name']}”?', ok: 'Reset',
              message: 'Restores the ${p['template'] == 'wishlist-first' ? 'Wishlist First' : 'blank'} defaults for this preset. Your wishlist, Locker and other presets are not touched.');
          if (!ok) return;
          d.editPreset((x) {
            final def = x['template'] == 'wishlist-first' ? eng.wishlistFirst() : eng.blankPreset();
            final keep = {'id': x['id'], 'name': x['name'], 'template': x['template']};
            x
              ..clear()
              ..addAll(def)
              ..addAll(keep);
          });
        }, child: const Text('Reset')),
        if (d.presets.length > 1)
          OutlinedButton(onPressed: () async {
            if (await confirm(context, title: 'Delete “${p['name']}”?', ok: 'Delete', message: 'Removes this strategy preset. Your wishlist and Locker are not affected.')) {
              d.deleteActivePreset();
            }
          }, child: const Text('Delete', style: TextStyle(color: VColors.red))),
        OutlinedButton(onPressed: exportRules, child: const Text('Copy rules')),
        OutlinedButton(onPressed: importRules, child: const Text('Paste rules')),
      ]),
    ])),
    const SizedBox(height: 14),
    Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Eyebrow('what counts'),
      _switch(d, 'wishlistOnly', p['wishlistOnly'] == true, 'Only recommend Wishlist / Priority skins', 'Off: your custom rules can recommend other skins'),
      _switch(d, 'skipOwned', p['skipOwned'] == true, 'Show owned skins as already owned'),
      _switch(d, 'useTierLevels', p['useTierLevels'] == true, 'Use Priority levels', 'MUST raises a skin one level, LOW lowers it one level'),
      const Muted('Skin ranking comes from your Priority list (Collection → Priority, drag to reorder), then the rest of your Wishlist. Owned skins drop out automatically.', size: 11),
    ])),
  ];
}

// ---- Weapon groups ----

List<Widget> _weaponsTab(BuildContext context, AppData d, Map<String, dynamic> p, List<String> weapons) {
  final w = p['weapons'] as Map;
  final groups = (w['groups'] as List).cast<Map>();
  return [
    Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Eyebrow('weapon priorities'),
      _switch(d, 'weapons.enabled', w['enabled'] == true, 'Use weapon priorities'),
      _grid([
        _dropdown(d, 'weapons.mode', w['mode'] as String, [['relative', 'Relative — rank boost'], ['absolute', 'Absolute — higher group first']], label: 'How groups count'),
        if (w['mode'] == 'relative') _numField(d, 'weapons.step', w['step'] as num, 'RANK BOOST PER GROUP LEVEL'),
      ]),
      const SizedBox(height: 6),
      const Muted('Top group = level 1. Weapons in no group come after every group.', size: 11),
    ])),
    const SizedBox(height: 12),
    for (var i = 0; i < groups.length; i++) ...[
      Panel(accent: VColors.red, padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('L${i + 1}', style: const TextStyle(color: VColors.red, fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(width: 10),
          Expanded(child: _textField(d, 'weapons.groups.$i.name', groups[i]['name'] as String, 'GROUP NAME')),
          _moveButtons(
            up: i == 0 ? null : () => d.editPreset((x) => _move(x['weapons']['groups'] as List, i, -1)),
            down: i == groups.length - 1 ? null : () => d.editPreset((x) => _move(x['weapons']['groups'] as List, i, 1)),
            onDelete: () => d.editPreset((x) => (x['weapons']['groups'] as List).removeAt(i)),
          ),
        ]),
        const SizedBox(height: 8),
        _weaponChips(weapons, (groups[i]['weapons'] as List).cast<String>(), (wp) => d.editPreset((x) {
              final g = (x['weapons']['groups'] as List)[i] as Map;
              final list = (g['weapons'] as List).cast<String>().toList();
              if (!list.remove(wp)) list.add(wp);
              g['weapons'] = list;
            })),
      ])),
      const SizedBox(height: 8),
    ],
    OutlinedButton.icon(
      onPressed: () => d.editPreset((x) {
        final g = x['weapons']['groups'] as List;
        g.add({'id': eng.uid(), 'name': 'Group ${g.length + 1}', 'weapons': <String>[]});
        x['weapons']['enabled'] = true;
      }),
      icon: const Icon(Icons.add),
      label: const Text('Weapon group'),
    ),
  ];
}

// ---- Thresholds and budget ----

List<Widget> _limitsTab(BuildContext context, AppData d, Map<String, dynamic> p) {
  final t = p['thresholds'] as Map, b = p['budget'] as Map;
  final since = DateTime.now().millisecondsSinceEpoch - (b['periodDays'] as num) * 864e5;
  num spent = 0;
  for (final x in d.purchases) {
    final when = DateTime.tryParse('${x['date']}');
    if (when != null && when.millisecondsSinceEpoch >= since) spent += (x['price'] as num?) ?? 0;
  }
  return [
    Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Eyebrow('recommendation thresholds'),
      const SizedBox(height: 8),
      _grid([
        _dropdown(d, 'thresholds.scope', t['scope'] as String, [['weapon', 'Within each weapon'], ['overall', 'Across your whole list']], label: 'Ranks are counted'),
        _numField(d, 'thresholds.buy', t['buy'] as num, 'BUY NOW = TOP'),
        _numField(d, 'thresholds.high', t['high'] as num, 'HIGH PRIORITY = TOP'),
        _numField(d, 'thresholds.consider', t['consider'] as num, 'CONSIDER = TOP'),
      ]),
      const SizedBox(height: 6),
      const Muted('0 = no limit. Wanted skins below the CONSIDER limit are SKIP.', size: 11),
    ])),
    const SizedBox(height: 12),
    Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Eyebrow('vp & budget'),
      const SizedBox(height: 8),
      _grid([
        CommitField(
          key: const ValueKey('vp-balance'),
          initial: eng.fmtPlain(d.vp),
          number: true,
          label: 'Current VP balance',
          onCommit: (v) {
            final n = num.tryParse(v.replaceAll(',', '').trim());
            if (n != null && n >= 0) d.setVp(n);
          },
        ),
        _numField(d, 'budget.reserve', b['reserve'] as num, 'ALWAYS KEEP (RESERVE)'),
        _numField(d, 'budget.maxPerPurchase', b['maxPerPurchase'] as num, 'MAX PER PURCHASE (0 = NONE)'),
        _numField(d, 'budget.maxPerPeriod', b['maxPerPeriod'] as num, 'MAX PER PERIOD (0 = NONE)'),
        _numField(d, 'budget.periodDays', b['periodDays'] as num, 'PERIOD LENGTH (DAYS)'),
      ]),
      const SizedBox(height: 6),
      Muted('Spent in the last ${b['periodDays']} days: ${vpText(spent)}', size: 11),
      _switch(d, 'budget.saveForHigher', b['saveForHigher'] == true, 'Save VP for higher-ranked skins',
          'A lower-level buy becomes SAVE VP if it would leave you unable to afford a higher-level skin you can afford now'),
      _switch(d, 'budget.allowDelay', b['allowDelay'] == true, 'Buying something that delays a higher priority is OK', 'Keeps the recommendation and just warns you'),
      _switch(d, 'budget.allowLowerPriority', b['allowLowerPriority'] == true, 'Allow affordable lower-priority skins',
          'Off: anything below BUY NOW becomes SAVE VP while higher-level skins are still unowned'),
    ])),
  ];
}

// ---- Custom rules ----

List<Widget> _rulesTab(BuildContext context, AppData d, Map<String, dynamic> p) {
  final rules = (p['rules'] as List).cast<Map>();
  final fields = [for (final e in eng.kFields.entries) [e.key, e.value.label]];
  return [
    Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Eyebrow('custom rules'),
      const SizedBox(height: 8),
      _dropdown(d, 'conflict', p['conflict'] as String,
          [['first', 'The highest rule in the list wins'], ['strictest', 'The strictest result wins']], label: 'When several rules match'),
      const SizedBox(height: 6),
      const Muted('Rules run after ranks, limits and phases, so they can override them. Raise/Lower priority rules adjust ranks first and stack. Budget limits still apply to whatever a rule recommends.', size: 11),
    ])),
    const SizedBox(height: 12),
    if (rules.isEmpty) const EmptyPlate('No custom rules yet.'),
    for (var i = 0; i < rules.length; i++) ...[
      _ruleCard(d, rules[i], i, rules.length, fields),
      const SizedBox(height: 8),
    ],
    FilledButton.icon(
      onPressed: () => d.editPreset((x) {
        final list = x['rules'] as List;
        list.add({'id': eng.uid(), 'name': 'Rule ${list.length + 1}', 'enabled': true, 'match': 'all',
          'conditions': [{'field': 'weapon', 'op': 'is', 'value': 'Vandal'}], 'action': {'type': 'consider', 'amount': 1}});
      }),
      icon: const Icon(Icons.add),
      label: const Text('Rule'),
    ),
  ];
}

Widget _ruleCard(AppData d, Map r, int i, int n, List<List<String>> fields) {
  final problem = eng.ruleProblem(r);
  final conds = (r['conditions'] as List).cast<Map>();
  final type = (r['action'] as Map)['type'] as String;
  return Opacity(
    opacity: r['enabled'] == true ? 1 : 0.6,
    child: Panel(
      accent: problem.isNotEmpty ? const VColor(0xFFE6A817) : VColors.red,
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('#${i + 1}', style: const TextStyle(color: VColors.red, fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(width: 10),
          Expanded(child: _textField(d, 'rules.$i.name', r['name'] as String, 'RULE NAME')),
          Switch(value: r['enabled'] == true, onChanged: (v) => d.setPresetPath('rules.$i.enabled', v)),
        ]),
        Align(alignment: Alignment.centerRight, child: _moveButtons(
          up: i == 0 ? null : () => d.editPreset((x) => _move(x['rules'] as List, i, -1)),
          down: i == n - 1 ? null : () => d.editPreset((x) => _move(x['rules'] as List, i, 1)),
          copy: () => d.editPreset((x) {
            final list = x['rules'] as List;
            final c = eng.deepCopy(list[i]) as Map<String, dynamic>;
            c['id'] = eng.uid();
            c['name'] = '${c['name']} copy';
            list.insert(i + 1, c);
          }),
          onDelete: () => d.editPreset((x) => (x['rules'] as List).removeAt(i)),
        )),
        Row(children: [
          const Text('If ', style: TextStyle(fontWeight: FontWeight.w800)),
          SizedBox(width: 110, child: _dropdown(d, 'rules.$i.match', r['match'] as String, [['all', 'ALL'], ['any', 'ANY']])),
          const Text('  Of these are true', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
        ]),
        const SizedBox(height: 8),
        for (var j = 0; j < conds.length; j++) ...[
          _conditionRow(d, i, j, conds[j], fields),
          const SizedBox(height: 6),
        ],
        TextButton.icon(
          onPressed: () => d.editPreset((x) => ((x['rules'] as List)[i]['conditions'] as List).add({'field': 'price', 'op': 'lte', 'value': '1775'})),
          icon: const Icon(Icons.add, size: 16),
          label: const Text('Condition'),
        ),
        const SizedBox(height: 4),
        Row(children: [
          const Text('Then ', style: TextStyle(fontWeight: FontWeight.w800)),
          Expanded(child: _dropdown(d, 'rules.$i.action.type', type, eng.kActions)),
          if (type == 'boost' || type == 'lower') ...[
            const SizedBox(width: 8),
            SizedBox(width: 110, child: _numField(d, 'rules.$i.action.amount', (r['action'] as Map)['amount'] as num, 'RANKS')),
          ],
        ]),
        if (problem.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('⚠ ${problem[0].toUpperCase()}${problem.substring(1)} This rule is ignored until it\'s fixed.',
              style: const TextStyle(color: VColor(0xFFF2D79C), fontSize: 12)),
        ],
      ]),
    ),
  );
}

Widget _conditionRow(AppData d, int i, int j, Map c, List<List<String>> fields) {
  final type = eng.kFields[c['field']]?.type ?? 'num';
  final base = 'rules.$i.conditions.$j';
  final hint = type == 'num' ? 'number' : c['field'] == 'weapon' ? 'e.g. Vandal' : c['field'] == 'skinPriority' ? 'must / high / medium / low' : 'value';
  return LayoutBuilder(builder: (ctx, box) {
    final narrow = box.maxWidth < 560;
    final field = _dropdown(d, '$base.field', c['field'] as String, fields);
    final op = _dropdown(d, '$base.op', c['op'] as String, eng.kOps[type]!);
    final value = type == 'bool' ? const SizedBox.shrink() : _textField(d, '$base.value', '${c['value']}', 'VALUE', hint: hint);
    final del = IconButton(tooltip: 'Remove condition', icon: const Icon(Icons.close, size: 18),
        onPressed: () => d.editPreset((x) => ((x['rules'] as List)[i]['conditions'] as List).removeAt(j)));
    if (narrow) {
      return Container(
        padding: const EdgeInsets.all(8),
        color: VColors.panel2,
        child: Column(children: [
          Row(children: [Expanded(child: field), del]),
          const SizedBox(height: 6),
          Row(children: [Expanded(child: op), if (type != 'bool') ...[const SizedBox(width: 6), Expanded(child: value)]]),
        ]),
      );
    }
    return Row(children: [
      Expanded(flex: 3, child: field),
      const SizedBox(width: 6),
      Expanded(flex: 2, child: op),
      const SizedBox(width: 6),
      Expanded(flex: 2, child: value),
      del,
    ]);
  });
}

// ---- Phases ----

List<Widget> _phasesTab(BuildContext context, AppScope s, Map<String, dynamic> p) {
  final d = s.data;
  final ph = p['phases'] as Map;
  final info = eng.phaseInfo(eng.cleanPreset(p), buildContext(d, s.catalog, const []));
  final act = info.active;
  final list = (ph['list'] as List).cast<Map>();
  return [
    Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Eyebrow('purchase phases'),
      const SizedBox(height: 4),
      Heading(act != null ? 'Active: ${act.name}' : ph['enabled'] == true ? 'No active phase' : 'Phases are off', size: 18),
      _switch(d, 'phases.enabled', ph['enabled'] == true, 'Use purchase phases'),
      _switch(d, 'phases.autoAdvance', ph['autoAdvance'] == true, 'Move to the next phase automatically', 'When a phase completes, the next enabled one starts'),
      if (ph['autoAdvance'] != true && list.any((x) => x['enabled'] == true))
        _dropdown(d, 'phases.activeId', act?.id ?? '', [for (final x in list.where((x) => x['enabled'] == true)) [x['id'] as String, x['name'] as String]], label: 'Active phase'),
      const SizedBox(height: 6),
      const Muted('Completion is checked against your Locker (what you own). A phase with no weapons or skins covers everything.', size: 11),
    ])),
    const SizedBox(height: 12),
    for (var i = 0; i < list.length; i++) ...[
      _phaseCard(context, s, list[i], i, list.length, i < info.list.length ? info.list[i] : null, act?.id == list[i]['id']),
      const SizedBox(height: 8),
    ],
    FilledButton.icon(
      onPressed: () => d.editPreset((x) {
        final l = x['phases']['list'] as List;
        l.add({'id': eng.uid(), 'name': 'Phase ${l.length + 1}', 'enabled': true, 'weapons': <String>[], 'skins': <String>[], 'condition': 'all', 'count': 1, 'outside': 'skip'});
        x['phases']['enabled'] = true;
      }),
      icon: const Icon(Icons.add),
      label: const Text('Phase'),
    ),
  ];
}

Widget _phaseCard(BuildContext context, AppScope s, Map x, int i, int n, eng.PhaseState? st, bool active) {
  final d = s.data;
  final skins = (x['skins'] as List).cast<String>();
  final status = st == null
      ? ''
      : x['condition'] == 'count'
          ? '${st.ownedIn} / ${x['count']} owned in scope'
          : x['condition'] == 'manual'
              ? 'Completes only when you switch phases'
              : '${st.remaining.length} target${st.remaining.length == 1 ? '' : 's'} left';
  return Opacity(
    opacity: x['enabled'] == true ? 1 : 0.6,
    child: Panel(
      accent: active ? const VColor(0xFF3FA34D) : VColors.red,
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('${i + 1}', style: const TextStyle(color: VColors.red, fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(width: 10),
          Expanded(child: _textField(d, 'phases.list.$i.name', x['name'] as String, 'PHASE NAME')),
          Switch(value: x['enabled'] == true, onChanged: (v) => d.setPresetPath('phases.list.$i.enabled', v)),
        ]),
        Row(children: [
          if (active) const Padding(padding: EdgeInsets.only(right: 6), child: Badge2('Active', VColor(0xFF3FA34D), small: true)),
          if (st?.complete == true) const Padding(padding: EdgeInsets.only(right: 6), child: Badge2('✓ Complete', VColor(0xFF508A87), small: true)),
          Expanded(child: Muted(status, size: 11)),
          _moveButtons(
            up: i == 0 ? null : () => d.editPreset((p) => _move(p['phases']['list'] as List, i, -1)),
            down: i == n - 1 ? null : () => d.editPreset((p) => _move(p['phases']['list'] as List, i, 1)),
            onDelete: () => d.editPreset((p) => (p['phases']['list'] as List).removeAt(i)),
          ),
        ]),
        if (st != null && st.remaining.isNotEmpty)
          Muted('Next: ${st.remaining.take(4).map((id) => s.catalog.item(id).name).join(', ')}${st.remaining.length > 4 ? '…' : ''}', size: 11),
        const SizedBox(height: 8),
        _grid([
          _dropdown(d, 'phases.list.$i.condition', x['condition'] as String,
              [['all', 'When every target skin is owned'], ['count', 'After owning a number of skins'], ['manual', 'Never on its own']], label: 'Completes'),
          if (x['condition'] == 'count') _numField(d, 'phases.list.$i.count', x['count'] as num, 'HOW MANY'),
          _dropdown(d, 'phases.list.$i.outside', x['outside'] as String,
              [['skip', 'Skip them'], ['consider', 'Cap them at CONSIDER'], ['allow', 'No effect']], label: 'Skins outside this phase'),
        ]),
        const SizedBox(height: 10),
        const Text('Weapons in this phase', style: TextStyle(fontSize: 11, letterSpacing: 1, color: VColors.muted)),
        const SizedBox(height: 4),
        _weaponChips(s.catalog.weapons, (x['weapons'] as List).cast<String>(), (wp) => d.editPreset((p) {
              final ph = (p['phases']['list'] as List)[i] as Map;
              final l = (ph['weapons'] as List).cast<String>().toList();
              if (!l.remove(wp)) l.add(wp);
              ph['weapons'] = l;
            })),
        const SizedBox(height: 10),
        const Text('Extra skins (targets even if not wishlisted)', style: TextStyle(fontSize: 11, letterSpacing: 1, color: VColors.muted)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final id in skins)
            InputChip(
              label: Text('${s.catalog.item(id).name}${d.owns(id) ? ' ✓' : ''}', style: const TextStyle(fontSize: 11)),
              onDeleted: () => d.editPreset((p) {
                final ph = (p['phases']['list'] as List)[i] as Map;
                ph['skins'] = (ph['skins'] as List).where((v) => v != id).toList();
              }),
            ),
          ActionChip(
            avatar: const Icon(Icons.add, size: 16),
            label: const Text('Add skin', style: TextStyle(fontSize: 11)),
            onPressed: () async {
              final ph0 = x['skins'] as List? ?? const [];
              final picked = await pickItems(context, title: 'Add to ${(x['name'] as String).toUpperCase()}', kinds: const ['skins'], already: {for (final v in ph0) '$v'});
              if (picked == null || picked.isEmpty) return;
              d.editPreset((p) {
                final ph = (p['phases']['list'] as List)[i] as Map;
                final l = (ph['skins'] as List).cast<String>().toList();
                for (final id in picked) {
                  if (!l.contains(id)) l.add(id);
                }
                ph['skins'] = l;
              });
            },
          ),
        ]),
      ]),
    ),
  );
}
