import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../platform/notifications.dart';
import 'theme.dart';
import 'widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SETTINGS')),
      body: Live(builder: (context, s) {
        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          const Eyebrow('game catalog'),
          const SizedBox(height: 6),
          Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s.catalog.kind('skins').length} skins loaded', style: const TextStyle(fontWeight: FontWeight.w800)),
            const Muted('From valorant-api.com (unofficial, public). Refreshed automatically every 18 hours.', size: 11),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: s.catalog.isLoading('skins') ? null : () async {
                await s.catalog.ensure('skins', force: true);
                if (context.mounted) toast(context, s.catalog.error ?? 'Catalog refreshed');
              },
              child: Text(s.catalog.isLoading('skins') ? 'REFRESHING…' : 'REFRESH NOW'),
            ),
          ])),
          const SizedBox(height: 16),
          const Eyebrow('updates'),
          const SizedBox(height: 6),
          Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('Version $kAppVersionLabel', style: const TextStyle(fontWeight: FontWeight.w800))),
              s.updater.checking
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : OutlinedButton(onPressed: () => s.updater.check(), child: const Text('CHECK FOR UPDATES')),
            ]),
            if (s.updater.message != null) Padding(padding: const EdgeInsets.only(top: 6), child: Muted(s.updater.message!)),
            if (s.updater.available)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilledButton.icon(
                  onPressed: () => launchUrl(Uri.parse(s.updater.url), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text('DOWNLOAD ${s.updater.latestName.toUpperCase()}'),
                ),
              ),
            const SizedBox(height: 4),
            const Muted('VALOWISH checks for a new version when it opens (at most every 12 hours).', size: 11),
          ])),
          const SizedBox(height: 16),
          const Eyebrow('notifications'),
          const SizedBox(height: 6),
          ListenableBuilder(
            listenable: AppNotifications.instance,
            builder: (context, _) {
              final n = AppNotifications.instance;
              if (!n.supported) return const Panel(child: Muted('Notifications are available on Android, iOS and Windows.', size: 12));
              return Panel(child: Column(children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: n.isOn('update'),
                  onChanged: (v) => n.setOn('update', v),
                  title: const Text('New version', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('When a new VALOWISH version is out', style: TextStyle(fontSize: 11, color: VColors.muted)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: n.isOn('reset'),
                  onChanged: (v) => n.setOn('reset', v),
                  title: const Text('Store reset', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Every day when your VALORANT store gets new offers (00:00 UTC)', style: TextStyle(fontSize: 11, color: VColors.muted)),
                ),
                Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: n.test, child: const Text('SEND A TEST NOTIFICATION'))),
              ]));
            },
          ),
          const SizedBox(height: 16),
          const Eyebrow('about'),
          const SizedBox(height: 6),
          Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('VALOWISH', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, letterSpacing: 2)),
            Muted('Version $kAppVersionLabel · matches website v$kWebsiteVersion'),
            const SizedBox(height: 4),
            const Muted('By Alex Godly. Unofficial fan project — not affiliated with or endorsed by Riot Games.', size: 11),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton(onPressed: () => launchUrl(Uri.parse(kWebsiteUrl), mode: LaunchMode.externalApplication), child: const Text('OPEN WEBSITE')),
              OutlinedButton(onPressed: () => launchUrl(Uri.parse('$kRepoUrl/releases/latest'), mode: LaunchMode.externalApplication), child: const Text('LATEST RELEASE')),
            ]),
          ])),
          const SizedBox(height: 16),
          const Panel(child: Muted('Your data is saved on this device and, when you log in (Profile), synced with the VALOWISH website account.', size: 11)),
          const SizedBox(height: 8),
          const Center(child: Text('ALEX GODLY', style: TextStyle(color: VColors.muted, fontSize: 10, letterSpacing: 3))),
        ]);
      }),
    );
  }
}
