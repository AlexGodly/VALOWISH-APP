// 12.0: the crosshair editor. Same tabs and values as VALORANT's crosshair
// settings (General, Primary, ADS, Sniper), with a live preview on in-game
// backgrounds, zoom, and a preview while moving or firing.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../data/crosshair.dart';
import '../data/crosshair_library.dart';
import 'crosshair_apply.dart';
import 'crosshair_view.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> openCrosshairEditor(BuildContext context, {required String name, required String code, SavedCrosshair? saved, String source = ''}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CrosshairEditor(name: name, code: code, saved: saved, source: source)));

class CrosshairEditor extends StatefulWidget {
  const CrosshairEditor({super.key, required this.name, required this.code, this.saved, this.source = ''});
  final String name, code, source;
  /// When it's one of yours: saving updates it.
  final SavedCrosshair? saved;
  @override
  State<CrosshairEditor> createState() => _CrosshairEditorState();
}

class _CrosshairEditorState extends State<CrosshairEditor> {
  late Crosshair x = Crosshair.tryParse(widget.code) ?? Crosshair.standard();
  late String name = widget.name;
  late final String startCode = x.code;
  String tab = 'general';
  double zoom = 2;
  CrossState state = CrossState.still;

  bool get changed => x.code != startCode || name != widget.name;

  void _edit(VoidCallback f) => setState(f);

  CrossMode get _mode => switch (tab) { 'ads' => CrossMode.ads, 'sniper' => CrossMode.sniper, _ => CrossMode.primary };

  Future<void> _save() async {
    final lib = CrosshairLibrary(AppScope.of(context).data);
    final saved = widget.saved;
    if (saved != null) {
      saved.name = name;
      saved.code = x.code;
      lib.update(saved);
      toast(context, 'Saved');
    } else {
      lib.add(name, x.code, source: widget.source);
      toast(context, '"$name" is in your library');
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _import() async {
    final clip = (await Clipboard.getData('text/plain'))?.text ?? '';
    if (!mounted) return;
    final t = await askText(context, title: 'IMPORT A CROSSHAIR CODE', initial: Crosshair.isCode(clip) ? clip.trim() : '', hint: '0;P;c;5;h;0;0l;4;0o;2;0a;1;0f;0;1b;0');
    if (t == null || !mounted) return;
    final y = Crosshair.tryParse(t);
    if (y == null) return toast(context, 'That isn\'t a VALORANT crosshair code');
    _edit(() => x = y);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return PopScope(
      canPop: !changed,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (await confirm(context, title: 'LEAVE WITHOUT SAVING?', message: 'Your changes to this crosshair are lost.', ok: 'LEAVE', danger: true)) {
          if (context.mounted) Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: GestureDetector(
            onTap: () async {
              final n = await askText(context, title: 'RENAME', initial: name);
              if (n != null && n.trim().isNotEmpty) _edit(() => name = n.trim());
            },
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(name.toUpperCase(), overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 6),
              const Icon(Icons.edit_outlined, size: 16, color: VColors.muted),
            ]),
          ),
          actions: [
            IconButton(
              tooltip: 'Rename',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final n = await askText(context, title: 'RENAME', initial: name);
                if (n != null && n.trim().isNotEmpty) _edit(() => name = n.trim());
              },
            ),
            if (widget.saved != null)
              IconButton(
                tooltip: 'Delete from your library',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (!await confirm(context, title: 'DELETE "${name.toUpperCase()}"?', message: 'It\'s removed from your library. Crosshairs already in the game stay there.', ok: 'DELETE', danger: true)) return;
                  if (!context.mounted) return;
                  CrosshairLibrary(s.data).remove([widget.saved!.id]);
                  Navigator.pop(context);
                },
              ),
          ],
        ),
        body: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth > 900;
          final preview = _preview();
          final controls = _controls();
          if (wide) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: box.maxWidth * 0.48, child: ListView(padding: const EdgeInsets.all(16), children: [preview])),
              Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(8, 16, 16, 120), children: controls)),
            ]);
          }
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [preview, const SizedBox(height: 14), ...controls]);
        }),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: x.code));
                    toast(context, 'Code copied. Paste it in VALORANT: Settings › Crosshair › Import');
                  },
                  icon: const Icon(Icons.copy, size: 18),
                  label: const Text('COPY CODE'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.check, size: 18),
                  label: Text(widget.saved != null ? 'SAVE' : 'SAVE TO LIBRARY'),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _round(IconData? icon, String tip, bool on, VoidCallback tap, {String? text}) => Tooltip(
        message: tip,
        child: Material(
          color: on ? VColors.red : Colors.black.withValues(alpha: 0.55),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: tap,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(child: text != null ? Text(text, style: VText.d(18, weight: FontWeight.w900)) : Icon(icon, size: 20, color: Colors.white)),
            ),
          ),
        ),
      );

  Widget _preview() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(
          aspectRatio: 16 / 10,
          child: Stack(fit: StackFit.expand, children: [
            GestureDetector(
              onLongPressStart: (_) => setState(() => state = CrossState.firing),
              onLongPressEnd: (_) => setState(() => state = CrossState.still),
              child: CrosshairView(crosshair: x, mode: _mode, state: state, zoom: zoom, radius: 14),
            ),
            Positioned(
              left: 10,
              bottom: 10,
              child: Row(children: [
                _round(Icons.mouse_outlined, 'Preview while firing', state == CrossState.firing, () => setState(() => state = state == CrossState.firing ? CrossState.still : CrossState.firing)),
                const SizedBox(width: 8),
                _round(null, 'Preview while moving', state == CrossState.moving, () => setState(() => state = state == CrossState.moving ? CrossState.still : CrossState.moving), text: 'W'),
                if (x.advanced) ...[
                  const SizedBox(width: 8),
                  _round(Icons.center_focus_strong_outlined, 'Preview aiming down sights', tab == 'ads', () => setState(() => tab = tab == 'ads' ? 'primary' : 'ads')),
                  const SizedBox(width: 8),
                  _round(Icons.adjust, 'Preview the sniper scope', tab == 'sniper', () => setState(() => tab = tab == 'sniper' ? 'primary' : 'sniper')),
                ],
              ]),
            ),
            Positioned(
              right: 10,
              bottom: 10,
              child: Material(
                color: Colors.black.withValues(alpha: 0.55),
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => setState(() => zoom = zoom == 1 ? 2 : zoom == 2 ? 4 : 1),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.zoom_in, size: 20, color: Colors.white),
                      const SizedBox(width: 6),
                      Text('×${zoom.toInt()}', style: VText.d(18, weight: FontWeight.w900)),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        const CrossBackgroundStrip(height: 52),
        const SizedBox(height: 4),
        const Muted('×1 is the real size at 1080p. Hold the preview to see it while firing.', size: 11),
      ]);

  List<Widget> _controls() {
    final showAds = x.advanced;
    return [
      CutTabs(
        tabs: [('general', 'General'), ('primary', 'Primary'), if (showAds) ('ads', 'ADS'), if (showAds) ('sniper', 'Sniper')],
        value: !showAds && (tab == 'ads' || tab == 'sniper') ? 'general' : tab,
        onChanged: (v) => setState(() => tab = v),
      ),
      const SizedBox(height: 12),
      ...switch (tab) {
        'primary' => _style(x.primary),
        'ads' when showAds => [
            _switch('Copy primary crosshair', 'Use the same crosshair when aiming down sights', x.adsUsesPrimary, (v) => _edit(() {
                  x.adsUsesPrimary = v;
                  if (!v) x.ads = x.primary.copy();
                })),
            if (!x.adsUsesPrimary) ..._style(x.ads),
          ],
        'sniper' when showAds => _sniper(),
        _ => _general(),
      },
    ];
  }

  // ------------------------------------------------------------------ tabs

  List<Widget> _general() => [
        _group('Crosshair code', [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SelectableText(x.code, style: VText.m(12, color: VColors.text, spacing: 0.4)),
          ),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: _import, icon: const Icon(Icons.input, size: 16), label: const Text('IMPORT CODE')),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: x.code));
                toast(context, 'Code copied. Paste it in VALORANT: Settings › Crosshair › Import');
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('COPY CODE'),
            ),
            OutlinedButton.icon(onPressed: () => Share.share('$name · VALORANT crosshair\n${x.code}'), icon: const Icon(Icons.ios_share, size: 16), label: const Text('SHARE')),
            TextButton.icon(
              onPressed: () async {
                if (await confirm(context, title: 'RESET TO DEFAULT?', message: 'Every setting goes back to VALORANT\'s default crosshair.', ok: 'RESET')) _edit(() => x = Crosshair.standard());
              },
              icon: const Icon(Icons.restart_alt, size: 16),
              label: const Text('RESET'),
            ),
          ]),
        ]),
        if (AppScope.of(context).riot.accounts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Material(
              color: VColors.panel,
              shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () => applyCrosshair(context, name, x),
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: VColors.red.withValues(alpha: 0.18), shape: BoxShape.circle),
                  child: const Icon(Icons.tune, color: VColors.red, size: 20),
                ),
                title: Text('Apply to my account', style: VText.b(15, weight: FontWeight.w800)),
                subtitle: const Text('Puts it in the game and uses it. Your settings are backed up first.'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: VColors.gold.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(4)),
                    child: Text('BETA', style: VText.m(9, color: VColors.gold)),
                  ),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            ),
          ),
        _group('Options', [
          _switch('Use advanced options', 'Separate ADS and sniper crosshairs', x.advanced, (v) => _edit(() => x.advanced = v)),
          _switch('Show spectated player\'s crosshair', null, x.showSpectated, (v) => _edit(() => x.showSpectated = v)),
          _switch('Fade crosshair with firing error', null, x.fadeWithFiring, (v) => _edit(() => x.fadeWithFiring = v)),
          _switch('Override all primary crosshairs with mine', null, x.overrideAllPrimary, (v) => _edit(() => x.overrideAllPrimary = v)),
        ]),
      ];

  List<Widget> _style(CrossStyle st) => [
        _group('Crosshair', [
          _colorRow(st.color, st.customColor, (i) => _edit(() => st.color = i), (hex) => _edit(() {
                st.color = 8;
                st.customColor = hex;
              })),
          _switch('Outlines', null, st.outlines, (v) => _edit(() => st.outlines = v)),
          _value('Outline opacity', st.outlineOpacity, 0, 1, 0.001, (v) => _edit(() => st.outlineOpacity = v), decimals: 3, enabled: st.outlines),
          _value('Outline thickness', st.outlineThickness, 1, 6, 1, (v) => _edit(() => st.outlineThickness = v), enabled: st.outlines),
          _switch('Center dot', null, st.dot, (v) => _edit(() => st.dot = v)),
          _value('Center dot opacity', st.dotOpacity, 0, 1, 0.001, (v) => _edit(() => st.dotOpacity = v), decimals: 3, enabled: st.dot),
          _value('Center dot thickness', st.dotThickness, 1, 6, 1, (v) => _edit(() => st.dotThickness = v), enabled: st.dot),
          _switch('Override firing error offset with crosshair offset', null, st.overrideFiringOffset, (v) => _edit(() => st.overrideFiringOffset = v)),
        ]),
        _lines('Inner lines', st.inner),
        _lines('Outer lines', st.outer),
      ];

  Widget _lines(String title, CrossLines l) => _group(title, [
        _switch('Show $title'.replaceFirst('Show Inner', 'Show inner').replaceFirst('Show Outer', 'Show outer'), null, l.show, (v) => _edit(() => l.show = v)),
        _value('Opacity', l.opacity, 0, 1, 0.001, (v) => _edit(() => l.opacity = v), decimals: 3, enabled: l.show),
        _value('Length', l.length, 0, 20, 1, (v) => _edit(() => l.length = v), enabled: l.show),
        _switch('Set vertical length separately', null, l.separateVertical, l.show ? (v) => _edit(() {
              l.separateVertical = v;
              if (v) l.vertical = l.length;
            }) : null),
        _value('Vertical length', l.verticalLength, 0, 20, 1, (v) => _edit(() => l.vertical = v), enabled: l.show && l.separateVertical),
        _value('Thickness', l.thickness, 0, 10, 1, (v) => _edit(() => l.thickness = v), enabled: l.show),
        _value('Offset', l.offset, 0, 40, 1, (v) => _edit(() => l.offset = v), enabled: l.show),
        _switch('Movement error', null, l.movementError, l.show ? (v) => _edit(() => l.movementError = v) : null),
        _value('Movement error multiplier', l.movementMultiplier, 0, 3, 0.001, (v) => _edit(() => l.movementMultiplier = v), decimals: 3, enabled: l.show && l.movementError),
        _switch('Firing error', null, l.firingError, l.show ? (v) => _edit(() => l.firingError = v) : null),
        _value('Firing error multiplier', l.firingMultiplier, 0, 3, 0.001, (v) => _edit(() => l.firingMultiplier = v), decimals: 3, enabled: l.show && l.firingError),
      ]);

  List<Widget> _sniper() => [
        _group('Sniper scope center dot', [
          _colorRow(x.sniper.color, x.sniper.customColor, (i) => _edit(() => x.sniper.color = i), (hex) => _edit(() {
                x.sniper.color = 8;
                x.sniper.customColor = hex;
              })),
          _switch('Center dot', null, x.sniper.show, (v) => _edit(() => x.sniper.show = v)),
          _value('Center dot opacity', x.sniper.opacity, 0, 1, 0.001, (v) => _edit(() => x.sniper.opacity = v), decimals: 3, enabled: x.sniper.show),
          _value('Center dot thickness', x.sniper.thickness, 0, 4, 0.001, (v) => _edit(() => x.sniper.thickness = v), decimals: 3, enabled: x.sniper.show),
        ]),
      ];

  // ------------------------------------------------------------------ pieces

  Widget _group(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title.toUpperCase(), style: VText.m(10)),
            const SizedBox(height: 4),
            ...children,
          ]),
        ),
      );

  static const _icons = <String, IconData>{
    'Use advanced options': Icons.tune,
    'Show spectated player\'s crosshair': Icons.visibility_outlined,
    'Fade crosshair with firing error': Icons.water_drop_outlined,
    'Override all primary crosshairs with mine': Icons.layers_outlined,
    'Outlines': Icons.crop_square,
    'Center dot': Icons.adjust,
    'Override firing error offset with crosshair offset': Icons.open_with,
    'Set vertical length separately': Icons.height,
    'Movement error': Icons.swap_horiz,
    'Firing error': Icons.flare,
    'Copy primary crosshair': Icons.content_copy,
  };

  Widget _switch(String label, String? sub, bool value, ValueChanged<bool>? on) {
    final icon = _icons[label] ?? (label.startsWith('Show') ? Icons.add : Icons.tune);
    final active = value && on != null;
    return Opacity(
      opacity: on == null ? 0.45 : 1,
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: value,
        onChanged: on,
        secondary: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: active ? VColors.red.withValues(alpha: 0.18) : VColors.raised, shape: BoxShape.circle),
          child: Icon(icon, size: 19, color: active ? VColors.red : VColors.muted),
        ),
        title: Text(label, style: VText.b(14, weight: FontWeight.w700)),
        subtitle: sub == null ? null : Text(sub, style: VText.b(12, color: VColors.muted)),
      ),
    );
  }

  Widget _value(String label, double v, double min, double max, double step, ValueChanged<double> on, {int decimals = 0, bool enabled = true}) =>
      ValueSlider(label: label, value: v, min: min, max: max, step: step, decimals: decimals, onChanged: on, enabled: enabled);

  Widget _colorRow(int index, String custom, ValueChanged<int> pick, ValueChanged<String> pickCustom) {
    Widget swatch(Color c, bool on, VoidCallback tap, {String? tip, Widget? child}) => Tooltip(
          message: tip ?? '',
          child: GestureDetector(
            onTap: tap,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: c,
                shape: BoxShape.circle,
                border: Border.all(color: on ? VColors.red : Colors.white24, width: on ? 3 : 1),
              ),
              child: child,
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Color · ${index < 8 ? kCrosshairColors[index].$1 : '#${custom.substring(0, 6)}'}', style: VText.b(14, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (i, c) in kCrosshairColors.indexed) swatch(Color(c.$2), index == i, () => pick(i), tip: c.$1),
          swatch(
            index == 8 ? Color((int.tryParse(custom.substring(0, 6), radix: 16) ?? 0xFFFFFF) | 0xFF000000) : VColors.panel2,
            index == 8,
            () async {
              final hex = await pickCustomColor(context, custom);
              if (hex != null) pickCustom(hex);
            },
            tip: 'Custom color',
            child: const Icon(Icons.palette_outlined, size: 18, color: Colors.white),
          ),
        ]),
      ]),
    );
  }
}

/// A value with a slider, − / + and a box to type it, like the game.
class ValueSlider extends StatefulWidget {
  const ValueSlider({super.key, required this.label, required this.value, required this.min, required this.max, required this.step, required this.onChanged, this.decimals = 0, this.enabled = true});
  final bool enabled;
  final String label;
  final double value, min, max, step;
  final int decimals;
  final ValueChanged<double> onChanged;
  @override
  State<ValueSlider> createState() => _ValueSliderState();
}

class _ValueSliderState extends State<ValueSlider> {
  late final ctrl = TextEditingController(text: _fmt(widget.value));
  final focus = FocusNode();

  String _fmt(double v) {
    if (widget.decimals == 0) return v.round().toString();
    var s = v.toStringAsFixed(widget.decimals);
    while (s.contains('.') && (s.endsWith('0') || s.endsWith('.'))) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  @override
  void didUpdateWidget(covariant ValueSlider old) {
    super.didUpdateWidget(old);
    if (!focus.hasFocus && _fmt(widget.value) != ctrl.text) ctrl.text = _fmt(widget.value);
  }

  @override
  void dispose() {
    ctrl.dispose();
    focus.dispose();
    super.dispose();
  }

  void _set(double v) {
    final c = v.clamp(widget.min, widget.max).toDouble();
    final r = widget.decimals == 0 ? c.roundToDouble() : double.parse(c.toStringAsFixed(widget.decimals));
    widget.onChanged(r);
  }

  @override
  Widget build(BuildContext context) {
    final big = widget.step >= 1 ? widget.step : (widget.max - widget.min) / 100;
    final en = widget.enabled;
    return Opacity(
      opacity: en ? 1 : 0.4,
      child: IgnorePointer(
        ignoring: !en,
        child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(widget.label, style: VText.b(13, weight: FontWeight.w600))),
          SizedBox(
            width: 74,
            height: 34,
            child: TextField(
              controller: ctrl,
              focusNode: focus,
              textAlign: TextAlign.center,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: VText.b(13, weight: FontWeight.w800),
              decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(vertical: 8)),
              onSubmitted: (t) {
                final v = double.tryParse(t.replaceAll(',', '.'));
                if (v != null) _set(v);
                ctrl.text = _fmt(widget.value);
              },
              onTapOutside: (_) {
                final v = double.tryParse(ctrl.text.replaceAll(',', '.'));
                if (v != null) _set(v);
                focus.unfocus();
              },
            ),
          ),
        ]),
        Row(children: [
          IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove, size: 18), onPressed: () => _set(widget.value - big)),
          Expanded(
            child: Slider(
              value: widget.value.clamp(widget.min, widget.max).toDouble(),
              min: widget.min,
              max: widget.max,
              divisions: widget.step >= 1 ? ((widget.max - widget.min) / widget.step).round() : null,
              onChanged: _set,
            ),
          ),
          IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.add, size: 18), onPressed: () => _set(widget.value + big)),
        ]),
      ]),
        ),
      ),
    );
  }
}

/// Picks a custom color (hue, saturation and brightness, or a typed hex). Returns RRGGBBAA.
Future<String?> pickCustomColor(BuildContext context, String start) {
  var c = HSVColor.fromColor(Color((int.tryParse(start.padRight(8, 'F').substring(0, 6), radix: 16) ?? 0xFFFFFF) | 0xFF000000));
  final hexCtrl = TextEditingController(text: start.substring(0, 6).toUpperCase());
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(builder: (context, setS) {
      void set(HSVColor n) => setS(() {
            c = n;
            hexCtrl.text = hexOf(n.toColor()).substring(0, 6);
          });
      Widget bar(String label, double v, double max, ValueChanged<double> on, List<Color> colors) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: VText.m(9)),
            Container(
              height: 10,
              margin: const EdgeInsets.symmetric(horizontal: 22),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), gradient: LinearGradient(colors: colors)),
            ),
            Slider(value: v, max: max, onChanged: on),
          ]);
      return AlertDialog(
        backgroundColor: VColors.panel,
        title: const Text('CUSTOM COLOR'),
        content: SizedBox(
          width: 340,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(height: 48, decoration: BoxDecoration(color: c.toColor(), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white24))),
            const SizedBox(height: 10),
            bar('HUE', c.hue, 360, (v) => set(c.withHue(v)), [for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor()]),
            bar('SATURATION', c.saturation, 1, (v) => set(c.withSaturation(v)), [c.withSaturation(0).toColor(), c.withSaturation(1).toColor()]),
            bar('BRIGHTNESS', c.value, 1, (v) => set(c.withValue(v)), [Colors.black, c.withValue(1).toColor()]),
            TextField(
              controller: hexCtrl,
              decoration: const InputDecoration(labelText: 'Hex (RRGGBB)', prefixText: '#'),
              onSubmitted: (t) {
                final v = int.tryParse(t.replaceAll('#', ''), radix: 16);
                if (v != null && t.replaceAll('#', '').length == 6) set(HSVColor.fromColor(Color(v | 0xFF000000)));
              },
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
          FilledButton(
            onPressed: () {
              final t = hexCtrl.text.replaceAll('#', '');
              final v = int.tryParse(t, radix: 16);
              final color = v != null && t.length == 6 ? Color(v | 0xFF000000) : c.toColor();
              Navigator.pop(context, hexOf(color));
            },
            child: const Text('USE'),
          ),
        ],
      );
    }),
  );
}
