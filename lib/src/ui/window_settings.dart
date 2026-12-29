// VALOWISH 34.0, Settings on computers: the window, full power's memory and the
// graphics card.
import 'package:flutter/material.dart';

import '../data/perf.dart';
import '../data/store_prefs.dart';
import '../platform/app_window.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

class _Choice extends StatelessWidget {
  const _Choice({required this.value, required this.group, required this.title, required this.sub, required this.onPick});
  final String value, group, title, sub;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) => RadioListTile<String>(
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: value,
        groupValue: group,
        onChanged: (v) => onPick(v!),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(sub, style: const TextStyle(fontSize: 11, color: VColors.muted)),
      );
}

/// Windowed, full screen, full screen windowed, and VALOWISH's title bar.
class WindowSettings extends StatelessWidget {
  const WindowSettings({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: StorePrefs.instance,
        builder: (context, _) {
          final p = StorePrefs.instance;
          return Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Screen mode', style: VText.d(18, weight: FontWeight.w800)),
              const Muted('Alt+Enter (or F11) switches between the window and full screen.', size: 11),
              for (final m in AppWindow.modes) _Choice(value: m.$1, group: p.get<String>('window.mode'), title: m.$2, sub: m.$3, onPick: (v) => p.put('window.mode', v)),
              const Divider(height: 22),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: p.on('window.bar'),
                onChanged: (v) => p.put('window.bar', v),
                title: const Text('VALOWISH title bar', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Minimise, maximise and close in VALOWISH style, in your theme, instead of the system\'s bar.', style: TextStyle(fontSize: 11, color: VColors.muted)),
              ),
            ]),
          );
        },
      );
}

/// Full power: how much memory this computer has.
class FullPowerRam extends StatelessWidget {
  const FullPowerRam({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: StorePrefs.instance, builder: (context, _) => _box(context));

  Widget _box(BuildContext context) {
    const usual = [4, 8, 16, 32];
    final ram = perfRam;
    final mb = fullPowerMb(ram);
    void set(int v) => StorePrefs.instance.put('perf.ram', v);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.gold))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('How much RAM does this computer have?', style: VText.b(14, weight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final g in usual) PremiumChip(label: Text('$g GB'), selected: ram == g, onSelected: (_) => set(g)),
          PremiumChip(
            label: Text(usual.contains(ram) ? 'CUSTOM' : 'CUSTOM · $ram GB'),
            selected: !usual.contains(ram),
            onSelected: (_) async {
              final v = await askText(context, title: 'YOUR RAM IN GB', initial: '$ram', number: true);
              final n = int.tryParse((v ?? '').trim());
              if (n == null) return;
              if (n < 2 || n > 512) {
                if (context.mounted) toast(context, 'Type a number from 2 to 512');
                return;
              }
              set(n);
            },
          ),
        ]),
        const SizedBox(height: 8),
        Muted('VALOWISH may keep up to ${mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1)} GB' : '$mb MB'} of pictures ready.', size: 11),
      ]),
    );
  }
}

/// Windows: which graphics card draws VALOWISH.
class GraphicsCardPicker extends StatelessWidget {
  const GraphicsCardPicker({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: StorePrefs.instance,
        builder: (context, _) => Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Graphics card', style: VText.d(18, weight: FontWeight.w800)),
            FutureBuilder<List<String>>(
              future: GraphicsCard.names(),
              builder: (context, snap) => Muted((snap.data ?? const []).isEmpty ? 'Which card draws VALOWISH.' : 'In this PC: ${snap.data!.join(', ')}.', size: 11),
            ),
            for (final c in GraphicsCard.choices)
              _Choice(
                value: c.$1,
                group: StorePrefs.instance.get<String>('perf.gpu'),
                title: c.$2,
                sub: c.$3,
                onPick: (v) async {
                  final ok = await GraphicsCard.set(v);
                  if (context.mounted) toast(context, ok ? 'Close and open VALOWISH to use it' : 'Windows didn\'t accept that. Set it in Windows Settings, Display, Graphics.');
                },
              ),
          ]),
        ),
      );
}
