import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/catalog.dart';
import 'package:valowish/src/data/cloud.dart';
import 'package:valowish/src/data/game_content.dart';
import 'package:valowish/src/platform/updater.dart';
import 'package:valowish/src/riot/riot_accounts.dart';
import 'package:valowish/src/ui/collection_screen.dart';
import 'package:valowish/src/ui/widgets.dart';

Future<AppData> _pump(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final data = AppData();
  for (final id in ['c', 'b', 'a']) {
    data.toggle('wishlist', id);
    data.toggle('priority', id);
  }
  expect(data.priority, ['a', 'b', 'c']);
  await tester.pumpWidget(AppScope(
    data: data,
    catalog: Catalog(),
    cloud: CloudSync(data),
    cloudAvailable: false,
    riot: RiotAccounts(),
    updater: Updater(),
    content: GameContent(),
    child: const MaterialApp(home: Scaffold(body: CollectionScreen())),
  ));
  await tester.pump(const Duration(milliseconds: 300));
  final chip = find.textContaining('PRIORITY ·');
  // My Gear comes first now: Priority is further along the row of tabs.
  if (chip.evaluate().isEmpty) {
    final row = find.ancestor(of: find.byType(ChoiceChip).first, matching: find.byType(Scrollable)).first;
    await tester.drag(row, const Offset(-900, 0));
    await tester.pump(const Duration(milliseconds: 300));
  }
  expect(chip, findsOneWidget, reason: '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList()}');
  await tester.ensureVisible(chip);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(chip);
  await tester.pump(const Duration(milliseconds: 300));
  return data;
}

void main() {
  test('AppData.reorderPriority moves an id', () {
    SharedPreferences.setMockInitialValues({});
    final d = AppData();
    for (final id in ['c', 'b', 'a']) {
      d.toggle('wishlist', id);
      d.toggle('priority', id);
    }
    expect(d.priority, ['a', 'b', 'c']);
    d.reorderPriority(2, 0);
    expect(d.priority, ['c', 'a', 'b'], reason: 'history: ${(d.db['history'] as List).take(2).toList()}');
    d.reorderPriority(0, 2);
    expect(d.priority, ['a', 'b', 'c']);
  });

  testWidgets('dragging a Priority row down moves it', (tester) async {
    final data = await _pump(tester);
    final handles = find.byIcon(Icons.drag_handle);
    expect(handles, findsNWidgets(3));
    final rowHeight = tester.getCenter(handles.at(1)).dy - tester.getCenter(handles.at(0)).dy;
    final g = await tester.startGesture(tester.getCenter(handles.at(0)));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(Offset(0, rowHeight * 1.2 / 10));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await g.up();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(data.priority, ['b', 'a', 'c']);
    // And the list on screen follows (it used to keep showing the old order).
    expect(find.text('#1'), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const ValueKey('b'))).dy, lessThan(tester.getTopLeft(find.byKey(const ValueKey('a'))).dy));
  });

  testWidgets('dragging a Priority row up moves it', (tester) async {
    final data = await _pump(tester);
    final handles = find.byIcon(Icons.drag_handle);
    final rowHeight = tester.getCenter(handles.at(1)).dy - tester.getCenter(handles.at(0)).dy;
    final g = await tester.startGesture(tester.getCenter(handles.at(2)));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(Offset(0, -rowHeight * 2.2 / 10));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await g.up();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(data.priority, ['c', 'a', 'b']);
  });

  testWidgets('picking a row and tapping TOP moves it without dragging', (tester) async {
    final data = await _pump(tester);
    await tester.longPress(find.byKey(const ValueKey('c')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('TOP'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final last = (data.db['history'] as List).first;
    expect(data.priority, ['c', 'a', 'b'], reason: 'last history entry: $last');
  });

  testWidgets('two picked rows move together', (tester) async {
    final data = await _pump(tester);
    await tester.longPress(find.byKey(const ValueKey('a')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.longPress(find.byKey(const ValueKey('b')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('BOTTOM'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(data.priority, ['c', 'a', 'b']);
  });
}
