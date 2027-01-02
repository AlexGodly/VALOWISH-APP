// VALOWISH 45.0: pick cards in Admin, for a ban, a picture, a drop or a code.
// One search over VALORANT, every card game and every anime show, with filters,
// and what you picked always in view.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/anime_book.dart';
import '../data/card_book.dart';
import '../data/card_rules.dart';
import '../data/catalog.dart';
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt;
import 'card_shop.dart' show CollectCard, cardPic;
import 'premium_tabs.dart';
import 'profile_parts.dart';
import 'theme.dart';
import 'widgets.dart';

/// 35.0: the same picker for drops, codes, bans and pictures. [one]: a tap on a
/// card is the answer.
Future<List<String>?> pickPrizeItems(BuildContext context, String title, List<String> kinds, List<String> start, {bool one = false}) {
  final s = AppScope.of(context);
  for (final k in kinds) {
    if (!k.startsWith('tcg:')) s.catalog.ensure(k);
  }
  TcgBook.instance.loadIndexOnce();
  TcgBook.instance.ensureCards(start);
  return Navigator.of(context).push<List<String>>(MaterialPageRoute(builder: (_) => CardPicker(title: title, kinds: kinds, start: start, one: one)));
}

String pickKindLabel(String k) => switch (k) {
      'skins' => 'Skins',
      'buddies' => 'Buddies',
      'playercards' => 'Player cards',
      'sprays' => 'Sprays',
      'playertitles' => 'Titles',
      'flex' => 'Flex',
      '' => 'Everything',
      _ => tcgGame(tcgGameOf(k))?.name ?? k,
    };

/// A card found: a VALORANT item, or a place in a card game's list (made only
/// when it is on screen).
typedef _Hit = ({Item? item, TcgGame? game, int at});

const _worths = [('', 'Any worth', 0, 1 << 40), ('a', 'Under 1,000', 0, 999), ('b', '1,000 to 3,999', 1000, 3999), ('c', '4,000 to 7,999', 4000, 7999), ('d', '8,000 to 14,999', 8000, 14999), ('e', '15,000 or more', 15000, 1 << 40)];
const _tiers = ['Common', 'Uncommon', 'Rare', 'Very rare', 'Ultra rare', 'Secret'];
const _states = [('', 'Every card', Icons.style_outlined), ('picked', 'Picked', Icons.check_circle_outline), ('open', 'Not picked', Icons.radio_button_unchecked), ('banned', 'Banned', Icons.block), ('crop', 'Own picture', Icons.crop)];
const _sorts = [('name', 'Name'), ('high', 'Worth most'), ('low', 'Worth least'), ('game', 'Game')];

class CardPicker extends StatefulWidget {
  const CardPicker({super.key, required this.title, required this.kinds, required this.start, this.one = false});
  final String title;
  final List<String> kinds, start;
  final bool one;
  @override
  State<CardPicker> createState() => _CardPickerState();
}

class _CardPickerState extends State<CardPicker> {
  late final picked = [...widget.start];
  final text = TextEditingController();
  String q = '', kind = '', set = '', rarity = '', weapon = '', worth = '', state = '', sort = 'name';
  int tier = 0;
  Timer? _wait;
  bool _more = false;
  String _step = '';

  /// What the anime search found, for the words it was asked.
  (String, List<String>)? _anime;

  bool get _tcg => widget.kinds.any((k) => k.startsWith('tcg:'));
  bool get _val => widget.kinds.any((k) => !k.startsWith('tcg:'));

  /// Every card game that can be picked from, then every show.
  List<String> get _all => [...widget.kinds, if (_tcg && widget.kinds.length > 1) for (final g in TcgBook.instance.shows) 'tcg:${g.id}'];

  @override
  void dispose() {
    _wait?.cancel();
    _stop = true;
    text.dispose();
    super.dispose();
  }

  bool _stop = false;

  void _kind(String k) {
    setState(() {
      kind = k;
      set = rarity = weapon = '';
    });
    if (k.startsWith('tcg:')) {
      final g = tcgGameOf(k);
      isAnime(g) ? TcgBook.instance.whole(g) : TcgBook.instance.ensure(g);
    }
  }

  void _clear() => setState(() {
        set = rarity = weapon = worth = state = '';
        tier = 0;
      });

  int get _filters => [set, rarity, weapon, worth, state].where((x) => x.isNotEmpty).length + (tier > 0 ? 1 : 0);

  // ---------------------------------------------------------------- finding

  List<_Hit> _hits = const [];
  String _key = '';

  List<_Hit> _find(AppScope s) {
    final t = TcgBook.instance, here = [for (final k in _all) if (k.startsWith('tcg:') && t.loaded(tcgGameOf(k))) k];
    final key = [q, kind, set, rarity, weapon, worth, state, sort, tier, state == 'picked' || state == 'open' ? picked.join(',') : '', here.length, for (final k in kind.isEmpty ? here : [kind]) t.games[tcgGameOf(k)]?.length ?? 0, for (final k in widget.kinds) if (!k.startsWith('tcg:')) s.catalog.kind(k).length, CardRules.instance.version, _anime?.$1].join('|');
    if (key == _key) return _hits;
    _key = key;
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList(), w = _worths.firstWhere((x) => x.$1 == worth), chosen = picked.toSet();
    bool named(String name) {
      if (words.isEmpty) return true;
      final n = name.toLowerCase();
      return words.every(n.contains);
    }

    bool kept(String id) => switch (state) { 'picked' => chosen.contains(id), 'open' => !chosen.contains(id), 'banned' => CardRules.instance.banned(id), 'crop' => CardRules.instance.crop(id) != null, _ => true };
    final out = <(int, String, _Hit)>[];
    for (final k in kind.isEmpty ? [...widget.kinds.where((k) => !k.startsWith('tcg:')), ...here] : [kind]) {
      if (!k.startsWith('tcg:')) {
        if (tier > 0) continue;
        for (final x in s.catalog.kind(k)) {
          if (!collectible(x) || !kept(x.id) || (weapon.isNotEmpty && x.weapon != weapon) || (rarity.isNotEmpty && cardRarity(x) != rarity)) continue;
          if (!named('${x.name} ${x.weapon}')) continue;
          final v = worth.isEmpty && sort != 'high' && sort != 'low' ? 0 : baseCardPrice(s.data, x);
          if (worth.isNotEmpty && (v < w.$3 || v > w.$4)) continue;
          out.add((v, x.name, (item: x, game: null, at: 0)));
        }
        continue;
      }
      final g = t.games[tcgGameOf(k)];
      if (g == null) continue;
      // The name of the game itself counts too: "naruto sasuke".
      final own = g.info.name.toLowerCase();
      for (var i = 0; i < g.length; i++) {
        final v = kTcgTierCoins[g.tierAt(i)] ?? 450;
        if ((tier > 0 && g.tierAt(i) != tier) || (worth.isNotEmpty && (v < w.$3 || v > w.$4)) || !g.pictured(i)) continue;
        if (set.isNotEmpty && g.setAt(i) != set || rarity.isNotEmpty && g.rarityAt(i) != rarity) continue;
        final name = g.nameAt(i);
        if (words.isNotEmpty) {
          final n = name.toLowerCase();
          if (!words.every((x) => n.contains(x) || own.contains(x) || g.idAt(i).toLowerCase().endsWith(x)) || !words.any((x) => n.contains(x) || g.idAt(i).toLowerCase().endsWith(x)) && kind.isEmpty && !words.every(own.contains)) continue;
        }
        if (state.isNotEmpty && !kept(g.idAt(i))) continue;
        out.add((v, name, (item: null, game: g, at: i)));
      }
    }
    // By name, with the ones that start with the words first.
    final first = words.isEmpty ? '' : words.first;
    int close(String n) => first.isEmpty || n.toLowerCase().startsWith(first) ? 0 : 1;
    if (sort == 'high') {
      out.sort((a, b) => b.$1 != a.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2));
    } else if (sort == 'low') {
      out.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    } else if (sort == 'name' && out.length < 60000) {
      out.sort((a, b) => close(a.$2) != close(b.$2) ? close(a.$2) - close(b.$2) : a.$2.compareTo(b.$2));
    }
    return _hits = [for (final x in out) x.$3];
  }

  String _id(_Hit h) => h.item?.id ?? h.game!.idAt(h.at);
  Item _item(_Hit h) => h.item ?? h.game!.make(h.at);

  List<String> get _missing => [for (final k in widget.kinds) if (k.startsWith('tcg:') && !TcgBook.instance.loaded(tcgGameOf(k)) && !TcgBook.instance.failed.contains(tcgGameOf(k))) tcgGameOf(k)];

  /// The lists that aren't on this device yet, one after the other, and the
  /// characters of every show.
  Future<void> _everywhere() async {
    final asked = q.trim();
    setState(() => _more = true);
    if (asked.length > 1 && widget.kinds.length > 1) {
      setState(() => _step = 'Asking AniList for "$asked"');
      try {
        _anime = (asked, await TcgBook.instance.findAnime(asked));
      } catch (_) {}
    }
    final l = _missing;
    for (final (i, g) in l.indexed) {
      if (_stop || !mounted) return;
      setState(() => _step = 'Card game ${i + 1} of ${l.length}: ${tcgGame(g)?.name ?? g}');
      await TcgBook.instance.bring(g);
    }
    if (mounted) setState(() => _more = false);
  }

  void _tap(String id) {
    if (widget.one) return Navigator.pop(context, [id]);
    setState(() => picked.contains(id) ? picked.remove(id) : picked.add(id));
  }

  // ---------------------------------------------------------------- choosing from a long list

  Future<String?> _choose(String title, List<(String, String, String)> l, String now) => showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _Choices(title: title, all: l, now: now),
      );

  Future<void> _pickKind() async {
    final t = TcgBook.instance;
    final v = await _choose('Where to look', [
      ('', 'Everything', _tcg && _val ? 'VALORANT, card games and anime' : ''),
      for (final k in _all) (k, pickKindLabel(k), !k.startsWith('tcg:') ? 'VALORANT' : isAnime(tcgGameOf(k)) ? 'Anime' : switch (t.count(tcgGameOf(k))) { 0 => 'Card game', final n => 'Card game, ${fmt(n)} cards' }),
    ], kind);
    if (v != null) _kind(v);
  }

  Widget _row(String label, String value, VoidCallback onTap, {VoidCallback? onClear}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: VColors.panel2,
          shape: cutShape(cut: 8, side: BorderSide(color: onClear == null ? VColors.line : VColors.red)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 8, onClear == null ? 12 : 0, 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, style: VText.b(12, color: VColors.muted)),
                    Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w800)),
                  ]),
                ),
                if (onClear == null) const Icon(Icons.unfold_more, size: 20, color: VColors.muted) else IconButton(tooltip: 'Any', onPressed: onClear, icon: const Icon(Icons.close, size: 19)),
              ]),
            ),
          ),
        ),
      );

  Widget _chips<T>(String title, List<(T, String)> l, T now, ValueChanged<T> f) => Padding(
        padding: const EdgeInsets.only(bottom: 14, top: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: VText.b(13, weight: FontWeight.w800, color: VColors.muted)),
          const SizedBox(height: 7),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final x in l) PremiumChip(label: Text(x.$2), selected: now == x.$1, onSelected: (_) => f(x.$1))]),
        ]),
      );

  /// The filters, beside the cards or in a sheet. [set2]: also draws the sheet.
  List<Widget> _panel(AppScope s, void Function(VoidCallback) set2) {
    final g = kind.startsWith('tcg:') ? TcgBook.instance.games[tcgGameOf(kind)] : null;
    final skins = kind == 'skins' ? s.catalog.kind('skins').where(collectible).toList() : const <Item>[];
    final sets = g == null ? const <String>[] : ({for (final x in g.sets) if (x.isNotEmpty) x}.toList()..sort());
    return [
      if (_all.length > 1) _row('Where to look', pickKindLabel(kind), () async {
        await _pickKind();
        set2(() {});
      }, onClear: kind.isEmpty ? null : () => set2(() => _kind(''))),
      if (sets.length > 1) _row('Set', set.isEmpty ? 'Any of ${fmt(sets.length)}' : set, () async {
        final v = await _choose('Set', [('', 'Any set', ''), for (final x in sets) (x, x, '')], set);
        if (v != null) set2(() => set = v);
      }, onClear: set.isEmpty ? null : () => set2(() => set = '')),
      if (skins.isNotEmpty) _row('Weapon', weapon.isEmpty ? 'Any weapon' : weapon, () async {
        final v = await _choose('Weapon', [('', 'Any weapon', ''), for (final x in {for (final x in skins) x.weapon}.toList()..sort()) (x, x, '')], weapon);
        if (v != null) set2(() => weapon = v);
      }, onClear: weapon.isEmpty ? null : () => set2(() => weapon = '')),
      if (g != null && g.rarityNames.length > 1)
        _row('Rarity', rarity.isEmpty ? 'Any of ${g.rarityNames.length}' : rarity, () async {
          final v = await _choose('Rarity', [('', 'Any rarity', ''), for (final x in {for (var i = 0; i < g.length; i++) g.rarityAt(i)}) (x, x, '')], rarity);
          if (v != null) set2(() => rarity = v);
        }, onClear: rarity.isEmpty ? null : () => set2(() => rarity = '')),
      if (skins.isNotEmpty) _chips('Edition', [('', 'Any'), for (final x in {for (final x in skins) cardRarity(x)}.toList()..sort()) (x, x)], rarity, (v) => set2(() => rarity = v)),
      if (_tcg && (kind.isEmpty || kind.startsWith('tcg:'))) _chips('How rare', [(0, 'Any'), for (final (i, x) in _tiers.indexed) (i + 1, x)], tier, (v) => set2(() => tier = v)),
      _chips('Worth in WishCoins', [for (final x in _worths) (x.$1, x.$2)], worth, (v) => set2(() => worth = v)),
      _chips('Show', [for (final x in _states) if (!widget.one || (x.$1 != 'picked' && x.$1 != 'open')) (x.$1, x.$2)], state, (v) => set2(() => state = v)),
      _chips('Order', [for (final x in _sorts) x], sort, (v) => set2(() => sort = v)),
      if (_filters > 0) OutlinedButton.icon(onPressed: () => set2(_clear), icon: const Icon(Icons.filter_alt_off_outlined, size: 18), label: const Text('Clear the filters')),
    ];
  }

  void _sheet(AppScope s) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => StatefulBuilder(
          builder: (c, set2) => FractionallySizedBox(
            heightFactor: 0.86,
            child: ListenableBuilder(
              listenable: TcgBook.instance,
              builder: (_, __) => Column(children: [
                Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(18, 18, 18, 10), children: [
                  Text('Filters', style: VText.d(22, weight: FontWeight.w900)),
                  const SizedBox(height: 12),
                  ..._panel(s, (f) {
                    setState(f);
                    set2(() {});
                  }),
                ])),
                Padding(padding: const EdgeInsets.fromLTRB(18, 6, 18, 16), child: SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(c), child: Text('Show ${fmt(_find(s).length)} cards')))),
              ]),
            ),
          ),
        ),
      );

  // ---------------------------------------------------------------- the page

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), wide = MediaQuery.sizeOf(context).width >= 900;
    return ListenableBuilder(
      listenable: Listenable.merge([s.catalog, TcgBook.instance, CardRules.instance]),
      builder: (context, _) {
        final l = _find(s), t = TcgBook.instance, g = tcgGameOf(kind);
        final loading = g.isNotEmpty && !t.loaded(g) && !t.failed.contains(g);
        final missing = kind.isEmpty ? _missing.length : 0;
        final chosen = picked.toSet();
        final search = TextField(
          controller: text,
          autofocus: wide,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: kind.isEmpty ? 'Name, weapon, card game or card number' : 'Search ${pickKindLabel(kind)}',
            suffixIcon: text.text.isEmpty ? null : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: () => setState(() => text.text = q = '')),
          ),
          onChanged: (v) {
            _wait?.cancel();
            _wait = Timer(const Duration(milliseconds: 220), () {
              if (mounted) setState(() => q = v.trim());
            });
          },
        );
        final cards = CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                search,
                const SizedBox(height: 10),
                // The places people look most, one tap away.
                SizedBox(
                  height: 40,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    if (!wide) ...[
                      OutlinedButton.icon(onPressed: () => _sheet(s), icon: const Icon(Icons.tune, size: 18), label: Text(_filters == 0 ? 'Filters' : 'Filters ($_filters)')),
                      const SizedBox(width: 8),
                    ],
                    for (final k in ['', if (kind.startsWith('tcg:')) kind, ...widget.kinds.where((k) => !k.startsWith('tcg:'))])
                      Padding(padding: const EdgeInsets.only(right: 6), child: PremiumChip(label: Text(pickKindLabel(k)), selected: kind == k, onSelected: (_) => _kind(k))),
                    if (_tcg) PremiumChip(label: const Text('Pick a card game or show'), selected: false, avatar: const Icon(Icons.style_outlined, size: 17), onSelected: (_) => _pickKind()),
                  ]),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: Text(loading ? 'Getting the cards' : '${fmt(l.length)} card${l.length == 1 ? '' : 's'}${kind.isEmpty && missing > 0 ? ' on this device' : ''}', style: VText.b(14, weight: FontWeight.w800))),
                  if (!widget.one && l.isNotEmpty && l.length <= 250 && (q.isNotEmpty || _filters > 0 || kind.isNotEmpty))
                    TextButton(
                      onPressed: () => setState(() {
                        final ids = [for (final h in l) _id(h)];
                        ids.every(chosen.contains) ? picked.removeWhere(ids.toSet().contains) : picked.addAll(ids.where((x) => !chosen.contains(x)));
                      }),
                      child: Text(l.every((h) => chosen.contains(_id(h))) ? 'Take all ${l.length} out' : 'Pick all ${l.length}'),
                    ),
                ]),
                if (_more)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4)), const SizedBox(width: 10), Expanded(child: Text(_step, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)))]))
                else if (kind.isEmpty && _tcg && (missing > 0 || (q.length > 1 && _anime?.$1 != q)))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(children: [
                      Expanded(child: Text(missing > 0 ? '$missing card game${missing == 1 ? ' isn\'t' : 's aren\'t'} on this device yet' : 'Shows you never opened aren\'t searched yet', style: VText.b(13, color: VColors.muted))),
                      OutlinedButton.icon(onPressed: _everywhere, icon: const Icon(Icons.travel_explore, size: 18), label: const Text('Search them too')),
                    ]),
                  ),
                const SizedBox(height: 10),
              ]),
            ),
          ),
          if (loading)
            const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
          else if (l.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: g.isNotEmpty && t.failed.contains(g)
                    ? ProfileEmpty(Icons.cloud_off_outlined, 'These cards couldn\'t be loaded', 'Check your connection, then pick it again.')
                    : ProfileEmpty(Icons.search_off, 'No card fits', _filters > 0 ? 'Clear a filter, or look in another card game.' : 'Try fewer letters, or look in another card game.'),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 160, childAspectRatio: 0.7, mainAxisSpacing: 10, crossAxisSpacing: 10),
                delegate: SliverChildBuilderDelegate((c, i) {
                  final it = _item(l[i]), on = chosen.contains(it.id), ban = CardRules.instance.banned(it.id);
                  return Stack(children: [
                    Positioned.fill(child: CollectCard(item: it, menu: false, onTap: () => _tap(it.id))),
                    if (on) Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: ShapeDecoration(color: VColors.green.withValues(alpha: 0.14), shape: cutShape(cut: 10, side: const BorderSide(color: VColors.green, width: 2.4)))))),
                    if (on) const Positioned(top: 7, right: 7, child: IgnorePointer(child: CircleAvatar(radius: 13, backgroundColor: VColors.green, child: Icon(Icons.check, size: 17, color: Colors.black)))),
                    if (ban)
                      Positioned(
                        top: 7,
                        left: 7,
                        child: IgnorePointer(child: Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: ShapeDecoration(color: VColors.red, shape: cutShape(cut: 5)), child: Text('Banned', style: VText.b(12, weight: FontWeight.w800, color: Colors.white)))),
                      ),
                  ]);
                }, childCount: l.length),
              ),
            ),
        ]);
        return Scaffold(
          appBar: AppBar(title: Text(widget.title), actions: [if (!widget.one && picked.isNotEmpty) TextButton(onPressed: () => setState(picked.clear), child: const Text('Take all out'))]),
          body: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SizedBox(width: 300, child: DecoratedBox(decoration: const BoxDecoration(border: Border(right: BorderSide(color: VColors.line))), child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: _panel(s, setState)))),
                  Expanded(child: cards),
                ])
              : cards,
          bottomNavigationBar: widget.one ? null : _tray(s),
        );
      },
    );
  }

  /// What is picked, at the bottom: a tap takes a card out.
  Widget _tray(AppScope s) => DecoratedBox(
        decoration: const BoxDecoration(color: VColors.panel, border: Border(top: BorderSide(color: VColors.lineHi))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(children: [
              Expanded(
                child: picked.isEmpty
                    ? Text('Tap cards to pick them', style: VText.b(14, color: VColors.muted))
                    : SizedBox(
                        height: 60,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          reverse: false,
                          itemCount: picked.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 6),
                          itemBuilder: (_, i) {
                            // The last one picked first.
                            final id = picked[picked.length - 1 - i], it = cardItem(s.catalog, id);
                            return Tooltip(
                              message: '${it.name}: take it out',
                              child: InkWell(
                                onTap: () => setState(() => picked.remove(id)),
                                child: Container(
                                  width: 46,
                                  clipBehavior: Clip.antiAlias,
                                  decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 6, side: const BorderSide(color: VColors.lineHi))),
                                  child: it.icon.isEmpty && it.small.isEmpty ? Center(child: Text(it.name.characters.take(2).toString(), style: VText.b(13, weight: FontWeight.w800))) : cardPic(it.small.isNotEmpty ? it.small : it.icon),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              FilledButton(onPressed: () => Navigator.pop(context, picked), child: Text(picked.isEmpty ? 'Done' : 'Done (${picked.length})')),
            ]),
          ),
        ),
      );
}

/// A long list with a search.
class _Choices extends StatefulWidget {
  const _Choices({required this.title, required this.all, required this.now});
  final String title, now;
  final List<(String, String, String)> all;
  @override
  State<_Choices> createState() => _ChoicesState();
}

class _ChoicesState extends State<_Choices> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final ql = q.toLowerCase(), l = [for (final x in widget.all) if (ql.isEmpty || x.$2.toLowerCase().contains(ql)) x];
    return FractionallySizedBox(
      heightFactor: math.min(0.86, 0.3 + widget.all.length * 0.06),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.title, style: VText.d(22, weight: FontWeight.w900)),
          if (widget.all.length > 8) ...[
            const SizedBox(height: 10),
            TextField(autofocus: MediaQuery.sizeOf(context).width >= 900, decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Search ${fmt(widget.all.length - 1)}'), onChanged: (v) => setState(() => q = v)),
          ],
          const SizedBox(height: 8),
          Expanded(
            child: l.isEmpty
                ? const Center(child: EmptyPlate('Nothing has that name.'))
                : ListView.builder(
                    itemCount: l.length,
                    itemBuilder: (c, i) => ListTile(
                      dense: true,
                      selected: l[i].$1 == widget.now,
                      title: Text(l[i].$2, style: VText.b(15, weight: FontWeight.w700)),
                      subtitle: l[i].$3.isEmpty ? null : Text(l[i].$3, style: VText.b(12.5, color: VColors.muted)),
                      trailing: l[i].$1 == widget.now ? const Icon(Icons.check, color: VColors.red) : null,
                      onTap: () => Navigator.pop(c, l[i].$1),
                    ),
                  ),
          ),
        ]),
      ),
    );
  }
}
