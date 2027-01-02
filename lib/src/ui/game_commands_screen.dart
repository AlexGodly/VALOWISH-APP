// 13.0: In-game command guide — every chat command and shortcut, with copy,
// how to use it, where it works and how sure we are it still works.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/game_commands.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

Future<void> openGameCommands(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GameCommandsScreen()));

const _icons = {
  'Chat': Icons.chat_bubble_outline,
  'Votes': Icons.how_to_vote_outlined,
  'Crosshair': Icons.center_focus_strong_outlined,
  'Match': Icons.tune,
  'Shortcuts': Icons.keyboard_outlined,
};

Color _statusColor(String s) => switch (s) { 'confirmed' => VColors.green, 'older' => VColors.amber, _ => VColors.muted };
IconData _statusIcon(String s) => switch (s) { 'confirmed' => Icons.check, 'older' => Icons.history, _ => Icons.help_outline };

Widget _tag(IconData? icon, String label, {Color? color}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: ShapeDecoration(color: (color ?? VColors.raised).withValues(alpha: color == null ? 1 : 0.15), shape: cutShape(cut: 5)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 13, color: color ?? VColors.muted), const SizedBox(width: 5)],
        Text(label, style: VText.b(11, weight: FontWeight.w700, color: color ?? VColors.text)),
      ]),
    );

void _copy(BuildContext context, String text) {
  Clipboard.setData(ClipboardData(text: text));
  toast(context, 'Copied $text');
}

class GameCommandsScreen extends StatefulWidget {
  const GameCommandsScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<GameCommandsScreen> createState() => _GameCommandsScreenState();
}

class _GameCommandsScreenState extends State<GameCommandsScreen> {
  String q = '', cat = '';

  @override
  Widget build(BuildContext context) {
    final list = [
      for (final c in kGameCommands)
        if ((cat.isEmpty || c.category == cat) &&
            (q.isEmpty || '${c.name} ${c.command} ${c.aka.join(' ')} ${c.what}'.toLowerCase().contains(q)))
          c,
    ];
    final body = ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, widget.embedded ? 160 : 60), children: [
      if (!widget.embedded) ...[
        Row(children: [
          Expanded(child: Text('In-game commands', style: VText.d(30, weight: FontWeight.w900))),
          _tag(Icons.terminal, '${kGameCommands.length}', color: VColors.red),
        ]),
        const Muted('Chat commands and shortcuts you can use in a VALORANT match. Tap one to copy it.'),
        const SizedBox(height: 10),
      ],
      TextField(
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search (ff, whisper, crosshair…)', isDense: true),
        onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 38,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          Padding(padding: const EdgeInsets.only(right: 6), child: PremiumChip(avatar: const Icon(Icons.terminal, size: 16), label: const Text('All'), selected: cat.isEmpty, showCheckmark: false, onSelected: (_) => setState(() => cat = ''))),
          for (final c in kCommandCategories)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: PremiumChip(avatar: Icon(_icons[c], size: 16), label: Text(c), selected: cat == c, showCheckmark: false, onSelected: (_) => setState(() => cat = cat == c ? '' : c)),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      if (list.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 30), child: Center(child: EmptyPlate('No command matches.'))),
      for (final c in list) _CommandCard(c: c),
      const SizedBox(height: 8),
      const Muted('Commands change with patches. "Works today" ones are widely confirmed; the others may have changed or come from players, not Riot.', size: 11),
    ]);
    return widget.embedded ? body : Scaffold(appBar: AppBar(title: const Text('In-game commands')), body: body);
  }
}

class _CommandCard extends StatelessWidget {
  const _CommandCard({required this.c});
  final GameCommand c;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: VColors.panel,
          shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => GameCommandPage(c: c))),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: VColor(0x33FF4655)),
                    child: Icon(_icons[c.category], color: VColors.red, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.name, style: VText.b(15, weight: FontWeight.w800)),
                      Text(c.command, style: VText.m(17, color: VColors.red, spacing: 0)),
                    ]),
                  ),
                  IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy, size: 18), onPressed: () => _copy(context, c.command)),
                ]),
                const SizedBox(height: 6),
                Text(c.what, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  _tag(null, c.category),
                  if (c.aka.isNotEmpty) _tag(Icons.alt_route, 'Also ${c.aka.join(', ')}'),
                  _tag(_statusIcon(c.status), kCommandStatus[c.status]!, color: _statusColor(c.status)),
                ]),
              ]),
            ),
          ),
        ),
      );
}

class GameCommandPage extends StatelessWidget {
  const GameCommandPage({super.key, required this.c});
  final GameCommand c;
  @override
  Widget build(BuildContext context) {
    Widget section(IconData icon, String title, Widget child, {bool warn = false}) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Panel(
            tint: warn ? const VColor(0x14F2B33D) : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 36, height: 36, decoration: const BoxDecoration(shape: BoxShape.circle, color: VColor(0x33FF4655)), child: Icon(icon, color: VColors.red, size: 18)),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: VText.d(19, weight: FontWeight.w900))),
              ]),
              const SizedBox(height: 10),
              child,
            ]),
          ),
        );
    Widget bullets(List<String> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final x in l)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(top: 7, right: 10), child: Icon(Icons.circle, size: 6, color: VColors.red)),
                Expanded(child: Text(x, style: VText.b(14).copyWith(height: 1.45))),
              ]),
            ),
        ]);
    final related = [for (final x in kGameCommands) if (x != c && x.category == c.category) x];
    return Scaffold(
      appBar: AppBar(title: const Text('In-game command')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(width: 52, height: 52, decoration: const BoxDecoration(shape: BoxShape.circle, color: VColor(0x33FF4655)), child: Icon(_icons[c.category], color: VColors.red, size: 26)),
              const SizedBox(width: 12),
              Expanded(child: Text(c.name, style: VText.d(28, weight: FontWeight.w900))),
            ]),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 8)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SelectableText(c.command, style: VText.m(30, color: VColors.red, spacing: 0)),
                if (c.example.isNotEmpty) ...[const SizedBox(height: 4), Text('Example: ${c.example}', style: VText.m(13, color: VColors.muted, spacing: 0))],
              ]),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              _tag(_icons[c.category], c.category),
              _tag(_statusIcon(c.status), kCommandStatus[c.status]!, color: _statusColor(c.status)),
            ]),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(onPressed: () => _copy(context, c.command), icon: const Icon(Icons.copy), label: const Text('Copy')),
            if (c.example.isNotEmpty)
              TextButton.icon(onPressed: () => _copy(context, c.example), icon: const Icon(Icons.copy_all, size: 16), label: const Text('Copy the example')),
          ]),
        ),
        if (c.status != 'confirmed')
          section(Icons.info_outline, 'How sure is this?',
              Text(c.status == 'older' ? 'This comes from older patch notes and may have changed since. Try it in a custom game first.' : 'Players report this works, but Riot hasn\'t documented it. It may not work for everyone.',
                  style: VText.b(14).copyWith(height: 1.45)),
              warn: true),
        section(Icons.description_outlined, 'What it does', Text(c.what, style: VText.b(14).copyWith(height: 1.45))),
        if (c.aka.isNotEmpty) section(Icons.alt_route, 'Other ways to type it', Wrap(spacing: 8, runSpacing: 8, children: [for (final a in c.aka) ActionChip(label: Text(a), onPressed: () => _copy(context, a))])),
        section(
          Icons.format_list_numbered,
          'How to use it',
          Column(children: [
            for (var i = 0; i < c.how.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(width: 28, height: 28, alignment: Alignment.center, decoration: const BoxDecoration(shape: BoxShape.circle, color: VColor(0x33FF4655)), child: Text('${i + 1}', style: VText.d(14, weight: FontWeight.w900, color: VColors.red))),
                  const SizedBox(width: 12),
                  Expanded(child: Padding(padding: const EdgeInsets.only(top: 4), child: Text(c.how[i], style: VText.b(14).copyWith(height: 1.45)))),
                ]),
              ),
          ]),
        ),
        section(Icons.check, 'Result', Text(c.result, style: VText.b(14).copyWith(height: 1.45))),
        section(Icons.public, 'Where it works', bullets(c.modes)),
        if (c.needs.isNotEmpty) section(Icons.verified_user_outlined, 'Requirements', bullets(c.needs)),
        if (c.notes.isNotEmpty) section(Icons.lightbulb_outline, 'Good to know', bullets(c.notes)),
        if (related.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(2, 16, 0, 8), child: Text('More ${c.category.toUpperCase()}', style: VText.m(11))),
          for (final x in related) _CommandCard(c: x),
        ],
      ]),
    );
  }
}
