// VALOWISH 35.0: anyone on VALOWISH, by username: their picture everywhere, and
// the choice of what to open: their Riot accounts, their VALOWISH profile or
// their collector profile.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/json_util.dart';
import '../data/perf.dart' show minigamesOn;
import 'collectors.dart' show CollectorProfile, collectorPic, BgImage, bgArt, parseBg;
import 'icons.dart';
import '../data/tcg_book.dart' show cardItem, TcgBook, tcgGameOf;
import 'player_profile.dart' show openPlayerProfile;
import 'shared_profile_view.dart' show openProfileLink;
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';

final Map<String, (DateTime, Future<Map?>)> _people = {};

/// What someone shows: name, picture, background, and which profiles are open.
/// Kept for five minutes, so a list never asks twice.
Future<Map?> personOf(String username, {bool fresh = false}) {
  final u = username.toLowerCase().replaceFirst('@', '').trim();
  if (u.isEmpty) return Future.value();
  final old = _people[u];
  if (!fresh && old != null && DateTime.now().difference(old.$1).inMinutes < 5) return old.$2;
  final f = () async {
    try {
      final r = await Supabase.instance.client.rpc('vw_person', params: {'uname': u});
      return r is Map ? r : null;
    } catch (_) {
      _people.remove(u);
      return null;
    }
  }();
  _people[u] = (DateTime.now(), f);
  return f;
}

/// Someone's picture by username (their VALOWISH one, else the collector one).
class PersonPic extends StatelessWidget {
  const PersonPic(this.username, {super.key, this.size = 44, this.border, this.pfp = ''});
  final String username, pfp;
  final double size;
  final Color? border;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (pfp.isNotEmpty) return collectorPic(s, pfp, size: size, border: border);
    return FutureBuilder<Map?>(
      key: ValueKey(username),
      future: personOf(username),
      builder: (context, snap) => collectorPic(s, '${snap.data?['pfp'] ?? ''}', size: size, border: border),
    );
  }
}

/// Someone's background by username, filling its box.
class PersonBg extends StatelessWidget {
  const PersonBg(this.username, {super.key});
  final String username;
  @override
  Widget build(BuildContext context) => FutureBuilder<Map?>(
        key: ValueKey(username),
        future: personOf(username),
        builder: (context, snap) => ListenableBuilder(listenable: Listenable.merge([AppScope.of(context).catalog, TcgBook.instance]), builder: (context, _) => bgOf(context, '${snap.data?['bg'] ?? ''}')),
      );
}

/// A saved background ("id@x,y,zoom") as a picture.
Widget bgOf(BuildContext context, String raw) {
  final s = AppScope.of(context), bg = parseBg(raw);
  if (bg.id.isEmpty) return const SizedBox.shrink();
  if (bg.id.startsWith('tcg:')) TcgBook.instance.ensure(tcgGameOf(bg.id));
  if (bg.id.contains(':') && !bg.id.startsWith('tcg:')) s.catalog.ensure(bg.id.split(':').first);
  final it = cardItem(s.catalog, bg.id);
  return it.known && bgArt(it).isNotEmpty ? BgImage(item: it, url: bgArt(it), bg: bg) : const SizedBox.shrink();
}

/// Opens someone. With one thing to see it opens straight away; otherwise you
/// choose. Someone without a Riot account opens on their collector profile.
Future<void> openPerson(BuildContext context, String username) async {
  final u = username.toLowerCase().replaceFirst('@', '').trim();
  if (u.isEmpty) return;
  final p = await personOf(u);
  if (!context.mounted) return;
  if (p == null) {
    openProfileLink(context, u);
    return;
  }
  final riots = [for (final x in asList(p['riots'])) if (x is Map) asMap(x)];
  final collector = p['collector'] == true && minigamesOn();
  final page = p['page'] == true;
  void toCollector() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectorProfile(username: u)));
  if (riots.isEmpty && !collector && !page) {
    toast(context, '@$u keeps their profiles hidden.');
    return;
  }
  // Without a Riot account the collector profile is their profile (it has a
  // button to the VALOWISH one).
  if (riots.isEmpty && collector) return toCollector();
  if (riots.isEmpty && !collector) return openProfileLink(context, u);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: VColors.bg,
    isScrollControlled: true,
    constraints: BoxConstraints(maxWidth: 560, maxHeight: MediaQuery.sizeOf(context).height * 0.86),
    builder: (c) => _PersonSheet(u: u, p: p, riots: riots, collector: collector ? toCollector : null, page: page ? () => openProfileLink(context, u) : null, outer: context),
  );
}

void _riot(BuildContext context, Map a) {
  final id = '${a['riotId'] ?? ''}', i = id.lastIndexOf('#');
  openPlayerProfile(context, puuid: '${a['puuid']}', name: i < 0 ? id : id.substring(0, i), tag: i < 0 ? '' : id.substring(i + 1));
}

class _PersonSheet extends StatefulWidget {
  const _PersonSheet({required this.u, required this.p, required this.riots, required this.collector, required this.page, required this.outer});
  final String u;
  final Map p;
  final List<Map<String, dynamic>> riots;
  final VoidCallback? collector, page;
  final BuildContext outer;
  @override
  State<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends State<_PersonSheet> {
  bool accounts = false;

  Widget _choice(Widget icon, String title, String sub, Color c, VoidCallback onTap, {bool open = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Colors.transparent,
          shape: cutShape(cut: 12, side: BorderSide(color: c.withValues(alpha: 0.6), width: 1.2)),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(gradient: LinearGradient(colors: [c.withValues(alpha: 0.22), VColors.panel, VColors.panel], stops: const [0, 0.55, 1])),
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
                child: Row(children: [
                  SizedBox(width: 30, height: 30, child: Center(child: icon)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: VText.d(19, weight: FontWeight.w900)),
                      Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)),
                    ]),
                  ),
                  Icon(open ? Icons.expand_less : Icons.chevron_right, color: c),
                ]),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = widget.p;
    void go(VoidCallback f) {
      Navigator.pop(context);
      f();
    }

    final n = widget.riots.length;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 128,
            child: Stack(fit: StackFit.expand, children: [
              const ColoredBox(color: Color(0xFF10161D)),
              PersonBg(widget.u),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x33000000), Color(0xE60A0D12)]))),
              Positioned(
                left: 16,
                right: 16,
                bottom: 12,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  collectorPic(s, '${p['pfp'] ?? ''}', size: 66, border: VColors.gold),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('@${widget.u}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(27, weight: FontWeight.w900, color: Colors.white)),
                      if (asList(p['badges']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: VwBadgeRow(data: {'badges': p['badges']}, compact: true, onDark: true)),
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (n > 0)
                _choice(const VIcon(VGlyph.riot, size: 26, color: VColors.red), n == 1 ? 'Riot profile' : 'Riot profiles', n == 1 ? '${widget.riots.first['riotId']}' : '$n accounts: choose one', VColors.red, () {
                  if (n == 1) return go(() => _riot(widget.outer, widget.riots.first));
                  setState(() => accounts = !accounts);
                }, open: accounts),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                alignment: Alignment.topCenter,
                child: !accounts
                    ? const SizedBox(width: double.infinity)
                    : Column(children: [
                        for (final a in widget.riots)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 0, 6),
                            child: Material(
                              color: VColors.panel,
                              shape: cutShape(cut: 8, side: const BorderSide(color: VColors.lineHi)),
                              clipBehavior: Clip.antiAlias,
                              child: ListTile(
                                dense: true,
                                title: Text('${a['riotId'] ?? 'Riot account'}', style: VText.d(17, weight: FontWeight.w800)),
                                subtitle: Text('${a['region'] ?? ''}'.toUpperCase()),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => go(() => _riot(widget.outer, a)),
                              ),
                            ),
                          ),
                      ]),
              ),
              if (widget.page != null)
                _choice(Image.asset('assets/branding/valowish-mark-256.png', width: 26, height: 26, filterQuality: FilterQuality.medium), 'VALOWISH profile', 'What they share: store, wishlist, collection', VColors.violet, () => go(widget.page!)),
              if (widget.collector != null) _choice(const Icon(Icons.style_outlined, color: VColors.gold, size: 26), 'Collector profile', 'Cards, WishCoins, level and market', VColors.gold, () => go(widget.collector!)),
            ]),
          ),
        ]),
      ),
    );
  }
}
