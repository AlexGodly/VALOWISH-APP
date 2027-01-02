// VALOWISH 43.0: one section of the settings as a file, tab presets as a file,
// and working out what a file is for when it comes back.
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'json_util.dart';
import 'store_prefs.dart';
import 'tab_layout.dart';

/// What each section keeps: the starts of its settings' names. [sys]: settings
/// kept outside the shared list, by their exact name.
typedef SectionKeys = ({List<String> own, List<String> sys});
const Map<String, SectionKeys> kSectionKeys = {
  'store': (own: ['reveal.', 'night.', 'own.', 'store.', 'img.', 'wish.', 'rate.', 'card.', 'video.'], sys: ['valowish_store_strategy', 'valowish_store_badges', 'valowish_store_compact']),
  'notifications': (own: ['notice.'], sys: ['notif.update', 'notif.reset', 'notif.wishlist', 'notif.night', 'notif.patch', 'notif.daily', 'notif.premium', 'notif.reminder', 'notif.bundle', 'notif.mailbox', 'notif.news', 'notif.match', 'notif.streak.check', 'notif.streak.mini', 'notif.streak.play']),
  'minigames': (own: ['minigames.reveal', 'market.', 'collection.view', 'collector.view', 'sell.', 'give.', 'gift.', 'get.'], sys: []),
  'instalock': (own: ['insta.'], sys: []),
  'live': (own: ['live.', 'lines.', 'platform.', 'risky.'], sys: []),
  'discord': (own: [], sys: ['discord.on', 'discord.app', 'discord.game', 'discord.rank', 'discord.party', 'discord.button', 'discord.replace']),
  'social': (own: [], sys: ['notif.chat', 'notif.friends', 'notif.friends.when', 'notif.friends.who']),
  'look': (own: ['look.', 'dock.'], sys: []),
  'icon': (own: ['icon.'], sys: []),
  'tabs': (own: ['tabs.'], sys: []),
  'sounds': (own: ['sound.', 'reveal.sound', 'reveal.tierSound'], sys: []),
  'performance': (own: ['perf.'], sys: []),
  'window': (own: ['window.'], sys: []),
  'interface': (own: ['ui.', 'launch.', 'wallet.'], sys: []),
};

/// One-time notes and things that belong to this device only.
const _skip = {'tabs.v36', 'sound.splashOff2841', 'live.peakRank401', 'live.board', 'rank.cache', 'minigames.on34'};

Iterable<String> _ownOf(SectionKeys k) => StorePrefs.defaults.keys.where((x) => !_skip.contains(x) && k.own.any(x.startsWith));

/// The file of a section, as text.
Future<String> sectionFile(String id, String title) async {
  final k = kSectionKeys[id]!, p = await SharedPreferences.getInstance(), s = StorePrefs.instance;
  return const JsonEncoder.withIndent('  ').convert({
    'app': 'VALOWISH',
    'kind': 'settings',
    'section': id,
    'title': title,
    'settings': {for (final x in _ownOf(k)) x: s.get<Object>(x)},
    if (k.sys.isNotEmpty) 'system': {for (final x in k.sys) if (p.get(x) != null) x: p.get(x)},
  });
}

/// The file of one tab preset, or of several.
String presetsFile(List<Map> presets) => const JsonEncoder.withIndent('  ').convert({
      'app': 'VALOWISH',
      'kind': 'tab-presets',
      'presets': [for (final x in presets) {'name': '${x['name']}', 'layout': TabLayout.upgrade(asMap(x['layout']))}],
    });

/// What a file is: 'settings' (with [section]), 'tab-presets', 'backup' or ''.
class FoundFile {
  const FoundFile(this.kind, this.body, {this.section = '', this.title = ''});
  final String kind, section, title;
  final Map body;
  bool get ok => kind.isNotEmpty;
  int get count => kind == 'settings' ? asMap(body['settings']).length + asMap(body['system']).length : kind == 'tab-presets' ? asList(body['presets']).length : 0;
}

FoundFile readFile(String text) {
  try {
    final j = jsonDecode(text.trim());
    if (j is! Map || j['app'] != 'VALOWISH') return const FoundFile('', {});
    final kind = '${j['kind']}', id = '${j['section'] ?? ''}';
    if (kind == 'settings' && kSectionKeys.containsKey(id)) return FoundFile(kind, j, section: id, title: '${j['title'] ?? id}');
    if (kind == 'tab-presets' && asList(j['presets']).any((x) => x is Map && x['layout'] is Map)) return FoundFile(kind, j);
    if (kind == 'backup' && j['data'] is Map) return FoundFile(kind, j);
  } catch (_) {}
  return const FoundFile('', {});
}

/// Puts a section's settings on this device. Only names that section knows,
/// with the kind of value they have. Answers how many were set.
Future<int> applySection(FoundFile f) async {
  final k = kSectionKeys[f.section];
  if (k == null) return 0;
  final own = _ownOf(k).toSet(), s = StorePrefs.instance, p = await SharedPreferences.getInstance();
  var n = 0;
  for (final e in asMap(f.body['settings']).entries) {
    final was = StorePrefs.defaults[e.key], v = e.value;
    if (!own.contains(e.key) || v == null || was == null) continue;
    final fits = was is bool && v is bool || was is String && v is String || was is num && v is num;
    if (!fits) continue;
    await s.put(e.key, v as Object);
    n++;
  }
  for (final e in asMap(f.body['system']).entries) {
    if (!k.sys.contains(e.key)) continue;
    final v = e.value;
    if (v is bool) {
      await p.setBool(e.key, v);
    } else if (v is String) {
      await p.setString(e.key, v);
    } else if (v is int) {
      await p.setInt(e.key, v);
    } else if (v is List) {
      await p.setStringList(e.key, [for (final x in v) '$x']);
    } else {
      continue;
    }
    n++;
  }
  if (f.section == 'tabs') TabLayout.version.value++;
  return n;
}

/// The presets of a file that fit next to [have]: a name that is taken gets a
/// number. At most [room] of them.
List<Map<String, dynamic>> presetsFrom(FoundFile f, List<Map> have, {int room = 40}) {
  final names = {'valowish', for (final x in have) '${x['name']}'.toLowerCase()}, out = <Map<String, dynamic>>[];
  for (final x in asList(f.body['presets'])) {
    if (x is! Map || x['layout'] is! Map || out.length >= room) continue;
    var base = '${x['name'] ?? ''}'.trim();
    if (base.isEmpty) base = 'Preset';
    if (base.length > 26) base = base.substring(0, 26);
    var name = base;
    for (var i = 2; names.contains(name.toLowerCase()); i++) {
      name = '$base $i';
    }
    names.add(name.toLowerCase());
    out.add({'id': '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${out.length}', 'name': name, 'layout': {...TabLayout.standard, ...TabLayout.upgrade(x['layout'] as Map)}});
  }
  return out;
}
