// VALOWISH Store Decision Engine — Dart port of the website's assets/engine.js.
//
// Pure functions only: no Flutter, no storage. Presets are kept as JSON-shaped
// maps so they sync with the website byte for byte. Keep this file in step with
// engine.js: test/engine_test.dart runs the same scenarios as the website.
import 'dart:math' as math;

extension FirstOrNone<T> on Iterable<T> {
  T? get firstOrNone {
    final it = iterator;
    return it.moveNext() ? it.current : null;
  }
}

class Verdict {
  final String key, label;
  final int color, level;
  const Verdict(this.key, this.label, this.color, this.level);
}

const Map<String, Verdict> kVerdicts = {
  'buy': Verdict('buy', 'BUY NOW', 0xFF3FA34D, 0),
  'high': Verdict('high', 'HIGH PRIORITY', 0xFF7EC84A, 1),
  'consider': Verdict('consider', 'CONSIDER', 0xFF7EC8E3, 2),
  'save': Verdict('save', 'SAVE VP', 0xFFE6A817, 3),
  'skip': Verdict('skip', 'SKIP', 0xFF8899A6, 4),
  'owned': Verdict('owned', 'ALREADY OWNED', 0xFF508A87, 5),
  'notwish': Verdict('notwish', 'NOT ON WISHLIST', 0xFF5D6873, 6),
};
const Set<String> _positive = {'buy', 'high', 'consider'};
const List<String> _step = ['buy', 'high', 'consider'];

class FieldDef {
  final String label, type; // type: num | text | bool
  const FieldDef(this.label, this.type);
}

const Map<String, FieldDef> kFields = {
  'rank': FieldDef('Wishlist rank (overall)', 'num'),
  'weaponRank': FieldDef('Rank within its weapon', 'num'),
  'weapon': FieldDef('Weapon', 'text'),
  'weaponType': FieldDef('Weapon category', 'text'),
  'weaponPriority': FieldDef('Weapon priority level (1 = top group)', 'num'),
  'price': FieldDef('Skin price (VP)', 'num'),
  'vp': FieldDef('Current VP', 'num'),
  'owned': FieldDef('Owned', 'bool'),
  'wishlisted': FieldDef('On wishlist / priority', 'bool'),
  'phase': FieldDef('Active phase name', 'text'),
  'inPhase': FieldDef('Part of active phase', 'bool'),
  'skinPriority': FieldDef('Skin priority level (must/high/medium/low)', 'text'),
  'edition': FieldDef('Edition', 'text'),
};
const Map<String, List<List<String>>> kOps = {
  'num': [['lt', '<'], ['lte', '≤'], ['eq', '='], ['neq', '≠'], ['gte', '≥'], ['gt', '>']],
  'text': [['is', 'is'], ['isnot', 'is not'], ['in', 'is one of (comma list)'], ['contains', 'contains']],
  'bool': [['true', 'is yes'], ['false', 'is no']],
};
const List<List<String>> kActions = [
  ['buy', 'Recommend BUY NOW'], ['high', 'Recommend HIGH PRIORITY'], ['consider', 'Recommend CONSIDER'],
  ['save', 'Recommend SAVE VP'], ['skip', 'Recommend SKIP'], ['exclude', 'Exclude from recommendations'],
  ['boost', 'Raise priority by N ranks'], ['lower', 'Lower priority by N ranks'],
];

final math.Random _rng = math.Random();
String uid() {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final a = List.generate(8, (_) => chars[_rng.nextInt(chars.length)]).join();
  final t = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
  return a + t.substring(math.max(0, t.length - 4));
}

/// Same output as JavaScript's `toLocaleString('en-US')` for the numbers used here.
String fmt(num v) {
  if (v.isNaN) return 'NaN';
  if (v.isInfinite) return v > 0 ? '∞' : '-∞';
  final neg = v < 0;
  final a = v.abs();
  String intPart, frac = '';
  if (a == a.roundToDouble()) {
    intPart = a.round().toString();
  } else {
    final s = a.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
    final parts = s.split('.');
    intPart = parts[0];
    frac = parts.length > 1 && parts[1].isNotEmpty ? '.${parts[1]}' : '';
  }
  final b = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) b.write(',');
    b.write(intPart[i]);
  }
  return '${neg ? '-' : ''}$b$frac';
}

// ---- JS-like coercion helpers ----
num? _toNum(dynamic v) {
  if (v is num) return v;
  if (v is bool) return v ? 1 : 0;
  if (v == null) return null; // a missing value falls back to the default, like JavaScript's undefined
  if (v is String) {
    final t = v.trim();
    if (t.isEmpty) return 0;
    return num.tryParse(t);
  }
  return null;
}

num _num(dynamic v, [num d = 0]) {
  final n = _toNum(v);
  return (n == null || n.isNaN || n.isInfinite) ? d : n;
}

/// Whole numbers become ints so JSON matches JavaScript (3, not 3.0).
num tidy(num n) => (n is double && n.isFinite && n == n.roundToDouble()) ? n.toInt() : n;
int _round(num n) => (n + 0.5).floor(); // Math.round
bool _bool(dynamic v) => v == true || v == 'true';
String _str(dynamic v, [String d = '']) => v is String ? v : d;
List<String> _list(dynamic v) => v is List ? v.whereType<String>().toList() : <String>[];
Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
String _slice(String s, int n) => s.length > n ? s.substring(0, n) : s;
/// JSON-shaped copy with `Map<String, dynamic>` everywhere (editable, null-safe).
Map<String, dynamic> _json(Map v) => deepCopy(v) as Map<String, dynamic>;
dynamic deepCopy(dynamic v) {
  if (v is Map) return <String, dynamic>{for (final e in v.entries) e.key.toString(): deepCopy(e.value)};
  if (v is List) return v.map<dynamic>(deepCopy).toList();
  return v;
}

Map<String, dynamic> wishlistFirst() => _json({
      'id': uid(), 'name': 'Wishlist First', 'template': 'wishlist-first',
      'wishlistOnly': true, 'skipOwned': true, 'useTierLevels': true,
      'weapons': {'enabled': true, 'mode': 'relative', 'step': 3, 'groups': [
        {'id': uid(), 'name': 'Core', 'weapons': ['Vandal', 'Sheriff']}
      ]},
      'thresholds': {'scope': 'weapon', 'buy': 3, 'high': 6, 'consider': 0},
      'budget': {'reserve': 0, 'maxPerPurchase': 0, 'maxPerPeriod': 0, 'periodDays': 30,
        'saveForHigher': true, 'allowLowerPriority': true, 'allowDelay': false},
      'phases': {'enabled': true, 'autoAdvance': true, 'activeId': '', 'list': [
        {'id': uid(), 'name': 'Phase 1 · Vandal & Sheriff', 'enabled': true, 'weapons': ['Vandal', 'Sheriff'],
          'skins': <String>[], 'condition': 'all', 'count': 1, 'outside': 'skip'},
        {'id': uid(), 'name': 'Phase 2 · Every weapon', 'enabled': true, 'weapons': <String>[],
          'skins': <String>[], 'condition': 'manual', 'count': 1, 'outside': 'allow'},
      ]},
      'rules': <Map<String, dynamic>>[], 'conflict': 'first',
    });

Map<String, dynamic> blankPreset([String? name]) {
  final p = wishlistFirst();
  return _json({
    ...p, 'id': uid(), 'name': name ?? 'Custom Strategy', 'template': 'blank',
    'weapons': {'enabled': false, 'mode': 'relative', 'step': 3, 'groups': <Map<String, dynamic>>[]},
    'phases': {'enabled': false, 'autoAdvance': true, 'activeId': '', 'list': <Map<String, dynamic>>[]},
    'rules': <Map<String, dynamic>>[],
  });
}

/// The default purchase rules since 3.7.0: "VALOWISH". Fixed id so the app and
/// the website make identical data.
Map<String, dynamic> valowishPreset() => _json({
      'id': 'valowish', 'name': 'VALOWISH', 'template': 'valowish',
      // What counts: all on.
      'wishlistOnly': true, 'skipOwned': true, 'useTierLevels': true,
      // Weapons: off.
      'weapons': {'enabled': false, 'mode': 'relative', 'step': 3, 'groups': <Map<String, dynamic>>[]},
      // Limits: across the whole list, buy now top 3, high top 6, consider top 6.
      'thresholds': {'scope': 'overall', 'buy': 3, 'high': 6, 'consider': 6},
      // VP and budget: your VP balance, no reserve, no caps, 30-day period;
      // save VP for higher skins on, delaying a higher priority off, affordable lower-priority skins on.
      'budget': {'reserve': 0, 'maxPerPurchase': 0, 'maxPerPeriod': 0, 'periodDays': 30,
        'saveForHigher': true, 'allowLowerPriority': true, 'allowDelay': false},
      // Phases: off.
      'phases': {'enabled': false, 'autoAdvance': true, 'activeId': '', 'list': <Map<String, dynamic>>[]},
      // Custom rules: the highest rule in the list wins.
      'rules': <Map<String, dynamic>>[], 'conflict': 'first',
    });

/// Once per profile: VALOWISH becomes the active purchase rules (added if
/// missing). A flag in the synced preferences makes it happen only once, so a
/// player who switches back keeps their choice.
Map<String, dynamic> applyValowishDefault(Map<String, dynamic> strategy, Map<String, dynamic> prefs) {
  if (prefs['valowishRules'] == true) return strategy;
  final presets = [for (final p in (strategy['presets'] as List? ?? const [])) if (p is Map && p['id'] != 'valowish') p];
  prefs['valowishRules'] = true;
  return {'activeId': 'valowish', 'presets': [valowishPreset(), ...presets]};
}

/// The website's default strategy, with fixed ids so both apps produce identical data.
Map<String, dynamic> defaultStrategy() {
  final p = wishlistFirst();
  p['id'] = 'wishlist-first';
  (p['weapons']['groups'] as List)[0]['id'] = 'core';
  (p['phases']['list'] as List)[0]['id'] = 'phase-1';
  (p['phases']['list'] as List)[1]['id'] = 'phase-2';
  return {'activeId': p['id'], 'presets': [p]};
}

/// Port of the website's cleanStrategy (also migrates v31 storeDecisionRules).
Map<String, dynamic> cleanStrategy(dynamic s, dynamic legacy) {
  if (s is! Map || s['presets'] is! List || (s['presets'] as List).isEmpty) {
    final d = defaultStrategy();
    if (legacy is Map) {
      final p = (d['presets'] as List)[0] as Map<String, dynamic>;
      p['skipOwned'] = legacy['skipOwned'] != false;
      p['budget']['reserve'] = tidy(math.max(0, _num(legacy['vpThreshold'])));
    }
    return d;
  }
  final presets = (s['presets'] as List).map(cleanPreset).toList();
  final ids = <String>{};
  for (final p in presets) {
    if (ids.contains(p['id'])) p['id'] = uid();
    ids.add(p['id'] as String);
  }
  final active = presets.any((p) => p['id'] == s['activeId']) ? s['activeId'] : presets[0]['id'];
  return {'activeId': active, 'presets': presets};
}

/// Repair anything malformed so a bad import can never break the engine.
Map<String, dynamic> cleanPreset(dynamic raw) {
  final d = wishlistFirst();
  final p = raw is Map ? raw : const {};
  final w = _map(p['weapons']), t = _map(p['thresholds']), b = _map(p['budget']), ph = _map(p['phases']);
  bool dflt(dynamic v, bool fallback) => v != null ? _bool(v) : fallback;
  final name = _slice(_str(p['name'], 'Strategy'), 60);
  return _json({
    'id': _str(p['id']).isNotEmpty ? _str(p['id']) : uid(),
    'name': name.isNotEmpty ? name : 'Strategy',
    'template': _str(p['template'], 'blank'),
    'wishlistOnly': dflt(p['wishlistOnly'], true),
    'skipOwned': dflt(p['skipOwned'], true),
    'useTierLevels': dflt(p['useTierLevels'], true),
    'weapons': {
      'enabled': _bool(w['enabled']),
      'mode': w['mode'] == 'absolute' ? 'absolute' : 'relative',
      'step': tidy(math.max(0, math.min(50, _num(w['step'], 3)))),
      'groups': (w['groups'] is List ? w['groups'] as List : const []).whereType<Map>().map((g) => {
            'id': _str(g['id']).isNotEmpty ? _str(g['id']) : uid(),
            'name': _slice(_str(g['name'], 'Group'), 40),
            'weapons': _list(g['weapons']),
          }).toList(),
    },
    'thresholds': {
      'scope': t['scope'] == 'overall' ? 'overall' : 'weapon',
      'buy': math.max(0, _round(_num(t['buy'], d['thresholds']['buy'] as num))),
      'high': math.max(0, _round(_num(t['high'], d['thresholds']['high'] as num))),
      'consider': math.max(0, _round(_num(t['consider'], 0))),
    },
    'budget': {
      'reserve': tidy(math.max(0, _num(b['reserve']))),
      'maxPerPurchase': tidy(math.max(0, _num(b['maxPerPurchase']))),
      'maxPerPeriod': tidy(math.max(0, _num(b['maxPerPeriod']))),
      'periodDays': math.max(1, math.min(365, _round(_num(b['periodDays'], 30)))),
      'saveForHigher': dflt(b['saveForHigher'], true),
      'allowLowerPriority': dflt(b['allowLowerPriority'], true),
      'allowDelay': _bool(b['allowDelay']),
    },
    'phases': {
      'enabled': _bool(ph['enabled']),
      'autoAdvance': dflt(ph['autoAdvance'], true),
      'activeId': _str(ph['activeId']),
      'list': (ph['list'] is List ? ph['list'] as List : const []).whereType<Map>().map((x) => {
            'id': _str(x['id']).isNotEmpty ? _str(x['id']) : uid(),
            'name': _slice(_str(x['name'], 'Phase'), 60),
            'enabled': dflt(x['enabled'], true),
            'weapons': _list(x['weapons']),
            'skins': _list(x['skins']),
            'condition': const ['all', 'count', 'manual'].contains(x['condition']) ? x['condition'] : 'all',
            'count': math.max(1, _round(_num(x['count'], 1))),
            'outside': const ['skip', 'consider', 'allow'].contains(x['outside']) ? x['outside'] : 'skip',
          }).toList(),
    },
    'rules': (p['rules'] is List ? p['rules'] as List : const []).whereType<Map>().map((r) {
      final a = r['action'] is Map ? r['action'] as Map : const {};
      return {
        'id': _str(r['id']).isNotEmpty ? _str(r['id']) : uid(),
        'name': _slice(_str(r['name'], 'Rule'), 60),
        'enabled': dflt(r['enabled'], true),
        'match': r['match'] == 'any' ? 'any' : 'all',
        'conditions': (r['conditions'] is List ? r['conditions'] as List : const []).whereType<Map>().map((c) => {
              'field': kFields.containsKey(c['field']) ? c['field'] : 'rank',
              'op': _str(c['op'], 'lte'),
              'value': c['value'] == null ? '' : _slice(_jsString(c['value']), 120),
            }).toList(),
        'action': {
          'type': kActions.any((x) => x[0] == a['type']) ? a['type'] : 'consider',
          'amount': math.max(0, math.min(500, _round(_num(a['amount'], 1)))),
        },
      };
    }).toList(),
    'conflict': p['conflict'] == 'strictest' ? 'strictest' : 'first',
  });
}

String _jsString(dynamic v) {
  if (v is num) return fmtPlain(v);
  return v.toString();
}

/// String(n) in JavaScript for plain numbers.
String fmtPlain(num v) => (v is double && v == v.roundToDouble() && v.isFinite) ? v.toInt().toString() : v.toString();

// ---- Validation ----
List<String> validate(Map<String, dynamic> p, num vp) {
  final out = <String>[];
  final t = p['thresholds'] as Map;
  final buy = t['buy'] as num, high = t['high'] as num, consider = t['consider'] as num;
  if (buy != 0 && high != 0 && high < buy) out.add('HIGH PRIORITY rank limit is lower than BUY NOW, so nothing can be HIGH PRIORITY.');
  if (consider != 0 && high != 0 && consider < high) out.add('CONSIDER rank limit is lower than HIGH PRIORITY, so CONSIDER is never used.');
  if (buy == 0 && high == 0 && consider == 0) out.add('All rank limits are 0 (no limit): every wanted skin qualifies as BUY NOW.');
  final b = p['budget'] as Map;
  if (vp > 0 && (b['reserve'] as num) >= vp) out.add('Your VP reserve (${fmt(b['reserve'] as num)} VP) is at or above your balance (${fmt(vp)} VP), so nothing is affordable.');
  if ((b['maxPerPeriod'] as num) != 0 && (b['maxPerPurchase'] as num) != 0 && (b['maxPerPurchase'] as num) > (b['maxPerPeriod'] as num)) {
    out.add('Per-purchase limit is higher than the period limit.');
  }
  final seen = <String, String>{};
  for (final g in (p['weapons']['groups'] as List)) {
    for (final w in (g['weapons'] as List).cast<String>()) {
      if (seen.containsKey(w)) {
        out.add('$w is in two weapon groups (“${seen[w]}” and “${g['name']}”); the first one counts.');
      } else {
        seen[w] = g['name'] as String;
      }
    }
  }
  final ph = p['phases'] as Map;
  if (ph['enabled'] == true && !(ph['list'] as List).any((x) => x['enabled'] == true)) out.add('Phases are on but no phase is enabled.');
  final rules = p['rules'] as List;
  for (var i = 0; i < rules.length; i++) {
    final e = ruleProblem(rules[i] as Map);
    if (e.isNotEmpty) out.add('Rule ${i + 1} “${rules[i]['name']}”: $e It is ignored.');
  }
  return out;
}

String ruleProblem(Map r) {
  if (r['enabled'] != true) return '';
  final conds = r['conditions'] as List;
  if (conds.isEmpty) return 'it has no conditions.';
  for (final c in conds) {
    final f = kFields[c['field']];
    if (f == null) return 'unknown field.';
    if (!kOps[f.type]!.any((o) => o[0] == c['op'])) return '“${c['op']}” doesn\'t apply to ${f.label}.';
    final v = c['value'].toString();
    if (f.type == 'num' && (v == '' || _toNum(v) == null || !_toNum(v)!.isFinite)) return '${f.label} needs a number.';
    if (f.type == 'text' && v.trim().isEmpty) return '${f.label} needs a value.';
  }
  final type = r['action']['type'];
  if ((type == 'boost' || type == 'lower') && (r['action']['amount'] as num) == 0) return 'it moves rank by 0.';
  return '';
}

bool _testCond(Map c, Map<String, dynamic> facts) {
  final f = kFields[c['field']]!;
  final v = facts[c['field']];
  final op = c['op'];
  if (f.type == 'bool') return op == 'true' ? _truthy(v) : !_truthy(v);
  if (f.type == 'num') {
    final double a = (v is num) ? v.toDouble() : double.nan;
    final double b = (_toNum(c['value']) ?? double.nan).toDouble();
    if (!a.isFinite) return op == 'neq' || ((op == 'gt' || op == 'gte') && a == double.infinity);
    switch (op) {
      case 'lt': return a < b;
      case 'lte': return a <= b;
      case 'eq': return a == b;
      case 'neq': return a != b;
      case 'gte': return a >= b;
      case 'gt': return a > b;
    }
    return false;
  }
  final a = (v ?? '').toString().toLowerCase();
  final b = c['value'].toString().toLowerCase().trim();
  switch (op) {
    case 'is': return a == b;
    case 'isnot': return a != b;
    case 'contains': return b.isNotEmpty && a.contains(b);
    case 'in': return b.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).contains(a);
  }
  return false;
}

bool _truthy(dynamic v) => v == true || (v is num && v != 0 && !v.isNaN) || (v is String && v.isNotEmpty);

bool _ruleMatches(Map r, Map<String, dynamic> facts) {
  final res = (r['conditions'] as List).map((c) => _testCond(c as Map, facts));
  return r['match'] == 'any' ? res.any((x) => x) : res.every((x) => x);
}

int _groupLevel(Map p, String? weapon) {
  if (p['weapons']['enabled'] != true) return 99;
  final groups = p['weapons']['groups'] as List;
  final w = (weapon ?? '').toLowerCase();
  final i = groups.indexWhere((g) => (g['weapons'] as List).any((x) => x.toString().toLowerCase() == w));
  return i < 0 ? 99 : i + 1;
}

// ---- Context ----
class EngineItem {
  final String id, name, weapon, edition, collection;
  final bool priceKnown, known;
  final num price;
  const EngineItem({required this.id, required this.name, this.weapon = '', this.edition = '', this.collection = '',
      this.priceKnown = false, this.price = 0, this.known = true});
}

class EngineContext {
  final List<String> store, ownedSkins, wanted;
  final Set<String> owned, wantedSet;
  final num vp;
  final List<Map<String, dynamic>> purchases;
  final Map<String, String> tiers;
  final int now;
  final EngineItem Function(String id) item;
  final String Function(String weapon) weaponType;
  final List<String> Function(String weapon) weaponOrder;
  EngineContext({required this.store, required this.owned, required this.ownedSkins, required this.wanted,
      Set<String>? wantedSet, required this.vp, this.purchases = const [], this.tiers = const {}, int? now,
      required this.item, String Function(String)? weaponType, required this.weaponOrder})
      : wantedSet = wantedSet ?? wanted.toSet(),
        now = now ?? DateTime.now().millisecondsSinceEpoch,
        weaponType = weaponType ?? ((w) => w);
  EngineContext copyWith({List<String>? store, Set<String>? owned, List<String>? ownedSkins, List<String>? wanted,
          num? vp, List<Map<String, dynamic>>? purchases}) =>
      EngineContext(store: store ?? this.store, owned: owned ?? this.owned, ownedSkins: ownedSkins ?? this.ownedSkins,
          wanted: wanted ?? this.wanted, vp: vp ?? this.vp, purchases: purchases ?? this.purchases, tiers: tiers,
          now: now, item: item, weaponType: weaponType, weaponOrder: weaponOrder);
}

class PhaseState {
  final Map<String, dynamic> phase;
  final List<String> remaining;
  final int ownedIn;
  final bool complete, scoped;
  final bool Function(String id) inScope;
  PhaseState(this.phase, this.remaining, this.ownedIn, this.complete, this.scoped, this.inScope);
  String get id => phase['id'] as String;
  String get name => phase['name'] as String;
  bool get enabled => phase['enabled'] == true;
  String get outside => phase['outside'] as String;
  String get condition => phase['condition'] as String;
  int get count => phase['count'] as int;
}

class PhaseInfo {
  final PhaseState? active;
  final List<PhaseState> list;
  PhaseInfo(this.active, this.list);
}

PhaseInfo phaseInfo(Map<String, dynamic> p, EngineContext ctx) {
  final ph = p['phases'] as Map;
  if (ph['enabled'] != true) return PhaseInfo(null, const []);
  final info = (ph['list'] as List).map((raw) {
    final x = raw as Map<String, dynamic>;
    final weapons = (x['weapons'] as List).cast<String>(), skins = (x['skins'] as List).cast<String>();
    final scoped = weapons.isNotEmpty || skins.isNotEmpty;
    bool inScope(String id) {
      final it = ctx.item(id);
      return !scoped || skins.contains(id) || weapons.any((w) => w.toLowerCase() == it.weapon.toLowerCase());
    }
    final remaining = ctx.wanted.where((id) => !ctx.owned.contains(id) && inScope(id)).toList();
    for (final s in skins) {
      if (!ctx.owned.contains(s) && !remaining.contains(s)) remaining.add(s);
    }
    final ownedIn = ctx.ownedSkins.where(inScope).length;
    final complete = x['condition'] == 'manual' ? false : x['condition'] == 'count' ? ownedIn >= (x['count'] as int) : remaining.isEmpty;
    return PhaseState(x, remaining, ownedIn, complete, scoped, inScope);
  }).toList();
  final enabled = info.where((x) => x.enabled).toList();
  PhaseState? active;
  if (ph['autoAdvance'] == true) {
    active = enabled.where((x) => !x.complete).firstOrNone;
  } else {
    active = enabled.where((x) => x.id == ph['activeId']).firstOrNone ?? enabled.firstOrNone;
  }
  return PhaseInfo(active, info);
}

class RankRow {
  final String id, weapon;
  final int base, gl;
  final double key;
  RankRow(this.id, this.base, this.key, this.weapon, this.gl);
}

class Ranks {
  final List<RankRow> rows;
  final Map<String, int> rank, wrank;
  Ranks(this.rows, this.rank, this.wrank);
}

Ranks _rankAll(Map<String, dynamic> p, EngineContext ctx, Map<String, int> boosts) {
  final pool = ctx.wanted.where((id) => !ctx.owned.contains(id)).toList();
  final groups = p['weapons']['groups'] as List;
  final g = groups.length;
  final enabled = p['weapons']['enabled'] == true;
  final mode = p['weapons']['mode'];
  final step = (p['weapons']['step'] as num).toDouble();
  final rows = <RankRow>[];
  for (var i = 0; i < pool.length; i++) {
    final id = pool[i];
    final it = ctx.item(id);
    final gl = _groupLevel(p, it.weapon);
    double key = (i + 1 - (boosts[id] ?? 0)).toDouble();
    if (enabled && gl != 99) {
      if (mode == 'absolute') {
        key += (gl - 1) * 1e6;
      } else {
        key -= (g - gl + 1) * step;
      }
    } else if (enabled && mode == 'absolute') {
      key += g * 1e6;
    }
    rows.add(RankRow(id, i + 1, key, it.weapon, gl));
  }
  rows.sort((a, b) {
    final c = a.key.compareTo(b.key);
    return c != 0 ? c : a.base.compareTo(b.base);
  });
  final rank = <String, int>{}, wrank = <String, int>{};
  final per = <String, List<RankRow>>{};
  for (var i = 0; i < rows.length; i++) {
    rank[rows[i].id] = i + 1;
    per.putIfAbsent(rows[i].weapon.toLowerCase(), () => []).add(rows[i]);
  }
  for (final arr in per.values) {
    final order = ctx.weaponOrder(arr[0].weapon).where((id) => !ctx.owned.contains(id)).toList();
    final at = <String, int>{};
    for (var i = 0; i < order.length; i++) {
      at.putIfAbsent(order[i], () => i);
    }
    double pos(RankRow r) {
      final i = at[r.id];
      return (i == null ? 1e9 : i.toDouble()) - (boosts[r.id] ?? 0);
    }
    arr.sort((a, b) {
      var c = pos(a).compareTo(pos(b));
      if (c != 0) return c;
      c = a.key.compareTo(b.key);
      return c != 0 ? c : rank[a.id]!.compareTo(rank[b.id]!);
    });
    for (var i = 0; i < arr.length; i++) {
      wrank[arr[i].id] = i + 1;
    }
  }
  return Ranks(rows, rank, wrank);
}

String _levelFor(Map p, int? r) {
  final t = p['thresholds'] as Map;
  if (r == null) return 'skip';
  final buy = t['buy'] as int, high = t['high'] as int, consider = t['consider'] as int;
  if (buy == 0 || r <= buy) return 'buy';
  if (high == 0 || r <= high) return 'high';
  if (consider == 0 || r <= consider) return 'consider';
  return 'skip';
}

String _stepUp(String v) {
  final i = _step.indexOf(v);
  return i < 0 ? v : _step[math.max(0, i - 1)];
}

String _stepDown(String v) {
  if (v == 'consider') return 'consider';
  final i = _step.indexOf(v);
  return (i >= 0 && i + 1 < _step.length) ? _step[i + 1] : v;
}

num _spentInPeriod(Map p, EngineContext ctx) {
  final since = ctx.now - (p['budget']['periodDays'] as int) * 864e5;
  num total = 0;
  for (final x in ctx.purchases) {
    final t = DateTime.tryParse((x['date'] ?? '').toString());
    if (t != null && t.millisecondsSinceEpoch >= since) total += _num(x['price']);
  }
  return total;
}

class Recommendation {
  final String id;
  String verdict;
  final List<String> reasons;
  final int? rank, weaponRank;
  final num? price;
  final bool locked;
  final List<String> rules;
  Recommendation(this.id, this.verdict, this.reasons, this.rank, this.weaponRank, this.price, this.locked, this.rules);
  String get label => kVerdicts[verdict]!.label;
  int get color => kVerdicts[verdict]!.color;
}

class DayVerdict {
  final String key, label;
  final int color;
  const DayVerdict(this.key, this.label, this.color);
}

class Evaluation {
  final List<Recommendation> results;
  final DayVerdict day;
  final List<Recommendation> buys;
  final num total, spent;
  final PhaseInfo phase;
  final Map<String, dynamic> preset;
  final Ranks ranks;
  final List<String> warnings;
  Evaluation(this.results, this.day, this.buys, this.total, this.phase, this.preset, this.ranks, this.warnings, this.spent);
}

class _Forced {
  final Map rule;
  final List<Map> all;
  _Forced(this.rule, this.all);
}

Evaluation evaluate(Map<String, dynamic> preset, EngineContext ctx) {
  final p = cleanPreset(preset);
  final phase = phaseInfo(p, ctx);
  final act = phase.active;
  final rules = (p['rules'] as List).cast<Map>().where((r) => r['enabled'] == true && ruleProblem(r).isEmpty).toList();
  final th = p['thresholds'] as Map, budget = p['budget'] as Map, weapons = p['weapons'] as Map;

  Map<String, dynamic> factsFor(String id, Ranks rk) {
    final it = ctx.item(id);
    return {
      'rank': rk.rank[id] ?? double.infinity,
      'weaponRank': rk.wrank[id] ?? double.infinity,
      'weapon': it.weapon,
      'weaponType': ctx.weaponType(it.weapon),
      'weaponPriority': _groupLevel(p, it.weapon),
      'price': it.priceKnown ? it.price : double.nan,
      'vp': ctx.vp,
      'owned': ctx.owned.contains(id),
      'wishlisted': ctx.wantedSet.contains(id),
      'phase': act?.name ?? '',
      'inPhase': act == null || !act.scoped || act.inScope(id),
      'skinPriority': ctx.tiers[id] ?? 'none',
      'edition': it.edition,
    };
  }

  bool isRank(Map r) => r['action']['type'] == 'boost' || r['action']['type'] == 'lower';
  // Rank adjustments come first: they decide the ranks every other rule and threshold sees.
  final plain = _rankAll(p, ctx, const {});
  final boosts = <String, int>{}, boostBy = <String, List<Map>>{};
  for (final id in ctx.wanted) {
    final f = factsFor(id, plain);
    for (final r in rules) {
      if (isRank(r) && _ruleMatches(r, f)) {
        boosts[id] = (boosts[id] ?? 0) + (r['action']['type'] == 'boost' ? 1 : -1) * (r['action']['amount'] as int);
        boostBy.putIfAbsent(id, () => []).add(r);
      }
    }
  }
  for (final id in ctx.store) {
    if (ctx.wanted.contains(id)) continue;
    final f = factsFor(id, plain);
    for (final r in rules) {
      if (isRank(r) && _ruleMatches(r, f)) boostBy.putIfAbsent(id, () => []).add(r);
    }
  }
  final rk = boosts.isNotEmpty ? _rankAll(p, ctx, boosts) : plain;
  int? scopeRank(String id) => th['scope'] == 'weapon' ? rk.wrank[id] : rk.rank[id];
  final num avail = ctx.vp - (budget['reserve'] as num);
  final vpKnown = ctx.vp > 0;
  final spent = _spentInPeriod(p, ctx);
  final storeSet = ctx.store.toSet();

  int sev(Map r) => r['action']['type'] == 'exclude' ? 99 : kVerdicts[r['action']['type']]!.level;

  final results = <Recommendation>[];
  for (final id in ctx.store.where((x) => x.isNotEmpty)) {
    final it = ctx.item(id);
    final reasons = <String>[];
    final f = factsFor(id, rk);
    final num? price = it.priceKnown ? it.price : null;
    String v;

    _Forced? applyRules() {
      final hits = rules.where((r) => !isRank(r) && _ruleMatches(r, f)).toList();
      if (hits.isEmpty) return null;
      if (p['conflict'] == 'first') return _Forced(hits[0], hits);
      var best = hits[0];
      for (final h in hits) {
        if (sev(h) > sev(best)) best = h;
      }
      return _Forced(best, hits);
    }

    Recommendation done(String verdict, List<String> rs, bool lock, [List<Map>? ruleHits]) => Recommendation(
        id, verdict, rs, rk.rank[id], rk.wrank[id], price, lock,
        (ruleHits ?? const []).map((r) => r['name'] as String).toList());

    if (!it.known) reasons.add('Catalog details for this skin are not loaded, so weapon and price may be missing.');
    if (ctx.owned.contains(id) && p['skipOwned'] == true) {
      results.add(done('owned', ['You already own this skin.'], true));
      continue;
    }
    final wanted = ctx.wantedSet.contains(id);
    if (!wanted) {
      final sib = ctx.wanted
          .where((w) => !ctx.owned.contains(w) && ctx.item(w).collection.isNotEmpty && ctx.item(w).collection == it.collection && w != id)
          .map((w) => ctx.item(w).name)
          .toList();
      if (p['wishlistOnly'] == true) {
        final r = ['Not on your wishlist or priority list.'];
        if (sib.isNotEmpty) {
          r.add('Only ${sib.take(3).join(', ')} from this collection ${sib.length == 1 ? 'is' : 'are'} on your lists — a different weapon.');
        }
        final forced = applyRules();
        if (forced != null && forced.rule['action']['type'] != 'exclude' && !const ['skip', 'save'].contains(forced.rule['action']['type'])) {
          r.add('Rule “${forced.rule['name']}” matched, but your strategy only recommends wishlisted skins.');
        }
        results.add(done('notwish', r, true));
        continue;
      }
      reasons.add('Not on your lists — only your custom rules can recommend it.');
      if (sib.isNotEmpty) reasons.add('Your lists have ${sib.take(3).join(', ')} from this collection, not this weapon.');
      v = 'skip';
    } else {
      final sr = scopeRank(id);
      v = _levelFor(p, sr);
      final scopeTxt = th['scope'] == 'weapon' ? '#$sr for ${it.weapon.isNotEmpty ? it.weapon : 'its weapon'}' : '#$sr overall';
      reasons.add('Ranked $scopeTxt among skins you still want${th['scope'] == 'weapon' ? ' (#${rk.rank[id]} overall)' : ''}.');
      if (v == 'skip') {
        reasons.add('Below your CONSIDER limit (top ${th['consider']}).');
      } else {
        reasons.add(v == 'buy'
            ? 'Inside your BUY NOW limit (top ${th['buy'] == 0 ? 'any' : th['buy']}).'
            : v == 'high'
                ? 'Inside your HIGH PRIORITY limit (top ${th['high']}), outside BUY NOW (top ${th['buy']}).'
                : 'Inside your CONSIDER range, outside HIGH PRIORITY (top ${th['high']}).');
      }
      final wp = f['weaponPriority'] as int;
      if (weapons['enabled'] == true && wp != 99) {
        final g = (weapons['groups'] as List)[wp - 1];
        reasons.add('${it.weapon} is in your weapon group “${g['name']}” (level $wp, ${weapons['mode']}).');
      }
      final bst = boosts[id] ?? 0;
      if (bst != 0) {
        reasons.add('Moved ${bst > 0 ? 'up' : 'down'} ${bst.abs()} rank${bst.abs() == 1 ? '' : 's'} by ${boostBy[id]!.map((r) => '“${r['name']}”').join(', ')}.');
      }
      if (p['useTierLevels'] == true && v != 'skip') {
        final t = ctx.tiers[id];
        if (t == 'must' && v != 'buy') {
          v = _stepUp(v);
          reasons.add('Raised one level: you marked it MUST in Priority.');
        } else if (t == 'low' && v != 'consider') {
          v = _stepDown(v);
          reasons.add('Lowered one level: you marked it LOW in Priority.');
        }
      }
      if (act != null && act.scoped) {
        if (act.inScope(id)) {
          reasons.add('Part of your active phase “${act.name}”.');
        } else if (act.outside == 'skip') {
          v = 'skip';
          reasons.add('Outside your active phase “${act.name}” (${act.remaining.length} target${act.remaining.length == 1 ? '' : 's'} left there).');
        } else if (act.outside == 'consider' && _positive.contains(v) && v != 'consider') {
          v = 'consider';
          reasons.add('Capped at CONSIDER: outside your active phase “${act.name}”.');
        }
      }
    }
    final forced = applyRules();
    if (forced != null) {
      if (forced.rule['action']['type'] == 'exclude') {
        results.add(done('skip', [...reasons, 'Excluded by rule “${forced.rule['name']}”.'], true, forced.all));
        continue;
      }
      v = forced.rule['action']['type'] as String;
      reasons.add('Rule “${forced.rule['name']}” sets ${kVerdicts[v]!.label}.${forced.all.length > 1 ? ' (${forced.all.length} rules matched; ${p['conflict'] == 'first' ? 'the highest rule in your list wins' : 'the strictest result wins'}.)' : ''}');
    }
    if (_positive.contains(v)) {
      if (price == null) {
        reasons.add('Price unknown — set it on the skin to include budget checks.');
      } else {
        final maxPer = budget['maxPerPurchase'] as num, maxPeriod = budget['maxPerPeriod'] as num, reserve = budget['reserve'] as num;
        if (maxPer != 0 && price > maxPer) {
          v = 'skip';
          reasons.add('${fmt(price)} VP is over your per-purchase limit of ${fmt(maxPer)} VP.');
        } else if (maxPeriod != 0 && spent + price > maxPeriod) {
          v = 'save';
          reasons.add('You\'ve spent ${fmt(spent)} VP in the last ${budget['periodDays']} days; this would pass your ${fmt(maxPeriod)} VP limit.');
        } else if (vpKnown && price > avail) {
          v = 'save';
          reasons.add('You need ${fmt(price - math.max(0, avail))} more VP${reserve != 0 ? ' (keeping your ${fmt(reserve)} VP reserve)' : ''}.');
        } else {
          final myLevel = wanted ? _levelFor(p, scopeRank(id)) : 'skip';
          final myIdx = _step.indexOf(myLevel);
          final limit = math.max(0, myIdx == -1 ? 3 : myIdx);
          final better = rk.rows.where((r) {
            if (r.id == id || storeSet.contains(r.id)) return false;
            final idx = _step.indexOf(_levelFor(p, scopeRank(r.id)));
            if (idx < 0 || idx >= limit) return false;
            return act == null || !act.scoped || act.inScope(r.id) || act.outside == 'allow';
          }).toList();
          if (budget['allowLowerPriority'] != true && v != 'buy' && better.isNotEmpty) {
            v = 'save';
            reasons.add('Lower-priority purchases are off and ${ctx.item(better[0].id).name} ranks higher.');
          } else if (vpKnown && better.isNotEmpty) {
            RankRow? h;
            for (final r in better) {
              final pr = ctx.item(r.id);
              if (pr.priceKnown && avail >= pr.price) {
                h = r;
                break;
              }
            }
            if (h != null) {
              final hp = ctx.item(h.id).price, hn = ctx.item(h.id).name;
              if (avail - price < hp) {
                if (budget['allowDelay'] != true && budget['saveForHigher'] == true) {
                  v = 'save';
                  reasons.add('Buying this leaves ${fmt(avail - price)} VP; you couldn\'t afford $hn (${fmt(hp)} VP), which ranks higher.');
                } else {
                  reasons.add('Heads-up: this delays $hn (${fmt(hp)} VP), which ranks higher.');
                }
              }
            } else if (budget['saveForHigher'] == true) {
              final b0 = ctx.item(better[0].id);
              if (b0.priceKnown) reasons.add('Also pushes ${b0.name} (${fmt(b0.price)} VP, ranks higher) ${fmt(price)} VP further away.');
            }
          }
          if (!vpKnown) {
            reasons.add('Your VP balance is 0 / not set, so affordability isn\'t checked.');
          } else if (_positive.contains(v)) {
            reasons.add('Affordable: ${fmt(ctx.vp)} VP → ${fmt(ctx.vp - price)} VP after buying.');
          }
        }
      }
    }
    results.add(done(v, reasons, false, forced?.all));
  }

  // Several good offers can each be affordable but not together: keep the best ones and say what's left.
  if (vpKnown) {
    num left = avail;
    final idx = {for (var i = 0; i < results.length; i++) results[i]: i};
    final order = results.where((r) => r.verdict == 'buy' || r.verdict == 'high').toList()
      ..sort((a, b) {
        var c = kVerdicts[a.verdict]!.level.compareTo(kVerdicts[b.verdict]!.level);
        if (c != 0) return c;
        c = (a.rank ?? 1000000000).compareTo(b.rank ?? 1000000000);
        return c != 0 ? c : idx[a]!.compareTo(idx[b]!);
      });
    for (var i = 0; i < order.length; i++) {
      final r = order[i];
      if (r.price == null) continue;
      if (r.price! <= left) {
        left -= r.price!;
      } else {
        final first = order.sublist(0, i).where((x) => x.verdict != 'consider' && x.price != null).toList();
        r.verdict = 'consider';
        r.reasons.add('Not enough VP for this and ${first.map((x) => ctx.item(x.id).name).join(' + ')} together — those rank higher, so this drops to CONSIDER.');
      }
    }
  }
  final buys = results.where((r) => r.verdict == 'buy' || r.verdict == 'high').toList();
  final num total = buys.fold<num>(0, (s, r) => s + (r.price ?? 0));
  final DayVerdict day = buys.isNotEmpty
      ? DayVerdict('buy', 'BUY DAY', kVerdicts['buy']!.color)
      : results.any((r) => r.verdict == 'consider')
          ? DayVerdict('consider', 'YOUR CALL', kVerdicts['consider']!.color)
          : results.any((r) => r.verdict == 'save')
              ? DayVerdict('save', 'SAVE VP', kVerdicts['save']!.color)
              : DayVerdict('skip', 'SKIP DAY', kVerdicts['skip']!.color);
  return Evaluation(results, day, buys, total, phase, p, rk, validate(p, ctx.vp), spent);
}

class SimTarget {
  final String id, name;
  final int rank;
  final num? price;
  final bool? now, after;
  SimTarget(this.id, this.name, this.rank, this.price, this.now, this.after);
}

class SimOther {
  final String id, name, after;
  final String? before;
  final bool changed;
  SimOther(this.id, this.name, this.before, this.after, this.changed);
}

class Simulation {
  final EngineItem item;
  final num price, vpBefore, vpAfter;
  final int wantedLeft0, wantedLeft1;
  final PhaseInfo before, after;
  final List<SimTarget> targets, lost, higherLost;
  final List<SimOther> others;
  final Recommendation? verdict;
  Simulation(this.item, this.price, this.vpBefore, this.vpAfter, this.wantedLeft0, this.wantedLeft1, this.before,
      this.after, this.targets, this.lost, this.higherLost, this.others, this.verdict);
}

/// What changes if you buy one offer, compared with skipping it.
Simulation simulate(Map<String, dynamic> preset, EngineContext ctx, String id) {
  final before = evaluate(preset, ctx);
  final it = ctx.item(id);
  final num price = it.priceKnown ? it.price : 0;
  final owned = {...ctx.owned, id};
  final after = ctx.copyWith(
    vp: math.max(0, ctx.vp - price),
    owned: owned,
    ownedSkins: [...ctx.ownedSkins, id],
    wanted: ctx.wanted.where((x) => x != id).toList(),
    purchases: [...ctx.purchases, {'price': price, 'date': DateTime.fromMillisecondsSinceEpoch(ctx.now, isUtc: true).toIso8601String()}],
  );
  final res = evaluate(preset, after);
  final reserve = res.preset['budget']['reserve'] as num;
  final avail0 = ctx.vp - reserve, avail1 = after.vp - reserve;
  final targets = before.ranks.rows.where((r) => r.id != id).take(8).map((r) {
    final t = ctx.item(r.id);
    return SimTarget(r.id, t.name, before.ranks.rank[r.id]!, t.priceKnown ? t.price : null,
        t.priceKnown ? avail0 >= t.price : null, t.priceKnown ? avail1 >= t.price : null);
  }).toList();
  final myRank = before.ranks.rank[id];
  final lost = targets.where((t) => t.now == true && t.after == false).toList();
  final higherLost = lost.where((t) => myRank == null || t.rank < myRank).toList();
  final wl0 = ctx.wanted.where((x) => !ctx.owned.contains(x)).length;
  final wl1 = after.wanted.where((x) => !owned.contains(x)).length;
  final others = res.results.where((r) => r.id != id).map((r) {
    final b = before.results.where((x) => x.id == r.id).firstOrNone;
    return SimOther(r.id, ctx.item(r.id).name, b?.label, r.label, b?.verdict != r.verdict);
  }).toList();
  return Simulation(it, price, ctx.vp, after.vp, wl0, wl1, before.phase, res.phase, targets, lost, higherLost, others,
      before.results.where((r) => r.id == id).firstOrNone);
}
