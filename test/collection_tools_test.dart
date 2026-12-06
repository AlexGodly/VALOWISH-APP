import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/app_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('records keep the website shapes', () {
    final d = AppData();
    d.setRecords('goals', [{'id': 'g1', 'name': 'Dream Vandal', 'target': 1775, 'saved': 0}], 'Goal created');
    d.setRecords('tierLists', [
      {'id': 't1', 'name': 'Mine', 'kinds': ['skins'], 'linkedToPriority': false, 'tiers': [{'label': 'S', 'color': '#ff4655', 'items': ['a']}]},
    ], 'Tier list created');
    d.setRecords('loadouts', [{'id': 'l1', 'name': 'Main', 'items': {'Vandal': 'a', 'buddy:Vandal': 'buddies:x'}}], 'Loadout created');
    expect(d.records('goals').single['target'], 1775);
    expect((d.records('tierLists').single['tiers'] as List).single['items'], ['a']);
    expect((d.records('loadouts').single['items'] as Map)['buddy:Vandal'], 'buddies:x');
  });

  test('notes are saved and cleared', () {
    final d = AppData();
    d.setNote('a', 'Buy on sale');
    expect(d.noteFor('a'), 'Buy on sale');
    d.setNote('a', '  ');
    expect(d.noteFor('a'), '');
  });

  test('a past store can be marked reviewed and back', () {
    final d = AppData();
    d.setTodayItems(['x', 'y']);
    final today = todayUtc();
    final prefs = Map<String, dynamic>.from(d.db['preferences'] as Map);
    prefs['storeChecks'] = [
      ...((prefs['storeChecks'] as List?) ?? const []),
      {'date': '2026-11-30', 'items': ['a', 'b']},
    ];
    d.db['preferences'] = prefs;
    d.toggleReviewedOn('2026-11-30', {'a': 'buy'}, 'Wishlist First');
    Map past() => d.storeChecks.firstWhere((c) => c['date'] == '2026-11-30');
    expect(past()['reviewed'], isNotNull);
    expect(past()['recs'], {'a': 'buy'});
    d.toggleReviewedOn('2026-11-30', const {}, '');
    expect(past()['reviewed'], isNull);
    expect(d.storeChecks.any((c) => c['date'] == today), isTrue);
  });

  test('Bundle Reserve and buying plan, like the website', () {
    final d = AppData();
    d.toggleReserve('bundles:b1', 'Reaver 2.0');
    expect(d.inReserve('bundles:b1'), isTrue);
    d.toggleReserve('bundles:b1', 'Reaver 2.0');
    expect(d.inReserve('bundles:b1'), isFalse);
    expect(d.addToPlan(['a', 'b']), 2);
    expect(d.addToPlan(['a']), 0);
  });
}
