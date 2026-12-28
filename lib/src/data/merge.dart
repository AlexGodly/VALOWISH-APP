// Three-way merge of two copies of your data, ported from the website
// (merge3 in assets/app.js) so a phone and a browser merge the same way.
import 'json_util.dart';

const Set<String> _membership = {'wishlist', 'owned', 'favorites'};
const Set<String> _byId = {'history', 'loadouts', 'customLists', 'skinCups', 'storeDraws', 'goals', 'buyingPlans', 'purchases', 'bundleReserve', 'strategy.presets', 'notices', 'tabPresets'};

List<String> _mergeMembership(dynamic base, List left, List right) {
  final original = asIds(base).toSet(), a = asIds(left).toSet(), b = asIds(right).toSet();
  final ordered = <String>{...asIds(left), ...asIds(right)};
  return ordered.where((id) => original.contains(id) ? a.contains(id) && b.contains(id) : a.contains(id) || b.contains(id)).toList();
}

List<String> _mergeOrdered(dynamic base, List left, List right, String prefer) {
  final l = asIds(left), r = asIds(right);
  final first = prefer == 'local' ? l : r, second = prefer == 'local' ? r : l;
  final original = asIds(base).toSet(), a = l.toSet(), b = r.toSet();
  return <String>{...first, ...second}.where((id) => !original.contains(id) || (a.contains(id) && b.contains(id))).toList();
}

String _idOf(dynamic x) {
  if (x is Map) {
    final v = x['id'];
    if (v is double && v == v.roundToDouble()) return v.toInt().toString();
    return '$v';
  }
  return 'null';
}

class MergeResult {
  final dynamic value;
  final List<String> conflicts;
  MergeResult(this.value, this.conflicts);
}

const Object _absent = Object();

MergeResult merge3(dynamic base, dynamic left, dynamic right, [String key = '', String prefer = 'remote']) {
  if (sameData(left, right)) return MergeResult(left, const []);
  if (sameData(left, base)) return MergeResult(right, const []);
  if (sameData(right, base)) return MergeResult(left, const []);
  if ((_membership.contains(key) || key.startsWith('bundleContents.')) && left is List && right is List) {
    return MergeResult(_mergeMembership(base, left, right), const []);
  }
  if (_byId.contains(key) && left is List && right is List) {
    final b = <String, dynamic>{for (final x in (base is List ? base : const [])) _idOf(x): x};
    final l = <String, dynamic>{for (final x in left) _idOf(x): x};
    final r = <String, dynamic>{for (final x in right) _idOf(x): x};
    final ids = <String>{...l.keys, ...r.keys};
    final items = <dynamic>[], conflicts = <String>[];
    for (final id in ids) {
      final old = b[id], a = l[id], z = r[id];
      if (old != null && (a == null || z == null)) {
        if (a == null && z == null) continue;
        final survivor = a ?? z;
        if (!sameData(survivor, old)) items.add(survivor);
        continue;
      }
      if (a == null || z == null) {
        items.add(a ?? z);
        continue;
      }
      final merged = merge3(old, a, z, '$key.$id', prefer);
      items.add(merged.value);
      conflicts.addAll(merged.conflicts);
    }
    if (key == 'history') {
      int t(dynamic x) => DateTime.tryParse(x is Map ? '${x['time'] ?? ''}' : '')?.millisecondsSinceEpoch ?? 0;
      items.sort((x, y) => t(y).compareTo(t(x)));
    }
    return MergeResult(items, conflicts);
  }
  if (left is List && right is List && left.every((x) => x is String) && right.every((x) => x is String)) {
    return MergeResult(_mergeOrdered(base, left, right, prefer), const []);
  }
  if ((base == null || base is Map) && left is Map && right is Map) {
    final out = <String, dynamic>{}, conflicts = <String>[];
    final keys = <String>{...?(base as Map?)?.keys.map((k) => '$k'), ...left.keys.map((k) => '$k'), ...right.keys.map((k) => '$k')};
    for (final k in keys) {
      final bv = base is Map && base.containsKey(k) ? base[k] : null;
      final lv = left.containsKey(k) ? left[k] : _absent, rv = right.containsKey(k) ? right[k] : _absent;
      final merged = merge3(bv, lv == _absent ? null : lv, rv == _absent ? null : rv, k, prefer);
      if (merged.value != null) out[k] = merged.value;
      conflicts.addAll(merged.conflicts.map((c) => key.isNotEmpty ? '$key.$c' : c));
    }
    return MergeResult(out, conflicts);
  }
  // Latest known edit wins for the same scalar.
  return MergeResult(prefer == 'local' ? left : right, const []);
}
