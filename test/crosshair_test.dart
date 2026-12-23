import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/data/crosshair.dart';
import 'package:valowish/src/data/game_settings.dart';
import 'package:valowish/src/data/keybinds.dart';

void main() {
  test('default crosshair is "0"', () {
    expect(Crosshair.standard().code, '0');
    expect(Crosshair.tryParse('0')!.code, '0');
  });

  test('pro codes read and come back the same', () {
    const codes = [
      '0;P;c;5;h;0;0l;4;0o;2;0a;1;0f;0;1b;0',
      '0;s;1;P;c;5;h;0;m;1;0l;4;0o;2;0a;1;0f;0;1b;0;S;c;4;o;1',
      '0;s;1;P;o;1;d;1;z;3;0b;0;1b;0;S;s;0.628;o;1',
      '0;P;c;1;u;7FFFD4FF;o;1;d;1;0b;0;1b;0',
      '0;P;h;0;f;0;0l;5;0o;0;0a;1;0f;0;1b;0',
    ];
    for (final c in codes) {
      final x = Crosshair.tryParse(c);
      expect(x, isNotNull, reason: c);
      final again = Crosshair.tryParse(x!.code)!;
      expect(again.code, x.code, reason: c);
    }
    final tenz = Crosshair.tryParse(codes.first)!;
    expect(tenz.primary.color, 5);
    expect(tenz.primary.outlines, false);
    expect(tenz.primary.inner.length, 4);
    expect(tenz.primary.inner.offset, 2);
    expect(tenz.primary.inner.firingError, false);
    expect(tenz.primary.outer.show, false);
  });

  test('ADS section and unknown keys are kept', () {
    const qck = '0;p;0;s;1;P;h;0;0l;5;0o;2;0a;1;0f;0;1b;0;A;o;1;d;1;f;0;s;0;0b;0;1b;0;S;s;1.263;o;1';
    final x = Crosshair.tryParse(qck)!;
    expect(x.adsUsesPrimary, false);
    expect(x.ads.dot, true);
    final y = Crosshair.tryParse('0;c;1;P;c;4;h;0;q;7;0l;1;0b;1')!;
    expect(y.code.contains('c;1'), true);
    expect(y.code.contains('q;7'), true);
  });

  test('not a code', () {
    expect(Crosshair.tryParse('hello'), isNull);
    expect(Crosshair.tryParse(''), isNull);
  });

  test('settings blob round trip and crosshair profiles', () {
    final json = {
      'floatSettings': [
        {'settingEnum': 'EAresFloatSettingName::MouseSensitivity', 'value': 0.46},
      ],
      'stringSettings': [
        {
          'settingEnum': 'EAresStringSettingName::SavedCrosshairProfileData',
          'value': jsonEncode({
            'currentProfile': 0,
            'profiles': [
              {'profileName': 'Red Dot', 'primary': {'bDisplayCenterDot': true, 'color': {'r': 255, 'g': 0, 'b': 0, 'a': 255}}, 'somethingNew': 1},
            ],
          }),
        },
      ],
      'actionMappings': [
        {'bindIndex': 1, 'characterName': '', 'key': 'MiddleMouseButton', 'name': 'Ping'},
      ],
    };
    final blob = base64.encode(Deflate(utf8.encode(jsonEncode(json))).getBytes());
    final s = GameSettings.decode(blob);
    expect(s.sensitivity, 0.46);
    expect(s.crosshairs.single.name, 'Red Dot');
    expect(s.crosshairs.single.crosshair.primary.dot, true);
    expect(s.crosshairs.single.crosshair.primary.color, 7);
    s.setCrosshairs([('Plus', Crosshair.tryParse('0;P;c;5;h;0')!, null), ('Red Dot', s.crosshairs.single.crosshair, s.crosshairs.single.raw)], 1);
    final back = GameSettings.decode(s.encode());
    expect(back.crosshairs.length, 2);
    expect(back.crosshairs.first.crosshair.primary.color, 5);
    expect(back.crosshairs.first.raw['somethingNew'], 1);
    expect(back.crosshairInUse, 1);
    expect(back.bindings.single.action, 'Ping');
    expect(keyLabel(back.bindings.single.key), 'Wheel click');
  });

  test('binding labels', () {
    expect(bindLabel('VoicePartyPTTAction'), 'Party voice (push to talk)');
    expect(bindLabel('ToggleSomethingNew'), 'Toggle something new');
    expect(bindGroup('UnknownPingThing'), 'Communication');
  });
}
