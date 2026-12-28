// VALOWISH 41.0: My Gear laid out like VALORANT's Collection: every gun on one
// board, then a page per gun with its skins, levels, variants and buddies.
part of 'my_gear_screen.dart';

const _kCategories = {
  'sidearms': 'Sidearms',
  'smgs': 'SMGs',
  'shotguns': 'Shotguns',
  'rifles': 'Rifles',
  'snipers': 'Sniper rifles',
  'machineguns': 'Machine guns',
  'melee': 'Melee',
};

/// The game's four columns of guns.
const _kBoard = [
  ['sidearms'],
  ['smgs', 'shotguns', 'melee'],
  ['rifles'],
  ['snipers', 'machineguns'],
];

String _chromaName(Chroma c, int i) {
  final n = c.name.split('\n').last.replaceAll(RegExp(r'^.*\(|\)$'), '').trim();
  return i == 0 ? 'Base variant' : n.isEmpty ? 'Variant $i' : n;
}

/// The Collection's deep blue, with thin slanted lines.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.child, this.glow});
  final Widget child;
  final Color? glow;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xFF131A22), VColor(0xFF0D1720), VColor(0xFF10263A)], stops: [0, 0.55, 1]),
        ),
        child: CustomPaint(painter: _Lines(glow), child: child),
      );
}

class _Lines extends CustomPainter {
  _Lines(this.glow);
  final Color? glow;
  @override
  void paint(Canvas canvas, Size size) {
    if (glow != null) {
      final r = Rect.fromCircle(center: Offset(size.width * 0.62, size.height * 0.42), radius: size.longestSide * 0.42);
      canvas.drawRect(Offset.zero & size, Paint()..shader = RadialGradient(colors: [glow!.withValues(alpha: 0.22), glow!.withValues(alpha: 0)]).createShader(r));
    }
    final p = Paint()
      ..color = VColors.white.withValues(alpha: 0.03)
      ..strokeWidth = 1;
    for (var x = -size.height; x < size.width + size.height; x += 190) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), p);
      canvas.drawLine(Offset(x + 70, 0), Offset(x + 70 - size.height, size.height), p);
    }
  }

  @override
  bool shouldRepaint(_Lines old) => old.glow != glow;
}

/// One gun on the board: its skin, its buddy, its name.
class _GunTile extends StatefulWidget {
  const _GunTile({required this.weapon, required this.gun, required this.random, required this.silhouette, required this.onTap, required this.onBuddy, this.onMenu});
  final Weapon weapon;
  final Map gun;
  final bool random;
  final String silhouette;
  final VoidCallback onTap;
  final VoidCallback? onBuddy;
  final void Function(Offset at)? onMenu;
  @override
  State<_GunTile> createState() => _GunTileState();
}

class _GunTileState extends State<_GunTile> {
  bool over = false;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), g = widget.gun;
    final it = s.catalog.item('${g['SkinID'] ?? ''}'.toLowerCase());
    final chroma = it.chromas.where((c) => c.id.toLowerCase() == '${g['ChromaID'] ?? ''}'.toLowerCase()).firstOrNull;
    final buddyId = g['CharmID'] == null ? null : s.catalog.idForRiot('buddies', '${g['CharmID']}');
    final buddy = buddyId == null ? null : s.catalog.item(buddyId);
    final plain = it.isDefault || !it.known;
    final c = widget.random ? VColors.red : plain ? VColors.lineHi : itemColor(it);
    final name = widget.random ? 'Random favorite' : plain ? 'Standard' : it.name;
    return Semantics(
      button: true,
      label: '${widget.weapon.name}, $name',
      child: MouseRegion(
        onEnter: (_) => setState(() => over = true),
        onExit: (_) => setState(() => over = false),
        child: GestureDetector(
          onSecondaryTapUp: widget.onMenu == null ? null : (d) => widget.onMenu!(d.globalPosition),
          child: Material(
            color: over ? VColors.white.withValues(alpha: 0.09) : VColors.white.withValues(alpha: 0.045),
            shape: Border.all(color: over ? VColors.text : VColors.white.withValues(alpha: 0.16)),
            child: InkWell(
              onTap: widget.onTap,
              onLongPress: widget.onMenu == null ? null : () {
                final box = context.findRenderObject()! as RenderBox;
                widget.onMenu!(box.localToGlobal(box.size.center(Offset.zero)));
              },
              child: LayoutBuilder(builder: (context, box) {
                final low = box.maxHeight < 104;
                return Stack(fit: StackFit.expand, children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(10, 8, buddy != null ? 26 : 10, low ? 25 : 43),
                    child: AnimatedScale(
                      scale: over ? 1.05 : 1,
                      duration: const Duration(milliseconds: 160),
                      child: widget.random
                          ? Stack(alignment: Alignment.center, children: [
                              if (widget.silhouette.isNotEmpty) Positioned.fill(child: webImage(widget.silhouette, fit: BoxFit.contain, color: const VColor(0xFF05090E), colorBlendMode: BlendMode.srcIn)),
                              const Icon(Icons.shuffle, size: 30, color: VColors.text),
                            ])
                          : gunArt(it, chroma, height: box.maxHeight),
                    ),
                  ),
                  Positioned(
                    left: 9,
                    right: 36,
                    bottom: 7,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(low && (plain || widget.random) ? '${widget.weapon.name}, ${name.toLowerCase()}' : name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700)),
                      if (!low) Text(widget.weapon.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w600, color: VColors.muted)),
                    ]),
                  ),
                  if (widget.onBuddy != null)
                    Positioned(
                      right: 2,
                      bottom: 4,
                      child: Tooltip(
                        message: buddy != null && buddy.known ? buddy.name : 'Add a buddy',
                        child: InkResponse(
                          onTap: widget.onBuddy,
                          radius: 22,
                          child: SizedBox(
                            width: 34,
                            height: 40,
                            child: buddy != null && buddy.known ? Art(buddy, height: 38) : Icon(Icons.add, size: 16, color: over ? VColors.text : VColors.dim),
                          ),
                        ),
                      ),
                    ),
                  // The skin's edition, as the line under the tile.
                  Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 2, color: c.withValues(alpha: plain && !widget.random ? 0.5 : 0.95))),
                ]);
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// The game's wheel of four sprays and flexes.
class _Wheel extends StatelessWidget {
  const _Wheel({required this.exprs, required this.size, required this.onTap, this.selected = -1, this.preview, this.readOnly = false});
  final bool readOnly;
  final List<_Expr> exprs;
  final double size;
  final void Function(int slot) onTap;
  final int selected;

  /// What is about to go in the selected slot.
  final Item? preview;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    const at = [Alignment(0, -0.86), Alignment(0.86, 0), Alignment(0, 0.86), Alignment(-0.86, 0)];
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _WheelPainter(selected),
        child: Stack(children: [
          for (final (i, e) in exprs.take(4).indexed)
            Align(
              alignment: at[i],
              child: Builder(builder: (context) {
                final it = i == selected && preview != null ? preview! : s.catalog.item(s.catalog.idForRiot(e.kind, e.asset) ?? '');
                return Tooltip(
                  message: it.known ? it.name : 'Empty slot',
                  child: InkResponse(
                    onTap: () => onTap(i),
                    radius: size * 0.17,
                    child: SizedBox.square(dimension: size * 0.27, child: it.known ? Art(it, height: size * 0.27) : Icon(readOnly ? Icons.remove : Icons.add, color: VColors.muted)),
                  ),
                );
              }),
            ),
        ]),
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.selected);
  final int selected;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2 - 1;
    final fill = Paint()..color = VColors.white.withValues(alpha: 0.05);
    canvas.drawCircle(c, r, fill);
    if (selected >= 0) {
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..arcTo(Rect.fromCircle(center: c, radius: r), -math.pi * 0.75 + selected * math.pi / 2, math.pi / 2, false)
        ..close();
      canvas.drawPath(path, Paint()..color = VColors.red.withValues(alpha: 0.28));
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = VColors.white.withValues(alpha: 0.24);
    canvas.drawCircle(c, r, line);
    canvas.drawCircle(c, r * 0.36, line);
    canvas.drawCircle(c, r * 0.07, line);
    for (var i = 0; i < 4; i++) {
      final a = math.pi / 4 + i * math.pi / 2, d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + d * (r * 0.36), c + d * r, line);
    }
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.selected != selected;
}

/// The player card as the game stands it up: level, name and title on it.
class _CardStand extends StatelessWidget {
  const _CardStand({required this.card, required this.title, required this.name, required this.level, required this.onCard, required this.onTitle});
  final Item card, title;
  final String name;
  final int level;
  final VoidCallback? onCard, onTitle;
  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 0.42,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: Material(
              color: VColors.panel2,
              child: InkWell(
                onTap: onCard,
                child: Stack(fit: StackFit.expand, children: [
                  if (card.known) webImage(card.icon.isNotEmpty ? card.icon : card.small, fit: BoxFit.cover) else Icon(onCard == null ? Icons.portrait : Icons.add_photo_alternate_outlined, color: VColors.muted),
                  const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.center, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xE6000000)]))),
                ]),
              ),
            ),
          ),
          Positioned(left: 0, right: 0, top: 0, child: Container(height: 3, color: VColors.white.withValues(alpha: 0.85))),
          if (level > 0)
            Positioned(
              left: 0,
              right: 0,
              top: -10,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: ShapeDecoration(color: const Color(0xFF2B2018), shape: StadiumBorder(side: BorderSide(color: const Color(0xFFE6C599).withValues(alpha: 0.9)))),
                  child: Text('$level', style: VText.b(12, weight: FontWeight.w800, color: const Color(0xFFF3E3C6))),
                ),
              ),
            ),
          Positioned(
            left: 4,
            right: 4,
            bottom: 8,
            child: InkWell(
              onTap: onTitle,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (name.isNotEmpty) Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800, color: Colors.white)),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Flexible(child: Text(title.known ? title.name : 'No title', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700, color: const Color(0xFFE6C599)))),
                  if (onTitle != null) ...const [SizedBox(width: 4), Icon(Icons.edit, size: 12, color: Colors.white70)],
                ]),
              ]),
            ),
          ),
        ]),
      );
}

// ---------------------------------------------------------------- the board

Widget _boardName(String t, {TextAlign align = TextAlign.center}) => Text(t.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: align, style: VText.d(20, weight: FontWeight.w900));

/// 42.0: every gun by its kind, the card and the wheel, for My Gear and for
/// profiles. Without a list of its own: put it in one.
class _GunsBoard extends StatelessWidget {
  const _GunsBoard({required this.guns, required this.tile, required this.stand, required this.wheel, this.under, this.height = 700});
  final List<(Weapon, Map)> guns;
  final Widget Function(Weapon w, Map g) tile;
  final Widget stand;
  final Widget Function(double size) wheel;

  /// Below the wheel.
  final Widget? under;

  /// How tall the board is when it has the game's columns.
  final double height;

  List<(Weapon, Map)> _of(String c) => [for (final g in guns) if (g.$1.category == c) g];

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 900) {
          final cols = box.maxWidth >= 600 ? 3 : 2;
          final tileW = (box.maxWidth - 10 * (cols - 1)) / cols;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              SizedBox(width: (box.maxWidth * 0.37).clamp(112.0, 190.0), child: stand),
              const SizedBox(width: 16),
              Expanded(
                child: Column(children: [
                  _boardName('Expressions'),
                  const SizedBox(height: 10),
                  LayoutBuilder(builder: (context, b) => wheel(math.min(b.maxWidth, 250))),
                  if (under != null) ...[const SizedBox(height: 12), under!],
                ]),
              ),
            ]),
            for (final c in _kCategories.entries)
              if (_of(c.key) case final l when l.isNotEmpty) ...[
                Padding(padding: const EdgeInsets.only(top: 22, bottom: 10), child: _boardName(c.value, align: TextAlign.start)),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  // Two in a row: the Phantom and the Vandal stay side by side, the Warden under them.
                  for (final g in cols == 2 ? [...l.where((x) => x.$1.name != 'Warden'), ...l.where((x) => x.$1.name == 'Warden')] : l)
                    SizedBox(width: c.key == 'melee' && l.length == 1 ? box.maxWidth : tileW - 0.01, height: 118, child: tile(g.$1, g.$2)),
                ]),
              ]
              else
                const SizedBox(),
          ]);
        }
        const gap = 10.0, head = 44.0;
        final apart = (box.maxWidth * 0.017).clamp(12.0, 54.0);
        Widget column(List<String> cats) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, c) in cats.indexed) ...[
                SizedBox(height: head, child: Align(alignment: i == 0 ? Alignment.topCenter : Alignment.center, child: _boardName(_kCategories[c]!))),
                for (final (j, g) in _of(c).indexed) Expanded(child: Padding(padding: EdgeInsets.only(bottom: j == _of(c).length - 1 ? 0 : gap), child: tile(g.$1, g.$2))),
              ],
            ]);
        return SizedBox(
          height: height,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final c in _kBoard) Expanded(flex: 10, child: Padding(padding: EdgeInsets.only(right: apart), child: column(c))),
            Expanded(
              flex: 9,
              child: Column(children: [
                SizedBox(height: head + 8, child: Align(alignment: Alignment.topCenter, child: _boardName('Player card'))),
                Expanded(child: stand),
                SizedBox(height: head + 4, child: Center(child: _boardName('Expressions'))),
                wheel(height * 0.29),
                if (under != null) ...[const SizedBox(height: 8), under!],
              ]),
            ),
          ]),
        );
      });
}

/// Someone's gear the way the game shows it: a tap opens a skin, a buddy, the
/// card or an expression. [lo] has the shape Riot gives (see [loadoutToVirtual]).
class GearBoard extends StatelessWidget {
  const GearBoard({super.key, required this.lo, this.name = '', this.level = 0});
  final Map lo;
  final String name;
  final int level;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), id = asMap(lo['Identity']);
    final byWeapon = {for (final w in s.catalog.weaponList) w.id.toLowerCase(): w};
    final given = {for (final g in asList(lo['Guns']).whereType<Map>()) '${g['ID']}'.toLowerCase(): g};
    // Guns it says nothing about have their standard skin.
    final guns = [
      for (final w in byWeapon.values)
        (w, given[w.id.toLowerCase()] ?? {'ID': w.id, 'SkinID': s.catalog.kind('skins').where((x) => x.weapon == w.name && x.isDefault).firstOrNull?.id ?? ''}),
    ]..sort((a, b) => a.$1.order.compareTo(b.$1.order));
    final card = s.catalog.item('playercards:${'${id['PlayerCardID'] ?? ''}'.toLowerCase()}'), title = s.catalog.item('playertitles:${'${id['PlayerTitleID'] ?? ''}'.toLowerCase()}');
    final exprs = _expressions(lo);
    while (exprs.length < 4) {
      exprs.add(_Expr('', '', 'sprays'));
    }
    void open(Item it) {
      if (it.known) openSkin(context, it.id);
    }

    final w = MediaQuery.sizeOf(context).width;
    return ClipPath(
      clipper: ShapeBorderClipper(shape: cutShape(cut: 16)),
      child: _Backdrop(
        child: Padding(
          padding: EdgeInsets.all(w < 700 ? 13 : 22),
          child: _GunsBoard(
            guns: guns,
            height: math.max(620, math.min(w * 0.5, 860)),
            tile: (w, g) {
              final bid = '${g['CharmID'] ?? ''}'.isEmpty ? null : s.catalog.idForRiot('buddies', '${g['CharmID']}'), buddy = bid == null ? null : s.catalog.item(bid);
              return _GunTile(
                weapon: w,
                gun: g,
                random: false,
                silhouette: '',
                onTap: () => open(s.catalog.item('${g['SkinID'] ?? ''}'.toLowerCase())),
                onBuddy: buddy != null && buddy.known ? () => open(buddy) : null,
              );
            },
            stand: _CardStand(card: card, title: title, name: name, level: level, onCard: card.known ? () => open(card) : null, onTitle: null),
            wheel: (size) => _Wheel(exprs: exprs, size: size, readOnly: true, onTap: (i) => open(s.catalog.item(s.catalog.idForRiot(exprs[i].kind, exprs[i].asset) ?? ''))),
          ),
        ),
      ),
    );
  }
}

/// A profile's saved gear ({card, title, sprays, guns: [{weapon, skin, chroma,
/// buddy}]}) in the shape Riot gives.
Map<String, dynamic> gearToVirtual(AppScope s, Map gear) {
  final byName = {for (final w in s.catalog.weaponList) ...{w.name.toLowerCase(): w.id, w.id.toLowerCase(): w.id}};
  final sprays = [for (final x in asList(gear['sprays'])) x is Map ? '${x['kind'] == 'flex' ? 'flex' : 'sprays'}:${_bareId(x['asset'])}' : '${x ?? ''}'];
  return {
    'Identity': {'PlayerCardID': _bareId(gear['card']), 'PlayerTitleID': _bareId(gear['title'])},
    'Guns': [
      for (final g in asList(gear['guns']).whereType<Map>())
        if (byName['${g['weapon'] ?? ''}'.toLowerCase()] ?? byName[s.catalog.item('${g['skin'] ?? ''}'.toLowerCase()).weapon.toLowerCase()] case final id?)
          {'ID': id, 'SkinID': '${g['skin'] ?? ''}'.toLowerCase(), 'ChromaID': '${g['chroma'] ?? ''}', 'CharmID': '${g['buddy'] ?? ''}'.isEmpty ? null : _bareId(g['buddy'])},
    ],
    'Expressions': [
      for (final (i, x) in sprays.take(4).indexed) {'EquipSlotID': i < kSpraySlots.length ? kSpraySlots[i] : '$i', 'AssetID': _bareId(x), 'TypeID': x.startsWith('flex') ? _kFlexType : _kSprayType},
    ],
  };
}

extension _GearBoard on _MyGearScreenState {
  List<(Weapon, Map)> _guns(AppScope s, Map lo) {
    final byWeapon = {for (final w in s.catalog.weaponList) w.id.toLowerCase(): w};
    return [
      for (final g in (lo['Guns'] as List? ?? const []).whereType<Map>())
        if (byWeapon['${g['ID']}'.toLowerCase()] case final w?) (w, g),
    ]..sort((a, b) => a.$1.order.compareTo(b.$1.order));
  }

  Widget _tileFor(BuildContext context, AppScope s, Weapon w, Map g) => _GunTile(
        weapon: w,
        gun: g,
        random: !_lo && _shuffleOn(s).contains(w.id.toLowerCase()),
        silhouette: _stats(w.id)?.icon ?? '',
        onTap: () => _openWeapon(context, s, w),
        onBuddy: w.category == 'melee' ? null : () => _openWeapon(context, s, w, buddies: true),
        onMenu: (at) => _gunMenu(context, s, w, g, at),
      );

  Future<void> _gunMenu(BuildContext context, AppScope s, Weapon w, Map g, Offset at) async {
    final screen = MediaQuery.sizeOf(context);
    PopupMenuItem<VoidCallback> row(IconData i, String t, VoidCallback on) =>
        PopupMenuItem(value: on, child: Row(children: [Icon(i, size: 19, color: VColors.red), const SizedBox(width: 12), Flexible(child: Text(t, style: VText.b(14, weight: FontWeight.w700)))]));
    final pick = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, screen.width - at.dx, screen.height - at.dy),
      items: [
        row(Icons.checkroom, 'Skins', () => _openWeapon(context, s, w)),
        if (w.category != 'melee') row(Icons.attachment, 'Buddies', () => _openWeapon(context, s, w, buddies: true)),
        row(Icons.casino_outlined, 'Random skin now', () => _rerollSkin(s, w)),
        if (w.category != 'melee') row(Icons.casino_outlined, 'Random buddy now', () => _rerollBuddy(s, w, g)),
        if (!_lo) row(Icons.shuffle, _shuffleOn(s).contains(w.id.toLowerCase()) ? 'Random favorite: turn off' : 'Random favorite each match', () => _randomFavorite(s, w)),
      ],
    );
    pick?.call();
  }

  /// What's on the account and what can be done with it.
  Widget _top(BuildContext context, AppScope s, Map lo) {
    final t = _lo ? loadoutTotals(s, asMap(_record(s)?['items'])) : null;
    return Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, alignment: WrapAlignment.spaceBetween, children: [
      if (t != null)
        Text.rich(TextSpan(children: [
          TextSpan(text: '${fmt(t.$1)} VP', style: VText.d(20, weight: FontWeight.w900, color: VColors.gold)),
          TextSpan(text: '   ${fmt(t.$2)} VP still to buy', style: VText.b(13, color: VColors.muted)),
        ]))
      else
        Tooltip(
          message: 'Follows your account every 15 seconds',
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 8, height: 8, decoration: const BoxDecoration(shape: BoxShape.circle, color: VColors.green)),
            const SizedBox(width: 8),
            Text('Equipped on ${s.riot.active?.riotId ?? 'your account'}', style: VText.b(13, weight: FontWeight.w700)),
          ]),
        ),
      Row(mainAxisSize: MainAxisSize.min, children: [
        ..._actions(context, s, lo),
        PopupMenuButton<String>(
          tooltip: 'How the guns are shown',
          icon: const Icon(Icons.tune, color: VColors.muted),
          onSelected: (v) => _setView(v),
          itemBuilder: (_) => [
            for (final v in const [('board', 'Collection, like the game'), ('cards', 'Big cards'), ('grid', 'Small cards')])
              CheckedPopupMenuItem(value: v.$1, checked: weaponView == v.$1, child: Text(v.$2)),
            if (weaponView != 'board') ...[
              const PopupMenuDivider(),
              for (final v in const [('game', 'Game order'), ('name', 'By name'), ('edition', 'Best edition first')])
                CheckedPopupMenuItem(value: 'sort:${v.$1}', checked: weaponSort == v.$1, child: Text(v.$2)),
            ],
          ],
        ),
      ]),
    ]);
  }

  Widget _stand(BuildContext context, AppScope s, Map lo) {
    final id = asMap(lo['Identity']);
    final a = _lo ? null : s.riot.active;
    return _CardStand(
      card: s.catalog.item('playercards:${'${id['PlayerCardID'] ?? ''}'.toLowerCase()}'),
      title: s.catalog.item('playertitles:${'${id['PlayerTitleID'] ?? ''}'.toLowerCase()}'),
      name: a?.gameName ?? '',
      level: a == null ? 0 : AccountCards.instance.of(a.puuid).level ?? (id['AccountLevel'] as num?)?.toInt() ?? 0,
      onCard: () => _openItems(context, s, 'playercards'),
      onTitle: () => _openItems(context, s, 'playertitles'),
    );
  }

  /// A random card, title or set of expressions.
  Widget _dices(AppScope s, List<_Expr> exprs) => PopupMenuButton<int>(
        tooltip: 'Random card, title or expressions',
        enabled: !busy,
        onSelected: (i) => switch (i) { 0 => _rerollCard(s, 'card'), 1 => _rerollCard(s, 'title'), _ => _rerollSpray(s, exprs[i - 2]) },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 0, child: Text('Random player card')),
          const PopupMenuItem(value: 1, child: Text('Random title')),
          for (var i = 0; i < math.min(4, exprs.length); i++) PopupMenuItem(value: i + 2, child: Text('Random expression, ${const ['top', 'right', 'bottom', 'left'][i]}')),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.casino_outlined, size: 18, color: VColors.muted), const SizedBox(width: 6), Text('Random', style: VText.b(13, weight: FontWeight.w700, color: VColors.muted))]),
        ),
      );

  Widget _board(BuildContext context, AppScope s, Map lo) => LayoutBuilder(builder: (context, box) {
        final guns = _guns(s, lo), exprs = _expressions(lo), wide = box.maxWidth >= 960;
        final side = wide ? (box.maxWidth * 0.028).clamp(20.0, 90.0) : 16.0;
        Widget wheel(double size) => _Wheel(exprs: exprs, size: size, onTap: (i) => _openItems(context, s, 'sprays', slot: i));
        return ListView(padding: EdgeInsets.fromLTRB(side, 12, side, wide ? 30 : 80), children: [
          _top(context, s, lo),
          SizedBox(height: wide ? 14 : 22),
          if (weaponView == 'board')
            _GunsBoard(
              guns: guns,
              height: math.max(570.0, math.min(box.maxHeight - 80, box.maxWidth * 0.56)),
              tile: (w, g) => _tileFor(context, s, w, g),
              stand: _stand(context, s, lo),
              wheel: wheel,
              under: _dices(s, exprs),
            )
          else if (!wide) ...[
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              SizedBox(width: (box.maxWidth * 0.34).clamp(112.0, 190.0), child: _stand(context, s, lo)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(children: [
                  _boardName('Expressions'),
                  const SizedBox(height: 10),
                  LayoutBuilder(builder: (context, b) => wheel(math.min(b.maxWidth, 250))),
                  const SizedBox(height: 12),
                  _dices(s, exprs),
                ]),
              ),
            ]),
            const SizedBox(height: 22),
            _weapons(context, s, _sorted(s, guns)),
          ] else
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _weapons(context, s, _sorted(s, guns))),
              const SizedBox(width: 26),
              SizedBox(
                width: 230,
                child: Column(children: [
                  const SizedBox(height: 10),
                  _stand(context, s, lo),
                  Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: _boardName('Expressions')),
                  wheel(220),
                ]),
              ),
            ]),
        ]);
      });

  List<(Weapon, Map)> _sorted(AppScope s, List<(Weapon, Map)> guns) {
    if (weaponSort == 'name') guns.sort((a, b) => a.$1.name.compareTo(b.$1.name));
    if (weaponSort == 'edition') {
      int rank(Map g) => s.catalog.item('${g['SkinID']}'.toLowerCase()).editionInfo?.rank ?? -1;
      guns.sort((a, b) => rank(b.$2).compareTo(rank(a.$2)));
    }
    return guns;
  }

  // -------------------------------------------------------------- pages

  Map _gunNow(Weapon w) => asList(loadout?['Guns']).whereType<Map>().firstWhere((g) => '${g['ID']}'.toLowerCase() == w.id.toLowerCase(), orElse: () => const {});

  Future<void> _openWeapon(BuildContext context, AppScope s, Weapon w, {bool buddies = false}) async {
    // Stars changed in the game since: bring them in before you pick.
    if (!_lo) unawaited(syncGearFavorites(s));
    s.catalog.ensure('buddies');
    await Navigator.of(context).push(MaterialPageRoute(
      settings: RouteSettings(name: '${w.name} in My Gear'),
      builder: (_) => _WeaponPage(
        weapon: w,
        any: _lo,
        startOnBuddies: buddies,
        silhouette: _stats(w.id)?.icon ?? '',
        gun: () => _gunNow(w),
        guns: () => asList(loadout?['Guns']).whereType<Map>().toList(),
        random: () => !_lo && _shuffleOn(s).contains(w.id.toLowerCase()),
        toggleRandom: () => _randomFavorite(s, w),
        equipSkin: (it, level, chroma) => _apply(it.isDefault ? 'Standard ${w.name}' : it.name, (lo) {
          for (final g in (lo['Guns'] as List).whereType<Map>()) {
            if ('${g['ID']}'.toLowerCase() == w.id.toLowerCase()) {
              g['SkinID'] = it.id;
              g['SkinLevelID'] = level;
              g['ChromaID'] = chroma;
            }
          }
        }),
        equipBuddy: (b) => _apply(b?.name ?? 'No buddy', (lo) {
          if (_lo) {
            for (final g in (lo['Guns'] as List).whereType<Map>()) {
              if ('${g['ID']}'.toLowerCase() == w.id.toLowerCase()) g['CharmID'] = b?.uuid;
            }
            return;
          }
          final (_, missing) = applyBuddies(s, lo, {w.id: b?.id ?? ''});
          if (missing.isNotEmpty) throw RiotException('No free copy of ${missing.first}: every copy you own is on another gun.');
        }),
      ),
    ));
  }

  Future<void> _openItems(BuildContext context, AppScope s, String kind, {int slot = 0}) => Navigator.of(context).push(MaterialPageRoute(
        settings: RouteSettings(name: '${switch (kind) { 'playercards' => 'Player cards', 'playertitles' => 'Titles', _ => 'Expressions' }} in My Gear'),
        builder: (_) => _ItemsPage(
          kind: kind,
          any: _lo,
          slot: slot,
          name: _lo ? '' : s.riot.active?.gameName ?? '',
          loadout: () => loadout ?? const {},
          equip: (it, slot) => switch (kind) {
            'playercards' => _apply('Player card', (lo) => (lo['Identity'] as Map)['PlayerCardID'] = it.uuid),
            'playertitles' => _apply('Title', (lo) => (lo['Identity'] as Map)['PlayerTitleID'] = it.uuid),
            _ => _apply(it.kind == 'flex' ? 'Flex' : 'Spray', (lo) => _setExpression(lo, kSpraySlots[slot], it.uuid, kind: it.kind == 'flex' ? 'flex' : 'sprays')),
          },
        ),
      ));
}

// ---------------------------------------------------------------- a page: browse on the left, look at it on the right

class _StageShell extends StatelessWidget {
  const _StageShell({required this.title, required this.stage, required this.bar, required this.browser, this.tabs = const [], this.tab = 0, this.onTab, this.glow});
  final String title;
  final List<String> tabs;
  final int tab;
  final ValueChanged<int>? onTab;
  final Widget stage, bar;

  /// The slivers of the browser: search, filters, tiles.
  final List<Widget> Function(BuildContext context, double width) browser;
  final Color? glow;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const VColor(0xFF0D1720),
        appBar: AppBar(
          title: Text(title.toUpperCase()),
          bottom: tabs.length < 2
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(56),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: PremiumTabs([for (final (i, t) in tabs.indexed) PTab('$i', t, i == 0 ? Icons.checkroom : Icons.key_outlined)], value: '$tab', fill: false, onChanged: (v) => onTab?.call(int.parse(v))),
                    ),
                  ),
                ),
        ),
        body: _Backdrop(
          glow: glow,
          child: LayoutBuilder(builder: (context, box) {
            if (box.maxWidth < 860) {
              return Column(children: [
                Expanded(
                  child: CustomScrollView(slivers: [
                    SliverToBoxAdapter(child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 300), child: Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 8), child: stage))),
                    ...browser(context, box.maxWidth),
                  ]),
                ),
                Container(
                  decoration: const BoxDecoration(color: VColor(0xF20D1218), border: Border(top: BorderSide(color: VColors.line))),
                  padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + MediaQuery.paddingOf(context).bottom),
                  child: bar,
                ),
              ]);
            }
            final left = (box.maxWidth * 0.27).clamp(320.0, 520.0);
            return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(width: left, child: CustomScrollView(slivers: browser(context, left))),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(28, 26, box.maxWidth * 0.045, 28),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: stage), const SizedBox(height: 14), bar]),
                ),
              ),
            ]);
          }),
        ),
      );
}

/// Search, filters and the lazy grid of things to pick.
List<Widget> _browser(BuildContext context,
    {required double width,
    required String hint,
    required ValueChanged<String> onSearch,
    required bool filters,
    required VoidCallback onFilters,
    required ItemFilter filter,
    required Widget filterBar,
    required int count,
    required Widget Function(int i) tile,
    List<Widget> chips = const [],
    double tileWidth = 96,
    double aspect = 1,
    int minCols = 3,
    bool none = false}) {
  final cols = math.max(minCols, ((width - 32 + 8) / (tileWidth + 8)).floor());
  return [
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search, size: 18), hintText: hint), onChanged: onSearch)),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Filters',
              child: IconButton.outlined(isSelected: filters || filter.active, onPressed: onFilters, icon: Icon(Icons.tune, size: 20, color: filter.active ? VColors.red : VColors.text)),
            ),
          ]),
          if (filters) ...[const SizedBox(height: 8), filterBar],
          if (chips.isNotEmpty) ...[const SizedBox(height: 10), Wrap(spacing: 6, runSpacing: 6, children: chips)],
        ]),
      ),
    ),
    if (count == 0)
      SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(28), child: Center(child: Muted(none ? 'You don\'t have any yet.' : 'Nothing here with that search or those filters.', size: 13))))
    else
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: aspect),
          itemCount: count,
          itemBuilder: (_, i) => tile(i),
        ),
      ),
  ];
}

/// One thing to pick: equipped (check), starred, locked, how many you have.
class _PickTile extends StatelessWidget {
  const _PickTile({required this.label, required this.selected, required this.onTap, required this.child, this.equipped = false, this.starred = false, this.locked = false, this.count = 0, this.color});
  final String label;
  final bool selected, equipped, starred, locked;
  final int count;
  final Color? color;
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 500),
        child: Semantics(
          button: true,
          selected: selected,
          label: '$label${equipped ? ', equipped' : ''}${locked ? ', not owned' : ''}',
          excludeSemantics: true,
          child: Material(
            color: selected ? VColors.white.withValues(alpha: 0.16) : VColors.white.withValues(alpha: 0.05),
            shape: Border.all(color: selected ? VColors.white : VColors.white.withValues(alpha: 0.2), width: selected ? 2 : 1),
            clipBehavior: Clip.hardEdge,
            child: InkWell(
              onTap: onTap,
              child: Stack(fit: StackFit.expand, children: [
                Opacity(opacity: locked ? 0.45 : 1, child: child),
                if (color != null) Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 2, color: color)),
                if (equipped) const Positioned(left: 4, top: 4, child: Icon(Icons.check, size: 20, color: VColors.white)),
                if (count > 1) Positioned(right: 5, top: 3, child: Text('×$count', style: VText.b(12, weight: FontWeight.w800))),
                if (starred) const Positioned(right: 4, bottom: 5, child: Icon(Icons.star, size: 17, color: VColors.gold)),
                if (locked) const Positioned(left: 5, bottom: 6, child: Icon(Icons.lock, size: 14, color: VColors.white)),
              ]),
            ),
          ),
        ),
      );
}

/// EQUIP as the game has it, with the star next to it.
class _EquipBar extends StatelessWidget {
  const _EquipBar({required this.label, required this.onEquip, this.starred, this.onStar, this.note = '', this.busy = false});
  final String label, note;
  final VoidCallback? onEquip, onStar;
  final bool? starred;
  final bool busy;
  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 860;
    final button = SizedBox(
      height: 48,
      width: phone ? null : 210,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: VColors.text,
          foregroundColor: VColors.bg,
          disabledBackgroundColor: VColors.white.withValues(alpha: 0.1),
          disabledForegroundColor: VColors.muted,
          shape: const RoundedRectangleBorder(),
        ),
        onPressed: busy ? null : onEquip,
        child: busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : FittedBox(child: Text(label, style: VText.d(18, weight: FontWeight.w900, color: onEquip == null ? VColors.muted : VColors.bg))),
      ),
    );
    final star = starred == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Tooltip(
              message: starred! ? 'Remove from favorites' : 'Favorite',
              child: SizedBox.square(
                dimension: 48,
                child: Material(
                  color: VColors.white.withValues(alpha: 0.07),
                  shape: Border.all(color: VColors.white.withValues(alpha: 0.25)),
                  child: InkWell(onTap: onStar, child: Icon(starred! ? Icons.star : Icons.star_border, color: starred! ? VColors.gold : VColors.text)),
                ),
              ),
            ),
          );
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
      if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(note, style: VText.b(13, weight: FontWeight.w700))),
      Row(children: [if (!phone) const Spacer(), if (star != null) star, phone ? Expanded(child: button) : button]),
    ]);
  }
}

// ---------------------------------------------------------------- one gun

class _WeaponPage extends StatefulWidget {
  const _WeaponPage(
      {required this.weapon,
      required this.any,
      required this.gun,
      required this.guns,
      required this.random,
      required this.toggleRandom,
      required this.equipSkin,
      required this.equipBuddy,
      required this.silhouette,
      this.startOnBuddies = false});
  final Weapon weapon;

  /// A saved loadout or preset: every skin and buddy, owned or not.
  final bool any, startOnBuddies;
  final String silhouette;
  final Map Function() gun;
  final List<Map> Function() guns;
  final bool Function() random;
  final Future<void> Function() toggleRandom;
  final Future<void> Function(Item it, String level, String chroma) equipSkin;
  final Future<void> Function(Item? buddy) equipBuddy;
  @override
  State<_WeaponPage> createState() => _WeaponPageState();
}

class _WeaponPageState extends State<_WeaponPage> {
  late int tab = widget.startOnBuddies ? 1 : 0;
  late bool random = widget.random();
  late String skin = _is('SkinID'), level = _is('SkinLevelID'), chroma = _is('ChromaID'), buddy = _is('CharmID');
  String q = '', bq = '';
  bool filters = false, busy = false, mineOnly = false;
  final ItemFilter filter = ItemFilter(sort: 'edition-desc'), buddyFilter = ItemFilter();

  String _is(String k) => '${widget.gun()[k] ?? ''}'.toLowerCase();

  Future<void> _do(Future<void> Function() f) async {
    setState(() => busy = true);
    await f();
    if (mounted) setState(() => busy = false);
  }

  Future<void> _star(AppScope s, Item it) async {
    if (it.kind == 'skins') {
      await toggleGearFavorite(context, s, it.id);
    } else {
      s.data.toggle('favorites', it.id);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) => tab == 0 ? _skins(context, s) : _buddies(context, s));

  _StageShell _shell(AppScope s, {required Widget stage, required Widget bar, required List<Widget> Function(BuildContext, double) browser, Color? glow}) => _StageShell(
        title: widget.weapon.name,
        tabs: [if (widget.weapon.category != 'melee') ...const ['Skins', 'Buddies']],
        tab: tab,
        onTab: (i) => setState(() {
          tab = i;
          filters = false;
        }),
        glow: glow,
        stage: stage,
        bar: bar,
        browser: browser,
      );

  Widget _skins(BuildContext context, AppScope s) {
    final up = s.riot.ownedUpgrades, d = s.data;
    // What's on the gun is yours, even before the list of what you own is in.
    bool has(Item x) => widget.any || x.isDefault || d.owns(x.id) || x.id.toLowerCase() == _is('SkinID');
    final all = [for (final it in s.catalog.kind('skins')) if (it.weapon == widget.weapon.name && it.levels.isNotEmpty) it];
    bool upgraded(Item x) => x.levels.skip(1).any((l) => up.contains(l.toLowerCase())) || x.chromas.skip(1).any((c) => up.contains(c.id.toLowerCase()));
    final now = widget.random() ? '' : _is('SkinID');
    final list = filter.apply(d, [for (final x in all) if (!mineOnly || has(x)) x], query: q, upgraded: upgraded, equipped: (x) => x.id.toLowerCase() == now);
    // Like the game: yours first (favorites before the rest), then what you don't have.
    int order(Item x) => !widget.any && !has(x) ? 3 : x.id.toLowerCase() == now ? 0 : d.favorites.contains(x.id) ? 1 : 2;
    final at = {for (final (i, x) in list.indexed) x.id: i};
    list.sort((a, b) => order(a) != order(b) ? order(a).compareTo(order(b)) : at[a.id]!.compareTo(at[b.id]!));

    var it = s.catalog.item(skin);
    if (!it.known || it.levels.isEmpty) it = all.where((x) => x.isDefault).firstOrNull ?? it;
    final mine = has(it);
    final ch = it.chromas.where((x) => x.id.toLowerCase() == chroma).firstOrNull ?? it.chromas.firstOrNull;
    final li = math.max(0, it.levels.indexWhere((l) => l.toLowerCase() == level));
    bool lvHas(int i) => widget.any || (mine && (i == 0 || up.contains(it.levels[i].toLowerCase()) || it.levels[i].toLowerCase() == _is('SkinLevelID')));
    bool chHas(int i) => widget.any || (mine && (i == 0 || up.contains(it.chromas[i].id.toLowerCase()) || it.chromas[i].id.toLowerCase() == _is('ChromaID')));
    final ci = ch == null ? 0 : it.chromas.indexOf(ch);
    final on = !random && !widget.random() && it.id.toLowerCase() == now && (it.levels.isEmpty || it.levels[li].toLowerCase() == _is('SkinLevelID')) && (ch == null || ch.id.toLowerCase() == _is('ChromaID'));
    final video = ci > 0 && ch!.video.isNotEmpty ? ch.video : li < it.levelInfo.length ? it.levelInfo[li].video : '';
    final favs = all.where((x) => d.favorites.contains(x.id) && d.owns(x.id)).length;
    final c = random || it.isDefault ? const VColor(0xFF4FB8E8) : itemColor(it);
    final phone = MediaQuery.sizeOf(context).width < 860;

    void select(Item x) => setState(() {
          random = false;
          skin = x.id.toLowerCase();
          final own = [for (final (i, l) in x.levels.indexed) if (widget.any || i == 0 || up.contains(l.toLowerCase())) l];
          // On the gun already: the level and variant it has there.
          level = skin == now ? _is('SkinLevelID') : own.last.toLowerCase();
          chroma = skin == now ? _is('ChromaID') : x.chromas.isEmpty ? '' : x.chromas.first.id.toLowerCase();
        });

    final title = random ? 'Random favorite skin' : it.isDefault ? 'Standard ${widget.weapon.name}' : it.name;
    final edition = it.editionInfo;
    final head = Row(children: [
      if (!random && edition != null && edition.icon.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 10), child: SizedBox.square(dimension: 26, child: webImage(edition.icon))),
      Expanded(child: FitText(title.toUpperCase(), maxLines: 2, style: VText.d(phone ? 24 : 32, weight: FontWeight.w900))),
      if (!random && !it.isDefault && it.known) IconButton(tooltip: 'Everything about this skin', onPressed: () => openSkin(context, it.id), icon: const Icon(Icons.open_in_new, color: VColors.muted)),
    ]);
    final art = random
        ? Stack(alignment: Alignment.center, children: [
            if (widget.silhouette.isNotEmpty) Positioned.fill(child: webImage(widget.silhouette, fit: BoxFit.contain, color: const VColor(0xFF070C12), colorBlendMode: BlendMode.srcIn)),
            Icon(Icons.shuffle, size: phone ? 64 : 110, color: VColors.text.withValues(alpha: 0.85)),
          ])
        : AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: SizedBox.expand(key: ValueKey('${it.id}${ch?.id}'), child: gunArt(it, ch, height: phone ? 150 : 420)),
          );
    final about = random
        ? Text(favs == 0 ? 'Star the skins you like first: VALORANT picks one of them each match.' : 'VALORANT picks one of your $favs favorite${favs == 1 ? '' : 's'} each match.', style: VText.b(14, color: VColors.muted))
        : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (it.levels.length > 1) ...[
              Text('Levels', style: VText.b(14, weight: FontWeight.w700)),
              const SizedBox(height: 6),
              _LevelRow(count: it.levels.length, selected: li, has: lvHas, onTap: (i) => setState(() => level = it.levels[i].toLowerCase())),
              const SizedBox(height: 12),
            ],
            if (it.chromas.length > 1) ...[
              Text('Variants', style: VText.b(14, weight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (i, x) in it.chromas.indexed)
                  Tooltip(
                    message: _chromaName(x, i),
                    child: InkWell(
                      onTap: () => setState(() => chroma = x.id.toLowerCase()),
                      child: Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(border: Border.all(color: i == ci ? VColors.green : VColors.white.withValues(alpha: 0.3), width: i == ci ? 2 : 1)),
                        child: Stack(fit: StackFit.expand, children: [
                          Opacity(opacity: chHas(i) ? 1 : 0.4, child: x.swatch.isEmpty ? ColoredBox(color: itemColor(it)) : webImage(x.swatch, fit: BoxFit.cover)),
                          if (!chHas(i)) const Center(child: Icon(Icons.lock, size: 16, color: Colors.white)) else if (i == ci) const Center(child: Icon(Icons.check, size: 22, color: Colors.white, shadows: [Shadow(blurRadius: 6)])),
                        ]),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 12),
            ],
            if (video.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => playVideo(context, video, title: it.name),
                icon: const Icon(Icons.play_arrow, size: 20),
                label: Text(ci > 0 && ch!.video.isNotEmpty ? _chromaName(ch, ci) : 'Level ${li + 1}'),
              ),
          ]);
    final can = mine && lvHas(li) && chHas(ci);
    final bar = random
        ? _EquipBar(
            busy: busy,
            label: widget.random() ? 'TURN OFF' : 'EQUIP',
            onEquip: () => _do(() async {
              await widget.toggleRandom();
              random = widget.random();
              skin = _is('SkinID');
              level = _is('SkinLevelID');
              chroma = _is('ChromaID');
            }),
          )
        : _EquipBar(
            busy: busy,
            starred: it.isDefault || !it.known ? null : d.favorites.contains(it.id),
            onStar: () => _star(s, it),
            note: !mine ? 'You don\'t have this skin${priceOf(d, it) == null ? '' : '. ${priceLabel(d, it)}'}' : can ? '' : 'Unlock it with Radianite in VALORANT first',
            label: on ? (widget.any ? 'IN THIS LOADOUT' : 'EQUIPPED') : !mine ? 'NOT OWNED' : widget.any ? 'SET' : 'EQUIP',
            onEquip: on || !can ? null : () => _do(() => widget.equipSkin(it, it.levels[li], ch?.id ?? '')),
          );
    final lead = widget.any ? 0 : 1;
    return _shell(
      s,
      glow: c,
      stage: phone
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, SizedBox(height: 160, child: art), const SizedBox(height: 10), about])
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [head, Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: art)), about]),
      bar: bar,
      browser: (context, w) => _browser(
        context,
        width: w,
        hint: 'Search skins',
        onSearch: (v) => setState(() => q = v),
        filters: filters,
        onFilters: () => setState(() => filters = !filters),
        filter: filter,
        filterBar: ItemFilterBar(filter: filter, items: all, onChanged: () => setState(() {}), flags: const ['owned', 'equipped', 'variants', 'upgraded', 'wishlist', 'favorites']),
        chips: [
          if (!widget.any) ...[
            CutChip(label: 'All ${all.length}', selected: !mineOnly, onTap: () => setState(() => mineOnly = false)),
            CutChip(label: 'Yours ${all.where(has).length}', selected: mineOnly, onTap: () => setState(() => mineOnly = true)),
          ],
        ],
        count: list.length + (q.isEmpty && !filter.active ? lead : 0),
        tile: (i) {
          final off = q.isEmpty && !filter.active ? lead : 0;
          if (i < off) {
            return _PickTile(label: 'Random favorite', selected: random, equipped: widget.random(), onTap: () => setState(() => random = true), child: const Icon(Icons.shuffle, size: 34, color: VColors.text));
          }
          final x = list[i - off];
          final own = x.id.toLowerCase() == now ? x.chromas.where((k) => k.id.toLowerCase() == _is('ChromaID')).firstOrNull : null;
          return _PickTile(
            label: x.isDefault ? 'Standard' : x.name,
            selected: !random && x.id == it.id,
            equipped: x.id.toLowerCase() == now,
            starred: d.favorites.contains(x.id),
            locked: !has(x),
            color: x.isDefault ? null : itemColor(x),
            onTap: () => select(x),
            child: _GunCrop(x, own),
          );
        },
      ),
    );
  }

  Widget _buddies(BuildContext context, AppScope s) {
    final d = s.data, copies = buddyCopies(s);
    final all = [for (final x in s.catalog.kind('buddies')) if (widget.any || s.riot.ownedExtras.contains(x.id)) x];
    final now = _is('CharmID').isEmpty ? '' : s.catalog.idForRiot('buddies', _is('CharmID')) ?? '';
    final used = <String, int>{};
    for (final g in widget.guns()) {
      final id = g['CharmID'] == null ? null : s.catalog.idForRiot('buddies', '${g['CharmID']}'.toLowerCase());
      if (id != null) used[id] = (used[id] ?? 0) + 1;
    }
    final list = buddyFilter.apply(d, all, query: bq, equipped: (x) => x.id == now);
    int order(Item x) => x.id == now ? 0 : d.favorites.contains(x.id) ? 1 : 2;
    final at = {for (final (i, x) in list.indexed) x.id: i};
    list.sort((a, b) => order(a) != order(b) ? order(a).compareTo(order(b)) : at[a.id]!.compareTo(at[b.id]!));
    final picked = buddy.isEmpty ? null : s.catalog.item(s.catalog.idForRiot('buddies', buddy) ?? 'buddies:$buddy');
    final it = picked != null && picked.known ? picked : null;
    final total = it == null ? 0 : math.max(1, copies[it.id] ?? 1), onGuns = it == null ? 0 : used[it.id] ?? 0;
    final gunIt = s.catalog.item(_is('SkinID'));
    final gunCh = gunIt.chromas.where((x) => x.id.toLowerCase() == _is('ChromaID')).firstOrNull;
    final phone = MediaQuery.sizeOf(context).width < 860;
    final art = ClipRect(
      child: Stack(alignment: Alignment.center, children: [
        // The gun up close behind it, like the game's camera.
        Positioned.fill(child: Opacity(opacity: 0.3, child: Transform.scale(scale: phone ? 2 : 2.4, child: gunArt(gunIt, gunCh, height: 400)))),
        if (it != null) AnimatedSwitcher(duration: const Duration(milliseconds: 180), child: SizedBox(key: ValueKey(it.id), height: phone ? 170 : 330, width: phone ? 170 : 330, child: Art(it, height: phone ? 170 : 330))),
        if (it == null) Text('No buddy on this gun', style: VText.b(15, weight: FontWeight.w700, color: VColors.muted)),
      ]),
    );
    final head = FitText((it?.name ?? 'Buddies').toUpperCase(), maxLines: 2, style: VText.d(phone ? 24 : 32, weight: FontWeight.w900));
    return _shell(
      s,
      glow: VColors.gold,
      stage: phone
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, const SizedBox(height: 8), SizedBox(height: 210, child: art)])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, const SizedBox(height: 14), Expanded(child: art)]),
      bar: _EquipBar(
        busy: busy,
        starred: it == null ? null : d.favorites.contains(it.id),
        onStar: it == null ? null : () => _star(s, it),
        note: it == null || widget.any ? '' : '$onGuns/$total equipped',
        label: it == null ? 'PICK A BUDDY' : it.id == now ? 'UNEQUIP' : !widget.any && onGuns >= total ? 'NO FREE COPY' : widget.any ? 'SET' : 'EQUIP',
        onEquip: it == null || (it.id != now && !widget.any && onGuns >= total)
            ? null
            : () => _do(() async {
                  await widget.equipBuddy(it.id == now ? null : it);
                }),
      ),
      browser: (context, w) => _browser(
        context,
        width: w,
        hint: 'Search buddies',
        onSearch: (v) => setState(() => bq = v),
        filters: filters,
        onFilters: () => setState(() => filters = !filters),
        filter: buddyFilter,
        filterBar: ItemFilterBar(filter: buddyFilter, items: all, onChanged: () => setState(() {}), flags: const ['equipped', 'wishlist', 'favorites']),
        count: list.length,
        none: all.isEmpty,
        tile: (i) {
          final x = list[i];
          return _PickTile(
            label: x.name,
            selected: x.id == it?.id,
            equipped: x.id == now,
            starred: d.favorites.contains(x.id),
            count: widget.any ? 0 : copies[x.id] ?? 0,
            onTap: () => setState(() => buddy = x.uuid.toLowerCase()),
            child: Padding(padding: const EdgeInsets.all(10), child: Art(x, height: 80)),
          );
        },
      ),
    );
  }
}

/// A gun cropped to its middle, as the game's skin tiles show it.
class _GunCrop extends StatelessWidget {
  const _GunCrop(this.it, this.chroma);
  final Item it;
  final Chroma? chroma;
  @override
  Widget build(BuildContext context) {
    final r = chroma != null && chroma!.render.isNotEmpty ? chroma!.render : it.chromas.where((c) => c.render.isNotEmpty).map((c) => c.render).firstOrNull ?? '';
    return r.isEmpty ? Padding(padding: const EdgeInsets.all(6), child: Art(it, height: 80)) : webImage(r, fit: BoxFit.cover, alignment: const Alignment(0.45, 0), errorBuilder: (_, __, ___) => Art(it, height: 80));
  }
}

/// The skin's levels as the game's row of diamonds.
class _LevelRow extends StatelessWidget {
  const _LevelRow({required this.count, required this.selected, required this.has, required this.onTap});
  final int count, selected;
  final bool Function(int) has;
  final ValueChanged<int> onTap;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) Container(width: 10, height: 1.5, color: VColors.white.withValues(alpha: 0.35)),
          Tooltip(
            message: has(i) ? 'Level ${i + 1}' : 'Level ${i + 1}, locked',
            child: InkResponse(
              onTap: () => onTap(i),
              radius: 22,
              child: SizedBox.square(
                dimension: 34,
                child: Stack(alignment: Alignment.center, children: [
                  Transform.rotate(
                    angle: math.pi / 4,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: i <= selected && has(i) ? VColors.green.withValues(alpha: 0.3) : Colors.transparent,
                        border: Border.all(color: i == selected ? VColors.white : VColors.white.withValues(alpha: 0.4), width: i == selected ? 2 : 1),
                      ),
                    ),
                  ),
                  Icon(has(i) ? Icons.check : Icons.lock, size: has(i) ? 19 : 12, color: VColors.text),
                ]),
              ),
            ),
          ),
        ],
      ]);
}

// ---------------------------------------------------------------- cards, titles, expressions

class _ItemsPage extends StatefulWidget {
  const _ItemsPage({required this.kind, required this.any, required this.slot, required this.name, required this.loadout, required this.equip});

  /// 'playercards', 'playertitles' or 'sprays' (sprays and flex on the wheel).
  final String kind, name;
  final bool any;
  final int slot;
  final Map Function() loadout;
  final Future<void> Function(Item it, int slot) equip;
  @override
  State<_ItemsPage> createState() => _ItemsPageState();
}

class _ItemsPageState extends State<_ItemsPage> {
  late int slot = widget.slot;
  Item? picked;
  String q = '', only = 'all';
  bool filters = false, busy = false;
  final ItemFilter filter = ItemFilter();

  bool get wheel => widget.kind == 'sprays';

  String _now(AppScope s) {
    final lo = widget.loadout(), id = asMap(lo['Identity']);
    if (widget.kind == 'playercards') return 'playercards:${'${id['PlayerCardID'] ?? ''}'.toLowerCase()}';
    if (widget.kind == 'playertitles') return 'playertitles:${'${id['PlayerTitleID'] ?? ''}'.toLowerCase()}';
    final e = _expressions(lo);
    return slot < e.length ? s.catalog.idForRiot(e[slot].kind, e[slot].asset) ?? '' : '';
  }

  @override
  Widget build(BuildContext context) => Live(builder: _body);

  Widget _body(BuildContext context, AppScope s) {
    final d = s.data, now = _now(s), phone = MediaQuery.sizeOf(context).width < 860;
    final kinds = wheel ? const ['sprays', 'flex'] : [widget.kind];
    final all = [for (final k in kinds) for (final it in s.catalog.kind(k)) if (widget.any || s.riot.ownedExtras.contains(it.id)) it];
    final pool = only == 'all' ? all : [for (final x in all) if (x.kind == only) x];
    final list = filter.apply(d, pool, query: q, equipped: (x) => x.id == now);
    int order(Item x) => x.id == now ? 0 : d.favorites.contains(x.id) ? 1 : 2;
    final at = {for (final (i, x) in list.indexed) x.id: i};
    list.sort((a, b) => order(a) != order(b) ? order(a).compareTo(order(b)) : at[a.id]!.compareTo(at[b.id]!));
    final it = picked ?? s.catalog.item(now);
    final idn = asMap(widget.loadout()['Identity']);
    final card = widget.kind == 'playercards' ? it : s.catalog.item('playercards:${'${idn['PlayerCardID'] ?? ''}'.toLowerCase()}');
    final title = widget.kind == 'playertitles' ? it : s.catalog.item('playertitles:${'${idn['PlayerTitleID'] ?? ''}'.toLowerCase()}');
    final titles = widget.kind == 'playertitles';
    final head = FitText((it.known ? it.name : 'Pick one').toUpperCase(), maxLines: 2, style: VText.d(phone ? 24 : 32, weight: FontWeight.w900));
    final Widget art = wheel
        ? Center(
            child: LayoutBuilder(
              builder: (context, b) => _Wheel(
                exprs: _expressions(widget.loadout()),
                size: math.min(b.maxWidth, b.maxHeight.isFinite ? b.maxHeight : 260).clamp(180, 460).toDouble(),
                selected: slot,
                preview: picked,
                onTap: (i) => setState(() {
                  slot = i;
                  picked = null;
                }),
              ),
            ),
          )
        : Center(child: _CardStand(card: card, title: title, name: widget.name, level: 0, onCard: () {}, onTitle: () {}));
    return _StageShell(
      title: switch (widget.kind) { 'playercards' => 'Player cards', 'playertitles' => 'Titles', _ => 'Expressions' },
      glow: wheel ? const VColor(0xFF4FB8E8) : VColors.gold,
      stage: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        head,
        if (wheel) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Tap a part of the wheel to change it.', style: VText.b(13, color: VColors.muted))),
        const SizedBox(height: 14),
        phone ? SizedBox(height: wheel ? 270 : 300, child: art) : Expanded(child: art),
      ]),
      bar: _EquipBar(
        busy: busy,
        starred: it.known ? d.favorites.contains(it.id) : null,
        onStar: () => setState(() => d.toggle('favorites', it.id)),
        label: !it.known ? 'PICK ONE' : it.id == now ? (widget.any ? 'IN THIS LOADOUT' : 'EQUIPPED') : widget.any ? 'SET' : 'EQUIP',
        onEquip: !it.known || it.id == now
            ? null
            : () async {
                setState(() => busy = true);
                await widget.equip(it, slot);
                if (mounted) {
                  setState(() {
                    busy = false;
                    picked = null;
                  });
                }
              },
      ),
      browser: (context, w) => _browser(
        context,
        width: w,
        hint: 'Search',
        onSearch: (v) => setState(() => q = v),
        filters: filters,
        onFilters: () => setState(() => filters = !filters),
        filter: filter,
        filterBar: ItemFilterBar(filter: filter, items: pool, onChanged: () => setState(() {}), flags: const ['equipped', 'wishlist', 'favorites']),
        chips: [
          if (wheel)
            for (final k in const [('all', 'All'), ('sprays', 'Sprays'), ('flex', 'Flex')])
              CutChip(label: '${k.$2} ${k.$1 == 'all' ? all.length : all.where((x) => x.kind == k.$1).length}', selected: only == k.$1, onTap: () => setState(() => only = k.$1)),
        ],
        tileWidth: titles ? 260 : 96,
        minCols: titles ? 1 : 3,
        none: all.isEmpty,
        aspect: titles ? 6 : widget.kind == 'playercards' ? 0.45 : 1,
        count: list.length,
        tile: (i) {
          final x = list[i];
          return _PickTile(
            label: x.name,
            selected: x.id == it.id,
            equipped: x.id == now,
            starred: d.favorites.contains(x.id),
            onTap: () => setState(() => picked = x),
            child: titles
                ? Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.fromLTRB(32, 0, 28, 0), child: Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w700))))
                : widget.kind == 'playercards'
                    ? webImage(x.icon.isNotEmpty ? x.icon : x.small, fit: BoxFit.cover)
                    : Padding(padding: const EdgeInsets.all(8), child: Art(x, height: 80)),
          );
        },
      ),
    );
  }
}
