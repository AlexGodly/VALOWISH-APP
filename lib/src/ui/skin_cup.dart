// Skin World Cup (13.0): knockout brackets of 4 to 64 cosmetics. Pick a
// favorite in each match until one is left. Saved and synced as `skinCups`
// (the same records on the website), shared as a code or a link that never
// expires and needs no server.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_data.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../engine/engine.dart' show uid;
import 'collection_actions.dart' show pickItems;
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

const kCupKinds = [
  ('skins', 'Skins', Icons.style_outlined),
  ('sprays', 'Sprays', Icons.format_paint_outlined),
  ('playercards', 'Player cards', Icons.badge_outlined),
  ('buddies', 'Buddies', Icons.toys_outlined),
  ('flex', 'Flex', Icons.auto_awesome_outlined),
  ('bundles', 'Bundles', Icons.inventory_2_outlined),
];
const kCupSizes = [4, 8, 16, 32, 64];
const kCupLinkBase = 'https://alexgodly.github.io/VALOWISH/app/?cup=';

String cupKindName(String k) => kCupKinds.where((x) => x.$1 == k).map((x) => x.$2).firstOrNull ?? 'Items';
IconData cupKindIcon(String k) => kCupKinds.where((x) => x.$1 == k).map((x) => x.$3).firstOrNull ?? Icons.style_outlined;

List<Map<String, dynamic>> skinCups(AppData d) => d.records('skinCups');

/// Saves without adding a line to the activity history (playing writes often).
void _saveCups(AppData d, List<Map<String, dynamic>> list) {
  d.db['skinCups'] = list;
  d.save();
}

void _updateCup(AppData d, String id, Map<String, dynamic> Function(Map<String, dynamic> c) f) =>
    _saveCups(d, [for (final c in skinCups(d)) c['id'] == id ? f(c) : c]);

List<String> _ids(dynamic v) => [for (final x in asList(v)) '$x'];

/// Where a cup stands: the current round, match, the two items, or the winner.
class CupState {
  CupState(Map<String, dynamic> c) {
    final entries = _ids(c['entries']);
    final picks = _ids(c['picks']);
    size = entries.length;
    total = math.max(0, size - 1);
    done = math.min(picks.length, total);
    var cur = entries;
    var p = 0;
    while (cur.length > 1) {
      final m = cur.length ~/ 2;
      if (picks.length - p < m) {
        roundSize = cur.length;
        match = picks.length - p;
        matches = m;
        a = cur[match * 2];
        b = cur[match * 2 + 1];
        return;
      }
      rounds.add(cur);
      cur = picks.sublist(p, p + m);
      p += m;
    }
    rounds.add(cur);
    winner = cur.isEmpty ? null : cur.first;
  }
  int size = 0, total = 0, done = 0, roundSize = 0, match = 0, matches = 0;
  String? a, b, winner;
  final List<List<String>> rounds = [];
  bool get finished => winner != null;
  double get progress => total == 0 ? 0 : done / total;
  String get roundName => roundName_(roundSize);
}

String cupSizeName(int n) => 'Bracket of $n';

String roundName_(int n) => n == 2 ? 'Final' : n == 4 ? 'Semi-finals' : n == 8 ? 'Quarter-finals' : 'Round of $n';

/// The items a winner beat on its way to the title, round by round.
List<(String round, String beat)> cupRoad(Map<String, dynamic> c) {
  final st = CupState(c);
  final w = st.winner;
  if (w == null) return const [];
  final out = <(String, String)>[];
  for (final r in st.rounds) {
    if (r.length < 2) continue;
    final i = r.indexOf(w);
    if (i < 0) continue;
    out.add((roundName_(r.length), r[i.isEven ? i + 1 : i - 1]));
  }
  return out;
}

String cupCode(Map<String, dynamic> c) {
  final j = {'v': 1, 'n': c['name'], 'b': c['by'], 'o': c['note'] ?? '', 'k': c['kind'], 'e': _ids(c['entries'])};
  return 'VWC1.${base64Url.encode(utf8.encode(jsonEncode(j))).replaceAll('=', '')}';
}

String cupLink(Map<String, dynamic> c) => '$kCupLinkBase${cupCode(c)}';

/// Reads a code or a link. Null when it isn't a World Cup.
Map<String, dynamic>? readCupCode(String text) {
  var t = text.trim();
  final m = RegExp(r'cup=([A-Za-z0-9._\-]+)').firstMatch(t);
  if (m != null) t = m[1]!;
  if (!t.startsWith('VWC1.')) return null;
  try {
    var b = t.substring(5);
    while (b.length % 4 != 0) {
      b += '=';
    }
    final j = asMap(jsonDecode(utf8.decode(base64Url.decode(b))));
    final e = _ids(j['e']);
    if (!kCupSizes.contains(e.length)) return null;
    return {
      'name': '${j['n'] ?? 'World Cup'}'.trim(),
      'by': '${j['b'] ?? ''}'.trim(),
      'note': '${j['o'] ?? ''}',
      'kind': '${j['k'] ?? 'skins'}',
      'entries': e,
    };
  } catch (_) {
    return null;
  }
}

Map<String, dynamic> _newCup(Map<String, dynamic> base, {bool shared = false}) => {
      'id': uid(),
      ...base,
      'picks': <String>[],
      'shared': shared,
      'fav': false,
      'plays': 0,
      'at': DateTime.now().toUtc().toIso8601String(),
      'used': DateTime.now().toUtc().toIso8601String(),
    };

String _fmtDate(String iso) {
  final t = DateTime.tryParse(iso)?.toLocal();
  if (t == null) return '';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${m[t.month - 1]} ${t.day}, ${t.year}';
}

Future<void> openSkinCups(BuildContext context, {String? importCode}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SkinCupScreen(importCode: importCode)));

/// Opens a cup link the web app was started with (…/app/?cup=…).
void openCupFromStartLink(BuildContext context) {
  if (!kIsWeb) return;
  final code = Uri.base.queryParameters['cup'];
  if (code != null && code.isNotEmpty) openSkinCups(context, importCode: code);
}

// ---------------------------------------------------------------- list

class SkinCupScreen extends StatefulWidget {
  const SkinCupScreen({super.key, this.importCode, this.embedded = false});
  final String? importCode;
  /// Inside a Discover tab: no top bar of its own.
  final bool embedded;
  @override
  State<SkinCupScreen> createState() => _SkinCupScreenState();
}

class _SkinCupScreenState extends State<SkinCupScreen> {
  String tab = 'mine', q = '', sort = 'used', kind = '';
  bool favOnly = false;

  @override
  void initState() {
    super.initState();
    if (widget.importCode != null) WidgetsBinding.instance.addPostFrameCallback((_) => _import(widget.importCode));
  }

  Future<void> _import([String? text]) async {
    final s = AppScope.of(context);
    var t = text;
    if (t == null) {
      final clip = (await Clipboard.getData('text/plain'))?.text ?? '';
      if (!mounted) return;
      t = await askText(context, title: 'IMPORT A WORLD CUP', hint: 'Paste a code or a link', initial: readCupCode(clip) != null ? clip.trim() : '');
    }
    if (t == null || t.trim().isEmpty || !mounted) return;
    final base = readCupCode(t);
    if (base == null) {
      toast(context, 'That isn\'t a World Cup code or link');
      return;
    }
    final c = _newCup(base, shared: true);
    _saveCups(s.data, [c, ...skinCups(s.data)]);
    setState(() => tab = 'shared');
    toast(context, 'Imported "${c['name']}"');
    await _play(c['id'] as String);
  }

  Future<void> _play(String id) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CupPlayScreen(id: id)));

  Future<void> _menu(Map<String, dynamic> c, String action) async {
    final s = AppScope.of(context);
    final d = s.data;
    final id = '${c['id']}';
    switch (action) {
      case 'play':
        await _play(id);
      case 'restart':
        _updateCup(d, id, (x) => {...x, 'picks': <String>[]});
        await _play(id);
      case 'reshuffle':
        final e = _ids(c['entries'])..shuffle();
        _updateCup(d, id, (x) => {...x, 'entries': e, 'picks': <String>[]});
        toast(context, 'New draw. Matches start over.');
      case 'rename':
        final n = await askText(context, title: 'RENAME', initial: '${c['name']}');
        if (n != null && n.trim().length >= 2) _updateCup(d, id, (x) => {...x, 'name': n.trim().substring(0, math.min(60, n.trim().length))});
      case 'link':
        await Clipboard.setData(ClipboardData(text: cupLink(c)));
        if (mounted) toast(context, 'Link copied. It opens on the website and never expires.');
      case 'code':
        await Clipboard.setData(ClipboardData(text: cupCode(c)));
        if (mounted) toast(context, 'Code copied. Others import it with Import code.');
      case 'copy':
        final copy = _newCup({'name': '${c['name']} (copy)', 'by': c['by'], 'note': c['note'] ?? '', 'kind': c['kind'], 'entries': _ids(c['entries'])});
        _saveCups(d, [copy, ...skinCups(d)]);
        setState(() => tab = 'mine');
        toast(context, 'Copied to your World Cups');
      case 'delete':
        if (await confirm(context, title: 'DELETE "${'${c['name']}'.toUpperCase()}"?', message: 'Removes this World Cup and its results.', ok: 'DELETE', danger: true)) {
          _saveCups(d, [for (final x in skinCups(d)) if (x['id'] != id) x]);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final all = skinCups(d);
      for (final k in {for (final c in all) '${c['kind']}'}) {
        s.catalog.ensure(k);
      }
      final mine = all.where((c) => c['shared'] != true).toList();
      final shared = all.where((c) => c['shared'] == true).toList();
      final winners = all.where((c) => CupState(c).finished).toList();
      var list = switch (tab) { 'shared' => shared, 'winners' => winners, _ => mine };
      final query = q.trim().toLowerCase();
      list = list.where((c) {
        if (favOnly && c['fav'] != true) return false;
        if (kind.isNotEmpty && c['kind'] != kind) return false;
        if (query.isEmpty) return true;
        final w = CupState(c).winner;
        return '${c['name']} ${c['by']} ${w == null ? '' : s.catalog.item(w).name}'.toLowerCase().contains(query);
      }).toList();
      list.sort((a, b) => switch (sort) {
            'name' => '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()),
            'size' => _ids(b['entries']).length.compareTo(_ids(a['entries']).length),
            'made' => '${b['at']}'.compareTo('${a['at']}'),
            _ => '${b['used']}'.compareTo('${a['used']}'),
          });
      final wide = MediaQuery.sizeOf(context).width >= 700;
      Widget tabBtn(String id, IconData icon, String label, int n) => Expanded(
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Material(
                color: tab == id ? VColors.red : Colors.transparent,
                shape: cutShape(cut: 8),
                child: InkWell(
                  onTap: () => setState(() => tab = id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(children: [
                      Icon(icon, size: 20, color: tab == id ? VColors.white : VColors.muted),
                      const SizedBox(height: 2),
                      Text('$label $n', style: VText.b(13, weight: FontWeight.w800, color: tab == id ? VColors.white : VColors.text)),
                    ]),
                  ),
                ),
              ),
            ),
          );
      return Scaffold(
        appBar: widget.embedded ? null : AppBar(title: const Text('SKIN WORLD CUP'), actions: [
          IconButton(
            tooltip: 'How it works',
            icon: const Icon(Icons.info_outline),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Skin World Cup'),
                content: const Text('Pick 4 to 64 skins, sprays, cards or buddies. They face each other two at a time: tap the one you like more and it goes on to the next round, until one is left.\n\n'
                    'Share a World Cup as a link or a code. Friends play the same draw and get their own winner. Links never expire.\n\n'
                    'Your World Cups sync with your VALOWISH account, on the app and the website.'),
                actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('GOT IT'))],
              ),
            ),
          ),
        ]),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                onPressed: () async {
                  final id = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const CupCreateScreen()));
                  if (id != null && mounted) setState(() => tab = 'mine');
                },
                icon: const Icon(Icons.add),
                label: const Text('NEW WORLD CUP'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                onPressed: _import,
                icon: const Icon(Icons.download),
                label: const Text('IMPORT CODE'),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Panel(
            padding: EdgeInsets.zero,
            child: Row(children: [
              tabBtn('mine', Icons.edit_outlined, 'Created', mine.length),
              tabBtn('shared', Icons.download_outlined, 'Imported', shared.length),
              tabBtn('winners', Icons.emoji_events_outlined, 'Winners', winners.length),
            ]),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search World Cups or winners', isDense: true), onChanged: (v) => setState(() => q = v))),
            const SizedBox(width: 6),
            PopupMenuButton<String>(
              tooltip: 'Sort and filter',
              icon: Badge(isLabelVisible: favOnly || kind.isNotEmpty, smallSize: 8, child: const Icon(Icons.tune)),
              onSelected: (v) => setState(() {
                if (v == 'fav') {
                  favOnly = !favOnly;
                } else if (v.startsWith('k:')) {
                  kind = v.substring(2);
                } else {
                  sort = v;
                }
              }),
              itemBuilder: (_) => [
                for (final x in const [('used', 'Last played'), ('made', 'Newest'), ('name', 'Name'), ('size', 'Biggest bracket')])
                  CheckedPopupMenuItem(value: x.$1, checked: sort == x.$1, child: Text('Sort: ${x.$2}')),
                const PopupMenuDivider(),
                CheckedPopupMenuItem(value: 'fav', checked: favOnly, child: const Text('Favorites only')),
                const PopupMenuDivider(),
                CheckedPopupMenuItem(value: 'k:', checked: kind.isEmpty, child: const Text('Any content')),
                for (final k in kCupKinds) CheckedPopupMenuItem(value: 'k:${k.$1}', checked: kind == k.$1, child: Text(k.$2)),
              ],
            ),
          ]),
          const SizedBox(height: 12),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(children: [
                Icon(tab == 'winners' ? Icons.emoji_events_outlined : Icons.sports_score, size: 44, color: VColors.muted),
                const SizedBox(height: 10),
                Muted(
                    all.isEmpty
                        ? 'No World Cups yet. Make one with New World Cup, or import a friend\'s code.'
                        : tab == 'winners'
                            ? 'Finish a World Cup and its winner shows here.'
                            : tab == 'shared'
                                ? 'World Cups you import from a code or a link show here.'
                                : 'Nothing matches.',
                    size: 13),
              ]),
            )
          else if (tab == 'winners')
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: wide ? 4 : 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.85,
              children: [for (final c in list) _WinnerTile(cup: c, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CupPlayScreen(id: '${c['id']}'))))],
            )
          else
            for (final c in list) Padding(padding: const EdgeInsets.only(bottom: 10), child: _CupCard(cup: c, onTap: () => _play('${c['id']}'), onMenu: (a) => _menu(c, a))),
        ]),
      );
    });
  }
}

class _CupCard extends StatelessWidget {
  const _CupCard({required this.cup, required this.onTap, required this.onMenu});
  final Map<String, dynamic> cup;
  final VoidCallback onTap;
  final void Function(String) onMenu;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final st = CupState(cup);
    final entries = _ids(cup['entries']);
    final cover = s.catalog.item(st.winner ?? (entries.isEmpty ? '' : entries.first));
    final k = '${cup['kind']}';
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 12, side: BorderSide(color: st.finished ? VColors.gold.withValues(alpha: 0.5) : VColors.line)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 92,
                height: 92,
                padding: const EdgeInsets.all(8),
                decoration: ShapeDecoration(color: VColors.bg, shape: cutShape(cut: 8)),
                child: Art(cover, height: 76),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(cupKindIcon(k), size: 14, color: VColors.red),
                    const SizedBox(width: 4),
                    Text(cupKindName(k), style: VText.b(12, color: VColors.red, weight: FontWeight.w700)),
                    if (cup['shared'] == true) ...[const SizedBox(width: 8), const Badge2('Imported', VColors.violet, small: true)],
                  ]),
                  const SizedBox(height: 2),
                  Text('${cup['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(22, weight: FontWeight.w900)),
                  Text(
                      '${cupSizeName(st.size)} · ${st.finished ? 'all ${st.total} matches done' : st.done == 0 ? 'not started' : '${st.done} of ${st.total} matches'}'
                      '${'${cup['by'] ?? ''}'.isEmpty ? '' : ' · by ${cup['by']}'}',
                      style: VText.b(12, color: VColors.muted)),
                  if (st.finished) ...[
                    const SizedBox(height: 4),
                    Row(children: [
                      const Icon(Icons.emoji_events, size: 15, color: VColors.gold),
                      const SizedBox(width: 4),
                      Expanded(child: Text(cover.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800))),
                    ]),
                  ],
                ]),
              ),
              PopupMenuButton<String>(
                onSelected: onMenu,
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'play', child: Text(st.finished ? 'See the result' : st.done == 0 ? 'Play' : 'Continue')),
                  if (st.done > 0) const PopupMenuItem(value: 'restart', child: Text('Play again')),
                  const PopupMenuItem(value: 'reshuffle', child: Text('New draw (shuffle)')),
                  const PopupMenuItem(value: 'link', child: Text('Copy share link')),
                  const PopupMenuItem(value: 'code', child: Text('Copy share code')),
                  const PopupMenuItem(value: 'rename', child: Text('Rename')),
                  const PopupMenuItem(value: 'copy', child: Text('Make a copy')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: VColors.red))),
                ],
              ),
            ]),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: st.progress, minHeight: 6, backgroundColor: VColors.line, color: st.finished ? VColors.gold : VColors.red),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Muted('Last played ${_fmtDate('${cup['used']}')}${(cup['plays'] as num? ?? 0) > 0 ? ' · finished ${cup['plays']}×' : ''}', size: 12)),
              IconButton(
                tooltip: cup['fav'] == true ? 'Remove from favorites' : 'Favorite',
                icon: Icon(cup['fav'] == true ? Icons.favorite : Icons.favorite_border, color: cup['fav'] == true ? VColors.red : VColors.muted),
                onPressed: () => _updateCup(s.data, '${cup['id']}', (x) => {...x, 'fav': x['fav'] != true}),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _WinnerTile extends StatelessWidget {
  const _WinnerTile({required this.cup, required this.onTap});
  final Map<String, dynamic> cup;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final w = s.catalog.item(CupState(cup).winner ?? '');
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 10, side: BorderSide(color: VColors.gold.withValues(alpha: 0.4))),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.emoji_events, color: VColors.gold, size: 18),
            Expanded(child: Center(child: Art(w, height: 70))),
            Text(w.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
            Text('${cup['name']} · ${cupSizeName(_ids(cup['entries']).length)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(10)),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- create

class CupCreateScreen extends StatefulWidget {
  const CupCreateScreen({super.key});
  @override
  State<CupCreateScreen> createState() => _CupCreateScreenState();
}

class _CupCreateScreenState extends State<CupCreateScreen> {
  int step = 0, size = 8;
  String kind = 'skins', source = 'all';
  final name = TextEditingController(), by = TextEditingController(), note = TextEditingController();
  final List<String> manual = [], random = [];
  List<String>? lastRandom;
  List<String>? order;
  Map<String, dynamic>? created;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final d = AppScope.of(context).data;
      by.text = d.name.isNotEmpty ? d.name : (d.isRiotProfile ? d.profileName.split('#').first : '');
      setState(() {});
    });
  }

  @override
  void dispose() {
    name.dispose();
    by.dispose();
    note.dispose();
    super.dispose();
  }

  List<String> get picked => [...manual, ...random];
  bool get infoOk => name.text.trim().length >= 2 && by.text.trim().isNotEmpty;

  List<Item> _pool(AppScope s) {
    final d = s.data;
    return s.catalog.kind(kind).where((x) {
      if (x.isDefault || !x.known) return false;
      if (source == 'wishlist' && !d.wishlist.contains(x.id)) return false;
      if (source == 'owned' && !d.owns(x.id)) return false;
      return !picked.contains(x.id);
    }).toList();
  }

  void _fill(AppScope s, {bool reroll = false}) {
    if (reroll) random.clear();
    final pool = _pool(s)..shuffle();
    final need = size - picked.length;
    if (pool.length < need) {
      toast(context, 'Not enough ${cupKindName(kind).toLowerCase()} ${source == 'all' ? '' : 'in your $source '}to fill every slot');
    }
    lastRandom = [...random];
    setState(() => random.addAll(pool.take(need).map((x) => x.id)));
  }

  Widget _stepper() {
    const labels = ['Details', 'Participants', 'Review'];
    return Panel(
      padding: const EdgeInsets.all(4),
      child: Row(children: [
        for (var i = 0; i < 3; i++)
          Expanded(
            child: InkWell(
              onTap: i < step || (i == 1 && infoOk) || (i == 2 && infoOk && picked.length == size) ? () => setState(() => step = i) : null,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: ShapeDecoration(color: step == i ? VColors.line : Colors.transparent, shape: cutShape(cut: 6)),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(i < step ? Icons.check : [Icons.edit_outlined, Icons.group_outlined, Icons.fact_check_outlined][i], size: 16, color: i <= step ? VColors.red : VColors.muted),
                  const SizedBox(width: 6),
                  Flexible(child: Text(labels[i], overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700, color: step == i ? VColors.text : VColors.muted))),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure(kind);
      if (created != null) return _done(context, s);
      final body = switch (step) { 0 => _info(s), 1 => _participants(s), _ => _review(s) };
      final canNext = step == 0 ? infoOk : step == 1 ? picked.length == size : true;
      return Scaffold(
        appBar: AppBar(title: const Text('NEW WORLD CUP')),
        body: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: _stepper()),
          Expanded(child: body),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Row(children: [
                if (step > 0) ...[
                  OutlinedButton(onPressed: () => setState(() => step--), style: OutlinedButton.styleFrom(padding: const EdgeInsets.all(16)), child: const Icon(Icons.arrow_back)),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                    onPressed: !canNext
                        ? null
                        : () {
                            if (step < 2) {
                              if (step == 1) order = [...picked];
                              setState(() => step++);
                              return;
                            }
                            final c = _newCup({
                              'name': name.text.trim(),
                              'by': by.text.trim(),
                              'note': note.text.trim(),
                              'kind': kind,
                              'entries': order ?? picked,
                            });
                            _saveCups(s.data, [c, ...skinCups(s.data)]);
                            setState(() => created = c);
                          },
                    icon: Icon(step == 2 ? Icons.check : Icons.arrow_forward),
                    label: Text(step == 0
                        ? 'NEXT'
                        : step == 1
                            ? (picked.length == size ? 'REVIEW' : '${size - picked.length} MORE TO PICK')
                            : 'CREATE WORLD CUP'),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      );
    });
  }

  Widget _field(String label, TextEditingController c, IconData icon, int max, String help, {bool required = true}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$label · ${required ? 'Required' : 'Optional'}', style: VText.b(13, color: VColors.muted, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          TextField(controller: c, maxLength: max, onChanged: (_) => setState(() {}), decoration: InputDecoration(prefixIcon: Icon(icon), helperText: help)),
        ]),
      );

  Widget _info(AppScope s) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 20), children: [
        _field('Title', name, Icons.edit_outlined, 60, '2 to 60 characters.'),
        _field('Your name', by, Icons.person_outline, 30, 'Shown to anyone you share it with.'),
        _field('Note', note, Icons.notes, 100, 'A line for players, like "Pick what you\'d buy".', required: false),
        Text('What competes', style: VText.d(18, weight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final k in kCupKinds)
            PremiumChip(
              avatar: Icon(k.$3, size: 16),
              label: Text(k.$2),
              selected: kind == k.$1,
              showCheckmark: false,
              onSelected: (_) => setState(() {
                if (kind != k.$1) {
                  manual.clear();
                  random.clear();
                }
                kind = k.$1;
              }),
            ),
        ]),
        const SizedBox(height: 18),
        Text('Bracket size', style: VText.d(18, weight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final n in kCupSizes)
            PremiumChip(
              avatar: const Icon(Icons.emoji_events_outlined, size: 16),
              label: Text('$n · ${n - 1} matches'),
              selected: size == n,
              showCheckmark: false,
              onSelected: (_) => setState(() {
                size = n;
                while (picked.length > size) {
                  if (random.isNotEmpty) {
                    random.removeLast();
                  } else {
                    manual.removeLast();
                  }
                }
              }),
            ),
        ]),
      ]);

  Widget _participants(AppScope s) {
    final left = size - picked.length;
    final w = MediaQuery.sizeOf(context).width;
    Widget action(IconData icon, String label, VoidCallback? onTap, {bool hot = false}) => Expanded(
          child: Material(
            color: hot && onTap != null ? VColors.red : VColors.panel,
            shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
            child: InkWell(
              onTap: onTap,
              child: Opacity(
                opacity: onTap == null ? 0.4 : 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
                  child: Column(children: [
                    Icon(icon, color: hot && onTap != null ? VColors.white : VColors.text),
                    const SizedBox(height: 6),
                    Text(label, textAlign: TextAlign.center, style: VText.b(12, weight: FontWeight.w800, color: hot && onTap != null ? VColors.white : VColors.text)),
                  ]),
                ),
              ),
            ),
          ),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
      Row(children: [
        Expanded(child: Text('${picked.length} / $size picked', style: VText.d(24, weight: FontWeight.w900))),
        Text('${manual.length} chosen · ${random.length} random', style: VText.m(10)),
      ]),
      const SizedBox(height: 8),
      ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: picked.length / size, minHeight: 6, backgroundColor: VColors.line, color: VColors.red)),
      const SizedBox(height: 12),
      Row(children: [
        action(Icons.add, 'Choose', left == 0
            ? null
            : () async {
                final ids = await pickItems(context, title: 'CHOOSE ${cupKindName(kind).toUpperCase()}', kinds: [kind], max: left, already: picked.toSet());
                if (ids != null) setState(() => manual.addAll(ids.where((i) => !picked.contains(i)).take(size - picked.length)));
              }),
        const SizedBox(width: 8),
        action(Icons.casino_outlined, 'Fill $left at random', left == 0 ? null : () => _fill(s), hot: true),
        const SizedBox(width: 8),
        action(Icons.refresh, 'Reroll random', random.isEmpty ? null : () => _fill(s, reroll: true)),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        const Text('Random from'),
        const SizedBox(width: 8),
        for (final x in const [('all', 'Everything'), ('wishlist', 'Wishlist'), ('owned', 'Owned')])
          Padding(padding: const EdgeInsets.only(right: 6), child: PremiumChip(label: Text(x.$2), selected: source == x.$1, onSelected: (_) => setState(() => source = x.$1))),
        const Spacer(),
        if (lastRandom != null)
          TextButton.icon(
            onPressed: () => setState(() {
              random
                ..clear()
                ..addAll(lastRandom!);
              lastRandom = null;
            }),
            icon: const Icon(Icons.undo, size: 16),
            label: const Text('UNDO RANDOM'),
          ),
      ]),
      const SizedBox(height: 10),
      GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: w >= 900 ? 5 : w >= 600 ? 4 : 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.95,
        children: [
          for (var i = 0; i < picked.length; i++)
            Builder(builder: (context) {
              final id = picked[i];
              final it = s.catalog.item(id);
              final isManual = i < manual.length;
              return Container(
                padding: const EdgeInsets.all(8),
                decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Badge2(isManual ? 'Chosen' : 'Random', isManual ? VColors.red : VColors.violet, small: true),
                    const Spacer(),
                    InkWell(
                      onTap: () => setState(() => isManual ? manual.remove(id) : random.remove(id)),
                      child: const Padding(padding: EdgeInsets.all(2), child: Icon(Icons.close, size: 18, color: VColors.muted)),
                    ),
                  ]),
                  Expanded(child: Art(it, height: 70)),
                  Text('#${i + 1}', textAlign: TextAlign.center, style: VText.m(9)),
                  Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.b(13, weight: FontWeight.w800)),
                ]),
              );
            }),
          if (left > 0)
            InkWell(
              onTap: () async {
                final ids = await pickItems(context, title: 'CHOOSE ${cupKindName(kind).toUpperCase()}', kinds: [kind], max: left, already: picked.toSet());
                if (ids != null) setState(() => manual.addAll(ids.where((i) => !picked.contains(i)).take(size - picked.length)));
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: ShapeDecoration(shape: cutShape(cut: 10, side: BorderSide(color: VColors.red.withValues(alpha: 0.4)))),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const CircleAvatar(radius: 24, backgroundColor: VColor(0x33FF4655), child: Icon(Icons.add, color: VColors.red)),
                  const SizedBox(height: 8),
                  Text('$left slot${left == 1 ? '' : 's'} left', style: VText.d(18, weight: FontWeight.w900)),
                  const Muted('Choose several at once.', size: 11),
                ]),
              ),
            ),
        ],
      ),
    ]);
  }

  Widget _review(AppScope s) {
    final o = order ?? picked;
    final w = MediaQuery.sizeOf(context).width;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name.text.trim(), style: VText.d(26, weight: FontWeight.w900)),
          Muted('by ${by.text.trim()}', size: 13),
          if (note.text.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(note.text.trim(), style: VText.b(13))),
          const SizedBox(height: 6),
          Text('${cupKindName(kind)} · ${cupSizeName(size)} · ${size - 1} matches', style: VText.b(14, color: VColors.red, weight: FontWeight.w800)),
        ]),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: OutlinedButton.icon(onPressed: () => setState(() => step = 1), icon: const Icon(Icons.edit_outlined), label: const Text('EDIT PICKS'))),
        const SizedBox(width: 8),
        Expanded(child: OutlinedButton.icon(onPressed: () => setState(() => order = [...o]..shuffle()), icon: const Icon(Icons.shuffle), label: const Text('SHUFFLE DRAW'))),
      ]),
      const SizedBox(height: 6),
      const Muted('Matches go in this order: #1 against #2, #3 against #4, and so on. Long-press and drag to move one.', size: 11),
      const SizedBox(height: 8),
      ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorder: (a, b) => setState(() {
          final l = [...o];
          final x = l.removeAt(a);
          l.insert(b > a ? b - 1 : b, x);
          order = l;
        }),
        children: [
          for (var i = 0; i < o.length; i++)
            ReorderableDelayedDragStartListener(
              key: ValueKey(o[i]),
              index: i,
              child: Container(
                margin: EdgeInsets.only(bottom: i.isOdd ? 12 : 4),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line))),
                child: Row(children: [
                  SizedBox(width: 30, child: Text('#${i + 1}', style: VText.d(15, color: VColors.red, weight: FontWeight.w900))),
                  SizedBox(width: w >= 600 ? 120 : 80, height: 40, child: Art(s.catalog.item(o[i]), height: 40)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(s.catalog.item(o[i]).name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w700))),
                  if (i.isEven) Text('VS', style: VText.m(9, color: VColors.red)),
                  const Icon(Icons.drag_indicator, color: VColors.muted),
                ]),
              ),
            ),
        ],
      ),
    ]);
  }

  Widget _done(BuildContext context, AppScope s) {
    final c = created!;
    Widget act(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: Material(
            color: VColors.panel,
            shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
                child: Column(children: [Icon(icon), const SizedBox(height: 6), Text(label, textAlign: TextAlign.center, style: VText.b(12, weight: FontWeight.w800))]),
              ),
            ),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('NEW WORLD CUP')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const SizedBox(height: 30),
        Panel(
          accent: VColors.red,
          child: Column(children: [
            const CircleAvatar(radius: 40, backgroundColor: VColor(0x33FF4655), child: Icon(Icons.check, size: 40, color: VColors.red)),
            const SizedBox(height: 12),
            Text('World Cup ready', style: VText.b(18, color: VColors.red, weight: FontWeight.w800)),
            Text('${c['name']}', textAlign: TextAlign.center, style: VText.d(30, weight: FontWeight.w900)),
            Muted('${cupSizeName(_ids(c['entries']).length)} · ${_ids(c['entries']).length} ${cupKindName('${c['kind']}').toLowerCase()}', size: 13),
            const SizedBox(height: 12),
            const Muted('Share links and codes never expire. Anyone who opens one plays the same draw and gets their own winner.', size: 12),
          ]),
        ),
        const SizedBox(height: 20),
        Row(children: [
          act(Icons.share_outlined, 'Copy share link', () async {
            await Clipboard.setData(ClipboardData(text: cupLink(c)));
            if (context.mounted) toast(context, 'Link copied');
          }),
          const SizedBox(width: 8),
          act(Icons.copy, 'Copy share code', () async {
            await Clipboard.setData(ClipboardData(text: cupCode(c)));
            if (context.mounted) toast(context, 'Code copied');
          }),
          const SizedBox(width: 8),
          act(Icons.list, 'My World Cups', () => Navigator.pop(context, '${c['id']}')),
        ]),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18)),
          onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => CupPlayScreen(id: '${c['id']}'))),
          icon: const Icon(Icons.play_arrow),
          label: const Text('PLAY NOW'),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- play

class CupPlayScreen extends StatefulWidget {
  const CupPlayScreen({super.key, required this.id});
  final String id;
  @override
  State<CupPlayScreen> createState() => _CupPlayScreenState();
}

class _CupPlayScreenState extends State<CupPlayScreen> {
  String? flash;

  Future<void> _pick(AppData d, Map<String, dynamic> c, String id) async {
    if (flash != null) return;
    setState(() => flash = id);
    await Future<void>.delayed(const Duration(milliseconds: 260));
    if (!mounted) return;
    final picks = [..._ids(c['picks']), id];
    final finished = picks.length >= _ids(c['entries']).length - 1;
    _updateCup(d, widget.id, (x) => {
          ...x,
          'picks': picks,
          'used': DateTime.now().toUtc().toIso8601String(),
          if (finished) 'plays': ((x['plays'] as num?) ?? 0) + 1,
          if (finished) 'wonAt': DateTime.now().toUtc().toIso8601String(),
        });
    setState(() => flash = null);
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final c = skinCups(d).where((x) => x['id'] == widget.id).firstOrNull;
      if (c == null) return Scaffold(appBar: AppBar(), body: const Center(child: Muted('This World Cup was deleted.')));
      s.catalog.ensure('${c['kind']}');
      final st = CupState(c);
      if (st.finished) return _winner(context, s, c, st);
      final wide = MediaQuery.sizeOf(context).width >= 700;
      Widget side(String id) {
        final it = s.catalog.item(id);
        final on = flash == id, off = flash != null && flash != id;
        return Expanded(
          child: AnimatedScale(
            scale: on ? 1.03 : off ? 0.96 : 1,
            duration: const Duration(milliseconds: 200),
            child: AnimatedOpacity(
              opacity: off ? 0.35 : 1,
              duration: const Duration(milliseconds: 200),
              child: Material(
                color: VColors.panel,
                shape: cutShape(cut: 14, side: BorderSide(color: on ? VColors.red : VColors.line, width: on ? 2 : 1)),
                child: InkWell(
                  onTap: () => _pick(d, c, id),
                  child: Stack(children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(children: [
                        Expanded(child: Center(child: Art(it, height: wide ? 220 : 150))),
                        Text(it.name, textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
                        if (it.weapon.isNotEmpty || it.edition.isNotEmpty)
                          Muted([if (it.weapon.isNotEmpty) it.weapon, if (it.edition.isNotEmpty) it.edition].join(' · '), size: 13),
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          if (d.owns(id)) const Padding(padding: EdgeInsets.all(4), child: Badge2('Owned', VColors.green, small: true)),
                          if (d.wishlist.contains(id)) const Padding(padding: EdgeInsets.all(4), child: Badge2('Wishlist', VColors.red, small: true)),
                        ]),
                      ]),
                    ),
                    Positioned(
                      right: 6,
                      top: 6,
                      child: IconButton(tooltip: 'Details', icon: const Icon(Icons.info_outline, color: VColors.muted), onPressed: () => openSkin(context, id)),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        );
      }

      const vs = CircleAvatar(radius: 26, backgroundColor: VColors.bg, child: CircleAvatar(radius: 22, backgroundColor: VColors.red, child: Text('VS', style: TextStyle(fontWeight: FontWeight.w900, color: VColors.white))));
      return Scaffold(
        appBar: AppBar(title: Text('${c['name']}'), actions: [
          IconButton(
            tooltip: 'Undo last pick',
            icon: const Icon(Icons.undo),
            onPressed: st.done == 0 ? null : () => _updateCup(d, widget.id, (x) => {...x, 'picks': _ids(x['picks'])..removeLast()}),
          ),
          IconButton(tooltip: 'Bracket', icon: const Icon(Icons.account_tree_outlined), onPressed: () => _showBracket(context, s, c)),
        ]),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if ('${c['by'] ?? ''}'.isNotEmpty || '${c['note'] ?? ''}'.isNotEmpty)
                Muted(['${c['by'] ?? ''}'.isEmpty ? '' : 'by ${c['by']}', '${c['note'] ?? ''}'].where((x) => x.isNotEmpty).join(' · '), size: 13),
              const SizedBox(height: 8),
              Row(children: [
                Badge2('${st.roundName} · Match ${st.match + 1} / ${st.matches}', VColors.red),
                const Spacer(),
                Text('${st.done} / ${st.total} done', style: VText.b(13, color: VColors.muted, weight: FontWeight.w700)),
              ]),
              const SizedBox(height: 8),
              ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: st.progress, minHeight: 6, backgroundColor: VColors.line, color: VColors.red)),
              const SizedBox(height: 12),
              Expanded(
                child: Stack(alignment: Alignment.center, children: [
                  wide
                      ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [side(st.a!), const SizedBox(width: 14), side(st.b!)])
                      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [side(st.a!), const SizedBox(height: 14), side(st.b!)]),
                  vs,
                ]),
              ),
              const SizedBox(height: 8),
              const Muted('Tap the one you like more.', size: 12),
            ]),
          ),
        ),
      );
    });
  }

  void _showBracket(BuildContext context, AppScope s, Map<String, dynamic> c) {
    final st = CupState(c);
    final rounds = [...st.rounds];
    final entries = _ids(c['entries']);
    // The round being played, with what's known of it.
    if (!st.finished) {
      var cur = entries;
      var p = 0;
      final picks = _ids(c['picks']);
      while (cur.length > 1) {
        final m = cur.length ~/ 2;
        if (picks.length - p < m) break;
        cur = picks.sublist(p, p + m);
        p += m;
      }
      if (rounds.isEmpty || rounds.last.length != cur.length) rounds.add(cur);
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.85,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Bracket', style: VText.d(24, weight: FontWeight.w900)),
          for (final r in rounds) ...[
            const SizedBox(height: 12),
            Eyebrow(r.length == 1 ? 'Winner' : roundName_(r.length)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (var i = 0; i < r.length; i++)
                Container(
                  width: 150,
                  padding: const EdgeInsets.all(6),
                  decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 6, side: const BorderSide(color: VColors.line))),
                  child: Row(children: [
                    SizedBox(width: 50, height: 26, child: Art(s.catalog.item(r[i]), height: 26)),
                    const SizedBox(width: 6),
                    Expanded(child: Text(s.catalog.item(r[i]).name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(11))),
                  ]),
                ),
            ]),
          ],
        ]),
      ),
    );
  }

  Widget _winner(BuildContext context, AppScope s, Map<String, dynamic> c, CupState st) {
    final d = s.data;
    final it = s.catalog.item(st.winner!);
    final road = cupRoad(c);
    final inWish = d.wishlist.contains(it.id), owned = d.owns(it.id);
    Widget act(IconData icon, String label, VoidCallback? onTap) => Expanded(
          child: Material(
            color: VColors.panel,
            shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
            child: InkWell(
              onTap: onTap,
              child: Opacity(
                opacity: onTap == null ? 0.5 : 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
                  child: Column(children: [Icon(icon), const SizedBox(height: 6), Text(label, textAlign: TextAlign.center, style: VText.b(12, weight: FontWeight.w800))]),
                ),
              ),
            ),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text('${c['name']}'), actions: [
        IconButton(tooltip: 'Undo last pick', icon: const Icon(Icons.undo), onPressed: () => _updateCup(d, widget.id, (x) => {...x, 'picks': _ids(x['picks'])..removeLast()})),
        IconButton(tooltip: 'Bracket', icon: const Icon(Icons.account_tree_outlined), onPressed: () => _showBracket(context, s, c)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Panel(
          accent: VColors.gold,
          child: Column(children: [
            const CircleAvatar(radius: 34, backgroundColor: VColor(0x33F0B232), child: Icon(Icons.emoji_events, size: 36, color: VColors.gold)),
            const SizedBox(height: 10),
            SizedBox(height: 180, child: Art(it, height: 180)),
            const SizedBox(height: 10),
            Text('Winner', style: VText.b(16, color: VColors.gold, weight: FontWeight.w800)),
            Text(it.name, textAlign: TextAlign.center, style: VText.d(32, weight: FontWeight.w900)),
            if (it.weapon.isNotEmpty) Muted(it.weapon, size: 14),
            const SizedBox(height: 6),
            Muted('${c['name']}${'${c['by'] ?? ''}'.isEmpty ? '' : ' · by ${c['by']}'} · ${cupSizeName(st.size)}', size: 12),
          ]),
        ),
        const SizedBox(height: 14),
        Row(children: [
          act(Icons.replay, 'Play again', () => _updateCup(d, widget.id, (x) => {...x, 'picks': <String>[]})),
          const SizedBox(width: 8),
          act(owned ? Icons.check : inWish ? Icons.favorite : Icons.favorite_border, owned ? 'Already owned' : inWish ? 'In wishlist' : 'Add to wishlist',
              owned || inWish
                  ? null
                  : () {
                      d.addAll('wishlist', [it.id]);
                      toast(context, 'Added to your wishlist');
                    }),
          const SizedBox(width: 8),
          act(Icons.info_outline, 'Details', () => openSkin(context, it.id)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          act(Icons.share_outlined, 'Share result', () async {
            final text = 'My ${c['name']} winner: ${it.name}${road.isEmpty ? '' : ' (beat ${road.map((r) => s.catalog.item(r.$2).name).join(', ')})'}. Play it: ${cupLink(c)}';
            await Clipboard.setData(ClipboardData(text: text));
            if (context.mounted) toast(context, 'Result copied');
          }),
          const SizedBox(width: 8),
          act(Icons.shuffle, 'New draw', () {
            final e = _ids(c['entries'])..shuffle();
            _updateCup(d, widget.id, (x) => {...x, 'entries': e, 'picks': <String>[]});
          }),
        ]),
        if (road.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('Road to the win', style: VText.d(20, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          for (final r in road)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Panel(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(children: [
                  SizedBox(width: 110, child: Text(r.$1, style: VText.b(12, color: VColors.red, weight: FontWeight.w800))),
                  const Text('beat  ', style: TextStyle(color: VColors.muted)),
                  SizedBox(width: 60, height: 30, child: Art(s.catalog.item(r.$2), height: 30)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(s.catalog.item(r.$2).name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700))),
                ]),
              ),
            ),
        ],
      ]),
    );
  }
}
