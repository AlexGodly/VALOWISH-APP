// VALOWISH 33.0: where your Riot data on the website comes from right now, and
// the switch for it in the app.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../data/store_prefs.dart';
import '../riot/riot_link.dart';
import 'theme.dart';
import 'widgets.dart';

/// Website: one line, live or the last copy.
class RiotLinkBar extends StatefulWidget {
  const RiotLinkBar({super.key});
  @override
  State<RiotLinkBar> createState() => _RiotLinkBarState();
}

class _RiotLinkBarState extends State<RiotLinkBar> {
  bool _looking = false;
  Future<void> _again() async {
    setState(() => _looking = true);
    await RiotLink.instance.again();
    await Future<void>.delayed(const Duration(seconds: 4));
    if (mounted) setState(() => _looking = false);
  }

  @override
  Widget build(BuildContext context) => !kIsWeb
      ? const SizedBox.shrink()
      : ListenableBuilder(
          listenable: RiotLink.instance,
          builder: (context, _) {
            final live = RiotLink.instance.live;
            final c = live ? VColors.green : VColors.amber;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                accent: c,
                padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                child: Row(children: [
                  Icon(live ? Icons.phonelink : Icons.phonelink_off, size: 18, color: c),
                  const SizedBox(width: 10),
                  Expanded(child: Text(live ? 'Riot data live from your VALOWISH app' : 'Showing the last copy. Open VALOWISH on your phone or computer for live Riot data.', style: VText.b(12))),
                  if (!live)
                    TextButton(
                      onPressed: _looking ? null : _again,
                      child: Text(_looking ? 'Looking…' : 'TRY again'),
                    ),
                ]),
              ),
            );
          },
        );
}

/// App: Settings › Account › Riot accounts.
class RiotLinkSwitch extends StatelessWidget {
  const RiotLinkSwitch({super.key});
  @override
  Widget build(BuildContext context) => kIsWeb
      ? const RiotLinkBar()
      : ListenableBuilder(
          listenable: Listenable.merge([RiotLink.instance, StorePrefs.instance]),
          builder: (context, _) {
            final at = RiotLink.instance.askedAt;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              InfoSwitch(
                icon: Icons.phonelink,
                title: 'Show my Riot accounts on the website',
                info: 'Log in to the same VALOWISH account on the website and your store, wallet, matches, rank and collection show there, with no Riot login. '
                    'They come straight from this device, encrypted, and nothing is saved on a server. The website can only look: it can\'t change anything on your Riot account.',
                value: StorePrefs.instance.on('riotLink.on'),
                onChanged: (v) => StorePrefs.instance.put('riotLink.on', v),
              ),
              if (at != null) Muted('The website last asked this device at ${TimeOfDay.fromDateTime(at).format(context)}.', size: 11),
            ]);
          },
        );
}
