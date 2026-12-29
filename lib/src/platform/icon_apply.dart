// VALOWISH 41.0: puts the picked icon outside the app: the window, the taskbar,
// shortcuts, the phone's home screen and the browser tab.
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;

import '../data/store_prefs.dart';
import '../ui/app_icon.dart';
import '../ui/look.dart';
import 'discord_rpc.dart' show DiscordRpc;
import 'icon_apply_io.dart' if (dart.library.js_interop) 'icon_apply_web.dart' as os;

class IconApply {
  IconApply._();
  static final Map<String, String> _done = {};
  static Timer? _wait;
  static bool _busy = false, _again = false;

  /// The places this device has.
  static List<String> get places => ['top', 'dock', 'start', ...os.places];

  static void start() {
    StorePrefs.instance.addListener(_soon);
    Look.changed.addListener(_soon);
    _soon();
  }

  static void _soon() {
    if (!kIsWeb) unawaited(DiscordRpc.instance.iconChanged(AppIcons.nameFor('discord')).catchError((_) {}));
    if (os.places.every((k) => _done[k] == AppIcons.nameFor(k))) return;
    _wait?.cancel();
    // A moment later, so trying a few icons in a row only sets the last one.
    _wait = Timer(const Duration(milliseconds: 900), _run);
  }

  static Future<void> _run() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      for (final k in os.places) {
        final want = AppIcons.nameFor(k);
        if (_done[k] == want) continue;
        // Nothing was ever changed there and nothing is picked: leave it alone.
        final first = !_done.containsKey(k);
        _done[k] = want;
        try {
          await os.put(k, want, first: first);
        } catch (_) {}
      }
    } finally {
      _busy = false;
    }
    if (_again) {
      _again = false;
      _soon();
    }
  }
}
