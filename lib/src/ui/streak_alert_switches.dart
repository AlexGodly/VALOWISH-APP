// 25.0: the three streak reminder switches, shown in Settings › Notifications
// and on Earn WishCoins.
import 'package:flutter/material.dart';

import '../platform/notifications.dart';
import 'theme.dart';
import 'widgets.dart';

class StreakAlertSwitches extends StatelessWidget {
  const StreakAlertSwitches({super.key, this.panel = true});
  final bool panel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppNotifications.instance,
        builder: (context, _) {
          final n = AppNotifications.instance;
          Widget sw(String key, IconData icon, Color c, String title, String sub) => SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(icon, color: c),
                value: n.isOn(key),
                onChanged: n.supported ? (v) => n.setOn(key, v) : null,
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(sub, style: const TextStyle(fontSize: 11, color: VColors.muted)),
              );
          final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.notifications_active_outlined, color: VColors.amber, size: 20),
              const SizedBox(width: 8),
              Text('Streak reminders', style: VText.d(16, weight: FontWeight.w900)),
            ]),
            const SizedBox(height: 2),
            const Muted('A reminder in the evening when a streak is going and you haven\'t kept it up today.', size: 11),
            if (!n.supported) const Padding(padding: EdgeInsets.only(top: 6), child: Muted('Reminders work in the app on Android, iOS, Windows, Mac and Linux, not in the browser.', size: 11)),
            sw('streak.check', Icons.event_available, VColors.gold, 'Check-in streak', 'Before your daily check-in streak (and its WishCoin boost) resets'),
            sw('streak.mini', Icons.sports_esports_outlined, VColors.violet, 'Minigames streak', 'When you haven\'t played a minigame yet today'),
            sw('streak.play', Icons.local_fire_department_outlined, VColors.red, 'VALORANT streak', 'When you haven\'t played a VALORANT match yet today (any mode)'),
          ]);
          return panel ? Panel(child: body) : body;
        },
      );
}
