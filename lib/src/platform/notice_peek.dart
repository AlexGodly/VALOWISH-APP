// VALOWISH 35.0: Android, while the app is closed: the background service asks
// "anything new?" about every five minutes with a key that can do nothing else,
// and shows each new thing once. Nothing is taken: it waits for you in the app.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../data/json_util.dart';
import 'chat_watch.dart';
import 'notifications.dart';

DateTime? _asked;

/// The new things in an answer of vw_peek: kind, id, title and line.
List<(String, String, String, String)> peekWords(Map r, {Set<String> seen = const {}, Set<String> off = const {}}) {
  final out = <(String, String, String, String)>[];
  void add(String kind, String id, String title, String body) {
    if (!seen.contains(id) && !off.contains(kind)) out.add((kind, id, title, body));
  }

  // 36.0: by name, or the username when there is none.
  String who(Map x) => '${x['name'] ?? ''}'.isNotEmpty ? '${x['name']}' : '${x['from'] ?? ''}';

  for (final x in asList(r['inbox'])) {
    if (x is! Map) continue;
    final t = '${x['t'] ?? ''}', note = '${x['note'] ?? ''}', from = who(x);
    final coins = (x['coins'] as num?)?.toInt() ?? 0;
    final id = 'i${x['id']}';
    if (t == 'party') {
      // An invite is only worth a sound for ten minutes.
      final at = DateTime.tryParse('${x['at'] ?? ''}');
      if (at != null && DateTime.now().difference(at).inMinutes < 10) add('party', id, '$from invites you to play', '${x['title'] ?? ''}');
    } else if (t == 'party_no') {
      continue;
    } else if (note.startsWith('Sold')) {
      add('sold', id, from.isEmpty ? 'Your card was sold' : '$from bought your card', 'You got $coins WishCoins');
    } else if (note.startsWith('Gift from')) {
      add('gift', id, from.isEmpty ? 'You got a gift' : 'A gift from $from', coins > 0 ? '$coins WishCoins' : 'Open VALOWISH to see it');
    } else {
      add('trade', id, note.contains('accepted') ? 'Your trade was accepted' : 'An answer to your trade', from.isEmpty ? '' : '$from');
    }
  }
  for (final x in asList(r['trades'])) {
    if (x is Map) add('trade', 't${x['id']}', '${who(x)} offers you a trade', 'Open VALOWISH to answer');
  }
  for (final x in asList(r['friends'])) {
    if (x is Map) add('friend', 'f${x['from']}', '${who(x)} wants to be friends', 'Open VALOWISH to answer');
  }
  for (final x in asList(r['casts'])) {
    if (x is Map) add('drop', 'c${x['id']}', '${x['title']}', '${x['body'] ?? ''}');
  }
  return out;
}

Future<void> peekNotices() async {
  if (ChatWatch.instance.appVisible) return;
  final now = DateTime.now();
  if (_asked != null && now.difference(_asked!).inSeconds < 230) return;
  _asked = now;
  try {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final key = p.getString('notice.peek') ?? '';
    if (key.isEmpty) return;
    final r = await http
        .post(Uri.parse('$kSupabaseUrl/rest/v1/rpc/vw_peek'), headers: {'apikey': kSupabaseKey, 'content-type': 'application/json'}, body: jsonEncode({'k': key}))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return;
    final j = jsonDecode(r.body);
    if (j is! Map) return;
    final first = !p.containsKey('notice.seen');
    final seen = {...?p.getStringList('notice.seen')};
    final off = (p.getString('notice.off') ?? '').split(',').toSet();
    final fresh = peekWords(j, seen: seen);
    if (fresh.isEmpty && !first) return;
    await p.setStringList('notice.seen', [for (final x in fresh) x.$2, ...seen].take(80).toList());
    // The first look only learns what is already there.
    if (first) return;
    for (final (kind, id, title, body) in fresh.take(4)) {
      if (!off.contains(kind)) await AppNotifications.instance.showMini(kind, id.hashCode & 0xffff, title, body);
    }
  } catch (_) {}
}
