// 25.0: streak reminders. If a streak is going and you haven't kept it up
// today, VALOWISH reminds you in the evening (20:00 your time) before it's
// lost:
//   streak.check  the daily check-in streak (×1.1 up to ×5 on everything)
//   streak.mini   days in a row playing minigames
//   streak.play   days in a row with a VALORANT match (up to ×3)
// Each has its own switch (Settings › Notifications, and Earn WishCoins).
import 'dart:async';

import '../data/app_data.dart';
import '../data/json_util.dart';
import '../data/minigames.dart';
import 'notifications.dart';

class StreakAlerts {
  StreakAlerts._();
  static final StreakAlerts instance = StreakAlerts._();

  AppData? _d;
  Timer? _debounce;
  String _lastSig = '';

  static const kHour = 20;

  /// Starts watching the data; reminders follow every change.
  void attach(AppData d) {
    if (_d == d) return;
    _d?.removeListener(_changed);
    _d = d;
    d.addListener(_changed);
    AppNotifications.instance.addListener(_force);
    _changed();
  }

  void _force() {
    _lastSig = '';
    _changed();
  }

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), sync);
  }

  static String _utcDay(DateTime t) => t.toUtc().toIso8601String().substring(0, 10);

  /// What each streak is at, and whether today is already done.
  static ({int n, bool done}) _utcStreak(Map c) {
    final last = '${c['day'] ?? ''}';
    final now = DateTime.now();
    final today = _utcDay(now), yesterday = _utcDay(now.subtract(const Duration(days: 1)));
    if (last != today && last != yesterday) return (n: 0, done: false);
    return (n: (c['n'] as num?)?.toInt() ?? 0, done: last == today);
  }

  Future<void> sync() async {
    final d = _d;
    if (d == null) return;
    final n = AppNotifications.instance;
    if (!n.supported) return;
    final cb = asMap(d.root['cardBook']);
    final check = _utcStreak(asMap(cb['checkIn']));
    final play = _utcStreak(asMap(cb['playStreak']));
    final mini = MiniStats(d);
    final ms = asMap(mini.raw['streak']);
    final miniDone = '${ms['day'] ?? ''}' == MiniStats.today();
    final miniN = mini.streak;
    final sig = '${check.n}${check.done}|${play.n}${play.done}|$miniN$miniDone|${n.isOn('streak.check')}${n.isOn('streak.mini')}${n.isOn('streak.play')}|${MiniStats.today()}';
    if (sig == _lastSig) return;
    _lastSig = sig;

    final now = DateTime.now();
    var at = DateTime(now.year, now.month, now.day, kHour);
    if (!at.isAfter(now)) at = DateTime(now.year, now.month, now.day, 23, 0);
    // The UTC streaks end at 00:00 UTC; remind an hour before if that's sooner.
    final utcEnd = DateTime.utc(now.toUtc().year, now.toUtc().month, now.toUtc().day + 1).toLocal();
    final utcAt = utcEnd.subtract(const Duration(hours: 1)).isBefore(at) ? utcEnd.subtract(const Duration(hours: 1)) : at;

    Future<void> plan(String key, int count, bool done, DateTime when, String title, String body) async {
      if (count < 1 || done || !n.isOn(key) || !when.isAfter(now)) {
        await n.cancel(key);
        return;
      }
      await n.showAt(key, when, title, body);
    }

    await plan('streak.check', check.n, check.done, utcAt, 'Your ${check.n}-day check-in streak ends soon',
        'Open VALOWISH and check in to keep your ×${(1 + 0.1 * (check.n)).clamp(1, 5).toStringAsFixed(1)} WishCoin boost.');
    await plan('streak.mini', miniN, miniDone, at, 'Keep your ${miniN}-day minigames streak',
        'Play one minigame today so your streak doesn\'t reset.');
    await plan('streak.play', play.n, play.done, utcAt, 'Your ${play.n}-day VALORANT streak ends soon',
        'Play a VALORANT match today (any mode) to keep your ×${(1 + 0.1 * (play.n)).clamp(1, 3).toStringAsFixed(1)} streak boost.');
  }
}
