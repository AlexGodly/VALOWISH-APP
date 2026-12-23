// 11.0: your public tracker.gg profile, as an optional source for the Stats tab.
// tracker.gg has no public API for apps, so VALOWISH opens your profile page in a
// browser view on this device (you can pass tracker.gg's browser check there) and
// reads the numbers the page itself loads. Kept on this device per Riot account.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One tracker.gg number: "K/D Ratio" "1.12", top 34%.
class TrackerStat {
  TrackerStat(this.key, this.name, this.value, this.display, this.percentile, this.category, this.icon);
  final String key, name, display, category, icon;
  final double? value, percentile;
  /// "Top 12%" from tracker.gg's percentile (higher is better).
  String get top => percentile == null ? '' : 'Top ${(100 - percentile!).clamp(0.1, 100).toStringAsFixed(percentile! > 99 ? 1 : 0)}%';
}

/// A tracker.gg section: the season overview, an agent, a map, a weapon…
class TrackerSegment {
  TrackerSegment(this.type, this.name, this.image, this.playlist, this.season, this.stats);
  final String type, name, image, playlist, season;
  final List<TrackerStat> stats;
  TrackerStat? stat(String key) => stats.where((s) => s.key == key).firstOrNull;
}

class TrackerProfile {
  TrackerProfile(this.riotId, this.at, this.segments, this.raw);
  final String riotId;
  final DateTime at;
  final List<TrackerSegment> segments;
  final Map raw;

  Iterable<TrackerSegment> of(String type) => segments.where((s) => s.type == type);

  static TrackerProfile parse(String riotId, Map j, DateTime at) {
    final data = (j['data'] as Map?) ?? const {};
    final segs = <TrackerSegment>[];
    for (final s in (data['segments'] as List? ?? const []).whereType<Map>()) {
      final attr = (s['attributes'] as Map?) ?? const {};
      final meta = (s['metadata'] as Map?) ?? const {};
      final stats = <TrackerStat>[];
      for (final e in ((s['stats'] as Map?) ?? const {}).entries) {
        final v = e.value;
        if (v is! Map) continue;
        final m = (v['metadata'] as Map?) ?? const {};
        stats.add(TrackerStat(
          '${e.key}',
          '${v['displayName'] ?? e.key}',
          (v['value'] as num?)?.toDouble(),
          '${v['displayValue'] ?? v['value'] ?? ''}',
          (v['percentile'] as num?)?.toDouble(),
          '${v['displayCategory'] ?? ''}',
          '${m['iconUrl'] ?? ''}',
        ));
      }
      segs.add(TrackerSegment('${s['type'] ?? ''}', '${meta['name'] ?? attr['key'] ?? ''}', '${meta['imageUrl'] ?? ''}',
          '${attr['playlist'] ?? ''}', '${attr['season'] ?? ''}', stats));
    }
    return TrackerProfile(riotId, at, segs, j);
  }
}

class TrackerGg extends ChangeNotifier {
  TrackerGg._();
  static final TrackerGg instance = TrackerGg._();

  final Map<String, TrackerProfile> _profiles = {};

  static String profileUrl(String riotId) => 'https://tracker.gg/valorant/profile/riot/${Uri.encodeComponent(riotId)}/overview';
  static String apiUrl(String riotId) => 'https://api.tracker.gg/api/v2/valorant/standard/profile/riot/${Uri.encodeComponent(riotId)}?source=web';

  TrackerProfile? profile(String puuid) => _profiles[puuid];

  Future<void> restore(String puuid, String riotId) async {
    if (_profiles.containsKey(puuid)) return;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('tracker.profile.$puuid');
      if (raw == null) return;
      final j = jsonDecode(raw) as Map;
      _profiles[puuid] = TrackerProfile.parse(riotId, j['j'] as Map, DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()));
      notifyListeners();
    } catch (_) {}
  }

  /// Keeps what the tracker.gg page gave. Returns an error to show, or null.
  Future<String?> save(String puuid, String riotId, String body) async {
    Map j;
    try {
      j = jsonDecode(body) as Map;
    } catch (_) {
      return 'tracker.gg didn\'t send stats. Try again in a moment.';
    }
    final errors = j['errors'] as List?;
    if (errors != null && errors.isNotEmpty) {
      final m = '${(errors.first as Map?)?['message'] ?? ''}';
      if (m.toLowerCase().contains('private')) return 'Your tracker.gg profile is private. Sign in on tracker.gg with this Riot account to make it public.';
      return m.isEmpty ? 'tracker.gg couldn\'t find this profile.' : m;
    }
    final at = DateTime.now();
    final prof = TrackerProfile.parse(riotId, j, at);
    if (prof.segments.isEmpty) return 'tracker.gg has no stats for $riotId yet.';
    _profiles[puuid] = prof;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('tracker.profile.$puuid', jsonEncode({'at': at.millisecondsSinceEpoch, 'j': j}));
    } catch (_) {}
    notifyListeners();
    return null;
  }

  Future<void> forget(String puuid) async {
    _profiles.remove(puuid);
    final p = await SharedPreferences.getInstance();
    await p.remove('tracker.profile.$puuid');
    notifyListeners();
  }
}
