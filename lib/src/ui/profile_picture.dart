import 'package:flutter/material.dart';

import '../data/catalog.dart' show Item;
import '../data/tcg_book.dart' show cardItem, TcgBook, tcgGameOf;
import '../data/identity.dart';
import '../data/vw_friends.dart';
import 'net_image.dart';
import 'profiles.dart' show orderedRiotProfiles;
import 'theme.dart';
import 'widgets.dart';
import 'wishcoin.dart';
import '../data/card_book.dart';
import '../engine/engine.dart' show fmt;

/// Your VALOWISH picture (9.0): a Valorant player card id saved in your own
/// synced data ('pfp'). No image is uploaded: everyone sees the card from the
/// game's own card art. Empty = your first Riot account's card.
String myPicture(AppScope s) {
  final own = '${s.data.root['pfp'] ?? ''}'.toLowerCase();
  if (own.isNotEmpty) return own;
  // 10.0: your first account in your account order gives the automatic picture.
  for (final e in orderedRiotProfiles(s)) {
    final c = Identities.of(s, e.key).card;
    if (c.isNotEmpty) return c;
  }
  return '';
}

/// 24.0.1: a picture's art. Player cards are a bare uuid (as before); any
/// other collected card (skins, buddies, sprays, card games…) is its full id.
String pictureArt(AppScope s, String pfp) {
  if (pfp.isEmpty) return '';
  if (pfp.contains(':')) {
    final kind = pfp.startsWith('tcg:') ? '' : pfp.split(':').first;
    if (kind.isNotEmpty) s.catalog.ensure(kind);
    if (pfp.startsWith('tcg:')) TcgBook.instance.ensure(tcgGameOf(pfp));
    final it = cardItem(s.catalog, pfp);
    return it.small.isNotEmpty ? it.small : it.icon;
  }
  s.catalog.ensure('playercards');
  final it = s.catalog.item('playercards:${pfp.toLowerCase()}');
  return it.small.isNotEmpty ? it.small : it.icon;
}

/// The name of a picture's card ('' when unknown).
String pictureName(AppScope s, String pfp) {
  if (pfp.isEmpty) return '';
  final it = pfp.contains(':') ? cardItem(s.catalog, pfp) : s.catalog.item('playercards:${pfp.toLowerCase()}');
  return it.known && it.name != 'Card' ? it.name : '';
}

void setMyPicture(AppScope s, String card) {
  if (card.isEmpty) {
    s.data.root.remove('pfp');
  } else {
    s.data.root['pfp'] = card.toLowerCase();
  }
  s.data.save();
  VwFriends.instance.load(force: true);
}

/// The card at the top of the VALOWISH tab: your picture and a change button.
class MyPictureCard extends StatelessWidget {
  const MyPictureCard({super.key});
  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure('playercards');
      final id = myPicture(s);
      final card = id.isEmpty || id.contains(':') ? null : s.catalog.item('playercards:$id');
      final art = pictureArt(s, id);
      final chosen = '${s.data.root['pfp'] ?? ''}'.isNotEmpty;
      final name = s.cloud.displayName.isNotEmpty ? s.cloud.displayName : (s.cloud.username.isNotEmpty ? '@${s.cloud.username}' : 'VALOWISH');
      return Material(
        color: VColors.panel,
        shape: cutShape(cut: 10, side: const BorderSide(color: VColors.lineHi)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: 104,
          child: Stack(children: [
            if (card != null && card.known && card.hero.isNotEmpty) Positioned.fill(child: Opacity(opacity: 0.45, child: webImage(card.hero, fit: BoxFit.cover))),
            Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.panel.withValues(alpha: 0.95), VColors.panel.withValues(alpha: 0.3)])))),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(border: Border.all(color: VColors.red, width: 2)),
                  child: art.isNotEmpty
                      ? webImage(art, fit: BoxFit.cover)
                      : Padding(padding: const EdgeInsets.all(12), child: Image.asset('assets/branding/valowish-mark-256.png')),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(24, weight: FontWeight.w900)),
                    Text(chosen ? 'PICTURE: ${pictureName(s, id).isNotEmpty ? pictureName(s, id).toUpperCase() : 'CHOSEN CARD'}' : 'PICTURE: YOUR RIOT CARD (AUTOMATIC)',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(9, color: VColors.muted, spacing: 1)),
                  ]),
                ),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PicturePicker())),
                  icon: const Icon(Icons.image_outlined, size: 18),
                  label: const Text('CHANGE'),
                ),
              ]),
            ),
          ]),
        ),
      );
    });
  }
}

/// Pick your picture: your accounts' cards first, then every card in the game.
class PicturePicker extends StatefulWidget {
  const PicturePicker({super.key});
  @override
  State<PicturePicker> createState() => _PicturePickerState();
}

class _PicturePickerState extends State<PicturePicker> {
  String q = '', show = 'all', sort = 'name';

  /// 18.0.1: cards you collected in Minigames are a picture for 500 WishCoins.
  static const kCollectedPicture = 500;
  bool _collected(AppScope s, String id) => CardBook(s.data).count('playercards:$id') > 0;
  int _price(AppScope s, Item it) => _collected(s, it.id.split(':').last) ? kCollectedPicture : cardPrice(s.data, it);

  /// 14.1: your Riot accounts' cards (worn or owned) and cards in your
  /// pictures you unlocked are free; any other card is unlocked with WishCoins
  /// (as a picture only: it doesn't add the card to your collection).
  bool _free(AppScope s, String id, Set<String> mine) => mine.contains(id) || s.data.owned.contains('playercards:$id') || CardBook(s.data).pictureUnlocked(id);

  Future<void> _pick(AppScope s, String id, Set<String> mine) async {
    final it = s.catalog.item('playercards:$id');
    final name = it.known ? it.name : 'that card';
    if (!_free(s, id, mine)) {
      final book = CardBook(s.data);
      final price = _price(s, it);
      if (book.coins < price) {
        toast(context, 'This picture costs ${wishCoins(price)}. You have ${wishCoins(book.coins)}: play Minigames to earn more.');
        return;
      }
      final ok = await confirm(context, title: 'UNLOCK THIS PICTURE?', message: '$name as your VALOWISH picture for ${wishCoins(price)}. It stays unlocked, so you can switch back to it for free. (It doesn\'t add the card to your collection.) Your Riot accounts\' cards are always free.', ok: 'UNLOCK');
      if (!ok || !mounted) return;
      if (!book.unlockPicture(id, price, name)) return;
    }
    setMyPicture(s, id);
    if (!mounted) return;
    toast(context, 'Picture changed to $name.');
    Navigator.pop(context);
  }

  /// Any collected card as your picture: 500 once, then free.
  Future<void> _pickAny(AppScope s, Item it) async {
    final book = CardBook(s.data);
    if (!book.pictureUnlocked(it.id)) {
      if (book.coins < kCollectedPicture) {
        toast(context, 'This picture costs ${wishCoins(kCollectedPicture)}. You have ${wishCoins(book.coins)}.');
        return;
      }
      final ok = await confirm(context, title: 'UNLOCK THIS PICTURE?', message: '${it.name} as your VALOWISH picture for ${wishCoins(kCollectedPicture)}. It stays unlocked, so you can switch back to it for free.', ok: 'UNLOCK');
      if (!ok || !mounted) return;
      if (!book.unlockPicture(it.id, kCollectedPicture, it.name)) return;
    }
    setMyPicture(s, it.id);
    if (!mounted) return;
    toast(context, 'Picture changed to ${it.name}.');
    Navigator.pop(context);
  }

  Widget _anyTile(AppScope s, Item it) {
    final on = myPicture(s) == it.id.toLowerCase() || myPicture(s) == it.id;
    final free = CardBook(s.data).pictureUnlocked(it.id);
    final img = it.small.isNotEmpty ? it.small : it.icon;
    return Tooltip(
      message: it.name,
      child: InkWell(
        onTap: () => _pickAny(s, it),
        child: Container(
          decoration: BoxDecoration(color: VColors.panel2, border: Border.all(color: on ? VColors.red : VColors.line, width: on ? 2 : 1)),
          child: Stack(fit: StackFit.expand, children: [
            webImage(img, fit: it.kind == 'skins' || it.kind == 'buddies' || it.kind == 'flex' ? BoxFit.contain : BoxFit.cover),
            if (!free)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: const Color(0xCC000000),
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [const WishCoin(size: 11), const SizedBox(width: 3), Text(fmt(kCollectedPicture), style: VText.m(8, color: Colors.white))]),
                ),
              ),
            if (on) const Positioned(right: 4, top: 4, child: Icon(Icons.check_circle, color: VColors.red, size: 18)),
          ]),
        ),
      ),
    );
  }

  Widget _tile(AppScope s, String id, Set<String> mine, {String? label}) {
    final it = s.catalog.item('playercards:$id');
    final on = myPicture(s) == id && '${s.data.root['pfp'] ?? ''}'.isNotEmpty;
    final free = _free(s, id, mine);
    return Tooltip(
      message: it.known ? it.name : 'Player card',
      child: InkWell(
        onTap: () => _pick(s, id, mine),
        child: Container(
          decoration: BoxDecoration(color: VColors.panel2, border: Border.all(color: on ? VColors.red : VColors.line, width: on ? 2 : 1)),
          child: Stack(fit: StackFit.expand, children: [
            if (it.small.isNotEmpty) webImage(it.small, fit: BoxFit.cover),
            if (label != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: const Color(0xCC000000),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.m(8, color: Colors.white)),
                ),
              ),
            if (!free && label == null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: const Color(0xCC000000),
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [const WishCoin(size: 11), const SizedBox(width: 3), Text(fmt(_price(s, it)), style: VText.m(8, color: Colors.white))]),
                ),
              ),
            if (on) const Positioned(right: 4, top: 4, child: Icon(Icons.check_circle, color: VColors.red, size: 18)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure('playercards');
      final mine = <(String, String)>[];
      for (final e in orderedRiotProfiles(s)) {
        final c = Identities.of(s, '${e.key}').card;
        if (c.isNotEmpty && !mine.any((m) => m.$1 == c)) mine.add((c, '${(e.value as Map?)?['riotId'] ?? ''}'.split('#').first));
      }
      final mineIds = {for (final m in mine) m.$1};
      final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      final all = s.catalog.kind('playercards').where((i) {
        final id = i.id.split(':').last;
        final free = _free(s, id, mineIds);
        if (show == 'free' && !free) return false;
        if (show == 'collected' && !_collected(s, id)) return false;
        if (show == 'locked' && free) return false;
        final hay = i.name.toLowerCase();
        return words.every(hay.contains);
      }).toList();
      int pr(Item i) => _free(s, i.id.split(':').last, mineIds) ? 0 : _price(s, i);
      all.sort((a, b) => switch (sort) {
            'za' => b.name.compareTo(a.name),
            'cheap' => pr(a) != pr(b) ? pr(a).compareTo(pr(b)) : a.name.compareTo(b.name),
            'expensive' => pr(a) != pr(b) ? pr(b).compareTo(pr(a)) : a.name.compareTo(b.name),
            'collected' => (_collected(s, b.id.split(':').last) ? 1 : 0).compareTo(_collected(s, a.id.split(':').last) ? 1 : 0) != 0
                ? (_collected(s, b.id.split(':').last) ? 1 : 0).compareTo(_collected(s, a.id.split(':').last) ? 1 : 0)
                : a.name.compareTo(b.name),
            _ => a.name.compareTo(b.name),
          });
      final collected = <Item>[
        for (final id in CardBook(s.data).cards.keys)
          if (!id.startsWith('playercards:') && !id.startsWith('playertitles:'))
            () {
              final it = cardItem(s.catalog, id);
              return it;
            }(),
      ].where((it) => it.known && it.name != 'Card' && (it.small.isNotEmpty || it.icon.isNotEmpty) && words.every(it.name.toLowerCase().contains)).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      final w = MediaQuery.sizeOf(context).width;
      final cols = (w.clamp(0, 1100) / 96).floor().clamp(3, 11);
      return Scaffold(
        appBar: AppBar(title: Text('YOUR PICTURE', style: VText.d(22, weight: FontWeight.w900))),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: CustomScrollView(slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                sliver: SliverList.list(children: [
                  const Muted('Your picture shows to your VALOWISH friends, in search, on leaderboards and on your page. Your Riot accounts\' cards are free, any card you collected in Minigames (every kind and card game) costs 500 WishCoins, and any other player card is unlocked once at its card price.', size: 12),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () {
                      setMyPicture(s, '');
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.autorenew, size: 18),
                    label: const Text('USE MY RIOT CARD (AUTOMATIC)'),
                  ),
                  const SizedBox(height: 14),
                  Text('YOUR ACCOUNTS\' CARDS', style: VText.d(18, weight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  if (mine.isEmpty) const Muted('Add a Riot account to use the card you have on in the game.', size: 12),
                ]),
              ),
              if (mine.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid.count(crossAxisCount: cols, mainAxisSpacing: 6, crossAxisSpacing: 6, children: [for (final m in mine) _tile(s, m.$1, mineIds, label: m.$2)]),
                ),
              // 24.0.1: any card you collected, of every kind and card game, for 500.
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                sliver: SliverList.list(children: [
                  Text('YOUR COLLECTED CARDS · ${collected.length}', style: VText.d(18, weight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  const Muted('Skins, buddies, sprays, flex and cards from every card game you collected in Minigames: 500 WishCoins each, once. The search above the game\'s cards below filters these too.', size: 11),
                  if (collected.isEmpty) const Padding(padding: EdgeInsets.only(top: 6), child: Muted('Collect cards in Minigames to use them here.', size: 12)),
                ]),
              ),
              if (collected.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 6, crossAxisSpacing: 6),
                    itemCount: collected.length,
                    itemBuilder: (context, i) => _anyTile(s, collected[i]),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                sliver: SliverList.list(children: [
                  Text('EVERY CARD IN THE GAME · ${all.length}', style: VText.d(18, weight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search cards', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 4),
                    PopupMenuButton<String>(
                      tooltip: 'Sort',
                      icon: const Icon(Icons.sort),
                      initialValue: sort,
                      onSelected: (v) => setState(() => sort = v),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'name', child: Text('A to Z')),
                        PopupMenuItem(value: 'za', child: Text('Z to A')),
                        PopupMenuItem(value: 'cheap', child: Text('Cheapest first')),
                        PopupMenuItem(value: 'expensive', child: Text('Most expensive first')),
                        PopupMenuItem(value: 'collected', child: Text('My collected cards first')),
                      ],
                    ),
                  ]),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final o in const [('all', 'All'), ('free', 'Free for me'), ('collected', 'My collected cards · 500'), ('locked', 'Locked')])
                        Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(visualDensity: VisualDensity.compact, label: Text(o.$2), selected: show == o.$1, onSelected: (_) => setState(() => show = o.$1))),
                    ]),
                  ),
                ]),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 6, crossAxisSpacing: 6),
                  itemCount: all.length,
                  itemBuilder: (context, i) => _tile(s, all[i].id.split(':').last, mineIds),
                ),
              ),
            ]),
          ),
        ),
      );
    });
  }
}
