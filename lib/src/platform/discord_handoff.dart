// 11.0.1: one Discord status, even with VALOWISH open on your PC and your phone.
// While the PC shows your status it says so every 20 seconds on a private
// realtime channel (your live code, no database writes); phones step back while
// they hear it and take over again when it stops.

import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';

class DiscordHandoff {
  DiscordHandoff._();
  static final DiscordHandoff instance = DiscordHandoff._();

  static const kCodeKey = 'discord.handoff.code';
  SupabaseClient? _client;
  RealtimeChannel? _ch;
  String _code = '';
  Timer? _beat;
  DateTime? _pcSeen;
  void Function()? onChange;

  /// The PC showed your status in the last 50 seconds.
  bool get pcActive => _pcSeen != null && DateTime.now().difference(_pcSeen!).inSeconds < 50;

  /// The app saves your live code so Android's background service can use it too.
  static Future<void> saveCode(String code) async {
    final p = await SharedPreferences.getInstance();
    if (code.isEmpty) {
      await p.remove(kCodeKey);
    } else {
      await p.setString(kCodeKey, code);
    }
  }

  Future<bool> _join() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final code = p.getString(kCodeKey) ?? '';
    if (code.isEmpty) return false;
    if (code == _code && _ch != null) return true;
    await stop();
    try {
      _client ??= SupabaseClient(kSupabaseUrl, kSupabaseKey);
      _code = code;
      _ch = _client!.channel('vwrpc-$code', opts: const RealtimeChannelConfig(self: false))
        ..onBroadcast(event: 'pc', callback: (m) {
          final was = pcActive;
          _pcSeen = m['on'] == false ? null : DateTime.now();
          if (was != pcActive) onChange?.call();
        })
        ..subscribe();
      return true;
    } catch (_) {
      _ch = null;
      _code = '';
      return false;
    }
  }

  /// Phones: listen for the PC.
  Future<void> listen() async {
    await _join();
    // Notice when the PC stops (its signal goes stale).
    _beat ??= Timer.periodic(const Duration(seconds: 15), (_) {
      if (_pcSeen != null && !pcActive) {
        _pcSeen = null;
        onChange?.call();
      }
    });
  }

  /// PC: tell your phones whether this PC is showing your status.
  Future<void> pc(bool Function() showing) async {
    if (!await _join()) return;
    var last = false;
    _beat?.cancel();
    _beat = Timer.periodic(const Duration(seconds: 20), (_) {
      final on = showing();
      if (!on && !last) return;
      last = on;
      try {
        _ch?.sendBroadcastMessage(event: 'pc', payload: {'on': on});
      } catch (_) {}
    });
  }

  Future<void> stop() async {
    final c = _ch;
    _ch = null;
    _code = '';
    if (c != null) {
      try {
        await _client?.removeChannel(c);
      } catch (_) {}
    }
  }
}
