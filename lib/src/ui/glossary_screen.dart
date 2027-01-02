// 13.0: Glossary — every VALORANT term in plain English, searchable, by topic,
// with related terms one tap away.
import 'package:flutter/material.dart';

import '../data/glossary.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

Future<void> openGlossary(BuildContext context, {String? term}) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (_) => term == null ? const GlossaryScreen() : GlossaryTermPage(term: glossaryTerm(term) ?? kGlossary.first)));

const _icons = {
  'Economy': Icons.account_balance_wallet_outlined,
  'Strategy': Icons.route_outlined,
  'Spike': Icons.crisis_alert,
  'Map': Icons.map_outlined,
  'Combat': Icons.gps_fixed,
  'Results': Icons.emoji_events_outlined,
  'Comms': Icons.record_voice_over_outlined,
  'Chat slang': Icons.chat_bubble_outline,
  'Agent names': Icons.person_outline,
  'Weapon names': Icons.center_focus_strong_outlined,
  'Settings': Icons.tune,
};

class GlossaryScreen extends StatefulWidget {
  const GlossaryScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<GlossaryScreen> createState() => _GlossaryScreenState();
}

class _GlossaryScreenState extends State<GlossaryScreen> {
  String q = '', cat = '';
  bool az = false;

  @override
  Widget build(BuildContext context) {
    bool hit(GlossaryTerm t) =>
        q.isEmpty || '${t.term} ${t.aka.join(' ')} ${t.short} ${t.long}'.toLowerCase().contains(q);
    final list = [for (final t in kGlossary) if ((cat.isEmpty || t.category == cat) && hit(t)) t];
    if (az) list.sort((a, b) => a.term.toLowerCase().compareTo(b.term.toLowerCase()));
    // Grouped by topic unless sorted A–Z or filtered to one topic.
    final grouped = !az && cat.isEmpty && q.isEmpty;
    final children = <Widget>[];
    if (grouped) {
      for (final c in kGlossaryCategories) {
        final inCat = list.where((t) => t.category == c).toList();
        if (inCat.isEmpty) continue;
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(2, 14, 0, 6),
          child: Row(children: [
            Icon(_icons[c], size: 16, color: VColors.red),
            const SizedBox(width: 6),
            Text(c.toUpperCase(), style: VText.m(11, color: VColors.text)),
            const SizedBox(width: 6),
            Text('${inCat.length}', style: VText.m(11)),
          ]),
        ));
        for (final t in inCat) {
          children.add(_TermCard(term: t));
        }
      }
    } else {
      children.addAll([for (final t in list) _TermCard(term: t)]);
    }
    final body = ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, widget.embedded ? 160 : 60), children: [
      if (!widget.embedded) ...[
        Text('Glossary', style: VText.d(30, weight: FontWeight.w900)),
        const Muted('The words VALORANT players use, in plain English.'),
        const SizedBox(height: 10),
      ],
      TextField(
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search terms', isDense: true),
        onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 38,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          Padding(padding: const EdgeInsets.only(right: 6), child: PremiumChip(label: const Text('All'), selected: cat.isEmpty, showCheckmark: false, onSelected: (_) => setState(() => cat = ''))),
          for (final c in kGlossaryCategories)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: PremiumChip(
                avatar: Icon(_icons[c], size: 16),
                label: Text('$c · ${kGlossary.where((t) => t.category == c).length}'),
                selected: cat == c,
                showCheckmark: false,
                onSelected: (_) => setState(() => cat = cat == c ? '' : c),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 4),
      Row(children: [
        const Icon(Icons.menu_book_outlined, size: 16, color: VColors.muted),
        const SizedBox(width: 6),
        Text('${list.length} term${list.length == 1 ? '' : 's'}', style: VText.b(13, color: VColors.muted, weight: FontWeight.w700)),
        const Spacer(),
        TextButton.icon(
          onPressed: () => setState(() => az = !az),
          icon: Icon(az ? Icons.sort_by_alpha : Icons.category_outlined, size: 16),
          label: Text(az ? 'A–Z' : 'By topic'),
        ),
      ]),
      if (list.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(vertical: 30), child: Center(child: EmptyPlate('No term matches. Try another word.'))),
      ...children,
    ]);
    return widget.embedded ? body : Scaffold(appBar: AppBar(title: const Text('Glossary')), body: body);
  }
}

class _TermCard extends StatelessWidget {
  const _TermCard({required this.term});
  final GlossaryTerm term;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: VColors.panel,
          shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => GlossaryTermPage(term: term))),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: VColor(0x33FF4655)),
                  child: Icon(_icons[term.category] ?? Icons.menu_book_outlined, size: 20, color: VColors.red),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(term.term, style: VText.d(19, weight: FontWeight.w900)),
                    if (term.aka.isNotEmpty) Text('Also: ${term.aka.join(', ')}', style: VText.b(11, color: VColors.gold)),
                    const SizedBox(height: 2),
                    Text(term.short, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
                  ]),
                ),
                const Icon(Icons.chevron_right, color: VColors.muted),
              ]),
            ),
          ),
        ),
      );
}

class GlossaryTermPage extends StatelessWidget {
  const GlossaryTermPage({super.key, required this.term});
  final GlossaryTerm term;
  @override
  Widget build(BuildContext context) {
    final related = [for (final r in term.related) if (glossaryTerm(r) case final GlossaryTerm t) t];
    final sameTopic = [for (final t in kGlossary) if (t.category == term.category && t != term && !related.contains(t)) t];
    return Scaffold(
      appBar: AppBar(title: Text(term.category.toUpperCase())),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 52,
              height: 52,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: VColor(0x33FF4655)),
              child: Icon(_icons[term.category] ?? Icons.menu_book_outlined, color: VColors.red, size: 26),
            ),
            const SizedBox(height: 12),
            Text(term.term, style: VText.d(34, weight: FontWeight.w900)),
            if (term.aka.isNotEmpty) Text('Also called ${term.aka.join(', ')}', style: VText.b(13, color: VColors.gold, weight: FontWeight.w700)),
            const SizedBox(height: 10),
            Text(term.short, style: VText.b(16, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(term.long, style: VText.b(15, color: VColors.text).copyWith(height: 1.5)),
          ]),
        ),
        if (related.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(2, 16, 0, 8), child: Text('Related', style: VText.m(11))),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final t in related)
              ActionChip(
                avatar: Icon(_icons[t.category], size: 16),
                label: Text(t.term),
                onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => GlossaryTermPage(term: t))),
              ),
          ]),
        ],
        if (sameTopic.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(2, 16, 0, 8), child: Text('More in ${term.category.toUpperCase()}', style: VText.m(11))),
          for (final t in sameTopic.take(6)) _TermCard(term: t),
        ],
      ]),
    );
  }
}
