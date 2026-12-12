// Offline media: every picture VALOWISH shows is kept on this device after it
// loads once, so artwork, icons, cards and maps still show offline. You can
// also download all artwork at once (and, optionally, the demo videos), see
// how much space it uses, refresh it, and clear it.
//
// valorant-api serves a grey "X" picture in place of some skins' icons, and
// sometimes instead of a real picture when it's busy. That file is recognised
// by its fingerprint, never kept, and the next picture in line is used instead.
import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// valorant-api's "X" placeholder (512×512 PNG).
const _xSize = 14515;
const _xHash = '6e236924d463ed12aba89c6b5c3dec87f35aeb57aac8b9068fe96377d113de8f';

bool isPlaceholderX(Uint8List b) => b.length == _xSize && sha256.convert(b).toString() == _xHash;

class MediaStats {
  const MediaStats(this.images, this.imageBytes, this.videos, this.videoBytes);
  final int images, imageBytes, videos, videoBytes;
  int get total => imageBytes + videoBytes;
}

String formatBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

class MediaCache extends ChangeNotifier {
  MediaCache._();
  static final MediaCache instance = MediaCache._();

  SharedPreferences? _prefs;
  Directory? _images, _videos;
  final Map<String, Future<Uint8List?>> _inflight = {};
  final _client = http.Client();

  /// Keep every picture for offline use (on by default).
  bool get keep => _prefs?.getBool('media.keep') ?? true;
  /// Pictures older than this are refreshed in the background when online.
  static const refreshAfter = Duration(days: 30);

  /// A bulk download in progress: (done, total, what).
  (int, int, String)? job;
  bool _cancel = false;
  MediaStats? stats;

  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
    final base = await getApplicationSupportDirectory();
    _images = Directory('${base.path}/media/images')..createSync(recursive: true);
    _videos = Directory('${base.path}/media/videos')..createSync(recursive: true);
  }

  Future<void> setKeep(bool v) async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setBool('media.keep', v);
    notifyListeners();
  }

  String _name(String url) {
    final ext = RegExp(r'\.(png|jpe?g|webp|gif|mp4|webm)(\?|$)', caseSensitive: false).firstMatch(url)?.group(1)?.toLowerCase() ?? 'bin';
    return '${sha1.convert(url.codeUnits)}.$ext';
  }

  Future<File> _imageFile(String url) async {
    if (_images == null) await init();
    return File('${_images!.path}/${_name(url)}');
  }

  Future<File> _videoFile(String url) async {
    if (_videos == null) await init();
    return File('${_videos!.path}/${_name(url)}');
  }

  /// The first of [urls] that gives a real picture: from this device when kept,
  /// otherwise downloaded (and kept). Null when none can be had.
  Future<Uint8List?> bytes(List<String> urls) async {
    for (final u in urls) {
      if (u.isEmpty || !u.startsWith('http')) continue;
      final b = await (_inflight[u] ??= _one(u).whenComplete(() => _inflight.remove(u)));
      if (b != null) return b;
    }
    return null;
  }

  Future<Uint8List?> _one(String url) async {
    final f = await _imageFile(url);
    if (await f.exists()) {
      final b = await f.readAsBytes();
      if (!isPlaceholderX(b) && b.isNotEmpty) {
        // Old copy: refresh it quietly; the kept one shows meanwhile.
        try {
          if (DateTime.now().difference(await f.lastModified()) > refreshAfter) unawaited(_download(url, f));
        } catch (_) {}
        return b;
      }
      try {
        await f.delete();
      } catch (_) {}
    }
    return _download(url, f);
  }

  Future<Uint8List?> _download(String url, File f) async {
    try {
      final r = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200 || r.bodyBytes.isEmpty || isPlaceholderX(r.bodyBytes)) return null;
      if (keep) {
        final tmp = File('${f.path}.part');
        await tmp.writeAsBytes(r.bodyBytes, flush: true);
        await tmp.rename(f.path);
      }
      return r.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  /// A kept video, if it was downloaded.
  Future<File?> videoFor(String url) async {
    if (url.isEmpty) return null;
    final f = await _videoFile(url);
    return await f.exists() ? f : null;
  }

  void cancel() => _cancel = true;

  /// Downloads many files, a few at a time. [force] downloads again even what's
  /// already kept (to refresh it).
  Future<(int ok, int failed)> downloadAll(List<String> urls, {required String what, bool videos = false, bool force = false}) async {
    if (job != null) return (0, 0);
    await init();
    final list = {for (final u in urls) if (u.startsWith('http')) u}.toList();
    _cancel = false;
    var done = 0, ok = 0, failed = 0;
    job = (0, list.length, what);
    notifyListeners();
    var next = 0;
    Future<void> worker() async {
      while (!_cancel && next < list.length) {
        final u = list[next++];
        try {
          final f = videos ? await _videoFile(u) : await _imageFile(u);
          if (!force && await f.exists()) {
            ok++;
          } else if (videos) {
            final req = await _client.send(http.Request('GET', Uri.parse(u))).timeout(const Duration(seconds: 30));
            if (req.statusCode == 200) {
              final tmp = File('${f.path}.part');
              await req.stream.pipe(tmp.openWrite());
              await tmp.rename(f.path);
              ok++;
            } else {
              failed++;
            }
          } else {
            (await _download(u, f)) == null ? failed++ : ok++;
          }
        } catch (_) {
          failed++;
        }
        done++;
        if (done % 10 == 0 || done == list.length) {
          job = (done, list.length, what);
          notifyListeners();
        }
      }
    }

    await Future.wait([for (var i = 0; i < (videos ? 2 : 6); i++) worker()]);
    job = null;
    await refreshStats();
    return (ok, failed);
  }

  Future<MediaStats> refreshStats() async {
    await init();
    (int, int) walk(Directory d) {
      var n = 0, size = 0;
      try {
        for (final e in d.listSync()) {
          if (e is File && !e.path.endsWith('.part')) {
            n++;
            size += e.lengthSync();
          }
        }
      } catch (_) {}
      return (n, size);
    }

    final i = walk(_images!), v = walk(_videos!);
    stats = MediaStats(i.$1, i.$2, v.$1, v.$2);
    notifyListeners();
    return stats!;
  }

  Future<void> clear({bool images = true, bool videos = true}) async {
    await init();
    for (final d in [if (images) _images!, if (videos) _videos!]) {
      try {
        for (final e in d.listSync()) {
          if (e is File) e.deleteSync();
        }
      } catch (_) {}
    }
    await refreshStats();
  }
}
