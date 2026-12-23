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

/// One tracker.gg match: map, mode, result and your numbers (Tracker Score included).
class TrackerMatch {
  TrackerMatch(this.id, this.at, this.map, this.mapImage, this.mode, this.result, this.agentImage, this.stats);
  final String id, map, mapImage, mode, result, agentImage;
  final DateTime? at;
  final List<TrackerStat> stats;
  TrackerStat? stat(String key) => stats.where((s) => s.key == key).firstOrNull;
}

class TrackerProfile {
  TrackerProfile(this.riotId, this.at, this.segments, this.raw, {this.matches = const []});
  final String riotId;
  final DateTime at;
  final List<TrackerSegment> segments;
  final Map raw;
  final List<TrackerMatch> matches;

  Iterable<TrackerSegment> of(String type) => segments.where((s) => s.type == type);

  /// [j] is one profile answer, or {name: answer} for several (profile, segments, matches).
  static TrackerProfile parse(String riotId, Map j, DateTime at) {
    final answers = j.containsKey('data') || j.containsKey('errors') ? {'profile': j} : j;
    final segs = <TrackerSegment>[];
    final matches = <TrackerMatch>[];
    final seen = <String>{};
    for (final ans in answers.values.whereType<Map>()) {
      final data = ans['data'];
      final list = data is List ? data : (data is Map ? (data['segments'] as List? ?? const []) : const []);
      for (final s in list.whereType<Map>()) {
        final attr = (s['attributes'] as Map?) ?? const {};
        final key = '${s['type']}|${attr['key'] ?? attr['season'] ?? attr['playlist'] ?? ''}|${attr['playlist'] ?? ''}';
        if (!seen.add(key)) continue;
        segs.add(_segment(s));
      }
      if (data is Map && data['matches'] is List) {
        for (final m in (data['matches'] as List).whereType<Map>()) {
          final meta = (m['metadata'] as Map?) ?? const {};
          final attr = (m['attributes'] as Map?) ?? const {};
          final mine = ((m['segments'] as List?) ?? const []).whereType<Map>().firstOrNull;
          final mm = (mine?['metadata'] as Map?) ?? const {};
          matches.add(TrackerMatch(
            '${attr['id'] ?? ''}',
            DateTime.tryParse('${meta['timestamp'] ?? ''}'),
            '${meta['mapName'] ?? ''}',
            '${meta['mapImageUrl'] ?? ''}',
            '${meta['modeName'] ?? ''}',
            '${mm['result'] ?? meta['result'] ?? ''}',
            '${mm['agentImageUrl'] ?? ''}',
            mine == null ? const [] : _segment(mine).stats,
          ));
        }
      }
    }
    return TrackerProfile(riotId, at, segs, j, matches: matches);
  }

  static TrackerSegment _segment(Map s) {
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
      return TrackerSegment('${s['type'] ?? ''}', '${meta['name'] ?? attr['key'] ?? ''}', '${meta['imageUrl'] ?? ''}',
          '${attr['playlist'] ?? ''}', '${attr['season'] ?? ''}', stats);
  }
}

class TrackerGg extends ChangeNotifier {
  TrackerGg._();
  static final TrackerGg instance = TrackerGg._();

  /// Per Riot account, mode and act: "puuid|mode|act".
  final Map<String, TrackerProfile> _profiles = {};

  static String _id(String riotId) => Uri.encodeComponent(riotId);
  static String profileUrl(String riotId) => 'https://tracker.gg/valorant/profile/riot/${_id(riotId)}/overview';

  /// What the page asks tracker.gg for, by name: the profile, its sections and the matches.
  static Map<String, String> apiUrls(String riotId, {String mode = '', String act = ''}) {
    final q = [if (mode.isNotEmpty) 'playlist=$mode', if (act.isNotEmpty) 'season=$act', 'source=web'].join('&');
    const base = 'https://api.tracker.gg/api/v2/valorant/standard';
    return {
      'profile': '$base/profile/riot/${_id(riotId)}?$q&forceCollect=true',
      for (final t in const ['season', 'agent', 'map', 'weapon', 'role'])
        t: '$base/profile/riot/${_id(riotId)}/segments/$t?$q',
      'matches': '$base/matches/riot/${_id(riotId)}?${[if (mode.isNotEmpty) 'type=$mode', if (act.isNotEmpty) 'season=$act'].join('&')}',
    };
  }

  static String key(String puuid, String mode, String act) => '$puuid|$mode|$act';
  TrackerProfile? profile(String puuid, {String mode = '', String act = ''}) => _profiles[key(puuid, mode, act)];
  bool connected(String puuid) => _profiles.keys.any((k) => k.startsWith('$puuid|'));

  Future<void> restore(String puuid, String riotId) async {
    if (_profiles.keys.any((k) => k.startsWith('$puuid|'))) return;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('tracker.profiles.$puuid');
      if (raw == null) return;
      final all = jsonDecode(raw) as Map;
      for (final e in all.entries) {
        final j = e.value as Map;
        _profiles['$puuid|${e.key}'] = TrackerProfile.parse(riotId, j['j'] as Map, DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()));
      }
      notifyListeners();
    } catch (_) {}
  }

  /// Keeps what tracker.gg gave for one mode and act. Returns an error to show, or null.
  Future<String?> save(String puuid, String riotId, String body, {String mode = '', String act = ''}) async {
    Map j;
    try {
      j = jsonDecode(body) as Map;
    } catch (_) {
      return 'tracker.gg didn\'t send stats. Try again in a moment.';
    }
    // The profile answer carries tracker.gg's errors (private profile, not found).
    final prof = j['profile'];
    Map? pj;
    try {
      pj = prof is String ? jsonDecode(prof) as Map : prof as Map?;
    } catch (_) {}
    final errors = pj?['errors'] as List?;
    if (errors != null && errors.isNotEmpty) {
      final m = '${(errors.first as Map?)?['message'] ?? ''}';
      if (m.toLowerCase().contains('private')) return 'Your tracker.gg profile is private. Sign in on tracker.gg with this Riot account to make it public.';
      return m.isEmpty ? 'tracker.gg couldn\'t find this profile.' : m;
    }
    final parsed = <String, dynamic>{};
    for (final e in j.entries) {
      try {
        parsed['${e.key}'] = e.value is String ? jsonDecode(e.value as String) : e.value;
      } catch (_) {}
    }
    final at = DateTime.now();
    final p = TrackerProfile.parse(riotId, parsed, at);
    if (p.segments.isEmpty && p.matches.isEmpty) return 'tracker.gg has no stats for $riotId in this mode and act.';
    _profiles[key(puuid, mode, act)] = p;
    try {
      final sp = await SharedPreferences.getInstance();
      final all = <String, dynamic>{};
      for (final e in _profiles.entries) {
        if (!e.key.startsWith('$puuid|')) continue;
        all[e.key.substring(puuid.length + 1)] = {'at': e.value.at.millisecondsSinceEpoch, 'j': e.value.raw};
      }
      await sp.setString('tracker.profiles.$puuid', jsonEncode(all));
    } catch (_) {}
    notifyListeners();
    return null;
  }

  Future<void> forget(String puuid) async {
    _profiles.removeWhere((k, _) => k.startsWith('$puuid|'));
    final p = await SharedPreferences.getInstance();
    await p.remove('tracker.profiles.$puuid');
    notifyListeners();
  }
}
