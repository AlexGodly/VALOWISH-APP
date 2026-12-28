// 14.0: Minigames, a Discover tab. A hub (level, XP, coins, day streak, Daily
// five) and quick games about agents, maps, skins and weapons, plus Quiz Show,
// Random Skin Picker, Taste Sync and the weekly challenges (minigames_extra).
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data' show ByteData;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/discover_data.dart';
import '../data/multiplayer.dart' show mpRng, Mp;
import '../data/minigames.dart';
import '../engine/engine.dart' show fmt;
import 'gambling.dart' show GamblingHub;
import 'wheel_reel.dart' show WheelReelScreen;
import 'minigames_extra.dart';
import 'minigames_v29.dart';
import 'minigames_v30.dart';
import 'minigames_weapons.dart';
import 'pack_rip.dart' show sfxPlay;
import 'pack_sfx.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'minigames_guess.dart';
import 'unique_colors.dart';
import 'multiplayer_screen.dart' show MultiplayerScreen;
import 'notices_screen.dart' show NoticeBell;
import '../data/card_book.dart';
import '../data/tcg_book.dart' show cardItem;
import '../data/perf.dart';
import 'admin_screen.dart' show redeemCode;
import 'card_shop.dart';
import 'collectors.dart';
import 'wishcoin.dart';
import 'net_image.dart';
import 'person.dart' show openPerson;
import 'profile_picture.dart' show myBackground, myPicture;
import 'profile_screen.dart' show AccountScreen;
import 'profiles.dart' show valowishName;
import 'theme.dart';
import 'widgets.dart';

// ---------------------------------------------------------------- questions

class MiniOpt {
  const MiniOpt(this.label, {this.image = '', this.item, this.round = false});
  final String label, image;
  final Item? item;
  final bool round;
}

class MiniQ {
  const MiniQ({required this.prompt, required this.options, required this.answer, this.explain = '', this.title = '', this.grid = false, this.pixel = ''});
  final String title, explain;
  final Widget prompt;
  final List<MiniOpt> options;
  final int answer;
  final bool grid;
  /// Agent Guess: the picture that starts pixelated and clears up.
  final String pixel;
}

class MiniGameDef {
  const MiniGameDef(this.id, this.title, this.sub, this.icon, this.color, this.section, {this.mode = 'rounds', this.make, this.open});
  final String id, title, sub, section;
  final IconData icon;
  final Color color;
  /// rounds (10), streak (until wrong), lives (2), timed (60 s).
  final String mode;
  final MiniQ? Function(AppScope s, math.Random r)? make;
  final void Function(BuildContext context)? open;
  /// 22.0: the game's own colour (no two games share one).
  Color get tint => uniqueColor('game:$id');
}

Widget _pic(String url, {double h = 120, bool round = false}) => SizedBox(
      height: h,
      child: url.isEmpty
          ? const Icon(Icons.image_not_supported_outlined, color: VColors.muted)
          : round
              ? ClipOval(child: AspectRatio(aspectRatio: 1, child: webImage(url, fit: BoxFit.cover)))
              : webImage(url, fit: BoxFit.contain),
    );

List<T> _pickN<T>(List<T> l, int n, math.Random r) => ([...l]..shuffle(r)).take(n).toList();

/// Four options with the right one somewhere.
(List<MiniOpt>, int) _four(MiniOpt right, List<MiniOpt> wrong, math.Random r) {
  final opts = [right, ...wrong.take(3)]..shuffle(r);
  return (opts, opts.indexOf(right));
}

List<Item> _skins(AppScope s) => s.catalog.kind('skins').where((x) => !x.isDefault && x.known && x.weapon.isNotEmpty && x.icon.isNotEmpty).toList();
List<Item> _pricedSkins(AppScope s) => _skins(s).where((x) => (priceOf(s.data, x) ?? 0) > 0).toList();
String collectionOf(Item it) => it.name.replaceAll(it.weapon, '').replaceAll(RegExp(r'\s+'), ' ').trim();

MiniQ? qAbilityMaster(AppScope s, math.Random r) {
  final ags = DiscoverData.instance.agents.where((a) => a.abilities.length >= 4).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final ab = a.abilities.where((x) => x.icon.isNotEmpty).toList()..shuffle(r);
  if (ab.isEmpty) return null;
  final right = ab.first;
  final wrong = [for (final x in ags) ...x.abilities].where((x) => x.name != right.name).toList()..shuffle(r);
  final (opts, i) = _four(MiniOpt(right.name), [for (final w in wrong) MiniOpt(w.name)], r);
  return MiniQ(title: 'Name this ability', prompt: _pic(right.icon, h: 90), options: opts, answer: i, explain: '${right.name} is ${a.name}\'s ${right.slot == 'Ultimate' ? 'ultimate' : 'ability'}. ${right.description}');
}

MiniQ? qKitMaster(AppScope s, math.Random r) {
  final ags = DiscoverData.instance.agents.where((a) => a.abilities.isNotEmpty).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final ab = a.abilities.where((x) => x.icon.isNotEmpty).toList()..shuffle(r);
  if (ab.isEmpty) return null;
  final wrong = ags.where((x) => x.id != a.id).toList()..shuffle(r);
  final (opts, i) = _four(MiniOpt(a.name, image: a.icon, round: true), [for (final w in wrong) MiniOpt(w.name, image: w.icon, round: true)], r);
  return MiniQ(title: 'Whose ability is this?', prompt: Column(children: [_pic(ab.first.icon, h: 80), Text(ab.first.name, style: VText.b(14, color: VColors.muted))]), options: opts, answer: i, grid: true, explain: '${ab.first.name} belongs to ${a.name}.');
}

MiniQ? qKitCheck(AppScope s, math.Random r) {
  final ags = DiscoverData.instance.agents.where((a) => a.abilities.length >= 4).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final right = a.abilities[r.nextInt(a.abilities.length)];
  final wrong = [for (final x in ags.where((x) => x.id != a.id)) ...x.abilities].where((x) => x.icon.isNotEmpty).toList()..shuffle(r);
  final (opts, i) = _four(MiniOpt(right.name, image: right.icon), [for (final w in wrong) MiniOpt(w.name, image: w.icon)], r);
  return MiniQ(title: 'Which one is ${a.name}\'s?', prompt: _pic(a.portrait.isNotEmpty ? a.portrait : a.icon, h: 140), options: opts, answer: i, grid: true, explain: '${right.name} is ${a.name}\'s.');
}

MiniQ? qAgentGuess(AppScope s, math.Random r) {
  final ags = DiscoverData.instance.agents.where((a) => a.icon.isNotEmpty).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final opts = [for (final x in ags) MiniOpt(x.name, image: x.icon, round: true)];
  return MiniQ(title: 'Who is it?', prompt: const SizedBox.shrink(), pixel: a.icon, options: opts, answer: ags.indexOf(a), grid: true, explain: 'It was ${a.name}.');
}

MiniQ? qRecon(AppScope s, math.Random r) {
  final maps = DiscoverData.instance.maps.where((m) => m.splash.isNotEmpty && m.sites.isNotEmpty).toList();
  if (maps.length < 4) return null;
  final m = maps[r.nextInt(maps.length)];
  final ax = r.nextDouble() * 2 - 1, ay = r.nextDouble() * 2 - 1;
  final wrong = maps.where((x) => x.id != m.id).toList()..shuffle(r);
  final (opts, i) = _four(MiniOpt(m.name), [for (final w in wrong) MiniOpt(w.name)], r);
  return MiniQ(
    title: 'Which map is this?',
    prompt: ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 170,
        width: double.infinity,
        child: FittedBox(fit: BoxFit.cover, alignment: Alignment(ax, ay), clipBehavior: Clip.hardEdge, child: SizedBox(width: 1400, height: 800, child: webImage(m.splash, fit: BoxFit.cover))),
      ),
    ),
    options: opts,
    answer: i,
    explain: 'That was ${m.name}.',
  );
}

MiniQ? qHigherLower(AppScope s, math.Random r) {
  final l = _pricedSkins(s);
  if (l.length < 2) return null;
  for (var t = 0; t < 20; t++) {
    final a = l[r.nextInt(l.length)], b = l[r.nextInt(l.length)];
    final pa = priceOf(s.data, a)!, pb = priceOf(s.data, b)!;
    if (pa == pb) continue;
    return MiniQ(
      title: 'Which costs more?',
      prompt: const SizedBox.shrink(),
      options: [MiniOpt(a.name, item: a), MiniOpt(b.name, item: b)],
      answer: pa > pb ? 0 : 1,
      grid: true,
      explain: '${a.name}: ${fmt(pa)} VP · ${b.name}: ${fmt(pb)} VP',
    );
  }
  return null;
}

MiniQ? qTierGuess(AppScope s, math.Random r) {
  final l = _skins(s).where((x) => x.edition.isNotEmpty).toList();
  if (l.isEmpty) return null;
  final it = l[r.nextInt(l.length)];
  const eds = ['Select', 'Deluxe', 'Premium', 'Exclusive', 'Ultra'];
  final opts = [for (final e in eds) MiniOpt(e)];
  final i = eds.indexOf(it.edition);
  if (i < 0) return null;
  return MiniQ(title: 'Which edition is it?', prompt: Column(children: [SizedBox(height: 110, child: Art(it, height: 110)), Text(it.name, style: VText.b(14, weight: FontWeight.w800))]), options: opts, answer: i, explain: '${it.name} is a${it.edition.startsWith(RegExp('[AEIOU]')) ? 'n' : ''} ${it.edition} Edition skin.');
}

MiniQ? qBundleGuess(AppScope s, math.Random r) {
  final l = _skins(s).where((x) => collectionOf(x).length >= 3 && x.theme.isNotEmpty).toList();
  if (l.length < 4) return null;
  final it = l[r.nextInt(l.length)];
  final right = collectionOf(it);
  final names = {for (final x in l) collectionOf(x)}..remove(right);
  final wrong = names.toList()..shuffle(r);
  final (opts, i) = _four(MiniOpt(right), [for (final w in wrong) MiniOpt(w)], r);
  return MiniQ(title: 'Which collection is this?', prompt: Column(children: [SizedBox(height: 110, child: Art(it, height: 110)), Text(it.weapon, style: VText.b(14, color: VColors.muted))]), options: opts, answer: i, explain: 'It\'s the ${it.name}.');
}

MiniQ? qFireRate(AppScope s, math.Random r) {
  final w = DiscoverData.instance.weapons.where((x) => x.fireRate > 0).toList();
  if (w.length < 2) return null;
  for (var t = 0; t < 20; t++) {
    final a = w[r.nextInt(w.length)], b = w[r.nextInt(w.length)];
    if (a.fireRate == b.fireRate) continue;
    return MiniQ(
      title: 'Which fires faster?',
      prompt: const SizedBox.shrink(),
      options: [MiniOpt(a.name, image: a.icon), MiniOpt(b.name, image: b.icon)],
      answer: a.fireRate > b.fireRate ? 0 : 1,
      grid: true,
      explain: '${a.name}: ${a.fireRate.toStringAsFixed(2)}/s · ${b.name}: ${b.fireRate.toStringAsFixed(2)}/s',
    );
  }
  return null;
}

final kMiniGames = <MiniGameDef>[
  const MiniGameDef('ability', 'Ability Master', 'Name the ability from its icon', Icons.bolt, VColors.red, 'Agents', make: qAbilityMaster),
  const MiniGameDef('agentGuess', 'Agent Guess', 'A mosaic sharpens step by step: who is it?', Icons.blur_on, VColors.violet, 'Agents', make: qAgentGuess),
  const MiniGameDef('kitMaster', 'Kit Master', 'Whose ability? Beat the clock', Icons.timer_outlined, VColors.amber, 'Agents', mode: 'timed', make: qKitMaster),
  const MiniGameDef('kitCheck', 'Kit Check', 'Which ability is theirs? 2 lives', Icons.favorite_border, VColors.green, 'Agents', mode: 'lives', make: qKitCheck),
  MiniGameDef('callout', 'Callout Rush', 'Tap where the callout is', Icons.my_location, VColors.red, 'Maps', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const CalloutRush()))),
  const MiniGameDef('recon', 'Recon', 'A zoomed-in spot: which map?', Icons.zoom_in, VColors.violet, 'Maps', make: qRecon),
  MiniGameDef('bounty', 'Bounty Hunter', 'Slide to guess the price', Icons.payments_outlined, VColors.gold, 'Skins', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const HdArt(child: BountyHunter())))),
  MiniGameDef('ladder', 'Price Ladder', 'Tap from cheapest to priciest', Icons.stairs_outlined, VColors.amber, 'Skins', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const HdArt(child: PriceLadder())))),
  const MiniGameDef('higher', 'Higher or Lower', 'Which costs more? Keep the streak', Icons.unfold_more, VColors.green, 'Skins', mode: 'streak', make: qHigherLower),
  const MiniGameDef('bundle', 'Bundle Guess', 'Which collection is it from?', Icons.inventory_2_outlined, VColors.violet, 'Skins', make: qBundleGuess),
  const MiniGameDef('tier', 'Tier Guess', 'Which edition is it?', Icons.diamond_outlined, VColors.red, 'Skins', make: qTierGuess),
  const MiniGameDef('fireRate', 'Fire Rate', 'Which fires faster? Keep the streak', Icons.speed, VColors.amber, 'Weapons', mode: 'streak', make: qFireRate),
  MiniGameDef('buddy', 'Buddy Match', 'Find the gun buddy pairs', Icons.style_outlined, VColors.green, 'Weapons', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const BuddyMatch()))),
  // 22.0: new guessing games.
  MiniGameDef('wordle', 'Agent Wordle', 'Guess the agent from role, gender, origin and year clues', Icons.grid_view, VColors.green, 'Agents', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const AgentWordle()))),
  const MiniGameDef('emoji', 'Emoji Agent', 'Which agent do the emojis describe?', Icons.emoji_emotions_outlined, VColors.amber, 'Agents', make: qEmojiAgent),
  const MiniGameDef('silhouette', 'Silhouette', 'Name the agent from their shadow', Icons.person_outline, VColors.violet, 'Agents', make: qSilhouette),
  MiniGameDef('abilityTiles', 'Ability Tiles', 'Tiles lift off an ability: whose is it?', Icons.apps, VColors.red, 'Agents', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const AbilityTiles()))),
  const MiniGameDef('skinZoom', 'Skin Zoom', 'A close-up of a skin: which one?', Icons.center_focus_strong, VColors.gold, 'Skins', make: qSkinZoom),
  const MiniGameDef('buddyName', 'Buddy Name', 'Name the gun buddy from 6 choices', Icons.label_outline, VColors.green, 'Skins', make: qBuddyName),
  MiniGameDef('spike', 'Spike Timer', 'Defuse on the exact millisecond', Icons.flare, VColors.red, 'Weapons', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const SpikeTimer()))),
  // 23.0: in place of voice lines and rank clips.
  const MiniGameDef('agentBio', 'Agent Bio', 'Read the bio: which agent is it?', Icons.chat_bubble_outline, VColors.violet, 'Agents', make: qAgentBio),
  const MiniGameDef('abilityQuote', 'Ability Quote', 'Read the description: which ability?', Icons.notes, VColors.amber, 'Agents', make: qAbilityQuote),
  const MiniGameDef('rankBadge', 'Rank Badge', 'Name the rank from its badge', Icons.military_tech, VColors.gold, 'Ranks', make: qRankBadge),
  const MiniGameDef('higherRank', 'Higher Rank', 'Which badge is higher? Keep the streak', Icons.trending_up, VColors.green, 'Ranks', mode: 'streak', make: qHigherRank),
  MiniGameDef('range', 'Shooting Range', '30 seconds: hit every target', Icons.gps_fixed, VColors.amber, 'Weapons', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const ShootingRange()))),
];

MiniGameDef miniDef(String id) => kMiniGames.firstWhere((g) => g.id == id);

/// Every question kind, for the Daily five (custom games left out).
final kQuestionMakers = <MiniQ? Function(AppScope, math.Random)>[qAbilityMaster, qKitCheck, qRecon, qTierGuess, qBundleGuess, qHigherLower, qFireRate, qKitMaster, qSilhouette, qEmojiAgent, qSkinZoom, qBuddyName, qAgentBio, qAbilityQuote, qRankBadge];

void ensureMiniData(AppScope s) {
  DiscoverData.instance.ensureAgents();
  DiscoverData.instance.ensureMaps();
  DiscoverData.instance.ensureWeapons();
  s.catalog.ensure('skins');
  s.catalog.ensure('buddies');
  s.content.ensureRanks();
}

// ---------------------------------------------------------------- hub

class MinigamesScreen extends StatelessWidget {
  const MinigamesScreen({super.key, this.embedded = false});
  final bool embedded;

  static void _push(BuildContext context, Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      // 16.0: off by default; nothing below runs until it's turned on.
      if (!minigamesOn()) return MinigamesOff(embedded: embedded);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) autoClaimMatches(context, s);
      });
      ensureMiniData(s);
      ensureCardData(s);
      final st = MiniStats(s.data);
      final book = CardBook(s.data);
      final w = MediaQuery.sizeOf(context).width;
      final wide = w >= 760;
      final daily = st.part('daily');
      final doneToday = daily['day'] == MiniStats.today();
      final ci = book.checkIn;
      final plays = kMiniGames.fold<num>(0, (n, g) => n + ((st.game(g.id)['plays'] as num?) ?? 0));

      Widget section(String name, String sub, Color c) {
        final games = kMiniGames.where((g) => g.section == name).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // 30.0: a premium header for each section, with its plays and games.
          Padding(
            padding: const EdgeInsets.only(top: 22, bottom: 10),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: ShapeDecoration(color: c.withValues(alpha: 0.18), shape: cutShape(cut: 8, side: BorderSide(color: c))),
                child: Icon(switch (name) { 'Agents' => Icons.person, 'Maps' => Icons.map, 'Skins' => Icons.auto_awesome, 'Weapons' => Icons.gps_fixed, _ => Icons.military_tech }, color: c, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name.toUpperCase(), style: VText.d(22, weight: FontWeight.w900)),
                Text(sub, style: VText.b(12, color: VColors.muted)),
              ])),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: ShapeDecoration(color: VColors.black.withValues(alpha: 0.3), shape: StadiumBorder(side: BorderSide(color: c.withValues(alpha: 0.6)))),
                child: Text('${games.length} GAMES · ${games.fold<num>(0, (n, g) => n + ((st.game(g.id)['plays'] as num?) ?? 0))} PLAYS', style: VText.m(8, color: c)),
              ),
            ]),
          ),
          SizedBox(
            height: 196,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: games.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (c, i) => SizedBox(width: wide ? 240 : 196, child: _GameTile(def: games[i], stats: st.game(games[i].id), index: i)),
            ),
          ),
        ]);
      }

      // 29.0: the level showcase.
      final hero = MiniHero(st: st, book: book, plays: plays.toInt(), onCoins: () => showCoinLog(context, st));
      // 30.0: the WishCoin balance in its own section.
      final wallet = WalletCard(
        st: st,
        onHistory: () => showCoinLog(context, st),
        onShop: () => _push(context, const CardShopScreen()),
        onEarn: () => _push(context, const CardShopScreen(tab: 'earn')),
      );

      final checkIn = ci.claimed
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Material(
                color: VColors.gold.withValues(alpha: 0.14),
                shape: cutShape(cut: 10, side: const BorderSide(color: VColors.gold)),
                child: InkWell(
                  onTap: () => toast(context, 'Day ${ci.day}: +${wishCoins(book.claimCheckIn())}'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      const WishCoin(size: 34),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('DAILY CHECK-IN · DAY ${ci.day}', style: VText.d(17, weight: FontWeight.w900)),
                        Text('Tap to collect ${wishCoins(ci.reward)}. It grows every day in a row.', style: VText.b(12, color: VColors.muted)),
                      ])),
                      const Badge2('CLAIM', VColors.gold),
                    ]),
                  ),
                ),
              ),
            );

      Widget bigCard(IconData i, String eyebrow, String title, String sub, Color c, VoidCallback onTap, {Widget? trailing, double? progress}) => Material(
            color: VColors.panel,
            shape: cutShape(cut: 12, side: BorderSide(color: c.withValues(alpha: 0.7), width: 1.4)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Container(
                decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.28), VColors.panel])),
                padding: const EdgeInsets.all(14),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Icon(i, color: c, size: 26), const Spacer(), if (trailing != null) trailing]),
                  const SizedBox(height: 10),
                  Text(eyebrow, style: VText.m(8, color: c)),
                  Text(title, style: VText.d(20, weight: FontWeight.w900)),
                  Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)),
                  if (progress != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: progress, minHeight: 5, backgroundColor: VColors.line, color: c)),
                  ],
                ]),
              ),
            ),
          );

      final shop = bigCard(Icons.storefront, 'NEW CARDS DAILY', 'WISHCOIN SHOP', '4 skins + 4 accessories today, a Night Market every week, packs', uniqueColor('hub:shop'), () => _push(context, const CardShopScreen()),
          trailing: ShopClock(seconds: CardBook.secondsToNextDay, color: uniqueColor('hub:shop')));
      // 16.0: just the cards you have; the totals are inside the collection.
      final coll = bigCard(Icons.collections_bookmark, '${fmt(book.unique)} CARD${book.unique == 1 ? '' : 'S'} COLLECTED', 'MY COLLECTION', book.duplicates > 0 ? '${book.duplicates} duplicates to sell' : 'Track every card you collect', uniqueColor('hub:coll'),
          () => _push(context, const CardShopScreen(tab: 'collection')));
      // 27.5: every card game as a pack, and your collector profile.
      final games = bigCard(Icons.style, '${book.kinds.length} CARD GAMES', 'GAME CARDS', 'Every card game with its progress, filters and values', uniqueColor('hub:games'),
          () => _push(context, const CardGamesPage()));
      final collectors = bigCard(Icons.people_alt_outlined, 'FRIENDS AND PLAYERS', 'COLLECTORS', 'See anyone\'s WishCoins and cards', uniqueColor('hub:collectors'), () => _push(context, const CollectorsScreen()));
      final boards = bigCard(Icons.leaderboard_outlined, 'EVERY GAME', 'LEADERBOARDS', 'WishCoins, level and every game', uniqueColor('hub:boards'), () => showLeaderboards(context));
      // 19.0.2: Spin: 6 collections of 50 cards every week.
      final packages = bigCard(Icons.redeem, 'NEW EVERY MONDAY', 'SPIN', '6 collections of 50 cards: spin 1, or 5 for the price of 3', uniqueColor('hub:packages'),
          () => _push(context, const CardShopScreen(tab: 'packages')));
      // 20.0: Gambling, for WishCoins.
      final gamble = bigCard(Icons.casino, '15 GAMES', 'GAMBLING', 'Coin flip, roulette, blackjack, crash, mines and more', uniqueColor('hub:gamble'), () => _push(context, const GamblingHub()));
      // 21.0: Wheel and Reel.
      final wheelReel = bigCard(Icons.album, 'DAILY FREE SPIN', 'WHEEL & REEL', 'Free spin every day: WishCoins, free spins, Luck and Pirate tokens', uniqueColor('hub:wheelReel'), () => _push(context, const WheelReelScreen()));
      // 23.0: Multiplayer rooms.
      final multi = bigCard(Icons.people_alt, 'PLAY WITH FRIENDS', 'MULTIPLAYER', 'Any minigame or a gambling tournament: the winner takes the pot', uniqueColor('hub:multi'), () => _push(context, const MultiplayerScreen()));
      // 19.0: monthly Packs and Singles.
      final rip = bigCard(Icons.inventory_2, 'NEW EVERY MONTH', 'PACKS', '10 packs of 100 cards: tear one open for 10 cards', uniqueColor('hub:rip'), () => _push(context, const CardShopScreen(tab: 'rip')));
      final singles = bigCard(Icons.style, 'NEW EVERY MONTH', 'SINGLES', '10 singles: spin for 1 card, the top ones are very rare', uniqueColor('hub:singles'), () => _push(context, const CardShopScreen(tab: 'singles')));
      final market = bigCard(Icons.groups_outlined, 'BUY, SELL, TRADE', 'PLAYER MARKET', 'Players sell any card at their own price', uniqueColor('hub:market'), () => _push(context, const CardShopScreen(tab: 'market')));
      final vp = vaultPeriod();
      final vault = bigCard(Icons.diamond_outlined, vp.open ? 'OPEN NOW' : 'CLOSED · OPENS ${vp.opens.day}/${vp.opens.month}', 'VAULT & BUNDLES', '10 rare cards and bundles every 2 months', uniqueColor('hub:vault'), () => _push(context, const CardShopScreen(tab: 'vault')));
      final earn = bigCard(Icons.savings_outlined, 'MATCHES, CHECK-INS, LEVELS', 'EARN WISHCOINS', 'Every way to earn, in one place', uniqueColor('hub:earn'), () => _push(context, const CardShopScreen(tab: 'earn')));

      // 29.0: the premium Daily Five tile.
      final dailyFive = DailyFiveTile(
        score: (daily['score'] as num?)?.toInt() ?? 0,
        done: doneToday,
        color: uniqueColor('hub:daily'),
        onTap: () => _push(context, const DailyFive()),
      );

      // Cards in rows that size to their content (no empty space).
      Widget rows(List<Widget> l, int cols) => Column(children: [
            for (var i = 0; i < l.length; i += cols) ...[
              if (i > 0) const SizedBox(height: 10),
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var j = i; j < i + cols; j++) ...[
                    if (j > i) const SizedBox(width: 10),
                    Expanded(child: j < l.length ? l[j] : const SizedBox()),
                  ],
                ]),
              ),
            ],
          ]);


      final body = ListView(padding: pagePad(context, top: 8), children: [
        // 35.0: your collector profile and what you received, always at the top.
        const HubTop(),
        const SizedBox(height: 10),
        hero,
        const SizedBox(height: 12),
        wallet,
        checkIn,
        const SizedBox(height: 12),
        // 17.0: big desktop windows put more cards on a row.
        if (pageMax(context) >= 1500) ...[
          rows([shop, rip, singles, coll], 4),
          const SizedBox(height: 10),
          rows([earn, collectors, boards, packages], 4),
          const SizedBox(height: 10),
          rows([market, vault, gamble, wheelReel], 4),
          const SizedBox(height: 10),
          rows([multi, games], 2),
          const SizedBox(height: 10),
          dailyFive,
        ] else if (wide) ...[
          rows([shop, rip, singles], 3),
          const SizedBox(height: 10),
          rows([coll, earn, collectors], 3),
          const SizedBox(height: 10),
          rows([boards, packages, gamble, wheelReel], 4),
          const SizedBox(height: 10),
          rows([market, vault, multi, games], 4),
          const SizedBox(height: 10),
          dailyFive,
        ] else ...[
          rows([multi, shop, rip, singles, gamble, wheelReel, coll, games, earn, collectors, boards, packages, market, vault], 2),
          const SizedBox(height: 10),
          dailyFive,
        ],
        const SizedBox(height: 10),
        // 18.0: gift codes.
        RedeemBanner(onTap: () => redeemCode(context)),
        WeekHeader(week: weekKey()),
        WeeklyCards(stats: st),
        section('Agents', 'Abilities, kits and faces', uniqueColor('section:Agents')),
        section('Maps', 'Callouts and spots', uniqueColor('section:Maps')),
        section('Skins', 'Prices, editions and collections', uniqueColor('section:Skins')),
        section('Weapons', 'Stats and gun buddies', uniqueColor('section:Weapons')),
        section('Ranks', 'Badges and the ladder', uniqueColor('section:Ranks')),
        Padding(padding: const EdgeInsets.only(top: 22, bottom: 10), child: Text('MORE TO PLAY', style: VText.d(22, weight: FontWeight.w900))),
        rows([
          _ExtraTile(Icons.quiz_outlined, 'Quiz Show', 'Type the answer from clues', VColors.violet, () => _push(context, const QuizShow())),
          _ExtraTile(Icons.today, 'Daily five', 'Five questions a day', VColors.red, () => _push(context, const DailyFive())),
        ], 2),
        const SizedBox(height: 12),
        const Muted('WishCoins and cards are just for fun: they have no real value and unlock nothing in VALORANT.', size: 10),
        const SizedBox(height: 18),
        Panel(
          child: Row(children: [
            const Icon(Icons.power_settings_new, color: VColors.muted),
            const SizedBox(width: 10),
            const Expanded(child: Muted('Turn Minigames off to hide them and stop everything they do in the background. Your WishCoins, XP and cards are kept for when you turn them back on.', size: 12)),
            const SizedBox(width: 10),
            OutlinedButton(onPressed: () => setMinigames(false), child: const Text('TURN OFF MINIGAMES')),
          ]),
        ),
      ]);
      if (embedded) return body;
      return Scaffold(appBar: AppBar(title: const Text('MINIGAMES')), body: body);
    });
  }

}

/// 17.0: a game's page on desktop: centered and sized to the window's height,
/// so a whole round fits on screen without scrolling.
EdgeInsets gamePad(BuildContext context, {double top = 8, double bottom = 40}) {
  final size = MediaQuery.sizeOf(context);
  final maxW = (size.height * 1.05).clamp(560.0, 1100.0);
  final side = size.width > maxW + 32 ? (size.width - maxW) / 2 : 16.0;
  return EdgeInsets.fromLTRB(side, top, side, bottom);
}

/// 16.0: what Minigames show while they're off: one option to turn them on.
class MinigamesOff extends StatelessWidget {
  const MinigamesOff({super.key, this.embedded = false});
  final bool embedded;
  @override
  Widget build(BuildContext context) {
    final body = Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Panel(
            accent: VColors.red,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Icon(Icons.sports_esports_outlined, color: VColors.red, size: 44),
              const SizedBox(height: 10),
              Text('MINIGAMES ARE OFF', textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              const Muted('Games, WishCoins, cards, the WishCoin shop, the player market and collectors. While off, none of it runs, so VALOWISH uses less. You can also turn this on in Settings › Minigames.', size: 12),
              const SizedBox(height: 14),
              FilledButton.icon(onPressed: () => setMinigames(true), icon: const Icon(Icons.power_settings_new), label: const Text('TURN ON MINIGAMES')),
            ]),
          ),
        ),
      ),
    );
    if (embedded) return body;
    return Scaffold(appBar: AppBar(title: const Text('MINIGAMES')), body: body);
  }
}

/// 35.0: a game's picture for the Multiplayer showcase, skins and ranks included.
String miniArt(AppScope s, MiniGameDef def, int i) {
  ensureMiniData(s);
  if (def.section == 'Skins') {
    final l = _skins(s).where((x) => x.edition == 'Ultra' || x.edition == 'Exclusive').toList();
    if (l.isEmpty) return '';
    final it = l[(def.id.hashCode.abs() + i * 11) % l.length];
    return it.icon;
  }
  return _tileArt(def, i);
}

/// The art behind a game tile, picked from the game's own subject.
String _tileArt(MiniGameDef def, int i) {
  final dd = DiscoverData.instance;
  switch (def.section) {
    case 'Agents':
      final a = dd.agents.where((x) => x.portrait.isNotEmpty).toList();
      return a.isEmpty ? '' : a[(def.id.hashCode.abs() + i * 7) % a.length].portrait;
    case 'Maps':
      final m = dd.maps.where((x) => x.splash.isNotEmpty && x.sites.isNotEmpty).toList();
      return m.isEmpty ? '' : m[(def.id.hashCode.abs() + i) % m.length].splash;
    case 'Weapons':
      final w = dd.weapons.where((x) => x.icon.isNotEmpty && x.category != 'Melee').toList();
      return w.isEmpty ? '' : w[(def.id.hashCode.abs() + i * 3) % w.length].icon;
  }
  return '';
}

class _GameTile extends StatelessWidget {
  const _GameTile({required this.def, required this.stats, this.index = 0});
  final MiniGameDef def;
  final Map<String, dynamic> stats;
  final int index;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final plays = (stats['plays'] as num?)?.toInt() ?? 0, best = (stats['best'] as num?)?.toInt() ?? 0;
    final total = (stats['total'] as num?)?.toInt() ?? 0, right = (stats['right'] as num?)?.toInt() ?? 0;
    final left = MiniStats(s.data).paidLeft(def.id);
    var art = _tileArt(def, index);
    Item? skin;
    if (def.section == 'Skins') {
      final l = _skins(s).where((x) => x.edition == 'Ultra' || x.edition == 'Exclusive').toList();
      if (l.isNotEmpty) skin = l[(def.id.hashCode.abs() + index * 11) % l.length];
    }
    final mode = switch (def.mode) { 'streak' => 'STREAK', 'lives' => '2 LIVES', 'timed' => '60 SECONDS', _ => def.open != null ? 'CHALLENGE' : '10 QUESTIONS' };
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 12, side: BorderSide(color: def.tint.withValues(alpha: 0.6), width: 1.4)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          sfxPlay('card_whoosh', volume: 0.35);
          def.open != null ? def.open!(context) : Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuestionGame(def: def)));
        },
        child: Stack(fit: StackFit.expand, children: [
          if (skin != null)
            Positioned(right: -20, top: 14, width: 200, height: 80, child: Opacity(opacity: 0.55, child: Art(skin, height: 80)))
          else if (art.isNotEmpty)
            Positioned.fill(
              child: Opacity(
                opacity: def.section == 'Maps' ? 0.45 : 0.6,
                child: webImage(art, fit: def.section == 'Weapons' ? BoxFit.contain : BoxFit.cover, alignment: def.section == 'Agents' ? const Alignment(0.6, -0.6) : Alignment.center),
              ),
            ),
          DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, VColors.panel.withValues(alpha: 0.75), VColors.panel], stops: const [0.15, 0.55, 1]))),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: ShapeDecoration(color: def.tint.withValues(alpha: 0.85), shape: cutShape(cut: 5)),
                  child: Icon(def.icon, size: 18, color: VColors.white),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  color: VColors.bg.withValues(alpha: 0.7),
                  child: Text(mode, style: VText.m(8, color: def.tint)),
                ),
              ]),
              const Spacer(),
              Text(def.title.toUpperCase(), style: VText.d(19, weight: FontWeight.w900)),
              Text(def.sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
              const SizedBox(height: 6),
              Row(children: [
                if (plays == 0)
                  const Badge2('NEW', VColors.green, small: true)
                else ...[
                  Text('BEST $best', style: VText.b(11, weight: FontWeight.w900, color: def.tint)),
                  if (total > 0) Text('  ·  ${(right * 100 / total).round()}%', style: VText.b(11, color: VColors.muted)),
                ],
                const Spacer(),
                if (left < 99) Row(mainAxisSize: MainAxisSize.min, children: [WishCoin(size: 14, dim: left == 0), const SizedBox(width: 3), Text(left == 0 ? 'XP ONLY' : '$left LEFT', style: VText.m(8, color: left == 0 ? VColors.amber : VColors.gold))]),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _ExtraTile extends StatelessWidget {
  const _ExtraTile(this.icon, this.title, this.sub, this.color, this.onTap);
  final IconData icon;
  final String title, sub;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: VColors.panel,
        shape: cutShape(cut: 12, side: BorderSide(color: color.withValues(alpha: 0.6), width: 1.4)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color.withValues(alpha: 0.25), VColors.panel])),
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: color, size: 28),
              const Spacer(),
              Text(title.toUpperCase(), style: VText.d(18, weight: FontWeight.w900)),
              Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
            ]),
          ),
        ),
      );
}

// ---------------------------------------------------------------- shared run pieces

/// Asks before leaving a run that isn't finished.
Future<bool> confirmLeaveRun(BuildContext context) =>
    confirm(context, title: 'LEAVE THIS RUN?', message: 'You\'ll lose this run and its score.', ok: 'LEAVE', danger: true);

/// The top of Minigames: your collector profile, and the bell.
class HubTop extends StatelessWidget {
  const HubTop({super.key});
  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final u = s.cloud.username;
        final on = s.cloud.user != null && u.isNotEmpty;
        final bg = parseBg(on ? myBackground(s) : '');
        final it = bg.id.isEmpty ? null : cardItem(s.catalog, bg.id);
        final art = it != null && it.known ? bgArt(it) : '';
        return Row(children: [
          Expanded(
            child: Material(
              color: const Color(0xFF14181F),
              shape: cutShape(cut: 11, side: BorderSide(color: VColors.gold.withValues(alpha: 0.75), width: 1.3)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => on ? openPerson(context, u, tab: 'cards') : Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen())),
                child: SizedBox(
                  height: 60,
                  child: Stack(fit: StackFit.expand, children: [
                    if (art.isNotEmpty) BgImage(item: it!, url: art, bg: bg),
                    const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xE60C1016), Color(0x800C1016)]))),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                      child: Row(children: [
                        collectorPic(s, on ? myPicture(s) : '', size: 46, border: VColors.gold),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(on ? valowishName(s) : 'Your profile', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(19, weight: FontWeight.w900, color: Colors.white)),
                            Text(on ? 'My profile and cards' : 'Log in to have one', style: VText.b(12, color: Colors.white70)),
                          ]),
                        ),
                        const Icon(Icons.chevron_right, color: VColors.gold),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          const NoticeBell(size: 60),
        ]);
      });
}

/// The end of a run: score, best, what it earned, play again.
Future<void> showRunResult(BuildContext context, {required String game, required String title, required int score, int right = 0, int total = 0, String unit = 'points', VoidCallback? again}) async {
  // 23.0: in a multiplayer match the score goes to the room instead.
  if (Mp.instance.playingMini(game)) {
    Mp.instance.submit(score, final_: true);
    if (context.mounted) Navigator.of(context).popUntil((r) => r.settings.name == 'mp-lobby' || r.isFirst);
    return;
  }
  final s = AppScope.of(context);
  final st = MiniStats(s.data);
  final r = st.record(game, score: score, right: right, total: total, title: title);
  submitScore(game, score);
  final best = (st.game(game)['best'] as num?)?.toInt() ?? score;
  if (!context.mounted) return;
  // 30.0: a premium result card with its sound.
  final ratio = total > 0 ? right / total : (r.best ? 1.0 : 0.5);
  PackSfx.instance.play(r.best ? 'win-huge' : ratio >= 0.8 ? 'win-big' : ratio >= 0.4 ? 'win-small' : 'win-fail', 0.55);
  final c = r.best ? VColors.gold : ratio >= 0.6 ? VColors.green : VColors.red;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dc) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.85, end: 1),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutBack,
        builder: (context, v, child) => Transform.scale(scale: v, child: child),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Container(
            decoration: ShapeDecoration(
              shape: cutShape(cut: 18, side: BorderSide(color: c, width: 1.5)),
              gradient: RadialGradient(center: const Alignment(0, -0.7), radius: 1.3, colors: [Color.alphaBlend(c.withValues(alpha: 0.24), VColors.panel), VColors.panel]),
            ),
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(title.toUpperCase(), style: VText.m(10, color: c)),
              const SizedBox(height: 4),
              Text(r.best ? 'NEW BEST!' : 'RUN OVER', style: VText.d(30, weight: FontWeight.w900, color: r.best ? VColors.gold : VColors.white)),
              const SizedBox(height: 10),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: score.toDouble()),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => Text('${v.round()}', style: VText.d(64, weight: FontWeight.w900, color: c)),
              ),
              Text(unit.toUpperCase(), style: VText.m(10)),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (total > 0) _resultStat('${(right * 100 / total).round()}%', '$right OF $total RIGHT'),
                _resultStat('$best', 'YOUR BEST'),
              ]),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: ShapeDecoration(color: VColors.black.withValues(alpha: 0.3), shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line))),
                child: r.cooldown
                    ? Text('+${fmt(r.xp)} XP · today\'s WishCoins for this game are already collected. Come back tomorrow.', textAlign: TextAlign.center, style: VText.b(12, color: VColors.amber))
                    : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const Icon(Icons.trending_up, size: 18, color: VColors.green),
                        Text(' +${fmt(r.xp)} XP', style: VText.b(15, color: VColors.green, weight: FontWeight.w900)),
                        const SizedBox(width: 16),
                        const WishCoin(size: 20),
                        Text(' +${fmt(r.coins)}', style: VText.b(15, color: VColors.gold, weight: FontWeight.w900)),
                      ]),
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: () {
                      Navigator.pop(dc);
                      Navigator.pop(context);
                    },
                    child: const Text('DONE'),
                  ),
                ),
                if (again != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: c, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
                      onPressed: () {
                        Navigator.pop(dc);
                        again();
                      },
                      icon: const Icon(Icons.replay),
                      label: Text('PLAY AGAIN', style: VText.d(15, weight: FontWeight.w900, color: VColors.black)),
                    ),
                  ),
                ],
              ]),
            ]),
          ),
        ),
      ),
    ),
  );
}

Widget _resultStat(String v, String k) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(children: [Text(v, style: VText.d(22, weight: FontWeight.w900)), Text(k, style: VText.m(8))]),
    );

// ---------------------------------------------------------------- question game

class QuestionGame extends StatefulWidget {
  const QuestionGame({super.key, required this.def});
  final MiniGameDef def;
  @override
  State<QuestionGame> createState() => _QuestionGameState();
}

class _QuestionGameState extends State<QuestionGame> {
  final r = mpRng();
  MiniQ? q;
  int round = 0, right = 0, lives = 2, picked = -1, timeLeft = 60, combo = 0;
  bool over = false;
  Timer? clock;
  DateTime shownAt = DateTime.now();
  static const rounds = 10;

  MiniGameDef get def => widget.def;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    clock?.cancel();
    super.dispose();
  }

  void _start() {
    clock?.cancel();
    setState(() {
      round = 0;
      right = 0;
      combo = 0;
      lives = 2;
      over = false;
      timeLeft = 60;
    });
    if (def.mode == 'timed') {
      clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => timeLeft--);
        if (timeLeft <= 5 && timeLeft > 0) sfxPlay('spin_tick', volume: 0.4);
        if (timeLeft <= 0) _finish();
      });
    }
    _next();
  }

  void _next() {
    final s = AppScope.of(context);
    MiniQ? n;
    for (var t = 0; t < 10 && n == null; t++) {
      n = def.make!(s, r);
    }
    setState(() {
      q = n;
      picked = -1;
      shownAt = DateTime.now();
    });
  }

  void _pick(int i) {
    if (picked >= 0 || q == null || over) return;
    final ok = i == q!.answer;
    // 30.0: chimes that climb with your combo, a thud when wrong.
    if (ok) {
      PackSfx.instance.play('chime${(combo + 1).clamp(1, 6)}', 0.5);
      HapticFeedback.lightImpact();
    } else {
      sfxPlay('lose', volume: 0.45);
      HapticFeedback.mediumImpact();
    }
    setState(() {
      picked = i;
      combo = ok ? combo + 1 : 0;
      if (ok) right++;
      round++;
      if (!ok && def.mode == 'lives') lives--;
    });
    // 35.0: your party sees the score as it goes.
    if (Mp.instance.playingMini(def.id)) Mp.instance.submit(right);
    final end = switch (def.mode) {
      'streak' => !ok,
      'lives' => lives <= 0,
      'timed' => false,
      _ => round >= rounds,
    };
    Future.delayed(Duration(milliseconds: ok ? 650 : 1500), () {
      if (!mounted) return;
      end ? _finish() : _next();
    });
  }

  void _finish() {
    if (over) return;
    clock?.cancel();
    setState(() => over = true);
    final score = switch (def.mode) { 'streak' => right, _ => right };
    showRunResult(context, game: def.id, title: def.title, score: score, right: right, total: round, unit: def.mode == 'streak' ? 'in a row' : 'right', again: _start);
  }

  @override
  Widget build(BuildContext context) {
    final cur = q;
    final w = MediaQuery.sizeOf(context).width;
    return PopScope(
      canPop: over || round == 0,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (await confirmLeaveRun(context) && context.mounted) {
          clock?.cancel();
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: HdArt(
        child: Scaffold(
          appBar: AppBar(title: Text(def.title.toUpperCase())),
          body: cur == null
              ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 10), Muted('Loading the game data…')]))
              : ListView(padding: gamePad(context), children: [
                  // 30.0: the premium header for every question game.
                  GameTopBar(
                    section: def.section,
                    color: def.tint,
                    progress: def.mode == 'rounds' ? round / rounds : def.mode == 'timed' ? timeLeft / 60 : null,
                    chips: [
                      switch (def.mode) {
                        'streak' => hudChip(Icons.local_fire_department, 'STREAK $right', VColors.red, pulse: picked >= 0 && picked == cur.answer),
                        'lives' => hudChip(Icons.favorite, '${'♥' * lives}${'♡' * (2 - lives)}', VColors.red),
                        'timed' => hudChip(Icons.timer_outlined, '0:${timeLeft.toString().padLeft(2, '0')}', timeLeft <= 10 ? VColors.red : VColors.amber, pulse: timeLeft <= 5),
                        _ => hudChip(Icons.help_outline, 'Q ${math.min(round + 1, rounds)} / $rounds', def.tint),
                      },
                      hudChip(Icons.check_circle_outline, '$right RIGHT', VColors.green),
                      if (combo >= 2) hudChip(Icons.bolt, '×$combo COMBO', VColors.gold, pulse: true),
                    ],
                  ),
                  const SizedBox(height: 14),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    transitionBuilder: (child, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(a), child: child)),
                    child: Column(key: ValueKey(shownAt), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Container(
                        decoration: ShapeDecoration(
                          shape: cutShape(cut: 14, side: BorderSide(color: def.tint.withValues(alpha: 0.55), width: 1.3)),
                          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(def.tint.withValues(alpha: 0.16), VColors.panel), VColors.panel]),
                        ),
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                        child: Column(children: [
                          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(def.icon, size: 18, color: def.tint),
                            const SizedBox(width: 6),
                            Flexible(child: Text(cur.title, textAlign: TextAlign.center, style: VText.d(22, weight: FontWeight.w900))),
                          ]),
                          const SizedBox(height: 10),
                          if (cur.pixel.isNotEmpty) _Pixelated(key: ValueKey(shownAt), url: cur.pixel, revealed: picked >= 0) else Center(child: cur.prompt),
                        ]),
                      ),
                      const SizedBox(height: 14),
                      Shake(
                        on: picked >= 0 && picked != cur.answer,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (cur.grid && cur.options.length == 2 && cur.options.first.item != null)
                            Row(children: [for (var i = 0; i < 2; i++) Expanded(child: Padding(padding: EdgeInsets.only(left: i == 1 ? 6 : 0, right: i == 0 ? 6 : 0), child: _optCard(cur, i)))])
                          else if (cur.grid)
                            GridView.count(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              crossAxisCount: cur.options.length > 6 ? (w >= 700 ? 8 : 5) : 2,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                              childAspectRatio: cur.options.length > 6 ? 0.8 : (cur.options.first.image.isEmpty ? 3 : 1.4),
                              children: [for (var i = 0; i < cur.options.length; i++) _optCard(cur, i)],
                            )
                          else
                            for (var i = 0; i < cur.options.length; i++) Padding(padding: const EdgeInsets.only(bottom: 8), child: _optCard(cur, i)),
                        ]),
                      ),
                    ]),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: picked < 0
                        ? const SizedBox.shrink()
                        : Padding(
                            key: ValueKey('fb$shownAt'),
                            padding: const EdgeInsets.only(top: 10),
                            child: Column(children: [
                              Text(picked == cur.answer ? (combo >= 3 ? 'ON FIRE!' : 'RIGHT!') : 'NOT QUITE', style: VText.d(20, weight: FontWeight.w900, color: picked == cur.answer ? VColors.green : VColors.red)),
                              if (cur.explain.isNotEmpty) Text(cur.explain, textAlign: TextAlign.center, style: VText.b(13, color: picked == cur.answer ? VColors.green : VColors.amber)),
                            ]),
                          ),
                  ),
                ]),
        ),
      ),
    );
  }

  Widget _optCard(MiniQ cur, int i) {
    final o = cur.options[i];
    final answered = picked >= 0;
    final isRight = i == cur.answer, isPicked = i == picked;
    final c = !answered ? def.tint.withValues(alpha: 0.35) : isRight ? VColors.green : isPicked ? VColors.red : VColors.line;
    final small = cur.options.length > 6;
    final mark = answered && (isRight || isPicked) ? isRight : null;
    return AnimatedScale(
      duration: const Duration(milliseconds: 180),
      scale: answered && isRight ? 1.03 : 1,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: answered && !isRight && !isPicked ? 0.45 : 1,
        child: Material(
          color: answered && isRight ? VColors.green.withValues(alpha: 0.15) : answered && isPicked ? VColors.red.withValues(alpha: 0.15) : VColors.panel,
          shape: cutShape(cut: 10, side: BorderSide(color: c, width: answered && (isRight || isPicked) ? 2 : 1.2)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _pick(i),
            child: Padding(
              padding: EdgeInsets.all(small ? 4 : 10),
              child: o.item != null
                  ? Column(children: [
                      SizedBox(height: 120, child: Art(o.item!, height: 120)),
                      const SizedBox(height: 6),
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        answerBadge(i, right: mark, color: def.tint),
                        const SizedBox(width: 8),
                        Flexible(child: Text(o.label, textAlign: TextAlign.center, maxLines: 2, style: VText.b(13, weight: FontWeight.w800))),
                      ]),
                    ])
                  : o.image.isNotEmpty
                      ? Stack(children: [
                          Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Expanded(child: o.round ? ClipOval(child: AspectRatio(aspectRatio: 1, child: webImage(o.image, fit: BoxFit.cover, filterQuality: FilterQuality.high))) : webImage(o.image, fit: BoxFit.contain, filterQuality: FilterQuality.high)),
                            const SizedBox(height: 4),
                            Text(o.label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(small ? 10 : 13, weight: FontWeight.w700)),
                          ]),
                          if (mark != null) Positioned(top: 0, right: 0, child: answerBadge(i, right: mark)),
                        ])
                      : Row(children: [
                          answerBadge(i, right: mark, color: def.tint),
                          const SizedBox(width: 12),
                          Expanded(child: Text(o.label, style: VText.b(15, weight: FontWeight.w700))),
                        ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Agent Guess: the picture as a coarse mosaic of big blocks that gets finer
/// in steps (6 → 8 → 10 → 13 → 17 → 22 blocks across), every 2.5 seconds. The
/// mosaic is painted block by block from the picture's pixels, so it is never
/// readable early. If the pixels can't be read, a heavy blur is used instead.
class _Pixelated extends StatefulWidget {
  const _Pixelated({super.key, required this.url, required this.revealed});
  final String url;
  final bool revealed;
  @override
  State<_Pixelated> createState() => _PixelatedState();
}

class _PixelatedState extends State<_Pixelated> with SingleTickerProviderStateMixin {
  static const steps = [6, 8, 10, 13, 17, 22];
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 15000))..forward();
  ui.Image? img;
  ByteData? px;
  bool noPixels = false;
  final Map<int, List<Color?>> _cells = {};
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _stream = NetworkImage(widget.url).resolve(ImageConfiguration.empty);
    _listener = ImageStreamListener((info, _) async {
      final i = info.image;
      try {
        final d = await i.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (!mounted) return;
        setState(() {
          img = i;
          px = d;
          noPixels = d == null;
        });
      } catch (_) {
        if (mounted) setState(() => noPixels = true);
      }
    }, onError: (_, __) {
      if (mounted) setState(() => noPixels = true);
    });
    _stream!.addListener(_listener!);
  }

  @override
  void dispose() {
    if (_listener != null) _stream?.removeListener(_listener!);
    c.dispose();
    super.dispose();
  }

  /// The average colour of each block for an n×n mosaic (null = transparent).
  List<Color?> _mosaic(int n) => _cells.putIfAbsent(n, () {
        final i = img!, d = px!;
        final w = i.width, h = i.height;
        final out = <Color?>[];
        for (var y = 0; y < n; y++) {
          for (var x = 0; x < n; x++) {
            var r = 0, g = 0, b = 0, a = 0;
            for (var sy = 0; sy < 4; sy++) {
              for (var sx = 0; sx < 4; sx++) {
                final ix = ((x + (sx + 0.5) / 4) / n * w).floor().clamp(0, w - 1);
                final iy = ((y + (sy + 0.5) / 4) / n * h).floor().clamp(0, h - 1);
                final o = (iy * w + ix) * 4;
                final pa = d.getUint8(o + 3);
                a += pa;
                r += d.getUint8(o) * pa;
                g += d.getUint8(o + 1) * pa;
                b += d.getUint8(o + 2) * pa;
              }
            }
            out.add(a < 16 * 40 ? null : Color.fromARGB(255, r ~/ a, g ~/ a, b ~/ a));
          }
        }
        return out;
      });

  @override
  Widget build(BuildContext context) => Center(
        child: AnimatedBuilder(
          animation: c,
          builder: (context, _) {
            final step = math.min(steps.length - 1, (c.value * steps.length).floor());
            final n = steps[step];
            Widget child;
            if (widget.revealed) {
              child = webImage(widget.url, fit: BoxFit.cover);
            } else if (img != null && px != null) {
              child = CustomPaint(painter: _MosaicPainter(_mosaic(n), n));
            } else if (noPixels) {
              final sigma = 26.0 - step * 3.5;
              child = ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: webImage(widget.url, fit: BoxFit.cover));
            } else {
              child = const Center(child: CircularProgressIndicator());
            }
            return Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 190,
                height: 190,
                decoration: ShapeDecoration(color: VColors.bg, shape: cutShape(cut: 14, side: const BorderSide(color: VColors.violet, width: 2))),
                clipBehavior: Clip.antiAlias,
                child: child,
              ),
              const SizedBox(height: 8),
              if (!widget.revealed)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < steps.length; i++)
                    Container(width: 18, height: 4, margin: const EdgeInsets.symmetric(horizontal: 2), color: i <= step ? VColors.violet : VColors.line),
                ]),
            ]);
          },
        ),
      );
}

class _MosaicPainter extends CustomPainter {
  _MosaicPainter(this.cells, this.n);
  final List<Color?> cells;
  final int n;
  @override
  void paint(Canvas canvas, Size size) {
    final cw = size.width / n, ch = size.height / n;
    final p = Paint()..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final c = cells[y * n + x];
        if (c == null) continue;
        p.color = c;
        canvas.drawRect(Rect.fromLTWH(x * cw, y * ch, cw + 0.6, ch + 0.6), p);
      }
    }
  }

  @override
  bool shouldRepaint(_MosaicPainter old) => old.n != n || old.cells != cells;
}

// ---------------------------------------------------------------- Callout Rush

class CalloutRush extends StatefulWidget {
  const CalloutRush({super.key});
  @override
  State<CalloutRush> createState() => _CalloutRushState();
}

class _CalloutRushState extends State<CalloutRush> {
  final r = mpRng();
  MapInfo? map;
  Callout? target;
  Offset? tap, hover;
  int round = 0, score = 0;
  bool over = false;
  static const rounds = 8;

  /// 17.0 radar: how close the pointer (or your finger while dragging) is to
  /// the callout, 0 (far) to 1 (on it).
  double get closeness {
    final h = hover, t = target;
    if (h == null || t == null) return 0;
    final d = math.sqrt(math.pow(h.dx - t.x, 2) + math.pow(h.dy - t.y, 2));
    return (1 - d / 0.45).clamp(0.0, 1.0);
  }

  Widget _radar() {
    final c = closeness;
    final color = Color.lerp(const VColor(0xFF4FB8E8), VColors.red, c)!;
    final label = hover == null ? 'MOVE OVER THE MAP' : c > 0.9 ? 'ON IT' : c > 0.75 ? 'HOT' : c > 0.5 ? 'WARM' : c > 0.25 ? 'COOL' : 'COLD';
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(Icons.radar, color: color, size: 26),
      const SizedBox(width: 8),
      for (var i = 0; i < 10; i++)
        Container(
          width: 10,
          height: 8 + i * 1.6,
          margin: const EdgeInsets.only(right: 3),
          color: c * 10 > i ? color : VColors.line,
        ),
      const SizedBox(width: 10),
      SizedBox(width: 130, child: Text(label, style: VText.b(13, weight: FontWeight.w900, color: color))),
    ]);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  void _next() {
    final maps = DiscoverData.instance.maps.where((m) => m.callouts.length >= 5 && m.minimap.isNotEmpty).toList();
    if (maps.isEmpty) {
      Future.delayed(const Duration(seconds: 1), () {
        if (mounted) _next();
      });
      return;
    }
    final m = map ?? maps[r.nextInt(maps.length)];
    setState(() {
      map = m;
      target = m.callouts[r.nextInt(m.callouts.length)];
      tap = null;
    });
  }

  void _tapAt(Offset p) {
    if (tap != null || target == null) return;
    final d = math.sqrt(math.pow(p.dx - target!.x, 2) + math.pow(p.dy - target!.y, 2));
    final pts = d < 0.04 ? 100 : d < 0.08 ? 70 : d < 0.14 ? 40 : d < 0.22 ? 15 : 0;
    setState(() {
      tap = p;
      hover = null;
      score += pts;
      round++;
    });
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      if (round >= rounds) {
        over = true;
        showRunResult(context, game: 'callout', title: 'Callout Rush', score: (score / 10).round(), unit: 'points', again: () {
          setState(() {
            round = 0;
            score = 0;
            over = false;
            map = null;
          });
          _next();
        });
      } else {
        _next();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = map, t = target;
    return PopScope(
      canPop: over || round == 0,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('CALLOUT RUSH')),
        body: m == null || t == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: gamePad(context), children: [
                Row(children: [Badge2('${m.name.toUpperCase()} · ${math.min(round + 1, rounds)} / $rounds', VColors.red), const Spacer(), Text('${(score / 10).round()} pts', style: VText.b(14, weight: FontWeight.w800))]),
                const SizedBox(height: 10),
                Text('Tap where "${t.label}" is', textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
                const SizedBox(height: 6),
                _radar(),
                const SizedBox(height: 8),
                // The map fits the window's height on desktop.
                Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: math.max(280, MediaQuery.sizeOf(context).height - 300)), child: AspectRatio(
                  aspectRatio: 1,
                  child: LayoutBuilder(builder: (context, box) {
                    final size = box.biggest;
                    Offset rel(Offset p) => Offset((p.dx / size.width).clamp(0, 1), (p.dy / size.height).clamp(0, 1));
                    return MouseRegion(
                      onHover: tap != null ? null : (e) => setState(() => hover = rel(e.localPosition)),
                      onExit: (_) => setState(() => hover = null),
                      child: GestureDetector(
                      onTapDown: (e) => _tapAt(rel(e.localPosition)),
                      // Phones: drag to scan with the radar, let go to lock in.
                      onPanUpdate: tap != null ? null : (e) => setState(() => hover = rel(e.localPosition)),
                      onPanEnd: tap != null ? null : (_) {
                        if (hover != null) _tapAt(hover!);
                      },
                      child: Stack(children: [
                        Positioned.fill(child: ColoredBox(color: const VColor(0xFF16181D), child: webImage(m.minimap, fit: BoxFit.fill))),
                        // 19.1.1: the right spot as a green dot with its scoring radar
                        // around it, and your tap as a ring (white: in range, purple: missed).
                        if (tap != null) ...[
                          Positioned(
                            left: (t.x - 0.14) * size.width,
                            top: (t.y - 0.14) * size.height,
                            width: 0.28 * size.width,
                            height: 0.28 * size.height,
                            child: IgnorePointer(
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0, end: 1),
                                duration: const Duration(milliseconds: 450),
                                curve: Curves.easeOutBack,
                                builder: (context, v, _) => Transform.scale(
                                  scale: v,
                                  child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: VColors.green.withValues(alpha: 0.32), border: Border.all(color: VColors.green.withValues(alpha: 0.55), width: 1.5))),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: t.x * size.width - size.width * 0.022,
                            top: t.y * size.height - size.width * 0.022,
                            child: IgnorePointer(child: Container(width: size.width * 0.044, height: size.width * 0.044, decoration: BoxDecoration(shape: BoxShape.circle, color: VColors.green, boxShadow: [BoxShadow(color: VColors.green.withValues(alpha: 0.7), blurRadius: 10)]))),
                          ),
                          Builder(builder: (context) {
                            final hit = math.sqrt(math.pow(tap!.dx - t.x, 2) + math.pow(tap!.dy - t.y, 2)) < 0.14;
                            final ring = size.width * 0.05;
                            return Positioned(
                              left: tap!.dx * size.width - ring / 2,
                              top: tap!.dy * size.height - ring / 2,
                              child: IgnorePointer(child: Container(width: ring, height: ring, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: hit ? VColors.white : VColors.violet, width: size.width * 0.009)))),
                            );
                          }),
                          Positioned(
                            left: (t.x * size.width + size.width * 0.03).clamp(0.0, size.width - 120),
                            top: t.y * size.height - 10,
                            child: IgnorePointer(child: Container(color: VColors.black87, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), child: Text(t.label, style: VText.b(11, color: VColors.white, weight: FontWeight.w800)))),
                          ),
                        ],
                        if (tap == null && hover != null)
                          Positioned(
                            left: hover!.dx * size.width - 14,
                            top: hover!.dy * size.height - 14,
                            child: IgnorePointer(child: Icon(Icons.gps_fixed, size: 28, color: Color.lerp(const VColor(0xFF4FB8E8), VColors.red, closeness))),
                          ),
                      ]),
                    ));
                  }),
                ))),
                const SizedBox(height: 8),
                const Muted('The radar heats up as you get closer, and closer taps score more. On a phone, drag to scan and let go to lock in. After each tap, the green dot is the right spot and the green circle is the scoring range.', size: 11),
              ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Bounty Hunter

class BountyHunter extends StatefulWidget {
  const BountyHunter({super.key});
  @override
  State<BountyHunter> createState() => _BountyHunterState();
}

class _BountyHunterState extends State<BountyHunter> {
  final r = mpRng();
  Item? it;
  double guess = 1775;
  bool shown = false, over = false;
  int round = 0, score = 0;
  static const rounds = 6;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  void _next() {
    final s = AppScope.of(context);
    final l = _pricedSkins(s);
    if (l.isEmpty) {
      Future.delayed(const Duration(seconds: 1), () {
        if (mounted) _next();
      });
      return;
    }
    setState(() {
      it = l[r.nextInt(l.length)];
      guess = 1775;
      shown = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cur = it;
    final price = cur == null ? 0 : (priceOf(s.data, cur) ?? 0).toDouble();
    final off = (guess - price).abs();
    final pts = math.max(0, 100 - (off / 25).round());
    return PopScope(
      canPop: over || round == 0,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('BOUNTY HUNTER')),
        body: cur == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: gamePad(context), children: [
                Row(children: [Badge2('SKIN ${math.min(round + 1, rounds)} / $rounds', VColors.gold), const Spacer(), Text('$score pts', style: VText.b(14, weight: FontWeight.w800))]),
                const SizedBox(height: 14),
                SizedBox(height: 150, child: Art(cur, height: 150)),
                Text(cur.name, textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
                const SizedBox(height: 18),
                Text('${fmt(guess.round())} VP', textAlign: TextAlign.center, style: VText.d(36, weight: FontWeight.w900, color: VColors.gold)),
                Slider(min: 500, max: 7000, divisions: 260, value: guess, onChanged: shown ? null : (v) => setState(() => guess = v)),
                // 17.0: quick prices (a 7-day perk): every edition and melee price.
                Builder(builder: (context) {
                  final book = CardBook(s.data);
                  if (!book.stats.perkOn('bountyquick')) {
                    return Center(child: TextButton.icon(onPressed: () => buyPerkDialog(context, book, 'bountyquick'), icon: const Icon(Icons.bolt, size: 16), label: const Text('Unlock quick prices for 7 days')));
                  }
                  final prices = {for (final x in _pricedSkins(s)) priceOf(s.data, x) ?? 0}.where((p) => p > 0).toList()..sort();
                  final melee = {for (final x in _pricedSkins(s).where((x) => x.weapon.toLowerCase().contains('melee'))) priceOf(s.data, x) ?? 0};
                  return Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
                    for (final p in prices)
                      ChoiceChip(
                        label: Text('${fmt(p)}${melee.contains(p) && !const [875, 1275, 1775, 2175, 2475].contains(p) ? ' · melee' : ''}'),
                        selected: guess.round() == p,
                        onSelected: shown ? null : (_) => setState(() => guess = p.toDouble().clamp(500, 7000)),
                      ),
                  ]);
                }),
                const SizedBox(height: 8),
                if (shown)
                  Column(children: [
                    Text('It costs ${fmt(price.round())} VP · ${cur.edition} Edition', style: VText.b(15, weight: FontWeight.w800)),
                    Text('${fmt(off.round())} VP off · +$pts', style: VText.b(14, color: pts >= 70 ? VColors.green : pts >= 30 ? VColors.amber : VColors.red)),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: () {
                        if (round >= rounds) {
                          over = true;
                          showRunResult(context, game: 'bounty', title: 'Bounty Hunter', score: (score / 10).round(), again: () {
                            setState(() {
                              round = 0;
                              score = 0;
                              over = false;
                            });
                            _next();
                          });
                        } else {
                          _next();
                        }
                      },
                      child: Text(round >= rounds ? 'SEE RESULT' : 'NEXT SKIN'),
                    ),
                  ])
                else
                  FilledButton(
                    onPressed: () => setState(() {
                      shown = true;
                      score += pts;
                      round++;
                    }),
                    child: const Text('LOCK IN GUESS'),
                  ),
              ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Price Ladder

class PriceLadder extends StatefulWidget {
  const PriceLadder({super.key});
  @override
  State<PriceLadder> createState() => _PriceLadderState();
}

class _PriceLadderState extends State<PriceLadder> {
  final r = mpRng();
  List<Item> set = [];
  final List<Item> order = [];
  int round = 0, score = 0;
  bool done = false, over = false;
  static const rounds = 5;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  void _next() {
    final s = AppScope.of(context);
    final l = _pricedSkins(s);
    if (l.length < 4) {
      Future.delayed(const Duration(seconds: 1), () {
        if (mounted) _next();
      });
      return;
    }
    List<Item> pick;
    do {
      pick = _pickN(l, 4, r);
    } while ({for (final x in pick) priceOf(s.data, x)}.length < 4);
    setState(() {
      set = pick;
      order.clear();
      done = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final sorted = [...set]..sort((a, b) => (priceOf(s.data, a) ?? 0).compareTo(priceOf(s.data, b) ?? 0));
    return PopScope(
      canPop: over || round == 0,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('PRICE LADDER')),
        body: set.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: gamePad(context), children: [
                Row(children: [Badge2('LADDER ${math.min(round + 1, rounds)} / $rounds', VColors.amber), const Spacer(), Text('$score right', style: VText.b(14, weight: FontWeight.w800))]),
                const SizedBox(height: 10),
                Text(done ? 'Cheapest to priciest' : 'Tap from cheapest to priciest', textAlign: TextAlign.center, style: VText.d(20, weight: FontWeight.w900)),
                const SizedBox(height: 10),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.1,
                  children: [
                    for (final it in set)
                      Builder(builder: (context) {
                        final pos = order.indexOf(it);
                        final ok = done && pos >= 0 && sorted[pos] == it;
                        return Material(
                          color: VColors.panel,
                          shape: cutShape(cut: 8, side: BorderSide(color: !done ? (pos >= 0 ? VColors.amber : VColors.line) : ok ? VColors.green : VColors.red, width: 2)),
                          child: InkWell(
                            onTap: done || pos >= 0
                                ? null
                                : () {
                                    setState(() => order.add(it));
                                    if (order.length == 4) {
                                      var good = 0;
                                      for (var i = 0; i < 4; i++) {
                                        if (order[i] == sorted[i]) good++;
                                      }
                                      setState(() {
                                        done = true;
                                        score += good;
                                        round++;
                                      });
                                    }
                                  },
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(children: [
                                Row(children: [if (pos >= 0) Badge2('#${pos + 1}', VColors.amber, small: true), const Spacer(), if (done) Text('${fmt(priceOf(s.data, it) ?? 0)} VP', style: VText.b(12, color: VColors.gold, weight: FontWeight.w800))]),
                                Expanded(child: Art(it, height: 80)),
                                Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700)),
                              ]),
                            ),
                          ),
                        );
                      }),
                  ],
                ),
                const SizedBox(height: 12),
                if (done)
                  FilledButton(
                    onPressed: () {
                      if (round >= rounds) {
                        over = true;
                        showRunResult(context, game: 'ladder', title: 'Price Ladder', score: score, right: score, total: rounds * 4, unit: 'right', again: () {
                          setState(() {
                            round = 0;
                            score = 0;
                            over = false;
                          });
                          _next();
                        });
                      } else {
                        _next();
                      }
                    },
                    child: Text(round >= rounds ? 'SEE RESULT' : 'NEXT LADDER'),
                  )
                else if (order.isNotEmpty)
                  TextButton(onPressed: () => setState(order.clear), child: const Text('START THIS LADDER OVER')),
              ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Buddy Match

class BuddyMatch extends StatefulWidget {
  const BuddyMatch({super.key});
  @override
  State<BuddyMatch> createState() => _BuddyMatchState();
}

class _BuddyMatchState extends State<BuddyMatch> {
  final r = mpRng();
  List<Item> cards = [];
  final Set<int> open = {}, found = {};
  int flips = 0;
  bool busy = false, over = false;
  static const pairs = 8, limit = 36;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _deal());
  }

  void _deal() {
    final s = AppScope.of(context);
    final l = s.catalog.kind('buddies').where((x) => x.icon.isNotEmpty && x.known).toList();
    if (l.length < pairs) {
      Future.delayed(const Duration(seconds: 1), () {
        if (mounted) _deal();
      });
      return;
    }
    final pick = _pickN(l, pairs, r);
    setState(() {
      cards = [...pick, ...pick]..shuffle(r);
      open.clear();
      found.clear();
      flips = 0;
      over = false;
    });
  }

  void _flip(int i) {
    if (busy || open.contains(i) || found.contains(i) || over) return;
    setState(() {
      open.add(i);
      flips++;
    });
    if (open.length == 2) {
      busy = true;
      final [a, b] = open.toList();
      final same = cards[a].id == cards[b].id;
      Future.delayed(Duration(milliseconds: same ? 350 : 800), () {
        if (!mounted) return;
        setState(() {
          if (same) found.addAll([a, b]);
          open.clear();
          busy = false;
        });
        if (found.length == cards.length || flips >= limit) {
          over = true;
          final p = found.length ~/ 2;
          showRunResult(context, game: 'buddy', title: 'Buddy Match', score: p * 10 + (found.length == cards.length ? math.max(0, limit - flips) * 2 : 0), right: p, total: pairs, again: _deal);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return PopScope(
      canPop: over || flips == 0,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('BUDDY MATCH')),
        body: cards.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: gamePad(context), children: [
                Row(children: [Badge2('${found.length ~/ 2} / $pairs PAIRS', VColors.green), const Spacer(), Text('${limit - flips} flips left', style: VText.b(14, weight: FontWeight.w800, color: limit - flips <= 6 ? VColors.red : VColors.text))]),
                const SizedBox(height: 12),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: w >= 700 ? 8 : 4,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  children: [
                    for (var i = 0; i < cards.length; i++)
                      GestureDetector(
                        onTap: () => _flip(i),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.all(8),
                          decoration: ShapeDecoration(
                            color: found.contains(i) ? VColors.green.withValues(alpha: 0.15) : open.contains(i) ? VColors.panel2 : VColors.red.withValues(alpha: 0.2),
                            shape: cutShape(cut: 6, side: BorderSide(color: found.contains(i) ? VColors.green : open.contains(i) ? VColors.lineHi : VColors.red.withValues(alpha: 0.6))),
                          ),
                          child: open.contains(i) || found.contains(i) ? Art(cards[i], height: 50) : const Icon(Icons.help_outline, color: VColors.red),
                        ),
                      ),
                  ],
                ),
              ]),
      ),
    );
  }
}
