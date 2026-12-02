import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/riot/live_match.dart';
import 'package:valowish/src/riot/riot_client.dart';

void main() {
  group('Riot sign-in address', () {
    const tail = 'access_token=AAA.BBB.CCC&scope=account+openid&iss=https%3A%2F%2Fauth.riotgames.com&id_token=III&token_type=Bearer&expires_in=3600';

    test('reads the plain redirect', () {
      final t = RiotClient.tokensFromRedirect('https://playvalorant.com/opt_in#$tail');
      expect(t?.access, 'AAA.BBB.CCC');
      expect(t?.id, 'III');
      expect(t?.expiresIn, 3600);
    });

    test('reads a language page with a trailing slash', () {
      final t = RiotClient.tokensFromRedirect('https://playvalorant.com/ar-ae/opt_in/#$tail');
      expect(t?.access, 'AAA.BBB.CCC');
    });

    test('survives spaces and line breaks from copying', () {
      final t = RiotClient.tokensFromRedirect('  https://playvalorant.com/en-us/opt_in/#access_token=AAA.\nBBB.CCC&id_token=III  ');
      expect(t?.access, 'AAA.BBB.CCC');
    });

    test('accepts only the part after #', () {
      expect(RiotClient.tokensFromRedirect(tail)?.access, 'AAA.BBB.CCC');
    });

    test('rejects an address without a login', () {
      expect(RiotClient.tokensFromRedirect('https://playvalorant.com/ar-ae/'), isNull);
      expect(RiotClient.tokensFromRedirect(''), isNull);
    });
  });

  group('party guesses', () {
    final teams = {
      'me': 'Blue', 'friend': 'Blue', 'a': 'Blue', 'b': 'Blue', 'c': 'Blue',
      'x': 'Red', 'y': 'Red', 'z': 'Red', 'v': 'Red', 'w': 'Red',
    };
    DateTime t(int h) => DateTime(2026, 12, 1, h);

    test('your own party is exact and never mixed with guesses', () {
      final g = guessParties(teams: teams, ownParty: {'me', 'friend', 'stranger-not-here'}, history: [
        PastMatch(t(10), {'friend': 'p1', 'a': 'p1'}),
      ]);
      expect(g.length, 1);
      expect(g.first.exact, isTrue);
      expect(g.first.members.toSet(), {'me', 'friend'});
    });

    test('links teammates who were partied in their latest game together', () {
      final g = guessParties(teams: teams, ownParty: {'me'}, history: [
        PastMatch(t(12), {'a': 'p1', 'b': 'p1'}),
        PastMatch(t(11), {'a': 'p2', 'b': 'p3'}),
        PastMatch(t(10), {'x': 'q', 'y': 'q', 'z': 'q'}),
      ]);
      final sets = g.map((e) => e.members.toSet()).toList();
      expect(sets, contains({'a', 'b'}));
      expect(sets, contains({'x', 'y', 'z'}));
      final ab = g.firstWhere((e) => e.members.contains('a'));
      expect(ab.exact, isFalse);
      expect(ab.together, 1);
      expect(ab.shared, 2);
    });

    test('ignores old parties that split up since', () {
      final g = guessParties(teams: teams, ownParty: {'me'}, history: [
        PastMatch(t(12), {'a': 'p1', 'b': 'p2'}),
        PastMatch(t(11), {'a': 'p3', 'b': 'p3'}),
      ]);
      expect(g, isEmpty);
    });

    test('never links players on different teams', () {
      final g = guessParties(teams: teams, ownParty: {'me'}, history: [
        PastMatch(t(12), {'a': 'p1', 'x': 'p1'}),
      ]);
      expect(g, isEmpty);
    });

    test('empty party ids are not a party', () {
      final g = guessParties(teams: teams, ownParty: {'me'}, history: [
        PastMatch(t(12), {'a': '', 'b': ''}),
      ]);
      expect(g, isEmpty);
    });
  });
}
