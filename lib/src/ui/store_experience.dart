// Store Experience: one page for how the stores look and open. Card reveal per
// store (or the same for all), prices and ownership, the share picture, and the
// wishlist hints. Everything here is a device setting.
import 'package:flutter/material.dart';

import '../data/store_prefs.dart';
import 'store_image.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> openStoreExperience(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (_) => const StoreExperienceScreen(), settings: const RouteSettings(name: 'Store Experience')));

class StoreExperienceScreen extends StatelessWidget {
  const StoreExperienceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('STORE EXPERIENCE'), actions: [
        IconButton(
          tooltip: 'Back to the defaults',
          icon: const Icon(Icons.restart_alt),
          onPressed: () async {
            if (await confirm(context, title: 'RESET STORE EXPERIENCE?', message: 'Every switch on this page goes back to its default.', ok: 'RESET')) {
              StorePrefs.instance.resetAll();
            }
          },
        ),
      ]),
      body: ListenableBuilder(
        listenable: StorePrefs.instance,
        builder: (context, _) {
          final p = StorePrefs.instance;
          Widget sw(String key, String title, {String? sub, IconData? icon, bool enabled = true}) => SwitchListTile(
                secondary: icon == null ? null : Icon(icon, color: VColors.red),
                title: Text(title),
                subtitle: sub == null ? null : Text(sub, style: VText.b(12, color: VColors.muted)),
                value: p.on(key),
                onChanged: enabled ? (v) => p.put(key, v) : null,
              );
          Widget reveal(String store, String title, IconData icon) => ListTile(
                leading: Icon(icon, color: VColors.red),
                title: Text(title),
                subtitle: Text(switch (p.revealMode(store)) { 'tap' => 'Tap to reveal', 'scratch' => 'Scratch to reveal (half the card opens it)', _ => 'Already revealed' }, style: VText.b(12, color: VColors.muted)),
                trailing: SegmentedButton<String>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: const [
                    ButtonSegment(value: 'tap', label: Text('TAP')),
                    ButtonSegment(value: 'scratch', label: Text('SCRATCH')),
                    ButtonSegment(value: 'off', label: Text('OPEN')),
                  ],
                  selected: {p.revealMode(store)},
                  onSelectionChanged: (v) {
                    if (p.on('reveal.same')) {
                      p.put('reveal.daily', v.first);
                      p.put('reveal.same', true);
                    } else {
                      p.put('reveal.$store', v.first);
                    }
                  },
                ),
              );
          Widget choice(String key, String title, IconData icon, List<(String, String)> opts) => ListTile(
                leading: Icon(icon, color: VColors.red),
                title: Text(title),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final o in opts)
                      ChoiceChip(label: Text(o.$2), selected: p.get<String>(key) == o.$1, onSelected: (_) => p.put(key, o.$1)),
                  ]),
                ),
              );
          Widget head(String t) => Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 4), child: Eyebrow(t));
          return ListView(padding: const EdgeInsets.only(bottom: 60), children: [
            head('CARD REVEAL'),
            sw('reveal.same', 'Same for all stores', icon: Icons.all_inclusive, sub: 'One choice for the Daily Store, Night Market, Accessories and Bundles.'),
            if (p.on('reveal.same'))
              reveal('daily', 'Every store', Icons.style_outlined)
            else ...[
              reveal('daily', 'Daily Store', Icons.storefront),
              reveal('night', 'Night Market', Icons.nightlight_round),
              reveal('accessories', 'Accessories', Icons.style_outlined),
            ],
            sw('reveal.effects', 'Reveal animation', icon: Icons.auto_awesome, sub: 'The lift, turn and flash, like the game\'s Night Market.'),
            sw('reveal.hideTier', 'Hide the tier before reveal', icon: Icons.lock_outline, sub: 'Face-down cards don\'t show their edition colour.'),
            sw('reveal.oneByOne', 'One by one', icon: Icons.filter_1, sub: 'Cards open in order: the next one unlocks when the one before it is revealed.'),
            sw('reveal.sound', 'Reveal sounds', icon: Icons.volume_up_outlined, sub: 'A whoosh as a card turns, a reveal sound and a scratch sound.'),
            sw('reveal.tierSound', 'Per-edition reveal sounds', icon: Icons.graphic_eq, sub: 'The higher the tier, the bigger the sound: Select chime → Deluxe shimmer → Premium chord → Exclusive riser and impact → Ultra full build-up. Off: one sound for every reveal.'),
            sw('night.alwaysTab', 'Always show the Night Market tab', icon: Icons.nightlight_outlined, sub: 'Off: the tab shows only while a Night Market is open. On: after it ends you still see your last one, waiting for the next.'),
            choice('card.theme', 'Card theme', Icons.palette_outlined, const [('tier', 'Tier colour'), ('red', 'Red'), ('violet', 'Violet'), ('gold', 'Gold'), ('teal', 'Teal')]),
            choice('card.flair', 'Flair', Icons.auto_awesome_outlined, const [('standard', 'Standard'), ('sparkle', 'Sparkle'), ('none', 'None')]),
            choice('card.afterglow', 'Afterglow', Icons.wb_sunny_outlined, const [('off', 'Off'), ('revealed', 'On revealed cards'), ('always', 'Always')]),
            ListTile(
              leading: const Icon(Icons.lightbulb_outline, color: VColors.red),
              title: const Text('Show the reveal tip again'),
              onTap: () {
                p.put('tip.reveal', true);
                toast(context, 'The tip shows next time your store opens face down.');
              },
            ),
            ListTile(
              leading: const Icon(Icons.replay, color: VColors.red),
              title: const Text('Hide all cards again'),
              subtitle: Text('Turn every store\'s cards face down to reveal them again.', style: VText.b(12, color: VColors.muted)),
              onTap: () {
                p.hideAgain();
                toast(context, 'All store cards are hidden again.');
              },
            ),
            head('PRICES AND OWNERSHIP'),
            sw('store.total', 'Store totals', icon: Icons.functions, sub: 'The total price of the Daily Store and of this week\'s Accessories.'),
            sw('own.balance', 'Balance preview', icon: Icons.account_balance_wallet_outlined, sub: 'Under each offer: your balance after buying it (VP, or Kingdom Credits for accessories), or the amount you still need. Nothing is bought.'),
            sw('own.marks', 'Show owned items', icon: Icons.check_circle_outline, sub: 'Marks on skins and accessories you already own in the Daily Store and Accessories.'),
            sw('own.chromas', 'Show variant colours', icon: Icons.palette_outlined, sub: 'The colour swatches of each offer\'s variants under the card.'),
            sw('own.bundleExcl', 'Bundle price without owned items', icon: Icons.inventory_2_outlined, sub: 'What a bundle costs you when you already own some of it.'),
            head('TOP BAR CURRENCIES'),
            Builder(builder: (context) {
              final order = p.get<String>('wallet.order').split(',').where((x) => const ['vp', 'rp', 'kc'].contains(x)).toList();
              for (final x in const ['vp', 'rp', 'kc']) {
                if (!order.contains(x)) order.add(x);
              }
              const names = {'vp': 'VALORANT Points', 'rp': 'Radianite Points', 'kc': 'Kingdom Credits'};
              void move(int i, int by) {
                final j = i + by;
                if (j < 0 || j >= order.length) return;
                final t = order[i];
                order[i] = order[j];
                order[j] = t;
                p.put('wallet.order', order.join(','));
              }
              return Column(children: [
                for (final (i, x) in order.indexed)
                  ListTile(
                    dense: true,
                    leading: Text('${i + 1}', style: VText.d(18, color: VColors.red)),
                    title: Text(names[x]!),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(tooltip: 'Up', icon: const Icon(Icons.arrow_upward, size: 18), onPressed: i == 0 ? null : () => move(i, -1)),
                      IconButton(tooltip: 'Down', icon: const Icon(Icons.arrow_downward, size: 18), onPressed: i == order.length - 1 ? null : () => move(i, 1)),
                    ]),
                  ),
              ]);
            }),
            head('SHARE PICTURE'),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6), child: ImageOptions()),
            head('WISHLIST'),
            sw('wish.highlight', 'Highlight wishes in the store', icon: Icons.favorite_border),
            sw('wish.daily', 'Wished items in the Daily Store', icon: Icons.storefront_outlined, enabled: p.on('wish.highlight')),
            sw('wish.night', 'Wished items in the Night Market', icon: Icons.nightlight_outlined, enabled: p.on('wish.highlight')),
            sw('wish.accessories', 'Wished items in accessories', icon: Icons.style_outlined, enabled: p.on('wish.highlight')),
            sw('wish.lastSeen', 'Show how often an offer was in your store', icon: Icons.history, sub: 'From your Shop History: seen N times, last time.'),
            sw('wish.daysWaited', 'Show days waited', icon: Icons.hourglass_bottom, sub: 'How long ago you wished for an offer.'),
            head('RATINGS'),
            sw('rate.show', 'Show ratings and reviews', icon: Icons.star_outline, sub: 'Community ratings on skin pages. Rating needs a VALOWISH account.'),
            sw('rate.cards', 'Ratings on store cards', icon: Icons.star_half, enabled: p.on('rate.show')),
            sw('rate.others', 'Reviews from others', icon: Icons.forum_outlined, enabled: p.on('rate.show')),
            sw('rate.daily', 'Ratings on Daily Store offers', icon: Icons.storefront_outlined, enabled: p.on('rate.show') && p.on('rate.cards')),
            sw('rate.night', 'Ratings on Night Market offers', icon: Icons.nightlight_outlined, enabled: p.on('rate.show') && p.on('rate.cards')),
            sw('rate.accessories', 'Ratings on accessory offers', icon: Icons.style_outlined, enabled: p.on('rate.show') && p.on('rate.cards')),
          ]);
        },
      ),
    );
  }
}
