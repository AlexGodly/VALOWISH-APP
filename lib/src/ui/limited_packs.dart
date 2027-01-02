// VALOWISH 40.0: Limited packs as sealed packages, one for every card game,
// with a search. A card game's list only downloads when you open its pack.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../data/anime_book.dart';
import '../data/card_book.dart';
import '../data/catalog.dart';
import '../data/monthly_packs.dart';
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt;
import 'card_shop.dart';
import 'net_image.dart';
import 'pack_rip.dart' show PackLook, PackWrapper;
import 'theme.dart' hide editionColor;
import 'widgets.dart';
import 'premium_tabs.dart';

/// A cover card for every card game, shipped with VALOWISH.
Map<String, String> _covers = const {};

Future<void> _loadCovers() async {
  if (_covers.isNotEmpty) return;
  try {
    _covers = {for (final e in (jsonDecode(await rootBundle.loadString('assets/data/tcg_covers.json')) as Map).entries) '${e.key}': '${e.value}'};
  } catch (_) {}
}

/// A card of a game on its wrapper, for games you have nothing of yet.
class GameCover extends StatefulWidget {
  const GameCover(this.game, {super.key});
  final String game;
  @override
  State<GameCover> createState() => _GameCoverState();
}

class _GameCoverState extends State<GameCover> {
  @override
  void initState() {
    super.initState();
    if (_covers.isEmpty) {
      _loadCovers().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = _covers[widget.game] ?? TcgBook.instance.animeCover(widget.game);
    const none = Center(child: Icon(Icons.style, size: 40, color: VColors.white70));
    return url.isEmpty ? none : webImage(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => none);
  }
}

(int, int, int) _palette(Color c) {
  final h = HSLColor.fromColor(c);
  int v(double l, [double s = 1]) => h.withSaturation((h.saturation * s).clamp(0.0, 1.0)).withLightness(l).toColor().toARGB32();
  return (v(0.10, 0.8), v(h.lightness.clamp(0.32, 0.46)), v(0.78));
}

const _own = {'skin': Color(0xFFFF4655), 'mixed': Color(0xFFE6A817), 'accessory': Color(0xFF2FBF8A), 'vault': Color(0xFF8A5CF6), 'cards': Color(0xFF2E9BD6), 'big': Color(0xFF12B5A6), 'allin': Color(0xFFE4508F)};

PackLook limitedLook(Catalog c, CardPack p) {
  if (p.game.isNotEmpty) {
    final g = tcgGame(p.game);
    var art = _covers[p.game] ?? TcgBook.instance.animeCover(p.game);
    // A game added after this version: one of its own cards.
    final cards = TcgBook.instance.games[p.game];
    if (art.isEmpty && cards != null && cards.length > 0) art = cards.itemAt(stableHash(p.game) % cards.length).icon;
    return PackLook(palette: _palette(Color(g?.color ?? 0xFF888888)), name: g?.name ?? 'Card game', kind: 'LIMITED', line: g?.anime ?? false ? 'Only this show' : 'Only this game', count: p.tcg, art: art, seed: stableHash(p.id));
  }
  final skins = p.id == 'accessory' ? c.kind('playercards') : c.kind('skins').where((x) => x.edition == (p.id == 'vault' ? 'Ultra' : 'Exclusive')).toList();
  final it = skins.isEmpty ? null : skins[stableHash('lp-${p.id}') % skins.length];
  final game = p.id == 'cards' ? _covers['pokemon'] ?? '' : p.id == 'big' ? _covers['onepiece'] ?? '' : '';
  final art = game.isNotEmpty ? game : it == null ? '' : it.icon.isNotEmpty ? it.icon : it.small;
  return PackLook(
    palette: _palette(_own[p.id] ?? VColors.red),
    name: p.title.replaceFirst(' pack', ''),
    kind: 'LIMITED',
    line: p.tcg == 0 ? 'VALORANT' : p.skins == 0 ? 'Every card game' : 'VALORANT and card games',
    count: p.skins + p.accessories + p.tcg,
    art: art,
    tall: game.isNotEmpty || p.id == 'accessory',
    seed: stableHash(p.id),
  );
}

class LimitedPacksTab extends StatefulWidget {
  const LimitedPacksTab({super.key, required this.book});
  final CardBook book;
  @override
  State<LimitedPacksTab> createState() => _LimitedPacksTabState();
}

class _LimitedPacksTabState extends State<LimitedPacksTab> {
  String q = '', show = 'all';

  /// 43.1: with anime there are hundreds of packs: the shows come last.
  static bool _in(String show, CardPack p) => switch (show) { 'mixed' => p.game.isEmpty, 'games' => p.game.isNotEmpty && !isAnime(p.game), 'anime' => isAnime(p.game), _ => true };

  @override
  void initState() {
    super.initState();
    _loadCovers().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), book = widget.book;
    final left = untilNextMonth(), opens = book.limitedLeft(''), extra = book.limitedTokens;
    final words = q.toLowerCase().split(' ').where((w) => w.isNotEmpty).toList();
    // The mixed packs, then one for every card game you have on.
    final all = [...kPacks.where((p) => p.tcg == 0 || book.tcgOn), if (book.tcgOn) for (final g in book.soloGames) tcgLimitedPack(g)];
    final packs = [
      for (final p in all)
        if (_in(show, p))
          if (words.every('${p.title} ${p.sub}'.toLowerCase().contains)) p,
    ];
    final pad = pagePad(context);
    final side = EdgeInsets.only(left: pad.left, right: pad.right);
    Widget box(Widget child, {double top = 0}) => SliverPadding(padding: side.copyWith(top: top), sliver: SliverToBoxAdapter(child: child));
    final cols = evenCols(context, 210, packs.length);
    return CustomScrollView(slivers: [
      box(
        top: pad.top,
        PremiumHero(
          icon: Icons.inventory_2_outlined,
          title: 'Limited packs',
          subtitle: 'Open $kLimitedOpensPerMonth a month, across every Limited pack. Good cards are extremely rare, and packs can hold cards you already have.',
          color: VColors.amber,
          stats: [('YOUR WISHCOINS', fmt(book.coins)), ('LEFT THIS MONTH', '$opens OF $kLimitedOpensPerMonth'), if (extra > 0) ('LIMITED TOKENS', fmt(extra)), ('RESETS IN', '${left.inDays}D ${left.inHours % 24}H')],
        ),
      ),
      box(top: 12, TextField(onChanged: (v) => setState(() => q = v), decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Search ${all.length} packs', isDense: true))),
      box(
        top: 10,
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final (id, t) in const [('all', 'ALL'), ('mixed', 'MIXED PACKS'), ('games', 'CARD GAMES'), ('anime', 'ANIME')])
            if (id != 'anime' || (book.animeOn && TcgBook.instance.shows.isNotEmpty))
            PremiumChip(label: Text(t), showCheckmark: false, selected: show == id, onSelected: (_) => setState(() => show = id)),
        ]),
      ),
      if (packs.isEmpty) box(top: 26, Center(child: Muted(book.tcgOn ? 'No pack has that name.' : 'No pack has that name. Card games are off in Settings, Minigames.'))),
      SliverPadding(
        padding: side.copyWith(top: 12),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, crossAxisSpacing: 12, mainAxisSpacing: 14, childAspectRatio: 0.53),
          delegate: SliverChildBuilderDelegate(childCount: packs.length, (context, i) {
            final p = packs[i], can = book.coins >= p.price && opens + extra > 0;
            return Semantics(
              button: true,
              label: p.title,
              child: InkWell(
                onTap: () => _open(context, s, p),
                child: LayoutBuilder(builder: (context, b) {
                  final w = (b.maxHeight - 52) / 1.62;
                  return Column(children: [
                    PackWrapper(look: limitedLook(s.catalog, p), width: w < b.maxWidth ? w : b.maxWidth, shine: false),
                    const SizedBox(height: 7),
                    Text(p.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)),
                    const SizedBox(height: 3),
                    CoinAmount(p.price, size: 16, color: can ? VColors.gold : VColors.muted),
                  ]);
                }),
              ),
            );
          }),
        ),
      ),
      box(top: 18, _odds(book)),
      if (book.packsOpened > 0) box(top: 10, Muted('${book.packsOpened} pack${book.packsOpened == 1 ? '' : 's'} opened', size: 12)),
      SliverToBoxAdapter(child: SizedBox(height: pad.bottom)),
    ]);
  }

  Widget _odds(CardBook book) {
    final skinTotal = kLimitedSkinOdds.values.fold(0, (a, b) => a + b);
    final tcgTotal = kLimitedTcgOdds.values.fold(0, (a, b) => a + b);
    String pct(int v, int t) {
      final x = v * 100 / t;
      return x >= 1 ? '${x.toStringAsFixed(x >= 10 ? 0 : 1)}%' : '${x.toStringAsFixed(2)}%';
    }

    return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Weapon skin odds', style: VText.d(16, weight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (final e in kLimitedSkinOdds.entries)
            Row(children: [
              SizedBox(width: 90, child: Text(e.key, style: VText.b(13, weight: FontWeight.w700))),
              Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: e.value / skinTotal, minHeight: 6, backgroundColor: VColors.line, color: editionColor(e.key)))),
              SizedBox(width: 56, child: Text(pct(e.value, skinTotal), textAlign: TextAlign.right, style: VText.b(12, color: VColors.muted))),
            ]),
          const SizedBox(height: 6),
          const Muted('The Vault pack\'s first skin is always Premium or better.', size: 12),
          const SizedBox(height: 14),
          Text('Accessory odds', style: VText.d(16, weight: FontWeight.w800)),
          const SizedBox(height: 4),
          Muted('Each accessory is a ${kAccessoryKinds.length}-way pick: ${kAccessoryKinds.map((k) => kCardKinds.where((x) => x.$1 == k).firstOrNull?.$2 ?? k).join(', ')}, ${pct(1000 ~/ kAccessoryKinds.length, 1000)} each.', size: 12),
          if (book.tcgOn) ...[
            const SizedBox(height: 14),
            Text('Card game odds', style: VText.d(16, weight: FontWeight.w800)),
            const SizedBox(height: 6),
            for (final e in kLimitedTcgOdds.entries)
              Row(children: [
                SizedBox(width: 90, child: Text(const {1: 'Common', 2: 'Uncommon', 3: 'Rare', 4: 'Very rare', 5: 'Ultra rare', 6: 'Secret'}[e.key]!, style: VText.b(13, weight: FontWeight.w700))),
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: e.value / tcgTotal, minHeight: 6, backgroundColor: VColors.line, color: Color(rarityColorForTcg(e.key))))),
                SizedBox(width: 56, child: Text(pct(e.value, tcgTotal), textAlign: TextAlign.right, style: VText.b(12, color: VColors.muted))),
              ]),
            const SizedBox(height: 6),
            const Muted('The rarest tier is the best card of the game. Each card game\'s own pack only holds that game\'s cards.', size: 12),
          ],
        ]),
    );
  }

  /// Downloads the lists this pack needs, with a note while it does.
  Future<bool> _bring(BuildContext context, CardBook book, CardPack p) async {
    if (p.game.isEmpty ? TcgBook.instance.mixReady : TcgBook.instance.loaded(p.game) && !(isAnime(p.game) && AnimeApi.instance.hasMore(p.game))) return true;
    final nav = Navigator.of(context, rootNavigator: true);
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)),
            const SizedBox(width: 16),
            Expanded(child: Text(p.game.isEmpty ? 'Getting your card games' : 'Getting the cards of ${tcgGame(p.game)?.name ?? 'this game'}')),
          ]),
        ),
      ),
    ));
    if (p.game.isEmpty) {
      await TcgBook.instance.ensureMix();
    } else {
      await TcgBook.instance.bring(p.game);
      // 45.0: a show's pack can hold any of its characters.
      if (isAnime(p.game)) await TcgBook.instance.whole(p.game).timeout(const Duration(seconds: 20), onTimeout: () {});
    }
    nav.pop();
    final ok = p.game.isEmpty ? TcgBook.instance.mixReady : TcgBook.instance.dealt(p.game) != null;
    if (!ok && context.mounted) toast(context, 'These cards couldn\'t be loaded. No WishCoins were taken.');
    return ok;
  }

  Future<void> _open(BuildContext context, AppScope s, CardPack p) async {
    final book = CardBook(s.data);
    // 43.1: the month's packs are used: a Limited Token opens one more.
    final token = book.limitedLeft(p.id) <= 0;
    if (token && book.limitedTokens < 1) {
      final d = untilNextMonth();
      return toast(context, 'You opened $kLimitedOpensPerMonth Limited packs this month. More in ${d.inDays}d ${d.inHours % 24}h, or with a Limited Token from the Wheel and Reel.');
    }
    if (book.coins < p.price) return toast(context, 'You need ${coins(p.price - book.coins)} more for the ${p.title}.');
    final ok = await confirm(context, title: 'Open ${p.title.toUpperCase()}?', message: '${p.sub} for ${coins(p.price)}.${token ? ' Your $kLimitedOpensPerMonth packs of the month are used, so this also takes 1 Limited Token (you have ${fmt(book.limitedTokens)}).' : ''}', ok: 'Open');
    if (!ok || !context.mounted) return;
    // 40.0: the card game's list comes when you open its pack.
    if (p.tcg > 0 && !await _bring(context, book, p)) return;
    if (!context.mounted) return;
    final before = book.cards;
    final luck = book.luckArmed;
    final got = book.openPack(s.catalog, p, luck: luck);
    if (got != null) token ? book.takeLimited() : book.countLimited(p.id);
    if (got != null && luck) book.takeLuck();
    if (got == null) return toast(context, p.tcg > 0 && !TcgBook.instance.mixReady ? 'Your card games are still loading, try again in a moment' : 'Still loading the cards, try again in a moment');
    final fresh = <String>{};
    final seen = <String>{};
    for (final id in got) {
      if (!before.containsKey(id) && seen.add(id)) fresh.add('${got.indexOf(id)}');
    }
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PackOpenScreen(title: p.title, paid: p.price, ids: got, fresh: fresh)));
  }
}
