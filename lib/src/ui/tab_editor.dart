// VALOWISH 33.0: arrange your tabs: drag to move them, switch off the ones you
// don't use, for the dock (or sidebar) and for the tabs inside each page.
// 34.0: move a tab to another page, make main tabs of your own, and keep whole
// layouts as presets.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/json_util.dart';
import '../data/store_prefs.dart';
import '../data/tab_layout.dart';
import 'home_shell.dart' show DockPreview, mainTabIcon;
import 'shell_tabs.dart' show TabEntry, TabRowLook;
import 'settings_files.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

void openTabEditor(BuildContext context, [String page = 'main']) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => TabEditor(page: page), settings: const RouteSettings(name: 'Your tabs')));

/// Arranges a preset without touching the tabs you use now. Answers its new
/// layout, and whether to equip it; null when you leave without saving.
Future<(Map<String, dynamic>, bool)?> _arrangePreset(BuildContext context, String name, Map layout) async {
  TabLayout.beginDraft(layout);
  bool? r;
  Map<String, dynamic> done;
  try {
    r = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => TabEditor(preset: name), settings: const RouteSettings(name: 'A tab preset')));
  } finally {
    done = TabLayout.endDraft();
    TabLayout.version.value++;
  }
  return r == null ? null : (done, r);
}

void openTabPresets(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TabPresets(), settings: const RouteSettings(name: 'Tab presets')));

String _pageLabel(BuildContext context, String p) =>
    p == 'main' ? (MediaQuery.sizeOf(context).width >= 840 ? 'Sidebar' : 'Dock') : TabLayout.pageName(p);

/// The name and icon of a main tab you make.
/// [live] hears every change while it's open.
Future<(String, String)?> _askTab(BuildContext context, {String name = '', String icon = 'star', String ok = 'CREATE', void Function(String name, String icon)? live}) {
  final ctl = TextEditingController(text: name);
  var pick = icon;
  return showDialog<(String, String)>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      final n = ctl.text.trim();
      void changed(VoidCallback f) {
        set(f);
        final now = ctl.text.trim();
        if (now.isNotEmpty) live?.call(now, pick);
      }

      return AlertDialog(
        title: Text(name.isEmpty ? 'New main tab' : 'Edit tab'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: ctl, autofocus: true, maxLength: 16, onChanged: (_) => changed(() {}), decoration: const InputDecoration(labelText: 'Name', isDense: true)),
            const SizedBox(height: 6),
            Flexible(
              child: SingleChildScrollView(
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final e in kTabIcons.entries)
                    Material(
                      color: pick == e.key ? VColors.red : VColors.panel2,
                      shape: cutShape(cut: 7, side: BorderSide(color: pick == e.key ? VColors.red : VColors.line)),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(onTap: () => changed(() => pick = e.key), child: SizedBox(width: 42, height: 42, child: Icon(e.value, size: 21, color: pick == e.key ? Colors.white : VColors.muted))),
                    ),
                ]),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: n.isEmpty ? null : () => Navigator.pop(c, (n, pick)), child: Text(ok)),
        ],
      );
    }),
  );
}

/// Pick tabs from every page to put on [page].
Future<void> addTabsTo(BuildContext context, String page) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      constraints: BoxConstraints(maxWidth: 620, maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      builder: (_) => _AddTabs(page: page),
    );

class _AddTabs extends StatefulWidget {
  const _AddTabs({required this.page});
  final String page;
  @override
  State<_AddTabs> createState() => _AddTabsState();
}

class _AddTabsState extends State<_AddTabs> {
  String q = '';
  bool keep = false;

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final here = {for (final x in TabLayout.of(page)) if (x.$2) x.$1};
    final words = q.toLowerCase().split(' ').where((w) => w.isNotEmpty).toList();
    final groups = <(String, List<(String, TabInfo)>)>[];
    for (final p in TabLayout.pages) {
      if (p == page) continue;
      final l = <(String, TabInfo)>[
        for (final t in TabLayout.infos(p))
          if (!t.id.startsWith('custom:') && TabLayout.canMove(p, t.id))
            if (words.every('${t.label} $p'.toLowerCase().contains)) (t.id, t),
      ];
      if (l.isNotEmpty) groups.add((p, l));
    }
    return SafeArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 0),
          child: Row(children: [
            Expanded(child: Text('Add to ${_pageLabel(context, page).toUpperCase()}', style: VText.d(24, weight: FontWeight.w900))),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search every tab', isDense: true)),
        ),
        SwitchListTile(
          value: keep,
          onChanged: (v) => setState(() => keep = v),
          title: const Text('Keep them on their own page too', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            for (final (p, l) in groups) ...[
              Padding(padding: const EdgeInsets.fromLTRB(2, 10, 0, 6), child: Text(p == 'main' ? 'Whole pages' : p, style: VText.d(17, weight: FontWeight.w800, color: VColors.muted))),
              Wrap(spacing: 7, runSpacing: 7, children: [
                for (final (id, t) in l)
                  Builder(builder: (context) {
                    final full = p == 'main' ? 'Main:$id' : '$p:$id';
                    final on = here.contains(full);
                    return PremiumChip(
                      avatar: _iconOf(p, id, t.icon, 17, on ? VColors.white : VColors.muted),
                      showCheckmark: false,
                      label: Text(t.label.split(' · ').first),
                      selected: on,
                      onSelected: (v) {
                        if (!v) {
                          TabLayout.move(page, full, p);
                        } else if (keep) {
                          TabLayout.save(page, [for (final x in TabLayout.of(page)) if (x.$1 != full) x, (full, true)]);
                        } else {
                          // The last tab of a page can't leave it.
                          final left = TabLayout.of(p).where((x) => x.$2 && x.$1 != id).length;
                          if (left == 0) {
                            toast(context, '${_pageLabel(context, p)} needs at least one tab');
                            return;
                          }
                          TabLayout.move(p, id, page);
                        }
                        setState(() {});
                      },
                    );
                  }),
              ]),
            ],
            if (groups.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: EmptyPlate('No tab matches.'))),
          ]),
        ),
      ]),
    );
  }
}

class TabEditor extends StatefulWidget {
  const TabEditor({super.key, this.page = 'main', this.preset = ''});
  final String page;

  /// The preset being arranged; empty for your own tabs.
  final String preset;
  @override
  State<TabEditor> createState() => _TabEditorState();
}

class _TabEditorState extends State<TabEditor> {
  late String page = widget.page;
  final Map _start = TabLayout.draft;
  bool get _preset => widget.preset.isNotEmpty;

  Future<void> _leave() async {
    if (!TabLayout.same(_start, TabLayout.draft) && !await confirm(context, title: 'Leave without saving?', message: 'What you changed in ${widget.preset} is lost.', ok: 'Leave')) return;
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _new() async {
    final r = await _askTab(context);
    if (r == null || !mounted) return;
    final p = TabLayout.addCustom(r.$1, r.$2);
    setState(() => page = p);
    await addTabsTo(context, p);
    if (mounted) setState(() {});
  }

  Future<void> _moveTo(String id) async {
    final home = TabLayout.homeOf(page, id);
    final t = TabLayout.info(page, id);
    final to = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      constraints: BoxConstraints(maxWidth: 520, maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 10), children: [
          ListTile(title: Text('Move ${(t?.label ?? 'tab').toUpperCase()} to', style: VText.d(20, weight: FontWeight.w900))),
          for (final p in TabLayout.allPages)
            if (p != page && p != 'main')
              ListTile(
                leading: mainTabIcon(p.toLowerCase(), TabLayout.custom(p)?.iconData ?? TabLayout.info('main', p.toLowerCase())?.icon ?? Icons.tab, size: 24, color: VColors.text),
                title: Text(TabLayout.pageName(p)),
                subtitle: p == home ? const Text('Its own page') : null,
                onTap: () => Navigator.pop(c, p),
              ),
          if (page != 'main')
            ListTile(leading: const Icon(Icons.add_box_outlined), title: Text('The ${_pageLabel(context, 'main').toLowerCase()}, as a main tab'), onTap: () => Navigator.pop(c, 'new')),
        ]),
      ),
    );
    if (to == null || !mounted) return;
    if (to == 'new') {
      final icon = kTabIcons.entries.where((e) => e.value == t?.icon).firstOrNull?.key ?? 'star';
      final p = TabLayout.addCustom(t?.label ?? 'My tab', icon);
      TabLayout.move(page, id, p);
    } else {
      TabLayout.move(page, id, to);
    }
    if (!mounted) return;
    setState(() {});
    toast(context, '${t?.label ?? 'Tab'} moved to ${to == 'new' ? 'the ${_pageLabel(context, 'main').toLowerCase()}' : TabLayout.pageName(to)}');
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    if (page.startsWith('custom:') && TabLayout.custom(page) == null) page = 'main';
    final list = TabLayout.of(page);
    void save(List<(String, bool)> l) {
      TabLayout.save(page, l);
      setState(() {});
    }

    final mine = TabLayout.custom(page);
    final on = list.where((x) => x.$2).length;
    final small = MediaQuery.sizeOf(context).width < 480;
    return PopScope(
      canPop: !_preset,
      onPopInvokedWithResult: (did, _) {
        if (!did) _leave();
      },
      child: _page(context, wide, small, list, save, mine, on),
    );
  }

  Widget _page(BuildContext context, bool wide, bool small, List<(String, bool)> list, void Function(List<(String, bool)>) save, CustomTab? mine, int on) {
    return Scaffold(
      appBar: AppBar(title: Text(_preset ? widget.preset.toUpperCase() : 'Your tabs'), actions: [
        if (_preset) ...[
          if (small)
            IconButton(tooltip: 'Save and equip', onPressed: () => Navigator.of(context).pop(true), icon: const Icon(Icons.check_circle_outline, color: VColors.gold))
          else
            TextButton.icon(onPressed: () => Navigator.of(context).pop(true), icon: const Icon(Icons.check_circle_outline, size: 18), label: const Text('Save and equip')),
          FilledButton.icon(onPressed: () => Navigator.of(context).pop(false), icon: const Icon(Icons.save_outlined, size: 18), label: const Text('Save')),
        ] else FilledButton.icon(
          onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TabPresets()));
            if (mounted) setState(() {});
          },
          icon: const Icon(Icons.dashboard_customize_outlined, size: 18),
          label: const Text('Presets'),
        ),
        const SizedBox(width: 4),
        if (mine == null)
          small
              ? IconButton(tooltip: 'Reset', onPressed: !TabLayout.changed(page) ? null : _reset, icon: const Icon(Icons.restart_alt))
              : TextButton.icon(onPressed: !TabLayout.changed(page) ? null : _reset, icon: const Icon(Icons.restart_alt, size: 18), label: const Text('Reset')),
        const SizedBox(width: 6),
      ]),
      body: _beside(wide, Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 46,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(avatar: const Icon(Icons.add, size: 16, color: VColors.gold), label: const Text('New tab'), side: const BorderSide(color: VColors.gold), onPressed: _new),
                ),
                for (final p in ['main', for (final c in TabLayout.customs) c.page, ...TabLayout.pages.skip(1)])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: PremiumChip(
                      showCheckmark: false,
                      avatar: p == 'main' ? Icon(wide ? Icons.view_sidebar_outlined : Icons.call_to_action_outlined) : mainTabIcon(p.toLowerCase(), TabLayout.custom(p)?.iconData ?? Icons.tab, size: 18, color: page == p ? VColors.white : p.startsWith('custom:') ? VColors.gold : VColors.muted),
                      label: Text(_pageLabel(context, p)),
                      selected: page == p,
                      onSelected: (_) => setState(() => page = p),
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: _live(wide),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(children: [
                Expanded(child: Muted(page == 'main' ? 'Drag to move. VALOWISH opens on the first one. Tip: hold any tab in the ${wide ? 'sidebar' : 'dock'} to come here.' : 'Drag to move. ${TabLayout.pageName(page)} opens on the first one.', size: 11)),
                if (mine != null) ...[
                  IconButton(
                    tooltip: 'Name and icon',
                    onPressed: () async {
                      void put(String n, String i) {
                        TabLayout.editCustom(page, n, i);
                        if (mounted) setState(() {});
                      }

                      final r = await _askTab(context, name: mine.name, icon: mine.icon, ok: 'Save', live: put);
                      put(r?.$1 ?? mine.name, r?.$2 ?? mine.icon);
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'Delete this tab',
                    onPressed: () async {
                      if (!await confirm(context, title: 'Delete ${mine.name.toUpperCase()}?', message: 'The tabs inside it go back to their own pages.', ok: 'Delete')) return;
                      TabLayout.removeCustom(page);
                      if (mounted) setState(() => page = 'main');
                    },
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ]),
            ),
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                buildDefaultDragHandles: false,
                itemCount: list.length,
                proxyDecorator: (child, _, __) => Material(color: Colors.transparent, child: child),
                onReorder: (a, b) {
                  HapticFeedback.selectionClick();
                  final l = [...list];
                  final x = l.removeAt(a);
                  l.insert(b > a ? b - 1 : b, x);
                  save(l);
                },
                itemBuilder: (context, i) {
                  final (id, shown) = list[i];
                  final t = TabLayout.info(page, id);
                  if (t == null) return SizedBox.shrink(key: ValueKey(id));
                  final home = TabLayout.homeOf(page, id);
                  final foreign = home != page && !id.startsWith('custom:');
                  final moved = shown || foreign ? const <String>[] : TabLayout.elsewhere(page, id);
                  final note = foreign ? 'From ${home == 'main' ? 'the main tabs' : home}' : moved.isNotEmpty ? 'Now in ${moved.join(', ')}' : id.startsWith('custom:') ? 'Your tab' : '';
                  return Padding(
                    key: ValueKey(id),
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: shown ? VColors.panel : VColors.panel2,
                      shape: cutShape(cut: 9, side: BorderSide(color: shown ? VColors.lineHi : VColors.line)),
                      clipBehavior: Clip.antiAlias,
                      child: Row(children: [
                        ReorderableDragStartListener(
                          index: i,
                          child: const MouseRegion(cursor: SystemMouseCursors.grab, child: Padding(padding: EdgeInsets.all(15), child: Icon(Icons.drag_indicator, color: VColors.muted, size: 20))),
                        ),
                        SizedBox(width: 24, child: Center(child: _iconOf(page, id, t.icon, 21, shown ? VColors.red : VColors.dim))),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(t.label.split(' · ').first.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(16, weight: FontWeight.w800, color: shown ? VColors.text : VColors.muted)),
                            if (note.isNotEmpty) Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.gold)),
                          ]),
                        ),
                        if (id.startsWith('custom:'))
                          IconButton(tooltip: 'Its tabs', onPressed: () => setState(() => page = id), icon: const Icon(Icons.edit_outlined, size: 20, color: VColors.muted))
                        else if (TabLayout.canMove(page, id) || foreign)
                          IconButton(
                            tooltip: 'Move to another tab',
                            onPressed: shown && on < 2 && page != 'main' && mine == null ? null : () => _moveTo(id),
                            icon: const Icon(Icons.drive_file_move_outline, size: 20, color: VColors.muted),
                          ),
                        Switch(
                          value: shown,
                          // One tab always stays.
                          onChanged: shown && on < 2 && mine == null ? null : (v) => save([for (final x in list) x.$1 == id ? (id, v) : x]),
                        ),
                        const SizedBox(width: 8),
                      ]),
                    ),
                  );
                },
                footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const SizedBox(height: 4),
                  if (page == 'main')
                    OutlinedButton.icon(onPressed: _new, icon: const Icon(Icons.add), label: const Text('New main tab'))
                  else
                    OutlinedButton.icon(
                      onPressed: () async {
                        await addTabsTo(context, page);
                        if (mounted) setState(() {});
                      },
                      icon: const Icon(Icons.add),
                      label: Text('Add tabs to ${TabLayout.pageName(page).toUpperCase()}'),
                    ),
                  if (page == 'main') ...[
                    const SizedBox(height: 12),
                    ListenableBuilder(
                      listenable: StorePrefs.instance,
                      builder: (context, _) => Panel(
                        child: Column(children: [
                          if (!_preset) const SpecialDockSwitch(),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: TabLayout.flag('tabs.labels'),
                            onChanged: (v) => setState(() => TabLayout.setFlag('tabs.labels', v)),
                            title: const Text('Names under the icons', style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          if (!wide)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: TabLayout.flag('tabs.hide'),
                              onChanged: (v) => setState(() => TabLayout.setFlag('tabs.hide', v)),
                              title: const Text('Hide the dock while scrolling', style: TextStyle(fontWeight: FontWeight.w700)),
                            ),
                          const TabsOffSwitches(),
                        ]),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ]),
        ),
      )),
    );
  }

  Widget _beside(bool wide, Widget child) => !wide
      ? child
      : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListenableBuilder(listenable: Listenable.merge([StorePrefs.instance, TabLayout.version]), builder: (context, _) => DockPreview(ids: [for (final (id, on) in TabLayout.of('main')) if (on) id], open: _dockId, onTap: _tapped, rail: true)),
          Expanded(child: child),
        ]);

  /// 42.0: the row itself, drawn by the same code as the real one. On wide
  /// screens the sidebar stands next to the editor, so only a page's tabs are here.
  Widget _live(bool wide) {
    final main = [for (final (id, on) in TabLayout.of('main')) if (on) id];
    final tabs = page == 'main' ? const <TabInfo>[] : [for (final (id, on) in TabLayout.of(page)) if (on) if (TabLayout.info(page, id) case final t?) t];
    final names = [for (final t in tabs) t.label.split(' · ').first];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (tabs.isNotEmpty)
        wide
            ? PremiumTabs([for (final (i, t) in tabs.indexed) PTab(t.id, names[i], t.icon)], value: tabs.first.id, onChanged: (_) {})
            : TabRowLook([for (final (i, t) in tabs.indexed) TabEntry(t.id, names[i], t.icon)]),
      if (!wide) DockPreview(ids: main, open: _dockId, onTap: _tapped),
    ]);
  }

  /// The main tab the page being arranged belongs to.
  String get _dockId => page.startsWith('custom:') ? page : page.toLowerCase();

  /// A tap on a tab of the dock goes to the tabs inside it.
  void _tapped(String id) {
    final p = id.startsWith('custom:') ? id : TabLayout.pages.where((p) => p.toLowerCase() == id).firstOrNull;
    if (p == null) return toast(context, 'This one has no tabs of its own');
    setState(() => page = p);
  }

  void _reset() {
    TabLayout.reset(page);
    setState(() {});
  }
}

/// 40.0: the slanted dock and sidebar, or the ones from before.
class SpecialDockSwitch extends StatelessWidget {
  const SpecialDockSwitch({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: StorePrefs.instance,
        builder: (context, _) => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: StorePrefs.instance.on('dock.special'),
          onChanged: (v) => StorePrefs.instance.put('dock.special', v),
          title: Text('Slanted ${_pageLabel(context, 'main').toLowerCase()}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('VALOWISH and the tabs next to it stand out in the middle. Off: the look from before.', style: TextStyle(fontSize: 12, color: VColors.muted)),
        ),
      );
}

/// What hidden tabs may still do (Your tabs, and Settings › Performance).
class TabsOffSwitches extends StatefulWidget {
  const TabsOffSwitches({super.key});
  @override
  State<TabsOffSwitches> createState() => _TabsOffSwitchesState();
}

class _TabsOffSwitchesState extends State<TabsOffSwitches> {
  Widget _one(String key, String title, String text) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: TabLayout.flag(key),
        onChanged: (v) => setState(() => TabLayout.setFlag(key, v)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(text, style: const TextStyle(fontSize: 12, color: VColors.muted)),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: StorePrefs.instance,
        builder: (context, _) => Column(children: [
          _one('tabs.off', 'Turn off hidden ${_pageLabel(context, 'main').toLowerCase()} tabs',
              'A hidden main tab stops completely, with every tab inside it. Live: no match detection or Instalocker. Riot: no chat while the app is open. Store: no store loading by itself. VALOWISH: no instant notifications. Minigames: no coins for playing.'),
          _one('tabs.offInner', 'Turn off hidden tabs inside pages',
              'The same for a tab you hide inside a page. Riot friends, Inbox and Requests all hidden: no chat while the app is open. Notifications hidden: they only load when you open them. Daily store hidden: your other accounts\' stores aren\'t checked.'),
        ]),
      );
}

/// A tab's icon the way the app draws it: main tabs have their own drawings.
Widget _iconOf(String page, String id, IconData icon, double size, Color color) =>
    page == 'main' || id.startsWith('Main:') ? mainTabIcon(id, icon, size: size, color: color) : Icon(icon, size: size, color: color);

class _Preview extends StatelessWidget {
  const _Preview({required this.tabs, this.height = 58});
  final List<(String, IconData)> tabs;
  final double height;
  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 12, side: const BorderSide(color: VColors.lineHi))),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(builder: (context, box) {
          final w = (box.maxWidth / (tabs.isEmpty ? 1 : tabs.length)).clamp(34.0, 90.0);
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: box.maxWidth),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final (i, t) in tabs.indexed)
                  SizedBox(
                    width: w,
                    child: Center(
                      child: Container(
                        width: 38,
                        height: height - 20,
                        decoration: ShapeDecoration(color: i == 0 ? VColors.red : Colors.transparent, shape: cutShape(cut: 8)),
                        child: Center(child: mainTabIcon(t.$1, t.$2, size: 20, color: i == 0 ? Colors.white : VColors.muted, active: i == 0)),
                      ),
                    ),
                  ),
              ]),
            ),
          );
        }),
      );
}

/// 34.0: whole tab layouts under a name. VALOWISH's own is always there.
class TabPresets extends StatefulWidget {
  const TabPresets({super.key});
  @override
  State<TabPresets> createState() => _TabPresetsState();
}

class _TabPresetsState extends State<TabPresets> {
  String q = '';

  List<Map<String, dynamic>> _all(AppScope s) => [for (final x in asList(s.data.root['tabPresets'])) if (x is Map) asMap(x)];
  void _write(AppScope s, List<Map<String, dynamic>> l) {
    s.data.root['tabPresets'] = l;
    s.data.save();
    setState(() {});
  }

  /// 40.0: a preset arranged from scratch; your own tabs don't change.
  Future<void> _new(AppScope s) async {
    if (_all(s).length >= 40) return toast(context, 'You can keep 40 presets. Delete one first.');
    final r = await showDialog<(String, String)>(context: context, builder: (_) => const _NewPreset());
    if (r == null || !mounted) return;
    final (name, from) = r;
    if (name.toLowerCase() == 'valowish' || _all(s).any((x) => '${x['name']}'.toLowerCase() == name.toLowerCase())) {
      return toast(context, 'You already have a preset with this name');
    }
    final start = switch (from) { 'mine' => TabLayout.snapshot(), 'empty' => TabLayout.bare, _ => TabLayout.standard };
    final done = await _arrangePreset(context, name, start);
    if (done == null || !mounted) return;
    _write(s, [{'id': DateTime.now().microsecondsSinceEpoch.toRadixString(36), 'name': name, 'layout': done.$1}, ..._all(s)]);
    if (done.$2) TabLayout.equip(done.$1);
    toast(context, done.$2 ? '$name saved and equipped' : '$name saved');
    setState(() {});
  }

  Future<void> _edit(AppScope s, Map<String, dynamic> preset) async {
    final worn = TabLayout.same(TabLayout.snapshot(), asMap(preset['layout']));
    final done = await _arrangePreset(context, '${preset['name']}', asMap(preset['layout']));
    if (done == null || !mounted) return;
    _write(s, [for (final x in _all(s)) x['id'] == preset['id'] ? {...x, 'layout': done.$1} : x]);
    // The preset you are using changes your tabs too.
    if (done.$2 || worn) TabLayout.equip(done.$1);
    toast(context, '${preset['name']} saved');
    setState(() {});
  }

  Future<void> _save(AppScope s) async {
    final l = _all(s);
    if (l.length >= 40) {
      toast(context, 'You can keep 40 presets. Delete one first.');
      return;
    }
    final n = await askText(context, title: 'Name this preset', initial: '');
    final name = (n ?? '').trim();
    if (name.isEmpty || !mounted) return;
    if (name.toLowerCase() == 'valowish') {
      toast(context, 'That name is taken by the default preset');
      return;
    }
    final same = l.indexWhere((x) => '${x['name']}'.toLowerCase() == name.toLowerCase());
    if (same >= 0 && !await confirm(context, title: 'Replace $name?', message: 'You already have a preset with this name.', ok: 'Replace')) return;
    final p = <String, dynamic>{'id': same >= 0 ? l[same]['id'] : DateTime.now().microsecondsSinceEpoch.toRadixString(36), 'name': name.length > 30 ? name.substring(0, 30) : name, 'layout': TabLayout.snapshot()};
    _write(s, same >= 0 ? [for (final (i, x) in l.indexed) i == same ? p : x] : [p, ...l]);
  }

  List<(String, IconData)> _icons(Map layout) {
    final mainInfos = {for (final t in TabLayout.catalog['main']!) t.id: t};
    try {
      final custom = <String, IconData>{
        for (final m in RegExp(r'"id":"([^"]+)","name":"(?:[^"\\]|\\.)*","icon":"([^"]+)"').allMatches('${layout['custom'] ?? ''}')) 'custom:${m.group(1)}': kTabIcons[m.group(2)] ?? Icons.star_outline,
      };
      final infos = [...mainInfos.values, for (final e in custom.entries) TabInfo(e.key, '', e.value)];
      return [
        for (final (id, on) in TabLayout.readMain('${layout['main'] ?? ''}', infos))
          if (on) (id, custom[id] ?? mainInfos[id]?.icon ?? TabLayout.find(id)?.icon ?? Icons.tab),
      ];
    } catch (_) {
      return const [];
    }
  }

  Widget _card(AppScope s, String name, Map layout, {Map<String, dynamic>? preset}) {
    final on = TabLayout.same(TabLayout.snapshot(), layout);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: ShapeDecoration(
          shape: cutShape(cut: 12, side: BorderSide(color: on ? VColors.gold : VColors.lineHi, width: on ? 1.6 : 1)),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [on ? VColors.gold.withValues(alpha: 0.16) : VColors.panel, VColors.panel]),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (preset == null) Padding(padding: const EdgeInsets.only(right: 8), child: Image.asset('assets/branding/valowish-mark-256.png', height: 20)),
            Expanded(child: Text(name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900))),
            if (preset != null)
              PopupMenuButton<String>(
                tooltip: 'More',
                icon: const Icon(Icons.more_vert, color: VColors.muted),
                onSelected: (v) async {
                  if (v == 'edit') return _edit(s, preset);
                  if (v == 'export') return exportPresets(context, [preset]);
                  final l = _all(s);
                  if (v == 'update') _write(s, [for (final x in l) x['id'] == preset['id'] ? {...x, 'layout': TabLayout.snapshot()} : x]);
                  if (v == 'rename') {
                    final n = (await askText(context, title: 'Rename preset', initial: name) ?? '').trim();
                    if (n.isNotEmpty && mounted) _write(s, [for (final x in l) x['id'] == preset['id'] ? {...x, 'name': n.length > 30 ? n.substring(0, 30) : n} : x]);
                  }
                  if (v == 'delete' && mounted && await confirm(context, title: 'Delete $name?', message: 'Your tabs stay as they are now.', ok: 'Delete')) {
                    _write(s, [for (final x in l) if (x['id'] != preset['id']) x]);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit its tabs')),
                  PopupMenuItem(value: 'update', child: Text('Save my current tabs into it')),
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'export', child: Text('Export as a file')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            const SizedBox(width: 4),
            on
                ? Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.check_circle, size: 17, color: VColors.gold), const SizedBox(width: 6), Text('Equipped', style: VText.d(15, weight: FontWeight.w800, color: VColors.gold))]),
                  )
                : FilledButton(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      TabLayout.equip(layout);
                      setState(() {});
                      toast(context, '$name equipped');
                    },
                    child: const Text('Equip'),
                  ),
          ]),
          const SizedBox(height: 10),
          _Preview(tabs: _icons(layout), height: 50),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final ql = q.trim().toLowerCase();
        final l = [for (final x in _all(s)) if ('${x['name']}'.toLowerCase().contains(ql)) x];
        return Scaffold(
          appBar: AppBar(title: const Text('Tab presets'), actions: [
            IconButton(tooltip: 'Import a file', onPressed: () => importAnyFile(context), icon: const Icon(Icons.file_download_outlined)),
            IconButton(tooltip: 'Export them all', onPressed: _all(s).isEmpty ? null : () => exportPresets(context, _all(s)), icon: const Icon(Icons.file_upload_outlined)),
            const SizedBox(width: 6),
          ]),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
                Row(children: [
                  Expanded(child: FilledButton.icon(onPressed: () => _new(s), icon: const Icon(Icons.add, size: 18), label: const Text('New preset'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(onPressed: () => _save(s), icon: const Icon(Icons.save_outlined, size: 18), label: const Text('Save my tabs'))),
                ]),
                const SizedBox(height: 10),
                TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search your presets', isDense: true)),
                const SizedBox(height: 14),
                if (ql.isEmpty || 'valowish default'.contains(ql)) _card(s, 'VALOWISH', TabLayout.standard),
                for (final x in l) _card(s, '${x['name']}', asMap(x['layout']), preset: x),
                if (l.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Center(child: Muted(ql.isEmpty ? 'Make a new preset and arrange it here, or save the tabs you have now, and switch between them. Presets are in your VALOWISH account, on every device.' : 'No preset matches.', size: 12)),
                  ),
              ]),
            ),
          ),
        );
      });
}

/// The name of a new preset, and what it starts from.
class _NewPreset extends StatefulWidget {
  const _NewPreset();
  @override
  State<_NewPreset> createState() => _NewPresetState();
}

class _NewPresetState extends State<_NewPreset> {
  final name = TextEditingController();
  String from = 'standard';

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = name.text.trim();
    return AlertDialog(
      title: const Text('New preset'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: name, autofocus: true, maxLength: 30, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Name', isDense: true)),
            const SizedBox(height: 4),
            for (final (id, t, text) in const [
              ('standard', 'VALOWISH\'s tabs', 'The layout VALOWISH comes with'),
              ('mine', 'My tabs now', 'A copy of what you use'),
              ('empty', 'Almost nothing', 'Only the Store, add what you want'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  color: from == id ? VColors.red.withValues(alpha: 0.18) : VColors.panel2,
                  shape: cutShape(cut: 9, side: BorderSide(color: from == id ? VColors.red : VColors.line)),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    dense: true,
                    onTap: () => setState(() => from = id),
                    title: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(text, style: const TextStyle(fontSize: 12, color: VColors.muted)),
                    trailing: from == id ? const Icon(Icons.check, color: VColors.red) : null,
                  ),
                ),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: n.isEmpty ? null : () => Navigator.pop(context, (n, from)), child: const Text('Arrange it')),
      ],
    );
  }
}
