// 11.0: pictures for PDFs, made small so a long Store History stays light.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import 'media_cache.dart';

// 13.0: shrunk pictures are kept for the session, so a second PDF is instant.
final Map<String, Uint8List?> _done = {};

/// The picture at [url] as a PNG at most 240 pixels wide (null if it can't load).

Future<Uint8List?> pdfPicture(String url) async {
  if (_done.containsKey(url)) return _done[url];
  try {
    Uint8List? raw;
    if (kIsWeb) {
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (r.statusCode == 200) raw = r.bodyBytes;
    } else {
      raw = await MediaCache.instance.bytes([url]);
    }
    if (raw == null) return _done[url] = null;
    // The device's own decoder, straight to a small size: much faster than
    // decoding the full picture in Dart.
    Uint8List? small;
    try {
      final codec = await ui.instantiateImageCodec(raw, targetWidth: 240);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      small = data?.buffer.asUint8List();
    } catch (_) {
      small = await compute(_shrink, raw);
    }
    return _done[url] = small ?? raw;
  } catch (_) {
    return null;
  }
}

/// Many pictures at once, [parallel] at a time.
Future<Map<String, Uint8List?>> pdfPictures(Iterable<String> urls, {int parallel = 8}) async {
  final list = urls.toSet().where((u) => u.isNotEmpty).toList();
  final out = <String, Uint8List?>{};
  var next = 0;
  Future<void> worker() async {
    while (next < list.length) {
      final u = list[next++];
      out[u] = await pdfPicture(u);
    }
  }
  await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
  return out;
}

Uint8List? _shrink(Uint8List raw) {
  final d = img.decodeImage(raw);
  if (d == null) return null;
  final r = d.width > 240 ? img.copyResize(d, width: 240, interpolation: img.Interpolation.average) : d;
  return Uint8List.fromList(img.encodePng(r, level: 6));
}
