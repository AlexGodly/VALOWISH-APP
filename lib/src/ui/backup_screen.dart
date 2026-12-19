// Settings → Backup (4.0): snapshots of all your VALOWISH data (every
// profile's lists, rules, plans, loadouts, purchases) kept on this device,
// with restore, share as a file, and import from a shared backup.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'theme.dart';
import 'widgets.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  List<File> files = [];
  bool loading = true;

  static Future<Directory> dir() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}/backups');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  /// Keeps the 10 newest automatic backups.
  static Future<File> write(Map root, {String label = 'manual'}) async {
    final d = await dir();
    final now = DateTime.now();
    final f = File('${d.path}/valowish-${now.millisecondsSinceEpoch}-$label.json');
    await f.writeAsString(jsonEncode({'app': 'VALOWISH', 'kind': 'backup', 'label': label, 'at': now.toUtc().toIso8601String(), 'data': root}));
    final all = d.listSync().whereType<File>().where((x) => x.path.contains('-auto.json')).toList()..sort((a, b) => b.path.compareTo(a.path));
    for (final old in all.skip(10)) {
      try {
        old.deleteSync();
      } catch (_) {}
    }
    return f;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await dir();
    final l = d.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()..sort((a, b) => b.path.compareTo(a.path));
    if (mounted) {
      setState(() {
        files = l;
        loading = false;
      });
    }
  }

  Map? _read(File f) {
    try {
      return jsonDecode(f.readAsStringSync()) as Map;
    } catch (_) {
      return null;
    }
  }

  String _summary(Map data) {
    final db = (data['db'] as Map?) ?? const {};
    final profiles = (data['riotProfiles'] as Map?)?.length ?? 0;
    int n(String k) => (db[k] as List?)?.length ?? (db[k] as Map?)?.length ?? 0;
    return '${n('wishlist')} wishlisted · ${n('owned')} owned · ${n('loadouts')} loadouts · $profiles Riot profile${profiles == 1 ? '' : 's'}';
  }

  Future<void> _restore(Map j) async {
    final s = AppScope.of(context);
    final data = j['data'];
    if (data is! Map) {
      toast(context, 'This file is not a VALOWISH backup.');
      return;
    }
    final ok = await confirm(context,
        title: 'RESTORE THIS BACKUP?', ok: 'RESTORE', message: 'Everything in VALOWISH is replaced by this backup (all profiles). A backup of what you have now is made first, so you can go back.');
    if (!ok || !mounted) return;
    await write(s.data.root, label: 'before-restore');
    s.data.replace(Map<String, dynamic>.from(data));
    s.data.save();
    if (mounted) toast(context, 'Backup restored. It syncs to your VALOWISH account.');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Backup')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('YOUR DATA, SAVED ON THIS DEVICE', style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Muted('Wishlist, Priority, Locker edits, plans, rules, tier lists, loadouts, presets and purchases for every profile. VALOWISH also makes one automatically each day you open the app (the last 10 are kept).', size: 12),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                onPressed: () async {
                  await write(s.data.root);
                  if (context.mounted) toast(context, 'Backup saved');
                  _load();
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('BACK UP NOW'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final t = await askText(context, title: 'IMPORT A BACKUP', hint: 'Paste the backup text');
                  if (t == null || t.trim().isEmpty) return;
                  try {
                    await _restore(jsonDecode(t) as Map);
                  } catch (_) {
                    if (context.mounted) toast(context, 'That is not a VALOWISH backup.');
                  }
                },
                icon: const Icon(Icons.download_outlined),
                label: const Text('IMPORT'),
              ),
            ]),
          ]),
        ),
        const SizedBox(height: 14),
        Text('Backups ${files.length}', style: VText.d(20, weight: FontWeight.w900)),
        const SizedBox(height: 6),
        if (loading)
          const Center(child: CircularProgressIndicator())
        else if (files.isEmpty)
          const Muted('No backups yet.', size: 12)
        else
          Panel(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (final f in files)
                Builder(builder: (context) {
                  final j = _read(f);
                  final at = DateTime.tryParse('${j?['at'] ?? ''}')?.toLocal();
                  final label = '${j?['label'] ?? ''}';
                  return ListTile(
                    leading: Icon(label == 'auto' ? Icons.schedule : label == 'before-restore' ? Icons.history : Icons.save_outlined, color: VColors.red),
                    title: Text(at == null ? 'Backup' : '${at.year}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')} ${TimeOfDay.fromDateTime(at).format(context)}',
                        style: VText.b(14, weight: FontWeight.w700)),
                    subtitle: Text('${switch (label) { 'auto' => 'Automatic', 'before-restore' => 'Before a restore', _ => 'Manual' }} · ${j?['data'] is Map ? _summary(j!['data'] as Map) : 'unreadable'}',
                        style: VText.b(11, color: VColors.muted)),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v == 'restore' && j != null) await _restore(j);
                        if (v == 'share') await Share.shareXFiles([XFile(f.path, mimeType: 'application/json')], text: 'VALOWISH backup');
                        if (v == 'copy') {
                          await Clipboard.setData(ClipboardData(text: f.readAsStringSync()));
                          if (context.mounted) toast(context, 'Backup copied. Paste it in IMPORT on another device.');
                        }
                        if (v == 'delete') {
                          f.deleteSync();
                          _load();
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'restore', child: Text('Restore')),
                        PopupMenuItem(value: 'share', child: Text('Share file')),
                        PopupMenuItem(value: 'copy', child: Text('Copy as text')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                  );
                }),
            ]),
          ),
      ]),
    );
  }
}

/// Once a day on launch: a quiet automatic backup.
Future<void> autoBackup(Map root) async {
  try {
    final d = await _BackupScreenState.dir();
    final today = DateTime.now();
    final has = d.listSync().whereType<File>().any((f) {
      final ms = int.tryParse(f.uri.pathSegments.last.split('-').elementAtOrNull(1) ?? '');
      if (ms == null || !f.path.endsWith('-auto.json')) return false;
      final t = DateTime.fromMillisecondsSinceEpoch(ms);
      return t.year == today.year && t.month == today.month && t.day == today.day;
    });
    if (!has) await _BackupScreenState.write(root, label: 'auto');
  } catch (_) {}
}
