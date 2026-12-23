// 12.0: key bindings, clearly. One row per action with its primary and
// secondary keys side by side, grouped like the game, agent-specific keys under
// their action instead of repeated rows, search, and rebinding with a warning
// when a key is already used.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/game_settings.dart';
import '../data/keybinds.dart';
import 'theme.dart';
import 'widgets.dart';

class _Row {
  _Row(this.action, this.agent, this.axis);
  final String action, agent;
  final bool axis;
  final keys = <int, String>{};
  final scales = <int, double>{};
}

class KeyBindingsSection extends StatefulWidget {
  const KeyBindingsSection({super.key, required this.settings, required this.onEdit});
  final GameSettings settings;
  /// Runs a change on the editable copy of the settings.
  final void Function(void Function(GameSettings) change) onEdit;
  @override
  State<KeyBindingsSection> createState() => _KeyBindingsSectionState();
}

class _KeyBindingsSectionState extends State<KeyBindingsSection> {
  String query = '';
  final open = <String>{};

  List<_Row> _rows() {
    final map = <String, _Row>{};
    for (final b in widget.settings.bindings) {
      if (b.action.isEmpty) continue;
      // Axis bindings come as one entry per direction (W forward, S back…).
      final scale = (b.raw['scale'] as num?)?.toDouble() ?? 1;
      final k = '${b.axis ? 'axis' : 'act'}|${b.action}|${b.agent}${b.axis ? '|${scale >= 0 ? '+' : '-'}' : ''}';
      final r = map.putIfAbsent(k, () => _Row(b.action, b.agent, b.axis));
      r.keys[b.slot] = b.key;
      r.scales[b.slot] = scale;
    }
    return map.values.toList();
  }

  String _label(_Row r) {
    var l = bindLabel(r.action);
    if (r.axis) {
      final neg = (r.scales.values.firstOrNull ?? 1) < 0;
      l = switch (r.action) {
        'MoveForward' => neg ? 'Move back' : 'Move forward',
        'MoveRight' => neg ? 'Strafe left' : 'Strafe right',
        _ => '$l${neg ? ' (−)' : ''}',
      };
    }
    return l;
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    final q = query.trim().toLowerCase();
    bool hit(_Row r) => q.isEmpty || _label(r).toLowerCase().contains(q) || r.agent.toLowerCase().contains(q) || r.keys.values.any((k) => keyLabel(k).toLowerCase().contains(q));
    final byGroup = <String, List<_Row>>{};
    for (final r in rows.where(hit)) {
      byGroup.putIfAbsent(bindGroup(r.action), () => []).add(r);
    }
    final changed = widget.settings.bindings.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.keyboard_outlined, size: 20, color: VColors.red),
          const SizedBox(width: 8),
          Expanded(child: Text('Key bindings', style: VText.d(22, weight: FontWeight.w900))),
          Text('$changed changed', style: VText.b(14, color: VColors.muted, weight: FontWeight.w700)),
        ]),
        const SizedBox(height: 4),
        const Muted('Only the keys you changed from VALORANT\'s defaults are listed (that\'s all the game keeps on your account). Tap a key to change it.', size: 11),
        const SizedBox(height: 8),
        TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search actions, keys or agents…', isDense: true),
          onChanged: (v) => setState(() => query = v),
        ),
        const SizedBox(height: 10),
        if (rows.isEmpty)
          const Muted('All your keys are VALORANT\'s defaults.')
        else
          for (final grp in kBindGroups)
            if (byGroup[grp] != null) _group(grp, byGroup[grp]!),
      ]),
    );
  }

  Widget _group(String name, List<_Row> rows) {
    // Keys for every agent first; agent-specific ones under their action.
    final general = rows.where((r) => r.agent.isEmpty).toList()..sort((a, b) => _label(a).compareTo(_label(b)));
    final perAgent = <String, List<_Row>>{};
    for (final r in rows.where((r) => r.agent.isNotEmpty)) {
      perAgent.putIfAbsent(r.action, () => []).add(r);
    }
    final actions = {...general.map((r) => r.action), ...perAgent.keys}.toList()..sort((a, b) => bindLabel(a).compareTo(bindLabel(b)));
    final isOpen = open.contains(name) || query.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            onTap: () => setState(() => open.contains(name) ? open.remove(name) : open.add(name)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(children: [
                Icon(_groupIcon(name), size: 20, color: VColors.red),
                const SizedBox(width: 10),
                Expanded(child: Text(name.toUpperCase(), style: VText.d(17, weight: FontWeight.w900))),
                Text('${rows.length} changed', style: VText.m(9)),
                Icon(isOpen ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
              ]),
            ),
          ),
          if (isOpen)
            for (final act in actions) ...[
              for (final r in general.where((r) => r.action == act)) _row(r),
              if (perAgent[act] != null) _agents(act, perAgent[act]!),
            ],
        ]),
      ),
    );
  }

  IconData _groupIcon(String g) => switch (g) {
        'Movement' => Icons.directions_run,
        'Equipment' => Icons.handyman_outlined,
        'Abilities' => Icons.bolt,
        'Communication' => Icons.forum_outlined,
        'Spectate' => Icons.videocam_outlined,
        'Interface' => Icons.dashboard_outlined,
        _ => Icons.more_horiz,
      };

  Widget _agents(String action, List<_Row> rows) {
    // When every agent has the same keys, it's one row ("for 8 agents").
    final sig = {for (final r in rows) '${r.keys[0]}|${r.keys[1]}'};
    final key = 'agents|$action';
    final isOpen = open.contains(key);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        onTap: () => setState(() => open.contains(key) ? open.remove(key) : open.add(key)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
          child: Row(children: [
            const Icon(Icons.person_outline, size: 18, color: VColors.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                sig.length == 1 ? '${bindLabel(action)} · same keys for ${rows.length} agent${rows.length == 1 ? '' : 's'}' : '${bindLabel(action)} · different keys for ${rows.length} agents',
                style: VText.b(13, weight: FontWeight.w700),
              ),
            ),
            if (sig.length == 1 && !isOpen) ...[_cap(rows.first.keys[0]), const SizedBox(width: 6), _cap(rows.first.keys[1])],
            Icon(isOpen ? Icons.expand_less : Icons.expand_more, size: 18, color: VColors.muted),
          ]),
        ),
      ),
      if (isOpen) for (final r in rows..sort((a, b) => a.agent.compareTo(b.agent))) _row(r, indent: true),
    ]);
  }

  Widget _cap(String? key, {VoidCallback? onTap}) {
    final empty = key == null || key.isEmpty || key == 'None';
    final mouse = !empty && isMouseKey(key);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        constraints: const BoxConstraints(minWidth: 74),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: empty ? Colors.transparent : VColors.raised,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: empty ? VColors.line : VColors.red.withValues(alpha: 0.6)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          if (!empty) Icon(mouse ? Icons.mouse_outlined : Icons.keyboard_outlined, size: 14, color: VColors.muted),
          if (!empty) const SizedBox(width: 6),
          Text(empty ? '—' : keyLabel(key), style: VText.b(13, weight: FontWeight.w800, color: empty ? VColors.dim : VColors.text)),
        ]),
      ),
    );
  }

  Widget _row(_Row r, {bool indent = false}) => Padding(
        padding: EdgeInsets.fromLTRB(indent ? 40 : 14, 6, 14, 6),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_label(r), style: VText.b(14, weight: FontWeight.w700)),
              if (r.agent.isNotEmpty) Text('FOR ${bindLabel(r.agent).toUpperCase()}', style: VText.m(8.5)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('PRIMARY · SECONDARY', style: VText.m(7.5)),
            const SizedBox(height: 3),
            Row(mainAxisSize: MainAxisSize.min, children: [
              _cap(r.keys[0], onTap: () => _rebind(r, 0)),
              const SizedBox(width: 6),
              _cap(r.keys[1], onTap: () => _rebind(r, 1)),
            ]),
          ]),
        ]),
      );

  Future<void> _rebind(_Row r, int slot) async {
    final picked = await pickKey(context, title: '${_label(r)} · ${slot == 0 ? 'primary' : 'secondary'} key', current: r.keys[slot] ?? '');
    if (picked == null || !mounted) return;
    final scale = r.scales[slot] ?? r.scales.values.firstOrNull ?? 1;
    if (picked == '__reset') {
      widget.onEdit((g) => g.resetBinding(r.action, slot, axis: r.axis, agent: r.agent));
      return;
    }
    // Is the key used by something else (for every agent, or the same agent)?
    final clash = widget.settings.bindings.where((b) =>
        picked.isNotEmpty && b.key == picked && !(b.action == r.action && b.slot == slot && b.agent == r.agent) && (b.agent.isEmpty || r.agent.isEmpty || b.agent == r.agent)).toList();
    if (clash.isNotEmpty) {
      final c = clash.first;
      final what = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: VColors.panel,
          title: Text('${keyLabel(picked).toUpperCase()} IS ALREADY USED'),
          content: Text('It\'s the ${c.slot == 0 ? 'primary' : 'secondary'} key of "${bindLabel(c.action)}"${c.agent.isNotEmpty ? ' (for ${bindLabel(c.agent)})' : ''}.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
            TextButton(onPressed: () => Navigator.pop(context, 'both'), child: const Text('USE FOR BOTH')),
            FilledButton(onPressed: () => Navigator.pop(context, 'swap'), child: const Text('SWAP KEYS')),
          ],
        ),
      );
      if (what == null || !mounted) return;
      if (what == 'swap') {
        final old = r.keys[slot] ?? '';
        widget.onEdit((g) {
          g.bind(c.action, c.slot, old, axis: c.axis, agent: c.agent, scale: (c.raw['scale'] as num?)?.toDouble());
          g.bind(r.action, slot, picked, axis: r.axis, agent: r.agent, scale: scale);
        });
        return;
      }
    }
    widget.onEdit((g) => g.bind(r.action, slot, picked, axis: r.axis, agent: r.agent, scale: scale));
  }
}

/// Picks a key: press it (keyboard and mouse on a computer) or tap it in the
/// list. Returns the game's key name, '' to clear it, '__reset' for the default.
Future<String?> pickKey(BuildContext context, {required String title, required String current}) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.panel,
      builder: (context) => _KeyPicker(title: title, current: current),
    );

class _KeyPicker extends StatefulWidget {
  const _KeyPicker({required this.title, required this.current});
  final String title, current;
  @override
  State<_KeyPicker> createState() => _KeyPickerState();
}

class _KeyPickerState extends State<_KeyPicker> {
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  /// A pressed key → the game's name for it.
  static String? _gameKey(LogicalKeyboardKey k) {
    final label = k.keyLabel;
    if (RegExp(r'^[A-Z]$').hasMatch(label.toUpperCase()) && label.length == 1) return label.toUpperCase();
    const digits = ['Zero', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine'];
    if (RegExp(r'^[0-9]$').hasMatch(label)) return digits[int.parse(label)];
    if (RegExp(r'^F([1-9]|1[0-2])$').hasMatch(label)) return label;
    final map = {
      LogicalKeyboardKey.space: 'SpaceBar',
      LogicalKeyboardKey.shiftLeft: 'LeftShift',
      LogicalKeyboardKey.shiftRight: 'RightShift',
      LogicalKeyboardKey.controlLeft: 'LeftControl',
      LogicalKeyboardKey.controlRight: 'RightControl',
      LogicalKeyboardKey.altLeft: 'LeftAlt',
      LogicalKeyboardKey.altRight: 'RightAlt',
      LogicalKeyboardKey.tab: 'Tab',
      LogicalKeyboardKey.capsLock: 'CapsLock',
      LogicalKeyboardKey.enter: 'Enter',
      LogicalKeyboardKey.backspace: 'BackSpace',
      LogicalKeyboardKey.backquote: 'Tilde',
      LogicalKeyboardKey.arrowUp: 'Up',
      LogicalKeyboardKey.arrowDown: 'Down',
      LogicalKeyboardKey.arrowLeft: 'Left',
      LogicalKeyboardKey.arrowRight: 'Right',
      LogicalKeyboardKey.insert: 'Insert',
      LogicalKeyboardKey.delete: 'Delete',
      LogicalKeyboardKey.home: 'Home',
      LogicalKeyboardKey.end: 'End',
      LogicalKeyboardKey.pageUp: 'PageUp',
      LogicalKeyboardKey.pageDown: 'PageDown',
      LogicalKeyboardKey.comma: 'Comma',
      LogicalKeyboardKey.period: 'Period',
      LogicalKeyboardKey.slash: 'Slash',
      LogicalKeyboardKey.semicolon: 'Semicolon',
      LogicalKeyboardKey.quote: 'Apostrophe',
      LogicalKeyboardKey.bracketLeft: 'LeftBracket',
      LogicalKeyboardKey.bracketRight: 'RightBracket',
      LogicalKeyboardKey.minus: 'Hyphen',
      LogicalKeyboardKey.equal: 'Equals',
      LogicalKeyboardKey.backslash: 'Backslash',
    };
    return map[k];
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: focus,
      autofocus: true,
      onKeyEvent: (node, e) {
        if (e is! KeyDownEvent) return KeyEventResult.ignored;
        if (e.logicalKey == LogicalKeyboardKey.escape) return KeyEventResult.ignored;
        final k = _gameKey(e.logicalKey);
        if (k != null) Navigator.pop(context, k);
        return k != null ? KeyEventResult.handled : KeyEventResult.ignored;
      },
      child: Listener(
        onPointerDown: (e) {
          // Mouse 4 and 5 (back / forward buttons) pressed on the sheet.
          if (e.buttons == kBackMouseButton) Navigator.pop(context, 'ThumbMouseButton');
          if (e.buttons == kForwardMouseButton) Navigator.pop(context, 'ThumbMouseButton2');
        },
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          builder: (context, sc) => ListView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 16, 16, 30), children: [
            Text(widget.title.toUpperCase(), style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            Muted('Now: ${widget.current.isEmpty || widget.current == 'None' ? 'none' : keyLabel(widget.current)}. On a computer, just press the key (Mouse 4 and 5 too); or pick it below.', size: 12),
            const SizedBox(height: 10),
            Row(children: [
              OutlinedButton.icon(onPressed: () => Navigator.pop(context, ''), icon: const Icon(Icons.backspace_outlined, size: 16), label: const Text('CLEAR')),
              const SizedBox(width: 8),
              OutlinedButton.icon(onPressed: () => Navigator.pop(context, '__reset'), icon: const Icon(Icons.restart_alt, size: 16), label: const Text('GAME DEFAULT')),
            ]),
            for (final (name, keys) in kKeyPickerRows) ...[
              const SizedBox(height: 14),
              Text(name.toUpperCase(), style: VText.m(9)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final k in keys)
                  ChoiceChip(
                    label: Text(keyLabel(k)),
                    selected: k == widget.current,
                    showCheckmark: false,
                    onSelected: (_) => Navigator.pop(context, k),
                  ),
              ]),
            ],
          ]),
        ),
      ),
    );
  }
}
