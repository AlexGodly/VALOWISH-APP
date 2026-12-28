import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../platform/background_service.dart';
import '../platform/chat_watch.dart';
import '../platform/desktop_tray.dart';
import '../riot/riot_chat.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

/// Every friend we know of, from the open chat and every watched account.
List<(RiotFriend, String)> knownFriends() {
  final out = <String, (RiotFriend, String)>{};
  void add(RiotChat c) {
    final acc = c.account?.gameName ?? '';
    for (final f in c.friends.values) {
      if (f.request || f.outgoing || f.name.isEmpty) continue;
      out.putIfAbsent(f.puuid, () => (f, acc));
    }
  }

  add(RiotChat.instance);
  for (final c in ChatWatch.instance.chats.values) {
    add(c);
  }
  final l = out.values.toList()..sort((a, b) => a.$1.name.toLowerCase().compareTo(b.$1.name.toLowerCase()));
  return l;
}

/// Settings → Notifications: Riot messages and friends coming online (9.0).
class SocialNotifySettings extends StatefulWidget {
  const SocialNotifySettings({super.key});
  @override
  State<SocialNotifySettings> createState() => _SocialNotifySettingsState();
}

class _SocialNotifySettingsState extends State<SocialNotifySettings> {
  SharedPreferences? p;
  bool service = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final x = await SharedPreferences.getInstance();
    final r = await BackgroundService.running;
    if (mounted) setState(() {
      p = x;
      service = r;
    });
  }

  Future<void> _set(String k, Object v) async {
    await SocialNotifyPrefs.put(k, v);
    if (!mounted) return;
    await SocialNotify.refresh(startService: BackgroundService.apply);
    await DesktopTray.instance.apply();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = this.p;
    if (p == null) return const SizedBox(height: 40);
    final s = AppScope.of(context);
    final chat = SocialNotifyPrefs.chat(p), friends = SocialNotifyPrefs.friends(p);
    final off = SocialNotifyPrefs.chatOff(p);
    final when = SocialNotifyPrefs.when(p), who = SocialNotifyPrefs.who(p);
    final chosen = SocialNotifyPrefs.chosen(p);
    final android = !kIsWeb && Platform.isAndroid, ios = !kIsWeb && Platform.isIOS, desktop = DesktopTray.supported;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('RIOT MESSAGES & FRIENDS', style: VText.d(18, weight: FontWeight.w900)),
        const SizedBox(height: 2),
        const Muted('From every Riot account on this device, not only the one you\'re on.', size: 11),
        const SizedBox(height: 6),
        InfoSwitch(
          icon: Icons.forum_outlined,
          title: 'Message notifications',
          info: 'A notification for each new Riot chat message, on any of your Riot accounts. The chat you have open never notifies.',
          value: chat,
          onChanged: (v) => _set(SocialNotifyPrefs.kChat, v),
        ),
        if (chat && s.riot.accounts.length > 1)
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 4),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final a in s.riot.accounts)
                PremiumChip(
                  label: Text(a.gameName.isEmpty ? 'Riot account' : a.gameName),
                  selected: !off.contains(a.puuid),
                  onSelected: (v) async {
                    await SocialNotifyPrefs.toggleIn(SocialNotifyPrefs.kChatOff, a.puuid, !v);
                    await _load();
                  },
                ),
            ]),
          ),
        if (chat)
          InfoSwitch(
            icon: Icons.short_text,
            title: 'Show the message text',
            info: 'Off: notifications only say who wrote, not what they wrote.',
            value: SocialNotifyPrefs.preview(p),
            onChanged: (v) => _set(SocialNotifyPrefs.kPreview, v),
          ),
        InfoSwitch(
          icon: Icons.notifications_active_outlined,
          title: 'Friends coming online',
          info: 'A notification when a friend opens VALORANT (or comes online), for the players you choose or for everyone.',
          value: friends,
          onChanged: (v) => _set(SocialNotifyPrefs.kFriends, v),
        ),
        if (friends) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('WHEN', style: VText.m(10, color: VColors.muted, spacing: 1)),
              PremiumChip(label: const Text('They open VALORANT'), selected: when == 'valorant', onSelected: (_) => _set(SocialNotifyPrefs.kWhen, 'valorant')),
              PremiumChip(label: const Text('They come online'), selected: when == 'online', onSelected: (_) => _set(SocialNotifyPrefs.kWhen, 'online')),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('WHO', style: VText.m(10, color: VColors.muted, spacing: 1)),
              PremiumChip(label: Text('Players I choose · ${chosen.length}'), selected: who == 'chosen', onSelected: (_) => _set(SocialNotifyPrefs.kWho, 'chosen')),
              PremiumChip(label: const Text('Every friend'), selected: who == 'all', onSelected: (_) => _set(SocialNotifyPrefs.kWho, 'all')),
            ]),
          ),
          if (who == 'chosen')
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChooseAlertPlayers()));
                    await _load();
                  },
                  icon: const Icon(Icons.person_add_alt, size: 18),
                  label: const Text('CHOOSE PLAYERS'),
                ),
              ),
            ),
        ],
        if (!ios)
          InfoSwitch(
            icon: Icons.nights_stay_outlined,
            title: android ? 'Keep working when VALOWISH is closed' : 'Keep running in the tray when closed',
            info: android
                ? 'Messages, friend alerts and your Discord status keep coming while VALOWISH is closed. Android needs a notification for this: VALOWISH makes it silent and minimised, and you can hide it completely below. Off: only while VALOWISH is open.${service ? ' Running now.' : ''}'
                : desktop
                    ? 'Closing the window keeps VALOWISH in the tray (menu bar on Mac) so notifications keep coming. Quit from the tray menu. Off: closing quits.'
                    : '',
            value: SocialNotifyPrefs.background(p),
            onChanged: (v) => _set(SocialNotifyPrefs.kBackground, v),
          ),
        if (android && SocialNotifyPrefs.background(p))
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              OutlinedButton.icon(
                onPressed: BackgroundService.hideNotification,
                icon: const Icon(Icons.notifications_off_outlined, size: 18),
                label: const Text('HIDE THE BACKGROUND NOTIFICATION'),
              ),
              const SizedBox(height: 4),
              const Muted('Opens Android\'s setting for it: switch it off. VALOWISH keeps working in the background, and your message and friend notifications still show.', size: 11),
            ]),
          ),
        if (ios) const Muted('iPhone and iPad: notifications come while VALOWISH is open or was just used. Apple stops apps from keeping a chat connection after they close.', size: 11),
        InfoSwitch(
          icon: Icons.visibility_off_outlined,
          title: 'Stay offline on accounts you\'re not using',
          info: 'Watching an account for messages would show it online (on mobile) to its friends. On: those accounts stay offline to friends. The account you have open still shows online.',
          value: SocialNotifyPrefs.appearOffline(p),
          onChanged: (v) => _set(SocialNotifyPrefs.kOffline, v),
        ),
      ]),
    );
  }
}

/// Pick the players you get "came online" alerts for.
class ChooseAlertPlayers extends StatefulWidget {
  const ChooseAlertPlayers({super.key});
  @override
  State<ChooseAlertPlayers> createState() => _ChooseAlertPlayersState();
}

class _ChooseAlertPlayersState extends State<ChooseAlertPlayers> {
  Set<String> chosen = {};
  String q = '';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => chosen = SocialNotifyPrefs.chosen(p));
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([RiotChat.instance, ChatWatch.instance]),
      builder: (context, _) {
        final all = knownFriends().where((x) => q.isEmpty || x.$1.riotId.toLowerCase().contains(q)).toList();
        return Scaffold(
          appBar: AppBar(title: Text('ALERT ME FOR · ${chosen.length}', style: VText.d(20, weight: FontWeight.w900))),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                TextField(onChanged: (v) => setState(() => q = v.trim().toLowerCase()), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search friends', isDense: true)),
                const SizedBox(height: 8),
                if (all.isEmpty) const Muted('Your friends show here once Riot chat is connected (open Riot, Friends, or wait a moment).', size: 12),
                for (final x in all)
                  CheckboxListTile(
                    value: chosen.contains(x.$1.puuid),
                    onChanged: (v) async {
                      setState(() => v == true ? chosen.add(x.$1.puuid) : chosen.remove(x.$1.puuid));
                      await SocialNotifyPrefs.toggleIn(SocialNotifyPrefs.kList, x.$1.puuid, v == true);
                    },
                    title: Text(x.$1.riotId, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text([if (x.$2.isNotEmpty) 'Friend of ${x.$2}', x.$1.online ? 'Online' : 'Offline'].join(' · ')),
                    secondary: Icon(Icons.circle, size: 12, color: x.$1.valorant != null ? VColors.green : x.$1.online ? VColors.gold : VColors.muted),
                  ),
              ]),
            ),
          ),
        );
      },
    );
  }
}
