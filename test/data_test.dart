import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/json_util.dart';
import 'package:valowish/src/data/merge.dart';

void main() {
  group('ensureShape', () {
    test('keeps fields the app does not know about', () {
      final out = ensureShape({'wishlist': ['a', 'a', 'b'], 'loadouts': [{'id': 'l1', 'name': 'Mine', 'slots': {'Vandal': 'x'}}], 'futureField': {'k': 1}});
      expect(out['wishlist'], ['a', 'b']);
      expect(out['futureField'], {'k': 1});
      expect((out['loadouts'] as List).first['slots'], {'Vandal': 'x'});
    });

    test('drops undo/redo stacks like the website payload', () {
      final out = ensureShape({'undoStack': ['x'], 'redoStack': ['y']});
      expect(out.containsKey('undoStack'), isFalse);
      expect(out.containsKey('redoStack'), isFalse);
    });

    test('whole numbers are stored as ints', () {
      final out = ensureShape({'vp': 4250.0, 'prices': {'s': 1775.0}});
      expect(out['vp'], isA<int>());
      expect((out['prices'] as Map)['s'], isA<int>());
    });

    test('v31 decision settings move into the default preset', () {
      final out = ensureShape({'storeDecisionRules': {'skipOwned': false, 'vpThreshold': 500}});
      // The legacy settings go into the old default preset (VALOWISH is added first since 3.7.0).
      final p = ((out['strategy'] as Map)['presets'] as List).firstWhere((x) => (x as Map)['id'] == 'wishlist-first') as Map;
      expect(((out['strategy'] as Map)['presets'] as List).first['id'], 'valowish');
      expect(p['skipOwned'], isFalse);
      expect((p['budget'] as Map)['reserve'], 500);
    });

    test('is stable: shaping twice changes nothing', () {
      final once = ensureShape({'wishlist': ['a'], 'vp': 10});
      expect(sameData(ensureShape(once), once), isTrue);
    });
  });

  group('merge3', () {
    test('membership lists keep additions from both sides', () {
      final r = merge3({'wishlist': ['a']}, {'wishlist': ['a', 'b']}, {'wishlist': ['a', 'c']});
      expect((r.value as Map)['wishlist'], containsAll(['a', 'b', 'c']));
    });

    test('a removal on one side wins over an unchanged other side', () {
      final r = merge3({'wishlist': ['a', 'b']}, {'wishlist': ['a']}, {'wishlist': ['a', 'b', 'c']});
      expect((r.value as Map)['wishlist'], ['a', 'c']);
    });

    test('purchases merge by id', () {
      final base = {'purchases': [{'id': 'p1', 'price': 1}]};
      final left = {'purchases': [{'id': 'p1', 'price': 1}, {'id': 'p2', 'price': 2}]};
      final right = {'purchases': [{'id': 'p1', 'price': 1}, {'id': 'p3', 'price': 3}]};
      final ids = ((merge3(base, left, right).value as Map)['purchases'] as List).map((x) => x['id']).toList();
      expect(ids, containsAll(['p1', 'p2', 'p3']));
    });

    test('same scalar edited on both sides: preferred side wins', () {
      expect((merge3({'vp': 1}, {'vp': 2}, {'vp': 3}, '', 'local').value as Map)['vp'], 2);
      expect((merge3({'vp': 1}, {'vp': 2}, {'vp': 3}, '', 'remote').value as Map)['vp'], 3);
    });

    test('unchanged side takes the other side whole', () {
      final base = {'name': 'A', 'x': [1]};
      expect(sameData(merge3(base, base, {'name': 'B', 'x': [1]}).value, {'name': 'B', 'x': [1]}), isTrue);
    });
  });
}
