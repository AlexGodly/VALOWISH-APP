// VALOWISH 33.0: Settings › App › Theme.
import 'package:flutter/material.dart';

import '../data/store_prefs.dart';
import 'look.dart';
import 'theme.dart';
import 'widgets.dart';

class LookPicker extends StatelessWidget {
  const LookPicker({super.key});

  void _pick(String id) {
    StorePrefs.instance.put('look.theme', id);
    Look.backToSettings = Look.resolve(id) != Look.now;
    Look.use(id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: StorePrefs.instance,
        builder: (context, _) {
          final on = StorePrefs.instance.get<String>('look.theme');
          return LayoutBuilder(builder: (context, box) {
            final cols = box.maxWidth >= 640 ? 5 : box.maxWidth >= 420 ? 3 : 2;
            final w = (box.maxWidth - 10 * (cols - 1)) / cols - 0.01;
            return Wrap(spacing: 10, runSpacing: 10, children: [
              for (final l in kLooks) SizedBox(width: w, child: _Sample(id: l.$1, name: l.$2, note: l.$3, on: on == l.$1, onTap: () => _pick(l.$1))),
            ]);
          });
        },
      );
}

/// A small page of the app in that theme's own colours.
class _Sample extends StatelessWidget {
  const _Sample({required this.id, required this.name, required this.note, required this.on, required this.onTap});
  final String id, name, note;
  final bool on;
  final VoidCallback onTap;

  Widget _page(String look) {
    Color c(int hex) => Look.shade(look, hex);
    Widget bar(double w, int hex, [double h = 5]) => Container(width: w, height: h, decoration: BoxDecoration(color: c(hex), borderRadius: BorderRadius.circular(1)));
    return Container(
      color: c(0xFF080B10),
      padding: const EdgeInsets.all(8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        bar(44, 0xFFECE8E1, 7),
        const SizedBox(height: 7),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final accent in const [0xFFFF4655, 0xFFE6C599]) ...[
              Expanded(
                child: Container(
                  decoration: ShapeDecoration(color: c(0xFF10161D), shape: cutShape(cut: 7, side: BorderSide(color: c(0xFF36414D)))),
                  padding: const EdgeInsets.all(6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [bar(20, accent), const SizedBox(height: 4), bar(30, 0xFF84909A, 3)]),
                ),
              ),
              if (accent == 0xFFFF4655) const SizedBox(width: 6),
            ],
          ]),
        ),
        const SizedBox(height: 7),
        Container(
          height: 16,
          decoration: ShapeDecoration(color: c(0xFF0B1015), shape: cutShape(cut: 5, side: BorderSide(color: c(0xFF222B35)))),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (var i = 0; i < 5; i++) Container(width: 9, height: 9, decoration: ShapeDecoration(color: c(i == 0 ? 0xFFFF4655 : 0xFF56616B), shape: cutShape(cut: 2)))]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        label: '$name theme',
        child: Material(
          color: VColors.panel,
          shape: cutShape(cut: 12, side: BorderSide(color: on ? VColors.red : VColors.line, width: on ? 2 : 1)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                height: 104,
                child: id == 'auto' ? Row(children: [Expanded(child: ClipRect(child: _page('valowish'))), Expanded(child: ClipRect(child: _page('light')))]) : _page(id),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(15, weight: FontWeight.w900))),
                    if (on) const Icon(Icons.check_circle, size: 16, color: VColors.red),
                  ]),
                  const SizedBox(height: 2),
                  SizedBox(height: 30, child: Muted(note, size: 10)),
                ]),
              ),
            ]),
          ),
        ),
      );
}

/// Draws the whole app again when the theme changes, colours and all.
class LookGate extends StatefulWidget {
  const LookGate({super.key, required this.builder});
  final WidgetBuilder builder;
  @override
  State<LookGate> createState() => _LookGateState();
}

class _LookGateState extends State<LookGate> with WidgetsBindingObserver {
  bool _blank = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Look.changed.addListener(_redraw);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Look.changed.removeListener(_redraw);
    super.dispose();
  }

  // The device went from light to dark, or back.
  @override
  void didChangePlatformBrightness() {
    if (StorePrefs.instance.get<String>('look.theme') == 'auto') Look.use('auto');
  }

  void _redraw() {
    if (!mounted) return;
    // One empty frame, so nothing keeps its old colours.
    setState(() => _blank = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _blank = false);
    });
  }

  @override
  Widget build(BuildContext context) => _blank ? const ColoredBox(color: VColors.bg, child: SizedBox.expand()) : KeyedSubtree(key: ValueKey(Look.changed.value), child: Builder(builder: widget.builder));
}
