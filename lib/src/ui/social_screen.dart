// The chat parts of the Riot tab: Riot friends, Inbox, friend Requests, Find a
// player and Riot Messages.
import 'package:flutter/material.dart';

import '../riot/riot_chat.dart';
import 'find_player.dart' show FindPlayerScreen;
import 'friends_screen.dart';
import 'mailbox_screen.dart';
import 'profiles.dart' show RiotNeeded;
import 'shell_tabs.dart';
import 'widgets.dart';

class SocialScreen extends StatelessWidget {
  const SocialScreen(this.tab, {super.key, required this.visible});
  final String tab;
  final bool visible;

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final riot = s.riot.active != null && !s.riot.active!.needsSignIn;
        final pad = ShellTabs.bottom(context) ? 180.0 : 60.0;
        if (tab == 'find') return FindPlayerScreen(embedded: true, showTitle: false, bottomPad: pad);
        return ListenableBuilder(
          listenable: RiotChat.instance,
          builder: (context, _) => ListView(key: PageStorageKey('social $tab'), padding: EdgeInsets.fromLTRB(16, 12, 16, pad), children: [
            if (!riot)
              const RiotNeeded(title: 'Friends and chat', why: 'Your Riot friends, chats and Riot Messages come from your Riot account.')
            else
              switch (tab) {
                'inbox' => const InboxView(),
                'requests' => const RequestsView(),
                'mail' => const MailboxView(padding: EdgeInsets.zero, embedded: true),
                _ => const FriendsView(showMail: false),
              },
          ]),
        );
      });
}
