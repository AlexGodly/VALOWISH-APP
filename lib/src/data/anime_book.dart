// VALOWISH 43.1: anime characters as cards. Every show is a card game of its
// own, with its characters (45.0: all of them), and the more loved a character
// is, the rarer its card.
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

  static const _url = 'https://graphql.anilist.co', perRequest = 5;

  /// AniList gives 25 characters a page, and up to 8 pages of a show at once.
  /// That is every character of nearly every show. 46.0: the rest of the few with
  /// more (One Piece) is a file on the website, so packs and shops deal everyone.
  static const perPage = 25, pages = 8, perShow = perPage * pages;
  static const _pics = 'https://s4.anilist.co/file/anilistcdn/character/';

  static const _site = 'https://alexgodly.github.io/VALOWISH/data/tcg/ani';

  /// AniList answers 30 questions a minute: one every 2.2 seconds at most.
  static const gap = Duration(milliseconds: 2200);
  static const _fresh = Duration(days: 14);

  DateTime _last = DateTime(2000);
  DateTime _wait = DateTime(2000);
  Future<void> _turn = Future.value();
  http.Client client = http.Client();

  static String _key(String game) => 'tcg.ani.3.$game';
  static int showId(String game) => int.tryParse(game.substring(kAnimeStart.length)) ?? 0;

  Map? _saved(String game) {
    try {
      final j = jsonDecode(BigStore.instance.getString(_key(game)) ?? '');
      return j is Map ? j : null;
    } catch (_) {
      return null;
    }
  }

  /// The saved characters of a show, and whether they are recent.
  (List<AnimeCharacter>, bool)? saved(String game) {
    final j = _saved(game), l = _rows(j?['rows']);
    final at = DateTime.tryParse('${j?['at']}');
    return l.isEmpty ? null : (l, at != null && DateTime.now().difference(at) < _fresh);
  }

  /// Whether AniList has more characters of a show than the saved ones.
  bool hasMore(String game) => _saved(game)?['more'] == true;

  /// How many of a show's first characters every device has: what packs that are
  /// the same everywhere are made from.
  int head(String game) => (_saved(game)?['head'] as num?)?.toInt() ?? perShow;

  static List<AnimeCharacter> _rows(Object? l) => [
        for (final r in (l as List? ?? const []).whereType<List>())
          if (r.length > 2) (id: (r[0] as num).toInt(), name: '${r[1]}', picture: '${r[2]}'.startsWith('https') ? '${r[2]}' : '$_pics${r[2]}'),
      ];

  Future<void> _save(String game, List<AnimeCharacter> l, {required int page, required int head, required bool more, bool renew = false}) => BigStore.instance.setString(
      _key(game),
      jsonEncode({
        'at': renew ? DateTime.now().toIso8601String() : _saved(game)?['at'] ?? DateTime.now().toIso8601String(),
        'page': page,
        'head': head,
        if (more) 'more': true,
        'rows': [for (final c in l) [c.id, c.name, c.picture.startsWith(_pics) ? c.picture.substring(_pics.length) : c.picture]],
      }));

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

  static const _fields = 'pageInfo{hasNextPage}nodes{id name{full} image{large}}';
  static String _ask8(String game, int from) => 'm${showId(game)}:Media(id:${showId(game)},type:ANIME){${[for (var p = from; p < from + pages; p++) 'p$p:characters(sort:[FAVOURITES_DESC],page:$p,perPage:$perPage){$_fields}'].join(' ')}}';

  /// The characters of 8 pages starting at [from], and whether there are more.
  static (List<AnimeCharacter>, bool) _pages(Map? media, int from) {
    final out = <int, AnimeCharacter>{};
    for (var p = from; p < from + pages; p++) {
      for (final c in _read((media?['p$p'] as Map?)?['nodes'])) {
        out.putIfAbsent(c.id, () => c);
      }
    }
    return (out.values.toList(), ((media?['p${from + pages - 1}'] as Map?)?['pageInfo'] as Map?)?['hasNextPage'] == true);
  }

  /// The first [perShow] characters of up to [perRequest] shows with one
  /// question. The ones already here that aren't in them stay at the end.
  Future<Map<String, List<AnimeCharacter>>> shows(List<String> games) async {
    final l = games.take(perRequest).toList();
    final j = await _ask('{${[for (final g in l) _ask8(g, 1)].join(' ')}}');
    final out = <String, List<AnimeCharacter>>{};
    for (final g in l) {
      var (now, more) = _pages(j?['m${showId(g)}'] as Map?, 1);
      if (now.isEmpty) continue;
      if (more) {
        final rest = await _rest(g);
        if (rest.isNotEmpty) {
          final first = {for (final c in now) c.id};
          now = [...now, for (final c in rest) if (!first.contains(c.id)) c];
          more = false;
        }
      }
      final have = {for (final c in now) c.id}, was = _saved(g), page = (was?['page'] as num?)?.toInt() ?? 0;
      final all = [...now, for (final c in _rows(was?['rows'])) if (!have.contains(c.id)) c];
      out[g] = all;
      await _save(g, all, page: page > pages ? page : pages, head: now.length, more: more && (page <= pages || was?['more'] == true), renew: true);
    }
    return out;
  }

  /// The characters after the first [perShow], from the website's file.
  Future<List<AnimeCharacter>> _rest(String game) async {
    try {
      final r = await client.get(Uri.parse('$_site/${showId(game)}.json')).timeout(const Duration(seconds: 15));
      return r.statusCode == 200 ? _rows((jsonDecode(utf8.decode(r.bodyBytes)) as Map)['rows']) : const [];
    } catch (_) {
      return const [];
    }
  }

  /// The next [perShow] characters of a show with more than that. Null when it
  /// has no more, or AniList can't answer now.
  Future<List<AnimeCharacter>?> next(String game) async {
    final was = _saved(game);
    if (was == null || was['more'] != true) return null;
    final from = ((was['page'] as num?)?.toInt() ?? pages) + 1;
    final j = await _ask('{${_ask8(game, from)}}');
    if (j == null) return null;
    final (got, more) = _pages(j['m${showId(game)}'] as Map?, from);
    final have = _rows(was['rows']), ids = {for (final c in have) c.id};
    final all = [...have, for (final c in got) if (!ids.contains(c.id)) c];
    await _save(game, all, page: from + pages - 1, head: head(game), more: more);
    return all;
  }

  /// Characters with [name] in any anime: the shows they are in and themselves.
  Future<List<(String, AnimeCharacter)>> find(String name) async {
    final j = await _ask('{Page(perPage:25){characters(search:${jsonEncode(name)},sort:[SEARCH_MATCH,FAVOURITES_DESC]){id name{full} image{large} media(type:ANIME,perPage:10,sort:[POPULARITY_DESC]){nodes{id}}}}}');
    return [
      for (final n in ((j?['Page'] as Map?)?['characters'] as List? ?? const []).whereType<Map>())
        for (final c in _read([n]))
          for (final m in ((n['media'] as Map?)?['nodes'] as List? ?? const []).whereType<Map>()) ('$kAnimeStart${m['id']}', c),
    ];
  }

  /// Characters of a show that aren't in its list (any more), added to it.
  Future<List<AnimeCharacter>?> more(String game, List<int> ids) async {
    final j = await _ask('{Page(perPage:50){characters(id_in:[${ids.take(50).join(',')}]){id name{full} image{large}}}}');
    final found = _read((j?['Page'] as Map?)?['characters']);
    final have = saved(game)?.$1 ?? const <AnimeCharacter>[];
    final add = [for (final c in found) if (!have.any((x) => x.id == c.id)) c];
    if (add.isEmpty) return null;
    final all = [...have, ...add], was = _saved(game);
    await _save(game, all, page: (was?['page'] as num?)?.toInt() ?? 0, head: head(game), more: was?['more'] == true);
    return all;
  }

  /// A show as a card game's list, like the files on the website.
  static Map asGame(String show, List<AnimeCharacter> l) => {
        'sets': [[0, show]],
        'rarities': const [['Common', 1], ['Uncommon', 2], ['Rare', 3], ['Very rare', 4], ['Ultra rare', 5], ['Secret', 6]],
        'cards': [for (final (i, c) in l.indexed) ['${c.id}', c.name, 0, animeTier(i) - 1, '', c.picture]],
      };
}
