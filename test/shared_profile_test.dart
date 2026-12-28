import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/catalog.dart';
import 'package:valowish/src/data/cloud.dart';
import 'package:valowish/src/data/game_content.dart';
import 'package:valowish/src/platform/updater.dart';
import 'package:valowish/src/riot/riot_accounts.dart';
import 'package:valowish/src/ui/shared_profile_view.dart';
import 'package:valowish/src/ui/widgets.dart';

// The shared page's store tabs must draw every offer (8.4.1: they showed grey boxes).
void main() {
  for (final size in const [Size(400, 900), Size(1400, 1600)]) {
    testWidgets('shared page store tabs render at ${size.width}', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final data = AppData();
      final page = {
        'username': 'alex',
        'order': ['p1'],
        'accounts': {
          'p1': {
            'riotId': 'Alex#Godly',
            'region': 'eu',
            'gear': {'card': 'c1', 'level': 0},
            'stats': {
              'rank': {'tier': 20, 'name': 'Diamond 3', 'rr': 72, 'icon': '', 'peakName': 'Ascendant 1'},
              'combat': {'kd': 0.57, 'kda': 0.76, 'hs': 17, 'acs': 158, 'adr': 71, 'winrate': 35, 'matches': 20},
            },
            'wallet': {'vp': 6870, 'rad': 200, 'kc': 6188},
            'store': {
              'daily': [{'id': 's1', 'price': 1775}, {'id': 's2', 'price': 875}],
              'dailyEnds': DateTime.now().add(const Duration(hours: 3)).toIso8601String(),
              'night': [{'id': 's3', 'price': 900, 'base': 1775, 'off': 49}],
              'accessories': [{'id': 'sprays:x', 'price': 3000}],
              'bundles': [{'id': 'bundles:b1', 'price': 7100}],
            },
            'owned': ['s1', 'sprays:x'],
          },
        },
      };
      await tester.pumpWidget(AppScope(
        data: data,
        catalog: Catalog(),
        cloud: CloudSync(data),
        cloudAvailable: false,
        riot: RiotAccounts(),
        updater: Updater(),
        content: GameContent(),
        child: MaterialApp(home: Scaffold(body: ListView(children: [SharedProfileView(data: page)]))),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Store'));
      await tester.pump(const Duration(milliseconds: 200));
      for (final sub in ['Daily', 'Night Market', 'Bundles', 'Accessories', 'Calendar']) {
        final f = find.text(sub);
        if (f.evaluate().isEmpty) continue;
        await tester.tap(f.first);
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull, reason: 'store sub tab $sub');
      }
      for (final tab in ['Home', 'Loadout', 'Skins', 'Bundles', 'Lists', 'Purchases', 'Buddies', 'Player cards', 'Sprays', 'Titles', 'Skin lines']) {
        final f = find.text(tab);
        if (f.evaluate().isEmpty) continue;
        await tester.ensureVisible(f.first);
        await tester.tap(f.first, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull, reason: 'tab $tab');
      }
    });
  }
}
