// Pictures from the web, exactly like Image.network (Flutter's own loader),
// with the offline copy (MediaCache) only when the internet can't give it:
//   1. the picture from the internet,
//   2. the next picture in [fallbacks] from the internet,
//   3. the copy kept on this device (for any of them),
//   4. your errorBuilder.
// Pictures that load are saved for offline use in the background.
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../data/perf.dart';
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
    // 13.1: never decode a picture bigger than it can be shown. Big map and
    // agent art decoded at full size could use enough memory on phones for
    // Android to close the app (seen on Discover).
    if (cacheWidth == null && cacheHeight == null) {
      final mq = MediaQuery.maybeOf(context);
      if (mq != null) {
        final dpr = mq.devicePixelRatio;
        final shown = width != null && width.isFinite ? width : (height != null && height.isFinite && fit != BoxFit.cover ? null : mq.size.width);
        if (shown != null) cacheWidth = (shown * dpr).round().clamp(48, nasaMode ? 3840 : 2560);
      }
    }
    // 16.0 potato mode: lighter pictures in memory and cheaper scaling.
    if (potatoMode) {
      if (cacheWidth != null) cacheWidth = (cacheWidth! * 0.6).round().clamp(48, 800);
      if (cacheHeight != null) cacheHeight = (cacheHeight! * 0.6).round().clamp(48, 800);
      filterQuality = FilterQuality.low;
    }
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
