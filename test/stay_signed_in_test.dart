import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/riot/riot_accounts.dart';
import 'package:valowish/src/riot/riot_client.dart';

RiotAccount _account({int expiresIn = -10, String cookies = 'ssid=OLD; clid=ec1'}) => RiotAccount(
      puuid: 'p1', gameName: 'Alex', tagLine: 'GOD', region: 'eu', accessToken: 'expired', idToken: 'id0',
      entitlementsToken: 'ent0', expiresAt: DateTime.now().millisecondsSinceEpoch + expiresIn * 1000, cookies: cookies);

/// Riot, as far as renewing a login goes.
MockClient _riot({required bool signedIn, List<String>? seenCookies}) => MockClient((req) async {
      if (req.url.host == 'auth.riotgames.com' && req.url.path == '/authorize') {
        seenCookies?.add(req.headers['Cookie'] ?? '');
        if (!signedIn) return http.Response('', 303, headers: {'location': 'https://authenticate.riotgames.com/?client_id=play-valorant-web-prod'});
        return http.Response('', 303, headers: {
          'location': 'https://playvalorant.com/opt_in#access_token=NEW.TOKEN&id_token=ID2&expires_in=3600',
          'set-cookie': 'ssid=NEW; Domain=auth.riotgames.com; Path=/; Expires=Sat, 05 Jan 2027 10:00:00 GMT; HttpOnly; Secure,'
              'tdid=t1; Path=/; Secure',
        });
      }
      if (req.url.host == 'entitlements.auth.riotgames.com') return http.Response('{"entitlements_token":"ENT2"}', 200);
      if (req.url.host == 'valorant-api.com') return http.Response('{"data":{"riotClientVersion":"release-test"}}', 200);
      if (req.url.path.contains('/store/v1/wallet/')) {
        expect(req.headers['Authorization'], 'Bearer NEW.TOKEN');
        return http.Response('{"Balances":{"85ad13f7-3d1b-5128-9eb2-7cd8ee0b5741":1234}}', 200);
      }
      return http.Response('not found', 404);
    });

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Riot cookies', () {
    test('parse and join', () {
      final m = RiotCookies.parse('ssid=abc; clid=ec1;  tdid=x=y');
      expect(m, {'ssid': 'abc', 'clid': 'ec1', 'tdid': 'x=y'});
      expect(RiotCookies.join({'a': '1', 'b': '2'}), 'a=1; b=2');
    });

    test('Set-Cookie updates the jar and ignores attributes and dates', () {
      final jar = RiotCookies.merge('ssid=OLD; clid=ec1',
          'ssid=NEW; Domain=auth.riotgames.com; Path=/; Expires=Sat, 05 Jan 2027 10:00:00 GMT; HttpOnly; Secure,tdid=t1; Path=/');
      expect(RiotCookies.parse(jar), {'ssid': 'NEW', 'clid': 'ec1', 'tdid': 't1'});
    });

    test('an emptied cookie is dropped', () {
      expect(RiotCookies.parse(RiotCookies.merge('ssid=A; clid=B', 'clid=; Path=/')), {'ssid': 'A'});
    });
  });

  group('Account', () {
    test('stays signed in only with an ssid', () {
      expect(_account().staysSignedIn, isTrue);
      expect(_account(cookies: '').staysSignedIn, isFalse);
      expect(_account().needsSignIn, isFalse);
      expect(_account(cookies: '').needsSignIn, isTrue);
      expect(_account(expiresIn: 3000, cookies: '').needsSignIn, isFalse);
    });

    test('cookies survive saving', () {
      expect(RiotAccount.fromJson(_account().toJson()).cookies, 'ssid=OLD; clid=ec1');
      expect(RiotAccount.fromJson({'puuid': 'x'}).cookies, '');
    });
  });

  group('Renewing', () {
    test('reauth gets a new token, entitlements and cookies', () async {
      final seen = <String>[];
      final c = RiotClient(client: _riot(signedIn: true, seenCookies: seen));
      final a = await c.reauth(_account());
      expect(seen.single, 'ssid=OLD; clid=ec1');
      expect(a.accessToken, 'NEW.TOKEN');
      expect(a.idToken, 'ID2');
      expect(a.entitlementsToken, 'ENT2');
      expect(a.expired, isFalse);
      expect(RiotCookies.parse(a.cookies)['ssid'], 'NEW');
      expect(a.puuid, 'p1');
    });

    test('reauth reports an ended session', () async {
      final c = RiotClient(client: _riot(signedIn: false));
      await expectLater(c.reauth(_account()), throwsA(isA<RiotException>().having((e) => e.expired, 'expired', isTrue)));
    });

    test('an expired login renews itself on the next request', () async {
      final r = RiotAccounts(client: RiotClient(client: _riot(signedIn: true)));
      r.accounts = [_account()];
      r.activeId = 'p1';
      final w = await r.client.wallet(r.accounts.first);
      expect(w.vp, 1234);
      expect(r.active!.accessToken, 'NEW.TOKEN');
      expect(r.active!.needsSignIn, isFalse);
    });

    test('several requests at once share one renewal', () async {
      final seen = <String>[];
      final r = RiotAccounts(client: RiotClient(client: _riot(signedIn: true, seenCookies: seen)));
      r.accounts = [_account()];
      await Future.wait([r.fresh(r.accounts.first), r.fresh(r.accounts.first), r.fresh(r.accounts.first)]);
      expect(seen.length, 1);
    });

    test('an ended session asks for a sign-in', () async {
      final r = RiotAccounts(client: RiotClient(client: _riot(signedIn: false)));
      r.accounts = [_account()];
      await r.fresh(r.accounts.first);
      expect(r.accounts.first.staysSignedIn, isFalse);
      expect(r.accounts.first.needsSignIn, isTrue);
      await expectLater(r.client.wallet(r.accounts.first), throwsA(isA<RiotException>().having((e) => e.expired, 'expired', isTrue)));
    });

    test('the web fallback is used when plain renewal fails', () async {
      final r = RiotAccounts(client: RiotClient(client: _riot(signedIn: false)));
      r.webReauth = (jar) async => (url: 'https://playvalorant.com/opt_in#access_token=WEB.TOKEN&id_token=I&expires_in=3600', cookies: 'ssid=WEB');
      r.accounts = [_account()];
      final a = await r.fresh(r.accounts.first);
      expect(a.accessToken, 'WEB.TOKEN');
      expect(a.cookies, 'ssid=WEB');
      expect(r.accounts.first.staysSignedIn, isTrue);
    });
  });
}
