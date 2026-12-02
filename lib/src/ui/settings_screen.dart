import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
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
