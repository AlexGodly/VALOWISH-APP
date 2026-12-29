// VALOWISH 42.0: everything stays live. When a device saves your data it says so
// on your own channel: your other devices then take the change, and whoever has
// your profile open sees it. Only the word "saved" is sent, never any data, and
// there are limits on how often anyone answers it.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud.dart';

/// Answers at most once per [gap], and [perHour] times an hour. What comes in
/// between is answered once, at the end.
class Often {
  Often(this.run, {required this.gap, required this.perHour});
  final void Function() run;
  final Duration gap;
  final int perHour;
  final List<DateTime> _at = [];
  Timer? _t;

  void call() {
    if (_t?.isActive ?? false) return;
    final now = DateTime.now();
    _at.removeWhere((x) => now.difference(x).inMinutes >= 60);
    var wait = _at.isEmpty ? Duration.zero : gap - now.difference(_at.last);
    if (_at.length >= perHour) wait = const Duration(minutes: 60) - now.difference(_at.first);
    if (wait <= Duration.zero) {
      _at.add(now);
      run();
      return;
    }
    _t = Timer(wait, () {
      _at.add(DateTime.now());
      run();
    });
  }

  void stop() => _t?.cancel();
}

String _name(String username) => 'vwp-${username.toLowerCase()}';

/// Your own devices.
class LiveLink {
  LiveLink(this.cloud);
  final CloudSync cloud;
  RealtimeChannel? _ch;
  String _for = '';
  bool _front = true, _missed = false;
  DateTime _left = DateTime.now();

  late final Often _tell = Often(_send, gap: const Duration(seconds: 4), perHour: 300);
  late final Often _take = Often(() => unawaited(cloud.pull()), gap: const Duration(seconds: 12), perHour: 40);

  void attach() {
    cloud.onSaved = _tell.call;
    cloud.addListener(_join);
    AppLifecycleListener(onStateChange: (s) {
      final front = s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;
      if (front == _front) return;
      _front = front;
      if (!front) {
        _left = DateTime.now();
      } else if (_missed || DateTime.now().difference(_left).inSeconds > 60) {
        // Back after a while: see what the other devices did.
        _missed = false;
        _take();
      }
    });
    _join();
  }

  void _join() {
    final u = cloud.user == null ? '' : cloud.username;
    if (u == _for) return;
    _for = u;
    final old = _ch;
    _ch = null;
    try {
      if (old != null) unawaited(Supabase.instance.client.removeChannel(old).then((_) {}, onError: (_) {}));
      if (u.isEmpty) return;
      _ch = Supabase.instance.client.channel(_name(u))
        ..onBroadcast(event: 'saved', callback: (_) => _front ? _take() : _missed = true)
        ..subscribe();
    } catch (_) {}
  }

  void _send() {
    try {
      final c = _ch;
      if (c != null) unawaited(c.sendBroadcastMessage(event: 'saved', payload: const {}).then((_) {}, onError: (_) {}));
    } catch (_) {}
  }
}

/// Someone else's profile while it is open: [changed] when they saved.
class ProfileWatch {
  ProfileWatch(this.username, void Function() changed) : _often = Often(changed, gap: const Duration(seconds: 10), perHour: 60) {
    try {
      _ch = Supabase.instance.client.channel(_name(username))
        ..onBroadcast(event: 'saved', callback: (_) => _often())
        ..subscribe();
    } catch (_) {}
  }
  final String username;
  final Often _often;
  RealtimeChannel? _ch;

  void stop() {
    _often.stop();
    final c = _ch;
    _ch = null;
    if (c == null) return;
    try {
      unawaited(Supabase.instance.client.removeChannel(c).then((_) {}, onError: (_) {}));
    } catch (_) {}
  }
}
