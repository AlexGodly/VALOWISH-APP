import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/perf.dart';
import 'package:valowish/src/data/store_prefs.dart';
import 'package:valowish/src/data/tab_layout.dart';
import 'package:valowish/src/ui/sharp_image.dart';

List<String> _on(String page) => [for (final (id, on) in TabLayout.of(page)) if (on) id];

void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await StorePrefs.instance.load();
    TabLayout.equip(TabLayout.standard);
  });

  test('a tab moves to another page and back', () {
    TabLayout.move('Store', 'bundles', 'Plan');
    expect(_on('Store'), isNot(contains('bundles')));
    expect(_on('Plan').last, 'Store:bundles');
    expect(TabLayout.elsewhere('Store', 'bundles'), ['Plan']);
    expect(TabLayout.find('Store:bundles')!.label, 'Bundles');
    TabLayout.move('Plan', 'Store:bundles', 'Store');
    expect(_on('Store'), contains('bundles'));
    expect(_on('Plan'), isNot(contains('Store:bundles')));
  });

  test('main tabs of your own', () {
    final p = TabLayout.addCustom('Mine', 'fire');
    TabLayout.move('main', 'live', p);
    TabLayout.move('Discover', 'patch', p);
    expect(_on(p), ['Main:live', 'Discover:patch']);
    expect(_on('main'), contains(p));
    expect(_on('main'), isNot(contains('live')));
    TabLayout.move(p, 'Discover:patch', 'Plan');
    expect(_on(p), ['Main:live']);
    TabLayout.removeCustom(p);
    expect(TabLayout.customs, isEmpty);
    expect(_on('main'), contains('live'));
    expect(TabLayout.start('main', 'store'), isNot(startsWith('custom:')));
  });

  test('presets bring everything back, VALOWISH is always there', () {
    final p = TabLayout.addCustom('Mine', 'fire', ['Store:daily']);
    TabLayout.save('main', [(p, true), ('store', true), ('plan', false)]);
    final mine = TabLayout.snapshot();
    TabLayout.equip(TabLayout.standard);
    expect(TabLayout.customs, isEmpty);
    expect(TabLayout.same(TabLayout.snapshot(), TabLayout.standard), isTrue);
    TabLayout.equip(mine);
    expect(TabLayout.same(TabLayout.snapshot(), mine), isTrue);
    expect(TabLayout.start('main', 'store'), p);
  });

  test('hidden tabs are off only when you ask, and not while shown elsewhere', () {
    TabLayout.save('main', [for (final (id, on) in TabLayout.of('main')) (id, on && id != 'live' && id != 'social')]);
    expect(TabLayout.off('live'), isFalse);
    StorePrefs.instance.put('tabs.off', true);
    expect(TabLayout.off('live'), isTrue);
    expect(TabLayout.off('social'), isTrue);
    expect(TabLayout.off('store'), isFalse);
    TabLayout.addCustom('Mine', 'star', ['Main:live', 'Social:inbox']);
    expect(TabLayout.off('live'), isFalse);
    expect(TabLayout.off('social'), isFalse);
  });

  test('full power follows the memory you give it', () {
    expect(fullPowerMb(16, web: false), 3277);
    expect(fullPowerMb(32, web: true), 2048);
    expect(fullPowerMb(4, web: false), 819);
  });

  test('minigames are on for everyone new', () => expect(minigamesOn(), isTrue));

  test('a background keeps its crop', () {
    expect(coverRect(const Size(700, 1000), const Size(1400, 400), 0, 0, 1), const Rect.fromLTWH(0, 400, 700, 200));
    expect(coverRect(const Size(700, 1000), const Size(1400, 400), 1, -1, 2), const Rect.fromLTWH(350, 0, 350, 100));
  });
}
