// 13.0: graphics presets are kept with your VALOWISH account, so you can make
// and pick them on any device (a phone too) and the Windows app applies them.
// 12.0: graphics quality. VALORANT keeps graphics on the PC (GameUserSettings.ini),
// not on the Riot account, so the Windows app changes them on that PC; other
// devices explain where they live.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/json_util.dart';
import 'theme.dart';
import 'widgets.dart';

class _Ini {
  _Ini(this.file, this.lines);
  final File file;
  final List<String> lines;

  /// Values of one [section], in file order.
  Map<String, String> section(String name) {
    final out = <String, String>{};
    var inside = false;
    for (final l in lines) {
      final t = l.trim();
      if (t.startsWith('[')) {
        inside = t == '[$name]';
        continue;
      }
      if (!inside || !t.contains('=')) continue;
      final i = t.indexOf('=');
      out[t.substring(0, i)] = t.substring(i + 1);
    }
    return out;
  }

  /// Sets [key] in [sectionName], adding the key (and the section) if missing.
  void put(String sectionName, String key, String value) {
    var inside = false, sectionAt = -1;
    for (var i = 0; i < lines.length; i++) {
      final t = lines[i].trim();
      if (t.startsWith('[')) {
        if (inside) {
          lines.insert(i, '$key=$value');
          return;
        }
        inside = t == '[$sectionName]';
        if (inside) sectionAt = i;
        continue;
      }
      if (inside && t.startsWith('$key=')) {
        lines[i] = '$key=$value';
        return;
      }
    }
    if (sectionAt >= 0) {
      lines.add('$key=$value');
    } else {
      lines
        ..add('')
        ..add('[$sectionName]')
        ..add('$key=$value');
    }
  }

  void set(String sectionName, String key, String value) {
    var inside = false;
    for (var i = 0; i < lines.length; i++) {
      final t = lines[i].trim();
      if (t.startsWith('[')) {
        inside = t == '[$sectionName]';
        continue;
      }
      if (inside && t.startsWith('$key=')) {
        lines[i] = '$key=$value';
        return;
      }
    }
  }
}

class GraphicsSection extends StatefulWidget {
  const GraphicsSection({super.key});
  @override
  State<GraphicsSection> createState() => _GraphicsSectionState();
}

class _GraphicsSectionState extends State<GraphicsSection> {
  _Ini? ini;
  String? error;
  bool changed = false;

  static const _groups = 'ScalabilityGroups';
  static const _user = '/Script/ShooterGame.ShooterGameUserSettings';

  bool get _windows => !kIsWeb && Platform.isWindows;

  @override
  void initState() {
    super.initState();
    if (_windows) _load();
  }

  Future<void> _load() async {
    try {
      final base = Directory('${Platform.environment['LOCALAPPDATA'] ?? ''}\\VALORANT\\Saved\\Config');
      if (!await base.exists()) {
        setState(() => error = 'VALORANT\'s settings folder isn\'t on this PC.');
        return;
      }
      File? newest;
      await for (final e in base.list(recursive: true)) {
        if (e is File && e.path.toLowerCase().endsWith('windows\\gameusersettings.ini')) {
          if (newest == null || (await e.lastModified()).isAfter(await newest.lastModified())) newest = e;
        }
      }
      if (newest == null) {
        setState(() => error = 'No graphics settings found. Start VALORANT once on this PC.');
        return;
      }
      final lines = await newest.readAsLines();
      setState(() => ini = _Ini(newest!, lines));
      // A preset sent from another device: offer it right away.
      if (!mounted) return;
      final s = AppScope.of(context);
      final p = _list(s).where((x) => x['id'] == _pending['id']).firstOrNull;
      if (p != null) await _applyHere(p, fromPhone: true);
    } catch (e) {
      setState(() => error = 'Couldn\'t read the graphics settings: $e');
    }
  }

  Future<void> _save() async {
    final i = ini;
    if (i == null) return;
    final ok = await confirm(context,
        title: 'SAVE GRAPHICS SETTINGS?',
        ok: 'SAVE',
        message: 'Close VALORANT first: it rewrites this file when it closes. A copy of the current file is kept next to it (.valowish-backup).');
    if (!ok) return;
    try {
      await i.file.copy('${i.file.path}.valowish-backup');
      await i.file.writeAsString('${i.lines.join('\r\n')}\r\n');
      setState(() => changed = false);
      if (mounted) toast(context, 'Graphics settings saved on this PC');
    } catch (e) {
      if (mounted) toast(context, 'Couldn\'t save: $e');
    }
  }

  String _label(String k) {
    const names = {
      'sg.ResolutionQuality': 'Resolution scale',
      'sg.ViewDistanceQuality': 'View distance',
      'sg.AntiAliasingQuality': 'Anti-aliasing',
      'sg.ShadowQuality': 'Shadows',
      'sg.PostProcessQuality': 'Post-processing',
      'sg.TextureQuality': 'Texture quality',
      'sg.EffectsQuality': 'Effects / material quality',
      'sg.FoliageQuality': 'Foliage',
      'sg.ShadingQuality': 'Shading / detail quality',
      'bUseVSync': 'Vertical sync',
      'bUseDynamicResolution': 'Dynamic resolution',
      'FrameRateLimit': 'Frame rate limit',
    };
    if (names.containsKey(k)) return names[k]!;
    final s = k.replaceFirst(RegExp(r'^(sg\.|b(?=[A-Z]))'), '').replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' ');
    return s.isEmpty ? k : s[0].toUpperCase() + s.substring(1).toLowerCase();
  }

  @override
  Widget build(BuildContext context) {
    final header = Row(children: [
      const Icon(Icons.desktop_windows_outlined, size: 20, color: VColors.red),
      const SizedBox(width: 8),
      Expanded(child: Text('Graphics quality', style: VText.d(22, weight: FontWeight.w900))),
      if (changed) FilledButton(onPressed: _save, child: const Text('SAVE ON THIS PC')),
    ]);
    Widget box(List<Widget> c) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: c),
        );
    final presets = _presets(context);
    if (!_windows) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          header,
          const SizedBox(height: 8),
          box(const [
            Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Muted('VALORANT keeps graphics settings on your PC, not on your Riot account. Make presets here and send one to your PC: open Game settings in the VALOWISH Windows app there and it offers to apply it.', size: 12),
            ),
          ]),
          const SizedBox(height: 10),
          presets,
        ]),
      );
    }
    final i = ini;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        header,
        const SizedBox(height: 8),
        if (i == null)
          box([Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Muted(error ?? 'Reading this PC\'s settings…', size: 12))])
        else
          box([
            for (final e in i.section(_groups).entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(_label(e.key), style: VText.b(14, weight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [ButtonSegment(value: '0', label: Text('Low')), ButtonSegment(value: '1', label: Text('Medium')), ButtonSegment(value: '2', label: Text('High')), ButtonSegment(value: '3', label: Text('Epic'))],
                    selected: {e.value.trim()},
                    emptySelectionAllowed: true,
                    onSelectionChanged: (v) => setState(() {
                      if (v.isEmpty) return;
                      i.set(_groups, e.key, v.first);
                      changed = true;
                    }),
                  ),
                ]),
              ),
            for (final e in i.section(_user).entries.where((e) => e.value == 'True' || e.value == 'False'))
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: e.value == 'True',
                onChanged: (v) => setState(() {
                  i.set(_user, e.key, v ? 'True' : 'False');
                  changed = true;
                }),
                title: Text(_label(e.key), style: VText.b(14, weight: FontWeight.w700)),
              ),
            const SizedBox(height: 4),
            Muted('From ${i.file.path}', size: 10),
          ]),
        const SizedBox(height: 10),
        presets,
      ]),
    );
  }

  // ------------------------------------------------ 13.0 presets

  static const _groupKeys = ['sg.ResolutionQuality', 'sg.ViewDistanceQuality', 'sg.AntiAliasingQuality', 'sg.ShadowQuality', 'sg.PostProcessQuality', 'sg.TextureQuality', 'sg.EffectsQuality', 'sg.FoliageQuality', 'sg.ShadingQuality'];
  static const _boolKeys = ['bUseVSync', 'bUseDynamicResolution'];
  static const _levels = ['Low', 'Medium', 'High', 'Epic'];
  static Map<String, dynamic> _starter(String name, String level) => {
        'id': '${DateTime.now().microsecondsSinceEpoch}',
        'name': name,
        'groups': {for (final k in _groupKeys) k: level},
        'user': {'bUseVSync': 'False', 'bUseDynamicResolution': 'False'},
        'at': DateTime.now().toUtc().toIso8601String(),
      };

  List<Map<String, dynamic>> _list(AppScope s) => [for (final x in asList(s.data.root['graphicsPresets'])) if (x is Map) Map<String, dynamic>.from(x)];
  void _setList(AppScope s, List<Map<String, dynamic>> l) {
    s.data.root['graphicsPresets'] = l;
    s.data.save();
    setState(() {});
  }

  Map<String, dynamic> get _pending => asMap(AppScope.of(context).data.root['graphicsSend']);

  /// The preset as the current settings file shows it.
  Map<String, dynamic>? _fromIni(String name) {
    final i = ini;
    if (i == null) return null;
    final g = i.section(_groups), u = i.section(_user);
    return {
      ..._starter(name, '2'),
      'groups': {for (final k in g.keys) k: g[k]!.trim()},
      'user': {for (final e in u.entries) if (e.value == 'True' || e.value == 'False') e.key: e.value},
    };
  }

  Future<void> _applyHere(Map<String, dynamic> p, {bool fromPhone = false}) async {
    final i = ini;
    if (i == null) return;
    final ok = await confirm(context,
        title: 'APPLY "${'${p['name']}'.toUpperCase()}"?',
        ok: 'APPLY AND SAVE',
        message: '${fromPhone ? 'Sent from another device. ' : ''}Close VALORANT first: it rewrites its settings when it closes. A copy of the current file is kept next to it (.valowish-backup).');
    if (!ok || !mounted) return;
    asMap(p['groups']).forEach((k, v) => i.put(_groups, k, '$v'));
    asMap(p['user']).forEach((k, v) => i.put(_user, k, '$v'));
    try {
      await i.file.copy('${i.file.path}.valowish-backup');
      await i.file.writeAsString('${i.lines.join('\r\n')}\r\n');
      final s = AppScope.of(context);
      if ('${_pending['id']}' == '${p['id']}') {
        s.data.root.remove('graphicsSend');
        s.data.save();
      }
      setState(() => changed = false);
      if (mounted) toast(context, '"${p['name']}" applied on this PC');
    } catch (e) {
      if (mounted) toast(context, 'Couldn\'t apply: $e');
    }
  }

  Future<void> _editPreset(Map<String, dynamic>? old) async {
    final s = AppScope.of(context);
    final p = old == null ? _starter('', '2') : {...old, 'groups': {...asMap(old['groups'])}, 'user': {...asMap(old['user'])}};
    final name = TextEditingController(text: '${p['name'] ?? ''}');
    final r = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      builder: (c) => StatefulBuilder(builder: (c, setS) {
        final g = p['groups'] as Map<String, dynamic>, u = p['user'] as Map<String, dynamic>;
        final keys = {..._groupKeys, ...g.keys}.toList();
        return FractionallySizedBox(
          heightFactor: 0.92,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(child: Text(old == null ? 'NEW PRESET' : 'EDIT PRESET', style: VText.d(22, weight: FontWeight.w900))),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('SAVE')),
            ]),
            const SizedBox(height: 10),
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Competitive, Max FPS, Laptop')),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              const Text('Set all to'),
              for (var l = 0; l < 4; l++)
                ActionChip(label: Text(_levels[l]), onPressed: () => setS(() => keys.forEach((k) => g[k] = '$l'))),
            ]),
            for (final k in keys)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(_label(k), style: VText.b(14, weight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [for (var l = 0; l < 4; l++) ButtonSegment(value: '$l', label: Text(_levels[l]))],
                    selected: {'${g[k] ?? '2'}'},
                    onSelectionChanged: (v) => setS(() => g[k] = v.first),
                  ),
                ]),
              ),
            for (final k in {..._boolKeys, ...u.keys})
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: '${u[k]}' == 'True',
                onChanged: (v) => setS(() => u[k] = v ? 'True' : 'False'),
                title: Text(_label(k), style: VText.b(14, weight: FontWeight.w700)),
              ),
          ]),
        );
      }),
    );
    final n = name.text.trim();
    name.dispose();
    if (r != true || !mounted) return;
    p['name'] = n.isEmpty ? 'Preset' : n;
    p['at'] = DateTime.now().toUtc().toIso8601String();
    final l = _list(s);
    final at = l.indexWhere((x) => x['id'] == p['id']);
    if (at >= 0) {
      l[at] = p;
    } else {
      l.add(p);
    }
    _setList(s, l);
  }

  Widget _presets(BuildContext context) {
    final s = AppScope.of(context);
    final list = _list(s);
    final pend = _pending;
    final pendPreset = list.where((x) => x['id'] == pend['id']).firstOrNull;
    String summary(Map<String, dynamic> p) {
      final g = asMap(p['groups']).values.map((v) => int.tryParse('$v') ?? 0).toList();
      if (g.isEmpty) return 'Empty';
      final same = g.every((v) => v == g.first);
      final avg = g.reduce((a, b) => a + b) / g.length;
      return '${same ? 'All ${_levels[g.first.clamp(0, 3)]}' : 'Mostly ${_levels[avg.round().clamp(0, 3)]}'} · VSync ${'${asMap(p['user'])['bUseVSync']}' == 'True' ? 'on' : 'off'}';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('Presets', style: VText.d(20, weight: FontWeight.w900))),
        if (_windows && ini != null)
          TextButton.icon(
            onPressed: () async {
              final n = await askText(context, title: 'SAVE THIS PC\'S SETTINGS AS', hint: 'e.g. Competitive');
              if (n == null || n.trim().isEmpty || !context.mounted) return;
              final p = _fromIni(n.trim());
              if (p != null) _setList(s, [..._list(s), p]);
            },
            icon: const Icon(Icons.save_alt, size: 18),
            label: const Text('SAVE CURRENT'),
          ),
        IconButton.filledTonal(tooltip: 'New preset', icon: const Icon(Icons.add), onPressed: () => _editPreset(null)),
      ]),
      if (pendPreset != null)
        Container(
          margin: const EdgeInsets.only(top: 6, bottom: 4),
          padding: const EdgeInsets.all(12),
          decoration: ShapeDecoration(color: VColors.red.withValues(alpha: 0.12), shape: cutShape(cut: 8, side: BorderSide(color: VColors.red.withValues(alpha: 0.5)))),
          child: Row(children: [
            const Icon(Icons.send_to_mobile_outlined, color: VColors.red),
            const SizedBox(width: 10),
            Expanded(child: Text(_windows ? '"${pendPreset['name']}" was sent to this PC.' : '"${pendPreset['name']}" is waiting for your Windows PC.', style: VText.b(13, weight: FontWeight.w700))),
            if (_windows && ini != null) FilledButton(onPressed: () => _applyHere(pendPreset, fromPhone: true), child: const Text('APPLY')),
            TextButton(
              onPressed: () {
                s.data.root.remove('graphicsSend');
                s.data.save();
                setState(() {});
              },
              child: const Text('CANCEL'),
            ),
          ]),
        ),
      const SizedBox(height: 6),
      if (list.isEmpty)
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Muted('No presets yet. Start from one of these, or make your own.', size: 12),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (n, l) in const [('Max FPS', '0'), ('Balanced', '1'), ('Best looking', '3')])
              OutlinedButton(onPressed: () => _setList(s, [..._list(s), _starter(n, l)]), child: Text('+ $n')),
          ]),
        ])
      else
        for (final p in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: VColors.panel,
              shape: cutShape(cut: 10, side: BorderSide(color: p['id'] == pend['id'] ? VColors.red : VColors.line)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Row(children: [
                  const Icon(Icons.tune, color: VColors.red),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${p['name']}', style: VText.b(15, weight: FontWeight.w800)),
                      Text(summary(p), style: VText.b(12, color: VColors.muted)),
                    ]),
                  ),
                  if (_windows && ini != null)
                    FilledButton.tonal(onPressed: () => _applyHere(p), child: const Text('APPLY'))
                  else
                    FilledButton.tonalIcon(
                      onPressed: () {
                        s.data.root['graphicsSend'] = {'id': p['id'], 'at': DateTime.now().toUtc().toIso8601String()};
                        s.data.save();
                        setState(() {});
                        toast(context, 'Sent. Open Game settings in VALOWISH on your PC to apply it.');
                      },
                      icon: const Icon(Icons.send, size: 16),
                      label: const Text('SEND TO PC'),
                    ),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'edit') _editPreset(p);
                      if (v == 'copy') _setList(s, [..._list(s), {...p, 'id': '${DateTime.now().microsecondsSinceEpoch}', 'name': '${p['name']} (copy)'}]);
                      if (v == 'delete') _setList(s, [for (final x in _list(s)) if (x['id'] != p['id']) x]);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'copy', child: Text('Duplicate')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                ]),
              ),
            ),
          ),
    ]);
  }
}
