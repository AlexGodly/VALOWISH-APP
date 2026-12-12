// Store image: today's offers as one picture (art, name, edition, wishlist
// heart, price), without VALOWISH's recommendation tags. Download it, download
// and share it (phones), and it's always copied to the clipboard too.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:super_clipboard/super_clipboard.dart';

import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/store_prefs.dart';
import '../engine/engine.dart' show fmt;
import 'cosmetics.dart';
import 'profiles.dart';
import 'theme.dart';
import 'widgets.dart';

bool get _phone => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// [kind] is 'daily' or 'night' (the Night Market).
Future<void> openStoreImage(BuildContext context, {String kind = 'daily'}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => StoreImageScreen(kind: kind), settings: const RouteSettings(name: 'Store image')));

class StoreImageScreen extends StatefulWidget {
  const StoreImageScreen({super.key, this.kind = 'daily'});
  final String kind;
  @override
  State<StoreImageScreen> createState() => _StoreImageScreenState();
}

class _StoreImageScreenState extends State<StoreImageScreen> {
  final _key = GlobalKey();
  bool _busy = false;

  Future<Uint8List?> _png() async {
    final b = _key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (b == null) return null;
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  /// Copies the picture to the clipboard (every platform that supports it).
  Future<bool> _copy(Uint8List png) async {
    try {
      final c = SystemClipboard.instance;
      if (c == null) return false;
      final item = DataWriterItem(suggestedName: 'valowish-store.png')..add(Formats.png(png));
      await c.write([item]);
      return true;
    } catch (e) {
      debugPrint('Clipboard image failed: $e');
      return false;
    }
  }

  /// Phones: the gallery (VALOWISH album). Computers: the Pictures (or Downloads) folder.
  Future<String> _save(Uint8List png, String name) async {
    if (_phone) {
      if (!await Gal.hasAccess(toAlbum: true)) await Gal.requestAccess(toAlbum: true);
      await Gal.putImageBytes(png, album: 'VALOWISH', name: name);
      return 'Saved to your gallery';
    }
    Directory? dir;
    try {
      dir = await getDownloadsDirectory();
    } catch (_) {}
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    final pictures = home == null ? null : Directory('$home${Platform.pathSeparator}Pictures');
    if (pictures != null && await pictures.exists()) dir = pictures;
    dir ??= await getApplicationDocumentsDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$name.png');
    await f.writeAsBytes(png);
    return 'Saved to ${f.path}';
  }

  Future<void> _run({required bool share}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final png = await _png();
      if (png == null) throw StateError('nothing to save');
      final name = 'VALOWISH-${widget.kind == 'night' ? 'night-market' : 'store'}-${todayUtc()}';
      final copied = await _copy(png);
      final saved = await _save(png, name);
      if (share && _phone) {
        final tmp = File('${(await getTemporaryDirectory()).path}/$name.png');
        await tmp.writeAsBytes(png);
        await Share.shareXFiles([XFile(tmp.path, mimeType: 'image/png')], text: widget.kind == 'night' ? 'My VALORANT Night Market' : 'My VALORANT store today');
      }
      showAppToast('$saved${copied ? ' · copied to the clipboard' : ''}', seconds: 4);
    } catch (e) {
      showAppToast('Could not save the picture: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.kind == 'night' ? 'NIGHT MARKET PICTURE' : 'STORE IMAGE')),
      body: Column(children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: RepaintBoundary(key: _key, child: StoreImageCard(kind: widget.kind)),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(children: [
              const ImageOptions(),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _run(share: false),
                    icon: const Icon(Icons.download),
                    label: const Text('DOWNLOAD'),
                  ),
                ),
                if (_phone) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => _run(share: true),
                      icon: const Icon(Icons.share),
                      label: const Text('DOWNLOAD + SHARE'),
                    ),
                  ),
                ],
              ]),
              const SizedBox(height: 6),
              const Muted('The picture is also copied to your clipboard, ready to paste.', size: 11),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// What the picture shows. Wishlist hearts and priority ranks are off by
/// default; the shape follows the share ratio (Store Experience).
class ImageOptions extends StatelessWidget {
  const ImageOptions({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: StorePrefs.instance,
        builder: (context, _) {
          final p = StorePrefs.instance;
          Widget chip(String key, String label) => FilterChip(
                label: Text(label),
                selected: p.on(key),
                onSelected: (v) => p.put(key, v),
              );
          return Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
            chip('img.price', 'Price'),
            chip('img.edition', 'Edition'),
            chip('img.wish', 'Wishlisted'),
            chip('img.rank', 'Priority rank'),
            chip('img.badge', 'Strategy badge'),
            chip('img.total', 'Total VP'),
            for (final r in const ['9:16', '4:5', '1:1', '16:9'])
              ChoiceChip(label: Text(r), selected: p.get<String>('img.ratio') == r, onSelected: (_) => p.put('img.ratio', r)),
          ]);
        },
      );
}

/// One offer on the picture.
class _Offer {
  _Offer(this.id, this.price, {this.was, this.off});
  final String id;
  final num? price;
  final num? was;
  final int? off;
}

/// The picture itself: 1080 px wide, VALOWISH style, in the chosen shape.
class StoreImageCard extends StatelessWidget {
  const StoreImageCard({super.key, this.kind = 'daily'});
  final String kind;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final p = StorePrefs.instance;
    final night = kind == 'night';
    final List<_Offer> offers;
    if (night) {
      final st = riotLive(s) ? s.riot.store : null;
      offers = [
        for (final o in st?.nightMarket ?? const [])
          _Offer(s.catalog.skinForLevel(o.itemId) ?? o.itemId, o.discountedCost ?? o.cost, was: o.cost, off: o.discountPercent),
      ];
    } else {
      offers = [for (final id in d.storeSlots.where((x) => x.isNotEmpty)) _Offer(id, priceOf(d, s.catalog.item(id)))];
    }
    final who = riotLive(s) ? s.riot.active!.riotId : d.profileName;
    final ratio = switch (p.get<String>('img.ratio')) { '9:16' => 9 / 16, '1:1' => 1.0, '16:9' => 16 / 9, _ => 4 / 5 };
    const width = 1080.0;
    final height = width / ratio;
    final n = offers.length;
    final cols = n <= 1 ? 1 : ratio >= 1.5 ? (n <= 4 ? n : 3) : ratio <= 0.6 ? (n <= 4 ? 1 : 2) : (n <= 4 ? 2 : 3);
    final rows = n == 0 ? 1 : (n / cols).ceil();
    final accent = night ? VColors.violet : VColors.red;
    final rank = {for (var i = 0; i < d.priority.length; i++) d.priority[i]: i + 1};
    final recs = {if (!night && p.on('img.badge') && StorePrefs.instance.strategy) for (final r in runEngine(d, s.catalog, d.storeSlots).results) r.id: r};
    final total = offers.fold<num>(0, (a, o) => a + (o.price ?? 0));
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(40),
      decoration: BoxDecoration(
        color: VColors.bg,
        gradient: RadialGradient(center: const Alignment(1, -1), radius: 1.4, colors: [accent.withValues(alpha: 0.22), VColors.bg]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Image.asset('assets/branding/valowish-mark-256.png', height: 56),
          const SizedBox(width: 16),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(night ? 'NIGHT MARKET' : 'DAILY STORE', style: VText.d(54, color: night ? VColors.violet : VColors.text, weight: FontWeight.w900)),
            Text('${todayUtc()}${who.isEmpty ? '' : ' · $who'}', style: VText.m(18, color: VColors.muted)),
          ])),
        ]),
        const SizedBox(height: 24),
        Expanded(
          child: n == 0
              ? Center(child: Text('NO OFFERS YET', style: VText.d(32, color: VColors.muted)))
              : LayoutBuilder(builder: (context, box) {
                  const gap = 18.0;
                  final w = (box.maxWidth - gap * (cols - 1)) / cols;
                  final h = (box.maxHeight - gap * (rows - 1)) / rows;
                  return Wrap(spacing: gap, runSpacing: gap, children: [
                    for (final o in offers)
                      Builder(builder: (context) {
                        final it = s.catalog.item(o.id);
                        final c = itemColor(it);
                        final wanted = d.wishlist.contains(o.id) || d.priority.contains(o.id);
                        final big = h > 260;
                        return Container(
                          width: w,
                          height: h,
                          padding: EdgeInsets.all(big ? 22 : 14),
                          decoration: ShapeDecoration(
                            shape: cutShape(cut: 22, side: BorderSide(color: c.withValues(alpha: 0.6), width: 2)),
                            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                                colors: [Color.alphaBlend(c.withValues(alpha: 0.38), VColors.panel), Color.alphaBlend(c.withValues(alpha: 0.08), VColors.panel2)]),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Row(children: [
                              if (p.on('img.edition')) EditionChip(it, size: big ? 18 : 13),
                              const Spacer(),
                              if (recs[o.id] != null) ...[Badge2(recs[o.id]!.label, Color(recs[o.id]!.color)), const SizedBox(width: 8)],
                              if (p.on('img.rank') && rank[o.id] != null) Text('#${rank[o.id]}', style: VText.d(big ? 28 : 20, color: VColors.gold)),
                              if (p.on('img.wish') && wanted) ...[const SizedBox(width: 8), Icon(Icons.favorite, color: VColors.red, size: big ? 34 : 24)],
                              if (o.off != null) ...[const SizedBox(width: 8), Text('−${o.off}%', style: VText.d(big ? 28 : 20, color: VColors.violet))],
                            ]),
                            Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Center(child: Art(it, height: h * 0.42)))),
                            Text(it.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(big ? 34 : 24, weight: FontWeight.w900)),
                            Row(children: [
                              Expanded(child: Text(it.weapon.toUpperCase(), style: VText.m(big ? 16 : 13))),
                              if (o.was != null && p.on('img.price'))
                                Text('${fmt(o.was!)} ', style: VText.m(big ? 18 : 14, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough)),
                              if (p.on('img.price'))
                                Text(o.price == null ? priceLabel(d, it) : '${fmt(o.price!)} VP', style: VText.d(big ? 28 : 22, color: VColors.gold)),
                            ]),
                          ]),
                        );
                      }),
                  ]);
                }),
        ),
        const SizedBox(height: 20),
        Row(children: [
          if (p.on('img.wish')) ...[
            const Icon(Icons.favorite, color: VColors.red, size: 18),
            const SizedBox(width: 6),
            Text('ON MY WISHLIST', style: VText.m(14)),
          ],
          const Spacer(),
          if (p.on('img.total') && total > 0) ...[
            Text('TOTAL ', style: VText.m(16)),
            Text('${fmt(total)} VP', style: VText.d(26, color: VColors.gold)),
            const SizedBox(width: 24),
          ],
          Text('VALOWISH', style: VText.d(22, color: VColors.red, weight: FontWeight.w900)),
        ]),
      ]),
    );
  }
}

/// Any widget on screen as a picture: copied to the clipboard, then shared
/// (phones) or saved to Pictures (computers). Used by Strat Roulette.
Future<void> sharePicture(GlobalKey key, {required String name, required String text}) async {
  try {
    final b = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (b == null) throw StateError('nothing to share');
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    final png = data!.buffer.asUint8List();
    var copied = false;
    try {
      final c = SystemClipboard.instance;
      if (c != null) {
        await c.write([DataWriterItem(suggestedName: '$name.png')..add(Formats.png(png))]);
        copied = true;
      }
    } catch (_) {}
    if (_phone) {
      final tmp = File('${(await getTemporaryDirectory()).path}/$name.png');
      await tmp.writeAsBytes(png);
      await Share.shareXFiles([XFile(tmp.path, mimeType: 'image/png')], text: text);
      return;
    }
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    Directory? dir = home == null ? null : Directory('$home${Platform.pathSeparator}Pictures');
    if (dir == null || !await dir.exists()) dir = await getApplicationDocumentsDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$name.png');
    await f.writeAsBytes(png);
    showAppToast('Saved to ${f.path}${copied ? ' · copied to the clipboard' : ''}', seconds: 4);
  } catch (e) {
    showAppToast('Could not make the picture: $e');
  }
}
