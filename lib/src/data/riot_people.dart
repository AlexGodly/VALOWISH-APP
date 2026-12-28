// VALOWISH 37.0: which Riot players are on VALOWISH. Everyone in a match is
// asked for in one call and kept for ten minutes. The server only answers for
// people who let their Riot accounts open their profile.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'json_util.dart';

typedef RiotPerson = ({String link, String name, String pfp, String badge});

class RiotPeople extends ChangeNotifier {
  RiotPeople._();
  static final RiotPeople instance = RiotPeople._();

  final Map<String, (RiotPerson?, DateTime)> _known = {};
  final Set<String> _wanted = {}, _asking = {};
  final Map<String, DateTime> _failed = {};
  Timer? _soon;

  /// Players who hid their name in a game you were in: never pointed out.
  final Set<String> hidden = {};

  /// Tests answer for the server here.
  @visibleForTesting
  Future<Map> Function(List<String> ids)? ask;

  RiotPerson? of(String puuid) {
    if (puuid.length != 36 || hidden.contains(puuid)) return null;
    _need(puuid);
    return _known[puuid]?.$1;
  }

  void _need(String id) {
    if (_asking.contains(id)) return;
    final k = _known[id];
    if (k != null && DateTime.now().difference(k.$2).inMinutes < 10) return;
    final f = _failed[id];
    if (f != null && DateTime.now().difference(f).inSeconds < 60) return;
    _wanted.add(id);
    _soon ??= Timer(const Duration(milliseconds: 60), _go);
  }

  Future<void> _go() async {
    _soon = null;
    final l = _wanted.take(60).toList();
    _wanted.removeAll(l);
    _asking.addAll(l);
    if (_wanted.isNotEmpty) _soon = Timer(const Duration(milliseconds: 60), _go);
    try {
      final r = asMap(ask != null ? await ask!(l) : await Supabase.instance.client.rpc('vw_riot_people', params: {'ids': l}));
      final now = DateTime.now();
      for (final id in l) {
        final x = asMap(r[id]);
        _known[id] = (x['l'] == null ? null : (link: '${x['l']}', name: '${x['n'] ?? ''}', pfp: '${x['p'] ?? ''}', badge: '${x['b'] ?? ''}'), now);
      }
      notifyListeners();
    } catch (_) {
      for (final id in l) {
        _failed[id] = DateTime.now();
      }
    }
    _asking.removeAll(l);
  }

  /// Your profile changed: ask again next time.
  void forget() {
    _known.clear();
    _failed.clear();
  }
}
