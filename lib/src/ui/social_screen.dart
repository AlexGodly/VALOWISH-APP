// Social (7.0): a main tab for Friends, Inbox, friend Requests, Riot Messages
// and VALOWISH friends. VALOWISH friends are added by username, and their full
// profile opens right here — the same page as their website link, showing only
// what they chose to share.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/json_util.dart';
import '../data/share_profile.dart';
import '../engine/engine.dart' show fmt;
import '../riot/riot_chat.dart';
import 'friends_screen.dart';
import 'mailbox_screen.dart';
import 'net_image.dart';
import 'share_profile_screen.dart' show openShareProfile;
import 'theme.dart';
import 'widgets.dart';

class SocialScreen extends StatefulWidget {
  const SocialScreen({super.key, required this.visible});
  final bool visible;
  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends State<SocialScreen> {
  String tab = 'friends';

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final riot = s.riot.active != null && !s.riot.active!.needsSignIn;
      return ListenableBuilder(
        listenable: RiotChat.instance,
        builder: (context, _) {
          final c = RiotChat.instance;
          final tabs = [
            ('friends', 'Friends'),
            ('inbox', c.unreadTotal > 0 ? 'Inbox ${c.unreadTotal}' : 'Inbox'),
            ('requests', c.requests.isNotEmpty ? 'Requests ${c.requests.length}' : 'Requests'),
            ('mail', 'Mail'),
            ('valowish', 'VALOWISH'),
          ];
          final needsRiot = tab != 'valowish';
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 120), children: [
            ScreenTitle('Social', eyebrow: 'friends · chat · messages'),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final t in tabs)
                  Padding(padding: const EdgeInsets.only(right: 6), child: CutChip(label: t.$2.toUpperCase(), selected: tab == t.$1, onTap: () => setState(() => tab = t.$1))),
              ]),
            ),
            const SizedBox(height: 12),
            if (needsRiot && !riot)
              const Panel(child: Muted('Switch to a signed-in Riot profile to see your friends, chats and Riot Messages.', size: 13))
            else
              switch (tab) {
                'inbox' => const InboxView(),
                'requests' => const RequestsView(),
                'mail' => const MailboxView(padding: EdgeInsets.zero),
                'valowish' => const ValowishFriendsView(),
                _ => const FriendsView(showMail: false),
              },
          ]);
        },
      );
    });
  }
}

/// VALOWISH friends: people you follow by their VALOWISH username.
class ValowishFriendsView extends StatelessWidget {
  const ValowishFriendsView({super.key});

  List<String> _list(AppScope s) => [for (final x in asList(s.data.root['vwFriends'])) '$x'];

  void _save(AppScope s, List<String> l) {
    s.data.root['vwFriends'] = l;
    s.data.save();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = _list(s);
    final sh = shareOf(s.data);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('YOUR PAGE', style: VText.d(20, weight: FontWeight.w900)),
          const SizedBox(height: 4),
          Muted(
              sh['on'] == true
                  ? (sh['byName'] == true ? 'Friends can find you by your username @${s.cloud.username}.' : 'Your page uses a random link: friends can\'t find you by username. Choose "My username" in Share profile.')
                  : 'Your page is off: friends can\'t see your profile. Turn it on in Share profile.',
              size: 12),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: () => openShareProfile(context), icon: const Icon(Icons.tune, size: 16), label: const Text('SHARE SETTINGS')),
            if (sh['on'] == true)
              FilledButton.icon(
                onPressed: () => openProfileLink(context, sh['byName'] == true && s.cloud.username.isNotEmpty ? s.cloud.username : '${sh['id']}'),
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: const Text('VIEW MY PAGE'),
              ),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: s.cloud.user == null
            ? null
            : () async {
                final v = await askText(context, title: 'ADD VALOWISH FRIEND', hint: 'Their VALOWISH username');
                final u = (v ?? '').trim().toLowerCase().replaceFirst('@', '');
                if (u.isEmpty || l.contains(u)) return;
                _save(s, [...l, u]);
              },
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('ADD BY USERNAME'),
      ),
      if (s.cloud.user == null) const Padding(padding: EdgeInsets.only(top: 6), child: Muted('Log in to your VALOWISH account to add friends.', size: 11)),
      const SizedBox(height: 12),
      Text('VALOWISH FRIENDS ${l.length}', style: VText.d(18, weight: FontWeight.w900)),
      const SizedBox(height: 6),
      if (l.isEmpty) const Muted('Add friends who use VALOWISH to see their collection, store, loadouts and lists, if they share them.', size: 12),
      for (final u in l)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Material(
            color: VColors.panel,
            shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.person, color: VColors.red),
              title: Text('@$u', style: VText.b(14, weight: FontWeight.w800)),
              subtitle: Text('Tap to open their profile', style: VText.b(11, color: VColors.muted)),
              trailing: IconButton(icon: const Icon(Icons.close, size: 18, color: VColors.muted), onPressed: () => _save(s, [for (final x in l) if (x != u) x])),
              onTap: () => openProfileLink(context, u),
            ),
          ),
        ),
    ]);
  }
}

void openProfileLink(BuildContext context, String link) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileLinkScreen(link: link)));

/// Someone's VALOWISH page in the app: what their link shows, nothing else.
class ProfileLinkScreen extends StatefulWidget {
  const ProfileLinkScreen({super.key, required this.link});
  final String link;
  @override
  State<ProfileLinkScreen> createState() => _ProfileLinkScreenState();
}

class _ProfileLinkScreenState extends State<ProfileLinkScreen> {
  Map? data;
  String? error;
  String acc = '', tab = 'overview';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Supabase.instance.client.rpc('shared_profile', params: {'share_id': widget.link});
      if (r is! Map || r['accounts'] is! Map) {
        setState(() => error = 'This profile isn\'t shared, or the username doesn\'t use its name as a link.');
        return;
      }
      final accs = (r['accounts'] as Map).keys.map((k) => '$k').toList();
      final order = [for (final x in (r['order'] as List? ?? const [])) '$x'].where(accs.contains).toList();
      final sorted = [...order, ...accs.where((x) => !order.contains(x) && x.isNotEmpty), if (!order.contains('') && accs.contains('')) ''];
      setState(() {
        data = r;
        acc = sorted.isEmpty ? '' : sorted.first;
      });
    } catch (e) {
      setState(() => error = 'Couldn\'t load this profile ($e).');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    for (final k in const ['skins', 'playercards', 'sprays', 'buddies', 'flex', 'playertitles', 'bundles']) {
      s.catalog.ensure(k);
    }
    final d = data;
    return Scaffold(
      appBar: AppBar(title: Text('@${widget.link}')),
      body: error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(30), child: Muted(error!)))
          : d == null
              ? const Center(child: CircularProgressIndicator())
              : Live(builder: (context, s) {
                  final accs = Map<String, dynamic>.from(d['accounts'] as Map);
                  final order = [for (final x in (d['order'] as List? ?? const [])) '$x'].where(accs.containsKey).toList();
                  final keys = [...order, ...accs.keys.where((k) => !order.contains(k))];
                  final a = asMap(accs[acc]);
                  return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
                    if (keys.length > 1)
                      SizedBox(
                        height: 38,
                        child: ListView(scrollDirection: Axis.horizontal, children: [
                          for (final k in keys)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: CutChip(
                                label: (k.isEmpty ? '${d['name'] ?? 'VALOWISH'}' : '${asMap(accs[k])['riotId'] ?? 'Riot account'}').toUpperCase(),
                                selected: k == acc,
                                onTap: () => setState(() => acc = k),
                              ),
                            ),
                        ]),
                      ),
                    const SizedBox(height: 8),
                    _Hero(a: a, fallback: acc.isEmpty ? '${d['name'] ?? 'VALOWISH'}' : 'VALORANT player'),
                    const SizedBox(height: 10),
                    CutTabs(
                      tabs: const [('overview', 'Overview'), ('store', 'Store'), ('collection', 'Items'), ('lists', 'Lists')],
                      value: tab,
                      onChanged: (v) => setState(() => tab = v),
                    ),
                    const SizedBox(height: 10),
                    ..._body(s, a, asMap(d['ratings'])),
                  ]);
                }),
    );
  }

  Widget _block(String title, String count, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(title.toUpperCase(), style: VText.d(18, weight: FontWeight.w900))),
              if (count.isNotEmpty) Text(count, style: VText.m(10)),
            ]),
            const SizedBox(height: 8),
            child,
          ]),
        ),
      );

  Widget _grid(AppScope s, List ids, {String Function(String id)? sub}) {
    if (ids.isEmpty) return const Muted('Nothing here yet.', size: 12);
    return LayoutBuilder(builder: (context, box) {
      final cols = (box.maxWidth / 110).floor().clamp(3, 8);
      return GridView.count(
        crossAxisCount: cols,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 0.95,
        children: [
          for (final raw in ids)
            Builder(builder: (context) {
              final id = '$raw';
              final it = s.catalog.item(id);
              return Container(
                padding: const EdgeInsets.all(6),
                decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 6)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Center(child: it.icon.isEmpty ? const SizedBox() : webImage(it.icon))),
                  Text(it.known ? it.name : '…', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(10, weight: FontWeight.w700)),
                  if (sub != null) Text(sub(id), maxLines: 1, style: VText.m(8, color: VColors.gold)),
                ]),
              );
            }),
        ],
      );
    });
  }

  List<Widget> _body(AppScope s, Map a, Map ratings) {
    final out = <Widget>[];
    final st = asMap(a['store']);
    final stats = asMap(a['stats']);
    final owned = [for (final x in asList(a['owned'])) '$x'];
    switch (tab) {
      case 'store':
        if (st['daily'] != null) out.add(_block('Daily Store', '${st['day'] ?? ''}', _grid(s, [for (final x in asList(st['daily'])) asMap(x)['id']], sub: (id) => '${fmt(asList(st['daily']).map(asMap).firstWhere((x) => '${x['id']}' == id, orElse: () => {})['price'] ?? 0)} VP')));
        if (st['night'] != null) out.add(_block('Night Market', '', _grid(s, [for (final x in asList(st['night'])) asMap(x)['id']])));
        if (st['accessories'] != null) out.add(_block('Accessories', '', _grid(s, [for (final x in asList(st['accessories'])) asMap(x)['id']])));
        if (st['bundles'] != null) out.add(_block('Featured bundles', '', _grid(s, [for (final x in asList(st['bundles'])) asMap(x)['id']])));
        if (a['calendar'] != null) {
          out.add(_block('Store calendar', '${asList(a['calendar']).length} DAYS', Column(children: [
            for (final day in asList(a['calendar']).map(asMap).take(14))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  SizedBox(width: 84, child: Text('${day['day']}', style: VText.m(9))),
                  Expanded(
                    child: Row(children: [
                      for (final id in asList(day['daily']))
                        Expanded(child: Padding(padding: const EdgeInsets.only(right: 4), child: SizedBox(height: 30, child: webImage(s.catalog.item('$id').icon)))),
                    ]),
                  ),
                ]),
              ),
          ])));
        }
      case 'collection':
        for (final k in const [('', 'Skins'), ('agents', 'Agents'), ('bundles', 'Bundles'), ('playercards', 'Player cards'), ('sprays', 'Sprays'), ('buddies', 'Buddies'), ('flex', 'Flex'), ('playertitles', 'Titles')]) {
          final ids = owned.where((x) => k.$1.isEmpty ? !x.contains(':') : x.startsWith('${k.$1}:')).toList();
          if (ids.isNotEmpty) out.add(_block(k.$2, '${ids.length}', _grid(s, ids)));
        }
      case 'lists':
        final gear = asMap(a['gearSnapshot']);
        if (asList(gear['guns']).isNotEmpty) out.add(_block('Current loadout', '', _grid(s, [for (final g in asList(gear['guns'])) asMap(g)['skin'] ?? ''])));
        for (final k in const [('wishlist', 'Wishlist'), ('priority', 'Priority list'), ('favorites', 'Favorites')]) {
          if (a[k.$1] != null) out.add(_block(k.$2, '${asList(a[k.$1]).length}', _grid(s, asList(a[k.$1]))));
        }
        for (final p in asList(a['gearPresets']).map(asMap)) {
          out.add(_block('Preset · ${p['name'] ?? ''}', '', _grid(s, [for (final g in asMap(p['guns']).values) asMap(g)['skin'] ?? ''])));
        }
        for (final l in asList(a['customLists']).map(asMap)) {
          out.add(_block('List · ${l['name'] ?? ''}', '', _grid(s, asList(l['items'] ?? l['ids']))));
        }
        if (ratings.isNotEmpty) out.add(_block('Ratings', '${ratings.length}', _grid(s, ratings.keys.take(60).toList(), sub: (id) => '★ ${ratings[id]}')));
        if (a['purchases'] != null) {
          final ps = asList(a['purchases']).map(asMap).toList()..sort((x, y) => '${y['date']}'.compareTo('${x['date']}'));
          out.add(_block('Purchases', '${ps.length}', Column(children: [
            for (final p in ps.take(40))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 60, child: webImage(s.catalog.item('${p['itemId']}').icon)),
                title: Text('${p['name'] ?? s.catalog.item('${p['itemId']}').name}', maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${p['date']}'.split('T').first, style: VText.m(9)),
                trailing: Text('${fmt((p['price'] as num?) ?? 0)} ${p['currency'] == 'kc' ? 'KC' : 'VP'}', style: VText.m(10, color: VColors.gold)),
              ),
          ])));
        }
      default:
        final w = asMap(a['wallet']);
        if (w.isNotEmpty) out.add(_block('Wallet', '', Row(children: [Expanded(child: StatTile(fmt(w['vp'] ?? 0), 'VP')), const SizedBox(width: 6), Expanded(child: StatTile(fmt(w['kc'] ?? 0), 'KC')), const SizedBox(width: 6), Expanded(child: StatTile(fmt(w['rad'] ?? 0), 'RADIANITE'))])));
        final c = asMap(stats['combat']);
        if (c.isNotEmpty) {
          out.add(_block('Combat · last ${c['matches']} matches', '', Wrap(spacing: 6, runSpacing: 6, children: [
            for (final x in [('WIN RATE', '${c['winrate']}%'), ('K/D', '${c['kd']}'), ('KDA', '${c['kda']}'), ('HS%', '${c['hs']}%'), ('ACS', '${c['acs']}'), ('ADR', '${c['adr']}')])
              SizedBox(width: 100, child: StatTile(x.$2, x.$1)),
          ])));
        }
        for (final p in asList(a['passes']).map(asMap)) {
          out.add(_block(p['name'] == null ? 'Battle pass' : '${p['name']}', 'LEVEL ${p['level']}${p['levels'] != null ? ' / ${p['levels']}' : ''}',
              LinearProgressIndicator(value: (p['levels'] as num? ?? 0) == 0 ? 0 : ((p['level'] as num? ?? 0) / (p['levels'] as num)).clamp(0, 1).toDouble(), minHeight: 6, color: VColors.red, backgroundColor: VColors.panel2)));
        }
        if (asList(a['missions']).isNotEmpty) {
          out.add(_block('Missions', '', Column(children: [
            for (final m in asList(a['missions']).map(asMap))
              ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('${m['title']}'), trailing: Text(m['done'] == true ? '✓' : '${m['progress']}/${m['target']}', style: VText.m(10))),
          ])));
        }
        for (final m in asList(stats['matches']).map(asMap).take(8)) {
          out.add(Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Panel(
              padding: const EdgeInsets.all(10),
              accent: m['won'] == true ? VColors.green : m['won'] == false ? VColors.red : null,
              child: Row(children: [
                if ('${m['agentIcon'] ?? ''}'.isNotEmpty) SizedBox(width: 32, height: 32, child: webImage('${m['agentIcon']}')),
                const SizedBox(width: 8),
                Expanded(child: Text('${m['map']} · ${m['score']}', style: VText.b(13, weight: FontWeight.w800))),
                Text('${m['k']}/${m['d']}/${m['a']} · ${m['acs']} ACS', style: VText.m(10)),
                if (m['rr'] != null) Text('  ${(m['rr'] as num) >= 0 ? '+' : ''}${m['rr']}', style: VText.b(12, weight: FontWeight.w800, color: (m['rr'] as num) >= 0 ? VColors.green : VColors.red)),
              ]),
            ),
          ));
        }
        if (out.isEmpty) out.add(const Padding(padding: EdgeInsets.all(30), child: Center(child: Muted('Nothing shared on the overview.'))));
    }
    if (out.isEmpty) out.add(const Padding(padding: EdgeInsets.all(30), child: Center(child: Muted('Nothing shared here.'))));
    return out;
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.a, required this.fallback});
  final Map a;
  final String fallback;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final g = asMap(a['gear']);
    final card = '${g['card'] ?? ''}'.isEmpty ? null : s.catalog.item('playercards:${'${g['card']}'.toLowerCase()}');
    final r = asMap(asMap(a['stats'])['rank']);
    final id = '${a['riotId'] ?? fallback}';
    final i = id.lastIndexOf('#');
    return CutClip(
      cut: 14,
      child: SizedBox(
        height: 130,
        child: Stack(fit: StackFit.expand, children: [
          if (card != null && card.known && card.hero.isNotEmpty) webImage(card.hero, fit: BoxFit.cover) else const ColoredBox(color: VColors.panel2),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xF00A0F15), Color(0x660A0F15)]))),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              if (card != null && card.known && card.small.isNotEmpty)
                Container(width: 76, height: 76, decoration: BoxDecoration(border: Border.all(color: VColors.red, width: 2)), child: webImage(card.small, fit: BoxFit.cover)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(text: (i < 0 ? id : id.substring(0, i)).toUpperCase(), style: VText.d(24, weight: FontWeight.w900)),
                    if (i >= 0) TextSpan(text: ' #${id.substring(i + 1)}', style: VText.b(12, color: VColors.muted)),
                  ]), maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text([if (g['level'] != null) 'LEVEL ${g['level']}', if (a['region'] != null) '${a['region']}'.toUpperCase()].join(' · '), style: VText.m(10)),
                ]),
              ),
              if (r.isNotEmpty)
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final x in [('NOW', '${r['icon'] ?? ''}', '${r['name'] ?? ''}'), ('PEAK', '${r['peakIcon'] ?? ''}', '${r['peakName'] ?? ''}')])
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Column(children: [
                          SizedBox(width: 34, height: 34, child: x.$2.isEmpty ? const Icon(Icons.help_outline, color: VColors.muted) : webImage(x.$2)),
                          Text('${x.$1} · ${x.$3.toUpperCase()}', style: VText.m(7)),
                        ]),
                      ),
                  ]),
                ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
