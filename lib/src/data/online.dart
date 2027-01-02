// VALOWISH 43.0: who is online and what they play. Your app says "here" once a
// minute while it is open and gets your friends' status back in the same
// answer, so nothing else has to be asked. One small row for each player.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../platform/chat_watch.dart';
import '../riot/riot_chat.dart';
import 'app_data.dart';
import 'game_content.dart';
import 'json_util.dart';
import 'multiplayer.dart';
import 'queues.dart';

/// The statuses you can choose: id, name, what it does.
const kStatuses = [
  ('online', 'Online', 'Friends see you and what you play'),
  ('idle', 'Idle', 'Friends see that you are away'),
  ('dnd', 'Do not disturb', 'No pop-ups inside the app while this is on'),
  ('offline', 'Offline', 'Nobody sees that you are here'),
];

/// What a friend does right now.
class FriendState {
  const FriendState(this.status, this.act);
  final String status;
  final Map act;
  static const gone = FriendState('offline', {});
  bool get here => status != 'offline';

  /// 'mp' (a VALOWISH party), 'val' (VALORANT) or ''.
  String get kind => '${act['k'] ?? ''}';
  int get size => (act['n'] as num?)?.toInt() ?? 0;
  int get most => (act['m'] as num?)?.toInt() ?? 0;
  bool get full => most > 0 && size >= most;

  /// "VALORANT, Competitive on Ascent, party of 3".
  String get text {
    final party = size > 1 ? ', party of $size${most > size ? ' of $most' : ''}' : '';
    if (kind == 'mp') return '${act['play'] == true ? 'Playing' : 'In a party for'} ${act['g'] ?? 'Multiplayer'} on VALOWISH$party';
    if (kind == 'val') {
      final mode = '${act['g'] ?? ''}', map = '${act['map'] ?? ''}', score = '${act['s'] ?? ''}';
      return switch ('${act['p']}') {
        'game' => 'VALORANT, ${mode.isEmpty ? 'in a match' : mode}${map.isEmpty ? '' : ' on $map'}${score.isEmpty ? '' : ', $score'}$party',
        'pick' => 'VALORANT, agent select${mode.isEmpty ? '' : ' for $mode'}$party',
        'queue' => 'VALORANT, in queue${mode.isEmpty ? '' : ' for $mode'}$party',
        _ => 'VALORANT, in the lobby$party',
      };
    }
    return statusName(status);
  }
}

String statusName(String s) => kStatuses.where((x) => x.$1 == s).firstOrNull?.$2 ?? 'Offline';

/// VALORANT's own status (from Riot chat) in our few words. Empty when the game
/// isn't open.
Map<String, dynamic> valorantAct(Map? v, {String Function(String queue)? mode, String Function(String path)? map}) {
  if (v == null) return const {};
  String f(String k) => '${presenceField(v, k) ?? ''}';
  final loop = f('sessionLoopState').toUpperCase(), party = f('partyState').toUpperCase(), q = f('queueId');
  if (loop.isEmpty) return const {};
  final custom = f('provisioningFlow').toLowerCase().contains('custom') || party.contains('CUSTOM_GAME');
  final path = f('matchMap').isNotEmpty ? f('matchMap') : f('partyOwnerMatchMap');
  final sc = scoreOf(v), phase = loop == 'INGAME' ? 'game' : loop == 'PREGAME' ? 'pick' : party.contains('MATCHMAKING') ? 'queue' : 'menu';
  final where = path.isEmpty || phase == 'menu' || phase == 'queue' ? '' : map?.call(path) ?? '';
  return {
    'k': 'val',
    'p': phase,
    'g': custom ? 'Custom game' : q.isEmpty ? '' : mode?.call(q) ?? q,
    if (where.isNotEmpty) 'map': where,
    if (phase == 'game' && sc != null) 's': '${sc.$1} - ${sc.$2}',
    'n': (presenceField(v, 'partySize') as num?)?.toInt() ?? 1,
    'm': (presenceField(v, 'maxPartySize') as num?)?.toInt() ?? 5,
  };
}

class Online extends ChangeNotifier {
  Online._();
  static final Online instance = Online._();

  AppData? _data;
  GameContent? _content;
  String _uid = '';
  bool _front = true;
  Timer? _beat, _soon;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0), _touched = DateTime.now();
  String _sent = '';
  bool _busy = false, _listening = false;
  Map<String, FriendState> _friends = const {};
  int _looking = 0;

  /// Which Riot account is the one you use now.
  String Function()? activeRiot;

  /// VALORANT's status is needed: friends see what you play.
  bool get wantsGame => _uid.isNotEmpty && _front && shares && mine != 'offline';

  /// What you chose ('online' when nothing).
  String get mine {
    final s = '${_data?.root['status'] ?? ''}';
    return kStatuses.any((x) => x.$1 == s) ? s : 'online';
  }

  /// Whether friends see what you play.
  bool get shares => _data?.root['statusAct'] != false;

  /// What everyone sees: idle by itself after ten minutes without a touch.
  String get shown => mine == 'online' && DateTime.now().difference(_touched).inMinutes >= 10 ? 'idle' : mine;
  bool get quiet => _uid.isNotEmpty && mine == 'dnd';

  FriendState of(String username) => _friends[username.toLowerCase()] ?? FriendState.gone;
  int get onlineNow => _friends.length;

  void choose(String s) {
    final d = _data;
    if (d == null) return;
    d.root['status'] = s;
    d.save();
    _touched = DateTime.now();
    notifyListeners();
    _tell(now: true);
  }

  void share(bool on) {
    final d = _data;
    if (d == null) return;
    d.root['statusAct'] = on;
    d.save();
    notifyListeners();
    ChatWatch.instance.settingsChanged();
    _tell(now: true);
  }

  /// Call when the account or the app's visibility changes.
  void sync(AppData data, GameContent content, {required String uid, bool? front}) {
    _data = data;
    _content = content;
    if (front != null) _front = front;
    if (uid != _uid) {
      _uid = uid;
      _sent = '';
      _friends = const {};
      scheduleMicrotask(notifyListeners);
    }
    if (!_listening) {
      _listening = true;
      GestureBinding.instance.pointerRouter.addGlobalRoute(_touch);
      Mp.instance.addListener(_changed);
      ChatWatch.instance.addListener(_changed);
      RiotChat.instance.addListener(_changed);
    }
    if (_uid.isEmpty || !_front) {
      _beat?.cancel();
      _beat = null;
      return;
    }
    _touched = DateTime.now();
    ChatWatch.extraWant ??= (puuid) => wantsGame && puuid == (activeRiot?.call() ?? '');
    if (_beat == null) {
      ChatWatch.instance.settingsChanged();
      _beat = Timer.periodic(const Duration(seconds: 15), (_) => _tick());
      _tell(now: true);
    }
  }

  void _touch(PointerEvent e) {
    if (e is! PointerDownEvent && e is! PointerSignalEvent) return;
    final away = shown;
    _touched = DateTime.now();
    if (away == 'idle' && shown != 'idle') _tell(now: true);
  }

  /// A list of friends is on screen: their status is asked a little more often.
  void look(bool on) {
    _looking += on ? 1 : -1;
    if (on && DateTime.now().difference(_last).inSeconds > 20) _tell(now: true);
  }

  void _tick() {
    final wait = _looking > 0 ? 28 : 58;
    if (DateTime.now().difference(_last).inSeconds >= wait) _send();
  }

  void _changed() {
    if (_uid.isNotEmpty && _front && _now() != _sent) _tell();
  }

  /// A change is told at once, but not more than every 5 seconds.
  void _tell({bool now = false}) {
    if (_uid.isEmpty || (_soon?.isActive ?? false)) return;
    final wait = 5000 - DateTime.now().difference(_last).inMilliseconds;
    _soon = Timer(Duration(milliseconds: now ? 250 : wait.clamp(400, 5000)), _send);
  }

  Map<String, dynamic> get act {
    if (!shares || mine == 'offline') return const {};
    final mp = Mp.instance;
    if (mp.inRoom && !mp.local && mp.code.isNotEmpty) {
      return {'k': 'mp', 'g': mp.gameName.isEmpty ? 'Multiplayer' : mp.gameName, 'n': mp.people.length, 'm': mp.maxPlayers, if (mp.playing) 'play': true};
    }
    return valorantAct(_valorant(), mode: (q) => Queues.instance.name(q), map: (p) => _content?.named('maps', p)?.name ?? '');
  }

  /// VALORANT's status of the account you use, or of any other that is playing.
  Map? _valorant() {
    final w = ChatWatch.instance.chats, id = activeRiot?.call() ?? '';
    for (final c in [if (w[id] != null) w[id]!, ...w.values, RiotChat.instance]) {
      if (c.connected && c.selfValorant != null) return c.selfValorant;
    }
    return null;
  }

  /// The account that is playing now, to let someone into its party.
  String get playingRiot {
    for (final e in ChatWatch.instance.chats.entries) {
      if (e.value.connected && e.value.selfValorant != null) return e.key;
    }
    return activeRiot?.call() ?? '';
  }

  String _now() => jsonEncode([shown, act]);

  Future<void> _send() async {
    if (_busy || _uid.isEmpty || _data == null) return;
    _busy = true;
    _last = DateTime.now();
    final uid = _uid, now = _now();
    try {
      final r = asMap(await Supabase.instance.client.rpc('vw_status_beat', params: {'s': shown, 'act': act}));
      if (uid != _uid) return;
      _sent = now;
      _friends = {for (final e in r.entries) if (e.value is Map) e.key.toLowerCase(): FriendState('${e.value['s']}', asMap(e.value['act']))};
      notifyListeners();
    } catch (_) {
      // Offline: the next minute tries again.
    } finally {
      _busy = false;
    }
  }

  @visibleForTesting
  void setForTest(AppData d, {String uid = 'me', Map<String, FriendState> friends = const {}}) {
    _data = d;
    _uid = uid;
    _friends = friends;
    notifyListeners();
  }

  /// Asks a friend to let you into their party: 'sent' or what went wrong.
  Future<String> ask(String username, String kind) async {
    try {
      return '${await Supabase.instance.client.rpc('vw_join_ask', params: {'to_name': username.toLowerCase(), 'kind': kind})}';
    } catch (_) {
      return '';
    }
  }

  /// Your answer: a party code, or '' for no.
  Future<String> answer(String username, String kind, String code) async {
    try {
      return '${await Supabase.instance.client.rpc('vw_join_answer', params: {'to_name': username.toLowerCase(), 'kind': kind, 'code': code})}';
    } catch (_) {
      return '';
    }
  }
}
