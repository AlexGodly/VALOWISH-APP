// VALORANT server status: Riot's live issues and maintenance notices per
// region, from Riot's public status feed (the one status.riotgames.com uses).
// Items that leave the feed are kept for 7 days as "recently resolved".
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const kStatusRegions = {'na': 'North America', 'eu': 'Europe', 'ap': 'Asia Pacific', 'kr': 'Korea', 'br': 'Brazil', 'latam': 'Latin America'};
const kRiotStatusPage = 'https://status.riotgames.com/valorant';

class StatusUpdate {
  StatusUpdate(this.text, this.at);
  final String text;
  final DateTime? at;
}

class StatusItem {
  StatusItem({required this.id, required this.kind, required this.title, required this.severity, required this.status,
      required this.updates, required this.created, required this.platforms, this.resolvedAt});
  final String id, kind, title, severity, status;
  final List<StatusUpdate> updates;
  final DateTime? created;
  final List<String> platforms;
  /// When VALOWISH saw it end (it left Riot's feed or was marked complete).
  final DateTime? resolvedAt;

  bool get resolved => resolvedAt != null || status == 'complete';
  bool get maintenance => kind == 'maintenance';

  StatusItem copyWith({DateTime? resolvedAt}) => StatusItem(id: id, kind: kind, title: title, severity: severity, status: status,
      updates: updates, created: created, platforms: platforms, resolvedAt: resolvedAt ?? this.resolvedAt);

  Map<String, dynamic> toJson() => {
        'id': id, 'kind': kind, 'title': title, 'severity': severity, 'status': status, 'created': created?.toIso8601String(),
        'platforms': platforms, 'resolvedAt': resolvedAt?.toIso8601String(),
        'updates': [for (final u in updates) {'text': u.text, 'at': u.at?.toIso8601String()}],
      };

  factory StatusItem.fromJson(Map j) => StatusItem(
        id: '${j['id']}', kind: '${j['kind']}', title: '${j['title']}', severity: '${j['severity'] ?? ''}', status: '${j['status'] ?? ''}',
        created: DateTime.tryParse('${j['created'] ?? ''}'),
        platforms: [for (final p in (j['platforms'] as List? ?? const [])) '$p'],
        resolvedAt: DateTime.tryParse('${j['resolvedAt'] ?? ''}'),
        updates: [for (final u in (j['updates'] as List? ?? const []).whereType<Map>()) StatusUpdate('${u['text']}', DateTime.tryParse('${u['at'] ?? ''}'))],
      );

  /// One entry of Riot's feed ("incidents" or "maintenances").
  static StatusItem fromRiot(Map j, String kind) {
    String pick(List? list, String field) {
      final l = (list ?? const []).whereType<Map>().toList();
      final en = l.firstWhere((x) => '${x['locale']}'.toLowerCase().startsWith('en'), orElse: () => l.isEmpty ? const {} : l.first);
      return '${en[field] ?? ''}'.trim();
    }

    final updates = [
      for (final u in (j['updates'] as List? ?? const []).whereType<Map>())
        if (u['publish'] != false) StatusUpdate(pick(u['translations'] as List?, 'content'), DateTime.tryParse('${u['updated_at'] ?? u['created_at'] ?? ''}')),
    ]..sort((a, b) => (b.at ?? DateTime(0)).compareTo(a.at ?? DateTime(0)));
    return StatusItem(
      id: '$kind-${j['id']}',
      kind: kind,
      title: pick(j['titles'] as List?, 'content'),
      severity: '${j['incident_severity'] ?? ''}',
      status: '${j['maintenance_status'] ?? ''}',
      created: DateTime.tryParse('${j['created_at'] ?? ''}'),
      platforms: [for (final p in (j['platforms'] as List? ?? const [])) '$p'],
      updates: updates,
    );
  }
}

class RegionStatus {
  RegionStatus(this.region, this.current, this.resolved, this.fetchedAt, this.error);
  final String region;
  final List<StatusItem> current, resolved;
  final DateTime? fetchedAt;
  final String? error;
  bool get hasIssue => current.isNotEmpty;
}

class ServerStatus extends ChangeNotifier {
  ServerStatus._();
  static final ServerStatus instance = ServerStatus._();

  final Map<String, RegionStatus> _regions = {};
  final Set<String> _loading = {};
  final Map<String, DateTime> _tried = {};

  RegionStatus? of(String region) => _regions[region];
  bool loading(String region) => _loading.contains(region);
  bool hasIssue(String region) => _regions[region]?.hasIssue ?? false;

  /// Reads the region's feed (at most every 5 minutes unless [force]).
  Future<void> load(String region, {bool force = false}) async {
    region = kStatusRegions.containsKey(region) ? region : 'eu';
    final have = _regions[region];
    final tried = _tried[region];
    // Every 5 minutes at most (also after a failed try), unless refreshed by hand.
    if (!force && tried != null && DateTime.now().difference(tried) < const Duration(minutes: 5)) return;
    if (!_loading.add(region)) return;
    _tried[region] = DateTime.now();
    // Called from build methods: tell listeners only after the first await.
    final prefs = await SharedPreferences.getInstance();
    notifyListeners();
    final key = 'valowish_status_$region';
    final kept = <String, StatusItem>{};
    try {
      for (final j in (jsonDecode(prefs.getString(key) ?? '[]') as List).whereType<Map>()) {
        final it = StatusItem.fromJson(j);
        kept[it.id] = it;
      }
    } catch (_) {}
    try {
      final res = await http.get(Uri.parse('https://valorant.secure.dyn.riotcdn.net/channels/public/x/status/$region.json')).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw 'Riot answered ${res.statusCode}';
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      final live = [
        for (final x in (j['incidents'] as List? ?? const []).whereType<Map>()) StatusItem.fromRiot(x, 'incident'),
        for (final x in (j['maintenances'] as List? ?? const []).whereType<Map>()) StatusItem.fromRiot(x, 'maintenance'),
      ];
      final now = DateTime.now();
      final liveIds = live.map((e) => e.id).toSet();
      final current = <StatusItem>[], resolved = <StatusItem>[];
      for (final it in live) {
        if (it.resolved) {
          resolved.add(it.copyWith(resolvedAt: kept[it.id]?.resolvedAt ?? it.updates.firstOrNull?.at ?? now));
        } else {
          current.add(it);
        }
      }
      // Gone from the feed: resolved. Kept for 7 days.
      for (final it in kept.values) {
        if (liveIds.contains(it.id)) continue;
        final r = it.resolvedAt ?? now;
        if (now.difference(r) < const Duration(days: 7)) resolved.add(it.copyWith(resolvedAt: r));
      }
      int newest(StatusItem a, StatusItem b) => (b.updates.firstOrNull?.at ?? b.created ?? DateTime(0)).compareTo(a.updates.firstOrNull?.at ?? a.created ?? DateTime(0));
      current.sort(newest);
      resolved.sort((a, b) => (b.resolvedAt ?? DateTime(0)).compareTo(a.resolvedAt ?? DateTime(0)));
      _regions[region] = RegionStatus(region, current, resolved, now, null);
      await prefs.setString(key, jsonEncode([for (final x in [...current, ...resolved]) x.toJson()]));
    } catch (e) {
      final cached = kept.values.toList();
      _regions[region] = RegionStatus(region, [for (final x in cached) if (!x.resolved) x], [for (final x in cached) if (x.resolved) x], have?.fetchedAt,
          'Couldn\'t reach Riot\'s status feed${e is String ? ': $e' : ''}.');
    } finally {
      _loading.remove(region);
      notifyListeners();
    }
  }
}
