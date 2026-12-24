// 12.0: crosshair library. Bookmark (yours, no limit), General, Pro and Fun
// (VALOWISH's lists). Search, sort, list or grid, select several at once, and
// badges for what's in the game right now.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/crosshair.dart';
import '../data/crosshair_library.dart';
import '../data/game_settings_service.dart';
import 'crosshair_apply.dart';
import 'crosshair_editor.dart';
import 'crosshair_view.dart';
import 'game_settings_page.dart';
import 'theme.dart';
import 'widgets.dart';

Future<String?> openCrosshairLibrary(BuildContext context, {bool pick = false, String tab = 'bookmark'}) =>
    Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => CrosshairLibraryScreen(pick: pick, tab: tab)));

class _Entry {
  _Entry({required this.key, required this.name, required this.code, this.sub = '', this.saved, this.added = 0});
  final String key, name, code, sub;
  final SavedCrosshair? saved;
  final int added;
  Crosshair? _x;
  Crosshair? get x => _x ??= Crosshair.tryParse(code);
}

class CrosshairLibraryScreen extends StatefulWidget {
  const CrosshairLibraryScreen({super.key, this.pick = false, this.tab = 'bookmark', this.embedded = false});
  /// Picking one to add to the game: tapping returns its code.
  final bool pick;
  final String tab;
  /// 13.1.1: inside Profile (no top bar of its own).
  final bool embedded;
  @override
  State<CrosshairLibraryScreen> createState() => _CrosshairLibraryScreenState();
}

class _CrosshairLibraryScreenState extends State<CrosshairLibraryScreen> {
  late String tab = widget.tab;
  String query = '', sort = 'default';
  bool grid = true, selecting = false;
  final selected = <String>{};

  @override
  void initState() {
    super.initState();
    CrosshairCatalog.instance.ensure();
    CrossBackgrounds.load();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => grid = p.getBool('crosshair.grid') ?? true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = AppScope.of(context);
      final a = s.riot.active;
      if (a != null && !a.needsSignIn) GameSettingsStore.instance.load(s.riot.client, a);
    });
  }

  List<_Entry> _entries(AppScope s) {
    final cat = CrosshairCatalog.instance;
    final list = switch (tab) {
      'general' => [for (final c in cat.general) _Entry(key: 'g:${c.name}', name: c.name, code: c.code)],
      'pro' => [for (final c in cat.pro) _Entry(key: 'p:${c.team}:${c.name}', name: c.name, code: c.code, sub: c.team)],
      'fun' => [for (final c in cat.fun) _Entry(key: 'f:${c.name}', name: c.name, code: c.code)],
      _ => [for (final c in CrosshairLibrary(s.data).items) _Entry(key: c.id, name: c.name, code: c.code, sub: c.source, saved: c, added: c.added)],
    };
    final q = query.trim().toLowerCase();
    var out = q.isEmpty ? list : list.where((e) => e.name.toLowerCase().contains(q) || e.sub.toLowerCase().contains(q) || e.code.toLowerCase().contains(q)).toList();
    switch (sort) {
      case 'name':
        out = [...out]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case 'team':
        out = [...out]..sort((a, b) => a.sub.toLowerCase() == b.sub.toLowerCase() ? a.name.toLowerCase().compareTo(b.name.toLowerCase()) : a.sub.toLowerCase().compareTo(b.sub.toLowerCase()));
      case 'recent':
        out = [...out]..sort((a, b) => b.added.compareTo(a.added));
    }
    return out;
  }

  Future<void> _addSheet() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: VColors.panel,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 10),
          ListTile(leading: const Icon(Icons.code), title: const Text('Add by code'), subtitle: const Text('Paste a crosshair code from the game or a friend'), onTap: () => Navigator.pop(context, 'code')),
          ListTile(leading: const Icon(Icons.tune), title: const Text('Make one'), subtitle: const Text('Start from the default crosshair'), onTap: () => Navigator.pop(context, 'new')),
          const SizedBox(height: 10),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'new') return openCrosshairEditor(context, name: 'New crosshair', code: '0');
    final clip = (await Clipboard.getData('text/plain'))?.text ?? '';
    if (!mounted) return;
    final t = await askText(context, title: 'ADD BY CODE', initial: Crosshair.isCode(clip) ? clip.trim() : '', hint: '0;P;c;5;h;0;0l;4;0o;2;0a;1;0f;0;1b;0');
    if (t == null || !mounted) return;
    final x = Crosshair.tryParse(t);
    if (x == null) return toast(context, 'That isn\'t a VALORANT crosshair code');
    final n = await askText(context, title: 'NAME IT', initial: 'My crosshair');
    if (n == null || !mounted) return;
    CrosshairLibrary(AppScope.of(context).data).add(n, x.code);
    setState(() => tab = 'bookmark');
    toast(context, 'Added to your library');
  }

  Future<void> _settingsSheet() async {
    final s = AppScope.of(context);
    final lib = CrosshairLibrary(s.data);
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    var leastUsed = p.getBool(GameSettingsStore.replaceLeastUsedKey) ?? false;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: VColors.panel,
      builder: (context) => StatefulBuilder(
        builder: (context, setS) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('LIBRARY SETTINGS', style: VText.d(22, weight: FontWeight.w900)),
              const SizedBox(height: 10),
              RadioListTile<bool>(
                contentPadding: EdgeInsets.zero,
                value: false,
                groupValue: lib.perAccount,
                onChanged: (_) => setS(() {
                  lib.mergeInto(toPerAccount: false);
                  lib.perAccount = false;
                }),
                title: const Text('One library for every Riot account'),
                subtitle: const Text('Kept in your VALOWISH account'),
              ),
              RadioListTile<bool>(
                contentPadding: EdgeInsets.zero,
                value: true,
                groupValue: lib.perAccount,
                onChanged: (_) => setS(() {
                  lib.mergeInto(toPerAccount: true);
                  lib.perAccount = true;
                }),
                title: const Text('A library per Riot account'),
                subtitle: const Text('Each Riot account keeps its own. Switching copies your crosshairs over, nothing is deleted.'),
              ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: leastUsed,
                onChanged: (v) {
                  p.setBool(GameSettingsStore.replaceLeastUsedKey, v);
                  setS(() => leastUsed = v);
                },
                title: const Text('When the 15 game slots are full, replace the least used'),
                subtitle: const Text('Off: VALOWISH asks which slot to replace. Pinned slots are never replaced.'),
              ),
            ]),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _sortSheet() async {
    var pick = sort;
    final r = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: VColors.panel,
      builder: (context) => StatefulBuilder(
        builder: (context, setS) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('SORT & FILTER', style: VText.d(22, weight: FontWeight.w900)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (k, l) in [('default', 'Default'), ('name', 'Name: A to Z'), if (tab == 'bookmark') ('recent', 'Recently added'), if (tab == 'pro') ('team', 'Team')])
                  ChoiceChip(label: Text(l), selected: pick == k, showCheckmark: false, onSelected: (_) => setS(() => pick = k)),
              ]),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context, 'default'), child: const Text('RESET'))),
                const SizedBox(width: 10),
                Expanded(child: FilledButton(onPressed: () => Navigator.pop(context, pick), child: const Text('APPLY'))),
              ]),
            ]),
          ),
        ),
      ),
    );
    if (r != null) setState(() => sort = r);
  }

  void _toggleBookmark(AppScope s, _Entry e) {
    final lib = CrosshairLibrary(s.data);
    if (lib.has(e.code)) {
      lib.removeCode(e.code);
      toast(context, 'Removed from your library');
    } else {
      lib.add(e.name, e.code, source: e.sub.isNotEmpty ? e.sub : switch (tab) { 'pro' => 'Pro', 'fun' => 'Fun', 'general' => 'General', _ => '' });
      toast(context, 'Saved to your library');
    }
    setState(() {});
  }

  Future<void> _open(_Entry e) async {
    if (selecting) {
      setState(() => selected.contains(e.key) ? selected.remove(e.key) : selected.add(e.key));
      return;
    }
    if (widget.pick) {
      Navigator.pop(context, '${e.name}\n${e.code}');
      return;
    }
    await openCrosshairEditor(context, name: e.name, code: e.code, saved: e.saved, source: e.sub);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([CrosshairCatalog.instance, GameSettingsStore.instance, s.data]),
      builder: (context, _) {
        final entries = _entries(s);
        final lib = CrosshairLibrary(s.data);
        final chosen = entries.where((e) => selected.contains(e.key)).toList();
        final counts = {
          'bookmark': lib.items.length,
          'general': CrosshairCatalog.instance.general.length,
          'pro': CrosshairCatalog.instance.pro.length,
          'fun': CrosshairCatalog.instance.fun.length,
        };
        // 13.1.1: Crosshairs is one page: your Riot account's crosshairs are its first tab.
        final tabsRow = CutTabs(
          tabs: [
            if (!widget.pick) ('account', 'On account · ${GameSettingsStore.instance.of(AppScope.of(context).riot.active?.puuid ?? '')?.crosshairs.length ?? 0}'),
            for (final (k, l) in [('bookmark', 'Bookmark'), ('general', 'General'), ('pro', 'Pro'), ('fun', 'Fun')]) (k, '$l · ${counts[k]}'),
          ],
          value: tab,
          onChanged: (v) => setState(() {
            tab = v;
            selected.clear();
            if ((sort == 'team' && v != 'pro') || (sort == 'recent' && v != 'bookmark')) sort = 'default';
          }),
        );
        if (tab == 'account' && !widget.pick) {
          final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: tabsRow),
            const Expanded(child: GameSettingsPage(embedded: true, inLibrary: true)),
          ]);
          if (widget.embedded) return body;
          return Scaffold(
            appBar: AppBar(title: const Text('CROSSHAIRS'), actions: [IconButton(tooltip: 'Library settings', icon: const Icon(Icons.settings_outlined), onPressed: _settingsSheet)]),
            body: body,
          );
        }
        return Scaffold(
          appBar: widget.embedded ? null : AppBar(
            title: Text(widget.pick ? 'PICK A CROSSHAIR' : 'CROSSHAIRS'),
            actions: [
              IconButton(tooltip: 'Library settings', icon: const Icon(Icons.settings_outlined), onPressed: _settingsSheet),
            ],
          ),
          floatingActionButton: selecting || widget.pick
              ? null
              : FloatingActionButton.extended(onPressed: _addSheet, icon: const Icon(Icons.add), label: const Text('ADD CROSSHAIR')),
          bottomNavigationBar: !selecting
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                    child: Row(children: [
                      Text('${chosen.length} SELECTED', style: VText.m(10)),
                      const Spacer(),
                      IconButton(
                        tooltip: tab == 'bookmark' ? 'Remove from library' : 'Save to library',
                        icon: Icon(tab == 'bookmark' ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined),
                        onPressed: chosen.isEmpty
                            ? null
                            : () {
                                if (tab == 'bookmark') {
                                  lib.remove([for (final e in chosen) e.saved?.id ?? ''].where((x) => x.isNotEmpty));
                                } else {
                                  for (final e in chosen) {
                                    lib.add(e.name, e.code, source: e.sub);
                                  }
                                }
                                toast(context, tab == 'bookmark' ? 'Removed ${chosen.length}' : 'Saved ${chosen.length} to your library');
                                setState(() => selected.clear());
                              },
                      ),
                      IconButton(
                        tooltip: 'Copy codes',
                        icon: const Icon(Icons.copy),
                        onPressed: chosen.isEmpty
                            ? null
                            : () {
                                Clipboard.setData(ClipboardData(text: [for (final e in chosen) '${e.name}: ${e.code}'].join('\n')));
                                toast(context, 'Copied ${chosen.length} codes');
                              },
                      ),
                      IconButton(
                        tooltip: 'Share',
                        icon: const Icon(Icons.ios_share),
                        onPressed: chosen.isEmpty ? null : () => Share.share([for (final e in chosen) '${e.name}: ${e.code}'].join('\n')),
                      ),
                    ]),
                  ),
                ),
          body: CustomScrollView(slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              sliver: SliverList.list(children: [
                tabsRow,
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search crosshairs, players, teams…', isDense: true),
                      onChanged: (v) => setState(() => query = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(tooltip: 'Sort & filter', icon: Icon(Icons.sort, color: sort == 'default' ? null : VColors.red), onPressed: _sortSheet),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  if (!widget.pick)
                    TextButton.icon(
                      onPressed: () => setState(() {
                        selecting = !selecting;
                        selected.clear();
                      }),
                      icon: Icon(selecting ? Icons.close : Icons.check_circle_outline, size: 18),
                      label: Text(selecting ? 'DONE' : 'SELECT'),
                    ),
                  if (selecting) TextButton(onPressed: () => setState(() => selected.addAll(entries.map((e) => e.key))), child: const Text('ALL')),
                  const Spacer(),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [ButtonSegment(value: false, icon: Icon(Icons.view_agenda_outlined, size: 18)), ButtonSegment(value: true, icon: Icon(Icons.grid_view, size: 18))],
                    selected: {grid},
                    onSelectionChanged: (v) {
                      setState(() => grid = v.first);
                      SharedPreferences.getInstance().then((p) => p.setBool('crosshair.grid', grid));
                    },
                  ),
                ]),
                const SizedBox(height: 4),
                const CrossBackgroundStrip(height: 44),
                const SizedBox(height: 10),
              ]),
            ),
            if (entries.isEmpty)
              SliverFillRemaining(hasScrollBody: false, child: _empty())
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
                sliver: SliverLayoutBuilder(builder: (context, c) {
                  final w = c.crossAxisExtent;
                  if (!grid) {
                    return SliverList.separated(
                      itemCount: entries.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) => _row(s, entries[i]),
                    );
                  }
                  final cols = (w / 210).floor().clamp(2, 6);
                  return SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.92),
                    itemCount: entries.length,
                    itemBuilder: (context, i) => _card(s, entries[i]),
                  );
                }),
              ),
          ]),
        );
      },
    );
  }

  Widget _empty() => Padding(
        padding: const EdgeInsets.all(30),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(width: 84, height: 84, decoration: BoxDecoration(color: VColors.red.withValues(alpha: 0.15), shape: BoxShape.circle), child: const Icon(Icons.bookmark, size: 40, color: VColors.red)),
          const SizedBox(height: 14),
          Text(query.isNotEmpty ? 'NOTHING MATCHES "${query.toUpperCase()}"' : 'NO SAVED CROSSHAIRS YET', textAlign: TextAlign.center, style: VText.d(20, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          if (query.isEmpty) ...[
            const Muted('Save any crosshair with its bookmark, add one by code, or make your own. Crosshairs in your game are added here when you open In-game settings.', size: 12),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
              FilledButton.icon(onPressed: _addSheet, icon: const Icon(Icons.add), label: const Text('ADD CROSSHAIR')),
              OutlinedButton.icon(onPressed: () => setState(() => tab = 'pro'), icon: const Icon(Icons.military_tech_outlined), label: const Text('BROWSE PRO')),
            ]),
          ],
        ]),
      );

  /// In game / in use badge for the active Riot account.
  Widget? _badge(AppScope s, _Entry e) {
    final a = s.riot.active;
    if (a == null) return null;
    final store = GameSettingsStore.instance;
    final i = store.slotOf(a.puuid, e.code);
    if (i < 0) return null;
    final using = store.inUse(a.puuid, e.code);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: using ? VColors.red : Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(4)),
      child: Text(using ? 'IN USE' : 'IN GAME · ${i + 1}', style: VText.m(8, color: Colors.white)),
    );
  }

  Widget _pin(AppScope s, _Entry e) {
    final saved = CrosshairLibrary(s.data).has(e.code);
    return IconButton(
      tooltip: saved ? 'Remove from your library' : 'Save to your library',
      visualDensity: VisualDensity.compact,
      icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border, color: saved ? VColors.red : VColors.muted),
      onPressed: () => _toggleBookmark(s, e),
    );
  }

  Widget _check(_Entry e) => Icon(selected.contains(e.key) ? Icons.check_circle : Icons.radio_button_unchecked, color: selected.contains(e.key) ? VColors.red : VColors.muted);

  Widget _card(AppScope s, _Entry e) {
    final badge = _badge(s, e);
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 10, side: BorderSide(color: selected.contains(e.key) ? VColors.red : VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(e),
        onLongPress: widget.pick
            ? null
            : () => setState(() {
                  selecting = true;
                  selected.add(e.key);
                }),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              CrosshairView(crosshair: e.x, zoom: 3, radius: 0),
              if (badge != null) Positioned(left: 6, top: 6, child: badge),
              if (selecting) Positioned(right: 6, top: 6, child: _check(e)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 2, 6),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13.5, weight: FontWeight.w800)),
                  if (e.sub.isNotEmpty) Text(e.sub.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8.5)),
                ]),
              ),
              if (!selecting && !widget.pick) _pin(s, e),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _row(AppScope s, _Entry e) {
    final badge = _badge(s, e);
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 10, side: BorderSide(color: selected.contains(e.key) ? VColors.red : VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(e),
        onLongPress: widget.pick
            ? null
            : () => setState(() {
                  selecting = true;
                  selected.add(e.key);
                }),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            SizedBox(width: 120, height: 76, child: CrosshairView(crosshair: e.x, zoom: 2.5, radius: 8)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.name, style: VText.b(15, weight: FontWeight.w800)),
                if (e.sub.isNotEmpty) Text(e.sub.toUpperCase(), style: VText.m(9)),
                if (badge != null) ...[const SizedBox(height: 4), badge],
              ]),
            ),
            if (selecting) _check(e) else if (!widget.pick) ...[
              IconButton(
                tooltip: 'Copy code',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy, size: 18, color: VColors.muted),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: e.code));
                  toast(context, 'Code copied');
                },
              ),
              if (s.riot.active != null && e.x != null)
                IconButton(
                  tooltip: 'Use in game',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.download_done_outlined, size: 18, color: VColors.muted),
                  onPressed: () => applyCrosshair(context, e.name, e.x!),
                ),
              _pin(s, e),
            ],
          ]),
        ),
      ),
    );
  }
}
