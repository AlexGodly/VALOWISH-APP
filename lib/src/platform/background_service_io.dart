// VALOWISH 9.0: keeps Riot messages and friend alerts coming on Android while
// the app is closed. Android only allows that through a foreground service, which
// always shows one small, silent notification ("VALOWISH is watching your chats").
// Desktop keeps running in the tray instead (desktop_tray.dart); iPhone can't keep
// a connection after the app closes without a paid push server, so it notifies
// while VALOWISH is open or was just used.
import 'dart:async';
import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/game_content.dart';
import '../riot/riot_link_setup.dart' show hostRiotLinkHere;
import 'chat_watch.dart';
import 'discord_mobile.dart';
import 'notice_peek.dart';

@pragma('vm:entry-point')
void valowishServiceStart() {
  FlutterForegroundTask.setTaskHandler(_WatchHandler());
}

class _WatchHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    await ChatWatch.instance.startHeadless();
    // 10.0: Discord status keeps going from here while VALOWISH is closed.
    // 11.0.2: this service is the phone's only Discord connection, linking included.
    DiscordMobile.serviceSide = true;
    DiscordMobile.instance.onLinked = () {
      // Back to VALOWISH once Discord's Authorize is done.
      try {
        FlutterForegroundTask.launchApp();
      } catch (_) {}
    };
    final riot = ChatWatch.instance.accounts;
    if (riot != null) await DiscordMobile.instance.start(riot, GameContent());
    // 33.0: the website can ask for your Riot data while VALOWISH is closed.
    if (riot != null) unawaited(hostRiotLinkHere(riot));
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final asked = p.getInt('discord.linkRequest') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - asked < 300000) {
      await p.remove('discord.linkRequest');
      unawaited(DiscordMobile.instance.link());
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    ChatWatch.instance.sync();
    final riot = ChatWatch.instance.accounts;
    if (riot != null) unawaited(hostRiotLinkHere(riot));
    unawaited(peekNotices());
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
    if (data.containsKey('visible')) {
      w.appVisible = data['visible'] == true;
      w.openAccount = '${data['account'] ?? ''}';
      w.openFriend = '${data['friend'] ?? ''}';
    }
    if (data['sync'] == true) w.sync();
    if (data['discord'] == true) {
      final riot = w.accounts;
      if (riot != null && !DiscordMobile.instance.presenceHere) {
        DiscordMobile.instance.start(riot, GameContent());
      } else {
        DiscordMobile.instance.resume();
      }
    }
    if (data['discordOff'] == true) DiscordMobile.instance.unlink();
    if (data['discordLink'] == true) {
      SharedPreferences.getInstance().then((p) => p.remove('discord.linkRequest'));
      DiscordMobile.instance.link();
    }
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
        // 11.0: a silent, minimised channel (no status-bar icon). Android needs one for
        // a background connection; you can hide it completely (see hideNotification).
        channelId: kQuietChannel,
        channelName: 'VALOWISH background (hidden)',
        channelDescription: 'Android needs this to keep VALOWISH working in the background. Turn it off to hide it: VALOWISH keeps working.',
        channelImportance: NotificationChannelImportance.MIN,
        priority: NotificationPriority.MIN,
        onlyAlertOnce: true,
        showWhen: false,
        visibility: NotificationVisibility.VISIBILITY_SECRET,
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
      // 11.0: a linked Discord status also needs the background service.
      final asked = DateTime.now().millisecondsSinceEpoch - (p.getInt('discord.linkRequest') ?? 0) < 600000;
      final discord = asked || ((p.getString('discord.mobile.refresh') ?? '').isNotEmpty && (p.getBool('discord.on') ?? true));
      // 35.0: Minigames notifications while closed, with or without a Riot account.
      final mini = (p.getString('notice.peek') ?? '').isNotEmpty;
      final want = SocialNotifyPrefs.background(p) && ((hasAccounts && (SocialNotifyPrefs.chat(p) || SocialNotifyPrefs.friends(p) || discord)) || mini);
      var running = await FlutterForegroundTask.isRunningService;
      // 11.0: restart once so a service from an older version uses the hidden channel.
      if (running && p.getString('bg.channel') != kQuietChannel) {
        await FlutterForegroundTask.stopService();
        running = false;
      }
      if (want) await p.setString('bg.channel', kQuietChannel);
      if (want && !running) {
        if (await FlutterForegroundTask.checkNotificationPermission() != NotificationPermission.granted) {
          await FlutterForegroundTask.requestNotificationPermission();
        }
        if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
          await FlutterForegroundTask.requestIgnoreBatteryOptimization();
        }
        await FlutterForegroundTask.startService(
          serviceId: 4242,
          notificationTitle: 'VALOWISH',
          notificationText: 'Working in the background',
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

  static const kQuietChannel = 'valowish_quiet';

  /// 11.0: opens Android's setting for the background notification, to switch it off.
  /// The background work keeps running with the notification hidden.
  static Future<void> hideNotification() async {
    if (!supported) return;
    try {
      await const AndroidIntent(
        action: 'android.settings.CHANNEL_NOTIFICATION_SETTINGS',
        arguments: {
          'android.provider.extra.APP_PACKAGE': 'com.alexgodly.valowish',
          'android.provider.extra.CHANNEL_ID': kQuietChannel,
        },
      ).launch();
    } catch (_) {
      try {
        await const AndroidIntent(
          action: 'android.settings.APP_NOTIFICATION_SETTINGS',
          arguments: {'android.provider.extra.APP_PACKAGE': 'com.alexgodly.valowish'},
        ).launch();
      } catch (_) {}
    }
  }

  /// 11.0.2: the app asks the service to link Discord (the service starts first if needed).
  static Future<void> discordLink() async {
    if (!supported) return;
    final p = await SharedPreferences.getInstance();
    await p.setInt('discord.linkRequest', DateTime.now().millisecondsSinceEpoch);
    try {
      if (await FlutterForegroundTask.isRunningService) FlutterForegroundTask.sendDataToTask({'discordLink': true});
    } catch (_) {}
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
