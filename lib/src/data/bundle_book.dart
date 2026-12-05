// Real bundle contents: every featured bundle Riot shows a signed-in account is
// kept here (items, each item's price, the bundle price), so the bundle page
// knows its exact contents even after it leaves the store.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../riot/riot_client.dart';

class BundleBook extends ChangeNotifier {
  BundleBook._();
  static final BundleBook instance = BundleBook._();

  /// bundle uuid → the bundle as Riot sold it (last time seen).
  Map<String, FeaturedBundle> known = {};
  bool _loaded = false;

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/bundles_v1.json');

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map;
        known = {for (final e in j.entries) '${e.key}': FeaturedBundle.fromJson(e.value as Map)};
      }
    } catch (e) {
      debugPrint('Bundle cache unreadable: $e');
    }
    notifyListeners();
  }

  FeaturedBundle? of(String bundleId) => known[bundleId.replaceFirst('bundles:', '').toLowerCase()];

  Future<void> remember(Iterable<FeaturedBundle> bundles) async {
    await load();
    var changed = false;
    for (final b in bundles) {
      if (b.id.isEmpty || b.items.isEmpty) continue;
      known[b.id] = b;
      changed = true;
    }
    if (!changed) return;
    notifyListeners();
    try {
      await (await _file()).writeAsString(jsonEncode({for (final e in known.entries) e.key: e.value.toJson()}));
    } catch (_) {}
  }
}
