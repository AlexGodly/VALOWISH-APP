// 12.0: graphics quality. VALORANT keeps graphics on the PC (GameUserSettings.ini),
// not on the Riot account, so the Windows app changes them on that PC; other
// devices explain where they live.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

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
    if (!_windows) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          header,
          const SizedBox(height: 8),
          box(const [
            Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Muted('VALORANT keeps graphics settings on your PC, not on your Riot account. Open VALOWISH on that Windows PC to change them there.', size: 12),
            ),
          ]),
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
      ]),
    );
  }
}
