import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../platform/discord_rpc.dart';
import '../platform/discord_mobile.dart';
import '../platform/background_service.dart';
import 'theme.dart';
import 'widgets.dart';

/// Settings → Discord (10.0): your Discord status from VALOWISH and VALORANT.
class DiscordSettings extends StatefulWidget {
  const DiscordSettings({super.key});
  @override
  State<DiscordSettings> createState() => _DiscordSettingsState();
}

class _DiscordSettingsState extends State<DiscordSettings> {
  SharedPreferences? p;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((x) {
      if (mounted) setState(() => p = x);
    });
  }

  Future<void> _set(String k, bool v) async {
    await p!.setBool(k, v);
    setState(() {});
    await DiscordRpc.instance.settingsChanged();
    await DiscordMobile.instance.settingsChanged();
  }

  @override
  Widget build(BuildContext context) {
    final p = this.p;
    if (p == null) return const SizedBox(height: 40);
    bool on(String k) => DiscordPrefs.get(p, k);
    return ListenableBuilder(
      listenable: Listenable.merge([DiscordRpc.instance, DiscordMobile.instance]),
      builder: (context, _) {
        final pc = DiscordRpc.supported;
        final r = DiscordRpc.instance, m = DiscordMobile.instance;
        final ok = pc ? r.connected : m.linked;
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(ok ? Icons.check_circle : Icons.radio_button_unchecked, size: 18, color: ok ? VColors.green : VColors.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  pc
                      ? (r.connected ? 'Connected to Discord${r.discordUser.isEmpty ? '' : ' as ${r.discordUser}'} · ${r.status}' : r.status)
                      : (m.linked ? 'Linked to Discord${m.user.isEmpty ? '' : ' as ${m.user}'} · ${m.status}' : m.status),
                  style: VText.b(12, color: ok ? VColors.text : VColors.muted),
                ),
              ),
            ]),
            const SizedBox(height: 6),
            Muted(
                pc
                    ? 'Works whenever the Discord app runs on this computer: nothing to link. VALOWISH keeps it going from the tray when you close its window.'
                    : 'Link your Discord account once on this phone. Your status shows while VALOWISH runs${m.androidBackground ? ', also in the background' : ''}.',
                size: 11),
            if (!pc) ...[
              const SizedBox(height: 8),
              if (!m.available)
                const Muted('This copy of VALOWISH was built without Discord\'s SDK, so it can\'t link Discord. Install VALOWISH from the official release.', size: 11)
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (m.linked)
                      OutlinedButton.icon(
                        onPressed: () async {
                          await m.unlink();
                          BackgroundService.discordChanged(unlinked: true);
                        },
                        icon: const Icon(Icons.link_off, size: 18),
                        label: const Text('UNLINK DISCORD'),
                      )
                    else ...[
                      FilledButton.icon(
                        onPressed: () => m.link(context),
                        icon: const Icon(Icons.link, size: 18),
                        label: Text(m.expired || m.user.isNotEmpty ? 'LINK DISCORD AGAIN' : 'LINK DISCORD'),
                      ),
                      if (m.user.isNotEmpty)
                        TextButton(
                          onPressed: () async {
                            await m.unlink();
                            BackgroundService.discordChanged(unlinked: true);
                          },
                          child: const Text('UNLINK'),
                        ),
                    ],
                  ]),
                ),
            ],
            const SizedBox(height: 6),
            InfoSwitch(
              icon: Icons.discord,
              title: 'Discord status',
              info: 'Shows what you\'re doing on your Discord profile, for your friends.',
              value: on(DiscordPrefs.kOn),
              onChanged: (v) => _set(DiscordPrefs.kOn, v),
            ),
            if (on(DiscordPrefs.kOn)) ...[
              InfoSwitch(
                icon: Icons.apps,
                title: '"Playing VALOWISH" while you use the app',
                info: pc
                    ? 'When VALORANT isn\'t open: "Playing VALOWISH" with the page you\'re on, whenever VALOWISH runs on this computer (also behind other windows or in the tray).'
                    : 'When VALORANT isn\'t open: "Playing VALOWISH" with the page you\'re on, while VALOWISH is on screen.',
                value: on(DiscordPrefs.kApp),
                onChanged: (v) => _set(DiscordPrefs.kApp, v),
              ),
              InfoSwitch(
                icon: Icons.sports_esports_outlined,
                title: '"Playing VALORANT" with your game',
                info: 'When VALORANT is open on the Riot account selected in VALOWISH: the map, game mode, lobby / queue / agent select / live score, your agent and party. Other Riot accounts never show.',
                value: on(DiscordPrefs.kGame),
                onChanged: (v) => _set(DiscordPrefs.kGame, v),
              ),
              if (pc && on(DiscordPrefs.kGame))
                InfoSwitch(
                  icon: Icons.layers_clear_outlined,
                  title: 'Replace VALORANT\'s own status',
                  info: 'Discord already shows a plain "Playing VALORANT" when it sees the game. On: VALOWISH puts its details into that same status, so your profile shows one "Playing VALORANT" with the map, mode, score and rank. Off: VALOWISH adds its own second status. If Discord ever refuses, VALOWISH adds its own.',
                  value: on(DiscordPrefs.kReplace),
                  onChanged: (v) => _set(DiscordPrefs.kReplace, v),
                ),
              InfoSwitch(
                icon: Icons.military_tech_outlined,
                title: 'Rank in Competitive',
                info: 'In Competitive and Premier your rank shows (icon and text) instead of your agent.',
                value: on(DiscordPrefs.kRank),
                onChanged: (v) => _set(DiscordPrefs.kRank, v),
              ),
              InfoSwitch(
                icon: Icons.groups_outlined,
                title: 'Party size',
                info: '"Party 2/5" next to where you are, on one line. Hidden when you play alone.',
                value: on(DiscordPrefs.kParty),
                onChanged: (v) => _set(DiscordPrefs.kParty, v),
              ),
              InfoSwitch(
                icon: Icons.link,
                title: '"Get VALOWISH" button',
                info: 'A button on your status that opens the VALOWISH website.',
                value: on(DiscordPrefs.kButton),
                onChanged: (v) => _set(DiscordPrefs.kButton, v),
              ),
            ],
          ]),
        );
      },
    );
  }
}
