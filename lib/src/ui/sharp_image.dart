// VALOWISH 34.0.1: a picture made sharp at the size it is shown, on this
// device: enlarged with a clean filter and its edges brought back. Drawn once,
// then it is an ordinary picture, so scrolling costs nothing.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'net_image.dart';

/// The part of a picture that fills [box], centred at [x], [y] (-1..1) and
/// zoomed in [z] times.
Rect coverRect(Size image, Size box, double x, double y, double z) {
  final k = math.max(box.width / image.width, box.height / image.height) * z;
  final w = box.width / k, h = box.height / k;
  return Rect.fromLTWH((image.width - w) * (x + 1) / 2, (image.height - h) * (y + 1) / 2, w, h);
}

class SharpCover extends StatefulWidget {
  const SharpCover({super.key, required this.url, this.x = 0, this.y = 0, this.z = 1, this.soft = false, this.live = false, this.hd = '', this.drawn = false, this.missing});

  /// 45.0: a small drawn picture: its lines are followed when it is enlarged.
  final bool drawn;

  /// Shown when the picture can't be loaded.
  final Widget? missing;
  final String url;

  /// A larger copy to try first ('' = none).
  final String hd;
  final double x, y, z;

  /// Blurred, as a backdrop.
  final bool soft;

  /// While it is being moved: drawn directly, sharpened when you let go.
  final bool live;
  @override
  State<SharpCover> createState() => _SharpCoverState();
}

class _SharpCoverState extends State<SharpCover> {
  static Future<ui.FragmentProgram>? _program, _lines;

  /// Pictures are made one after the other, so a page full of them stays smooth.
  static Future<void> _queue = Future.value();

  static Future<ui.Image> _pass(ui.Image from, Rect src, Size to, double sharp) async {
    final sh = (await (_lines ??= ui.FragmentProgram.fromAsset('shaders/line.frag'))).fragmentShader();
    for (final (i, v) in [to.width, to.height, src.left, src.top, src.width, src.height, from.width.toDouble(), from.height.toDouble(), sharp].indexed) {
      sh.setFloat(i, v);
    }
    sh.setImageSampler(0, from);
    final rec = ui.PictureRecorder();
    Canvas(rec).drawRect(Offset.zero & to, Paint()..shader = sh);
    final pic = rec.endRecording();
    try {
      return await pic.toImage(to.width.round(), to.height.round());
    } finally {
      pic.dispose();
      sh.dispose();
    }
  }

  /// Twice as large along its lines, as often as needed, then crisp again.
  Future<ui.Image?> _drawn(ui.Image img, Rect src, Size px) async {
    final before = _queue, done = Completer<void>();
    _queue = done.future;
    await before;
    final steps = <ui.Image>[];
    try {
      if (!mounted) return null;
      Rect all(ui.Image i) => Offset.zero & _sizeOf(i);
      Future<ui.Image> next(ui.Image from, Rect part, Size to, double sharp) async {
        final i = await _pass(from, part, to, sharp);
        steps.add(i);
        return i;
      }

      // Without its specks first, or they would grow with it.
      var from = await next(img, all(img), _sizeOf(img), -0.07), part = src;
      while (part.width * 2 < px.width * 0.95) {
        from = await next(from, part, Size((part.width * 2).roundToDouble(), (part.height * 2).roundToDouble()), 0);
        from = await next(from, all(from), _sizeOf(from), -0.055);
        from = await next(from, all(from), _sizeOf(from), 0.8);
        part = all(from);
      }
      from = await next(from, part, px, 0);
      return await _pass(from, all(from), px, 1);
    } catch (_) {
      _noLines = true;
      return null;
    } finally {
      for (final s in steps) {
        s.dispose();
      }
      done.complete();
    }
  }

  static bool _noLines = false;
  static Size _sizeOf(ui.Image i) => Size(i.width.toDouble(), i.height.toDouble());

  /// Large copies that aren't made yet: not asked for again this session.
  static final Set<String> _missing = {};
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(_got, onError: (_, __) => _next());
  late List<String> _urls = _list();
  int _at = 0;
  ImageInfo? _image;
  ui.Image? _made;
  String _madeFor = '', _making = '';
  bool _failed = false;

  List<String> _list() {
    final u = widget.url.split('#').first;
    final hd = hdCopy(u);
    return [if (widget.hd.isNotEmpty && !_missing.contains(widget.hd)) widget.hd, if (hd != null) hd, u];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) _load();
  }

  @override
  void didUpdateWidget(SharpCover old) {
    super.didUpdateWidget(old);
    if (old.url == widget.url) return;
    _urls = _list();
    _at = 0;
    _failed = false;
    _madeFor = '';
    _load();
  }

  void _load() {
    _stream?.removeListener(_listener);
    _stream = NetworkImage(_urls[_at]).resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  void _next() {
    if (_urls[_at] == widget.hd) _missing.add(widget.hd);
    if (!mounted) return;
    if (_at + 1 < _urls.length) {
      _at++;
      _load();
    } else {
      setState(() => _failed = true);
    }
  }

  void _got(ImageInfo i, bool _) {
    if (!mounted) return i.dispose();
    setState(() {
      _image?.dispose();
      _image = i;
      _madeFor = '';
    });
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    _made?.dispose();
    super.dispose();
  }

  Future<void> _make(Size px, String key) async {
    if (_making == key) return;
    _making = key;
    final img = _image!.image.clone();
    ui.Image? out;
    try {
      final src = coverRect(Size(img.width.toDouble(), img.height.toDouble()), px, widget.x, widget.y, widget.z);
      if (widget.drawn && !_noLines && px.width > src.width * 1.05) {
        out = await _drawn(img, src, px);
        if (out != null) return _take(out, key);
        if (!mounted) return;
      }
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      var size = px;
      if (widget.soft) {
        size = Size(200, math.max(1, (200 * px.height / px.width).roundToDouble()));
        c.saveLayer(Offset.zero & size, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5, tileMode: TileMode.clamp));
        c.drawImageRect(img, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
        c.restore();
      } else if (px.width > src.width * 1.02) {
        try {
          final sh = (await (_program ??= ui.FragmentProgram.fromAsset('shaders/sharp.frag'))).fragmentShader();
          for (final (i, v) in [px.width, px.height, src.left, src.top, src.width, src.height, img.width.toDouble(), img.height.toDouble(), 1.3].indexed) {
            sh.setFloat(i, v);
          }
          sh.setImageSampler(0, img);
          c.drawRect(Offset.zero & px, Paint()..shader = sh);
        } catch (_) {
          c.drawImageRect(img, src, Offset.zero & px, Paint()..filterQuality = FilterQuality.high);
        }
      } else {
        c.drawImageRect(img, src, Offset.zero & px, Paint()..filterQuality = FilterQuality.medium);
      }
      final pic = rec.endRecording();
      out = await pic.toImage(size.width.round(), size.height.round());
      pic.dispose();
    } catch (_) {
    } finally {
      img.dispose();
    }
    if (_making == key) _making = '';
    if (out != null) _take(out, key);
  }

  void _take(ui.Image out, String key) {
    if (!mounted || _madeFor == key) return out.dispose();
    setState(() {
      _made?.dispose();
      _made = out;
      _madeFor = key;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Offline: the copy kept on this device.
    if (_failed) return webImage(widget.url, fit: BoxFit.cover, alignment: Alignment(widget.x, widget.y), errorBuilder: (_, __, ___) => widget.missing ?? const SizedBox.expand());
    final info = _image;
    if (info == null) return const SizedBox.expand();
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(builder: (context, box) {
      if (!box.hasBoundedWidth || !box.hasBoundedHeight || box.maxWidth < 1 || box.maxHeight < 1) return const SizedBox.shrink();
      final k = math.min(dpr, 3840 / box.maxWidth);
      final px = Size((box.maxWidth * k).roundToDouble(), (box.maxHeight * k).roundToDouble());
      final key = '${px.width}x${px.height}|${widget.x}|${widget.y}|${widget.z}|${widget.soft}|$_at|${widget.url}';
      if (!widget.live && key != _madeFor) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _image != null && key != _madeFor) _make(px, key); });
      if (_made != null && _madeFor == key) return RawImage(image: _made, fit: BoxFit.fill, filterQuality: widget.soft ? FilterQuality.high : FilterQuality.low, width: box.maxWidth, height: box.maxHeight);
      return CustomPaint(size: Size(box.maxWidth, box.maxHeight), painter: _Direct(info.image, widget.x, widget.y, widget.z));
    });
  }
}

class _Direct extends CustomPainter {
  const _Direct(this.image, this.x, this.y, this.z);
  final ui.Image image;
  final double x, y, z;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(image, coverRect(Size(image.width.toDouble(), image.height.toDouble()), size, x, y, z), Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
  @override
  bool shouldRepaint(_Direct o) => o.image != image || o.x != x || o.y != y || o.z != z;
}
