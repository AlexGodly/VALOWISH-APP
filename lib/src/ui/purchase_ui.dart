// VALOWISH 27.4: buying from the Store, Night Market, Vault, bundles and the
// limited drop: a premium confirmation, then the cards arrive with an
// animation and the purchase sound.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/catalog.dart' show Item;
import 'card_shop.dart' show CollectCard, CoinAmount, cardColor;
import 'pack_glow.dart' show StormBurst;
import 'pack_sfx.dart';
import 'theme.dart';
import 'wheel_reel.dart' show TokenIcon;

/// Asks before a purchase. [token] is the token paying for it: 'pirate',
/// 'rare' or '' (WishCoins). [balance] is what you have now.
Future<bool> confirmPurchase(
  BuildContext context, {
  required List<Item> items,
  required int price,
  required int balance,
  required String where,
  String token = '',
  String note = '',
}) async {
  PackSfx.instance.play('click-confirm', 0.5);
  final ok = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.78),
    transitionDuration: const Duration(milliseconds: 260),
    transitionBuilder: (c, a, b, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: child),
    ),
    pageBuilder: (c, a, b) => _ConfirmBox(items: items, price: price, balance: balance, where: where, token: token, note: note),
  );
  return ok == true;
}

class _ConfirmBox extends StatelessWidget {
  const _ConfirmBox({required this.items, required this.price, required this.balance, required this.where, required this.token, required this.note});
  final List<Item> items;
  final int price, balance;
  final String where, token, note;

  @override
  Widget build(BuildContext context) {
    final free = token.isNotEmpty;
    final accent = items.length == 1 ? cardColor(items.first) : VColors.gold;
    final shown = items.take(items.length > 4 ? 3 : 4).toList();
    final w = MediaQuery.sizeOf(context).width;
    final cardW = items.length == 1 ? math.min(170.0, w * 0.42) : math.min(110.0, (math.min(460.0, w - 48) - 60) / shown.length.clamp(1, 4));
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: math.min(460.0, w - 32),
          margin: const EdgeInsets.all(16),
          decoration: ShapeDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.alphaBlend(accent.withValues(alpha: 0.22), VColors.panel), VColors.bg]),
            shape: cutShape(cut: 18, side: BorderSide(color: accent.withValues(alpha: 0.7), width: 1.5)),
            shadows: [BoxShadow(color: accent.withValues(alpha: 0.3), blurRadius: 40)],
          ),
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(where.toUpperCase(), textAlign: TextAlign.center, style: VText.m(10, color: accent)),
            const SizedBox(height: 4),
            Text(items.length == 1 ? items.first.name : '${items.length} CARDS', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(26, weight: FontWeight.w900)),
            const SizedBox(height: 16),
            // The cards.
            SizedBox(
              height: cardW * 1.4,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final (i, it) in shown.indexed)
                  Padding(
                    padding: EdgeInsets.only(left: i == 0 ? 0 : 8),
                    child: Transform.rotate(
                      angle: shown.length == 1 ? 0 : (i - (shown.length - 1) / 2) * 0.05,
                      child: Container(
                        width: cardW,
                        decoration: BoxDecoration(boxShadow: [BoxShadow(color: cardColor(it).withValues(alpha: 0.45), blurRadius: 22)]),
                        child: CollectCard(item: it, big: items.length == 1),
                      ),
                    ),
                  ),
                if (items.length > shown.length)
                  Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Text('+${items.length - shown.length}', style: VText.d(24, weight: FontWeight.w900, color: VColors.muted)),
                  ),
              ]),
            ),
            const SizedBox(height: 18),
            // The price.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: ShapeDecoration(color: Colors.black.withValues(alpha: 0.3), shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line))),
              child: Column(children: [
                Row(children: [
                  Text('PRICE', style: VText.m(10)),
                  const Spacer(),
                  if (free) ...[
                    Text('${_fmt(price)}  ', style: VText.b(13, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough)),
                    TokenIcon.of(token, size: 20),
                    const SizedBox(width: 6),
                    Text('FREE', style: VText.d(20, weight: FontWeight.w900, color: VColors.green)),
                  ] else
                    CoinAmount(price, size: 20),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  Text(free ? 'PAID WITH' : 'LEFT AFTER', style: VText.m(10)),
                  const Spacer(),
                  if (free)
                    Text(token == 'rare' ? 'A Rare Pirate token' : 'A Pirate token', style: VText.b(12, weight: FontWeight.w800))
                  else
                    CoinAmount(balance - price, size: 14, color: VColors.muted),
                ]),
              ]),
            ),
            if (note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(note, textAlign: TextAlign.center, style: VText.b(12, color: VColors.muted)),
            ],
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context, false), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)), child: const Text('CANCEL'))),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: free ? VColors.green : VColors.gold, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: () => Navigator.pop(context, true),
                  icon: Icon(free ? Icons.redeem : Icons.shopping_bag_outlined, size: 18),
                  label: Text(free ? 'TAKE IT FREE' : 'BUY', style: VText.d(16, weight: FontWeight.w900, color: Colors.black)),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

String _fmt(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// The cards arrive: a burst of light, the cards flying in and the purchase
/// sound. Tap anywhere (or wait) to close.
Future<void> showPurchased(BuildContext context, List<Item> items) {
  PackSfx.instance.play('purchase-success', 0.9);
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.82),
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (c, a, b) => _Purchased(items: items),
  );
}

class _Purchased extends StatefulWidget {
  const _Purchased({required this.items});
  final List<Item> items;
  @override
  State<_Purchased> createState() => _PurchasedState();
}

class _PurchasedState extends State<_Purchased> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..forward();

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 3200), () {
      if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final shown = items.take(5).toList();
    final w = MediaQuery.sizeOf(context).width;
    final cardW = shown.length == 1 ? math.min(200.0, w * 0.5) : math.min(120.0, (w - 80) / shown.length);
    final accent = items.length == 1 ? cardColor(items.first) : VColors.gold;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: Material(
        color: Colors.transparent,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value;
            return Stack(alignment: Alignment.center, children: [
              StormBurst(size: math.min(w, 700) * 1.1, color: accent, duration: const Duration(milliseconds: 2600)),
              Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  height: cardW * 1.4 + 20,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    for (final (i, it) in shown.indexed)
                      Builder(builder: (context) {
                        final start = i * 0.07;
                        final p = ((t - start) / 0.32).clamp(0.0, 1.0);
                        final e = Curves.easeOutBack.transform(p);
                        final spread = shown.length == 1 ? 0.0 : (i - (shown.length - 1) / 2);
                        return Opacity(
                          opacity: p,
                          child: Transform.translate(
                            offset: Offset(0, (1 - e) * 160),
                            child: Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.identity()
                                ..setEntry(3, 2, 0.0015)
                                ..rotateY((1 - e) * math.pi * 0.9)
                                ..rotateZ(spread * 0.06)
                                ..scale(0.5 + 0.5 * e),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 5),
                                child: Container(
                                  width: cardW,
                                  decoration: BoxDecoration(boxShadow: [BoxShadow(color: cardColor(it).withValues(alpha: 0.6), blurRadius: 30)]),
                                  child: CollectCard(item: it, big: shown.length == 1),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                  ]),
                ),
                const SizedBox(height: 20),
                Opacity(
                  opacity: ((t - 0.25) / 0.2).clamp(0.0, 1.0),
                  child: Column(children: [
                    Text('PURCHASED', style: VText.d(34, weight: FontWeight.w900, color: Colors.white, spacing: 3)),
                    const SizedBox(height: 4),
                    Text(
                      items.length == 1 ? '${items.first.name} is in your collection' : '${items.length} cards are in your collection',
                      textAlign: TextAlign.center,
                      style: VText.b(14, color: Colors.white70),
                    ),
                    const SizedBox(height: 16),
                    Text('TAP TO CONTINUE', style: VText.m(9, color: Colors.white38)),
                  ]),
                ),
              ]),
            ]);
          },
        ),
      ),
    );
  }
}
