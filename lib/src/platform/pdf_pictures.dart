// 11.0: pictures for PDFs, made small so a long Store History stays light.
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import 'media_cache.dart';

/// The picture at [url] as a PNG at most 300 pixels wide (null if it can't load).
Future<Uint8List?> pdfPicture(String url) async {
  try {
    Uint8List? raw;
    if (kIsWeb) {
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (r.statusCode == 200) raw = r.bodyBytes;
    } else {
      raw = await MediaCache.instance.bytes([url]);
    }
    if (raw == null) return null;
    final small = await compute(_shrink, raw);
    return small ?? raw;
  } catch (_) {
    return null;
  }
}

Uint8List? _shrink(Uint8List raw) {
  final d = img.decodeImage(raw);
  if (d == null) return null;
  final r = d.width > 300 ? img.copyResize(d, width: 300, interpolation: img.Interpolation.average) : d;
  return Uint8List.fromList(img.encodePng(r, level: 6));
}
