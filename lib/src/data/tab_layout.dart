// VALOWISH 33.0: your own tabs. The dock and the desktop sidebar, and the tabs
// inside each page, in the order you like and without the ones you don't use.
// Kept on this device, so a phone and a computer can each have their own.
import 'package:flutter/widgets.dart' show BuildContext, IconData, InheritedNotifier, ValueNotifier;

import 'store_prefs.dart';

class TabInfo {
  const TabInfo(this.id, this.label, this.icon, {this.extra = false});
  final String id, label;
  final IconData icon;

  /// Off until you add it.
  final bool extra;
}

/// Pages listen here, so new tabs show at once.
class TabScope extends InheritedNotifier<ValueNotifier<int>> {
  TabScope({super.key, required super.child}) : super(notifier: TabLayout.version);
}

class TabLayout {
  TabLayout._();
  static final ValueNotifier<int> version = ValueNotifier(0);

  /// Pages whose tabs can be arranged ('main' is the dock and the sidebar).
  static const pages = ['main', 'Store', 'Collection', 'Discover', 'Plan', 'Profile', 'Social'];

  /// Every tab each page has, told by the page itself.
  static final Map<String, List<TabInfo>> known = {};
  static String _key(String page) => 'tabs.$page';

  /// A saved layout: ids in order, hidden ones with a '-' in front.
  static List<(String, bool)> read(String saved, List<TabInfo> all) {
    final ids = {for (final t in all) t.id: t};
    final out = <(String, bool)>[];
    for (final x in saved.split(',')) {
      final off = x.startsWith('-'), id = off ? x.substring(1) : x;
      if (ids.containsKey(id) && !out.any((o) => o.$1 == id)) out.add((id, !off));
    }
    // Tabs added by an update go right after the one they normally follow.
    for (var i = 0; i < all.length; i++) {
      if (out.any((o) => o.$1 == all[i].id)) continue;
      final after = i == 0 ? -1 : out.indexWhere((o) => o.$1 == all[i - 1].id);
      out.insert(after + 1, (all[i].id, !all[i].extra));
    }
    return out;
  }

  static List<(String, bool)> of(String page) => read(StorePrefs.instance.get<String>(_key(page)), known[page] ?? const []);
  static void save(String page, List<(String, bool)> l) => _put(page, [for (final x in l) '${x.$2 ? '' : '-'}${x.$1}'].join(','));
  static void reset(String page) => _put(page, '');
  static void _put(String page, String v) {
    StorePrefs.instance.put(_key(page), v);
    version.value++;
  }

  static bool changed(String page) => StorePrefs.instance.get<String>(_key(page)).isNotEmpty;

  /// [tabs] the way you arranged them. Never empty.
  static List<T> arrange<T>(BuildContext context, String page, List<T> tabs, TabInfo Function(T t) info) {
    context.dependOnInheritedWidgetOfExactType<TabScope>();
    final all = [for (final t in tabs) info(t)];
    // A tab that comes and goes (a Riot profile, badges) keeps its place.
    final seen = known[page] ?? const [];
    known[page] = [...all, for (final k in seen) if (!all.any((x) => x.id == k.id)) k];
    if (!changed(page) && !all.any((t) => t.extra)) return tabs;
    final by = {for (var i = 0; i < tabs.length; i++) all[i].id: tabs[i]};
    final out = [for (final (id, on) in read(StorePrefs.instance.get<String>(_key(page)), all)) if (on) by[id] as T];
    return out.isEmpty ? tabs : out;
  }

  /// The tab a page opens on: your first one, or the usual one.
  static String start(String page, String usual) {
    if (!changed(page)) return usual;
    for (final x in StorePrefs.instance.get<String>(_key(page)).split(',')) {
      if (x.isNotEmpty && !x.startsWith('-')) return x;
    }
    return usual;
  }
}
