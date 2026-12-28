// Store alerts for one Riot account: what to be told about, when the last and
// next check run, a test notification, the system notification settings and
// how it works.
import 'package:flutter/material.dart';

import '../platform/alerts.dart';
import '../platform/notifications.dart';
import '../platform/store_check.dart';
import 'theme.dart';
import 'widgets.dart';

void openAlertSettings(BuildContext context, String puuid) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AlertSettingsScreen(puuid: puuid), settings: const RouteSettings(name: 'Alerts')));

String _when(DateTime t) {
  final l = t.toLocal();
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final clock = '${two(l.hour)}:${two(l.minute)}';
  final day = DateTime(l.year, l.month, l.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  return switch (day) { 0 => 'Today $clock', -1 => 'Yesterday $clock', 1 => 'Tomorrow $clock', _ => '${l.day}/${l.month} $clock' };
}

class AlertSettingsScreen extends StatefulWidget {
  const AlertSettingsScreen({super.key, required this.puuid});
  final String puuid;
  @override
  State<AlertSettingsScreen> createState() => _AlertSettingsScreenState();
}

class _AlertSettingsScreenState extends State<AlertSettingsScreen> {
  bool checking = false;

  @override
  void initState() {
    super.initState();
    AccountAlerts.instance.load();
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final account = s.riot.byId(widget.puuid);
      final al = AccountAlerts.instance;
      final n = AppNotifications.instance;
      final active = s.riot.active?.puuid == widget.puuid && s.data.profileId == widget.puuid;
      return Scaffold(
        appBar: AppBar(title: const Text('STORE ALERTS')),
        body: ListenableBuilder(
          listenable: al,
          builder: (context, _) {
            final master = al.enabled(widget.puuid);
            final last = al.lastCheck(widget.puuid);
            final next = al.nextCheck(widget.puuid, background: backgroundChecksSupported && s.riot.autoLoad);
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
                  Text(account?.riotId ?? 'Riot account', style: VText.d(24, weight: FontWeight.w900)),
                  Muted('${account?.region.toUpperCase() ?? ''}${active ? ', the account you\'re using' : ''}', size: 13),
                  const SizedBox(height: 12),
                  if (!n.supported)
                    const Panel(accent: VColors.gold, child: Muted('Notifications work on Android, iOS and Windows. Your choices are still saved here.', size: 12)),
                  Panel(
                    accent: master ? VColors.green : null,
                    padding: EdgeInsets.zero,
                    child: SwitchListTile(
                      secondary: Icon(master ? Icons.notifications_active : Icons.notifications_off_outlined, color: master ? VColors.green : VColors.muted),
                      value: master,
                      onChanged: (v) => al.set(widget.puuid, 'on', v),
                      title: const Text('Receive store alerts', style: TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: const Text('Everything below, for this Riot account', style: TextStyle(fontSize: 11, color: VColors.muted)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Eyebrow('tell me about'),
                  const SizedBox(height: 6),
                  Panel(
                    padding: EdgeInsets.zero,
                    child: Column(children: [
                      for (final k in kAlertKinds)
                        SwitchListTile(
                          secondary: Icon(switch (k.key) {
                            'daily' => Icons.storefront,
                            'premium' => Icons.diamond_outlined,
                            'wishlist' => Icons.favorite_border,
                            'reminder' => Icons.alarm,
                            'night' => Icons.nightlight_round,
                            _ => Icons.inventory_2_outlined,
                          }, color: master ? VColors.red : VColors.dim),
                          value: al.raw(widget.puuid, k.key, main: active),
                          onChanged: master ? (v) => al.set(widget.puuid, k.key, v) : null,
                          title: Text(k.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(k.detail, style: const TextStyle(fontSize: 11, color: VColors.muted)),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  const Eyebrow('checks'),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(child: StatTile(last == null ? 'NOT YET' : _when(last), 'LAST CHECK')),
                    const SizedBox(width: 8),
                    Expanded(child: StatTile(s.riot.autoLoad ? _when(next) : 'OFF', 'NEXT CHECK')),
                  ]),
                  if (al.lastResult(widget.puuid).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Muted(al.lastResult(widget.puuid), size: 12.5)),
                  if (!s.riot.autoLoad)
                    const Padding(padding: EdgeInsets.only(top: 6), child: Muted('Checks are off: turn on "Load my store automatically" in Riot accounts.', size: 11)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(
                      onPressed: checking || account == null || account.needsSignIn
                          ? null
                          : () async {
                              setState(() => checking = true);
                              if (active) {
                                await runStoreCheck(s.data, s.catalog, s.riot, force: true);
                              } else if (await checkOtherStores(s.data, s.catalog, s.riot, only: widget.puuid) == 0 && context.mounted) {
                                toast(context, 'Riot didn\'t answer for this account. Try again in a few minutes.');
                              }
                              if (mounted) setState(() => checking = false);
                            },
                      icon: checking ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh, size: 18),
                      label: const Text('CHECK NOW'),
                    ),
                    OutlinedButton.icon(onPressed: n.test, icon: const Icon(Icons.send_outlined, size: 18), label: const Text('SEND A TEST NOTIFICATION')),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final ok = await AccountAlerts.openSystemSettings();
                        if (!ok && context.mounted) toast(context, 'Open your device settings and look for VALOWISH under Notifications.');
                      },
                      icon: const Icon(Icons.settings_outlined, size: 18),
                      label: const Text('SYSTEM NOTIFICATION SETTINGS'),
                    ),
                  ]),
                  if (account?.needsSignIn == true)
                    const Padding(padding: EdgeInsets.only(top: 6), child: Muted('Sign in to this account again and its store is checked too.', size: 12.5)),
                  const SizedBox(height: 16),
                  const Eyebrow('how it works'),
                  const SizedBox(height: 6),
                  Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final line in [
                      (Icons.schedule, 'Your store rotates at 00:00 UTC. VALOWISH reads it right after, once per store day.'),
                      if (backgroundChecksSupported)
                        (Icons.android, 'On Android it checks in the background about every 3 hours, even when the app is closed (Android may delay it to save battery).')
                      else
                        (Icons.desktop_windows_outlined, 'On this device it checks while VALOWISH is open: right after the reset, and each time your store loads.'),
                      (Icons.person_outline, 'Every signed-in Riot account is checked, one after the other, and each keeps its own choices. An alert says which account has the skin, and it looks at the wishlists of all your accounts.'),
                      (Icons.lock_outline, 'Nothing leaves your device: VALOWISH reads your store with your own Riot sign-in, like the game does.'),
                      (Icons.notifications_paused_outlined, 'No alert? Make sure notifications are allowed for VALOWISH in your system settings and that battery saving doesn\'t block it.'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Icon(line.$1, size: 18, color: VColors.muted),
                          const SizedBox(width: 10),
                          Expanded(child: Text(line.$2, style: VText.b(12))),
                        ]),
                      ),
                  ])),
                ]),
              ),
            );
          },
        ),
      );
    });
  }
}
