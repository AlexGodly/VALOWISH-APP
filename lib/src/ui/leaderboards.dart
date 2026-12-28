// VALOWISH 27.8: premium leaderboards: a podium for the top 3 (the 1st
// crowned), the rest as clean rows, every board as a tab, search for anyone's
// rank, your own rank pinned, and boards kept for a minute so switching is
// instant. Also a collector's ranks on every board.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/level_rank.dart';
import '../data/people.dart' show nameOf;
import '../engine/engine.dart' show fmt;
import 'collectors.dart' show collectorPic;
import 'person.dart';
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';
import 'wishcoin.dart';

SupabaseClient get _db => Supabase.instance.client;

const _gold = VColor(0xFFFFC94D), _silver = VColor(0xFFC9D1D9), _bronze = VColor(0xFFCD7F32);

/// Every board: (id, title, icon, colour). 40.0: level and WishCoins only.
List<(String, String, IconData, Color)> leaderboardList() => [
      ('level', 'Level', Icons.military_tech, const VColor(0xFFB57BFF)),
      ('wishcoins', 'WishCoins', Icons.toll, _gold),
    ];

String boardName(String id) => leaderboardList().where((b) => b.$1 == id).firstOrNull?.$2 ?? id;

final Map<String, (DateTime, List<Map>)> _cache = {};

Future<List<Map>> _top(String board, {bool force = false}) async {
  final c = _cache[board];
  if (!force && c != null && DateTime.now().difference(c.$1) < const Duration(minutes: 1)) return c.$2;
  try {
    final r = await _db.rpc('vw_top_stat', params: {'stat': board});
    final l = [for (final x in (r as List? ?? const [])) if (x is Map) x];
    _cache[board] = (DateTime.now(), l);
    return l;
  } catch (_) {
    return c?.$2 ?? const [];
  }
}

Future<List<Map>> _find(String board, String q) async {
  try {
    final r = await _db.rpc('vw_board_find', params: {'board': board, 'q': q});
    return [for (final x in (r as List? ?? const [])) if (x is Map) x];
  } catch (_) {
    return const [];
  }
}

Future<void> showLeaderboards(BuildContext context, {String board = 'level'}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => LeaderboardsScreen(start: board)));

class LeaderboardsScreen extends StatefulWidget {
  const LeaderboardsScreen({super.key, this.start = 'level'});
  final String start;
  @override
  State<LeaderboardsScreen> createState() => _LeaderboardsScreenState();
}

class _LeaderboardsScreenState extends State<LeaderboardsScreen> {
  late String board = widget.start;
  List<Map>? rows;
  List<Map>? found;
  Map? mine;
  final q = TextEditingController();
  int _req = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    q.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    final n = ++_req;
    final cached = _cache[board];
    setState(() {
      rows = cached?.$2;
      found = null;
      mine = null;
    });
    final l = await _top(board, force: force);
    if (!mounted || n != _req) return;
    setState(() => rows = l);
    final me = AppScope.of(context).cloud.username;
    if (me.isNotEmpty) {
      final f = await _find(board, me);
      if (!mounted || n != _req) return;
      setState(() => mine = f.where((x) => '${x['username']}' == me).firstOrNull);
    }
  }

  Future<void> _search() async {
    final t = q.text.trim();
    if (t.isEmpty) return setState(() => found = null);
    setState(() => found = const []);
    final r = await _find(board, t);
    if (mounted) setState(() => found = r);
  }

  @override
  Widget build(BuildContext context) {
    final boards = leaderboardList();
    final cur = boards.firstWhere((b) => b.$1 == board, orElse: () => boards.first);
    final l = rows;
    final signedIn = AppScope.of(context).cloud.user != null;
    return Scaffold(
      appBar: AppBar(title: const Text('LEADERBOARDS'), actions: [IconButton(tooltip: 'Refresh', onPressed: () => _load(force: true), icon: const Icon(Icons.refresh))]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Boards.
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: VColors.line))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final b in boards)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      avatar: Icon(b.$3, size: 16, color: board == b.$1 ? VColors.black : b.$4),
                      label: Text(b.$2),
                      selected: board == b.$1,
                      selectedColor: b.$4,
                      labelStyle: TextStyle(color: board == b.$1 ? VColors.black : null, fontWeight: FontWeight.w800),
                      onSelected: (_) {
                        board = b.$1;
                        q.clear();
                        _load();
                      },
                    ),
                  ),
              ]),
            ),
          ]),
        ),
        Expanded(
          child: CustomScrollView(slivers: [
            SliverPadding(
              padding: pagePadding(context),
              sliver: SliverToBoxAdapter(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // Header.
                  Row(children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: ShapeDecoration(gradient: LinearGradient(colors: [cur.$4, Color.lerp(cur.$4, VColors.black, 0.5)!]), shape: cutShape(cut: 8)),
                      child: Icon(cur.$3, color: VColors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(cur.$2.toUpperCase(), style: VText.d(26, weight: FontWeight.w900)),
                        Text(board == 'wishcoins' ? 'Most WishCoins right now' : 'Highest level', style: VText.b(12, color: VColors.muted)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  // Search anyone.
                  TextField(
                    controller: q,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.person_search),
                      hintText: 'Search anyone for their rank on this board',
                      isDense: true,
                      suffixIcon: q.text.isEmpty && found == null
                          ? IconButton(icon: const Icon(Icons.arrow_forward), onPressed: _search)
                          : IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(() {
                                q.clear();
                                found = null;
                              }),
                            ),
                    ),
                  ),
                  if (found != null) ...[
                    const SizedBox(height: 10),
                    if (found!.isEmpty) const Muted('Searching… (or nobody by that name is on this board)', size: 12),
                    for (final x in found!) _Row(row: x, rank: (x['rank'] as num?)?.toInt() ?? 0, board: board, total: (x['total'] as num?)?.toInt()),
                  ],
                  if (!signedIn) const Padding(padding: EdgeInsets.only(top: 10), child: Muted('Log in to your VALOWISH account to be on the boards.', size: 12)),
                  const SizedBox(height: 16),
                  if (l == null)
                    const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
                  else if (l.isEmpty)
                    const Padding(padding: EdgeInsets.all(40), child: Center(child: Muted('Nobody is on this board yet.')))
                  else
                    _Podium(rows: l.take(3).toList(), board: board),
                  const SizedBox(height: 14),
                ]),
              ),
            ),
            if (l != null && l.length > 3)
              SliverPadding(
                padding: pagePadding(context, top: 0),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((c, i) => _Row(row: l[i + 3], rank: i + 4, board: board), childCount: l.length - 3),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 90)),
          ]),
        ),
        // Your rank, always in view.
        if (mine != null)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: const BoxDecoration(color: VColors.bg, border: Border(top: BorderSide(color: VColors.line))),
            child: SafeArea(top: false, child: _Row(row: mine!, rank: (mine!['rank'] as num?)?.toInt() ?? 0, board: board, total: (mine!['total'] as num?)?.toInt(), you: true)),
          ),
      ]),
    );
  }
}

EdgeInsets pagePadding(BuildContext context, {double top = 16}) {
  final w = MediaQuery.sizeOf(context).width;
  final side = w > 900 ? (w - 860) / 2 : 16.0;
  return EdgeInsets.fromLTRB(side, top, side, 0);
}

String _score(String board, Object? v) => board == 'level' ? 'LV ${v ?? 0}' : fmt((v as num?) ?? 0);

void _open(BuildContext context, Map row) {
  final u = '${row['username'] ?? ''}';
  if (u.isNotEmpty) openPerson(context, u);
}

/// The top 3: 2nd, 1st (crowned, raised) and 3rd.
class _Podium extends StatelessWidget {
  const _Podium({required this.rows, required this.board});
  final List<Map> rows;
  final String board;
  @override
  Widget build(BuildContext context) {
    final w = math.min(MediaQuery.sizeOf(context).width, 860.0) - 32;
    final col = (w - 16) / 3;
    Widget spot(int i) {
      if (i >= rows.length) return SizedBox(width: col);
      final r = rows[i];
      final c = [_gold, _silver, _bronze][i];
      final first = i == 0;
      final pic = first ? math.min(96.0, col * 0.62) : math.min(74.0, col * 0.5);
      return SizedBox(
        width: col,
        child: GestureDetector(
          onTap: () => _open(context, r),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (first) const Icon(Icons.workspace_premium, color: _gold, size: 34, shadows: [Shadow(color: _gold, blurRadius: 18)]),
            Container(
              decoration: BoxDecoration(boxShadow: [BoxShadow(color: c.withValues(alpha: first ? 0.7 : 0.4), blurRadius: first ? 28 : 16)]),
              child: collectorPic(AppScope.of(context), '${r['pfp'] ?? ''}', size: pic, border: c),
            ),
            const SizedBox(height: 8),
            Text(nameOf(r['username']), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(first ? 17 : 14, weight: FontWeight.w900)),
            if ((r['badges'] as List?)?.isNotEmpty ?? false) Padding(padding: const EdgeInsets.only(top: 3), child: RepaintBoundary(child: VwBadgeRow(data: {'badges': r['badges']}, compact: true))),
            const SizedBox(height: 6),
            // The step.
            Container(
              height: first ? 96 : (i == 1 ? 70 : 54),
              width: double.infinity,
              decoration: ShapeDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.55), c.withValues(alpha: 0.08)]),
                shape: cutShape(cut: 8, side: BorderSide(color: c.withValues(alpha: 0.8))),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('${i + 1}', style: VText.d(first ? 34 : 26, weight: FontWeight.w900, color: c)),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  if (board == 'wishcoins') ...[const WishCoin(size: 14), const SizedBox(width: 3)],
                  Text(_score(board, r['best']), style: VText.b(13, weight: FontWeight.w900)),
                ]),
              ]),
            ),
          ]),
        ),
      );
    }

    return Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [spot(1), const SizedBox(width: 8), spot(0), const SizedBox(width: 8), spot(2)]);
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.row, required this.rank, required this.board, this.total, this.you = false});
  final Map row;
  final int rank;
  final String board;
  final int? total;
  final bool you;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final me = you || '${row['username']}' == s.cloud.username;
    final medal = rank == 1 ? _gold : rank == 2 ? _silver : rank == 3 ? _bronze : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: me ? VColors.red.withValues(alpha: 0.12) : VColors.panel,
        shape: cutShape(cut: 8, side: BorderSide(color: medal ?? (me ? VColors.red : VColors.line))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context, row),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(children: [
              SizedBox(
                width: 44,
                child: Column(children: [
                  Text('#$rank', textAlign: TextAlign.center, style: VText.d(18, weight: FontWeight.w900, color: medal ?? (me ? VColors.red : VColors.muted))),
                  if (total != null) Text('of ${fmt(total!)}', style: VText.b(10, color: VColors.muted)),
                ]),
              ),
              const SizedBox(width: 8),
              collectorPic(s, '${row['pfp'] ?? ''}', size: 40, border: medal ?? VColors.lineHi),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(you ? 'You, ${nameOf(row['username'])}' : nameOf(row['username']), overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)),
                  if ((row['badges'] as List?)?.isNotEmpty ?? false) Padding(padding: const EdgeInsets.only(top: 2), child: RepaintBoundary(child: VwBadgeRow(data: {'badges': row['badges']}, compact: true))),
                ]),
              ),
              if (board == 'wishcoins') ...[const WishCoin(size: 18), const SizedBox(width: 4)],
              Text(_score(board, row['best']), style: VText.d(20, weight: FontWeight.w900, color: medal ?? VColors.text)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A collector's rank on every board they're on.
Future<void> showCollectorRanks(BuildContext context, String uname) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      builder: (c) => FractionallySizedBox(
        heightFactor: 0.8,
        child: FutureBuilder<Object?>(
          future: _db.rpc('vw_collector_ranks', params: {'uname': uname}).catchError((_) => <Object>[]),
          builder: (c, snap) {
            final boards = {for (final b in leaderboardList()) b.$1: b};
            // The server still knows the old game boards: only these two show.
            final l = [for (final x in (snap.data is List ? snap.data as List : const [])) if (x is Map && boards.containsKey('${x['board']}')) x];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 30), children: [
              Row(children: [
                const Icon(Icons.emoji_events, color: _gold, size: 30),
                const SizedBox(width: 10),
                Expanded(child: Text('${nameOf(uname)}\'S PLACES', style: VText.d(22, weight: FontWeight.w900))),
              ]),
              const SizedBox(height: 4),
              const Muted('By level and by WishCoins. Tap one to open the board.', size: 12),
              const SizedBox(height: 14),
              if (snap.connectionState != ConnectionState.done)
                const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
              else if (l.isEmpty)
                const Padding(padding: EdgeInsets.all(30), child: Center(child: Muted('Not on any leaderboard yet.')))
              else
                for (final x in l)
                  Builder(builder: (context) {
                    final b = boards['${x['board']}'];
                    final rank = (x['rank'] as num?)?.toInt() ?? 0;
                    final medal = rank == 1 ? _gold : rank == 2 ? _silver : rank == 3 ? _bronze : null;
                    final color = b?.$4 ?? VColors.red;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: VColors.panel,
                        shape: cutShape(cut: 8, side: BorderSide(color: (medal ?? color).withValues(alpha: 0.6))),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            Navigator.pop(c);
                            showLeaderboards(context, board: '${x['board']}');
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(children: [
                              Icon(b?.$3 ?? Icons.leaderboard, color: color),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(b?.$2 ?? '${x['board']}', style: VText.b(14, weight: FontWeight.w800)),
                                  Text('${_score('${x['board']}', x['best'])}${x['board'] == 'wishcoins' ? ' WishCoins' : ''}', style: VText.b(11, color: VColors.muted)),
                                ]),
                              ),
                              if (rank == 1) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.workspace_premium, color: _gold)),
                              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Text('#$rank', style: VText.d(22, weight: FontWeight.w900, color: medal ?? VColors.text)),
                                Text('of ${fmt((x['total'] as num?) ?? 0)}', style: VText.b(12, color: VColors.muted)),
                              ]),
                            ]),
                          ),
                        ),
                      ),
                    );
                  }),
            ]);
          },
        ),
      ),
    );

/// 40.0: someone's place by level: on profiles and at the top of Minigames.
/// Nothing shows until it's known, or when they aren't ranked.
class LevelPlaceChip extends StatelessWidget {
  const LevelPlaceChip(this.username, {super.key, this.onDark = false});
  final String username;

  /// On a picture, which stays dark on every theme.
  final bool onDark;
  @override
  Widget build(BuildContext context) {
    if (username.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<LevelPlace?>(
      future: LevelRanks.of(username),
      builder: (context, snap) {
        final p = snap.data;
        if (p == null) return const SizedBox.shrink();
        final c = p.rank == 1 ? _gold : p.rank == 2 ? _silver : p.rank == 3 ? _bronze : const VColor(0xFFB57BFF);
        return Material(
          color: onDark ? const Color(0xB3000000) : VColors.black.withValues(alpha: 0.35),
          shape: cutShape(cut: 6, side: BorderSide(color: c.withValues(alpha: 0.85))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showLeaderboards(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(p.rank <= 3 ? Icons.workspace_premium : Icons.leaderboard_outlined, size: 16, color: c),
                const SizedBox(width: 6),
                // 41.0: #1/3, the place bigger than how many there are.
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '#', style: VText.b(13, weight: FontWeight.w800, color: c)),
                    TextSpan(text: fmt(p.rank), style: VText.d(21, weight: FontWeight.w900, color: onDark ? Colors.white : VColors.text)),
                    TextSpan(text: '/${fmt(p.total)}', style: VText.b(12, weight: FontWeight.w700, color: onDark ? Colors.white70 : VColors.muted)),
                  ]),
                  semanticsLabel: 'Number ${fmt(p.rank)} of ${fmt(p.total)} by VALOWISH level',
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}
