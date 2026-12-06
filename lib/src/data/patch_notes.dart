// VALORANT's own patch notes (from playvalorant.com). The VALOWISH website
// keeps a copy (updated every 6 hours, data/patchnotes.json) that the app reads
// and stores on the device, so notes stay readable offline.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../platform/notifications.dart';

class PatchBlock {
  const PatchBlock(this.type, this.text);
  /// h1, h2, h3, p or li.
  final String type, text;
}

class PatchNote {
  const PatchNote({required this.slug, required this.url, required this.title, required this.version, required this.date,
      required this.banner, required this.summary, required this.blocks});
  final String slug, url, title, version, date, banner, summary;
  final List<PatchBlock> blocks;
  factory PatchNote.fromJson(Map j) => PatchNote(
        slug: '${j['slug'] ?? ''}', url: '${j['url'] ?? ''}', title: '${j['title'] ?? ''}', version: '${j['version'] ?? ''}',
        date: '${j['date'] ?? ''}', banner: '${j['banner'] ?? ''}', summary: '${j['summary'] ?? ''}',
        blocks: [for (final b in (j['blocks'] as List? ?? const []).whereType<Map>()) PatchBlock('${b['t']}', '${b['x']}')],
      );
}

class PatchNotes extends ChangeNotifier {
  PatchNotes._();
  static final PatchNotes instance = PatchNotes._();

  List<PatchNote> notes = [];
  bool loading = false;
  String error = '';
  DateTime? _fetched;

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/patchnotes_v1.json');

  void _parse(String body) {
    final j = jsonDecode(body) as Map;
    notes = [for (final n in (j['notes'] as List? ?? const []).whereType<Map>()) PatchNote.fromJson(n)];
  }

  /// Reads the stored copy first, then the latest one (at most every 30 minutes).
  Future<void> load({bool force = false}) async {
    if (loading) return;
    if (notes.isEmpty) {
      try {
        final f = await _file();
        if (await f.exists()) _parse(await f.readAsString());
      } catch (_) {}
      notifyListeners();
    }
    if (!force && _fetched != null && DateTime.now().difference(_fetched!) < const Duration(minutes: 30)) return;
    loading = true;
    notifyListeners();
    try {
      final r = await http.get(Uri.parse('${kWebsiteUrl}data/patchnotes.json?t=${DateTime.now().millisecondsSinceEpoch ~/ 600000}'))
          .timeout(const Duration(seconds: 25));
      if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
      final body = utf8.decode(r.bodyBytes);
      _parse(body);
      await (await _file()).writeAsString(body);
      _fetched = DateTime.now();
      error = '';
      await _maybeNotify();
    } catch (e) {
      error = notes.isEmpty ? 'Could not load patch notes: $e' : '';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// One notification per new patch (not for the first one VALOWISH ever sees).
  Future<void> _maybeNotify() async {
    if (notes.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    final seen = p.getString('valowish_patch_seen');
    final latest = notes.first;
    if (seen == latest.slug) return;
    await p.setString('valowish_patch_seen', latest.slug);
    if (seen == null) return;
    await AppNotifications.instance.show('patch', 'VALORANT Patch ${latest.version} is out', latest.summary.isNotEmpty ? latest.summary : latest.title);
  }
}
