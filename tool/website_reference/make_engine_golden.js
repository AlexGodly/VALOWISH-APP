// Builds test/fixtures/engine_golden.json from the website's own engine
// (tool/website_reference/engine.js, copied from the VALOWISH website).
// test/engine_golden_test.dart runs the same inputs through the Dart port and
// expects identical verdicts, reasons, ranks and simulations.
//   node tool/website_reference/make_engine_golden.js
const fs = require('fs'), path = require('path');
const E = require('./engine.js');
const NOW = Date.parse('2026-12-02T12:00:00Z');

const SK = {};
function sk(id, name, weapon, price, edition = 'Premium') {
  SK[id] = { id, name, weapon, priceKnown: price !== null, price: price ?? 0, known: !!weapon, edition,
    collection: weapon && name.toLowerCase().endsWith(' ' + weapon.toLowerCase()) ? name.slice(0, -weapon.length).trim() : '' };
}
sk('v1', 'Reaver Vandal', 'Vandal', 1775); sk('v2', 'Prime Vandal', 'Vandal', 1775); sk('v3', 'Phaseguard Vandal', 'Vandal', 1775);
sk('s1', 'Ion Sheriff', 'Sheriff', 1775); sk('s2', 'Sovereign Sheriff', 'Sheriff', 1275); sk('sp1', 'Glitchpop Spectre', 'Spectre', 1775);
sk('av', 'Avalanche Vandal', 'Vandal', 875, 'Select'); sk('bp', 'Blades of Primordia', 'Melee', 4350, 'Exclusive');
sk('pg', 'Phaseguard Ghost', 'Ghost', 1275); sk('o1', 'Oni Phantom', 'Phantom', 1775); sk('np', 'Mystery Skin', '', null, '');
const WT = { Vandal: 'rifles', Phantom: 'rifles', Sheriff: 'sidearms', Ghost: 'sidearms', Spectre: 'smgs', Melee: 'melee' };

function ctxOf(s) {
  const wanted = s.wanted, owned = new Set(s.owned || []);
  return { store: s.store, owned, ownedSkins: [...owned], wanted, wantedSet: new Set(wanted), vp: s.vp, purchases: s.purchases || [],
    tiers: s.tiers || {}, now: NOW,
    item: id => { const x = SK[id]; return x ? { ...x, price: { known: x.priceKnown, value: x.price } } : { id, name: '?', weapon: '', price: { known: false }, known: false, edition: '', collection: '' } },
    weaponType: w => WT[w] || '', weaponOrder: w => (s.weaponOrder && s.weaponOrder[w]) || wanted.filter(x => SK[x]?.weapon === w) };
}
const P = () => { const p = E.wishlistFirst(); p.id = 'wf'; p.weapons.groups[0].id = 'core'; p.phases.list[0].id = 'phase-1'; p.phases.list[1].id = 'phase-2'; return p };
const mod = (fn) => { const p = JSON.parse(JSON.stringify(P())); fn(p); return p };
const W = ['v1', 'v2', 'v3', 's1', 's2', 'sp1'];
const scenarios = [
  ['vandal phase 1', P(), { store: ['v1', 'av', 'o1', 'pg'], wanted: W, vp: 5000 }],
  ['sheriff phase 1', P(), { store: ['s1'], wanted: W, vp: 5000 }],
  ['both affordable', P(), { store: ['v1', 's1'], wanted: W, vp: 5000 }],
  ['only one affordable', P(), { store: ['v1', 's1'], wanted: W, vp: 2000 }],
  ['owned', P(), { store: ['v1'], wanted: W, owned: ['v1'], vp: 5000 }],
  ['cannot afford', P(), { store: ['v1'], wanted: W, vp: 1000 }],
  ['outside phase', P(), { store: ['sp1'], wanted: W, vp: 5000 }],
  ['phase 2 spec example', P(), { store: ['sp1', 'av', 'bp', 'pg'], wanted: ['sp1'], owned: ['v1', 'v2', 'v3', 's1', 's2'], vp: 5000 }],
  ['variant explained', P(), { store: ['pg'], wanted: ['v3', 'v1'], vp: 5000 }],
  ['vp unset', P(), { store: ['v1', 's2'], wanted: W, vp: 0 }],
  ['manual phase 2', mod(p => { p.phases.autoAdvance = false; p.phases.activeId = 'phase-2' }), { store: ['sp1'], wanted: W, vp: 5000 }],
  ['delay higher', mod(p => { p.phases.enabled = false; p.thresholds = { scope: 'overall', buy: 1, high: 2, consider: 0 } }), { store: ['sp1'], wanted: W, vp: 2500 }],
  ['allow delay', mod(p => { p.phases.enabled = false; p.thresholds = { scope: 'overall', buy: 1, high: 2, consider: 0 }; p.budget.allowDelay = true }), { store: ['sp1'], wanted: W, vp: 2500 }],
  ['no lower priority', mod(p => { p.phases.enabled = false; p.thresholds = { scope: 'overall', buy: 1, high: 2, consider: 0 }; p.budget.allowLowerPriority = false }), { store: ['sp1', 'v1'], wanted: W, vp: 9000 }],
  ['rules first wins', mod(p => { p.rules = [
    { id: 'a', name: 'Cheap skip', enabled: true, match: 'all', conditions: [{ field: 'price', op: 'lte', value: '1775' }], action: { type: 'skip' } },
    { id: 'b', name: 'Vandal buy', enabled: true, match: 'all', conditions: [{ field: 'weapon', op: 'is', value: 'Vandal' }], action: { type: 'buy' } }] }), { store: ['v2'], wanted: W, vp: 5000 }],
  ['rules strictest', mod(p => { p.conflict = 'strictest'; p.rules = [
    { id: 'b', name: 'Vandal buy', enabled: true, match: 'all', conditions: [{ field: 'weapon', op: 'is', value: 'Vandal' }], action: { type: 'buy' } },
    { id: 'a', name: 'Cheap skip', enabled: true, match: 'all', conditions: [{ field: 'price', op: 'lte', value: '1775' }], action: { type: 'skip' } }] }), { store: ['v2'], wanted: W, vp: 5000 }],
  ['exclude rule', mod(p => { p.rules = [{ id: 'x', name: 'No Spectre', enabled: true, match: 'any', conditions: [{ field: 'weapon', op: 'in', value: 'Spectre, Odin' }], action: { type: 'exclude' } }] }),
    { store: ['sp1'], wanted: ['sp1'], owned: ['v1', 'v2', 'v3', 's1', 's2'], vp: 5000 }],
  ['absolute group', mod(p => { p.phases.enabled = false; p.thresholds = { scope: 'overall', buy: 1, high: 3, consider: 0 }; p.weapons = { enabled: true, mode: 'absolute', step: 3, groups: [{ id: 'g', name: 'SMG', weapons: ['Spectre'] }] } }),
    { store: ['sp1', 'v1'], wanted: W, vp: 9000 }],
  ['boost rule', mod(p => { p.thresholds.buy = 1; p.rules = [{ id: 'x', name: 'Love Sovereign', enabled: true, match: 'all', conditions: [{ field: 'weapon', op: 'is', value: 'Sheriff' }, { field: 'price', op: 'lte', value: '1275' }], action: { type: 'boost', amount: 5 } }] }),
    { store: ['s2', 's1'], wanted: W, vp: 9000 }],
  ['invalid rule + warnings', mod(p => { p.rules = [{ name: 'bad', enabled: true, conditions: [{ field: 'price', op: 'lte', value: 'abc' }], action: { type: 'skip' } }]; p.thresholds = { scope: 'weapon', buy: 5, high: 2, consider: 0 }; p.budget.reserve = 9000 }),
    { store: ['v1'], wanted: W, vp: 5000 }],
  ['period cap', mod(p => { p.budget.maxPerPeriod = 2000 }), { store: ['v1'], wanted: W, vp: 5000, purchases: [{ price: 1000, date: '2026-11-30T10:00:00.000Z' }, { price: 999, date: '2026-09-01T10:00:00.000Z' }] }],
  ['per purchase cap', mod(p => { p.budget.maxPerPurchase = 1500 }), { store: ['v1', 's2'], wanted: W, vp: 5000 }],
  ['reserve', mod(p => { p.budget.reserve = 4000 }), { store: ['v1'], wanted: W, vp: 5000 }],
  ['tiers must/low', P(), { store: ['v3', 'v1'], wanted: ['v1', 'v2', 'v3', 'v4'].filter(x => SK[x]), vp: 9000, tiers: { v1: 'low', v3: 'must' } }],
  ['consider cap', mod(p => { p.phases.list[0].outside = 'consider'; p.thresholds = { scope: 'overall', buy: 1, high: 3, consider: 4 } }), { store: ['sp1', 'o1'], wanted: [...W, 'o1'], vp: 9000 }],
  ['count phase', mod(p => { p.phases.list[0].condition = 'count'; p.phases.list[0].count = 2 }), { store: ['sp1'], wanted: W, owned: ['v1', 'o1', 's2'], vp: 9000 }],
  ['not wishlist-only', mod(p => { p.wishlistOnly = false; p.rules = [{ id: 'r', name: 'Cheap Vandals', enabled: true, match: 'all', conditions: [{ field: 'weapon', op: 'is', value: 'Vandal' }, { field: 'price', op: 'lt', value: '1000' }], action: { type: 'consider' } }] }),
    { store: ['av', 'pg'], wanted: W, vp: 5000 }],
  ['unknown price', P(), { store: ['np'], wanted: ['np'], vp: 5000 }],
  ['weapon order view', P(), { store: ['v2'], wanted: W, vp: 5000, weaponOrder: { Vandal: ['v3', 'v2', 'v1'] } }],
  ['big numbers', mod(p => { p.budget.reserve = 12345.5 }), { store: ['bp'], wanted: ['bp'], owned: ['v1', 'v2', 'v3', 's1', 's2'], vp: 1234567 }],
];
const out = { generated_from: 'VALOWISH website assets/engine.js', now: NOW, skins: SK, weaponTypes: WT, scenarios: [] };
for (const [name, preset, s] of scenarios) {
  const r = E.evaluate(preset, ctxOf(s));
  const sims = s.store.filter(id => SK[id] && !(s.owned || []).includes(id)).slice(0, 2).map(id => {
    const x = E.simulate(preset, ctxOf(s), id);
    return { id, price: x.price, vpBefore: x.vpBefore, vpAfter: x.vpAfter, wantedLeft0: x.wantedLeft0, wantedLeft1: x.wantedLeft1,
      phaseBefore: x.phaseBefore?.id || null, phaseAfter: x.phaseAfter?.id || null,
      targets: x.targets.map(t => [t.id, t.rank, t.price, t.now, t.after]), higherLost: x.higherLost.map(t => t.id),
      others: x.others.map(o => [o.id, o.before ?? null, o.after, o.changed]) };
  });
  out.scenarios.push({ name, preset, input: s,
    expected: { day: r.day.key, total: r.total, spent: r.spent, warnings: r.warnings, phase: r.phase.active?.id || null,
      results: r.results.map(x => ({ id: x.id, verdict: x.verdict, reasons: x.reasons, rank: x.rank, weaponRank: x.weaponRank, price: x.price, rules: x.rules })),
      cleaned: r.preset }, sims });
}
// Malformed presets must be repaired identically (ids aside, which are random for missing ones).
out.cleanCases = [
  { input: { id: 'z', name: 'x'.repeat(80), rules: 'nope', thresholds: { buy: '2.6', high: -3, consider: 'abc' }, budget: { reserve: '150', periodDays: 999, saveForHigher: 'true' }, weapons: { enabled: 'true', mode: 'other', step: 99, groups: [{ id: 'g', name: 'G', weapons: ['Vandal', 5] }] }, phases: { enabled: true, list: [{ id: 'p', name: 'P', condition: 'weird', count: 0, outside: 'consider' }] } } },
  { input: { id: 'y', rules: [{ id: 'r', name: 'R', conditions: [{ field: 'nope', op: 'gt', value: 7 }, { field: 'price', value: null }], action: { type: 'boost', amount: 9999 } }] } },
].map(c => ({ ...c, expected: E.cleanPreset(c.input) }));
fs.writeFileSync(path.join(__dirname, '../../test/fixtures/engine_golden.json'), JSON.stringify(out, null, 1));
console.log('scenarios:', out.scenarios.length);
for (const s of out.scenarios) console.log(' ', s.name.padEnd(26), s.expected.results.map(r => r.id + '=' + r.verdict).join(' '));
