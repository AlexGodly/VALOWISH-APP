// VALOWISH 9.0: keeps Riot messages and friend alerts coming on Android while
// the app is closed. Android only allows that through a foreground service, which
// always shows one small, silent notification ("VALOWISH is watching your chats").
// Desktop keeps running in the tray instead (desktop_tray.dart); iPhone can't keep
// a connection after the app closes without a paid push server, so it notifies
// while VALOWISH is open or was just used.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/game_content.dart';
import 'chat_watch.dart';
import 'discord_mobile.dart';

@pragma('vm:entry-point')
void valowishServiceStart() {
  FlutterForegroundTask.setTaskHandler(_WatchHandler());
}

class _WatchHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    await ChatWatch.instance.startHeadless();
    // 10.0: Discord status keeps going from here while VALOWISH is closed.
    final riot = ChatWatch.instance.accounts;
    if (riot != null) await DiscordMobile.instance.start(riot, GameContent());
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    ChatWatch.instance.sync();
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await DiscordMobile.instance.stop();
    await ChatWatch.instance.stop();
  }

  @override
  void onReceiveData(Object data) {
    if (data is! Map) return;
    final w = ChatWatch.instance;
    w.appVisible = data['visible'] == true;
    w.openAccount = '${data['account'] ?? ''}';
    w.openFriend = '${data['friend'] ?? ''}';
    if (data['sync'] == true) w.sync();
    if (data['discord'] == true) DiscordMobile.instance.resume();
    if (data['discordOff'] == true) DiscordMobile.instance.unlink();
  }

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp();
  }
}

class BackgroundService {
  static bool get supported => !kIsWeb && Platform.isAndroid;
  static bool _inited = false;

  static void initPort() {
    if (supported) FlutterForegroundTask.initCommunicationPort();
  }

  static void _init() {
    if (_inited) return;
    _inited = true;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'valowish_watch',
        channelName: 'VALOWISH background',
        channelDescription: 'Keeps Riot messages and friend alerts coming while VALOWISH is closed.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(showNotification: false, playSound: false),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(120000),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  /// Starts or stops the service to match the settings and the Riot accounts.
  /// Answers whether the service is now the one watching.
  static Future<bool> apply({required bool hasAccounts}) async {
    if (!supported) return false;
    try {
      _init();
      final p = await SharedPreferences.getInstance();
      final want = hasAccounts && SocialNotifyPrefs.background(p) && (SocialNotifyPrefs.chat(p) || SocialNotifyPrefs.friends(p));
      final running = await FlutterForegroundTask.isRunningService;
      if (want && !running) {
        if (await FlutterForegroundTask.checkNotificationPermission() != NotificationPermission.granted) {
          await FlutterForegroundTask.requestNotificationPermission();
        }
        if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
          await FlutterForegroundTask.requestIgnoreBatteryOptimization();
        }
        await FlutterForegroundTask.startService(
          serviceId: 4242,
          notificationTitle: 'VALOWISH is watching your chats',
          notificationText: 'Riot messages and friend alerts arrive while the app is closed.',
          callback: valowishServiceStart,
        );
      } else if (!want && running) {
        await FlutterForegroundTask.stopService();
      } else if (want) {
        FlutterForegroundTask.sendDataToTask({'sync': true});
      }
      return want && await FlutterForegroundTask.isRunningService;
    } catch (_) {
      return false;
    }
  }

  /// 10.0: the Discord link changed in the app (linked or unlinked).
  static void discordChanged({bool unlinked = false}) {
    if (!supported) return;
    try {
      FlutterForegroundTask.sendDataToTask(unlinked ? {'discordOff': true} : {'discord': true});
    } catch (_) {}
  }

  /// Tells the service what's on screen, so the open chat doesn't notify.
  static void screen({required bool visible, String account = '', String friend = ''}) {
    if (!supported) return;
    try {
      FlutterForegroundTask.sendDataToTask({'visible': visible, 'account': account, 'friend': friend});
    } catch (_) {}
  }

  static Future<bool> get running async {
    if (!supported) return false;
    try {
      return await FlutterForegroundTask.isRunningService;
    } catch (_) {
      return false;
    }
  }
}
