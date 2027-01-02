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
import '../data/ratings.dart';
import '../data/store_prefs.dart';
import '../engine/engine.dart' show fmt;
import 'net_image.dart' show PicturesLoading;
import 'cosmetics.dart';
import 'profiles.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

bool get _phone => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// [kind]: 'daily', 'night' (Night Market), 'accessories', or 'all' (one picture
/// with the parts you choose).
Future<void> openStoreImage(BuildContext context, {String kind = 'daily'}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => StoreImageScreen(kind: kind), settings: const RouteSettings(name: 'Store image')));

/// The picture button on every store tab: this store's picture, another one,
/// or the all-in-one picture with the parts you choose.
Future<void> chooseStoreImage(BuildContext context, {String current = 'daily'}) async {
  final kind = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('Share picture', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18))),
        for (final o in const [
          ('daily', Icons.storefront, 'Daily Store', 'Today\'s four offers'),
          ('night', Icons.nightlight_round, 'Night Market', 'Your six discounted offers'),
          ('accessories', Icons.style_outlined, 'Accessories', 'This week\'s Kingdom Credits offers'),
          ('all', Icons.dashboard_customize_outlined, 'All-in-one', 'Pick any of the three in one picture'),
        ])
          ListTile(
            leading: Icon(o.$2, color: o.$1 == 'night' ? VColors.violet : o.$1 == 'all' ? VColors.gold : VColors.red),
            title: Text(o.$3, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(o.$4, style: const TextStyle(fontSize: 11, color: VColors.muted)),
            trailing: o.$1 == current ? const Icon(Icons.check, color: VColors.green) : const Icon(Icons.chevron_right),
            onTap: () => Navigator.pop(c, o.$1),
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (kind != null && context.mounted) await openStoreImage(context, kind: kind);
}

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
    await PicturesLoading.settle();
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
      final name = 'VALOWISH-${switch (widget.kind) { 'night' => 'night-market', 'accessories' => 'accessories', 'all' => 'my-store', _ => 'store' }}-${todayUtc()}';
      final copied = await _copy(png);
      final saved = await _save(png, name);
      if (share && _phone) {
        final tmp = File('${(await getTemporaryDirectory()).path}/$name.png');
        await tmp.writeAsBytes(png);
        await Share.shareXFiles([XFile(tmp.path, mimeType: 'image/png')], text: switch (widget.kind) { 'night' => 'My VALORANT Night Market', 'accessories' => 'My VALORANT accessories this week', _ => 'My VALORANT store today' });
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
      appBar: AppBar(title: Text(switch (widget.kind) { 'night' => 'Night market picture', 'accessories' => 'Accessories picture', 'all' => 'All-in-one picture', _ => 'Store image' })),
      body: Column(children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: RepaintBoundary(key: _key, child: ListenableBuilder(listenable: StorePrefs.instance, builder: (context, _) => StoreImageCard(kind: widget.kind))),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(children: [
              if (widget.kind == 'all') ...[
                ListenableBuilder(
                  listenable: StorePrefs.instance,
                  builder: (context, _) {
                    final on = imageSections();
                    return Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
                      const Padding(padding: EdgeInsets.only(top: 10, right: 4), child: Text('In the picture:', style: TextStyle(fontSize: 11, color: VColors.muted))),
                      for (final k in kImageSections)
                        PremiumChip(
                          label: Text(k.$2),
                          selected: on.contains(k.$1),
                          onSelected: (v) {
                            final next = {...on};
                            v ? next.add(k.$1) : next.remove(k.$1);
                            if (next.isEmpty) return;
                            StorePrefs.instance.put('img.sections', [for (final x in kImageSections) if (next.contains(x.$1)) x.$1].join(','));
                          },
                        ),
                    ]);
                  },
                ),
                const SizedBox(height: 6),
              ],
              const ImageOptions(),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _run(share: false),
                    icon: const Icon(Icons.download),
                    label: const Text('Download'),
                  ),
                ),
                if (_phone) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => _run(share: true),
                      icon: const Icon(Icons.share),
                      label: const Text('Download + share'),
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
          Widget chip(String key, String label) => PremiumChip(
                label: Text(label),
                selected: p.on(key),
                onSelected: (v) => p.put(key, v),
              );
          return Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
            chip('img.price', 'Price'),
            chip('img.edition', 'Edition'),
            chip('img.wish', 'Wishlisted'),
            chip('img.rating', 'Ratings'),
            chip('img.rank', 'Priority rank'),
            chip('img.badge', 'Strategy badge'),
            chip('img.total', 'Total VP'),
            for (final r in const ['9:16', '4:5', '1:1', '16:9'])
              PremiumChip(label: Text(r), selected: p.get<String>('img.ratio') == r, onSelected: (_) => p.put('img.ratio', r)),
          ]);
        },
      );
}

/// One offer on the picture.
class _Offer {
  _Offer(this.id, this.price, {this.was, this.off, this.kc = false});
  final String id;
  final num? price;
  final num? was;
  final int? off;
  /// Paid with Kingdom Credits (accessories).
  final bool kc;
}

/// One part of the picture: Daily Store, Night Market or Accessories.
class _Section {
  _Section(this.key, this.title, this.accent, this.offers);
  final String key, title;
  final Color accent;
  final List<_Offer> offers;
}

const kImageSections = [('daily', 'Daily Store'), ('night', 'Night Market'), ('accessories', 'Accessories')];

/// Which parts the combined picture shows (all three by default).
Set<String> imageSections() {
  final v = StorePrefs.instance.get<String>('img.sections');
  final set = v.split(',').where((x) => kImageSections.any((k) => k.$1 == x)).toSet();
  return set.isEmpty ? {'daily'} : set;
}

List<_Section> _sectionsFor(AppScope s, String kind) {
  final d = s.data;
  final st = riotLive(s) ? s.riot.store : null;
  _Section daily() => _Section('daily', 'DAILY STORE', VColors.red,
      [for (final id in d.storeSlots.where((x) => x.isNotEmpty)) _Offer(id, priceOf(d, s.catalog.item(id)))]);
  _Section night() => _Section('night', 'NIGHT MARKET', VColors.violet, [
        for (final o in st?.nightMarket ?? const [])
          _Offer(s.catalog.skinForLevel(o.itemId) ?? o.itemId, o.discountedCost ?? o.cost, was: o.cost, off: o.discountPercent),
      ]);
  _Section acc() => _Section('accessories', 'ACCESSORIES', VColors.gold, [
        for (final o in st?.accessories ?? const [])
          _Offer(s.catalog.idForRiot(o.kind, o.item) ?? o.item, o.cost, kc: true),
      ]);
  return switch (kind) {
    'night' => [night()],
    'accessories' => [acc()],
    'all' => [
        for (final k in kImageSections)
          if (imageSections().contains(k.$1)) switch (k.$1) { 'night' => night(), 'accessories' => acc(), _ => daily() },
      ].where((x) => x.offers.isNotEmpty || x.key == 'daily').toList(),
    _ => [daily()],
  };
}

/// The picture itself: 1080 px wide, VALOWISH style, in the chosen shape.
/// [kind]: 'daily', 'night', 'accessories', or 'all' (the parts you pick).
class StoreImageCard extends StatelessWidget {
  const StoreImageCard({super.key, this.kind = 'daily'});
  final String kind;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final p = StorePrefs.instance;
    final sections = _sectionsFor(s, kind);
    final single = sections.length == 1 ? sections.first : null;
    final who = riotLive(s) ? s.riot.active!.riotId : d.profileName;
    if (p.on('img.rating')) Ratings.instance.load();
    final ratio = switch (p.get<String>('img.ratio')) { '9:16' => 9 / 16, '1:1' => 1.0, '16:9' => 16 / 9, _ => 4 / 5 };
    const width = 1080.0;
    final height = width / ratio;
    final accent = single?.accent ?? VColors.red;
    final rank = {for (var i = 0; i < d.priority.length; i++) d.priority[i]: i + 1};
    final recs = {if (kind == 'daily' && p.on('img.badge') && StorePrefs.instance.strategy) for (final r in runEngine(d, s.catalog, d.storeSlots).results) r.id: r};
    num vp = 0, kc = 0;
    for (final sec in sections) {
      for (final o in sec.offers) {
        if (o.kc) {
          kc += o.price ?? 0;
        } else {
          vp += o.price ?? 0;
        }
      }
    }
    final title = single?.title ?? 'MY STORE';
    final subtitle = single == null ? sections.map((x) => x.title).join(' · ') : '';
    int colsFor(int n, double r) => n <= 1 ? 1 : r >= 1.5 ? (n <= 4 ? n : 3) : r <= 0.6 ? (n <= 4 ? (single == null ? 2 : 1) : 2) : (n <= 4 ? 2 : 3);
    // Combined pictures put more cards on a row so every part fits.
    int colsCombined(int n) => n <= 2 ? n : ratio >= 1.5 ? 6 : ratio <= 0.6 ? 3 : (n <= 4 ? 4 : 3);

    Widget card(_Offer o, double w, double h) {
      final it = s.catalog.item(o.id);
      final c = itemColor(it);
      final wanted = d.wishlist.contains(o.id) || d.priority.contains(o.id);
      final big = h > 260;
      final small = h < 170;
      return Container(
        width: w,
        height: h,
        padding: EdgeInsets.all(big ? 22 : small ? 8 : 14),
        decoration: ShapeDecoration(
          shape: cutShape(cut: small ? 12 : 22, side: BorderSide(color: c.withValues(alpha: 0.6), width: 2)),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color.alphaBlend(c.withValues(alpha: 0.38), VColors.panel), Color.alphaBlend(c.withValues(alpha: 0.08), VColors.panel2)]),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (p.on('img.edition') && !o.kc) EditionChip(it, size: big ? 18 : small ? 10 : 13),
            if (o.kc) Text((kKindNames[it.kind] ?? 'Accessory').toUpperCase(), style: VText.m(big ? 15 : small ? 9 : 12, color: VColors.gold)),
            const Spacer(),
            if (recs[o.id] != null) ...[Badge2(recs[o.id]!.label, Color(recs[o.id]!.color)), const SizedBox(width: 8)],
            if (p.on('img.rank') && rank[o.id] != null) Text('#${rank[o.id]}', style: VText.d(big ? 28 : small ? 14 : 20, color: VColors.gold)),
            if (p.on('img.wish') && wanted) ...[const SizedBox(width: 6), Icon(Icons.favorite, color: VColors.red, size: big ? 34 : small ? 16 : 24)],
            if (o.off != null) ...[const SizedBox(width: 6), Text('−${o.off}%', style: VText.d(big ? 28 : small ? 14 : 20, color: VColors.violet))],
          ]),
          Expanded(child: Padding(padding: EdgeInsets.symmetric(vertical: small ? 4 : 10), child: Center(child: Art(it, height: h * 0.42)))),
          Text(it.name.toUpperCase(), maxLines: small ? 2 : 1, overflow: TextOverflow.ellipsis, style: VText.d(big ? 34 : small ? 16 : 24, weight: FontWeight.w900)),
          Row(children: [
            if (!small) Expanded(child: Text(it.weapon.toUpperCase(), style: VText.m(big ? 16 : 13))) else const Spacer(),
            if (p.on('img.rating')) ...[
              // Every offer gets its rating; one nobody rated yet shows an empty star.
              if (Ratings.instance.of(o.id) case final r? when r.count > 0) ...[
                Icon(Icons.star_rounded, color: VColors.gold, size: big ? 30 : small ? 14 : 20),
                Text(r.average.toStringAsFixed(1), style: VText.d(big ? 24 : small ? 12 : 18, color: VColors.gold, weight: FontWeight.w800)),
              ] else ...[
                Icon(Icons.star_border_rounded, color: VColors.muted, size: big ? 30 : small ? 14 : 20),
                Text('—', style: VText.d(big ? 24 : small ? 12 : 18, color: VColors.muted, weight: FontWeight.w800)),
              ],
              SizedBox(width: small ? 6 : 10),
            ],
            if (o.was != null && p.on('img.price'))
              Text('${fmt(o.was!)} ', style: VText.m(big ? 18 : small ? 10 : 14, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough)),
            if (p.on('img.price'))
              Text(o.price == null ? priceLabel(d, it) : '${fmt(o.price!)} ${o.kc ? 'KC' : 'VP'}', style: VText.d(big ? 28 : small ? 15 : 22, color: VColors.gold)),
          ]),
        ]),
      );
    }

    Widget grid(_Section sec, BoxConstraints box, int cols) {
      const gap = 14.0;
      final n = sec.offers.length;
      final rows = n == 0 ? 1 : (n / cols).ceil();
      final w = (box.maxWidth - gap * (cols - 1)) / cols;
      final h = (box.maxHeight - gap * (rows - 1)) / rows;
      if (n == 0) return Center(child: Text('No offers yet', style: VText.d(28, color: VColors.muted)));
      return Wrap(spacing: gap, runSpacing: gap, children: [for (final o in sec.offers) card(o, w, h)]);
    }

    // Combined: each part gets room for its rows.
    final cols = {for (final sec in sections) sec.key: single != null ? colsFor(sec.offers.length, ratio) : colsCombined(sec.offers.length)};
    final weights = {for (final sec in sections) sec.key: sec.offers.isEmpty ? 1 : (sec.offers.length / cols[sec.key]!).ceil()};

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
            Text(title, style: VText.d(54, color: single?.key == 'night' ? VColors.violet : VColors.text, weight: FontWeight.w900)),
            Text('${todayUtc()}${who.isEmpty ? '' : ' · $who'}${subtitle.isEmpty ? '' : ' · $subtitle'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(18, color: VColors.muted)),
          ])),
        ]),
        const SizedBox(height: 20),
        if (single != null)
          Expanded(child: LayoutBuilder(builder: (context, box) => grid(single, box, cols[single.key]!)))
        else
          for (final (i, sec) in sections.indexed) ...[
            if (i > 0) const SizedBox(height: 18),
            Row(children: [
              Container(width: 6, height: 26, color: sec.accent),
              const SizedBox(width: 10),
              Text(sec.title, style: VText.d(30, color: sec.accent, weight: FontWeight.w900)),
              const Spacer(),
              if (p.on('img.total') && sec.offers.isNotEmpty)
                Text('${fmt(sec.offers.fold<num>(0, (a, o) => a + (o.price ?? 0)))} ${sec.key == 'accessories' ? 'KC' : 'VP'}', style: VText.d(24, color: VColors.gold)),
            ]),
            const SizedBox(height: 10),
            Expanded(flex: weights[sec.key]!, child: LayoutBuilder(builder: (context, box) => grid(sec, box, cols[sec.key]!))),
          ],
        const SizedBox(height: 20),
        Row(children: [
          if (p.on('img.wish')) ...[
            const Icon(Icons.favorite, color: VColors.red, size: 18),
            const SizedBox(width: 6),
            Text('On my wishlist', style: VText.m(14)),
          ],
          const Spacer(),
          if (p.on('img.total') && single != null && (vp > 0 || kc > 0)) ...[
            Text('Total ', style: VText.m(16)),
            Text(vp > 0 ? '${fmt(vp)} VP' : '${fmt(kc)} KC', style: VText.d(26, color: VColors.gold)),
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
    await PicturesLoading.settle();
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


/// One picture action on any widget: 'copy' (clipboard), 'save' (gallery on
/// phones, Pictures on computers) or 'share'.
Future<void> pictureAction(GlobalKey key, {required String name, required String action, String text = ''}) async {
  try {
    final b = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (b == null) throw StateError('nothing to capture');
    await PicturesLoading.settle();
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    final png = data!.buffer.asUint8List();
    switch (action) {
      case 'copy':
        final c = SystemClipboard.instance;
        if (c == null) throw StateError('the clipboard can\'t take pictures here');
        await c.write([DataWriterItem(suggestedName: '$name.png')..add(Formats.png(png))]);
        showAppToast('Picture copied to the clipboard');
      case 'share':
        final tmp = File('${(await getTemporaryDirectory()).path}/$name.png');
        await tmp.writeAsBytes(png);
        await Share.shareXFiles([XFile(tmp.path, mimeType: 'image/png')], text: text);
      default:
        if (_phone) {
          if (!await Gal.hasAccess(toAlbum: true)) await Gal.requestAccess(toAlbum: true);
          await Gal.putImageBytes(png, album: 'VALOWISH', name: name);
          showAppToast('Saved to your gallery');
          return;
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
        showAppToast('Saved to ${f.path}', seconds: 4);
    }
  } catch (e) {
    showAppToast('Could not make the picture: $e');
  }
}
