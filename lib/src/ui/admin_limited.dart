// VALOWISH 40.0, Admin › Limited drop: pick the cards every player sees in the
// WishCoin shop's limited drops, day by day: which cards, how many of each and
// their price. A day nobody edited keeps the usual drop.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/catalog.dart' show Item;
import '../data/drop_plan.dart';
import '../data/json_util.dart';
import '../data/people.dart' show nameOf;
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt;
import 'admin_screen.dart' show pickPrizeItems;
import 'card_deck.dart' show DeckTitle;
import 'market_cards.dart' show CardThumb;
import 'person.dart' show openPerson;
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

String _err(Object e) => e is PostgrestException ? e.message : 'That didn\'t go through. Check your connection and try again.';
const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// One card being edited.
class DropLine {
  DropLine(this.id, this.stock, this.price);
  final String id;
  int stock;

  /// null: twice what the card is worth, like the usual drop.
  int? price;
  Map<String, dynamic> toJson() => {'id': id, 'stock': stock, if (price != null) 'price': price};
}

class LimitedDropAdmin extends StatefulWidget {
  const LimitedDropAdmin({super.key});
  @override
  State<LimitedDropAdmin> createState() => _LimitedDropAdminState();
}

class _LimitedDropAdminState extends State<LimitedDropAdmin> {
  /// Days change at midnight UTC, like the shop.
  late final DateTime today = () {
    final n = DateTime.now().toUtc();
    return DateTime.utc(n.year, n.month, n.day);
  }();
  late DateTime day = today;
  bool tcg = false, busy = false, loading = true, dirty = false;
  String? error;
  Map<String, dynamic> plan = const {}, buyers = const {};
  Set<String> edited = {};
  List<DropLine>? lines;
  int _req = 0;

  String get _key => CardBook.dayKey(day);
  bool get _picked => readDrop(plan[tcg ? 'games' : 'valorant']) != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    final n = ++_req;
    final s = AppScope.of(context);
    for (final k in const ['skins', ...kAccessoryKinds]) {
      s.catalog.ensure(k);
    }
    setState(() {
      loading = true;
      error = null;
      lines = null;
      dirty = false;
    });
    try {
      final r = asMap(await Supabase.instance.client.rpc('vw_admin_drop', params: {'d': _key}));
      if (!mounted || n != _req) return;
      plan = asMap(r['plan']);
      buyers = asMap(r['buyers']);
      edited = {for (final x in asList(r['days'])) '$x'};
    } catch (e) {
      if (!mounted || n != _req) return;
      error = _err(e);
    }
    setState(() => loading = false);
  }

  /// What the day shows now: what was picked, or the usual drop.
  List<DropLine> _now(AppScope s) {
    final p = readDrop(plan[tcg ? 'games' : 'valorant']);
    if (p == null && tcg) {
      for (final x in tcgDropPlan(day)) {
        TcgBook.instance.ensure(x.game);
      }
    }
    return [for (final x in p ?? usualDrop(s.catalog, tcg: tcg, at: day)) DropLine(x.id, x.stock, x.price)];
  }

  Future<bool> _leave() async => !dirty || await confirm(context, title: 'LEAVE YOUR CHANGES?', message: 'This drop isn\'t saved yet.', ok: 'LEAVE');

  Future<void> _go(DateTime d) async {
    if (!await _leave() || !mounted) return;
    day = d;
    _load();
  }

  Future<void> _save(AppScope s, List<DropLine> l, {bool usual = false}) async {
    final where = tcg ? 'the card game drop' : 'the VALORANT drop', when = day == today ? 'today' : _label(day);
    if (!await confirm(context,
        title: usual ? 'BACK TO THE USUAL DROP?' : 'SAVE THIS DROP?',
        message: usual ? 'Every player sees the usual cards of $when again. What people bought stays theirs.' : 'Every player sees these ${l.length} card${l.length == 1 ? '' : 's'} in $where, $when.${day == today ? ' It changes now.' : ''}',
        ok: usual ? 'PUT IT BACK' : 'SAVE')) {
      return;
    }
    setState(() => busy = true);
    try {
      await Supabase.instance.client.rpc('vw_admin_drop_save', params: {'d': _key, 'k': tcg ? 'games' : 'valorant', 'l': usual ? const [] : [for (final x in l) x.toJson()]});
      if (day == today) await DropPlan.instance.load(force: true);
      if (!mounted) return;
      toast(context, usual ? 'The usual drop is back' : 'Saved for every player');
      await _load();
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _add(List<DropLine> l) async {
    final have = [for (final x in l) x.id];
    final kinds = tcg ? [for (final g in kTcgGames) 'tcg:${g.id}'] : const ['skins', ...kAccessoryKinds];
    final r = await pickPrizeItems(context, 'CARDS IN THE DROP', kinds, have);
    if (r == null || !mounted) return;
    if (r.length > 24) return toast(context, 'A drop holds 24 cards at most.');
    setState(() {
      final old = {for (final x in l) x.id: x};
      lines = [for (final id in r) old[id] ?? DropLine(id, 5, null)];
      dirty = true;
    });
  }

  String _label(DateTime d) => '${d.day} ${_months[d.month - 1]}';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([TcgBook.instance, s.catalog]),
      builder: (context, _) {
        final l = loading ? const <DropLine>[] : dirty ? lines! : _now(s);
        void edit(void Function(List<DropLine> l) f) => setState(() {
              lines = [for (final x in l) DropLine(x.id, x.stock, x.price)];
              f(lines!);
              dirty = true;
            });
        final past = day.isBefore(today);
        return Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
              const Muted('The limited drops in the WishCoin shop are the same for every player, one of each card per player. Change any day up to 60 days ahead.', size: 13.5),
              const SizedBox(height: 12),
              SizedBox(
                height: 58,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (var i = 0; i < 14; i++) _day(today.add(Duration(days: i))),
                  if (day.difference(today).inDays >= 14) _day(day),
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final d = await showDatePicker(context: context, firstDate: DateTime(today.year, today.month, today.day), lastDate: DateTime(today.year, today.month, today.day + 60), initialDate: DateTime(day.year, day.month, day.day));
                        if (d != null) _go(DateTime.utc(d.year, d.month, d.day));
                      },
                      icon: const Icon(Icons.event, size: 18),
                      label: const Text('OTHER DAY'),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (v, t, i) in const [(false, 'VALORANT', Icons.gps_fixed), (true, 'CARD GAMES', Icons.style_outlined)])
                  PremiumChip(
                    avatar: Icon(i, size: 17, color: tcg == v ? VColors.white : VColors.muted),
                    showCheckmark: false,
                    label: Text(t),
                    selected: tcg == v,
                    onSelected: (_) async {
                      if (tcg == v || !await _leave() || !mounted) return;
                      setState(() {
                        tcg = v;
                        dirty = false;
                      });
                    },
                  ),
              ]),
              const SizedBox(height: 16),
              DeckTitle(day == today ? 'TODAY' : _label(day).toUpperCase(),
                  icon: Icons.local_fire_department_outlined,
                  color: VColors.amber,
                  sub: dirty ? 'Not saved yet' : _picked ? 'Picked by an admin' : 'The usual drop, worked out from the date',
                  trailing: OutlinedButton.icon(onPressed: loading || busy ? null : () => _add(l), icon: const Icon(Icons.add, size: 18), label: const Text('CARDS'))),
              if (error != null) ...[
                Panel(accent: VColors.red, child: Row(children: [Expanded(child: Text(error!)), TextButton(onPressed: _load, child: const Text('TRY AGAIN'))])),
                const SizedBox(height: 10),
              ],
              if (loading)
                const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
              else if (l.isEmpty)
                Padding(padding: const EdgeInsets.all(26), child: Center(child: Muted(dirty ? 'No cards. Add some, or go back to the usual drop.' : 'Loading the cards…')))
              else
                for (final (i, x) in l.indexed)
                  _line(s, x, i, l.length, edit),
            ]),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: const BoxDecoration(color: VColors.bg, border: Border(top: BorderSide(color: VColors.line))),
            child: SafeArea(
              top: false,
              child: Row(children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      onPressed: busy || loading || (!dirty && !_picked)
                          ? null
                          : () {
                              if (_picked) {
                                _save(s, l, usual: true);
                              } else {
                                setState(() => dirty = false);
                              }
                            },
                      child: FittedBox(child: Text(_picked ? 'USUAL DROP' : 'UNDO')),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: SizedBox(height: 48, child: FilledButton.icon(onPressed: busy || !dirty || l.isEmpty || past ? null : () => _save(s, l), icon: const Icon(Icons.save_outlined, size: 19), label: const Text('SAVE FOR EVERYONE'))),
                ),
              ]),
            ),
          ),
        ]);
      },
    );
  }

  Widget _day(DateTime d) {
    final on = d == day, has = edited.contains(CardBook.dayKey(d));
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: Material(
        color: on ? VColors.red : VColors.panel,
        shape: cutShape(cut: 9, side: BorderSide(color: on ? VColors.red : has ? VColors.gold : VColors.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _go(d),
          child: Container(
            constraints: const BoxConstraints(minWidth: 62),
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(d == today ? 'Today' : _months[d.month - 1].substring(0, 3), style: VText.b(12.5, weight: FontWeight.w700, color: on ? Colors.white : VColors.muted)),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Text('${d.day}', style: VText.d(21, weight: FontWeight.w900, height: 1.1, color: on ? Colors.white : VColors.text)),
                if (has) Padding(padding: const EdgeInsets.only(left: 5), child: Icon(Icons.edit, size: 13, color: on ? Colors.white : VColors.gold)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _line(AppScope s, DropLine x, int i, int n, void Function(void Function(List<DropLine> l) f) edit) {
    final Item it = cardItem(s.catalog, x.id);
    final got = [for (final u in asList(buyers[x.id])) '$u'];
    final usual = cardPrice(s.data, it) * 2;
    return Padding(
      key: ValueKey('$_key ${x.id}'),
      padding: const EdgeInsets.only(bottom: 9),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CardThumb(it, width: 62),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900, height: 1.1))),
                if (i > 0) IconButton(visualDensity: VisualDensity.compact, tooltip: 'Move up', onPressed: () => edit((l) => l.insert(i - 1, l.removeAt(i))), icon: const Icon(Icons.arrow_upward, size: 18, color: VColors.muted)),
                IconButton(visualDensity: VisualDensity.compact, tooltip: 'Take it out', onPressed: n == 1 && _picked ? null : () => edit((l) => l.removeAt(i)), icon: const Icon(Icons.close, size: 19, color: VColors.muted)),
              ]),
              Text(x.id.startsWith('tcg:') ? '${tcgGame(tcgGameOf(x.id))?.name ?? ''}, ${cardRarity(it)}' : cardRarity(it), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
              const SizedBox(height: 9),
              Wrap(spacing: 10, runSpacing: 9, crossAxisAlignment: WrapCrossAlignment.center, children: [
                SizedBox(width: 104, child: _NumberBox(key: ValueKey('s$_key${x.id}'), label: 'How many', value: x.stock, max: 1000, onChanged: (v) => edit((l) => l[i].stock = (v ?? 1).clamp(1, 1000)))),
                SizedBox(width: 158, child: _NumberBox(key: ValueKey('p$_key${x.id}'), label: 'Price', value: x.price, hint: fmt(usual), max: 1000000000, onChanged: (v) => edit((l) => l[i].price = v == null || v <= 0 ? null : v))),
              ]),
              if (got.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 9),
                  child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text('${got.length} of ${x.stock} sold to', style: VText.b(13, weight: FontWeight.w700, color: VColors.gold)),
                    for (final u in got.take(12)) InkWell(onTap: () => openPerson(context, u), child: Text(nameOf(u), style: VText.b(13, weight: FontWeight.w800))),
                    if (got.length > 12) Text('and ${got.length - 12} more', style: VText.b(13, color: VColors.muted)),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A number you can type; keeps its own text while the list redraws.
class _NumberBox extends StatefulWidget {
  const _NumberBox({super.key, required this.label, required this.value, required this.onChanged, required this.max, this.hint = ''});
  final String label, hint;
  final int? value;
  final int max;
  final ValueChanged<int?> onChanged;
  @override
  State<_NumberBox> createState() => _NumberBoxState();
}

class _NumberBoxState extends State<_NumberBox> {
  late final c = TextEditingController(text: widget.value == null ? '' : '${widget.value}');

  @override
  void didUpdateWidget(_NumberBox old) {
    super.didUpdateWidget(old);
    // Put back by "Undo" or a new load; not while you type the same number.
    if (widget.value != int.tryParse(c.text) && widget.value != old.value) c.text = widget.value == null ? '' : '${widget.value}';
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter('${widget.max}'.length)],
        onChanged: (v) => widget.onChanged(int.tryParse(v)),
        decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, floatingLabelBehavior: FloatingLabelBehavior.always, isDense: true),
      );
}
