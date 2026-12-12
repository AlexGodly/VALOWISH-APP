// Pictures from the web, kept on this device for offline use (MediaCache).
// webImage() takes the same options as Image.network.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../platform/media_cache.dart';

/// A web picture through the offline cache. [fallbacks] are tried in order when
/// the first one can't be had (or is valorant-api's "X" placeholder).
@immutable
class CachedNetImage extends ImageProvider<CachedNetImage> {
  const CachedNetImage(this.url, {this.fallbacks = const []});
  final String url;
  final List<String> fallbacks;

  @override
  Future<CachedNetImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(CachedNetImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(key, decode), scale: 1, debugLabel: url);

  Future<ui.Codec> _load(CachedNetImage key, ImageDecoderCallback decode) async {
    final b = await MediaCache.instance.bytes([key.url, ...key.fallbacks]);
    if (b == null) {
      // Let a later attempt (back online) try again.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      throw StateError('Picture unavailable: $url');
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(b));
  }

  @override
  bool operator ==(Object other) => other is CachedNetImage && other.url == url && listEquals(other.fallbacks, fallbacks);

  @override
  int get hashCode => Object.hash(url, Object.hashAll(fallbacks));
}

/// Image.network, but kept for offline use.
Image webImage(
  String src, {
  Key? key,
  List<String> fallbacks = const [],
  double? width,
  double? height,
  BoxFit? fit,
  Alignment alignment = Alignment.center,
  Color? color,
  BlendMode? colorBlendMode,
  FilterQuality filterQuality = FilterQuality.medium,
  int? cacheWidth,
  int? cacheHeight,
  ImageErrorWidgetBuilder? errorBuilder,
  ImageLoadingBuilder? loadingBuilder,
  ImageFrameBuilder? frameBuilder,
  bool gaplessPlayback = false,
}) =>
    Image(
      key: key,
      image: ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, CachedNetImage(src, fallbacks: fallbacks)),
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      color: color,
      colorBlendMode: colorBlendMode,
      filterQuality: filterQuality,
      errorBuilder: errorBuilder,
      loadingBuilder: loadingBuilder,
      frameBuilder: frameBuilder,
      gaplessPlayback: gaplessPlayback,
    );
