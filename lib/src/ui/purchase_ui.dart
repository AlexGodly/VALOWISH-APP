// VALOWISH 27.4: buying from the Store, Night Market, Vault, bundles and the
// limited drop. 28.5.1: kept simple so it never lags, even on low-end phones:
// a plain confirmation (no sound, animation, glow or big card pictures), then
// a short message.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/catalog.dart' show Item;
import 'card_shop.dart' show CoinAmount;
import 'net_image.dart';
import 'theme.dart';
import 'wheel_reel.dart' show TokenIcon;
import 'widgets.dart' show toast;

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
    barrierColor: Colors.black.withValues(alpha: 0.7),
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
              Text('PRICE', style: VText.m(10)),
              const Spacer(),
              if (free) ...[
                Text('${_fmt(price)}  ', style: VText.b(13, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough)),
                TokenIcon.of(token, size: 18),
                const SizedBox(width: 6),
                Text('FREE', style: VText.d(18, weight: FontWeight.w900, color: VColors.green)),
              ] else
                CoinAmount(price, size: 18),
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
            if (note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(note, style: VText.b(12, color: VColors.muted)),
            ],
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context, false), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13)), child: const Text('CANCEL'))),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: free ? VColors.green : VColors.gold, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 13)),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(free ? 'TAKE IT FREE' : 'BUY', style: VText.d(16, weight: FontWeight.w900, color: Colors.black)),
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

/// After a purchase: a short message, nothing else.
Future<void> showPurchased(BuildContext context, List<Item> items) async {
  if (!context.mounted) return;
  toast(context, items.length == 1 ? 'Bought ${items.first.name}. It\'s in your collection.' : 'Bought ${items.length} cards. They\'re in your collection.');
}
