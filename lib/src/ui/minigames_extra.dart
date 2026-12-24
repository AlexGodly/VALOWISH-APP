// 14.0: the bigger Minigames modes: Daily five, Quiz Show, Random Skin Picker,
// Taste Sync, the weekly theme and loadout challenge, coins and leaderboards.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/discover_data.dart';
import '../data/json_util.dart';
import '../data/minigames.dart';
import '../engine/engine.dart' show fmt, uid;
import 'collection_actions.dart' show pickItems, addToTierList;
import 'cosmetics.dart';
import 'minigames_screen.dart';
import 'net_image.dart';
import 'skin_cup.dart' show CupPlayScreen, CupState, skinCups;
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';
import 'wishcoin.dart';
import 'vw_badges.dart';

// ---------------------------------------------------------------- leaderboards

/// Sends a score to the leaderboard (only when signed in to VALOWISH).
void submitScore(String game, int score) {
  try {
    if (Supabase.instance.client.auth.currentUser == null || score <= 0) return;
    Supabase.instance.client.rpc('vw_submit_score', params: {'game': game, 'score': score}).catchError((_) => null);
  } catch (_) {}
}

Future<List<Map>> _top(String game) async {
  try {
    final r = game == 'wishcoins' || game == 'level'
        ? await Supabase.instance.client.rpc('vw_top_stat', params: {'stat': game})
        : await Supabase.instance.client.rpc('vw_top_scores', params: {'game': game});
    return [for (final x in (r as List? ?? const [])) if (x is Map) x];
  } catch (_) {
    return const [];
  }
}

Future<void> showLeaderboards(BuildContext context, {String? game}) async {
  var g = game ?? 'wishcoins';
  final signedIn = (() {
    try {
      return Supabase.instance.client.auth.currentUser != null;
    } catch (_) {
      return false;
    }
  })();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: VColors.bg,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => FractionallySizedBox(
        heightFactor: 0.85,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 6), child: Text('LEADERBOARDS', style: VText.d(24, weight: FontWeight.w900))),
          if (!signedIn) const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Muted('Log in to your VALOWISH account to put your best scores on the boards.', size: 12)),
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
              for (final (id, title) in [('wishcoins', 'WishCoins'), ('level', 'Level'), for (final d in kMiniGames) (d.id, d.title)])
                Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(title), selected: g == id, onSelected: (_) => setS(() => g = id))),
            ]),
          ),
          Expanded(
            child: FutureBuilder<List<Map>>(
              key: ValueKey(g),
              future: _top(g),
              builder: (c, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final l = snap.data!;
                if (l.isEmpty) return const Center(child: Muted('No scores yet. Be the first.'));
                return ListView(padding: const EdgeInsets.all(16), children: [
                  for (final (i, x) in l.indexed)
                    _LeaderRow(rank: i + 1, row: x, kind: g),
                ]);
              },
            ),
          ),
        ]),
      ),
    ),
  );
}

/// One leaderboard row: rank, picture (their VALOWISH picture, else their Riot card), name, badges, best.
class _LeaderRow extends StatelessWidget {
  const _LeaderRow({required this.rank, required this.row, this.kind = ''});
  final int rank;
  final Map row;
  /// 'wishcoins', 'level' or a game id.
  final String kind;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.catalog.ensure('playercards');
    final pfp = '${row['pfp'] ?? ''}'.toLowerCase();
    final card = pfp.isEmpty ? null : s.catalog.item('playercards:$pfp');
    final img = card == null ? '' : (card.small.isNotEmpty ? card.small : card.icon);
    final medal = rank == 1 ? VColors.gold : rank == 2 ? const Color(0xFFC9D1D9) : rank == 3 ? const Color(0xFFCD7F32) : null;
    final me = '${row['username']}' == s.cloud.username;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: ShapeDecoration(
        color: me ? VColors.red.withValues(alpha: 0.12) : VColors.panel,
        shape: cutShape(cut: 8, side: BorderSide(color: medal ?? (me ? VColors.red : VColors.line))),
      ),
      child: Row(children: [
        SizedBox(width: 30, child: Text('$rank', textAlign: TextAlign.center, style: VText.d(20, weight: FontWeight.w900, color: medal ?? VColors.muted))),
        const SizedBox(width: 6),
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(border: Border.all(color: medal ?? VColors.lineHi, width: 1.5)),
          child: img.isEmpty ? const Icon(Icons.person, color: VColors.muted) : webImage(img, fit: BoxFit.cover),
        ),
        const SizedBox(width: 10),
        Expanded(child: Row(children: [
          Flexible(child: Text('@${row['username'] ?? '?'}', overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800))),
          if (asList(row['badges']).isNotEmpty) ...[const SizedBox(width: 6), VwBadgeRow(data: {'badges': row['badges']}, compact: true)],
        ])),
        if (kind == 'wishcoins') ...[const WishCoin(size: 20), const SizedBox(width: 4)],
        if (kind == 'level') Text('LVL ', style: VText.m(9, color: medal ?? VColors.muted)),
        Text(kind == 'wishcoins' ? fmt((row['best'] as num?) ?? 0) : '${row['best']}', style: VText.d(22, weight: FontWeight.w900, color: medal ?? VColors.text)),
      ]),
    );
  }
}

Future<void> showCoinLog(BuildContext context, MiniStats st) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      builder: (c) => FractionallySizedBox(
        heightFactor: 0.8,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            const WishCoin(size: 30),
            const SizedBox(width: 10),
            Expanded(child: Text(wishCoins(st.coins).toUpperCase(), style: VText.d(24, weight: FontWeight.w900))),
          ]),
          const SizedBox(height: 4),
          Text('Earned ${fmt(st.earned)} · spent ${fmt(st.spent)} all time', style: VText.m(9)),
          const Muted('Just for fun: WishCoins have no real value and unlock nothing in VALORANT.', size: 12),
          const SizedBox(height: 8),
          if (st.coinLog.isEmpty) const Muted('Play a minigame or check in to earn your first WishCoins.'),
          for (final x in st.coinLog)
            Builder(builder: (context) {
              final n = (x['n'] as num?)?.toInt() ?? 0;
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: n < 0 ? const Icon(Icons.shopping_bag_outlined, color: VColors.red) : const WishCoin(size: 24),
                title: Text('${x['why']}'),
                subtitle: Text(DateTime.tryParse('${x['at']}')?.toLocal().toString().substring(0, 16) ?? ''),
                trailing: Text('${n < 0 ? '−' : '+'}${fmt(n.abs())}', style: VText.b(14, weight: FontWeight.w800, color: n < 0 ? VColors.red : VColors.gold)),
              );
            }),
        ]),
      ),
    );

// ---------------------------------------------------------------- Daily five

class DailyFive extends StatefulWidget {
  const DailyFive({super.key});
  @override
  State<DailyFive> createState() => _DailyFiveState();
}

class _DailyFiveState extends State<DailyFive> {
  List<MiniQ>? qs;
  final List<int> picks = [];
  int i = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _build());
  }

  void _build() {
    final s = AppScope.of(context);
    ensureMiniData(s);
    final r = seededFor('daily-${MiniStats.today()}');
    final out = <MiniQ>[];
    var tries = 0;
    while (out.length < 5 && tries < 60) {
      tries++;
      final q = kQuestionMakers[r.nextInt(kQuestionMakers.length)](s, r);
      if (q != null) out.add(q);
    }
    if (out.length < 5) {
      Future.delayed(const Duration(milliseconds: 800), () {
        if (mounted) _build();
      });
      return;
    }
    final saved = MiniStats(s.data).part('daily');
    setState(() {
      qs = out;
      if (saved['day'] == MiniStats.today()) {
        picks.addAll([for (final x in asList(saved['picks'])) (x as num).toInt()]);
        i = 5;
      }
    });
  }

  void _pick(int k) {
    if (picks.length > i) return;
    setState(() => picks.add(k));
  }

  void _finish() {
    final s = AppScope.of(context);
    final right = [for (var k = 0; k < 5; k++) picks[k] == qs![k].answer].where((x) => x).length;
    final st = MiniStats(s.data);
    st.putPart('daily', {'day': MiniStats.today(), 'score': right, 'picks': picks});
    st.record('daily', score: right * 2, right: right, total: 5, title: 'Daily five');
    setState(() => i = 5);
  }

  @override
  Widget build(BuildContext context) {
    final l = qs;
    return Scaffold(
      appBar: AppBar(title: Text('DAILY FIVE · ${MiniStats.today()}')),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : i >= 5
              ? ListView(padding: const EdgeInsets.all(16), children: [
                  Text('${[for (var k = 0; k < 5; k++) picks[k] == l[k].answer].where((x) => x).length} / 5', textAlign: TextAlign.center, style: VText.d(48, weight: FontWeight.w900, color: VColors.gold)),
                  const Center(child: Muted('Come back tomorrow for five new questions.')),
                  const SizedBox(height: 16),
                  Text('REVIEW', style: VText.m(10)),
                  for (var k = 0; k < 5; k++)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Panel(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Icon(picks[k] == l[k].answer ? Icons.check_circle : Icons.cancel, color: picks[k] == l[k].answer ? VColors.green : VColors.red),
                            const SizedBox(width: 8),
                            Expanded(child: Text('${k + 1}. ${l[k].title}', style: VText.b(14, weight: FontWeight.w800))),
                          ]),
                          const SizedBox(height: 4),
                          Text('Answer: ${l[k].options[l[k].answer].label}${picks[k] == l[k].answer ? '' : ' · you said ${l[k].options[picks[k]].label}'}', style: VText.b(13)),
                          if (l[k].explain.isNotEmpty) Text(l[k].explain, style: VText.b(12, color: VColors.muted)),
                        ]),
                      ),
                    ),
                ])
              : ListView(padding: const EdgeInsets.all(16), children: [
                  Row(children: [for (var k = 0; k < 5; k++) Expanded(child: Container(height: 6, margin: const EdgeInsets.symmetric(horizontal: 2), color: k < picks.length ? (picks[k] == l[k].answer ? VColors.green : VColors.red) : k == i ? VColors.red.withValues(alpha: 0.4) : VColors.line))]),
                  const SizedBox(height: 14),
                  Text('${i + 1}. ${l[i].title}', textAlign: TextAlign.center, style: VText.d(22, weight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  Center(child: l[i].pixel.isNotEmpty ? SizedBox(width: 140, height: 140, child: ClipOval(child: webImage(l[i].pixel, fit: BoxFit.cover))) : l[i].prompt),
                  const SizedBox(height: 14),
                  for (var k = 0; k < l[i].options.length && k < 8; k++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.all(14),
                          side: BorderSide(color: picks.length > i ? (k == l[i].answer ? VColors.green : k == picks[i] ? VColors.red : VColors.line) : VColors.line, width: 2),
                        ),
                        onPressed: () => _pick(k),
                        child: Text(l[i].options[k].label),
                      ),
                    ),
                  if (picks.length > i) ...[
                    if (l[i].explain.isNotEmpty) Text(l[i].explain, textAlign: TextAlign.center, style: VText.b(13, color: VColors.muted)),
                    const SizedBox(height: 10),
                    FilledButton(onPressed: () => i == 4 ? _finish() : setState(() => i++), child: Text(i == 4 ? 'SEE MY SCORE' : 'NEXT')),
                  ],
                ]),
    );
  }
}

// ---------------------------------------------------------------- Quiz Show

class _Quiz {
  _Quiz(this.answer, this.topic, this.clues, this.image);
  final String answer, topic, image;
  final List<String> clues;
}

List<_Quiz> _quizPool(AppScope s) {
  final dd = DiscoverData.instance;
  final out = <_Quiz>[];
  for (final a in dd.agents) {
    out.add(_Quiz(a.name, 'Agent', [
      'An agent whose name starts with "${a.name[0]}"',
      'Role: ${a.role}',
      if (a.abilities.length >= 2) 'Abilities include ${a.abilities.take(2).map((x) => x.name).join(' and ')}',
    ], a.portrait.isNotEmpty ? a.portrait : a.icon));
    for (final b in a.abilities) {
      if (b.name.isEmpty) continue;
      out.add(_Quiz(b.name, 'Ability', [
        'An ability starting with "${b.name[0]}"',
        'It belongs to ${a.name} (${b.slot})',
        if (b.description.isNotEmpty) b.description.replaceAll(b.name, '___').split('.').first,
      ], b.icon));
    }
  }
  for (final m in dd.maps.where((m) => m.sites.isNotEmpty)) {
    final calls = [for (final c in m.callouts) c.region]..shuffle();
    out.add(_Quiz(m.name, 'Map', [
      'A map starting with "${m.name[0]}"',
      'Sites: ${m.sites}',
      if (calls.length >= 3) 'Callouts include ${calls.take(3).join(', ')}',
    ], m.splash));
  }
  for (final w in dd.weapons.where((w) => w.category != 'Melee')) {
    out.add(_Quiz(w.name, 'Weapon', [
      'A weapon starting with "${w.name[0]}"',
      '${w.category} · ${w.cost > 0 ? '${fmt(w.cost)} credits' : 'free'}',
      'Fire rate ${w.fireRate.toStringAsFixed(2)}/s · magazine ${w.magazine} · reload ${w.reload}s',
    ], w.icon));
  }
  return out;
}

class QuizShow extends StatefulWidget {
  const QuizShow({super.key});
  @override
  State<QuizShow> createState() => _QuizShowState();
}

class _QuizShowState extends State<QuizShow> {
  String topic = 'Mix';
  _Quiz? q;
  int hints = 1;
  bool done = false, right = false, typos = true, excludeSeen = true, showImage = false;
  final c = TextEditingController();
  final r = math.Random();

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _next(AppScope s) {
    final st = MiniStats(s.data).part('quiz');
    final seen = {for (final x in asList(st['seen'])) '$x'};
    var pool = _quizPool(s).where((x) => topic == 'Mix' || x.topic == topic).toList();
    if (excludeSeen) {
      final fresh = pool.where((x) => !seen.contains(x.answer)).toList();
      if (fresh.isNotEmpty) pool = fresh;
    }
    if (pool.isEmpty) return;
    setState(() {
      q = pool[r.nextInt(pool.length)];
      hints = 1;
      done = false;
      right = false;
      showImage = false;
      c.clear();
    });
  }

  void _check(AppScope s, {bool giveUp = false}) {
    final cur = q;
    if (cur == null || done) return;
    final ok = !giveUp && answerMatches(c.text, cur.answer, typos: typos);
    final ms = MiniStats(s.data);
    final st = ms.part('quiz');
    final streak = ok ? ((st['streak'] as num?) ?? 0) + 1 : 0;
    ms.putPart('quiz', {
      ...st,
      'solved': ((st['solved'] as num?) ?? 0) + (ok ? 1 : 0),
      'asked': ((st['asked'] as num?) ?? 0) + 1,
      'streak': streak,
      'bestStreak': math.max((st['bestStreak'] as num?)?.toInt() ?? 0, streak.toInt()),
      'seen': {...asList(st['seen']).map((x) => '$x'), cur.answer}.toList().reversed.take(300).toList(),
    });
    if (ok) ms.record('quiz', score: math.max(1, 4 - hints), right: 1, total: 1, title: 'Quiz Show');
    setState(() {
      done = true;
      right = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      ensureMiniData(s);
      final st = MiniStats(s.data).part('quiz');
      final solved = (st['solved'] as num?)?.toInt() ?? 0, asked = (st['asked'] as num?)?.toInt() ?? 0;
      final cur = q;
      return Scaffold(
        appBar: AppBar(title: const Text('QUIZ SHOW'), actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.tune),
            onSelected: (v) => setState(() => v == 'typos' ? typos = !typos : excludeSeen = !excludeSeen),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: 'typos', checked: typos, child: const Text('Allow small typos')),
              CheckedPopupMenuItem(value: 'seen', checked: excludeSeen, child: const Text('Skip questions I\'ve seen')),
            ],
          ),
        ]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Panel(
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(quizRank(solved).toUpperCase(), style: VText.d(20, weight: FontWeight.w900, color: VColors.violet)),
                Text('$solved solved · $asked asked', style: VText.m(9)),
              ])),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${st['streak'] ?? 0} in a row', style: VText.b(13, weight: FontWeight.w800)),
                Text('best ${st['bestStreak'] ?? 0}', style: VText.m(9)),
              ]),
            ]),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 6, children: [
            for (final t in const ['Mix', 'Agent', 'Ability', 'Map', 'Weapon'])
              ChoiceChip(label: Text(t == 'Mix' ? 'Mix all' : t), selected: topic == t, onSelected: (_) => setState(() {
                    topic = t;
                    q = null;
                  })),
          ]),
          const SizedBox(height: 14),
          if (cur == null)
            FilledButton.icon(onPressed: () => _next(s), icon: const Icon(Icons.play_arrow), label: const Text('START'))
          else ...[
            Text('${cur.topic.toUpperCase()} · CLUES', style: VText.m(10)),
            for (final cl in cur.clues.take(done ? cur.clues.length : hints))
              Padding(padding: const EdgeInsets.only(top: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Icon(Icons.lightbulb_outline, size: 18, color: VColors.gold), const SizedBox(width: 6), Expanded(child: Text(cl, style: VText.b(15)))])),
            if (showImage || done) Padding(padding: const EdgeInsets.only(top: 10), child: SizedBox(height: 120, child: webImage(cur.image, fit: BoxFit.contain))),
            const SizedBox(height: 12),
            TextField(
              controller: c,
              enabled: !done,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _check(s),
              decoration: const InputDecoration(hintText: 'Type your answer'),
            ),
            const SizedBox(height: 8),
            if (!done)
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton(onPressed: () => _check(s), child: const Text('CHECK ANSWER')),
                OutlinedButton(onPressed: hints < cur.clues.length ? () => setState(() => hints++) : null, child: Text('HINT (${cur.clues.length - hints} LEFT)')),
                OutlinedButton(onPressed: () => setState(() => showImage = true), child: const Text('VIEW IMAGE')),
                TextButton(onPressed: () => _check(s, giveUp: true), child: const Text('I DON\'T KNOW')),
              ])
            else ...[
              Text(right ? 'Correct!' : 'Not quite, the answer is ${cur.answer}', style: VText.d(22, weight: FontWeight.w900, color: right ? VColors.green : VColors.amber)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                FilledButton(onPressed: () => _next(s), child: const Text('NEXT QUESTION')),
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: 'VALOWISH Quiz Show (${cur.topic}):\n${cur.clues.map((x) => '• $x').join('\n')}\nCan you guess it?'));
                    toast(context, 'Question copied. Send it to a friend.');
                  },
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: const Text('SHARE QUESTION'),
                ),
              ]),
            ],
          ],
        ]),
      );
    });
  }
}

// ---------------------------------------------------------------- Random Skin Picker

class SkinPicker extends StatefulWidget {
  const SkinPicker({super.key});
  @override
  State<SkinPicker> createState() => _SkinPickerState();
}

class _SkinPickerState extends State<SkinPicker> {
  static const eds = ['Select', 'Deluxe', 'Premium', 'Exclusive', 'Ultra', ''];
  final Set<String> editions = {...eds};
  Set<String>? weapons;
  bool ownedOnly = false, wishOnly = false, skipStandard = true, spinning = false;
  List<Item> reel = [];
  Item? result;
  final scroll = ScrollController();
  final r = math.Random();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  List<Item> _pool(AppScope s) => s.catalog.kind('skins').where((x) {
        if (!x.known || x.icon.isEmpty || x.weapon.isEmpty) return false;
        if (skipStandard && x.isDefault) return false;
        if (!editions.contains(x.edition)) return false;
        if (weapons != null && !weapons!.contains(x.weapon)) return false;
        if (ownedOnly && !s.data.owns(x.id)) return false;
        if (wishOnly && !s.data.wishlist.contains(x.id)) return false;
        return true;
      }).toList();

  Future<void> _spin(AppScope s) async {
    final pool = _pool(s);
    if (pool.isEmpty) {
      toast(context, 'No skins match these filters');
      return;
    }
    final win = pool[r.nextInt(pool.length)];
    setState(() {
      reel = [for (var i = 0; i < 40; i++) pool[r.nextInt(pool.length)], win, for (var i = 0; i < 3; i++) pool[r.nextInt(pool.length)]];
      result = null;
      spinning = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!scroll.hasClients) return;
    scroll.jumpTo(0);
    final w = context.size?.width ?? 400;
    const tile = 150.0;
    await scroll.animateTo(40 * tile - (w - 32) / 2 + tile / 2, duration: const Duration(milliseconds: 3200), curve: Curves.easeOutQuart);
    if (mounted) setState(() {
      result = win;
      spinning = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure('skins');
      final allWeapons = {for (final x in s.catalog.kind('skins')) if (x.weapon.isNotEmpty) x.weapon}.toList()..sort();
      final res = result;
      return Scaffold(
        appBar: AppBar(title: const Text('RANDOM SKIN PICKER')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          SizedBox(
            height: 170,
            child: Stack(children: [
              ListView.builder(
                controller: scroll,
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: reel.isEmpty ? 6 : reel.length,
                itemBuilder: (c, i) => Container(
                  width: 142,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  padding: const EdgeInsets.all(8),
                  decoration: ShapeDecoration(color: reel.isEmpty ? VColors.panel : itemColor(reel[i]).withValues(alpha: 0.18), shape: cutShape(cut: 8, side: BorderSide(color: reel.isEmpty ? VColors.line : itemColor(reel[i])))),
                  child: reel.isEmpty ? const Icon(Icons.help_outline, color: VColors.muted) : Column(children: [Expanded(child: Art(reel[i], height: 80)), Text(reel[i].name, maxLines: 2, textAlign: TextAlign.center, style: VText.b(11, weight: FontWeight.w700))]),
                ),
              ),
              Center(child: Container(width: 3, color: VColors.gold)),
            ]),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
            onPressed: spinning ? null : () => _spin(s),
            icon: const Icon(Icons.casino_outlined),
            label: Text(res == null ? 'SPIN' : 'SPIN AGAIN'),
          ),
          Center(child: Muted('${_pool(s).length} skins in the reel', size: 11)),
          if (res != null) ...[
            const SizedBox(height: 14),
            Panel(
              accent: itemColor(res),
              child: Column(children: [
                SizedBox(height: 120, child: Art(res, height: 120)),
                Text(res.name, textAlign: TextAlign.center, style: VText.d(26, weight: FontWeight.w900)),
                Text([if (res.edition.isNotEmpty) '${res.edition} Edition', if (priceOf(s.data, res) != null) '${fmt(priceOf(s.data, res)!)} VP'].join(' · '), style: VText.b(13, color: VColors.muted)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                  OutlinedButton.icon(onPressed: () => s.data.toggle('wishlist', res.id), icon: Icon(s.data.wishlist.contains(res.id) ? Icons.favorite : Icons.favorite_border, size: 18), label: Text(s.data.wishlist.contains(res.id) ? 'IN WISHLIST' : 'ADD TO WISHLIST')),
                  OutlinedButton.icon(onPressed: () => addToTierList(context, [res.id]), icon: const Icon(Icons.leaderboard_outlined, size: 18), label: const Text('ADD TO TIER LIST')),
                  OutlinedButton.icon(onPressed: () => openSkin(context, res.id), icon: const Icon(Icons.info_outline, size: 18), label: const Text('DETAILS')),
                ]),
              ]),
            ),
          ],
          const SizedBox(height: 16),
          Text('EDITIONS', style: VText.m(10)),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in eds) FilterChip(label: Text(e.isEmpty ? 'No edition' : e), selected: editions.contains(e), onSelected: (v) => setState(() => v ? editions.add(e) : editions.remove(e))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Text('WEAPONS', style: VText.m(10)),
            const Spacer(),
            TextButton(onPressed: () => setState(() => weapons = null), child: const Text('SELECT ALL')),
            TextButton(onPressed: () => setState(() => weapons = {}), child: const Text('CLEAR ALL')),
          ]),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final w in allWeapons)
              FilterChip(label: Text(w), selected: weapons == null || weapons!.contains(w), onSelected: (v) => setState(() {
                    weapons ??= {...allWeapons};
                    v ? weapons!.add(w) : weapons!.remove(w);
                  })),
          ]),
          const SizedBox(height: 6),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: ownedOnly, onChanged: (v) => setState(() => ownedOnly = v), title: const Text('Only skins I own')),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: wishOnly, onChanged: (v) => setState(() => wishOnly = v), title: const Text('Only my wishlist')),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: skipStandard, onChanged: (v) => setState(() => skipStandard = v), title: const Text('Skip Standard skins')),
        ]),
      );
    });
  }
}

// ---------------------------------------------------------------- Taste Sync

const kTasteLinkBase = 'https://alexgodly.github.io/VALOWISH/app/?taste=';

String tasteCode(Map<String, dynamic> t) => 'VWS1.${base64Url.encode(utf8.encode(jsonEncode(t))).replaceAll('=', '')}';
Map<String, dynamic>? readTaste(String text) {
  var t = text.trim();
  final m = RegExp(r'taste=([A-Za-z0-9._\-]+)').firstMatch(t);
  if (m != null) t = m[1]!;
  if (!t.startsWith('VWS1.')) return null;
  try {
    var b = t.substring(5);
    while (b.length % 4 != 0) {
      b += '=';
    }
    final j = asMap(jsonDecode(utf8.decode(base64Url.decode(b))));
    return asList(j['q']).isEmpty ? null : Map<String, dynamic>.from(j);
  } catch (_) {
    return null;
  }
}

void openTasteFromStartLink(BuildContext context) {
  if (!kIsWeb) return;
  final code = Uri.base.queryParameters['taste'];
  if (code == null || code.isEmpty) return;
  final t = readTaste('VWS1.${code.startsWith('VWS1.') ? code.substring(5) : code}') ?? readTaste(code);
  if (t != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => TastePlay(taste: t, friend: true)));
}

class TasteSync extends StatelessWidget {
  const TasteSync({super.key});
  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final recent = [for (final x in asList(MiniStats(s.data).part('taste')['recent'])) if (x is Map) Map<String, dynamic>.from(x)];
      return Scaffold(
        appBar: AppBar(title: const Text('TASTE SYNC')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Muted('Pick between two options a few times, then send the link. Your friend picks the same pairs and you both see how much your tastes match. The link holds everything: no account, never expires.', size: 12),
          const SizedBox(height: 12),
          for (final (k, label, icon) in const [('skins', 'Skins', Icons.style_outlined), ('sprays', 'Sprays', Icons.format_paint_outlined), ('playercards', 'Player cards', Icons.badge_outlined), ('custom', 'Make your own', Icons.edit_note)])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                padding: EdgeInsets.zero,
                child: ListTile(leading: Icon(icon, color: VColors.green), title: Text(label, style: VText.b(15, weight: FontWeight.w800)), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TasteCreate(kind: k)))),
              ),
            ),
          OutlinedButton.icon(
            onPressed: () async {
              final t = await askText(context, title: 'OPEN A COMPARISON', hint: 'Paste the link or code');
              if (t == null || !context.mounted) return;
              final j = readTaste(t);
              if (j == null) return toast(context, 'That isn\'t a Taste Sync link');
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => TastePlay(taste: j, friend: true)));
            },
            icon: const Icon(Icons.download),
            label: const Text('OPEN A FRIEND\'S LINK'),
          ),
          if (recent.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('RECENT COMPARISONS', style: VText.m(10)),
            for (final x in recent)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.compare_arrows),
                title: Text('${x['t']}'),
                subtitle: Text(x['match'] == null ? 'Made by you · waiting for your friend' : '${x['match']}% match with ${x['with'] ?? 'a friend'}'),
                trailing: IconButton(
                  tooltip: 'Copy link',
                  icon: const Icon(Icons.link),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: '$kTasteLinkBase${tasteCode(Map<String, dynamic>.from(asMap(x['code'])))}'));
                    toast(context, 'Link copied');
                  },
                ),
              ),
          ],
        ]),
      );
    });
  }
}

class TasteCreate extends StatefulWidget {
  const TasteCreate({super.key, required this.kind});
  final String kind;
  @override
  State<TasteCreate> createState() => _TasteCreateState();
}

class _TasteCreateState extends State<TasteCreate> {
  final title = TextEditingController(), name = TextEditingController();
  int count = 5;
  final List<Map<String, dynamic>> custom = [];

  @override
  void dispose() {
    title.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> _addCustom() async {
    final type = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final (k, l) in const [('text', 'Text'), ('skins', 'Skin'), ('sprays', 'Spray'), ('playercards', 'Card')]) ListTile(title: Text(l), onTap: () => Navigator.pop(c, k)),
      ])),
    );
    if (type == null || !mounted) return;
    if (type == 'text') {
      final a = await askText(context, title: 'OPTION A');
      if (a == null || !mounted) return;
      final b = await askText(context, title: 'OPTION B');
      if (b == null) return;
      setState(() => custom.add({'y': 'text', 'a': a.trim(), 'b': b.trim()}));
    } else {
      final ids = await pickItems(context, title: 'PICK TWO', kinds: [type], max: 2);
      if (ids == null || ids.length < 2) return;
      setState(() => custom.add({'y': type, 'a': ids[0], 'b': ids[1]}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.catalog.ensure(widget.kind == 'custom' ? 'skins' : widget.kind);
    return Scaffold(
      appBar: AppBar(title: Text(widget.kind == 'custom' ? 'MAKE YOUR OWN' : 'NEW COMPARISON')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: title, maxLength: 50, decoration: const InputDecoration(labelText: 'Title', hintText: 'e.g. Which Vandal would you pick?')),
        TextField(controller: name, maxLength: 24, decoration: const InputDecoration(labelText: 'Your name')),
        if (widget.kind != 'custom') ...[
          const Text('Number of pairs'),
          Wrap(spacing: 6, children: [for (final n in const [5, 10, 15]) ChoiceChip(label: Text('$n'), selected: count == n, onSelected: (_) => setState(() => count = n))]),
        ] else ...[
          Row(children: [Text('${custom.length} / 15 questions', style: VText.b(14, weight: FontWeight.w800)), const Spacer(), TextButton.icon(onPressed: custom.length >= 15 ? null : _addCustom, icon: const Icon(Icons.add), label: const Text('ADD'))]),
          for (final (i, q) in custom.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(q['y'] == 'text' ? '${q['a']} vs ${q['b']}' : '${s.catalog.item('${q['a']}').name} vs ${s.catalog.item('${q['b']}').name}'),
              trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => custom.removeAt(i))),
            ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () {
            List<Map<String, dynamic>> qs;
            if (widget.kind == 'custom') {
              if (custom.isEmpty) return toast(context, 'Add at least one question');
              qs = custom;
            } else {
              final pool = s.catalog.kind(widget.kind).where((x) => x.known && x.icon.isNotEmpty && !x.isDefault).toList()..shuffle();
              if (pool.length < count * 2) return toast(context, 'Still loading, try again in a moment');
              qs = [for (var i = 0; i < count; i++) {'y': widget.kind, 'a': pool[i * 2].id, 'b': pool[i * 2 + 1].id}];
            }
            final t = {'v': 1, 't': title.text.trim().isEmpty ? 'Taste Sync' : title.text.trim(), 'n': name.text.trim().isEmpty ? 'A friend' : name.text.trim(), 'q': qs};
            Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => TastePlay(taste: t)));
          },
          child: const Text('START CHOOSING'),
        ),
      ]),
    );
  }
}

class TastePlay extends StatefulWidget {
  const TastePlay({super.key, required this.taste, this.friend = false});
  final Map<String, dynamic> taste;
  /// Answering someone else's link (the creator's picks are inside it).
  final bool friend;
  @override
  State<TastePlay> createState() => _TastePlayState();
}

class _TastePlayState extends State<TastePlay> {
  final List<int> picks = [];

  List<Map> get qs => [for (final x in asList(widget.taste['q'])) if (x is Map) x];

  void _save(AppScope s, Map<String, dynamic>? code, int? match) {
    final ms = MiniStats(s.data);
    final p = ms.part('taste');
    final recent = [for (final x in asList(p['recent'])) if (x is Map) x];
    ms.putPart('taste', {
      ...p,
      'recent': [
        {'id': uid(), 't': widget.taste['t'], 'with': widget.friend ? widget.taste['n'] : null, 'match': match, 'code': code},
        ...recent,
      ].take(30).toList(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    for (final k in {for (final q in qs) '${q['y']}'}) {
      if (k != 'text') s.catalog.ensure(k);
    }
    final done = picks.length >= qs.length;
    final theirs = [for (final x in asList(widget.taste['p'])) (x as num).toInt()];
    Widget side(Map q, String which) {
      final v = '${q[which]}';
      if (q['y'] == 'text') return Center(child: Text(v, textAlign: TextAlign.center, style: VText.d(22, weight: FontWeight.w900)));
      final it = s.catalog.item(v);
      return Column(children: [Expanded(child: Art(it, height: 110)), Text(it.name, textAlign: TextAlign.center, maxLines: 2, style: VText.b(13, weight: FontWeight.w800))]);
    }

    return Scaffold(
      appBar: AppBar(title: Text('${widget.taste['t']}')),
      body: done
          ? _result(s, theirs)
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (widget.friend) Muted('${widget.taste['n']} made this. Pick yours, then see how much you match.', size: 12),
              const SizedBox(height: 8),
              Text('${picks.length + 1} / ${qs.length}', textAlign: TextAlign.center, style: VText.m(11)),
              ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: picks.length / qs.length, minHeight: 5, backgroundColor: VColors.line, color: VColors.green)),
              const SizedBox(height: 14),
              SizedBox(
                height: 260,
                child: Row(children: [
                  for (final (i, w) in const [(0, 'a'), (1, 'b')]) ...[
                    if (i == 1) const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Center(child: Text('OR', style: TextStyle(fontWeight: FontWeight.w900)))),
                    Expanded(
                      child: Material(
                        color: VColors.panel,
                        shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
                        child: InkWell(onTap: () => setState(() => picks.add(i)), child: Padding(padding: const EdgeInsets.all(10), child: side(qs[picks.length], w))),
                      ),
                    ),
                  ],
                ]),
              ),
              if (picks.isNotEmpty) TextButton.icon(onPressed: () => setState(picks.removeLast), icon: const Icon(Icons.undo), label: const Text('UNDO')),
            ]),
    );
  }

  Widget _result(AppScope s, List<int> theirs) {
    if (!widget.friend) {
      final code = {...widget.taste, 'p': picks};
      final link = '$kTasteLinkBase${tasteCode(code)}';
      return ListView(padding: const EdgeInsets.all(16), children: [
        const Icon(Icons.check_circle, color: VColors.green, size: 56),
        Text('Your picks are in the link', textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        const Muted('Send it to a friend. They pick the same pairs and see your match.', size: 12),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: link));
            _save(s, code, null);
            toast(context, 'Link copied');
          },
          icon: const Icon(Icons.link),
          label: const Text('COPY LINK'),
        ),
      ]);
    }
    var same = 0;
    for (var i = 0; i < picks.length && i < theirs.length; i++) {
      if (picks[i] == theirs[i]) same++;
    }
    final match = theirs.isEmpty ? 0 : (same * 100 / math.min(picks.length, theirs.length)).round();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_saved) {
        _saved = true;
        _save(s, null, match);
      }
    });
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('$match%', textAlign: TextAlign.center, style: VText.d(56, weight: FontWeight.w900, color: match >= 70 ? VColors.green : match >= 40 ? VColors.amber : VColors.red)),
      Text('match with ${widget.taste['n']}', textAlign: TextAlign.center, style: VText.b(15, color: VColors.muted)),
      const SizedBox(height: 14),
      Text('YOU AGREE ON', style: VText.m(10)),
      for (var i = 0; i < picks.length && i < theirs.length; i++)
        if (picks[i] == theirs[i])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.favorite, color: VColors.green),
            title: Text(qs[i]['y'] == 'text' ? '${qs[i][picks[i] == 0 ? 'a' : 'b']}' : s.catalog.item('${qs[i][picks[i] == 0 ? 'a' : 'b']}').name),
          ),
    ]);
  }

  bool _saved = false;
}

// ---------------------------------------------------------------- weekly

String weekKey([DateTime? at]) {
  final t = (at ?? DateTime.now()).toUtc();
  final thursday = t.add(Duration(days: 4 - (t.weekday)));
  final first = DateTime.utc(thursday.year, 1, 1);
  final week = ((thursday.difference(first).inDays) / 7).floor() + 1;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

const _themes = [
  ('Favorite Vandal skin', 'skins', 'Vandal'),
  ('Favorite Phantom skin', 'skins', 'Phantom'),
  ('Favorite Sheriff skin', 'skins', 'Sheriff'),
  ('Favorite knife', 'skins', 'Melee'),
  ('Favorite Operator skin', 'skins', 'Operator'),
  ('Favorite Classic skin', 'skins', 'Classic'),
  ('Favorite spray', 'sprays', ''),
  ('Favorite player card', 'playercards', ''),
  ('Favorite gun buddy', 'buddies', ''),
  ('Favorite Ghost skin', 'skins', 'Ghost'),
];

const _styles = [
  ('A touch of white', 10000, 'Sheriff'),
  ('Dark and moody', 12000, 'Vandal'),
  ('Full rainbow', 15000, 'Phantom'),
  ('Budget king', 6000, 'Classic'),
  ('Anime night', 14000, 'Operator'),
  ('All gold everything', 16000, 'Melee'),
  ('Neon city', 11000, 'Spectre'),
  ('Nature walk', 9000, 'Ghost'),
];

class WeeklyCards extends StatelessWidget {
  const WeeklyCards({super.key, required this.stats});
  final MiniStats stats;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final wk = weekKey();
    final r = seededFor('week-$wk');
    final theme = _themes[r.nextInt(_themes.length)];
    final style = _styles[seededFor('style-$wk').nextInt(_styles.length)];
    final cups = skinCups(s.data).where((c) => c['weekly'] == wk).toList();
    final done = cups.where((c) => CupState(c).finished).toList();
    Widget card(IconData i, String eyebrow, String title, String sub, Color c, VoidCallback onTap) => Expanded(
          child: Material(
            color: VColors.panel,
            shape: cutShape(cut: 10, side: BorderSide(color: c.withValues(alpha: 0.5))),
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Icon(i, color: c, size: 18), const SizedBox(width: 6), Text(eyebrow, style: VText.m(9, color: c))]),
                  const SizedBox(height: 6),
                  Text(title, style: VText.d(17, weight: FontWeight.w900)),
                  Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
                ]),
              ),
            ),
          ),
        );
    final w = MediaQuery.sizeOf(context).width;
    final a = card(Icons.emoji_events_outlined, 'WEEKLY THEME · $wk', theme.$1, done.isEmpty ? 'A Round of 8. ${cups.isEmpty ? 'Not played yet' : 'In progress'}' : 'Your winner: ${s.catalog.item(CupState(done.first).winner!).name}', VColors.gold, () => _playTheme(context, s, wk, theme));
    final b = card(Icons.checkroom, 'WEEKLY LOADOUT', style.$1, 'Budget ${fmt(style.$2)} VP · must have a ${style.$3}', VColors.violet, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => LoadoutChallenge(week: wk, name: style.$1, budget: style.$2, weapon: style.$3))));
    return w < 600 ? Column(children: [Row(children: [a]), const SizedBox(height: 8), Row(children: [b])]) : Row(children: [a, const SizedBox(width: 8), b]);
  }

  void _playTheme(BuildContext context, AppScope s, String wk, (String, String, String) theme) {
    s.catalog.ensure(theme.$2);
    final cups = skinCups(s.data);
    final open = cups.where((c) => c['weekly'] == wk && !CupState(c).finished).firstOrNull;
    if (open != null) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CupPlayScreen(id: '${open['id']}')));
      return;
    }
    final pool = s.catalog.kind(theme.$2).where((x) => x.known && x.icon.isNotEmpty && !x.isDefault && (theme.$3.isEmpty || x.weapon == theme.$3)).toList();
    if (pool.length < 8) {
      toast(context, 'Still loading this week\'s theme, try again in a moment');
      return;
    }
    final r = seededFor('entries-$wk');
    pool.sort((a, b) => a.id.compareTo(b.id));
    final entries = ([...pool]..shuffle(r)).take(8).map((x) => x.id).toList();
    final now = DateTime.now().toUtc().toIso8601String();
    final c = {
      'id': uid(), 'name': '$wk · ${theme.$1}', 'by': 'VALOWISH', 'note': 'This week\'s theme', 'kind': theme.$2, 'entries': entries,
      'picks': <String>[], 'shared': true, 'fav': false, 'plays': 0, 'at': now, 'used': now, 'weekly': wk,
    };
    s.data.db['skinCups'] = [c, ...cups];
    s.data.save();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CupPlayScreen(id: '${c['id']}')));
  }
}

class LoadoutChallenge extends StatefulWidget {
  const LoadoutChallenge({super.key, required this.week, required this.name, required this.budget, required this.weapon});
  final String week, name, weapon;
  final int budget;
  @override
  State<LoadoutChallenge> createState() => _LoadoutChallengeState();
}

class _LoadoutChallengeState extends State<LoadoutChallenge> {
  String? chosen;

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure('skins');
      final lists = s.data.records('loadouts');
      final l = lists.where((x) => x['id'] == chosen).firstOrNull;
      final items = l == null ? <Item>[] : [for (final e in asMap(l['items']).entries) if (!'${e.key}'.contains(':')) s.catalog.item('${e.value}')];
      num total = 0;
      var missing = 0;
      for (final it in items) {
        final p = priceOf(s.data, it);
        if (p == null || p <= 0) {
          if (!it.isDefault) missing++;
        } else {
          total += p;
        }
      }
      final hasWeapon = items.any((x) => x.weapon == widget.weapon && !x.isDefault);
      return Scaffold(
        appBar: AppBar(title: const Text('WEEKLY LOADOUT')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Panel(
            accent: VColors.violet,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('THIS WEEK\'S STYLE · ${widget.week}', style: VText.m(9, color: VColors.violet)),
              Text(widget.name, style: VText.d(26, weight: FontWeight.w900)),
              Text('Budget ${fmt(widget.budget)} VP · must include a ${widget.weapon} skin', style: VText.b(13, color: VColors.muted)),
            ]),
          ),
          const SizedBox(height: 12),
          Text('CHOOSE A LOADOUT', style: VText.m(10)),
          if (lists.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Muted('You have no saved loadouts yet. Make one in Collection › Loadouts, then come back.')),
          for (final x in lists)
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: '${x['id']}',
              groupValue: chosen,
              onChanged: (v) => setState(() => chosen = v),
              title: Text('${x['name']}'),
              subtitle: Row(children: [
                for (final e in asMap(x['items']).entries.where((e) => !'${e.key}'.contains(':')).take(3)) Padding(padding: const EdgeInsets.only(right: 4), child: SizedBox(width: 50, height: 22, child: Art(s.catalog.item('${e.value}'), height: 22))),
                Text('${asMap(x['items']).keys.where((k) => !'$k'.contains(':')).length} weapons', style: VText.m(9)),
              ]),
            ),
          if (l != null) ...[
            const SizedBox(height: 12),
            Text('BRIEF CHECK', style: VText.m(10)),
            ListTile(contentPadding: EdgeInsets.zero, leading: Icon(total <= widget.budget ? Icons.check_circle : Icons.cancel, color: total <= widget.budget ? VColors.green : VColors.red), title: Text('${fmt(total)} VP of ${fmt(widget.budget)} VP'), subtitle: missing > 0 ? Text('$missing skin${missing == 1 ? ' has' : 's have'} no known price, so the budget result can\'t be confirmed.') : null),
            ListTile(contentPadding: EdgeInsets.zero, leading: Icon(hasWeapon ? Icons.check_circle : Icons.cancel, color: hasWeapon ? VColors.green : VColors.red), title: Text(hasWeapon ? '${widget.weapon} skin included' : 'No ${widget.weapon} skin yet')),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('View weapons'),
              children: [
                for (final it in items) ListTile(dense: true, leading: SizedBox(width: 60, child: Art(it, height: 24)), title: Text(it.name), trailing: Text(priceOf(s.data, it) == null ? '—' : '${fmt(priceOf(s.data, it)!)} VP')),
              ],
            ),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: 'My "${widget.name}" loadout (${widget.week}): ${items.where((x) => !x.isDefault).map((x) => x.name).join(', ')} · ${fmt(total)} VP'));
                toast(context, 'Loadout copied. Share it with your friends.');
              },
              icon: const Icon(Icons.share_outlined),
              label: const Text('SHARE THIS LOADOUT'),
            ),
          ],
        ]),
      );
    });
  }
}
