// Website parity: every scenario in test/fixtures/engine_golden.json was run
// through the website's own engine (tool/website_reference/make_engine_golden.js).
// The Dart port must give the same verdicts, reasons, ranks and simulations.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/data/json_util.dart';
import 'package:valowish/src/engine/engine.dart';

dynamic stripIds(dynamic v) {
  if (v is Map) return {for (final e in v.entries) if (e.key != 'id') '${e.key}': stripIds(e.value)};
  if (v is List) return v.map(stripIds).toList();
  return v;
}

void main() {
  final golden = jsonDecode(File('test/fixtures/engine_golden.json').readAsStringSync()) as Map<String, dynamic>;
  final skins = (golden['skins'] as Map).map((k, v) => MapEntry('$k', v as Map));
  final weaponTypes = (golden['weaponTypes'] as Map).map((k, v) => MapEntry('$k', '$v'));
  final now = (golden['now'] as num).toInt();

  EngineContext ctxOf(Map s) {
    final wanted = (s['wanted'] as List).cast<String>();
    final owned = ((s['owned'] as List?) ?? const []).cast<String>().toSet();
    final order = (s['weaponOrder'] as Map?) ?? const {};
    return EngineContext(
      store: (s['store'] as List).cast<String>(),
      owned: owned,
      ownedSkins: owned.toList(),
      wanted: wanted,
      vp: s['vp'] as num,
      purchases: ((s['purchases'] as List?) ?? const []).map((x) => Map<String, dynamic>.from(x as Map)).toList(),
      tiers: ((s['tiers'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', '$v')),
      now: now,
      item: (id) {
        final x = skins[id];
        if (x == null) return EngineItem(id: id, name: '?', known: false);
        return EngineItem(id: id, name: x['name'] as String, weapon: x['weapon'] as String, edition: x['edition'] as String,
            collection: x['collection'] as String, priceKnown: x['priceKnown'] as bool, price: x['price'] as num, known: x['known'] as bool);
      },
      weaponType: (w) => weaponTypes[w] ?? '',
      weaponOrder: (w) => order[w] != null ? (order[w] as List).cast<String>() : wanted.where((x) => skins[x]?['weapon'] == w).toList(),
    );
  }

  for (final sc in (golden['scenarios'] as List).cast<Map>()) {
    test('engine parity: ${sc['name']}', () {
      final preset = Map<String, dynamic>.from(sc['preset'] as Map);
      final exp = sc['expected'] as Map;
      final r = evaluate(preset, ctxOf(sc['input'] as Map));
      expect(r.day.key, exp['day']);
      expect(r.total, exp['total']);
      expect(r.spent, exp['spent']);
      expect(r.warnings, (exp['warnings'] as List).cast<String>());
      expect(r.phase.active?.id, exp['phase']);
      final er = (exp['results'] as List).cast<Map>();
      expect(r.results.length, er.length);
      for (var i = 0; i < er.length; i++) {
        final a = r.results[i], e = er[i];
        expect(a.id, e['id']);
        expect(a.verdict, e['verdict'], reason: '${a.id}: ${a.reasons.join(' | ')}');
        expect(a.reasons, (e['reasons'] as List).cast<String>());
        expect(a.rank, e['rank']);
        expect(a.weaponRank, e['weaponRank']);
        expect(a.price, e['price']);
        expect(a.rules, (e['rules'] as List).cast<String>());
      }
      expect(stableJson(stripIds(r.preset)), stableJson(stripIds(exp['cleaned'])));
      for (final sim in (sc['sims'] as List).cast<Map>()) {
        final x = simulate(preset, ctxOf(sc['input'] as Map), sim['id'] as String);
        expect(x.price, sim['price']);
        expect(x.vpBefore, sim['vpBefore']);
        expect(x.vpAfter, sim['vpAfter']);
        expect(x.wantedLeft0, sim['wantedLeft0']);
        expect(x.wantedLeft1, sim['wantedLeft1']);
        expect(x.before.active?.id, sim['phaseBefore']);
        expect(x.after.active?.id, sim['phaseAfter']);
        expect(stableJson(x.targets.map((t) => [t.id, t.rank, t.price, t.now, t.after]).toList()), stableJson(sim['targets']));
        expect(x.higherLost.map((t) => t.id).toList(), (sim['higherLost'] as List).cast<String>());
        expect(stableJson(x.others.map((o) => [o.id, o.before, o.after, o.changed]).toList()), stableJson(sim['others']));
      }
    });
  }

  test('cleanPreset repairs malformed presets like the website', () {
    for (final c in (golden['cleanCases'] as List).cast<Map>()) {
      expect(stableJson(stripIds(cleanPreset(c['input']))), stableJson(stripIds(c['expected'])));
    }
  });

  test('default strategy uses the website\'s fixed ids', () {
    final s = defaultStrategy();
    expect(s['activeId'], 'wishlist-first');
    final p = (s['presets'] as List).first as Map;
    expect((p['weapons']['groups'] as List).first['id'], 'core');
    expect([for (final x in p['phases']['list'] as List) x['id']], ['phase-1', 'phase-2']);
    expect(sameData(cleanPreset(p), p), isTrue);
  });

  test('fmt matches toLocaleString(en-US)', () {
    expect(fmt(1234567), '1,234,567');
    expect(fmt(875), '875');
    expect(fmt(12345.5), '12,345.5');
    expect(fmt(-1500), '-1,500');
    expect(fmt(0), '0');
  });

  test('3,000-skin wishlist stays fast', () {
    final ids = [for (var i = 0; i < 3000; i++) 'b$i'];
    final ctx = EngineContext(store: ['b5', 'b10', 'b2000', 'b2999'], owned: {}, ownedSkins: [], wanted: ids, vp: 5000, now: now,
        item: (id) => EngineItem(id: id, name: 'Skin $id Vandal', weapon: 'Vandal', priceKnown: true, price: 1775),
        weaponOrder: (w) => ids);
    final sw = Stopwatch()..start();
    evaluate(wishlistFirst(), ctx);
    expect(sw.elapsedMilliseconds, lessThan(3000));
  });
}
