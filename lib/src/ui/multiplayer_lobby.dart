// VALOWISH 41.0: Multiplayer's lobby, laid out like VALORANT's: your party as tall
// banners, the play menu on the left, one big button under it.
part of 'multiplayer_screen.dart';

/// Who plays, what, for how much, and with whom. Works before there is a party
/// too: what you pick is what the party starts with.
class _LobbyStage extends StatelessWidget {
  const _LobbyStage();

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) => ListenableBuilder(listenable: Listenable.merge([Mp.instance, People.instance, VwFriends.instance]), builder: (context, _) => _body(context, s)));

  Widget _body(BuildContext context, AppScope s) {
    final mp = Mp.instance;
    if (mp.game.isEmpty && !mp.inRoom) {
      final c = _choices().first;
      mp.game = c.key;
      mp.gameName = c.name;
    }
    final c = _choice(mp.game);
    final edit = !mp.inRoom || (mp.isHost && !mp.searching);
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 860;
      final menu = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LobbyMode(
          title: mp.mode == 'players' && mp.anyGame && !mp.searching && (mp.isHost || !mp.inRoom) ? 'Any game' : mp.gameName.isEmpty ? 'Joining' : mp.gameName,
          sub: kMpModes.firstWhere((m) => m.$1 == mp.mode, orElse: () => kMpModes.first).$2,
          art: c == null ? null : _GameArt(c),
          height: wide ? 116 : 96,
          onTap: edit ? () => _playMenu(context) : null,
        ),
        ..._rows(context, s, edit),
      ]);
      final banners = LobbyBanners(height: wide ? (MediaQuery.sizeOf(context).height * 0.44).clamp(300, 440).toDouble() : 262, children: _people(context, s));
      final center = Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(height: wide ? 26 : 10),
        banners,
        SizedBox(height: wide ? 22 : 16),
        _Go(s: s),
        const SizedBox(height: 8),
      ]);
      return LobbyBackdrop(
        child: Padding(
          padding: EdgeInsets.all(wide ? 22 : 12),
          child: wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 236, child: Padding(padding: const EdgeInsets.only(top: 40), child: menu)),
                  Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: center)),
                  if (box.maxWidth >= 1120) SizedBox(width: 236, child: Padding(padding: const EdgeInsets.only(top: 40), child: _HowTo(c: c))),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  LobbyMode(
                    title: mp.mode == 'players' && mp.anyGame && !mp.searching && (mp.isHost || !mp.inRoom) ? 'Any game' : mp.gameName.isEmpty ? 'Joining' : mp.gameName,
                    sub: kMpModes.firstWhere((m) => m.$1 == mp.mode, orElse: () => kMpModes.first).$2,
                    art: c == null ? null : _GameArt(c),
                    height: 92,
                    onTap: edit ? () => _playMenu(context) : null,
                  ),
                  center,
                  ..._rows(context, s, edit),
                ]),
        ),
      );
    });
  }

  // ---------------------------------------------------------------- the banners

  List<Widget> _people(BuildContext context, AppScope s) {
    final mp = Mp.instance;
    if (!mp.inRoom) {
      final n = mp.bots.length;
      return [
        LobbyBanner(art: _bannerArt(s, myPicture(s)), name: s.cloud.username.isEmpty ? 'You' : nameOf(s.cloud.username), status: 'READY', accent: const Color(0xFFE6C599)),
        for (var i = 0; i < n; i++) _bot(context, mp.bots[i], edit: true),
        for (var i = n + 1; i < mp.maxPlayers; i++) LobbyBanner(onTap: () => _inviteDialog(context)),
      ];
    }
    final l = [...mp.byJoin]..sort((a, b) => a.name == mp.me ? -1 : b.name == mp.me ? 1 : 0);
    return [
      for (final p in l)
        if (isBot(p.name))
          _bot(context, p.name, edit: mp.isHost && !mp.searching)
        else
          () {
            final me = p.name == mp.me, ok = p.ready || p.host, w = mp.wins[p.name] ?? 0;
            return LobbyBanner(
              art: _bannerArt(s, me ? myPicture(s) : p.pfp.isNotEmpty ? p.pfp : People.instance.pfp(p.name)),
              name: me ? 'You' : nameOf(p.name),
              line: p.host ? 'Leader' : '',
              status: ok ? 'READY' : 'NOT READY',
              statusColor: ok ? const Color(0xFF39D9A7) : const Color(0xFFB9C4CC),
              accent: p.host ? const Color(0xFFE6C599) : ok ? const Color(0xFF39D9A7) : const Color(0xFF7D8A95),
              badge: w > 0 ? '$w won' : '',
              top: p.host ? const _Crown(size: 22) : null,
              onTap: me ? null : () => openPerson(context, p.name),
              corner: mp.isHost && !me
                  ? PopupMenuButton<String>(
                      tooltip: 'More',
                      icon: const Icon(Icons.more_vert, size: 19, color: Colors.white, shadows: [Shadow(blurRadius: 6)]),
                      onSelected: (v) async {
                        if (v == 'profile') openPerson(context, p.name);
                        if (v == 'crown') mp.crown(p.name);
                        if (v == 'kick' && await confirm(context, title: 'Remove ${nameOf(p.name)}?', message: 'They leave your party. You can invite them again.', ok: 'Remove', danger: true)) mp.kick(p.name);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'profile', child: Text('Open profile')),
                        PopupMenuItem(value: 'crown', child: Text('Make leader')),
                        PopupMenuItem(value: 'kick', child: Text('Remove from the party')),
                      ],
                    )
                  : null,
            );
          }(),
      for (var i = l.length; i < mp.maxPlayers; i++) LobbyBanner(onTap: () => _inviteDialog(context)),
    ];
  }

  Widget _bot(BuildContext context, String b, {required bool edit}) {
    final mp = Mp.instance;
    return LobbyBanner(
      art: _BotArt(b),
      name: nameOf(b),
      line: kMpBotLevels[mp.botLevel.clamp(0, 2)],
      status: 'READY',
      accent: const Color(0xFF8FA3B5),
      corner: edit
          ? IconButton(
              tooltip: 'Remove this bot',
              visualDensity: VisualDensity.compact,
              onPressed: () => mp.inRoom ? mp.removeBot(b) : mp.setBots(mp.bots.length - 1),
              icon: const Icon(Icons.close, size: 17, color: Colors.white70),
            )
          : null,
    );
  }

  // ---------------------------------------------------------------- the menu

  List<Widget> _rows(BuildContext context, AppScope s, bool edit) {
    final mp = Mp.instance;
    final bots = mp.bots.isNotEmpty;
    final fmtName = kMpFormats.firstWhere((f) => f.$1 == mp.format, orElse: () => kMpFormats.first).$2;
    Future<void> pick(String title, List<PlayChoice<int>> l, void Function(int) on) async {
      final v = await showPlayMenu<int>(context, [(title, l)], width: 380);
      if (v != null) on(v);
    }

    final lead = edit && (mp.isHost || !mp.inRoom);
    // With bots the entry has a limit, and they add to what the winner gets.
    final prize = bots ? mpBotPot(mp.entry, mp.botLevel) : 0;
    return [
      LobbyRow(
        label: 'Play',
        value: kMpModes.firstWhere((m) => m.$1 == mp.mode, orElse: () => kMpModes.first).$2,
        icon: switch (mp.mode) { 'players' => Icons.public, 'bots' => Icons.smart_toy_outlined, _ => Icons.group_outlined },
        onTap: lead ? () => pick('Play', [for (final (i, m) in kMpModes.indexed) PlayChoice(i, m.$2, sub: m.$3, on: mp.mode == m.$1, icon: switch (m.$1) { 'players' => Icons.public, 'bots' => Icons.smart_toy_outlined, _ => Icons.group_outlined })], (i) => mp.setMode(kMpModes[i].$1)) : null,
      ),
      if (mp.mode == 'players' && (mp.isHost || !mp.inRoom))
        LobbyRow(
          label: 'Any game',
          value: mp.anyGame ? 'On, the fastest' : 'Only ${mp.gameName}',
          trailing: Switch(
              value: mp.anyGame,
              onChanged: mp.searching
                  ? null
                  : (v) {
                      mp.anyGame = v;
                      mp.touch();
                    }),
        ),
      LobbyRow(
        label: 'Players',
        value: 'Up to ${mp.maxPlayers}',
        icon: Icons.groups_outlined,
        onTap: edit ? () => pick('Players', [for (var n = 2; n <= 8; n++) PlayChoice(n, '$n players', on: mp.maxPlayers == n, locked: mp.inRoom && n < mp.people.length)], mp.setSize) : null,
      ),
      LobbyRow(
        label: 'How you win',
        value: fmtName,
        icon: Icons.flag_outlined,
        onTap: edit
            ? () => pick('How you win', [for (final (i, f) in kMpFormats.indexed) if (f.$1 != 'coop' || bots) PlayChoice(i, f.$2, sub: f.$3, on: mp.format == f.$1)], (i) => mp.setFormat(kMpFormats[i].$1))
            : null,
      ),
      // 45.0: the same round for everyone, where the game allows it.
      LobbyRow(
        label: 'How you play',
        value: Mp.boardOf(mp.game) != null && !(mp.mode == 'players' && mp.anyGame) ? 'At one table' : !canTogether(mp.game) && !(mp.mode == 'players' && mp.anyGame) ? 'Each your own round' : !mp.together ? 'Each your own round' : mp.game.startsWith('gamble:') ? 'Together, ${mp.bank == 'pot' ? 'for the pot' : 'against the house'}' : 'Together, same round',
        icon: Icons.table_restaurant_outlined,
        onTap: edit && (Mp.boardOf(mp.game) == null || (mp.mode == 'players' && mp.anyGame))
            ? () async {
                final can = canTogether(mp.game) || (mp.mode == 'players' && mp.anyGame), gamble = mp.game.startsWith('gamble:') || (mp.mode == 'players' && mp.anyGame);
                final v = await showPlayMenu<String>(context, [
                  ('How you play', [
                    PlayChoice('', 'Each your own round', sub: 'Everyone plays alone, and the scores are compared', on: !mp.together || !can, icon: Icons.person_outline),
                    if (gamble)
                      for (final b in kTgBanks) PlayChoice(b.$1, 'Together, ${b.$2.toLowerCase()}', sub: can ? b.$3 : 'Not for this game', on: can && mp.together && mp.bank == b.$1, locked: !can, icon: b.$1 == 'pot' ? Icons.savings_outlined : Icons.account_balance_outlined)
                    else
                      PlayChoice('house', 'Together, same round', sub: !can ? 'Not for this game' : mp.game == 'mini:range' ? 'The same targets: the first shot takes it' : 'The same question: the fastest gets the most', on: can && mp.together, locked: !can, icon: Icons.table_restaurant_outlined),
                  ]),
                ], width: 420);
                if (v != null) mp.setTogether(v);
              }
            : null,
      ),
      if (mp.mode == 'bots') ...[
        LobbyRow(
          label: 'Bots',
          value: '${mp.bots.length}',
          trailing: edit
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(tooltip: 'One less', visualDensity: VisualDensity.compact, onPressed: mp.bots.length > 1 ? () => mp.setBots(mp.bots.length - 1) : null, icon: const Icon(Icons.remove, size: 18), color: Colors.white),
                  IconButton(tooltip: 'One more', visualDensity: VisualDensity.compact, onPressed: mp.bots.length + math.max(1, mp.people.length) < mp.maxPlayers ? () => mp.setBots(mp.bots.length + 1) : null, icon: const Icon(Icons.add, size: 18), color: Colors.white),
                ])
              : const SizedBox(),
        ),
        LobbyRow(
          label: 'How good they are',
          value: kMpBotLevels[mp.botLevel.clamp(0, 2)],
          icon: Icons.smart_toy_outlined,
          onTap: edit ? () => pick('Bots', [for (final (i, l) in kMpBotLevels.indexed) PlayChoice(i, l, sub: const ['Below your usual', 'Around your usual', 'Your best, and more'][i], on: mp.botLevel == i)], mp.setBotLevel) : null,
        ),
      ],
        LobbyRow(
          label: 'Entry',
          value: mp.mode == 'players' && mp.anyFee > 0 && !mp.searching ? 'Any, up to ${fmt(mp.anyFee)} WishCoins' : mp.entry == 0 ? (bots ? 'Free, win ${fmt(prize)}' : 'Free') : bots ? '${fmt(mp.entry)}, win ${fmt(mp.potOf(math.max(1, mp.inRoom ? mp.people.length : 1)))}' : '${fmt(mp.fee)} WishCoins each',
          icon: Icons.paid_outlined,
          onTap: edit
              ? () async {
                  final v = await showPlayMenu<int>(context, [
                    if (mp.mode == 'players')
                      ('Fastest', [
                        for (final (i, f) in kMpAnyFees.indexed) PlayChoice(-10 - i, 'Any entry up to ${fmt(f)}', sub: 'You play for what the others picked', on: mp.anyFee == f, icon: Icons.bolt, locked: CardBook(s.data).coins < f),
                      ]),
                    ('Entry', [
                      for (final f in kMpFees)
                        if (!bots || f <= kMpBotFee)
                          PlayChoice(f, f == 0 ? 'Free' : '${fmt(f)} WishCoins',
                              sub: bots ? 'Win ${fmt((f * math.max(1, mp.inRoom ? mp.people.length : 1)) + mpBotPot(f, mp.botLevel))}' : f == 0 ? 'Just for fun' : 'The winner takes everyone\'s', on: mp.anyFee == 0 && (bots ? mp.entry : mp.fee) == f),
                      PlayChoice(-1, 'Your own', sub: bots ? 'Up to ${fmt(kMpBotFee)} with bots' : kMpFees.contains(mp.fee) ? 'Up to 10,000,000' : '${fmt(mp.fee)} WishCoins', on: mp.anyFee == 0 && !kMpFees.contains(mp.fee)),
                    ]),
                  ], width: 380);
                  if (v == null || !context.mounted) return;
                  if (v <= -10) {
                    mp.anyFee = kMpAnyFees[-10 - v];
                    mp.setFee(math.min(1000, mp.anyFee));
                    return;
                  }
                  final own = v < 0 ? await _customFee(context, mp.fee) : v;
                  if (own == null) return;
                  mp.anyFee = 0;
                  mp.setFee(own);
                }
              : null,
        ),
      if (mp.mode == 'players' && (mp.isHost || !mp.inRoom))
        LobbyRow(
          label: 'Any entry',
          value: mp.anyFee > 0 ? 'On, up to ${fmt(mp.anyFee)}' : 'Only ${mp.fee == 0 ? 'free' : fmt(mp.fee)}',
          trailing: Switch(
              value: mp.anyFee > 0,
              onChanged: mp.searching || CardBook(s.data).coins < kMpAnyFees.first
                  ? null
                  : (v) {
                      mp.anyFee = v ? kMpAnyFees.lastWhere((f) => f <= 5000 && f <= CardBook(s.data).coins, orElse: () => kMpAnyFees.first) : 0;
                      mp.setFee(v ? math.min(1000, mp.anyFee) : mp.fee);
                    }),
        ),
      if (mp.mode == 'players' && (mp.isHost || !mp.inRoom))
        LobbyRow(
          label: 'Bots if nobody comes',
          value: mp.fee > kMpBotFee ? 'In 40 s, for ${fmt(kMpBotFee)}' : 'In 40 s, same entry',
          trailing: Switch(
              value: mp.fillBots,
              onChanged: (v) {
                mp.fillBots = v;
                mp.touch();
              }),
        ),
      if (mp.inRoom && !mp.local) ...[
        LobbyRow(
          label: 'Party code',
          value: mp.code,
          icon: Icons.copy,
          onTap: () {
            Clipboard.setData(ClipboardData(text: mp.code));
            toast(context, 'Party code copied');
          },
        ),
      ],
      if (mp.inRoom)
        LobbyRow(
          label: 'Leave party',
          icon: Icons.logout,
          danger: true,
          onTap: () async {
            if (!await _mayLeave(context)) return;
            await mp.leave();
            if (context.mounted && _lobbyUp > 0) Navigator.of(context).popUntil((r) => r.settings.name != 'mp-lobby');
          },
        ),
    ];
  }

  /// Who you play with, then what.
  Future<void> _playMenu(BuildContext context) async {
    final mp = Mp.instance;
    final groups = {for (final c in _choices()) c.group};
    final v = await showPlayMenu<String>(context, [
      ('Play', [
        for (final m in kMpModes)
          PlayChoice('mode:${m.$1}', m.$2, sub: m.$3, on: mp.mode == m.$1, icon: switch (m.$1) { 'friends' => Icons.group_outlined, 'players' => Icons.public, _ => Icons.smart_toy_outlined }),
      ]),
      if (mp.mode == 'players') ('Fastest', [PlayChoice('any', 'Any game', sub: 'You get matched sooner', on: mp.anyGame, icon: Icons.bolt)]),
      for (final g in groups)
        (g, [for (final c in _choices()) if (c.group == g) PlayChoice(c.key, c.name, sub: c.sub, on: mp.game == c.key && !(mp.mode == 'players' && mp.anyGame), icon: c.icon)]),
    ]);
    if (v == null) return;
    if (v.startsWith('mode:')) {
      mp.setMode(v.substring(5));
      // Then the game, in the same go.
      if (context.mounted) await _playMenu(context);
      return;
    }
    if (v == 'any') {
      mp.anyGame = true;
      mp.touch();
      return;
    }
    mp.anyGame = false;
    mp.setGame(v, _choice(v)!.name);
    mp.touch();
  }
}

/// Someone's picture filling their banner: the tall card when it is one.
Widget _bannerArt(AppScope s, String pfp) {
  final id = pictureId(pfp);
  if (id.isEmpty) return const ColoredBox(color: Color(0xFF1A2530), child: Align(alignment: Alignment(0, -0.4), child: Icon(Icons.person, size: 54, color: Colors.white38)));
  if (!id.contains(':') || id.startsWith('playercards:')) {
    s.catalog.ensure('playercards');
    final it = s.catalog.item(id.contains(':') ? id : 'playercards:${id.toLowerCase()}');
    if (it.known) return webImage(it.icon.isNotEmpty ? it.icon : it.small, fit: BoxFit.cover);
  }
  return Stack(fit: StackFit.expand, children: [
    const ColoredBox(color: Color(0xFF1A2530)),
    // A square picture: itself, large and dim, fills what it doesn't reach.
    Opacity(opacity: 0.35, child: PicArt(pfp: pfp)),
    Align(alignment: Alignment.topCenter, child: AspectRatio(aspectRatio: 1, child: PicArt(pfp: pfp))),
  ]);
}

class _BotArt extends StatelessWidget {
  const _BotArt(this.name);
  final String name;
  @override
  Widget build(BuildContext context) {
    final c = botColor(name);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c, Color.lerp(c, const Color(0xFF0B1118), 0.75)!])),
      child: const Align(alignment: Alignment(0, -0.42), child: FractionallySizedBox(widthFactor: 0.56, child: FittedBox(child: Icon(Icons.smart_toy, color: Colors.white)))),
    );
  }
}

/// What the game is and how it's won, on the right of a big screen.
class _HowTo extends StatelessWidget {
  const _HowTo({required this.c});
  final _Choice? c;
  @override
  Widget build(BuildContext context) {
    final mp = Mp.instance, n = math.max(1, mp.inRoom ? mp.people.length : 1);
    final any = mp.mode == 'players' && mp.anyGame;
    if (c == null && !any) return const SizedBox();
    Widget line(String a, String b) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a, style: VText.b(12, weight: FontWeight.w700, color: const Color(0xFFE6C599))), Text(b, style: VText.b(13, color: Colors.white))]),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: const Color(0xCC111922), border: Border.all(color: Colors.white12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(any ? 'Any game' : mp.gameName.toUpperCase(), style: VText.d(22, weight: FontWeight.w900, color: Colors.white)),
        const SizedBox(height: 4),
        Text(any ? 'Whatever the others are waiting for. If nobody is, you get ${mp.gameName}.' : c!.sub, style: VText.b(13, color: Colors.white70)),
        line('How to win', switch (mp.format) { 'teams' => 'Two teams. The team with the better average wins.', 'coop' => 'Your party plays together. Beat the bots\' average.', _ => any ? 'The best score wins.' : _rule(mp.game) }),
        line('Time', !any && mp.game.startsWith('gamble:') ? '3 minutes' : !any && Mp.boardOf(mp.game) != null ? 'Until someone wins, 45 minutes at most' : 'Up to 5 minutes'),
        line('For the winner', mp.bots.isNotEmpty ? '${fmt(mp.potOf(n))} WishCoins. ${kMpBotLevels[mp.botLevel.clamp(0, 2)]} bots add ${fmt(mpBotPot(mp.entry, mp.botLevel))} of them.' : mp.fee == 0 ? 'Just for fun' : '${fmt(mp.fee * math.max(2, n))} WishCoins so far'),
        line('XP', 'Every match, more the better you play, and more again when you win'),
      ]),
    );
  }
}

/// The big button: what it does depends on who you play with and who you are.
class _Go extends StatelessWidget {
  const _Go({required this.s});
  final AppScope s;

  @override
  Widget build(BuildContext context) {
    final mp = Mp.instance, coins = CardBook(s.data).coins;
    final short = mp.entry - coins;
    String need() => 'You need ${fmt(short)} more WishCoins';
    void hit() => HapticFeedback.mediumImpact();

    if (mp.searching) {
      final sec = mp.searchSince == 0 ? 0 : math.max(0, (DateTime.now().millisecondsSinceEpoch - mp.searchSince) ~/ 1000);
      final n = mp.people.length;
      return Column(children: [
        LobbyButton(
          label: mp.isHost ? 'Cancel  ${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}' : 'LOOKING FOR PLAYERS',
          color: const Color(0xFF2F8F7E),
          sub: n > 1 && mp.isHost ? '$n in. It starts by itself in a moment.' : mp.lookingNow > 1 ? '${mp.lookingNow} looking right now' : 'Looking for players',
          onTap: mp.isHost ? mp.stopSearch : null,
        ),
        if (mp.isHost && n >= 2 && mp.readyAll) TextButton(onPressed: mp.hostStart, child: Text('Start now', style: VText.b(14, weight: FontWeight.w800, color: Colors.white))),
      ]);
    }
    // Members say they're ready.
    if (mp.inRoom && !mp.isHost) {
      final can = mp.gameName.isNotEmpty && (mp.ready || short <= 0);
      return LobbyButton(
        label: mp.ready ? 'READY' : 'I\'M READY',
        color: const Color(0xFF2F8F7E),
        sub: mp.roomBusy ? 'A match is going on: you\'re in for the next one' : mp.ready ? 'Tap again if you\'re not' : short > 0 ? need() : mp.entry == 0 ? 'Free entry' : '${fmt(mp.entry)} WishCoins are taken when it starts',
        onTap: can
            ? () {
                hit();
                sfxPlay(mp.ready ? 'chip' : 'hit_1');
                mp.setReady(!mp.ready);
              }
            : null,
      );
    }
    final waiting = mp.players.values.where((p) => !p.ready && !p.host).length;
    final wait = 'Waiting for $waiting player${waiting == 1 ? '' : 's'} to be ready';
    switch (mp.mode) {
      case 'players':
        return LobbyButton(
          label: 'Find match',
          sub: waiting > 0 ? wait : short > 0 ? need() : mp.anyFee > 0 ? 'Any entry up to ${fmt(mp.anyFee)} WishCoins, taken when it starts' : mp.fee == 0 ? 'Free entry' : '${fmt(mp.fee)} WishCoins each, taken when it starts',
          onTap: waiting > 0 || short > 0
              ? null
              : () async {
                  hit();
                  if (!mp.inRoom && !await startParty(context, open: false)) return;
                  // The party's channel first, so whoever is found can come in.
                  for (var i = 0; i < 40 && !mp.connected; i++) {
                    await Future<void>.delayed(const Duration(milliseconds: 150));
                  }
                  final e = mp.connected ? mp.startSearch() : 'Couldn\'t connect. Check your connection and try again.';
                  if (e != null && context.mounted) toast(context, e);
                },
        );
      case 'bots':
        return LobbyButton(
          label: 'Start',
          sub: waiting > 0 ? wait : short > 0 ? need() : '${mp.entry == 0 ? 'Free entry' : '${fmt(mp.entry)} WishCoins'}, ${fmt(mp.potOf(math.max(1, mp.inRoom ? mp.people.length : 1)))} for the winner',
          onTap: waiting > 0 || short > 0 || mp.bots.isEmpty
              ? null
              : () async {
                  hit();
                  if (!mp.inRoom) {
                    _bindMoney(s);
                    final u = s.cloud.username.toLowerCase();
                    await mp.open('', u.isEmpty ? 'you' : u, host: true, gameKey: mp.game, title: mp.gameName, entry: mp.fee, size: mp.maxPlayers, picture: myPicture(s), local: true);
                  }
                  final e = mp.hostStart();
                  if (e != null && context.mounted) toast(context, e);
                },
        );
      default:
        final n = mp.players.length;
        if (!mp.inRoom || n < 2) {
          return LobbyButton(
            label: 'Invite friends',
            sub: mp.inRoom ? 'You need at least 2 players' : 'Your party stays together between games',
            onTap: () {
              hit();
              _inviteDialog(context);
            },
          );
        }
        return LobbyButton(
          label: 'Start',
          sub: waiting > 0 ? wait : short > 0 ? need() : mp.entry == 0 ? 'Free entry' : '${fmt(mp.entry)} WishCoins each, ${fmt(mp.entry * mp.people.length)} for the winner',
          onTap: waiting > 0 || short > 0
              ? null
              : () {
                  hit();
                  final e = mp.hostStart();
                  if (e != null) toast(context, e);
                },
        );
    }
  }
}

/// Invite friends: the game's window, with your VALOWISH friends in it.
Future<void> _inviteDialog(BuildContext context) async {
  final s = AppScope.of(context);
  if (!_signedIn(context, s)) return;
  VwFriends.instance.load();
  await showDialog<void>(context: context, builder: (_) => const LobbyDialog(title: 'Invite friends', width: 560, child: _InviteWindow()));
}

class _InviteWindow extends StatefulWidget {
  const _InviteWindow();
  @override
  State<_InviteWindow> createState() => _InviteWindowState();
}

class _InviteWindowState extends State<_InviteWindow> {
  final c = TextEditingController();
  String q = '';

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _send(String u) {
    if (u.trim().isEmpty) return;
    inviteToParty(context, u);
    c.clear();
    setState(() => q = '');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([VwFriends.instance, Mp.instance, Notices.instance, People.instance]),
        builder: (context, _) {
          final mp = Mp.instance;
          final l = [for (final f in VwFriends.instance.friends) if (q.isEmpty || '${f['username']} ${f['name'] ?? ''}'.toLowerCase().contains(q)) '${f['username']}'.toLowerCase()];
          final said = {for (final n in Notices.instance.of('party')) if (n.m['code'] == null && DateTime.now().difference(n.at).inMinutes < 2) n.from};
          return Padding(
            padding: const EdgeInsets.all(18),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: c,
                    style: VText.b(15, color: Colors.white),
                    onChanged: (v) => setState(() => q = v.trim().toLowerCase().replaceFirst('@', '')),
                    onSubmitted: _send,
                    decoration: const InputDecoration(isDense: true, filled: true, fillColor: Color(0xFF16212C), hintText: 'Search, or any username', hintStyle: TextStyle(color: Colors.white54)),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF4F9C8D), foregroundColor: Colors.white, disabledBackgroundColor: const Color(0xFF2A3742), shape: const RoundedRectangleBorder(), padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16)),
                  onPressed: q.isEmpty ? null : () => _send(c.text),
                  child: const Text('Invite'),
                ),
              ]),
              const SizedBox(height: 14),
              if (l.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(q.isEmpty ? 'Your VALOWISH friends show here. You can also type anyone\'s username.' : 'No friend matches. Invite sends it to @$q.', style: VText.b(14, color: Colors.white70)),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: l.length,
                    itemBuilder: (_, i) {
                      final u = l[i], here = mp.players.containsKey(u), no = said.contains(u), sent = mp.invited.containsKey(u);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Material(
                          color: const Color(0xFF222D38),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                            child: Row(children: [
                              PersonPic(u, size: 32),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(children: [TextSpan(text: nameOf(u), style: VText.b(15, weight: FontWeight.w800, color: Colors.white)), TextSpan(text: '  @$u', style: VText.b(13, color: Colors.white54))]),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              TextButton(
                                onPressed: here ? null : () => inviteToParty(context, u),
                                child: Text(here ? 'In the party' : no ? 'Can\'t join now' : sent ? 'Invited' : 'Invite', style: VText.b(14, weight: FontWeight.w800, color: no ? const Color(0xFFF2B33D) : const Color(0xFF39D9A7))),
                              ),
                            ]),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              if (mp.inRoom && !mp.local) ...[
                const SizedBox(height: 14),
                LobbyRow(
                  label: 'Or share the party code',
                  value: mp.code,
                  icon: Icons.copy,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: mp.code));
                    toast(context, 'Party code copied');
                  },
                ),
              ],
            ]),
          );
        },
      );
}
