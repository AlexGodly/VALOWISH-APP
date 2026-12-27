// 12.0: Playbook. Your strats in folders, and the planner: a map, Attack or
// Defense, steps you can play through, agents, abilities, tools, text,
// pictures and drawings. Synced with your VALOWISH account; shared as a picture
// or as a code anyone can paste into VALOWISH.

import 'dart:async';
import 'dart:convert';

import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/discover_data.dart';
import '../data/playbook.dart';
import '../platform/file_out.dart';
import '../platform/strat_gif.dart';
import 'discover_screen.dart' show agentColor;
import 'net_image.dart';
import 'plan_canvas.dart';
import 'store_image.dart' show sharePicture;
import 'theme.dart';
import 'widgets.dart';

Future<void> openPlan(BuildContext context, {Plan? plan, String map = '', String side = 'attack'}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final p = plan ?? Plan(id: '$now', name: '', map: map, side: side, steps: [[]], created: now, updated: now);
  return Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlanEditor(plan: p)));
}

/// Standard maps first (the ones with sites), then the rest.
List<MapInfo> planMaps() {
  final all = DiscoverData.instance.maps.where((m) => m.minimap.isNotEmpty).toList();
  final std = all.where((m) => m.sites.isNotEmpty).toList()..sort((a, b) => a.name.compareTo(b.name));
  return [...std, ...all.where((m) => m.sites.isEmpty)];
}

// ---------------------------------------------------------------- list

class PlaybookScreen extends StatefulWidget {
  const PlaybookScreen({super.key, this.embedded = false, this.map = ''});
  final bool embedded;
  final String map;
  @override
  State<PlaybookScreen> createState() => _PlaybookScreenState();
}

class _PlaybookScreenState extends State<PlaybookScreen> {
  String folder = '', sort = 'updated';
  bool grid = false;
  // 13.0: filter by map, side, agent and search.
  String fMap = '', fSide = 'all', fAgent = '', q = '';

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureMaps();
    DiscoverData.instance.ensureAgents();
  }

  Future<void> _import(Playbook pb) async {
    final clip = (await Clipboard.getData('text/plain'))?.text ?? '';
    if (!mounted) return;
    final t = await askText(context, title: 'PASTE A SHARED PLAN', initial: clip.contains('VWPLAN:') || clip.contains('plan=') ? clip : '', hint: 'A VALOWISH plan code or link');
    if (t == null || !mounted) return;
    final p = Plan.fromShareCode(t);
    if (p == null) return toast(context, 'That isn\'t a VALOWISH plan');
    pb.save(p);
    toast(context, '"${p.name}" added to your Playbook');
    setState(() {});
  }

  Future<void> _menu(Playbook pb, Plan p) async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: VColors.panel,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(p.name.isEmpty ? 'Untitled plan' : p.name, style: VText.d(20, weight: FontWeight.w900))),
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Rename'), onTap: () => Navigator.pop(context, 'rename')),
          ListTile(leading: const Icon(Icons.copy_all_outlined), title: const Text('Duplicate'), onTap: () => Navigator.pop(context, 'dup')),
          ListTile(leading: const Icon(Icons.drive_file_move_outline), title: const Text('Move to folder'), onTap: () => Navigator.pop(context, 'move')),
          ListTile(leading: const Icon(Icons.public), title: const Text('Copy share link'), onTap: () => Navigator.pop(context, 'link')),
          ListTile(leading: const Icon(Icons.link), title: const Text('Copy share code'), onTap: () => Navigator.pop(context, 'share')),
          ListTile(leading: const Icon(Icons.delete_outline, color: VColors.red), title: const Text('Delete'), onTap: () => Navigator.pop(context, 'delete')),
        ]),
      ),
    );
    if (!mounted || pick == null) return;
    switch (pick) {
      case 'rename':
        final n = await askText(context, title: 'RENAME', initial: p.name);
        if (n != null) {
          p.name = n.trim();
          pb.save(p);
        }
      case 'dup':
        final now = DateTime.now().millisecondsSinceEpoch;
        final c = p.copy();
        pb.save(Plan(id: '$now', name: '${p.name} (copy)', map: c.map, side: c.side, folder: c.folder, steps: c.steps, created: now, updated: now));
      case 'move':
        final f = await _pickFolder(pb, p.folder);
        if (f != null) {
          p.folder = f;
          pb.save(p);
        }
      case 'link':
        Clipboard.setData(ClipboardData(text: p.shareLink));
        if (mounted) toast(context, 'Link copied. It opens the plan on the website and never expires.');
      case 'share':
        Clipboard.setData(ClipboardData(text: p.shareCode));
        if (mounted) toast(context, 'Copied. Anyone can paste it in VALOWISH › Playbook › Paste a plan');
      case 'delete':
        if (await confirm(context, title: 'DELETE THIS PLAN?', message: '"${p.name}" is deleted for good.', ok: 'DELETE', danger: true)) pb.remove(p.id);
    }
    if (mounted) setState(() {});
  }

  Future<String?> _pickFolder(Playbook pb, String current) => showModalBottomSheet<String>(
        context: context,
        backgroundColor: VColors.panel,
        builder: (context) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(leading: const Icon(Icons.folder_off_outlined), title: const Text('No folder'), selected: current.isEmpty, onTap: () => Navigator.pop(context, '')),
            for (final f in pb.folders) ListTile(leading: const Icon(Icons.folder_outlined), title: Text(f), selected: current == f, onTap: () => Navigator.pop(context, f)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final pb = Playbook(s.data);
    return ListenableBuilder(
      listenable: Listenable.merge([s.data, DiscoverData.instance]),
      builder: (context, _) {
        String mapName(String id) => DiscoverData.instance.maps.where((m) => m.id == id).firstOrNull?.name ?? 'No map';
        var plans = pb.plans;
        if (widget.map.isNotEmpty) plans = plans.where((p) => p.map == widget.map).toList();
        final count = plans.length;
        if (folder.isNotEmpty) plans = plans.where((p) => p.folder == folder).toList();
        Set<String> agentsOf(Plan p) => {for (final st in p.steps) for (final it in st) if (it.kind == 'agent' && it.ref.isNotEmpty) it.ref};
        final usedMaps = <String>{for (final p in plans) p.map};
        final usedAgents = <String>{for (final p in plans) ...agentsOf(p)};
        final query = q.trim().toLowerCase();
        final before = plans.length;
        plans = plans.where((p) {
          if (fMap.isNotEmpty && p.map != fMap) return false;
          if (fSide != 'all' && p.side != fSide) return false;
          if (fAgent.isNotEmpty && !agentsOf(p).contains(fAgent)) return false;
          if (query.isNotEmpty) {
            final texts = [for (final st in p.steps) for (final it in st) '${it.text} ${it.label}'].join(' ');
            if (!'${p.name} ${p.folder} $texts'.toLowerCase().contains(query)) return false;
          }
          return true;
        }).toList();
        final filtering = fMap.isNotEmpty || fSide != 'all' || fAgent.isNotEmpty || query.isNotEmpty;
        switch (sort) {
          case 'name':
            plans.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          case 'created':
            plans.sort((a, b) => b.created.compareTo(a.created));
          default:
            plans.sort((a, b) => b.updated.compareTo(a.updated));
        }
        final byMap = <String, List<Plan>>{};
        for (final p in plans) {
          byMap.putIfAbsent(p.map, () => []).add(p);
        }
        final body = ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, widget.embedded ? 160 : 100), children: [
          Row(children: [
            Expanded(child: Text('PLAYBOOK', style: VText.d(26, weight: FontWeight.w900))),
            IconButton(tooltip: 'Paste a shared plan', icon: const Icon(Icons.link), onPressed: () => _import(pb)),
            IconButton.filled(tooltip: 'New plan', icon: const Icon(Icons.add), onPressed: () => openPlan(context, map: widget.map)),
          ]),
          const SizedBox(height: 8),
          SizedBox(
            height: 42,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              ChoiceChip(avatar: const Icon(Icons.folder_open, size: 16), label: Text('All · $count'), selected: folder.isEmpty, showCheckmark: false, onSelected: (_) => setState(() => folder = '')),
              for (final f in pb.folders)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: GestureDetector(
                    onLongPress: () async {
                      if (!await confirm(context, title: 'DELETE FOLDER "${f.toUpperCase()}"?', message: 'Its plans stay, without a folder.', ok: 'DELETE')) return;
                      for (final p in pb.plans.where((p) => p.folder == f)) {
                        p.folder = '';
                        pb.save(p);
                      }
                      pb.setFolders(pb.folders..remove(f));
                      setState(() => folder = '');
                    },
                    child: ChoiceChip(label: Text('$f · ${pb.plans.where((p) => p.folder == f).length}'), selected: folder == f, showCheckmark: false, onSelected: (_) => setState(() => folder = f)),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ActionChip(
                  avatar: const Icon(Icons.create_new_folder_outlined, size: 16),
                  label: const Text('New folder'),
                  onPressed: () async {
                    final n = await askText(context, title: 'NEW FOLDER', hint: 'e.g. Ascent A executes');
                    if (n == null || n.trim().isEmpty) return;
                    pb.setFolders([...pb.folders.where((x) => x != n.trim()), n.trim()]);
                    setState(() => folder = n.trim());
                  },
                ),
              ),
            ]),
          ),
          const SizedBox(height: 8),
          TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search plan names and notes', isDense: true), onChanged: (v) => setState(() => q = v)),
          const SizedBox(height: 6),
          if (widget.map.isEmpty && usedMaps.length > 1)
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: const Text('Every map'), selected: fMap.isEmpty, showCheckmark: false, onSelected: (_) => setState(() => fMap = ''))),
                for (final m in usedMaps)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(label: Text('${mapName(m)} ${pb.plans.where((p) => p.map == m).length}'), selected: fMap == m, showCheckmark: false, onSelected: (_) => setState(() => fMap = fMap == m ? '' : m)),
                  ),
              ]),
            ),
          const SizedBox(height: 6),
          Row(children: [
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: 'all', label: Text('Both')), ButtonSegment(value: 'attack', label: Text('Attack')), ButtonSegment(value: 'defense', label: Text('Defense'))],
              selected: {fSide},
              onSelectionChanged: (v) => setState(() => fSide = v.first),
            ),
            const Spacer(),
            if (filtering)
              TextButton(
                onPressed: () => setState(() {
                  fMap = '';
                  fSide = 'all';
                  fAgent = '';
                }),
                child: Text('CLEAR · ${plans.length} of $before'),
              ),
          ]),
          if (usedAgents.isNotEmpty) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 46,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final id in usedAgents)
                  Builder(builder: (context) {
                    final a = DiscoverData.instance.agent(id);
                    final on = fAgent == id;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Tooltip(
                        message: a?.name ?? 'Agent',
                        child: GestureDetector(
                          onTap: () => setState(() => fAgent = on ? '' : id),
                          child: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: a == null ? VColors.panel : agentColor(a), border: Border.all(color: on ? VColors.red : VColors.line, width: on ? 3 : 1)),
                            clipBehavior: Clip.antiAlias,
                            child: a == null ? const Icon(Icons.person, size: 18) : webImage(a.icon, fit: BoxFit.cover),
                          ),
                        ),
                      ),
                    );
                  }),
              ]),
            ),
          ],
          const SizedBox(height: 8),
          Row(children: [
            PopupMenuButton<String>(
              tooltip: 'Sort',
              initialValue: sort,
              onSelected: (v) => setState(() => sort = v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'updated', child: Text('Last changed')),
                PopupMenuItem(value: 'created', child: Text('Newest')),
                PopupMenuItem(value: 'name', child: Text('Name: A to Z')),
              ],
              child: Padding(padding: const EdgeInsets.all(8), child: Row(children: [const Icon(Icons.sort, size: 18), const SizedBox(width: 6), Text('SORT', style: VText.m(10))])),
            ),
            const Spacer(),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: false, icon: Icon(Icons.view_agenda_outlined, size: 18)), ButtonSegment(value: true, icon: Icon(Icons.grid_view, size: 18))],
              selected: {grid},
              onSelectionChanged: (v) => setState(() => grid = v.first),
            ),
          ]),
          const SizedBox(height: 8),
          if (plans.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(children: [
                const Icon(Icons.map_outlined, size: 48, color: VColors.muted),
                const SizedBox(height: 10),
                Text(filtering && before > 0 ? 'NOTHING MATCHES' : 'NO PLANS YET', style: VText.d(20, weight: FontWeight.w900)),
                const SizedBox(height: 4),
                const Muted('Plan a round on any map: place agents and abilities, draw, and play it step by step.', size: 12),
                const SizedBox(height: 12),
                FilledButton.icon(onPressed: () => openPlan(context, map: widget.map), icon: const Icon(Icons.add), label: const Text('NEW PLAN')),
              ]),
            ),
          for (final e in byMap.entries) ...[
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 6),
              child: Row(children: [const Icon(Icons.map_outlined, size: 18, color: VColors.muted), const SizedBox(width: 6), Text('${mapName(e.key)}  ${e.value.length}', style: VText.d(18, weight: FontWeight.w800))]),
            ),
            if (grid)
              LayoutBuilder(builder: (context, box) {
                final cols = (box.maxWidth / 200).floor().clamp(2, 6);
                final w = (box.maxWidth - 10 * (cols - 1)) / cols;
                return Wrap(spacing: 10, runSpacing: 10, children: [for (final p in e.value) SizedBox(width: w, child: _card(pb, p, true))]);
              })
            else
              for (final p in e.value) Padding(padding: const EdgeInsets.only(bottom: 8), child: _card(pb, p, false)),
          ],
        ]);
        return widget.embedded ? body : Scaffold(appBar: AppBar(title: const Text('PLAYBOOK')), body: body);
      },
    );
  }

  Widget _card(Playbook pb, Plan p, bool big) {
    final sub = '${p.side == 'defense' ? 'Defense' : 'Attack'} · Steps: ${p.steps.length}${p.folder.isNotEmpty ? ' · ${p.folder}' : ''}';
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openPlan(context, plan: p),
        onLongPress: () => _menu(pb, p),
        child: big
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: const EdgeInsets.all(8), child: PlanThumb(plan: p)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 4, 8),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name.isEmpty ? 'Untitled plan' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)),
                        Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
                      ]),
                    ),
                    IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _menu(pb, p)),
                  ]),
                ),
              ])
            : Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  SizedBox(width: 84, height: 84, child: PlanThumb(plan: p)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name.isEmpty ? 'Untitled plan' : p.name, style: VText.b(16, weight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Row(children: [Icon(p.side == 'defense' ? Icons.shield_outlined : Icons.colorize, size: 14, color: VColors.muted), const SizedBox(width: 4), Flexible(child: Text(sub, style: VText.b(12, color: VColors.muted)))]),
                    ]),
                  ),
                  IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _menu(pb, p)),
                ]),
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------- planner

class PlanEditor extends StatefulWidget {
  const PlanEditor({super.key, required this.plan});
  final Plan plan;
  @override
  State<PlanEditor> createState() => _PlanEditorState();
}

class _PlanEditorState extends State<PlanEditor> {
  late Plan plan = widget.plan.copy();
  int step = 0;
  String tab = 'agents', team = 'ally', abilityAgent = '';
  String? draw; // pen / eraser
  int penColor = 0xFFFF4655;
  bool dashed = false, arrow = false;
  String? selected;
  double iconSize = 1, speed = 1, zoom = 1;
  // 13.0.1: board zoom buttons, fit and rotate.
  final viewCtl = TransformationController();
  final viewKey = GlobalKey();
  int turns = 0;

  void _zoomBy(double f) {
    final size = viewKey.currentContext?.size;
    if (size == null) return;
    final cur = viewCtl.value.getMaxScaleOnAxis();
    final sc = (cur * f).clamp(1.0, 4.0);
    final c = Offset(size.width / 2, size.height / 2);
    viewCtl.value = Matrix4.diagonal3Values(sc, sc, 1)..setTranslationRaw(c.dx * (1 - sc), c.dy * (1 - sc), 0);
  }
  final undo = <String>[], redo = <String>[];
  Timer? playing;
  final shot = GlobalKey();
  bool dirty = false;
  // 13.0: what the board shows while a GIF is being made, and its progress.
  List<PlanItem>? _gifFrame;
  double? gifProgress;

  static const _colors = [0xFFFF4655, 0xFF4DA3FF, 0xFFF2C94C, 0xFF3FD18B, 0xFFECE8E1, 0xFFB98CFF];

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureMaps();
    DiscoverData.instance.ensureAgents();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => iconSize = p.getDouble('plan.iconSize') ?? 1);
    });
  }

  @override
  void dispose() {
    viewCtl.dispose();
    playing?.cancel();
    super.dispose();
  }

  MapInfo? get _map => DiscoverData.instance.maps.where((m) => m.id == plan.map).firstOrNull;
  List<PlanItem> get items => plan.steps[step];

  String _snap() => jsonEncode(plan.toJson());

  void _change(VoidCallback f) {
    undo.add(_snap());
    if (undo.length > 60) undo.removeAt(0);
    redo.clear();
    setState(() {
      f();
      dirty = true;
    });
  }

  void _restore(String j) {
    final p = Plan.fromJson(jsonDecode(j));
    if (p == null) return;
    setState(() {
      plan = p;
      step = step.clamp(0, plan.steps.length - 1);
      dirty = true;
    });
  }

  String _id() => '${DateTime.now().microsecondsSinceEpoch}';

  void _add(PlanItem it) {
    _change(() => items.add(it));
    setState(() => selected = it.id);
  }

  void _save({bool quiet = false}) {
    if (plan.map.isEmpty) return;
    if (plan.name.trim().isEmpty) plan.name = _map?.name ?? 'Plan';
    Playbook(AppScope.of(context).data).save(plan);
    dirty = false;
    if (!quiet) toast(context, 'Saved to your Playbook');
  }

  void _play() {
    if (playing != null) {
      playing!.cancel();
      setState(() => playing = null);
      return;
    }
    setState(() => step = 0);
    playing = Timer.periodic(Duration(milliseconds: (1400 / speed).round()), (t) {
      if (!mounted) return t.cancel();
      if (step >= plan.steps.length - 1) {
        t.cancel();
        setState(() => playing = null);
      } else {
        setState(() => step++);
      }
    });
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final maps = planMaps();
    if (plan.map.isEmpty && maps.isNotEmpty) plan.map = maps.first.id;
    return ListenableBuilder(
      listenable: DiscoverData.instance,
      builder: (context, _) => PopScope(
        canPop: !dirty,
        onPopInvokedWithResult: (did, _) async {
          if (did) return;
          final r = await showDialog<String>(
            context: context,
            builder: (context) => AlertDialog(
              backgroundColor: VColors.panel,
              title: const Text('SAVE THIS PLAN?'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, 'drop'), child: const Text('DON\'T SAVE')),
                FilledButton(onPressed: () => Navigator.pop(context, 'save'), child: const Text('SAVE')),
              ],
            ),
          );
          if (!context.mounted || r == null) return;
          if (r == 'save') _save(quiet: true);
          dirty = false;
          Navigator.of(context).pop();
        },
        child: Scaffold(
          appBar: AppBar(
            title: GestureDetector(
              onTap: () async {
                final n = await askText(context, title: 'NAME THIS PLAN', initial: plan.name.isEmpty ? (_map?.name ?? '') : plan.name);
                if (n != null) setState(() => plan.name = n.trim());
              },
              child: Text((plan.name.isEmpty ? _map?.name ?? 'New plan' : plan.name).toUpperCase()),
            ),
            actions: [
              IconButton(
                tooltip: 'Share',
                icon: const Icon(Icons.share_outlined),
                onPressed: () async {
                  final how = await showModalBottomSheet<String>(
                    context: context,
                    backgroundColor: VColors.panel,
                    builder: (context) => SafeArea(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        ListTile(leading: const Icon(Icons.image_outlined), title: const Text('As a picture (this step)'), onTap: () => Navigator.pop(context, 'pic')),
                        ListTile(
                          leading: const Icon(Icons.gif_box_outlined),
                          title: const Text('As an animated GIF'),
                          subtitle: Text(plan.steps.length < 2 ? 'Add a second step to animate it' : 'Every step, with agents and abilities moving'),
                          enabled: plan.steps.length >= 2,
                          onTap: () => Navigator.pop(context, 'gif'),
                        ),
                        ListTile(leading: const Icon(Icons.public), title: const Text('As a link'), subtitle: const Text('Opens the plan on the website; the app imports it too'), onTap: () => Navigator.pop(context, 'link')),
                        ListTile(leading: const Icon(Icons.link), title: const Text('As a code to paste in VALOWISH'), subtitle: const Text('Every step, editable'), onTap: () => Navigator.pop(context, 'code')),
                      ]),
                    ),
                  );
                  if (!context.mounted || how == null) return;
                  if (how == 'link') {
                    await Clipboard.setData(ClipboardData(text: plan.shareLink));
                    if (context.mounted) toast(context, 'Link copied. It never expires.');
                  } else if (how == 'gif') {
                    await _makeGif();
                  } else if (how == 'pic') {
                    sharePicture(shot, name: 'VALOWISH-${(plan.name.isEmpty ? 'plan' : plan.name).replaceAll(' ', '-')}', text: '${plan.name} · ${_map?.name ?? ''}');
                  } else {
                    Share.share('${plan.name} (${_map?.name ?? ''}, ${plan.side}) · open VALOWISH › Discover › Playbook › Paste a plan\n${plan.shareCode}');
                  }
                },
              ),
              IconButton(tooltip: 'Save to Playbook', icon: const Icon(Icons.save_outlined), onPressed: _save),
              IconButton(tooltip: 'More', icon: const Icon(Icons.tune), onPressed: _more),
            ],
          ),
          bottomNavigationBar: gifProgress == null
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(gifProgress! < 0.65 ? 'Recording every step…' : 'Making the GIF…', style: VText.b(13, weight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: gifProgress, minHeight: 5, backgroundColor: VColors.line, color: VColors.red),
                    ]),
                  ),
                ),
          body: LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth > 900;
            final board = _board(maps);
            final controls = _controls();
            if (wide) {
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 6, child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: board)),
                Expanded(flex: 4, child: ListView(padding: const EdgeInsets.fromLTRB(0, 16, 16, 40), children: controls)),
              ]);
            }
            return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [board, const SizedBox(height: 10), ...controls]);
          }),
        ),
      ),
    );
  }

  Widget _board(List<MapInfo> maps) {
    final sel = items.where((i) => i.id == selected).firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 14, side: const BorderSide(color: VColors.line))),
        padding: const EdgeInsets.all(8),
        child: Stack(children: [
          ClipRect(
            child: InteractiveViewer(
              key: viewKey,
              transformationController: viewCtl,
              minScale: 1,
              maxScale: 4,
              panEnabled: draw == null,
              scaleEnabled: draw == null,
              child: RepaintBoundary(
                key: shot,
                child: RotatedBox(
                  quarterTurns: turns,
                  child: ColoredBox(
                  color: const VColor(0xFF0F1923),
                  child: PlanCanvas(
                    map: _map,
                    items: _gifFrame ?? items,
                    flip: plan.side == 'defense',
                    iconSize: iconSize,
                    selected: selected,
                    drawing: draw,
                    onTapItem: (it) => setState(() => selected = selected == it.id ? null : it.id),
                    onTapMap: (_, __) => setState(() => selected = null),
                    onMove: (it, x, y) => setState(() {
                      it.x = x;
                      it.y = y;
                      dirty = true;
                    }),
                    onMoveEnd: () => undo.add(_snap()),
                    onStroke: (pts) => _change(() => items.add(PlanItem(id: _id(), kind: 'draw', points: pts, color: penColor, dashed: dashed, arrow: arrow))),
                    onErase: (x, y) {
                      final hit = items.where((i) => i.kind == 'draw' && i.points.any((p) => (p.$1 - x).abs() < 0.025 && (p.$2 - y).abs() < 0.025)).toList();
                      if (hit.isNotEmpty) _change(() => items.removeWhere(hit.contains));
                    },
                  ),
                ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 4,
            top: 4,
            child: Column(children: [
              IconButton.filledTonal(tooltip: 'Zoom in', icon: const Icon(Icons.add), onPressed: () => _zoomBy(1.4)),
              IconButton.filledTonal(tooltip: 'Zoom out', icon: const Icon(Icons.remove), onPressed: () => _zoomBy(1 / 1.4)),
              IconButton.filledTonal(tooltip: 'Fit to screen', icon: const Icon(Icons.fit_screen_outlined), onPressed: () => viewCtl.value = Matrix4.identity()),
              IconButton.filledTonal(tooltip: 'Rotate the map', icon: const Icon(Icons.rotate_90_degrees_cw_outlined), onPressed: () => setState(() => turns = (turns + 1) % 4)),
            ]),
          ),
          Positioned(
            right: 4,
            bottom: 4,
            child: Column(children: [
              IconButton.filledTonal(
                tooltip: 'Attack / Defense',
                icon: const Icon(Icons.sync),
                onPressed: () => _change(() => plan.side = plan.side == 'defense' ? 'attack' : 'defense'),
              ),
            ]),
          ),
        ]),
      ),
      if (sel != null) ...[const SizedBox(height: 8), _selectedBar(sel)],
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            value: maps.any((m) => m.id == plan.map) ? plan.map : null,
            isExpanded: true,
            decoration: const InputDecoration(isDense: true, labelText: 'Map'),
            items: [
              for (final m in maps)
                DropdownMenuItem(
                  value: m.id,
                  child: Row(children: [
                    SizedBox(width: 44, height: 26, child: ClipRRect(borderRadius: BorderRadius.circular(4), child: webImage(m.listImage, fit: BoxFit.cover))),
                    const SizedBox(width: 8),
                    Flexible(child: Text(m.name, overflow: TextOverflow.ellipsis)),
                  ]),
                ),
            ],
            onChanged: (v) {
              if (v != null) _change(() => plan.map = v);
            },
          ),
        ),
        const SizedBox(width: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'attack', icon: Icon(Icons.colorize, size: 16), label: Text('Attack')),
            ButtonSegment(value: 'defense', icon: Icon(Icons.shield_outlined, size: 16), label: Text('Defense')),
          ],
          selected: {plan.side},
          onSelectionChanged: (v) => _change(() => plan.side = v.first),
        ),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        IconButton.filledTonal(tooltip: playing != null ? 'Stop' : 'Play every step', icon: Icon(playing != null ? Icons.stop : Icons.play_arrow), onPressed: plan.steps.length > 1 ? _play : null),
        const SizedBox(width: 6),
        Expanded(
          child: SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (var i = 0; i < plan.steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: GestureDetector(
                    onLongPress: plan.steps.length < 2
                        ? null
                        : () async {
                            if (!await confirm(context, title: 'DELETE STEP ${i + 1}?', message: 'Everything placed in this step is removed.', ok: 'DELETE', danger: true)) return;
                            _change(() {
                              plan.steps.removeAt(i);
                              step = step.clamp(0, plan.steps.length - 1);
                            });
                          },
                    child: ChoiceChip(label: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w900)), selected: i == step, showCheckmark: false, onSelected: (_) => setState(() {
                          step = i;
                          selected = null;
                        })),
                  ),
                ),
              IconButton.filledTonal(
                tooltip: 'New step (starts as a copy of this one)',
                icon: const Icon(Icons.add),
                onPressed: () => _change(() {
                  plan.steps.insert(step + 1, [for (final it in items) it.copy()]);
                  step++;
                }),
              ),
            ]),
          ),
        ),
        IconButton(tooltip: 'Undo', icon: const Icon(Icons.undo), onPressed: undo.isEmpty ? null : () {
          redo.add(_snap());
          _restore(undo.removeLast());
        }),
        IconButton(tooltip: 'Redo', icon: const Icon(Icons.redo), onPressed: redo.isEmpty ? null : () {
          undo.add(_snap());
          _restore(redo.removeLast());
        }),
      ]),
    ]);
  }

  Widget _selectedBar(PlanItem it) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 8, side: const BorderSide(color: VColors.lineHi))),
        child: Row(children: [
          Expanded(child: Text(it.label.isNotEmpty ? it.label : it.kind == 'text' ? it.text : kPlanTools[it.ref]?.$1 ?? it.kind, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800))),
          if (it.kind == 'ability' || it.ref == 'area' || it.ref.startsWith('cone'))
            SizedBox(
              width: 140,
              child: Slider(value: it.size.clamp(0.5, 6), min: 0.5, max: 6, onChanged: (v) => setState(() {
                    it.size = v;
                    dirty = true;
                  }), onChangeEnd: (_) => undo.add(_snap())),
            ),
          if (it.ref.startsWith('cone'))
            IconButton(tooltip: 'Turn', icon: const Icon(Icons.rotate_right), onPressed: () => _change(() => it.angle += 0.3927)),
          if (it.kind == 'text')
            IconButton(tooltip: 'Edit text', icon: const Icon(Icons.edit_outlined), onPressed: () async {
              final t = await askText(context, title: 'TEXT', initial: it.text);
              if (t != null) _change(() => it.text = t);
            }),
          if (it.kind == 'agent' || it.kind == 'ability' || it.kind == 'tool')
            IconButton(tooltip: 'Ally / enemy', icon: Icon(Icons.swap_horiz, color: it.team == 'enemy' ? kEnemyColor : kAllyColor), onPressed: () => _change(() => it.team = it.team == 'enemy' ? 'ally' : 'enemy')),
          if (it.kind != 'draw')
            IconButton(
              tooltip: 'Duplicate',
              icon: const Icon(Icons.copy_all_outlined),
              onPressed: () {
                final c = it.copy();
                final dup = PlanItem(id: _id(), kind: c.kind, x: (c.x + 0.04).clamp(0, 1), y: (c.y + 0.04).clamp(0, 1), team: c.team, ref: c.ref, label: c.label, text: c.text, color: c.color, size: c.size, angle: c.angle, dashed: c.dashed, arrow: c.arrow);
                _add(dup);
              },
            ),
          IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline, color: VColors.red), onPressed: () => _change(() {
                items.removeWhere((x) => x.id == it.id);
                selected = null;
              })),
        ]),
      );

  List<Widget> _controls() => [
        CutTabs(
          tabs: const [('agents', 'Agents'), ('abilities', 'Abilities'), ('tools', 'Tools'), ('draw', 'Draw')],
          value: tab,
          onChanged: (v) => setState(() {
            tab = v;
            draw = v == 'draw' ? (draw ?? 'pen') : null;
          }),
        ),
        const SizedBox(height: 10),
        if (tab != 'draw')
          Row(children: [
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'ally', icon: Icon(Icons.circle, size: 12, color: kAllyColor), label: Text('Ally')),
                ButtonSegment(value: 'enemy', icon: Icon(Icons.circle, size: 12, color: kEnemyColor), label: Text('Enemy')),
              ],
              selected: {team},
              onSelectionChanged: (v) => setState(() => team = v.first),
            ),
          ]),
        const SizedBox(height: 10),
        ...switch (tab) {
          'abilities' => _abilities(),
          'tools' => _tools(),
          'draw' => _draw(),
          _ => _agents(),
        },
        const SizedBox(height: 8),
        if (tab != 'draw') const Muted('Tap to place it in the middle, then drag it where it goes. Tap something on the map to size, turn or delete it.', size: 11),
      ];

  List<Widget> _agents() {
    final agents = [...DiscoverData.instance.agents]..sort((a, b) => a.name.compareTo(b.name));
    return [
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final a in agents)
          InkWell(
            onTap: () => _add(PlanItem(id: _id(), kind: 'agent', ref: a.id, label: a.name, team: team, x: 0.5, y: 0.5)),
            child: SizedBox(
              width: 62,
              child: Column(children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: agentColor(a), border: Border.all(color: team == 'enemy' ? kEnemyColor : kAllyColor, width: 2)),
                  clipBehavior: Clip.antiAlias,
                  child: webImage(a.icon, fit: BoxFit.cover),
                ),
                const SizedBox(height: 3),
                Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, weight: FontWeight.w600)),
              ]),
            ),
          ),
      ]),
    ];
  }

  List<Widget> _abilities() {
    final agents = [...DiscoverData.instance.agents]..sort((a, b) => a.name.compareTo(b.name));
    if (abilityAgent.isEmpty) {
      final placed = items.where((i) => i.kind == 'agent').map((i) => i.ref).firstOrNull;
      abilityAgent = placed ?? (agents.isEmpty ? '' : agents.first.id);
    }
    final ag = DiscoverData.instance.agent(abilityAgent);
    final abilities = ag == null ? const <Ability>[] : ag.abilities.where((a) => a.slot != 'Passive' && a.icon.isNotEmpty).toList();
    return [
      DropdownButtonFormField<String>(
        value: ag?.id,
        isExpanded: true,
        decoration: const InputDecoration(isDense: true, labelText: 'Agent'),
        items: [
          for (final a in agents)
            DropdownMenuItem(
              value: a.id,
              child: Row(children: [SizedBox(width: 26, height: 26, child: ClipOval(child: webImage(a.icon))), const SizedBox(width: 8), Text(a.name)]),
            ),
        ],
        onChanged: (v) => setState(() => abilityAgent = v ?? ''),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 12, runSpacing: 10, children: [
        for (final ab in abilities)
          InkWell(
            onTap: () => _add(PlanItem(id: _id(), kind: 'ability', ref: ab.icon, label: '${ag!.name} · ${ab.name}', team: team, size: 2)),
            child: SizedBox(
              width: 76,
              child: Column(children: [
                Stack(clipBehavior: Clip.none, children: [
                  Container(
                    width: 52,
                    height: 52,
                    padding: const EdgeInsets.all(9),
                    decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 8, side: BorderSide(color: team == 'enemy' ? kEnemyColor : kAllyColor))),
                    child: webImage(ab.icon, fit: BoxFit.contain),
                  ),
                  Positioned(right: -6, bottom: -6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 4), color: VColors.bg, child: Text(ab.key, style: VText.m(9, color: VColors.white)))),
                ]),
                const SizedBox(height: 6),
                Text(ab.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.b(11, weight: FontWeight.w600)),
              ]),
            ),
          ),
      ]),
    ];
  }

  List<Widget> _tools() => [
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                final t = await askText(context, title: 'ADD TEXT', hint: 'e.g. Wait for the flash');
                if (t != null && t.trim().isNotEmpty) _add(PlanItem(id: _id(), kind: 'text', text: t.trim(), color: team == 'enemy' ? 0xFFFF4655 : 0xFF4DA3FF));
              },
              icon: const Icon(Icons.title, size: 18),
              label: const Text('TEXT'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _addImage,
              icon: const Icon(Icons.image_outlined, size: 18),
              label: const Text('IMAGE'),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final e in kPlanTools.entries)
            InkWell(
              onTap: () => _add(PlanItem(id: _id(), kind: 'tool', ref: e.key, label: e.value.$1, team: team, size: e.key == 'area' ? 2 : 1)),
              child: SizedBox(
                width: 76,
                child: Column(children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line))),
                    child: Icon(e.value.$2, color: Color(e.value.$3)),
                  ),
                  const SizedBox(height: 4),
                  Text(e.value.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, weight: FontWeight.w600)),
                ]),
              ),
            ),
        ]),
      ];

  Future<void> _addImage() async {
    final how = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: VColors.panel,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.link), title: const Text('From a link'), onTap: () => Navigator.pop(context, 'link')),
          ListTile(leading: const Icon(Icons.photo_outlined), title: const Text('From this device'), subtitle: const Text('Small pictures only (up to 150 KB)'), onTap: () => Navigator.pop(context, 'file')),
        ]),
      ),
    );
    if (!mounted || how == null) return;
    if (how == 'link') {
      final u = await askText(context, title: 'IMAGE LINK', hint: 'https://…');
      if (u != null && u.startsWith('http')) _add(PlanItem(id: _id(), kind: 'image', ref: u.trim()));
      return;
    }
    final r = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    final f = r?.files.firstOrNull;
    if (f?.bytes == null || !mounted) return;
    if (f!.bytes!.length > 150 * 1024) return toast(context, 'That picture is too big (${(f.bytes!.length / 1024).round()} KB). Use a smaller one or a link.');
    final ext = (f.extension ?? 'png').toLowerCase();
    _add(PlanItem(id: _id(), kind: 'image', ref: 'data:image/${ext == 'jpg' ? 'jpeg' : ext};base64,${base64Encode(f.bytes!)}'));
  }

  List<Widget> _draw() => [
        Row(children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'pen', icon: Icon(Icons.edit_outlined, size: 16), label: Text('Pen')),
              ButtonSegment(value: 'eraser', icon: Icon(Icons.cleaning_services_outlined, size: 16), label: Text('Eraser')),
            ],
            selected: {draw ?? 'pen'},
            onSelectionChanged: (v) => setState(() => draw = v.first),
          ),
          const Spacer(),
          IconButton.filledTonal(tooltip: 'Dashed line', isSelected: dashed, icon: Icon(Icons.more_horiz, color: dashed ? VColors.red : null), onPressed: () => setState(() => dashed = !dashed)),
          const SizedBox(width: 6),
          IconButton.filledTonal(tooltip: 'Arrow at the end', isSelected: arrow, icon: Icon(Icons.north_east, color: arrow ? VColors.red : null), onPressed: () => setState(() => arrow = !arrow)),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 14, children: [
          for (final c in _colors)
            GestureDetector(
              onTap: () => setState(() {
                penColor = c;
                draw = 'pen';
              }),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: Color(c), shape: BoxShape.circle, border: Border.all(color: penColor == c ? VColors.white : Colors.transparent, width: 3)),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        const Muted('Draw on the map with your finger or mouse. While drawing, the map doesn\'t move or zoom.', size: 11),
      ];

  /// The board between two steps: things in both move from one spot to the
  /// other, things only in the first fade out at the half, new ones show then.
  List<PlanItem> _between(List<PlanItem> a, List<PlanItem> b, double t) {
    final next = {for (final it in b) it.id: it};
    final out = <PlanItem>[];
    for (final it in a) {
      final n = next[it.id];
      if (n == null) {
        if (t < 0.5) out.add(it);
        continue;
      }
      final c = it.copy();
      c.x = it.x + (n.x - it.x) * t;
      c.y = it.y + (n.y - it.y) * t;
      out.add(c);
    }
    final had = {for (final it in a) it.id};
    if (t >= 0.5) out.addAll(b.where((it) => !had.contains(it.id)));
    return out;
  }

  Future<GifFrame?> _grab() async {
    await WidgetsBinding.instance.endOfFrame;
    final box = shot.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (box == null) return null;
    final im = await box.toImage(pixelRatio: (520 / box.size.width).clamp(0.5, 2.0));
    final data = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
    final w = im.width, h = im.height;
    im.dispose();
    return data == null ? null : (w, h, data.buffer.asUint8List(), 0);
  }

  Future<void> _makeGif() async {
    if (gifProgress != null || plan.steps.length < 2) return;
    playing?.cancel();
    final keepStep = step, keepSel = selected, keepZoom = zoom;
    setState(() {
      playing = null;
      selected = null;
      zoom = 1;
      gifProgress = 0;
    });
    final hold = (120 / speed).round(), tween = 6, tweenTime = (6 / speed).round().clamp(2, 20);
    final frames = <GifFrame>[];
    try {
      for (var i = 0; i < plan.steps.length; i++) {
        setState(() {
          step = i;
          _gifFrame = null;
        });
        final f = await _grab();
        if (f != null) frames.add((f.$1, f.$2, f.$3, i == plan.steps.length - 1 ? hold * 2 : hold));
        if (i < plan.steps.length - 1) {
          for (var k = 1; k < tween; k++) {
            setState(() => _gifFrame = _between(plan.steps[i], plan.steps[i + 1], k / tween));
            final g = await _grab();
            if (g != null) frames.add((g.$1, g.$2, g.$3, tweenTime));
          }
        }
        if (mounted) setState(() => gifProgress = (i + 1) / plan.steps.length * 0.6);
      }
      if (!mounted) return;
      setState(() {
        _gifFrame = null;
        step = keepStep;
        selected = keepSel;
        zoom = keepZoom;
        gifProgress = 0.7;
      });
      final bytes = await encodeGif(frames);
      if (!mounted) return;
      setState(() => gifProgress = 1);
      final name = 'VALOWISH-${(plan.name.isEmpty ? (_map?.name ?? 'plan') : plan.name).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')}';
      final msg = await saveOrShareFile(bytes, name, 'gif', 'image/gif', text: '${plan.name} · ${_map?.name ?? ''}');
      if (mounted) toast(context, msg);
    } catch (e) {
      if (mounted) toast(context, 'Couldn\'t make the GIF: $e');
    } finally {
      if (mounted) {
        setState(() {
          _gifFrame = null;
          gifProgress = null;
          step = keepStep;
        });
      }
    }
  }

  /// 13.0: the same plan from the other side: attackers become defenders and
  /// the other way round, and the map turns with it. Undo brings it back.
  void _swapSide() {
    _change(() {
      plan.side = plan.side == 'defense' ? 'attack' : 'defense';
      for (final st in plan.steps) {
        for (final it in st) {
          if (it.team == 'ally') {
            it.team = 'enemy';
          } else if (it.team == 'enemy') {
            it.team = 'ally';
          }
        }
      }
    });
    toast(context, plan.side == 'defense' ? 'Now a defense plan' : 'Now an attack plan');
  }

  /// 13.0: saves this plan, then opens a copy of it to change.
  void _duplicatePlan() {
    _save(quiet: true);
    final now = DateTime.now().millisecondsSinceEpoch;
    final c = plan.copy();
    final copy = Plan(id: '$now', name: '${plan.name.isEmpty ? (_map?.name ?? 'Plan') : plan.name} (copy)', map: c.map, side: c.side, folder: c.folder, steps: c.steps, created: now, updated: now);
    Playbook(AppScope.of(context).data).save(copy);
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => PlanEditor(plan: copy)));
    toast(context, 'Copy made. You\'re editing the copy.');
  }

  Future<void> _more() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: VColors.panel,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setS) {
          void clear(bool all, bool Function(PlanItem) what) {
            _change(() {
              for (final s in all ? plan.steps : [items]) {
                s.removeWhere(what);
              }
            });
            setS(() {});
          }

          var allSteps = false;
          return StatefulBuilder(builder: (context, setT) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('MORE', style: VText.d(22, weight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  Text('PLAN', style: VText.m(10)),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          _swapSide();
                          Navigator.pop(context);
                        },
                        icon: const Icon(Icons.swap_horiz),
                        label: Text(plan.side == 'defense' ? 'MAKE IT ATTACK' : 'MAKE IT DEFENSE'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          _duplicatePlan();
                        },
                        icon: const Icon(Icons.copy_all_outlined),
                        label: const Text('DUPLICATE PLAN'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Text('PLAYBACK SPEED', style: VText.m(10)),
                  const SizedBox(height: 6),
                  SegmentedButton<double>(
                    showSelectedIcon: false,
                    segments: const [ButtonSegment(value: 0.5, label: Text('0.5x')), ButtonSegment(value: 1, label: Text('1x')), ButtonSegment(value: 2, label: Text('2x'))],
                    selected: {speed},
                    onSelectionChanged: (v) => setT(() => setState(() => speed = v.first)),
                  ),
                  const SizedBox(height: 14),
                  Text('ICON SIZE', style: VText.m(10)),
                  const SizedBox(height: 6),
                  SegmentedButton<double>(
                    showSelectedIcon: false,
                    segments: const [ButtonSegment(value: 0.75, label: Text('Small')), ButtonSegment(value: 1, label: Text('Medium')), ButtonSegment(value: 1.35, label: Text('Large'))],
                    selected: {iconSize},
                    onSelectionChanged: (v) {
                      setT(() => setState(() => iconSize = v.first));
                      SharedPreferences.getInstance().then((p) => p.setDouble('plan.iconSize', v.first));
                    },
                  ),
                  const SizedBox(height: 14),
                  Text('CLEAR', style: VText.m(10)),
                  const SizedBox(height: 6),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [ButtonSegment(value: false, label: Text('This step')), ButtonSegment(value: true, label: Text('All steps'))],
                    selected: {allSteps},
                    onSelectionChanged: (v) => setT(() => allSteps = v.first),
                  ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final (l, k) in [('Agents', 'agent'), ('Abilities', 'ability'), ('Tools', 'tool'), ('Text', 'text'), ('Image', 'image'), ('Drawings', 'draw')])
                      OutlinedButton(onPressed: () => clear(allSteps, (i) => i.kind == k), child: Text(l)),
                  ]),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () async {
                      if (!await confirm(context, title: 'CLEAR EVERYTHING?', message: 'Every step goes back to an empty map. Undo can bring it back.', ok: 'CLEAR', danger: true)) return;
                      _change(() {
                        plan.steps = [[]];
                        step = 0;
                      });
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.delete_sweep_outlined, color: VColors.red),
                    label: const Text('CLEAR EVERYTHING', style: TextStyle(color: VColors.red)),
                  ),
                ]),
              ),
            );
          });
        },
      ),
    );
  }
}

/// 13.0.1: a plan or lineup link the web app was started with opens it.
void openPlaybookStartLink(BuildContext context) {
  final q = Uri.base.queryParameters;
  final plan = q['plan'];
  if (plan != null && plan.isNotEmpty) {
    final p = Plan.fromShareCode('VWPLAN:$plan');
    if (p != null) {
      Playbook(AppScope.of(context).data).save(p);
      openPlan(context, plan: p);
    }
  }
}
