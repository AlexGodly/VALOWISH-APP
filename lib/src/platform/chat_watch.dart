// VALOWISH 9.0: notifications from every Riot account, not only the one switched on.
//
// One quiet Riot chat connection per signed-in account (RiotChat.watcher): it
// reads messages and friends' presence and shows notifications. It runs inside
// the app while it's open (and on desktop while it sits in the tray), and on
// Android in a background service when the app is closed (background_service.dart).
// Settings are per device (SharedPreferences), nothing is synced or uploaded.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/tab_layout.dart';
import '../riot/riot_accounts.dart';
import '../riot/riot_chat.dart';
import 'notifications.dart';

/// Per-device settings for social notifications.
class SocialNotifyPrefs {
  static const kChat = 'notif.chat', kChatOff = 'notif.chat.off', kFriends = 'notif.friends', kWhen = 'notif.friends.when', kWho = 'notif.friends.who',
      kList = 'notif.friends.list', kBackground = 'notif.background', kOffline = 'notif.appearOffline', kPreview = 'notif.chat.preview';

  static bool chat(SharedPreferences p) => p.getBool(kChat) ?? true;
  static bool friends(SharedPreferences p) => p.getBool(kFriends) ?? false;
  /// 'valorant' (they open VALORANT) or 'online' (they come online anywhere).
  static String when(SharedPreferences p) => p.getString(kWhen) ?? 'valorant';
  /// 'chosen' (only the players you picked) or 'all'.
  static String who(SharedPreferences p) => p.getString(kWho) ?? 'chosen';
  static bool background(SharedPreferences p) => p.getBool(kBackground) ?? true;
  static bool appearOffline(SharedPreferences p) => p.getBool(kOffline) ?? true;
  static bool preview(SharedPreferences p) => p.getBool(kPreview) ?? true;

  static Set<String> _set(SharedPreferences p, String k) {
    try {
      return {for (final x in jsonDecode(p.getString(k) ?? '[]') as List) '$x'};
    } catch (_) {
      return {};
    }
  }

  /// Accounts whose messages don't notify.
  static Set<String> chatOff(SharedPreferences p) => _set(p, kChatOff);
  /// Players (puuid) you want "came online" alerts for.
  static Set<String> chosen(SharedPreferences p) => _set(p, kList);

  static Future<void> toggleIn(String key, String id, bool on) async {
    final p = await SharedPreferences.getInstance();
    final s = _set(p, key);
    on ? s.add(id) : s.remove(id);
    await p.setString(key, jsonEncode(s.toList()));
    if (key == kList) alerts.value = {...s};
    ChatWatch.instance.settingsChanged();
  }

  /// 10.0: players with an online alert, kept current for every screen's bell.
  static final ValueNotifier<Set<String>> alerts = ValueNotifier(<String>{});

  static Future<void> loadAlerts() async {
    final p = await SharedPreferences.getInstance();
    alerts.value = chosen(p);
  }

  /// Whether [puuid] gets an online alert right now (alerts on, and chosen or everyone).
  static bool alertOn(String puuid) => alerts.value.contains(puuid);

  static Future<void> put(String key, Object v) async {
    final p = await SharedPreferences.getInstance();
    if (v is bool) await p.setBool(key, v);
    if (v is String) await p.setString(key, v);
    ChatWatch.instance.settingsChanged();
  }
}

class ChatWatch extends ChangeNotifier {
  ChatWatch._();
  static final ChatWatch instance = ChatWatch._();

  RiotAccounts? _accounts;
  RiotAccounts? get accounts => _accounts;
  bool _headless = false;
  final Map<String, RiotChat> chats = {};
  Timer? _tick;
  SharedPreferences? _p;
  bool running = false;

  /// The chat open on screen (no notification for it): account + friend puuid.
  String openAccount = '', openFriend = '';
  /// True while the app is in front (then only other accounts' chats notify… and
  /// the open conversation never does).
  bool appVisible = false;

  /// 10.0: accounts that need a connection for other reasons (Discord status).
  static bool Function(String puuid)? extraWant;

  final Map<String, DateTime> _lastPresence = {};
  final Set<String> _seen = {};

  /// Inside the app: uses the app's accounts.
  Future<void> start(RiotAccounts accounts) async {
    _accounts = accounts;
    _headless = false;
    await _start();
  }

  /// In the Android background service: reads the saved accounts itself and
  /// never writes them (the app stays the only one that saves).
  Future<void> startHeadless() async {
    final a = RiotAccounts()..persist = false;
    await a.load();
    _accounts = a;
    _headless = true;
    await _start();
  }

  Future<void> _start() async {
    running = true;
    _p = await SharedPreferences.getInstance();
    await AppNotifications.instance.init();
    await sync();
    _tick ??= Timer.periodic(const Duration(seconds: 90), (_) => sync());
  }

  Future<void> stop() async {
    running = false;
    _tick?.cancel();
    _tick = null;
    for (final c in chats.values) {
      await c.disconnect();
    }
    chats.clear();
    notifyListeners();
  }

  void settingsChanged() {
    if (running) sync();
    notifyListeners();
  }

  /// Connects every account that needs watching, reconnects dropped ones and
  /// closes the rest. Runs on start, every 90 s and when settings change.
  Future<void> sync() async {
    final a = _accounts;
    if (a == null || !running) return;
    final p = _p ??= await SharedPreferences.getInstance();
    await p.reload();
    if (_headless) await a.load();
    final chatOn = SocialNotifyPrefs.chat(p), friendsOn = SocialNotifyPrefs.friends(p);
    final off = SocialNotifyPrefs.chatOff(p);
    final want = <String>{
      for (final acc in a.accounts)
        if (!acc.needsSignIn && ((chatOn && !off.contains(acc.puuid)) || friendsOn || (extraWant?.call(acc.puuid) ?? false))) acc.puuid,
    };
    // 34.0: Social hidden with "Turn hidden tabs off completely".
    // 40.0: or every tab that shows chats and friends is.
    if (!_headless && const ['friends', 'inbox', 'requests'].every((t) => TabLayout.stopped('Riot', t))) want.clear();
    for (final id in chats.keys.toList()) {
      if (!want.contains(id)) await chats.remove(id)!.disconnect();
    }
    for (final acc in a.accounts) {
      if (!want.contains(acc.puuid)) continue;
      var c = chats[acc.puuid];
      if (c != null && (c.connected || c.connecting)) {
        c.appearOffline = SocialNotifyPrefs.appearOffline(p);
        continue;
      }
      c ??= chats[acc.puuid] = RiotChat.watcher(appearOffline: SocialNotifyPrefs.appearOffline(p))
        ..onIncoming = _onIncoming
        ..onPresenceChange = _onPresence;
      try {
        await c.connect(a.client, acc);
      } catch (_) {}
    }
    notifyListeners();
  }

  String _accountName(RiotChat c) {
    final acc = c.account;
    return acc == null ? '' : acc.gameName;
  }

  int _idFor(String s) => 1000 + (s.hashCode & 0x3fffffff) % 1000000;

  void _onIncoming(RiotChat c, RiotFriend f, RiotMessage m) {
    final p = _p;
    if (p == null) return;
    final acc = c.account?.puuid ?? '';
    if (!SocialNotifyPrefs.chat(p) || SocialNotifyPrefs.chatOff(p).contains(acc)) return;
    final key = '$acc|${m.id.isNotEmpty ? m.id : '${m.at.millisecondsSinceEpoch}${m.body.hashCode}'}';
    if (!_seen.add(key)) return;
    if (_seen.length > 2000) _seen.clear();
    // Messages delivered after being offline: only recent ones notify.
    if (DateTime.now().difference(m.at).inMinutes > 30) return;
    if (appVisible && openAccount == acc && openFriend == f.puuid) return;
    final multi = (_accounts?.accounts.length ?? 0) > 1;
    final who = f.name.isEmpty ? 'A friend' : f.name;
    AppNotifications.instance.showSocial(
      'chat',
      _idFor('chat$acc${f.puuid}'),
      multi ? '$who → ${_accountName(c)}' : who,
      SocialNotifyPrefs.preview(p) ? m.body : 'New message',
      payload: 'chat:$acc:${f.puuid}',
      group: 'chat$acc',
    );
  }

  void _onPresence(RiotChat c, RiotFriend f, bool wasOnline, bool wasValorant) {
    final p = _p;
    if (p == null || !SocialNotifyPrefs.friends(p)) return;
    // The first presences after connecting are everyone already online.
    if (DateTime.now().difference(c.connectedAt).inSeconds < 25) return;
    final when = SocialNotifyPrefs.when(p);
    final started = when == 'valorant' ? (!wasValorant && f.valorant != null) : (!wasOnline && f.online);
    if (!started) return;
    if (SocialNotifyPrefs.who(p) == 'chosen' && !SocialNotifyPrefs.chosen(p).contains(f.puuid)) return;
    final last = _lastPresence[f.puuid];
    if (last != null && DateTime.now().difference(last).inMinutes < 15) return;
    _lastPresence[f.puuid] = DateTime.now();
    final multi = (_accounts?.accounts.length ?? 0) > 1;
    final who = f.name.isEmpty ? 'A friend' : f.name;
    AppNotifications.instance.showSocial(
      'friend',
      _idFor('friend${f.puuid}'),
      when == 'valorant' ? '$who is playing VALORANT' : '$who is online',
      [if (f.status.isNotEmpty) f.status, if (multi) 'Friend of ${_accountName(c)}'].join(' · '),
      payload: 'friend:${c.account?.puuid ?? ''}:${f.puuid}',
      group: 'friends',
    );
  }
}

/// Decides where the watcher runs (9.0). Android with "keep running in the
/// background" on: in the background service (the app never runs a second one).
/// Everywhere else, inside the app (desktop keeps it alive in the tray).
class SocialNotify {
  static RiotAccounts? _accounts;
  static bool _service = false;
  static int _count = -1;

  static Future<void> boot(RiotAccounts accounts, {required Future<bool> Function({required bool hasAccounts}) startService}) async {
    _accounts = accounts;
    accounts.addListener(() {
      if (accounts.accounts.length != _count) refresh(startService: startService);
    });
    await refresh(startService: startService);
  }

  static Future<void> refresh({required Future<bool> Function({required bool hasAccounts}) startService}) async {
    final a = _accounts;
    if (a == null) return;
    _count = a.accounts.length;
    _service = await startService(hasAccounts: a.accounts.isNotEmpty);
    onModeChanged?.call(_service);
    if (_service) {
      if (ChatWatch.instance.running) await ChatWatch.instance.stop();
    } else if (!ChatWatch.instance.running) {
      await ChatWatch.instance.start(a);
    } else {
      await ChatWatch.instance.sync();
    }
  }

  static bool get inService => _service;

  /// 10.0: told whether Android's background service is the one watching (Discord follows it).
  static void Function(bool service)? onModeChanged;
}
