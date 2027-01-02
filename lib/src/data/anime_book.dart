// VALOWISH 43.1: anime characters as cards. Every show is a card game of its
// own, with its 25 most loved characters, and the more loved a character is,
// the rarer its card.
//
// The website only keeps the list of shows. A show's characters come from
// AniList's free API when someone opens that show, a few shows per request and
// never faster than AniList allows, and stay on the device for two weeks.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'big_store.dart';

/// The start of an anime show's id, next to the other card games.
const kAnimeStart = 'ani-';
bool isAnime(String game) => game.startsWith(kAnimeStart);

/// A character: id, name, picture.
typedef AnimeCharacter = ({int id, String name, String picture});

/// How rare the character at place [i] of its show is (0 is the most loved).
int animeTier(int i) => i < 1 ? 6 : i < 3 ? 5 : i < 6 ? 4 : i < 12 ? 3 : i < 18 ? 2 : 1;

class AnimeApi {
  AnimeApi._();
  static final AnimeApi instance = AnimeApi._();

  static const _url = 'https://graphql.anilist.co', perShow = 25, perRequest = 5;

  /// AniList answers 30 questions a minute: one every 2.2 seconds at most.
  static const gap = Duration(milliseconds: 2200);
  static const _fresh = Duration(days: 14);

  DateTime _last = DateTime(2000);
  DateTime _wait = DateTime(2000);
  Future<void> _turn = Future.value();
  http.Client client = http.Client();

  static String _key(String game) => 'tcg.ani.$game';
  static int showId(String game) => int.tryParse(game.substring(kAnimeStart.length)) ?? 0;

  /// The saved characters of a show, and whether they are recent.
  (List<AnimeCharacter>, bool)? saved(String game) {
    try {
      final j = jsonDecode(BigStore.instance.getString(_key(game)) ?? '');
      if (j is! Map) return null;
      final l = _rows(j['rows']);
      final at = DateTime.tryParse('${j['at']}');
      return l.isEmpty ? null : (l, at != null && DateTime.now().difference(at) < _fresh);
    } catch (_) {
      return null;
    }
  }

  static List<AnimeCharacter> _rows(Object? l) => [
        for (final r in (l as List? ?? const []).whereType<List>())
          if (r.length > 2) (id: (r[0] as num).toInt(), name: '${r[1]}', picture: '${r[2]}'),
      ];

  Future<void> _save(String game, List<AnimeCharacter> l) => BigStore.instance.setString(
      _key(game), jsonEncode({'at': DateTime.now().toIso8601String(), 'rows': [for (final c in l) [c.id, c.name, c.picture]]}));

  static List<AnimeCharacter> _read(Object? nodes) => [
        for (final n in (nodes as List? ?? const []).whereType<Map>())
          if (n['id'] is num && '${(n['image'] as Map?)?['large'] ?? ''}'.startsWith('https') && !'${(n['image'] as Map)['large']}'.endsWith('/default.jpg') && '${(n['name'] as Map?)?['full'] ?? ''}' != 'Narrator')
            (id: (n['id'] as num).toInt(), name: '${(n['name'] as Map?)?['full'] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim(), picture: '${(n['image'] as Map)['large']}'),
      ];

  /// One question at a time, spaced out. Null when AniList can't answer now.
  Future<Map?> _ask(String query) {
    final out = Completer<Map?>();
    _turn = _turn.then((_) async {
      try {
        // Told to slow down: nothing is asked until then.
        if (DateTime.now().isBefore(_wait)) return out.complete(null);
        final since = DateTime.now().difference(_last);
        if (since < gap) await Future<void>.delayed(gap - since);
        _last = DateTime.now();
        final r = await client.post(Uri.parse(_url), headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'}, body: jsonEncode({'query': query})).timeout(const Duration(seconds: 15));
        if (r.statusCode == 429) _wait = DateTime.now().add(Duration(seconds: (int.tryParse(r.headers['retry-after'] ?? '') ?? 60).clamp(5, 120)));
        final j = r.statusCode == 200 ? jsonDecode(utf8.decode(r.bodyBytes)) : null;
        out.complete(j is Map && j['data'] is Map ? j['data'] as Map : null);
      } catch (_) {
        if (!out.isCompleted) out.complete(null);
      }
    });
    return out.future;
  }

  static const _fields = 'nodes{id name{full} image{large}}';

  /// The characters of up to [perRequest] shows with one question. Characters
  /// someone owns stay in the list when they leave their show's first 25.
  Future<Map<String, List<AnimeCharacter>>> shows(List<String> games) async {
    final l = games.take(perRequest).toList();
    final j = await _ask('{${[for (final g in l) 'm${showId(g)}:Media(id:${showId(g)},type:ANIME){characters(sort:[FAVOURITES_DESC],perPage:$perShow){$_fields}}'].join(' ')}}');
    final out = <String, List<AnimeCharacter>>{};
    for (final g in l) {
      final now = _read(((j?['m${showId(g)}'] as Map?)?['characters'] as Map?)?['nodes']);
      if (now.isEmpty) continue;
      final have = {for (final c in now) c.id};
      final all = [...now, for (final c in saved(g)?.$1 ?? const <AnimeCharacter>[]) if (!have.contains(c.id)) c];
      out[g] = all;
      await _save(g, all);
    }
    return out;
  }

  /// Characters of a show that aren't in its list (any more), added to it.
  Future<List<AnimeCharacter>?> more(String game, List<int> ids) async {
    final j = await _ask('{Page(perPage:50){characters(id_in:[${ids.take(50).join(',')}]){id name{full} image{large}}}}');
    final found = _read((j?['Page'] as Map?)?['characters']);
    final have = saved(game)?.$1 ?? const <AnimeCharacter>[];
    final add = [for (final c in found) if (!have.any((x) => x.id == c.id)) c];
    if (add.isEmpty) return null;
    final all = [...have, ...add];
    await _save(game, all);
    return all;
  }

  /// A show as a card game's list, like the files on the website.
  static Map asGame(String show, List<AnimeCharacter> l) => {
        'sets': [[0, show]],
        'rarities': const [['Common', 1], ['Uncommon', 2], ['Rare', 3], ['Very rare', 4], ['Ultra rare', 5], ['Secret', 6]],
        'cards': [for (final (i, c) in l.indexed) ['${c.id}', c.name, 0, animeTier(i) - 1, '', c.picture]],
      };
}
