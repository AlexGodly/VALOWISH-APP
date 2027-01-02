// VALOWISH friends: your friends, who asked you, who you asked, and the search.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/json_util.dart';
import '../data/online.dart';
import '../data/people.dart';
import '../data/share_profile.dart';
import '../data/vw_friends.dart';
import 'card_deck.dart' show DeckTitle;
import 'cosmetics.dart' show TagChip;
import 'edit_profile.dart' show showEditProfile;
import 'online_ui.dart';
import 'person.dart';
import 'profile_page.dart' show friendAnswer;
import 'profile_picture.dart' show PicArt, pictureArt;
import 'profile_screen.dart' show kMonthShort;
import 'shared_profile_view.dart' show openAnyProfileLink, searchValowishUsers;
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';

/// Blocks someone after asking. True when they are blocked now.
Future<bool> blockPerson(BuildContext context, String u) async {
  final n = nameOf(u);
  if (!await confirm(context, title: 'Block ${n.toUpperCase()}?', message: 'You stop being friends. They can\'t open your profile or send you requests, gifts, trades or invites, and you don\'t see each other in search, matches, the market and leaderboards. They aren\'t told, and you can unblock them any time.', ok: 'Block', danger: true)) return false;
  try {
    final r = await VwFriends.instance.block(u, true);
    if (context.mounted) toast(context, r == 'ok' ? '$n is blocked' : r == 'limit' ? 'You can block up to 500 people. Unblock some first.' : 'Log in to your VALOWISH account first.');
    return r == 'ok';
  } catch (_) {
    if (context.mounted) toast(context, 'That didn\'t go through. Check your connection and try again.');
    return false;
  }
}

/// One person with what you can do: 'friends', 'incoming', 'sent', 'blocked' or 'search'.
class FriendRow extends StatefulWidget {
  const FriendRow(this.info, this.kind, {super.key, this.tall = false});
  final Map info;
  final String kind;

  /// A card for a grid on wide windows: the banner on top.
  final bool tall;
  @override
  State<FriendRow> createState() => _FriendRowState();
}

class _FriendRowState extends State<FriendRow> {
  bool busy = false;
  Map get info => widget.info;
  String get kind => widget.kind;

  Future<void> _act(Future<Object?> Function() f) async {
    setState(() => busy = true);
    try {
      final r = await f();
      if (r is String && mounted) {
        final m = friendAnswer(r, '${info['username']}');
        if (m != null) toast(context, m);
      }
    } catch (_) {
      if (mounted) toast(context, 'That didn\'t go through. Check your connection and try again.');
    }
    if (mounted) setState(() => busy = false);
  }

  /// One user: their picture (a Valorant player card), card banner behind, name and actions.
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), vf = VwFriends.instance;
    final u = '${info['username'] ?? ''}';
    final pfp = '${info['pfp'] ?? info['card'] ?? ''}'.toLowerCase();
    final art = pictureArt(s, pfp);
    final name = '${info['name'] ?? ''}'.isNotEmpty ? '${info['name']}' : nameOf(u);
    final since = DateTime.tryParse('${info['since'] ?? ''}');
    final working = busy;
    Widget act(IconData i, String tip, VoidCallback f, {Color? c}) => IconButton(tooltip: tip, onPressed: working ? null : f, icon: Icon(i, size: 20, color: c ?? VColors.muted));
    final mate = vf.isFriend(u);
    final actions = <Widget>[
      if (!working && mate && (kind == 'friends' || kind == 'search')) Padding(padding: const EdgeInsets.only(right: 4), child: AskToJoin(u, small: true)),
      if (working) const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))),
      if (!working && kind == 'incoming') ...[
        FilledButton(style: FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 14)), onPressed: () => _act(() => vf.answer(u, true).then((_) => null)), child: const Text('Accept')),
        act(Icons.close, 'Deny', () => _act(() => vf.answer(u, false).then((_) => null))),
      ],
      if (!working && kind == 'sent') act(Icons.close, 'Cancel request', () => _act(() => vf.remove(u).then((_) => null))),
      if (!working && kind == 'friends')
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert, color: VColors.muted),
          onSelected: (v) async {
            if (v == 'open') openPerson(context, u);
            if (v == 'remove' && await confirm(context, title: 'Remove $name?', message: 'You stop being VALOWISH friends. You can send a new request any time.', ok: 'Remove', danger: true)) {
              await _act(() => vf.remove(u).then((_) => null));
            }
            if (v == 'block' && context.mounted) await blockPerson(context, u);
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'open', child: Text('Open profile')),
            PopupMenuItem(value: 'remove', child: Text('Remove friend')),
            PopupMenuItem(value: 'block', child: Text('Block')),
          ],
        ),
      if (!working && kind == 'blocked')
        OutlinedButton(onPressed: () => _act(() => vf.block(u, false).then((_) => null)), child: const Text('Unblock')),
      if (!working && kind == 'search' && vf.signedIn && u != s.cloud.username.toLowerCase())
        if (vf.isFriend(u))
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: TagChip('FRIENDS', color: VColors.green))
        else if (vf.isSent(u))
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: TagChip('SENT', color: VColors.gold))
        else if (vf.isIncoming(u))
          FilledButton(onPressed: () => _act(() => vf.answer(u, true).then((_) => null)), child: const Text('Accept'))
        else
          FilledButton.icon(onPressed: () => _act(() => vf.send(u)), icon: const Icon(Icons.person_add_alt_1, size: 16), label: const Text('Add')),
    ];
    final line = [
      if (name != u) '@$u',
      if (kind == 'incoming') 'wants to be friends',
      if (kind == 'sent') 'waiting for an answer',
      if (kind == 'blocked') 'blocked',
      if (info['mutual'] == true) 'your friend too',
      if (kind == 'friends' && since != null) 'friends since ${since.day} ${kMonthShort[since.month - 1]} ${since.year}',
      if (kind == 'search' && (info['accounts'] as num? ?? 0) > 0) '${info['accounts']} Riot account${info['accounts'] == 1 ? '' : 's'}',
    ];
    Widget pic(double size) => WithStatus(u, child: art.isNotEmpty
        ? CutClip(cut: size * 0.12, child: SizedBox(width: size, height: size, child: PicArt(pfp: pfp)))
        : Container(width: size, height: size, color: VColors.red, alignment: Alignment.center, child: Text(u.isEmpty ? '?' : u[0].toUpperCase(), style: VText.d(size * 0.44, weight: FontWeight.w900, color: VColors.white))));
    if (widget.tall) {
      return Material(
        color: VColors.panel,
        shape: cutShape(cut: 13, side: BorderSide(color: VColors.lineHi)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openPerson(context, u),
          child: SizedBox(
            height: 176,
            child: Stack(children: [
              // 43.0: the background of their profile.
              Positioned(left: 0, right: 0, top: 0, height: 116, child: '${info['bg'] ?? ''}'.isNotEmpty ? IgnorePointer(child: bgOf(context, '${info['bg']}')) : const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A1A22), Color(0xFF16202B)])))),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 117,
                child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColors.panel.withValues(alpha: 0.05), VColors.panel.withValues(alpha: 0.35), VColors.panel], stops: const [0, 0.45, 1]))),
              ),
              Positioned(
                left: 14,
                right: 4,
                bottom: 13,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  pic(76),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(23, weight: FontWeight.w900)),
                      if (mate) DoingNow(u),
                      for (final l in line) Text(l[0].toUpperCase() + l.substring(1), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: VColors.muted)),
                    ]),
                  ),
                  ...actions,
                ]),
              ),
              if (asList(info['badges']).isNotEmpty) Positioned(left: 14, top: 12, child: VwBadgeRow(data: {'badges': info['badges']}, compact: true)),
            ]),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: VColors.panel,
        shape: cutShape(cut: 8, side: BorderSide(color: kind == 'incoming' ? VColors.red.withValues(alpha: 0.6) : VColors.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openPerson(context, u),
          child: SizedBox(
            height: 70,
            child: Stack(children: [
              if ('${info['bg'] ?? ''}'.isNotEmpty) Positioned.fill(child: IgnorePointer(child: Opacity(opacity: 0.75, child: bgOf(context, '${info['bg']}')))),
              Positioned.fill(
                child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.panel.withValues(alpha: 0.95), VColors.panel.withValues(alpha: 0.35)]))),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                child: Row(children: [
                  pic(50),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(17, weight: FontWeight.w900))),
                        if (asList(info['badges']).isNotEmpty) ...[const SizedBox(width: 6), VwBadgeRow(data: {'badges': info['badges']}, compact: true)],
                      ]),
                      ListenableBuilder(
                        listenable: Online.instance,
                        builder: (context, _) => mate && Online.instance.of(u).here
                            ? DoingNow(u)
                            : Text(line.join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: kind == 'incoming' ? VColors.text : VColors.muted)),
                      ),
                    ]),
                  ),
                  ...actions,
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class ValowishFriendsView extends StatefulWidget {
  const ValowishFriendsView({super.key});
  @override
  State<ValowishFriendsView> createState() => _ValowishFriendsViewState();
}

class _ValowishFriendsViewState extends State<ValowishFriendsView> {
  String q = '';
  String tab = 'friends';
  List<Map>? results;
  bool searching = false;
  Timer? _deb;

  VwFriends get vf => VwFriends.instance;

  /// Whoever is online comes first, then who plays something you could join.
  List<Map> _here(List<Map> l) {
    int at(Map m) {
      final f = Online.instance.of('${m['username']}');
      return f.kind.isNotEmpty ? 0 : f.status == 'online' ? 1 : f.here ? 2 : 3;
    }

    final n = {for (final (i, m) in l.indexed) m: i};
    return [...l]..sort((a, b) => at(a) != at(b) ? at(a).compareTo(at(b)) : n[a]!.compareTo(n[b]!));
  }

  @override
  void initState() {
    super.initState();
    Online.instance.look(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) vf.load(migrateFrom: AppScope.of(context).data);
    });
  }

  void _search(String v) {
    q = v.trim().toLowerCase().replaceFirst('@', '');
    _deb?.cancel();
    if (q.length < 2) {
      setState(() => results = null);
      return;
    }
    _deb = Timer(const Duration(milliseconds: 400), () async {
      final want = q;
      setState(() => searching = true);
      List<Map> r = const [];
      try {
        r = await searchValowishUsers(want);
      } catch (_) {}
      if (!mounted || want != q) return;
      setState(() {
        results = r;
        searching = false;
      });
    });
  }

  @override
  void dispose() {
    Online.instance.look(false);
    _deb?.cancel();
    super.dispose();
  }

  Future<void> _send(String u) async {
    try {
      final m = friendAnswer(await vf.send(u), u);
      if (mounted && m != null) toast(context, m);
    } catch (_) {
      if (mounted) toast(context, 'That didn\'t go through. Check your connection and try again.');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([vf, Online.instance]),
        builder: (context, _) {
          final s = AppScope.of(context), sh = shareOf(s.data);
          final shown = switch (tab) { 'incoming' => vf.incoming, 'sent' => vf.sent, 'blocked' => vf.blocked, _ => _here(vf.friends) };
          if (MediaQuery.sizeOf(context).width >= 1000) return _wide(context, sh);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              onChanged: _search,
              // 12.1: paste a VALOWISH link to open it.
              onSubmitted: (v) => openAnyProfileLink(context, v.trim()),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.person_search),
                hintText: 'Search by name or username, or paste a link',
                suffixIcon: searching ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))) : null,
              ),
            ),
            if (sh['on'] == false || sh['byName'] != true) ...[
              const SizedBox(height: 8),
              InkWell(
                onTap: () => showEditProfile(context, tab: 'privacy'),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(sh['on'] == false ? 'Your profile is private, so people can\'t find you in search. Change it' : 'You are hidden from search. Change it', style: VText.b(13, color: VColors.amber, weight: FontWeight.w700))),
              ),
            ],
            if (results != null) ...[
              const SizedBox(height: 14),
              Text('Results', style: VText.d(20, weight: FontWeight.w900)),
              const SizedBox(height: 8),
              if (results!.isEmpty) Muted('Nobody found for "$q".', size: 13),
              for (final r in results!) FriendRow(r, 'search', key: ValueKey('r${r['username']}')),
              if (RegExp(r'^[a-z0-9_.]{3,20}$').hasMatch(q) && !results!.any((r) => r['username'] == q) && !vf.isFriend(q) && !vf.isSent(q))
                Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => _send(q), icon: const Icon(Icons.person_add_alt_1, size: 16), label: Text('Send a request to @$q'))),
            ],
            const SizedBox(height: 14),
            CutTabs(
              tabs: [
                ('friends', 'FRIENDS ${vf.friends.length}'),
                ('incoming', 'INCOMING ${vf.incoming.length}'),
                ('sent', 'SENT ${vf.sent.length}'),
                if (vf.blocked.isNotEmpty || tab == 'blocked') ('blocked', 'BLOCKED ${vf.blocked.length}'),
              ],
              value: tab,
              onChanged: (v) => setState(() => tab = v),
            ),
            const SizedBox(height: 10),
            if (vf.error != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(vf.error!, style: VText.b(13, color: VColors.amber))),
            if (vf.loading && !vf.loaded) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
            if (vf.loaded && shown.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 12),
                child: Text(
                  switch (tab) {
                    'incoming' => 'No requests right now. When someone adds you, they show here and in your notifications.',
                    'sent' => 'Requests you send wait here until they answer.',
                    'blocked' => 'Nobody is blocked.',
                    _ => 'No friends yet. Search for someone above and add them.',
                  },
                  textAlign: TextAlign.center,
                  style: VText.b(14, color: VColors.muted),
                ),
              ),
            for (final m in shown) FriendRow(m, tab, key: ValueKey('$tab${m['username']}')),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(onPressed: vf.loading ? null : () => vf.load(force: true), icon: const Icon(Icons.refresh, size: 16), label: const Text('Refresh')),
            ),
          ]);
        },
      );

  Widget _field() => TextField(
        onChanged: _search,
        onSubmitted: (v) => openAnyProfileLink(context, v.trim()),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.person_search),
          hintText: 'Search by name or username, or paste a link',
          suffixIcon: searching ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))) : null,
        ),
      );

  Widget _cards(List<Map> l, String kind) => LayoutBuilder(builder: (context, c) {
        final per = (c.maxWidth / 370).floor().clamp(1, 6);
        final w = (c.maxWidth - (per - 1) * 12) / per - 0.01;
        return Wrap(spacing: 12, runSpacing: 12, children: [for (final m in l) SizedBox(width: w, child: FriendRow(m, kind, key: ValueKey('t$kind${m['username']}'), tall: true))]);
      });

  /// 42.0: with room, your friends as cards, and beside them what waits for an
  /// answer, so nothing is behind a tab.
  Widget _wide(BuildContext context, Map sh) {
    Widget side(String title, IconData icon, Color color, List<Map> l, String kind, String empty) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Panel(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 9),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(icon, size: 19, color: color),
                const SizedBox(width: 9),
                Expanded(child: Text(title, style: VText.d(19, weight: FontWeight.w900))),
                if (l.isNotEmpty) Text('${l.length}', style: VText.d(19, weight: FontWeight.w900, color: color)),
              ]),
              const SizedBox(height: 9),
              if (l.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(empty, style: VText.b(13, color: VColors.muted))),
              for (final m in l) FriendRow(m, kind, key: ValueKey('s$kind${m['username']}')),
            ]),
          ),
        );
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (results != null) ...[
            DeckTitle('RESULTS', icon: Icons.person_search, color: VColors.gold, sub: results!.isEmpty ? 'Nobody found for "$q"' : '${results!.length} found'),
            if (results!.isNotEmpty) _cards(results!, 'search'),
            if (RegExp(r'^[a-z0-9_.]{3,20}$').hasMatch(q) && !results!.any((r) => r['username'] == q) && !vf.isFriend(q) && !vf.isSent(q))
              Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => _send(q), icon: const Icon(Icons.person_add_alt_1, size: 16), label: Text('Send a request to @$q'))),
            const SizedBox(height: 22),
          ],
          DeckTitle('FRIENDS', icon: Icons.group_outlined, color: VColors.red, sub: '${vf.friends.length} friend${vf.friends.length == 1 ? '' : 's'}${Online.instance.onlineNow == 0 ? '' : ', ${Online.instance.onlineNow} online'}'),
          if (vf.error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(vf.error!, style: VText.b(13, color: VColors.amber))),
          if (vf.loading && !vf.loaded) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (vf.loaded && vf.friends.isEmpty)
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 46, horizontal: 20),
              child: Column(children: [
                const Icon(Icons.group_add_outlined, size: 44, color: VColors.dim),
                const SizedBox(height: 10),
                Text('No friends yet', style: VText.d(23, weight: FontWeight.w900)),
                Text('Search for someone and add them.', style: VText.b(14, color: VColors.muted)),
              ]),
            )
          else
            _cards(_here(vf.friends), 'friends'),
        ]),
      ),
      const SizedBox(width: 18),
      SizedBox(
        width: 372,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _field(),
          if (sh['on'] == false || sh['byName'] != true)
            InkWell(
              onTap: () => showEditProfile(context, tab: 'privacy'),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(sh['on'] == false ? 'Your profile is private, so people can\'t find you in search. Change it' : 'You are hidden from search. Change it', style: VText.b(13, color: VColors.gold))),
            ),
          const SizedBox(height: 14),
          side('Waiting for you', Icons.person_add_alt_1, VColors.green, vf.incoming, 'incoming', 'No requests right now.'),
          side('You asked', Icons.schedule, VColors.gold, vf.sent, 'sent', 'Requests you send wait here until they answer.'),
          if (vf.blocked.isNotEmpty) side('Blocked', Icons.block, VColors.muted, vf.blocked, 'blocked', ''),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(onPressed: vf.loading ? null : () => vf.load(force: true), icon: const Icon(Icons.refresh, size: 16), label: const Text('Refresh')),
          ),
        ]),
      ),
    ]);
  }
}

/// 42.0: someone's friends, on their profile. The ones you share come first.
class FriendsOf extends StatefulWidget {
  const FriendsOf(this.username, {super.key, required this.name, this.me = false});
  final String username, name;
  final bool me;
  @override
  State<FriendsOf> createState() => _FriendsOfState();
}

class _FriendsOfState extends State<FriendsOf> {
  /// Kept a few minutes, so switching tabs doesn't ask again.
  static final Map<String, (DateTime, Map)> _kept = {};
  Map? r;
  bool failed = false;
  String q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Yours are here already, and change with every answer.
    if (widget.me) {
      await VwFriends.instance.load();
      return;
    }
    final k = _kept[widget.username];
    if (k != null && DateTime.now().difference(k.$1).inMinutes < 1) {
      r = k.$2;
      return;
    }
    try {
      final x = asMap(await Supabase.instance.client.rpc('vw_friends_of', params: {'uname': widget.username}));
      _kept[widget.username] = (DateTime.now(), x);
      if (mounted) setState(() => r = x);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget note(IconData i, String t, String b) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 50, horizontal: 20),
          child: Column(children: [
            Icon(i, size: 44, color: VColors.dim),
            const SizedBox(height: 10),
            Text(t, textAlign: TextAlign.center, style: VText.d(23, weight: FontWeight.w900)),
            Text(b, textAlign: TextAlign.center, style: VText.b(14, color: VColors.muted)),
          ]),
        );
    if (widget.me) r = {'friends': VwFriends.instance.friends};
    if (failed) return note(Icons.cloud_off_outlined, 'That didn\'t load', 'Check your connection and open this tab again.');
    if (r == null) return const Padding(padding: EdgeInsets.all(50), child: Center(child: CircularProgressIndicator()));
    if (r!['hidden'] == true) return note(Icons.visibility_off_outlined, 'Friends are hidden', '${widget.name} keeps this to themselves.');
    return ListenableBuilder(
      listenable: VwFriends.instance,
      builder: (context, _) {
        final vf = VwFriends.instance, me = AppScope.of(context).cloud.username.toLowerCase();
        final all = [
          for (final x in widget.me ? vf.friends : asList(r!['friends']))
            if (x is Map) {...x, if (!widget.me && vf.isFriend('${x['username']}')) 'mutual': true},
        ]..sort((a, b) => (b['mutual'] == true ? 1 : 0).compareTo(a['mutual'] == true ? 1 : 0));
        if (all.isEmpty) return note(Icons.group_outlined, 'No friends yet', widget.me ? 'Add people in the Friends tab and they show here.' : '${widget.name} has no friends to show.');
        final both = all.where((x) => x['mutual'] == true).length;
        final l = q.isEmpty ? all : [for (final x in all) if ('${x['name'] ?? ''} ${x['username']}'.toLowerCase().contains(q)) x];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DeckTitle('FRIENDS', icon: Icons.group_outlined, color: VColors.red, sub: '${all.length} friend${all.length == 1 ? '' : 's'}${both > 0 ? ', $both of them yours too' : ''}'),
          if (all.length > 1) ...[
            TextField(onChanged: (v) => setState(() => q = v.trim().toLowerCase()), decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: widget.me ? 'Search your friends' : 'Search their friends')),
            const SizedBox(height: 12),
          ],
          LayoutBuilder(builder: (context, c) {
            final tall = c.maxWidth >= 640, per = tall ? (c.maxWidth / 370).floor().clamp(1, 6) : 1;
            final w = (c.maxWidth - (per - 1) * 12) / per - 0.01;
            return Wrap(spacing: 12, runSpacing: tall ? 12 : 0, children: [
              for (final m in l) SizedBox(width: w, child: FriendRow(m, '${m['username']}'.toLowerCase() == me ? 'self' : 'search', key: ValueKey('of${m['username']}'), tall: tall)),
            ]);
          }),
          if (l.isEmpty) note(Icons.search_off, 'Nobody fits', 'No friend matches "$q".'),
        ]);
      },
    );
  }
}
