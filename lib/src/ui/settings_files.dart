// VALOWISH 43.0: saving a section of the settings or your tab presets as a
// file, and one Import for all of them: it sees what the file is for.
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../data/json_util.dart';
import '../data/settings_file.dart';
import '../platform/chat_watch.dart';
import 'theme.dart';
import 'widgets.dart';

/// Saves a text file where you choose (a download on the website).
Future<void> saveTextFile(BuildContext context, String name, String text) async {
  final bytes = utf8.encode(text);
  try {
    if (kIsWeb) {
      await XFile.fromData(bytes, name: name, mimeType: 'application/json').saveTo(name);
    } else {
      final to = await FilePicker.platform.saveFile(dialogTitle: 'Save $name', fileName: name, bytes: bytes);
      if (to == null) return;
      // Phones write it themselves; a computer only answers where.
      if (!Platform.isAndroid && !Platform.isIOS) await File(to).writeAsBytes(bytes);
    }
    if (context.mounted) toast(context, '$name saved');
  } catch (_) {
    if (context.mounted) toast(context, 'The file couldn\'t be saved. Try another folder.');
  }
}

String _slug(String t) => t.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

Future<void> exportSection(BuildContext context, String id, String title) async {
  final text = await sectionFile(id, title);
  if (context.mounted) await saveTextFile(context, 'valowish-${_slug(title)}.json', text);
}

Future<void> exportPresets(BuildContext context, List<Map> presets) => saveTextFile(context, presets.length == 1 ? 'valowish-tabs-${_slug('${presets.first['name']}')}.json' : 'valowish-tab-presets.json', presetsFile(presets));

/// Picks a file and puts it where it belongs.
Future<void> importAnyFile(BuildContext context) async {
  final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
  final x = r?.files.firstOrNull;
  if (x == null || !context.mounted) return;
  var text = '';
  try {
    if ((x.size) < 30000000) text = utf8.decode(x.bytes ?? (x.path == null ? const <int>[] : await File(x.path!).readAsBytes()));
  } catch (_) {}
  if (!context.mounted) return;
  final f = readFile(text);
  if (!f.ok) return toast(context, 'That isn\'t a VALOWISH file.');
  final s = AppScope.of(context);
  switch (f.kind) {
    case 'settings':
      if (!await confirm(context, title: 'IMPORT ${f.title}?', message: 'This file has ${f.count} settings of ${softCase(f.title)}. They replace the ones on this device, and nothing else changes.', ok: 'IMPORT') || !context.mounted) return;
      final n = await applySection(f);
      ChatWatch.instance.settingsChanged();
      if (context.mounted) toast(context, '${softCase(f.title)}: $n settings are on');
    case 'tab-presets':
      final have = [for (final x in asList(s.data.root['tabPresets'])) if (x is Map) asMap(x)];
      final add = presetsFrom(f, have, room: 40 - have.length);
      if (add.isEmpty) return toast(context, 'You have 40 presets. Delete one first.');
      if (!await confirm(context, title: 'ADD ${add.length} TAB PRESET${add.length == 1 ? '' : 'S'}?', message: '${[for (final x in add) x['name']].join(', ')}. ${add.length == 1 ? 'It goes' : 'They go'} next to your own presets, and your tabs stay as they are.', ok: 'ADD') || !context.mounted) return;
      s.data.root['tabPresets'] = [...add, ...have];
      s.data.save();
      toast(context, add.length == 1 ? '${add.first['name']} is in your presets' : '${add.length} presets added');
    case 'backup':
      if (!await confirm(context, title: 'RESTORE THIS BACKUP?', ok: 'RESTORE', danger: true, message: 'This file is a whole backup. Everything in VALOWISH, all profiles, is replaced by it. Make a backup in Settings first if you want to go back.') || !context.mounted) return;
      s.data.replace(Map<String, dynamic>.from(f.body['data'] as Map));
      s.data.save();
      toast(context, 'Backup restored');
  }
}

/// "Export" at the end of a section.
class SectionExport extends StatelessWidget {
  const SectionExport({super.key, required this.id, required this.title});
  final String id, title;
  @override
  Widget build(BuildContext context) => !kSectionKeys.containsKey(id)
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Expanded(child: Text('Use these settings on another device, or give them to a friend.', style: VText.b(12.5, color: VColors.muted))),
            const SizedBox(width: 10),
            TextButton.icon(onPressed: () => exportSection(context, id, title), icon: const Icon(Icons.file_upload_outlined, size: 18), label: const Text('EXPORT')),
          ]),
        );
}
