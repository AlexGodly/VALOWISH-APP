// 12.0: Playbook (strats) and your lineups, synced with your VALOWISH account.
// Positions are 0–1 on the map's minimap, so a plan looks the same on any screen.

import 'dart:convert';

import 'app_data.dart';
import 'json_util.dart';

double _d(Object? v, [double d = 0]) => v is num ? v.toDouble() : double.tryParse('$v') ?? d;

/// One thing on the map in one step.
class PlanItem {
  PlanItem({
    required this.id,
    required this.kind,
    this.x = 0.5,
    this.y = 0.5,
    this.team = 'ally',
    this.ref = '',
    this.label = '',
    this.text = '',
    this.color = 0xFFFF4655,
    this.size = 1,
    this.angle = 0,
    this.points = const [],
    this.dashed = false,
    this.arrow = false,
  });

  /// Same id across steps = the same thing (it moves when you play the plan).
  final String id;
  /// agent, ability, tool, text, image, draw
  final String kind;
  double x, y, size, angle;
  String team, ref, label, text;
  int color;
  List<(double, double)> points;
  bool dashed, arrow;

  PlanItem copy() => PlanItem(
        id: id,
        kind: kind,
        x: x,
        y: y,
        team: team,
        ref: ref,
        label: label,
        text: text,
        color: color,
        size: size,
        angle: angle,
        points: [...points],
        dashed: dashed,
        arrow: arrow,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'k': kind,
        'x': double.parse(x.toStringAsFixed(4)),
        'y': double.parse(y.toStringAsFixed(4)),
        if (team != 'ally') 't': team,
        if (ref.isNotEmpty) 'r': ref,
        if (label.isNotEmpty) 'l': label,
        if (text.isNotEmpty) 'tx': text,
        if (color != 0xFFFF4655) 'c': color,
        if (size != 1) 's': size,
        if (angle != 0) 'a': angle,
        if (points.isNotEmpty) 'p': [for (final (a, b) in points) [double.parse(a.toStringAsFixed(4)), double.parse(b.toStringAsFixed(4))]],
        if (dashed) 'd': true,
        if (arrow) 'ar': true,
      };

  static PlanItem fromJson(Map j) => PlanItem(
        id: '${j['id'] ?? DateTime.now().microsecondsSinceEpoch}',
        kind: '${j['k'] ?? 'tool'}',
        x: _d(j['x'], 0.5),
        y: _d(j['y'], 0.5),
        team: '${j['t'] ?? 'ally'}',
        ref: '${j['r'] ?? ''}',
        label: '${j['l'] ?? ''}',
        text: '${j['tx'] ?? ''}',
        color: (j['c'] as num?)?.toInt() ?? 0xFFFF4655,
        size: _d(j['s'], 1),
        angle: _d(j['a']),
        points: [for (final p in (j['p'] as List? ?? const [])) if (p is List && p.length == 2) (_d(p[0]), _d(p[1]))],
        dashed: j['d'] == true,
        arrow: j['ar'] == true,
      );
}

class Plan {
  Plan({required this.id, required this.name, required this.map, this.side = 'attack', this.folder = '', required this.steps, required this.created, required this.updated});
  final String id;
  String name, map, side, folder;
  List<List<PlanItem>> steps;
  final int created;
  int updated;

  Plan copy() => Plan(id: id, name: name, map: map, side: side, folder: folder, steps: [for (final s in steps) [for (final i in s) i.copy()]], created: created, updated: updated);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'map': map,
        'side': side,
        if (folder.isNotEmpty) 'folder': folder,
        'steps': [for (final s in steps) [for (final i in s) i.toJson()]],
        'created': created,
        'updated': updated,
      };

  static Plan? fromJson(Object? o) {
    final j = asMap(o);
    if (j['id'] == null) return null;
    final steps = [
      for (final s in (j['steps'] as List? ?? const []))
        if (s is List) [for (final i in s) if (i is Map) PlanItem.fromJson(i)],
    ];
    return Plan(
      id: '${j['id']}',
      name: '${j['name'] ?? 'Plan'}',
      map: '${j['map'] ?? ''}',
      side: '${j['side'] ?? 'attack'}',
      folder: '${j['folder'] ?? ''}',
      steps: steps.isEmpty ? [[]] : steps,
      created: (j['created'] as num?)?.toInt() ?? 0,
      updated: (j['updated'] as num?)?.toInt() ?? 0,
    );
  }

  /// A plan as text you can paste into VALOWISH (share without any server).
  String get shareCode => 'VWPLAN:${base64Url.encode(utf8.encode(jsonEncode(toJson())))}';

  /// 13.0.1: a link that opens the plan in the web app (or imports it in the app).
  String get shareLink => 'https://alexgodly.github.io/VALOWISH/app/?plan=${Uri.encodeQueryComponent(shareCode.substring(7))}';

  static Plan? fromShareCode(String t) {
    final l = RegExp(r'[?&]plan=([^&\s]+)').firstMatch(t);
    if (l != null) t = 'VWPLAN:${Uri.decodeQueryComponent(l[1]!)}';
    final m = RegExp(r'VWPLAN:([A-Za-z0-9_\-=]+)').firstMatch(t);
    if (m == null) return null;
    try {
      final p = fromJson(jsonDecode(utf8.decode(base64Url.decode(m[1]!))));
      if (p == null) return null;
      final now = DateTime.now().millisecondsSinceEpoch;
      return Plan(id: '$now', name: p.name, map: p.map, side: p.side, steps: p.steps, created: now, updated: now);
    } catch (_) {
      return null;
    }
  }
}

class Playbook {
  Playbook(this.data);
  final AppData data;

  List<Plan> get plans => [for (final o in (data.root['playbook'] as List? ?? const [])) Plan.fromJson(o)].whereType<Plan>().toList();
  List<String> get folders => [for (final o in (data.root['playbookFolders'] as List? ?? const [])) '$o'];

  void save(Plan p) {
    p.updated = DateTime.now().millisecondsSinceEpoch;
    final list = plans;
    final i = list.indexWhere((x) => x.id == p.id);
    if (i >= 0) {
      list[i] = p;
    } else {
      list.insert(0, p);
    }
    data.root['playbook'] = [for (final x in list) x.toJson()];
    data.save();
  }

  void remove(String id) {
    data.root['playbook'] = [for (final x in plans) if (x.id != id) x.toJson()];
    data.save();
  }

  void setFolders(List<String> f) {
    data.root['playbookFolders'] = f;
    data.save();
  }
}

// ------------------------------------------------------------------ lineups

class Lineup {
  Lineup({
    required this.id,
    required this.map,
    required this.agent,
    required this.ability,
    required this.title,
    this.side = 'attack',
    this.difficulty = 1,
    this.notes = '',
    this.links = const [],
    this.from = (0.5, 0.6),
    this.to = (0.5, 0.4),
    this.favorite = false,
    required this.created,
    this.status = 'saved',
    this.tags = const [],
    this.reviewed = 0,
    this.place = '',
  });
  final String id;
  String map, agent, ability, title, side, notes;
  /// 13.0: notebook — 'saved', 'learning' or 'mastered'; your own tags; when you last reviewed it.
  String status;
  List<String> tags;
  int reviewed;
  /// 13.0.1: where on the map, in your words (A site, Mid, B main…).
  String place;
  int difficulty;
  List<String> links;
  (double, double) from, to;
  bool favorite;
  final int created;

  Map<String, dynamic> toJson() => {
        'id': id,
        'map': map,
        'agent': agent,
        'ability': ability,
        'title': title,
        'side': side,
        'difficulty': difficulty,
        if (notes.isNotEmpty) 'notes': notes,
        if (links.isNotEmpty) 'links': links,
        'from': [from.$1, from.$2],
        'to': [to.$1, to.$2],
        if (favorite) 'fav': true,
        'created': created,
        if (status != 'saved') 'status': status,
        if (tags.isNotEmpty) 'tags': tags,
        if (reviewed > 0) 'reviewed': reviewed,
        if (place.isNotEmpty) 'place': place,
      };

  static Lineup? fromJson(Object? o) {
    final j = asMap(o);
    if (j['id'] == null) return null;
    (double, double) pt(Object? p, (double, double) d) => p is List && p.length == 2 ? (_d(p[0]), _d(p[1])) : d;
    return Lineup(
      id: '${j['id']}',
      map: '${j['map'] ?? ''}',
      agent: '${j['agent'] ?? ''}',
      ability: '${j['ability'] ?? ''}',
      title: '${j['title'] ?? 'Lineup'}',
      side: '${j['side'] ?? 'attack'}',
      difficulty: (j['difficulty'] as num?)?.toInt() ?? 1,
      notes: '${j['notes'] ?? ''}',
      links: [for (final l in (j['links'] as List? ?? const [])) '$l'],
      from: pt(j['from'], (0.5, 0.6)),
      to: pt(j['to'], (0.5, 0.4)),
      favorite: j['fav'] == true,
      created: (j['created'] as num?)?.toInt() ?? 0,
      status: const ['learning', 'mastered'].contains(j['status']) ? '${j['status']}' : 'saved',
      tags: [for (final t in (j['tags'] as List? ?? const [])) '$t'],
      reviewed: (j['reviewed'] as num?)?.toInt() ?? 0,
      place: '${j['place'] ?? ''}',
    );
  }

  String get shareCode => 'VWLINEUP:${base64Url.encode(utf8.encode(jsonEncode(toJson())))}';

  String get shareLink => 'https://alexgodly.github.io/VALOWISH/app/?lineup=${Uri.encodeQueryComponent(shareCode.substring(9))}';

  static Lineup? fromShareCode(String t) {
    final l = RegExp(r'[?&]lineup=([^&\s]+)').firstMatch(t);
    if (l != null) t = 'VWLINEUP:${Uri.decodeQueryComponent(l[1]!)}';
    final m = RegExp(r'VWLINEUP:([A-Za-z0-9_\-=]+)').firstMatch(t);
    if (m == null) return null;
    try {
      final l = fromJson(jsonDecode(utf8.decode(base64Url.decode(m[1]!))));
      if (l == null) return null;
      final now = DateTime.now().millisecondsSinceEpoch;
      return Lineup(id: '$now', map: l.map, agent: l.agent, ability: l.ability, title: l.title, side: l.side, difficulty: l.difficulty, notes: l.notes, links: l.links, from: l.from, to: l.to, created: now, tags: l.tags, place: l.place);
    } catch (_) {
      return null;
    }
  }
}

class Lineups {
  Lineups(this.data);
  final AppData data;

  List<Lineup> get all => [for (final o in (data.root['lineups'] as List? ?? const [])) Lineup.fromJson(o)].whereType<Lineup>().toList();

  void save(Lineup l) {
    final list = all;
    final i = list.indexWhere((x) => x.id == l.id);
    if (i >= 0) {
      list[i] = l;
    } else {
      list.insert(0, l);
    }
    data.root['lineups'] = [for (final x in list) x.toJson()];
    data.save();
  }

  void remove(String id) {
    data.root['lineups'] = [for (final x in all) if (x.id != id) x.toJson()];
    data.save();
  }
}
