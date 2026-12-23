// Settings → Backup (4.0): snapshots of all your VALOWISH data (every
// profile's lists, rules, plans, loadouts, purchases) kept on this device,
// with restore, share as a file, and import from a shared backup.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
            const Muted('Wishlist, Priority, Locker edits, plans, rules, tier lists, loadouts, presets and purchases for every profile.', size: 12),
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
        AutoBackupPanel(root: s.data.root, onDone: _load),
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

/// 11.2: automatic backups: how often, one file or a new one each time, and where.
class AutoBackupPrefs {
  static const kFreq = 'autobackup.freq', kMode = 'autobackup.mode', kKeep = 'autobackup.keep', kFolder = 'autobackup.folder';
  static const kLast = 'autobackup.last', kLastPath = 'autobackup.lastPath', kLastError = 'autobackup.lastError';
  static const freqs = [('off', 'Off'), ('launch', 'Each time you open VALOWISH'), ('daily', 'Every day'), ('weekly', 'Every week'), ('monthly', 'Every month')];
  static String freq(SharedPreferences p) => p.getString(kFreq) ?? 'daily';
  static String mode(SharedPreferences p) => p.getString(kMode) ?? 'new';
  static int keep(SharedPreferences p) => p.getInt(kKeep) ?? 10;
  static String folder(SharedPreferences p) => p.getString(kFolder) ?? '';
}

/// Makes an automatic backup when one is due (on launch, and hourly while
/// VALOWISH stays open). [launch] is true for the check when the app opens.
Future<void> autoBackup(Map root, {bool launch = true}) async {
  SharedPreferences? p;
  try {
    p = await SharedPreferences.getInstance();
    final freq = AutoBackupPrefs.freq(p);
    if (freq == 'off') return;
    final last = DateTime.fromMillisecondsSinceEpoch(p.getInt(AutoBackupPrefs.kLast) ?? 0);
    final now = DateTime.now();
    final due = switch (freq) {
      'launch' => launch,
      'weekly' => now.difference(last).inDays >= 7,
      'monthly' => now.difference(last).inDays >= 30,
      _ => last.year != now.year || last.month != now.month || last.day != now.day,
    };
    if (!due) return;
    final custom = AutoBackupPrefs.folder(p);
    final d = custom.isEmpty ? await _BackupScreenState.dir() : Directory(custom);
    if (!d.existsSync()) d.createSync(recursive: true);
    final body = jsonEncode({'app': 'VALOWISH', 'kind': 'backup', 'label': 'auto', 'at': now.toUtc().toIso8601String(), 'data': root});
    final File f;
    if (AutoBackupPrefs.mode(p) == 'overwrite') {
      f = File('${d.path}/valowish-backup-auto.json');
    } else {
      String two(int n) => n.toString().padLeft(2, '0');
      // Dated names; the app's own folder keeps its usual names so the list reads them.
      f = custom.isEmpty
          ? File('${d.path}/valowish-${now.millisecondsSinceEpoch}-auto.json')
          : File('${d.path}/valowish-backup ${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}.${two(now.minute)}-auto.json');
    }
    await f.writeAsString(body, flush: true);
    if (AutoBackupPrefs.mode(p) != 'overwrite') {
      final all = d.listSync().whereType<File>().where((x) => x.path.endsWith('-auto.json') && x.uri.pathSegments.last.startsWith('valowish-') && !x.path.endsWith('valowish-backup-auto.json')).toList()
        ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      for (final old in all.skip(AutoBackupPrefs.keep(p))) {
        try {
          old.deleteSync();
        } catch (_) {}
      }
    }
    await p.setInt(AutoBackupPrefs.kLast, now.millisecondsSinceEpoch);
    await p.setString(AutoBackupPrefs.kLastPath, f.path);
    await p.remove(AutoBackupPrefs.kLastError);
  } catch (e) {
    try {
      await p?.setString(AutoBackupPrefs.kLastError, '$e');
    } catch (_) {}
  }
}

/// The Automatic backups panel at the top of Backups.
class AutoBackupPanel extends StatefulWidget {
  const AutoBackupPanel({super.key, required this.root, this.onDone});
  final Map root;
  final VoidCallback? onDone;
  @override
  State<AutoBackupPanel> createState() => _AutoBackupPanelState();
}

class _AutoBackupPanelState extends State<AutoBackupPanel> {
  SharedPreferences? p;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((x) {
      if (mounted) setState(() => p = x);
    });
  }

  Future<void> _set(String k, Object v) async {
    final x = p!;
    if (v is String) await x.setString(k, v);
    if (v is int) await x.setInt(k, v);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final x = p;
    if (x == null) return const SizedBox(height: 60);
    final freq = AutoBackupPrefs.freq(x), mode = AutoBackupPrefs.mode(x), keep = AutoBackupPrefs.keep(x), folder = AutoBackupPrefs.folder(x);
    final last = x.getInt(AutoBackupPrefs.kLast);
    final err = x.getString(AutoBackupPrefs.kLastError) ?? '';
    final on = freq != 'off';
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(on ? Icons.event_repeat : Icons.event_busy, color: on ? VColors.green : VColors.muted),
          const SizedBox(width: 10),
          Expanded(child: Text('AUTOMATIC BACKUPS', style: VText.d(20, weight: FontWeight.w900))),
        ]),
        const SizedBox(height: 10),
        Text('HOW OFTEN', style: VText.m(9)),
        const SizedBox(height: 4),
        DropdownButtonFormField<String>(
          initialValue: freq,
          isDense: true,
          items: [for (final f in AutoBackupPrefs.freqs) DropdownMenuItem(value: f.$1, child: Text(f.$2))],
          onChanged: (v) => _set(AutoBackupPrefs.kFreq, v ?? 'daily'),
        ),
        if (on) ...[
          const SizedBox(height: 12),
          Text('EACH BACKUP', style: VText.m(9)),
          const SizedBox(height: 4),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'new', icon: Icon(Icons.library_add_outlined, size: 16), label: Text('New file, dated')),
              ButtonSegment(value: 'overwrite', icon: Icon(Icons.save_as_outlined, size: 16), label: Text('Overwrite one file')),
            ],
            selected: {mode},
            onSelectionChanged: (v) => _set(AutoBackupPrefs.kMode, v.first),
          ),
          if (mode == 'new') ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Text('Keep the newest $keep', style: VText.b(13, weight: FontWeight.w700))),
              IconButton(onPressed: keep <= 1 ? null : () => _set(AutoBackupPrefs.kKeep, keep - 1), icon: const Icon(Icons.remove)),
              IconButton(onPressed: keep >= 100 ? null : () => _set(AutoBackupPrefs.kKeep, keep + 1), icon: const Icon(Icons.add)),
            ]),
          ],
          const SizedBox(height: 8),
          Text('WHERE', style: VText.m(9)),
          const SizedBox(height: 4),
          Text(folder.isEmpty ? 'VALOWISH\'s own folder on this device (listed below)' : folder, style: VText.b(13, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: () async {
                final d = await FilePicker.platform.getDirectoryPath(dialogTitle: 'Where to keep automatic backups');
                if (d != null) await _set(AutoBackupPrefs.kFolder, d);
              },
              icon: const Icon(Icons.folder_open, size: 18),
              label: const Text('CHOOSE A FOLDER'),
            ),
            if (folder.isNotEmpty) TextButton(onPressed: () => _set(AutoBackupPrefs.kFolder, ''), child: const Text('USE VALOWISH\'S FOLDER')),
            FilledButton.icon(
              onPressed: () async {
                await x.remove(AutoBackupPrefs.kLast);
                await autoBackup(widget.root);
                await x.reload();
                if (!context.mounted) return;
                final e = x.getString(AutoBackupPrefs.kLastError) ?? '';
                toast(context, e.isEmpty ? 'Backed up' : 'Couldn\'t back up there: $e');
                setState(() {});
                widget.onDone?.call();
              },
              icon: const Icon(Icons.play_arrow, size: 18),
              label: const Text('RUN NOW'),
            ),
          ]),
          const SizedBox(height: 10),
          Muted(
            last == null
                ? 'No automatic backup yet.'
                : 'Last: ${_when(DateTime.fromMillisecondsSinceEpoch(last))} · ${x.getString(AutoBackupPrefs.kLastPath) ?? ''}',
            size: 11,
          ),
          if (err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Last try failed: $err', style: VText.b(11, color: VColors.amber))),
          if (Platform.isAndroid && folder.isNotEmpty)
            const Padding(padding: EdgeInsets.only(top: 4), child: Muted('Android may not let apps write to some folders: if a backup fails, pick another folder or use VALOWISH\'s own.', size: 11)),
        ],
      ]),
    );
  }

  static String _when(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
  }
}
