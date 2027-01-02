import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/app_data.dart';
import '../data/catalog.dart';
import '../data/cloud.dart';
import '../data/game_content.dart';
import '../data/bundle_book.dart';
import '../data/pass_book.dart';
import '../data/people.dart';
import '../data/prices.dart';
import '../data/shop_history.dart';
import '../data/store_prefs.dart';
import '../platform/updater.dart';
import '../riot/riot_accounts.dart';
import '../engine/engine.dart' show fmt;
import 'theme.dart';
import 'top_plates.dart';
import 'ui_sfx.dart';
import 'net_image.dart';

/// Gives every screen the app's data, catalog and cloud sync. Any widget that
/// reads it (AppScope.of) redraws when any of them changes, so nothing on screen
/// can show stale data, even widgets built with `const`.
class AppScope extends InheritedNotifier<Listenable> {
  AppScope({super.key, required this.data, required this.catalog, required this.cloud, required this.cloudAvailable,
      required this.riot, required this.updater, required this.content, required super.child})
      : super(notifier: FrameCoalesced(Listenable.merge([data, catalog, cloud, riot, updater, content, PriceBook.instance, ShopHistory.instance, BundleBook.instance, StorePrefs.instance, PassBook.instance, People.instance])));
  final AppData data;
  final Catalog catalog;
  final CloudSync cloud;
  final RiotAccounts riot;
  final Updater updater;
  final GameContent content;
  final bool cloudAvailable;

  static AppScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!;
}

/// Passes on a burst of changes (prices, catalog, prefs, sync…) as one change
/// per frame, so the screens rebuild once instead of once for every change.
class FrameCoalesced extends ChangeNotifier {
  FrameCoalesced(this.source) {
    source.addListener(_changed);
  }
  final Listenable source;
  bool _pending = false;

  void _changed() {
    if (_pending) return;
    _pending = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _pending = false;
      notifyListeners();
    });
    SchedulerBinding.instance.scheduleFrame();
  }

  @override
  void dispose() {
    source.removeListener(_changed);
    super.dispose();
  }
}

/// Rebuilds when data, catalog or sync status change.
class Live extends StatelessWidget {
  const Live({super.key, required this.builder});
  final Widget Function(BuildContext context, AppScope s) builder;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(listenable: s.notifier!, builder: (c, _) => builder(c, s));
  }
}

String vpText(num? v) => v == null ? '? VP' : '${fmt(v)} VP';

String firstUp(String t) => t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color = VColors.red});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Transform(transform: Matrix4.skewX(-0.35), child: Container(width: 4, height: 13, color: color)),
        const SizedBox(width: 9),
        Flexible(child: Text(firstUp(softCase(text)), style: VText.b(13.5, color: VColors.text, weight: FontWeight.w700, height: 1.2))),
      ]);
}

/// A VALORANT-style panel: dark, with a cut corner and an optional colored edge.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.accent, this.tint, this.cut = 12});
  final Widget child;
  final EdgeInsets padding;
  final Color? accent, tint;
  final double cut;
  @override
  Widget build(BuildContext context) {
    final edge = accent ?? VColors.line;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: cutShape(cut: cut, side: BorderSide(color: accent != null ? edge.withValues(alpha: 0.55) : VColors.line)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend((tint ?? accent ?? VColors.panel).withValues(alpha: tint != null || accent != null ? 0.10 : 0), VColors.panel),
            VColors.panel2,
          ],
        ),
      ),
      child: Stack(children: [
        // A hair of light along the top edge, as on a real plate.
        Positioned(left: 1, right: cut + 2, top: 1, height: 1, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.white.withValues(alpha: 0.16), VColors.white.withValues(alpha: 0)])))),
        if (accent != null) Positioned(left: 0, top: cut, bottom: 0, child: Container(width: 3, color: accent)),
        Padding(padding: padding, child: child),
      ]),
    );
  }
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.size = 22, this.color});
  final String text;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: VText.d(size, color: color ?? VColors.text, weight: FontWeight.w900, spacing: size > 24 ? 1.0 : 0.8));
}

class Muted extends StatelessWidget {
  const Muted(this.text, {super.key, this.size = 12});
  final String text;
  final double size;
  @override
  Widget build(BuildContext context) => Text(text, style: VText.b(size < 12.5 ? 12.5 : size, color: VColors.muted));
}

/// 43.0: a place with nothing in it yet: what it is, and what puts something
/// there. The icon follows from the words.
class EmptyPlate extends StatelessWidget {
  const EmptyPlate(this.text, {super.key, this.icon, this.action});

  /// The first sentence is the title.
  final String text;
  final IconData? icon;
  final Widget? action;

  static IconData iconFor(String t) {
    final s = t.toLowerCase();
    for (final (words, icon) in const [
      (['filter', 'match that', 'matches', 'no match ', 'has that name', 'hits'], Icons.search_off),
      (['bundle', 'reserved'], Icons.inventory_2_outlined),
      (['purchase', 'top-up', 'bought', 'spent'], Icons.receipt_long_outlined),
      (['store', 'day', 'recorded'], Icons.calendar_month_outlined),
      (['conversation', 'message'], Icons.forum_outlined),
      (['request', 'friend', 'collector'], Icons.people_alt_outlined),
      (['account'], Icons.switch_account_outlined),
      (['backup', 'saved'], Icons.save_outlined),
      (['battle pass', 'mission', 'ranked', 'badge', 'mastery'], Icons.military_tech_outlined),
      (['match'], Icons.sports_esports_outlined),
      (['loadout', 'skin', 'weapon', 'tier list', 'arsenal'], Icons.gps_fixed),
      (['plan', 'rule'], Icons.event_note_outlined),
    ]) {
      if (words.any(s.contains)) return icon;
    }
    return Icons.inbox_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final i = text.indexOf(RegExp(r'[.!?] '));
    final head = i < 0 ? text.replaceFirst(RegExp(r'\.$'), '') : text.substring(0, i), more = i < 0 ? '' : text.substring(i + 2);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 26),
      decoration: ShapeDecoration(
        shape: cutShape(cut: 16, side: BorderSide(color: VColors.white.withValues(alpha: 0.1))),
        gradient: RadialGradient(center: const Alignment(0, -0.6), radius: 1.1, colors: [VColors.red.withValues(alpha: 0.1), VColors.panel.withValues(alpha: 0.55)]),
      ),
      width: double.infinity,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 54,
          height: 54,
          decoration: ShapeDecoration(color: VColors.red.withValues(alpha: 0.14), shape: cutShape(cut: 12, side: BorderSide(color: VColors.red.withValues(alpha: 0.55)))),
          child: Icon(icon ?? iconFor(text), size: 27, color: VColors.red),
        ),
        const SizedBox(height: 14),
        Text(head, textAlign: TextAlign.center, style: VText.d(23, weight: FontWeight.w900)),
        if (more.isNotEmpty) ...[
          const SizedBox(height: 5),
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Text(more, textAlign: TextAlign.center, style: VText.b(14, color: VColors.muted))),
        ],
        if (action != null) ...[const SizedBox(height: 16), action!],
      ]),
    );
  }
}

/// 43.0: something is on its way.
class WaitPlate extends StatelessWidget {
  const WaitPlate(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 3)),
            const SizedBox(height: 14),
            Text(text.replaceAll('…', ''), textAlign: TextAlign.center, style: VText.b(14, color: VColors.muted)),
          ]),
        ),
      );
}

/// A label chip with VALORANT's slanted edge.
class Badge2 extends StatelessWidget {
  const Badge2(this.label, this.color, {super.key, this.small = false});
  final String label;
  final Color color;
  final bool small;
  @override
  Widget build(BuildContext context) => ClipPath(
        clipper: _SlantClipper(small ? 5 : 7),
        child: Container(
          padding: EdgeInsets.fromLTRB(small ? 7 : 10, small ? 3 : 4, small ? 9 : 13, small ? 3 : 4),
          color: color,
          child: Text(label, style: VText.d(small ? 12 : 14, color: const VColor(0xFF0A0D12), weight: FontWeight.w900, spacing: 1)),
        ),
      );
}

class _SlantClipper extends CustomClipper<Path> {
  _SlantClipper(this.slant);
  final double slant;
  @override
  Path getClip(Size s) => Path()
    ..moveTo(0, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width - slant, s.height)
    ..lineTo(0, s.height)
    ..close();
  @override
  bool shouldReclip(_SlantClipper old) => old.slant != slant;
}

/// 30.0: inside a minigame, skin pictures use their biggest render, sharply scaled.
class HdArt extends InheritedWidget {
  const HdArt({super.key, required super.child});
  static bool on(BuildContext context) => context.getInheritedWidgetOfExactType<HdArt>() != null;
  @override
  bool updateShouldNotify(HdArt oldWidget) => false;
}

class Art extends StatelessWidget {
  const Art(this.item, {super.key, this.height = 90, this.fit = BoxFit.contain});
  final Item item;
  final double height;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) {
    final fallback = SizedBox(
      height: height,
      child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.image_not_supported_outlined, size: (height * 0.3).clamp(12, 28), color: VColors.dim),
        if (height >= 50) Text('No artwork yet', style: VText.m(8, color: VColors.dim)),
      ])),
    );
    // Other pictures of the same item, in case the main one can't be had (or
    // is valorant-api's grey "X").
    final others = [
      for (final c in item.chromas.take(1)) c.render,
      for (final l in item.levelInfo.take(1)) l.icon,
      if (item.hero.isNotEmpty) item.hero,
    ].where((u) => u.isNotEmpty && u != item.icon).toList();
    // Titles have no picture: show the title itself on a VALORANT-style plate.
    if (item.kind == 'playertitles' && item.known) {
      return SizedBox(
        height: height,
        child: Container(
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(horizontal: height * 0.12, vertical: height * 0.08),
          decoration: ShapeDecoration(
            shape: cutShape(cut: (height * 0.14).clamp(4, 14), side: BorderSide(color: VColors.gold.withValues(alpha: 0.7))),
            gradient: const LinearGradient(colors: [VColor(0xFF2A2116), VColor(0xFF151A21)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(item.name.toUpperCase(), textAlign: TextAlign.center, maxLines: 2, style: VText.d(28, weight: FontWeight.w900, color: VColors.gold)),
          ),
        ),
      );
    }
    if (item.icon.isEmpty && others.isEmpty) return fallback;
    // 30.0: in minigames, skins use their biggest render, decoded sharp.
    if (item.kind == 'skins' && HdArt.on(context)) {
      final big = [for (final c in item.chromas.take(1)) c.render, item.icon, ...others].where((u) => u.isNotEmpty).toSet().toList();
      if (big.isNotEmpty) {
        return SizedBox(
          height: height,
          child: webImage(big.first, fallbacks: big.skip(1).toList(), fit: fit, filterQuality: FilterQuality.high, errorBuilder: (_, __, ___) => fallback,
              cacheHeight: (height * MediaQuery.devicePixelRatioOf(context) * 1.5).round().clamp(64, 1600)),
        );
      }
    }
    // 16.2: the HD copy first for buddies, flex and player cards.
    final hd = item.icon.isEmpty ? null : hdArt(item);
    final main = hd ?? (item.icon.isEmpty ? others.first : item.icon);
    final rest = hd != null ? [item.icon, ...others] : (item.icon.isEmpty ? others.skip(1).toList() : others);
    return SizedBox(
      height: height,
      // Decoded at the size it's shown, not the full artwork: long lists stay light on memory.
      child: webImage(main, fallbacks: rest, fit: fit, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => fallback,
          cacheHeight: (height * MediaQuery.devicePixelRatioOf(context)).round().clamp(32, 1024),
          loadingBuilder: (c, child, p) => p == null ? child : SizedBox(height: height, child: const Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))))),
    );
  }
}

/// The background behind every screen: near-black with a faint red glow and VALORANT's diagonal hatching.
class VBackground extends StatelessWidget {
  const VBackground({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _BgPainter(), child: child);
}

class _BgPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(r, Paint()..color = VColors.bg);
    canvas.drawRect(r, Paint()..shader = RadialGradient(center: const Alignment(1.1, -1.1), radius: 1.1,
        colors: [VColors.red.withValues(alpha: 0.13), Colors.transparent]).createShader(r));
    final hatch = Paint()..color = VColors.white.withValues(alpha: 0.018)..strokeWidth = 1;
    for (double x = -size.height; x < size.width; x += 22) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), hatch);
    }
  }

  @override
  bool shouldRepaint(_BgPainter old) => false;
}

/// A skin offer card, tinted with its edition color (like the in-game store).
class SkinCard extends StatelessWidget {
  const SkinCard({super.key, required this.item, this.price, this.badge, this.onTap, this.footer, this.height = 150, this.wanted = false, this.owned = false});
  final Item item;
  final String? price;
  final Widget? badge, footer;
  final VoidCallback? onTap;
  final double height;
  final bool wanted, owned;
  @override
  Widget build(BuildContext context) {
    final c = editionColor(item.edition);
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          decoration: ShapeDecoration(
            shape: cutShape(cut: 14, side: BorderSide(color: c.withValues(alpha: 0.35))),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: [Color.alphaBlend(c.withValues(alpha: 0.30), VColors.panel), Color.alphaBlend(c.withValues(alpha: 0.06), VColors.panel2)]),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: height,
              child: Stack(children: [
                Positioned.fill(child: Padding(padding: const EdgeInsets.fromLTRB(18, 26, 18, 10), child: Art(item, height: height - 36))),
                if (badge != null) Positioned(left: 0, top: 10, child: badge!),
                Positioned(right: 10, top: 10, child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (wanted) const Icon(Icons.favorite, color: VColors.red, size: 16),
                  if (owned) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.check_circle, color: VColors.green, size: 16)),
                ])),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              // The full skin name always shows (up to two lines). On narrow cards
              // (compact 2 × 2 store on phones) the price moves under the name.
              child: LayoutBuilder(builder: (context, box) {
                final narrow = box.maxWidth < 300;
                final dot = Container(width: 8, height: 8, margin: const EdgeInsets.only(right: 8, top: 6), decoration: ShapeDecoration(color: c, shape: const BeveledRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(4)))));
                final size = narrow ? 15.0 : 18.0;
                // Two lines are always reserved, so cards side by side keep the same size and shape.
                final name = SizedBox(
                  height: size * 1.05 * 2 + 2,
                  child: Text(item.name.toUpperCase(), maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(size, weight: FontWeight.w800, height: 1.05)),
                );
                if (!narrow) {
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    dot,
                    Expanded(child: name),
                    if (price != null) ...[const SizedBox(width: 8), VpText(price!)],
                  ]);
                }
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [dot, Expanded(child: name)]),
                  if (price != null) Padding(padding: const EdgeInsets.only(left: 16, top: 2), child: VpText(price!, size: 15)),
                ]);
              }),
            ),
            if (footer != null) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 10), child: footer!),
          ]),
        ),
      ),
    );
  }
}

/// Game currencies with their in-game icons (from valorant-api's media host).
enum Currency { vp, radianite, kingdom }

String currencyIconUrl(Currency c) => 'https://media.valorant-api.com/currencies/${switch (c) {
      Currency.vp => '85ad13f7-3d1b-5128-9eb2-7cd8ee0b5741',
      Currency.radianite => 'e59aa87c-4cbf-517a-5983-6e81511be9b7',
      Currency.kingdom => '85ca954a-41f2-ce94-9b45-8ca3dd39a00d',
    }}/displayicon.png';

/// The in-game icon of a currency. Falls back to a drawn mark when offline.
class CurrencyIcon extends StatelessWidget {
  const CurrencyIcon(this.currency, {super.key, this.size = 16, this.color = VColors.text});
  final Currency currency;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: webImage(
          currencyIconUrl(currency),
          width: size,
          height: size,
          color: color,
          colorBlendMode: BlendMode.srcIn,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => Container(
            decoration: currency == Currency.vp
                ? ShapeDecoration(shape: BeveledRectangleBorder(side: BorderSide(color: color, width: 1.4), borderRadius: BorderRadius.circular(size * 0.5)))
                : BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: 1.4)),
          ),
        ),
      );
}

/// An amount with its currency icon, like the in-game wallet.
class CurrencyAmount extends StatelessWidget {
  const CurrencyAmount(this.currency, this.amount, {super.key, this.size = 15, this.color = VColors.text});
  final Currency currency;
  final num amount;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: switch (currency) { Currency.vp => 'VALORANT Points', Currency.radianite => 'Radianite Points', Currency.kingdom => 'Kingdom Credits' },
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          CurrencyIcon(currency, size: size * 0.95, color: color),
          const SizedBox(width: 4),
          Text(fmt(amount), style: VText.d(size, color: color, weight: FontWeight.w700)),
        ]),
      );
}

/// The wallet in the top bar: VP, Radianite and Kingdom Credits. VP is your
/// tracked balance; Radianite and Kingdom Credits come from the Riot account of
/// the active profile once its store has been loaded.
///
/// 45.0: one more plate of the top bar, against the Riot account's, on computers.
/// Phones have a row of its own under the header ([wide]).
class WalletBar extends StatelessWidget {
  const WalletBar({super.key, this.size = 15, this.wide = false, this.height = 56});
  final double size, height;
  final bool wide;
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: StorePrefs.instance, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final s = AppScope.of(context);
    final w = s.riot.walletFor(s.data.profileId);
    final amounts = <String, (Currency, num)>{
      'vp': (Currency.vp, s.data.vp),
      if (w != null) 'rp': (Currency.radianite, w.radianite),
      if (w != null) 'kc': (Currency.kingdom, w.kingdom),
    };
    final order = StorePrefs.instance.get<String>('wallet.order').split(',');
    final keys = [...order.where(amounts.containsKey), ...amounts.keys.where((k) => !order.contains(k))];
    // Phones: the row it always was.
    if (wide) {
      return InkWell(
        onTap: () => _details(context),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: ShapeDecoration(shape: cutShape(cut: 6, side: const BorderSide(color: VColor(0xFF4A3A28))), color: const VColor(0x1AE6C599)),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [for (final k in keys) CurrencyAmount(amounts[k]!.$1, amounts[k]!.$2, size: size, color: k == 'vp' ? VColors.gold : VColors.text)]),
        ),
      );
    }
    // The plate is dark on every theme, like its neighbours.
    Widget one(String k) {
      final (cur, n) = amounts[k]!;
      final c = cur == Currency.vp ? VColors.gold : Colors.white;
      return Tooltip(
        message: switch (cur) { Currency.vp => 'VALORANT Points', Currency.radianite => 'Radianite Points', Currency.kingdom => 'Kingdom Credits' },
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          CurrencyIcon(cur, size: size * 0.95, color: c),
          SizedBox(width: size * 0.32),
          Text(fmt(n), style: VText.d(size, color: c, weight: FontWeight.w900).copyWith(shadows: kPlateShadow)),
        ]),
      );
    }

    final row = Row(mainAxisSize: MainAxisSize.min, children: [
      for (final (i, k) in keys.indexed) ...[
        if (i > 0) Padding(padding: EdgeInsets.symmetric(horizontal: size * 0.62), child: CustomPaint(size: Size(height * 0.13, height * 0.52), painter: const _Slash())),
        one(k),
      ],
    ]);
    return TopPlate(
      left: false,
      both: true,
      height: height,
      accent: VColors.red,
      tint: const Color(0xFF2A3038),
      onTap: () => _details(context),
      child: Padding(
        padding: EdgeInsets.fromLTRB(plateSlant(height) + size * 0.55, 0, plateSlant(height) + size * 0.55, 0),
        // The plate keeps its height; the amounts shrink when there is no room.
        child: Center(widthFactor: 1, child: FittedBox(fit: BoxFit.scaleDown, child: row)),
      ),
    );
  }

  void _details(BuildContext context) {
    final s = AppScope.of(context);
    final w = s.riot.walletFor(s.data.profileId);
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Wallet', style: VText.d(22, weight: FontWeight.w900)),
            const SizedBox(height: 12),
            for (final (c, name, v) in [
              (Currency.vp, 'VALORANT Points', s.data.vp),
              (Currency.radianite, 'Radianite Points', w?.radianite),
              (Currency.kingdom, 'Kingdom Credits', w?.kingdom),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  CurrencyIcon(c, size: 26, color: c == Currency.vp ? VColors.gold : VColors.text),
                  const SizedBox(width: 12),
                  Expanded(child: Text(name, style: VText.b(15, weight: FontWeight.w600))),
                  Text(v == null ? '—' : fmt(v), style: VText.d(22, weight: FontWeight.w800, color: c == Currency.vp ? VColors.gold : VColors.text)),
                ]),
              ),
            const SizedBox(height: 8),
            Muted(
              s.data.isRiotProfile
                  ? 'Radianite and Kingdom Credits come from ${s.data.profileName}\'s Riot account and update every time your store loads. VP is ${s.riot.useRealVp ? 'your real balance' : 'your tracked balance (set it in Plan)'}.'
                  : 'VP is your tracked balance (set it in Plan). Switch to a Riot profile to see Radianite and Kingdom Credits.',
              size: 12,
            ),
          ]),
        ),
      ),
    );
  }
}

/// The slanted line between two amounts.
class _Slash extends CustomPainter {
  const _Slash();
  @override
  void paint(Canvas canvas, Size size) => canvas.drawLine(Offset(size.width, 0), Offset(0, size.height), Paint()
    ..color = const Color(0x40FFFFFF)
    ..strokeWidth = 1.4);
  @override
  bool shouldRepaint(_Slash old) => false;
}

/// A VP amount with the VP mark.
class VpText extends StatelessWidget {
  const VpText(this.text, {super.key, this.size = 16, this.color = VColors.text});
  final String text;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.only(right: 4), child: CurrencyIcon(Currency.vp, size: size * 0.8, color: color)),
        Text(text.replaceAll(' VP', ''), style: VText.d(size, color: color, weight: FontWeight.w700)),
      ]);
}

/// A big number with a mono label (stats).
/// "WIN RATE THIS ACT" as it reads in a sentence; VP, RR and the like stay.
String softCase(String t) {
  if (t != t.toUpperCase()) return t;
  const keep = {'VP', 'RP', 'RR', 'KC', 'XP', 'ACS', 'ADR', 'KDA', 'K/D', 'K/D/A', 'KD', 'HS', 'VALORANT', 'VALOWISH', 'KAST', 'MVP', 'MMR', 'FPS', 'TCG', 'EU', 'NA', 'AP', 'KR', 'BR', 'V25', 'V26', 'V27', 'PC', 'USD', 'EUR', 'VCT', 'RAM', 'I', 'II', 'III', 'IV', 'V', 'VI', 'UTC', 'CS2', '3D'};
  final out = [for (final w in t.split(' ')) keep.contains(w.replaceAll(RegExp('[(),:]'), '')) ? w : w == 'WISHCOINS' ? 'WishCoins' : w == 'WISHCOIN' ? 'WishCoin' : w == 'RIOT' ? 'Riot' : w.toLowerCase()].join(' ');
  final i = out.indexOf(RegExp('[a-zA-Z]'));
  return i < 0 ? out : out.replaceRange(i, i + 1, out[i].toUpperCase());
}

class StatTile extends StatelessWidget {
  const StatTile(this.value, this.label, {super.key, this.color = VColors.text});
  final String value, label;
  final Color color;
  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        cut: 8,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: VText.d(30, color: color, weight: FontWeight.w900)),
          const SizedBox(height: 2),
          Text(softCase(label), style: VText.b(12.5, color: VColors.muted, weight: FontWeight.w700)),
        ]),
      );
}

/// A screen title in the big VALORANT style.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.title, {super.key, this.eyebrow, this.trailing});
  final String title;
  final String? eyebrow;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        // Slim on phones so the content starts high on the screen.
        padding: EdgeInsets.only(bottom: MediaQuery.sizeOf(context).width < 700 ? 8 : 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(firstUp(softCase(title)), style: VText.d(MediaQuery.sizeOf(context).width < 700 ? 29 : 38, weight: FontWeight.w900, spacing: 0.3)),
            if (eyebrow != null) ...[const SizedBox(height: 3), Text(firstUp(softCase(eyebrow!)), style: VText.b(14, color: VColors.muted))],
          ])),
          if (trailing != null) trailing!,
        ]),
      );
}

/// The app's root navigator and messenger, for work that outlives the screen that started it.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> appMessengerKey = GlobalKey<ScaffoldMessengerState>();

void showAppToast(String msg, {int seconds = 3}) {
  appMessengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), duration: Duration(seconds: seconds)));
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
}

Future<bool> confirm(BuildContext context, {required String title, required String message, String ok = 'CONFIRM', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: VColors.panel,
      title: Text(softCase(title), style: VText.d(24, weight: FontWeight.w900)),
      content: Text(message),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
      ],
    ),
  );
  return r == true;
}

Future<String?> askText(BuildContext context, {required String title, String initial = '', String hint = '', bool number = false}) async {
  final ctl = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: VColors.panel,
      title: Text(softCase(title), style: VText.d(24, weight: FontWeight.w900)),
      content: TextField(controller: ctl, autofocus: true, keyboardType: number ? TextInputType.number : TextInputType.text,
          decoration: InputDecoration(hintText: hint), onSubmitted: (v) => Navigator.pop(c, v)),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Save')),
      ],
    ),
  );
  return r;
}

/// Opens a player's tracker.gg page in the browser (VALOWISH doesn't read tracker.gg itself).
Future<void> openTracker(String name, String tag) async {
  if (name.isEmpty) return;
  final id = Uri.encodeComponent(tag.isEmpty ? name : '$name#$tag');
  await launchUrl(Uri.parse('https://tracker.gg/valorant/profile/riot/$id/overview'), mode: LaunchMode.externalApplication);
}

/// On a Riot profile the Locker follows the Riot account and can't be edited by
/// hand, unless "Edit what comes from my Riot account" is on in Settings.
bool lockerLocked(AppScope s) => s.data.isRiotProfile && !s.riot.allowRiotEdits;

const String kLockerLockedMessage = 'Your Locker follows your Riot account. To change it by hand, turn on "Edit Riot account data" in Settings.';

/// VALORANT-style tab bar: cut corners, red active tab (Live, matches, profiles).
class CutTabs extends StatelessWidget {
  const CutTabs({super.key, required this.tabs, required this.value, required this.onChanged, this.icons, this.assets});

  /// 18.0.2: a picture instead of an icon for some tabs (the VALOWISH logo).
  final Map<String, String>? assets;
  final List<(String, String)> tabs;

  /// 18.0: icons instead of words (the name shows as a tooltip, and next to
  /// the icon on the selected tab), so many tabs never squeeze into each other.
  final Map<String, IconData>? icons;
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => SfxTag('tab', child: Container(
        padding: const EdgeInsets.all(3),
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line))),
        child: Row(children: [
          for (final t in tabs)
            Expanded(
              child: Material(
                color: Colors.transparent,
                shape: cutShape(cut: 8),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onChanged(t.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: ShapeDecoration(color: value == t.$1 ? VColors.red : Colors.transparent, shape: cutShape(cut: 8)),
                    alignment: Alignment.center,
                    child: icons?[t.$1] == null && assets?[t.$1] == null
                        ? FittedBox(child: Text(t.$2.toUpperCase(), style: VText.d(15, weight: FontWeight.w800, spacing: 1)))
                        : Tooltip(
                            message: t.$2,
                            child: FittedBox(
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                if (assets?[t.$1] != null)
                                  Image.asset(assets![t.$1]!, width: 20, height: 20, filterQuality: FilterQuality.medium, color: value == t.$1 ? VColors.white : VColors.muted, colorBlendMode: BlendMode.srcIn)
                                else
                                  Icon(icons![t.$1], size: 20, color: value == t.$1 ? VColors.white : VColors.muted),
                                // 27.1: icons only, the name is in the tooltip.
                              ]),
                            ),
                          ),
                  ),
                ),
              ),
            ),
        ]),
      ));
}

/// VALORANT-style filter chip with cut corners.
class CutChip extends StatelessWidget {
  const CutChip({super.key, required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        shape: cutShape(cut: 7),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: ShapeDecoration(
              color: selected ? VColors.red.withValues(alpha: 0.16) : VColors.panel,
              shape: cutShape(cut: 7, side: BorderSide(color: selected ? VColors.red : VColors.line)),
            ),
            child: Text(label, style: VText.d(14, weight: FontWeight.w800, spacing: 1, color: selected ? VColors.text : VColors.muted)),
          ),
        ),
      );
}

/// Cut-corner clip for pictures (map banners, match cards).
class CutClip extends StatelessWidget {
  const CutClip({super.key, required this.child, this.cut = 12});
  final Widget child;
  final double cut;
  @override
  Widget build(BuildContext context) => ClipPath(clipper: ShapeBorderClipper(shape: cutShape(cut: cut)), child: child);
}

/// A settings switch with an icon and a chevron that opens a longer
/// explanation under it (like the game companion apps).
class InfoSwitch extends StatefulWidget {
  const InfoSwitch({super.key, required this.icon, required this.title, required this.info, required this.value, required this.onChanged});
  final IconData icon;
  final String title, info;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  State<InfoSwitch> createState() => _InfoSwitchState();
}

class _InfoSwitchState extends State<InfoSwitch> {
  bool open = false;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => setState(() => open = !open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Icon(widget.icon, size: 20, color: VColors.muted),
              const SizedBox(width: 12),
              Expanded(child: Text(widget.title, style: VText.b(14, weight: FontWeight.w700))),
              Icon(open ? Icons.expand_less : Icons.expand_more, size: 18, color: VColors.muted),
              const SizedBox(width: 4),
              Switch(value: widget.value, onChanged: widget.onChanged),
            ]),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 160),
          alignment: Alignment.topCenter,
          child: open
              ? Padding(padding: const EdgeInsets.fromLTRB(32, 0, 8, 10), child: Text(widget.info, style: VText.b(12, color: VColors.muted)))
              : const SizedBox(width: double.infinity),
        ),
      ]);
}

/// 18.0.1: a small "Weapons · 2" button that opens a pick-several list, so
/// filters take one line instead of rows of chips.
class MultiPickButton extends StatelessWidget {
  const MultiPickButton({super.key, required this.label, required this.options, required this.selected, required this.onChanged, this.icon = Icons.filter_list});
  final String label;
  final List<String> options;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final IconData icon;

  Future<void> _open(BuildContext context) async {
    final picked = {...selected};
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                child: Row(children: [
                  Expanded(child: Text(label.toUpperCase(), style: VText.d(20, weight: FontWeight.w900))),
                  TextButton(onPressed: () => set(picked.clear), child: const Text('All')),
                  FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
                ]),
              ),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final o in options)
                    CheckboxListTile(
                      dense: true,
                      value: picked.contains(o),
                      title: Text(o),
                      onChanged: (v) {
                        set(() => v == true ? picked.add(o) : picked.remove(o));
                        onChanged({...picked});
                      },
                    ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final on = selected.isNotEmpty;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        side: BorderSide(color: on ? VColors.red : VColors.line),
        foregroundColor: on ? VColors.red : VColors.text,
      ),
      onPressed: options.isEmpty ? null : () => _open(context),
      icon: Icon(icon, size: 16),
      label: Text(on ? (selected.length == 1 ? selected.first : '$label · ${selected.length}') : label, style: const TextStyle(fontSize: 12)),
    );
  }
}

/// 19.1: the premium page header used across the WishCoin shop: a glowing
/// icon badge, a big title, a line of text and stat tiles.
class PremiumHero extends StatelessWidget {
  const PremiumHero({super.key, required this.icon, required this.title, required this.subtitle, required this.color, this.stats = const [], this.trailing, this.bottom});
  final IconData icon;
  final String title, subtitle;
  final Color color;
  final List<(String, String)> stats;
  final Widget? trailing, bottom;
  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 560;
    return Container(
      decoration: ShapeDecoration(
        shape: cutShape(cut: 16, side: BorderSide(color: color.withValues(alpha: 0.65), width: 1.4)),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(color.withValues(alpha: 0.32), VColors.panel), VColors.panel, Color.alphaBlend(color.withValues(alpha: 0.12), VColors.bg)]),
        shadows: [BoxShadow(color: color.withValues(alpha: 0.18), blurRadius: 28)],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: narrow ? 48 : 60,
            height: narrow ? 48 : 60,
            decoration: ShapeDecoration(
              shape: cutShape(cut: 10),
              gradient: LinearGradient(colors: [color, Color.lerp(color, VColors.black, 0.45)!]),
              shadows: [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 18)],
            ),
            child: Icon(icon, color: VColors.white, size: narrow ? 26 : 32),
          ),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: VText.d(narrow ? 22 : 30, weight: FontWeight.w900, spacing: 1)),
            Text(subtitle, style: VText.b(12, color: VColors.muted)),
          ])),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ]),
        if (stats.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final st in stats)
              Container(
                constraints: const BoxConstraints(minWidth: 96),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: ShapeDecoration(color: VColors.black.withValues(alpha: 0.28), shape: cutShape(cut: 7, side: BorderSide(color: color.withValues(alpha: 0.3)))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(softCase(st.$1), style: VText.b(12, color: VColors.muted, weight: FontWeight.w700)),
                  Text(st.$2, style: VText.d(18, weight: FontWeight.w900, color: color)),
                ]),
              ),
          ]),
        ],
        if (bottom != null) ...[const SizedBox(height: 12), bottom!],
      ]),
    );
  }
}

/// 33.0: a page's round button when the page lives inside the tabs: over the
/// dock, not behind it.
Widget? aboveDock(BuildContext context, Widget? button) {
  final b = MediaQuery.paddingOf(context).bottom;
  return button == null || b < 80 ? button : Padding(padding: EdgeInsets.only(bottom: b), child: button);
}
