// 13.0: a playbook plan as an animated GIF, made off the main thread.
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// One captured frame: its RGBA pixels and how long it stays (in 1/100 s).
typedef GifFrame = (int width, int height, Uint8List rgba, int hundredths);

Future<Uint8List> encodeGif(List<GifFrame> frames) => compute(_encode, frames);

Uint8List _encode(List<GifFrame> frames) {
  final enc = img.GifEncoder(repeat: 0, samplingFactor: 12);
  for (final (w, h, rgba, d) in frames) {
    final im = img.Image.fromBytes(width: w, height: h, bytes: rgba.buffer, numChannels: 4, order: img.ChannelOrder.rgba);
    enc.addFrame(im, duration: d);
  }
  return enc.finish() ?? Uint8List(0);
}
