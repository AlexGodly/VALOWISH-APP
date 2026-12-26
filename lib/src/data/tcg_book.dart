// 14.2: other card games in Minigames (Pokémon, Magic, Yu-Gi-Oh!, One Piece…).
// Each game's card list is a small file on the VALOWISH website, refreshed every
// week from public sources (tcgcsv.com for the TCGplayer catalog, and Riot's
// Data Dragon for Legends of Runeterra). A game is only downloaded when a player
// turns it on. Cards become Items with ids `tcg:<game>:<card>` and kind
// `tcg:<game>`, so the shop, packs and collection treat them like any card.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'dart:io' show File;

import 'catalog.dart';

const kTcgBase = 'https://alexgodly.github.io/VALOWISH/data/tcg';

class TcgGameInfo {
  const TcgGameInfo(this.id, this.name, this.color);
  final String id, name;
  final int color;
}

/// Every card game, in the order players see them.
const kTcgGames = [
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

TcgGameInfo? tcgGame(String id) => kTcgGames.where((g) => g.id == id).firstOrNull;

/// The game of a card or kind id ('tcg:pokemon:123' / 'tcg:pokemon' → 'pokemon').
String tcgGameOf(String id) => id.startsWith('tcg:') ? id.split(':')[1] : '';

/// WishCoin price per rarity tier (1 common … 6 the rarest prints). Cheaper than
/// most weapon skins, like accessories, and the rarest close to an Ultra skin.
/// 17.0: card-game cards are priced by rarity, and rare ones are expensive.
const kTcgTierCoins = {1: 500, 2: 1000, 3: 2000, 4: 4000, 5: 8000, 6: 15000};

class TcgGame {
  TcgGame(this.info, Map j)
      : sets = [for (final s in (j['sets'] as List? ?? const []).whereType<List>()) '${s.length > 1 ? s[1] : ''}'],
        rarities = [for (final r in (j['rarities'] as List? ?? const []).whereType<List>()) ('${r.isNotEmpty ? r[0] : ''}', r.length > 1 ? (r[1] as num).toInt() : 3)],
        rows = (j['cards'] as List? ?? const []).whereType<List>().toList(),
        img = '${j['img'] ?? ''}',
        thumb = '${j['thumb'] ?? ''}';
  final TcgGameInfo info;
  final List<String> sets;
  final List<(String, int)> rarities;
  final List<List> rows;
  final String img, thumb;

  final Map<String, Item> _items = {};
  Map<String, int>? _index;

  String cardId(List row) => 'tcg:${info.id}:${row[0]}';

  int tierOf(List row) {
    final r = row.length > 3 ? (row[3] as num).toInt() : -1;
    return r >= 0 && r < rarities.length ? rarities[r].$2 : 3;
  }

  /// A card, kept for later (owned cards, stores, packs).
  Item itemAt(int i) => _items.putIfAbsent(cardId(rows[i]), () => make(i));

  /// A card made fresh and not kept: for long lists (16.0) so only the cards
  /// on screen live in memory.
  Item make(int i) {
    final row = rows[i];
    final id = cardId(row);
    return _items[id] ?? () {
      final r = row.length > 3 ? (row[3] as num).toInt() : -1;
      final s = row.length > 2 ? (row[2] as num).toInt() : -1;
      final own = row.length > 5 ? '${row[5]}'.replaceFirst('http://', 'https://') : '';
      final big = own.isNotEmpty ? own : img.replaceAll('{id}', '${row[0]}');
      // Cards with their own picture (Legends of Runeterra) are big files: grids
      // use a 400px copy from the free wsrv.nl image service.
      final small = own.isNotEmpty ? 'https://wsrv.nl/?url=${Uri.encodeComponent(own)}&w=400&output=webp' : (thumb.isEmpty ? big : thumb.replaceAll('{id}', '${row[0]}'));
      return Item(
        id: id,
        kind: 'tcg:${info.id}',
        name: '${row[1]}',
        tierName: r >= 0 && r < rarities.length ? rarities[r].$1 : '',
        // icon: the full card picture; small: a lighter one for grids.
        icon: big,
        small: small,
        theme: s >= 0 && s < sets.length ? sets[s] : '',
        weapon: row.length > 4 ? '${row[4]}' : '',
      );
    }();
  }

  String nameAt(int i) => '${rows[i].length > 1 ? rows[i][1] : ''}';
  String setAt(int i) {
    final s = rows[i].length > 2 ? (rows[i][2] as num).toInt() : -1;
    return s >= 0 && s < sets.length ? sets[s] : '';
  }

  String rarityAt(int i) {
    final r = rows[i].length > 3 ? (rows[i][3] as num).toInt() : -1;
    return r >= 0 && r < rarities.length ? rarities[r].$1 : '';
  }

  int? indexOf(String id) {
    _index ??= {for (var i = 0; i < rows.length; i++) cardId(rows[i]): i};
    return _index![id];
  }

  int get length => rows.length;

  /// Every card of the game, made fresh (not kept).
  List<Item> get all => [for (var i = 0; i < rows.length; i++) make(i)];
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
  bool loading(String id) => _loading.contains(id);

  /// Downloads a game's card list (kept on the device for offline use).
  Future<void> ensure(String id) async {
    if (games.containsKey(id) || _loading.contains(id)) return;
    final info = tcgGame(id);
    if (info == null) return;
    _loading.add(id);
    failed.remove(id);
    notifyListeners();
    String? body;
    try {
      final r = await http.get(Uri.parse('$kTcgBase/$id.json'));
      if (r.statusCode == 200) body = utf8.decode(r.bodyBytes);
    } catch (_) {}
    // Apps keep a copy as a file for offline use (the web caches it itself).
    if (!kIsWeb) {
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
        final j = await compute(jsonDecode, body);
        if (j is Map) games[id] = TcgGame(info, j);
      } catch (_) {}
    }
    if (!games.containsKey(id)) failed.add(id);
    _loading.remove(id);
    notifyListeners();
  }

  Item? item(String id) {
    final g = games[tcgGameOf(id)];
    if (g == null) return null;
    final i = g.indexOf(id);
    return i == null ? null : g.itemAt(i);
  }

  int tier(String id) {
    final g = games[tcgGameOf(id)];
    final i = g?.indexOf(id);
    return g == null || i == null ? 3 : g.tierOf(g.rows[i]);
  }
}

/// Any card: a VALORANT cosmetic from the catalog, or another game's card.
Item cardItem(Catalog c, String id) {
  if (id.startsWith('tcg:')) {
    return TcgBook.instance.item(id) ?? Item(id: id, kind: 'tcg:${tcgGameOf(id)}', name: 'Card');
  }
  return c.item(id);
}
