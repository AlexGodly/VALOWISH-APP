// 13.1: Crosshairs. The crosshairs saved on the Riot account in use (the 15
// game slots), with the library and editor. The other game settings pages were
// removed; changes are saved together, after a backup.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/crosshair.dart';
import '../data/crosshair_library.dart';
import '../data/game_settings.dart';
import '../data/game_settings_service.dart';
import '../data/json_util.dart';
import '../data/keybinds.dart';
import '../riot/riot_client.dart';
import 'crosshair_apply.dart';
import 'crosshair_editor.dart';
import 'crosshair_library_screen.dart';
import 'crosshair_view.dart';
import 'theme.dart';
import 'widgets.dart';

class GameSettingsPage extends StatefulWidget {
  const GameSettingsPage({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<GameSettingsPage> createState() => _GameSettingsPageState();
}

class _GameSettingsPageState extends State<GameSettingsPage> {
  /// Edited copy; null when nothing changed.
  GameSettings? draft;
  final changes = <String>{};
  String? puuid;
  String view = 'list';
  Set<int> pins = {};
  bool busy = false;

  RiotAccount? get _account => AppScope.of(context).riot.active;

  @override
  void initState() {
    super.initState();
    CrossBackgrounds.load();
    GameSettingsStore.instance.loadBackups();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => view = p.getString('ingame.crossView') ?? 'list');
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool fresh = false}) async {
    final s = AppScope.of(context);
    final a = _account;
    if (a == null || a.needsSignIn) return;
    puuid = a.puuid;
    draft = null;
    changes.clear();
    final g = await GameSettingsStore.instance.load(s.riot.client, a, fresh: fresh);
    pins = await GameSettingsStore.instance.pins(a.puuid);
    if (g != null) _autoImport(s, a, g);
    if (mounted) setState(() {});
  }

  /// The first time, crosshairs already in the game are added to your library.
  Future<void> _autoImport(AppScope s, RiotAccount a, GameSettings g) async {
    final p = await SharedPreferences.getInstance();
    final key = 'crosshair.imported.${a.puuid}';
    if (p.getBool(key) == true) return;
    final lib = CrosshairLibrary(s.data);
    for (final c in g.crosshairs) {
      lib.add(c.name, c.crosshair.code, source: a.riotId);
    }
    await p.setBool(key, true);
  }

  GameSettings? _current() {
    final a = _account;
    if (a == null) return null;
    return draft ?? GameSettingsStore.instance.of(a.puuid);
  }

  GameSettings _edit(String what) {
    final base = GameSettingsStore.instance.of(_account!.puuid)!;
    draft ??= base.copy();
    changes.add(what);
    return draft!;
  }

  Future<void> _saveAll() async {
    final s = AppScope.of(context);
    final a = _account, d = draft;
    if (a == null || d == null) return;
    final ok = await confirm(context,
        title: 'APPLY TO ${a.riotId.toUpperCase()}?',
        ok: 'APPLY',
        message: 'Changes: ${changes.join(', ')}.\n\nVALOWISH backs up your settings first. If VALORANT is open, restart it to see the changes (the game can also overwrite them when it closes).');
    if (!ok || !mounted) return;
    setState(() => busy = true);
    try {
      await GameSettingsStore.instance.save(s.riot.client, a, d, what: changes.join(', '));
      draft = null;
      changes.clear();
      if (mounted) toast(context, 'Saved on ${a.riotId}');
    } catch (e) {
      if (mounted) toast(context, e is RiotException ? e.message : 'Couldn\'t save: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([GameSettingsStore.instance, s.riot]),
      builder: (context, _) {
        final a = _account;
        if (a != null && a.puuid != puuid) WidgetsBinding.instance.addPostFrameCallback((_) => _load());
        final store = GameSettingsStore.instance;
        final g = _current();
        final content = <Widget>[
          _header(a),
          if (a == null || a.needsSignIn)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: Muted('Sign in with a Riot account to see and change its crosshairs. The Crosshair library works without one.')),
            )
          else if (g == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: store.loading(a.puuid)
                    ? const CircularProgressIndicator()
                    : Column(children: [
                        Muted(store.errorOf(a.puuid) ?? 'Loading your settings…'),
                        const SizedBox(height: 10),
                        Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                          OutlinedButton.icon(onPressed: () => _load(fresh: true), icon: const Icon(Icons.refresh), label: const Text('TRY AGAIN')),
                          // 13.0: the library and editor don't need Riot's settings.
                          FilledButton.tonalIcon(onPressed: () => openCrosshairLibrary(context), icon: const Icon(Icons.add), label: const Text('CROSSHAIR LIBRARY')),
                        ]),
                      ]),
              ),
            )
          else
            _crosshairs(s, a, g),
        ];
        final list = ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, widget.embedded ? 160 : 100), children: content);
        final bar = draft == null
            ? null
            : SafeArea(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  decoration: const BoxDecoration(color: VColors.panel, border: Border(top: BorderSide(color: VColors.line))),
                  child: Row(children: [
                    Expanded(child: Text('${changes.length} change${changes.length == 1 ? '' : 's'} not saved yet', style: VText.b(13, weight: FontWeight.w700))),
                    TextButton(onPressed: busy ? null : () => setState(() {
                          draft = null;
                          changes.clear();
                        }), child: const Text('DISCARD')),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      onPressed: busy ? null : _saveAll,
                      icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.download_done, size: 18),
                      label: const Text('APPLY TO GAME'),
                    ),
                  ]),
                ),
              );
        if (widget.embedded) {
          return Column(children: [Expanded(child: list), if (bar != null) bar]);
        }
        return Scaffold(appBar: AppBar(title: const Text('CROSSHAIRS')), body: list, bottomNavigationBar: bar);
      },
    );
  }

  // ------------------------------------------------------------------ pieces

  Widget _header(RiotAccount? a) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('CROSSHAIRS', style: VText.d(26, weight: FontWeight.w900)),
              Text(a == null ? 'No Riot account' : '${a.riotId} · the crosshairs saved on your Riot account', style: VText.b(12, color: VColors.muted)),
            ]),
          ),
          if (a != null)
            IconButton(
              tooltip: 'Load from account again',
              icon: const Icon(Icons.refresh),
              onPressed: draft != null
                  ? () async {
                      if (await confirm(context, title: 'LOAD AGAIN?', message: 'Your changes that aren\'t saved yet are lost.', ok: 'LOAD')) _load(fresh: true);
                    }
                  : () => _load(fresh: true),
            ),
        ]),
      );

  Widget _section(String title, IconData icon, List<Widget> children, {String? trailing, Widget? action}) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, size: 20, color: VColors.red),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: VText.d(22, weight: FontWeight.w900))),
            if (trailing != null) Text(trailing, style: VText.b(14, color: VColors.muted, weight: FontWeight.w700)),
            if (action != null) action,
          ]),
          const SizedBox(height: 8),
          ...children,
        ]),
      );

  Widget _card(List<Widget> children) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _iconBox(IconData i, Color c) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: c.withValues(alpha: 0.16), shape: BoxShape.circle),
        child: Icon(i, size: 20, color: c),
      );

  // ------------------------------------------------------------------ sensitivity

  void _setList(GameSettings g, List<(String, Crosshair, Map?)> list, int inUse, String what) {
    final d = _edit(what);
    d.setCrosshairs(list, inUse);
  }

  List<(String, Crosshair, Map?)> _list(GameSettings g) => [for (final c in g.crosshairs) (c.name, c.crosshair, c.raw as Map?)];

  Future<void> _addToGame(GameSettings g, String name, Crosshair x) async {
    final list = _list(g);
    if (list.any((e) => CrosshairLibrary.same(e.$2.code, x.code))) return toast(context, '"$name" is already in the game');
    if (list.length >= kGameCrosshairSlots) {
      final i = await pickSlotToReplace(context, g, pins);
      if (i == null) return;
      list[i] = (name, x, list[i].$3);
    } else {
      list.add((name, x, null));
    }
    setState(() => _setList(g, list, g.crosshairInUse.clamp(0, list.length - 1), 'crosshairs'));
  }

  Widget _crosshairs(AppScope s, RiotAccount a, GameSettings g) {
    final list = g.crosshairs;
    final using = g.crosshairInUse;
    Widget badge(int i) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: i == using ? VColors.red : Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(4)),
          child: Text(i == using ? 'IN USE' : 'SLOT ${i + 1}', style: VText.m(8, color: Colors.white)),
        );
    Future<void> menu(int i) async {
      final c = list[i];
      final pick = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: VColors.panel,
        builder: (context) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(title: Text(c.name, style: VText.d(20, weight: FontWeight.w900)), subtitle: Text('Slot ${i + 1} of ${list.length}${i == using ? ' · in use' : ''}')),
            if (i != using) ListTile(leading: const Icon(Icons.check_circle_outline), title: const Text('Use this crosshair'), onTap: () => Navigator.pop(context, 'use')),
            ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Edit (saves a copy to your library)'), onTap: () => Navigator.pop(context, 'edit')),
            ListTile(leading: Icon(pins.contains(i) ? Icons.push_pin : Icons.push_pin_outlined), title: Text(pins.contains(i) ? 'Unpin' : 'Pin (never swapped out)'), onTap: () => Navigator.pop(context, 'pin')),
            if (i > 0) ListTile(leading: const Icon(Icons.arrow_upward), title: const Text('Move up'), onTap: () => Navigator.pop(context, 'up')),
            if (i < list.length - 1) ListTile(leading: const Icon(Icons.arrow_downward), title: const Text('Move down'), onTap: () => Navigator.pop(context, 'down')),
            ListTile(leading: const Icon(Icons.copy), title: const Text('Copy code'), onTap: () => Navigator.pop(context, 'copy')),
            if (list.length > 1) ListTile(leading: const Icon(Icons.remove_circle_outline, color: VColors.red), title: const Text('Remove from the game (stays in your library)'), onTap: () => Navigator.pop(context, 'remove')),
          ]),
        ),
      );
      if (!mounted || pick == null) return;
      final l = _list(g);
      switch (pick) {
        case 'use':
          setState(() => _setList(g, l, i, 'crosshair in use'));
        case 'edit':
          await openCrosshairEditor(context, name: c.name, code: c.crosshair.code, source: a.riotId);
        case 'pin':
          pins.contains(i) ? pins.remove(i) : pins.add(i);
          await GameSettingsStore.instance.setPins(a.puuid, pins);
          setState(() {});
        case 'up' || 'down':
          final j = pick == 'up' ? i - 1 : i + 1;
          final t = l[i];
          l[i] = l[j];
          l[j] = t;
          final u = using == i ? j : using == j ? i : using;
          if (pins.contains(i) != pins.contains(j)) {
            pins.contains(i) ? (pins..remove(i)..add(j)) : (pins..remove(j)..add(i));
            await GameSettingsStore.instance.setPins(a.puuid, pins);
          }
          setState(() => _setList(g, l, u, 'crosshair order'));
        case 'copy':
          Clipboard.setData(ClipboardData(text: c.crosshair.code));
          toast(context, 'Code copied');
        case 'remove':
          CrosshairLibrary(s.data).add(c.name, c.crosshair.code, source: a.riotId);
          l.removeAt(i);
          final newPins = {for (final p in pins) if (p != i) p > i ? p - 1 : p};
          pins = newPins;
          await GameSettingsStore.instance.setPins(a.puuid, pins);
          setState(() => _setList(g, l, using == i ? 0 : using > i ? using - 1 : using, 'crosshairs'));
      }
    }

    Widget tile(int i, {bool big = false}) {
      final c = list[i];
      return Material(
        color: VColors.panel,
        shape: cutShape(cut: 10, side: BorderSide(color: i == using ? VColors.red : VColors.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => menu(i),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(
              aspectRatio: big ? 16 / 10 : 16 / 11,
              child: Stack(fit: StackFit.expand, children: [
                CrosshairView(crosshair: c.crosshair, zoom: big ? 2 : 2.5, radius: 0),
                Positioned(left: 6, top: 6, child: badge(i)),
                if (pins.contains(i)) const Positioned(right: 6, top: 6, child: Icon(Icons.push_pin, size: 16, color: VColors.gold)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)),
            ),
            if (big)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                child: FilledButton.tonal(
                  onPressed: i == using ? null : () => setState(() => _setList(g, _list(g), i, 'crosshair in use')),
                  child: Text(i == using ? 'IN USE' : 'USE THIS CROSSHAIR'),
                ),
              ),
          ]),
        ),
      );
    }

    return _section(
      'Crosshair',
      Icons.add,
      trailing: '${list.length} / $kGameCrosshairSlots',
      action: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'list', icon: Icon(Icons.view_agenda_outlined, size: 18)),
            ButtonSegment(value: 'grid', icon: Icon(Icons.grid_view, size: 18)),
            ButtonSegment(value: 'big', icon: Icon(Icons.view_carousel_outlined, size: 18)),
          ],
          selected: {view},
          onSelectionChanged: (v) {
            setState(() => view = v.first);
            SharedPreferences.getInstance().then((p) => p.setString('ingame.crossView', view));
          },
        ),
      ),
      [
        const CrossBackgroundStrip(height: 48),
        const SizedBox(height: 10),
        if (list.isEmpty) const Muted('No crosshairs on this account yet.'),
        if (view == 'list')
          _card([
            for (var i = 0; i < list.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => menu(i),
                leading: SizedBox(width: 84, height: 54, child: CrosshairView(crosshair: list[i].crosshair, zoom: 2, radius: 8)),
                title: Text(list[i].name, style: VText.b(15, weight: FontWeight.w800)),
                subtitle: Row(children: [badge(i), if (pins.contains(i)) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.push_pin, size: 14, color: VColors.gold))]),
                trailing: i == using
                    ? const Icon(Icons.check_circle, color: VColors.red)
                    : IconButton(tooltip: 'Use this crosshair', icon: const Icon(Icons.radio_button_unchecked), onPressed: () => setState(() => _setList(g, _list(g), i, 'crosshair in use'))),
              ),
          ])
        else if (view == 'grid')
          LayoutBuilder(builder: (context, box) {
            final cols = (box.maxWidth / 200).floor().clamp(2, 6);
            final w = (box.maxWidth - 10 * (cols - 1)) / cols;
            return Wrap(spacing: 10, runSpacing: 10, children: [for (var i = 0; i < list.length; i++) SizedBox(width: w, child: tile(i))]);
          })
        else
          SizedBox(
            height: 340,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, i) => SizedBox(width: 300, child: tile(i, big: true)),
            ),
          ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                final r = await openCrosshairLibrary(context, pick: true);
                if (r == null || !mounted) return;
                final parts = r.split('\n');
                final x = Crosshair.tryParse(parts.last);
                if (x != null) await _addToGame(g, parts.first, x);
              },
              icon: const Icon(Icons.bookmark_outline, size: 18),
              label: const Text('ADD FROM LIBRARY'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                final t = await askText(context, title: 'ADD FROM CODE', hint: '0;P;c;5;h;0;0l;4;0o;2;0a;1;0f;0;1b;0');
                if (t == null || !mounted) return;
                final x = Crosshair.tryParse(t);
                if (x == null) return toast(context, 'That isn\'t a VALORANT crosshair code');
                final n = await askText(context, title: 'NAME IT', initial: 'Crosshair ${list.length + 1}');
                if (n == null || !mounted) return;
                await _addToGame(g, n, x);
              },
              icon: const Icon(Icons.code, size: 18),
              label: const Text('ADD FROM CODE'),
            ),
          ),
        ]),
        TextButton.icon(onPressed: () => openCrosshairLibrary(context), icon: const Icon(Icons.collections_bookmark_outlined, size: 18), label: const Text('OPEN MY CROSSHAIR LIBRARY')),
      ],
    );
  }

  // ------------------------------------------------------------------ minimap
}

List<String> presetParts(Map p) => [
      for (final (k, l) in [('crosshairs', 'Crosshairs'), ('sensitivity', 'Sensitivity'), ('keys', 'Key bindings'), ('minimap', 'Minimap')])
        if (asMap(p['parts']).containsKey(k)) l,
    ];

/// "EAresBoolSettingName::MinimapRotation" → "Minimap rotation".
String settingLabel(String e) => bindLabel(e.contains('::') ? e.split('::').last : e);
