// 13.0: VALORANT and Vanguard error codes — type the code, see what it means
// and fix it step by step (tick steps as you go), with Riot's own pages a tap away.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/error_codes.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> openErrorCodes(BuildContext context, {String query = ''}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ErrorCodesScreen(query: query)));

const _typeIcons = {
  'Connection': Icons.wifi,
  'Client': Icons.desktop_windows_outlined,
  'Server': Icons.dns_outlined,
  'Vanguard': Icons.verified_user_outlined,
  'Security': Icons.lock_outline,
  'System': Icons.memory,
  'Installation': Icons.download_outlined,
  'Account': Icons.person_outline,
};
const _typeColors = {
  'Connection': VColor(0xFF4DA3FF),
  'Client': VColors.red,
  'Server': VColor(0xFF4DA3FF),
  'Vanguard': VColors.red,
  'Security': VColors.red,
  'System': VColors.amber,
  'Installation': VColors.amber,
  'Account': VColors.violet,
};

class ErrorCodesScreen extends StatefulWidget {
  const ErrorCodesScreen({super.key, this.query = '', this.embedded = false});
  final String query;
  final bool embedded;
  @override
  State<ErrorCodesScreen> createState() => _ErrorCodesScreenState();
}

class _ErrorCodesScreenState extends State<ErrorCodesScreen> {
  late final ctrl = TextEditingController(text: widget.query);
  late String q = widget.query;
  String family = '', type = '';

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = [
      for (final e in searchErrorCodes(q))
        if ((family.isEmpty || e.family == family) && (type.isEmpty || e.type == type)) e,
    ]..sort((a, b) {
        final f = ['VAL', 'VAN', 'ISSUE'];
        final c = f.indexOf(a.family).compareTo(f.indexOf(b.family));
        return c != 0 ? c : a.sort.compareTo(b.sort);
      });
    Widget dropdown(String label, IconData icon, String value, List<(String, String)> items, ValueChanged<String> on) => Expanded(
          child: PopupMenuButton<String>(
            initialValue: value,
            onSelected: on,
            itemBuilder: (_) => [
              PopupMenuItem(value: '', child: Text('All ${label.toLowerCase()}')),
              for (final x in items) PopupMenuItem(value: x.$1, child: Text(x.$2)),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: ShapeDecoration(color: value.isEmpty ? VColors.panel : const VColor(0x33FF4655), shape: cutShape(cut: 8, side: BorderSide(color: value.isEmpty ? VColors.line : VColors.red))),
              child: Row(children: [
                Icon(icon, size: 18, color: VColors.muted),
                const SizedBox(width: 8),
                Expanded(child: Text(value.isEmpty ? label : items.firstWhere((x) => x.$1 == value).$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700))),
                const Icon(Icons.expand_more, size: 18, color: VColors.muted),
              ]),
            ),
          ),
        );
    final body = ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, widget.embedded ? 160 : 60), children: [
      if (!widget.embedded) ...[
        Text('Error codes', style: VText.d(30, weight: FontWeight.w900)),
        const Muted('VALORANT (VAL) and Riot Vanguard (VAN) errors: what they mean and how to fix them.'),
        const SizedBox(height: 10),
      ],
      TextField(
        controller: ctrl,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: 'Error code or keyword (43, VAN 9003, Secure Boot…)',
          isDense: true,
          suffixIcon: q.isEmpty ? null : IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() { ctrl.clear(); q = ''; })),
        ),
        onChanged: (v) => setState(() => q = v),
      ),
      const SizedBox(height: 8),
      Row(children: [
        dropdown('Error family', Icons.grid_view, family, kErrorFamilies, (v) => setState(() => family = v)),
        const SizedBox(width: 8),
        dropdown('Issue type', Icons.category_outlined, type, [for (final t in kErrorTypes) (t, t)], (v) => setState(() => type = v)),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        const Icon(Icons.description_outlined, size: 16, color: VColors.muted),
        const SizedBox(width: 6),
        Text('${list.length} result${list.length == 1 ? '' : 's'}', style: VText.b(13, color: VColors.muted, weight: FontWeight.w700)),
        const Spacer(),
        TextButton.icon(onPressed: () => launchUrl(Uri.parse(kRiotStatus), mode: LaunchMode.externalApplication), icon: const Icon(Icons.monitor_heart_outlined, size: 16), label: const Text('Server status')),
      ]),
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 30),
          child: Column(children: [
            const EmptyPlate('No error matches. Check the code, or look on Riot\'s pages.'),
            const SizedBox(height: 10),
            OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(kVanSource), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('Riot\'s error pages')),
          ]),
        ),
      for (final e in list) _ErrorCard(e: e),
    ]);
    return widget.embedded ? body : Scaffold(appBar: AppBar(title: const Text('Error codes')), body: body);
  }
}

Widget _chip(IconData icon, String label, {Color? color}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: ShapeDecoration(color: (color ?? VColors.raised).withValues(alpha: color == null ? 1 : 0.15), shape: cutShape(cut: 5)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: color ?? VColors.muted),
        const SizedBox(width: 5),
        Text(label, style: VText.b(11, weight: FontWeight.w700, color: color ?? VColors.text)),
      ]),
    );

List<Widget> _chips(ErrorCode e) => [
      _chip(e.family == 'VAN' ? Icons.verified_user_outlined : e.family == 'VAL' ? Icons.sports_esports_outlined : Icons.help_outline,
          e.family == 'VAN' ? 'Vanguard (VAN)' : e.family == 'VAL' ? 'VALORANT' : 'Common problem'),
      _chip(_typeIcons[e.type] ?? Icons.error_outline, e.type),
      for (final f in e.flags) _chip(Icons.warning_amber_rounded, kErrorFlags[f] ?? f, color: VColors.amber),
    ];

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.e});
  final ErrorCode e;
  @override
  Widget build(BuildContext context) {
    final c = _typeColors[e.type] ?? VColors.red;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: VColors.panel,
        shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
        child: InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ErrorCodePage(e: e))),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: c.withValues(alpha: 0.15)),
                  child: Icon(_typeIcons[e.type], color: c, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.code, style: VText.d(18, weight: FontWeight.w900, color: c)),
                    Text(e.title, style: VText.b(15, weight: FontWeight.w800)),
                  ]),
                ),
                const Icon(Icons.chevron_right, color: VColors.muted),
              ]),
              const SizedBox(height: 6),
              Text(e.meaning, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: _chips(e)),
            ]),
          ),
        ),
      ),
    );
  }
}

class ErrorCodePage extends StatefulWidget {
  const ErrorCodePage({super.key, required this.e});
  final ErrorCode e;
  @override
  State<ErrorCodePage> createState() => _ErrorCodePageState();
}

class _ErrorCodePageState extends State<ErrorCodePage> {
  final done = <int>{};

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final c = _typeColors[e.type] ?? VColors.red;
    final source = e.family == 'VAN' ? kVanSource : kValSource;
    final similar = [for (final x in kErrorCodes) if (x != e && x.type == e.type && x.family == e.family) x].take(4).toList();
    Widget section(IconData icon, String title, Widget child) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Panel(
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
    return Scaffold(
      appBar: AppBar(title: const Text('Error details'), actions: [
        IconButton(
          tooltip: 'Copy the fix',
          icon: const Icon(Icons.copy_all_outlined),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: '${e.code} · ${e.title}\n${e.meaning}\n\n${[for (var i = 0; i < e.steps.length; i++) '${i + 1}. ${e.steps[i]}'].join('\n')}'));
            toast(context, 'Copied');
          },
        ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 56, height: 56, decoration: BoxDecoration(shape: BoxShape.circle, color: c.withValues(alpha: 0.15)), child: Icon(_typeIcons[e.type], color: c, size: 28)),
              const SizedBox(width: 14),
              Expanded(child: Text(e.code, style: VText.d(36, weight: FontWeight.w900, color: c))),
            ]),
            const SizedBox(height: 10),
            Text(e.title, style: VText.d(26, weight: FontWeight.w900)),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: _chips(e)),
          ]),
        ),
        section(Icons.info_outline, 'What it means', Text(e.meaning, style: VText.b(15).copyWith(height: 1.45))),
        section(
          Icons.checklist,
          'How to fix it',
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Muted('Try them in order and tick each one off. Most errors are fixed by the first steps.', size: 12),
            const SizedBox(height: 8),
            for (var i = 0; i < e.steps.length; i++)
              InkWell(
                onTap: () => setState(() => done.contains(i) ? done.remove(i) : done.add(i)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: done.contains(i) ? VColors.green : const VColor(0x33FF4655)),
                      child: done.contains(i)
                          ? const Icon(Icons.check, size: 18, color: VColors.white)
                          : Text('${i + 1}', style: VText.d(15, weight: FontWeight.w900, color: VColors.red)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(e.steps[i],
                          style: VText.b(14, color: done.contains(i) ? VColors.muted : VColors.text).copyWith(height: 1.45, decoration: done.contains(i) ? TextDecoration.lineThrough : null)),
                    ),
                  ]),
                ),
              ),
            if (e.flags.contains('bios') || e.flags.contains('caution'))
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(10),
                decoration: ShapeDecoration(color: const VColor(0x22F2B33D), shape: cutShape(cut: 6)),
                child: Text(
                  e.flags.contains('bios')
                      ? 'BIOS / UEFI menus differ by motherboard. Change only the setting named, and look up your motherboard\'s manual if you\'re unsure.'
                      : 'Take care with these settings. If unsure, ask someone who knows your PC.',
                  style: VText.b(12, color: VColors.amber, weight: FontWeight.w700),
                ),
              ),
          ]),
        ),
        section(
          Icons.support_agent,
          'Still stuck?',
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(onPressed: () => launchUrl(Uri.parse(kRiotStatus), mode: LaunchMode.externalApplication), icon: const Icon(Icons.monitor_heart_outlined, size: 16), label: const Text('Server status')),
            OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(source), mode: LaunchMode.externalApplication), icon: const Icon(Icons.description_outlined, size: 16), label: Text(e.family == 'VAN' ? 'Riot\'S VANGUARD ERRORS' : 'Riot\'S ERROR CODES')),
            OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(kRiotTicket), mode: LaunchMode.externalApplication), icon: const Icon(Icons.mail_outline, size: 16), label: const Text('Ask Riot support')),
          ]),
        ),
        if (similar.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(2, 16, 0, 8), child: Text('Similar errors', style: VText.m(11))),
          for (final x in similar) _ErrorCard(e: x),
        ],
      ]),
    );
  }
}
