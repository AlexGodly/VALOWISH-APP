// VALOWISH 33.0: arrange your tabs: drag to move them, switch off the ones you
// don't use, for the dock (or sidebar) and for the tabs inside each page.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/store_prefs.dart';
import '../data/tab_layout.dart';
import 'theme.dart';
import 'widgets.dart';

void openTabEditor(BuildContext context, [String page = 'main']) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => TabEditor(page: page), settings: const RouteSettings(name: 'Your tabs')));

class TabEditor extends StatefulWidget {
  const TabEditor({super.key, this.page = 'main'});
  final String page;
  @override
  State<TabEditor> createState() => _TabEditorState();
}

class _TabEditorState extends State<TabEditor> {
  late String page = widget.page;
  late List<(String, bool)> list = TabLayout.of(page);

  void _save(List<(String, bool)> l) {
    setState(() => list = l);
    TabLayout.save(page, l);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final info = {for (final t in TabLayout.known[page] ?? const <TabInfo>[]) t.id: t};
    final on = list.where((x) => x.$2).length;
    return Scaffold(
      appBar: AppBar(title: const Text('YOUR TABS'), actions: [
        TextButton.icon(
          onPressed: !TabLayout.changed(page)
              ? null
              : () {
                  TabLayout.reset(page);
                  setState(() => list = TabLayout.of(page));
                },
          icon: const Icon(Icons.restart_alt, size: 18),
          label: const Text('RESET'),
        ),
        const SizedBox(width: 6),
      ]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 46,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), children: [
                for (final p in TabLayout.pages)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      showCheckmark: false,
                      label: Text(p == 'main' ? (wide ? 'SIDEBAR' : 'DOCK') : p.toUpperCase()),
                      selected: page == p,
                      onSelected: (_) => setState(() {
                        page = p;
                        list = TabLayout.of(p);
                      }),
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Container(
                height: 58,
                decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 12, side: const BorderSide(color: VColors.lineHi))),
                child: LayoutBuilder(builder: (context, box) {
                  final shown = [for (final x in list) if (x.$2 && info[x.$1] != null) info[x.$1]!];
                  final w = (box.maxWidth / (shown.isEmpty ? 1 : shown.length)).clamp(34.0, 90.0);
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: box.maxWidth),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        for (final (i, t) in shown.indexed)
                          SizedBox(
                            width: w,
                            child: Center(
                              child: Container(
                                width: 40,
                                height: 38,
                                decoration: ShapeDecoration(color: i == 0 ? VColors.red : Colors.transparent, shape: cutShape(cut: 8)),
                                child: Icon(t.icon, size: 20, color: i == 0 ? Colors.white : VColors.muted),
                              ),
                            ),
                          ),
                      ]),
                    ),
                  );
                }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Muted(page == 'main' ? 'Drag to move. VALOWISH opens on the first one. Tip: hold any tab in the ${wide ? 'sidebar' : 'dock'} to come here.' : 'Drag to move. $page opens on the first one.', size: 11),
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
                  _save(l);
                },
                itemBuilder: (context, i) {
                  final (id, shown) = list[i];
                  final t = info[id];
                  if (t == null) return SizedBox.shrink(key: ValueKey(id));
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
                        Icon(t.icon, size: 20, color: shown ? VColors.red : VColors.dim),
                        const SizedBox(width: 12),
                        Expanded(child: Text(t.label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(16, weight: FontWeight.w800, color: shown ? VColors.text : VColors.muted))),
                        Switch(
                          value: shown,
                          // One tab always stays.
                          onChanged: shown && on < 2 ? null : (v) => _save([for (final x in list) x.$1 == id ? (id, v) : x]),
                        ),
                        const SizedBox(width: 8),
                      ]),
                    ),
                  );
                },
                footer: page != 'main'
                    ? null
                    : ListenableBuilder(
                        listenable: StorePrefs.instance,
                        builder: (context, _) => Panel(
                          child: Column(children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: StorePrefs.instance.on('tabs.labels'),
                              onChanged: (v) => StorePrefs.instance.put('tabs.labels', v),
                              title: const Text('Names under the icons', style: TextStyle(fontWeight: FontWeight.w700)),
                            ),
                            if (!wide)
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                value: StorePrefs.instance.on('tabs.hide'),
                                onChanged: (v) => StorePrefs.instance.put('tabs.hide', v),
                                title: const Text('Hide the dock while scrolling', style: TextStyle(fontWeight: FontWeight.w700)),
                              ),
                          ]),
                        ),
                      ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
