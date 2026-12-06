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
import 'cosmetics.dart';
import 'profiles.dart';
import 'theme.dart';
import 'widgets.dart';

bool get _phone => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

Future<void> openStoreImage(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StoreImageScreen(), settings: const RouteSettings(name: 'Store image')));

class StoreImageScreen extends StatefulWidget {
  const StoreImageScreen({super.key});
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
      final name = 'VALOWISH-store-${todayUtc()}';
      final copied = await _copy(png);
      final saved = await _save(png, name);
      if (share && _phone) {
        final tmp = File('${(await getTemporaryDirectory()).path}/$name.png');
        await tmp.writeAsBytes(png);
        await Share.shareXFiles([XFile(tmp.path, mimeType: 'image/png')], text: 'My VALORANT store today');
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
      appBar: AppBar(title: const Text('STORE IMAGE')),
      body: Column(children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: RepaintBoundary(key: _key, child: const StoreImageCard()),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(children: [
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

/// The picture itself: 1080 px wide, VALOWISH style.
class StoreImageCard extends StatelessWidget {
  const StoreImageCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final ids = d.storeSlots.where((x) => x.isNotEmpty).toList();
    final who = riotLive(s) ? s.riot.active!.riotId : d.profileName;
    return Container(
      width: 1080,
      padding: const EdgeInsets.all(40),
      decoration: const BoxDecoration(
        color: VColors.bg,
        gradient: RadialGradient(center: Alignment(1, -1), radius: 1.4, colors: [Color(0x33FF4655), VColors.bg]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Image.asset('assets/branding/valowish-mark-256.png', height: 56),
          const SizedBox(width: 16),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('DAILY STORE', style: VText.d(54, weight: FontWeight.w900)),
            Text('${todayUtc()}${who.isEmpty ? '' : ' · $who'}', style: VText.m(18, color: VColors.muted)),
          ])),
        ]),
        const SizedBox(height: 28),
        if (ids.isEmpty)
          Padding(padding: const EdgeInsets.all(40), child: Center(child: Text('NO OFFERS YET', style: VText.d(32, color: VColors.muted))))
        else
          Wrap(spacing: 20, runSpacing: 20, children: [
            for (final id in ids)
              Builder(builder: (context) {
                final it = s.catalog.item(id);
                final c = itemColor(it);
                final wanted = d.wishlist.contains(id) || d.priority.contains(id);
                return Container(
                  width: (1000 - 20) / 2,
                  height: 330,
                  padding: const EdgeInsets.all(22),
                  decoration: ShapeDecoration(
                    shape: cutShape(cut: 22, side: BorderSide(color: c.withValues(alpha: 0.6), width: 2)),
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                        colors: [Color.alphaBlend(c.withValues(alpha: 0.38), VColors.panel), Color.alphaBlend(c.withValues(alpha: 0.08), VColors.panel2)]),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      EditionChip(it, size: 18),
                      const Spacer(),
                      if (wanted) const Icon(Icons.favorite, color: VColors.red, size: 34),
                    ]),
                    Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Center(child: Art(it, height: 150)))),
                    Text(it.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(34, weight: FontWeight.w900)),
                    Row(children: [
                      Expanded(child: Text(it.weapon.toUpperCase(), style: VText.m(16))),
                      Text(priceLabel(d, it), style: VText.d(28, color: VColors.gold)),
                    ]),
                  ]),
                );
              }),
          ]),
        const SizedBox(height: 24),
        Row(children: [
          const Icon(Icons.favorite, color: VColors.red, size: 18),
          const SizedBox(width: 6),
          Text('ON MY WISHLIST', style: VText.m(14)),
          const Spacer(),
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
