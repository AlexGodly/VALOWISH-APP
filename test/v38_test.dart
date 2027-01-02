import 'dart:math' show Random;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/catalog.dart';
import 'package:valowish/src/data/cloud.dart';
import 'package:valowish/src/data/game_content.dart';
import 'package:valowish/src/data/share_profile.dart';
import 'package:valowish/src/data/store_prefs.dart';
import 'package:valowish/src/data/tab_layout.dart';
import 'package:valowish/src/platform/updater.dart';
import 'package:valowish/src/riot/riot_accounts.dart';
import 'package:valowish/src/ui/badge_sheet.dart';
import 'package:valowish/src/ui/edit_profile.dart';
import 'package:valowish/src/ui/profile_screen.dart' show purchaseName;
import 'package:valowish/src/ui/splash_lines.dart';
import 'package:valowish/src/ui/widgets.dart';

// VALOWISH 38.0: one page that edits the whole profile, and blocking.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a layout keeps your order, and new parts go where they usually are', () {
    final l = ProfileLayout({'tabs': ['cards', 'overview'], 'tabsOff': ['cards'], 'home': 'cards', 'blocks': ['cards', 'totals', 'gone']});
    expect(l.tabs, ['cards', 'valorant', 'overview', 'stats', 'friends', 'badges', 'rankings']);
    expect(l.shownTabs, ['valorant', 'overview', 'stats', 'friends', 'badges', 'rankings']);
    expect(l.home, 'valorant'); // The one that opened first is hidden.
    expect(l.blocks.toSet(), {for (final b in kOverviewBlocks) b.$1});
    expect(l.blocks.first, 'cards');
    expect(ProfileLayout(const {}).tabs, [for (final t in kProfileTabs) t.$1]);
    expect(ProfileLayout({'tabsOff': [for (final t in kProfileTabs) t.$1]}).home, '');
  });

  test('hiding cards keeps you out of Collectors, and everything comes back', () {
    final d = AppData()..root['share'] = {'on': true, 'all': true};
    setLayout(d, tab: ('cards', false));
    expect((d.root['cardBook'] as Map)['private'], isTrue);
    expect(ProfileLayout.mine(d).shownTabs, ['overview', 'valorant', 'stats', 'friends', 'badges', 'rankings']);
    setLayout(d, tab: ('valorant', false), block: ('stores', false), fold: ('p1', true));
    expect(shareOf(d)['tabsOff'], ['valorant']);
    expect(ProfileLayout.mine(d).fold, {'p1'});
    expect(hiddenParts(d), 3);
    showEverything(d);
    expect(hiddenParts(d), 0);
    expect(ProfileLayout.mine(d).fold, {'p1'});
  });

  test('VALOWISH sits in the middle of the dock, My Gear first in Collection', () async {
    await StorePrefs.instance.load();
    TabLayout.equip(TabLayout.standard);
    List<String> on(String p) => [for (final (id, on) in TabLayout.of(p)) if (on) id];
    expect(on('main'), ['store', 'live', 'battlepass', 'riot', 'valowish', 'minigames', 'plan', 'discover', 'collection']);
    expect(on('Collection').take(3), ['mygear', 'owned', 'wishlist']);
    expect(on('Collection').last, 'rate');
    // Your own order stays.
    TabLayout.save('main', [for (final x in TabLayout.of('main').reversed) x]);
    expect(on('main').first, 'collection');
    TabLayout.equip(TabLayout.standard);
  });

  test('badges: your order, and what nobody sees', () {
    SharedPreferences.setMockInitialValues({});
    final d = AppData();
    const all = ['og', 'owner', 'x'];
    expect(shownBadges(d, all), all);
    d.root['badge'] = 'owner';
    expect(shownBadges(d, all), ['owner', 'og', 'x']);
    saveBadges(d, ['owner', 'x', 'og'], {'owner'});
    expect(shownBadges(d, all), ['x', 'og']);
    expect(d.root['badge'], 'x');
    expect(orderedBadges(d, all).toSet(), all.toSet());
    saveBadges(d, orderedBadges(d, all), all.toSet());
    expect(shownBadges(d, all), isEmpty);
    expect(d.root['badge'], '');
  });

  test('every start has its own lines, several of them', () {
    expect(kSplashLines.toSet().length, kSplashLines.length);
    expect(kSplashLines.every((x) => x.length <= 38), isTrue);
    for (final ms in [1200, 4000, 15000]) {
      final f = SplashFeed(ms, Random(ms));
      expect(f.index(0), 0);
      expect(f.index(ms), greaterThanOrEqualTo(2));
    }
    expect(SplashFeed(4000, Random(1)).lines.first, isNot(SplashFeed(4000, Random(2)).lines.first));
  });

  test('older lists are only asked about when you start without a Riot account', () {
    final old = AppData()..root['wishlist'] = ['a'];
    old.root['riotProfiles'] = {'p1': {'riotId': 'A#1', 'data': <String, dynamic>{}}};
    old.noteOwnLists();
    expect(old.oldListsWaiting, isTrue);
    expect(old.askOldLists, isFalse);
    final fresh = AppData()..root['wishlist'] = ['a'];
    fresh.noteOwnLists();
    fresh.root['riotProfiles'] = {'p1': {'riotId': 'A#1', 'data': <String, dynamic>{}}};
    expect(fresh.askOldLists, isTrue);
    fresh.moveOwnLists('p1');
    expect(fresh.askOldLists, isFalse);
  });

  for (final size in const [Size(360, 800), Size(1400, 900)]) {
    testWidgets('every part of Edit profile opens at ${size.width}', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final d = AppData()..root.addAll({'name': 'Alex', 'share': {'on': true, 'all': true, 'id': 'abc'}});
      d.root['riotProfiles'] = {for (final k in ['p1', 'p2']) k: {'riotId': 'Alex#$k', 'data': <String, dynamic>{}}};
      late AppScope s;
      await t.pumpWidget(AppScope(
        data: d,
        catalog: Catalog(),
        cloud: CloudSync(d),
        cloudAvailable: false,
        riot: RiotAccounts(),
        updater: Updater(),
        content: GameContent(),
        child: MaterialApp(home: Builder(builder: (c) {
          s = AppScope.of(c);
          return const EditProfile();
        })),
      ));
      await t.pump(const Duration(milliseconds: 200));
      for (final tab in ['Layout', 'Riot accounts', 'What to show', 'Privacy', 'Look']) {
        final f = find.text(tab);
        await t.ensureVisible(f.first);
        await t.tap(f.first, warnIfMissed: false);
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull, reason: tab);
      }
      expect(purchaseName(s, {'itemId': 'playertitles:x', 'name': 'Saved cosmetic · playerti'}), isNot(contains('Saved')));
      expect(purchaseName(s, {'itemId': 'battlepass:x', 'name': 'Act VI Battle Pass'}), 'Act VI Battle Pass');
    });
  }
}
