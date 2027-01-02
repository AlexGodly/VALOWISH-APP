// VALOWISH 43.0: Minigames as tabs: home, every game, the shop, gambling, the
// spins, multiplayer, your cards, the market and the leaderboards.
import 'package:flutter/material.dart';

import '../data/card_book.dart';
import '../data/multiplayer.dart';
import '../data/tab_layout.dart';
import 'card_shop.dart' show CardCollection, CardShopScreen, EarnCoins, ensureCardData;
import 'gambling.dart' show GamblingHub;
import 'leaderboards.dart' show LeaderboardsScreen;
import 'market_tab.dart' show MarketTab;
import 'minigames_screen.dart' show MinigamesScreen;
import 'multiplayer_screen.dart' show MultiplayerScreen;
import 'page_tabs.dart';
import 'tab_host.dart';
import 'wheel_reel.dart' show WheelReelScreen;
import 'widgets.dart';

/// Opens one of the Minigames tabs from elsewhere.
final ValueNotifier<String?> minigamesTabGo = ValueNotifier(null);

class MinigamesTabs extends StatefulWidget {
  const MinigamesTabs({super.key, this.only});

  /// Just this tab, shown on another page.
  final String? only;
  @override
  State<MinigamesTabs> createState() => _MinigamesTabsState();
}

class _MinigamesTabsState extends State<MinigamesTabs> {
  late String tab = widget.only ?? TabLayout.start('Minigames', 'hub');

  void _go() {
    final t = minigamesTabGo.value;
    if (t == null) return;
    minigamesTabGo.value = null;
    if (mounted) setState(() => tab = t);
  }

  @override
  void initState() {
    super.initState();
    if (widget.only != null) return;
    minigamesTabGo.addListener(_go);
    WidgetsBinding.instance.addPostFrameCallback((_) => _go());
  }

  @override
  void dispose() {
    minigamesTabGo.removeListener(_go);
    super.dispose();
  }

  Widget _body(AppScope s) => tab.contains(':')
      ? TabHost(tab)
      : switch (tab) {
          'play' => const MinigamesScreen(embedded: true, part: 'play'),
          'shop' => const CardShopScreen(embedded: true),
          'gamble' => const GamblingHub(embedded: true),
          'spins' => const WheelReelScreen(embedded: true),
          'multi' => const MultiplayerScreen(embedded: true),
          'cards' => const CardCollection(embedded: true),
          'market' => const MarketTab(),
          'boards' => const LeaderboardsScreen(embedded: true),
          'earn' => EarnCoins(book: CardBook(s.data)),
          _ => const MinigamesScreen(embedded: true, part: 'hub'),
        };

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        ensureCardData(s);
        if (widget.only != null) return _body(s);
        return ListenableBuilder(
          listenable: Mp.instance,
          builder: (context, _) {
            final tabs = TabLayout.arrange<TabInfo>(context, 'Minigames', TabLayout.catalog['Minigames']!, (t) => t, make: (t) => t);
            if (!tabs.any((t) => t.id == tab)) tab = tabs.firstOrNull?.id ?? 'hub';
            return TabbedPage(
              page: 'Minigames',
              tabs: [for (final t in tabs) (id: t.id, label: t.label, icon: t.icon, count: t.id == 'multi' && Mp.instance.inRoom ? Mp.instance.people.length : 0)],
              tab: tab,
              onTab: (id) => setState(() => tab = id),
              child: KeyedSubtree(key: ValueKey('mg $tab'), child: _body(s)),
            );
          },
        );
      });
}
