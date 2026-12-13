// Real pictures through VALOWISH's image code (needs the internet; CI has it).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/platform/media_cache.dart';
import 'package:valowish/src/ui/net_image.dart';

const _level = 'https://media.valorant-api.com/weaponskinlevels/9336ab9d-445c-0872-a283-9f9b61a0098a/displayicon.png';
const _x = 'https://media.valorant-api.com/weaponskins/2a049f35-4bcd-af25-21fd-ec942e2d5007/displayicon.png';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HttpOverrides.global = null; // real network, not the test stub
  });

  testWidgets('MediaCache gets real bytes and refuses the X', (t) async {
    await t.runAsync(() async {
      final b = await MediaCache.instance.bytes([_level]);
      // ignore: avoid_print
      print('DIAG bytes(level) = ${b?.length}');
      expect(b, isNotNull);
      final x = await MediaCache.instance.bytes([_x]);
      // ignore: avoid_print
      print('DIAG bytes(X) = ${x?.length}');
      expect(x, isNull);
      final f = await MediaCache.instance.bytes([_x, _level]);
      expect(f, isNotNull);
    });
  });

  testWidgets('webImage shows a real picture', (t) async {
    Object? err;
    await t.pumpWidget(MaterialApp(
      home: Center(
        child: webImage(_level, height: 100, cacheHeight: 200, fit: BoxFit.contain, errorBuilder: (c, e, s) {
          err = e;
          return const Text('ERROR');
        }),
      ),
    ));
    // Let the download and the decode finish for real.
    await t.runAsync(() async {
      final img = t.widget<Image>(find.byType(Image));
      await precacheImage(img.image, t.element(find.byType(Image)), onError: (e, s) => err = e);
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await t.pump();
    // ignore: avoid_print
    print('DIAG webImage error = $err; shows ERROR text: ${find.text('ERROR').evaluate().isNotEmpty}');
    final state = t.state(find.byType(Image));
    // ignore: avoid_print
    print('DIAG image state = $state');
    expect(err, isNull);
    expect(find.text('ERROR'), findsNothing);
  });
}
