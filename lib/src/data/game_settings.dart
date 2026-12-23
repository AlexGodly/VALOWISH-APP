// 12.0: VALORANT's own settings for a Riot account (Ares.PlayerSettings), read
// and changed in place. Riot keeps them as base64 of raw-deflated JSON; every
// field VALOWISH doesn't touch is written back exactly as it came.

import 'dart:convert';

import 'package:archive/archive.dart';

import 'crosshair.dart';

const _kCrosshairs = 'EAresStringSettingName::SavedCrosshairProfileData';
const _kSens = 'EAresFloatSettingName::MouseSensitivity';
const _kSensAds = 'EAresFloatSettingName::MouseSensitivityADS';
const _kSensZoom = 'EAresFloatSettingName::MouseSensitivityZoomed';
const _kInvert = 'EAresBoolSettingName::InvertMouse';

/// The game keeps at most 15 crosshair profiles.
const kGameCrosshairSlots = 15;

class GameCrosshair {
  GameCrosshair(this.name, this.crosshair, this.raw);
  final String name;
  final Crosshair crosshair;
  final Map raw;
}

/// One key binding (an action, or a movement axis) as the game stores it.
class GameBinding {
  GameBinding({required this.action, required this.key, required this.slot, required this.agent, required this.axis, required this.raw});
  final String action, key, agent;
  /// 0 primary key, 1 secondary key.
  final int slot;
  final bool axis;
  final Map raw;
}

/// Any setting, as stored ("floatSettings", "EAresFloatSettingName::…", value).
class GameSetting {
  GameSetting(this.list, this.name, this.value);
  final String list, name;
  final Object? value;
}

class GameSettings {
  GameSettings._(this.json);
  final Map<String, dynamic> json;

  /// Reads Riot's settings string. Throws FormatException when it isn't one.
  static GameSettings decode(String blob) {
    final bytes = base64.decode(blob.trim());
    final text = utf8.decode(Inflate(bytes).getBytes());
    return GameSettings._(Map<String, dynamic>.from(jsonDecode(text) as Map));
  }

  static GameSettings? tryDecode(String blob) {
    try {
      return decode(blob);
    } catch (_) {
      return null;
    }
  }

  /// The settings string to send back to Riot.
  String encode() => base64.encode(Deflate(utf8.encode(jsonEncode(json))).getBytes());

  GameSettings copy() => GameSettings._(Map<String, dynamic>.from(jsonDecode(jsonEncode(json)) as Map));

  List<Map<String, dynamic>> _list(String k) {
    final l = json[k];
    if (l is List) return [for (final x in l) if (x is Map) Map<String, dynamic>.from(x)];
    return [];
  }

  Object? _get(String list, String e) {
    for (final m in _list(list)) {
      if (m['settingEnum'] == e) return m['value'];
    }
    return null;
  }

  void _put(String list, String e, Object value) {
    final l = _list(list);
    final i = l.indexWhere((m) => m['settingEnum'] == e);
    if (i >= 0) {
      l[i]['value'] = value;
    } else {
      l.add({'settingEnum': e, 'value': value});
    }
    json[list] = l;
  }

  // ------------------------------------------------------------------ sensitivity

  double get sensitivity => (_get('floatSettings', _kSens) as num?)?.toDouble() ?? 1;
  set sensitivity(double v) => _put('floatSettings', _kSens, v);
  double get adsMultiplier => (_get('floatSettings', _kSensAds) as num?)?.toDouble() ?? 1;
  set adsMultiplier(double v) => _put('floatSettings', _kSensAds, v);
  double get scopedMultiplier => (_get('floatSettings', _kSensZoom) as num?)?.toDouble() ?? 1;
  set scopedMultiplier(double v) => _put('floatSettings', _kSensZoom, v);
  bool get invertMouse => _get('boolSettings', _kInvert) == true;
  set invertMouse(bool v) => _put('boolSettings', _kInvert, v);

  // ------------------------------------------------------------------ crosshairs

  Map<String, dynamic> get _xhair {
    final v = _get('stringSettings', _kCrosshairs);
    if (v is String && v.isNotEmpty) {
      try {
        return Map<String, dynamic>.from(jsonDecode(v) as Map);
      } catch (_) {}
    }
    return {'currentProfile': 0, 'profiles': []};
  }

  set _xhair(Map<String, dynamic> v) => _put('stringSettings', _kCrosshairs, jsonEncode(v));

  List<GameCrosshair> get crosshairs => [
        for (final p in (_xhair['profiles'] as List? ?? const []).whereType<Map>())
          GameCrosshair('${p['profileName'] ?? 'Crosshair'}', Crosshair.fromProfile(p), p),
      ];

  int get crosshairInUse => (_xhair['currentProfile'] as num?)?.toInt() ?? 0;
  set crosshairInUse(int i) {
    final x = _xhair;
    x['currentProfile'] = i;
    _xhair = x;
  }

  /// Puts the profiles back in the given order (with any changes made to them).
  /// [inUse] is the index of the one to use, in the new list.
  void setCrosshairs(List<(String, Crosshair, Map?)> list, int inUse) {
    final x = _xhair;
    final old = (x['profiles'] as List? ?? const []).whereType<Map>().toList();
    final template = old.isNotEmpty ? old.first : const <String, dynamic>{};
    x['profiles'] = [for (final (name, c, raw) in list.take(kGameCrosshairSlots)) c.toProfile(raw ?? template, name)];
    x['currentProfile'] = list.isEmpty ? 0 : inUse.clamp(0, list.length.clamp(1, kGameCrosshairSlots) - 1);
    _xhair = x;
  }

  // ------------------------------------------------------------------ key bindings

  List<GameBinding> get bindings => [
        for (final m in _list('actionMappings'))
          GameBinding(action: '${m['name'] ?? ''}', key: '${m['key'] ?? ''}', slot: (m['bindIndex'] as num?)?.toInt() ?? 0, agent: '${m['characterName'] ?? ''}', axis: false, raw: m),
        for (final m in _list('axisMappings'))
          GameBinding(action: '${m['name'] ?? ''}', key: '${m['key'] ?? ''}', slot: (m['bindIndex'] as num?)?.toInt() ?? 0, agent: '${m['characterName'] ?? ''}', axis: true, raw: m),
      ];

  /// Binds [action]'s [slot] (0 primary, 1 secondary) to [key] ('' clears it), for every agent or one.
  void bind(String action, int slot, String key, {bool axis = false, String agent = '', double? scale}) {
    final list = axis ? 'axisMappings' : 'actionMappings';
    final l = _list(list);
    final i = l.indexWhere((m) => m['name'] == action && ((m['bindIndex'] as num?)?.toInt() ?? 0) == slot && '${m['characterName'] ?? ''}' == agent);
    if (i >= 0) {
      l[i]['key'] = key.isEmpty ? 'None' : key;
    } else {
      l.add(axis
          ? {'bindIndex': slot, 'characterName': agent, 'key': key.isEmpty ? 'None' : key, 'name': action, 'scale': scale ?? 1.0}
          : {'alt': false, 'bindIndex': slot, 'characterName': agent, 'cmd': false, 'ctrl': false, 'key': key.isEmpty ? 'None' : key, 'name': action, 'shift': false});
    }
    json[list] = l;
  }

  /// Back to the game's default key: the stored change is removed.
  void resetBinding(String action, int slot, {bool axis = false, String agent = ''}) {
    final list = axis ? 'axisMappings' : 'actionMappings';
    json[list] = [
      for (final m in _list(list))
        if (!(m['name'] == action && ((m['bindIndex'] as num?)?.toInt() ?? 0) == slot && '${m['characterName'] ?? ''}' == agent)) m,
    ];
  }

  // ------------------------------------------------------------------ any setting

  static const _lists = ['boolSettings', 'floatSettings', 'intSettings', 'stringSettings'];

  /// Every setting whose name contains [part] (e.g. "Minimap").
  List<GameSetting> matching(String part) => [
        for (final l in _lists)
          for (final m in _list(l))
            if ('${m['settingEnum'] ?? ''}'.toLowerCase().contains(part.toLowerCase())) GameSetting(l, '${m['settingEnum']}', m['value']),
      ];

  void setSetting(String list, String name, Object value) => _put(list, name, value);

  // ------------------------------------------------------------------ presets

  /// The chosen parts (crosshairs, sensitivity, keys, minimap), small enough to keep in your account.
  Map<String, dynamic> extract(Set<String> parts) => {
        if (parts.contains('crosshairs')) 'crosshairs': _get('stringSettings', _kCrosshairs),
        if (parts.contains('sensitivity'))
          'sensitivity': {'sens': sensitivity, 'ads': adsMultiplier, 'zoom': scopedMultiplier, 'invert': invertMouse},
        if (parts.contains('keys')) 'keys': {'actionMappings': json['actionMappings'] ?? [], 'axisMappings': json['axisMappings'] ?? []},
        if (parts.contains('minimap')) 'minimap': [for (final g in matching('Minimap')) {'list': g.list, 'name': g.name, 'value': g.value}],
      };

  /// Puts saved parts back (only the parts the preset has).
  void merge(Map parts) {
    if (parts['crosshairs'] is String) _put('stringSettings', _kCrosshairs, parts['crosshairs'] as String);
    final sens = parts['sensitivity'];
    if (sens is Map) {
      if (sens['sens'] is num) sensitivity = (sens['sens'] as num).toDouble();
      if (sens['ads'] is num) adsMultiplier = (sens['ads'] as num).toDouble();
      if (sens['zoom'] is num) scopedMultiplier = (sens['zoom'] as num).toDouble();
      if (sens['invert'] is bool) invertMouse = sens['invert'] as bool;
    }
    final keys = parts['keys'];
    if (keys is Map) {
      if (keys['actionMappings'] is List) json['actionMappings'] = keys['actionMappings'];
      if (keys['axisMappings'] is List) json['axisMappings'] = keys['axisMappings'];
    }
    final mm = parts['minimap'];
    if (mm is List) {
      for (final m in mm.whereType<Map>()) {
        if (m['value'] != null) _put('${m['list']}', '${m['name']}', m['value'] as Object);
      }
    }
  }
}
