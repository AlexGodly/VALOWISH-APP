// 24.0: the update window: a premium header, the changelog laid out as
// sections and bullets in a lazy list (smooth on long notes), and only the
// download bar redrawing while it downloads.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../platform/updater.dart';
import 'theme.dart';
import 'widgets.dart';

class _Line {
  const _Line(this.kind, this.text);
  final String kind; // 'h' heading, 'b' bullet, 's' sub-bullet, 'p' paragraph
  final String text;
}

List<_Line> _parse(String notes) {
  final out = <_Line>[];
  for (final raw in notes.replaceAll('\r', '').split('\n')) {
    final l = raw.trimRight();
    if (l.trim().isEmpty) continue;
    final t = l.trim().replaceAll(RegExp(r'\*\*|`'), '');
    if (t.startsWith('# ')) continue; // the version title, shown in the header
    if (t.startsWith('#')) {
      out.add(_Line('h', t.replaceFirst(RegExp(r'^#+\s*'), '')));
    } else if (RegExp(r'^\s{2,}[-*]\s').hasMatch(l)) {
      out.add(_Line('s', t.replaceFirst(RegExp(r'^[-*]\s+'), '')));
    } else if (RegExp(r'^[-*]\s').hasMatch(t)) {
      out.add(_Line('b', t.replaceFirst(RegExp(r'^[-*]\s+'), '')));
    } else {
      out.add(_Line('p', t));
    }
  }
  return out;
}

Future<void> showUpdateWindow(BuildContext context, Updater u, bool android) => showDialog<void>(
      context: context,
      barrierColor: VColors.black.withValues(alpha: 0.8),
      builder: (c) => _UpdateWindow(u: u, android: android),
    );

class _UpdateWindow extends StatefulWidget {
  const _UpdateWindow({required this.u, required this.android});
  final Updater u;
  final bool android;
  @override
  State<_UpdateWindow> createState() => _UpdateWindowState();
}

class _UpdateWindowState extends State<_UpdateWindow> {
  late final List<_Line> lines = _parse(widget.u.notes);

  Widget _line(_Line l) => switch (l.kind) {
        'h' => Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 6),
            child: Row(children: [
              Container(width: 4, height: 18, decoration: BoxDecoration(color: VColors.red, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 8),
              Expanded(child: Text(l.text.toUpperCase(), style: VText.d(17, weight: FontWeight.w900))),
            ]),
          ),
        'b' => Padding(
            padding: const EdgeInsets.only(bottom: 6, left: 2),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(padding: EdgeInsets.only(top: 6), child: Icon(Icons.circle, size: 6, color: VColors.red)),
              const SizedBox(width: 10),
              Expanded(child: Text(l.text, style: VText.b(13, color: VColors.text).copyWith(height: 1.4))),
            ]),
          ),
        's' => Padding(
            padding: const EdgeInsets.only(bottom: 5, left: 20),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(padding: EdgeInsets.only(top: 6), child: Icon(Icons.remove, size: 8, color: VColors.muted)),
              const SizedBox(width: 8),
              Expanded(child: Text(l.text, style: VText.b(12, color: VColors.muted).copyWith(height: 1.4))),
            ]),
          ),
        _ => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(l.text, style: VText.b(13, color: VColors.muted).copyWith(height: 1.4))),
      };

  @override
  Widget build(BuildContext context) {
    final u = widget.u;
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: size.height * 0.88),
        child: Container(
          decoration: ShapeDecoration(
            color: VColors.panel,
            shape: cutShape(cut: 18, side: BorderSide(color: VColors.red.withValues(alpha: 0.7), width: 1.4)),
            shadows: [BoxShadow(color: VColors.red.withValues(alpha: 0.25), blurRadius: 40)],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Header.
            Container(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFF4A0F18), VColors.panel])),
              child: Row(children: [
                Container(
                  width: 56,
                  height: 56,
                  padding: const EdgeInsets.all(10),
                  decoration: ShapeDecoration(shape: cutShape(cut: 10), gradient: const LinearGradient(colors: [VColors.red, VColor(0xFF8A1020)]), shadows: [BoxShadow(color: VColors.red.withValues(alpha: 0.5), blurRadius: 18)]),
                  child: Image.asset('assets/branding/valowish-mark-256.png', color: VColors.white, colorBlendMode: BlendMode.srcIn),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Update available', style: VText.m(10, color: VColors.red)),
                  Text(u.latestName.isEmpty ? 'New version' : u.latestName.toUpperCase(), style: VText.d(24, weight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  Row(children: [
                    Badge2(kAppVersionLabel, VColors.muted, small: true),
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.arrow_forward, size: 14, color: VColors.muted)),
                    Badge2(u.latestTag.replaceFirst('valowish-app-v', ''), VColors.green, small: true),
                  ]),
                ])),
              ]),
            ),
            // Changelog: built lazily, so long notes scroll smoothly.
            if (lines.isNotEmpty)
              Flexible(
                child: RepaintBoundary(
                  child: Scrollbar(
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      shrinkWrap: true,
                      itemCount: lines.length,
                      itemBuilder: (c, i) => _line(lines[i]),
                    ),
                  ),
                ),
              ),
            // Only this part redraws while downloading.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: ListenableBuilder(
                listenable: u,
                builder: (c, _) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (u.progress != null) ...[
                    ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: u.progress! / 100, minHeight: 8, color: VColors.red, backgroundColor: VColors.line)),
                    const SizedBox(height: 4),
                    Text('Downloading… ${u.progress}%', style: VText.m(10)),
                    const SizedBox(height: 8),
                  ],
                  if (u.installError.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(u.installError, style: VText.b(12, color: VColors.red))),
                  Row(children: [
                    Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)), child: const Text('Later'))),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: VColors.red, padding: const EdgeInsets.symmetric(vertical: 14)),
                        onPressed: u.progress != null
                            ? null
                            : () {
                                if (widget.android && u.asset.isNotEmpty) {
                                  u.installAndroid();
                                } else {
                                  launchUrl(Uri.parse(u.asset.isNotEmpty ? u.asset : u.url), mode: LaunchMode.externalApplication);
                                  Navigator.pop(context);
                                }
                              },
                        icon: const Icon(Icons.system_update_alt),
                        label: Text(widget.android && u.asset.isNotEmpty ? 'Update now' : 'Download'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text('This shows again until you update. Turn it off or change how often VALOWISH checks in Settings → Updates.', textAlign: TextAlign.center, style: VText.b(10, color: VColors.dim)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
