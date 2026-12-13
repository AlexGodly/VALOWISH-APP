// Pictures from the web, exactly like Image.network (Flutter's own loader),
// with the offline copy (MediaCache) only when the internet can't give it:
//   1. the picture from the internet,
//   2. the next picture in [fallbacks] from the internet,
//   3. the copy kept on this device (for any of them),
//   4. your errorBuilder.
// Pictures that load are saved for offline use in the background.
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../platform/media_cache.dart';

/// Image.network, with fallbacks and the offline copy.
Widget webImage(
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
}) {
  final urls = [src, ...fallbacks].where((u) => u.startsWith('http')).toList();
  Widget attempt(int i, BuildContext context, Object error, StackTrace? stack) {
    if (i < urls.length) {
      return Image.network(
        urls[i],
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        color: color,
        colorBlendMode: colorBlendMode,
        filterQuality: filterQuality,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        loadingBuilder: loadingBuilder,
        frameBuilder: _saveWhenShown(urls[i], frameBuilder),
        gaplessPlayback: gaplessPlayback,
        errorBuilder: (c, e, s) => attempt(i + 1, c, e, s),
      );
    }
    // Offline: the copy kept on this device.
    return _OfflineCopy(
      urls: urls,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      color: color,
      colorBlendMode: colorBlendMode,
      filterQuality: filterQuality,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      orElse: (c) => errorBuilder?.call(c, error, stack) ?? SizedBox(width: width, height: height),
    );
  }

  if (urls.isEmpty) return Builder(builder: (c) => errorBuilder?.call(c, 'no picture', null) ?? SizedBox(width: width, height: height));
  return KeyedSubtree(key: key, child: Builder(builder: (c) => attempt(0, c, 'no picture', null)));
}

/// Saves the picture for offline use once it has been shown (in the background).
ImageFrameBuilder _saveWhenShown(String url, ImageFrameBuilder? inner) => (context, child, frame, sync) {
      if (frame != null) MediaCache.instance.remember(url);
      return inner?.call(context, child, frame, sync) ?? child;
    };

class _OfflineCopy extends StatelessWidget {
  const _OfflineCopy({required this.urls, required this.orElse, this.width, this.height, this.fit, this.alignment = Alignment.center,
      this.color, this.colorBlendMode, this.filterQuality = FilterQuality.medium, this.cacheWidth, this.cacheHeight});
  final List<String> urls;
  final WidgetBuilder orElse;
  final double? width, height;
  final BoxFit? fit;
  final Alignment alignment;
  final Color? color;
  final BlendMode? colorBlendMode;
  final FilterQuality filterQuality;
  final int? cacheWidth, cacheHeight;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: MediaCache.instance.keptFile(urls),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return SizedBox(width: width, height: height);
        final f = snap.data;
        if (f == null) return orElse(context);
        return Image.file(f, width: width, height: height, fit: fit, alignment: alignment, color: color, colorBlendMode: colorBlendMode,
            filterQuality: filterQuality, cacheWidth: cacheWidth, cacheHeight: cacheHeight, errorBuilder: (c, _, __) => orElse(c));
      },
    );
  }
}
