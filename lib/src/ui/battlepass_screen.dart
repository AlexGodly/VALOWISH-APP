import 'package:flutter/material.dart';

import 'theme.dart';
import 'widgets.dart';

/// Battle Pass, rank, match history and the party detector need the optional
/// Riot login, which comes in a later update. Nothing here is faked meanwhile.
class BattlePassScreen extends StatelessWidget {
  const BattlePassScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Widget line(IconData icon, String title, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Panel(
            padding: const EdgeInsets.all(12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: VColors.red),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 0.8)),
                const SizedBox(height: 2),
                Muted(text),
              ])),
            ]),
          ),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
      const Eyebrow('battle pass'),
      const SizedBox(height: 4),
      const Heading('Coming with Riot login', size: 26),
      const SizedBox(height: 8),
      const Muted('These need your Riot account. Login will be optional and off by default; everything else in VALOWISH works without it.'),
      const SizedBox(height: 16),
      line(Icons.military_tech, 'BATTLE PASS & EVENT PASS', 'Your tier, XP to the next tier and what\'s left to unlock.'),
      line(Icons.storefront, 'AUTOMATIC STORE', 'Your daily offers and Night Market filled in for you, with a reminder when the store resets.'),
      line(Icons.history, 'MATCH HISTORY & RANK', 'Recent matches, rank and peak rank, with party markers.'),
      line(Icons.groups, 'PARTY DETECTOR', 'Live during agent select and in-game: parties worked out from players\' recent games together, then confirmed after the match.'),
      line(Icons.switch_account, 'MULTIPLE RIOT ACCOUNTS', 'As many accounts as you want, switched in two taps.'),
    ]);
  }
}
