// Riot Messages (4.0.1): VALORANT's in-game mailbox — report feedback,
// penalties and other notices — read and deleted from the phone.
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'riot_client.dart';

class RiotMail {
  RiotMail(this.raw);
  final Map raw;
  String get id => '${raw['mailId'] ?? ''}';
  String get state => '${raw['state'] ?? ''}';
  bool get isNew => state == 'NEW';
  DateTime get at => DateTime.fromMillisecondsSinceEpoch(((raw['createdAt'] as num?) ?? 0).toInt());
  List<String> get tags => [for (final t in (raw['tags'] as List? ?? const [])) '$t'];
  Map get message {
    try {
      final m = jsonDecode('${raw['message'] ?? '{}'}');
      return m is Map ? m : {'text': '$m'};
    } catch (_) {
      return {'text': '${raw['message'] ?? ''}'};
    }
  }

  /// A readable title from the mail's category and tags.
  String get title {
    final c = '${message['category'] ?? message['title'] ?? ''}';
    final t = tags.join(' ');
    if (t.contains('reporter-feedback') || c.isNotEmpty && message['offenderRiotId'] != null) return 'Thanks for your report';
    if (t.contains('penalty') || c.toUpperCase().contains('PENALTY')) return 'Penalty notice';
    if (t.contains('warning')) return 'Warning';
    if ('${message['title'] ?? ''}'.isNotEmpty) return '${message['title']}';
    return c.isEmpty ? 'Message from Riot' : _words(c);
  }

  /// What the mail says, in plain words.
  String get body {
    final m = message;
    if ('${m['body'] ?? m['text'] ?? ''}'.isNotEmpty) return '${m['body'] ?? m['text']}';
    final parts = <String>[];
    if (m['offenderRiotId'] != null) parts.add('A player you reported (${m['offenderRiotId']}) was penalized${m['category'] != null ? ' for ${_words('${m['category']}').toLowerCase()}' : ''}.');
    for (final e in m.entries) {
      if (const {'product', 'recipientType', 'offenderRiotId', 'category'}.contains(e.key) || '${e.value}'.isEmpty) continue;
      parts.add('${_words('${e.key}')}: ${e.value}');
    }
    if (parts.isEmpty && m['category'] != null) parts.add(_words('${m['category']}'));
    return parts.join('\n');
  }

  static String _words(String s) {
    final w = s.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (x) => '${x[1]} ${x[2]}').replaceAll('_', ' ').toLowerCase().trim();
    return w.isEmpty ? w : w[0].toUpperCase() + w.substring(1);
  }
}

class MailboxApi {
  MailboxApi(this.c);
  final RiotClient c;
  static final Map<String, String> _hostFor = {};

  static String _cluster(RiotAccount a) => switch (a.shard) { 'eu' => 'euc1', 'ap' => 'apse1', 'kr' => 'apne1', _ => 'usw2' };

  List<String> _hosts(RiotAccount a) {
    final c = _cluster(a), short = c.replaceAll(RegExp(r'\d'), '');
    return [if (_hostFor[a.puuid] != null) _hostFor[a.puuid]!, 'https://$c-red.pp.sgp.pvp.net', 'https://$short-prod.pp.sgp.pvp.net', 'https://$c-prod.pp.sgp.pvp.net'];
  }

  Future<List<RiotMail>> mails(RiotAccount a) async {
    final h = await c.headersFor(a);
    Object? last;
    for (final host in _hosts(a)) {
      try {
        final r = await http
            .get(Uri.parse('$host/mailbox/v1/${a.puuid}/product/valorant?count=100&includedStates=NEW&includedStates=READ&includedStates=ACKNOWLEDGED'), headers: h)
            .timeout(const Duration(seconds: 12));
        if (r.statusCode == 200) {
          _hostFor[a.puuid] = host;
          final j = jsonDecode(utf8.decode(r.bodyBytes));
          final list = [for (final m in (j is List ? j : (j as Map)['mails'] as List? ?? const []).whereType<Map>()) RiotMail(m)];
          list.sort((x, y) => y.at.compareTo(x.at));
          return list;
        }
        last = 'HTTP ${r.statusCode}';
      } catch (e) {
        last = e;
      }
    }
    throw RiotException('Couldn\'t open your Riot Messages ($last).');
  }

  Future<void> delete(RiotAccount a, RiotMail m) async {
    final host = _hostFor[a.puuid] ?? _hosts(a).first;
    final r = await http.delete(Uri.parse('$host/mailbox/v1/${a.puuid}/mail/${m.id}'), headers: await c.headersFor(a));
    if (r.statusCode >= 300) throw RiotException('Riot answered ${r.statusCode} when deleting the message.');
  }
}
