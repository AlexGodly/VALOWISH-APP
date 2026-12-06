// In-game settings backup: copy VALORANT's settings (crosshair, keybinds,
// sensitivity, video…) from the Riot account and put them back later, or on
// another account. Backups are kept on this device.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../riot/riot_client.dart';
import 'theme.dart';
import 'widgets.dart';

class _Backup {
  _Backup(this.at, this.riotId, this.name, this.blob);
  final DateTime at;
  final String riotId, name, blob;
  Map<String, dynamic> toJson() => {'at': at.toIso8601String(), 'riotId': riotId, 'name': name, 'blob': blob};
  static _Backup? fromJson(Map j) {
    final at = DateTime.tryParse('${j['at']}');
    if (at == null || '${j['blob'] ?? ''}'.isEmpty) return null;
    return _Backup(at, '${j['riotId'] ?? ''}', '${j['name'] ?? ''}', '${j['blob']}');
  }
}

class InGameSettingsScreen extends StatefulWidget {
  const InGameSettingsScreen({super.key});
  @override
  State<InGameSettingsScreen> createState() => _InGameSettingsScreenState();
}

class _InGameSettingsScreenState extends State<InGameSettingsScreen> {
  List<_Backup> backups = [];
  bool busy = false;

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/ingame_settings_backups_v1.json');

  Future<void> _load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final list = jsonDecode(await f.readAsString()) as List;
      setState(() => backups = [for (final j in list.whereType<Map>()) _Backup.fromJson(j)].whereType<_Backup>().toList()..sort((a, b) => b.at.compareTo(a.at)));
    } catch (_) {}
  }

  Future<void> _save() async => (await _file()).writeAsString(jsonEncode([for (final b in backups) b.toJson()]));

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) toast(context, e is RiotException ? e.message : 'Something went wrong: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _when(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final l = d.toLocal();
    return '${months[l.month - 1]} ${l.day}, ${l.year} · ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final a = s.riot.active;
    final ready = a != null && !a.needsSignIn;
    return Scaffold(
      appBar: AppBar(title: const Text('IN-GAME SETTINGS')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
        Text('BACK UP YOUR VALORANT SETTINGS', style: VText.d(24, weight: FontWeight.w900)),
        const SizedBox(height: 6),
        const Muted('Crosshair, keybinds, sensitivity, video and audio, exactly as Riot keeps them for your account. '
            'Back them up before trying something new, or copy them to another Riot account.', size: 12),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: !ready || busy
              ? null
              : () => _run(() async {
                    final name = await askText(context, title: 'NAME THIS BACKUP', initial: 'Backup ${backups.length + 1}');
                    if (name == null) return;
                    final blob = await s.riot.client.settingsBlob(a);
                    backups = [_Backup(DateTime.now(), a.riotId, name.trim().isEmpty ? 'Backup' : name.trim(), blob), ...backups];
                    await _save();
                    if (mounted) toast(context, 'Settings of ${a.riotId} backed up');
                  }),
          icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.backup_outlined),
          label: Text(ready ? 'BACK UP ${a.riotId.toUpperCase()}' : 'SIGN IN WITH RIOT FIRST'),
        ),
        const SizedBox(height: 18),
        Eyebrow('backups on this device · ${backups.length}'),
        const SizedBox(height: 6),
        if (backups.isEmpty) const Muted('No backups yet.'),
        for (final b in backups)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Panel(
              child: Row(children: [
                const Icon(Icons.tune, color: VColors.gold),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(b.name, style: VText.b(15, weight: FontWeight.w800)),
                  Text('${b.riotId} · ${_when(b.at)}', style: VText.m(10)),
                ])),
                TextButton(
                  onPressed: !ready || busy
                      ? null
                      : () async {
                          final ok = await confirm(context, title: 'RESTORE "${b.name}"?', ok: 'RESTORE',
                              message: 'Replaces the in-game settings of ${a.riotId} with this backup${b.riotId != a.riotId ? ' (taken from ${b.riotId})' : ''}. '
                                  'Close VALORANT first: the game overwrites them if it\'s open.');
                          if (ok) {
                            await _run(() async {
                              await s.riot.client.restoreSettings(a, b.blob);
                              if (mounted) toast(context, 'Settings restored on ${a.riotId}');
                            });
                          }
                        },
                  child: const Text('RESTORE'),
                ),
                IconButton(
                  tooltip: 'Delete backup',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () async {
                    if (!await confirm(context, title: 'DELETE "${b.name}"?', ok: 'DELETE', message: 'Only this backup is removed.')) return;
                    setState(() => backups = [...backups]..remove(b));
                    await _save();
                  },
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}
