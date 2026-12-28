// VALOWISH 36.0: people by name. Every place that shows someone asks here: the
// name they chose (their username without the @ when they have none) and their
// picture. Everyone on a screen is asked for in one call and kept for ten minutes.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'json_util.dart';

const kNameLength = 24;

/// Why a name can't be used, or null when it can.
String? nameProblem(String v) {
  final n = cleanName(v);
  if (n.length > kNameLength) return 'Up to $kNameLength characters.';
  final plain = n.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
  if (RegExp(r'(valowish|^admin|admin$|administrator|moderator|riotgames)').hasMatch(plain)) return 'That name is reserved. Pick another one.';
  return null;
}

String cleanName(String v) => v.replaceAll(RegExp('[\u0000-\u001f\u007f\u200b-\u200f\u202a-\u202e\u2060-\u206f]'), '').trim();

String cleanUser(String u) => u.toLowerCase().replaceFirst('@', '').trim();

class People extends ChangeNotifier {
  People._();
  static final People instance = People._();

  final Map<String, ({String name, String pfp, String badge, DateTime at})> _known = {};
  final Set<String> _wanted = {}, _asking = {};
  final Map<String, DateTime> _failed = {};
  Timer? _soon;

  /// Tests answer for the server here.
  @visibleForTesting
  Future<Map> Function(List<String> names)? ask;

  String _me = '', _myName = '';
  void me(String username, String name) {
    final u = cleanUser(username);
    if (u == _me && name == _myName) return;
    _me = u;
    _myName = name;
    scheduleMicrotask(notifyListeners);
  }

  /// The name to show: chosen, or the username as it is.
  String name(String username) {
    final u = cleanUser(username);
    if (u.isEmpty) return '';
    if (u == _me) return _myName.isEmpty ? u : _myName;
    _need(u);
    final n = _known[u]?.name ?? '';
    return n.isEmpty ? u : n;
  }

  String pfp(String username) {
    final u = cleanUser(username);
    _need(u);
    return _known[u]?.pfp ?? '';
  }

  /// 39.0: the badge they show next to their name ('' for none).
  String badge(String username) {
    final u = cleanUser(username);
    _need(u);
    return _known[u]?.badge ?? '';
  }

  /// Something that came with a list (friends, a profile): no need to ask.
  void learn(String username, {String? name, String? pfp, String? badge}) {
    final u = cleanUser(username);
    if (u.isEmpty) return;
    final old = _known[u];
    _known[u] = (name: name ?? old?.name ?? '', pfp: pfp ?? old?.pfp ?? '', badge: badge ?? old?.badge ?? '', at: DateTime.now());
  }

  void _need(String u) {
    if (u.isEmpty || _asking.contains(u) || !RegExp(r'^[a-z0-9_.]{3,20}$').hasMatch(u)) return;
    final k = _known[u];
    if (k != null && DateTime.now().difference(k.at).inMinutes < 10) return;
    final f = _failed[u];
    if (f != null && DateTime.now().difference(f).inSeconds < 60) return;
    _wanted.add(u);
    _soon ??= Timer(const Duration(milliseconds: 60), _go);
  }

  Future<void> _go() async {
    _soon = null;
    final l = _wanted.take(80).toList();
    _wanted.removeAll(l);
    _asking.addAll(l);
    if (_wanted.isNotEmpty) _soon = Timer(const Duration(milliseconds: 60), _go);
    try {
      final r = asMap(ask != null ? await ask!(l) : await Supabase.instance.client.rpc('vw_people', params: {'names': l}));
      final now = DateTime.now();
      for (final u in l) {
        final x = asMap(r[u]);
        _known[u] = (name: '${x['n'] ?? ''}', pfp: '${x['p'] ?? ''}', badge: '${x['b'] ?? ''}', at: now);
      }
      notifyListeners();
    } catch (_) {
      for (final u in l) {
        _failed[u] = DateTime.now();
      }
    }
    _asking.removeAll(l);
  }

  @visibleForTesting
  void forget() {
    _known.clear();
    _failed.clear();
    _me = _myName = '';
  }
}


/// The name to show for a username.
String nameOf(Object? username) {
  final u = '${username ?? ''}';
  // 41.0: a bot in Multiplayer always says so.
  if (u.startsWith('bot:') && u.length > 4) return '${u[4].toUpperCase()}${u.substring(5)} (bot)';
  return People.instance.name(u);
}
