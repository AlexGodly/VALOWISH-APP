// Skin Line Collector (5.0): every skin line (theme) with how much of it you
// own — only the lines you started, or every line in the game — plus a Skin
// Lines section in Insights with each line's and your total progress.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../data/big_store.dart';
import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/store_prefs.dart';
import '../engine/engine.dart' show fmt;
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';

class SkinLine {
  SkinLine(this.id, this.name, this.items);
  final String id, name;
  final List<Item> items;
  int owned(AppData d) => items.where((i) => d.owns(i.id)).length;
}

/// Skin line names from Riot's game files (valorant-api.com /themes), cached.
class SkinLines {
  SkinLines._();
  static final SkinLines instance = SkinLines._();
  final Map<String, String> names = {};
  bool _loading = false;

  Future<void> ensure() async {
    if (_loading || names.isNotEmpty) return;
    _loading = true;
    try {
      final c = jsonDecode(BigStore.instance.getString('skin_lines_v1') ?? '{}') as Map;
      for (final e in c.entries) {
        names['${e.key}'] = '${e.value}';
      }
    } catch (_) {}
    try {
      final r = await http.get(Uri.parse('https://valorant-api.com/v1/themes')).timeout(const Duration(seconds: 20));
      for (final t in ((jsonDecode(r.body) as Map)['data'] as List? ?? const []).whereType<Map>()) {
        names['${t['uuid']}'.toLowerCase()] = '${t['displayName'] ?? ''}';
      }
      await BigStore.instance.setString('skin_lines_v1', jsonEncode(names));
    } catch (_) {}
    _loading = false;
  }

  List<SkinLine>? _memo;
  String _sig = '';

  /// Every skin line with two or more skins (standard skins left out).
  List<SkinLine> lines(Catalog c) {
    final skins = c.kind('skins');
    final sig = '${skins.length}:${names.length}';
    if (_memo != null && sig == _sig) return _memo!;
    final by = <String, List<Item>>{};
    for (final x in skins) {
      if (x.isDefault || x.theme.isEmpty) continue;
      by.putIfAbsent(x.theme.toLowerCase(), () => []).add(x);
    }
    final out = <SkinLine>[];
    for (final e in by.entries) {
      if (e.value.length < 2) continue;
      final n = names[e.key] ?? '';
      // Unnamed lines take their name from the skins ("Reaver Vandal" → Reaver).
      final guess = n.isNotEmpty ? n : (e.value.first.name.split(' ')..removeLast()).join(' ');
      e.value.sort((a, b) => a.weapon.compareTo(b.weapon));
      out.add(SkinLine(e.key, guess.isEmpty ? 'Skin line' : guess, e.value));
    }
    out.sort((a, b) => a.name.compareTo(b.name));
    _sig = sig;
    return _memo = out;
  }
}

class SkinLinesPage extends StatefulWidget {
  const SkinLinesPage({super.key});
  @override
  State<SkinLinesPage> createState() => _SkinLinesPageState();
}

class _SkinLinesPageState extends State<SkinLinesPage> {
  String q = '', sort = 'progress';

  @override
  void initState() {
    super.initState();
    SkinLines.instance.ensure().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      s.catalog.ensure('skins');
      final mode = StorePrefs.instance.on('lines.all') ? 'all' : 'started';
      final all = SkinLines.instance.lines(s.catalog);
      final rows = [
        for (final l in all)
          if (mode == 'all' || l.owned(d) > 0)
            if (q.isEmpty || l.name.toLowerCase().contains(q) || l.items.any((i) => i.name.toLowerCase().contains(q))) (l, l.owned(d)),
      ];
      switch (sort) {
        case 'name':
          rows.sort((a, b) => a.$1.name.compareTo(b.$1.name));
        case 'size':
          rows.sort((a, b) => b.$1.items.length.compareTo(a.$1.items.length));
        case 'missing':
          rows.sort((a, b) => (a.$1.items.length - a.$2).compareTo(b.$1.items.length - b.$2));
        default:
          rows.sort((a, b) => (b.$2 / b.$1.items.length).compareTo(a.$2 / a.$1.items.length));
      }
      final ownedAll = all.fold<int>(0, (x, l) => x + l.owned(d)), totalAll = all.fold<int>(0, (x, l) => x + l.items.length);
      final started = all.where((l) => l.owned(d) > 0).length, complete = all.where((l) => l.owned(d) == l.items.length).length;
      return Scaffold(
        appBar: AppBar(title: const Text('SKIN LINES')),
        body: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 60 + MediaQuery.paddingOf(context).bottom), children: [
          Row(children: [
            Expanded(child: StatTile('$started', 'LINES STARTED')),
            const SizedBox(width: 8),
            Expanded(child: StatTile('$complete', 'COMPLETE')),
            const SizedBox(width: 8),
            Expanded(child: StatTile(totalAll == 0 ? '—' : '${(ownedAll * 100 / totalAll).round()}%', 'ALL LINES')),
          ]),
          const SizedBox(height: 10),
          CutTabs(
            tabs: [('started', 'My lines $started'), ('all', 'All lines ${all.length}')],
            value: mode,
            onChanged: (v) => StorePrefs.instance.put('lines.all', v == 'all'),
          ),
          const SizedBox(height: 10),
          TextField(
            decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Search skin lines or skins'),
            onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final x in const [('progress', 'MOST COMPLETE'), ('missing', 'FEWEST MISSING'), ('size', 'BIGGEST'), ('name', 'NAME A-Z')])
                Padding(padding: const EdgeInsets.only(right: 6), child: CutChip(label: x.$2, selected: sort == x.$1, onTap: () => setState(() => sort = x.$1))),
            ]),
          ),
          const SizedBox(height: 6),
          Text('${rows.length} SKIN LINES', style: VText.m(10)),
          const SizedBox(height: 6),
          if (all.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
          if (all.isNotEmpty && rows.isEmpty)
            Padding(padding: const EdgeInsets.all(30), child: Center(child: Muted(mode == 'started' ? 'You don\'t own a skin from any line yet. Switch to All lines.' : 'No skin line matches.'))),
          for (final r in rows) SkinLineCard(line: r.$1, owned: r.$2),
        ]),
      );
    });
  }
}

/// One skin line: name, owned / total, a progress bar and its skins.
class SkinLineCard extends StatelessWidget {
  const SkinLineCard({super.key, required this.line, required this.owned, this.have});

  /// Someone else's skins (yours when null).
  final Set<String>? have;
  final SkinLine line;
  final int owned;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final total = line.items.length;
    num left = 0;
    for (final i in line.items) {
      if (!(have?.contains(i.id) ?? d.owns(i.id))) left += priceOf(d, i) ?? 0;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        accent: owned == total ? VColors.green : null,
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(line.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900))),
            Text('$owned/$total', style: VText.d(16, weight: FontWeight.w800, color: owned == total ? VColors.green : VColors.muted)),
          ]),
          const SizedBox(height: 6),
          ClipRect(
            child: LinearProgressIndicator(value: total == 0 ? 0 : owned / total, minHeight: 6, backgroundColor: VColors.panel2, color: owned == total ? VColors.green : VColors.red),
          ),
          if (owned < total && left > 0) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${fmt(left)} VP to complete', style: VText.b(11, color: VColors.gold))),
          const SizedBox(height: 8),
          SizedBox(
            height: 96,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: line.items.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (c, i) {
                final it = line.items[i];
                final own = have?.contains(it.id) ?? d.owns(it.id);
                final p = priceOf(d, it);
                return InkWell(
                  onTap: () => openSkin(context, it.id),
                  child: SizedBox(
                    width: 120,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Container(
                          decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 8, side: BorderSide(color: own ? VColors.green.withValues(alpha: 0.6) : VColors.line))),
                          padding: const EdgeInsets.all(6),
                          child: Stack(children: [
                            Positioned.fill(child: Opacity(opacity: own ? 1 : 0.45, child: Art(it, height: 40))),
                            Positioned(right: 0, top: 0, child: Icon(own ? Icons.check_circle : Icons.lock_outline, size: 16, color: own ? VColors.green : VColors.muted)),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(it.weapon.isEmpty ? it.name : it.weapon, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700)),
                      Text(own ? 'OWNED' : (p == null ? priceLabel(d, it) : '${fmt(p)} VP'), maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: VText.b(10, color: own ? VColors.green : VColors.gold)),
                    ]),
                  ),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}

/// Insights → Skin lines: totals and the lines closest to complete.
class SkinLinesInsights extends StatefulWidget {
  const SkinLinesInsights({super.key});
  @override
  State<SkinLinesInsights> createState() => _SkinLinesInsightsState();
}

class _SkinLinesInsightsState extends State<SkinLinesInsights> {
  @override
  void initState() {
    super.initState();
    SkinLines.instance.ensure().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final all = SkinLines.instance.lines(s.catalog);
      if (all.isEmpty) return const SizedBox.shrink();
      final rows = [for (final l in all) (l, l.owned(d))];
      final ownedAll = rows.fold<int>(0, (x, r) => x + r.$2), totalAll = rows.fold<int>(0, (x, r) => x + r.$1.items.length);
      final started = rows.where((r) => r.$2 > 0).toList()..sort((a, b) => (b.$2 / b.$1.items.length).compareTo(a.$2 / a.$1.items.length));
      final complete = rows.where((r) => r.$2 == r.$1.items.length).length;
      return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Eyebrow('// SKIN LINES'),
          Text('SKIN LINE PROGRESS', style: VText.d(20, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: StatTile('${started.length}/${all.length}', 'LINES STARTED')),
            const SizedBox(width: 8),
            Expanded(child: StatTile('$complete', 'COMPLETE')),
            const SizedBox(width: 8),
            Expanded(child: StatTile(totalAll == 0 ? '—' : '${(ownedAll * 100 / totalAll).round()}%', 'OF ALL LINES')),
          ]),
          const SizedBox(height: 10),
          Text('TOTAL: $ownedAll OF $totalAll SKINS FROM SKIN LINES', style: VText.m(10)),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: totalAll == 0 ? 0 : ownedAll / totalAll, minHeight: 6, backgroundColor: VColors.panel2, color: VColors.red),
          const SizedBox(height: 12),
          for (final r in started.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(r.$1.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(15, weight: FontWeight.w800))),
                  Text('${r.$2}/${r.$1.items.length}', style: VText.m(10)),
                ]),
                const SizedBox(height: 3),
                LinearProgressIndicator(value: r.$2 / r.$1.items.length, minHeight: 4, backgroundColor: VColors.panel2, color: r.$2 == r.$1.items.length ? VColors.green : VColors.red),
              ]),
            ),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SkinLinesPage())),
            icon: const Icon(Icons.collections_bookmark_outlined, size: 18),
            label: const Text('SKIN LINE COLLECTOR'),
          ),
        ]),
      );
    });
  }
}
