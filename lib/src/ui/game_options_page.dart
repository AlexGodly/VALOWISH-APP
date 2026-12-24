// 13.1.2: Game settings is back next to Crosshairs (Profile and Settings).
// 12.0: Game settings. VALORANT's own settings for the Riot account in use:
// sensitivity, the crosshairs in the game (15 slots), key bindings, minimap,
// presets, backups and copying to another Riot account. Changes are gathered
// and saved together, after a backup.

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
import 'game_settings_keys.dart';
import 'graphics_settings.dart';
import 'theme.dart';
import 'widgets.dart';

class GameOptionsPage extends StatefulWidget {
  const GameOptionsPage({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<GameOptionsPage> createState() => _GameOptionsPageState();
}

class _GameOptionsPageState extends State<GameOptionsPage> {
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
              child: Center(child: Muted('Sign in with a Riot account to see and change its VALORANT settings.')),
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
          else ...[
            _sensitivity(g),
            _crosshairs(s, a, g),
            KeyBindingsSection(settings: g, onEdit: (f) => setState(() => f(_edit('key bindings')))),
            _minimap(g),
            const GraphicsSection(),
            _presets(s, a, g),
            _backups(s, a),
          ],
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
        return Scaffold(appBar: AppBar(title: const Text('GAME SETTINGS')), body: list, bottomNavigationBar: bar);
      },
    );
  }

  // ------------------------------------------------------------------ pieces

  Widget _header(RiotAccount? a) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('GAME SETTINGS', style: VText.d(26, weight: FontWeight.w900)),
              Text(a == null ? 'No Riot account' : '${a.riotId} · VALORANT\'s own settings, saved on your Riot account', style: VText.b(12, color: VColors.muted)),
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

  Widget _sensitivity(GameSettings g) {
    String n(double v) => v.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
    Widget row(String label, IconData icon, Color c, double v, double max, ValueChanged<double> set, {String sub = ''}) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: _iconBox(icon, c),
          title: Text(label, style: VText.b(15, weight: FontWeight.w800)),
          subtitle: sub.isEmpty ? null : Text(sub),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [Text(n(v), style: VText.d(20, weight: FontWeight.w900)), const Icon(Icons.chevron_right)]),
          onTap: () async {
            var value = v;
            final ok = await showModalBottomSheet<bool>(
              context: context,
              backgroundColor: VColors.panel,
              builder: (context) => StatefulBuilder(
                builder: (context, setS) => SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(label.toUpperCase(), style: VText.d(22, weight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      ValueSlider(label: label, value: value, min: 0.001, max: max, step: 0.001, decimals: 3, onChanged: (x) => setS(() => value = x)),
                      const SizedBox(height: 10),
                      Row(children: [
                        if (max <= 5) TextButton(onPressed: () => setS(() => value = 1), child: const Text('DEFAULT (1)')),
                        const Spacer(),
                        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('DONE')),
                      ]),
                    ]),
                  ),
                ),
              ),
            );
            if (ok == true && value != v) setState(() => set(value));
          },
        );
    return _section('Sensitivity', Icons.mouse_outlined, [
      _card([
        row('Sensitivity: aim', Icons.mouse_outlined, VColors.red, g.sensitivity, 10, (v) => _edit('sensitivity').sensitivity = v),
        row('ADS sensitivity multiplier', Icons.center_focus_strong_outlined, const Color(0xFF4DA3FF), g.adsMultiplier, 5, (v) => _edit('ADS multiplier').adsMultiplier = v,
            sub: g.adsMultiplier == 1 ? 'Default' : ''),
        row('Scoped sensitivity multiplier', Icons.my_location, VColors.violet, g.scopedMultiplier, 5, (v) => _edit('scoped multiplier').scopedMultiplier = v,
            sub: g.scopedMultiplier == 1 ? 'Default' : ''),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: _iconBox(Icons.swap_vert, VColors.red),
          value: g.invertMouse,
          onChanged: (v) => setState(() => _edit('invert mouse').invertMouse = v),
          title: Text('Invert mouse', style: VText.b(15, weight: FontWeight.w800)),
        ),
      ]),
    ]);
  }

  // ------------------------------------------------------------------ crosshairs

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

  Widget _minimap(GameSettings g) {
    final items = g.matching('Minimap');
    return _section('Minimap', Icons.map_outlined, [
      if (items.isEmpty)
        const Muted('Your account keeps the game\'s default minimap settings. Change one in VALORANT once and it shows up here.', size: 12)
      else
        _card([
          for (final it in items) _settingRow(g, it),
        ]),
    ]);
  }

  Widget _settingRow(GameSettings g, GameSetting it) {
    final label = settingLabel(it.name);
    if (it.value is bool) {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: it.value as bool,
        onChanged: (v) => setState(() => _edit('minimap').setSetting(it.list, it.name, v)),
        title: Text(label, style: VText.b(14, weight: FontWeight.w700)),
      );
    }
    if (it.value is num) {
      final isInt = it.list == 'intSettings';
      final v = (it.value as num).toDouble();
      return ValueSlider(
        label: label,
        value: v,
        min: 0,
        max: isInt ? (v > 10 ? v * 2 : 10) : (v > 2 ? v * 2 : 2),
        step: isInt ? 1 : 0.001,
        decimals: isInt ? 0 : 3,
        onChanged: (x) => setState(() => _edit('minimap').setSetting(it.list, it.name, isInt ? x.round() : x)),
      );
    }
    return ListTile(contentPadding: EdgeInsets.zero, title: Text(label), trailing: Text('${it.value}'));
  }

  // ------------------------------------------------------------------ presets

  List<Map<String, dynamic>> _presetList(AppScope s) => [for (final o in (s.data.root['gamePresets'] as List? ?? const [])) asMap(o)];

  Future<void> _newPreset(AppScope s, GameSettings g) async {
    final parts = {'crosshairs': true, 'sensitivity': true, 'keys': true, 'minimap': true};
    var name = 'Preset ${_presetList(s).length + 1}';
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.panel,
      builder: (context) => StatefulBuilder(
        builder: (context, setS) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 12 + MediaQuery.of(context).viewInsets.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('NEW PRESET', style: VText.d(22, weight: FontWeight.w900)),
              const SizedBox(height: 8),
              TextField(controller: TextEditingController(text: name), decoration: const InputDecoration(labelText: 'Name'), onChanged: (v) => name = v),
              const SizedBox(height: 8),
              const Muted('Saves these settings as they are now. Applying it later changes only what you keep ticked.', size: 12),
              for (final (k, l) in [('crosshairs', 'Crosshairs'), ('sensitivity', 'Sensitivity'), ('keys', 'Key bindings'), ('minimap', 'Minimap')])
                CheckboxListTile(contentPadding: EdgeInsets.zero, value: parts[k], onChanged: (v) => setS(() => parts[k] = v ?? false), title: Text(l)),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('SAVE PRESET')),
            ]),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final preset = {
      'id': '${DateTime.now().millisecondsSinceEpoch}',
      'name': name.trim().isEmpty ? 'Preset' : name.trim(),
      'at': DateTime.now().toIso8601String(),
      'parts': g.extract(parts.entries.where((e) => e.value).map((e) => e.key).toSet()),
    };
    s.data.root['gamePresets'] = [..._presetList(s), preset];
    s.data.save();
    setState(() {});
  }

  Widget _presets(AppScope s, RiotAccount a, GameSettings g) {
    final list = _presetList(s);
    return _section('Presets', Icons.inventory_2_outlined, trailing: '${list.length}/10', [
      LayoutBuilder(builder: (context, box) {
        final cols = (box.maxWidth / 220).floor().clamp(2, 5);
        final w = (box.maxWidth - 10 * (cols - 1)) / cols;
        return Wrap(spacing: 10, runSpacing: 10, children: [
          for (final p in list)
            SizedBox(
              width: w,
              height: 150,
              child: Material(
                color: VColors.panel,
                shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
                child: InkWell(
                  onTap: () async {
                    final pick = await showModalBottomSheet<String>(
                      context: context,
                      backgroundColor: VColors.panel,
                      builder: (context) => SafeArea(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          ListTile(title: Text('${p['name']}', style: VText.d(20, weight: FontWeight.w900)), subtitle: Text('Has: ${presetParts(p).join(', ')}')),
                          ListTile(leading: const Icon(Icons.download_done), title: Text('Apply to ${a.riotId}'), onTap: () => Navigator.pop(context, 'apply')),
                          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Rename'), onTap: () => Navigator.pop(context, 'rename')),
                          ListTile(leading: const Icon(Icons.delete_outline, color: VColors.red), title: const Text('Delete'), onTap: () => Navigator.pop(context, 'delete')),
                        ]),
                      ),
                    );
                    if (!mounted || pick == null) return;
                    if (pick == 'apply') {
                      setState(() => _edit('preset "${p['name']}"').merge(asMap(p['parts'])));
                      toast(context, 'Preset loaded. Press APPLY TO GAME to save it on ${a.riotId}.');
                    } else if (pick == 'rename') {
                      final n = await askText(context, title: 'RENAME PRESET', initial: '${p['name']}');
                      if (n == null || !mounted) return;
                      p['name'] = n.trim();
                      s.data.root['gamePresets'] = list;
                      s.data.save();
                      setState(() {});
                    } else if (pick == 'delete') {
                      if (!await confirm(context, title: 'DELETE "${'${p['name']}'.toUpperCase()}"?', message: 'Only the preset is deleted.', ok: 'DELETE', danger: true)) return;
                      s.data.root['gamePresets'] = [for (final x in list) if (x['id'] != p['id']) x];
                      s.data.save();
                      setState(() {});
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _iconBox(Icons.inventory_2_outlined, VColors.gold),
                      const Spacer(),
                      Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w800)),
                      Text(presetParts(p).join(' · ').toUpperCase(), maxLines: 2, style: VText.m(8.5)),
                    ]),
                  ),
                ),
              ),
            ),
          if (list.length < 10)
            SizedBox(
              width: w,
              height: 150,
              child: Material(
                color: VColors.panel2,
                shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
                child: InkWell(
                  onTap: () => _newPreset(s, g),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    _iconBox(Icons.add, VColors.red),
                    const SizedBox(height: 10),
                    Text('New preset', style: VText.b(15, weight: FontWeight.w800)),
                  ]),
                ),
              ),
            ),
        ]);
      }),
      const SizedBox(height: 6),
      const Muted('Presets are kept in your VALOWISH account, so any Riot account can use them.', size: 11),
    ]);
  }

  // ------------------------------------------------------------------ backups

  Widget _backups(AppScope s, RiotAccount a) {
    final store = GameSettingsStore.instance;
    final list = store.backups;
    String when(DateTime d) {
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      final l = d.toLocal();
      return '${months[l.month - 1]} ${l.day}, ${l.year} · ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    }

    return _section('Backups', Icons.backup_outlined, trailing: '${list.length}', [
      Row(children: [
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: busy
                ? null
                : () async {
                    final n = await askText(context, title: 'NAME THIS BACKUP', initial: 'Backup ${list.where((b) => !b.auto).length + 1}');
                    if (n == null || !mounted) return;
                    setState(() => busy = true);
                    try {
                      final blob = await s.riot.client.settingsBlob(a);
                      await store.addBackup(SettingsBackup(DateTime.now(), a.riotId, n.trim().isEmpty ? 'Backup' : n.trim(), blob));
                      if (mounted) toast(context, 'Backed up');
                    } catch (e) {
                      if (mounted) toast(context, e is RiotException ? e.message : '$e');
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            icon: const Icon(Icons.backup_outlined, size: 18),
            label: const Text('BACK UP NOW'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _copyToAccount(s, a),
            icon: const Icon(Icons.swap_horiz, size: 18),
            label: const Text('COPY TO ACCOUNT'),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      if (list.isEmpty)
        _card([const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Muted('No backups yet. VALOWISH makes one by itself before every change.'))])
      else
        _card([
          for (final b in list.take(30))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _iconBox(b.auto ? Icons.history : Icons.backup_outlined, b.auto ? VColors.muted : VColors.gold),
              title: Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)),
              subtitle: Text('${b.riotId} · ${when(b.at)}${b.auto ? ' · automatic' : ''}'),
              trailing: PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'restore') {
                    final ok = await confirm(context,
                        title: 'RESTORE "${b.name.toUpperCase()}"?',
                        ok: 'RESTORE',
                        message: 'Replaces every VALORANT setting of ${a.riotId} with this backup${b.riotId != a.riotId ? ' (taken from ${b.riotId})' : ''}. What\'s there now is backed up first. Close VALORANT first.');
                    if (!ok || !mounted) return;
                    setState(() => busy = true);
                    try {
                      final next = GameSettings.decode(b.blob);
                      await store.save(s.riot.client, a, next, what: 'restoring "${b.name}"');
                      draft = null;
                      changes.clear();
                      if (mounted) toast(context, 'Restored on ${a.riotId}');
                    } catch (e) {
                      if (mounted) toast(context, e is RiotException ? e.message : '$e');
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  } else if (v == 'rename') {
                    final n = await askText(context, title: 'RENAME BACKUP', initial: b.name);
                    if (n != null) await store.renameBackup(b, n.trim());
                  } else if (v == 'delete') {
                    await store.removeBackup(b);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'restore', child: Text('Restore')),
                  PopupMenuItem(value: 'rename', child: Text('Rename (keeps it)')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
        ]),
      const SizedBox(height: 6),
      Muted('Backups are kept on this device. VALOWISH keeps your own backups and the last ${GameSettingsStore.keepAuto} automatic ones.', size: 11),
    ]);
  }

  Future<void> _copyToAccount(AppScope s, RiotAccount from) async {
    final others = s.riot.accounts.where((x) => x.puuid != from.puuid && !x.needsSignIn).toList();
    if (others.isEmpty) return toast(context, 'Add another Riot account first (Profile › Riot accounts).');
    final to = others.length == 1
        ? others.first
        : await showModalBottomSheet<RiotAccount>(
            context: context,
            backgroundColor: VColors.panel,
            builder: (context) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(title: Text('COPY ${from.riotId.toUpperCase()}\'S SETTINGS TO', style: VText.d(18, weight: FontWeight.w900))),
                for (final x in others) ListTile(leading: const Icon(Icons.person_outline), title: Text(x.riotId), subtitle: Text(x.region.toUpperCase()), onTap: () => Navigator.pop(context, x)),
              ]),
            ),
          );
    if (to == null || !mounted) return;
    final ok = await confirm(context,
        title: 'COPY TO ${to.riotId.toUpperCase()}?',
        ok: 'COPY',
        message: 'Every VALORANT setting of ${from.riotId} (crosshairs, key bindings, sensitivity, minimap…) replaces ${to.riotId}\'s. ${to.riotId}\'s settings are backed up first.');
    if (!ok || !mounted) return;
    setState(() => busy = true);
    try {
      final g = GameSettings.decode(await s.riot.client.settingsBlob(from));
      await GameSettingsStore.instance.save(s.riot.client, to, g, what: 'copy from ${from.riotId}');
      if (mounted) toast(context, 'Copied to ${to.riotId}');
    } catch (e) {
      if (mounted) toast(context, e is RiotException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

List<String> presetParts(Map p) => [
      for (final (k, l) in [('crosshairs', 'Crosshairs'), ('sensitivity', 'Sensitivity'), ('keys', 'Key bindings'), ('minimap', 'Minimap')])
        if (asMap(p['parts']).containsKey(k)) l,
    ];

/// "EAresBoolSettingName::MinimapRotation" → "Minimap rotation".
String settingLabel(String e) => bindLabel(e.contains('::') ? e.split('::').last : e);
