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

  /// Agent contracts (agent gear) and the agent's name for each.
  List<ContractDef> agentContracts = [];
  Map<String, String> agentNames = {};

  void set(List<ContractDef> all, Catalog catalog, {Map<String, String> agents = const {}}) {
    final next = [for (final c in all) if (c.relationType == 'Season' || c.relationType == 'Event') if (c.levels.isNotEmpty || c.free.isNotEmpty) c];
    if (next.isEmpty || (identical(_catalog, catalog) && next.length == passes.length && agents.length == agentNames.length)) return;
    passes = next;
    agentContracts = [for (final c in all) if (c.relationType == 'Agent') c];
    agentNames = {for (final e in agents.entries) e.key.toLowerCase(): e.value};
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
    final sig = Object.hashAll([for (final k in _kinds.values) c.kind(k).length, agentNames.length, agentContracts.length]);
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
    // Agent gear and mastery skins: from the agent's contract, or a skin with
    // no edition named after the agent ("Hush Ghost").
    final agent = <String, String>{};
    for (final p in agentContracts) {
      final who = agentNames[p.relationUuid.toLowerCase()] ?? p.name.replaceAll(RegExp(r'\s*contract$', caseSensitive: false), '').trim();
      for (final l in [...p.levels, ...p.free]) {
        if (l.type != 'EquippableSkinLevel') continue;
        final id = c.idForRiot('skins', l.uuid);
        if (id != null) agent[id] = who;
      }
    }
    final names = agentNames.values.toList();
    for (final x in c.kind('skins')) {
      if (agent.containsKey(x.id) || x.tier.isNotEmpty || x.edition.isNotEmpty || _of.containsKey(x.id)) continue;
      for (final n in names) {
        if (x.name.toLowerCase().startsWith('${n.toLowerCase()} ')) {
          agent[x.id] = n;
          break;
        }
      }
    }
    _agent = agent;
  }

  Map<String, String> _agent = {};

  /// The agent whose gear or mastery gives this skin ("Clove"), or null.
  String? agentOf(String itemId) {
    _build();
    return _agent[itemId];
  }

  /// The pass that gives [itemId], or null.
  String? passOf(String itemId) {
    _build();
    return _of[itemId];
  }

  /// Catalog ids of everything [pass] gives (skins, buddies, cards, sprays, titles).
  /// 11.2: the battle passes you bought: Season passes where you own at least one
  /// reward from the paid track (the paid track only comes with buying the pass).
  List<ContractDef> boughtPasses(bool Function(String id) owns) {
    final c = _catalog;
    if (c == null) return const [];
    final out = <ContractDef>[];
    for (final p in passes) {
      if (p.relationType != 'Season') continue;
      for (final l in p.levels) {
        if (l.free) continue;
        final kind = _kinds[l.type];
        if (kind == null || l.uuid.isEmpty) continue;
        final id = c.idForRiot(kind, l.uuid);
        if (id != null && owns(id)) {
          out.add(p);
          break;
        }
      }
    }
    return out;
  }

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
