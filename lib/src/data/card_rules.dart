// VALOWISH 43.0: what admins set about cards for everyone: banned cards, how a
// picture is cropped, VALOWISH's own card games, and special drops. One small
// answer from the server, asked for again only after an admin changed it.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'big_store.dart';
import 'json_util.dart';
import 'tcg_book.dart';

/// The part of a card's picture that is shown: [x], [y] (-1 to 1, where it is
/// looked at) and [zoom] (1 to 4).
///
/// 43.1: [turn] is how many quarter turns it makes, [side] an upright (false) or
/// sideways (true) frame, or null for the picture's own. [free]: saved since
/// 43.1, where x and y move the picture also without a zoom.
class CardCrop {
  const CardCrop({this.x = 0, this.y = 0, this.zoom = 1, this.turn = 0, this.side, this.free = true});
  factory CardCrop.of(Map b) => CardCrop(
        x: ((b['x'] as num?) ?? 0).toDouble(),
        y: ((b['y'] as num?) ?? 0).toDouble(),
        zoom: ((b['zoom'] as num?) ?? 1).toDouble().clamp(0.5, 5).toDouble(),
        turn: ((b['turn'] as num?) ?? 0).toInt() % 4,
        side: b['side'] is bool ? b['side'] as bool : null,
        free: b['v'] == 2,
      );
  final double x, y, zoom;
  final int turn;
  final bool? side;
  final bool free;

  CardCrop copy({double? x, double? y, double? zoom, int? turn}) => CardCrop(x: x ?? this.x, y: y ?? this.y, zoom: zoom ?? this.zoom, turn: turn ?? this.turn, side: side, free: free);
  CardCrop frame(bool? s) => CardCrop(x: x, y: y, zoom: zoom, turn: turn, side: s, free: free);

  /// The picture itself is as it was (only the frame can differ).
  bool get untouched => turn == 0 && (zoom - 1).abs() < 0.01 && x.abs() < 0.005 && y.abs() < 0.005;
  bool get plain => untouched && side == null;

  Map<String, dynamic> get body => {'v': 2, 'x': x, 'y': y, 'zoom': zoom, if (turn != 0) 'turn': turn, if (side != null) 'side': side};
}

/// One line of a special drop: a card and how likely it is.
typedef DropCard = ({String id, double weight, int tier});

/// A special drop an admin made.
class SpecialDrop {
  SpecialDrop(this.id, this.body);
  final String id;
  final Map body;

  String get name => '${body['name'] ?? ''}'.trim().isEmpty ? 'Special drop' : '${body['name']}';
  String get about => '${body['about'] ?? ''}';

  /// 'pack' (several cards), 'single', 'case', 'crate' or 'jackpot'.
  String get kind => '${body['kind'] ?? 'pack'}';
  String get picture => '${body['pic'] ?? ''}';
  int get price => (body['price'] as num?)?.toInt() ?? 0;
  int get per => kind == 'pack' ? ((body['per'] as num?)?.toInt() ?? 5).clamp(1, 10) : 1;
  DateTime? get start => DateTime.tryParse('${body['start'] ?? ''}')?.toUtc();
  DateTime? get end => DateTime.tryParse('${body['end'] ?? ''}')?.toUtc();

  /// How many times each player can open it (0: as often as they like).
  int get limit => (body['limit'] as num?)?.toInt() ?? 0;

  /// Off: you only get cards you don't have yet.
  bool get duplicates => body['dupes'] != false;

  /// Free, Luck, key and ticket tokens work on it.
  bool get tokens => body['tokens'] != false;

  bool get off => body['off'] == true;
  bool liveAt(DateTime t) => !off && !(start?.isAfter(t) ?? false) && !(end?.isBefore(t) ?? false);
  bool get live => liveAt(DateTime.now().toUtc());
  bool get soon => !off && (start?.isAfter(DateTime.now().toUtc()) ?? false);

  List<DropCard> get cards => [
        for (final x in asList(body['cards']))
          if (x is Map && '${x['id'] ?? ''}'.isNotEmpty) (id: '${x['id']}', weight: ((x['w'] as num?) ?? 1).toDouble(), tier: (x['t'] as num?)?.toInt() ?? 12),
      ];
}

class CardRules extends ChangeNotifier {
  CardRules._();
  static final CardRules instance = CardRules._();

  /// Goes up with every change, for what is worked out from it.
  int version = 0;
  Set<String> _banned = const {};
  Map<String, CardCrop> _crops = const {};
  List<SpecialDrop> drops = const [];
  Map<String, Map> games = const {};
  Map<String, Map> cards = const {};
  String _have = '';
  bool _busy = false;

  bool banned(String id) => _banned.contains(id);
  Set<String> get bannedCards => _banned;
  CardCrop? crop(String id) => _crops[id];
  List<String> get cropped => _crops.keys.toList();
  List<SpecialDrop> get live => [for (final x in drops) if (x.live || x.soon) x];

  @visibleForTesting
  void setForTest(List<Map> items) => _read(items);

  void _read(List items) {
    final ban = <String>{}, crop = <String, CardCrop>{}, drop = <SpecialDrop>[], own = <String, Map>{}, card = <String, Map>{};
    for (final x in items.whereType<Map>()) {
      final id = '${x['id'] ?? ''}', body = asMap(x['body']);
      switch ('${x['kind']}') {
        case 'ban':
          ban.add(id);
        case 'crop':
          crop[id] = CardCrop.of(body);
        case 'drop':
          drop.add(SpecialDrop(id, body));
        case 'game':
          own[id] = body;
        case 'card':
          card[id] = body;
      }
    }
    _banned = ban;
    _crops = crop;
    drops = drop;
    games = own;
    cards = card;
    version++;
    // VALOWISH's own card games are card games like the others.
    TcgBook.instance.setCustom({
      for (final g in own.entries)
        g.key: {
          ...g.value,
          'rarities': kOwnRarities,
          'sets': const [],
          'cards': [
            for (final c in card.entries)
              if ('${c.value['game']}' == g.key) [c.key, '${c.value['name'] ?? ''}', -1, (((c.value['tier'] as num?)?.toInt() ?? 1) - 1).clamp(0, 5), '', '${c.value['pic'] ?? ''}'],
          ],
        },
    });
    notifyListeners();
  }

  static const kOwnRarities = [['Common', 1], ['Uncommon', 2], ['Rare', 3], ['Very rare', 4], ['Ultra rare', 5], ['Secret', 6]];

  /// The saved copy at once; the server only when [stamp] (from the app's
  /// settings) says an admin changed something.
  Future<void> load(String stamp, {bool force = false}) async {
    final store = BigStore.instance;
    if (_have.isEmpty) {
      try {
        final j = jsonDecode(store.getString('card.rules') ?? '');
        if (j is Map) {
          _have = '${j['stamp']}';
          _read(asList(j['items']));
        }
      } catch (_) {}
    }
    if (_busy || (!force && (stamp.isEmpty || stamp == _have))) return;
    _busy = true;
    try {
      final r = await Supabase.instance.client.rpc('vw_content');
      _have = stamp;
      _read(asList(r));
      await store.setString('card.rules', jsonEncode({'stamp': stamp, 'items': r}));
    } catch (_) {
      // Tried again at the next start.
    } finally {
      _busy = false;
    }
  }
}
