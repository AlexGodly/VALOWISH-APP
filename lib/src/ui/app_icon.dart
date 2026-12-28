// VALOWISH 41.0: the app's icon, picked in Settings › App icon. The icons are
// drawn from data/app_icon_marks.dart, so they stay sharp at any size and follow
// the app's theme.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/app_icon_marks.dart';
import '../data/store_prefs.dart';
import 'look.dart';

const _kOwn = 'assets/branding/valowish-mark-256.png';

/// (id, name, layer A top and bottom, layer B, tile).
typedef IconVariant = (String, String, int, int, int, int, int, int);
typedef IconMark = (String, String, String, String, String);

/// Every place the picked icon can go: (id, name, what it is).
const kIconPlaces = [
  ('top', 'Top of the app', 'The logo at the top left, or at the top of the side bar on a computer.'),
  ('dock', 'VALOWISH tab in the dock', 'The VALOWISH tab at the bottom, or in the side bar on a computer.'),
  ('start', 'Start-up screen', 'The logo while the app opens.'),
  ('window', 'Window and taskbar', 'The window\'s icon, the taskbar or Dock, and the tray.'),
  ('shortcut', 'Desktop shortcut', 'The VALOWISH shortcuts on your desktop and in the Start menu.'),
  ('phone', 'Phone app icon', 'The icon on your home screen.'),
  ('discord', 'Discord status', 'The picture friends see while you are in VALOWISH.'),
  ('browser', 'Browser tab', 'The small icon on the website\'s tab.'),
];

class AppIcons {
  AppIcons._();
  static StorePrefs get _p => StorePrefs.instance;
  static IconMark get mark => markOf(_p.get<String>('icon.mark'));
  static String get color => _p.get<String>('icon.color');

  static IconMark markOf(String id) => kIconMarks.firstWhere((m) => m.$1 == id, orElse: () => kIconMarks.first);

  /// The colours named [id]; "theme" gives the ones for the theme in use.
  static IconVariant variantOf(String id) {
    final want = id == 'theme' && Look.now != 'valowish' ? 'theme_${Look.now}' : id;
    return kIconVariants.firstWhere((v) => v.$1 == want, orElse: () => kIconVariants.first);
  }

  /// The one the app always had, which keeps its own picture.
  static bool isOwn(String mark, String color) => mark == 'insignia' && color == 'coral';

  /// Is a picked icon used at [place]? False: VALOWISH's own is.
  static bool at(String place) => _p.on('icon.on.$place') && !isOwn(mark.$1, color);

  /// The file name of the icon for [place], '' for the app's own.
  static String nameFor(String place, [String join = '-']) => at(place) ? '${mark.$1}$join${variantOf(color).$1}' : '';

  static final Map<String, Path> _paths = {};
  static Path path(String d) => _paths[d] ??= parseIconPath(d);
}

/// The path data used by the icons: M L H V C Q A Z with full coordinates.
Path parseIconPath(String d) {
  final t = RegExp(r'[MLHVCQAZ]|-?\d+(?:\.\d+)?').allMatches(d).map((m) => m[0]!).toList();
  final p = Path()..fillType = PathFillType.evenOdd;
  var i = 0, cmd = '';
  double x = 0, y = 0;
  double n() => double.parse(t[i++]);
  while (i < t.length) {
    if (RegExp('[A-Z]').hasMatch(t[i])) {
      cmd = t[i++];
      if (cmd == 'Z') {
        p.close();
        continue;
      }
    }
    switch (cmd) {
      case 'M':
        x = n();
        y = n();
        p.moveTo(x, y);
        cmd = 'L';
      case 'L':
        x = n();
        y = n();
        p.lineTo(x, y);
      case 'H':
        x = n();
        p.lineTo(x, y);
      case 'V':
        y = n();
        p.lineTo(x, y);
      case 'C':
        final a = n(), b = n(), c = n(), e = n();
        x = n();
        y = n();
        p.cubicTo(a, b, c, e, x, y);
      case 'Q':
        final a = n(), b = n();
        x = n();
        y = n();
        p.quadraticBezierTo(a, b, x, y);
      case 'A':
        final rx = n(), ry = n(), rot = n(), big = n() == 1, sweep = n() == 1;
        x = n();
        y = n();
        p.arcToPoint(Offset(x, y), radius: Radius.elliptical(rx, ry), rotation: rot, largeArc: big, clockwise: sweep);
      default:
        i++;
    }
  }
  return p;
}

/// Draws one icon: with its tile, or the mark alone in colours that can be read
/// on the app's theme, or the mark in one colour.
class IconPainter extends CustomPainter {
  IconPainter(this.mark, this.variant, {this.tile = false, this.color, this.radius = 0.22, this.scale = 0.62}) : light = Look.light;
  final IconMark mark;
  final IconVariant variant;
  final bool tile, light;
  final Color? color;
  final double radius, scale;

  /// Without its tile, a colour too close to the page is moved away from it.
  Color _fit(int hex) {
    if (tile) return Color(hex);
    final c = HSLColor.fromColor(Color(hex));
    if (light && c.lightness > 0.62) return c.withLightness(0.36).toColor();
    if (!light && c.lightness < 0.34) return c.withLightness(0.88).withSaturation((c.saturation * 0.4).clamp(0.0, 1.0)).toColor();
    return Color(hex);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    if (tile) {
      final r = Rect.fromLTWH(0, 0, s, s);
      final fill = Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, s), [Color(variant.$7), Color(variant.$8)]);
      radius > 0 ? canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(s * radius)), fill) : canvas.drawRect(r, fill);
    }
    final k = tile ? scale : 1.0;
    canvas.translate(s * (1 - k) / 2, s * (1 - k) / 2);
    canvas.scale(s * k / 128);
    for (final (d, a, b) in [(mark.$5, variant.$5, variant.$6), (mark.$4, variant.$3, variant.$4)]) {
      final paint = Paint()..isAntiAlias = true;
      color != null ? paint.color = color! : paint.shader = ui.Gradient.linear(Offset.zero, const Offset(0, 128), [_fit(a), _fit(b)]);
      canvas.drawPath(AppIcons.path(d), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(IconPainter old) => old.mark != mark || old.variant != variant || old.tile != tile || old.color != color || old.light != light;
}

/// VALOWISH's logo at one of its places: the picked icon, or the app's own.
class AppMark extends StatelessWidget {
  const AppMark({super.key, required this.place, required this.size, this.color});
  final String place;
  final double size;

  /// Draws it in one colour (the dock).
  final Color? color;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([StorePrefs.instance, Look.changed]),
        builder: (context, _) => AppIcons.at(place)
            ? SizedBox.square(dimension: size, child: CustomPaint(painter: IconPainter(AppIcons.mark, AppIcons.variantOf(AppIcons.color), color: color)))
            : Image.asset(_kOwn, width: color == null ? null : size, height: size, color: color, colorBlendMode: color == null ? null : BlendMode.srcIn, filterQuality: FilterQuality.medium),
      );
}

/// An icon as it looks on a phone: on its tile.
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.mark, required this.color, required this.size});
  final String mark, color;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: IconPainter(AppIcons.markOf(mark), AppIcons.variantOf(color), tile: true)),
      );
}

/// The picked icon as pixels, on its rounded tile: PNG, or raw RGBA.
Future<Uint8List> iconPixels(int px, {bool png = true}) async {
  final rec = ui.PictureRecorder();
  IconPainter(AppIcons.mark, AppIcons.variantOf(AppIcons.color), tile: true).paint(Canvas(rec), Size.square(px.toDouble()));
  final img = await rec.endRecording().toImage(px, px);
  final d = await img.toByteData(format: png ? ui.ImageByteFormat.png : ui.ImageByteFormat.rawStraightRgba);
  img.dispose();
  return d!.buffer.asUint8List();
}

/// A Windows .ico: small sizes as plain bitmaps (every Windows part reads
/// those), the big one as PNG.
Uint8List packIco(Map<int, Uint8List> rgba, Uint8List png256) {
  final parts = <(int, Uint8List)>[];
  for (final e in rgba.entries) {
    final n = e.key, src = e.value;
    final mask = ((n + 31) ~/ 32) * 4;
    final out = Uint8List(40 + n * n * 4 + mask * n);
    ByteData.sublistView(out)
      ..setUint32(0, 40, Endian.little)
      ..setInt32(4, n, Endian.little)
      ..setInt32(8, n * 2, Endian.little)
      ..setUint16(12, 1, Endian.little)
      ..setUint16(14, 32, Endian.little)
      ..setUint32(20, n * n * 4 + mask * n, Endian.little);
    var o = 40;
    for (var y = n - 1; y >= 0; y--) {
      for (var x = 0; x < n; x++) {
        final i = (y * n + x) * 4;
        out[o++] = src[i + 2];
        out[o++] = src[i + 1];
        out[o++] = src[i];
        out[o++] = src[i + 3];
      }
    }
    parts.add((n, out));
  }
  parts.add((256, png256));
  final head = Uint8List(6 + 16 * parts.length), h = ByteData.sublistView(head);
  h
    ..setUint16(2, 1, Endian.little)
    ..setUint16(4, parts.length, Endian.little);
  var at = head.length;
  for (final (i, p) in parts.indexed) {
    final o = 6 + i * 16;
    h
      ..setUint8(o, p.$1 == 256 ? 0 : p.$1)
      ..setUint8(o + 1, p.$1 == 256 ? 0 : p.$1)
      ..setUint16(o + 4, 1, Endian.little)
      ..setUint16(o + 6, 32, Endian.little)
      ..setUint32(o + 8, p.$2.length, Endian.little)
      ..setUint32(o + 12, at, Endian.little);
    at += p.$2.length;
  }
  return (BytesBuilder()
        ..add(head)
        ..add([for (final p in parts) ...p.$2]))
      .toBytes();
}
