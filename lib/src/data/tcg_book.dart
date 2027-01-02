// 14.2: other card games in Minigames (Pokémon, Magic, Yu-Gi-Oh!, One Piece…).
// Each game's card list is a small file on the VALOWISH website, refreshed every
// week from public sources (tcgcsv.com for the TCGplayer catalog, and Riot's
// Data Dragon for Legends of Runeterra). A game is only downloaded when a player
// turns it on. Cards become Items with ids `tcg:<game>:<card>` and kind
// `tcg:<game>`, so the shop, packs and collection treat them like any card.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'dart:io' show File;
import 'dart:typed_data';

import 'anime_book.dart';
import 'big_store.dart';
import 'catalog.dart';

const kTcgBase = 'https://alexgodly.github.io/VALOWISH/data/tcg';

class TcgGameInfo {
  const TcgGameInfo(this.id, this.name, this.color, {this.cards = 100000});
  final String id, name;
  final int color;
  /// How many cards it has (from the website's index; the first 17 are big).
  final int cards;

  /// 43.1: an anime show, under the one Anime heading.
  bool get anime => isAnime(id);
}

/// 24.0: every card game: the first 17, then the collections the website's
/// weekly job lists in data/tcg/index.json (107 more). Their card lists only
/// download when a player picks them, a pack needs them, or a card is shown.
List<TcgGameInfo> get kTcgGames => TcgBook.instance.allGames;

/// Games big enough for packs, singles, cases, crates and drops.
List<TcgGameInfo> get kPackTcgGames => [for (final g in kTcgGames) if (g.cards >= 150) g];

/// The first 17 card games, built in.
const kBaseTcgGames = [
  TcgGameInfo('pokemon', 'Pokémon TCG', 0xFFFFCB05),
  TcgGameInfo('digimon', 'Digimon Card Game', 0xFFF37021),
  TcgGameInfo('yugioh', 'Yu-Gi-Oh! TCG', 0xFFC08A3E),
  TcgGameInfo('mtg', 'Magic: The Gathering', 0xFFC3602D),
  TcgGameInfo('dbs', 'Dragon Ball Super Card Game', 0xFFF7941D),
  TcgGameInfo('onepiece', 'One Piece Card Game', 0xFFD7261E),
  TcgGameInfo('lor', 'Legends of Runeterra', 0xFFC89B3C),
  TcgGameInfo('shadowverse', 'Shadowverse Evolve', 0xFF7A5CD6),
  TcgGameInfo('lorcana', 'Disney Lorcana', 0xFF5B8BD9),
  TcgGameInfo('cookierun', 'CookieRun: Braverse', 0xFFE8A34A),
  TcgGameInfo('unionarena', 'Union Arena', 0xFFE2364B),
  TcgGameInfo('universus', 'UniVersus', 0xFF2F9AD7),
  TcgGameInfo('fftcg', 'Final Fantasy TCG', 0xFF5AA6E0),
  TcgGameInfo('gundam', 'Gundam Card Game', 0xFF3B6FD8),
  TcgGameInfo('riftbound', 'Riftbound', 0xFF1FA79A),
  TcgGameInfo('palworld', 'Palworld Card Game', 0xFF38B6E8),
  TcgGameInfo('cyberpunk', 'Cyberpunk TCG', 0xFFF3E600),
];

TcgGameInfo? tcgGame(String id) => TcgBook.instance.info(id);

/// The game of a card or kind id ('tcg:pokemon:123' / 'tcg:pokemon' → 'pokemon').
String tcgGameOf(String id) => id.startsWith('tcg:') ? id.split(':')[1] : '';

/// WishCoin price per rarity tier (1 common … 6 the rarest prints). Cheaper than
/// most weapon skins, like accessories, and the rarest close to an Ultra skin.
/// 17.0: card-game cards are priced by rarity, and rare ones are expensive.
const kTcgTierCoins = {1: 500, 2: 1000, 3: 2000, 4: 4000, 5: 8000, 6: 15000};

/// One column of text for thousands of cards: a single piece of text and where
/// each card's part starts, instead of an object for every card.
class _Texts {
  _Texts(Iterable<String> l) : this._(l.toList());
  _Texts._(List<String> l)
      : text = l.join(),
        at = Uint32List(l.length + 1) {
    for (var i = 0, n = 0; i < l.length; i++) {
      n += l[i].length;
      at[i + 1] = n;
    }
  }
  final String text;
  final Uint32List at;
  String operator [](int i) => text.substring(at[i], at[i + 1]);
  bool blank(int i) => at[i] == at[i + 1];
}

/// 39.1: a card game's list, packed. With every card game on that is 370,000
/// cards, which used to be an object, a list and three texts each and took a
/// good part of a phone's memory. Made away from the screen, so nothing stutters.
class PackedCards {
  factory PackedCards(Map j) {
    final rows = (j['cards'] as List? ?? const []).whereType<List>().toList();
    String own(List r) => r.length > 5 ? '${r[5]}'.replaceFirst('http://', 'https://') : '';
    final ids = [for (final r in rows) '${r[0]}'], lower = [for (final x in ids) x.toLowerCase()], owns = [for (final r in rows) own(r)];
    final img = '${j['img'] ?? ''}';
    final order = Uint32List.fromList([for (var i = 0; i < rows.length; i++) i]
      ..sort((a, b) {
        final c = lower[a].compareTo(lower[b]);
        return c != 0 ? c : a.compareTo(b);
      }));
    final deal = [for (final i in order) if (owns[i] != 'none' && (owns[i].isNotEmpty || img.isNotEmpty)) i];
    // The same order unless codes have capital letters.
    if (Iterable<int>.generate(ids.length).any((i) => ids[i] != lower[i])) deal.sort((a, b) => ids[a].compareTo(ids[b]));
    return PackedCards._(
      sets: [for (final s in (j['sets'] as List? ?? const []).whereType<List>()) '${s.length > 1 ? s[1] : ''}'],
      rarities: [for (final r in (j['rarities'] as List? ?? const []).whereType<List>()) ('${r.isNotEmpty ? r[0] : ''}', r.length > 1 ? (r[1] as num).toInt() : 3)],
      img: img,
      thumb: '${j['thumb'] ?? ''}',
      ids: _Texts(ids),
      names: _Texts([for (final r in rows) r.length > 1 ? '${r[1]}' : '']),
      numbers: _Texts([for (final r in rows) r.length > 4 ? '${r[4]}' : '']),
      own: _Texts(owns),
      set: Int32List.fromList([for (final r in rows) r.length > 2 ? (r[2] as num).toInt() : -1]),
      rarity: Int32List.fromList([for (final r in rows) r.length > 3 ? (r[3] as num).toInt() : -1]),
      find: order,
      dealt: Uint32List.fromList(deal),
    );
  }
  PackedCards._({required this.sets, required this.rarities, required this.img, required this.thumb, required this.ids, required this.names, required this.numbers, required this.own, required this.set, required this.rarity, required this.find, required this.dealt});
  final List<String> sets;
  final List<(String, int)> rarities;
  final String img, thumb;
  // ignore: library_private_types_in_public_api
  final _Texts ids, names, numbers, own;
  final Int32List set, rarity;

  /// The cards in the order of their ids in lower case, to look one up.
  final Uint32List find;

  /// The cards packs can hold (with a picture), in the order of their ids.
  final Uint32List dealt;
  int get length => set.length;
}

PackedCards _unpack(String body) => PackedCards(jsonDecode(body) as Map);

class TcgGame {
  TcgGame(TcgGameInfo info, Map j) : this.packed(info, PackedCards(j));
  TcgGame.packed(this.info, this._c);
  final TcgGameInfo info;
  final PackedCards _c;

  final Map<String, Item> _items = {};

  List<String> get sets => _c.sets;
  List<(String, int)> get rarities => _c.rarities;
  List<int> get dealt => _c.dealt;
  int get length => _c.length;

  String idAt(int i) => 'tcg:${info.id}:${_c.ids[i]}';

  int tierAt(int i) {
    final r = _c.rarity[i];
    return r >= 0 && r < rarities.length ? rarities[r].$2 : 3;
  }

  /// Packs and stores only deal cards that have a picture.
  bool pictured(int i) => _c.own[i] != 'none';

  /// A card, kept for later (owned cards, stores, packs).
  Item itemAt(int i) => _items.putIfAbsent(idAt(i), () => make(i));

  /// A card made fresh and not kept: for long lists (16.0) so only the cards
  /// on screen live in memory.
  Item make(int i) {
    final id = idAt(i);
    return _items[id] ?? () {
      final code = _c.ids[i], own = _c.own[i];
      // 34.0: a print with no picture anywhere: the app draws the card itself.
      final none = own == 'none';
      // 41.0: Marvel Snap's pictures have wide empty margins: only the card itself.
      final snap = own.contains('marvelsnapzone.com');
      final big = none ? '' : snap ? snapPicture(own) : own.isNotEmpty ? own : _c.img.replaceAll('{id}', code);
      // Cards with their own picture (Legends of Runeterra) are big files: grids
      // use a 400px copy from the free wsrv.nl image service.
      // AniList's pictures are small already.
      final light = own.contains('anilist.co/');
      final small = none ? '' : light ? big : own.startsWith('https://wsrv.nl/') ? own.replaceFirst('&w=800', '&w=400') : snap ? snapPicture(own, width: 400) : own.isNotEmpty ? 'https://wsrv.nl/?url=${Uri.encodeComponent(own.split('#').first)}&w=400&output=webp' : (_c.thumb.isEmpty ? big : _c.thumb.replaceAll('{id}', code));
      return Item(
        id: id,
        kind: 'tcg:${info.id}',
        name: nameAt(i),
        tierName: rarityAt(i),
        // icon: the full card picture; small: a lighter one for grids.
        icon: big,
        small: small,
        theme: setAt(i),
        weapon: _c.numbers[i],
      );
    }();
  }

  String nameAt(int i) => _c.names[i];
  String setAt(int i) {
    final s = _c.set[i];
    return s >= 0 && s < sets.length ? sets[s] : '';
  }

  String rarityAt(int i) {
    final r = _c.rarity[i];
    final t = r >= 0 && r < rarities.length ? rarities[r].$1 : '';
    return t == 'None' ? 'Common' : t;
  }

  /// Where a card is, by its id. 24.0.1: pictures are saved in lower case and
  /// card codes may not be, so an id in other letters finds it too.
  int? indexOf(String id) {
    final k = _found[id];
    if (k != null) return k;
    final i = _look(id);
    if (i != null) _found[id] = i;
    return i;
  }

  /// The cards looked up before (the ones you own, stores and packs).
  final Map<String, int> _found = {};

  int? _look(String id) {
    final head = 'tcg:${info.id}:';
    if (id.length < head.length || id.substring(0, head.length).toLowerCase() != head.toLowerCase()) return null;
    final code = id.substring(head.length), low = code.toLowerCase();
    var a = 0, b = length;
    while (a < b) {
      final m = (a + b) >> 1;
      _c.ids[_c.find[m]].toLowerCase().compareTo(low) <= 0 ? a = m + 1 : b = m;
    }
    // The last one with these letters; the exact code first.
    int? any;
    for (var k = a - 1; k >= 0; k--) {
      final x = _c.ids[_c.find[k]];
      if (x.toLowerCase() != low) break;
      if (x == code) return _c.find[k];
      any ??= _c.find[k];
    }
    return any;
  }

  /// Every card of the game, made fresh (not kept).
  List<Item> get all => [for (var i = 0; i < length; i++) make(i)];
  List<String> get setNames => sets;
  List<String> get rarityNames => [for (final r in rarities) r.$1];
}

class TcgBook extends ChangeNotifier {
  TcgBook._();
  static final TcgBook instance = TcgBook._();

  final Map<String, TcgGame> games = {};
  final Set<String> _loading = {};
  final Set<String> failed = {};

  bool loaded(String id) => games.containsKey(id);

  // ---------------------------------------------------------------- 43.0 the mix

  /// A light taste of every card game (some 120 cards of each), so the shop can
  /// deal from all of them without downloading every list. Another handful
  /// every 2 months, the same for every player.
  static const kMixes = 6;
  static int mixSlot([DateTime? at]) {
    final t = (at ?? DateTime.now()).toUtc();
    return ((t.year * 12 + t.month - 1) ~/ 2) % kMixes;
  }

  final List<Map<String, TcgGame>?> _mixes = List.filled(kMixes, null);
  final Map<int, Future<void>> _mixBusy = {};
  final Set<int> _mixFailed = {};

  /// The admins' own card games (43.0), dealt like every other one.
  Map<String, TcgGame> _custom = const {};

  /// This period's handful of every card game.
  Map<String, TcgGame> get mix => _mixNow ??= {
        ...?_mixes[mixSlot()],
        ..._custom,
        for (final g in animeNow) if (_animeHeads[g] ?? games[g] case final x? when x.dealt.isNotEmpty) g: x,
      };
  Map<String, TcgGame>? _mixNow;

  // ---------------------------------------------------------------- 43.1 anime

  List<TcgGameInfo> _shows = const [];
  Map<String, String> _animeCovers = const {};
  Map<String, int> _animeSince = const {};
  bool _animeFailed = false, _animeRead = false;

  /// 45.0: the first characters of the shows that have more than AniList gives
  /// at once, so what the shop deals doesn't change when the rest comes.
  final Map<String, TcgGame> _animeHeads = {};
  Future<void>? _animeBusy;

  /// Every anime show, the best known first.
  List<TcgGameInfo> get shows => _shows;

  /// A show's poster, for its packs.
  String animeCover(String game) => _animeCovers[game] ?? '';

  /// The shows the shop deals from these 2 months: 20 of them, so about one
  /// card game card in five is an anime character.
  static const kAnimeDealt = 20;
  List<String> get animeNow {
    if (_shows.isEmpty) return const [];
    if (_animeNow != null && _animeNow!.$1 == mixSlot()) return _animeNow!.$2;
    // Shows added during these 2 months are dealt from the next ones, so the
    // shop doesn't change when the list grows.
    final t = DateTime.now().toUtc(), now = (t.year * 12 + t.month - 1) ~/ 2;
    final l = [for (final s in _shows) if (_animeSince[s.id] != now) s.id]..sort();
    l.shuffle(math.Random(now * 7919 + 43));
    _animeNow = (mixSlot(), l.take(kAnimeDealt).toList());
    return _animeNow!.$2;
  }

  (int, List<String>)? _animeNow;

  /// The shop waits for these, so what it deals doesn't change a moment later.
  bool get animeReady => _animeFailed || (_animeRead && animeNow.every(games.containsKey));

  void _readShows(Map j) {
    final cover = '${j['cover'] ?? ''}';
    final l = (j['shows'] as List? ?? const []).whereType<List>().where((r) => r.length > 3 && r[0] is num).toList();
    if (l.isEmpty) return;
    _shows = [for (final r in l) TcgGameInfo('$kAnimeStart${r[0]}', '${r[1]}', _hex('${r[2]}'), cards: 0)];
    _animeCovers = {for (final r in l) '$kAnimeStart${r[0]}': '$cover${r[3]}'};
    _animeSince = {for (final r in l) if (r.length > 4 && r[4] is num) '$kAnimeStart${r[0]}': (r[4] as num).toInt()};
    _animeNow = null;
    _byId = null;
    _mixNow = null;
    _animeRead = true;
  }

  @visibleForTesting
  void setShows(Map j) => _readShows(j);

  /// The list of shows (saved for 4 days), then the characters of the ones in
  /// the shop now.
  Future<void> ensureAnime() => _animeBusy ??= _loadAnime().whenComplete(() {
        _animeBusy = null;
        notifyListeners();
      });

  Future<void> _loadShows() async {
    if (_animeRead) return;
    final store = BigStore.instance, was = store.getString('tcg.anime');
    final at = was == null || was.length < 12 ? null : DateTime.tryParse(was.substring(0, 10));
    String? body = at != null && DateTime.now().difference(at).inDays < 4 ? was!.substring(11) : null;
    if (body == null) {
      try {
        final r = await http.get(Uri.parse('$kTcgBase/anime.json')).timeout(const Duration(seconds: 12));
        if (r.statusCode == 200) {
          body = utf8.decode(r.bodyBytes);
          await store.setString('tcg.anime', '${DateTime.now().toIso8601String().substring(0, 10)}|$body');
        }
      } catch (_) {}
      body ??= was != null && was.length > 12 ? was.substring(11) : null;
    }
    try {
      if (body != null) _readShows(jsonDecode(body) as Map);
    } catch (_) {}
  }

  Future<void> _loadAnime() async {
    await _loadShows();
    if (!_animeRead) {
      _animeFailed = true;
      return;
    }
    await _loadAnimeGames(animeNow);
    _animeFailed = !animeNow.every(games.containsKey);
  }

  /// Saved shows at once, the others a few per request.
  Future<void> _loadAnimeGames(List<String> ids) async {
    final ask = <String>[];
    var known = false;
    void put(String g, List<AnimeCharacter> l) {
      final i = tcgGame(g);
      if (i == null || l.isEmpty) return;
      _putShow(i, l);
      failed.remove(g);
      _mixNow = null;
    }

    for (final g in ids) {
      if (games.containsKey(g)) continue;
      final s = AnimeApi.instance.saved(g);
      if (s != null) {
        put(g, s.$1);
        known = true;
      }
      if (s == null || !s.$2) ask.add(g);
    }
    if (known) notifyListeners();
    for (var i = 0; i < ask.length; i += AnimeApi.perRequest) {
      final part = ask.skip(i).take(AnimeApi.perRequest).toList(), got = await AnimeApi.instance.shows(part);
      // A list that was only getting old is used from the next start, so the
      // shop doesn't change while someone looks at it.
      got.forEach((g, l) {
        if (!games.containsKey(g)) put(g, l);
      });
      for (final g in part) {
        if (!games.containsKey(g)) failed.add(g);
      }
      if (got.isEmpty) break;
    }
  }

  /// Owned characters that left their show's list are asked for by themselves.
  final Set<String> _askedMore = {};
  Future<void> _moreAnime(Iterable<String> ids) async {
    final by = <String, List<int>>{};
    for (final id in ids) {
      final g = tcgGameOf(id);
      if (!isAnime(g) || !loaded(g) || knows(id) || !_askedMore.add(id)) continue;
      final n = int.tryParse(id.split(':').last);
      if (n != null) (by[g] ??= []).add(n);
    }
    for (final e in by.entries) {
      final l = await AnimeApi.instance.more(e.key, e.value), i = tcgGame(e.key);
      if (l == null || i == null) continue;
      _putShow(i, l);
      notifyListeners();
    }
  }

  void _putShow(TcgGameInfo i, List<AnimeCharacter> l) {
    final head = AnimeApi.instance.head(i.id);
    games[i.id] = TcgGame(i, AnimeApi.asGame(i.name, l));
    if (l.length > head) _animeHeads[i.id] ??= TcgGame(i, AnimeApi.asGame(i.name, l.take(head).toList()));
    _mixNow = null;
  }

  /// 45.0: every character of a show. Nearly all shows are whole at once; the
  /// biggest ones take a few questions more, a couple of seconds each.
  final Map<String, Future<void>> _wholeBusy = {};
  Future<void> whole(String id) => _wholeBusy[id] ??= _whole(id).whenComplete(() => _wholeBusy.remove(id));
  Future<void> _whole(String id) async {
    if (!isAnime(id) || !await bring(id)) return;
    final i = tcgGame(id);
    for (var k = 0; k < 12 && i != null && AnimeApi.instance.hasMore(id); k++) {
      final l = await AnimeApi.instance.next(id);
      if (l == null) break;
      _putShow(i, l);
      notifyListeners();
    }
  }

  /// More characters of a show are on their way.
  bool growing(String id) => _wholeBusy.containsKey(id) && loaded(id);

  /// Characters with this name in every show of the list, also the ones that
  /// aren't here yet.
  Future<List<String>> findAnime(String name) async {
    await _loadShows();
    final out = <String>[];
    final by = <String, List<int>>{};
    for (final (g, c) in await AnimeApi.instance.find(name)) {
      if (tcgGame(g) == null) continue;
      out.add('tcg:$g:${c.id}');
      (by[g] ??= []).add(c.id);
    }
    for (final g in by.keys.take(10)) {
      await bring(g);
    }
    await _moreAnime(out);
    notifyListeners();
    return [for (final id in out) if (knows(id)) id];
  }

  /// Known, or not reachable right now (the shop then deals VALORANT only).
  bool get mixReady => _mixes[mixSlot()] != null && (!wantAnime || animeReady);

  /// 43.1: whether the shop needs the anime shows too (off in Settings: no).
  bool wantAnime = true;
  bool get mixFailed => _mixFailed.contains(mixSlot());

  /// Cards of a game to deal from: its whole list when it's here.
  TcgGame? dealt(String id) => games[id] ?? mix[id];

  /// 43.1: card games added in the middle of these 2 months: in your own shop
  /// already, and in the places every player shares from the next months.
  final Map<int, Set<String>> _later = {};
  bool isLater(String game) => _later[mixSlot()]?.contains(game) ?? false;

  void _readMix(int slot, Map j) {
    final later = j['later'] as Map? ?? const {};
    _later[slot] = {for (final k in later.keys) '$k'};
    _mixes[slot] = {
      for (final e in {...(j['games'] as Map? ?? const {}), ...later}.entries)
        if (tcgGame('${e.key}') case final info? when e.value is Map) info.id: TcgGame(info, e.value as Map),
    };
    _mixNow = null;
  }

  @visibleForTesting
  void setMix(Map j, {int? slot}) {
    _animeFailed = !_animeRead;
    _readMix(slot ?? mixSlot(), j);
  }

  Future<void> ensureMix([int? which]) {
    final slot = which ?? mixSlot();
    final anime = slot == mixSlot() && wantAnime && !animeReady;
    if (_mixes[slot] != null) return anime ? ensureAnime() : Future.value();
    final cards = _mixBusy[slot] ??= _loadMix(slot).whenComplete(() => _mixBusy.remove(slot));
    return anime ? Future.wait([cards, ensureAnime()]) : cards;
  }

  Future<void> _loadMix(int slot) async {
    if (!indexReady) await loadIndex();
    final key = 'tcg.mix.$slot', store = BigStore.instance;
    String? body;
    try {
      // The start of the saved text is the day it was downloaded.
      final saved = store.getString(key);
      if (saved != null && saved.length > 11) {
        final at = DateTime.tryParse(saved.substring(0, 10));
        if (at != null && DateTime.now().difference(at).inDays < 4) body = saved.substring(11);
      }
      if (body == null) {
        final r = await http.get(Uri.parse('$kTcgBase/mix/$slot.json'));
        if (r.statusCode == 200) {
          body = utf8.decode(r.bodyBytes);
          await store.setString(key, '${DateTime.now().toIso8601String().substring(0, 10)}|$body');
        } else if (saved != null && saved.length > 11) {
          body = saved.substring(11);
        }
      }
    } catch (_) {
      final saved = store.getString(key);
      if (saved != null && saved.length > 11) body = saved.substring(11);
    }
    try {
      if (body != null) _readMix(slot, jsonDecode(body) as Map);
    } catch (_) {}
    _mixes[slot] == null ? _mixFailed.add(slot) : _mixFailed.remove(slot);
    notifyListeners();
  }

  /// Is this card's name and picture known on this device?
  bool knows(String id) => !id.startsWith('tcg:') || item(id) != null;

  /// Brings the names and pictures of these cards: the light files first, a
  /// game's whole list only when none of them has the card.
  Future<void> ensureCards(Iterable<String> ids) async {
    bool gap() => ids.any((id) => !knows(id));
    if (!gap()) return;
    final now = mixSlot();
    for (var k = 0; k < kMixes && gap(); k++) {
      final slot = (now - k + kMixes) % kMixes;
      if (_mixes[slot] == null && !_mixFailed.contains(slot)) await ensureMix(slot);
    }
    final need = {for (final id in ids) if (!knows(id)) tcgGameOf(id)};
    if (need.any(isAnime)) await _loadShows();
    for (final g in need) {
      if (!loaded(g)) unawaited(ensure(g));
    }
    if (need.any((g) => isAnime(g) && loaded(g))) unawaited(_moreAnime(ids.toList()));
  }

  /// The admins' card games: {id: {name, color, rarities, cards}}.
  void setCustom(Map<String, Map> own) {
    for (final id in _custom.keys) {
      games.remove(id);
    }
    _extra = [for (final g in _extra) if (!g.id.startsWith('own-')) g];
    final infos = [for (final e in own.entries) TcgGameInfo(e.key, '${e.value['name'] ?? 'Card game'}', _hex('${e.value['color'] ?? ''}'), cards: (e.value['cards'] as List? ?? const []).length)];
    _ownInfos = infos;
    _extra = [..._extra, ...infos];
    _all = null;
    _byId = null;
    _custom = {for (final i in infos) if (i.cards > 0) i.id: TcgGame(i, own[i.id]!)};
    games.addAll(_custom);
    _mixNow = null;
    notifyListeners();
  }

  List<TcgGameInfo> _ownInfos = const [];
  bool loading(String id) => _loading.contains(id);

  // ---------------------------------------------------------------- 24.0 index

  List<TcgGameInfo> _extra = const [];
  List<TcgGameInfo>? _all;
  Map<String, TcgGameInfo>? _byId;
  bool indexReady = false;

  List<TcgGameInfo> get allGames => _all ??= [...kBaseTcgGames, ..._extra];
  TcgGameInfo? info(String id) => (_byId ??= {for (final g in allGames) g.id: g, for (final g in _shows) g.id: g})[id];

  static int _hex(String h) {
    final v = int.tryParse(h.replaceFirst('#', ''), radix: 16) ?? 0x888888;
    return 0xFF000000 | v;
  }

  final Map<String, int> _count = {};

  /// How many cards a game has, also before its list is here.
  int count(String id) => games[id]?.length ?? _count[id] ?? (kBaseTcgGames.any((g) => g.id == id) ? 0 : info(id)?.cards ?? 0);

  void _readIndex(Map j) {
    final base = {for (final g in kBaseTcgGames) g.id};
    final l = <TcgGameInfo>[];
    for (final g in (j['games'] as List? ?? const []).whereType<Map>()) {
      final id = '${g['id'] ?? ''}';
      final n = (g['cards'] as num?)?.toInt() ?? 0;
      if (base.contains(id)) _count[id] = n;
      if (id.isEmpty || base.contains(id) || n < 5) continue;
      l.add(TcgGameInfo(id, '${g['name'] ?? id}', _hex('${g['color'] ?? ''}'), cards: n));
    }
    l.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _extra = [...l, ..._ownInfos];
    _all = null;
    _byId = null;
  }

  bool _indexStarted = false;
  void loadIndexOnce() {
    if (_indexStarted) return;
    _indexStarted = true;
    loadIndex();
    unawaited(_loadShows().then((_) => notifyListeners()));
  }

  /// Reads the list of card games: the saved copy first, then the website's.
  Future<void> loadIndex() async {
    _indexStarted = true;
    try {
      final saved = BigStore.instance.getString('tcg.index');
      if (saved != null) {
        final j = jsonDecode(saved);
        if (j is Map) _readIndex(j);
        indexReady = true;
        notifyListeners();
      }
      final r = await http.get(Uri.parse('$kTcgBase/index.json'));
      if (r.statusCode == 200) {
        final body = utf8.decode(r.bodyBytes);
        final j = jsonDecode(body);
        if (j is Map) {
          _readIndex(j);
          await BigStore.instance.setString('tcg.index', body);
        }
      }
    } catch (_) {}
    indexReady = true;
    notifyListeners();
  }

  // One download at a time, so picking many games never stalls the app.
  final List<String> _queue = [];
  bool _busy = false;

  /// Downloads a game's card list (kept on the device for offline use).
  /// Loads a game's cards and waits for them (false: it couldn't be loaded).
  Future<bool> bring(String id) async {
    if (loaded(id)) return true;
    failed.remove(id);
    final done = Completer<bool>();
    void look() {
      if (!done.isCompleted && (loaded(id) || failed.contains(id))) done.complete(loaded(id));
    }

    addListener(look);
    unawaited(ensure(id));
    try {
      return await done.future.timeout(const Duration(seconds: 40), onTimeout: () => loaded(id));
    } finally {
      removeListener(look);
    }
  }

  Future<void> ensure(String id) async {
    if (games.containsKey(id) || _loading.contains(id)) return;
    final info = tcgGame(id);
    if (info == null) return;
    _loading.add(id);
    failed.remove(id);
    _queue.add(id);
    notifyListeners();
    if (_busy) return;
    _busy = true;
    while (_queue.isNotEmpty) {
      final id = _queue.removeAt(0);
      if (!isAnime(id)) {
        await _load(id);
        continue;
      }
      // Several shows with one question.
      final l = [id, ..._queue.where(isAnime).take(AnimeApi.perRequest - 1)];
      _queue.removeWhere(l.contains);
      await _loadAnimeGames(l);
      _loading.removeAll(l);
      failed.addAll([for (final g in l) if (!loaded(g)) g]);
      notifyListeners();
    }
    _busy = false;
  }

  Future<void> _load(String id) async {
    final info = tcgGame(id);
    if (info == null) {
      _loading.remove(id);
      return;
    }
    String? body;
    // 40.0: a list read in the last days is used as it is: with every card game
    // on, asking for all of them at each start would be a lot of downloading.
    if (!kIsWeb) {
      try {
        final f = File('${(await getApplicationSupportDirectory()).path}/tcg_$id.json');
        if (await f.exists() && DateTime.now().difference(await f.lastModified()).inDays < 4) body = await f.readAsString();
      } catch (_) {}
    }
    final kept = body != null;
    try {
      if (!kept) {
      final r = await http.get(Uri.parse('$kTcgBase/$id.json'));
      if (r.statusCode == 200) body = utf8.decode(r.bodyBytes);
      }
    } catch (_) {}
    // Apps keep a copy as a file for offline use (the web caches it itself).
    if (!kIsWeb && !kept) {
      try {
        final f = File('${(await getApplicationSupportDirectory()).path}/tcg_$id.json');
        if (body != null) {
          await f.writeAsString(body);
        } else if (await f.exists()) {
          body = await f.readAsString();
        }
      } catch (_) {}
    }
    if (body != null) {
      try {
        games[id] = TcgGame.packed(info, await compute(_unpack, body));
      } catch (_) {}
    }
    if (!games.containsKey(id)) failed.add(id);
    _loading.remove(id);
    notifyListeners();
  }

  /// Where a card is: its game's whole list, or one of the light files.
  (TcgGame, int)? _where(String id) {
    final game = tcgGameOf(id), g = games[game];
    final i = g?.indexOf(id);
    if (g != null && i != null) return (g, i);
    final now = mixSlot();
    for (var k = 0; k < kMixes; k++) {
      final m = _mixes[(now - k + kMixes) % kMixes]?[game], j = m?.indexOf(id);
      if (m != null && j != null) return (m, j);
    }
    return null;
  }

  Item? item(String id) {
    final kept = games[tcgGameOf(id)]?._items[id];
    if (kept != null) return kept;
    final w = _where(id);
    return w?.$1.itemAt(w.$2);
  }

  int tier(String id) {
    final w = _where(id);
    return w == null ? 3 : w.$1.tierAt(w.$2);
  }
}

/// Any card: a VALORANT cosmetic from the catalog, or another game's card.
Item cardItem(Catalog c, String id) {
  if (id.startsWith('tcg:')) {
    return TcgBook.instance.item(id) ?? Item(id: id, kind: 'tcg:${tcgGameOf(id)}', name: 'Card');
  }
  return c.item(id);
}

/// 41.0: a Marvel Snap card cut out of its 1024 px picture (every card sits in the
/// same place on it), enlarged sharply so it stays crisp on big screens.
String snapPicture(String url, {int width = 1080}) =>
    'https://wsrv.nl/?url=${Uri.encodeComponent(url.split('#').first)}&cx=153&cy=22&cw=720&ch=960&precrop&w=$width&output=webp&q=90';

/// The card's own colours as a 16 px picture: stretched, it is a soft backdrop
/// that costs nothing to draw.
String snapGlow(String picture) => picture.replaceFirst(RegExp(r'&cx=.*$'), '&cx=250&cy=250&cw=500&ch=500&precrop&w=16&output=webp');
