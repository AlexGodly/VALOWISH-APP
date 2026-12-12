// Offline & storage: keep artwork for offline use, download all of it at once
// (and the demo videos, optionally), refresh it, see the space it takes and
// clear it.
import 'package:flutter/material.dart';

import '../data/discover_data.dart';
import '../platform/media_cache.dart';
import 'theme.dart';
import 'widgets.dart';

void openOfflineScreen(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OfflineScreen(), settings: const RouteSettings(name: 'Offline')));

class OfflineScreen extends StatefulWidget {
  const OfflineScreen({super.key});
  @override
  State<OfflineScreen> createState() => _OfflineScreenState();
}

class _OfflineScreenState extends State<OfflineScreen> {
  bool preparing = false;

  @override
  void initState() {
    super.initState();
    MediaCache.instance.refreshStats();
  }

  /// Every picture VALOWISH can show: cosmetics (with variants and levels),
  /// agents and their abilities, maps.
  Future<List<String>> _imageUrls(AppScope s) async {
    const kinds = ['skins', 'bundles', 'buddies', 'sprays', 'playercards', 'flex'];
    await Future.wait([for (final k in kinds) s.catalog.ensure(k)]);
    final dd = DiscoverData.instance;
    await Future.wait([dd.ensureAgents(), dd.ensureMaps(), dd.ensureWeapons()]);
    return [
      for (final k in kinds)
        for (final it in s.catalog.kind(k)) ...[
          it.icon,
          if (it.hero.isNotEmpty) it.hero,
          if (it.small.isNotEmpty) it.small,
          for (final c in it.chromas) ...[c.render, c.swatch],
          for (final l in it.levelInfo) l.icon,
        ],
      for (final a in dd.agents) ...[a.icon, a.portrait, a.background, a.roleIcon, for (final ab in a.abilities) ab.icon],
      for (final m in dd.maps) ...[m.splash, m.minimap, m.listImage],
      for (final w in dd.weapons) w.icon,
    ].where((u) => u.startsWith('http')).toList();
  }

  List<String> _videoUrls(AppScope s) => [
        for (final it in s.catalog.kind('skins')) ...[
          for (final c in it.chromas) c.video,
          for (final l in it.levelInfo) l.video,
        ],
      ].where((u) => u.startsWith('http')).toList();

  Future<void> _run(AppScope s, {required bool videos, bool force = false}) async {
    setState(() => preparing = true);
    final urls = videos ? _videoUrls(s) : await _imageUrls(s);
    if (!mounted) return;
    setState(() => preparing = false);
    final r = await MediaCache.instance.downloadAll(urls, what: videos ? 'Demo videos' : 'Artwork', videos: videos, force: force);
    if (mounted) toast(context, '${videos ? 'Videos' : 'Artwork'}: ${r.$1} ready${r.$2 > 0 ? ', ${r.$2} couldn\'t be downloaded (try again online)' : ''}');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('OFFLINE & STORAGE')),
      body: ListenableBuilder(
        listenable: MediaCache.instance,
        builder: (context, _) {
          final m = MediaCache.instance;
          final st = m.stats;
          final job = m.job;
          final videos = _videoUrls(s).length;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
                const Eyebrow('storage used'),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(child: StatTile(st == null ? '…' : formatBytes(st.imageBytes), st == null ? 'ARTWORK' : 'ARTWORK · ${st.images} FILES')),
                  const SizedBox(width: 8),
                  Expanded(child: StatTile(st == null ? '…' : formatBytes(st.videoBytes), st == null ? 'VIDEOS' : 'VIDEOS · ${st.videos} FILES')),
                  const SizedBox(width: 8),
                  Expanded(child: StatTile(st == null ? '…' : formatBytes(st.total), 'TOTAL')),
                ]),
                const SizedBox(height: 14),
                if (job != null || preparing)
                  Panel(
                    accent: VColors.red,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(preparing ? 'PREPARING THE LIST…' : 'DOWNLOADING ${job!.$3.toUpperCase()}', style: VText.d(16, weight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: preparing || job!.$2 == 0 ? null : job.$1 / job.$2, minHeight: 6, color: VColors.red, backgroundColor: VColors.line),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(child: Text(preparing ? '' : '${job!.$1} of ${job.$2}', style: VText.m(10))),
                        if (!preparing) TextButton(onPressed: m.cancel, child: const Text('STOP')),
                      ]),
                    ]),
                  ),
                if (job != null || preparing) const SizedBox(height: 14),
                const Eyebrow('artwork'),
                const SizedBox(height: 6),
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: m.keep,
                      onChanged: m.setKeep,
                      title: const Text('Keep artwork for offline use', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('Pictures load from the internet first, like before. Each one is also saved on this device, and the saved copy is used only when there\'s no connection. Saved copies update whenever a picture loads online.',
                          style: TextStyle(fontSize: 11, color: VColors.muted)),
                    ),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.icon(
                        onPressed: job != null || preparing ? null : () => _run(s, videos: false),
                        icon: const Icon(Icons.download, size: 18),
                        label: const Text('DOWNLOAD ALL ARTWORK'),
                      ),
                      OutlinedButton.icon(
                        onPressed: job != null || preparing ? null : () => _run(s, videos: false, force: true),
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('REFRESH ALL'),
                      ),
                      OutlinedButton.icon(
                        onPressed: job != null
                            ? null
                            : () async {
                                if (await confirm(context, title: 'CLEAR ARTWORK?', message: 'Removes the pictures kept on this device. They download again as you use VALOWISH online.', ok: 'CLEAR')) {
                                  await m.clear(videos: false);
                                }
                              },
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('CLEAR'),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    const Muted('Every skin with its variants and levels, bundles, buddies, sprays, cards, flex, agents with abilities, maps and weapons. Use Wi-Fi: it\'s a few thousand pictures.', size: 11),
                  ]),
                ),
                const SizedBox(height: 14),
                const Eyebrow('demo videos (optional)'),
                const SizedBox(height: 6),
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('$videos SKIN VIDEOS', style: VText.d(18, weight: FontWeight.w900)),
                    const Muted('The level and variant previews. Downloaded videos play offline. They take a lot of space (often a few GB), so download them only if you want them.', size: 11),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.tonalIcon(
                        onPressed: job != null || preparing || videos == 0
                            ? null
                            : () async {
                                if (await confirm(context, title: 'DOWNLOAD $videos VIDEOS?', message: 'This uses a lot of storage and data. You can stop it at any time; what\'s downloaded stays.', ok: 'DOWNLOAD')) {
                                  await _run(s, videos: true);
                                }
                              },
                        icon: const Icon(Icons.video_library_outlined, size: 18),
                        label: const Text('DOWNLOAD DEMO VIDEOS'),
                      ),
                      OutlinedButton.icon(
                        onPressed: job != null
                            ? null
                            : () async {
                                if (await confirm(context, title: 'CLEAR VIDEOS?', message: 'Removes the downloaded videos. They still play online.', ok: 'CLEAR')) {
                                  await m.clear(images: false);
                                }
                              },
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('CLEAR VIDEOS'),
                      ),
                    ]),
                  ]),
                ),
                const SizedBox(height: 14),
                const Muted('Your lists, plans and the game catalog are always kept on this device. This page is only about pictures and videos.', size: 11),
              ]),
            ),
          );
        },
      ),
    );
  }
}
