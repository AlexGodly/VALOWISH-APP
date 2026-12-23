// 12.0: Lineups. Yours: where to stand and where it lands on the minimap, with
// the ability, side, difficulty, notes and video or picture links, synced with
// your VALOWISH account. Community: tracker.gg's lineup guides, by map and agent.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/discover_data.dart';
import '../data/playbook.dart';
import '../riot/riot_web_auth.dart' show riotWebViewSupported;
import 'discover_screen.dart' show agentColor;
import 'net_image.dart';
import 'plan_canvas.dart';
import 'playbook_screen.dart' show planMaps;
import 'theme.dart';
import 'widgets.dart';

Future<void> openLineups(BuildContext context, {String map = '', String agent = ''}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => LineupsScreen(map: map, agent: agent)));

class LineupsScreen extends StatefulWidget {
  const LineupsScreen({super.key, this.embedded = false, this.map = '', this.agent = ''});
  final bool embedded;
  final String map, agent;
  @override
  State<LineupsScreen> createState() => _LineupsScreenState();
}

class _LineupsScreenState extends State<LineupsScreen> {
  late String map = widget.map, agent = widget.agent;
  String side = 'all', tab = 'mine';
  bool favOnly = false;
  // 13.0 notebook: status, search, ability and tag filters.
  String status = 'all', q = '', ability = '', tag = '';

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureMaps();
    DiscoverData.instance.ensureAgents();
  }

  @override
  void dispose() {
    mapCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([DiscoverData.instance, s.data]),
      builder: (context, _) {
        final maps = planMaps().where((m) => m.sites.isNotEmpty).toList();
        if (map.isEmpty && maps.isNotEmpty) map = maps.first.id;
        final m = maps.where((x) => x.id == map).firstOrNull;
        final agents = [...DiscoverData.instance.agents]..sort((a, b) => a.name.compareTo(b.name));
        final store = Lineups(s.data);
        final base = store.all.where((l) => l.map == map && (agent.isEmpty || l.agent == agent) && (side == 'all' || l.side == side) && (!favOnly || l.favorite)).toList();
        final query = q.trim().toLowerCase();
        final mine = base.where((l) {
          if (status != 'all' && l.status != status) return false;
          if (ability.isNotEmpty && l.ability != ability) return false;
          if (tag.isNotEmpty && !l.tags.contains(tag)) return false;
          if (query.isEmpty) return true;
          final ag = DiscoverData.instance.agent(l.agent);
          final ab = ag?.abilities.where((b) => b.slot == l.ability).firstOrNull;
          return '${l.title} ${l.place} ${l.notes} ${ag?.name ?? ''} ${ab?.name ?? ''} ${l.tags.join(' ')}'.toLowerCase().contains(query);
        }).toList()
          ..sort((a, b) => (b.favorite ? 1 : 0) - (a.favorite ? 1 : 0));
        final filters = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('LINEUPS', style: VText.d(26, weight: FontWeight.w900))),
            if (tab == 'mine') ...[
              IconButton(tooltip: 'Paste a shared lineup', icon: const Icon(Icons.link), onPressed: () => _import(store)),
              IconButton.filled(tooltip: 'New lineup', icon: const Icon(Icons.add), onPressed: () => _edit(null)),
            ],
          ]),
          const SizedBox(height: 8),
          CutTabs(tabs: const [('mine', 'Mine'), ('find', 'Find lineups')], value: tab, onChanged: (v) => setState(() => tab = v)),
          const SizedBox(height: 10),
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: maps.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final x = maps[i];
                final on = x.id == map;
                return GestureDetector(
                  onTap: () => setState(() => map = x.id),
                  child: Container(
                    width: 110,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: on ? VColors.red : VColors.line, width: on ? 2 : 1)),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(fit: StackFit.expand, children: [
                      webImage(x.listImage, fit: BoxFit.cover),
                      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xCC0B1015), Color(0x000B1015)]))),
                      Padding(padding: const EdgeInsets.all(8), child: Align(alignment: Alignment.bottomLeft, child: Text(x.name.toUpperCase(), style: VText.d(15, weight: FontWeight.w900)))),
                    ]),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 52,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              _agentChip(null, agent.isEmpty, () => setState(() => agent = '')),
              for (final a in agents) _agentChip(a, agent == a.id, () => setState(() => agent = agent == a.id ? '' : a.id)),
            ]),
          ),
          if (tab == 'mine') ...[
            const SizedBox(height: 6),
            Row(children: [
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [ButtonSegment(value: 'all', label: Text('Both')), ButtonSegment(value: 'attack', label: Text('Attack')), ButtonSegment(value: 'defense', label: Text('Defense'))],
                selected: {side},
                onSelectionChanged: (v) => setState(() => side = v.first),
              ),
              const SizedBox(width: 8),
              FilterChip(avatar: const Icon(Icons.star_border, size: 16), label: const Text('Favorites'), selected: favOnly, onSelected: (v) => setState(() => favOnly = v)),
            ]),
            ..._notebookFilters(base),
          ],
          const SizedBox(height: 10),
        ]);
        final content = tab == 'find' ? _find(m) : [_notebookCard(store, base), const SizedBox(height: 10), ..._mine(store, m, mine)];
        final body = ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, widget.embedded ? 160 : 100), children: [filters, ...content]);
        return widget.embedded ? body : Scaffold(appBar: AppBar(title: const Text('LINEUPS')), body: body);
      },
    );
  }

  // ------------------------------------------------ 13.0 notebook

  List<Widget> _notebookFilters(List<Lineup> base) {
    int n(String st) => base.where((l) => st == 'all' || l.status == st).length;
    final a = DiscoverData.instance.agent(agent);
    final slots = <String>{for (final l in base) l.ability}.toList()..sort((x, y) => _keyOf(x).compareTo(_keyOf(y)));
    final tags = <String>{for (final l in base) ...l.tags}.toList()..sort();
    return [
      const SizedBox(height: 8),
      SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final st in ['all', ...kLineupStatus])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                avatar: st == 'all' ? null : Icon(_statusIcon(st), size: 16, color: _statusColor(st)),
                label: Text('${st == 'all' ? 'All' : _statusName(st)} ${n(st)}'),
                selected: status == st,
                showCheckmark: false,
                onSelected: (_) => setState(() => status = st),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 6),
      TextField(
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search names, notes, abilities and tags', isDense: true),
        onChanged: (v) => setState(() => q = v),
      ),
      if (slots.length > 1) ...[
        const SizedBox(height: 6),
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text('Any ability ${base.length}'), selected: ability.isEmpty, showCheckmark: false, onSelected: (_) => setState(() => ability = ''))),
            for (final sl in slots)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  avatar: () {
                    final ab = a?.abilities.where((b) => b.slot == sl).firstOrNull;
                    return ab == null ? null : SizedBox(width: 18, height: 18, child: webImage(ab.icon, fit: BoxFit.contain));
                  }(),
                  label: Text('${_keyOf(sl)}${a == null ? '' : ' · ${a.abilities.where((b) => b.slot == sl).firstOrNull?.name ?? ''}'} ${base.where((l) => l.ability == sl).length}'),
                  selected: ability == sl,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => ability = ability == sl ? '' : sl),
                ),
              ),
          ]),
        ),
      ],
      if (tags.isNotEmpty) ...[
        const SizedBox(height: 6),
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final t in tags)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(label: Text('#$t ${base.where((l) => l.tags.contains(t)).length}'), selected: tag == t, onSelected: (_) => setState(() => tag = tag == t ? '' : t)),
              ),
          ]),
        ),
      ],
    ];
  }

  Widget _notebookCard(Lineups store, List<Lineup> base) {
    if (base.isEmpty) return const SizedBox.shrink();
    final learning = base.where((l) => l.status == 'learning').length, mastered = base.where((l) => l.status == 'mastered').length;
    final due = _dueForReview(base);
    final pct = (mastered / base.length * 100).round();
    Widget stat(String v, String k, Color c) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v, style: VText.d(24, weight: FontWeight.w900, color: c)),
            Text(k.toUpperCase(), style: VText.m(9)),
          ]),
        );
    return Panel(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.menu_book_outlined, color: VColors.red),
          const SizedBox(width: 8),
          Expanded(child: Text('NOTEBOOK', style: VText.d(18, weight: FontWeight.w900))),
          Text('$pct% mastered', style: VText.b(12, color: VColors.muted, weight: FontWeight.w700)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          stat('${base.length}', 'Saved here', VColors.text),
          stat('$learning', 'Learning', _statusColor('learning')),
          stat('$mastered', 'Mastered', _statusColor('mastered')),
        ]),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: SizedBox(
            height: 7,
            child: Row(children: [
              if (mastered > 0) Expanded(flex: mastered, child: ColoredBox(color: _statusColor('mastered'))),
              if (learning > 0) Expanded(flex: learning, child: ColoredBox(color: _statusColor('learning'))),
              if (base.length - mastered - learning > 0) Expanded(flex: base.length - mastered - learning, child: const ColoredBox(color: VColors.line)),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ReviewScreen(ids: [for (final l in due) l.id]))),
          icon: const Icon(Icons.style_outlined),
          label: Text(learning > 0 ? 'REVIEW ${due.length} · LEARNING FIRST' : 'REVIEW ${due.length}'),
        ),
      ]),
    );
  }

  Widget _agentChip(AgentInfo? a, bool on, VoidCallback tap) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Tooltip(
          message: a?.name ?? 'All agents',
          child: GestureDetector(
            onTap: tap,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(shape: BoxShape.circle, color: a == null ? VColors.panel : agentColor(a), border: Border.all(color: on ? VColors.red : VColors.line, width: on ? 3 : 1)),
              clipBehavior: Clip.antiAlias,
              child: a == null ? const Center(child: Text('ALL', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11))) : webImage(a.icon, fit: BoxFit.cover),
            ),
          ),
        ),
      );

  final mapCtl = TransformationController();

  List<Widget> _mine(Lineups store, MapInfo? m, List<Lineup> list) {
    Widget markers(Size size) {
      final flip = side == 'defense';
      // Lineups thrown from the same spot share one pin with a count.
      final groups = <List<Lineup>>[];
      for (final l in list) {
        final g = groups.where((g) => (g.first.from.$1 - l.from.$1).abs() < 0.03 && (g.first.from.$2 - l.from.$2).abs() < 0.03).firstOrNull;
        if (g == null) {
          groups.add([l]);
        } else {
          g.add(l);
        }
      }
      return Stack(children: [
        Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _LinesPainter(list, flip)))),
        for (final l in list) _dot(l, l.to, size, flip, stand: false),
        for (final g in groups) g.length == 1 ? _dot(g.first, g.first.from, size, flip, stand: true) : _groupDot(store, g, size, flip),
      ]);
    }

    void zoom(double f) {
      final sc = (mapCtl.value.getMaxScaleOnAxis() * f).clamp(1.0, 4.0);
      final w = MediaQuery.sizeOf(context).width / 2;
      mapCtl.value = Matrix4.diagonal3Values(sc, sc, 1)..setTranslationRaw(w * (1 - sc), w * (1 - sc), 0);
    }

    return [
      Container(
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 14, side: const BorderSide(color: VColors.line))),
        padding: const EdgeInsets.all(8),
        child: Stack(children: [
          InteractiveViewer(
            transformationController: mapCtl,
            maxScale: 4,
            child: ColoredBox(color: const Color(0xFF0F1923), child: PlanCanvas(map: m, items: const [], flip: side == 'defense', extra: [(s) => SizedBox(width: s.width, height: s.height, child: markers(s))])),
          ),
          Positioned(
            right: 4,
            top: 4,
            child: Column(children: [
              IconButton.filledTonal(tooltip: 'Zoom in', icon: const Icon(Icons.add), onPressed: () => zoom(1.4)),
              IconButton.filledTonal(tooltip: 'Zoom out', icon: const Icon(Icons.remove), onPressed: () => zoom(1 / 1.4)),
              IconButton.filledTonal(tooltip: 'Fit', icon: const Icon(Icons.fit_screen_outlined), onPressed: () => mapCtl.value = Matrix4.identity()),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 6),
      const Muted('Agent icon = where to stand · ability icon = where it lands. Tap one to open it.', size: 11),
      const SizedBox(height: 12),
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(children: [
            Text(store.all.any((l) => l.map == map) && (status != 'all' || q.isNotEmpty || ability.isNotEmpty || tag.isNotEmpty) ? 'NOTHING MATCHES' : 'NO LINEUPS HERE YET', style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Muted('Save the lineups you use: where to stand, where it lands, and a video or picture to remember it.', size: 12),
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: () => _edit(null), icon: const Icon(Icons.add), label: const Text('NEW LINEUP')),
          ]),
        ),
      for (final l in list) Padding(padding: const EdgeInsets.only(bottom: 8), child: _card(store, l)),
    ];
  }

  Widget _groupDot(Lineups store, List<Lineup> g, Size size, bool flip) {
    final (x, y) = shown(g.first.from.$1, g.first.from.$2, flip);
    final a = DiscoverData.instance.agent(g.first.agent);
    const s = 30.0;
    return Positioned(
      left: x * size.width - s / 2,
      top: y * size.height - s / 2,
      child: GestureDetector(
        onTap: () async {
          final pick = await showModalBottomSheet<Lineup>(
            context: context,
            backgroundColor: VColors.panel,
            builder: (c) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(title: Text('${g.length} LINEUPS FROM THIS SPOT', style: VText.d(18, weight: FontWeight.w900))),
                for (final l in g) ListTile(title: Text(l.title), subtitle: Text(_statusName(l.status)), onTap: () => Navigator.pop(c, l)),
              ]),
            ),
          );
          if (pick != null && mounted) _detail(store, pick);
        },
        child: Badge(
          label: Text('${g.length}'),
          backgroundColor: VColors.red,
          child: Container(
            width: s,
            height: s,
            decoration: BoxDecoration(shape: BoxShape.circle, color: a == null ? VColors.raised : agentColor(a), border: Border.all(color: VColors.gold, width: 2)),
            clipBehavior: Clip.antiAlias,
            child: a == null ? const Icon(Icons.person, size: 14) : webImage(a.icon, fit: BoxFit.cover),
          ),
        ),
      ),
    );
  }

  Widget _dot(Lineup l, (double, double) p, Size size, bool flip, {required bool stand}) {
    final (x, y) = shown(p.$1, p.$2, flip);
    final a = DiscoverData.instance.agent(l.agent);
    final ab = a?.abilities.where((b) => b.slot == l.ability).firstOrNull;
    const s = 28.0;
    return Positioned(
      left: x * size.width - s / 2,
      top: y * size.height - s / 2,
      child: GestureDetector(
        onTap: () => _detail(Lineups(AppScope.of(context).data), l),
        child: Container(
          width: s,
          height: s,
          padding: stand ? EdgeInsets.zero : const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: stand ? (a == null ? VColors.raised : agentColor(a)) : const Color(0xEE0F1923),
            border: Border.all(color: l.favorite ? VColors.gold : (l.side == 'defense' ? kAllyColor : kEnemyColor), width: 2),
          ),
          clipBehavior: Clip.antiAlias,
          child: stand ? (a == null ? const Icon(Icons.person, size: 14) : webImage(a.icon, fit: BoxFit.cover)) : (ab == null ? const Icon(Icons.bolt, size: 14) : webImage(ab.icon, fit: BoxFit.contain)),
        ),
      ),
    );
  }

  Widget _card(Lineups store, Lineup l) {
    final a = DiscoverData.instance.agent(l.agent);
    final ab = a?.abilities.where((b) => b.slot == l.ability).firstOrNull;
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
      child: InkWell(
        onTap: () => _detail(store, l),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(shape: BoxShape.circle, color: a == null ? VColors.raised : agentColor(a)),
              clipBehavior: Clip.antiAlias,
              child: a == null ? const Icon(Icons.person) : webImage(a.icon, fit: BoxFit.cover),
            ),
            const SizedBox(width: 10),
            if (ab != null) SizedBox(width: 26, height: 26, child: webImage(ab.icon, fit: BoxFit.contain)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.title, style: VText.b(15, weight: FontWeight.w800)),
                Text('${ab?.name ?? l.ability} · ${l.side == 'defense' ? 'Defense' : 'Attack'}${l.place.isNotEmpty ? ' · ${l.place}' : ''} · ${'★' * l.difficulty}${'☆' * (3 - l.difficulty)}${l.links.isNotEmpty ? ' · ${l.links.length} link${l.links.length == 1 ? '' : 's'}' : ''}',
                    style: VText.b(12, color: VColors.muted)),
                const SizedBox(height: 4),
                Wrap(spacing: 4, runSpacing: 4, children: [
                  if (l.status != 'saved') Badge2(_statusName(l.status), _statusColor(l.status), small: true),
                  for (final t in l.tags) Badge2('#$t', VColors.violet, small: true),
                ]),
              ]),
            ),
            PopupMenuButton<String>(
              tooltip: 'Notebook',
              icon: Icon(_statusIcon(l.status), color: _statusColor(l.status)),
              initialValue: l.status,
              onSelected: (v) {
                l.status = v;
                store.save(l);
              },
              itemBuilder: (_) => [for (final x in kLineupStatus) PopupMenuItem(value: x, child: Row(children: [Icon(_statusIcon(x), size: 18, color: _statusColor(x)), const SizedBox(width: 8), Text(_statusName(x))]))],
            ),
            IconButton(
              tooltip: l.favorite ? 'Remove from favorites' : 'Favorite',
              icon: Icon(l.favorite ? Icons.star : Icons.star_border, color: l.favorite ? VColors.gold : VColors.muted),
              onPressed: () {
                l.favorite = !l.favorite;
                store.save(l);
              },
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _detail(Lineups store, Lineup l) async {
    final a = DiscoverData.instance.agent(l.agent);
    final ab = a?.abilities.where((b) => b.slot == l.ability).firstOrNull;
    final pick = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.panel,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(l.title.toUpperCase(), style: VText.d(22, weight: FontWeight.w900)),
            Text('${a?.name ?? ''} · ${ab?.name ?? l.ability} · ${l.side == 'defense' ? 'Defense' : 'Attack'}${l.place.isNotEmpty ? ' · ${l.place}' : ''} · difficulty ${l.difficulty}/3', style: VText.b(13, color: VColors.muted)),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final x in kLineupStatus)
                ChoiceChip(
                  avatar: Icon(_statusIcon(x), size: 16, color: _statusColor(x)),
                  label: Text(_statusName(x)),
                  selected: l.status == x,
                  showCheckmark: false,
                  onSelected: (_) {
                    l.status = x;
                    store.save(l);
                    Navigator.pop(context);
                  },
                ),
              for (final t in l.tags) Badge2('#$t', VColors.violet, small: true),
            ]),
            if (l.reviewed > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Muted('Last reviewed ${_ago(l.reviewed)}', size: 11)),
            if (l.notes.isNotEmpty) ...[const SizedBox(height: 10), Text(l.notes, style: VText.b(14))],
            if (l.links.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final u in l.links)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(RegExp(r'\.(png|jpe?g|gif|webp)$', caseSensitive: false).hasMatch(u) ? Icons.image_outlined : Icons.play_circle_outline),
                  title: Text(u, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication),
                ),
            ],
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.tonalIcon(onPressed: () => Navigator.pop(context, 'edit'), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('EDIT')),
              OutlinedButton.icon(onPressed: () => Navigator.pop(context, 'share'), icon: const Icon(Icons.ios_share, size: 18), label: const Text('SHARE')),
              OutlinedButton.icon(onPressed: () => Navigator.pop(context, 'link'), icon: const Icon(Icons.public, size: 18), label: const Text('COPY LINK')),
              TextButton.icon(onPressed: () => Navigator.pop(context, 'delete'), icon: const Icon(Icons.delete_outline, size: 18, color: VColors.red), label: const Text('DELETE', style: TextStyle(color: VColors.red))),
            ]),
          ]),
        ),
      ),
    );
    if (!mounted || pick == null) return;
    if (pick == 'edit') return _edit(l);
    if (pick == 'link') {
      await Clipboard.setData(ClipboardData(text: l.shareLink));
      if (mounted) toast(context, 'Link copied. It never expires.');
      return;
    }
    if (pick == 'share') {
      Share.share('${l.title} · VALORANT lineup · open VALOWISH › Discover › Lineups › Paste a lineup\n${l.shareCode}');
      return;
    }
    if (await confirm(context, title: 'DELETE THIS LINEUP?', message: '"${l.title}" is deleted for good.', ok: 'DELETE', danger: true)) store.remove(l.id);
  }

  Future<void> _import(Lineups store) async {
    final clip = (await Clipboard.getData('text/plain'))?.text ?? '';
    if (!mounted) return;
    final t = await askText(context, title: 'PASTE A SHARED LINEUP', initial: clip.contains('VWLINEUP:') || clip.contains('lineup=') ? clip : '', hint: 'A VALOWISH lineup code or link');
    if (t == null || !mounted) return;
    final l = Lineup.fromShareCode(t);
    if (l == null) return toast(context, 'That isn\'t a VALOWISH lineup');
    store.save(l);
    setState(() => map = l.map);
    toast(context, '"${l.title}" added');
  }

  Future<void> _edit(Lineup? old, {String link = ''}) async {
    final r = await Navigator.of(context).push<Lineup>(MaterialPageRoute(builder: (_) => _LineupEditor(lineup: old, map: map, agent: agent, link: link)));
    if (r != null && mounted) Lineups(AppScope.of(context).data).save(r);
  }

  // 13.0: real lineup sources, filtered by your map and agent. Shown inside the
  // app where it can show web pages, else opened in your browser. Anything you
  // find can be saved to Mine with its link.
  String source = 'lv';

  List<Widget> _find(MapInfo? m) {
    final a = DiscoverData.instance.agent(agent);
    final mapName = m?.name ?? '', agentName = a?.name ?? '';
    final q = Uri.encodeQueryComponent(['valorant', agentName, mapName, 'lineups'].where((x) => x.isNotEmpty).join(' '));
    final sources = [
      ('lv', 'LineupsValorant', 'Video lineups by map, agent, start and landing spot', Icons.video_library_outlined,
          'https://lineupsvalorant.com/?${[if (mapName.isNotEmpty) 'map=${Uri.encodeQueryComponent(mapName)}', if (agentName.isNotEmpty) 'agent=${Uri.encodeQueryComponent(agentName)}'].join('&')}'),
      ('yt', 'YouTube', 'Lineup videos for ${agentName.isEmpty ? 'any agent' : agentName} on ${mapName.isEmpty ? 'any map' : mapName}', Icons.smart_display_outlined,
          'https://www.youtube.com/results?search_query=$q'),
      ('lw', 'LineupWizard', 'Free lineup library for every agent and map', Icons.auto_awesome_outlined, 'https://lineupwizard.gg/valorant'),
    ];
    final cur = sources.firstWhere((x) => x.$1 == source, orElse: () => sources.first);
    final inApp = riotWebViewSupported && !kIsWeb;
    return [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final x in sources)
          ChoiceChip(
            avatar: Icon(x.$4, size: 16),
            label: Text(x.$2),
            selected: x.$1 == cur.$1,
            showCheckmark: false,
            onSelected: (_) => setState(() => source = x.$1),
          ),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Muted('${cur.$3}${mapName.isNotEmpty ? ' · $mapName' : ''}${agentName.isNotEmpty ? ' · $agentName' : ''}', size: 12)),
        TextButton.icon(onPressed: () => launchUrl(Uri.parse(cur.$5), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('BROWSER')),
      ]),
      Row(children: [
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: () async {
              final clip = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
              if (!mounted) return;
              final link = await askText(context, title: 'SAVE A LINEUP YOU FOUND', initial: clip.startsWith('http') ? clip : '', hint: 'Paste the video or page link');
              if (link == null || !mounted) return;
              _edit(null, link: link.trim());
            },
            icon: const Icon(Icons.bookmark_add_outlined, size: 18),
            label: const Text('SAVE ONE TO MINE'),
          ),
        ),
      ]),
      const SizedBox(height: 8),
      if (inApp)
        SizedBox(
          height: MediaQuery.of(context).size.height * 0.75,
          child: CutClip(
            cut: 10,
            child: InAppWebView(
              key: ValueKey(cur.$5),
              initialUrlRequest: URLRequest(url: WebUri(cur.$5)),
              initialSettings: InAppWebViewSettings(transparentBackground: true, javaScriptEnabled: true, mediaPlaybackRequiresUserGesture: true),
              gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())},
            ),
          ),
        )
      else
        for (final x in sources)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: VColors.panel,
              shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
              child: ListTile(
                leading: Icon(x.$4, color: VColors.red),
                title: Text(x.$2, style: VText.b(15, weight: FontWeight.w800)),
                subtitle: Text(x.$3, style: VText.b(12, color: VColors.muted)),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => launchUrl(Uri.parse(x.$5), mode: LaunchMode.externalApplication),
              ),
            ),
          ),
    ];
  }
}

class _LinesPainter extends CustomPainter {
  _LinesPainter(this.list, this.flip);
  final List<Lineup> list;
  final bool flip;
  @override
  void paint(Canvas canvas, Size size) {
    for (final l in list) {
      final (ax, ay) = shown(l.from.$1, l.from.$2, flip);
      final (bx, by) = shown(l.to.$1, l.to.$2, flip);
      final p = Paint()
        ..color = (l.favorite ? VColors.gold : Colors.white).withValues(alpha: 0.75)
        ..strokeWidth = 2;
      final a = Offset(ax * size.width, ay * size.height), b = Offset(bx * size.width, by * size.height);
      // Dashed: you throw it, it travels.
      final d = b - a, len = d.distance;
      if (len < 1) continue;
      final u = d / len;
      for (var t = 0.0; t < len; t += 10) {
        canvas.drawLine(a + u * t, a + u * (t + 6).clamp(0, len), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LinesPainter o) => true;
}

class _LineupEditor extends StatefulWidget {
  const _LineupEditor({this.lineup, required this.map, required this.agent, this.link = ''});
  final Lineup? lineup;
  final String map, agent, link;
  @override
  State<_LineupEditor> createState() => _LineupEditorState();
}

class _LineupEditorState extends State<_LineupEditor> {
  late final now = DateTime.now().millisecondsSinceEpoch;
  late final Lineup l = widget.lineup == null
      ? Lineup(id: '$now', map: widget.map, agent: widget.agent, ability: '', title: '', created: now, links: [if (widget.link.startsWith('http')) widget.link])
      : Lineup.fromJson(widget.lineup!.toJson())!;
  String placing = 'from';
  late final title = TextEditingController(text: l.title), notes = TextEditingController(text: l.notes), links = TextEditingController(text: l.links.join('\n')),
      tags = TextEditingController(text: l.tags.join(', ')),
      place = TextEditingController(text: l.place);

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    links.dispose();
    tags.dispose();
    place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maps = planMaps().where((m) => m.sites.isNotEmpty).toList();
    if (l.map.isEmpty && maps.isNotEmpty) l.map = maps.first.id;
    final m = maps.where((x) => x.id == l.map).firstOrNull;
    final agents = [...DiscoverData.instance.agents]..sort((a, b) => a.name.compareTo(b.name));
    if (l.agent.isEmpty && agents.isNotEmpty) l.agent = agents.first.id;
    final a = DiscoverData.instance.agent(l.agent);
    final abilities = a?.abilities.where((b) => b.slot != 'Passive' && b.icon.isNotEmpty).toList() ?? const <Ability>[];
    if (l.ability.isEmpty && abilities.isNotEmpty) l.ability = abilities.first.slot;
    final flip = l.side == 'defense';
    return Scaffold(
      appBar: AppBar(title: Text(widget.lineup == null ? 'NEW LINEUP' : 'EDIT LINEUP'), actions: [
        TextButton(
          onPressed: () {
            l.title = title.text.trim().isEmpty ? '${a?.name ?? ''} ${abilities.where((b) => b.slot == l.ability).firstOrNull?.name ?? ''}'.trim() : title.text.trim();
            l.notes = notes.text.trim();
            l.place = place.text.trim();
            l.links = [for (final x in links.text.split(RegExp(r'[\n ,]+'))) if (x.startsWith('http')) x];
            l.tags = {for (final x in tags.text.split(',')) x.trim().toLowerCase().replaceAll('#', '')}.where((x) => x.isNotEmpty).take(12).toList();
            Navigator.pop(context, l);
          },
          child: const Text('SAVE'),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. A main recon from spawn')),
        const SizedBox(height: 10),
        TextField(controller: place, decoration: const InputDecoration(labelText: 'Where on the map', hintText: 'e.g. A site, Mid, B main')),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              value: m?.id,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Map', isDense: true),
              items: [for (final x in maps) DropdownMenuItem(value: x.id, child: Text(x.name))],
              onChanged: (v) => setState(() => l.map = v ?? l.map),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              value: a?.id,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Agent', isDense: true),
              items: [for (final x in agents) DropdownMenuItem(value: x.id, child: Text(x.name))],
              onChanged: (v) => setState(() {
                l.agent = v ?? l.agent;
                l.ability = '';
              }),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final b in abilities)
            ChoiceChip(
              avatar: SizedBox(width: 20, height: 20, child: webImage(b.icon, fit: BoxFit.contain)),
              label: Text('${_keyOf(b.slot)} · ${b.name}'),
              selected: l.ability == b.slot,
              showCheckmark: false,
              onSelected: (_) => setState(() => l.ability = b.slot),
            ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: 'attack', label: Text('Attack')), ButtonSegment(value: 'defense', label: Text('Defense'))],
            selected: {l.side},
            onSelectionChanged: (v) => setState(() => l.side = v.first),
          ),
          const Spacer(),
          Text('DIFFICULTY', style: VText.m(9)),
          for (var i = 1; i <= 3; i++)
            IconButton(visualDensity: VisualDensity.compact, icon: Icon(i <= l.difficulty ? Icons.star : Icons.star_border, color: VColors.gold), onPressed: () => setState(() => l.difficulty = i)),
        ]),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'from', icon: Icon(Icons.person_pin_circle_outlined, size: 18), label: Text('Tap: where to stand')),
            ButtonSegment(value: 'to', icon: Icon(Icons.adjust, size: 18), label: Text('Tap: where it lands')),
          ],
          selected: {placing},
          onSelectionChanged: (v) => setState(() => placing = v.first),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 14, side: const BorderSide(color: VColors.line))),
          padding: const EdgeInsets.all(8),
          child: ColoredBox(
            color: const Color(0xFF0F1923),
            child: PlanCanvas(
              map: m,
              items: [
                PlanItem(id: 'from', kind: 'agent', ref: l.agent, x: l.from.$1, y: l.from.$2, team: l.side == 'defense' ? 'ally' : 'enemy'),
                PlanItem(id: 'to', kind: 'ability', ref: abilities.where((b) => b.slot == l.ability).firstOrNull?.icon ?? '', x: l.to.$1, y: l.to.$2),
              ],
              flip: flip,
              onTapMap: (x, y) => setState(() {
                if (placing == 'from') {
                  l.from = (x, y);
                  placing = 'to';
                } else {
                  l.to = (x, y);
                }
              }),
              onMove: (it, x, y) => setState(() => it.id == 'from' ? l.from = (x, y) : l.to = (x, y)),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('NOTEBOOK', style: VText.m(9)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [for (final x in kLineupStatus) ButtonSegment(value: x, icon: Icon(_statusIcon(x), size: 16), label: Text(_statusName(x)))],
          selected: {l.status},
          onSelectionChanged: (v) => setState(() => l.status = v.first),
        ),
        const SizedBox(height: 10),
        TextField(controller: tags, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Tags (comma between them)', hintText: 'retake, one-way, post-plant')),
        Builder(builder: (context) {
          final have = {for (final x in tags.text.split(',')) x.trim().toLowerCase()}..remove('');
          final known = {for (final x in Lineups(AppScope.of(context).data).all) ...x.tags}.difference(have).toList()..sort();
          if (known.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in known.take(16))
                ActionChip(
                  label: Text('+ $t'),
                  onPressed: () => setState(() => tags.text = [...have, t].join(', ')),
                ),
            ]),
          );
        }),
        const SizedBox(height: 12),
        TextField(controller: notes, maxLength: 4000, maxLines: 4, minLines: 2, decoration: const InputDecoration(labelText: 'How to do it', hintText: 'Aim at the top of the pipe, jump, throw…')),
        const SizedBox(height: 10),
        TextField(controller: links, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Video or picture links (one per line)', hintText: 'https://youtube.com/… · https://i.imgur.com/…')),
      ]),
    );
  }
}

String _keyOf(String slot) => switch (slot) { 'Grenade' => 'C', 'Ability1' => 'Q', 'Ability2' => 'E', 'Ultimate' => 'X', _ => slot };

const kLineupStatus = ['saved', 'learning', 'mastered'];
String _statusName(String s) => switch (s) { 'learning' => 'Learning', 'mastered' => 'Mastered', _ => 'Saved' };
IconData _statusIcon(String s) => switch (s) { 'learning' => Icons.school_outlined, 'mastered' => Icons.verified_outlined, _ => Icons.bookmark_border };
Color _statusColor(String s) => switch (s) { 'learning' => VColors.amber, 'mastered' => VColors.green, _ => VColors.muted };

String _ago(int ms) {
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
}

/// Review order: learning first, then saved, then mastered; the ones you
/// reviewed longest ago first within each.
List<Lineup> _dueForReview(List<Lineup> list) {
  int rank(Lineup l) => l.status == 'learning' ? 0 : l.status == 'saved' ? 1 : 2;
  return [...list]..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.reviewed.compareTo(b.reviewed));
}

/// 13.0: flash-card practice. See the lineup's spot and name, try to remember
/// how it's done, flip to check, then mark it.
class _ReviewScreen extends StatefulWidget {
  const _ReviewScreen({required this.ids});
  final List<String> ids;
  @override
  State<_ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<_ReviewScreen> {
  int i = 0;
  bool shown = false;
  int learned = 0, again = 0;

  void _mark(Lineups store, Lineup l, String? to) {
    if (to != null) l.status = to;
    l.reviewed = DateTime.now().millisecondsSinceEpoch;
    store.save(l);
    setState(() {
      if (to == 'mastered') learned++;
      if (to == 'learning') again++;
      i++;
      shown = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final store = Lineups(s.data);
    final byId = {for (final l in store.all) l.id: l};
    final list = [for (final id in widget.ids) if (byId[id] != null) byId[id]!];
    if (i >= list.length) {
      return Scaffold(
        appBar: AppBar(title: const Text('REVIEW')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.celebration_outlined, size: 54, color: VColors.gold),
              const SizedBox(height: 10),
              Text('REVIEW DONE', style: VText.d(28, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              Muted('${list.length} lineup${list.length == 1 ? '' : 's'} · $learned mastered · $again still learning', size: 13),
              const SizedBox(height: 16),
              Row(mainAxisSize: MainAxisSize.min, children: [
                OutlinedButton(onPressed: () => setState(() => i = 0), child: const Text('AGAIN')),
                const SizedBox(width: 8),
                FilledButton(onPressed: () => Navigator.pop(context), child: const Text('DONE')),
              ]),
            ]),
          ),
        ),
      );
    }
    final l = list[i];
    final a = DiscoverData.instance.agent(l.agent);
    final ab = a?.abilities.where((b) => b.slot == l.ability).firstOrNull;
    final m = planMaps().where((x) => x.id == l.map).firstOrNull;
    final flip = l.side == 'defense';
    return Scaffold(
      appBar: AppBar(title: Text('REVIEW ${i + 1} / ${list.length}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
        ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: i / list.length, minHeight: 6, backgroundColor: VColors.line, color: VColors.red)),
        const SizedBox(height: 12),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(shape: BoxShape.circle, color: a == null ? VColors.raised : agentColor(a)),
                clipBehavior: Clip.antiAlias,
                child: a == null ? const Icon(Icons.person) : webImage(a.icon, fit: BoxFit.cover),
              ),
              const SizedBox(width: 10),
              if (ab != null) SizedBox(width: 28, height: 28, child: webImage(ab.icon, fit: BoxFit.contain)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.title, style: VText.d(20, weight: FontWeight.w900)),
                  Text('${m?.name ?? ''} · ${ab?.name ?? l.ability} · ${flip ? 'Defense' : 'Attack'}', style: VText.b(12, color: VColors.muted)),
                ]),
              ),
              Badge2(_statusName(l.status), _statusColor(l.status), small: true),
            ]),
            const SizedBox(height: 10),
            Container(
              decoration: ShapeDecoration(color: const Color(0xFF0F1923), shape: cutShape(cut: 10)),
              padding: const EdgeInsets.all(6),
              child: IgnorePointer(
                child: PlanCanvas(
                  map: m,
                  flip: flip,
                  items: [
                    PlanItem(id: 'from', kind: 'agent', ref: l.agent, x: l.from.$1, y: l.from.$2, team: flip ? 'ally' : 'enemy'),
                    if (shown) PlanItem(id: 'to', kind: 'ability', ref: ab?.icon ?? '', x: l.to.$1, y: l.to.$2),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (!shown) ...[
              const Muted('You stand here. Do you remember where to aim and how to throw it?', size: 13),
              const SizedBox(height: 10),
              FilledButton.icon(onPressed: () => setState(() => shown = true), icon: const Icon(Icons.flip), label: const Text('SHOW HOW')),
            ] else ...[
              if (l.notes.isNotEmpty) Text(l.notes, style: VText.b(14)) else const Muted('No steps written for this one yet. Edit it to add them.', size: 12),
              for (final u in l.links)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: const Icon(Icons.play_circle_outline),
                  title: Text(u, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication),
                ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: OutlinedButton.icon(onPressed: () => _mark(store, l, 'learning'), icon: Icon(_statusIcon('learning'), color: _statusColor('learning')), label: const Text('STILL LEARNING'))),
                const SizedBox(width: 8),
                Expanded(child: FilledButton.icon(onPressed: () => _mark(store, l, 'mastered'), icon: const Icon(Icons.verified_outlined), label: const Text('GOT IT'))),
              ]),
            ],
            const SizedBox(height: 6),
            TextButton(onPressed: () => _mark(store, l, null), child: const Text('SKIP')),
          ]),
        ),
      ]),
    );
  }
}

/// 13.0.1: a lineup link the web app was started with adds it and opens Lineups.
void openLineupStartLink(BuildContext context) {
  final v = Uri.base.queryParameters['lineup'];
  if (v == null || v.isEmpty) return;
  final l = Lineup.fromShareCode('VWLINEUP:$v');
  if (l == null) return;
  Lineups(AppScope.of(context).data).save(l);
  openLineups(context, map: l.map, agent: l.agent);
  toast(context, '"${l.title}" added to your lineups');
}
