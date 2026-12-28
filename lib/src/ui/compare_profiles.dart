// VALOWISH 39.0: you and someone else side by side: ranks, how you play, skins
// you both have, and cards.
import 'package:flutter/material.dart';

import '../data/card_book.dart';
import '../data/json_util.dart';
import '../data/minigames.dart' show MiniStats;
import '../data/prices.dart';
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckTitle;
import 'card_market.dart' show marketReady, openTradeOffer;
import 'card_shop.dart' show CollectCard, ensureCardData, openCardViewer, pagePad;
import 'collectors.dart';
import 'net_image.dart';
import 'profile_page.dart' show loadProfile;
import 'profile_parts.dart';
import 'profiles.dart' show valowishName;
import 'theme.dart';
import 'widgets.dart';

void openCompareProfiles(BuildContext context, Map them) =>
    Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'Compare profiles'), builder: (_) => CompareProfiles(them: them)));

/// One profile's numbers, over every Riot account on it.
class ProfileSum {
  ProfileSum(Map d) : cards = {for (final e in asMap(asMap(d['cards'])['cards']).entries) if (((e.value as num?)?.toInt() ?? 0) > 0) '${e.key}': (e.value as num).toInt()} {
    final x = asMap(d['cards'])['xp'];
    if (x is num) cardLevel = MiniStats.levelFor(x.toInt());
    var games = 0;
    double w = 0, k = 0, h = 0, s = 0;
    for (final a in asMap(asMap(d['share'])['accounts']).values.map(asMap)) {
      skins.addAll([for (final x in asList(a['owned'])) '$x'].where((x) => !x.contains(':')));
      if (asMap(a['stats']).isNotEmpty) shown = true;
      final st = asMap(a['stats']), r = asMap(st['rank']), c = asMap(st['combat']);
      if (_n(r['tier']) >= 3 && (_n(r['tier']), _n(r['rr'])).above((_n(rank['tier']), _n(rank['rr'])))) rank = r;
      if (_n(r['peakTier']) >= 3 && _n(r['peakTier']) > _n(peak['peakTier'])) peak = r;
      final l = asMap(a['gear'])['level'];
      if (l is num && l > level) level = l.toInt();
      // Accounts with more matches count more.
      final g = _n(c['matches']).toInt();
      games += g;
      w += _n(c['winrate']) * g;
      k += _n(c['kd']) * g;
      h += _n(c['hs']) * g;
      s += _n(c['acs']) * g;
    }
    if (games > 0) {
      winrate = w / games;
      kd = k / games;
      hs = h / games;
      acs = s / games;
    }
  }
  static num _n(dynamic v) => v is num ? v : 0;
  Map rank = const {}, peak = const {};

  /// They show how they play at all: else nothing is known, not "Unranked".
  bool shown = false;
  String get none => shown ? 'Unranked' : 'Not shown';
  int level = 0, cardLevel = 0;
  double? winrate, kd, hs, acs;
  final Set<String> skins = {};
  final Map<String, int> cards;
  int get copies => cards.values.fold(0, (a, b) => a + b);
}

extension on (num, num) {
  bool above((num, num) o) => $1 > o.$1 || $1 == o.$1 && $2 > o.$2;
}

class CompareProfiles extends StatefulWidget {
  const CompareProfiles({super.key, required this.them, this.mine});
  final Map them;

  /// Yours, when it's there already (else it's read).
  final Map? mine;
  @override
  State<CompareProfiles> createState() => _CompareProfilesState();
}

class _CompareProfilesState extends State<CompareProfiles> {
  Map? me;
  bool failed = false;
  String tab = 'both';

  @override
  void initState() {
    super.initState();
    me = widget.mine;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final s = AppScope.of(context);
    s.catalog.ensure('skins');
    ensureCardData(s);
    setState(() => failed = false);
    try {
      me ??= await loadProfile(s.cloud.username, own: true);
      // The names and prices of TCG cards, for the games you two have.
      for (final g in {for (final m in [me, widget.them]) for (final id in ProfileSum(m ?? const {}).cards.keys) if (id.startsWith('tcg:')) tcgGameOf(id)}) {
        TcgBook.instance.ensure(g);
      }
    } catch (_) {}
    if (mounted) setState(() => failed = me == null);
  }

  String get _name => [for (final k in const ['name', 'username']) '${widget.them[k] ?? ''}'].firstWhere((x) => x.isNotEmpty, orElse: () => 'Them');

  @override
  Widget build(BuildContext context) => Live(
        builder: (context, s) => ListenableBuilder(
          listenable: TcgBook.instance,
          builder: (context, _) => Scaffold(
            appBar: AppBar(title: Text('YOU AND ${_name.toUpperCase()}')),
            body: me == null
                ? Center(child: failed ? Column(mainAxisSize: MainAxisSize.min, children: [const Text('Your profile didn\'t load.'), const SizedBox(height: 12), FilledButton(onPressed: _load, child: const Text('TRY AGAIN'))]) : const CircularProgressIndicator())
                : _page(s, ProfileSum(me!), ProfileSum(widget.them)),
          ),
        ),
      );

  Widget _page(AppScope s, ProfileSum a, ProfileSum b) {
    double price(String x) => PriceBook.instance.price(x)?.toDouble() ?? 0;
    double worth(Set<String> l) => l.fold(0, (t, x) => t + price(x));
    bool ready(String id) => !id.startsWith('tcg:') || TcgBook.instance.loaded(tcgGameOf(id));
    int cardWorth(String id) => ready(id) ? cardPrice(s.data, cardItem(s.catalog, id)) : 0;
    int coins(Map<String, int> l) => l.entries.fold(0, (t, e) => t + cardWorth(e.key) * e.value);
    final wa = worth(a.skins), wb = worth(b.skins), ca = coins(a.cards), cb = coins(b.cards);
    String pct(double? v) => v == null ? '–' : '${v.round()}%';
    final rows = <(String, List<Widget>)>[
      ('How you play', [
        if (a.rank.isNotEmpty || b.rank.isNotEmpty) VersusRow('Rank now', '${a.rank['name'] ?? a.none}', '${b.rank['name'] ?? b.none}', ProfileSum._n(a.rank['tier']) * 100 + ProfileSum._n(a.rank['rr']), ProfileSum._n(b.rank['tier']) * 100 + ProfileSum._n(b.rank['rr']), aIcon: '${a.rank['icon'] ?? ''}', bIcon: '${b.rank['icon'] ?? ''}'),
        if (a.peak.isNotEmpty || b.peak.isNotEmpty) VersusRow('Peak rank', '${a.peak['peakName'] ?? a.none}', '${b.peak['peakName'] ?? b.none}', ProfileSum._n(a.peak['peakTier']), ProfileSum._n(b.peak['peakTier']), aIcon: '${a.peak['peakIcon'] ?? ''}', bIcon: '${b.peak['peakIcon'] ?? ''}'),
        if (a.level > 0 && b.level > 0) VersusRow('Account level', '${a.level}', '${b.level}', a.level, b.level),
        if (a.kd != null || b.kd != null) ...[
          VersusRow('Win rate', pct(a.winrate), pct(b.winrate), a.winrate ?? 0, b.winrate ?? 0),
          VersusRow('K/D', a.kd?.toStringAsFixed(2) ?? '–', b.kd?.toStringAsFixed(2) ?? '–', a.kd ?? 0, b.kd ?? 0),
          VersusRow('Combat score', a.acs == null ? '–' : '${a.acs!.round()}', b.acs == null ? '–' : '${b.acs!.round()}', a.acs ?? 0, b.acs ?? 0),
          VersusRow('Headshots', pct(a.hs), pct(b.hs), a.hs ?? 0, b.hs ?? 0),
        ],
      ]),
      ('What you collect', [
        if (a.skins.isNotEmpty || b.skins.isNotEmpty) ...[
          VersusRow('Skins', a.skins.isEmpty ? '–' : fmt(a.skins.length), b.skins.isEmpty ? '–' : fmt(b.skins.length), a.skins.length, b.skins.length),
          if (wa + wb > 0) VersusRow('Skins worth, in VP', wa == 0 ? '–' : fmt(wa.round()), wb == 0 ? '–' : fmt(wb.round()), wa, wb),
        ],
        if (a.cards.isNotEmpty || b.cards.isNotEmpty) ...[
          VersusRow('Different cards', fmt(a.cards.length), fmt(b.cards.length), a.cards.length, b.cards.length),
          VersusRow('Every copy', fmt(a.copies), fmt(b.copies), a.copies, b.copies),
          if (ca + cb > 0) VersusRow('Cards worth, in WishCoins', fmt(ca), fmt(cb), ca, cb),
        ],
        if (a.cardLevel > 0 && b.cardLevel > 0) VersusRow('Minigames level', '${a.cardLevel}', '${b.cardLevel}', a.cardLevel, b.cardLevel),
      ]),
    ]..removeWhere((r) => r.$2.isEmpty);
    List<String> bySkin(Iterable<String> l) => l.toList()..sort((x, y) => price(y).compareTo(price(x)));
    List<String> byCard(Iterable<String> l) => l.where(ready).toList()..sort((x, y) => cardWorth(y).compareTo(cardWorth(x)));
    final (skins, cards, words) = switch (tab) {
      'you' => (bySkin(a.skins.difference(b.skins)), byCard(a.cards.keys.where((x) => !b.cards.containsKey(x))), 'you have and $_name doesn\'t'),
      'them' => (bySkin(b.skins.difference(a.skins)), byCard(b.cards.keys.where((x) => !a.cards.containsKey(x))), '$_name has and you don\'t'),
      _ => (bySkin(a.skins.intersection(b.skins)), byCard(a.cards.keys.where(b.cards.containsKey)), 'you both have'),
    };
    final u = '${widget.them['username'] ?? ''}';
    final items = [for (final id in cards.take(24)) cardItem(s.catalog, id)];
    final from = tab == 'you' ? a.cards : b.cards;
    Widget strip(double h, double w, List<Widget> l) => SizedBox(height: h, child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: l.length, separatorBuilder: (_, __) => const SizedBox(width: 9), itemBuilder: (_, i) => SizedBox(width: w, child: l[i])));
    return LayoutBuilder(builder: (context, c) {
      final two = c.maxWidth >= 1000 && rows.length == 2;
      Widget block((String, List<Widget>) r) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DeckTitle(r.$1.toUpperCase(), icon: r == rows.first ? Icons.gps_fixed : Icons.diamond_outlined, color: r == rows.first ? VColors.red : VColors.violet, sub: 'You on the left, $_name on the right'),
            Panel(padding: const EdgeInsets.fromLTRB(16, 6, 16, 12), child: Column(children: r.$2)),
          ]);
      return ListView(padding: pagePad(context, top: 12, bottom: 80), children: [
        _head(s, a, b),
        const SizedBox(height: 20),
        if (two)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: block(rows[0])), const SizedBox(width: 20), Expanded(child: block(rows[1]))])
        else
          for (final r in rows) Padding(padding: const EdgeInsets.only(bottom: 20), child: block(r)),
        if (rows.isEmpty) ProfileEmpty(Icons.visibility_off_outlined, 'Nothing to compare', '$_name keeps their ranks, skins and cards hidden.'),
        if (rows.isNotEmpty) ...[
          if (two) const SizedBox(height: 20),
          ProfileTabs(
            [('both', 'In common', Icons.join_inner), ('you', 'Only you', Icons.person_outline), ('them', 'Only them', Icons.person_search_outlined)],
            value: tab,
            onChanged: (v) => setState(() => tab = v),
          ),
          const SizedBox(height: 16),
          DeckTitle('SKINS', icon: Icons.gps_fixed, color: VColors.red, sub: '${skins.length} skin${skins.length == 1 ? '' : 's'} $words'),
          if (skins.isEmpty)
            ProfileEmpty(Icons.gps_fixed, 'No skins here', a.skins.isEmpty || b.skins.isEmpty ? 'One of you has no skins on your profile.' : 'Not one skin $words.')
          else
            strip(158, 214, [for (final x in skins.take(40)) ItemCard(x, line: PriceBook.instance.price(x) == null ? '' : vpLine(PriceBook.instance.price(x)!))]),
          const SizedBox(height: 20),
          DeckTitle('CARDS',
              icon: Icons.style_outlined,
              color: VColors.violet,
              sub: '${cards.length} card${cards.length == 1 ? '' : 's'} $words',
              trailing: marketReady(s) && u.isNotEmpty && widget.them['cards'] is Map && b.cards.isNotEmpty
                  ? OutlinedButton.icon(onPressed: () => openTradeOffer(context, u, b.cards, pfp: '${widget.them['pfp'] ?? ''}'), icon: const Icon(Icons.swap_horiz, size: 18), label: const Text('TRADE'))
                  : null),
          if (items.isEmpty)
            ProfileEmpty(Icons.style_outlined, 'No cards here', a.cards.isEmpty || b.cards.isEmpty ? 'One of you has no cards on your profile.' : 'Not one card $words.')
          else
            strip(204, 146, [for (final (i, it) in items.indexed) CollectCard(item: it, count: from[it.id] ?? 0, onTap: () => openCardViewer(context, items, i, counts: from, owner: tab == 'them' ? _name : '', who: tab == 'them' ? u : ''))]),
        ],
      ]);
    });
  }

  Widget _head(AppScope s, ProfileSum a, ProfileSum b) {
    final narrow = MediaQuery.sizeOf(context).width < 560, size = narrow ? 76.0 : 104.0;
    Widget who(String name, String user, String pfp, Color c, bool left) {
      final cross = left ? CrossAxisAlignment.start : CrossAxisAlignment.end;
      return Expanded(
        child: Column(crossAxisAlignment: cross, children: [
          collectorPic(s, pfp, size: size, border: c),
          const SizedBox(height: 9),
          FittedBox(fit: BoxFit.scaleDown, alignment: left ? Alignment.centerLeft : Alignment.centerRight, child: Text(name, maxLines: 1, style: VText.d(narrow ? 24 : 34, weight: FontWeight.w900, color: Colors.white))),
          if (user.isNotEmpty) Text('@$user', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, color: Colors.white70, weight: FontWeight.w600)),
        ]),
      );
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: ShapeDecoration(
        shape: cutShape(cut: 18, side: const BorderSide(color: VColors.line, width: 1.2)),
        gradient: LinearGradient(colors: [Color.alphaBlend(VColors.red.withValues(alpha: 0.34), const Color(0xFF10161D)), const Color(0xFF10161D), Color.alphaBlend(kThem.withValues(alpha: 0.30), const Color(0xFF10161D))]),
      ),
      child: Row(children: [
        who(valowishName(s), s.cloud.username, '${me!['pfp'] ?? ''}', VColors.red, true),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('VS', style: VText.d(narrow ? 28 : 40, weight: FontWeight.w900, color: Colors.white38))),
        who(_name, '${widget.them['username'] ?? ''}', '${widget.them['pfp'] ?? ''}', kThem, false),
      ]),
    );
  }
}

/// The other person's color, everywhere on this page.
const kThem = VColor(0xFF4FB8E8);

/// One number of both, the better one brighter, and how they share it.
class VersusRow extends StatelessWidget {
  const VersusRow(this.label, this.a, this.b, this.na, this.nb, {super.key, this.aIcon = '', this.bIcon = ''});
  final String label, a, b, aIcon, bIcon;
  final num na, nb;

  @override
  Widget build(BuildContext context) {
    final sum = na + nb, share = sum <= 0 ? 0.5 : (na / sum).clamp(0.04, 0.96).toDouble();
    Widget side(String t, String icon, bool best, Color c, bool left) {
      final text = Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: left ? Alignment.centerLeft : Alignment.centerRight, child: Text(t, maxLines: 1, style: VText.d(22, weight: FontWeight.w900, color: best ? c : VColors.text))));
      final pic = icon.isEmpty ? null : Padding(padding: EdgeInsets.only(left: left ? 0 : 8, right: left ? 8 : 0), child: webImage(icon, width: 30, height: 30));
      return Expanded(child: Row(mainAxisAlignment: left ? MainAxisAlignment.start : MainAxisAlignment.end, children: left ? [if (pic != null) pic, text] : [text, if (pic != null) pic]));
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Column(children: [
        Row(children: [
          side(a, aIcon, na > nb, VColors.red, true),
          Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(label, textAlign: TextAlign.center, style: VText.b(13, color: VColors.muted, weight: FontWeight.w700)))),
          side(b, bIcon, nb > na, kThem, false),
        ]),
        const SizedBox(height: 6),
        SizedBox(
          height: 5,
          child: Row(children: [
            Expanded(flex: (share * 1000).round(), child: ColoredBox(color: VColors.red.withValues(alpha: na >= nb ? 1 : 0.45), child: const SizedBox.expand())),
            const SizedBox(width: 3),
            Expanded(flex: ((1 - share) * 1000).round(), child: ColoredBox(color: kThem.withValues(alpha: nb >= na ? 1 : 0.45), child: const SizedBox.expand())),
          ]),
        ),
      ]),
    );
  }
}
