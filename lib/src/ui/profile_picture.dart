import 'package:flutter/material.dart';

import '../data/catalog.dart' show Item;
import '../data/tcg_book.dart' show cardItem, TcgBook;
import '../data/identity.dart';
import '../data/share_profile.dart' show setLook;
import '../data/vw_friends.dart';
import 'net_image.dart';
import 'profiles.dart' show orderedRiotProfiles;
import 'collectors.dart' show parseBg, encodeBg, cardShape, shapedArt, ShapePick;
import 'dart:math' as math;
import 'theme.dart';
import 'widgets.dart';
import 'wishcoin.dart';
import '../data/card_book.dart';
import '../engine/engine.dart' show fmt;
import 'premium_tabs.dart';

/// Your picture (36.0: one for everything): the one you chose, else your first
/// Riot account's player card. No image is uploaded: everyone sees the card
/// from the game's own card art.
String ownPicture(AppScope s) {
  final own = '${s.data.root['pfp'] ?? ''}'.toLowerCase();
  return own.isNotEmpty ? own : '${s.data.root['collectorPfp'] ?? ''}'.toLowerCase();
}

String myPicture(AppScope s) {
  final own = ownPicture(s);
  if (own.isNotEmpty) return own;
  // 10.0: your first account in your account order gives the automatic picture.
  for (final e in orderedRiotProfiles(s)) {
    final c = Identities.of(s, e.key).card;
    if (c.isNotEmpty) return c;
  }
  return '';
}

/// Your background ("id@x,y,zoom").
String myBackground(AppScope s) {
  final own = '${s.data.root['vwBg'] ?? ''}';
  return own.isNotEmpty ? own : '${s.data.root['collectorBg'] ?? ''}';
}

void setMyBackground(AppScope s, String v) {
  setLook(s.data, bg: v);
  s.data.save();
}

/// 24.0.1: a picture's art. Player cards are a bare uuid (as before); any
/// other collected card (skins, buddies, sprays, card games…) is its full id.
String pictureArt(AppScope s, String pfp) {
  // 27.2: a picture can carry its crop ("id@x,y,zoom"); the art is the id's.
  final raw = pfp, at = pfp.indexOf('@');
  if (at >= 0) pfp = pfp.substring(0, at);
  if (pfp.isEmpty) return '';
  if (pfp.contains(':')) {
    final kind = pfp.startsWith('tcg:') ? '' : pfp.split(':').first;
    if (kind.isNotEmpty) s.catalog.ensure(kind);
    TcgBook.instance.ensureCards([pfp]);
    return shapedArt(cardItem(s.catalog, pfp), raw);
  }
  s.catalog.ensure('playercards');
  return shapedArt(s.catalog.item('playercards:${pfp.toLowerCase()}'), raw);
}

/// The name of a picture's card ('' when unknown).
String pictureName(AppScope s, String pfp) {
  final at = pfp.indexOf('@');
  if (at >= 0) pfp = pfp.substring(0, at);
  if (pfp.isEmpty) return '';
  final it = pfp.contains(':') ? cardItem(s.catalog, pfp) : s.catalog.item('playercards:${pfp.toLowerCase()}');
  return it.known && it.name != 'Card' ? it.name : '';
}

void setMyPicture(AppScope s, String card) {
  setLook(s.data, pfp: card.toLowerCase());
  s.data.save();
  VwFriends.instance.load(force: true);
}

/// Pick your picture: your accounts' cards first, then every card in the game.
class PicturePicker extends StatefulWidget {
  const PicturePicker({super.key});
  @override
  State<PicturePicker> createState() => _PicturePickerState();
}

class _PicturePickerState extends State<PicturePicker> {
  String q = '', show = 'all', sort = 'name';
  // 27.2: which kinds of your collected cards to show.
  Set<String> kinds = {};

  String get _current => ownPicture(AppScope.of(context));

  /// Saves the choice, then opens crop & move for it.
  Future<void> _set(AppScope s, String id, String name) async {
    setMyPicture(s, id);
    if (!mounted) return;
    toast(context, 'Picture changed to $name.');
    await Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => PictureAdjust(pfp: id, title: 'Crop & move', onSave: (v) => setMyPicture(s, v)),
    ));
  }

  /// Cards you collected are a picture for 5,000 WishCoins (43.0), others for
  /// what the card is worth.
  static const kCollectedPicture = 5000;
  bool _collected(AppScope s, String id) => CardBook(s.data).count('playercards:$id') > 0;
  int _price(AppScope s, Item it) => _collected(s, it.id.split(':').last) ? kCollectedPicture : math.max(kCollectedPicture, cardPrice(s.data, it));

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
      final ok = await confirm(context, title: 'Unlock this picture?', message: '$name as your VALOWISH picture for ${wishCoins(price)}. It stays unlocked, so you can switch back to it for free. (It doesn\'t add the card to your collection.) Your Riot accounts\' cards are always free.', ok: 'Unlock');
      if (!ok || !mounted) return;
      if (!book.unlockPicture(id, price, name)) return;
    }
    await _set(s, id, name);
  }

  /// Any collected card as your picture: paid once, then free.
  Future<void> _pickAny(AppScope s, Item it) async {
    final book = CardBook(s.data);
    if (!book.pictureUnlocked(it.id)) {
      if (book.coins < kCollectedPicture) {
        toast(context, 'This picture costs ${wishCoins(kCollectedPicture)}. You have ${wishCoins(book.coins)}.');
        return;
      }
      final ok = await confirm(context, title: 'Unlock this picture?', message: '${it.name} as your VALOWISH picture for ${wishCoins(kCollectedPicture)}. It stays unlocked, so you can switch back to it for free.', ok: 'Unlock');
      if (!ok || !mounted) return;
      if (!book.unlockPicture(it.id, kCollectedPicture, it.name)) return;
    }
    await _set(s, it.id, it.name);
  }

  Widget _anyTile(AppScope s, Item it) {
    final on = pictureId(_current) == it.id.toLowerCase() || pictureId(_current) == it.id;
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
                  color: const VColor(0xCC000000),
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [const WishCoin(size: 11), const SizedBox(width: 3), Text(fmt(kCollectedPicture), style: VText.m(8, color: VColors.white))]),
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
    final on = pictureId(_current) == id;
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
                  color: const VColor(0xCC000000),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.m(8, color: VColors.white)),
                ),
              ),
            if (!free && label == null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: const VColor(0xCC000000),
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [const WishCoin(size: 11), const SizedBox(width: 3), Text(fmt(_price(s, it)), style: VText.m(8, color: VColors.white))]),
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
      ].where((it) => it.known && it.name != 'Card' && (it.small.isNotEmpty || it.icon.isNotEmpty) && words.every(it.name.toLowerCase().contains) && (kinds.isEmpty || kinds.contains(it.kind.startsWith('tcg:') ? 'tcg' : it.kind))).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      final w = MediaQuery.sizeOf(context).width;
      final cols = (w.clamp(0, 1100) / 96).floor().clamp(3, 11);
      return Scaffold(
        appBar: AppBar(title: Text('Your picture', style: VText.d(22, weight: FontWeight.w900)), actions: [
          if (_current.isNotEmpty)
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PictureAdjust(pfp: _current, onSave: (v) => setMyPicture(s, v)))),
              icon: const Icon(Icons.crop, size: 18),
              label: const Text('Crop & move'),
            ),
        ]),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: CustomScrollView(slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                sliver: SliverList.list(children: [
                  Muted('Your picture shows on your profile and everywhere you do: friends, search, trades, parties and leaderboards. Your Riot accounts\' cards are free, any card you collected in Minigames (every kind and card game) costs ${fmt(kCollectedPicture)} WishCoins, and any other player card is unlocked once for what the card is worth. Player cards come as a square, a banner or tall. After you pick, crop and move it.', size: 13),
                  const SizedBox(height: 10),
                  // 27.2: one search and the filters for every section.
                  TextField(
                    onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search every card below', isDense: true),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final k in const [('skins', 'Skins', Icons.gps_fixed), ('buddies', 'Buddies', Icons.key), ('sprays', 'Sprays', Icons.format_paint_outlined), ('flex', 'Flex', Icons.auto_awesome), ('tcg', 'Card games', Icons.style)])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: PremiumChip(
                            avatar: Icon(k.$3, size: 16),
                            label: Text(k.$2),
                            selected: kinds.contains(k.$1),
                            onSelected: (v) => setState(() => kinds = v ? {...kinds, k.$1} : ({...kinds}..remove(k.$1))),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () {
                      setMyPicture(s, '');
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.autorenew, size: 18),
                    label: const Text('Use my Riot card (automatic)'),
                  ),
                  const SizedBox(height: 14),
                  Text('Your accounts\' cards', style: VText.d(18, weight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  if (mine.isEmpty) const Muted('Add a Riot account to use the card you have on in the game.', size: 12),
                ]),
              ),
              if (mine.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid.count(crossAxisCount: cols, mainAxisSpacing: 6, crossAxisSpacing: 6, children: [for (final m in mine) _tile(s, m.$1, mineIds, label: m.$2)]),
                ),
              // 24.0.1: any card you collected, of every kind and card game.
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                sliver: SliverList.list(children: [
                  Text('Your collected cards, ${collected.length}', style: VText.d(18, weight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  Muted('Skins, buddies, sprays, flex and cards from every card game you collected in Minigames: ${fmt(kCollectedPicture)} WishCoins each, once.', size: 12),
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
                  Text('Every card in the game, ${all.length}', style: VText.d(18, weight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Row(children: [
                    const Expanded(child: Muted('Use the search at the top.', size: 11)),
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
                      for (final o in const [('all', 'All'), ('free', 'Free for me'), ('collected', 'My collected cards'), ('locked', 'Locked')])
                        Padding(padding: const EdgeInsets.only(right: 6), child: PremiumChip(visualDensity: VisualDensity.compact, label: Text(o.$2), selected: show == o.$1, onSelected: (_) => setState(() => show = o.$1))),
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


// ---------------------------------------------------------------- 27.2 crops

/// A picture with its crop applied ("id@x,y,zoom"), filling its box.
class PicArt extends StatelessWidget {
  const PicArt({super.key, required this.pfp, this.fallback});
  final String pfp;
  final Widget? fallback;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final url = pictureArt(s, pfp);
    if (url.isEmpty) return fallback ?? const SizedBox();
    final c = parseBg(pfp);
    final a = Alignment(c.x, c.y);
    return ClipRect(
      child: Transform.scale(
        scale: c.z,
        alignment: a,
        child: webImage(url, fit: BoxFit.cover, alignment: a, errorBuilder: (_, __, ___) => fallback ?? const SizedBox()),
      ),
    );
  }
}

/// The picture id without its crop.
String pictureId(String pfp) {
  final at = pfp.indexOf('@');
  return at < 0 ? pfp : pfp.substring(0, at);
}

/// Crop and move a picture (your VALOWISH picture, or your collector one):
/// drag to move, pinch or slide to zoom. [onSave] gets the new "id@x,y,zoom".
class PictureAdjust extends StatefulWidget {
  const PictureAdjust({super.key, required this.pfp, required this.onSave, this.title = 'CROP & MOVE'});
  final String pfp, title;
  final void Function(String) onSave;
  @override
  State<PictureAdjust> createState() => _PictureAdjustState();
}

class _PictureAdjustState extends State<PictureAdjust> {
  late final c = parseBg(widget.pfp);
  late double x = c.x, y = c.y, z = c.z;
  late String shape = cardShape(widget.pfp);
  double startZ = 1;

  @override
  Widget build(BuildContext context) {
    final id = pictureId(widget.pfp);
    final size = math.min(MediaQuery.sizeOf(context).width - 64, 320.0);
    final cur = encodeBg(id, x, y, z, shape);
    final s = AppScope.of(context), it = id.contains(':') ? cardItem(s.catalog, id) : s.catalog.item('playercards:${id.toLowerCase()}');
    return Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: [
        TextButton(onPressed: () => setState(() {
          x = 0;
          y = 0;
          z = 1;
        }), child: const Text('Reset')),
        TextButton(onPressed: () {
          widget.onSave(cur);
          Navigator.pop(context);
        }, child: const Text('Save')),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Muted('Drag the picture to move it, pinch or use the slider to zoom. Everyone sees the same crop.', size: 13),
        const SizedBox(height: 16),
        if (it.kind == 'playercards' && it.known) ...[ShapePick(item: it, value: shape.isEmpty ? 's' : shape, onPick: (v) => setState(() => shape = v == 's' ? '' : v)), const SizedBox(height: 18)],
        Center(
          child: GestureDetector(
            onScaleStart: (_) => startZ = z,
            onScaleUpdate: (d) => setState(() {
              x = (x - d.focalPointDelta.dx / (size / 2) / z).clamp(-1.0, 1.0);
              y = (y - d.focalPointDelta.dy / (size / 2) / z).clamp(-1.0, 1.0);
              if (d.pointerCount > 1) z = (startZ * d.scale).clamp(1.0, 4.0);
            }),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(border: Border.all(color: VColors.red, width: 2), boxShadow: [BoxShadow(color: VColors.red.withValues(alpha: 0.3), blurRadius: 24)]),
              child: Stack(fit: StackFit.expand, children: [
                PicArt(pfp: cur),
                const Positioned(right: 8, bottom: 8, child: IgnorePointer(child: Icon(Icons.open_with, color: VColors.white70))),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(children: [
          const Icon(Icons.zoom_out, color: VColors.muted),
          Expanded(child: Slider(value: z, min: 1, max: 4, onChanged: (v) => setState(() => z = v))),
          const Icon(Icons.zoom_in, color: VColors.muted),
          SizedBox(width: 48, child: Text('${z.toStringAsFixed(1)}×', style: VText.b(13, weight: FontWeight.w800))),
        ]),
        Row(children: [
          const SizedBox(width: 72, child: Text('Left/right')),
          Expanded(child: Slider(value: x, min: -1, max: 1, onChanged: (v) => setState(() => x = v))),
        ]),
        Row(children: [
          const SizedBox(width: 72, child: Text('Up/down')),
          Expanded(child: Slider(value: y, min: -1, max: 1, onChanged: (v) => setState(() => y = v))),
        ]),
      ]),
    );
  }
}

