// VALOWISH 27.4: buying from the Store, Night Market, Vault, bundles and the
// limited drop. 28.5.1: kept simple so it never lags, even on low-end phones:
// a plain confirmation (no sound, animation, glow or big card pictures), then
// a short message.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/catalog.dart' show Item;
import 'card_shop.dart' show CoinAmount;
import 'net_image.dart';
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
  final ok = await showDialog<bool>(
    context: context,
    barrierColor: VColors.black.withValues(alpha: 0.7),
    builder: (c) => _ConfirmBox(items: items, price: price, balance: balance, where: where, token: token, note: note),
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
    final it = items.first;
    final pic = it.small.isNotEmpty ? it.small : it.icon;
    final w = MediaQuery.sizeOf(context).width;
    return Center(
      child: Material(
        color: VColors.panel,
        shape: cutShape(cut: 14, side: const BorderSide(color: VColors.line)),
        child: Container(
          width: math.min(400.0, w - 32),
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              // One small picture, decoded small.
              SizedBox(
                width: 56,
                height: 72,
                child: pic.isEmpty ? const ColoredBox(color: VColors.panel2) : webImage(pic, fit: BoxFit.contain, cacheWidth: 160),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(where.toUpperCase(), style: VText.m(10, color: VColors.gold)),
                  const SizedBox(height: 2),
                  Text(items.length == 1 ? it.name : '${items.length} cards', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900)),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              Text('Price', style: VText.m(10)),
              const Spacer(),
              if (free) ...[
                Text('${_fmt(price)}  ', style: VText.b(13, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough)),
                TokenIcon.of(token, size: 18),
                const SizedBox(width: 6),
                Text('Free', style: VText.d(18, weight: FontWeight.w900, color: VColors.green)),
              ] else
                CoinAmount(price, size: 18),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              Text(free ? 'Paid with' : 'Left after', style: VText.m(10)),
              const Spacer(),
              if (free)
                Text(token == 'rare' ? 'A Rare Pirate token' : 'A Pirate token', style: VText.b(12, weight: FontWeight.w800))
              else
                CoinAmount(balance - price, size: 14, color: VColors.muted),
            ]),
            if (note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(note, style: VText.b(12, color: VColors.muted)),
            ],
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context, false), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13)), child: const Text('Cancel'))),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: free ? VColors.green : VColors.gold, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(vertical: 13)),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(free ? 'Take it free' : 'Buy', style: VText.d(16, weight: FontWeight.w900, color: VColors.black)),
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

/// After a purchase (31.0): a light card like a minigame's result, with the
/// purchase sound. One scale-in, small pictures, nothing else moving, so it
/// stays smooth on low-end phones.
Future<void> showPurchased(BuildContext context, List<Item> items) async {
  if (!context.mounted || items.isEmpty) return;
  PackSfx.instance.play('purchase-success', 0.6);
  HapticFeedback.mediumImpact();
  final it = items.first;
  await showDialog<void>(
    context: context,
    barrierColor: VColors.black.withValues(alpha: 0.75),
    builder: (dc) => Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.88, end: 1),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutBack,
        builder: (context, v, child) => Transform.scale(scale: v, child: child),
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: math.min(380.0, MediaQuery.sizeOf(dc).width - 32),
            decoration: ShapeDecoration(
              shape: cutShape(cut: 16, side: const BorderSide(color: VColors.green, width: 1.5)),
              gradient: RadialGradient(center: const Alignment(0, -0.6), radius: 1.2, colors: [Color.alphaBlend(VColors.green.withValues(alpha: 0.2), VColors.panel), VColors.panel]),
            ),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Purchased', style: VText.m(11, color: VColors.green)),
              const SizedBox(height: 12),
              SizedBox(
                height: 170,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final x in items.take(3))
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Container(
                        width: items.length == 1 ? 124 : 92,
                        padding: const EdgeInsets.all(6),
                        decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line))),
                        child: _pic(x),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 12),
              Text(items.length == 1 ? it.name : '${items.length} cards', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(22, weight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(items.length == 1 ? 'Added to your collection.' : 'All added to your collection.', style: VText.b(12, color: VColors.muted)),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(vertical: 13)),
                  onPressed: () => Navigator.pop(dc),
                  child: Text('Nice', style: VText.d(16, weight: FontWeight.w900, color: VColors.black)),
                ),
              ),
            ]),
          ),
        ),
      ),
    ),
  );
}

Widget _pic(Item x) {
  final u = x.small.isNotEmpty ? x.small : x.icon;
  return u.isEmpty ? const ColoredBox(color: VColors.panel2) : webImage(u, fit: BoxFit.contain, cacheWidth: 300);
}
