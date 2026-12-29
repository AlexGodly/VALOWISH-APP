// VALOWISH 42.0: what an account is grinding (battle pass, weekly missions,
// daily checkpoints) and the accessories it owns, in the small form a profile
// keeps: one entry per account, replaced when it changes.
import '../riot/riot_client.dart' show ContractsState;
import '../riot/riot_profile.dart' show MasteryAgent;
import 'catalog.dart';
import 'game_content.dart';

/// One mission of a week, with its state.
class WeekMission {
  WeekMission(this.def, this.progress, this.done);
  final MissionDef def;
  final int progress;
  final bool done;
}

/// A week of the act's weekly missions.
class PassWeek {
  PassWeek(this.number, this.start, this.missions);
  final int number;
  final DateTime start;
  final List<WeekMission> missions;
  bool get locked => start.isAfter(DateTime.now());
  bool get done => !locked && missions.every((m) => m.done);
  int get xp => missions.fold(0, (a, m) => a + m.def.xp);
}

/// Groups the act's weekly missions by the day they unlock. Missions of a past
/// week that Riot no longer lists as active are done (unfinished ones carry over).
List<PassWeek> passWeeks(GameContent content, ContractsState st, DateTime? actStart, DateTime? actEnd) {
  final active = {for (final m in st.missions) m.id.toLowerCase(): m};
  final from = actStart?.subtract(const Duration(days: 1)) ?? actEnd?.subtract(const Duration(days: 90));
  final byDay = <String, List<MissionDef>>{};
  for (final m in content.missions.values) {
    final at = m.activation;
    if (!m.weekly || at == null) continue;
    if (from != null && at.isBefore(from)) continue;
    if (actEnd != null && !at.isBefore(actEnd)) continue;
    final key = '${at.year}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')}';
    byDay.putIfAbsent(key, () => []).add(m);
  }
  final keys = byDay.keys.toList()..sort();
  return [
    for (var i = 0; i < keys.length; i++)
      PassWeek(i + 1, byDay[keys[i]]!.first.activation!, [
        for (final m in byDay[keys[i]]!)
          () {
            final p = active[m.uuid.toLowerCase()];
            final locked = m.activation!.isAfter(DateTime.now());
            return WeekMission(m, p?.progress ?? (locked ? 0 : m.target), !locked && (p == null || p.complete));
          }(),
      ]),
  ];
}

String _day(DateTime t) => t.toUtc().toIso8601String().substring(0, 10);

/// The passes, missions, weeks and checkpoints of one account.
Map<String, dynamic> progressMap(GameContent content, ContractsState cs, List<int>? ticket, ({String actId, String actName, DateTime? actEnd, DateTime? actStart})? act) {
  final now = DateTime.now();
  final passes = <Map<String, dynamic>>[];
  for (final c in cs.contracts) {
    final def = content.contract(c.contractId);
    if (def == null || (def.relationType != 'Season' && def.relationType != 'Event')) continue;
    var left = 0, total = 0;
    for (final (i, l) in def.levels.indexed) {
      total += l.xp;
      if (i >= c.level) left += l.xp;
    }
    left = c.level >= def.levels.length ? 0 : (left - c.xpTowardNext).clamp(0, 1 << 31);
    final current = act != null && def.relationType == 'Season' && def.relationUuid.toLowerCase() == act.actId.toLowerCase();
    passes.add({
      'id': def.uuid.toLowerCase(),
      'name': def.name,
      'level': c.level,
      'levels': def.levels.length,
      'xp': c.xpTowardNext,
      'need': c.level < def.levels.length ? def.levels[c.level].xp : 0,
      'left': left,
      'total': total,
      'event': def.relationType == 'Event',
      if (current) 'now': true,
      if (current && act.actEnd != null) 'ends': act.actEnd!.toUtc().toIso8601String(),
    });
  }
  // The pass of this act first, and only what was touched.
  passes.sort((a, b) => (b['now'] == true ? 1 : 0).compareTo(a['now'] == true ? 1 : 0));
  final weeks = act == null ? const <PassWeek>[] : passWeeks(content, cs, act.actStart, act.actEnd);
  return {
    if (passes.isNotEmpty) 'passes': passes.take(6).toList(),
    'missions': [
      for (final m in cs.missions)
        if (content.missions[m.id.toLowerCase()] case final def?)
          {'title': def.title, 'type': def.weekly ? 'weekly' : 'daily', 'progress': m.progress, 'target': def.target, 'xp': def.xp, 'done': m.complete},
    ],
    'checkpoints': {
      'day': _day(now),
      if (ticket != null) 'm': ticket.take(4).toList(),
      if (cs.weeklyRefill != null) 'refill': cs.weeklyRefill!.toUtc().toIso8601String(),
      // Each week: missions done, how many, its XP, and when a locked one opens.
      if (weeks.isNotEmpty) 'weeks': [for (final w in weeks) [w.missions.where((m) => m.done).length, w.missions.length, w.xp, w.locked ? _day(w.start) : '']],
    },
  };
}

const kExtraKinds = ['sprays', 'playercards', 'buddies', 'flex', 'playertitles', 'agents'];

/// Owned accessories as the first 8 letters of each id, by kind: a whole
/// account fits in a few KB.
Map<String, String> packExtras(Iterable<String> ids) {
  final out = <String, List<String>>{};
  for (final id in ids) {
    final i = id.indexOf(':');
    if (i < 0 || id.length < i + 9) continue;
    final k = id.substring(0, i);
    if (kExtraKinds.contains(k)) out.putIfAbsent(k, () => []).add(id.substring(i + 1, i + 9).toLowerCase());
  }
  return {for (final e in out.entries) e.key: (e.value.toSet().toList()..sort()).join()};
}

/// The accessories of a profile, found in the catalog.
Set<String> unpackExtras(Catalog catalog, Map extras) {
  final out = <String>{};
  for (final k in kExtraKinds) {
    final v = '${extras[k] ?? ''}';
    if (v.length < 8) continue;
    final have = {for (var i = 0; i + 8 <= v.length; i += 8) v.substring(i, i + 8)};
    for (final it in catalog.kind(k)) {
      final u = it.uuid;
      if (u.length >= 8 && have.contains(u.substring(0, 8).toLowerCase())) out.add(it.id);
    }
  }
  return out;
}

/// Agent mastery for a profile: [first 8 letters of the agent, lifetime level,
/// act level, points, last act's level], the most played first.
List<List<Object>> packMastery(List<MasteryAgent> l) => [
      for (final m in ([...l]..sort((a, b) => a.lifetime != b.lifetime ? b.lifetime.compareTo(a.lifetime) : b.points.compareTo(a.points))).take(40))
        if (m.agent.length >= 8 && (m.lifetime > 0 || m.points > 0)) [m.agent.substring(0, 8), m.lifetime, m.act, m.points, m.lastAct],
    ];
