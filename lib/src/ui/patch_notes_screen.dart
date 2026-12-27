// VALORANT patch notes: a list of patches and a reader, saved for offline use.

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/patch_notes.dart';
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _date(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? '' : '${_months[d.month - 1]} ${d.day}, ${d.year}';
}

class PatchNotesPage extends StatefulWidget {
  const PatchNotesPage({super.key, this.embedded = false});
  /// Shown as a Discover tab (no back button, the dock stays reachable).
  final bool embedded;
  @override
  State<PatchNotesPage> createState() => _PatchNotesPageState();
}

class _PatchNotesPageState extends State<PatchNotesPage> {
  @override
  void initState() {
    super.initState();
    PatchNotes.instance.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: PatchNotes.instance,
        builder: (context, _) {
          final p = PatchNotes.instance;
          return Scaffold(
            appBar: AppBar(primary: !widget.embedded, automaticallyImplyLeading: !widget.embedded, title: const Text('PATCH NOTES')),
            body: RefreshIndicator(
              color: VColors.red,
              onRefresh: () => p.load(force: true),
              child: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, widget.embedded ? 140 : 40), children: [
                if (p.notes.isEmpty && p.loading) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
                if (p.notes.isEmpty && p.error.isNotEmpty) Panel(accent: VColors.amber, child: Text(p.error, style: VText.b(13, color: VColors.amber))),
                // Computers: a grid of compact cards instead of full-width banners.
                Builder(builder: (context) {
                  final wide = MediaQuery.sizeOf(context).width >= 760;
                  Widget one(int i, PatchNote n, {bool compact = false}) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Material(
                      color: Colors.transparent,
                      shape: cutShape(cut: 12),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PatchNotePage(note: n))),
                        child: Ink(
                          decoration: ShapeDecoration(shape: cutShape(cut: 12, side: BorderSide(color: i == 0 ? VColors.red : VColors.line)), color: VColors.panel),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            if (n.banner.isNotEmpty)
                              AspectRatio(
                                aspectRatio: compact ? 16 / 9 : (i == 0 ? 16 / 9 : 3.2),
                                child: webImage(n.banner, fit: BoxFit.cover, cacheWidth: 1200, errorBuilder: (_, __, ___) => const ColoredBox(color: VColors.raised)),
                              ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Text('PATCH ${n.version}', style: VText.d(22, color: i == 0 ? VColors.red : VColors.text, weight: FontWeight.w900)),
                                  if (i == 0) ...[const SizedBox(width: 8), Text('LATEST', style: VText.m(9, color: VColors.red))],
                                  const Spacer(),
                                  Text(_date(n.date).toUpperCase(), style: VText.m(10)),
                                ]),
                                if (n.summary.isNotEmpty) Text(n.summary, maxLines: compact ? 3 : 2, overflow: TextOverflow.ellipsis, style: VText.b(13, color: const VColor(0xFFC4CCD2))),
                              ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  );
                  if (!wide) return Column(children: [for (final (i, n) in p.notes.indexed) one(i, n)]);
                  return LayoutBuilder(builder: (context, box) {
                    final cols = (box.maxWidth / 340).floor().clamp(2, 5);
                    final w = (box.maxWidth - 10 * (cols - 1)) / cols;
                    return Wrap(spacing: 10, children: [for (final (i, n) in p.notes.indexed) SizedBox(width: w, child: one(i, n, compact: true))]);
                  });
                }),
                if (p.notes.isNotEmpty)
                  const Padding(padding: EdgeInsets.only(top: 6), child: Center(child: Muted('From playvalorant.com · saved on this device', size: 11))),
              ]),
            ),
          );
        },
      );
}

class PatchNotePage extends StatelessWidget {
  const PatchNotePage({super.key, required this.note});
  final PatchNote note;
  @override
  Widget build(BuildContext context) {
    final n = note;
    return Scaffold(
      appBar: AppBar(
        title: Text('PATCH ${n.version}'),
        actions: [
          if (n.url.isNotEmpty)
            IconButton(tooltip: 'Open on playvalorant.com', icon: const Icon(Icons.open_in_new),
                onPressed: () => launchUrl(Uri.parse(n.url), mode: LaunchMode.externalApplication)),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 60), children: [
            if (n.banner.isNotEmpty)
              ClipPath(
                clipper: ShapeBorderClipper(shape: cutShape(cut: 14)),
                child: AspectRatio(aspectRatio: 16 / 9, child: webImage(n.banner, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
              ),
            const SizedBox(height: 12),
            Text(n.title.toUpperCase(), style: VText.d(28, weight: FontWeight.w900)),
            Text(_date(n.date).toUpperCase(), style: VText.m(11)),
            const SizedBox(height: 12),
            for (final b in n.blocks)
              switch (b.type) {
                'h1' => Padding(
                    padding: const EdgeInsets.only(top: 22, bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      color: VColors.red,
                      child: Text(b.text.toUpperCase(), style: VText.d(20, weight: FontWeight.w900)),
                    ),
                  ),
                'h2' => Padding(padding: const EdgeInsets.only(top: 18, bottom: 6), child: Text(b.text.toUpperCase(), style: VText.d(22, color: VColors.red, weight: FontWeight.w900))),
                'h3' => Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(b.text, style: VText.d(18, color: VColors.gold, weight: FontWeight.w800))),
                'li' => Padding(
                    padding: const EdgeInsets.only(bottom: 6, left: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Padding(padding: EdgeInsets.only(top: 7, right: 10), child: Icon(Icons.square, size: 6, color: VColors.red)),
                      Expanded(child: SelectableText(b.text, style: VText.b(14))),
                    ]),
                  ),
                _ => Padding(padding: const EdgeInsets.only(bottom: 10), child: SelectableText(b.text, style: VText.b(14, color: const VColor(0xFFC4CCD2)))),
              },
          ]),
        ),
      ),
    );
  }
}
