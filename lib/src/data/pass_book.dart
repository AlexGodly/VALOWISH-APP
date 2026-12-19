// Every battle pass and event pass VALORANT has had (valorant-api contracts),
// with the items each one gives. Used to label battle pass skins ("Battle pass
// skin" instead of an unknown price), for the Battle Pass filter, the Discover
// battle pass pages and Insights.
import 'package:flutter/foundation.dart';

import 'catalog.dart';
import 'game_content.dart';

class PassBook extends ChangeNotifier {
  PassBook._();
  static final PassBook instance = PassBook._();

  /// Battle passes (Season) and event passes (Event), newest last as Riot lists them.
  List<ContractDef> passes = [];
  Catalog? _catalog;
  int _sig = -1;
  Map<String, String> _of = {};
  Map<String, List<String>> _items = {};

  static const _kinds = {
    'EquippableSkinLevel': 'skins',
    'EquippableCharmLevel': 'buddies',
    'PlayerCard': 'playercards',
    'Spray': 'sprays',
    'Title': 'playertitles',
  };

  void set(List<ContractDef> all, Catalog catalog) {
    final next = [for (final c in all) if (c.relationType == 'Season' || c.relationType == 'Event') if (c.levels.isNotEmpty || c.free.isNotEmpty) c];
    if (next.isEmpty || (identical(_catalog, catalog) && next.length == passes.length)) return;
    passes = next;
    _catalog = catalog;
    _sig = -1;
    notifyListeners();
  }

  bool get loaded => passes.isNotEmpty;

  /// A pass's name as players know it ("Episode 9 Act 3 Battle Pass").
  static String label(ContractDef p) {
    final n = p.name.trim();
    if (p.relationType == 'Event') return n.toLowerCase().contains('pass') ? n : '$n Event Pass';
    return n.toLowerCase().contains('pass') ? n : '$n Battle Pass';
  }

  void _build() {
    final c = _catalog;
    if (c == null) return;
    final sig = Object.hashAll([for (final k in _kinds.values) c.kind(k).length]);
    if (sig == _sig) return;
    _sig = sig;
    final of = <String, String>{};
    final items = <String, List<String>>{};
    for (final p in passes) {
      final list = <String>[];
      for (final l in [...p.levels, ...p.free]) {
        final kind = _kinds[l.type];
        if (kind == null || l.uuid.isEmpty) continue;
        final id = c.idForRiot(kind, l.uuid);
        if (id == null || list.contains(id)) continue;
        list.add(id);
        of.putIfAbsent(id, () => label(p));
      }
      items[p.uuid] = list;
    }
    _of = of;
    _items = items;
  }

  /// The pass that gives [itemId], or null.
  String? passOf(String itemId) {
    _build();
    return _of[itemId];
  }

  /// Catalog ids of everything [pass] gives (skins, buddies, cards, sprays, titles).
  List<String> itemsOf(ContractDef pass) {
    _build();
    return _items[pass.uuid] ?? const [];
  }

  /// Every item that comes from a pass.
  Set<String> get allItems {
    _build();
    return _of.keys.toSet();
  }
}
