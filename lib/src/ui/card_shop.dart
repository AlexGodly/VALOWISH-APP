// 14.1: Coin shop and card collection (Minigames). Every VALORANT cosmetic is a
// collectible card bought with coins: a daily store of 4 skins and 4
// accessories, a weekly Night Market of 6, card packs, the collection tracker,
// duplicates to sell, and every way to earn coins. Nothing real is unlocked.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;

import '../riot/riot_client.dart' show RiotGameData;
import '../data/card_book.dart';
import '../data/card_economy.dart';
import '../data/catalog.dart';
import '../data/game_content.dart' show ContractDef;
import '../data/json_util.dart';
import '../data/minigames.dart';
import '../data/slice_sort.dart';
import '../data/store_prefs.dart';
import '../data/tcg_book.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../data/monthly_packs.dart';
import 'pack_rip.dart' show MonthlyPacksTab, SpinTab, showCard3D;
import 'cases_crates.dart' show BoxesTab, JackpotTab;
import 'wheel_reel.dart' show TokenBar, WheelReelTab;
import 'unique_colors.dart';
import '../engine/engine.dart' show fmt, uid;
import '../data/perf.dart';
import 'card_market.dart';
import 'collection_book.dart';
import 'cosmetics.dart' show itemColor;
import 'net_image.dart';
import 'minigames_extra.dart' show kWeeklyReward;
import 'pack_sfx.dart';
import 'purchase_ui.dart';
import 'reveal_card.dart';
import 'skin_page.dart' show openSkin;
import 'store_tabs.dart' show revealAllButton, RevealProgress;
import 'theme.dart';
import 'wishcoin.dart';
import 'widgets.dart';
import 'streak_alert_switches.dart';
import 'ui_sfx.dart';
import 'market_more.dart' show CardValueLine;
import 'notices_screen.dart' show NoticeSettings;

void ensureCardData(AppScope s) {
  for (final g in CardBook(s.data).activeGames) {
    TcgBook.instance.ensure(g);
  }
  for (final k in kCardKinds) {
    s.catalog.ensure(k.$1);
  }
}

/// Every card of one kind: a VALORANT kind from the catalog, or a card game.
List<Item> kindItems(AppScope s, String kind) => kind.startsWith('tcg:')
    ? (TcgBook.instance.games[kind.substring(4)]?.all ?? const [])
    : s.catalog.kind(kind).where(collectible).toList();

/// How many cards a kind has, without building them.
int kindCount(AppScope s, String kind) => kind.startsWith('tcg:') ? (TcgBook.instance.games[kind.substring(4)]?.length ?? 0) : kindItems(s, kind).length;

/// 16.0: one card of a long list without building it: a VALORANT item, or a
/// row of a card game made only while it's on screen.
class CardRef {
  const CardRef.item(Item this.it)
      : g = null,
        i = 0;
  const CardRef.row(TcgGame this.g, this.i) : it = null;
  final Item? it;
  final TcgGame? g;
  final int i;
  String get id => it?.id ?? g!.cardId(g!.rows[i]);
  Item get item => it ?? g!.make(i);
  String get name => it?.name ?? g!.nameAt(i);
  int get rank => it == null ? g!.tierOf(g!.rows[i]) : it!.editionInfo?.rank ?? -1;
}

/// A card picture from the web. On the website, Riot's Data Dragon pictures go
/// through the free wsrv.nl image service, because Riot's server doesn't let
/// other sites load them (the apps load them directly).
Widget cardPic(String url, {BoxFit fit = BoxFit.contain, Alignment alignment = Alignment.center, List<String> fallbacks = const [], Widget? missing}) {
  String web(String u) => kIsWeb && u.contains('dd.b.pvp.net') ? 'https://wsrv.nl/?url=${Uri.encodeComponent(u)}' : u;
  // 16.2: decoded for the card's real size (a little over, for crisp scaling),
  // not the whole screen: sharp, and light on memory with many cards.
  return LayoutBuilder(builder: (context, box) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final w = box.maxWidth.isFinite ? box.maxWidth : MediaQuery.sizeOf(context).width;
    final h = box.maxHeight.isFinite ? box.maxHeight : w * 1.5;
    // Cover fills the box, so the picture's other side may be larger: decode
    // by the bigger side for cover, the box width for contain.
    final side = fit == BoxFit.cover ? math.max(w, h) : w;
    return webImage(
      web(url),
      fallbacks: [for (final f in fallbacks) web(f)],
      fit: fit,
      alignment: alignment,
      filterQuality: FilterQuality.high,
      errorBuilder: missing == null ? null : (_, __, ___) => missing,
      cacheWidth: (side * dpr * 1.25).round().clamp(64, 2400),
    );
  });
}

Color cardColor(Item it) => it.kind.startsWith('tcg:') ? Color(tcgGame(it.kind.substring(4))?.color ?? 0xFF888888) : switch (it.kind) {
      'skins' => itemColor(it),
      'buddies' => VColors.amber,
      'playercards' => VColors.violet,
      'sprays' => VColors.green,
      'playertitles' => VColors.gold,
      _ => VColors.red,
    };

/// Desktop layout (15.0): pages stay at most 1280 wide, centered, and cards
/// keep a sensible size instead of stretching to fill a big window.
const double kPageMax = 1280;

/// 17.0: how wide a page may be. Small windows and phones use all of it; big
/// desktop windows (up to 4K) keep growing instead of a narrow column.
double pageMax(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  if (w <= kPageMax + 32) return w - 32;
  return (w * 0.92).clamp(kPageMax, 3000.0);
}

/// Cards get a little bigger on big screens, so they're not tiny on 4K.
double cardScale(BuildContext context) => (MediaQuery.sizeOf(context).width / 1920).clamp(1.0, 1.6);

EdgeInsets pagePad(BuildContext context, {double top = 4, double bottom = 120}) {
  final w = MediaQuery.sizeOf(context).width;
  final m = pageMax(context);
  final side = w > m + 32 ? (w - m) / 2 : 16.0;
  return EdgeInsets.fromLTRB(side, top, side, bottom);
}

/// How many cards fit in a row when each should be about [card] wide.
int gridCols(BuildContext context, double card, {int min = 2}) {
  final inner = pageMax(context) + 10;
  final n = (inner / (card * cardScale(context) + 10)).floor();
  return n < min ? min : n;
}

/// Like [gridCols], but for a fixed number of cards: the most columns that
/// fit (cards may shrink a little) with no row half empty, so 6 cards make
/// one row of 6 on desktop, or 3 rows of 2 on a phone.
int evenCols(BuildContext context, double card, int count, {int min = 2}) {
  final fit = gridCols(context, card * 0.75, min: min);
  if (count <= fit) return count < min ? min : count;
  for (var c = fit; c >= min; c--) {
    if (count % c == 0) return c;
  }
  return gridCols(context, card, min: min);
}

String coins(int n) => wishCoins(n);

/// 18.0: how VALORANT pays, in detail (Earn WishCoins › info button).
Future<void> showValorantEarnings(BuildContext context) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('HOW VALORANT PAYS'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('EVERY MATCH', style: VText.m(10)),
              for (final m in const [('Premier', 'premier'), ('Competitive', 'competitive'), ('Unrated', 'unrated'), ('Swiftplay', 'swiftplay')])
                Text('${m.$1}: ${fmt(CardBook.modeCoins(m.$2))}, +${fmt(CardBook.winCoins(m.$2))} for a win'),
              Text('Every other mode (and new ones): 1,000 to 1,500, +${CardBook.kOtherWin} for a win'),
              const SizedBox(height: 10),
              Text('ON TOP', style: VText.m(10)),
              Text('• The match\'s after-game XP, as WishCoins too\n• +${fmt(CardBook.kFirstWinCoins)} for the first win of the day (each account)\n• +${CardBook.kStreakCoins} per win in a row after the first (up to +${fmt(CardBook.kStreakCoins * CardBook.kStreakMax)})\n• ${CardBook.kKillCoins} per kill, ${CardBook.kAssistCoins} per assist, ${CardBook.kRoundCoins} per round won, ${CardBook.kPlantCoins} per spike plant\n• RR won in Competitive: ${CardBook.kRrCoins} × your rank multiplier per RR'),
              const SizedBox(height: 10),
              Text('MULTIPLIERS (WishCoins and XP)', style: VText.m(10)),
              const Text('• Rank: every division pays more, Iron 1 ×1.15 up to Radiant ×4.75, plus your RR and peak rank\n• Party: duo ×1.5, trio ×2, four ×2.5, five-stack ×3\n• Account level: up to ×2 at level 400\n• Check-in streak: +0.1 a day, up to ×5\n• Play streak (a match every day): +0.1 a day, up to ×3'),
              const SizedBox(height: 10),
              Text('ALSO', style: VText.m(10)),
              Text('• Weekly missions: ${fmt(CardBook.kMissionCoins)} each\n• Daily checkpoints: ${CardBook.kCheckpointCoins} each, plus ${CardBook.kCheckpointPartCoins} per part\n• Battle pass: each tier 100 more than the one before on its page, pages step by 100 more, epilogue tiers ${fmt(CardBook.kEpilogueTierCoins)}, +${CardBook.kPageDoneCoins} per page finished, 10,000 to 50,000 for finishing the pass\n• Riot account levels: ${CardBook.kRiotLevelCoins} each\n• Checking your store, Night Market and accessories\n• Things you finished before you had VALOWISH (battle pass tiers, levels) pay too, once.'),
            ]),
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('GOT IT'))],
      ),
    );

/// 17.0: buys 7 days of a perk (Quick sell, Bounty Hunter quick prices).
Future<void> buyPerkDialog(BuildContext context, CardBook book, String k) async {
  final p = MiniStats.kPerks[k]!;
  final on = book.stats.perkOn(k);
  final ok = await confirm(
    context,
    title: '${p.$1.toUpperCase()} FOR 7 DAYS?',
    message: '${switch (k) {
      'quicksell' => 'Sell cards instantly for WishCoins, without waiting for a player on the market.',
      _ => 'Quick price buttons: every edition and melee price, one tap.',
    }} ${on ? 'Adds 7 days to what you have left.' : ''} Costs ${coins(p.$2)}; you have ${coins(book.coins)}.',
    ok: 'BUY',
  );
  if (!ok || !context.mounted) return;
  toast(context, book.stats.buyPerk(k) ? '${p.$1} is on for 7 days' : 'You need ${coins(p.$2 - book.coins)} more.');
}

class CoinAmount extends StatelessWidget {
  const CoinAmount(this.n, {super.key, this.size = 15, this.color = VColors.gold, this.strike = false});
  final int n;
  final double size;
  final Color color;
  final bool strike;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        WishCoin(size: size + 3, dim: strike || color == VColors.muted),
        const SizedBox(width: 4),
        Text(fmt(n), style: VText.d(size, weight: FontWeight.w900, color: color).copyWith(decoration: strike ? TextDecoration.lineThrough : null)),
      ]);
}

/// A collectible card: rarity frame, art, name, how many you have.
class CollectCard extends StatefulWidget {
  const CollectCard({super.key, required this.item, this.count = 0, this.locked = false, this.onTap, this.footer, this.tag, this.big = false});
  /// Shown big (store slots, details): card games use their full-size picture.
  final bool big;
  final Item item;
  final int count;
  final bool locked;
  final VoidCallback? onTap;
  final Widget? footer;
  final Widget? tag;

  @override
  State<CollectCard> createState() => _CollectCardState();
}

/// Gun buddies and flex only come as small pictures: they're enlarged with a
/// sharp (Lanczos) resize on an image CDN, falling back to the original.
String sharpUrl(String url, int px) => 'https://wsrv.nl/?url=${Uri.encodeComponent(url)}&w=$px&h=$px&fit=inside&output=png';

class _CollectCardState extends State<CollectCard> {
  /// 16.1: tapping the lock shows the real card (tap again to hide it).
  bool peek = false;

  Item get item => widget.item;
  int get count => widget.count;
  bool get locked => widget.locked && !peek;
  VoidCallback? get onTap => widget.onTap;
  Widget? get footer => widget.footer;
  Widget? get tag => widget.tag;
  bool get big => widget.big;

  Widget _lockButton() => widget.locked
      ? Positioned.fill(
          child: Align(
            alignment: peek ? Alignment.topRight : Alignment.center,
            child: Padding(
              padding: EdgeInsets.only(top: peek ? 22 : 0, right: peek ? 2 : 0),
              child: IconButton(
                tooltip: peek ? 'Hide (you don\'t have this card)' : 'See this card',
                visualDensity: VisualDensity.compact,
                style: IconButton.styleFrom(backgroundColor: peek ? const VColor(0xAA000000) : null),
                onPressed: () => setState(() => peek = !peek),
                icon: Icon(peek ? Icons.lock_open : Icons.lock_outline, color: peek ? VColors.white : VColors.muted, size: peek ? 16 : 22),
              ),
            ),
          ),
        )
      : const SizedBox.shrink();

  @override
  Widget build(BuildContext context) {
    final c = cardColor(item);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final art = item.kind == 'playertitles'
        ? Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(item.name.toUpperCase(), textAlign: TextAlign.center, maxLines: 3, style: VText.d(15, weight: FontWeight.w900, color: VColors.gold)),
            ),
          )
        : item.kind == 'playercards'
            // The tall card art (largeArt), not the wide banner.
            ? Padding(padding: const EdgeInsets.all(4), child: webImage(item.icon.isNotEmpty ? item.icon : item.small, fit: BoxFit.contain))
            : item.kind == 'skins' || item.icon.isEmpty
                // 16.1: as big as the card allows, decoded for that size (sharp at any scale).
                ? Padding(padding: const EdgeInsets.all(6), child: LayoutBuilder(builder: (context, box) => Center(child: Art(item, height: box.maxHeight.isFinite ? box.maxHeight.clamp(40, 600).toDouble() : 90))))
                // Sprays, gun buddies and flex: their full-size picture, as big as the card allows.
                : item.kind == 'sprays'
                    ? Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 4), child: webImage(item.icon, fit: BoxFit.contain, filterQuality: FilterQuality.high))
                    // Gun buddies and flex: enlarged sharply to fill the card.
                    : Padding(
                        padding: const EdgeInsets.all(10),
                        child: LayoutBuilder(builder: (context, box) {
                          final side = (box.biggest.shortestSide.isFinite ? box.biggest.shortestSide : 120) * dpr;
                          final px = side <= 256 ? 256 : side <= 512 ? 512 : 1024;
                          // The HD (AI-upscaled) copy, then a sharp resize, then the original.
                          return webImage(hdArt(item) ?? sharpUrl(item.icon, px), fallbacks: [sharpUrl(item.icon, px), item.icon], fit: BoxFit.contain, filterQuality: FilterQuality.high, cacheWidth: (side * 1.25).round().clamp(64, 1024));
                        }),
                      );
    // Player cards fill the whole card with their tall art, sharp, with the
    // rarity and name over it.
    final tcg = item.kind.startsWith('tcg:');
    if (tcg || (item.kind == 'playercards' && (item.icon.isNotEmpty || item.small.isNotEmpty))) {
      // Card games: the light picture in small cards, the full one when the
      // card is shown big or wide (desktop, high GUI scale).
      // 16.2: card games always use the full picture (decoded at the card's
      // size); player cards use their HD copy.
      final hd = hdArt(item);
      final orig = tcg ? (item.icon.isNotEmpty ? item.icon : item.small) : (item.icon.isNotEmpty ? item.icon : item.small);
      // 31.0: CS2 skins and Fortnite items sit centred on a background in
      // their rarity's colour; cut-off outfits and sidekicks sit on the bottom.
      final cos = tcg ? cosmeticGame(item) : '';
      Widget pic0() => tcg && item.icon.isEmpty
          ? DrawnCard(item)
          : cos.isNotEmpty
          ? cosmeticArt(item, cos)
          : cardPic(hd ?? orig, fallbacks: [if (hd != null) orig, if (tcg && item.small.isNotEmpty && item.small != orig) item.small], fit: tcg ? BoxFit.contain : BoxFit.cover, alignment: Alignment.topCenter, missing: tcg ? DrawnCard(item) : null);
      Widget full = Material(
        shape: cutShape(cut: 10, side: BorderSide(color: locked ? VColors.line : c, width: locked ? 1 : 1.6)),
        clipBehavior: Clip.antiAlias,
        color: VColors.panel,
        child: Stack(fit: StackFit.expand, children: [
          if (locked)
            Opacity(opacity: 0.22, child: ColorFiltered(colorFilter: const ColorFilter.matrix(_grey), child: pic0()))
          else
            pic0(),
          // Tapping the art opens the card; it sits under the name and the
          // footer, so buttons there (Buy) still get their taps.
          if (onTap != null) Positioned.fill(child: Material(type: MaterialType.transparency, child: InkWell(onTap: onTap))),
          _lockButton(),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 6, 6, 10),
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xCC000000), Color(0x00000000)])),
              child: Row(children: [
                Expanded(child: Text(cardRarity(item).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8, color: locked ? const Color(0xFF9AA5AF) : c))),
                if (count > 1)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
                    child: Text('×$count', style: VText.b(10, weight: FontWeight.w900, color: Colors.black)),
                  ),
                if (tag != null) tag!,
              ]),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(6, 14, 6, 6),
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xE6000000)])),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.b(11, weight: FontWeight.w800, color: locked ? const Color(0xFF9AA5AF) : Colors.white)),
                if (footer != null) footer!,
              ]),
            ),
          ),
        ]),
      );
      return full;
    }
    Widget body = Container(
      decoration: ShapeDecoration(
        shape: cutShape(cut: 10, side: BorderSide(color: locked ? VColors.line : c, width: locked ? 1 : 1.6)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: locked ? [VColors.panel, VColors.panel] : [c.withValues(alpha: 0.32), VColors.panel, VColors.panel],
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 6, 0),
          child: Row(children: [
            Expanded(child: Text(cardRarity(item).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8, color: locked ? VColors.muted : c))),
            if (count > 1)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
                child: Text('×$count', style: VText.b(10, weight: FontWeight.w900, color: VColors.black)),
              ),
            if (tag != null) tag!,
          ]),
        ),
        Expanded(
          child: locked ? Opacity(opacity: 0.22, child: ColorFiltered(colorFilter: const ColorFilter.matrix(_grey), child: art)) : art,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
          child: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.b(11, weight: FontWeight.w800, color: locked ? VColors.muted : VColors.text)),
        ),
        if (footer != null) footer!,
      ]),
    );
    if (onTap != null) body = Material(type: MaterialType.transparency, child: InkWell(customBorder: cutShape(cut: 10), onTap: onTap, child: body));
    return widget.locked ? Stack(children: [Positioned.fill(child: body), _lockButton()]) : body;
  }

  static const _grey = <double>[0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0, 0, 0, 1, 0];
}

/// Counts down to the next store refresh.
class ShopClock extends StatefulWidget {
  const ShopClock({super.key, required this.seconds, this.color = VColors.muted});
  final int Function() seconds;
  final Color color;
  @override
  State<ShopClock> createState() => _ShopClockState();
}

class _ShopClockState extends State<ShopClock> {
  Timer? t;
  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.seconds();
    final d = s ~/ 86400, h = (s % 86400) ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.schedule, size: 14, color: widget.color),
      const SizedBox(width: 4),
      Text(d > 0 ? '${d}d ${two(h)}h ${two(m)}m' : '${two(h)}:${two(m)}:${two(sec)}', style: VText.b(12, weight: FontWeight.w800, color: widget.color)),
    ]);
  }
}

// ---------------------------------------------------------------- shop screen

class CardShopScreen extends StatefulWidget {
  const CardShopScreen({super.key, this.tab = 'store'});
  final String tab;
  @override
  State<CardShopScreen> createState() => _CardShopScreenState();
}

class _CardShopScreenState extends State<CardShopScreen> {
  late String tab = widget.tab;

  @override
  void initState() {
    super.initState();
    // WishCoins and cards other players sent (market sales, trades).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) takeDeliveries(context, AppScope.of(context));
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: TcgBook.instance, builder: (context, _) => Live(builder: (context, s) {
      ensureCardData(s);
      final book = CardBook(s.data);
      return Scaffold(
        appBar: AppBar(
          title: const Text('WISHCOIN SHOP'),
          actions: [
            Padding(padding: const EdgeInsets.only(right: 14), child: Center(child: CoinAmount(book.coins, size: 17))),
          ],
        ),
        body: Column(children: [
          // 19.0: the shop's tabs as icon tiles, each in its own colour.
          _ShopTabs(value: tab, onChanged: (k) => setState(() => tab = k)),
          // 21.0: Luck and Pirate tokens, switched on here.
          const TokenBar(),
          Expanded(
            child: switch (tab) {
              'night' => _NightTab(book: book),
              'market' => const MarketTab(),
              'vault' => const VaultTab(),
              'rip' => const MonthlyPacksTab(singles: false),
              'singles' => const MonthlyPacksTab(singles: true),
              'packs' => _PacksTab(book: book),
              'packages' => const SpinTab(),
              'cases' => const BoxesTab(kind: 'case'),
              'crates' => const BoxesTab(kind: 'crate'),
              'jackpot' => const JackpotTab(),
              'wheel' => const WheelReelTab(key: ValueKey('wheel'), kind: 'wheel'),
              'reel' => const WheelReelTab(key: ValueKey('reel'), kind: 'reel'),
              'collection' => const CardCollection(embedded: true),
              'earn' => EarnCoins(book: book),
              _ => _StoreTab(book: book),
            },
          ),
        ]),
      );
    }));
  }
}

Future<void> _buy(BuildContext context, CardBook book, Item it, int price, {String from = 'store'}) async {
  // 27.4: Pirate tokens need the WishCoins, Rare Pirate tokens don't.
  if (!book.canBuyStore(price)) {
    toast(context, 'You need ${coins(price - book.coins)} more. Play minigames or check Earn WishCoins.');
    return;
  }
  final dupe = book.has(it.id);
  final ok = await confirmPurchase(context,
      items: [it],
      price: price,
      balance: book.coins,
      where: from == 'night' ? 'Night Market' : 'Daily Store',
      token: book.storeToken(price),
      note: dupe ? 'You already have it, so this one is a duplicate you can sell later.' : '');
  if (!ok || !context.mounted) return;
  if (book.buy(it.id, price, it.name, from: from)) {
    final m = book.claimMilestones();
    await showPurchased(context, [it]);
    if (m > 0 && context.mounted) toast(context, 'Milestone +${coins(m)}');
  }
}

/// The store's price and buy action for a card, for the card viewer.
ViewerBuy _storeBuy(BuildContext context, AppScope s, Item it, {required bool night, int off = 0}) {
  final book = CardBook(s.data);
  final full = (cardPrice(s.data, it) * (night ? kNightMarkup : kStoreMarkup)).round();
  final price = off > 0 ? (full * (100 - off) / 100).round() : full;
  final bought = (night ? book.boughtNight : book.boughtToday).contains(it.id);
  return (
    price: price,
    where: night ? 'NIGHT MARKET PRICE${off > 0 ? ' · −$off%' : ''}' : 'DAILY STORE PRICE',
    done: bought,
    doneLabel: 'BOUGHT',
    label: 'BUY',
    buy: () => _buy(context, book, it, price, from: night ? 'night' : 'store'),
  );
}

Widget _offer(BuildContext context, AppScope s, CardBook book, String scope, List<String> queue, int i, String id, {int off = 0, bool night = false, bool big = false, List<String>? all, List<int>? offs}) {
  final it = cardItem(s.catalog, id);
  // 27.1: the Daily Store costs ×3 a card's value; the Night Market ×1.6
  // before its discount.
  final full = (cardPrice(s.data, it) * (night ? kNightMarkup : kStoreMarkup)).round();
  final price = off > 0 ? (full * (100 - off) / 100).round() : full;
  final bought = (night ? book.boughtNight : book.boughtToday).contains(id);
  final have = book.count(id);
  final face = CollectCard(
    item: it,
    big: big || it.kind.startsWith('tcg:'),
    count: book.count(id),
    // 17.0: swipe through the whole section from any of its cards.
    onTap: () => all == null ? openCardViewer(context, [it], 0, buyOf: (x) => _storeBuy(context, s, x, night: night, off: off)) : openCardViewer(context, [for (final x in all) cardItem(s.catalog, x)], i, buyOf: (x) {
          final k = all.indexOf(x.id);
          return _storeBuy(context, s, x, night: night, off: offs != null && k >= 0 && k < offs.length ? offs[k] : 0);
        }),
    tag: Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        margin: const EdgeInsets.only(left: 4),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        color: have > 0 ? VColors.line : VColors.green,
        child: Text(have > 0 ? 'HAVE IT' : 'NEW', style: VText.b(8, weight: FontWeight.w900, color: have > 0 ? VColors.text : VColors.black)),
      ),
      if (off > 0) Container(margin: const EdgeInsets.only(left: 4), padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), color: VColors.violet, child: Text('−$off%', style: VText.b(10, weight: FontWeight.w900))),
    ]),
    footer: Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: Column(children: [
        if (off > 0) CoinAmount(full, size: 11, color: VColors.muted, strike: true),
        const SizedBox(height: 2),
        SizedBox(
          width: double.infinity,
          child: bought
              ? const Center(child: Badge2('BOUGHT', VColors.green, small: true))
              : FilledButton(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 8), backgroundColor: book.coins >= price ? (night ? VColors.violet : VColors.red) : VColors.line),
                  onPressed: () => _buy(context, book, it, price, from: night ? 'night' : 'store'),
                  child: CoinAmount(price, size: 13, color: VColors.white),
                ),
        ),
      ]),
    ),
  );
  return RevealCard(scope: scope, cardKey: '$i', item: it, night: night, minHeight: 0, queue: queue, enabled: mgRevealOn(), child: face);
}

class _StoreTab extends StatelessWidget {
  const _StoreTab({required this.book});
  final CardBook book;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final st = book.dailyStore(s.catalog);
    if (st.skins.length < 4 || st.accessories.length < 4) return const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 10), Muted('Stocking today\'s store…')]));
    final day = CardBook.dayKey();
    return ListenableBuilder(
      listenable: StorePrefs.instance,
      builder: (context, _) {
        Widget group(String title, String sub, List<String> ids, String scope, Color color) {
          final keys = [for (var i = 0; i < ids.length; i++) '$i'];
          final sp = StorePrefs.instance;
          final shown = keys.where((k) => sp.isRevealed(scope, k)).length;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: VText.d(22, weight: FontWeight.w900)), Text(sub, style: VText.b(12, color: VColors.muted))])),
              if (mgRevealOn() && shown < keys.length) revealAllButton(() => revealAll(scope, keys)),
            ]),
            const SizedBox(height: 8),
            if (mgRevealOn()) RevealProgress(scope: scope, keys: keys, color: color),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: evenCols(context, 210, ids.length),
              shrinkWrap: true,
              clipBehavior: Clip.none,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 0.66,
              children: [for (var i = 0; i < ids.length; i++) _offer(context, s, book, scope, keys, i, ids[i], all: ids)],
            ),
          ]);
        }

        return ListView(padding: pagePad(context), children: [
          PremiumHero(
            icon: Icons.storefront,
            title: 'TODAY\'S STORE',
            subtitle: 'Yours alone and completely random: cards you have can show up, and some from your last store can come back. New store at 00:00 UTC.',
            color: VColors.red,
            trailing: ShopClock(seconds: CardBook.secondsToNextDay, color: VColors.red),
            stats: [('YOUR WISHCOINS', fmt(book.coins)), ('SKINS', '${st.skins.length}'), ('ACCESSORIES', '${st.accessories.length}')],
          ),
          const SizedBox(height: 16),
          const LimitedDrop(),
          if (book.tcgOn) ...[
            const SizedBox(height: 22),
            const LimitedDrop(tcg: true),
          ],
          const SizedBox(height: 22),
          group('WEAPON SKINS', 'Three times what they\'re worth today', st.skins, 'coin:$day:skins', VColors.red),
          const SizedBox(height: 22),
          group('ACCESSORIES', 'Cheaper than any weapon skin', st.accessories, 'coin:$day:acc', VColors.gold),
          if (book.tcgOn) ...[
            const SizedBox(height: 22),
            _anyGroup(context, s, book, day),
          ],
        ]);
      },
    );
  }
}

/// The 4 big "any card" slots: any VALORANT cosmetic or a card from your games.
Widget _anyGroup(BuildContext context, AppScope s, CardBook book, String day) {
  final ids = book.anySlots(s.catalog);
  final waiting = book.activeGames.where((g) => !TcgBook.instance.loaded(g)).toList();
  final scope = 'coin:$day:any';
  final keys = [for (var i = 0; i < ids.length; i++) '$i'];
  final sp = StorePrefs.instance;
  final shown = keys.where((k) => sp.isRevealed(scope, k)).length;
  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('ANY CARD', style: VText.d(22, weight: FontWeight.w900)),
        Text('4 big slots: VALORANT or your card games', style: VText.b(12, color: VColors.muted)),
      ])),
      if (mgRevealOn() && ids.isNotEmpty && shown < keys.length) revealAllButton(() => revealAll(scope, keys)),
    ]),
    const SizedBox(height: 8),
    if (ids.length < 4)
      Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Expanded(child: Muted(waiting.isEmpty ? 'Stocking the slots…' : 'Loading ${waiting.length} card game${waiting.length == 1 ? '' : 's'}…')),
        ]),
      )
    else ...[
      if (mgRevealOn()) RevealProgress(scope: scope, keys: keys, color: VColors.violet),
      const SizedBox(height: 10),
      GridView.count(
        crossAxisCount: evenCols(context, 240, ids.length),
        shrinkWrap: true,
        clipBehavior: Clip.none,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.6,
        children: [for (var i = 0; i < ids.length; i++) _offer(context, s, book, scope, keys, i, ids[i], big: true, all: ids)],
      ),
    ],
  ]);
}

/// One card, full page.
Future<void> showCardDetail(BuildContext context, Item it) => openCardViewer(context, [it], 0);

/// 28.4: a buy button in the card viewer, with the price where you opened it
/// (the store, the Night Market, the Vault, a bundle, the drop or a player's
/// listing). [buy] runs the usual purchase (confirmation, sounds and all).
typedef ViewerBuy = ({int price, String where, bool done, String doneLabel, String label, Future<void> Function() buy});

/// Cards full page, one per page: swipe left and right to go through them.
Future<void> openCardViewer(BuildContext context, List<Item> items, int start, {Map<String, int>? counts, String? owner, ViewerBuy? Function(Item it)? buyOf}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CardViewer(items: items, start: start < 0 ? 0 : start, counts: counts, owner: owner, buyOf: buyOf)));

class CardViewer extends StatefulWidget {
  const CardViewer({super.key, required this.items, this.start = 0, this.counts, this.owner, this.buyOf});
  final ViewerBuy? Function(Item it)? buyOf;
  final List<Item> items;
  final int start;
  /// Another collector's counts (their cards); null = yours.
  final Map<String, int>? counts;
  final String? owner;
  @override
  State<CardViewer> createState() => _CardViewerState();
}

class _CardViewerState extends State<CardViewer> {
  late final PageController pc = PageController(initialPage: widget.start);
  late int page = widget.start;

  @override
  void dispose() {
    pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.counts == null;
    return Live(builder: (context, s) {
      final book = CardBook(s.data);
      final n = widget.items.length;
      return Scaffold(
        backgroundColor: VColors.bg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: Text(n > 1 ? '${page + 1} / $n' : (widget.owner != null ? '@${widget.owner}' : 'CARD')),
        ),
        // 17.0: arrow keys and mouse dragging page through the cards on desktop,
        // with buttons on the sides.
        body: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowRight): () => pc.nextPage(duration: const Duration(milliseconds: 220), curve: Curves.easeOut),
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () => pc.previousPage(duration: const Duration(milliseconds: 220), curve: Curves.easeOut),
          },
          child: Focus(
            autofocus: true,
            child: Stack(children: [
              Positioned.fill(child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {...PointerDeviceKind.values}),
                child: PageView.builder(
          controller: pc,
          itemCount: n,
          onPageChanged: (i) => setState(() => page = i),
          itemBuilder: (context, i) {
            final it = widget.items[i];
            final c = cardColor(it);
            final count = mine ? book.count(it.id) : (widget.counts![it.id] ?? 0);
            final got = mine ? DateTime.tryParse(book.firstGot(it.id))?.toLocal() : null;
            final tcg = it.kind.startsWith('tcg:');
            final sell = sellPrice(s.data, it);
            final info = tcg
                ? [tcgGame(tcgGameOf(it.id))?.name ?? '', it.theme, cardRarity(it), if (it.weapon.isNotEmpty) '#${it.weapon}']
                : [cardRarity(it), if (it.weapon.isNotEmpty) it.weapon];
            return Container(
              decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.35), radius: 1.1, colors: [c.withValues(alpha: 0.30), VColors.bg])),
              child: LayoutBuilder(builder: (context, box) {
                final cardH = (box.maxHeight * 0.66).clamp(240.0, 640.0);
                final cardW = math.min(box.maxWidth - 48, cardH * 0.72);
                return ListView(padding: const EdgeInsets.fromLTRB(24, 8, 24, 32), children: [
                  Center(
                    child: Stack(children: [
                      SizedBox(
                        width: cardW,
                        height: cardW / 0.72,
                        child: CollectCard(
                          item: it,
                          count: count,
                          locked: count == 0 && mine,
                          big: true,
                          // 28.5: tap to see the card full size and zoom in on its text.
                          onTap: tcg ? () => showCardZoom(context, it) : null,
                        ),
                      ),
                      if (tcg)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(color: VColors.black.withValues(alpha: 0.55), shape: BoxShape.circle),
                              child: const Icon(Icons.zoom_in, size: 18, color: VColors.white),
                            ),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  Text(it.name, textAlign: TextAlign.center, style: VText.d(26, weight: FontWeight.w900)),
                  const SizedBox(height: 2),
                  // 31.0: the card game it comes from, tap to open that collection.
                  if (tcg && (tcgGame(tcgGameOf(it.id))?.name ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Center(
                        child: Material(
                          color: cardGameColor('tcg:${tcgGameOf(it.id)}').withValues(alpha: 0.18),
                          shape: StadiumBorder(side: BorderSide(color: cardGameColor('tcg:${tcgGameOf(it.id)}'))),
                          child: InkWell(
                            customBorder: const StadiumBorder(),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CardCollection(fixedKind: 'tcg:${tcgGameOf(it.id)}'))),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(Icons.style, size: 15, color: cardGameColor('tcg:${tcgGameOf(it.id)}')),
                                const SizedBox(width: 6),
                                Text(tcgGame(tcgGameOf(it.id))!.name.toUpperCase(), style: VText.b(12, weight: FontWeight.w900)),
                                const SizedBox(width: 4),
                                const Icon(Icons.chevron_right, size: 16, color: VColors.muted),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Text((tcg ? info.skip(1) : info).where((x) => x.isNotEmpty).join(' · '), textAlign: TextAlign.center, style: VText.b(13, color: VColors.muted)),
                  const SizedBox(height: 10),
                  // 26.0: today's value moves; the trend and last 14 days.
                  CardValueLine(item: it),
                  // 17.0: what players paid for it lately.
                  FutureBuilder<Map<String, int>>(
                    future: marketValues([it.id]),
                    builder: (context, snap) {
                      final v = snap.data?[it.id];
                      return v == null
                          ? Text('Never sold on the market yet', textAlign: TextAlign.center, style: VText.b(11, color: VColors.muted))
                          : Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text('Market value ', style: VText.b(13, color: const VColor(0xFF4FB8E8))), CoinAmount(v, size: 15)]);
                    },
                  ),
                  const SizedBox(height: 6),
                  Text(
                    mine
                        ? (count == 0 ? 'Not in your collection yet' : 'You have $count${got == null ? '' : ' · first collected ${got.day}/${got.month}/${got.year}'}')
                        : (count > 0 ? '@${widget.owner ?? 'They'} ${count == 1 ? 'has 1' : 'has $count'} · you have ${book.count(it.id)}' : ''),
                    textAlign: TextAlign.center,
                    style: VText.b(13),
                  ),
                  if (mine && count > 1) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Duplicates held ${heldText(book.dupeSince(it.id))} sell for ${heldBonus(book.dupeSince(it.id)).toStringAsFixed(2)}× (${fmt(sell)} base, up to 3× after 8 weeks)',
                      textAlign: TextAlign.center,
                      style: VText.b(12, color: VColors.gold),
                    ),
                  ],
                  const SizedBox(height: 14),
                  // 28.4: buy it right here, at the price where you opened it.
                  if (widget.buyOf?.call(it) case final ViewerBuy b) ...[
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: b.done
                            ? Container(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                alignment: Alignment.center,
                                decoration: ShapeDecoration(color: VColors.green.withValues(alpha: 0.15), shape: cutShape(cut: 10, side: const BorderSide(color: VColors.green))),
                                child: Text(b.doneLabel, style: VText.d(18, weight: FontWeight.w900, color: VColors.green)),
                              )
                            : FilledButton(
                                style: FilledButton.styleFrom(backgroundColor: VColors.gold, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(vertical: 16)),
                                onPressed: () async {
                                  await b.buy();
                                  if (mounted) setState(() {});
                                },
                                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                  const Icon(Icons.shopping_bag_outlined),
                                  const SizedBox(width: 8),
                                  Text('${b.label}  ', style: VText.d(18, weight: FontWeight.w900, color: VColors.black)),
                                  CoinAmount(b.price, size: 17, color: VColors.black),
                                ]),
                              ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(b.where, textAlign: TextAlign.center, style: VText.m(9)),
                    const SizedBox(height: 12),
                  ],
                  Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                    // 17.0: cards sell on the player market; Quick sell is a 7-day perk.
                    if (mine && count > 0) FilledButton.icon(onPressed: () => listCard(context, s, it), icon: const Icon(Icons.storefront_outlined, size: 18), label: const Text('SELL ON THE MARKET')),
                    if (mine && count > 0 && !book.stats.perkOn('quicksell')) OutlinedButton.icon(onPressed: () => buyPerkDialog(context, book, 'quicksell'), icon: const Icon(Icons.bolt, size: 18), label: const Text('UNLOCK QUICK SELL')),
                    if (mine && count > 0 && book.stats.perkOn('quicksell'))
                      OutlinedButton.icon(
                        onPressed: () async {
                          if (count == 1 && !await confirm(context, title: 'SELL YOUR ONLY COPY?', message: '${it.name} leaves your collection for ${coins(book.sellValue(it, 1))}.', ok: 'SELL', danger: true)) return;
                          if (context.mounted) toast(context, '+${coins(book.sell(it, 1))}');
                        },
                        icon: const Icon(Icons.sell_outlined, size: 18),
                        label: Text('QUICK SELL 1 FOR ${fmt(book.sellValue(it, 1))}'),
                      ),
                    if (mine && count > 2 && book.stats.perkOn('quicksell')) OutlinedButton(onPressed: () => toast(context, '+${coins(book.sell(it, count - 1))}'), child: Text('SELL ${count - 1} DUPLICATES FOR ${fmt(book.sellValue(it, count - 1))}')),
                    // 25.0: the card as a real card, to turn and flip in 3D.
                    OutlinedButton.icon(
                      onPressed: () => showCard3D(context, it, PackRarity(cardRarity(it), cardColor(it).toARGB32(), cardRarity(it).toLowerCase().contains('common') ? 0 : 2)),
                      icon: const Icon(Icons.view_in_ar, size: 18),
                      label: const Text('VIEW IN 3D'),
                    ),
                    if (it.kind == 'skins') OutlinedButton.icon(onPressed: () => openSkin(context, it.id), icon: const Icon(Icons.info_outline, size: 18), label: const Text('SKIN DETAILS')),
                  ]),
                  if (n > 1) ...[
                    const SizedBox(height: 14),
                    Center(child: Text('Swipe for the ${i == n - 1 ? 'previous' : 'next'} card', style: VText.m(9))),
                  ],
                ]);
              }),
            );
          },
        ),
              )),
              if (n > 1 && page > 0)
                Positioned(left: 8, top: 0, bottom: 0, child: Center(child: IconButton.filled(style: IconButton.styleFrom(backgroundColor: VColors.red, foregroundColor: Colors.white), tooltip: 'Previous (←)', onPressed: () => pc.previousPage(duration: const Duration(milliseconds: 220), curve: Curves.easeOut), icon: const Icon(Icons.chevron_left)))),
              if (n > 1 && page < n - 1)
                Positioned(right: 8, top: 0, bottom: 0, child: Center(child: IconButton.filled(style: IconButton.styleFrom(backgroundColor: VColors.red, foregroundColor: Colors.white), tooltip: 'Next (→)', onPressed: () => pc.nextPage(duration: const Duration(milliseconds: 220), curve: Curves.easeOut), icon: const Icon(Icons.chevron_right)))),
            ]),
          ),
        ),
      );
    });
  }
}

/// 28.5: a card game card full screen at its full resolution: pinch or
/// double-tap to zoom in and read it.
Future<void> showCardZoom(BuildContext context, Item it) => Navigator.of(context).push(PageRouteBuilder(
      opaque: false,
      barrierColor: VColors.black.withValues(alpha: 0.92),
      pageBuilder: (_, __, ___) => _CardZoom(item: it),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));

class _CardZoom extends StatefulWidget {
  const _CardZoom({required this.item});
  final Item item;
  @override
  State<_CardZoom> createState() => _CardZoomState();
}

class _CardZoomState extends State<_CardZoom> with SingleTickerProviderStateMixin {
  final tc = TransformationController();
  late final AnimationController anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 220))..addListener(() => tc.value = _tween?.evaluate(anim) ?? tc.value);
  Matrix4Tween? _tween;
  TapDownDetails? _tap;

  @override
  void dispose() {
    anim.dispose();
    tc.dispose();
    super.dispose();
  }

  void _toggle() {
    final zoomed = tc.value.getMaxScaleOnAxis() > 1.05;
    final p = _tap?.localPosition ?? Offset.zero;
    final end = zoomed ? Matrix4.identity() : (Matrix4.diagonal3Values(2.5, 2.5, 1)..setTranslationRaw(-p.dx * 1.5, -p.dy * 1.5, 0));
    _tween = Matrix4Tween(begin: tc.value, end: end);
    anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final url = it.icon.isNotEmpty ? it.icon : it.small;
    final shown = kIsWeb && url.contains('dd.b.pvp.net') ? 'https://wsrv.nl/?url=${Uri.encodeComponent(url)}' : url;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            onDoubleTapDown: (d) => _tap = d,
            onDoubleTap: _toggle,
            child: InteractiveViewer(
              transformationController: tc,
              minScale: 1,
              maxScale: 6,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  // Decoded at full size here (no smaller copy), so text stays sharp when zoomed.
                  child: url.isEmpty
                      ? AspectRatio(aspectRatio: 0.72, child: DrawnCard(it))
                      : webImage(shown, fallbacks: [if (it.small.isNotEmpty && it.small != url) it.small], fit: BoxFit.contain, filterQuality: FilterQuality.high, cacheWidth: 2400,
                          errorBuilder: it.kind.startsWith('tcg:') ? (_, __, ___) => AspectRatio(aspectRatio: 0.72, child: DrawnCard(it)) : null),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 8,
          right: 8,
          child: IconButton.filled(style: IconButton.styleFrom(backgroundColor: VColors.black54), onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: VColors.white)),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: MediaQuery.paddingOf(context).bottom + 14,
          child: IgnorePointer(child: Text('Pinch or double-tap to zoom', textAlign: TextAlign.center, style: VText.m(10, color: VColors.white70))),
        ),
      ]),
    );
  }
}

/// Settings › Minigames: the other card games switch and which games.
class MinigameSettings extends StatelessWidget {
  const MinigameSettings({super.key});
  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final on = minigamesOn();
        final master = SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: on,
          onChanged: (v) => setMinigames(v),
          title: const Text('Minigames', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            on
                ? 'On: games, WishCoins, cards, the shop, the market and collectors. Everything is kept when you turn it off.'
                : 'Off: the Minigames tab is hidden and nothing of it runs, so VALOWISH uses less. Turn on to get it all back as you left it.',
            style: const TextStyle(fontSize: 11, color: VColors.muted),
          ),
        );
        if (!on) return master;
        final book = CardBook(s.data);
        return Column(children: [
          master,
          // 35.0: what you're told about, and how.
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              leading: const Icon(Icons.notifications_active_outlined, color: VColors.red),
              title: const Text('Notifications', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Trade offers, gifts, market sales, codes, drops and party invites', style: TextStyle(fontSize: 11, color: VColors.muted)),
              children: const [NoticeSettings()],
            ),
          ),
          const Divider(height: 18),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: mgRevealOn(),
            onChanged: (v) => StorePrefs.instance.put('minigames.reveal', v),
            title: const Text('Tap to reveal cards', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Cards in the WishCoin shop and packs start face down until you tap them. Off: they show straight away.', style: TextStyle(fontSize: 11, color: VColors.muted)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: book.tcgOn,
            onChanged: (v) {
              book.setTcg(on: v);
              if (v) {
                for (final g in book.tcgGames) {
                  TcgBook.instance.ensure(g);
                }
              }
            },
            title: const Text('Collect cards from other card games', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Pokémon, Magic, Yu-Gi-Oh!, One Piece and more in the WishCoin shop, packs, packages and your collection. Off: VALORANT only', style: TextStyle(fontSize: 11, color: VColors.muted)),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            enabled: book.tcgOn,
            leading: const Icon(Icons.style_outlined, color: VColors.red),
            title: const Text('Card games', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(book.tcgOn ? '${book.tcgGames.length} of ${kTcgGames.length} games' : 'Turn on to pick games', style: const TextStyle(fontSize: 11, color: VColors.muted)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showCardGames(context),
          ),
        ]);
      });
}

/// Turn other card games on or off, and pick which ones.
Future<void> showCardGames(BuildContext context) {
  var q = '';
  return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      builder: (c) => FractionallySizedBox(
        heightFactor: 0.88,
        child: StatefulBuilder(builder: (c, setQ) => Live(builder: (c, s) {
          final book = CardBook(s.data);
          final picked = book.tcgGames.toSet();
          final ql = q.toLowerCase();
          return ListenableBuilder(
            listenable: TcgBook.instance,
            builder: (c, _) => ListView(padding: const EdgeInsets.all(16), children: [
              Text('OTHER CARD GAMES', style: VText.d(24, weight: FontWeight.w900)),
              const Muted('Off: you collect VALORANT cosmetics only, like before. On: the store\'s 4 big slots, the Night Market, packs and packages also bring cards from the games you pick, and your collection tracks them too.', size: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: book.tcgOn,
                onChanged: (v) {
                  book.setTcg(on: v);
                  if (v) {
                    for (final g in book.tcgGames) {
                      TcgBook.instance.ensure(g);
                    }
                  }
                },
                title: Text('Collect cards from other card games', style: VText.b(15, weight: FontWeight.w800)),
              ),
              if (book.tcgOn) ...[
                Row(children: [
                  Text('GAMES · ${picked.length} OF ${kTcgGames.length}', style: VText.m(10)),
                  const Spacer(),
                  TextButton(onPressed: () => book.setTcg(games: [for (final g in kBaseTcgGames) g.id]), child: const Text('POPULAR 17')),
                  TextButton(onPressed: () => book.setTcg(games: [for (final g in kTcgGames) g.id]), child: const Text('ALL')),
                  TextButton(onPressed: () => book.setTcg(games: [kTcgGames.first.id]), child: const Text('ONLY ONE')),
                ]),
                const Muted('Each game\'s card list downloads only when you pick it, one at a time.', size: 11),
                const SizedBox(height: 6),
                TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search card games'), onChanged: (v) => setQ(() => q = v)),
                for (final g in kTcgGames)
                  if (ql.isEmpty || g.name.toLowerCase().contains(ql))
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: picked.contains(g.id),
                    onChanged: (v) {
                      final next = {...picked};
                      v == true ? next.add(g.id) : next.remove(g.id);
                      if (next.isEmpty) return;
                      book.setTcg(games: [for (final x in kTcgGames) if (next.contains(x.id)) x.id]);
                      if (v == true) TcgBook.instance.ensure(g.id);
                    },
                    secondary: Container(width: 14, height: 14, decoration: BoxDecoration(color: Color(g.color), shape: BoxShape.circle)),
                    title: Text(g.name),
                    subtitle: Text(
                      TcgBook.instance.loading(g.id)
                          ? 'Loading…'
                          : TcgBook.instance.failed.contains(g.id)
                              ? 'Couldn\'t load right now'
                              : TcgBook.instance.loaded(g.id)
                                  ? '${fmt(TcgBook.instance.games[g.id]!.length)} cards · ${TcgBook.instance.games[g.id]!.sets.length} sets'
                                  : 'Loads when picked',
                      style: VText.m(9),
                    ),
                  ),
                const SizedBox(height: 8),
                const Muted('Card lists come from public card databases (TCGplayer\'s catalog through tcgcsv.com, and Riot\'s Data Dragon for Legends of Runeterra), updated every week. Card art belongs to its publishers. Like everything in Minigames, cards are just for fun and have no value.', size: 11),
              ],
            ]),
          );
        })),
      ),
    );
}

/// 27.1: store price multipliers on a card's value.
const kStoreMarkup = 3.0, kNightMarkup = 1.6;

class _NightTab extends StatelessWidget {
  const _NightTab({required this.book});
  final CardBook book;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final nm = book.nightMarket(s.catalog);
    if (CardBook.nightKey().isEmpty) {
      return ListView(padding: pagePad(context), children: const [
        PremiumHero(
          icon: Icons.nightlight_outlined,
          title: 'NIGHT MARKET',
          subtitle: 'Closed right now. The Night Market comes at random: some months it opens on a random day and stays for 30 days, some months it never comes. Check back.',
          color: VColors.violet,
          stats: [('STATUS', 'CLOSED'), ('WHEN IT OPENS', '30 DAYS')],
        ),
      ]);
    }
    if (nm.items.length < 6) return const Center(child: CircularProgressIndicator());
    final scope = 'coinnight:${CardBook.nightKey()}';
    final keys = [for (var i = 0; i < 6; i++) '$i'];
    return ListenableBuilder(
      listenable: StorePrefs.instance,
      builder: (context, _) {
        final sp = StorePrefs.instance;
        final shown = keys.where((k) => sp.isRevealed(scope, k)).length;
        var full = 0, pay = 0;
        for (var i = 0; i < 6; i++) {
          final p = (cardPrice(s.data, cardItem(s.catalog, nm.items[i])) * kNightMarkup).round();
          full += p;
          pay += (p * (100 - nm.off[i]) / 100).round();
        }
        return ListView(padding: pagePad(context), children: [
          PremiumHero(
            icon: Icons.nightlight_round,
            title: 'NIGHT MARKET',
            subtitle: 'Six cards with up to 54% off, open for 30 days. It comes at random, so some months there\'s none.',
            color: VColors.violet,
            stats: [('ALL SIX', fmt(pay)), ('YOU SAVE', fmt(full - pay)), ('REVEALED', '$shown / 6')],
            trailing: ShopClock(seconds: CardBook.secondsToNightEnd, color: VColors.violet),
          ),
          const SizedBox(height: 12),
          Row(children: [
            if (mgRevealOn() && shown < 6) revealAllButton(() => revealAll(scope, keys)),
          ]),
          const SizedBox(height: 8),
          if (mgRevealOn()) RevealProgress(scope: scope, keys: keys, color: VColors.violet),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: evenCols(context, 210, 6),
            shrinkWrap: true,
            clipBehavior: Clip.none,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 0.62,
            children: [for (var i = 0; i < 6; i++) _offer(context, s, book, scope, keys, i, nm.items[i], off: nm.off[i], night: true, all: nm.items, offs: nm.off)],
          ),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- packs

class _PacksTab extends StatelessWidget {
  const _PacksTab({required this.book});
  final CardBook book;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final colors = {'skin': VColors.red, 'mixed': VColors.amber, 'accessory': VColors.green, 'vault': VColors.violet};
    final left = untilNextMonth();
    // 27.1: the mixed packs, then one for every card game you have on.
    final packs = [...kPacks.where((p) => p.tcg == 0 || book.tcgOn), if (book.tcgOn) for (final g in book.readyGames) tcgLimitedPack(g)];
    final skinTotal = kLimitedSkinOdds.values.fold(0, (a, b) => a + b);
    final tcgTotal = kLimitedTcgOdds.values.fold(0, (a, b) => a + b);
    String pct(int v, int t) {
      final x = v * 100 / t;
      return x >= 1 ? '${x.toStringAsFixed(x >= 10 ? 0 : 1)}%' : '${x.toStringAsFixed(2)}%';
    }
    return ListView(padding: pagePad(context), children: [
      PremiumHero(
        icon: Icons.inventory_2_outlined,
        title: 'LIMITED PACKS',
        subtitle: 'You can open $kLimitedOpensPerMonth Limited packs a month in all, across every Limited pack, and good cards are extremely rare. Every card game has its own pack too. Packs can hold cards you already have: sell the duplicates in Collection.',
        color: VColors.amber,
        stats: [('YOUR WISHCOINS', fmt(book.coins)), ('OPENINGS RESET IN', '${left.inDays}D ${left.inHours % 24}H')],
      ),
      const SizedBox(height: 10),
      GridView.count(
        crossAxisCount: evenCols(context, 230, packs.length),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.72,
        children: [
          for (final p in packs)
            Builder(builder: (context) {
              final c = p.game.isNotEmpty ? (tcgGame(p.game) == null ? VColors.violet : Color(tcgGame(p.game)!.color)) : (colors[p.id] ?? VColors.red);
              return Material(
                shape: cutShape(cut: 12, side: BorderSide(color: c, width: 1.6)),
                clipBehavior: Clip.antiAlias,
                color: VColors.panel,
                child: InkWell(
                  onTap: () => _open(context, s, p),
                  child: Container(
                    decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.45), VColors.panel])),
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        for (var i = 0; i < p.skins + p.accessories + p.tcg; i++)
                          Container(
                            width: 22,
                            height: 30,
                            margin: const EdgeInsets.only(right: 3),
                            decoration: ShapeDecoration(color: c.withValues(alpha: 0.25), shape: cutShape(cut: 4, side: BorderSide(color: c))),
                            child: Icon(i < p.skins ? Icons.local_fire_department : i < p.skins + p.accessories ? Icons.style : Icons.style_outlined, size: 13, color: c),
                          ),
                      ]),
                      const Spacer(),
                      Text(p.title.toUpperCase(), style: VText.d(20, weight: FontWeight.w900)),
                      Text(p.sub, style: VText.b(11, color: VColors.muted)),
                      const SizedBox(height: 8),
                      CoinAmount(p.price, size: 16, color: book.coins >= p.price ? VColors.gold : VColors.muted),
                      Text('${book.limitedLeft(p.id)} of $kLimitedOpensPerMonth Limited left this month', style: VText.m(9, color: book.limitedLeft(p.id) == 0 ? VColors.red : VColors.muted)),
                    ]),
                  ),
                ),
              );
            }),
        ],
      ),
      const SizedBox(height: 16),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('WEAPON SKIN ODDS', style: VText.m(10)),
          const SizedBox(height: 6),
          for (final e in kLimitedSkinOdds.entries)
            Row(children: [
              SizedBox(width: 90, child: Text(e.key, style: VText.b(13, weight: FontWeight.w700))),
              Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: e.value / skinTotal, minHeight: 6, backgroundColor: VColors.line, color: editionColor(e.key)))),
              SizedBox(width: 56, child: Text(pct(e.value, skinTotal), textAlign: TextAlign.right, style: VText.b(12, color: VColors.muted))),
            ]),
          const SizedBox(height: 6),
          const Muted('The Vault pack\'s first skin is always Premium or better.', size: 11),
          const SizedBox(height: 14),
          Text('ACCESSORY ODDS', style: VText.m(10)),
          const SizedBox(height: 4),
          Muted('Each accessory is a ${kAccessoryKinds.length}-way pick: ${kAccessoryKinds.map((k) => kCardKinds.where((x) => x.$1 == k).firstOrNull?.$2 ?? k).join(', ')}, ${pct(1000 ~/ kAccessoryKinds.length, 1000)} each.', size: 11),
          if (book.tcgOn) ...[
            const SizedBox(height: 14),
            Text('CARD GAME ODDS', style: VText.m(10)),
            const SizedBox(height: 6),
            for (final e in kLimitedTcgOdds.entries)
              Row(children: [
                SizedBox(width: 90, child: Text(const {1: 'Common', 2: 'Uncommon', 3: 'Rare', 4: 'Very rare', 5: 'Ultra rare', 6: 'Secret'}[e.key]!, style: VText.b(13, weight: FontWeight.w700))),
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: e.value / tcgTotal, minHeight: 6, backgroundColor: VColors.line, color: Color(rarityColorForTcg(e.key))))),
                SizedBox(width: 56, child: Text(pct(e.value, tcgTotal), textAlign: TextAlign.right, style: VText.b(12, color: VColors.muted))),
              ]),
            const SizedBox(height: 6),
            const Muted('The rarest tier is the best card of the game. Each card game\'s own pack only holds that game\'s cards.', size: 11),
          ],
        ]),
      ),
      if (book.packsOpened > 0) Padding(padding: const EdgeInsets.only(top: 10), child: Muted('${book.packsOpened} pack${book.packsOpened == 1 ? '' : 's'} opened', size: 11)),
    ]);
  }

  Future<void> _open(BuildContext context, AppScope s, CardPack p) async {
    final book = CardBook(s.data);
    if (book.limitedLeft(p.id) <= 0) {
      final d = untilNextMonth();
      return toast(context, 'You opened $kLimitedOpensPerMonth Limited packs this month. More in ${d.inDays}d ${d.inHours % 24}h.');
    }
    if (book.coins < p.price) return toast(context, 'You need ${coins(p.price - book.coins)} more for the ${p.title}.');
    final ok = await confirm(context, title: 'OPEN ${p.title.toUpperCase()}?', message: '${p.sub} for ${coins(p.price)}.', ok: 'OPEN');
    if (!ok || !context.mounted) return;
    final before = book.cards;
    final luck = book.luckArmed;
    final got = book.openPack(s.catalog, p, luck: luck);
    if (got != null) book.countLimited(p.id);
    if (got != null && luck) book.takeLuck();
    if (got == null) return toast(context, p.tcg > 0 && book.readyGames.isEmpty ? 'Your card games are still loading, try again in a moment' : 'Still loading the cards, try again in a moment');
    final fresh = <String>{};
    final seen = <String>{};
    for (final id in got) {
      if (!before.containsKey(id) && seen.add(id)) fresh.add('${got.indexOf(id)}');
    }
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PackOpenScreen(title: p.title, paid: p.price, ids: got, fresh: fresh)));
  }
}

/// Shared by packs and packages: which positions hold cards new to the collection.
Set<String> freshPositions(Map<String, int> before, List<String> got) {
  final out = <String>{}, seen = <String>{};
  for (var i = 0; i < got.length; i++) {
    if (!before.containsKey(got[i]) && seen.add(got[i])) out.add('$i');
  }
  return out;
}

/// Opening a package like a crate: the 20 items inside, a highlight that jumps
/// between them and slows down until it lands on what you won, once per item.
class PackageSpinScreen extends StatefulWidget {
  const PackageSpinScreen({super.key, required this.name, required this.items, required this.won, required this.before, required this.paid});
  final String name;
  final List<String> items, won;
  /// The collection before opening, for NEW and DUPLICATE.
  final Map<String, int> before;
  final int paid;
  @override
  State<PackageSpinScreen> createState() => _PackageSpinScreenState();
}

class _PackageSpinScreenState extends State<PackageSpinScreen> {
  final r = math.Random();
  int cur = -1, round = 0;
  final List<int> landed = [];
  bool spinning = true, skip = false, flash = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    final n = widget.items.length;
    for (round = 0; round < widget.won.length; round++) {
      final target = widget.items.indexOf(widget.won[round]);
      if (skip) {
        landed.add(target);
        continue;
      }
      // A few laps of random jumps, slowing down, then the winning item.
      final steps = 22 + r.nextInt(10);
      for (var i = 0; i < steps && !skip; i++) {
        var next = r.nextInt(n);
        if (next == cur) next = (next + 1) % n;
        if (!mounted) return;
        setState(() => cur = next);
        // 17.0: a tick for every jump while the package spins.
        RevealSfx.instance.play('reveal_tap', volume: 0.35);
        final t = i / steps;
        await Future<void>.delayed(Duration(milliseconds: (45 + 380 * t * t * t).round()));
      }
      if (!mounted) return;
      setState(() {
        cur = target;
        landed.add(target);
        flash = true;
      });
      // A burst that's bigger for rarer items.
      final won = cardItem(AppScope.of(context).catalog, widget.won[round]);
      final rank = won.kind.startsWith('tcg:') ? (TcgBook.instance.tier(won.id) - 1).clamp(0, 5) : (won.editionInfo?.rank ?? 0).clamp(0, 5);
      RevealSfx.instance.play('reveal_burst_$rank');
      if (!skip) await Future<void>.delayed(const Duration(milliseconds: 900));
      if (mounted) setState(() => flash = false);
    }
    if (mounted) setState(() => spinning = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cols = gridCols(context, 170, min: 4);
    final have = widget.before;
    var value = 0, fresh = 0;
    final seen = <String>{};
    for (final id in widget.won) {
      value += cardPrice(s.data, cardItem(s.catalog, id));
      if (!have.containsKey(id) && seen.add(id)) fresh++;
    }
    return Scaffold(
      appBar: AppBar(title: Text(widget.name.toUpperCase())),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        // The crate.
        Container(
          padding: const EdgeInsets.all(12),
          decoration: ShapeDecoration(
            shape: cutShape(cut: 16, side: const BorderSide(color: VColors.violet, width: 2)),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColors.violet.withValues(alpha: 0.35), VColors.bg]),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.redeem, color: VColors.violet),
              const SizedBox(width: 8),
              Expanded(child: Text(spinning ? 'OPENING ${round + 1 > widget.won.length ? widget.won.length : round + 1} OF ${widget.won.length}…' : 'YOU GOT ${widget.won.length} ITEM${widget.won.length == 1 ? '' : 'S'}', style: VText.d(18, weight: FontWeight.w900))),
              if (spinning) TextButton(onPressed: () => setState(() => skip = true), child: const Text('SKIP')),
            ]),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: cols,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              childAspectRatio: 0.72,
              children: [
                for (var i = 0; i < widget.items.length; i++)
                  Builder(builder: (context) {
                    final it = cardItem(s.catalog, widget.items[i]);
                    final hot = i == cur && spinning;
                    final won = landed.contains(i);
                    final c = cardColor(it);
                    return AnimatedScale(
                      duration: const Duration(milliseconds: 120),
                      scale: hot ? (flash ? 1.12 : 1.06) : 1,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 90),
                        decoration: BoxDecoration(
                          border: Border.all(color: hot ? VColors.gold : won ? VColors.green : Colors.transparent, width: hot || won ? 3 : 0),
                          boxShadow: hot ? [BoxShadow(color: (flash ? VColors.gold : c).withValues(alpha: 0.8), blurRadius: flash ? 26 : 14)] : null,
                        ),
                        child: Stack(fit: StackFit.expand, children: [
                          Opacity(opacity: spinning && !hot && !won ? 0.55 : 1, child: CollectCard(item: it, count: have[it.id] ?? 0)),
                          if (won)
                            Positioned(
                              right: 2,
                              bottom: 2,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                color: VColors.green,
                                child: Text('×${landed.where((x) => x == i).length}', style: VText.b(10, weight: FontWeight.w900, color: VColors.black)),
                              ),
                            ),
                        ]),
                      ),
                    );
                  }),
              ],
            ),
          ]),
        ),
        if (!spinning) ...[
          const SizedBox(height: 16),
          Text('YOUR ITEMS', style: VText.d(20, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < widget.won.length; i++)
              SizedBox(
                width: 130,
                height: 190,
                child: CollectCard(
                  item: cardItem(s.catalog, widget.won[i]),
                  count: CardBook(s.data).count(widget.won[i]),
                  onTap: () => openCardViewer(context, [for (final id in widget.won) cardItem(s.catalog, id)], i),
                  tag: Container(
                    margin: const EdgeInsets.only(left: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    color: !have.containsKey(widget.won[i]) && widget.won.indexOf(widget.won[i]) == i ? VColors.green : VColors.line,
                    child: Text(!have.containsKey(widget.won[i]) && widget.won.indexOf(widget.won[i]) == i ? 'NEW' : 'DUPLICATE', style: VText.b(8, weight: FontWeight.w900, color: !have.containsKey(widget.won[i]) && widget.won.indexOf(widget.won[i]) == i ? VColors.black : VColors.text)),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 12),
          Text('Worth ${coins(value)} · paid ${coins(widget.paid)} · $fresh new', style: VText.b(14, weight: FontWeight.w800, color: value >= widget.paid ? VColors.green : VColors.muted)),
          const SizedBox(height: 10),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('DONE')),
        ],
      ]),
    );
  }
}

Color editionColor(String e) => switch (e) {
      'Select' => const VColor(0xff5a9fe2),
      'Deluxe' => const VColor(0xff009587),
      'Premium' => const VColor(0xffd1548d),
      'Exclusive' => const VColor(0xfff5955b),
      'Ultra' => const VColor(0xfffad663),
      _ => VColors.muted,
    };

class PackOpenScreen extends StatefulWidget {
  const PackOpenScreen({super.key, required this.title, required this.paid, required this.ids, required this.fresh});
  final String title;
  final int paid;
  final List<String> ids;
  /// Positions of cards that are new to the collection.
  final Set<String> fresh;
  @override
  State<PackOpenScreen> createState() => _PackOpenScreenState();
}

class _PackOpenScreenState extends State<PackOpenScreen> {
  /// Made once: revealing a card redraws the screen, and a new scope then would
  /// turn every card face down again.
  late final String scope = 'pack:${uid()}';
  late final List<String> keys = [for (var i = 0; i < widget.ids.length; i++) '$i'];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final w = MediaQuery.sizeOf(context).width;
    return _PackBody(scope: scope, keys: keys, ids: widget.ids, fresh: widget.fresh, title: widget.title, paid: widget.paid, s: s, w: w);
  }
}

class _PackBody extends StatefulWidget {
  const _PackBody({required this.scope, required this.keys, required this.ids, required this.fresh, required this.title, required this.paid, required this.s, required this.w});
  final String scope, title;
  final int paid;
  final List<String> keys, ids;
  final Set<String> fresh;
  final AppScope s;
  final double w;
  @override
  State<_PackBody> createState() => _PackBodyState();
}

class _PackBodyState extends State<_PackBody> {
  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final book = CardBook(s.data);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title.toUpperCase())),
      body: ListenableBuilder(
        listenable: StorePrefs.instance,
        builder: (context, _) {
          final sp = StorePrefs.instance;
          final shown = widget.keys.where((k) => sp.isRevealed(widget.scope, k)).length;
          var value = 0;
          for (final id in widget.ids) {
            value += cardPrice(s.data, cardItem(s.catalog, id));
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(child: Text(shown < widget.keys.length ? 'TAP THE CARDS TO OPEN' : 'YOUR CARDS', style: VText.d(22, weight: FontWeight.w900))),
              if (mgRevealOn() && shown < widget.keys.length) revealAllButton(() => revealAll(widget.scope, widget.keys)),
            ]),
            const SizedBox(height: 8),
            if (mgRevealOn()) RevealProgress(scope: widget.scope, keys: widget.keys, color: VColors.gold),
            const SizedBox(height: 12),
            Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
              for (var i = 0; i < widget.ids.length; i++)
                SizedBox(
                  width: math.min(200, (widget.w - 52) / 2),
                  height: math.min(300, (widget.w - 52) / 2 / 0.66),
                  child: RevealCard(
                    enabled: mgRevealOn(),
                    scope: widget.scope,
                    cardKey: '$i',
                    item: cardItem(s.catalog, widget.ids[i]),
                    minHeight: 0,
                    queue: widget.keys,
                    child: CollectCard(
                      item: cardItem(s.catalog, widget.ids[i]),
                      count: book.count(widget.ids[i]),
                      onTap: () => openCardViewer(context, [for (final id in widget.ids) cardItem(s.catalog, id)], i),
                      tag: Container(
                        margin: const EdgeInsets.only(left: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        color: widget.fresh.contains('$i') ? VColors.green : VColors.line,
                        child: Text(widget.fresh.contains('$i') ? 'NEW' : 'DUPLICATE', style: VText.b(9, weight: FontWeight.w900, color: widget.fresh.contains('$i') ? VColors.black : VColors.text)),
                      ),
                      footer: Padding(padding: const EdgeInsets.only(bottom: 8), child: Center(child: CoinAmount(cardPrice(s.data, cardItem(s.catalog, widget.ids[i])), size: 12))),
                    ),
                  ),
                ),
            ]),
            if (shown == widget.keys.length) ...[
              const SizedBox(height: 16),
              Center(child: Text('Worth ${coins(value)} · paid ${coins(widget.paid)} · ${widget.fresh.length} new', style: VText.b(14, weight: FontWeight.w800, color: value >= widget.paid ? VColors.green : VColors.muted))),
              const SizedBox(height: 10),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Text('DONE')),
            ],
          ]);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- collection tracker

class CardCollection extends StatefulWidget {
  const CardCollection({super.key, this.embedded = false, this.fixedKind});
  final bool embedded;

  /// 27.5: one card game's page ('val' = all VALORANT, a VALORANT kind, or
  /// 'tcg:<game>'), with its own progress, filters and sorts.
  final String? fixedKind;
  @override
  State<CardCollection> createState() => _CardCollectionState();
}

class _CardCollectionState extends State<CardCollection> {
  late String kind = widget.fixedKind ?? 'all';
  String show = 'all', q = '', trend = '';
  // 27.1: every filter takes several values at once.
  Set<String> weaponF = {}, editionF = {}, setF = {}, rarityF = {}, valueF = {};
  String sort = 'rarity';

  static const _valueBands = [('low', 'Under 1,000', 0, 1000), ('mid', '1,000 to 5,000', 1000, 5000), ('high', '5,000 to 15,000', 5000, 15000), ('top', '15,000 and up', 15000, 1 << 30)];
  int get _filterCount => weaponF.length + editionF.length + setF.length + rarityF.length + valueF.length + (trend.isEmpty ? 0 : 1);
  void _clearFilters() {
    weaponF = {};
    editionF = {};
    setF = {};
    rarityF = {};
    valueF = {};
    trend = '';
  }
  // The filtered, sorted list, kept until a filter or the collection changes
  // (big card games have tens of thousands of cards).
  String _memoKey = '';
  String _statsKey = '';
  Map<String, (int, int)> _perKind = {};
  List<CardRef> _memoRefs = const [];
  int _dupValue = 0;

  // 32.0: filtering and sorting run in small slices between frames; the old
  // list stays on screen until the new one is ready.
  int _job = 0;
  bool _working = false, _ready = false;
  String _filterKey = '', _wantKey = '';

  /// Every card of the open kind, and its weapons and counts, kept until the
  /// collection or the catalog changes.
  String _refsKey = '';
  List<CardRef> _refs = const [];
  List<String> _weapons = const [];
  int _owned = 0, _dupes = 0, _copies = 0;

  /// 'scroll' (one long list), 'pages' or 'book'.
  int _page = 0, _bookPage = 0;
  GlobalKey<CollectionBookState> _book = GlobalKey();
  String get _view => StorePrefs.instance.get<String>('collection.view');

  @override
  void dispose() {
    _job++;
    super.dispose();
  }

  Future<void> _work(AppScope s, List<CardRef> all, Map<String, int> have, Map<String, dynamic> got, String key, String filterKey) async {
    final job = ++_job;
    bool alive() => mounted && job == _job;
    final sl = Slicer();
    // Not inside the build that asked for it.
    await sl.rest();
    if (!alive()) return;
    if (!_working) setState(() => _working = true);
    final ql = q.trim().toLowerCase();
    final show = this.show, sort = this.sort, trend = this.trend;
    final keyed = <(CardRef, int, String, int)>[];
    var k = 0;
    for (final x in all) {
      if (++k & 63 == 0 && sl.full) {
        await sl.rest();
        if (!alive()) return;
      }
      final id = x.id;
      final n = have[id] ?? 0;
      if (show == 'collected' && n == 0) continue;
      if (show == 'missing' && n > 0) continue;
      if (show == 'duplicates' && n < 2) continue;
      final it = x.it;
      if (it != null) {
        if (weaponF.isNotEmpty && !weaponF.contains(it.weapon)) continue;
        if (editionF.isNotEmpty && !editionF.contains(it.edition)) continue;
      } else {
        if (setF.isNotEmpty && !setF.contains(x.g!.setAt(x.i))) continue;
        if (rarityF.isNotEmpty && !rarityF.contains(x.g!.rarityAt(x.i))) continue;
      }
      if (ql.isNotEmpty && !x.name.toLowerCase().contains(ql)) continue;
      int price() => it == null ? (kTcgTierCoins[x.rank] ?? 450) : cardPrice(s.data, it);
      if (valueF.isNotEmpty) {
        final v = price();
        if (!_valueBands.any((b) => valueF.contains(b.$1) && v >= b.$3 && v < b.$4)) continue;
      }
      if (trend.isNotEmpty) {
        final ch = CardEconomy.instance.change(id);
        if (trend == 'up' ? ch <= 0 : ch >= 0) continue;
      }
      // Sort keys worked out once per card, not on every comparison.
      keyed.add((
        x,
        sort == 'price' || sort == 'cheap' ? price() : sort == 'copies' ? n : sort == 'newest' || sort == 'name' ? 0 : x.rank,
        sort == 'name' || sort == 'rarity' ? x.name : (sort == 'newest' ? '${got[id] ?? ''}' : ''),
        n > 0 ? 1 : 0,
      ));
    }
    final done = await sliceSort<(CardRef, int, String, int)>(
        keyed,
        switch (sort) {
          'name' => (a, b) => a.$3.compareTo(b.$3),
          'price' || 'copies' => (a, b) => b.$2.compareTo(a.$2),
          'cheap' || 'common' => (a, b) => a.$2.compareTo(b.$2),
          'newest' => (a, b) => b.$3.compareTo(a.$3),
          _ => (a, b) => b.$4 != a.$4 ? b.$4.compareTo(a.$4) : (b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$3.compareTo(b.$3)),
        },
        alive,
        slicer: sl);
    if (done == null || !alive()) return;
    setState(() {
      _memoRefs = [for (final e in done) e.$1];
      _memoKey = key;
      _working = false;
      _ready = true;
      if (filterKey != _filterKey) {
        // A new filter or order starts from the beginning.
        if (_filterKey.isNotEmpty) {
          _bookPage = math.min(1, _bookPage);
          _book = GlobalKey();
        }
        _filterKey = filterKey;
        _page = 0;
      }
    });
  }

  /// A card of the list, wherever it's shown.
  Widget _card(BuildContext c, List<CardRef> l, int i, Map<String, int> have) {
    final it = l[i].item;
    final n = have[it.id] ?? 0;
    return CollectCard(
      key: ValueKey(it.id),
      item: it,
      count: n,
      locked: n == 0,
      // 27.5: swipe through every card shown here, locked ones too
      // (up to 200 either side, so huge card games stay light).
      onTap: () {
        final a = math.max(0, i - 200), b = math.min(l.length, i + 201);
        openCardViewer(context, [for (var k = a; k < b; k++) l[k].item], i - a, counts: have);
      },
    );
  }

  String _bookLabel(int p, int cards) => p == 0 ? 'COVER' : 'PAGE $p OF ${bookPages(cards) - 1}';

  void _openBook(String title, String subtitle, Color color, List<CardRef> l, Map<String, int> have) {
    final key = GlobalKey<CollectionBookState>();
    var page = math.max(1, _bookPage);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => StatefulBuilder(
        builder: (c, set) => Scaffold(
          appBar: AppBar(title: Text(title.toUpperCase())),
          body: SafeArea(
            child: Column(children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (c, box) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: CollectionBook(
                      key: key,
                      title: title,
                      subtitle: subtitle,
                      color: color,
                      count: l.length,
                      initialPage: page,
                      maxHeight: box.maxHeight,
                      card: (c, i) => _card(c, l, i, have),
                      onPage: (p) {
                        if (c.mounted) set(() => page = p);
                        _bookPage = p;
                      },
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: PageBarControl(page: page, pages: bookPages(l.length), color: color, label: (p) => _bookLabel(p, l.length), onPage: (p) => key.currentState?.goTo(p)),
              ),
            ]),
          ),
        ),
      ),
    )).then((_) {
      if (mounted) setState(() => _book = GlobalKey());
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: TcgBook.instance, builder: (context, _) => _build(context));
  }

  Widget _build(BuildContext context) {
    return Live(builder: (context, s) {
      ensureCardData(s);
      final book = CardBook(s.data);
      final have = book.cards;
      final kinds = book.kinds;
      // 27.5 fix: 'val' (All VALORANT) isn't one of the kinds, so it was reset.
      if (widget.fixedKind == null && kind != 'all' && kind != 'val' && !kinds.any((k) => k.$1 == kind)) kind = 'all';
      if (kind.startsWith('tcg:') && TcgBook.instance.games[kind.substring(4)] == null) TcgBook.instance.ensure(kind.substring(4));
      final tcg = kind.startsWith('tcg:');
      final game = tcg ? TcgBook.instance.games[kind.substring(4)] : null;
      // Counts per tab and the All cards list, worked out again only when the
      // collection, the games or the catalog change (not on every redraw).
      final statsKey = '${kinds.map((k) => '${k.$1}:${k.$1.startsWith('tcg:') ? kindCount(s, k.$1) : s.catalog.kind(k.$1).length}').join(',')}|${have.length}|${book.unique}|${book.duplicates}';
      if (statsKey != _statsKey) {
        _statsKey = statsKey;
        _perKind = {};
        for (final k in kinds) {
          final n = k.$1.startsWith('tcg:') ? have.keys.where((id) => id.startsWith('${k.$1}:')).length : kindItems(s, k.$1).where((x) => (have[x.id] ?? 0) > 0).length;
          _perKind[k.$1] = (kindCount(s, k.$1), n);
        }
        var dv = 0;
        for (final e in have.entries) {
          if (e.value > 1) dv += (sellPrice(s.data, cardItem(s.catalog, e.key)) * heldBonus(book.dupeSince(e.key)) * (e.value - 1)).round();
        }
        _dupValue = dv;
      }
      // 'all': every VALORANT kind and every card game turned on, together.
      // Card games stay as light references; a card is only built on screen.
      List<CardRef> refsOf(String k) {
        if (k.startsWith('tcg:')) {
          final g = TcgBook.instance.games[k.substring(4)];
          return g == null ? const [] : [for (var i = 0; i < g.length; i++) CardRef.row(g, i)];
        }
        return [for (final x in kindItems(s, k)) CardRef.item(x)];
      }

      // 17.0: 'val' = every VALORANT kind together (skins, buddies, cards…).
      final refsKey = '$kind|${tcg ? game?.length ?? 0 : 0}|$statsKey';
      if (refsKey != _refsKey) {
        _refsKey = refsKey;
        _refs = kind == 'all'
            ? [for (final k in kinds) ...refsOf(k.$1)]
            : kind == 'val'
                ? [for (final k in kinds.where((k) => !k.$1.startsWith('tcg:'))) ...refsOf(k.$1)]
                : refsOf(kind);
        _weapons = kind == 'skins' || kind == 'val' ? ({for (final x in _refs) if (x.it != null && x.it!.kind == 'skins') x.it!.weapon}.toList()..sort()) : <String>[];
        _owned = _dupes = _copies = 0;
        if (widget.fixedKind != null) {
          for (final x in _refs) {
            final n = have[x.id] ?? 0;
            if (n > 0) _owned++;
            if (n > 1) _dupes++;
            _copies += n;
          }
        }
      }
      final all = _refs;
      final weapons = _weapons;
      final filterKey = '$kind|$show|${q.trim()}|${weaponF.join(',')}|${editionF.join(',')}|${setF.join(',')}|${rarityF.join(',')}|${valueF.join(',')}|$trend|$sort';
      final memoKey = '$filterKey|$refsKey|${CardBook.dayKey()}';
      if (memoKey != _memoKey && memoKey != _wantKey && all.isNotEmpty) {
        _wantKey = memoKey;
        _work(s, all, have, sort == 'newest' ? book.gotDates : const {}, memoKey, filterKey);
      } else if (memoKey == _memoKey && _wantKey != memoKey) {
        // Back to what's already shown: drop the job under way.
        _wantKey = memoKey;
        _job++;
        _working = false;
      }
      final l = _memoRefs;
      final got = kind == 'all' ? 0 : kind == 'val' ? kinds.where((k) => !k.$1.startsWith('tcg:')).fold<int>(0, (a, k) => a + (_perKind[k.$1]?.$2 ?? 0)) : (widget.fixedKind != null ? _owned : _perKind[kind]?.$2 ?? 0);
      var totalAll = 0, gotAll = 0;
      for (final v in _perKind.values) {
        totalAll += v.$1;
        gotAll += v.$2;
      }
      final dupValue = _dupValue;
      final cols = gridCols(context, 165, min: 3);
      final header = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.fixedKind != null)
          _gameHero(book, all)
        else ...[
        PremiumHero(
          icon: Icons.collections_bookmark,
          title: 'MY COLLECTION',
          subtitle: '$gotAll of $totalAll cards · ${totalAll == 0 ? 0 : (gotAll * 1000 / totalAll).round() / 10}% complete',
          color: VColors.gold,
          stats: [
            ('CARDS', fmt(book.unique)),
            ('DUPLICATES', fmt(book.duplicates)),
            ('DUPLICATES WORTH', fmt(dupValue)),
            if (book.nextMilestone != null) ('NEXT MILESTONE', '${book.nextMilestone}'),
          ],
          bottom: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Spacer(),
              if (book.duplicates > 0 && book.stats.perkOn('quicksell'))
                OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await confirm(context, title: 'SELL ALL DUPLICATES?', message: 'Sell ${book.duplicates} duplicate card${book.duplicates == 1 ? '' : 's'} for ${coins(dupValue)}. You keep one of each.', ok: 'SELL');
                    if (ok && context.mounted) toast(context, '+${coins(book.sellAllDuplicates(s.catalog))}');
                  },
                  icon: const Icon(Icons.sell_outlined, size: 16),
                  label: Text('SELL ${book.duplicates}'),
                ),
            ]),
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: totalAll == 0 ? 0 : gotAll / totalAll, minHeight: 7, backgroundColor: VColors.line, color: VColors.gold)),
            if (book.nextMilestone != null) ...[
              const SizedBox(height: 6),
              Text('Next milestone: ${book.nextMilestone} different cards (+${coins(milestoneReward(book.nextMilestone!))})', style: VText.m(9)),
            ],
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: !book.hidden,
              onChanged: (v) => book.setHidden(!v),
              title: const Text('Show my collection in Collectors'),
              subtitle: const Text('Other VALOWISH users can find you and see your WishCoins and cards'),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        // 27.5: every card game as a pack: tap one for its own page.
        Row(children: [
          Expanded(child: Text('CARD GAMES', style: VText.d(20, weight: FontWeight.w900))),
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CardGamesPage())),
            icon: const Icon(Icons.grid_view, size: 18),
            label: const Text('SEE ALL'),
          ),
        ]),
        const SizedBox(height: 6),
        SizedBox(
          height: 190,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final g in cardGameEntries(book))
              Padding(padding: const EdgeInsets.only(right: 10), child: SizedBox(width: 128, child: CardGamePack(kindKey: g.$1, name: g.$2))),
          ]),
        ),
        ],
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Search cards'), onChanged: (v) => setState(() => q = v))),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort),
            initialValue: sort,
            onSelected: (v) => setState(() => sort = v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rarity', child: Text('Collected first, rarest first')),
              PopupMenuItem(value: 'newest', child: Text('Newest collected')),
              PopupMenuItem(value: 'price', child: Text('Most WishCoins')),
              PopupMenuItem(value: 'cheap', child: Text('Fewest WishCoins')),
              PopupMenuItem(value: 'copies', child: Text('Most copies')),
              PopupMenuItem(value: 'common', child: Text('Most common first')),
              PopupMenuItem(value: 'name', child: Text('Name')),
            ],
          ),
        ]),
        const SizedBox(height: 8),
        // 32.0: the same cards as one long list, in pages, or as a book.
        SegmentedButton<String>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact, selectedBackgroundColor: VColors.gold.withValues(alpha: 0.24), selectedForegroundColor: VColors.gold)
              .copyWith(iconColor: WidgetStateProperty.resolveWith((x) => x.contains(WidgetState.selected) ? VColors.gold : VColors.muted)),
          segments: const [
            ButtonSegment(value: 'scroll', icon: Icon(Icons.grid_view, size: 16), label: Text('SCROLL')),
            ButtonSegment(value: 'pages', icon: Icon(Icons.auto_awesome_mosaic_outlined, size: 16), label: Text('PAGES')),
            ButtonSegment(value: 'book', icon: Icon(Icons.menu_book, size: 16), label: Text('BOOK')),
          ],
          selected: {_view},
          onSelectionChanged: (v) => setState(() => StorePrefs.instance.put('collection.view', v.first)),
        ),
        const SizedBox(height: 6),
        // 27.1: what to show, a Filters button with the full panel, and the
        // filters in use as chips you can remove one by one.
        Row(children: [
          Expanded(
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: 'all', label: FittedBox(fit: BoxFit.scaleDown, child: Text('ALL', maxLines: 1, softWrap: false))),
                ButtonSegment(value: 'collected', label: FittedBox(fit: BoxFit.scaleDown, child: Text('OWNED', maxLines: 1, softWrap: false))),
                ButtonSegment(value: 'missing', label: FittedBox(fit: BoxFit.scaleDown, child: Text('MISSING', maxLines: 1, softWrap: false))),
                ButtonSegment(value: 'duplicates', label: FittedBox(fit: BoxFit.scaleDown, child: Text('DUPES', maxLines: 1, softWrap: false))),
              ],
              selected: {show},
              onSelectionChanged: (v) => setState(() => show = v.first),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _filterCount > 0 ? VColors.red : VColors.raised, foregroundColor: _filterCount > 0 ? Colors.white : VColors.text, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12)),
            onPressed: () => _openFilters(context, weapons, game),
            icon: const Icon(Icons.tune, size: 18),
            label: Text(_filterCount > 0 ? 'FILTERS · $_filterCount' : 'FILTERS'),
          ),
        ]),
        if (_filterCount > 0) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final x in editionF) InputChip(avatar: CircleAvatar(radius: 5, backgroundColor: editionColor(x)), label: Text(x), onDeleted: () => setState(() => editionF = {...editionF}..remove(x))),
            for (final x in weaponF) InputChip(avatar: const Icon(Icons.gps_fixed, size: 14), label: Text(x), onDeleted: () => setState(() => weaponF = {...weaponF}..remove(x))),
            for (final x in setF) InputChip(avatar: const Icon(Icons.layers_outlined, size: 14), label: Text(x, overflow: TextOverflow.ellipsis), onDeleted: () => setState(() => setF = {...setF}..remove(x))),
            for (final x in rarityF) InputChip(avatar: const Icon(Icons.diamond_outlined, size: 14), label: Text(x), onDeleted: () => setState(() => rarityF = {...rarityF}..remove(x))),
            for (final b in _valueBands.where((b) => valueF.contains(b.$1))) InputChip(avatar: const Icon(Icons.toll, size: 14), label: Text(b.$2), onDeleted: () => setState(() => valueF = {...valueF}..remove(b.$1))),
            if (trend.isNotEmpty) InputChip(avatar: Icon(trend == 'up' ? Icons.trending_up : Icons.trending_down, size: 14, color: trend == 'up' ? VColors.green : VColors.red), label: Text(trend == 'up' ? 'Rising today' : 'Falling today'), onDeleted: () => setState(() => trend = '')),
            ActionChip(avatar: const Icon(Icons.clear_all, size: 16), label: const Text('CLEAR ALL'), onPressed: () => setState(_clearFilters)),
          ]),
        ],
        const SizedBox(height: 6),
        Text('${kind == 'all' ? 'All cards' : kind == 'val' ? 'All VALORANT' : cardGameName(book, kind)}: ${fmt(kind == 'all' ? gotAll : got)} of ${fmt(all.length)} collected · showing ${fmt(l.length)}', style: VText.m(9)),
        SizedBox(height: 8, child: _working ? const Center(child: LinearProgressIndicator(minHeight: 2, color: VColors.gold, backgroundColor: Colors.transparent)) : null),
      ]);
      final view = _view;
      final int perPage = cols * math.max<int>(4, (24 / cols).ceil());
      final int pages = math.max<int>(1, (l.length / perPage).ceil());
      final int page = _page.clamp(0, pages - 1);
      final from = view == 'pages' ? page * perPage : 0;
      final shown = view == 'pages' ? math.min(perPage, l.length - from) : l.length;
      final bookTitle = widget.fixedKind == null ? 'My collection' : cardGameName(book, kind);
      final bookSub = widget.fixedKind == null ? '${fmt(gotAll)} of ${fmt(totalAll)} cards' : '${fmt(_owned)} of ${fmt(all.length)} cards';
      final bookColor = widget.fixedKind == null ? VColors.gold : cardGameColor(kind);
      Widget pager() => PageBarControl(
            page: page,
            pages: pages,
            onPage: (p) {
              PackSfx.instance.page();
              setState(() => _page = p);
            },
          );
      final grid = CustomScrollView(slivers: [
        SliverPadding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), sliver: SliverToBoxAdapter(child: header)),
        if (all.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: tcg && TcgBook.instance.failed.contains(kind.substring(4))
                  ? Column(mainAxisSize: MainAxisSize.min, children: [const Muted('This card game couldn\'t load.'), TextButton(onPressed: () => TcgBook.instance.ensure(kind.substring(4)), child: const Text('TRY AGAIN'))])
                  : const CircularProgressIndicator(),
            ),
          )
        else if (l.isEmpty && (!_ready || _working))
          const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
        else if (l.isEmpty)
          SliverFillRemaining(hasScrollBody: false, child: Center(child: Muted(show == 'collected' ? 'No cards here yet. Buy some in the coin store or open a pack.' : 'Nothing matches.')))
        else if (view == 'book')
          SliverPadding(
            padding: pagePad(context, top: 4),
            sliver: SliverToBoxAdapter(
              child: Column(children: [
                CollectionBook(
                  key: _book,
                  title: bookTitle,
                  subtitle: bookSub,
                  color: bookColor,
                  count: l.length,
                  version: '$_memoKey${identityHashCode(l)}',
                  initialPage: _bookPage,
                  maxHeight: math.max(420, MediaQuery.sizeOf(context).height * 0.82),
                  card: (c, i) => _card(c, l, i, have),
                  onPage: (p) => setState(() => _bookPage = p),
                ),
                const SizedBox(height: 8),
                PageBarControl(page: _bookPage, pages: bookPages(l.length), color: bookColor, label: (p) => _bookLabel(p, l.length), onPage: (p) => _book.currentState?.goTo(p)),
                TextButton.icon(onPressed: () => _openBook(bookTitle, bookSub, bookColor, l, have), icon: const Icon(Icons.fullscreen), label: const Text('FULL SCREEN')),
              ]),
            ),
          )
        else ...[
          if (view == 'pages') SliverPadding(padding: pagePad(context, top: 0, bottom: 4), sliver: SliverToBoxAdapter(child: pager())),
          SliverPadding(
            padding: pagePad(context, top: 0, bottom: view == 'pages' ? 8 : 120),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 0.72),
              delegate: SliverChildBuilderDelegate((c, i) => _card(c, l, from + i, have), childCount: shown),
            ),
          ),
          if (view == 'pages') SliverPadding(padding: pagePad(context, top: 0), sliver: SliverToBoxAdapter(child: pager())),
        ],
      ]);
      if (widget.embedded) return grid;
      return Scaffold(appBar: AppBar(title: Text(widget.fixedKind == null ? 'CARD COLLECTION' : cardGameName(book, widget.fixedKind!).toUpperCase())), body: grid);
    });
  }

  /// 27.5: a card game's page header: its pack, progress and counts.
  Widget _gameHero(CardBook book, List<CardRef> all) {
    final owned = _owned, dupes = _dupes, copies = _copies;
    final total = all.length;
    final c = cardGameColor(kind);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.3), VColors.panel]),
        shape: cutShape(cut: 14, side: BorderSide(color: c.withValues(alpha: 0.6))),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 92, height: 136, child: CardGamePack(kindKey: kind, name: cardGameName(book, kind), compact: true)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(cardGameName(book, kind).toUpperCase(), style: VText.d(24, weight: FontWeight.w900)),
            Text(total == 0 ? 'Loading the cards…' : '$owned of ${fmt(total)} · ${(owned * 1000 / math.max(1, total)).round() / 10}% complete', style: VText.b(12, color: VColors.muted)),
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: total == 0 ? 0 : owned / total, minHeight: 7, backgroundColor: VColors.line, color: c)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (k, label, v) in [('all', 'ALL', total), ('collected', 'OWNED', owned), ('missing', 'MISSING', total - owned), ('duplicates', 'DUPES', dupes), ('collected', 'MY CARDS', copies)])
                InkWell(
                  onTap: () => setState(() => show = k),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: ShapeDecoration(color: (show == k && label != 'MY CARDS') ? c.withValues(alpha: 0.25) : VColors.black26, shape: cutShape(cut: 6, side: BorderSide(color: c.withValues(alpha: 0.4)))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(label, style: VText.m(8)),
                      Text(fmt(v), style: VText.d(16, weight: FontWeight.w900)),
                    ]),
                  ),
                ),
            ]),
          ]),
        ),
      ]),
    );
  }

  /// 27.1: the full filter panel: editions, weapons, sets and rarities (pick
  /// several), value bands, today's trend and the sort, all applied live.
  Future<void> _openFilters(BuildContext context, List<String> weapons, TcgGame? game) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: VColors.bg,
        builder: (c) => StatefulBuilder(builder: (c, set) {
          void upd(VoidCallback f) {
            setState(f);
            set(() {});
          }

          Widget title(String t, IconData i) => Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Row(children: [Icon(i, size: 18, color: VColors.red), const SizedBox(width: 8), Text(t, style: VText.d(17, weight: FontWeight.w900))]),
              );
          Widget multi(Set<String> on, Iterable<String> all, void Function(Set<String>) put, {Color Function(String)? color}) => Wrap(spacing: 6, runSpacing: 6, children: [
                for (final x in all)
                  FilterChip(
                    label: Text(x),
                    selected: on.contains(x),
                    avatar: color == null ? null : CircleAvatar(radius: 5, backgroundColor: color(x)),
                    showCheckmark: color == null,
                    selectedColor: (color?.call(x) ?? VColors.red).withValues(alpha: 0.3),
                    side: BorderSide(color: on.contains(x) ? (color?.call(x) ?? VColors.red) : VColors.line),
                    onSelected: (v) => upd(() => put(v ? ({...on, x}) : ({...on}..remove(x)))),
                  ),
              ]);
          final val = kind == 'skins' || kind == 'val' || kind == 'all';
          return FractionallySizedBox(
            heightFactor: 0.88,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
                child: Row(children: [
                  Expanded(child: Text('FILTERS', style: VText.d(24, weight: FontWeight.w900))),
                  TextButton(onPressed: () => upd(_clearFilters), child: const Text('CLEAR ALL')),
                  FilledButton(onPressed: () => Navigator.pop(c), child: const Text('DONE')),
                ]),
              ),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 30), children: [
                  title('SORT', Icons.sort),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final (k, l) in const [('rarity', 'Owned, rarest first'), ('newest', 'Newest collected'), ('price', 'Most valuable'), ('cheap', 'Least valuable'), ('copies', 'Most copies'), ('common', 'Most common'), ('name', 'Name')])
                      ChoiceChip(label: Text(l), selected: sort == k, onSelected: (_) => upd(() => sort = k)),
                  ]),
                  title("TODAY'S VALUE", Icons.query_stats),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    ChoiceChip(avatar: const Icon(Icons.trending_up, size: 16, color: VColors.green), label: const Text('Rising today'), selected: trend == 'up', onSelected: (v) => upd(() => trend = v ? 'up' : '')),
                    ChoiceChip(avatar: const Icon(Icons.trending_down, size: 16, color: VColors.red), label: const Text('Falling today'), selected: trend == 'down', onSelected: (v) => upd(() => trend = v ? 'down' : '')),
                  ]),
                  title('VALUE', Icons.toll),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final b in _valueBands)
                      FilterChip(label: Text(b.$2), selected: valueF.contains(b.$1), onSelected: (v) => upd(() => valueF = v ? {...valueF, b.$1} : ({...valueF}..remove(b.$1)))),
                  ]),
                  if (val) ...[
                    title('SKIN EDITION', Icons.diamond_outlined),
                    multi(editionF, kPackOdds.keys, (x) => editionF = x, color: editionColor),
                  ],
                  if (weapons.isNotEmpty) ...[
                    title('WEAPON', Icons.gps_fixed),
                    multi(weaponF, weapons, (x) => weaponF = x),
                  ],
                  if (game != null) ...[
                    title('SET', Icons.layers_outlined),
                    multi(setF, game.setNames.reversed, (x) => setF = x),
                    title('RARITY', Icons.auto_awesome),
                    multi(rarityF, game.rarityNames.where((x) => x.isNotEmpty), (x) => rarityF = x),
                  ],
                  if (!val && weapons.isEmpty && game == null)
                    const Padding(padding: EdgeInsets.only(top: 14), child: Muted('Pick a tab (Skins, a card game…) for more filters.', size: 11)),
                ]),
              ),
            ]),
          );
        }),
      );

}

// ---------------------------------------------------------------- earn coins

/// Every way to earn WishCoins, with the daily check-in and match coins.
class EarnCoins extends StatefulWidget {
  const EarnCoins({super.key, required this.book});
  final CardBook book;
  @override
  State<EarnCoins> createState() => _EarnCoinsState();
}

class _EarnCoinsState extends State<EarnCoins> {
  bool checking = false;
  String matchMsg = '';

  Future<void> _matches(AppScope s) async {
    setState(() {
      checking = true;
      matchMsg = '';
    });
    final r = await claimMatchCoins(s);
    if (!mounted) return;
    setState(() {
      checking = false;
      matchMsg = r.$2;
    });
    if (r.$1 > 0) toast(context, '+${coins(r.$1)} from your matches');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final book = CardBook(s.data);
    final st = book.stats;
    final ci = book.checkIn;
    final first = math.max(1, ci.day - 3);
    return ListView(padding: pagePad(context), children: [
      PremiumHero(
        icon: Icons.savings,
        title: 'EARN WISHCOINS',
        subtitle: 'Every way to earn, in one place. Both streaks multiply everything you earn.',
        color: VColors.amber,
        stats: [
          ('WISHCOINS', fmt(book.coins)),
          ('CHECK-IN STREAK', '${ci.claimed ? ci.day : ci.day - 1} days'),
          ('PLAY STREAK', '${st.playDays} days'),
          ('MULTIPLIER', '×${st.streakMultiplier.toStringAsFixed(1)}'),
        ],
      ),
      const SizedBox(height: 12),

      Panel(
        accent: VColors.gold,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.event_available, color: VColors.gold, size: 28),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('DAILY CHECK-IN', style: VText.d(20, weight: FontWeight.w900)),
              Text(ci.claimed ? 'Day ${ci.day} done. Come back tomorrow for ${coins(CardBook.checkInReward(ci.day + 1))}.' : 'Day ${ci.day} in a row. It grows every day you come back.', style: VText.b(12, color: VColors.muted)),
            ])),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            for (var d = first; d < first + 7; d++)
              Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: ShapeDecoration(
                    color: d < ci.day || (d == ci.day && ci.claimed) ? VColors.gold.withValues(alpha: 0.2) : VColors.bg,
                    shape: cutShape(cut: 6, side: BorderSide(color: d == ci.day ? VColors.gold : VColors.line, width: d == ci.day ? 2 : 1)),
                  ),
                  child: Column(children: [
                    Text('DAY $d', style: VText.m(8)),
                    const SizedBox(height: 4),
                    d < ci.day || (d == ci.day && ci.claimed) ? const Icon(Icons.check_circle, size: 18, color: VColors.gold) : WishCoin(size: 18, dim: d > ci.day),
                    const SizedBox(height: 2),
                    Text(fmt(CardBook.checkInReward(d)), style: VText.b(11, weight: FontWeight.w800)),
                  ]),
                ),
              ),
          ]),
          const SizedBox(height: 10),
          Builder(builder: (context) {
            final mult = book.stats.streakMultiplier;
            final next = math.min(MiniStats.kStreakMaxMult, 1 + MiniStats.kStreakStep * ci.day);
            return Container(
              padding: const EdgeInsets.all(10),
              decoration: ShapeDecoration(color: VColors.gold.withValues(alpha: 0.12), shape: cutShape(cut: 6, side: const BorderSide(color: VColors.gold))),
              child: Row(children: [
                Text('×${mult.toStringAsFixed(1)}', style: VText.d(26, weight: FontWeight.w900, color: VColors.gold)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'STREAK MULTIPLIER on everything you earn: VALORANT, minigames, missions, the battle pass, all of it. +0.1 every day in a row (up to ×${MiniStats.kStreakMaxMult.toStringAsFixed(0)}); missing a day resets it.${ci.claimed ? '' : ' Check in today for ×${next.toStringAsFixed(1)}.'}',
                    style: VText.b(11, color: VColors.text),
                  ),
                ),
              ]),
            );
          }),
          const SizedBox(height: 10),
          _RestoreStreak(book: book, kind: 'checkIn', color: VColors.gold, onDone: () => setState(() {})),
          FilledButton(
            onPressed: ci.claimed ? null : () => toast(context, 'Day ${ci.day}: +${coins(book.claimCheckIn())}'),
            child: Text(ci.claimed ? 'CHECKED IN TODAY' : 'CHECK IN FOR ${fmt(ci.reward)}'),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      _PlayStreakPanel(book: book, onClaim: () => setState(() {})),
      const SizedBox(height: 12),
      Panel(
        accent: VColors.red,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.sports_esports, color: VColors.red, size: 28),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // 18.0: the details are behind the info button.
              Row(children: [
                Text('PLAY VALORANT', style: VText.d(20, weight: FontWeight.w900)),
                IconButton(tooltip: 'How matches pay', visualDensity: VisualDensity.compact, icon: const Icon(Icons.info_outline, size: 20, color: VColors.muted), onPressed: () => showValorantEarnings(context)),
              ]),
              Text('Matches pay the most, with no caps. Collected by themselves too.', style: VText.b(12, color: VColors.muted)),
            ])),
          ]),
          const SizedBox(height: 6),
          if (book.winStreak >= 2) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${book.winStreak} wins in a row', style: VText.m(9, color: VColors.gold))),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: checking ? null : () => _matches(s),
            icon: checking ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.download_done),
            label: Text(checking ? 'CHECKING VALORANT…' : 'COLLECT VALORANT WISHCOINS'),
          ),
          if (matchMsg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(matchMsg, style: VText.b(12, color: VColors.muted))),
        ]),
      ),
      const SizedBox(height: 12),
      Panel(
        accent: VColors.violet,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.collections_bookmark, color: VColors.violet, size: 28),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('COLLECTION MILESTONES', style: VText.d(20, weight: FontWeight.w900)),
              Text(book.nextMilestone == null ? 'Every milestone reached. Legend.' : '${book.unique} of ${book.nextMilestone} different cards for +${coins(milestoneReward(book.nextMilestone!))}', style: VText.b(12, color: VColors.muted)),
            ])),
          ]),
          if (book.nextMilestone != null) ...[
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: (book.unique / book.nextMilestone!).clamp(0, 1).toDouble(), minHeight: 6, backgroundColor: VColors.line, color: VColors.violet)),
          ],
          if (kMilestones.any((n) => book.unique >= n && !book.claimedMilestones.contains(n))) ...[
            const SizedBox(height: 8),
            FilledButton(onPressed: () => toast(context, '+${coins(book.claimMilestones())}'), child: const Text('CLAIM MILESTONE')),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      const SizedBox(height: 16),
      Text('MORE WAYS TO EARN', style: VText.d(18, weight: FontWeight.w900)),
      Text('XP: VALORANT matches and weekly missions give the same XP as in the game, daily checkpoints 2,000, check-ins 2,000+, store checks 1,000, the weekly theme 10,000, app use 500, and minigames as before. XP has no limits: matches past the daily cap, app use keep giving XP.', style: VText.b(12, color: VColors.gold)),
      const SizedBox(height: 6),
      for (final (i, t, sub) in [
        (Icons.sports_esports, 'VALORANT matches', 'The biggest earner, with no caps: Premier ${fmt(CardBook.kModeCoins['premier']!)}, Competitive ${fmt(CardBook.kModeCoins['competitive']!)}, Unrated ${fmt(CardBook.kModeCoins['unrated']!)}, Swiftplay ${fmt(CardBook.kModeCoins['swiftplay']!)}, other modes 1,000 to 1,500, plus wins, streaks, kills, assists, rounds, plants, the first win of the day (${fmt(CardBook.kFirstWinCoins)}), the match XP, and your rank, party and account level multipliers.'),
        (Icons.local_fire_department, 'Daily play streak', 'Play one VALORANT game a day: ${fmt(CardBook.playReward(1))} on day 1 up to ${fmt(CardBook.playReward(14))} on day 14, and up to ×${MiniStats.kPlayStreakMax.toStringAsFixed(0)} on everything you earn.'),
        (Icons.event_available, 'Daily check-in', 'Open the app every day: ${fmt(CardBook.checkInReward(1))} on day 1 up to ${fmt(CardBook.checkInReward(14))} on day 14, and up to ×${MiniStats.kStreakMaxMult.toStringAsFixed(0)} on everything you earn.'),
        (Icons.shopping_bag_outlined, 'Buying in VALORANT', '${fmt(CardBook.kGamePurchaseCoins)} WishCoins for every purchase you make in the game that VALOWISH records on your Riot account. Purchases you log by hand don\'t count.'),
        (Icons.flag_outlined, 'Missions and battle pass', 'Weekly missions ${fmt(CardBook.kMissionCoins)} each, daily checkpoints ${fmt(CardBook.kCheckpointCoins)} plus ${CardBook.kCheckpointPartCoins} a part, battle pass tiers, epilogue tiers ${fmt(CardBook.kEpilogueTierCoins)}, ${fmt(CardBook.kPageDoneCoins)} for each finished page, and a big bonus for finishing the pass.'),
        (Icons.videogame_asset_outlined, 'Minigames', '25 WishCoins a run plus 12 per point, +75 for a new best, multiplied by your streaks.'),
        (Icons.today, 'Daily five', 'Five questions a day: WishCoins for every right answer.'),
        (Icons.emoji_events_outlined, 'Play this week', 'Finish the weekly theme World Cup for ${wishCoins(kWeeklyReward)} and 10,000 XP.'),
        (Icons.casino_outlined, 'Wheel and Reel', 'A free spin on each every day: WishCoins, free spins, Luck tokens or the Pirate token (and sometimes nothing).'),
        (Icons.storefront, 'Player market', 'Sell your cards to other players at your own price, and buy deals to sell on. Values move every day.'),
        (Icons.collections_bookmark_outlined, 'Collection milestones', 'WishCoins every time your collection reaches a milestone.'),
        (Icons.redeem, 'Gift codes', 'Codes from admins can hold WishCoins, XP, cards, pictures and tokens.'),
        (Icons.trending_up, 'Level ups', '${coins(MiniStats.levelReward(st.level + 1))} when you reach level ${st.level + 1}.'),
        (Icons.quiz_outlined, 'Quiz Show', 'WishCoins for every answer you get without too many hints.'),
        (Icons.store_outlined, 'Store checks', 'A few WishCoins each day you check your Daily Store, Night Market and accessories.'),
        (Icons.phone_android, 'Using VALOWISH', '${MiniStats.kUsageCoins} WishCoins every 5 minutes, up to ${MiniStats.kUsageCap} a day · ${st.usageToday()} today.'),
      ])
        ListTile(contentPadding: EdgeInsets.zero, leading: Icon(i, color: VColors.gold), title: Text(t, style: VText.b(14, weight: FontWeight.w800)), subtitle: Text(sub)),
      const SizedBox(height: 8),
      Text('All time: earned ${coins(st.earned)} · spent ${coins(st.spent)}', style: VText.m(9)),
      const SizedBox(height: 12),
      // 26.0: streak reminders, folded away at the bottom.
      Panel(
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: const ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            leading: Icon(Icons.notifications_active_outlined, color: VColors.amber),
            title: Text('Streak reminders', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('Evening reminders before a streak resets', style: TextStyle(fontSize: 11, color: VColors.muted)),
            children: [StreakAlertSwitches(panel: false)],
          ),
        ),
      ),
      const SizedBox(height: 8),
      const Muted('WishCoins and cards are just for fun: they have no real value and unlock nothing in VALORANT.', size: 11),
    ]);
  }
}

/// Checks every signed-in Riot account for new matches and pays for them.
/// Returns (coins, message).
/// 17.0: claims played matches by itself (Minigames on, a connected Riot
/// account), at most every 10 minutes; shows a toast when something came in.
DateTime? _lastAuto;
Future<void>? _autoRun;
Future<void> autoClaimMatches(BuildContext context, AppScope s) {
  if (!minigamesOn() || s.riot.accounts.every((a) => a.needsSignIn)) return Future.value();
  if (_lastAuto != null && DateTime.now().difference(_lastAuto!) < const Duration(minutes: 10)) return Future.value();
  _lastAuto = DateTime.now();
  return _autoRun ??= () async {
    try {
      final r = await claimMatchCoins(s);
      if (r.$1 > 0 && context.mounted) toast(context, r.$2);
    } catch (_) {
    } finally {
      _autoRun = null;
    }
  }();
}

Future<(int, String)> claimMatchCoins(AppScope s) async {
  final book = CardBook(s.data);
  final accounts = [for (final a in s.riot.accounts) if (!a.needsSignIn) a];
  if (accounts.isEmpty) return (0, 'Connect a Riot account in Profile to earn WishCoins from your matches.');
  final since = DateTime.tryParse(book.matchesSince)?.millisecondsSinceEpoch ?? 0;
  final levelsNow = <String, int>{};
  final claimed = book.claimedMatches.toSet();
  final found = <VMatch>[];
  var failed = 0;
  for (final a in accounts) {
    try {
      final f = await s.riot.client.fresh(a);
      // The real account XP each match gave, from Riot's XP history.
      final xpBy = <String, int>{};
      var level = 0;
      try {
        final ax = await s.riot.client.accountXp(f);
        levelsNow[a.puuid] = ax.level;
        level = ax.level;
        for (final g in ax.history) {
          xpBy[g.id] = g.delta;
        }
      } catch (_) {}
      // Rank, RR and peak for the rank multiplier; RR won per match.
      var tier = 0, rr = 0, peak = 0;
      try {
        final rk = await s.riot.client.rank(f, '');
        tier = rk.tier;
        rr = rk.rr;
        peak = rk.peakTier;
      } catch (_) {}
      var rrBy = <String, int>{};
      try {
        rrBy = await s.riot.client.rrChanges(f);
      } catch (_) {}
      final h = await s.riot.client.matchHistory(f);
      for (final m in h) {
        if (m.start < since || claimed.contains(m.id) || found.any((x) => x.id == m.id)) continue;
        if (found.where((x) => x.account == a.puuid).length >= 30) break;
        var won = false, kills = 0, assists = 0, rounds = 0, plants = 0, party = 1;
        var queue = '';
        try {
          final j = await s.riot.client.matchJson(f, m.id);
          queue = '${asMap(j['matchInfo'])['queueID'] ?? ''}';
          final me = asList(j['players']).whereType<Map>().where((p) => p['subject'] == a.puuid).firstOrNull;
          if (me != null) {
            final st = asMap(me['stats']);
            kills = (st['kills'] as num?)?.toInt() ?? 0;
            assists = (st['assists'] as num?)?.toInt() ?? 0;
            final team = me['teamId'];
            final t = asList(j['teams']).whereType<Map>().where((t) => t['teamId'] == team).firstOrNull;
            won = t?['won'] == true;
            rounds = (t?['roundsWon'] as num?)?.toInt() ?? 0;
            plants = asList(j['roundResults']).whereType<Map>().where((r) => r['bombPlanter'] == a.puuid).length;
            // Players who queued with you share your party.
            final pid = me['partyId'];
            if (pid != null && '$pid'.isNotEmpty) party = asList(j['players']).whereType<Map>().where((p) => p['partyId'] == pid).length.clamp(1, 5);
          }
        } catch (_) {}
        found.add((id: m.id, won: won, kills: kills, start: m.start, account: a.puuid, xp: xpBy[m.id] ?? (won ? 5000 : 3000), queue: queue, assists: assists, rounds: rounds, plants: plants, party: party, tier: tier, rr: rr, peak: peak, rrGain: rrBy[m.id] ?? 0, level: level));
      }
    } catch (_) {
      failed++;
    }
  }
  final r = book.addMatches(found);
  // Weekly missions and battle pass tiers done in VALORANT.
  final missionKeys = <String, int>{};
  final checkpointKeys = <String>[];
  final partKeys = <String>[];
  final passLevels = <String, (int, ContractDef?)>{};
  final today = CardBook.dayKey();
  for (final a in accounts) {
    try {
      final f = await s.riot.client.fresh(a);
      try {
        final t = await s.riot.client.dailyTicket(f);
        for (var i = 0; i < t.length; i++) {
          if (t[i] >= 4) checkpointKeys.add('${a.puuid}:$today:$i');
          for (var p = 1; p <= t[i].clamp(0, 4); p++) {
            partKeys.add('${a.puuid}:$today:$i:$p');
          }
        }
      } catch (_) {}
      final cs = await s.riot.client.contracts(f);
      for (final m in cs.missions) {
        final def = s.content.missions[m.id.toLowerCase()];
        if (m.complete && (def?.type.toLowerCase().contains('weekly') ?? false)) missionKeys['${a.puuid}:${m.id}:${m.expires?.toIso8601String().substring(0, 10) ?? ''}'] = (def?.xp ?? 0) > 0 ? def!.xp : 5000;
      }
      for (final c in cs.contracts) {
        final def = s.content.contract(c.contractId);
        if (def != null && (def.relationType == 'Season' || def.relationType == 'Event')) passLevels['${a.puuid}:${c.contractId}'] = (c.level, def);
      }
    } catch (_) {}
  }
  final cp = book.payCheckpoints(checkpointKeys, partKeys);
  final mi = book.payMissions(missionKeys);
  final pa = book.payPass(passLevels);
  final lv = book.payRiotLevels(levelsNow);
  final extra = [
    if (cp.coins > 0) '+${coins(cp.coins)} for daily checkpoints',
    if (mi.n > 0) '+${coins(mi.coins)} for ${mi.n} weekly mission${mi.n == 1 ? '' : 's'}',
    if (pa.n > 0) '+${coins(pa.coins)} for ${pa.n} battle pass tier${pa.n == 1 ? '' : 's'}',
    if (lv.n > 0) '+${coins(lv.coins)} for ${lv.n} Riot account level${lv.n == 1 ? '' : 's'}',
  ].join(' · ');
  final got = r.coins + cp.coins + mi.coins + pa.coins + lv.coins;
  if (r.coins == 0 && got > 0) return (got, '$extra.');
  if (got > 0) return (got, '${extra.isEmpty ? '' : '$extra · '}+${coins(r.coins)} for ${found.length} new match${found.length == 1 ? '' : 'es'}.${r.streak >= 2 ? ' You\'re on ${r.streak} wins in a row.' : ''}');
  if (failed == accounts.length) return (0, 'Couldn\'t reach Riot right now. Try again in a bit.');
  return (0, 'Nothing new since your last check: no new matches, daily checkpoints, weekly missions or battle pass tiers. (A battle pass starts counting from the tier it was on when first checked.)');
}

/// 18.0.1: the daily play streak, laid out like the daily check-in.
class _PlayStreakPanel extends StatelessWidget {
  const _PlayStreakPanel({required this.book, required this.onClaim});
  final CardBook book;
  final VoidCallback onClaim;
  @override
  Widget build(BuildContext context) {
    final p = book.playStreak;
    final first = math.max(1, p.day - 3);
    final mult = book.stats.playMultiplier;
    final next = math.min(MiniStats.kPlayStreakMax, 1 + MiniStats.kStreakStep * p.day);
    bool done(int d) => d < p.day || (d == p.day && p.claimed);
    return Panel(
      accent: VColors.red,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.local_fire_department, color: VColors.red, size: 28),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('DAILY PLAY STREAK', style: VText.d(20, weight: FontWeight.w900)),
            Text(
              p.claimed
                  ? 'Day ${p.day} done. Play a game tomorrow for ${coins(CardBook.playReward(p.day + 1))}.'
                  : p.played
                      ? 'You played today: claim day ${p.day}.'
                      : 'Play at least one VALORANT game today (any mode) to ${p.day == 1 ? 'start' : 'keep'} your streak, then collect it here.',
              style: VText.b(12, color: VColors.muted),
            ),
          ])),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          for (var d = first; d < first + 7; d++)
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: ShapeDecoration(
                  color: done(d) ? VColors.red.withValues(alpha: 0.2) : VColors.bg,
                  shape: cutShape(cut: 6, side: BorderSide(color: d == p.day ? VColors.red : VColors.line, width: d == p.day ? 2 : 1)),
                ),
                child: Column(children: [
                  Text('DAY $d', style: VText.m(8)),
                  const SizedBox(height: 4),
                  done(d) ? const Icon(Icons.check_circle, size: 18, color: VColors.red) : Icon(Icons.sports_esports, size: 18, color: d > p.day ? VColors.dim : VColors.text),
                  const SizedBox(height: 2),
                  Text(fmt(CardBook.playReward(d)), style: VText.b(11, weight: FontWeight.w800)),
                ]),
              ),
            ),
        ]),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: ShapeDecoration(color: VColors.red.withValues(alpha: 0.12), shape: cutShape(cut: 6, side: const BorderSide(color: VColors.red))),
          child: Row(children: [
            Text('×${mult.toStringAsFixed(1)}', style: VText.d(26, weight: FontWeight.w900, color: VColors.red)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'PLAY STREAK MULTIPLIER on all XP and WishCoins, on top of the check-in streak. +0.1 every day you play (up to ×${MiniStats.kPlayStreakMax.toStringAsFixed(0)}); a day without a game resets it.${p.played ? '' : ' Play today for ×${next.toStringAsFixed(1)}.'}',
                style: VText.b(11, color: VColors.text),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        _RestoreStreak(book: book, kind: 'playStreak', color: VColors.red, onDone: onClaim),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: VColors.red),
          onPressed: !p.played || p.claimed
              ? null
              : () {
                  toast(context, 'Play streak day ${p.day}: +${coins(book.claimPlayStreak())}');
                  onClaim();
                },
          child: Text(p.claimed ? 'COLLECTED TODAY' : p.played ? 'COLLECT ${fmt(p.reward)}' : 'PLAY A GAME TODAY'),
        ),
      ]),
    );
  }
}

/// The shop's tab ids, in order (22.0: each has its own colour).
final kShopTabIds = [for (final t in _ShopTabs.tabs) t.$1];

class _ShopTabs extends StatelessWidget {
  const _ShopTabs({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  // Shops, then openings, then trading, your cards and earning.
  static const tabs = [
    ('store', 'Store', Icons.storefront_outlined, VColors.red, false),
    ('night', 'Night Market', Icons.nightlight_outlined, VColors.violet, false),
    ('vault', 'Vault & Bundles', Icons.diamond_outlined, VColors.gold, false),
    ('rip', 'Packs', Icons.inventory_2, VColors.red, false),
    ('singles', 'Singles', Icons.style, VColors.gold, false),
    ('cases', 'Cases', Icons.work, VColors.amber, false),
    ('crates', 'Crates', Icons.inventory, VColor(0xFF9BA57A), false),
    ('packages', 'Spin', Icons.redeem, VColors.violet, false),
    ('jackpot', 'Jackpot', Icons.casino, VColors.gold, false),
    ('wheel', 'Wheel', Icons.album, VColors.gold, true),
    ('reel', 'Reel', Icons.view_carousel, VColor(0xFF4FB8E8), true),
    ('packs', 'Limited packs', Icons.inventory_2_outlined, VColors.amber, false),
    ('market', 'Player Market', Icons.groups_outlined, VColor(0xFF4FB8E8), false),
    ('collection', 'Collection', Icons.collections_bookmark_outlined, VColors.green, false),
    ('earn', 'Earn WishCoins', Icons.savings_outlined, VColors.amber, false),
  ];

  @override
  Widget build(BuildContext context) => SfxTag('tab', child: _build(context));

  Widget _build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final wide = w >= 1000;
    Widget tile((String, String, IconData, Color, bool) t) {
      final on = value == t.$1;
      final c = uniqueColor('shop:${t.$1}');
      return Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 8),
        child: Material(
          color: on ? c : VColors.panel,
          shape: cutShape(cut: 8, side: BorderSide(color: on ? c : c.withValues(alpha: 0.35))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onChanged(t.$1),
            child: Container(
              width: wide ? null : 92,
              padding: EdgeInsets.symmetric(horizontal: wide ? 14 : 6, vertical: wide ? 10 : 8),
              decoration: on ? null : BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.14), Colors.transparent])),
              child: wide
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(t.$3, size: 18, color: on ? VColors.white : c),
                      const SizedBox(width: 8),
                      Text(t.$2.toUpperCase(), style: VText.d(15, weight: FontWeight.w900, color: on ? VColors.white : VColors.text)),
                      if (t.$5) ...[const SizedBox(width: 6), _newTag(on)],
                    ])
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      Stack(clipBehavior: Clip.none, children: [
                        Icon(t.$3, size: 22, color: on ? VColors.white : c),
                        if (t.$5) Positioned(right: -26, top: -4, child: _newTag(on)),
                      ]),
                      const SizedBox(height: 4),
                      Text(t.$2.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.d(11, weight: FontWeight.w900, color: on ? VColors.white : VColors.text)),
                    ]),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 2),
      child: wide
          ? Wrap(children: [for (final t in tabs) tile(t)])
          : SizedBox(height: 74, child: ListView(scrollDirection: Axis.horizontal, children: [for (final t in tabs) tile(t)])),
    );
  }

  Widget _newTag(bool on) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(color: on ? VColors.white : VColors.green, borderRadius: BorderRadius.circular(3)),
        child: Text('NEW', style: VText.b(8, weight: FontWeight.w900, color: on ? VColors.red : VColors.black)),
      );
}


/// 26.0: buy a broken streak back, day by day. Priced so that starting over is
/// usually the better deal.
class _RestoreStreak extends StatelessWidget {
  const _RestoreStreak({required this.book, required this.kind, required this.color, required this.onDone});
  final CardBook book;
  final String kind;
  final Color color;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) {
    final r = book.restoreInfo(kind);
    if (r == null) return const SizedBox();
    final name = kind == 'playStreak' ? 'play streak' : 'check-in streak';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: color, side: BorderSide(color: color.withValues(alpha: 0.6)), padding: const EdgeInsets.symmetric(vertical: 12)),
        icon: const Icon(Icons.history, size: 18),
        label: Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: Text('BUY BACK YOUR ${r.streak}-DAY STREAK  ', overflow: TextOverflow.ellipsis)), CoinAmount(r.cost, size: 12)]),
        onPressed: () async {
          final ok = await confirm(
            context,
            title: 'BUY BACK YOUR STREAK?',
            message: 'You missed ${r.missed} day${r.missed == 1 ? '' : 's'} of your ${r.streak}-day $name. Bringing it back costs ${fmt(r.cost)} WishCoins (${fmt(r.cost ~/ r.missed)} for each missed day). Starting over is almost always the better deal.',
            ok: 'PAY ${fmt(r.cost)}',
            danger: true,
          );
          if (!ok || !context.mounted) return;
          if (book.coins < r.cost) {
            toast(context, 'You need ${coins(r.cost - book.coins)} more.');
            return;
          }
          if (book.restoreStreak(kind)) {
            toast(context, 'Your ${r.streak}-day $name is back');
            onDone();
          }
        },
      ),
    );
  }
}


/// 27.1: a colour for each card game rarity tier in the odds list.
int rarityColorForTcg(int tier) => switch (tier) { 6 => 0xFFFF3D6E, 5 => 0xFFFFC23D, 4 => 0xFFB36BFF, 3 => 0xFF3FA9FF, 2 => 0xFF2FD18B, _ => 0xFF9AA4AE };


// ---------------------------------------------------------------- 27.5 card games

/// Every card game in your collection: all VALORANT, each VALORANT kind and
/// each card game you have on.
List<(String, String)> cardGameEntries(CardBook book) => [('val', 'All VALORANT'), ...book.kinds];

String cardGameName(CardBook book, String k) => k == 'val' ? 'All VALORANT' : (book.kinds.where((x) => x.$1 == k).firstOrNull?.$2 ?? (k.startsWith('tcg:') ? tcgGame(k.substring(4))?.name : null) ?? k);

Color cardGameColor(String k) => k.startsWith('tcg:')
    ? Color(tcgGame(k.substring(4))?.color ?? 0xFF888888)
    : switch (k) {
        'skins' => VColors.red,
        'buddies' => VColors.amber,
        'playercards' => VColors.violet,
        'sprays' => VColors.green,
        'playertitles' => VColors.gold,
        'flex' => const VColor(0xFF3FA9E0),
        _ => VColors.red,
      };

/// (cards in the game, cards you have) without building the cards.
(int, int) cardGameProgress(AppScope s, CardBook book, String k) {
  final have = book.cards;
  if (k == 'val') {
    var t = 0, g = 0;
    for (final x in book.kinds.where((x) => !x.$1.startsWith('tcg:'))) {
      final p = cardGameProgress(s, book, x.$1);
      t += p.$1;
      g += p.$2;
    }
    return (t, g);
  }
  if (k.startsWith('tcg:')) return (kindCount(s, k), have.keys.where((id) => id.startsWith('$k:')).length);
  final items = kindItems(s, k);
  return (items.length, items.where((x) => (have[x.id] ?? 0) > 0).length);
}

/// 31.0: card games that are cosmetics (CS2 skins, Fortnite), drawn like items.
String cosmeticGame(Item it) {
  final g = tcgGameOf(it.id);
  return g == 'cs2skins' || g == 'fortnitecosmetics' ? g : '';
}

Color cosmeticColor(String game, String rarity) {
  final r = rarity.toLowerCase();
  if (game == 'cs2skins') {
    return switch (r) {
      'consumer grade' => const VColor(0xFFB0C3D9),
      'industrial grade' => const VColor(0xFF5E98D9),
      'mil-spec grade' => const VColor(0xFF4B69FF),
      'restricted' => const VColor(0xFF8847FF),
      'classified' => const VColor(0xFFD32CE6),
      'covert' => const VColor(0xFFEB4B4B),
      _ => const VColor(0xFFE4AE39),
    };
  }
  return switch (r) {
    'common' => const VColor(0xFF8A9BA8),
    'uncommon' => const VColor(0xFF60AA3A),
    'rare' => const VColor(0xFF49ACF2),
    'epic' => const VColor(0xFFB15BE2),
    'legendary' => const VColor(0xFFD37841),
    'marvel series' => const VColor(0xFFC53334),
    'dc series' => const VColor(0xFF5475C7),
    'icon series' => const VColor(0xFF3FB8C9),
    'gaming legends series' => const VColor(0xFF5B3FD1),
    'star wars series' => const VColor(0xFFE7C413),
    'dark series' => const VColor(0xFFFF42E7),
    'shadow series' => const VColor(0xFF6C6C6C),
    'frozen series' => const VColor(0xFF94DFFF),
    'lava series' => const VColor(0xFFEA8D23),
    'slurp series' => const VColor(0xFF29F1A3),
    'crew series' => const VColor(0xFF2B7CE2),
    'golden series' => const VColor(0xFFE5B84A),
    _ => const VColor(0xFF49ACF2),
  };
}

/// The item on its rarity background, high quality.
Widget cosmeticArt(Item item, String game) {
  final c = cosmeticColor(game, cardRarity(item));
  final raw = item.icon.isNotEmpty ? item.icon : item.small;
  final bottom = raw.endsWith('#bottom');
  final url = raw.split('#').first;
  final fn = game == 'fortnitecosmetics';
  return Stack(fit: StackFit.expand, children: [
    // Fortnite: the bright radial background of its rarity; CS2: dark with
    // the rarity glowing from below, like the game's inventory.
    DecoratedBox(
      decoration: BoxDecoration(
        gradient: fn
            ? RadialGradient(center: const Alignment(0, -0.25), radius: 0.95, colors: [Color.lerp(c, VColors.white, 0.25)!, c, Color.lerp(c, VColors.black, 0.55)!], stops: const [0, 0.55, 1])
            : RadialGradient(center: const Alignment(0, 1.1), radius: 1.3, colors: [c.withValues(alpha: 0.75), Color.lerp(c, const VColor(0xFF14171D), 0.8)!, const VColor(0xFF0F1115)], stops: const [0, 0.55, 1]),
      ),
    ),
    if (!fn)
      Positioned(left: 0, right: 0, bottom: 0, height: 4, child: ColoredBox(color: c)),
    Padding(
      padding: bottom ? const EdgeInsets.fromLTRB(4, 22, 4, 0) : const EdgeInsets.fromLTRB(10, 24, 10, 34),
      child: LayoutBuilder(builder: (context, box) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final w = (box.maxWidth.isFinite ? box.maxWidth : 300) * dpr;
        return webImage(url,
            fit: BoxFit.contain,
            alignment: bottom ? Alignment.bottomCenter : Alignment.center,
            filterQuality: FilterQuality.high,
            cacheWidth: (w * 1.25).round().clamp(128, 1200));
      }),
    ),
  ]);
}

/// A card game shown as a sealed pack: its colour, foil shine, your best
/// card on the front and your progress.
class CardGamePack extends StatelessWidget {
  const CardGamePack({super.key, required this.kindKey, required this.name, this.compact = false});
  final String kindKey, name;
  final bool compact;
  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        final c = cardGameColor(kindKey);
        final (total, got) = cardGameProgress(s, book, kindKey);
        // The front card: your rarest card of this game.
        Item? front;
        final ids = book.cards.keys.where((id) => kindKey == 'val' ? !id.startsWith('tcg:') : kindKey.startsWith('tcg:') ? id.startsWith('$kindKey:') : id.startsWith('$kindKey:'));
        var best = -1;
        for (final id in ids.take(400)) {
          final it = cardItem(s.catalog, id);
          if (!it.known) continue;
          final v = cardPrice(s.data, it);
          if (v > best) {
            best = v;
            front = it;
          }
        }
        final pack = ClipPath(
          clipper: _CrimpClipper(),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(c, VColors.white, 0.15)!, c, Color.lerp(c, VColors.black, 0.55)!], stops: const [0, 0.45, 1]),
            ),
            child: Stack(children: [
              // Foil shine.
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: const Alignment(-1, -1), end: const Alignment(1, 1), colors: [VColors.white.withValues(alpha: 0), VColors.white.withValues(alpha: 0.22), VColors.white.withValues(alpha: 0)], stops: const [0.3, 0.45, 0.6]),
                  ),
                ),
              ),
              if (front != null)
                Align(
                  alignment: const Alignment(0, -0.15),
                  child: FractionallySizedBox(
                    widthFactor: 0.62,
                    child: Transform.rotate(angle: -0.06, child: AspectRatio(aspectRatio: 0.72, child: IgnorePointer(child: CollectCard(item: front)))),
                  ),
                )
              else
                Align(alignment: const Alignment(0, -0.2), child: Icon(kindKey.startsWith('tcg:') ? Icons.style : Icons.gps_fixed, size: compact ? 30 : 40, color: VColors.white70)),
              // Name band and progress.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: EdgeInsets.fromLTRB(8, 6, 8, compact ? 10 : 12),
                  decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColors.black.withValues(alpha: 0), VColors.black.withValues(alpha: 0.85)])),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name.toUpperCase(), maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(compact ? 11 : 13, weight: FontWeight.w900, color: VColors.white)),
                    if (!compact) ...[
                      const SizedBox(height: 2),
                      Text(total == 0 ? '$got owned' : '$got / ${fmt(total)}', style: VText.m(8, color: VColors.white70)),
                      const SizedBox(height: 4),
                      ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: total == 0 ? 0 : got / total, minHeight: 3, backgroundColor: VColors.white24, color: VColors.white)),
                    ],
                  ]),
                ),
              ),
            ]),
          ),
        );
        if (compact) return pack;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CardCollection(fixedKind: kindKey))),
            child: Container(
              decoration: BoxDecoration(boxShadow: [BoxShadow(color: c.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 4))]),
              child: pack,
            ),
          ),
        );
      });
}

/// The crimped top and bottom edges of a sealed pack.
class _CrimpClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    const teeth = 14;
    final w = size.width, h = size.height, d = math.min(5.0, h * 0.03);
    final p = Path()..moveTo(0, d);
    for (var i = 0; i < teeth; i++) {
      final x0 = w * i / teeth;
      p.lineTo(x0 + w / teeth / 2, 0);
      p.lineTo(x0 + w / teeth, d);
    }
    p.lineTo(w, h - d);
    for (var i = teeth; i > 0; i--) {
      final x0 = w * i / teeth;
      p.lineTo(x0 - w / teeth / 2, h);
      p.lineTo(x0 - w / teeth, h - d);
    }
    return p..close();
  }

  @override
  bool shouldReclip(_CrimpClipper old) => false;
}

/// Every card game as a pack, with a search.
class CardGamesPage extends StatefulWidget {
  const CardGamesPage({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<CardGamesPage> createState() => _CardGamesPageState();
}

class _CardGamesPageState extends State<CardGamesPage> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final body = Live(builder: (context, s) {
      final book = CardBook(s.data);
      final ql = q.trim().toLowerCase();
      final list = cardGameEntries(book).where((g) => ql.isEmpty || g.$2.toLowerCase().contains(ql)).toList();
      return ListenableBuilder(
        listenable: TcgBook.instance,
        builder: (context, _) => CustomScrollView(slivers: [
          SliverPadding(
            padding: pagePad(context, top: 12, bottom: 0),
            sliver: SliverToBoxAdapter(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                PremiumHero(
                  icon: Icons.style,
                  title: 'CARD GAMES',
                  subtitle: '${cardGameEntries(book).length - 1} card games and VALORANT kinds · tap one for its cards, progress and filters',
                  color: VColors.violet,
                ),
                const SizedBox(height: 12),
                TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search card games'), onChanged: (v) => setState(() => q = v)),
                const SizedBox(height: 12),
              ]),
            ),
          ),
          if (list.isEmpty)
            const SliverFillRemaining(hasScrollBody: false, child: Center(child: Muted('No card game matches.')))
          else
            SliverPadding(
              padding: pagePad(context, top: 0),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 170, mainAxisSpacing: 14, crossAxisSpacing: 12, childAspectRatio: 0.66),
                delegate: SliverChildBuilderDelegate((c, i) => CardGamePack(kindKey: list[i].$1, name: list[i].$2), childCount: list.length),
              ),
            ),
        ]),
      );
    });
    if (widget.embedded) return body;
    return Scaffold(appBar: AppBar(title: const Text('CARD GAMES')), body: body);
  }
}

/// 34.0: a card whose picture doesn't exist anywhere (some foils and promos),
/// drawn in its game's colours, so it's never a blank card.
class DrawnCard extends StatelessWidget {
  const DrawnCard(this.item, {super.key});
  final Item item;
  @override
  Widget build(BuildContext context) {
    final c = vivid(cardColor(item));
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth.isFinite ? box.maxWidth : 200.0;
      return DecoratedBox(
        decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.35), radius: 1.1, colors: [Color.lerp(c, Colors.white, 0.12)!, Color.lerp(c, Colors.black, 0.45)!, const Color(0xFF0D1117)], stops: const [0, 0.5, 1])),
        child: Padding(
          padding: EdgeInsets.fromLTRB(w * 0.08, w * 0.16, w * 0.08, w * 0.24),
          child: Container(
            decoration: ShapeDecoration(color: const Color(0x55000000), shape: cutShape(cut: w * 0.09, side: BorderSide(color: Colors.white.withValues(alpha: 0.35), width: w > 200 ? 2 : 1))),
            padding: EdgeInsets.all(w * 0.05),
            child: FittedBox(
              child: SizedBox(
                width: 200,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.style, size: 64, color: Colors.white.withValues(alpha: 0.9)),
                  const SizedBox(height: 12),
                  Text(item.name.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), ''), textAlign: TextAlign.center, maxLines: 4, overflow: TextOverflow.ellipsis, style: VText.d(27, weight: FontWeight.w900, color: Colors.white)),
                  const SizedBox(height: 8),
                  Text((tcgGame(tcgGameOf(item.id))?.name ?? '').toUpperCase(), textAlign: TextAlign.center, style: VText.d(14, weight: FontWeight.w700, color: Colors.white70)),
                ]),
              ),
            ),
          ),
        ),
      );
    });
  }
}
