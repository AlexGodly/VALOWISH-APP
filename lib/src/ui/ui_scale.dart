import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../data/store_prefs.dart';

/// GUI scale options (Settings → Interface), like Minecraft's: Auto picks a
/// smaller size on computers so screens look like the phone app, not stretched.
const kUiScales = [('auto', 'AUTO'), ('0.8', 'SMALL'), ('0.9', 'COMPACT'), ('1.0', 'NORMAL'), ('1.1', 'LARGE'), ('1.25', 'LARGER')];

bool get isDesktopApp => !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

double uiScaleValue() {
  final v = StorePrefs.instance.get<String>('ui.scale');
  if (v == 'auto') return isDesktopApp ? 0.85 : 1.0;
  return double.tryParse(v) ?? 1.0;
}

/// Draws the whole app at the chosen scale: layouts get a bigger (or smaller)
/// virtual screen and everything is scaled to fit, taps included.
class UiScale extends StatelessWidget {
  const UiScale({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: StorePrefs.instance,
        builder: (context, _) {
          final s = uiScaleValue();
          if ((s - 1).abs() < 0.01) return child;
          final mq = MediaQuery.of(context);
          final size = mq.size / s;
          return SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.fill,
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: MediaQuery(
                  data: mq.copyWith(
                    size: size,
                    devicePixelRatio: mq.devicePixelRatio * s,
                    padding: mq.padding / s,
                    viewPadding: mq.viewPadding / s,
                    viewInsets: mq.viewInsets / s,
                  ),
                  child: child,
                ),
              ),
            ),
          );
        },
      );
}
