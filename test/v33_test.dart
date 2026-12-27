import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/data/tab_layout.dart';
import 'package:valowish/src/riot/riot_client.dart';
import 'package:valowish/src/riot/riot_link.dart';
import 'package:valowish/src/ui/look.dart';
import 'package:valowish/src/ui/theme.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

void main() {
  tearDown(() => Look.use('valowish'));

  test('every theme keeps text and accents readable', () {
    for (final look in ['valowish', 'valorant', 'dark', 'light']) {
      Look.use(look);
      for (final on in [VColors.bg, VColors.panel, VColors.raised]) {
        expect(_contrast(VColors.text, on), greaterThan(7), reason: '$look text');
        expect(_contrast(VColors.muted, on), greaterThan(4), reason: '$look muted');
        for (final (n, c) in [('red', VColors.red), ('gold', VColors.gold), ('green', VColors.green), ('amber', VColors.amber), ('violet', VColors.violet)]) {
          expect(_contrast(c, on), greaterThan(3), reason: '$look $n');
        }
      }
    }
  });

  test('a constant colour follows the theme, and the normal theme is untouched', () {
    expect(VColors.bg.toARGB32(), 0xFF080B10);
    expect(VColors.red, const Color(0xFFFF4655));
    Look.use('light');
    expect(VColors.bg.toARGB32(), 0xFFF3F4F6);
    expect(VColors.white.withValues(alpha: 0.5).computeLuminance(), lessThan(0.1));
  });

  test('tabs keep your order, new ones slot in, extras stay off', () {
    const all = [TabInfo('a', 'A', Icons.add), TabInfo('b', 'B', Icons.add), TabInfo('c', 'C', Icons.add), TabInfo('x', 'X', Icons.add, extra: true)];
    expect(TabLayout.read('', all), [('a', true), ('b', true), ('c', true), ('x', false)]);
    expect(TabLayout.read('c,-a,gone', all), [('c', true), ('x', false), ('a', false), ('b', true)]);
    expect(TabLayout.read('x,a,b,c', all).first, ('x', true));
  });

  test('the website can only read', () {
    bool ok(String m, String u) => riotLinkAllows(m, Uri.parse(u));
    expect(ok('GET', 'https://pd.eu.a.pvp.net/store/v1/wallet/x'), isTrue);
    expect(ok('POST', 'https://pd.eu.a.pvp.net/store/v3/storefront/x'), isTrue);
    expect(ok('PUT', 'https://pd.eu.a.pvp.net/name-service/v2/players'), isTrue);
    expect(ok('PUT', 'https://pd.eu.a.pvp.net/personalization/v3/players/x/playerloadout'), isFalse);
    expect(ok('POST', 'https://glz-eu-1.eu.a.pvp.net/pregame/v1/matches/x/lock/y'), isFalse);
    expect(ok('DELETE', 'https://pd.eu.a.pvp.net/favorites/v1/players/x/favorites/y'), isFalse);
    expect(ok('GET', 'https://auth.riotgames.com/userinfo'), isFalse);
    expect(ok('GET', 'https://evil.example/a.pvp.net'), isFalse);
    expect(ok('GET', 'http://pd.eu.a.pvp.net/x'), isFalse);
  });

  test('messages open only with the same key', () async {
    final a = RiotLinkBox('one' * 20), b = RiotLinkBox('one' * 20), c = RiotLinkBox('two' * 20);
    final m = {'t': 'answer', 'b': 'é' * 200000};
    final s = await a.seal(m);
    expect(s.contains('answer'), isFalse);
    expect(await b.open(s), m);
    expect(await c.open(s), isNull);
    expect(a.channel, b.channel);
    expect(a.channel == c.channel, isFalse);
  });

  test('a kept store counts down and never outlives its day', () {
    final body = jsonEncode({'SkinsPanelLayout': {'SingleItemOffersRemainingDurationInSeconds': 1000}, 'AccessoryStore': {'AccessoryStoreRemainingDurationInSeconds': 5000}});
    final j = jsonDecode(agedCopy(body, 400)!) as Map;
    expect((j['SkinsPanelLayout'] as Map)['SingleItemOffersRemainingDurationInSeconds'], 600);
    expect((j['AccessoryStore'] as Map)['AccessoryStoreRemainingDurationInSeconds'], 4600);
    expect(agedCopy(body, 1001), isNull);
    expect(agedCopy('[1]', 9999), '[1]');
  });

  test('a linked account needs no login and holds no token', () {
    final a = RiotAccount.fromJson(RiotAccount.linkedTo('p', 'Name', 'TAG', 'eu').toJson());
    expect((a.linked, a.expired, a.needsSignIn, a.riotId, a.accessToken), (true, false, false, 'Name#TAG', 'linked:p'));
  });
}
