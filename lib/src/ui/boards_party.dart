// VALOWISH 46.0: the party games and duels on the screen: secret roles, funny
// answers, drawing, guessing agents, the dungeon, words, monsters, tanks, lanes.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../games/board_match.dart';
import '../games/party.dart';
import '../games/party_words.dart';
import 'board_page.dart';
import 'boards_grid.dart';
import 'net_image.dart';
import 'person.dart';
import 'premium_tabs.dart';
import 'theme.dart';
import 'widgets.dart' show toast;

/// Everyone as a tile to tap.
class PeoplePick extends StatelessWidget {
  const PeoplePick(this.t, {super.key, required this.can, required this.onPick, this.picked = const {}, this.gone = const {}, this.tag, this.line});
  final BoardTable t;
  final Set<int> can, picked, gone;
  final ValueChanged<int> onPick;

  /// A word on someone's tile, and a line under their name.
  final (String, Color)? Function(int s)? tag;
  final String Function(int s)? line;
  @override
  Widget build(BuildContext context) => Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
        for (var s = 0; s < t.names.length; s++)
          () {
            final on = can.contains(s), up = picked.contains(s), c = seatColor(s), x = tag?.call(s);
            return Opacity(
              opacity: gone.contains(s) ? 0.42 : 1,
              child: Material(
                color: Color.alphaBlend(c.withValues(alpha: up ? 0.4 : 0.1), VColors.panel),
                shape: cutShape(cut: 10, side: BorderSide(color: up ? VColors.gold : on ? c : VColors.line, width: up ? 2.4 : on ? 1.6 : 1)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: on ? () => onPick(s) : null,
                  child: SizedBox(
                    width: 104,
                    height: 124,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      PersonPic(t.names[s], size: 50, border: c),
                      const SizedBox(height: 7),
                      Text(seatName(t, s), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)),
                      if (x != null)
                        Text(x.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, weight: FontWeight.w800, color: x.$2))
                      else if (line != null)
                        Text(line!(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: VColors.white70)),
                    ]),
                  ),
                ),
              ),
            );
          }(),
      ]);
}

/// What happened so far, the newest on top.
class StoryBox extends StatelessWidget {
  const StoryBox(this.t, this.lines, {super.key, this.icon = Icons.menu_book_outlined});
  final BoardTable t;
  final List<String> lines;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Center(child: Container(
        constraints: const BoxConstraints(maxWidth: 620),
        margin: const EdgeInsets.all(12),
        decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 12, side: const BorderSide(color: VColors.line))),
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            for (final (i, x) in lines.reversed.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(i == 0 ? icon : Icons.circle, size: i == 0 ? 19 : 7, color: i == 0 ? VColors.gold : VColors.dim),
                  SizedBox(width: i == 0 ? 9 : 21),
                  Expanded(child: Text(tableText(t, x), style: VText.b(i == 0 ? 15.5 : 14, weight: i == 0 ? FontWeight.w700 : FontWeight.w500, color: i == 0 ? VColors.text : VColors.white70))),
                ]),
              ),
          ],
        ),
      ));
}

/// Bots don't listen.
bool _company(BoardTable t) => t.names.where((n) => !BoardTable.bot(n)).length > 1;

Widget _talkButton(BuildContext context, BoardTable t) => tableButton('Say something', () => showTalk(context, t), main: false, icon: Icons.forum_outlined);

/// Your secret: only you see it.
class SecretCard extends StatelessWidget {
  const SecretCard(this.title, this.text, this.icon, this.color, {super.key});
  final String title, text;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(maxWidth: 620),
        margin: const EdgeInsets.fromLTRB(12, 2, 12, 8),
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
        decoration: ShapeDecoration(shape: cutShape(cut: 11, side: BorderSide(color: color, width: 1.5)), gradient: LinearGradient(colors: [Color.alphaBlend(color.withValues(alpha: 0.34), VColors.panel), VColors.panel])),
        child: Row(children: [
          Icon(icon, size: 34, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: VText.d(22, weight: FontWeight.w900, color: color)),
              Text(text, style: VText.b(13.5, color: VColors.white70)),
            ]),
          ),
        ]),
      );
}

// ---------------------------------------------------------------- werewolf

class WerewolfView extends StatelessWidget {
  const WerewolfView(this.t, {super.key});
  final BoardTable t;
  @override
  Widget build(BuildContext context) {
    final g = t.g! as Werewolf, me = t.me, role = g.role[me], mine = t.myTurn, alive = g.alive[me];
    final can = mine ? {for (final m in g.moves(me)) if (m.startsWith('x')) int.parse(m.substring(1))} : const <int>{};
    final wolf = role == 'wolf', night = g.phase == 'night';
    final (title, text, icon, color) = switch (role) {
      'wolf' => ('You are a wolf', g.wolves.length > 1 ? 'With ${[for (final s in g.wolves) if (s != me) seatName(t, s)].join(', ')}. Pick someone every night, and act innocent by day.' : 'Pick someone every night, and act innocent by day.', Icons.pets, const Color(0xFFFF4655)),
      'seer' => ('You are the seer', 'Every night you learn who someone really is.', Icons.visibility, const Color(0xFFB98CFF)),
      'doctor' => ('You are the doctor', 'Every night you keep someone safe, yourself too. Never the same one twice in a row.', Icons.medical_services_outlined, const Color(0xFF3FD18B)),
      _ => ('You are a villager', 'Watch, listen, and find the wolves by day.', Icons.cottage_outlined, const Color(0xFFF2B33D)),
    };
    final ask = !alive
        ? 'You\'re out, and can only watch'
        : night
            ? switch (role) { 'wolf' => 'Who do the wolves take?', 'seer' => 'Who do you look at?', 'doctor' => 'Who do you keep safe?', _ => 'The village sleeps' }
            : g.phase == 'vote'
                ? 'Who leaves the village?'
                : 'Talk about it';
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: night ? const [Color(0xFF0B1230), Color(0x000B1230)] : const [Color(0x66C98A3A), Color(0x00C98A3A)])),
      child: Column(children: [
        TableNote(t, text: g.over ? null : mine ? ask : alive ? 'Waiting for the others' : ask),
        SecretCard(title, text, icon, color),
        Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 10), children: [
            PeoplePick(
              t,
              can: can,
              onPick: (s) => t.play('x$s'),
              gone: {for (var s = 0; s < t.names.length; s++) if (!g.alive[s]) s},
              tag: (s) {
                if (g.over || !g.alive[s]) return (const {'wolf': 'Wolf', 'seer': 'Seer', 'doctor': 'Doctor'}[g.role[s]] ?? 'Villager', g.role[s] == 'wolf' ? VColors.red : VColors.green);
                if (wolf && s != me && g.role[s] == 'wolf') return ('Wolf', VColors.red);
                final seen = role == 'seer' ? g.seen.where((x) => x.$1 == s).lastOrNull : null;
                return seen == null ? null : seen.$2 ? ('A wolf!', VColors.red) : ('No wolf', VColors.green);
              },
              line: (s) => g.votes.isNotEmpty && g.phase != 'vote' && (g.votes[s]?.startsWith('x') ?? false) ? 'For ${seatName(t, int.parse(g.votes[s]!.substring(1)))}' : ' ',
            ),
            SizedBox(height: 210, child: StoryBox(t, g.story, icon: night ? Icons.nightlight_round : Icons.wb_sunny_outlined)),
          ]),
        ),
        TableActions([
          if (mine && g.moves(me).contains('ready')) tableButton(night ? 'Sleep' : 'I\'m ready to vote', () => t.play('ready'), icon: night ? Icons.bedtime : Icons.how_to_vote),
          if (mine && g.moves(me).contains('-')) tableButton('Nobody', () => t.play('-'), main: false),
          if (alive && !night && _company(t)) _talkButton(context, t),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- the society

class SocietyView extends StatefulWidget {
  const SocietyView(this.t, {super.key});
  final BoardTable t;
  @override
  State<SocietyView> createState() => _SocietyViewState();
}

class _SocietyViewState extends State<SocietyView> {
  final pick = <int>{};
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Society, me = t.me, mine = t.myTurn, spy = g.spies.contains(me), picking = mine && g.phase == 'pick';
    if (!picking) pick.clear();
    final last = g.log.lastOrNull;
    final ask = g.phase == 'pick'
        ? (mine ? 'You lead: pick ${g.size} for the mission' : '${seatName(t, g.leader)} ${g.leader == me ? 'pick' : 'picks'} a team of ${g.size}')
        : g.phase == 'vote'
            ? (mine ? 'Do you trust this team?' : 'Everyone votes on the team')
            : mine
                ? 'You\'re on the mission'
                : 'The team is on its mission';
    return Column(children: [
      TableNote(t, text: g.over ? (g.good ? 'The society wins' : 'The spies win') : ask),
      SecretCard(spy ? 'You are a spy' : 'You are with the society', spy ? 'With ${[for (final s in g.spies) if (s != me) seatName(t, s)].join(', ')}. Get on the teams, and make three missions fail.' : 'Find out who you can trust, and make three missions work.', spy ? Icons.theater_comedy : Icons.verified_user_outlined, spy ? VColors.red : const Color(0xFF3FA9F5)),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < 5; i++)
          Container(
            width: 46,
            height: 46,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: i < g.done.length ? (g.done[i].$1 ? const Color(0xFF2F7FE8) : VColors.red) : VColors.panel, border: Border.all(color: i == g.done.length ? VColors.gold : VColors.lineHi, width: i == g.done.length ? 2.5 : 1.2)),
            child: i < g.done.length ? Icon(g.done[i].$1 ? Icons.check : Icons.close, color: Colors.white) : Text('${i + 1}', style: VText.d(20, weight: FontWeight.w900)),
          ),
      ]),
      Padding(padding: const EdgeInsets.only(top: 5), child: Text(g.refused > 0 ? '${g.refused} of 5 teams in a row refused' : 'Five refused teams in a row lose it too', style: VText.b(13, color: g.refused > 2 ? VColors.red : VColors.muted))),
      const SizedBox(height: 8),
      Expanded(
        child: ListView(padding: const EdgeInsets.symmetric(horizontal: 10), children: [
          PeoplePick(
            t,
            can: picking ? {for (var s = 0; s < t.names.length; s++) s} : const {},
            picked: picking ? {...pick} : {...g.team},
            onPick: (s) => setState(() => pick.contains(s) ? pick.remove(s) : pick.length < g.size ? pick.add(s) : null),
            tag: (s) => g.over || (spy && g.spies.contains(s) && s != me) ? (g.spies.contains(s) ? ('Spy', VColors.red) : ('Society', const Color(0xFF3FA9F5))) : s == g.leader ? ('Leader', VColors.gold) : null,
            line: (s) => last == null || g.phase == 'vote' ? ' ' : last.$3.contains(s) ? 'Said yes' : 'Said no',
          ),
          const SizedBox(height: 12),
          for (final (i, d) in g.done.indexed.toList().reversed)
            Center(child: Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('Mission ${i + 1}: ${d.$1 ? 'it worked' : 'failed by ${d.$2}'}, with ${g.sent[i].map((s) => seatName(t, s)).join(', ')}', textAlign: TextAlign.center, style: VText.b(13.5, color: d.$1 ? const Color(0xFF7FB8FF) : const Color(0xFFFF8A93))))),
        ]),
      ),
      TableActions([
        if (picking) tableButton('Send this team', pick.length == g.size ? () => t.play('t${(pick.toList()..sort()).join(',')}') : null, icon: Icons.groups),
        if (mine && g.phase == 'vote') ...[tableButton('Yes', () => t.play('yes'), icon: Icons.thumb_up), tableButton('No', () => t.play('no'), main: false, icon: Icons.thumb_down)],
        if (mine && g.phase != 'vote' && g.phase != 'pick') ...[
          tableButton('Help the mission', () => t.play('good'), icon: Icons.check),
          if (spy) tableButton('Make it fail', () => t.play('bad'), color: VColors.red, icon: Icons.dangerous_outlined),
        ],
        if (_company(t)) _talkButton(context, t),
      ]),
    ]);
  }
}

// ---------------------------------------------------------------- castaways

class IslandView extends StatefulWidget {
  const IslandView(this.t, {super.key});
  final BoardTable t;
  @override
  State<IslandView> createState() => _IslandViewState();
}

class _IslandViewState extends State<IslandView> {
  String act = '';
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Island, me = t.me, mine = t.myTurn, can = mine ? g.moves(me) : const <String>[], day = g.phase == 'day';
    if (!mine || !day) act = '';
    final to = day ? {for (final m in can) if (act.isNotEmpty && m.startsWith(act)) int.parse(m.substring(act.length))} : {for (final m in can) if (m.startsWith('x')) int.parse(m.substring(1))};
    final ask = !g.alive[me] && g.phase != 'jury'
        ? 'You left the island. You\'ll judge the last two'
        : day
            ? (act.isEmpty ? 'Day ${g.day}: what do you do?' : act == 'give' ? 'Who gets some of your food?' : 'Who do you steal from?')
            : g.phase == 'vote'
                ? 'Who has to leave the camp?'
                : 'Who deserves to win?';
    return Column(children: [
      TableNote(t, text: g.over || (!mine && g.alive[me]) ? null : ask),
      Expanded(
        child: ListView(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), children: [
          PeoplePick(
            t,
            can: to,
            onPick: (s) {
              t.play(day ? '$act$s' : 'x$s');
              setState(() => act = '');
            },
            gone: {for (var s = 0; s < t.names.length; s++) if (!g.alive[s]) s},
            tag: (s) => s == g.champion ? ('Wins!', VColors.gold) : null,
            line: (s) => g.alive[s] ? '${g.food[s]} food' : 'Left the island',
          ),
          SizedBox(height: 260, child: StoryBox(t, g.story, icon: Icons.beach_access)),
        ]),
      ),
      TableActions([
        if (mine && day) ...[
          tableButton('Fish, +2', () => t.play('fish'), icon: Icons.phishing),
          tableButton('Explore, 0 to 4', () => t.play('explore'), icon: Icons.explore_outlined),
          if (can.any((m) => m.startsWith('give'))) tableButton('Share', () => setState(() => act = act == 'give' ? '' : 'give'), main: false, icon: Icons.volunteer_activism_outlined),
          tableButton('Steal', () => setState(() => act = act == 'steal' ? '' : 'steal'), main: false, icon: Icons.back_hand_outlined),
        ],
        if (_company(t)) _talkButton(context, t),
      ]),
    ]);
  }
}

// ---------------------------------------------------------------- fill the blank

class BlankView extends StatelessWidget {
  const BlankView(this.t, {super.key});
  final BoardTable t;
  Widget _say(String prompt, String? answer, {double size = 24}) {
    final p = prompt.split('_');
    return Text.rich(
        TextSpan(style: VText.b(size, weight: FontWeight.w700, color: const Color(0xFFF4EFE4)), children: [
          TextSpan(text: p.first),
          answer == null ? const TextSpan(text: '________') : TextSpan(text: answer, style: const TextStyle(color: VColors.gold, decoration: TextDecoration.underline)),
          if (p.length > 1) TextSpan(text: p.sublist(1).join('_')),
        ]),
        textAlign: TextAlign.center);
  }

  @override
  Widget build(BuildContext context) {
    final g = t.g! as RockCard, me = t.me, mine = t.myTurn, judge = g.judge == me, b = g.before, fresh = b != null && g.played.isEmpty && g.shown.isEmpty;
    Widget card(String x, {VoidCallback? onTap, Color color = const Color(0xFFF7F2E8)}) => Material(
          color: color,
          shape: cutShape(cut: 9),
          elevation: 5,
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap, child: Container(width: 168, constraints: const BoxConstraints(minHeight: 84), padding: const EdgeInsets.all(12), alignment: Alignment.centerLeft, child: Text(x, style: VText.b(15, weight: FontWeight.w800, color: const Color(0xFF15181D), height: 1.25)))),
        );
    return Column(children: [
      TableNote(t, text: g.over ? null : judge ? (g.shown.isEmpty ? 'You judge this one. They are picking' : 'Which one is the best?') : mine ? 'Pick your answer' : g.shown.isEmpty ? 'Waiting for the others' : '${seatName(t, g.judge)} picks the best one'),
      Expanded(
        child: ListView(padding: const EdgeInsets.symmetric(horizontal: 14), children: [
          Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 620, minHeight: 120),
              alignment: Alignment.center,
              padding: const EdgeInsets.all(22),
              decoration: ShapeDecoration(color: const Color(0xFF14171D), shape: cutShape(cut: 16, side: const BorderSide(color: VColors.lineHi, width: 1.4))),
              child: g.over ? const SizedBox(height: 30) : _say(kCardPrompts[g.prompt], null),
            ),
          ),
          if (fresh || g.over && b != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(children: [
                Text('${seatName(t, b.$3)} won the last one', style: VText.b(14, weight: FontWeight.w800, color: seatColor(b.$3))),
                const SizedBox(height: 4),
                _say(kCardPrompts[b.$1], kCardAnswers[b.$2], size: 17),
              ]),
            ),
          const SizedBox(height: 16),
          Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
            if (g.shown.isNotEmpty)
              for (final s in g.shown) card(kCardAnswers[g.played[s]!], onTap: judge && mine ? () => t.play('w$s') : null, color: judge ? const Color(0xFFFFE9A8) : const Color(0xFFF7F2E8))
            else if (judge)
              for (var i = 0; i < t.names.length - 1; i++) Opacity(opacity: i < g.played.length ? 1 : 0.25, child: Container(width: 120, height: 84, decoration: ShapeDecoration(color: VColors.red, shape: cutShape(cut: 9)), alignment: Alignment.center, child: Icon(i < g.played.length ? Icons.check : Icons.more_horiz, color: Colors.white)))
            else if (!g.over)
              for (final c in g.hands[me]) Opacity(opacity: mine ? 1 : 0.5, child: card(kCardAnswers[c], onTap: mine ? () => t.play('c$c') : null)),
          ]),
          const SizedBox(height: 20),
        ]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- big questions

class BigQuestionsView extends StatefulWidget {
  const BigQuestionsView(this.t, {super.key});
  final BoardTable t;
  @override
  State<BigQuestionsView> createState() => _BigQuestionsViewState();
}

class _BigQuestionsViewState extends State<BigQuestionsView> {
  final text = TextEditingController();
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  void _send() {
    final x = text.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (x.isEmpty) return;
    if (widget.t.play('a$x')) text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as DeepThoughts, me = t.me, mine = t.myTurn, writing = g.answers.isEmpty, last = g.past.lastOrNull;
    return Column(children: [
      TableNote(t, text: g.over ? null : writing ? (mine ? 'Write your answer' : 'The others are still writing') : mine ? 'Vote for your favourite' : 'The others are still voting'),
      Expanded(
        child: ListView(padding: const EdgeInsets.symmetric(horizontal: 14), children: [
          Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 640),
              padding: const EdgeInsets.all(22),
              decoration: ShapeDecoration(shape: cutShape(cut: 16, side: const BorderSide(color: VColors.violet, width: 1.4)), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A2358), Color(0xFF171223)])),
              child: Column(children: [
                Text('Question ${math.min(DeepThoughts.rounds, g.round + 1)} of ${DeepThoughts.rounds}', style: VText.b(13.5, color: Colors.white70)),
                const SizedBox(height: 8),
                Text(kBigQuestions[g.question], textAlign: TextAlign.center, style: VText.b(24, weight: FontWeight.w800, color: Colors.white, height: 1.25)),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          if (!g.over && writing && mine)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: TextField(
                  controller: text,
                  maxLength: 140,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(hintText: 'Something deep, or not at all', suffixIcon: IconButton(tooltip: 'Send', onPressed: _send, icon: const Icon(Icons.send))),
                ),
              ),
            ),
          if (!writing)
            for (final s in g.shown)
              Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 640),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: s == me ? VColors.panel2 : VColors.panel,
                    shape: cutShape(cut: 10, side: BorderSide(color: mine && s != me ? VColors.gold : VColors.line)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: mine && s != me ? () => t.play('v$s') : null,
                      child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [Expanded(child: Text(g.answers[s]!, style: VText.b(16, weight: FontWeight.w700))), if (s == me) Text('Yours', style: VText.b(13, color: VColors.muted))])),
                    ),
                  ),
                ),
              ),
          if (last != null && (writing || g.over)) ...[
            Center(child: Padding(padding: const EdgeInsets.only(top: 10, bottom: 8), child: Text(kBigQuestions[last.$1], textAlign: TextAlign.center, style: VText.b(15, weight: FontWeight.w800, color: VColors.white70)))),
            for (final e in (last.$2.entries.toList()..sort((a, b) => (last.$3[b.key] ?? 0).compareTo(last.$3[a.key] ?? 0))))
              Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 640),
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    PersonPic(t.names[e.key], size: 30, border: seatColor(e.key)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(e.value, style: VText.b(15))),
                    Text('${last.$3[e.key] ?? 0} vote${last.$3[e.key] == 1 ? '' : 's'}', style: VText.d(18, weight: FontWeight.w900, color: (last.$3[e.key] ?? 0) > 0 ? VColors.gold : VColors.muted)),
                  ]),
                ),
              ),
          ],
          const SizedBox(height: 20),
        ]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- draw and guess

const _inks = [Color(0xFF17191E), Color(0xFFE5383B), Color(0xFF2FAF5B), Color(0xFF2F7FE8), Color(0xFFF2B705), Color(0xFF8A5A32), Color(0xFFFF8A3D), Color(0xFF9B59D0), Color(0xFFFF8FC0), Color(0xFFFFFFFF)];

class DrawView extends StatefulWidget {
  const DrawView(this.t, {super.key});
  final BoardTable t;
  @override
  State<DrawView> createState() => _DrawViewState();
}

class _DrawViewState extends State<DrawView> {
  final text = TextEditingController(), focus = FocusNode();
  int ink = 0, wide = 8;
  List<int> line = [];

  /// Lines on their way, until the table has them.
  final List<String> sent = [];

  @override
  void dispose() {
    text.dispose();
    focus.dispose();
    super.dispose();
  }

  void _add(Offset p, Size s) {
    final x = (p.dx / s.width * 1000).round().clamp(0, 1000), y = (p.dy / s.height * 1000).round().clamp(0, 1000);
    if (line.length >= 2 && (line[line.length - 2] - x).abs() + (line.last - y).abs() < 7) return;
    setState(() => line.addAll([x, y]));
    // Long lines go in parts, so the others see them grow.
    if (line.length > 90) _flush(more: true);
  }

  void _flush({bool more = false}) {
    if (line.length == 2) line.addAll([line[0] + 1, line[1] + 1]);
    if (line.length < 4) return setState(() => line = []);
    sent.add('$ink,$wide:${line.join(',')}');
    setState(() => line = more ? line.sublist(line.length - 2) : []);
    _next();
  }

  /// One at a time, in order.
  void _next() {
    final t = widget.t;
    if (sent.isEmpty || t.waiting != null) return;
    final x = sent.first;
    if (t.play('s$x')) {
      if (t.solo || t.leading) {
        sent.removeAt(0);
        _next();
      }
    } else if (t.waiting == null) {
      sent.clear();
    }
  }

  void _guess() {
    final x = text.text.trim();
    if (x.isEmpty) return;
    if (widget.t.play('g$x')) text.clear();
    focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as DrawTogether, me = t.me, artist = g.artist == me, picking = g.word.isEmpty && !g.over;
    if (!artist || picking) {
      sent.clear();
      line = [];
    } else if (sent.isNotEmpty && g.lines.contains(sent.first)) {
      sent.removeAt(0);
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _next() : null);
    }
    final done = g.right.contains(me), b = g.before;
    final board = Fitted(
      ratio: 1.25,
      most: 820,
      build_: (s) => GestureDetector(
        onPanStart: artist && !picking ? (d) => _add(d.localPosition, s) : null,
        onPanUpdate: artist && !picking ? (d) => _add(d.localPosition, s) : null,
        onPanEnd: artist && !picking ? (_) => _flush() : null,
        onTapUp: artist && !picking
            ? (d) {
                _add(d.localPosition, s);
                _flush();
              }
            : null,
        child: Container(
          decoration: BoxDecoration(color: const Color(0xFFFCFAF5), borderRadius: BorderRadius.circular(10), boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 20, offset: Offset(0, 9))]),
          clipBehavior: Clip.antiAlias,
          child: Stack(fit: StackFit.expand, children: [
            CustomPaint(painter: _SketchPaint([...g.lines, ...sent, if (line.length > 3) '$ink,$wide:${line.join(',')}'])),
            if (picking)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (b != null) Text('It was "${b.$1}". ${b.$2 == 0 ? 'Nobody' : b.$2} got it', textAlign: TextAlign.center, style: VText.b(15, weight: FontWeight.w700, color: const Color(0xFF555B66))),
                    const SizedBox(height: 10),
                    Text(artist ? 'What do you draw?' : '${seatName(t, g.artist)} picks a word', textAlign: TextAlign.center, style: VText.d(27, weight: FontWeight.w900, color: const Color(0xFF17191E))),
                    if (artist) ...[
                      const SizedBox(height: 12),
                      Wrap(alignment: WrapAlignment.center, spacing: 9, runSpacing: 9, children: [for (final (i, w) in g.offer.indexed) FilledButton(onPressed: () => t.play('p$i'), child: Text(w))]),
                    ],
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
    final said = g.guesses.reversed.take(30).toList();
    return Column(children: [
      TableNote(t, text: g.over ? null : picking ? ' ' : artist ? 'Draw: ${g.word}' : done ? 'You got it: ${g.word}' : '${seatName(t, g.artist)} draws: ${g.word.split('').map((c) => c == ' ' ? '  ' : '_').join(' ')}'),
      Expanded(child: board),
      SizedBox(
        height: 30,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 14), children: [
          for (final (s, x, ok) in said) Padding(padding: const EdgeInsets.only(right: 14), child: Center(child: Text(ok ? '${seatName(t, s)} got it!' : '${seatName(t, s)}: $x', style: VText.b(14, weight: FontWeight.w700, color: ok ? VColors.green : seatColor(s))))),
        ]),
      ),
      if (artist && !picking && !g.over)
        TableActions([
          for (final (i, c) in _inks.indexed)
            GestureDetector(
              onTap: () => setState(() => ink = i),
              child: Container(width: 30, height: 30, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: ink == i ? VColors.gold : VColors.lineHi, width: ink == i ? 3.5 : 1.5)), child: i == 9 ? const Icon(Icons.auto_fix_normal, size: 16, color: Color(0xFF555B66)) : null),
            ),
          for (final w in const [5, 10, 22])
            GestureDetector(
              onTap: () => setState(() => wide = w),
              child: Container(width: 34, height: 34, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: wide == w ? VColors.gold : VColors.line, width: 2)), child: Container(width: 4 + w * 0.8, height: 4 + w * 0.8, decoration: const BoxDecoration(color: VColors.text, shape: BoxShape.circle))),
            ),
          IconButton(tooltip: 'Take the last line back', onPressed: g.lines.isNotEmpty ? () => t.play('z') : null, icon: const Icon(Icons.undo)),
          tableButton('Done', () => t.play('t'), main: false),
        ], height: 62)
      else if (!picking && !g.over)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: TextField(
              controller: text,
              focusNode: focus,
              enabled: !done,
              maxLength: 40,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _guess(),
              decoration: InputDecoration(counterText: '', hintText: done ? 'Wait for the others' : 'What is it?', suffixIcon: IconButton(tooltip: 'Guess', onPressed: done ? null : _guess, icon: const Icon(Icons.send))),
            ),
          ),
        )
      else
        const SizedBox(height: 62),
    ]);
  }
}

class _SketchPaint extends CustomPainter {
  _SketchPaint(this.lines);
  final List<String> lines;
  @override
  void paint(Canvas c, Size s) {
    for (final l in lines) {
      final x = l.split(':');
      if (x.length != 2) continue;
      final h = x[0].split(',').map(int.tryParse).toList(), n = x[1].split(',').map(int.tryParse).toList();
      if (h.length != 2 || h.contains(null) || n.contains(null) || n.length < 4) continue;
      final p = Path()..moveTo(n[0]! / 1000 * s.width, n[1]! / 1000 * s.height);
      for (var i = 2; i + 1 < n.length; i += 2) {
        p.lineTo(n[i]! / 1000 * s.width, n[i + 1]! / 1000 * s.height);
      }
      c.drawPath(
          p,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = h[1]!.clamp(1, 60) / 1000 * s.width
            ..color = _inks[h[0]!.clamp(0, _inks.length - 1)]);
    }
  }

  @override
  bool shouldRepaint(_SketchPaint o) => true;
}

// ---------------------------------------------------------------- which agent

class WhichAgentView extends StatefulWidget {
  const WhichAgentView(this.t, {super.key});
  final BoardTable t;
  @override
  State<WhichAgentView> createState() => _WhichAgentViewState();
}

class _WhichAgentViewState extends State<WhichAgentView> {
  String fact = '', pick = '';
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as GuessWho, me = t.me, mine = t.myTurn, left = g.left(me).toSet(), q = g.questions;
    if (!q.containsKey(fact)) fact = q.keys.firstOrNull ?? '';
    if (!left.contains(pick)) pick = '';
    final asked = {for (final a in g.asked[me]) a.$1};
    Widget face(String a, double s) {
      final url = agentFace(a);
      return SizedBox(width: s, height: s, child: url.isEmpty ? Center(child: Text(a[0], style: VText.d(s * 0.5, weight: FontWeight.w900))) : webImage(url, fit: BoxFit.cover));
    }

    return Column(children: [
      TableNote(t, mine: pick.isEmpty ? 'Ask something, or tap who it is' : 'Is it $pick?'),
      Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(6, 5, 14, 5),
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 8, side: const BorderSide(color: VColors.gold))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [face(g.secret[me], 38), const SizedBox(width: 10), Text('Yours is ${g.secret[me]}', style: VText.b(14.5, weight: FontWeight.w800)), const SizedBox(width: 14), Text('They still have ${g.left(1 - me).length}', style: VText.b(13, color: VColors.white70))]),
      ),
      Expanded(
        child: LayoutBuilder(builder: (context, b) {
          final n = b.maxWidth > 900 ? 8 : b.maxWidth > 560 ? 6 : 4, rows = (g.board.length / n).ceil();
          final s = math.min((math.min(b.maxWidth, 980) - 24) / n - 7, (b.maxHeight - 8) / rows - 27).clamp(40.0, 140.0);
          return SingleChildScrollView(
            child: Center(
              child: SizedBox(
                width: n * (s + 7),
                child: Wrap(spacing: 7, runSpacing: 6, children: [
                  for (final a in g.board)
                    () {
                      final on = left.contains(a), won = g.over && a == g.secret[1 - me];
                      return GestureDetector(
                        onTap: mine && on ? () => setState(() => pick = pick == a ? '' : a) : null,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 260),
                          opacity: on || won ? 1 : 0.2,
                          child: SizedBox(
                            width: s,
                            child: Column(children: [
                              Container(width: s, height: s, clipBehavior: Clip.antiAlias, decoration: ShapeDecoration(color: VColors.raised, shape: cutShape(cut: 8)), foregroundDecoration: ShapeDecoration(shape: cutShape(cut: 8, side: BorderSide(color: won || pick == a ? VColors.gold : VColors.lineHi, width: won || pick == a ? 3 : 1))), child: face(a, s)),
                              Text(a, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, weight: FontWeight.w700)),
                            ]),
                          ),
                        ),
                      );
                    }(),
                ]),
              ),
            ),
          );
        }),
      ),
      if (mine && pick.isNotEmpty)
        TableActions([tableButton('It\'s $pick', () => t.play('g$pick'), icon: Icons.check), tableButton('Not yet', () => setState(() => pick = ''), main: false)])
      else if (mine) ...[
        SizedBox(height: 44, child: Center(child: ListView(shrinkWrap: true, scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3), children: [for (final k in q.keys) Padding(padding: const EdgeInsets.only(right: 7), child: PremiumChip(label: Text(k[0].toUpperCase() + k.substring(1)), selected: fact == k, selectedColor: VColors.gold, onSelected: (_) => setState(() => fact = k)))]))),
        SizedBox(
          height: 52,
          child: Center(child: ListView(shrinkWrap: true, scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 3, 12, 7), children: [
            for (final v in q[fact] ?? const <String>[]) Padding(padding: const EdgeInsets.only(right: 7), child: OutlinedButton(onPressed: asked.contains('$fact=$v') ? null : () => t.play('q$fact=$v'), child: Text('$v?'))),
          ])),
        ),
      ] else
        const SizedBox(height: 96),
    ]);
  }
}

// ---------------------------------------------------------------- dungeon tales

class DungeonView extends StatelessWidget {
  const DungeonView(this.t, {super.key});
  final BoardTable t;
  static const _hero = {'Knight': Icons.shield, 'Mage': Icons.auto_fix_high, 'Healer': Icons.favorite, 'Rogue': Icons.flash_on};
  @override
  Widget build(BuildContext context) {
    final g = t.g! as DungeonTales, me = t.me, mine = t.myTurn, can = mine ? g.moves(me) : const <String>[], h = g.heroes[me];
    Widget bar(int v, int of, Color c, {double w = 120}) => SizedBox(width: w, child: ClipRRect(borderRadius: BorderRadius.circular(4), child: TweenAnimationBuilder<double>(tween: Tween(end: of == 0 ? 0 : (v / of).clamp(0.0, 1.0)), duration: const Duration(milliseconds: 420), builder: (_, x, __) => LinearProgressIndicator(value: x, minHeight: 8, color: c, backgroundColor: const Color(0x66000000)))));
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: RadialGradient(center: Alignment(0, -0.5), radius: 1, colors: [Color(0x66502A18), Color(0x00000000)])),
      child: Column(children: [
        TableNote(t, text: g.over ? null : g.loot ? (mine ? 'Pick what you take along' : 'The others are still picking') : mine ? 'Room ${g.room} of ${DungeonTales.rooms}: what do you do?' : h.life <= 0 ? 'You\'re down until the room is clear' : 'Waiting for the others'),
        Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
            if (!g.loot && !g.over)
              Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 12, children: [
                for (final (i, f) in g.foes.indexed)
                  Opacity(
                    opacity: f.$2 > 0 ? 1 : 0.25,
                    child: Material(
                      color: const Color(0xFF221419),
                      shape: cutShape(cut: 12, side: BorderSide(color: can.contains('a$i') ? VColors.red : VColors.line, width: 1.6)),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: can.contains('a$i') ? () => t.play('a$i') : null,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: SizedBox(
                            width: 132,
                            child: Column(children: [
                              _Beast(f.$1, size: 84),
                              const SizedBox(height: 8),
                              Text(f.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900)),
                              const SizedBox(height: 5),
                              bar(f.$2, f.$3, VColors.red),
                              const SizedBox(height: 3),
                              Text('${f.$2} of ${f.$3}, hits for ${f.$4} or more', textAlign: TextAlign.center, style: VText.b(12.5, color: VColors.white70)),
                              if (can.contains('a$i')) Padding(padding: const EdgeInsets.only(top: 5), child: Text('Tap to attack', style: VText.b(13, weight: FontWeight.w800, color: VColors.red))),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            if (g.loot)
              Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
                for (final (i, f) in DungeonTales.finds.indexed)
                  Material(
                    color: VColors.panel,
                    shape: cutShape(cut: 11, side: BorderSide(color: mine ? VColors.gold : VColors.line)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: mine ? () => t.play('p$i') : null,
                      child: SizedBox(
                        width: 156,
                        height: 130,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(const [Icons.hardware, Icons.shield, Icons.science, Icons.hourglass_bottom][i], size: 34, color: VColors.gold),
                            const SizedBox(height: 7),
                            Text(f.$1, style: VText.d(20, weight: FontWeight.w900)),
                            Text(f.$2, textAlign: TextAlign.center, style: VText.b(13, color: VColors.white70, height: 1.2)),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
            SizedBox(height: 168, child: StoryBox(t, g.log, icon: Icons.local_fire_department)),
            Wrap(alignment: WrapAlignment.center, spacing: 9, runSpacing: 9, children: [
              for (final (s, x) in g.heroes.indexed)
                Container(
                  width: 168,
                  padding: const EdgeInsets.all(9),
                  decoration: ShapeDecoration(color: Color.alphaBlend(seatColor(s).withValues(alpha: 0.13), VColors.panel), shape: cutShape(cut: 9, side: BorderSide(color: s == me ? VColors.gold : seatColor(s).withValues(alpha: 0.6)))),
                  child: Row(children: [
                    Icon(x.life > 0 ? _hero[x.name] : Icons.hotel, size: 30, color: seatColor(s)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${x.name}, ${seatName(t, s)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        bar(x.life, x.most, VColors.green, w: 108),
                        Text('${x.life} of ${x.most}', style: VText.b(12, color: VColors.white70)),
                      ]),
                    ),
                  ]),
                ),
            ]),
            const SizedBox(height: 10),
          ]),
        ),
        if (!g.loot && !g.over)
          TableActions([
            tableButton(h.rest > 0 ? '${h.skill}, in ${h.rest}' : h.skill, can.contains('skill') ? () => t.play('skill') : null, color: VColors.violet, icon: Icons.auto_awesome),
            tableButton('Guard', can.contains('guard') ? () => t.play('guard') : null, main: false, icon: Icons.shield_outlined),
            tableButton('Potion, ${g.potions} left', can.contains('potion') ? () => t.play('potion') : null, main: false, icon: Icons.science_outlined),
            Text(h.about, style: VText.b(13, color: VColors.muted)),
          ]),
      ]),
    );
  }
}

/// A monster, drawn from its name so each looks its own way.
class _Beast extends StatelessWidget {
  const _Beast(this.name, {this.size = 80});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _BeastPaint(name));
}

class _BeastPaint extends CustomPainter {
  _BeastPaint(this.name);
  final String name;
  static const _look = <String, (int, int, int, int)>{
    // Colour, body (0 round, 1 tall, 2 wide, 3 ghost), horns or ears (0 none, 1 ears, 2 horns, 3 crown, 4 wings), eyes.
    'Cave rat': (0xFF9A8576, 2, 1, 2), 'Slime': (0xFF57C96B, 2, 0, 2), 'Bat': (0xFF7A5C9E, 0, 4, 2), 'Goblin': (0xFF7FA83A, 0, 1, 2), 'Skeleton': (0xFFE6DFCF, 1, 0, 2), 'Spider': (0xFF5A3F4A, 2, 5, 4), //
    'Orc': (0xFF5B8C4A, 1, 2, 2), 'Ghoul': (0xFF8FA39A, 1, 0, 2), 'Cultist': (0xFF8B2F45, 3, 0, 2), 'Ogre': (0xFFC28A54, 1, 2, 1), 'Wraith': (0xFF6FB6D9, 3, 0, 2), 'Gargoyle': (0xFF8D94A1, 1, 4, 2), 'The Hollow King': (0xFFB23A48, 3, 3, 3), 'Bone servant': (0xFFD9CFB8, 1, 0, 2),
  };
  @override
  void paint(Canvas c, Size z) {
    c.scale(z.width / 100);
    final (col, body, top, eyes) = _look[name] ?? (0xFFB98CFF, 0, 1, 2);
    final base = Color(col), dark = Color.lerp(base, Colors.black, 0.5)!;
    final p = Paint()..shader = RadialGradient(center: const Alignment(-0.3, -0.5), radius: 1, colors: [Color.lerp(base, Colors.white, 0.35)!, base, dark]).createShader(const Rect.fromLTRB(10, 10, 90, 95)), d = Paint()..color = dark;
    c.drawOval(const Rect.fromLTRB(18, 87, 82, 97), Paint()..color = const Color(0x66000000));
    void tri(double ax, double ay, double bx, double by, double cx, double cy, Paint q) => c.drawPath(
        Path()
          ..moveTo(ax, ay)
          ..lineTo(bx, by)
          ..lineTo(cx, cy)
          ..close(),
        q);
    switch (top) {
      case 1:
        tri(24, 44, 14, 12, 46, 32, d);
        tri(76, 44, 86, 12, 54, 32, d);
      case 2:
        c.drawPath(Path()..moveTo(28, 36)..cubicTo(10, 34, 8, 16, 14, 6)..cubicTo(18, 18, 28, 22, 42, 26)..close(), Paint()..color = const Color(0xFFEFE3C8));
        c.drawPath(Path()..moveTo(72, 36)..cubicTo(90, 34, 92, 16, 86, 6)..cubicTo(82, 18, 72, 22, 58, 26)..close(), Paint()..color = const Color(0xFFEFE3C8));
      case 4:
        c.drawPath(Path()..moveTo(38, 52)..lineTo(2, 24)..lineTo(6, 62)..lineTo(20, 56)..lineTo(26, 72)..close(), d);
        c.drawPath(Path()..moveTo(62, 52)..lineTo(98, 24)..lineTo(94, 62)..lineTo(80, 56)..lineTo(74, 72)..close(), d);
      case 5:
        final l = Paint()
          ..color = dark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round;
        for (final s in const [-1, 1]) {
          for (var i = 0; i < 4; i++) {
            c.drawPath(Path()..moveTo(50 + s * 20, 60)..lineTo(50 + s * (36 + i * 3), 34 + i * 11)..lineTo(50 + s * 47, 62 + i * 10), l);
          }
        }
    }
    final eye = switch (body) { 1 => 38.0, 2 => 62.0, 3 => 40.0, _ => 48.0 };
    switch (body) {
      case 1:
        c.drawRRect(RRect.fromLTRBR(27, 50, 73, 92, const Radius.circular(14)), p);
        c.drawRRect(RRect.fromLTRBR(24, 16, 76, 60, const Radius.circular(20)), p);
      case 2:
        c.drawPath(Path()..moveTo(10, 90)..cubicTo(8, 50, 30, 34, 50, 34)..cubicTo(70, 34, 92, 50, 90, 90)..close(), p);
      case 3:
        c.drawPath(Path()..moveTo(18, 92)..cubicTo(16, 40, 26, 10, 50, 10)..cubicTo(74, 10, 84, 40, 82, 92)..lineTo(70, 82)..lineTo(60, 93)..lineTo(50, 82)..lineTo(40, 93)..lineTo(30, 82)..close(), p);
        c.drawOval(const Rect.fromLTRB(31, 22, 69, 60), Paint()..color = const Color(0xCC0B0C10));
      default:
        c.drawOval(const Rect.fromLTRB(18, 24, 82, 90), p);
    }
    if (top == 3) c.drawPath(Path()..moveTo(26, 20)..lineTo(22, 0)..lineTo(38, 11)..lineTo(50, -4)..lineTo(62, 11)..lineTo(78, 0)..lineTo(74, 20)..close(), Paint()..color = VColors.gold);
    final glow = body == 3 || top == 5 ? const Color(0xFFFF5A4A) : const Color(0xFFFFF4D0);
    for (var i = 0; i < eyes; i++) {
      final x = eyes == 1 ? 50.0 : 50 + (i - (eyes - 1) / 2) * (eyes > 2 ? 12 : 20), o = Offset(x, eye), r = eyes == 1 ? 9.0 : eyes > 2 ? 4.0 : 6.5;
      c.drawCircle(o, r, Paint()..color = glow);
      c.drawCircle(o + const Offset(0, 1), r * 0.45, Paint()..color = const Color(0xFF14080A));
    }
    if (body != 3) {
      c.drawPath(Path()..moveTo(36, eye + 15)..quadraticBezierTo(50, eye + 25, 64, eye + 15)..close(), Paint()..color = const Color(0xFF1B0A0C));
      tri(41, eye + 15.5, 47, eye + 15.5, 44, eye + 22, Paint()..color = Colors.white);
      tri(53, eye + 15.5, 59, eye + 15.5, 56, eye + 22, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_BeastPaint o) => o.name != name;
}

// ---------------------------------------------------------------- word board

class LetterTile extends StatelessWidget {
  const LetterTile(this.l, this.s, {super.key, this.mine = false, this.lit = false});

  /// A capital is a blank tile.
  final String l;
  final double s;
  final bool mine, lit;
  @override
  Widget build(BuildContext context) {
    final blank = l != l.toLowerCase() || l == '?';
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(s * 0.13),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: mine ? const [Color(0xFFFFF0B8), Color(0xFFE6B93E)] : const [Color(0xFFFBF1DA), Color(0xFFDCC08D)]),
        border: lit ? Border.all(color: VColors.red, width: 2) : null,
        boxShadow: [BoxShadow(color: const Color(0x88000000), blurRadius: s * 0.08, offset: Offset(0, s * 0.05))],
      ),
      child: Stack(children: [
        Center(child: Text(l == '?' ? '' : l.toUpperCase(), style: VText.d(s * 0.64, weight: FontWeight.w900, color: blank ? const Color(0xFFB03030) : const Color(0xFF241A0E)))),
        if (!blank && s > 24) Positioned(right: s * 0.08, bottom: 0, child: Text('${letterWorth(l)}', style: VText.d(math.max(9, s * 0.24), weight: FontWeight.w900, color: const Color(0xFF5A4424)))),
      ]),
    );
  }
}

class WordBoardView extends StatefulWidget {
  const WordBoardView(this.t, {super.key});
  final BoardTable t;
  @override
  State<WordBoardView> createState() => _WordBoardViewState();
}

class _WordBoardViewState extends State<WordBoardView> {
  int at = -1;
  bool down = false, swap = false;

  /// The tiles you laid: their place in your rack, and the letter.
  List<(int, String)> put = [];
  final out = <int>{};
  List<int>? order;

  List<int> _cells(WordBoard g) {
    final l = <int>[], n = g.n;
    for (var i = at; l.length < put.length && i < n * n && (down || i ~/ n == at ~/ n); i += down ? n : 1) {
      if (g.at[i].isEmpty) l.add(i);
    }
    return l;
  }

  Future<void> _tile(WordBoard g, int k) async {
    if (at < 0) return toast(context, 'Tap the square where the word starts first.');
    var l = g.racks[widget.t.me][k];
    if (l == '?') {
      final x = await showDialog<String>(
        context: context,
        builder: (c) => Dialog(
          backgroundColor: VColors.panel,
          shape: cutShape(cut: 14, side: const BorderSide(color: VColors.gold)),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('This tile is', style: VText.d(24, weight: FontWeight.w900)),
              const SizedBox(height: 12),
              SizedBox(width: 300, child: Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [for (final a in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('')) GestureDetector(onTap: () => Navigator.pop(c, a), child: LetterTile(a, 38))])),
            ]),
          ),
        ),
      );
      if (x == null || !mounted) return;
      l = x;
    }
    setState(() => put.add((k, l)));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as WordBoard, me = t.me, n = g.n, mine = t.myTurn, rack = g.racks[me];
    if (put.any((p) => p.$1 >= rack.length) || (at >= 0 && g.at[at].isNotEmpty)) {
      put = [];
      at = -1;
    }
    if (order == null || order!.length != rack.length) order = [for (var i = 0; i < rack.length; i++) i];
    final cells = _cells(g), laid = {for (var i = 0; i < cells.length; i++) cells[i]: put[i].$2};
    final word = put.map((p) => p.$2).join();
    final (bad, points, _, _) = put.isEmpty ? (null, 0, const <String>[], const <int>[]) : g.check(me, at, down, word);
    final w = MediaQuery.sizeOf(context).width;
    return Column(children: [
      TableNote(t, text: !mine ? null : swap ? 'Tap the letters to swap' : at < 0 ? 'Your turn: tap a square to start' : put.isEmpty ? 'Tap your letters. Tap the square again to turn' : bad ?? '$points points'),
      if (g.lastWord.isNotEmpty) Text('Last word: ${g.lastWord.toUpperCase()}. ${g.bag.length} letters left in the bag', style: VText.b(13, color: VColors.white70)),
      Expanded(
        child: Fitted(
          most: 820,
          pad: 6,
          build_: (s) => Container(
            padding: const EdgeInsets.all(5),
            decoration: boardFrame(const Color(0xFF13352C)),
            child: LayoutBuilder(
              builder: (_, b) => GridTable(
                w: n,
                h: n,
                gap: 1.5,
                radius: 3,
                size: b.biggest,
                onTap: (i) {
                  if (g.at[i].isNotEmpty) return;
                  if (laid.containsKey(i) && i != at) return setState(() => put.removeRange(cells.indexOf(i), put.length));
                  setState(() {
                    if (i == at) {
                      down = !down;
                    } else {
                      at = i;
                      put = [];
                    }
                  });
                },
                color: (i) => g.at[i].isNotEmpty ? const Color(0xFF1E4A3E) : switch (g.bonus(i)) { 2 => const Color(0xFF3E87B8), 3 => const Color(0xFF2456A6), 12 => const Color(0xFFC06A7C), 13 => const Color(0xFFC0392B), _ => const Color(0xFF255A4B) },
                on: (i, q) {
                  final l = laid[i];
                  if (l != null) return PopIn(key: ValueKey('p$i$l'), child: LetterTile(l, q, mine: true));
                  if (g.at[i].isNotEmpty) return LetterTile(g.at[i], q, lit: g.last.contains(i));
                  if (i == at) return Icon(down ? Icons.arrow_downward : Icons.arrow_forward, size: q * 0.72, color: VColors.gold);
                  final k = g.bonus(i);
                  return k == 0 || q < 25 ? null : Center(child: i == n * n ~/ 2 ? Icon(Icons.star, size: q * 0.7, color: Colors.white70) : Text('${k > 10 ? k - 10 : k}${k > 10 ? 'W' : 'L'}', style: VText.d(q * 0.42, weight: FontWeight.w900, color: Colors.white70)));
                },
              ),
            ),
          ),
        ),
      ),
      if (w < 620) Text('Blue squares count the letter 2 or 3 times, red ones the word', style: VText.b(12.5, color: VColors.muted)),
      const SizedBox(height: 6),
      SizedBox(
        height: 56,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final k in order!)
            if (k < rack.length)
              GestureDetector(
                onTap: !mine ? null : swap ? () => setState(() => out.contains(k) ? out.remove(k) : out.add(k)) : put.any((p) => p.$1 == k) ? null : () => _tile(g, k),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: Opacity(opacity: put.any((p) => p.$1 == k) ? 0.2 : 1, child: Transform.translate(offset: Offset(0, out.contains(k) ? -9 : 0), child: LetterTile(rack[k], math.min(50, (w - 60) / 7.2), lit: out.contains(k))))),
              ),
        ]),
      ),
      TableActions([
        if (swap) ...[
          tableButton('Swap ${out.length}', out.isNotEmpty && mine
              ? () {
                  t.play('x${[for (final k in out) rack[k]].join()}');
                  setState(() {
                    swap = false;
                    out.clear();
                  });
                }
              : null),
          tableButton('Keep them', () => setState(() {
                swap = false;
                out.clear();
              }), main: false),
        ] else ...[
          IconButton(tooltip: 'Mix', onPressed: () => setState(() => order!.shuffle()), icon: const Icon(Icons.shuffle)),
          IconButton(tooltip: 'Take one back', onPressed: put.isEmpty ? null : () => setState(() => put.removeLast()), icon: const Icon(Icons.undo)),
          tableButton(put.isNotEmpty && bad == null ? 'Play for $points' : 'Play', mine && put.isNotEmpty && bad == null
              ? () {
                  if (t.play('w$at${down ? 'd' : 'a'}:$word')) {
                    setState(() {
                      put = [];
                      at = -1;
                      order = null;
                    });
                  }
                }
              : null, icon: Icons.check),
          if (g.bag.length >= 7) tableButton('Swap', mine ? () => setState(() {
                          swap = true;
                          put = [];
                        }) : null, main: false),
          tableButton('Pass', mine ? () => t.play('pass') : null, main: false),
        ],
      ]),
    ]);
  }
}

// ---------------------------------------------------------------- monster match

const _gems = [Color(0xFFFF5A3C), Color(0xFF38A8FF), Color(0xFF49C95D), Color(0xFFFFC42E), Color(0xFFA864F0)];
const _gemIcon = [Icons.local_fire_department, Icons.water_drop, Icons.eco, Icons.bolt, Icons.nightlight_round];

class MonstersView extends StatefulWidget {
  const MonstersView(this.t, {super.key});
  final BoardTable t;
  @override
  State<MonstersView> createState() => _MonstersViewState();
}

class _MonstersViewState extends State<MonstersView> {
  int from = -1;
  Offset? _down;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as MatchMonsters, me = t.me, mine = t.myTurn, can = mine ? g.moves(me).toSet() : const <String>{}, n = MatchMonsters.n;
    bool swap(int a, int b) {
      final m = can.contains('$a-$b') ? '$a-$b' : can.contains('$b-$a') ? '$b-$a' : '';
      return m.isNotEmpty && t.play(m);
    }

    Widget team(int s) => Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            SizedBox(width: 92, child: Text(seatName(t, s), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800, color: seatColor(s)))),
            SizedBox(width: math.min(360, MediaQuery.sizeOf(context).width - 180), child: ClipRRect(borderRadius: BorderRadius.circular(6), child: TweenAnimationBuilder<double>(tween: Tween(end: g.life[s] / 80), duration: const Duration(milliseconds: 420), builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 13, color: v < 0.3 ? VColors.red : VColors.green, backgroundColor: const Color(0x66000000))))),
            SizedBox(width: 48, child: Text('${g.life[s]}', textAlign: TextAlign.right, style: VText.d(21, weight: FontWeight.w900))),
          ]),
          const SizedBox(height: 5),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final (k, m) in MatchMonsters.monsters.indexed)
              () {
                final full = g.charge[s][k] >= m.$2, go = s == me && can.contains('m$k');
                return GestureDetector(
                  onTap: go ? () => t.play('m$k') : null,
                  child: Tooltip(
                    message: '${m.$1}: hits for ${m.$3}${m.$4 > 0 ? ', heals ${m.$4}' : ''}',
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 60,
                      height: 62,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: ShapeDecoration(color: Color.alphaBlend(_gems[k].withValues(alpha: full ? 0.5 : 0.12), VColors.panel), shape: cutShape(cut: 8, side: BorderSide(color: go ? VColors.gold : _gems[k], width: go ? 2.6 : 1))),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        CustomPaint(size: const Size.square(34), painter: _PetPaint(k)),
                        Text('${math.min(g.charge[s][k], m.$2)}/${m.$2}', style: VText.b(12, weight: FontWeight.w800, color: full ? VColors.gold : VColors.white70)),
                      ]),
                    ),
                  ),
                );
              }(),
          ]),
        ]);

    return Column(children: [
      TableNote(t, mine: 'Your turn: ${g.left} swap${g.left == 1 ? '' : 's'} left'),
      team(1 - me),
      Expanded(
        child: Fitted(
          most: 620,
          build_: (s) => Container(
            padding: const EdgeInsets.all(6),
            decoration: boardFrame(const Color(0xFF191F29), radius: 14),
            child: LayoutBuilder(builder: (_, b) {
              final q = b.maxWidth / n;
              int cell(Offset p) => (p.dy / q).floor().clamp(0, n - 1) * n + (p.dx / q).floor().clamp(0, n - 1);
              return GestureDetector(
                onPanStart: mine ? (d) => _down = d.localPosition : null,
                onPanUpdate: mine
                    ? (d) {
                        final a = _down;
                        if (a == null || (d.localPosition - a).distance < q * 0.45) return;
                        final m = d.localPosition - a, i = cell(a), x = i % n, y = i ~/ n;
                        final j = m.dx.abs() > m.dy.abs() ? (m.dx > 0 ? (x < n - 1 ? i + 1 : i) : (x > 0 ? i - 1 : i)) : (m.dy > 0 ? (y < n - 1 ? i + n : i) : (y > 0 ? i - n : i));
                        _down = null;
                        swap(i, j);
                        setState(() => from = -1);
                      }
                    : null,
                child: GridTable(
                  w: n,
                  h: n,
                  gap: 2,
                  radius: 8,
                  size: b.biggest,
                  onTap: mine
                      ? (i) {
                          if (from >= 0 && swap(from, i)) return setState(() => from = -1);
                          setState(() => from = from == i ? -1 : i);
                        }
                      : null,
                  color: (i) => i == from ? const Color(0xFF5B5132) : (i % n + i ~/ n).isEven ? const Color(0xFF252D39) : const Color(0xFF2A3341),
                  on: (i, q) => TweenAnimationBuilder<double>(
                    key: ValueKey('$i ${g.at[i]} ${g.cleared.contains(i) ? t.log.length : 0}'),
                    tween: Tween(begin: g.cleared.contains(i) ? 1 : 0, end: 0),
                    duration: Duration(milliseconds: 260 + i ~/ n * 24),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, c) => Transform.translate(offset: Offset(0, -v * q * 1.6), child: Opacity(opacity: 1 - v * 0.8, child: c)),
                    child: _Gem(g.at[i], q),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
      team(me),
      SizedBox(height: 26, child: g.combo > 1 ? Text('${g.combo} in a row!', style: VText.d(20, weight: FontWeight.w900, color: VColors.gold)) : null),
    ]);
  }
}

class _Gem extends StatelessWidget {
  const _Gem(this.k, this.q);
  final int k;
  final double q;
  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: q * 0.8,
          height: q * 0.8,
          decoration: ShapeDecoration(
            shape: switch (k) { 0 => const CircleBorder(), 1 => BeveledRectangleBorder(borderRadius: BorderRadius.circular(q * 0.4)), 2 => RoundedRectangleBorder(borderRadius: BorderRadius.circular(q * 0.18)), 3 => BeveledRectangleBorder(borderRadius: BorderRadius.circular(q * 0.2)), _ => const StadiumBorder() },
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(_gems[k % 5], Colors.white, 0.5)!, _gems[k % 5], Color.lerp(_gems[k % 5], Colors.black, 0.35)!]),
            shadows: const [BoxShadow(color: Color(0x66000000), blurRadius: 4, offset: Offset(0, 2))],
          ),
          child: Icon(_gemIcon[k % 5], size: q * 0.44, color: Colors.white.withValues(alpha: 0.92)),
        ),
      );
}

/// The five monsters.
class _PetPaint extends CustomPainter {
  _PetPaint(this.k);
  final int k;
  @override
  void paint(Canvas c, Size z) {
    c.scale(z.width / 100);
    final col = _gems[k], p = Paint()..shader = RadialGradient(center: const Alignment(-0.3, -0.5), radius: 1, colors: [Color.lerp(col, Colors.white, 0.5)!, col, Color.lerp(col, Colors.black, 0.4)!]).createShader(const Rect.fromLTRB(5, 5, 95, 95)), d = Paint()..color = Color.lerp(col, Colors.black, 0.45)!;
    Path poly(List<double> l) {
      final q = Path()..moveTo(l[0], l[1]);
      for (var i = 2; i < l.length; i += 2) {
        q.lineTo(l[i], l[i + 1]);
      }
      return q..close();
    }

    switch (k) {
      case 0:
        c.drawPath(poly([24, 40, 14, 4, 46, 26]), d);
        c.drawPath(poly([76, 40, 86, 4, 54, 26]), d);
      case 1:
        c.drawPath(poly([50, 30, 50, 0, 72, 30]), d);
        c.drawPath(poly([8, 62, -4, 40, 20, 50]), d);
        c.drawPath(poly([92, 62, 104, 40, 80, 50]), d);
      case 2:
        for (final x in const [20.0, 36.0, 52.0, 68.0]) {
          c.drawPath(poly([x, 34, x + 6, 6, x + 14, 32]), d);
        }
      case 3:
        c.drawPath(poly([30, 50, -2, 16, 12, 62]), d);
        c.drawPath(poly([70, 50, 102, 16, 88, 62]), d);
      default:
        c.drawPath(poly([22, 44, 8, 20, 18, 2, 24, 22, 42, 28]), d);
        c.drawPath(poly([78, 44, 92, 20, 82, 2, 76, 22, 58, 28]), d);
    }
    c.drawOval(const Rect.fromLTRB(12, 22, 88, 94), p);
    for (final x in const [36.0, 64.0]) {
      c.drawCircle(Offset(x, 52), 10, Paint()..color = Colors.white);
      c.drawCircle(Offset(x + (x < 50 ? 2 : -2), 54), 5, Paint()..color = const Color(0xFF14161B));
    }
    c.drawPath(Path()..moveTo(36, 70)..quadraticBezierTo(50, 82, 64, 70)..close(), Paint()..color = const Color(0xFF2A0F14));
    c.drawPath(poly([41, 70.5, 47, 70.5, 44, 78]), Paint()..color = Colors.white);
    c.drawPath(poly([53, 70.5, 59, 70.5, 56, 78]), Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_PetPaint o) => o.k != k;
}

// ---------------------------------------------------------------- tank brawl

class BrawlView extends StatefulWidget {
  const BrawlView(this.t, {super.key});
  final BoardTable t;
  @override
  State<BrawlView> createState() => _BrawlViewState();
}

class _BrawlViewState extends State<BrawlView> {
  (int, int)? to, aim;
  int _round = -1;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Brawlbots, me = t.me, mine = t.myTurn, n = Brawlbots.size, k = g.model(me);
    if (_round != g.round) {
      to = aim = null;
      _round = g.round;
    }
    final at = g.at[me], reach = mine ? {for (var y = 0; y < n; y++) for (var x = 0; x < n; x++) if ((x - at.$1).abs() + (y - at.$2).abs() <= k.$2 && g.free((x, y))) (x, y)} : const <(int, int)>{};
    final end = to != null && aim != null ? g.ray(to!, aim!.$1 - to!.$1, aim!.$2 - to!.$2, [...g.at]..[me] = to!, me) : null;
    return Column(children: [
      TableNote(t, mine: to == null ? 'Where do you drive?' : aim == null ? 'Now tap where you shoot' : 'Ready? You all go at once', text: g.life[me] <= 0 && !g.over ? 'You\'re out, and can only watch' : g.picks.containsKey(me) ? 'Waiting for the others' : null),
      Text('${k.$1}: drives ${k.$2}, hits for ${k.$3}, ${math.max(0, g.life[me])} of ${k.$4} life${g.ring > 0 ? '. The edge burns!' : ''}', style: VText.b(13.5, color: g.ring > 0 ? VColors.amber : VColors.white70)),
      Expanded(
        child: Fitted(
          most: 720,
          build_: (s) {
            final q = s.width / n;
            return GestureDetector(
              onTapUp: (d) {
                if (!mine) return;
                final p = ((d.localPosition.dx / q).floor().clamp(0, n - 1), (d.localPosition.dy / q).floor().clamp(0, n - 1));
                setState(() {
                  if (to == null) {
                    if (reach.contains(p)) to = p;
                  } else if (p == to) {
                    to = aim = null;
                  } else {
                    aim = p;
                  }
                });
              },
              child: Container(
                decoration: boardFrame(const Color(0xFF4A4334)),
                clipBehavior: Clip.antiAlias,
                child: TweenAnimationBuilder<double>(
                  key: ValueKey('r${g.round}'),
                  tween: Tween(begin: g.round == 0 ? 1 : 0, end: 1),
                  duration: Duration(milliseconds: g.round == 0 ? 1 : 1700),
                  builder: (_, v, __) => CustomPaint(size: s, painter: _TankPaint(g, v, me, mine && to == null ? reach : const {}, to, end?.$1)),
                ),
              ),
            );
          },
        ),
      ),
      TableActions([
        tableButton('Go', mine && to != null && aim != null ? () => t.play('${to!.$1 - at.$1},${to!.$2 - at.$2},${aim!.$1 - to!.$1},${aim!.$2 - to!.$2}') : null, icon: Icons.local_fire_department, color: VColors.red),
        if (mine && to != null) tableButton('Plan again', () => setState(() => to = aim = null), main: false),
        if (mine && to == null) tableButton('Stay here', () => setState(() => to = at), main: false),
      ]),
    ]);
  }
}

class _TankPaint extends CustomPainter {
  _TankPaint(this.g, this.v, this.me, this.reach, this.to, this.end);
  final Brawlbots g;
  final double v;
  final int me;
  final Set<(int, int)> reach;
  final (int, int)? to, end;
  @override
  void paint(Canvas c, Size s) {
    final n = Brawlbots.size, q = s.width / n;
    Offset mid((int, int) p) => Offset((p.$1 + 0.5) * q, (p.$2 + 0.5) * q);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final r = Rect.fromLTWH(x * q, y * q, q, q);
        c.drawRect(r, Paint()..color = (x + y).isEven ? const Color(0xFF6B6350) : const Color(0xFF645C4A));
        if (g.burns((x, y))) c.drawRect(r, Paint()..color = const Color(0x99D8431F));
        if (reach.contains((x, y))) c.drawRect(r.deflate(q * 0.06), Paint()..color = seatColor(me).withValues(alpha: 0.35));
        if (g.walls.contains((x, y))) {
          c.drawRRect(RRect.fromRectAndRadius(r.deflate(q * 0.05), Radius.circular(q * 0.12)), Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFA9A497), Color(0xFF57534A)]).createShader(r));
          c.drawRRect(RRect.fromRectAndRadius(r.deflate(q * 0.2), Radius.circular(q * 0.08)), Paint()..color = const Color(0x33000000));
        }
      }
    }
    final drive = Curves.easeInOut.transform((v * 2).clamp(0.0, 1.0)), fire = ((v - 0.55) / 0.3).clamp(0.0, 1.0), rest = ((v - 0.85) / 0.15).clamp(0.0, 1.0);
    void tank(int i, Offset o, double turn, {double alpha = 1}) {
      c.save();
      c.translate(o.dx, o.dy);
      c.rotate(turn);
      final col = seatColor(i).withValues(alpha: alpha), dark = Color.lerp(seatColor(i), Colors.black, 0.5)!.withValues(alpha: alpha);
      for (final y in const [-0.33, 0.33]) {
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, y * q), width: q * 0.82, height: q * 0.2), Radius.circular(q * 0.07)), Paint()..color = const Color(0xFF22252B).withValues(alpha: alpha));
      }
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: q * 0.74, height: q * 0.5), Radius.circular(q * 0.1)), Paint()..color = col);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, -q * 0.07, q * 0.56, q * 0.14), Radius.circular(q * 0.04)), Paint()..color = dark);
      c.drawCircle(Offset.zero, q * 0.19, Paint()..color = dark);
      c.restore();
    }

    final shot = {for (final x in g.shots) x.$1: x};
    for (var i = 0; i < g.seats; i++) {
      final gone = g.life[i] <= 0;
      if (gone && (g.out.isEmpty || !shot.containsKey(i) || rest == 1)) {
        if (g.life[i] <= 0) {
          c.drawCircle(mid(g.at[i]), q * 0.3, Paint()..color = const Color(0x66181410));
        }
        continue;
      }
      final d = i < g.drove.length ? g.drove[i] : (g.at[i], g.at[i]), a = mid(d.$1), b = mid(d.$2), x = shot[i];
      final o = Offset.lerp(a, b, drive)!, go = b - a, look = x != null && v > 0.5 ? (mid(x.$3) - mid(x.$2)).direction : go.distance > 1 ? go.direction : x != null ? (mid(x.$3) - mid(x.$2)).direction : (Offset(s.width / 2, s.height / 2) - a).direction;
      tank(i, o, look);
      final full = g.model(i).$4, w = q * 0.8;
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(o.dx - w / 2, o.dy - q * 0.62, w, q * 0.11), const Radius.circular(3)), Paint()..color = const Color(0xAA000000));
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(o.dx - w / 2, o.dy - q * 0.62, w * (g.life[i] / full).clamp(0.0, 1.0), q * 0.11), const Radius.circular(3)), Paint()..color = seatColor(i));
    }
    if (fire > 0 && rest < 1) {
      for (final (i, a, b, who) in g.shots) {
        final p = mid(a), e = mid(b), h = Offset.lerp(p, e, fire)!;
        c.drawLine(Offset.lerp(p, e, math.max(0, fire - 0.35))!, h, Paint()
          ..strokeWidth = q * 0.1
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(seatColor(i), Colors.white, 0.5)!.withValues(alpha: 1 - rest));
        if (fire == 1) {
          c.drawCircle(e, q * (who >= 0 ? 0.55 : 0.28) * (0.5 + rest), Paint()..color = (who >= 0 ? const Color(0xFFFF8A2A) : const Color(0xFFD8D0C0)).withValues(alpha: (1 - rest) * 0.85));
        }
      }
    }
    if (to != null) {
      if (end != null) {
        c.drawLine(mid(to!), mid(end!), Paint()
          ..strokeWidth = q * 0.07
          ..color = const Color(0xCCFFFFFF));
        c.drawCircle(mid(end!), q * 0.26, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colors.white);
      }
      tank(me, mid(to!), end == null ? 0 : (mid(end!) - mid(to!)).direction, alpha: 0.6);
    }
  }

  @override
  bool shouldRepaint(_TankPaint o) => true;
}

// ---------------------------------------------------------------- lane blitz

const _unitIcon = [Icons.directions_run, Icons.shield, Icons.gps_fixed, Icons.local_fire_department, Icons.landscape];

class BlitzView extends StatelessWidget {
  const BlitzView(this.t, {super.key});
  final BoardTable t;
  @override
  Widget build(BuildContext context) {
    final g = t.g! as BlitzLeague, me = t.me, mine = t.myTurn, can = mine ? g.moves(me) : const <String>[], picked = g.picks[me];
    return Column(children: [
      TableNote(t, text: g.over ? null : mine ? 'What do you send?' : picked == null ? null : picked == 'save' ? 'You save your energy' : '${BlitzLeague.units[int.parse(picked.substring(1))].name} is on the way'),
      Text('Round ${math.min(45, g.round + 1)} of 45', style: VText.b(13, color: VColors.muted)),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: LayoutBuilder(
            builder: (_, b) => Center(
              child: Container(
                height: math.min(b.maxHeight, 330),
                decoration: boardFrame(const Color(0xFF26402B), radius: 14),
                clipBehavior: Clip.antiAlias,
                child: TweenAnimationBuilder<double>(
                  key: ValueKey('f${g.round}'),
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: g.film.isEmpty ? 1 : 1500),
                  builder: (_, v, __) => CustomPaint(size: Size.infinite, painter: _LanePaint(g, v, me)),
                ),
              ),
            ),
          ),
        ),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.bolt, color: VColors.amber),
        for (var i = 0; i < 10; i++) Container(width: 20, height: 12, margin: const EdgeInsets.symmetric(horizontal: 2), transform: Matrix4.skewX(-0.3), color: i < g.energy[me] ? VColors.amber : VColors.line),
        Text('  ${g.energy[me]}', style: VText.d(22, weight: FontWeight.w900, color: VColors.amber)),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 14),
        child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
          for (final (i, u) in BlitzLeague.units.indexed)
            () {
              final ok = can.contains('u$i');
              return Opacity(
                opacity: ok || picked == 'u$i' ? 1 : 0.42,
                child: Material(
                  color: VColors.panel,
                  shape: cutShape(cut: 9, side: BorderSide(color: picked == 'u$i' ? VColors.gold : ok ? seatColor(me) : VColors.line, width: 1.6)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: ok ? () => t.play('u$i') : null,
                    child: SizedBox(
                      width: 92,
                      height: 88,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(_unitIcon[i], size: 30, color: seatColor(me)),
                        const SizedBox(height: 4),
                        Text(u.name, style: VText.b(14, weight: FontWeight.w800)),
                        Text('${u.cost} energy', style: VText.b(12.5, color: VColors.amber)),
                      ]),
                    ),
                  ),
                ),
              );
            }(),
          Material(
            color: VColors.panel,
            shape: cutShape(cut: 9, side: BorderSide(color: picked == 'save' ? VColors.gold : VColors.lineHi, width: 1.6)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: mine ? () => t.play('save') : null, child: SizedBox(width: 92, height: 88, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.savings_outlined, size: 30), const SizedBox(height: 4), Text('Save up', style: VText.b(14, weight: FontWeight.w800))]))),
          ),
        ]),
      ),
    ]);
  }
}

class _LanePaint extends CustomPainter {
  _LanePaint(this.g, this.v, this.me);
  final BlitzLeague g;
  final double v;
  final int me;
  @override
  void paint(Canvas c, Size s) {
    // Your side is always on the left.
    final flip = me == 1, left = math.max(s.width * 0.09, 44.0), w = s.width - left * 2, road = s.height * 0.62;
    double x(num p) => left + (flip ? 1 - p / BlitzLeague.lane : p / BlitzLeague.lane) * w;
    c.drawRect(Rect.fromLTWH(0, road - s.height * 0.16, s.width, s.height * 0.34), Paint()..color = const Color(0xFF8A7350));
    c.drawRect(Rect.fromLTWH(0, road - s.height * 0.16, s.width, 4), Paint()..color = const Color(0xFF6B5738));
    for (var i = 0; i < 14; i++) {
      c.drawCircle(Offset((i * 97 % 100) / 100 * s.width, s.height * (i.isEven ? 0.14 + i % 5 * 0.05 : 0.92)), 7 + i % 4 * 4, Paint()..color = const Color(0xFF1C3322));
    }
    void text(String t, Offset o, double z, Color col) {
      final p = TextPainter(text: TextSpan(text: t, style: VText.d(z, weight: FontWeight.w900, color: col)), textDirection: TextDirection.ltr)..layout();
      p.paint(c, o - Offset(p.width / 2, p.height / 2));
    }

    for (var b = 0; b < 2; b++) {
      final o = Offset(b == me ? left * 0.52 : s.width - left * 0.52, road - s.height * 0.1), k = left * 0.42, p = Paint()..color = seatColor(b);
      c.drawPath(Path()..moveTo(o.dx - k, o.dy + s.height * 0.2)..lineTo(o.dx - k, o.dy - k)..lineTo(o.dx - k * 0.4, o.dy - k)..lineTo(o.dx, o.dy - k * 1.9)..lineTo(o.dx + k * 0.4, o.dy - k)..lineTo(o.dx + k, o.dy - k)..lineTo(o.dx + k, o.dy + s.height * 0.2)..close(), p);
      c.drawRect(Rect.fromCenter(center: o + Offset(0, s.height * 0.12), width: k * 0.7, height: s.height * 0.16), Paint()..color = const Color(0xFF14171D));
      text('${g.base[b]}', Offset(o.dx, o.dy - k * 2.5), 22, Colors.white);
    }
    final f = g.film;
    final now = f.isEmpty ? [for (final u in g.field) (u.owner, u.kind, u.x, u.life)] : f[(v * (f.length - 1)).floor()];
    for (final (i, (own, kind, px, life)) in now.indexed) {
      if (life <= 0) continue;
      final u = BlitzLeague.units[kind], r = kind == 4 ? 25.0 : kind == 1 ? 19.0 : 16.0, o = Offset(x(px), road + (i % 3 - 1) * 15.0), col = seatColor(own);
      c.drawOval(Rect.fromCenter(center: o + Offset(0, r), width: r * 1.8, height: r * 0.6), Paint()..color = const Color(0x66000000));
      c.drawCircle(o, r, Paint()..shader = RadialGradient(center: const Alignment(-0.4, -0.5), colors: [Color.lerp(col, Colors.white, 0.4)!, col, Color.lerp(col, Colors.black, 0.4)!]).createShader(Rect.fromCircle(center: o, radius: r)));
      final ic = _unitIcon[kind], tp = TextPainter(text: TextSpan(text: String.fromCharCode(ic.codePoint), style: TextStyle(fontFamily: ic.fontFamily, package: ic.fontPackage, fontSize: r * 1.2, color: Colors.white)), textDirection: TextDirection.ltr)..layout();
      tp.paint(c, o - Offset(tp.width / 2, tp.height / 2));
      c.drawRect(Rect.fromLTWH(o.dx - r, o.dy - r - 8, r * 2, 4), Paint()..color = const Color(0xAA000000));
      c.drawRect(Rect.fromLTWH(o.dx - r, o.dy - r - 8, r * 2 * (life / u.life).clamp(0.0, 1.0), 4), Paint()..color = VColors.green);
    }
  }

  @override
  bool shouldRepaint(_LanePaint o) => true;
}
