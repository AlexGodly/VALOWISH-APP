// VALOWISH 40.0: which of your friends have a card, on its page: how many of
// them, a tap shows them all with a search, and shortcuts to give it or trade it.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/catalog.dart' show Item;
import '../data/json_util.dart';
import '../data/people.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckTitle;
import 'market_cards.dart';
import 'person.dart' show openPerson;
import 'theme.dart';
import 'widgets.dart';

typedef FriendHas = ({String user, int count});

class FriendsWithCard {
  FriendsWithCard._();
  static final Map<String, (Future<List<FriendHas>>, DateTime)> _known = {};

  /// Tests answer for the server here.
  @visibleForTesting
  static Future<Object?> Function(String card)? ask;

  /// Asked when a card's page is open, kept for five minutes.
  static Future<List<FriendHas>> of(String card) {
    final k = _known[card];
    if (k != null && DateTime.now().difference(k.$2).inMinutes < 5) return k.$1;
    if (_known.length > 200) _known.clear();
    final f = () async {
      try {
        final r = ask != null ? await ask!(card) : await Supabase.instance.client.rpc('vw_friends_with', params: {'c': card});
        return <FriendHas>[for (final x in asList(r)) if (x is Map && x['n'] is num) (user: '${x['u']}', count: (x['n'] as num).toInt())];
      } catch (_) {
        _known.remove(card);
        rethrow;
      }
    }();
    _known[card] = (f, DateTime.now());
    return f;
  }
}

String friendsWithText(List<FriendHas> l) {
  if (l.isEmpty) return 'None of your friends has it yet';
  final n = l.fold(0, (a, x) => a + x.count);
  return '${l.length == 1 ? 'One friend has it' : '${fmt(l.length)} friends have it'}${n > l.length ? ', ${fmt(n)} in all' : ''}';
}

class FriendsWith extends StatefulWidget {
  const FriendsWith({super.key, required this.item});
  final Item item;
  @override
  State<FriendsWith> createState() => _FriendsWithState();
}

class _FriendsWithState extends State<FriendsWith> {
  List<FriendHas>? l;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // A card you only swipe past isn't asked for.
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    try {
      final r = await FriendsWithCard.of(widget.item.id);
      if (mounted) {
        setState(() {
          l = r;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), it = widget.item, list = l, mine = CardBook(s.data).count(it.id);
    final some = (list ?? const <FriendHas>[]).take(5).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const DeckTitle('FRIENDS WHO HAVE IT', icon: Icons.groups_outlined, color: VColors.violet),
      Material(
        color: VColors.panel,
        shape: cutShape(cut: 11, side: const BorderSide(color: VColors.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: failed
              ? () {
                  setState(() => failed = false);
                  _load();
                }
              : some.isEmpty
                  ? null
                  : () => showFriendsWith(context, it, list!),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              if (some.isNotEmpty) ...[
                SizedBox(
                  width: 38.0 + (some.length - 1) * 25,
                  height: 38,
                  child: Stack(children: [for (final (i, x) in some.indexed) Positioned(left: i * 25, child: PersonPic(x.user, size: 38, tap: false))]),
                ),
                const SizedBox(width: 13),
              ],
              Expanded(child: Text(failed ? 'This didn\'t load. Tap to try again.' : list == null ? 'Looking at your friends\' cards…' : friendsWithText(list), style: VText.b(15, weight: FontWeight.w800, color: some.isEmpty ? VColors.muted : VColors.text))),
              if (some.isNotEmpty) const Icon(Icons.chevron_right, color: VColors.muted),
            ]),
          ),
        ),
      ),
      if (mine > 0) ...[
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: SizedBox(height: 46, child: OutlinedButton.icon(onPressed: () => giftCard(context, s, it), icon: const Icon(Icons.card_giftcard, size: 19), label: const FittedBox(child: Text('Gift it'))))),
          const SizedBox(width: 8),
          Expanded(child: SizedBox(height: 46, child: OutlinedButton.icon(onPressed: () => tradeCard(context, s, it), icon: const Icon(Icons.swap_horiz, size: 19), label: const FittedBox(child: Text('Trade it'))))),
        ]),
      ],
    ]);
  }
}

/// Every friend who has the card, with a search and what you can do.
Future<void> showFriendsWith(BuildContext context, Item it, List<FriendHas> l) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      constraints: BoxConstraints(maxWidth: 620, maxHeight: MediaQuery.sizeOf(context).height * 0.86),
      builder: (_) => _FriendsWithSheet(it, l, context),
    );

class _FriendsWithSheet extends StatefulWidget {
  const _FriendsWithSheet(this.it, this.l, this.page);
  final Item it;
  final List<FriendHas> l;

  /// The card's page: what you pick opens on top of it.
  final BuildContext page;
  @override
  State<_FriendsWithSheet> createState() => _FriendsWithSheetState();
}

class _FriendsWithSheetState extends State<_FriendsWithSheet> {
  String q = '';

  void _do(void Function(BuildContext c) f) {
    Navigator.pop(context);
    if (widget.page.mounted) f(widget.page);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), it = widget.it, mine = CardBook(s.data).count(it.id);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ListenableBuilder(
          listenable: People.instance,
          builder: (context, _) {
            final ql = q.trim().toLowerCase().replaceFirst('@', '');
            final shown = [for (final x in widget.l) if (ql.isEmpty || x.user.contains(ql) || nameOf(x.user).toLowerCase().contains(ql)) x];
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                child: Row(children: [
                  CardThumb(it, width: 50),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(22, weight: FontWeight.w900, height: 1.05)),
                      const SizedBox(height: 3),
                      Text(friendsWithText(widget.l), style: VText.b(13.5, color: VColors.muted)),
                    ]),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search these friends', isDense: true)),
              ),
              if (shown.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: EmptyPlate('No friend has that name.'))),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final x = shown[i];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Material(
                        color: VColors.panel,
                        shape: cutShape(cut: 9, side: const BorderSide(color: VColors.line)),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _do((c) => openPerson(c, x.user, tab: 'cards')),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
                            child: Row(children: [
                              PersonPic(x.user, size: 42, tap: false),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(nameOf(x.user), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900)),
                                  Text(x.count == 1 ? 'Has one' : 'Has ${fmt(x.count)}', style: VText.b(13, weight: FontWeight.w700, color: VColors.gold)),
                                ]),
                              ),
                              if (mine > 0) IconButton(tooltip: 'Gift them yours', onPressed: () => _do((c) => giftCard(c, s, it, who: x.user)), icon: const Icon(Icons.card_giftcard, size: 21)),
                              const SizedBox(width: 2),
                              SizedBox(
                                height: 40,
                                child: FilledButton(
                                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 13)),
                                  onPressed: () => _do((c) => tradeCard(c, s, it, who: x.user, want: true)),
                                  child: const Text('Trade for it'),
                                ),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }
}
