import 'dart:convert';

/// JSON values exactly as the website would store them: whole numbers as ints
/// (3, not 3.0), maps with string keys, lists as plain lists.
dynamic tidyJson(dynamic v) {
  if (v is double) return (v.isFinite && v == v.roundToDouble()) ? v.toInt() : v;
  if (v is Map) return <String, dynamic>{for (final e in v.entries) e.key.toString(): tidyJson(e.value)};
  if (v is List) return v.map<dynamic>(tidyJson).toList();
  return v;
}

dynamic _stable(dynamic v) {
  if (v is Map) {
    final keys = v.keys.map((k) => k.toString()).toList()..sort();
    return <String, dynamic>{for (final k in keys) k: _stable(v[k])};
  }
  if (v is List) return v.map<dynamic>(_stable).toList();
  if (v is double && v.isFinite && v == v.roundToDouble()) return v.toInt();
  return v;
}

/// Order-independent comparison, the same as the website's sameData().
String stableJson(dynamic v) => jsonEncode(_stable(v));
bool sameData(dynamic a, dynamic b) => stableJson(a) == stableJson(b);

Map<String, dynamic> asMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<String> asIds(dynamic v) {
  if (v is! List) return <String>[];
  final seen = <String>{};
  return [for (final x in v) if (x is String && seen.add(x)) x];
}
List<dynamic> asList(dynamic v) => v is List ? v : const [];
