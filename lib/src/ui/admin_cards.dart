// VALOWISH 43.0, Admin: special drops, banned cards and card pictures, and
// VALOWISH's own card games. Everything is small text in one table; pictures
// are links, nothing is uploaded.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/card_rules.dart';
import '../data/catalog.dart' show Item;
import '../data/json_util.dart';
import '../data/monthly_packs.dart';
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt, uid;
import 'admin_picker.dart' show pickPrizeItems;
import 'admin_screen.dart' show AppSettings;
import 'card_deck.dart' show DeckTitle;
import 'card_shape.dart';
import 'card_shop.dart' show CoinAmount, CollectCard;
import 'made_card.dart';
import 'market_cards.dart' show CardThumb;
import 'net_image.dart';
import 'pack_rip.dart' show PackDetailScreen, PackCardFace;
import 'premium_tabs.dart';
import 'profile_parts.dart' show ProfileEmpty;
import 'theme.dart';
import 'widgets.dart';

String _err(Object e) => e is PostgrestException ? e.message : 'That didn\'t go through. Check your connection and try again.';

/// Every card there is, VALORANT first.
List<String> _everyKind() => ['skins', ...kAccessoryKinds, for (final g in kTcgGames) 'tcg:${g.id}'];

/// Saves one entry for everyone ([body] null: takes it away).
Future<bool> _put(BuildContext context, String kind, String id, Map? body, {String done = 'Saved for every player'}) async {
  try {
    await Supabase.instance.client.rpc('vw_admin_content_save', params: {'k': kind, 'i': id, 'b': body});
    await AppSettings.instance.load(force: true);
    await CardRules.instance.load(AppSettings.instance.values['content'] ?? '', force: true);
    if (context.mounted) toast(context, done);
    return true;
  } catch (e) {
    if (context.mounted) toast(context, _err(e));
    return false;
  }
}

Widget _pad(List<Widget> children) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: children);

/// A text or number field that keeps its own words.
class _Field extends StatefulWidget {
  const _Field({super.key, required this.label, required this.value, required this.onChanged, this.hint = '', this.digits = false, this.lines = 1, this.max = 200});
  final String label, value, hint;
  final bool digits;
  final int lines, max;
  final ValueChanged<String> onChanged;
  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  late final c = TextEditingController(text: widget.value);
  @override
  void didUpdateWidget(_Field old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && widget.value != c.text) c.text = widget.value;
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: c,
        minLines: widget.lines,
        maxLines: widget.lines,
        keyboardType: widget.digits ? const TextInputType.numberWithOptions(decimal: true) : null,
        inputFormatters: [if (widget.digits) FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')), LengthLimitingTextInputFormatter(widget.max)],
        onChanged: widget.onChanged,
        decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, floatingLabelBehavior: FloatingLabelBehavior.always),
      );
}

// ---------------------------------------------------------------- special drops

const _kinds = [('pack', 'Pack', Icons.inventory_2_outlined), ('single', 'Single', Icons.style_outlined), ('case', 'Case', Icons.work_outline), ('crate', 'Crate', Icons.inventory_outlined), ('jackpot', 'Jackpot', Icons.casino_outlined)];

/// The rarities a card of a drop can have: its name, the tier that decides its
/// colour and sound, and how likely it is to start with.
const _rarities = [('Common', 12, 100.0), ('Uncommon', 9, 40.0), ('Rare', 6, 12.0), ('Ultra rare', 4, 4.0), ('Legendary', 3, 1.5), ('Secret', 2, 0.5), ('Mythic', 1, 0.1)];

class SpecialDropsAdmin extends StatelessWidget {
  const SpecialDropsAdmin({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([CardRules.instance, TcgBook.instance]),
        builder: (context, _) {
          final l = [...CardRules.instance.drops]..sort((a, b) => (a.live ? 0 : a.soon ? 1 : 2).compareTo(b.live ? 0 : b.soon ? 1 : 2));
          return _pad([
            DeckTitle('SPECIAL DROPS',
                icon: Icons.auto_awesome,
                color: VColors.violet,
                sub: 'Your own packs, cases and crates in the shop, as many as you like at once',
                trailing: FilledButton.icon(onPressed: () => _edit(context, null), icon: const Icon(Icons.add, size: 19), label: const Text('NEW DROP'))),
            if (l.isEmpty) const ProfileEmpty(Icons.auto_awesome, 'No special drops yet', 'Make one: pick its cards, how rare each is, the price and when it starts.'),
            for (final x in l) Padding(padding: const EdgeInsets.only(bottom: 10), child: _row(context, x)),
          ]);
        },
      );

  void _edit(BuildContext context, SpecialDrop? x) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _DropEditor(x)));

  Widget _row(BuildContext context, SpecialDrop x) {
    final state = x.off ? ('Off', VColors.muted) : x.live ? ('On now', VColors.green) : x.soon ? ('Starts ${_date(x.start!)}', VColors.amber) : ('Over', VColors.muted);
    return Panel(
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(x.name, style: VText.d(19, weight: FontWeight.w900)),
            Text('${x.cards.length} cards, ${x.price == 0 ? 'free' : '${fmt(x.price)} WishCoins'}${x.end == null ? '' : ', until ${_date(x.end!)}'}', style: VText.b(13, color: VColors.muted)),
            Text(state.$1, style: VText.b(13, weight: FontWeight.w800, color: state.$2)),
          ]),
        ),
        IconButton(tooltip: x.off ? 'Turn it on' : 'Turn it off', onPressed: () => _put(context, 'drop', x.id, {...x.body, 'off': !x.off}, done: x.off ? 'It is on for every player' : 'It is off for every player'), icon: Icon(x.off ? Icons.visibility_off_outlined : Icons.visibility_outlined)),
        IconButton(tooltip: 'Edit', onPressed: () => _edit(context, x), icon: const Icon(Icons.edit_outlined)),
        IconButton(
            tooltip: 'Delete',
            onPressed: () async {
              if (await confirm(context, title: 'Delete ${x.name.toUpperCase()}?', message: 'It leaves the shop for everyone. Cards people got from it stay theirs.', ok: 'DELETE', danger: true) && context.mounted) {
                await _put(context, 'drop', x.id, null, done: 'Deleted');
              }
            },
            icon: const Icon(Icons.delete_outline)),
      ]),
    );
  }
}

String _date(DateTime t) {
  final l = t.toLocal();
  return '${l.day}/${l.month}/${l.year} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

class _DropEditor extends StatefulWidget {
  const _DropEditor(this.old);
  final SpecialDrop? old;
  @override
  State<_DropEditor> createState() => _DropEditorState();
}

class _DropEditorState extends State<_DropEditor> {
  late final Map<String, dynamic> b = {'kind': 'pack', 'per': 5, 'price': 50000, 'dupes': true, 'tokens': true, 'limit': 0, ...?widget.old?.body.cast<String, dynamic>()};
  late final List<Map<String, dynamic>> cards = [for (final c in SpecialDrop('', b).cards) {'id': c.id, 'w': c.weight, 't': c.tier}];
  late final String id = widget.old?.id ?? uid();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    TcgBook.instance.ensureCards([for (final c in cards) '${c['id']}']);
    TcgBook.instance.ensureMix();
  }

  void _set(String k, Object? v) => setState(() => b[k] = v);
  Map<String, dynamic> get _body => {...b, 'cards': cards};

  Future<void> _pick() async {
    final r = await pickPrizeItems(context, 'CARDS IN THE DROP', _everyKind(), [for (final c in cards) '${c['id']}']);
    if (r == null || !mounted) return;
    if (r.length > 250) return toast(context, 'A drop holds 250 cards at most.');
    setState(() {
      final had = {for (final c in cards) '${c['id']}': c};
      cards
        ..clear()
        ..addAll([for (final x in r) had[x] ?? _line(x)]);
    });
  }

  /// A new line, with a rarity that fits how dear the card is.
  Map<String, dynamic> _line(String id) {
    final s = AppScope.of(context), v = baseCardPrice(s.data, cardItem(s.catalog, id));
    final k = v >= 12000 ? 6 : v >= 7000 ? 5 : v >= 3900 ? 4 : v >= 2400 ? 3 : v >= 1700 ? 2 : v >= 900 ? 1 : 0;
    return {'id': id, 'w': _rarities[k].$3, 't': _rarities[k].$2};
  }

  /// Random cards from every card game.
  void _random(int n) {
    final r = math.Random(), games = TcgBook.instance.mix.values.toList(), have = {for (final c in cards) '${c['id']}'};
    if (games.isEmpty) return toast(context, 'The card games are still loading.');
    setState(() {
      for (var t = 0; t < n * 6 && n > 0 && cards.length < 250; t++) {
        final g = games[r.nextInt(games.length)];
        if (g.dealt.isEmpty) continue;
        final x = g.idAt(g.dealt[r.nextInt(g.dealt.length)]);
        if (!have.add(x)) continue;
        cards.add(_line(x));
        n--;
      }
    });
  }

  Future<DateTime?> _when(DateTime? from) async {
    final now = DateTime.now(), at = from?.toLocal() ?? now;
    final d = await showDatePicker(context: context, firstDate: DateTime(now.year, now.month, now.day), lastDate: DateTime(now.year + 2), initialDate: at.isBefore(now) ? now : at);
    if (d == null || !mounted) return null;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(at));
    return t == null ? null : DateTime(d.year, d.month, d.day, t.hour, t.minute).toUtc();
  }

  Future<void> _save() async {
    final x = SpecialDrop(id, _body);
    final no = '${b['name'] ?? ''}'.trim().isEmpty
        ? 'Give the drop a name.'
        : cards.isEmpty
            ? 'Pick the cards of the drop.'
            : !x.duplicates && cards.length < x.per
                ? 'Without duplicates it needs at least ${x.per} cards.'
                : x.end != null && x.start != null && !x.end!.isAfter(x.start!)
                    ? 'It has to end after it starts.'
                    : '';
    if (no.isNotEmpty) return toast(context, no);
    setState(() => busy = true);
    final ok = await _put(context, 'drop', id, _body, done: x.soon ? 'It starts ${_date(x.start!)}' : 'It is in the shop for every player');
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final x = SpecialDrop(id, _body), total = cards.fold<double>(0, (a, c) => a + ((c['w'] as num?) ?? 0).toDouble());
    const gap = SizedBox(height: 14);
    Widget date(String k, String none, String pick) => Row(children: [
          Expanded(child: Text(b[k] == null ? none : _date(DateTime.parse('${b[k]}')), style: VText.b(15, weight: FontWeight.w800))),
          if (b[k] != null) TextButton(onPressed: () => _set(k, null), child: Text(k == 'start' ? 'Start now' : 'No end')),
          OutlinedButton.icon(
              onPressed: () async {
                final t = await _when(b[k] == null ? null : DateTime.parse('${b[k]}'));
                if (t != null) _set(k, t.toIso8601String());
              },
              icon: const Icon(Icons.event, size: 18),
              label: Text(pick)),
        ]);
    return Scaffold(
      appBar: AppBar(title: Text(widget.old == null ? 'NEW DROP' : 'EDIT DROP'), actions: [
        TextButton(
            onPressed: cards.isEmpty
                ? null
                : () {
                    final p = dropPack(x);
                    if (p != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => PackDetailScreen(pack: p)));
                  },
            child: const Text('PREVIEW')),
      ]),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: const BoxDecoration(color: VColors.panel, border: Border(top: BorderSide(color: VColors.line))),
        child: SafeArea(top: false, child: SizedBox(height: 50, child: FilledButton.icon(onPressed: busy ? null : _save, icon: const Icon(Icons.save_outlined), label: const Text('SAVE FOR EVERYONE')))),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([TcgBook.instance, s.catalog]),
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: _pad([
              _Field(label: 'Name', value: '${b['name'] ?? ''}', hint: 'Winter legends', max: 40, onChanged: (v) => b['name'] = v),
              gap,
              _Field(label: 'A line about it', value: '${b['about'] ?? ''}', max: 160, lines: 2, onChanged: (v) => b['about'] = v),
              gap,
              Text('What kind', style: VText.b(14, weight: FontWeight.w800)),
              const SizedBox(height: 7),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (k, t, i) in _kinds) PremiumChip(avatar: Icon(i, size: 17), showCheckmark: false, label: Text(t), selected: b['kind'] == k, onSelected: (_) => _set('kind', k)),
              ]),
              gap,
              Row(children: [
                Expanded(child: _Field(label: 'Price in WishCoins (0: free)', value: '${b['price'] ?? 0}', digits: true, max: 9, onChanged: (v) => _set('price', int.tryParse(v) ?? 0))),
                if (b['kind'] == 'pack') ...[
                  const SizedBox(width: 12),
                  Expanded(child: _Field(label: 'Cards in each (1 to 10)', value: '${b['per'] ?? 5}', digits: true, max: 2, onChanged: (v) => _set('per', (int.tryParse(v) ?? 5).clamp(1, 10)))),
                ],
                const SizedBox(width: 12),
                Expanded(child: _Field(label: 'Openings each player (0: no limit)', value: '${b['limit'] ?? 0}', digits: true, max: 5, onChanged: (v) => _set('limit', int.tryParse(v) ?? 0))),
              ]),
              gap,
              _Field(label: 'Picture (a direct link, optional)', value: '${b['pic'] ?? ''}', hint: 'https://…', max: 500, onChanged: (v) => _set('pic', v.trim())),
              if ('${b['pic'] ?? ''}'.startsWith('http')) Padding(padding: const EdgeInsets.only(top: 10), child: SizedBox(height: 150, child: webImage('${b['pic']}', fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Muted('This link doesn\'t open as a picture.')))),
              gap,
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Starts', style: VText.b(13, color: VColors.muted)),
                  date('start', 'As soon as you save', 'PICK A DATE'),
                  const SizedBox(height: 10),
                  Text('Ends', style: VText.b(13, color: VColors.muted)),
                  date('end', 'Stays until you end it', 'PICK A DATE'),
                ]),
              ),
              const SizedBox(height: 6),
              SwitchListTile(contentPadding: EdgeInsets.zero, value: b['dupes'] != false, onChanged: (v) => _set('dupes', v), title: const Text('Duplicates'), subtitle: const Text('Off: players only get cards they don\'t have yet, and the drop says so.')),
              SwitchListTile(contentPadding: EdgeInsets.zero, value: b['tokens'] != false, onChanged: (v) => _set('tokens', v), title: const Text('Tokens'), subtitle: const Text('Luck, keys, tickets and Free Tokens work on it.')),
              const SizedBox(height: 14),
              DeckTitle('ITS CARDS',
                  icon: Icons.style_outlined,
                  color: VColors.gold,
                  sub: '${cards.length} card${cards.length == 1 ? '' : 's'}. The rarity decides the odds, and you can type your own',
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    PopupMenuButton<int>(tooltip: 'Add random cards', icon: const Icon(Icons.shuffle), onSelected: _random, itemBuilder: (_) => [for (final n in const [5, 10, 25, 50]) PopupMenuItem(value: n, child: Text('Add $n random cards'))]),
                    OutlinedButton.icon(onPressed: _pick, icon: const Icon(Icons.add, size: 18), label: const Text('CARDS')),
                  ])),
              for (final c in cards) _card(s, c, total),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _card(AppScope s, Map<String, dynamic> c, double total) {
    final it = cardItem(s.catalog, '${c['id']}'), w = ((c['w'] as num?) ?? 0).toDouble(), share = total <= 0 ? 0.0 : w / total * 100;
    final now = _rarities.where((r) => r.$2 == c['t']).firstOrNull ?? _rarities.first;
    return Padding(
      key: ValueKey('line ${c['id']}'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
        child: Row(children: [
          CardThumb(it, width: 48),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(16, weight: FontWeight.w800)),
              const SizedBox(height: 6),
              Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                DropdownButton<String>(
                  value: now.$1,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  items: [for (final r in _rarities) DropdownMenuItem(value: r.$1, child: Text(r.$1, style: VText.b(13.5, weight: FontWeight.w800, color: Color(rarityForTier(r.$2).color))))],
                  onChanged: (v) => setState(() {
                    final r = _rarities.firstWhere((r) => r.$1 == v);
                    c['t'] = r.$2;
                    c['w'] = r.$3;
                  }),
                ),
                SizedBox(width: 96, child: _Field(label: 'Weight', value: w == w.roundToDouble() ? '${w.round()}' : '$w', digits: true, max: 8, onChanged: (v) => setState(() => c['w'] = double.tryParse(v) ?? 0))),
                Text('${share.toStringAsFixed(share >= 1 ? 1 : 3)}%', style: VText.b(13.5, weight: FontWeight.w800, color: VColors.gold)),
              ]),
            ]),
          ),
          IconButton(tooltip: 'Take it out', onPressed: () => setState(() => cards.remove(c)), icon: const Icon(Icons.close, size: 20, color: VColors.muted)),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- bans and pictures

class CardRulesAdmin extends StatefulWidget {
  const CardRulesAdmin({super.key});
  @override
  State<CardRulesAdmin> createState() => _CardRulesAdminState();
}

class _CardRulesAdminState extends State<CardRulesAdmin> {
  String view = 'ban';
  bool busy = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([CardRules.instance, TcgBook.instance]),
        builder: (context, _) {
          final s = AppScope.of(context), rules = CardRules.instance;
          final ids = view == 'ban' ? rules.bannedCards.toList() : rules.cropped;
          TcgBook.instance.ensureCards(ids);
          return _pad([
            Wrap(spacing: 8, children: [
              for (final (k, t, n) in [('ban', 'Banned cards', rules.bannedCards.length), ('crop', 'Pictures', rules.cropped.length)]) PremiumChip(showCheckmark: false, label: Text('$t $n'), selected: view == k, onSelected: (_) => setState(() => view = k)),
            ]),
            const SizedBox(height: 14),
            DeckTitle(view == 'ban' ? 'BANNED CARDS' : 'CARD PICTURES',
                icon: view == 'ban' ? Icons.block : Icons.crop,
                color: view == 'ban' ? VColors.red : VColors.violet,
                sub: view == 'ban' ? 'They leave the shop and every collection. Owners get what they are worth' : 'Choose what part of a card\'s picture shows, for everyone',
                trailing: FilledButton.icon(onPressed: busy ? null : () => _add(s), icon: const Icon(Icons.add, size: 19), label: Text(view == 'ban' ? 'BAN CARDS' : 'PICK A CARD'))),
            if (ids.isEmpty) ProfileEmpty(view == 'ban' ? Icons.verified_outlined : Icons.crop, view == 'ban' ? 'No card is banned' : 'Every card shows its whole picture', view == 'ban' ? 'When a card is allowed again, the people who had it get it back and keep their WishCoins.' : 'Pick a card, above all VALORANT ones, and move and zoom its picture.'),
            for (final id in ids)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Builder(builder: (context) {
                  final it = cardItem(s.catalog, id);
                  return Panel(
                    padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
                    child: Row(children: [
                      CardThumb(it, width: 50),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(17, weight: FontWeight.w800)),
                          Row(children: [Text('${cardRarity(it)}, worth ', style: VText.b(13, color: VColors.muted)), CoinAmount(cardPrice(s.data, it), size: 13)]),
                        ]),
                      ),
                      if (view == 'crop') IconButton(tooltip: 'Change', onPressed: () => _crop(it), icon: const Icon(Icons.edit_outlined)),
                      TextButton(onPressed: busy ? null : () => _run(() => _put(context, view, id, null, done: view == 'ban' ? '${it.name} is allowed again' : 'The whole picture shows again')), child: Text(view == 'ban' ? 'ALLOW' : 'RESET')),
                    ]),
                  );
                }),
              ),
          ]);
        },
      );

  Future<void> _run(Future<void> Function() f) async {
    setState(() => busy = true);
    await f();
    if (mounted) setState(() => busy = false);
  }

  Future<void> _add(AppScope s) async {
    final r = await pickPrizeItems(context, view == 'ban' ? 'CARDS TO BAN' : 'PICK A CARD', _everyKind(), const [], one: view == 'crop');
    if (r == null || r.isEmpty || !mounted) return;
    if (view == 'crop') return _crop(cardItem(s.catalog, r.last));
    final names = [for (final x in r.take(4)) cardItem(s.catalog, x).name].join(', ');
    if (!await confirm(context, title: 'Ban ${r.length} card${r.length == 1 ? '' : 's'}?', message: '$names${r.length > 4 ? ' and ${r.length - 4} more' : ''}. They leave the shop, the market and every collection, and owners get what they are worth in WishCoins.', ok: 'BAN', danger: true) || !mounted) return;
    await _run(() async {
      for (final x in r) {
        if (!mounted || !await _put(context, 'ban', x, {'name': cardItem(s.catalog, x).name}, done: 'Banned')) return;
      }
    });
  }

  void _crop(Item it) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _CropEditor(it)));
}

/// 43.1: the card as it will look, moved with a finger or the mouse, zoomed with
/// two fingers or the wheel, turned in quarters, in an upright or sideways frame.
class _CropEditor extends StatefulWidget {
  const _CropEditor(this.it);
  final Item it;
  @override
  State<_CropEditor> createState() => _CropEditorState();
}

class _CropEditorState extends State<_CropEditor> {
  late CardCrop c = _start();
  double _from = 1;
  bool busy = false;

  /// One saved before 43.1 keeps its zoom and starts from the middle.
  CardCrop _start() {
    final o = CardRules.instance.crop(widget.it.id);
    return o == null ? const CardCrop() : o.free ? o : CardCrop(zoom: o.zoom, side: o.side);
  }

  @override
  void initState() {
    super.initState();
    CardSides.instance
      ..listening = true
      ..addListener(_seen);
  }

  void _seen() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    CardSides.instance
      ..listening = false
      ..removeListener(_seen);
    super.dispose();
  }

  void _move(Offset d, Size box) {
    final r = cropReach(box, CardSides.instance.shape(widget.it.id), c);
    c = c.copy(x: (c.x - d.dx / r.dx).clamp(-1.0, 1.0), y: (c.y - d.dy / r.dy).clamp(-1.0, 1.0));
  }

  void _zoom(double z) => c = c.copy(zoom: z.clamp(0.5, 5.0));

  @override
  Widget build(BuildContext context) {
    final it = widget.it, wide = MediaQuery.sizeOf(context).width >= 760;
    final w = math.min(320.0, MediaQuery.sizeOf(context).width * 0.7), side = CardSides.instance.sideways(it, c);
    final box = side ? Size(w, w * 0.72) : Size(w, w / 0.72);
    final big = Listener(
      onPointerSignal: (e) {
        // The wheel zooms the picture, not the page.
        if (e is PointerScrollEvent) GestureBinding.instance.pointerSignalResolver.register(e, (_) => setState(() => _zoom(c.zoom * (e.scrollDelta.dy > 0 ? 0.92 : 1.08))));
      },
      child: GestureDetector(
        onScaleStart: (_) => _from = c.zoom,
        onScaleUpdate: (d) => setState(() {
          if (d.pointerCount > 1) _zoom(_from * d.scale);
          _move(d.focalPointDelta, box);
        }),
        child: MouseRegion(cursor: SystemMouseCursors.move, child: SizedBox(width: w, height: w / 0.72, child: AbsorbPointer(child: CollectCard(item: it, count: 1, big: true, menu: false, crop: c)))),
      ),
    );
    final others = Column(mainAxisSize: MainAxisSize.min, children: [
      Text('In packs', style: VText.b(13, color: VColors.muted)),
      const SizedBox(height: 6),
      PackCardFace(item: it, rarity: rarityForTier(6), width: 118, crop: c),
    ]);
    Widget b(IconData i, String t, VoidCallback f) => OutlinedButton.icon(onPressed: () => setState(f), icon: Icon(i, size: 19), label: Text(t));
    final tools = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        IconButton(tooltip: 'Smaller', onPressed: () => setState(() => _zoom(c.zoom - 0.1)), icon: const Icon(Icons.zoom_out)),
        Expanded(child: Slider(value: c.zoom.clamp(0.5, 5.0), min: 0.5, max: 5, onChanged: (z) => setState(() => _zoom(z)))),
        IconButton(tooltip: 'Bigger', onPressed: () => setState(() => _zoom(c.zoom + 0.1)), icon: const Icon(Icons.zoom_in)),
        SizedBox(width: 52, child: Text('${(c.zoom * 100).round()}%', textAlign: TextAlign.right, style: VText.b(14, weight: FontWeight.w800))),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        b(Icons.rotate_left, 'Turn left', () => c = c.copy(turn: (c.turn + 3) % 4)),
        b(Icons.rotate_right, 'Turn right', () => c = c.copy(turn: (c.turn + 1) % 4)),
        b(Icons.filter_center_focus, 'Centre', () => c = c.copy(x: 0, y: 0)),
      ]),
      const SizedBox(height: 18),
      Text('Frame', style: VText.b(14, weight: FontWeight.w800)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (v, t) in const [(null, 'By its picture'), (false, 'Upright'), (true, 'Sideways')]) PremiumChip(showCheckmark: false, label: Text(t), selected: c.side == v, onSelected: (_) => setState(() => c = c.frame(v))),
      ]),
      const SizedBox(height: 22),
      Row(children: [
        Expanded(child: OutlinedButton(onPressed: c.plain ? null : () => setState(() => c = const CardCrop()), child: const Text('START OVER'))),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    final ok = await _put(context, 'crop', it.id, c.plain ? null : c.body);
                    if (!mounted) return;
                    setState(() => busy = false);
                    if (ok && context.mounted) Navigator.of(context).pop();
                  },
            child: const Text('SAVE FOR EVERYONE'),
          ),
        ),
      ]),
    ]);
    return Scaffold(
      appBar: AppBar(title: Text(it.name.toUpperCase())),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 940),
          child: _pad([
            Muted(wide ? 'Drag the picture to move it, and use the mouse wheel to zoom.' : 'Drag the picture to move it, and pinch to zoom.', size: 14),
            const SizedBox(height: 16),
            if (wide)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [big, const SizedBox(width: 26), others, const SizedBox(width: 30), Expanded(child: tools)])
            else ...[Center(child: big), const SizedBox(height: 18), tools, const SizedBox(height: 22), Center(child: others)],
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- own card games

const _colors = ['#ff4655', '#e6a817', '#2fbf8a', '#3fa9ff', '#8a5cf6', '#e4508f', '#12b5a6', '#c0c6cc'];

class CardGamesAdmin extends StatelessWidget {
  const CardGamesAdmin({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: CardRules.instance,
        builder: (context, _) {
          final rules = CardRules.instance;
          return _pad([
            DeckTitle('YOUR CARD GAMES',
                icon: Icons.casino_outlined,
                color: VColors.gold,
                sub: 'Card games and cards of your own. They are in packs, the market and collections like any other',
                trailing: FilledButton.icon(onPressed: () => _game(context, null), icon: const Icon(Icons.add, size: 19), label: const Text('NEW GAME'))),
            if (rules.games.isEmpty) const ProfileEmpty(Icons.style_outlined, 'No card games of your own yet', 'Make one, then make its cards: a frame, colours, a picture and words.'),
            for (final g in rules.games.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Panel(
                  child: Row(children: [
                    Container(width: 42, height: 42, decoration: ShapeDecoration(color: _hex('${g.value['color']}'), shape: cutShape(cut: 9)), child: const Icon(Icons.style, color: Colors.white)),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${g.value['name']}', style: VText.d(19, weight: FontWeight.w900)),
                        Text('${rules.cards.values.where((c) => c['game'] == g.key).length} cards', style: VText.b(13, color: VColors.muted)),
                      ]),
                    ),
                    OutlinedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _OwnCards(g.key))), child: const Text('CARDS')),
                    IconButton(tooltip: 'Edit', onPressed: () => _game(context, g.key), icon: const Icon(Icons.edit_outlined)),
                    IconButton(
                        tooltip: 'Delete',
                        onPressed: () async {
                          if (await confirm(context, title: 'Delete ${'${g.value['name']}'.toUpperCase()}?', message: 'The game and all its cards go, also out of collections, and nobody is paid for them. To pay owners, ban its cards first.', ok: 'DELETE', danger: true) && context.mounted) {
                            await _put(context, 'game', g.key, null, done: 'Deleted');
                          }
                        },
                        icon: const Icon(Icons.delete_outline)),
                  ]),
                ),
              ),
          ]);
        },
      );

  Future<void> _game(BuildContext context, String? id) async {
    final old = asMap(CardRules.instance.games[id]);
    var name = '${old['name'] ?? ''}', color = '${old['color'] ?? _colors.first}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(id == null ? 'NEW CARD GAME' : 'CARD GAME'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Field(label: 'Name', value: name, max: 40, onChanged: (v) => name = v),
              const SizedBox(height: 16),
              Text('Colour', style: VText.b(14, weight: FontWeight.w800)),
              const SizedBox(height: 8),
              Wrap(spacing: 9, runSpacing: 9, children: [
                for (final x in _colors)
                  InkWell(
                    onTap: () => set(() => color = x),
                    child: Container(width: 38, height: 38, decoration: ShapeDecoration(color: _hex(x), shape: cutShape(cut: 7, side: BorderSide(color: color == x ? VColors.text : Colors.transparent, width: 2.5))), child: color == x ? const Icon(Icons.check, color: Colors.white, size: 20) : null),
                  ),
              ]),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('CANCEL')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('SAVE'))],
        ),
      ),
    );
    if (ok != true || name.trim().isEmpty || !context.mounted) return;
    await _put(context, 'game', id ?? 'own-${uid().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}', {'name': name.trim(), 'color': color});
  }
}

Color _hex(String h) => Color(0xFF000000 | (int.tryParse(h.replaceFirst('#', ''), radix: 16) ?? 0x888888));

class _OwnCards extends StatelessWidget {
  const _OwnCards(this.game);
  final String game;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: CardRules.instance,
        builder: (context, _) {
          final rules = CardRules.instance;
          final l = [for (final e in rules.cards.entries) if (e.value['game'] == game) e];
          return Scaffold(
            appBar: AppBar(title: Text('${rules.games[game]?['name'] ?? ''}'.toUpperCase())),
            floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(context, null), icon: const Icon(Icons.add), label: const Text('NEW CARD')),
            body: l.isEmpty
                ? const Center(child: ProfileEmpty(Icons.style_outlined, 'No cards yet', 'Make one: a frame, colours, a picture and words.'))
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 170, childAspectRatio: 0.6, mainAxisSpacing: 12, crossAxisSpacing: 12),
                    itemCount: l.length,
                    itemBuilder: (context, i) {
                      final it = TcgBook.instance.item('tcg:$game:${l[i].key}');
                      return InkWell(
                        onTap: () => _edit(context, l[i].key),
                        child: Column(children: [
                          Expanded(child: it == null ? const SizedBox() : LayoutBuilder(builder: (context, b) => Center(child: PackCardFace(item: it, rarity: rarityForTier(const {1: 12, 2: 9, 3: 6, 4: 4, 5: 2, 6: 1}[TcgBook.instance.tier(it.id)] ?? 12), width: math.min(b.maxWidth, b.maxHeight / 1.4))))),
                          const SizedBox(height: 5),
                          Text('${l[i].value['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                        ]),
                      );
                    },
                  ),
          );
        },
      );

  Future<void> _edit(BuildContext context, String? id) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _CardMaker(game, id)));
}

/// 43.1: makes a card: its frame, colours, picture and words, as it will look.
class _CardMaker extends StatefulWidget {
  const _CardMaker(this.game, this.id);
  final String game;
  final String? id;
  @override
  State<_CardMaker> createState() => _CardMakerState();
}

class _CardMakerState extends State<_CardMaker> {
  static const _inks = ['#ff4655', '#ff8a3d', '#e6a817', '#f4e04d', '#2fbf8a', '#12b5a6', '#3fa9ff', '#5b6cff', '#8a5cf6', '#e4508f', '#f2efe6', '#c0c6cc', '#5d6670', '#1d2530', '#12161d', '#3a1020', '#10233f', '#0f2f26'];
  late final Map<String, dynamic> b = {'name': '', 'tier': 1, 'pic': '', 'frame': widget.id == null ? 'classic' : 'plain', 'c1': '${CardRules.instance.games[widget.game]?['color'] ?? _colors.first}'.toLowerCase(), 'c2': '#12161d', ...asMap(CardRules.instance.cards[widget.id])};
  int _look = 0;
  bool busy = false;

  void _set(String k, Object v) => setState(() => b[k] = v);

  /// The picture of a card that exists, for a new one.
  Future<void> _borrow() async {
    final s = AppScope.of(context), r = await pickPrizeItems(context, 'PICTURE OF A CARD', _everyKind(), const [], one: true);
    if (r == null || r.isEmpty || !mounted) return;
    final it = cardItem(s.catalog, r.last), url = it.icon.isNotEmpty ? it.icon : it.small;
    if (!url.startsWith('https://')) return toast(context, 'That card has no picture to use.');
    setState(() {
      b['pic'] = url;
      _look++;
    });
  }

  Future<void> _save() async {
    if ('${b['name']}'.trim().isEmpty || !'${b['pic']}'.startsWith('https://')) return toast(context, 'A card needs a name and a picture link that starts with https.');
    setState(() => busy = true);
    final ok = await _put(context, 'card', widget.id ?? uid().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''), {
      for (final k in const ['tier', 'frame', 'c1', 'c2']) k: b[k],
      for (final k in const ['name', 'pic', 'line', 'text', 'corner']) if ('${b[k] ?? ''}'.trim().isNotEmpty) k: '${b[k]}'.trim(),
      'game': widget.game,
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context), wide = size.width >= 860, w = wide ? 340.0 : math.min(270.0, size.width * 0.66);
    final tier = (b['tier'] as num?)?.toInt() ?? 1, frame = '${b['frame']}', words = frame != 'plain';
    final card = Container(
      width: w,
      height: w / 0.72,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(shape: cutShape(cut: 12), shadows: const [BoxShadow(color: Color(0x66000000), blurRadius: 26, offset: Offset(0, 10))]),
      child: MadeCard(Map.of(b), rarity: '${CardRules.kOwnRarities[tier - 1][0]}'),
    );
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 20, bottom: 8), child: Text(t, style: VText.b(14, weight: FontWeight.w800)));
    Widget inks(String k) => Wrap(spacing: 8, runSpacing: 8, children: [
          for (final x in _inks)
            Semantics(
              button: true,
              selected: b[k] == x,
              label: 'Colour $x',
              child: InkWell(
                onTap: () => _set(k, x),
                child: Container(width: 34, height: 34, decoration: ShapeDecoration(color: _hex(x), shape: cutShape(cut: 7, side: BorderSide(color: b[k] == x ? VColors.text : VColors.lineHi, width: b[k] == x ? 2.5 : 1))), child: b[k] == x ? Icon(Icons.check, color: _hex(x).computeLuminance() > 0.5 ? Colors.black : Colors.white, size: 19) : null),
              ),
            ),
        ]);
    final form = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Field(label: 'Name', value: '${b['name'] ?? ''}', max: 60, onChanged: (v) => _set('name', v)),
      const SizedBox(height: 14),
      _Field(key: ValueKey('pic$_look'), label: 'Picture (a direct link)', value: '${b['pic'] ?? ''}', hint: 'https://…', max: 500, onChanged: (v) => _set('pic', v.trim())),
      const SizedBox(height: 8),
      Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(onPressed: _borrow, icon: const Icon(Icons.style_outlined, size: 19), label: const Text('Use a card\'s picture'))),
      head('Frame'),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final (k, t) in kMadeFrames) PremiumChip(showCheckmark: false, label: Text(t), selected: frame == k, onSelected: (_) => _set('frame', k))]),
      if (words) ...[
        head('Main colour'),
        inks('c1'),
        head('Second colour'),
        inks('c2'),
        const SizedBox(height: 20),
        _Field(label: 'Line under the name', value: '${b['line'] ?? ''}', hint: 'Duelist, legendary', max: 40, onChanged: (v) => _set('line', v)),
        const SizedBox(height: 14),
        _Field(label: 'Text', value: '${b['text'] ?? ''}', lines: 3, max: 220, onChanged: (v) => _set('text', v)),
        const SizedBox(height: 14),
        _Field(label: 'Corner value', value: '${b['corner'] ?? ''}', hint: '99', max: 5, onChanged: (v) => _set('corner', v)),
      ],
      head('Rarity, and what it is worth'),
      Wrap(spacing: 7, runSpacing: 7, children: [
        for (final (i, x) in CardRules.kOwnRarities.indexed) PremiumChip(showCheckmark: false, label: Text('${x[0]}, ${fmt((kTcgTierCoins[i + 1] ?? 0) * kWorth)}'), selected: tier == i + 1, onSelected: (_) => _set('tier', i + 1)),
      ]),
      const SizedBox(height: 24),
      FilledButton(onPressed: busy ? null : _save, child: const Text('SAVE FOR EVERYONE')),
      if (widget.id != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextButton(
            onPressed: busy
                ? null
                : () async {
                    if (!await confirm(context, title: 'Delete this card?', message: 'It also leaves every collection, and nobody is paid for it. To pay its owners, ban it first.', ok: 'DELETE', danger: true) || !context.mounted) return;
                    if (await _put(context, 'card', widget.id!, null, done: 'Deleted') && context.mounted) Navigator.of(context).pop();
                  },
            child: const Text('DELETE'),
          ),
        ),
    ]);
    return Scaffold(
      appBar: AppBar(title: Text(widget.id == null ? 'NEW CARD' : 'CARD')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.all(24), child: card),
                  Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(8, 24, 24, 60), children: [form])),
                ])
              : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [Center(child: card), const SizedBox(height: 20), form]),
        ),
      ),
    );
  }
}
