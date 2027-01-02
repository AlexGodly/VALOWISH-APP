// 18.0: share links for the Priority list, your lists and tier lists
// (…/VALOWISH/priority/<id>, /list/<id>, /tierlist/<id>). A link only stores
// which list it points at: opening it reads the list live from the owner's
// VALOWISH data, so it always shows the current list and nothing is copied.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart' show kWebsiteUrl;
import '../data/people.dart' show nameOf;
import '../data/catalog.dart' show Item;
import '../data/json_util.dart';
import 'net_image.dart';
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';

SupabaseClient get _db => Supabase.instance.client;

String shareLink(String kind, String id) => '$kWebsiteUrl$kind/$id';

String _what(String kind) => switch (kind) { 'priority' => 'Priority list', 'list' => 'list', _ => 'tier list' };

/// Makes (or reuses) the link for a list and shows it with copy, share and
/// stop-sharing buttons. [ref] is the list's id (empty for Priority).
Future<void> shareListLink(BuildContext context, {required String kind, String ref = '', String name = ''}) async {
  final s = AppScope.of(context);
  if ((s.cloud.user?.id ?? '').isEmpty) {
    toast(context, 'Log in to your VALOWISH account to share links');
    return;
  }
  String id;
  try {
    id = '${await _db.rpc('vw_share_create', params: {'kind': kind, 'profile': s.data.profileId, 'ref': ref})}';
  } catch (e) {
    if (context.mounted) toast(context, e is PostgrestException ? e.message : 'Couldn\'t make the link. Check your connection and try again.');
    return;
  }
  if (!context.mounted) return;
  final url = shareLink(kind, id);
  final title = name.isEmpty ? _what(kind) : name;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Share ${title.toUpperCase()}'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Muted('Anyone with this link sees this ${_what(kind)} as it is now, with ${s.data.isRiotProfile ? 'your Riot account ${s.data.profileName}' : 'your VALOWISH name'} and badges. Changes you make show up there too.', size: 12),
        const SizedBox(height: 12),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: SelectableText(url, style: VText.m(12)),
        ),
      ]),
      actions: [
        TextButton(
          onPressed: () async {
            try {
              await _db.rpc('vw_share_delete', params: {'share': id});
              if (ctx.mounted) {
                Navigator.pop(ctx);
                toast(context, 'Link turned off');
              }
            } catch (_) {
              if (ctx.mounted) toast(ctx, 'Couldn\'t turn the link off. Try again.');
            }
          },
          child: const Text('Stop sharing'),
        ),
        TextButton(onPressed: () => Share.share('My VALOWISH $title: $url').ignore(), child: const Text('Share')),
        FilledButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: url));
            Navigator.pop(ctx);
            toast(context, 'Link copied');
          },
          child: const Text('Copy link'),
        ),
      ],
    ),
  );
}

/// Opens a share link the web app was started with (…/app/?share=<id>).
void openShareFromStartLink(BuildContext context) {
  final id = Uri.base.queryParameters['share'];
  if (id != null && RegExp(r'^[A-Za-z0-9]{6,16}$').hasMatch(id)) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SharedListScreen(id: id)));
  }
}

Color _hex(String h) => Color(int.tryParse('FF${h.replaceAll('#', '')}', radix: 16) ?? 0xFFE6C599);

class SharedListScreen extends StatefulWidget {
  const SharedListScreen({super.key, required this.id});
  final String id;
  @override
  State<SharedListScreen> createState() => _SharedListScreenState();
}

class _SharedListScreenState extends State<SharedListScreen> {
  late Future<Map> _load = _get();
  String _q = '';

  Future<Map> _get() async => asMap(await _db.rpc('vw_share_get', params: {'share': widget.id}));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: VColors.bg,
      appBar: AppBar(title: const Text('Shared list'), actions: [
        IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(() => _load = _get())),
      ]),
      body: FutureBuilder<Map>(
        future: _load,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Muted('Couldn\'t open this link. Check your connection.'),
              const SizedBox(height: 8),
              TextButton(onPressed: () => setState(() => _load = _get()), child: const Text('TRY again')),
            ]));
          }
          final r = snap.data ?? const {};
          final list = asMap(r['list']);
          if (r.isEmpty || list.isEmpty) {
            return const Center(child: Padding(padding: EdgeInsets.all(24), child: Muted('This link was turned off, or the list was deleted.')));
          }
          return _body(context, r, list);
        },
      ),
    );
  }

  Widget _body(BuildContext context, Map r, Map list) {
    final s = AppScope.of(context);
    final kind = '${r['kind']}';
    final riot = asMap(r['riot']);
    final w = MediaQuery.sizeOf(context).width;
    final pad = w >= 1100 ? 32.0 : 16.0;
    final tile = w >= 1400 ? 180.0 : w >= 900 ? 150.0 : 112.0;
    bool hit(Item it) => _q.isEmpty || it.name.toLowerCase().contains(_q) || it.weapon.toLowerCase().contains(_q);

    final header = Panel(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if ('${riot['card']}'.isNotEmpty)
          SizedBox(
            height: w >= 900 ? 150 : 96,
            child: webImage('https://media.valorant-api.com/playercards/${riot['card']}/wideart.png', fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          ),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${list['name'] ?? _what(kind)}'.toUpperCase(), style: VText.d(24, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if ('${riot['name']}'.isNotEmpty)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.sports_esports_outlined, size: 16, color: VColors.red),
                  const SizedBox(width: 4),
                  Text('${riot['name']}', style: VText.b(13, weight: FontWeight.w800)),
                ]),
              Text(nameOf(r['owner']), style: VText.m(12)),
              VwBadgeRow(data: {'badges': asList(r['badges'])}, compact: true),
            ]),
            const SizedBox(height: 6),
            Muted('${switch (kind) { 'priority' => 'Priority list', 'list' => 'List', _ => 'Tier list' }} · shared from VALOWISH', size: 11),
          ]),
        ),
      ]),
    );

    Widget itemTile(String id, {int? rank}) {
      final it = s.catalog.item(id);
      final ed = it.editionInfo;
      return SizedBox(
        width: tile,
        child: Panel(
          accent: ed == null ? null : Color(ed.color),
          padding: const EdgeInsets.all(6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(children: [
                Positioned.fill(child: it.icon.isEmpty ? const Icon(Icons.image_not_supported_outlined, color: VColors.dim) : webImage(it.icon, fit: BoxFit.contain, cacheWidth: (tile * 2).round())),
                if (rank != null)
                  Positioned(left: 0, top: 0, child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    color: VColors.red,
                    child: Text('#$rank', style: VText.d(12, color: VColors.white, weight: FontWeight.w900)),
                  )),
              ]),
            ),
            const SizedBox(height: 4),
            Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(11, weight: FontWeight.w700)),
            if (it.edition.isNotEmpty) Text(it.edition.toUpperCase(), style: VText.m(9, color: ed == null ? VColors.muted : Color(ed.color))),
          ]),
        ),
      );
    }

    final children = <Widget>[header, const SizedBox(height: 12)];
    children.add(TextField(
      decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search this list', isDense: true),
      onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
    ));
    children.add(const SizedBox(height: 12));
    if (kind == 'tierlist') {
      for (final t in asList(list['tiers']).whereType<Map>()) {
        final ids = [for (final x in asList(t['items'])) '$x'].where((x) => hit(s.catalog.item(x))).toList();
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Panel(
            padding: EdgeInsets.zero,
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  width: w >= 900 ? 90 : 60,
                  color: _hex('${t['color']}'),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(6),
                  child: Text('${t['label']}', textAlign: TextAlign.center, style: VText.d(w >= 900 ? 26 : 20, color: VColors.black, weight: FontWeight.w900)),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: ids.isEmpty ? const Align(alignment: Alignment.centerLeft, child: Muted('Empty', size: 11)) : Wrap(spacing: 8, runSpacing: 8, children: [for (final id in ids) itemTile(id)]),
                  ),
                ),
              ]),
            ),
          ),
        ));
      }
    } else {
      final ids = [for (final x in asList(list['items'])) '$x'];
      final shown = [for (var i = 0; i < ids.length; i++) if (hit(s.catalog.item(ids[i]))) (i + 1, ids[i])];
      children.add(Muted('${ids.length} item${ids.length == 1 ? '' : 's'}', size: 11));
      children.add(const SizedBox(height: 8));
      children.add(shown.isEmpty
          ? const Padding(padding: EdgeInsets.all(24), child: Center(child: EmptyPlate('Nothing matches.')))
          : Wrap(spacing: 8, runSpacing: 8, children: [for (final (n, id) in shown) itemTile(id, rank: kind == 'priority' ? n : null)]));
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 2000),
        child: ListView(padding: EdgeInsets.fromLTRB(pad, 12, pad, 32), children: children),
      ),
    );
  }
}
