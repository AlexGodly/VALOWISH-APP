// My Info: your profile card, last 5 matches, play insights, the first
// engagement map and your recent matches with full details (rounds, lead,
// buys, combat, hits, weapons, abilities, both teams). From your Riot
// account; everything is worked out on this device from the loaded matches.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/account_cards.dart';
import '../data/discover_data.dart';
import '../data/json_util.dart';
import '../data/match_stats.dart';
import '../riot/riot_client.dart';
import '../data/game_content.dart' show RankTier;
import 'match_details.dart' show openMatchDetails;
import 'match_screen.dart' show queueName, kPartyColors, stackName;
import 'net_image.dart';
import 'profile_picture.dart' show myPicture, PicArt;
import 'profiles.dart' show valowishLook;
import 'theme.dart';
import 'widgets.dart';

/// Profile's first tab: your VALOWISH overview and, on a Riot profile, My Info.
class MyInfoTab extends StatefulWidget {
  const MyInfoTab({super.key, this.top = const [], this.bottom = const [], this.matches = false, this.onOpenMatches});
  /// Overview parts shown above (name, counts) and below the Riot info.
  final List<Widget> top, bottom;
  /// The Matches tab: only your recent matches, with search, filters and details.
  final bool matches;
  final VoidCallback? onOpenMatches;
  @override
  State<MyInfoTab> createState() => _MyInfoTabState();
}

class _MyInfoTabState extends State<MyInfoTab> {
  String query = '', map = '', agent = '', mode = '', result = '';
  String engageMap = '', side = 'all';
  final Set<String> open = {};

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureMaps();
    DiscoverData.instance.ensureAgents();
    DiscoverData.instance.ensureWeapons();
    AccountCards.instance.load();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([DiscoverData.instance, AccountCards.instance]),
      builder: (context, _) => Live(builder: (context, s) {
        final r = s.riot;
        final a = r.active;
        if (a == null || !s.data.isRiotProfile) {
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
            if (!widget.matches) ...widget.top,
            const SizedBox(height: 14),
            Panel(
              accent: VColors.red,
              child: Row(children: [
                const Icon(Icons.insights_outlined, color: VColors.red),
                const SizedBox(width: 12),
                Expanded(child: Text(a == null
                    ? 'Sign in with a Riot account (Profile → Accounts) to see your level, XP, rank, matches and insights here.'
                    : widget.matches
                        ? 'Your matches come from your Riot account. Switch to a Riot profile to see them.'
                        : 'Your level, XP, rank, matches and insights come from your Riot account. Switch to a Riot profile to see them.', style: VText.b(13))),
              ]),
            ),
            if (!widget.matches) ...[const SizedBox(height: 14), ...widget.bottom],
          ]);
        }
        // Once per account per session (it used to ask again on every rebuild
        // when Riot had no rank to give, which made My Info lag).
        if (r.rankInfo == null && !r.profileBusy && r.profileError == null && !a.needsSignIn && _askedProfile.add(a.puuid)) {
          WidgetsBinding.instance.addPostFrameCallback((_) => r.loadProfile(s.content));
        }
        String weaponName(String id) {
          for (final w in s.catalog.weaponList) {
            if (w.id.toLowerCase() == id) return w.name;
          }
          return 'Weapon';
        }

        final all = [for (final m in r.matches) MyMatch.of(m, a.puuid, weaponName: weaponName)].whereType<MyMatch>().toList();
        final dd = DiscoverData.instance;
        String mapName(MyMatch x) => dd.mapByUrl(x.match.map)?.name ?? s.content.named('maps', x.match.map)?.name ?? 'Map';
        String agentName(MyMatch x) => s.content.named('agents', x.agent)?.name ?? 'Agent';
        final shown = all.where((x) {
          if (map.isNotEmpty && mapName(x) != map) return false;
          if (agent.isNotEmpty && agentName(x) != agent) return false;
          if (mode.isNotEmpty && x.match.queue != mode) return false;
          if (result == 'win' && x.won != true) return false;
          if (result == 'loss' && x.won != false) return false;
          if (result == 'draw' && x.won != null) return false;
          if (query.isNotEmpty) {
            final q = query.toLowerCase();
            if (!mapName(x).toLowerCase().contains(q) && !agentName(x).toLowerCase().contains(q) && !queueName(x.match.queue).toLowerCase().contains(q)) return false;
          }
          return true;
        }).toList();
        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 160), children: [
          if (r.profileError != null)
            Panel(accent: VColors.amber, padding: const EdgeInsets.all(12), child: Text(r.profileError!, style: VText.b(13, color: VColors.amber))),
          if (!widget.matches) ...[
            ...widget.top,
            if (widget.top.isNotEmpty) const SizedBox(height: 12),
            RepaintBoundary(child: _ProfileCard(account: a, rank: r.profileFor == a.puuid ? r.rankInfo : null)),
            const SizedBox(height: 12),
            RepaintBoundary(child: _Ranks(rank: r.profileFor == a.puuid ? r.rankInfo : null, loading: r.profileBusy)),
            const SizedBox(height: 12),
            RepaintBoundary(child: LevelPanel(account: a)),
            const SizedBox(height: 14),
          ],
          Row(children: [
            Expanded(child: Text(widget.matches ? 'RECENT MATCHES' : 'MY MATCHES', style: VText.d(22, weight: FontWeight.w900))),
            if (r.profileBusy)
              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            else
              IconButton(tooltip: 'Reload', onPressed: () => r.loadProfile(s.content, force: true), icon: const Icon(Icons.refresh, color: VColors.muted)),
          ]),
          if (all.isEmpty && !r.profileBusy) const Muted('No recent matches.'),
          if (all.isNotEmpty && !widget.matches) ...[
            RepaintBoundary(child: _LastFive(list: all.take(5).toList())),
            const SizedBox(height: 14),
            RepaintBoundary(child: _Insights(list: all, rr: r.rrByMatch, mapName: mapName, agentName: agentName)),
            const SizedBox(height: 14),
            RepaintBoundary(child: _CombatStats(list: all, agentOf: (x) => dd.agents.where((g) => g.id.toLowerCase() == x.agent.toLowerCase()).firstOrNull)),
            const SizedBox(height: 14),
            _EngagementMap(
              list: all,
              mapName: mapName,
              selected: engageMap,
              side: side,
              onMap: (m) => setState(() => engageMap = m),
              onSide: (v) => setState(() => side = v),
            ),
            if (widget.onOpenMatches != null) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                onPressed: widget.onOpenMatches,
                icon: const Icon(Icons.sports_esports_outlined),
                label: Text('SEE ALL ${all.length} RECENT MATCHES'),
              ),
            ],
          ],
          if (all.isNotEmpty && widget.matches) ...[
            Text('Search, filter and tap a match for its rounds, economy, combat and both teams.', style: VText.m(10)),
            const SizedBox(height: 8),
            TextField(
              decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Search map, agent or mode'),
              onChanged: (v) => setState(() => query = v.trim()),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              _pick('Map', map, {for (final x in all) mapName(x)}.toList()..sort(), (v) => setState(() => map = v)),
              _pick('Agent', agent, {for (final x in all) agentName(x)}.toList()..sort(), (v) => setState(() => agent = v)),
              _pick('Mode', mode, {for (final x in all) x.match.queue}.toList(), (v) => setState(() => mode = v), label: queueName),
              for (final o in const [('win', 'WIN'), ('loss', 'LOSS'), ('draw', 'DRAW')])
                FilterChip(label: Text(o.$2), selected: result == o.$1, onSelected: (v) => setState(() => result = v ? o.$1 : '')),
            ]),
            const SizedBox(height: 6),
            Text('${shown.length} OF ${all.length} MATCHES', style: VText.m(10)),
            const SizedBox(height: 8),
            for (final x in shown) ...[
              _MatchCard(
                x: x,
                mapName: mapName(x),
                agentName: agentName(x),
                rr: r.rrByMatch[x.match.id],
                open: open.contains(x.match.id),
                onToggle: () => setState(() => open.contains(x.match.id) ? open.remove(x.match.id) : open.add(x.match.id)),
              ),
              const SizedBox(height: 8),
            ],
            if (r.moreMatches)
              Center(
                child: OutlinedButton.icon(
                  onPressed: r.moreBusy ? null : r.loadMoreMatches,
                  icon: r.moreBusy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.expand_more),
                  label: const Text('LOAD 20 MORE MATCHES'),
                ),
              ),
          ],
          if (!widget.matches && widget.bottom.isNotEmpty) ...[const SizedBox(height: 18), ...widget.bottom],
        ]);
      }),
    );
  }

  Widget _pick(String title, String value, List<String> options, ValueChanged<String> onPick, {String Function(String)? label}) {
    return PopupMenuButton<String>(
      tooltip: title,
      onSelected: onPick,
      itemBuilder: (_) => [
        PopupMenuItem(value: '', child: Text('Any ${title.toLowerCase()}')),
        for (final o in options) PopupMenuItem(value: o, child: Text(label?.call(o) ?? o)),
      ],
      child: Chip(
        avatar: Icon(Icons.filter_list, size: 16, color: value.isEmpty ? VColors.muted : VColors.red),
        label: Text(value.isEmpty ? title.toUpperCase() : (label?.call(value) ?? value).toUpperCase()),
        side: BorderSide(color: value.isEmpty ? VColors.line : VColors.red),
      ),
    );
  }
}

// ------------------------------------------------------------------ profile card

/// Accounts whose level was asked for this session (so a failure doesn't loop).
final Set<String> _askedXp = {};
/// Accounts whose profile (rank, matches) was asked for this session.
final Set<String> _askedProfile = {};

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.account, required this.rank});
  final RiotAccount account;
  final RankInfo? rank;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = AccountCards.instance.of(account.puuid);
    if ((c.at == null || (c.xp == null && _askedXp.add(account.puuid))) && !AccountCards.instance.busy(account.puuid)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => AccountCards.instance.refresh(s.riot.client, account));
    }
    final tier = rank == null ? null : s.content.rank(rank!.tier);
    final peak = rank == null ? null : s.content.rank(rank!.peakTier);
    final color = tier == null ? VColors.red : Color(tier.color);
    final title = c.title.isEmpty ? '' : s.catalog.item('playertitles:${c.title}').name;
    // 17.0: the first section is your VALOWISH one: your VALOWISH name and
    // picture when you're signed in, your Riot account's otherwise. Current and
    // peak rank sit in their own section right under it.
    final vw = s.cloud.user != null && s.cloud.username.isNotEmpty;
    final pic = vw ? myPicture(s) : '';
    // 35.0: the picture (with its crop) and background of your VALOWISH section.
    final look = vw ? valowishLook(s) : (thumb: '', banner: '');
    final banner = look.banner.isEmpty ? c.wideArt : look.banner;
    return ClipPath(
      clipper: ShapeBorderClipper(shape: cutShape(cut: 16)),
      child: Container(
        constraints: const BoxConstraints(minHeight: 170),
        decoration: BoxDecoration(border: Border.all(color: color.withValues(alpha: 0.5))),
        child: Stack(children: [
          if (banner.isNotEmpty) Positioned.fill(child: webImage(banner, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: VColors.panel2))),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [VColors.bg.withValues(alpha: 0.95), VColors.bg.withValues(alpha: 0.55)]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Container(
                width: 74,
                height: 74,
                decoration: BoxDecoration(border: Border.all(color: color, width: 2), color: VColors.panel),
                child: pic.isNotEmpty
                    ? PicArt(pfp: pic, fallback: Padding(padding: const EdgeInsets.all(10), child: Image.asset('assets/branding/valowish-mark-256.png')))
                    : c.smallArt.isEmpty
                        ? Padding(padding: const EdgeInsets.all(10), child: Image.asset('assets/branding/valowish-mark-256.png'))
                        : webImage(c.smallArt, fit: BoxFit.cover),
              ),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (vw) Text('VALOWISH', style: VText.m(9, color: VColors.red)),
                Text(vw ? '@${s.cloud.username}'.toUpperCase() : account.gameName.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(28, weight: FontWeight.w900)),
                Text(vw ? '${account.gameName}#${account.tagLine}${title.isEmpty ? '' : ' · ${title.toUpperCase()}'}' : '#${account.tagLine}${title.isEmpty ? '' : ' · ${title.toUpperCase()}'}', style: VText.m(11, color: VColors.text)),
                const SizedBox(height: 8),
                Wrap(spacing: 14, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  _kv('LEVEL', c.level == null ? (AccountCards.instance.busy(account.puuid) ? '…' : '—') : '${c.level}'),
                  _kv('SERVER', account.region.toUpperCase()),
                ]),
                if (c.xp != null && c.xp!.level > 0) ...[
                  const SizedBox(height: 10),
                  Row(children: [
                    Text('LV ${c.xp!.level}', style: VText.m(10, color: VColors.gold)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(value: c.xp!.progress, minHeight: 8, backgroundColor: VColors.white.withValues(alpha: 0.12), color: VColors.gold),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('LV ${c.xp!.level + 1}', style: VText.m(10, color: VColors.muted)),
                  ]),
                  const SizedBox(height: 3),
                  Text('${fmtInt(c.xp!.xp)} / ${fmtInt(kXpPerLevel)} XP · ${fmtInt(c.xp!.toNext)} XP TO LEVEL ${c.xp!.level + 1}', style: VText.m(9, color: VColors.text)),
                ],
              ])),
            ]),
          ),
        ]),
      ),
    ).withMore(context, rank: rank, peak: peak);
  }

  static Widget _kv(String k, String v, {Color? color}) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(k, style: VText.m(8)),
        Text(v, style: VText.d(16, weight: FontWeight.w900, color: color ?? VColors.text)),
      ]);
}

/// Current and peak rank, each with its logo; the current one with its RR bar.
class _Ranks extends StatelessWidget {
  const _Ranks({required this.rank, this.loading = false});
  final RankInfo? rank;
  final bool loading;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = rank;
    final cur = r == null ? null : s.content.rank(r.tier);
    final peak = r == null ? null : s.content.rank(r.peakTier);
    Widget tile(String label, RankTier? t, {int? rr, String? note}) {
      final c = t == null ? VColors.muted : Color(t.color);
      return Expanded(
        child: Container(
          constraints: const BoxConstraints(minHeight: 96),
          padding: const EdgeInsets.all(12),
          decoration: ShapeDecoration(
            shape: cutShape(cut: 12, side: BorderSide(color: c.withValues(alpha: 0.55))),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.18), VColors.panel]),
          ),
          child: Row(children: [
            SizedBox(
              width: 64,
              height: 64,
              child: t != null && t.icon.isNotEmpty
                  ? webImage(t.icon, errorBuilder: (_, __, ___) => const Icon(Icons.shield_outlined, size: 40, color: VColors.muted))
                  : const Icon(Icons.shield_outlined, size: 40, color: VColors.muted),
            ),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(label, style: VText.m(9)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(t == null ? (loading ? '…' : (r == null ? '—' : 'UNRANKED')) : t.name.toUpperCase(), style: VText.d(20, weight: FontWeight.w900, color: t == null ? VColors.text : c)),
              ),
              if (note != null) ...[
                const SizedBox(height: 4),
                Text(note, style: VText.m(9, color: VColors.text)),
              ],
              if (rr != null && t != null && r!.tier > 2) ...[
                const SizedBox(height: 4),
                ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: (rr / 100).clamp(0.0, 1.0), minHeight: 6, backgroundColor: VColors.line, color: c)),
                const SizedBox(height: 2),
                Text('$rr / 100 RR', style: VText.m(9, color: VColors.text)),
              ],
            ])),
          ]),
        ),
      );
    }

    // Both cards always the same size.
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        tile('CURRENT RANK', cur, rr: r?.rr),
        const SizedBox(width: 8),
        tile('PEAK RANK', peak, note: peak == null ? null : 'HIGHEST RANK REACHED'),
      ]),
    );
  }
}

extension on Widget {
  /// "More profile details" under the card.
  Widget withMore(BuildContext context, {RankInfo? rank, RankTier? peak}) {
    if (rank == null) return this;
    final losses = rank.games - rank.wins;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      this,
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text('MORE PROFILE DETAILS', style: VText.m(10, color: VColors.text)),
          children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              SizedBox(width: 150, child: StatTile('${rank.wins}', 'WINS THIS ACT')),
              SizedBox(width: 150, child: StatTile('$losses', 'LOSSES THIS ACT')),
              SizedBox(width: 150, child: StatTile(rank.games == 0 ? '—' : '${(100 * rank.wins / rank.games).round()}%', 'WIN RATE THIS ACT')),
              SizedBox(width: 150, child: StatTile(rank.lastChange == null ? '—' : '${rank.lastChange! >= 0 ? '+' : ''}${rank.lastChange} RR', 'LAST RR CHANGE')),
              SizedBox(width: 150, child: StatTile(peak?.name.toUpperCase() ?? '—', 'PEAK RANK')),
            ]),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ]);
  }
}


// ------------------------------------------------------------------ level and XP

/// Account level: the level, the bar to the next one, XP into it and left,
/// where the XP came from and what each recent match gave.
class LevelPanel extends StatefulWidget {
  const LevelPanel({super.key, required this.account});
  final RiotAccount account;
  @override
  State<LevelPanel> createState() => _LevelPanelState();
}

class _LevelPanelState extends State<LevelPanel> {
  bool all = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cards = AccountCards.instance;
    final c = cards.of(widget.account.puuid);
    final x = c.xp;
    final busy = cards.busy(widget.account.puuid);
    final refresh = IconButton(
      tooltip: 'Reload level',
      onPressed: busy ? null : () => cards.refresh(s.riot.client, widget.account),
      icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh, color: VColors.muted),
    );
    if (x == null || x.level <= 0) {
      return Panel(
        child: Row(children: [
          const Icon(Icons.military_tech_outlined, color: VColors.muted),
          const SizedBox(width: 12),
          Expanded(child: Text(busy ? 'Reading your level and XP from Riot…' : 'Your level and XP couldn\'t be read yet. Reload to try again.', style: VText.b(13))),
          refresh,
        ]),
      );
    }
    // Keep a copy in the synced data so the website can show the level too.
    final stamp = c.at?.toUtc().toIso8601String() ?? '';
    if (s.data.isRiotProfile && '${asMap(s.data.db['levelSnapshot'])['at'] ?? ''}' != stamp) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        s.data.db['levelSnapshot'] = {'at': stamp, 'riotId': widget.account.riotId, ...x.toJson(), 'history': [for (final h in x.history.take(20)) h.toJson()]};
        s.data.save();
      });
    }
    final recent = x.history;
    final gained = recent.fold<int>(0, (a, h) => a + h.delta);
    final avg = recent.isEmpty ? 0 : (gained / recent.length).round();
    final matchesLeft = avg <= 0 ? null : (x.toNext / avg).ceil();
    final sources = x.bySource.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    final topSource = sources.isEmpty ? 1 : sources.first.value;
    final levelUps = recent.where((h) => h.toLevel > h.fromLevel).length;
    String day(DateTime? t) {
      if (t == null) return '';
      final l = t.toLocal();
      const m = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
      return '${l.day} ${m[l.month - 1]} · ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    }

    final shown = all ? recent : recent.take(5).toList();
    final firstWin = x.nextFirstWin;
    final firstWinReady = firstWin == null || firstWin.isBefore(DateTime.now());
    return Panel(
      accent: VColors.gold,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('ACCOUNT LEVEL', style: VText.m(10))),
          refresh,
        ]),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Container(
            width: 72,
            height: 72,
            alignment: Alignment.center,
            decoration: ShapeDecoration(color: VColors.gold.withValues(alpha: 0.1), shape: cutShape(cut: 12, side: const BorderSide(color: VColors.gold, width: 2))),
            child: FittedBox(child: Padding(padding: const EdgeInsets.all(6), child: Text('${x.level}', style: VText.d(34, weight: FontWeight.w900, color: VColors.gold)))),
          ),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text('LEVEL ${x.level}', style: VText.d(18, weight: FontWeight.w900)),
              const Spacer(),
              Text('LEVEL ${x.level + 1}', style: VText.d(14, weight: FontWeight.w800, color: VColors.muted)),
            ]),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: x.progress),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 10, backgroundColor: VColors.line, color: VColors.gold),
              ),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Text('${fmtInt(x.xp)} / ${fmtInt(kXpPerLevel)} XP', style: VText.m(10, color: VColors.text)),
              const Spacer(),
              Text('${(x.progress * 100).round()}%', style: VText.m(10, color: VColors.gold)),
            ]),
          ])),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _chip('${fmtInt(x.toNext)} XP', 'LEFT TO LEVEL ${x.level + 1}', VColors.gold),
          _chip(matchesLeft == null ? '—' : '≈ $matchesLeft', 'MATCHES TO LEVEL UP', VColors.text),
          _chip(recent.isEmpty ? '—' : '+${fmtInt(avg)} XP', 'AVERAGE PER MATCH', VColors.green),
          _chip('+${fmtInt(gained)} XP', 'LAST ${recent.length} MATCHES', VColors.text),
          _chip('$levelUps', 'LEVEL UPS IN THEM', VColors.text),
          _chip(firstWinReady ? 'READY' : day(firstWin), 'FIRST WIN BONUS', firstWinReady ? VColors.green : VColors.muted),
        ]),
        if (sources.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('WHERE YOUR XP CAME FROM · LAST ${recent.length} MATCHES', style: VText.m(10)),
          const SizedBox(height: 6),
          for (final e in sources)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                SizedBox(width: 130, child: Text(xpSourceName(e.key).toUpperCase(), style: VText.d(13, weight: FontWeight.w800))),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: e.value / topSource, minHeight: 8, backgroundColor: VColors.line, color: _sourceColor(e.key)),
                  ),
                ),
                SizedBox(
                  width: 110,
                  child: Text('${fmtInt(e.value)} XP · ${gained == 0 ? 0 : (100 * e.value / gained).round()}%', textAlign: TextAlign.right, style: VText.m(10, color: VColors.text)),
                ),
              ]),
            ),
        ],
        if (recent.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('XP PER MATCH', style: VText.m(10)),
          const SizedBox(height: 6),
          for (final h in shown)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: VColors.panel2, border: Border.all(color: h.toLevel > h.fromLevel ? VColors.gold.withValues(alpha: 0.6) : VColors.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Text('+${fmtInt(h.delta)} XP', style: VText.d(18, weight: FontWeight.w900, color: VColors.green)),
                  const SizedBox(width: 8),
                  if (h.toLevel > h.fromLevel)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      color: VColors.gold.withValues(alpha: 0.15),
                      child: Text('LEVEL UP ${h.fromLevel} → ${h.toLevel}', style: VText.m(9, color: VColors.gold)),
                    )
                  else if (h.toLevel > 0)
                    Text('LEVEL ${h.toLevel}', style: VText.m(9)),
                  const Spacer(),
                  Text(day(h.at), style: VText.m(9)),
                ]),
                if (h.sources.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    for (final e in h.sources.entries.where((e) => e.value > 0))
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(border: Border.all(color: _sourceColor(e.key).withValues(alpha: 0.5))),
                        child: Text('${xpSourceName(e.key).toUpperCase()} +${fmtInt(e.value)}', style: VText.m(9, color: VColors.text)),
                      ),
                  ]),
                ],
              ]),
            ),
          if (recent.length > 5)
            Center(
              child: TextButton.icon(
                onPressed: () => setState(() => all = !all),
                icon: Icon(all ? Icons.expand_less : Icons.expand_more),
                label: Text(all ? 'SHOW LESS' : 'SHOW ALL ${recent.length} MATCHES'),
              ),
            ),
        ],
        const SizedBox(height: 4),
        Text('Every level costs ${fmtInt(kXpPerLevel)} XP. XP comes from time played, wins and the first win of the day.', style: VText.m(9)),
      ]),
    );
  }

  static Color _sourceColor(String id) => switch (id) {
        'match-win' => VColors.green,
        'first-win-of-the-day' => VColors.gold,
        'time-played' => const VColor(0xFF7EC8E3),
        _ => VColors.violet,
      };

  static Widget _chip(String value, String label, Color color) => Container(
        constraints: const BoxConstraints(minWidth: 130),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: VColors.panel2, border: Border.all(color: VColors.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(value, style: VText.d(18, weight: FontWeight.w900, color: color)),
          Text(label, style: VText.m(8)),
        ]),
      );
}

String fmtInt(int n) {
  final t = n.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < t.length; i++) {
    if (i > 0 && (t.length - i) % 3 == 0) b.write(',');
    b.write(t[i]);
  }
  return n < 0 ? '-$b' : '$b';
}

// ------------------------------------------------------------------ last 5

class _LastFive extends StatelessWidget {
  const _LastFive({required this.list});
  final List<MyMatch> list;
  @override
  Widget build(BuildContext context) {
    final w = list.where((x) => x.won == true).length, l = list.where((x) => x.won == false).length;
    double avg(double Function(MyMatch) f) => list.isEmpty ? 0 : list.map(f).reduce((a, b) => a + b) / list.length;
    final shots = list.fold<int>(0, (a, x) => a + x.shots), head = list.fold<int>(0, (a, x) => a + x.head);
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('LAST ${list.length} MATCHES', style: VText.d(16, weight: FontWeight.w900)),
          const Spacer(),
          Text('${w}W  ${l}L', style: VText.d(16, weight: FontWeight.w900, color: w >= l ? VColors.green : VColors.red)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          for (final x in list)
            Expanded(
              child: Container(
                margin: const EdgeInsets.only(right: 4),
                padding: const EdgeInsets.symmetric(vertical: 6),
                color: (x.won == true ? VColors.green : x.won == false ? VColors.red : VColors.muted).withValues(alpha: 0.2),
                child: Text(x.won == true ? 'W' : x.won == false ? 'L' : 'D', textAlign: TextAlign.center,
                    style: VText.d(16, weight: FontWeight.w900, color: x.won == true ? VColors.green : x.won == false ? VColors.red : VColors.muted)),
              ),
            ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: StatTile('${avg((x) => x.acs).round()}', 'AVG ACS')),
          const SizedBox(width: 6),
          Expanded(child: StatTile('${avg((x) => x.adr).round()}', 'AVG ADR')),
          const SizedBox(width: 6),
          Expanded(child: StatTile(shots == 0 ? '—' : '${(100 * head / shots).round()}%', 'HEADSHOT %')),
        ]),
      ]),
    );
  }
}

// ------------------------------------------------------------------ insights

class _Insights extends StatelessWidget {
  const _Insights({required this.list, required this.rr, required this.mapName, required this.agentName});
  final List<MyMatch> list;
  final Map<String, int> rr;
  final String Function(MyMatch) mapName, agentName;
  @override
  Widget build(BuildContext context) {
    final w = list.where((x) => x.won == true).length, l = list.where((x) => x.won == false).length;
    final rrTotal = list.fold<int>(0, (a, x) => a + (rr[x.match.id] ?? 0));
    final hasRr = list.any((x) => rr.containsKey(x.match.id));
    Widget table(String title, Map<String, List<MyMatch>> groups) {
      final rows = groups.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: VText.m(10, color: VColors.text)),
        const SizedBox(height: 6),
        Row(children: [
          const Expanded(flex: 3, child: SizedBox()),
          for (final h in const ['P', 'W', 'L']) SizedBox(width: 28, child: Text(h, textAlign: TextAlign.center, style: VText.m(9))),
          const Expanded(flex: 3, child: Text('WIN %', textAlign: TextAlign.right, style: TextStyle(fontSize: 9, color: VColors.muted))),
        ]),
        for (final e in rows)
          Builder(builder: (context) {
            final ww = e.value.where((x) => x.won == true).length, ll = e.value.where((x) => x.won == false).length;
            final rate = ww + ll == 0 ? 0.0 : ww / (ww + ll);
            return Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                Expanded(flex: 3, child: Text(e.key.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(14, weight: FontWeight.w800))),
                for (final v in [e.value.length, ww, ll]) SizedBox(width: 28, child: Text('$v', textAlign: TextAlign.center, style: VText.m(11, color: VColors.text))),
                Expanded(
                  flex: 3,
                  child: Row(children: [
                    Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: rate, minHeight: 7, backgroundColor: VColors.line, color: rate >= 0.5 ? VColors.green : VColors.red))),
                    SizedBox(width: 38, child: Text('${(rate * 100).round()}%', textAlign: TextAlign.right, style: VText.m(10, color: VColors.text))),
                  ]),
                ),
              ]),
            );
          }),
      ]);
    }

    final byAgent = <String, List<MyMatch>>{}, byMap = <String, List<MyMatch>>{};
    for (final x in list) {
      byAgent.putIfAbsent(agentName(x), () => []).add(x);
      byMap.putIfAbsent(mapName(x), () => []).add(x);
    }
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('MY PLAY INSIGHTS', style: VText.d(16, weight: FontWeight.w900)),
        Muted('From the ${list.length} matches loaded here. Draws and unknown results are left out of win rates.', size: 10),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: StatTile(w + l == 0 ? '—' : '${(100 * w / (w + l)).round()}%', 'WIN RATE · ${w}W ${l}L')),
          const SizedBox(width: 6),
          Expanded(child: StatTile(hasRr ? '${rrTotal >= 0 ? '+' : ''}$rrTotal RR' : '—', 'RR TOTAL (COMPETITIVE)')),
        ]),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, box) {
          final a = table('BY AGENT', byAgent), m = table('BY MAP', byMap);
          if (box.maxWidth < 620) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 14), m]);
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 20), Expanded(child: m)]);
        }),
      ]),
    );
  }
}

// ------------------------------------------------------------------ combat stats (tracker-style)

/// Your numbers over the loaded matches, like tracker.gg: K/D, KDA, ADR, ACS,
/// headshot rate, first bloods, multi-kills; accuracy per weapon (head, body,
/// legs, damage, kills) and your abilities per agent (casts and kills).
class _CombatStats extends StatefulWidget {
  const _CombatStats({required this.list, required this.agentOf});
  final List<MyMatch> list;
  final AgentInfo? Function(MyMatch) agentOf;
  @override
  State<_CombatStats> createState() => _CombatStatsState();
}

class _CombatStatsState extends State<_CombatStats> {
  String tab = 'overview';
  bool allWeapons = false;

  @override
  Widget build(BuildContext context) {
    final l = widget.list;
    int sum(int Function(MyMatch) f) => l.fold(0, (a, x) => a + f(x));
    final k = sum((x) => x.kills), d = sum((x) => x.deaths), a = sum((x) => x.assists), rounds = sum((x) => x.rounds);
    final dmg = sum((x) => x.damage), score = sum((x) => x.score), h = sum((x) => x.head), b = sum((x) => x.body), lg = sum((x) => x.legs);
    final shots = h + b + lg;
    final fk = sum((x) => x.firstKills), fd = sum((x) => x.firstDeaths), multi = sum((x) => x.multiKillRounds);
    final plants = sum((x) => x.plants), defuses = sum((x) => x.defuses);
    final best = l.isEmpty ? null : l.reduce((p, q) => q.kills > p.kills ? q : p);
    String pct(num v) => '${(v * 100).toStringAsFixed(1)}%';
    String f2(num v) => v.toStringAsFixed(2);
    Widget tile(String v, String label, {Color color = VColors.text}) => StatTile(v, label, color: color);
    Widget grid(List<Widget> tiles) => LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth >= 700 ? 4 : 2;
          final w = (box.maxWidth - 6 * (cols - 1)) / cols;
          return Wrap(spacing: 6, runSpacing: 6, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
        });

    Widget overview() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          grid([
            tile(d == 0 ? '$k' : f2(k / d), 'K/D RATIO', color: k >= d ? VColors.green : VColors.red),
            tile(d == 0 ? '${k + a}' : f2((k + a) / d), 'KDA RATIO'),
            tile('$k / $d / $a', 'KILLS / DEATHS / ASSISTS'),
            tile(rounds == 0 ? '—' : (k / rounds).toStringAsFixed(2), 'KILLS PER ROUND'),
            tile(rounds == 0 ? '—' : (dmg / rounds).round().toString(), 'ADR (DAMAGE / ROUND)'),
            tile(rounds == 0 ? '—' : (score / rounds).round().toString(), 'ACS (COMBAT SCORE)'),
            tile(shots == 0 ? '—' : pct(h / shots), 'HEADSHOT %', color: VColors.gold),
            tile('$fk / $fd', 'FIRST BLOODS / FIRST DEATHS'),
            tile('$multi', '3K+ ROUNDS'),
            tile('$plants / $defuses', 'PLANTS / DEFUSES'),
            tile(l.isEmpty ? '—' : (k / l.length).toStringAsFixed(1), 'KILLS PER MATCH'),
            tile(best == null ? '—' : '${best.kills}', 'MOST KILLS IN A MATCH'),
          ]),
          const SizedBox(height: 12),
          Text('WHERE YOU HIT', style: VText.m(10, color: VColors.text)),
          const SizedBox(height: 6),
          for (final (label, v, c) in [('HEAD', h, VColors.gold), ('BODY', b, VColors.text), ('LEGS', lg, VColors.muted)])
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                SizedBox(width: 48, child: Text(label, style: VText.m(10))),
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: shots == 0 ? 0 : v / shots, minHeight: 9, backgroundColor: VColors.line, color: c))),
                SizedBox(width: 92, child: Text(shots == 0 ? '—' : '${pct(v / shots)} · $v', textAlign: TextAlign.right, style: VText.m(10, color: VColors.text))),
              ]),
            ),
        ]);

    Widget weapons() {
      final hits = <String, List<int>>{}, kills = <String, int>{};
      for (final x in l) {
        for (final e in x.weaponHits.entries) {
          final t = hits.putIfAbsent(e.key, () => [0, 0, 0, 0, 0]);
          for (var i = 0; i < 5; i++) {
            t[i] += e.value[i];
          }
        }
        for (final e in x.killsByWeapon.entries) {
          kills[e.key] = (kills[e.key] ?? 0) + e.value;
        }
      }
      final names = {...hits.keys, ...kills.keys}.where((n) => n != 'Abilities' && n != 'Spike' && n != 'Other').toList()
        ..sort((p, q) => (kills[q] ?? 0).compareTo(kills[p] ?? 0));
      final shown = allWeapons ? names : names.take(8).toList();
      String icon(String n) => DiscoverData.instance.weapons.where((w) => w.name.toLowerCase() == n.toLowerCase()).firstOrNull?.icon ?? '';
      return LayoutBuilder(builder: (context, box) {
        final narrow = box.maxWidth < 520;
        const heads = ['KILLS', 'HS%', 'BODY%', 'LEGS%', 'DMG/RND'];
        Widget stat(String v, String label, Color c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(v, maxLines: 1, style: VText.d(14, weight: FontWeight.w800, color: c)),
              if (narrow) Text(label, style: VText.m(7)),
            ]);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Muted('Hits count for the weapon you carried that round, like tracker.gg.', size: 10),
          const SizedBox(height: 6),
          if (!narrow)
            Row(children: [
              const Expanded(child: SizedBox()),
              for (final hd in heads) SizedBox(width: 62, child: Text(hd, textAlign: TextAlign.right, style: VText.m(8))),
            ]),
          for (final n in shown)
            Builder(builder: (_) {
              final t = hits[n] ?? [0, 0, 0, 0, 0];
              final tot = t[0] + t[1] + t[2];
              String p(int v) => tot == 0 ? '—' : '${(v * 100 / tot).round()}%';
              final vals = [('${kills[n] ?? 0}', VColors.text), (p(t[0]), VColors.gold), (p(t[1]), VColors.text), (p(t[2]), VColors.muted), (t[4] == 0 ? '—' : '${(t[3] / t[4]).round()}', VColors.text)];
              final ic = icon(n);
              final name = Row(children: [
                SizedBox(
                  width: 64,
                  height: 22,
                  child: ic.isEmpty ? const Icon(Icons.gps_fixed, size: 16, color: VColors.muted) : webImage(ic, fit: BoxFit.contain, cacheWidth: 160, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(n.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, style: VText.d(15, weight: FontWeight.w800))),
              ]);
              return Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 6)),
                child: narrow
                    ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        name,
                        const SizedBox(height: 6),
                        Row(children: [for (var i = 0; i < 5; i++) Expanded(child: Align(alignment: Alignment.centerRight, child: stat(vals[i].$1, heads[i], vals[i].$2)))]),
                      ])
                    : Row(children: [
                        Expanded(child: name),
                        for (var i = 0; i < 5; i++) SizedBox(width: 62, child: Align(alignment: Alignment.centerRight, child: stat(vals[i].$1, heads[i], vals[i].$2))),
                      ]),
              );
            }),
        if (names.length > 8)
          TextButton(onPressed: () => setState(() => allWeapons = !allWeapons), child: Text(allWeapons ? 'SHOW FEWER' : 'SHOW ALL ${names.length} WEAPONS')),
        if (names.isEmpty) const Muted('No weapon data in these matches.'),
        ]);
      });
    }

    Widget abilities() {
      // Per agent: casts per ability slot and kills with it.
      final byAgent = <String, (AgentInfo?, Map<String, int>, Map<String, int>, int)>{};
      const castKey = {'Grenade': 'grenadeCasts', 'Ability1': 'ability1Casts', 'Ability2': 'ability2Casts', 'Ultimate': 'ultimateCasts'};
      const killKey = {'Grenade': 'GrenadeAbility', 'Ability1': 'Ability1', 'Ability2': 'Ability2', 'Ultimate': 'Ultimate'};
      for (final x in l) {
        final ag = widget.agentOf(x);
        final e = byAgent[x.agent] ?? (ag, <String, int>{}, <String, int>{}, 0);
        for (final c in castKey.entries) {
          e.$2[c.key] = (e.$2[c.key] ?? 0) + (x.casts[c.value] ?? 0);
        }
        for (final c in killKey.entries) {
          e.$3[c.key] = (e.$3[c.key] ?? 0) + (x.abilityKills[c.value] ?? 0);
        }
        byAgent[x.agent] = (e.$1, e.$2, e.$3, e.$4 + 1);
      }
      final agents = byAgent.values.toList()..sort((p, q) => q.$4.compareTo(p.$4));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final g in agents)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(8),
            decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                if (g.$1 != null && g.$1!.icon.isNotEmpty) SizedBox(width: 30, height: 30, child: webImage(g.$1!.icon)),
                const SizedBox(width: 8),
                Expanded(child: Text((g.$1?.name ?? 'Agent').toUpperCase(), style: VText.d(16, weight: FontWeight.w900))),
                Text('${g.$4} MATCH${g.$4 == 1 ? '' : 'ES'}', style: VText.m(9)),
              ]),
              const SizedBox(height: 6),
              for (final slot in const ['Grenade', 'Ability1', 'Ability2', 'Ultimate'])
                Builder(builder: (_) {
                  final ab = g.$1?.abilities.where((x) => x.slot == slot).firstOrNull;
                  final casts = g.$2[slot] ?? 0, kills = g.$3[slot] ?? 0;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(children: [
                      Container(
                        width: 34,
                        height: 34,
                        padding: const EdgeInsets.all(4),
                        decoration: ShapeDecoration(color: VColors.bg, shape: cutShape(cut: 5, side: const BorderSide(color: VColors.line))),
                        child: ab != null && ab.icon.isNotEmpty ? webImage(ab.icon, fit: BoxFit.contain, cacheWidth: 96) : const Icon(Icons.bolt, size: 18, color: VColors.muted),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            if ((ab?.key ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(right: 6), child: Text(ab!.key, style: VText.m(10, color: VColors.red))),
                            Expanded(child: Text((ab?.name ?? slot).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(14, weight: FontWeight.w800))),
                          ]),
                          const SizedBox(height: 2),
                          Text([
                            '$casts CASTS',
                            if (g.$4 > 0) '${(casts / g.$4).toStringAsFixed(1)} / MATCH',
                            if (kills > 0) '$kills KILL${kills == 1 ? '' : 'S'}',
                          ].join(' · '), style: VText.m(9, color: kills > 0 ? VColors.gold : VColors.text)),
                        ]),
                      ),
                    ]),
                  );
                }),
            ]),
          ),
        if (agents.isEmpty) const Muted('No ability data in these matches.'),
      ]);
    }

    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('MY COMBAT STATS', style: VText.d(16, weight: FontWeight.w900)),
        Muted('Over the ${l.length} matches loaded here.', size: 10),
        const SizedBox(height: 8),
        // One line on every screen size: three equal tabs.
        Row(children: [
          for (final t in const [('overview', 'OVERVIEW', Icons.query_stats), ('weapons', 'WEAPONS', Icons.gps_fixed), ('abilities', 'ABILITIES', Icons.bolt)])
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: t.$1 == 'abilities' ? 0 : 6),
                child: Material(
                  color: tab == t.$1 ? VColors.red.withValues(alpha: 0.18) : VColors.panel2,
                  shape: cutShape(cut: 6, side: BorderSide(color: tab == t.$1 ? VColors.red : VColors.line)),
                  child: InkWell(
                    onTap: () => setState(() => tab = t.$1),
                    child: SizedBox(
                      height: 38,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(t.$3, size: 16, color: tab == t.$1 ? VColors.red : VColors.muted),
                            const SizedBox(width: 6),
                            Text(t.$2, style: VText.m(11, color: tab == t.$1 ? VColors.text : VColors.muted, spacing: 1)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 10),
        switch (tab) { 'weapons' => weapons(), 'abilities' => abilities(), _ => overview() },
      ]),
    );
  }
}

// ------------------------------------------------------------------ first engagement map

class _EngagementMap extends StatelessWidget {
  const _EngagementMap({required this.list, required this.mapName, required this.selected, required this.side, required this.onMap, required this.onSide});
  final List<MyMatch> list;
  final String Function(MyMatch) mapName;
  final String selected, side;
  final ValueChanged<String> onMap, onSide;
  @override
  Widget build(BuildContext context) {
    final dd = DiscoverData.instance;
    final counts = <String, int>{};
    for (final x in list) {
      counts[x.match.map] = (counts[x.match.map] ?? 0) + 1;
    }
    final maps = counts.keys.where((u) => dd.mapByUrl(u) != null).toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    if (maps.isEmpty) return const SizedBox.shrink();
    final url = maps.contains(selected) ? selected : maps.first;
    final info = dd.mapByUrl(url)!;
    final here = list.where((x) => x.match.map == url).toList();
    final eng = [
      for (final x in here)
        for (final e in x.engagements)
          if (side == 'all' || (side == 'attack' && e.attack == true) || (side == 'defense' && e.attack == false)) e,
    ];
    final rounds = here.fold<int>(0, (a, x) => a + x.roundList.where((r) => side == 'all' || (side == 'attack' ? r.attack == true : r.attack == false)).length);
    final fk = eng.where((e) => e.kill).length, fd = eng.where((e) => !e.kill).length;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('FIRST ENGAGEMENT MAP', style: VText.d(16, weight: FontWeight.w900)),
        const Muted('Where you got the first kill (green) or died first (red) in a round.', size: 10),
        const SizedBox(height: 8),
        SizedBox(
          height: 64,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final u in maps)
              Builder(builder: (context) {
                final mi = dd.mapByUrl(u)!;
                final on = u == url;
                return GestureDetector(
                  onTap: () => onMap(u),
                  child: Container(
                    width: 120,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(border: Border.all(color: on ? VColors.red : VColors.line, width: on ? 2 : 1)),
                    child: Stack(fit: StackFit.expand, children: [
                      webImage(mi.listImage.isNotEmpty ? mi.listImage : mi.splash, fit: BoxFit.cover, cacheWidth: 300),
                      Container(color: VColors.black.withValues(alpha: on ? 0.25 : 0.55)),
                      Padding(
                        padding: const EdgeInsets.all(6),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
                          Text(mi.name.toUpperCase(), style: VText.d(14, weight: FontWeight.w900)),
                          Text('${counts[u]} MATCH${counts[u] == 1 ? '' : 'ES'}', style: VText.m(8, color: VColors.text)),
                        ]),
                      ),
                    ]),
                  ),
                );
              }),
          ]),
        ),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [ButtonSegment(value: 'all', label: Text('ALL')), ButtonSegment(value: 'attack', label: Text('ATTACK')), ButtonSegment(value: 'defense', label: Text('DEFENSE'))],
          selected: {side},
          onSelectionChanged: (v) => onSide(v.first),
        ),
        const SizedBox(height: 10),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AspectRatio(
              aspectRatio: 1,
              child: Stack(children: [
                Positioned.fill(child: webImage(info.minimap, fit: BoxFit.contain)),
                Positioned.fill(
                  child: LayoutBuilder(builder: (context, box) {
                    return Stack(children: [
                      for (final e in eng)
                        if (info.toMinimap(e.x, e.y) case final p?)
                          Positioned(
                            left: p.dx * box.maxWidth - 6,
                            top: p.dy * box.maxHeight - 6,
                            child: Tooltip(
                              message: '${e.kill ? 'First kill' : 'First death'} · round ${e.round + 1}',
                              child: Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: (e.kill ? VColors.green : VColors.red).withValues(alpha: 0.85),
                                  border: Border.all(color: VColors.white, width: 1.5),
                                  boxShadow: [BoxShadow(color: (e.kill ? VColors.green : VColors.red).withValues(alpha: 0.6), blurRadius: 6)],
                                ),
                              ),
                            ),
                          ),
                    ]);
                  }),
                ),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: StatTile(rounds == 0 ? '—' : '${(100 * fk / rounds).round()}%', 'FIRST KILL RATE · $fk / $rounds ROUNDS')),
          const SizedBox(width: 6),
          Expanded(child: StatTile(fk + fd == 0 ? '—' : '${(100 * fk / (fk + fd)).round()}%', 'OPENING DUELS WON · $fk / ${fk + fd}')),
        ]),
      ]),
    );
  }
}

// ------------------------------------------------------------------ match card and details

class _MatchCard extends StatelessWidget {
  const _MatchCard({required this.x, required this.mapName, required this.agentName, required this.rr, required this.open, required this.onToggle});
  final MyMatch x;
  final String mapName, agentName;
  final int? rr;
  final bool open;
  final VoidCallback onToggle;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final m = x.match;
    final mapInfo = DiscoverData.instance.mapByUrl(m.map);
    final agent = s.content.named('agents', x.agent);
    final color = x.won == true ? VColors.green : x.won == false ? VColors.red : VColors.muted;
    final when = m.start.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return Container(
      decoration: ShapeDecoration(shape: cutShape(cut: 12, side: BorderSide(color: color.withValues(alpha: 0.5))), color: VColors.panel2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: onToggle,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 96),
            child: Stack(children: [
              if (mapInfo != null) Positioned.fill(child: Opacity(opacity: 0.22, child: webImage(mapInfo.listImage.isNotEmpty ? mapInfo.listImage : mapInfo.splash, fit: BoxFit.cover, cacheWidth: 900))),
              IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(width: 5, color: color),
                const SizedBox(width: 10),
                Center(child: SizedBox(width: 52, height: 52, child: agent == null || agent.icon.isEmpty ? const SizedBox.shrink() : webImage(agent.icon))),
                const SizedBox(width: 10),
                Expanded(child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(x.result.isEmpty ? queueName(m.queue) : x.result, style: VText.d(18, weight: FontWeight.w900, color: color)),
                      Text(mapName.toUpperCase(), style: VText.d(18, weight: FontWeight.w800)),
                    ]),
                    const SizedBox(height: 2),
                    Text('${queueName(m.queue)} · ${agentName.toUpperCase()} · ${when.day}/${when.month} ${two(when.hour)}:${two(when.minute)} · ${(m.lengthMs / 60000).round()} MIN',
                        style: VText.m(10)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      for (final t in [
                        '${x.kills}/${x.deaths}/${x.assists} KDA',
                        '${x.acs.round()} ACS',
                        '${x.adr.round()} ADR',
                        '${(x.hs * 100).round()}% HS',
                      ])
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: VColors.bg.withValues(alpha: 0.6), border: Border.all(color: VColors.line)),
                          child: Text(t, style: VText.m(10, color: VColors.text, spacing: 0.8)),
                        ),
                    ]),
                  ]),
                )),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    if (m.teamRounds.length >= 2) Text('${x.my}-${x.other}', style: VText.d(24, weight: FontWeight.w900, color: color)),
                    if (rr != null) Text('${rr! >= 0 ? '+' : ''}$rr RR', style: VText.m(10, color: rr! >= 0 ? VColors.green : VColors.red)),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Match details: teams, scoreboard, rounds, progress and share',
                        onPressed: () => openMatchDetails(context, m),
                        icon: const Icon(Icons.open_in_full, size: 18, color: VColors.text),
                      ),
                      Icon(open ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
                    ]),
                  ]),
                ),
              ])),
            ]),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: open ? Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 12), child: _Details(x: x)) : const SizedBox(width: double.infinity),
        ),
      ]),
    );
  }
}

class _Details extends StatefulWidget {
  const _Details({required this.x});
  final MyMatch x;
  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  int? round;
  /// Open stat sections (all folded at first, the boards are on top).
  final open = <String>{};

  Widget _fold(String id, String title, String summary, List<Widget> body) {
    final on = open.contains(id);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: BorderSide(color: on ? VColors.red.withValues(alpha: 0.5) : VColors.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            onTap: () => setState(() => on ? open.remove(id) : open.add(id)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(children: [
                Text('// ', style: VText.m(10, color: VColors.red)),
                Text(title, style: VText.d(15, weight: FontWeight.w900)),
                const SizedBox(width: 8),
                Expanded(child: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: VText.m(10, color: VColors.text))),
                Icon(on ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
              ]),
            ),
          ),
          if (on) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body)),
        ]),
      ),
    );
  }

  /// A compact label / value list in two columns.
  static Widget _kv(List<(String, String)> rows) => LayoutBuilder(builder: (context, box) {
        final cols = box.maxWidth >= 520 ? 3 : 2;
        final w = (box.maxWidth - (cols - 1) * 8) / cols;
        return Wrap(spacing: 8, runSpacing: 4, children: [
          for (final r in rows)
            SizedBox(
              width: w,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: VColors.line))),
                child: Row(children: [
                  Expanded(child: Text(r.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(9))),
                  Text(r.$2, style: VText.d(15, weight: FontWeight.w800)),
                ]),
              ),
            ),
        ]);
      });

  @override
  Widget build(BuildContext context) {
    final x = widget.x;
    final s = AppScope.of(context);
    final rounds = x.roundList;
    final sel = round == null ? null : rounds.where((r) => r.n == round).firstOrNull;
    final agentInfo = DiscoverData.instance.agent(x.agent.toLowerCase());
    // Parties: same colour for players who queued together.
    final parties = x.match.parties.entries.toList();
    final partyColor = <String, Color>{for (var i = 0; i < parties.length; i++) parties[i].key: kPartyColors[i % kPartyColors.length]};
    final myParty = x.match.player(x.me)?.party ?? '';
    final teams = x.match.teamRounds.keys.toList()..sort((a, b) => a == x.team ? -1 : b == x.team ? 1 : 0);
    String buyLine(String k) {
      final b = x.buyStats(k);
      return b.rounds == 0 ? '—' : '${(100 * b.wins / b.rounds).round()}%';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // 1. The boards first.
      Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('PARTIES', style: VText.m(10)),
          if (parties.isEmpty) Text('EVERYONE QUEUED SOLO', style: VText.m(10, color: VColors.text)),
          for (final e in parties)
            Badge2(
              '${e.key == myParty ? 'YOU · ' : (e.value.first.team == x.team ? 'ALLY ' : 'ENEMY ')}${stackName(e.value.length)}',
              partyColor[e.key]!,
              small: true,
            ),
        ]),
      ),
      for (final t in teams) _Team(x: x, team: t, s: s, partyColor: partyColor),
      // 2. The stats, folded: tap one to open it.
      if (rounds.isNotEmpty)
        _fold('rounds', 'ROUNDS AND FLOW', '${rounds.where((r) => r.won).length}–${rounds.where((r) => !r.won).length} · LEAD +${x.biggestLead} · ${x.comebacks} COMEBACK${x.comebacks == 1 ? '' : 'S'}', [
        SizedBox(
          height: 34,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            Padding(padding: const EdgeInsets.only(right: 4), child: ChoiceChip(label: const Text('ALL'), selected: round == null, onSelected: (_) => setState(() => round = null))),
            for (final r in rounds)
              Padding(
                padding: const EdgeInsets.only(right: 3),
                child: GestureDetector(
                  onTap: () => setState(() => round = r.n),
                  child: Container(
                    width: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: (r.won ? VColors.green : VColors.red).withValues(alpha: round == r.n ? 0.8 : 0.3),
                      border: Border.all(color: round == r.n ? VColors.white : Colors.transparent),
                    ),
                    child: Text('${r.n + 1}', style: VText.m(10, color: VColors.white)),
                  ),
                ),
              ),
          ]),
        ),
        if (sel != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'ROUND ${sel.n + 1} · ${sel.won ? 'WON' : 'LOST'}${sel.attack == null ? '' : sel.attack! ? ' · ATTACK' : ' · DEFENSE'} · ${sel.kills} KILL${sel.kills == 1 ? '' : 'S'} · '
              'YOUR LOADOUT ${sel.loadout} vs ENEMY AVG ${sel.enemyLoadout.round()} · SPENT ${sel.spent} · KEPT ${sel.remaining}${sel.result.isEmpty ? '' : ' · ${sel.result.toUpperCase()}'}',
              style: VText.m(10, color: VColors.text),
            ),
          ),
        const SizedBox(height: 8),
        Text('MATCH FLOW', style: VText.m(10)),
        SizedBox(height: 110, child: CustomPaint(painter: _FlowPainter(x.lead, round), size: Size.infinite)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: StatTile('+${x.biggestLead}', 'BIGGEST LEAD')),
          const SizedBox(width: 6),
          Expanded(child: StatTile('-${x.biggestDeficit}', 'BIGGEST DEFICIT')),
          const SizedBox(width: 6),
          Expanded(child: StatTile('${x.comebacks}', 'COMEBACKS')),
        ]),
        ]),
      if (rounds.isNotEmpty)
        _fold('buys', 'ROUND BUYS', 'ECO ${buyLine('eco')} · HALF ${buyLine('half')} · FULL ${buyLine('full')}', [
          SizedBox(height: 100, child: CustomPaint(painter: _BuyPainter(rounds, round), size: Size.infinite)),
          const SizedBox(height: 4),
          Wrap(spacing: 10, runSpacing: 4, children: [
            _legend(VColors.green, 'YOU (WON)'),
            _legend(VColors.red, 'YOU (LOST)'),
            _legend(VColors.gold, 'ENEMY AVG'),
          ]),
          const SizedBox(height: 8),
          for (final k in const [('eco', 'ECO'), ('half', 'HALF BUY'), ('full', 'FULL BUY')])
            Builder(builder: (_) {
              final b = x.buyStats(k.$1);
              return Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(children: [
                  SizedBox(width: 72, child: Text(k.$2, style: VText.m(10))),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(value: b.rounds == 0 ? 0 : b.wins / b.rounds, minHeight: 8, backgroundColor: VColors.line, color: VColors.green),
                    ),
                  ),
                  SizedBox(width: 96, child: Text(b.rounds == 0 ? 'NO ROUNDS' : '${(100 * b.wins / b.rounds).round()}% · ${b.wins}/${b.rounds}', textAlign: TextAlign.right, style: VText.m(10, color: VColors.text))),
                ]),
              );
            }),
          const SizedBox(height: 4),
          _kv([('TOTAL SPENT', fmtInt(x.totalSpent)), ('AVG SPENT', fmtInt(x.avgSpent.round())), ('AVG KEPT', fmtInt(x.avgKept.round()))]),
        ]),
      _fold('combat', 'COMBAT SUMMARY', '${x.kills}/${x.deaths}/${x.assists} · ${x.acs.round()} ACS · ${x.adr.round()} ADR', [
        _kv([
          ('K / D / A', '${x.kills}/${x.deaths}/${x.assists}'),
          ('K/D', x.kd.toStringAsFixed(2)),
          ('ACS', '${x.acs.round()}'),
          ('ADR', '${x.adr.round()}'),
          ('FIRST KILLS', '${x.firstKills}'),
          ('FIRST DEATHS', '${x.firstDeaths}'),
          ('DAMAGE', fmtInt(x.damage)),
          ('3+ KILL ROUNDS', '${x.multiKillRounds}'),
          ('PLANTS', '${x.plants}'),
          ('DEFUSES', '${x.defuses}'),
        ]),
      ]),
      _fold('shots', 'WHERE YOUR SHOTS LANDED', '${x.shots == 0 ? 0 : (100 * x.head / x.shots).round()}% HEADSHOTS', [
      Row(children: [
        SizedBox(width: 90, height: 170, child: CustomPaint(painter: _BodyPainter(x.head, x.body, x.legs))),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final h in [('HEAD', x.head), ('BODY', x.body), ('LEGS', x.legs)])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                SizedBox(width: 48, child: Text(h.$1, style: VText.m(10))),
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: x.shots == 0 ? 0 : h.$2 / x.shots, minHeight: 8, backgroundColor: VColors.line, color: VColors.red))),
                SizedBox(width: 80, child: Text('${x.shots == 0 ? 0 : (100 * h.$2 / x.shots).round()}% · ${h.$2}', textAlign: TextAlign.right, style: VText.m(10, color: VColors.text))),
              ]),
            ),
        ])),
      ]),
      ]),
      if (x.killsByWeapon.isNotEmpty)
        _fold('weapons', 'KILLS BY WEAPON', (x.killsByWeapon.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key.toUpperCase(), [
        for (final e in (x.killsByWeapon.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(children: [
              SizedBox(width: 100, child: Text(e.key.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(13, weight: FontWeight.w800))),
              Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: e.value / x.kills.clamp(1, 999), minHeight: 8, backgroundColor: VColors.line, color: VColors.gold))),
              SizedBox(width: 30, child: Text('${e.value}', textAlign: TextAlign.right, style: VText.m(11, color: VColors.text))),
            ]),
          ),
        ]),
      if (rounds.isNotEmpty)
        _fold('timeline', 'KILLS PER ROUND', '${rounds.where((r) => r.kills >= 3).length} ROUNDS WITH 3+', [
        SizedBox(
          height: 70,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final r in rounds)
              Expanded(
                child: Tooltip(
                  message: 'Round ${r.n + 1}: ${r.kills} kill${r.kills == 1 ? '' : 's'}',
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    height: 8 + 12.0 * r.kills,
                    color: (r.won ? VColors.green : VColors.red).withValues(alpha: r.kills == 0 ? 0.25 : 0.8),
                  ),
                ),
              ),
          ]),
        ),
        ]),
      if (x.casts.values.any((v) => v > 0))
        _fold('casts', 'MY ABILITY CASTS', '${x.casts.values.fold<int>(0, (a, b) => a + b)} CASTS', [
        Row(children: [
          for (final c in const [('grenadeCasts', 'Grenade', 'C'), ('ability1Casts', 'Ability1', 'Q'), ('ability2Casts', 'Ability2', 'E'), ('ultimateCasts', 'Ultimate', 'X')])
            Expanded(
              child: Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: VColors.panel, border: Border.all(color: VColors.line)),
                child: Column(children: [
                  SizedBox(
                    height: 30,
                    child: Builder(builder: (_) {
                      final ab = agentInfo?.abilities.where((a) => a.slot == c.$2).firstOrNull;
                      return ab == null || ab.icon.isEmpty ? Text(c.$3, style: VText.d(22, weight: FontWeight.w900)) : webImage(ab.icon, height: 30);
                    }),
                  ),
                  Text('${x.casts[c.$1] ?? 0}', style: VText.d(20, weight: FontWeight.w900)),
                  Text(c.$3, style: VText.m(9)),
                ]),
              ),
            ),
        ]),
        ]),
    ]);
  }

  static Widget _legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, color: c),
        const SizedBox(width: 4),
        Text(t, style: VText.m(8)),
      ]);
}

class _Team extends StatelessWidget {
  const _Team({required this.x, required this.team, required this.s, this.partyColor = const {}});
  final MyMatch x;
  final String team;
  final AppScope s;
  /// Party id → colour (party detector).
  final Map<String, Color> partyColor;
  @override
  Widget build(BuildContext context) {
    final mine = team == x.team;
    final players = x.match.players.where((p) => p.team == team).toList()..sort((a, b) => b.score.compareTo(a.score));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        accent: mine ? VColors.green : VColors.red,
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(mine ? 'YOUR TEAM' : 'OPPONENTS', style: VText.d(16, weight: FontWeight.w900, color: mine ? VColors.green : VColors.red)),
            const Spacer(),
            Text('${x.match.teamRounds[team] ?? 0} ROUNDS', style: VText.m(10)),
          ]),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(child: Padding(padding: const EdgeInsets.only(left: 50), child: Text('PLAYER', style: VText.m(8)))),
            for (final h in const ['K', 'D', 'A']) SizedBox(width: 28, child: Text(h, textAlign: TextAlign.center, style: VText.m(8))),
            SizedBox(width: 40, child: Text('ACS', textAlign: TextAlign.right, style: VText.m(8))),
          ]),
          for (final p in players)
            InkWell(
              onTap: p.name.isEmpty || p.puuid == x.me ? null : () => openTracker(p.name, p.tag),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                color: p.puuid == x.me ? VColors.red.withValues(alpha: 0.12) : null,
                child: Row(children: [
                  Container(width: 4, height: 28, color: partyColor[p.party] ?? Colors.transparent),
                  const SizedBox(width: 6),
                  SizedBox(width: 28, height: 28, child: Builder(builder: (_) {
                    final ag = s.content.named('agents', p.agent);
                    return ag == null || ag.icon.isEmpty ? const SizedBox.shrink() : webImage(ag.icon);
                  })),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      // The whole Riot ID on one line: long names shrink instead of wrapping.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(p.name.isEmpty ? 'Hidden player' : p.riotId, maxLines: 1, softWrap: false, style: VText.b(13, weight: FontWeight.w600)),
                      ),
                      if (p.puuid == x.me || partyColor[p.party] != null || p.puuid == x.matchMvp || (p.puuid == x.teamMvp && mine))
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Wrap(spacing: 4, runSpacing: 2, children: [
                            if (p.puuid == x.me) const Badge2('YOU', VColors.red, small: true),
                            if (partyColor[p.party] != null) Badge2(stackName(x.match.parties[p.party]!.length), partyColor[p.party]!, small: true),
                            if (p.puuid == x.matchMvp) const Badge2('MATCH MVP', VColors.gold, small: true)
                            else if (p.puuid == x.teamMvp && mine) const Badge2('TEAM MVP', VColors.gold, small: true),
                          ]),
                        ),
                    ]),
                  ),
                  for (final (i, v) in [p.kills, p.deaths, p.assists].indexed)
                    SizedBox(
                      width: 28,
                      child: Text('$v', textAlign: TextAlign.center,
                          style: VText.d(14, weight: FontWeight.w700, color: i == 1 ? VColors.muted : VColors.text)),
                    ),
                  SizedBox(width: 40, child: Text('${p.acs.round()}', textAlign: TextAlign.right, style: VText.m(11, color: VColors.text))),
                ]),
              ),
            ),
          const Muted('Tap a player to open their profile on tracker.gg. A coloured bar marks players who queued together.', size: 9),
        ]),
      ),
    );
  }
}

/// Lead per round: above the line you're ahead, below behind.
class _FlowPainter extends CustomPainter {
  _FlowPainter(this.lead, this.selected);
  final List<int> lead;
  final int? selected;
  @override
  void paint(Canvas canvas, Size size) {
    if (lead.isEmpty) return;
    final maxAbs = math.max(1, lead.map((e) => e.abs()).reduce(math.max)).toDouble();
    final mid = size.height / 2;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), Paint()..color = VColors.line..strokeWidth = 1);
    final step = size.width / lead.length;
    final path = Path()..moveTo(0, mid);
    for (var i = 0; i < lead.length; i++) {
      path.lineTo((i + 1) * step, mid - lead[i] / maxAbs * (mid - 6));
    }
    final fill = Path.from(path)
      ..lineTo(size.width, mid)
      ..close();
    canvas.drawPath(fill, Paint()..color = VColors.green.withValues(alpha: 0.12));
    canvas.drawPath(path, Paint()..color = VColors.green..strokeWidth = 2..style = PaintingStyle.stroke);
    for (var i = 0; i < lead.length; i++) {
      final p = Offset((i + 1) * step, mid - lead[i] / maxAbs * (mid - 6));
      canvas.drawCircle(p, selected == i ? 5 : 2.5, Paint()..color = lead[i] >= 0 ? VColors.green : VColors.red);
    }
  }

  @override
  bool shouldRepaint(_FlowPainter o) => o.lead != lead || o.selected != selected;
}

/// Your loadout per round (green won, red lost) and the enemy average (gold).
class _BuyPainter extends CustomPainter {
  _BuyPainter(this.rounds, this.selected);
  final List<RoundInfo> rounds;
  final int? selected;
  @override
  void paint(Canvas canvas, Size size) {
    if (rounds.isEmpty) return;
    final top = math.max(5000.0, rounds.map((r) => math.max(r.loadout.toDouble(), r.enemyLoadout)).reduce(math.max));
    final w = size.width / rounds.length;
    for (final (i, r) in rounds.indexed) {
      final h = r.loadout / top * size.height;
      canvas.drawRect(Rect.fromLTWH(i * w + 1, size.height - h, w - 2, h),
          Paint()..color = (r.won ? VColors.green : VColors.red).withValues(alpha: selected == null || selected == r.n ? 0.75 : 0.3));
    }
    final line = Path();
    for (final (i, r) in rounds.indexed) {
      final p = Offset(i * w + w / 2, size.height - r.enemyLoadout / top * size.height);
      i == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(line, Paint()..color = VColors.gold..strokeWidth = 2..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_BuyPainter o) => o.rounds != rounds || o.selected != selected;
}

/// A figure with head, body and legs shaded by how many of your hits landed there.
class _BodyPainter extends CustomPainter {
  _BodyPainter(this.head, this.body, this.legs);
  final int head, body, legs;
  @override
  void paint(Canvas canvas, Size size) {
    final total = math.max(1, head + body + legs);
    Paint fill(int n) => Paint()..color = Color.lerp(VColors.panel2, VColors.red, (n / total * 2).clamp(0.15, 1))!;
    final w = size.width, h = size.height;
    canvas.drawCircle(Offset(w / 2, h * 0.1), h * 0.085, fill(head));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.22, h * 0.21, w * 0.56, h * 0.36), const Radius.circular(6)), fill(body));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.05, h * 0.22, w * 0.14, h * 0.3), const Radius.circular(5)), fill(body));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.81, h * 0.22, w * 0.14, h * 0.3), const Radius.circular(5)), fill(body));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.24, h * 0.59, w * 0.24, h * 0.4), const Radius.circular(5)), fill(legs));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.52, h * 0.59, w * 0.24, h * 0.4), const Radius.circular(5)), fill(legs));
    final edge = Paint()..color = VColors.lineHi..style = PaintingStyle.stroke..strokeWidth = 1;
    canvas.drawCircle(Offset(w / 2, h * 0.1), h * 0.085, edge);
  }

  @override
  bool shouldRepaint(_BodyPainter o) => o.head != head || o.body != body || o.legs != legs;
}
