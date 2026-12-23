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

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureMaps();
    DiscoverData.instance.ensureAgents();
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
        final mine = store.all.where((l) => l.map == map && (agent.isEmpty || l.agent == agent) && (side == 'all' || l.side == side) && (!favOnly || l.favorite)).toList()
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
          ],
          const SizedBox(height: 10),
        ]);
        final content = tab == 'find' ? _find(m) : _mine(store, m, mine);
        final body = ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, widget.embedded ? 160 : 100), children: [filters, ...content]);
        return widget.embedded ? body : Scaffold(appBar: AppBar(title: const Text('LINEUPS')), body: body);
      },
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

  List<Widget> _mine(Lineups store, MapInfo? m, List<Lineup> list) {
    Widget markers(Size size) {
      final flip = side == 'defense';
      return Stack(children: [
        Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _LinesPainter(list, flip)))),
        for (final l in list) ...[
          _dot(l, l.from, size, flip, stand: true),
          _dot(l, l.to, size, flip, stand: false),
        ],
      ]);
    }

    return [
      Container(
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 14, side: const BorderSide(color: VColors.line))),
        padding: const EdgeInsets.all(8),
        child: InteractiveViewer(
          maxScale: 4,
          child: ColoredBox(color: const Color(0xFF0F1923), child: PlanCanvas(map: m, items: const [], flip: side == 'defense', extra: [(s) => SizedBox(width: s.width, height: s.height, child: markers(s))])),
        ),
      ),
      const SizedBox(height: 6),
      const Muted('Agent icon = where to stand · ability icon = where it lands. Tap one to open it.', size: 11),
      const SizedBox(height: 12),
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(children: [
            Text('NO LINEUPS HERE YET', style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Muted('Save the lineups you use: where to stand, where it lands, and a video or picture to remember it.', size: 12),
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: () => _edit(null), icon: const Icon(Icons.add), label: const Text('NEW LINEUP')),
          ]),
        ),
      for (final l in list) Padding(padding: const EdgeInsets.only(bottom: 8), child: _card(store, l)),
    ];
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
                Text('${ab?.name ?? l.ability} · ${l.side == 'defense' ? 'Defense' : 'Attack'} · ${'★' * l.difficulty}${'☆' * (3 - l.difficulty)}${l.links.isNotEmpty ? ' · ${l.links.length} link${l.links.length == 1 ? '' : 's'}' : ''}',
                    style: VText.b(12, color: VColors.muted)),
              ]),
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
            Text('${a?.name ?? ''} · ${ab?.name ?? l.ability} · ${l.side == 'defense' ? 'Defense' : 'Attack'} · difficulty ${l.difficulty}/3', style: VText.b(13, color: VColors.muted)),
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
              TextButton.icon(onPressed: () => Navigator.pop(context, 'delete'), icon: const Icon(Icons.delete_outline, size: 18, color: VColors.red), label: const Text('DELETE', style: TextStyle(color: VColors.red))),
            ]),
          ]),
        ),
      ),
    );
    if (!mounted || pick == null) return;
    if (pick == 'edit') return _edit(l);
    if (pick == 'share') {
      Share.share('${l.title} · VALORANT lineup · open VALOWISH › Discover › Lineups › Paste a lineup\n${l.shareCode}');
      return;
    }
    if (await confirm(context, title: 'DELETE THIS LINEUP?', message: '"${l.title}" is deleted for good.', ok: 'DELETE', danger: true)) store.remove(l.id);
  }

  Future<void> _import(Lineups store) async {
    final clip = (await Clipboard.getData('text/plain'))?.text ?? '';
    if (!mounted) return;
    final t = await askText(context, title: 'PASTE A SHARED LINEUP', initial: clip.contains('VWLINEUP:') ? clip : '', hint: 'VWLINEUP:…');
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
  late final title = TextEditingController(text: l.title), notes = TextEditingController(text: l.notes), links = TextEditingController(text: l.links.join('\n'));

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    links.dispose();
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
            l.links = [for (final x in links.text.split(RegExp(r'[\n ,]+'))) if (x.startsWith('http')) x];
            Navigator.pop(context, l);
          },
          child: const Text('SAVE'),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. A main recon from spawn')),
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
        TextField(controller: notes, maxLines: 4, minLines: 2, decoration: const InputDecoration(labelText: 'How to do it', hintText: 'Aim at the top of the pipe, jump, throw…')),
        const SizedBox(height: 10),
        TextField(controller: links, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Video or picture links (one per line)', hintText: 'https://youtube.com/… · https://i.imgur.com/…')),
      ]),
    );
  }
}

String _keyOf(String slot) => switch (slot) { 'Grenade' => 'C', 'Ability1' => 'Q', 'Ability2' => 'E', 'Ultimate' => 'X', _ => slot };
