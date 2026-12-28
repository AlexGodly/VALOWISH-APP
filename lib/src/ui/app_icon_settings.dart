// VALOWISH 41.0: Settings › App icon. Pick a mark and its colours, then the
// places it goes.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/app_icon_marks.dart';
import '../data/store_prefs.dart';
import '../platform/icon_apply.dart';
import 'app_icon.dart';
import 'gear_random.dart' show FitText;
import 'theme.dart';
import 'widgets.dart';

class AppIconPicker extends StatefulWidget {
  const AppIconPicker({super.key});
  @override
  State<AppIconPicker> createState() => _AppIconPickerState();
}

class _AppIconPickerState extends State<AppIconPicker> {
  static const _groups = ['All', 'VALOWISH', 'Minimal', 'Premium', 'Thematic'];
  String group = 'All';

  void _set(String mark, String color) {
    StorePrefs.instance.put('icon.color', color);
    StorePrefs.instance.put('icon.mark', mark);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: StorePrefs.instance, builder: (context, _) => _body(context));

  Widget _body(BuildContext context) {
    final p = StorePrefs.instance;
    final mark = AppIcons.mark, color = AppIcons.color;
    final colors = [for (final v in kIconVariants) if (v.$2.isNotEmpty) v];
    final colorName = colors.firstWhere((v) => v.$1 == color, orElse: () => colors.first).$2;
    final marks = [for (final m in kIconMarks) if (group == 'All' || m.$3 == group) m];
    final places = [for (final k in kIconPlaces) if (IconApply.places.contains(k.$1)) k];
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // What it looks like now.
        Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColors.red.withValues(alpha: 0.16), VColors.panel])),
          child: Row(children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: IconTile(key: ValueKey('${mark.$1}$color'), mark: mark.$1, color: color, size: 92),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FitText(mark.$2, style: VText.d(28, weight: FontWeight.w900)),
                Text(colorName, style: VText.b(14, weight: FontWeight.w700, color: VColors.red)),
                const SizedBox(height: 4),
                Muted(color == 'theme' ? 'Changes with the app\'s theme.' : 'On the app\'s light theme, the logo inside the app turns darker so you can see it.', size: 12),
                if (!AppIcons.isOwn(mark.$1, color))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton.icon(onPressed: () => _set('insignia', 'coral'), icon: const Icon(Icons.undo, size: 16), label: const Text('Original icon')),
                  ),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Colours', style: VText.d(18, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final v in colors)
                _Pick(on: v.$1 == color, label: v.$2, width: 66, onTap: () => _set(mark.$1, v.$1), child: IconTile(mark: mark.$1, color: v.$1, size: 50)),
            ]),
            const SizedBox(height: 18),
            Text('Icons', style: VText.d(18, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final g in _groups)
                  Padding(padding: const EdgeInsets.only(right: 6), child: CutChip(label: g, selected: group == g, onTap: () => setState(() => group = g))),
              ]),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(builder: (context, box) {
              final cols = (box.maxWidth / 92).floor().clamp(3, 12);
              final w = (box.maxWidth - 10 * (cols - 1)) / cols - 0.01;
              return Wrap(spacing: 10, runSpacing: 10, children: [
                for (final m in marks)
                  _Pick(on: m.$1 == mark.$1, label: m.$2, width: w, onTap: () => _set(m.$1, color), child: IconTile(mark: m.$1, color: color, size: (w - 18).clamp(40, 72))),
              ]);
            }),
            const SizedBox(height: 18),
            Text('Where it shows', style: VText.d(18, weight: FontWeight.w800)),
            for (final k in places)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: p.on('icon.on.${k.$1}'),
                onChanged: (v) => p.put('icon.on.${k.$1}', v),
                title: Text(k.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(_note(k.$1, k.$3), style: const TextStyle(fontSize: 12, color: VColors.muted)),
              ),
          ]),
        ),
      ]),
    );
  }

  String _note(String place, String note) => switch (place) {
        'phone' => defaultTargetPlatform == TargetPlatform.iOS
            ? '$note iPhone tells you each time it changes.'
            : '$note Some phones take a few seconds, or move the icon to the end of your apps.',
        'window' when defaultTargetPlatform == TargetPlatform.macOS => 'The title bar, and the Dock while VALOWISH is open.',
        _ => note,
      };
}

class _Pick extends StatelessWidget {
  const _Pick({required this.on, required this.label, required this.width, required this.onTap, required this.child});
  final bool on;
  final String label;
  final double width;
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        label: label,
        excludeSemantics: true,
        child: SizedBox(
          width: width,
          child: Material(
            color: on ? VColors.red.withValues(alpha: 0.14) : VColors.panel2,
            shape: cutShape(cut: 8, side: BorderSide(color: on ? VColors.red : VColors.line, width: on ? 2 : 1)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 9, 6, 7),
                child: Column(children: [
                  child,
                  const SizedBox(height: 6),
                  FitText(label, style: VText.b(12, weight: FontWeight.w700, color: on ? VColors.text : VColors.muted)),
                ]),
              ),
            ),
          ),
        ),
      );
}
