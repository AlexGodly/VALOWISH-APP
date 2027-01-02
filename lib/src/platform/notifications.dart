// VALOWISH notifications, each switchable on this device (Settings):
//   update   a new VALOWISH version is out
//   reset    your VALORANT store resets (00:00 UTC every day)
// Android and iOS schedule the store reset with the system; Windows shows it
// while VALOWISH is open. Settings are per device, nothing is synced.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class AppNotifications extends ChangeNotifier {
  AppNotifications._();
  static final AppNotifications instance = AppNotifications._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  Timer? _desktopReset;
  SharedPreferences? _prefs;

  static const _ids = {'update': 40, 'reset': 41, 'wishlist': 42, 'night': 43, 'patch': 44, 'daily': 45, 'premium': 46, 'reminder': 47, 'bundle': 48, 'match': 49, 'mailbox': 50, 'news': 51, 'streak.check': 52, 'streak.mini': 53, 'streak.play': 54, 'test': 99};
  // daily, premium, reminder and bundle are chosen per Riot account (alerts.dart).
  static const _defaults = {'update': true, 'reset': false, 'wishlist': true, 'night': true, 'patch': true, 'daily': true, 'premium': true, 'reminder': true, 'bundle': true, 'mailbox': true, 'news': true, 'match': true, 'streak.check': true, 'streak.mini': true, 'streak.play': true};

  bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  /// The payload of the notification the player tapped ('chat:<account>:<friend>', …).
  static final ValueNotifier<String?> tapped = ValueNotifier(null);

  bool isOn(String key) => _prefs?.getBool('notif.$key') ?? _defaults[key] ?? false;

  Future<void> setOn(String key, bool on) async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setBool('notif.$key', on);
    if (on) await requestPermission();
    await scheduleStoreReset();
    notifyListeners();
  }

  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
    if (_ready || !supported) return;
    try {
      tzdata.initializeTimeZones();
      await _plugin.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
        macOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
        linux: LinuxInitializationSettings(defaultActionName: 'Open VALOWISH'),
        windows: WindowsInitializationSettings(
          appName: 'VALOWISH',
          appUserModelId: 'AlexGodly.VALOWISH',
          guid: '3b9e6c41-7d2a-4f85-b1c6-5e0a9d8f2c37',
        ),
      ), onDidReceiveNotificationResponse: (r) => tapped.value = r.payload);
      _ready = true;
      try {
        final launch = await _plugin.getNotificationAppLaunchDetails();
        if (launch?.didNotificationLaunchApp == true) tapped.value = launch!.notificationResponse?.payload;
      } catch (_) {}
    } catch (_) {
      _ready = false;
    }
    await scheduleStoreReset();
  }

  /// Asks for permission to show notifications (Android 13+, iOS).
  Future<bool> requestPermission() async {
    await init();
    try {
      if (Platform.isAndroid) {
        final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        return await android?.requestNotificationsPermission() ?? true;
      }
      if (Platform.isMacOS) {
        final mac = _plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>();
        return await mac?.requestPermissions(alert: true, sound: true, badge: false) ?? false;
      }
      if (Platform.isIOS) {
        final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
        return await ios?.requestPermissions(alert: true, sound: true, badge: false) ?? false;
      }
    } catch (_) {}
    return true;
  }

  /// 43.0: opened, a notification shows its whole title and text, on every
  /// phone: Android cuts both to one line unless it is told otherwise. The title
  /// is repeated in the text when it is too long for its own line.
  static BigTextStyleInformation fullText(String title, String body) => BigTextStyleInformation(
        title.length > 34 ? '$title\n$body' : body,
        contentTitle: title,
      );

  NotificationDetails _details(String key, String title, String body, {int slot = 0}) {
    final channel = const {'update': 'Updates', 'reset': 'Store reset', 'wishlist': 'Wishlist in your store', 'night': 'Night Market', 'patch': 'VALORANT patch notes',
          'daily': 'Daily Store', 'premium': 'Premium skins in your store', 'reminder': 'Store reminder', 'bundle': 'New bundles', 'mailbox': 'Riot Messages', 'news': 'VALOWISH news', 'match': 'Match found', 'streak.check': 'Check-in streak', 'streak.mini': 'Minigames streak', 'streak.play': 'VALORANT streak'}[key] ?? 'Test';
    return NotificationDetails(
      // A group of its own: Android puts four loose ones in a pile, each cut short.
      android: AndroidNotificationDetails(key, channel, channelDescription: channel, importance: Importance.defaultImportance, groupKey: 'vw.$key.$slot', styleInformation: fullText(title, body)),
      iOS: const DarwinNotificationDetails(),
      macOS: const DarwinNotificationDetails(),
      linux: const LinuxNotificationDetails(),
      windows: const WindowsNotificationDetails(),
    );
  }

  /// [slot]: the Riot account, so one account's alert never replaces another's.
  Future<void> show(String key, String title, String body, {bool force = false, int slot = 0}) async {
    if (!supported || (!force && !isOn(key))) return;
    await init();
    if (!_ready) return;
    try {
      await _plugin.show((_ids[key] ?? 0) + slot * 1000, title, body, _details(key, title, body, slot: slot));
    } catch (_) {}
  }

  /// Riot chat messages and friends coming online (9.0), each with its own id so
  /// several stay on screen; tapping opens VALOWISH on that chat.
  Future<void> showSocial(String channel, int id, String title, String body, {String? payload, String? group}) async {
    if (!supported) return;
    await init();
    if (!_ready) return;
    final name = channel == 'chat' ? 'Riot messages' : 'Friends online';
    try {
      await _plugin.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(channel, name,
              channelDescription: name, importance: Importance.high, priority: Priority.high, groupKey: group, styleInformation: fullText(title, body), category: channel == 'chat' ? AndroidNotificationCategory.message : AndroidNotificationCategory.social),
          iOS: DarwinNotificationDetails(threadIdentifier: group),
          macOS: DarwinNotificationDetails(threadIdentifier: group),
          linux: const LinuxNotificationDetails(),
          windows: const WindowsNotificationDetails(),
        ),
        payload: payload,
      );
    } catch (_) {}
  }

  /// 35.0: Minigames notifications (gifts, trades, sales, drops, invites), a
  /// channel for each kind so the phone's own settings can mute them too.
  Future<void> showMini(String kind, int id, String title, String body) async {
    if (!supported) return;
    await init();
    if (!_ready) return;
    final name = const {'trade': 'Trade offers', 'gift': 'Gifts from players', 'sold': 'Market sales', 'drop': 'Drops from VALOWISH', 'party': 'Party invites', 'code': 'Gift codes', 'friend': 'Friend requests'}[kind] ?? 'Minigames';
    final high = kind == 'party' || kind == 'trade';
    try {
      await _plugin.show(
        200000 + id,
        title,
        body.isEmpty ? null : body,
        NotificationDetails(
          android: AndroidNotificationDetails('mini.$kind', name, channelDescription: name, importance: high ? Importance.high : Importance.defaultImportance, priority: high ? Priority.high : Priority.defaultPriority, groupKey: 'mini.$kind', styleInformation: fullText(title, body)),
          iOS: const DarwinNotificationDetails(threadIdentifier: 'mini'),
          macOS: const DarwinNotificationDetails(threadIdentifier: 'mini'),
          linux: const LinuxNotificationDetails(),
          windows: const WindowsNotificationDetails(),
        ),
        payload: 'mini:$kind',
      );
    } catch (_) {}
  }

  final Map<String, Timer> _desktopLater = {};

  /// 25.0: one notification at [when] (local time), replacing the last one for
  /// [key]. Phones schedule it with the system; desktops while VALOWISH is open.
  Future<void> showAt(String key, DateTime when, String title, String body) async {
    if (!supported || !isOn(key)) return;
    await init();
    if (!_ready) return;
    await cancel(key);
    final wait = when.difference(DateTime.now());
    if (wait.isNegative) return;
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      _desktopLater[key] = Timer(wait, () => show(key, title, body));
      return;
    }
    try {
      await _plugin.zonedSchedule(_ids[key] ?? 0, title, body, tz.TZDateTime.from(when.toUtc(), tz.UTC), _details(key, title, body), androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle);
    } catch (_) {}
  }

  Future<void> cancel(String key) async {
    _desktopLater.remove(key)?.cancel();
    if (!supported || !_ready) return;
    try {
      await _plugin.cancel(_ids[key] ?? 0);
    } catch (_) {}
  }

  Future<void> test() async {
    await requestPermission();
    await show('test', 'VALOWISH', 'Notifications work on this device ✓', force: true);
  }

  /// "Your store has reset" every day at 00:00 UTC (the VALORANT store rotation).
  Future<void> scheduleStoreReset() async {
    if (!supported || !_ready) return;
    _desktopReset?.cancel();
    try {
      await _plugin.cancel(_ids['reset']!);
    } catch (_) {}
    // The automatic store check (see store_check.dart) sends its own, better
    // message with what's in the store; the plain reminder is for everyone else.
    if (!isOn('reset')) return;
    final now = DateTime.now().toUtc();
    final next = DateTime.utc(now.year, now.month, now.day + 1, 0, 1);
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      _desktopReset = Timer(next.difference(now), () async {
        await show('reset', 'VALORANT store reset', 'Your daily store has new offers. Open VALOWISH to check them.');
        await scheduleStoreReset();
      });
      return;
    }
    try {
      await _plugin.zonedSchedule(
        _ids['reset']!,
        'VALORANT store reset',
        'Your daily store has new offers. Open VALOWISH to check them.',
        tz.TZDateTime.from(next, tz.UTC),
        _details('reset', 'VALORANT store reset', 'Your daily store has new offers. Open VALOWISH to check them.'),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    } catch (_) {}
  }
}
