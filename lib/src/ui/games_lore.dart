// VALOWISH 46.0: the agents and what they are to each other. Only what Riot has
// shown or said in the game, in our own words; what isn't confirmed says so.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/discover_data.dart';
import 'board_page.dart' show agentFace;
import 'games_valorant.dart' show playableAgents;
import 'minigames_guess.dart' show kAgentFacts;
import 'net_image.dart';
import 'premium_tabs.dart';
import 'theme.dart';
import 'widgets.dart';

const _kinds = {'love': ('Together', Color(0xFFFF5C8A), Icons.favorite), 'friend': ('Close', Color(0xFF3FD18B), Icons.handshake), 'rival': ('At odds', Color(0xFFFF8A3D), Icons.flash_on), 'past': ('A shared past', Color(0xFFB98CFF), Icons.history), 'maybe': ('Not confirmed', Color(0xFF5FB8FF), Icons.help_outline)};

const _ties = [
  ('Killjoy', 'Raze', 'love', 'A couple, and the first one Riot confirmed.'),
  ('Brimstone', 'Viper', 'past', 'They founded the VALORANT Protocol together. Brimstone is its first agent, Viper its second.'),
  ('Viper', 'Omen', 'past', 'Both worked for Kingdom before he became what he is. He still calls her by her real name, Sabine.'),
  ('Brimstone', 'Omen', 'past', 'Both worked for Kingdom before there was a Protocol.'),
  ('Killjoy', 'Brimstone', 'past', 'Killjoy led research at Kingdom at 18. Brimstone worked there too.'),
  ('Omen', 'Cypher', 'friend', 'Cypher helped Omen find pieces of his lost past.'),
  ('Omen', 'Sova', 'friend', 'Sova helped Omen find pieces of his lost past.'),
  ('Omen', 'Iso', 'friend', 'Iso helped Omen find pieces of his lost past.'),
  ('Omen', 'Clove', 'friend', 'Omen is the one who found Clove.'),
  ('Killjoy', 'KAY/O', 'past', 'KAY/O comes from another future, where a Killjoy built him.'),
  ('KAY/O', 'Reyna', 'rival', 'He was made to fight radiants. She fights for them.'),
  ('Reyna', 'Killjoy', 'rival', 'Reyna has little patience for people who count on machines.'),
  ('Viper', 'Sage', 'rival', 'One heals, the other poisons, and they don\'t see eye to eye.'),
  ('Chamber', 'Neon', 'rival', 'Neon doesn\'t trust him, and lets him know.'),
  ('Fade', 'Cypher', 'rival', 'Before she joined, Fade hunted the Protocol and dug up its secrets, his real name among them.'),
  ('Fade', 'Brimstone', 'rival', 'She blackmailed his agents before she became one of them.'),
  ('Breach', 'Viper', 'past', 'Viper brought him in, in spite of his life of crime.'),
  ('Breach', 'Brimstone', 'rival', 'Their start was a rough one.'),
  ('Hush', 'Sage', 'friend', 'Friends.'),
  ('Hush', 'Fade', 'friend', 'Hush looks up to her.'),
  ('Hush', 'Iso', 'maybe', 'There may be more between them. Riot only hints at it.'),
  ('Jett', 'Phoenix', 'maybe', 'They tease each other all the time. Nothing more is confirmed.'),
  ('Yoru', 'Skye', 'maybe', 'Players see something there. Nothing is confirmed.'),
];

const _story = [
  ('First Light', 'An event that changed the world. Some people got powers from it: the radiants. Radianite became the most wanted thing on Earth.'),
  ('Kingdom', 'The company that turned radianite into energy, and into a fortune. Brimstone, Viper, Omen and Killjoy all worked there once.'),
  ('The VALORANT Protocol', 'Brimstone and Viper start a secret team of radiants and experts from all over the world. Agents get a number in the order they join.'),
  ('The other Earth', 'There is a mirror of our world. Ours is Alpha, theirs is Omega. Their agents look like ours, and they come for our radianite, because theirs is running out.'),
  ('Fade', 'A stranger hunts the Protocol with its own nightmares and blackmails its agents. In the end she joins them.'),
  ('The Legion', 'Omega\'s agents have a team of their own: the VALORANT Legion. From Fade they learn that our side has opened the gate between the worlds.'),
];

class AgentLore extends StatefulWidget {
  const AgentLore({super.key});
  @override
  State<AgentLore> createState() => _AgentLoreState();
}

class _AgentLoreState extends State<AgentLore> {
  String tab = 'ties', on = '';

  Widget _face(String a, double s, {Color color = VColors.lineHi, double wide = 1.5}) {
    final url = agentFace(a);
    return Container(
      width: s,
      height: s,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(shape: BoxShape.circle, color: VColors.raised, border: Border.all(color: color, width: wide)),
      child: url.isEmpty ? Center(child: Text(a[0], style: VText.d(s * 0.45, weight: FontWeight.w900))) : ClipOval(child: webImage(url, fit: BoxFit.cover)),
    );
  }

  Widget _web(List<String> l) => LayoutBuilder(builder: (context, b) {
        final s = math.min(b.maxWidth, 720.0), f = s / (l.length * 0.47 + 1), r = s / 2 - f * 0.6;
        Offset at(int i) => Offset(s / 2, s / 2) + Offset(math.sin(i / l.length * 2 * math.pi), -math.cos(i / l.length * 2 * math.pi)) * r;
        final mine = {for (final t in _ties) if (t.$1 == on || t.$2 == on) ...[t.$1, t.$2]};
        return Center(
          child: SizedBox(
            width: s,
            height: s,
            child: Stack(children: [
              Positioned.fill(child: CustomPaint(painter: _WebPaint(l, at, on))),
              for (final (i, a) in l.indexed)
                Positioned(
                  left: at(i).dx - f / 2,
                  top: at(i).dy - f / 2,
                  child: Tooltip(
                    message: a,
                    child: GestureDetector(
                      onTap: () => setState(() => on = on == a ? '' : a),
                      child: AnimatedOpacity(duration: const Duration(milliseconds: 200), opacity: on.isEmpty || mine.contains(a) || a == on ? 1 : 0.25, child: _face(a, f, color: a == on ? VColors.gold : VColors.lineHi, wide: a == on ? 3 : 1.5)),
                    ),
                  ),
                ),
            ]),
          ),
        );
      });

  Widget _panel(List<AgentInfo> all) {
    if (on.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Tap an agent', style: VText.d(28, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text('You see who they are close to, who they can\'t stand, and where they come from.', style: VText.b(15, color: VColors.white70)),
          const SizedBox(height: 14),
          for (final k in _kinds.values) Padding(padding: const EdgeInsets.only(bottom: 7), child: Row(children: [Container(width: 30, height: 4, color: k.$2), const SizedBox(width: 10), Text(k.$1, style: VText.b(14.5, weight: FontWeight.w700))])),
        ]),
      );
    }
    final a = all.where((x) => x.name == on).firstOrNull, f = kAgentFacts[on], l = [for (final t in _ties) if (t.$1 == on || t.$2 == on) t];
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _face(on, 62, color: VColors.gold, wide: 2),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(on, style: VText.d(32, weight: FontWeight.w900)),
              Text([if (a != null && a.role.isNotEmpty) a.role, if (f != null) f.$2 == 'Unknown' ? 'origin unknown' : f.$2, if (f != null) 'since ${f.$3}'].join(', '), style: VText.b(14, color: VColors.white70)),
            ]),
          ),
        ]),
        if (a != null && a.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(a.description, style: VText.b(14.5, color: VColors.white70))),
        const SizedBox(height: 14),
        if (l.isEmpty) Text('Nothing about their friends or rivals is confirmed yet.', style: VText.b(14.5, color: VColors.muted)),
        for (final t in l)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Material(
              color: VColors.panel2,
              shape: cutShape(cut: 9, side: BorderSide(color: _kinds[t.$3]!.$2.withValues(alpha: 0.7))),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => setState(() => on = t.$1 == on ? t.$2 : t.$1),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    _face(t.$1 == on ? t.$2 : t.$1, 44),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Text(t.$1 == on ? t.$2 : t.$1, style: VText.d(20, weight: FontWeight.w900)),
                          const SizedBox(width: 9),
                          Icon(_kinds[t.$3]!.$3, size: 15, color: _kinds[t.$3]!.$2),
                          Text(' ${_kinds[t.$3]!.$1}', style: VText.b(13, weight: FontWeight.w800, color: _kinds[t.$3]!.$2)),
                        ]),
                        Text(t.$4, style: VText.b(14)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        DiscoverData.instance.ensureAgents();
        final all = playableAgents(), l = kAgentFacts.keys.toList()..sort(), wide = MediaQuery.sizeOf(context).width > 940;
        return Scaffold(
          appBar: AppBar(titleSpacing: 0, title: const Text('Agent Relations')),
          body: SafeArea(
            top: false,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                child: Wrap(spacing: 8, children: [
                  PremiumChip(label: const Text('Who knows whom'), avatar: const Icon(Icons.hub_outlined, size: 17), selected: tab == 'ties', selectedColor: VColors.gold, onSelected: (_) => setState(() => tab = 'ties')),
                  PremiumChip(label: const Text('The story so far'), avatar: const Icon(Icons.auto_stories_outlined, size: 17), selected: tab == 'story', selectedColor: VColors.gold, onSelected: (_) => setState(() => tab = 'story')),
                ]),
              ),
              Expanded(
                child: tab == 'story'
                    ? ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                        for (final (i, x) in _story.indexed)
                          Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 680),
                              child: IntrinsicHeight(
                                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                  SizedBox(width: 34, child: Stack(alignment: Alignment.topCenter, children: [if (i < _story.length - 1) Positioned(top: 14, bottom: 0, child: Container(width: 2, color: VColors.lineHi)), Container(width: 15, height: 15, margin: const EdgeInsets.only(top: 6), decoration: const BoxDecoration(color: VColors.red, shape: BoxShape.circle))])),
                                  Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 22), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(x.$1, style: VText.d(26, weight: FontWeight.w900)), const SizedBox(height: 4), Text(x.$2, style: VText.b(15.5, color: VColors.white70))]))),
                                ]),
                              ),
                            ),
                          ),
                      ])
                    : wide
                        ? Row(children: [Expanded(child: Padding(padding: const EdgeInsets.all(14), child: Center(child: FittedBox(child: SizedBox(width: 720, height: 720, child: _web(l)))))), SizedBox(width: 430, child: SingleChildScrollView(child: _panel(all)))])
                        : ListView(padding: const EdgeInsets.symmetric(horizontal: 8), children: [_web(l), _panel(all), const SizedBox(height: 20)]),
              ),
            ]),
          ),
        );
      });
}

class _WebPaint extends CustomPainter {
  _WebPaint(this.l, this.at, this.on);
  final List<String> l;
  final Offset Function(int i) at;
  final String on;
  @override
  void paint(Canvas c, Size s) {
    for (final t in _ties) {
      final a = l.indexOf(t.$1), b = l.indexOf(t.$2), lit = on.isEmpty || t.$1 == on || t.$2 == on;
      if (a < 0 || b < 0) continue;
      final p = at(a), q = at(b), m = Offset.lerp((p + q) / 2, s.center(Offset.zero), 0.55)!;
      c.drawPath(
          Path()
            ..moveTo(p.dx, p.dy)
            ..quadraticBezierTo(m.dx, m.dy, q.dx, q.dy),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = on.isNotEmpty && lit ? 3.5 : 2
            ..color = _kinds[t.$3]!.$2.withValues(alpha: lit ? 0.85 : 0.1));
    }
  }

  @override
  bool shouldRepaint(_WebPaint o) => o.on != on;
}
