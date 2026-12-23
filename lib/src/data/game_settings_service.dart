// 12.0: reads and changes VALORANT's settings on a Riot account. Every change
// is preceded by a backup of what was there, so it can be undone.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../riot/riot_client.dart';
import 'crosshair.dart';
import 'crosshair_library.dart';
import 'game_settings.dart';

class SettingsBackup {
  SettingsBackup(this.at, this.riotId, this.name, this.blob, {this.auto = false});
  final DateTime at;
  final String riotId, name, blob;
  /// Made by VALOWISH before a change (not by you).
  final bool auto;
  Map<String, dynamic> toJson() => {'at': at.toIso8601String(), 'riotId': riotId, 'name': name, 'blob': blob, if (auto) 'auto': true};
  static SettingsBackup? fromJson(Map j) {
    final at = DateTime.tryParse('${j['at']}');
    if (at == null || '${j['blob'] ?? ''}'.isEmpty) return null;
    return SettingsBackup(at, '${j['riotId'] ?? ''}', '${j['name'] ?? ''}', '${j['blob']}', auto: j['auto'] == true);
  }
}

class GameSettingsStore extends ChangeNotifier {
  GameSettingsStore._();
  static final instance = GameSettingsStore._();

  static const _backupsKey = 'ingame.backups.v2';
  /// Automatic backups kept (yours are all kept).
  static const keepAuto = 15;

  final Map<String, GameSettings> _cache = {};
  final Map<String, String> _errors = {};
  final Set<String> _loading = {};
  List<SettingsBackup> backups = [];
  bool _backupsLoaded = false;

  GameSettings? of(String puuid) => _cache[puuid];
  String? errorOf(String puuid) => _errors[puuid];
  bool loading(String puuid) => _loading.contains(puuid);

  Future<GameSettings?> load(RiotClient client, RiotAccount a, {bool fresh = false}) async {
    if (!fresh && _cache[a.puuid] != null) return _cache[a.puuid];
    if (_loading.contains(a.puuid)) return null;
    _loading.add(a.puuid);
    _errors.remove(a.puuid);
    notifyListeners();
    try {
      final s = GameSettings.decode(await client.settingsBlob(a));
      _cache[a.puuid] = s;
      return s;
    } catch (e) {
      _errors[a.puuid] = e is RiotException ? e.message : e is FormatException ? 'VALORANT sent settings VALOWISH can\'t read yet.' : '$e';
      return null;
    } finally {
      _loading.remove(a.puuid);
      notifyListeners();
    }
  }

  /// Saves changed settings on the account, after backing up what was there.
  Future<void> save(RiotClient client, RiotAccount a, GameSettings next, {required String what}) async {
    final before = await client.settingsBlob(a);
    await addBackup(SettingsBackup(DateTime.now(), a.riotId, 'Before: $what', before, auto: true));
    await client.restoreSettings(a, next.encode());
    _cache[a.puuid] = next;
    notifyListeners();
  }

  // ------------------------------------------------------------------ backups

  Future<void> loadBackups() async {
    if (_backupsLoaded) return;
    _backupsLoaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      final list = jsonDecode(p.getString(_backupsKey) ?? '[]') as List;
      backups = [for (final j in list.whereType<Map>()) SettingsBackup.fromJson(j)].whereType<SettingsBackup>().toList()..sort((a, b) => b.at.compareTo(a.at));
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _saveBackups() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_backupsKey, jsonEncode([for (final b in backups) b.toJson()]));
    notifyListeners();
  }

  Future<void> addBackup(SettingsBackup b) async {
    await loadBackups();
    backups = [b, ...backups];
    // Keep every backup you made, and the newest automatic ones.
    var autos = 0;
    backups = [
      for (final x in backups)
        if (!x.auto || ++autos <= keepAuto) x,
    ];
    await _saveBackups();
  }

  Future<void> removeBackup(SettingsBackup b) async {
    backups = [...backups]..remove(b);
    await _saveBackups();
  }

  Future<void> renameBackup(SettingsBackup b, String name) async {
    final i = backups.indexOf(b);
    if (i < 0) return;
    backups[i] = SettingsBackup(b.at, b.riotId, name, b.blob, auto: false);
    await _saveBackups();
  }

  // ------------------------------------------------------------------ crosshair slots

  static String _pinKey(String puuid) => 'crosshair.pins.$puuid';
  static const replaceLeastUsedKey = 'crosshair.replaceLeastUsed';

  Future<Set<int>> pins(String puuid) async {
    final p = await SharedPreferences.getInstance();
    return {for (final s in p.getStringList(_pinKey(puuid)) ?? const <String>[]) int.tryParse(s) ?? -1}..remove(-1);
  }

  Future<void> setPins(String puuid, Set<int> pins) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_pinKey(puuid), [for (final i in pins) '$i']);
    notifyListeners();
  }

  /// Index of [code] among the account's game crosshairs, or -1.
  int slotOf(String puuid, String code) {
    final s = _cache[puuid];
    if (s == null) return -1;
    final list = s.crosshairs;
    for (var i = 0; i < list.length; i++) {
      if (CrosshairLibrary.same(list[i].crosshair.code, code)) return i;
    }
    return -1;
  }

  bool inUse(String puuid, String code) {
    final s = _cache[puuid];
    if (s == null) return false;
    final i = slotOf(puuid, code);
    return i >= 0 && i == s.crosshairInUse;
  }

  /// Puts [x] in the game and makes it the one in use. When all 15 slots are
  /// full, [replace] picks the slot to swap out (it must not be pinned).
  Future<void> apply(RiotClient client, RiotAccount a, String name, Crosshair x, {int? replace}) async {
    final s = (await load(client, a, fresh: true))?.copy();
    if (s == null) throw RiotException(errorOf(a.puuid) ?? 'Couldn\'t read the account\'s settings.');
    final list = [for (final g in s.crosshairs) (g.name, g.crosshair, g.raw as Map?)];
    var at = list.indexWhere((e) => CrosshairLibrary.same(e.$2.code, x.code));
    if (at < 0) {
      if (list.length < kGameCrosshairSlots) {
        list.add((name, x, null));
        at = list.length - 1;
      } else {
        if (replace == null) throw RiotException('All 15 crosshair slots are full: pick one to replace.');
        list[replace] = (name, x, list[replace].$3);
        at = replace;
      }
    }
    s.setCrosshairs(list, at);
    await save(client, a, s, what: 'using crosshair "$name"');
  }
}
