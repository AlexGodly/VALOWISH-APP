// 21.0: Wheel and Reel. One free spin a day on each, extra free spins from
// prizes, then WishCoins. Prizes: WishCoins, free spins, Luck tokens and the
// very rare Pirate token.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/card_book.dart';
import '../data/monthly_packs.dart' show kLimitedOpensPerMonth;
import '../data/store_prefs.dart';
import '../engine/engine.dart' show fmt;
import 'card_shop.dart' show CoinAmount, pagePad, coins;
import 'pack_rip.dart' show sfxPlay;
import 'pack_sfx.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

/// What a paid spin costs once the free ones are used.
const kWheelSpinCost = 2500;

/// 45.0: the most daily free spins that wait for you, on each of the two.
const kFreeSpinsKept = 30;

class SpinPrize {
  const SpinPrize(this.id, this.label, this.sub, this.color, this.weight, this.icon,
      {this.coins = 0, this.spins = 0, this.luck = 0, this.pirate = 0, this.rare = 0, this.keys = 0, this.tickets = 0, this.free = 0, this.limited = 0});
  final String id, label, sub;
  final int color;
  final double weight;
  final IconData icon;
  final int coins, spins, luck, pirate, rare, keys, tickets, free, limited;

  /// 27.4: what the prize is, for its ? button.
  String get info => limited > 0
      ? 'A Limited Token: when you have opened your $kLimitedOpensPerMonth Limited packs of the month, it lets you open one more. You still pay the WishCoins for the pack. It never runs out.'
      : rare > 0
      ? 'A Rare Pirate token: turn it on and your next purchase in the Store, Night Market, Vault, bundles or the limited drop is free, even if you don\'t have the WishCoins for it. Extremely rare.'
      : pirate > 0
          ? 'A Pirate token: turn it on and your next purchase in the Store, Night Market or the limited drop is free. You need to have the WishCoins for the item, but they aren\'t taken.'
          : free > 0
              ? '$free Free Token${free == 1 ? '' : 's'}: turn it on and your next opening of anything is free: packs, singles, cases, crates, Spin and Jackpot.'
              : keys > 0
                  ? '$keys key${keys == 1 ? '' : 's'}: turn keys on and each one opens a case or crate for free.'
                  : tickets > 0
                      ? '$tickets ticket${tickets == 1 ? '' : 's'}: turn tickets on and each one gives a free Spin or Jackpot.'
                      : luck > 0
                          ? '$luck Luck token${luck == 1 ? '' : 's'}: turn it on and every card of your next opening rolls twice and keeps the rarer one.'
                          : spins > 0
                              ? '$spins free spin${spins == 1 ? '' : 's'} on the Wheel and the Reel.'
                              : coins > 0
                                  ? '${coins >= 1000 ? '${coins ~/ 1000},${(coins % 1000).toString().padLeft(3, '0')}' : coins} WishCoins.'
                                  : coins < 0
                                      ? 'You lose ${-coins} WishCoins (never more than you have).'
                                      : 'Nothing this time. Spin again!';
  double get chance => weight / _kPrizeTotal;
  String get rarity => chance >= 0.2
      ? 'Common'
      : chance >= 0.04
          ? 'Uncommon'
          : chance >= 0.015
              ? 'A bit rare'
              : chance >= 0.005
                  ? 'Rare'
                  : 'Extremely rare';
}

/// 25.0: nothing is as likely as 3,000, 4,000 and 5,000 WishCoins together
/// (42.0), and a few spins take 1,500 away; the rest keep their old odds
/// between them. Listed rarest first.
const kSpinPrizes = [
  // 27.4: Rare Pirate token, Free Tokens, keys and tickets.
  SpinPrize('rp', 'RARE', 'Rare Pirate token', 0xFF7A1FA2, 0.01, Icons.diamond, rare: 1),
  SpinPrize('p', 'PIRATE', 'Pirate token', 0xFFFF4655, 0.0976, Icons.sailing, pirate: 1),
  SpinPrize('ft', 'FREE', 'Free Token', 0xFFFF2E9A, 0.15, Icons.redeem, free: 1),
  SpinPrize('l20', '20', '20 Luck tokens', 0xFF0B7F4F, 0.1953, Icons.eco, luck: 20),
  SpinPrize('k10', '10', '10 keys', 0xFFB8801C, 0.2, Icons.vpn_key, keys: 10),
  SpinPrize('t10', '10', '10 tickets', 0xFF14907F, 0.2, Icons.confirmation_number, tickets: 10),
  SpinPrize('s20', '+20', '20 free spins', 0xFFB04CFF, 0.3255, Icons.autorenew, spins: 20),
  // 43.1: about 1 spin in 200.
  SpinPrize('lt', 'LIMITED', 'Limited Token', 0xFFE8912A, 0.74, Icons.inventory_2, limited: 1),
  SpinPrize('k5', '5', '5 keys', 0xFFD09A2A, 0.8, Icons.vpn_key, keys: 5),
  SpinPrize('t5', '5', '5 tickets', 0xFF1FAE9A, 0.8, Icons.confirmation_number, tickets: 5),
  SpinPrize('s10', '+10', '10 free spins', 0xFF7041E6, 0.9765, Icons.autorenew, spins: 10),
  SpinPrize('l10', '10', '10 Luck tokens', 0xFF15A86A, 0.9765, Icons.eco, luck: 10),
  SpinPrize('minus', '-1,500', 'You lose 1,500 WishCoins', 0xFF8B1E2B, 1, Icons.trending_down, coins: -1500),
  SpinPrize('s5', '+5', '5 free spins', 0xFF8A63F0, 2.604, Icons.autorenew, spins: 5),
  SpinPrize('c3', '10K', '10,000 WishCoins', 0xFFFFB020, 2.604, Icons.toll, coins: 10000),
  SpinPrize('k1', '1', '1 key', 0xFFE0B040, 3, Icons.vpn_key, keys: 1),
  SpinPrize('t1', '1', '1 ticket', 0xFF2EC4B6, 3, Icons.confirmation_number, tickets: 1),
  SpinPrize('l1', '1', '1 Luck token', 0xFF2FD18B, 3.906, Icons.eco, luck: 1),
  // 42.0: together as likely as nothing at all (45), the bigger the rarer.
  SpinPrize('c5k', '5,000', '5,000 WishCoins', 0xFFE07A2C, 9, Icons.toll, coins: 5000),
  SpinPrize('c4k', '4,000', '4,000 WishCoins', 0xFF4BAA6B, 14, Icons.toll, coins: 4000),
  SpinPrize('c2', '1,500', '1,500 WishCoins', 0xFF3FA9E0, 14.11, Icons.toll, coins: 1500),
  SpinPrize('c1', '300', '300 WishCoins', 0xFF5E8FC7, 20, Icons.toll, coins: 300),
  SpinPrize('c3k', '3,000', '3,000 WishCoins', 0xFF2C8FD0, 22, Icons.toll, coins: 3000),
  SpinPrize('none', 'NOTHING', 'Nothing this time', 0xFF4A525C, 45, Icons.block),
];

final double _kPrizeTotal = kSpinPrizes.fold(0.0, (a, p) => a + p.weight);

int pickPrize(math.Random r) {
  var x = r.nextDouble() * _kPrizeTotal;
  for (var i = 0; i < kSpinPrizes.length; i++) {
    x -= kSpinPrizes[i].weight;
    if (x <= 0) return i;
  }
  return 0;
}

extension WheelBook on CardBook {
  Map<String, dynamic> get _w {
    final m = rawMap('wheel');
    if (m['day'] != CardBook.dayKey()) {
      // 45.0: a free spin you didn't use waits for you.
      final was = DateTime.tryParse('${m['day'] ?? ''}'), now = DateTime.parse(CardBook.dayKey());
      final days = was == null ? 0 : now.difference(was).inDays;
      if (days > 0) {
        m['bank'] = {for (final k in const ['wheel', 'reel']) k: math.min(kFreeSpinsKept, _banked(m, k) + days - ((m['free'] as List? ?? const []).contains(k) ? 1 : 0))};
      }
      m['day'] = CardBook.dayKey();
      m['free'] = <String>[];
    }
    return m;
  }

  static int _banked(Map m, String kind) => ((m['bank'] as Map?)?[kind] as num?)?.toInt() ?? 0;

  /// Today's free spin and the ones left from the days before.
  int dailySpins(String kind) {
    final m = _w;
    return _banked(m, kind) + ((m['free'] as List? ?? const []).contains(kind) ? 0 : 1);
  }

  /// Everything you can spin for nothing now.
  int freeSpins(String kind) => dailySpins(kind) + extraSpins;
  bool freeLeft(String kind) => dailySpins(kind) > 0;

  /// What [n] spins cost: the free ones go first.
  int spinsCost(String kind, int n) => math.max(0, n - freeSpins(kind)) * kWheelSpinCost;

  /// 45.0: several spins at once: pays for all of them, then every prize is
  /// yours. Null when you can't afford them.
  List<int>? spinMany(String kind, int n, math.Random r) {
    if (n < 1 || stats.coins < spinsCost(kind, n)) return null;
    for (var k = 0; k < n; k++) {
      if (paySpin(kind) == null) return null;
    }
    final out = [for (var k = 0; k < n; k++) pickPrize(r)];
    for (final i in out) {
      givePrize(kSpinPrizes[i], kind);
    }
    return out;
  }
  int get extraSpins => (_w['extra'] as num?)?.toInt() ?? 0;
  int get wheelSpins => (_w['spun'] as num?)?.toInt() ?? 0;

  /// Pays for one spin: the daily free one, then an extra free spin, then
  /// WishCoins. Returns how it was paid, or null when you can't afford it.
  String? paySpin(String kind) {
    final m = _w;
    if (_banked(m, kind) > 0) {
      m['bank'] = {...?(m['bank'] as Map?)?.cast<String, dynamic>(), kind: _banked(m, kind) - 1};
    } else if (freeLeft(kind)) {
      m['free'] = [...(m['free'] as List? ?? const []), kind];
    } else if (extraSpins > 0) {
      m['extra'] = extraSpins - 1;
    } else if (!stats.spend(kWheelSpinCost, kind == 'wheel' ? 'Wheel spin' : 'Reel spin')) {
      return null;
    }
    m['spun'] = wheelSpins + 1;
    putRaw('wheel', m);
    return 'ok';
  }

  void givePrize(SpinPrize p, String kind) {
    final why = kind == 'wheel' ? 'Wheel' : 'Reel';
    if (p.coins > 0) stats.transfer(p.coins, '$why: ${p.sub}');
    if (p.coins < 0) {
      final take = math.min(-p.coins, stats.coins);
      if (take > 0) stats.spend(take, '$why: lost ${-p.coins} WishCoins');
    }
    if (p.spins > 0) putRaw('wheel', _w..['extra'] = extraSpins + p.spins);
    addTokens(luck: p.luck, pirate: p.pirate, rare: p.rare, keys: p.keys, tickets: p.tickets, free: p.free, limited: p.limited);
  }
}

// ---------------------------------------------------------------- tokens

/// 27.4: every token kind: 'luck', 'pirate', 'rare', 'keys', 'tickets', 'free'.
const kTokenKinds = ['luck', 'pirate', 'rare', 'free', 'keys', 'tickets', 'limited'];

String tokenName(String k, [int n = 1]) => switch (k) {
      'pirate' => 'Pirate token${n == 1 ? '' : 's'}',
      'rare' => 'Rare Pirate token${n == 1 ? '' : 's'}',
      'free' => 'Free Token${n == 1 ? '' : 's'}',
      'limited' => 'Limited Token${n == 1 ? '' : 's'}',
      'keys' => n == 1 ? 'key' : 'keys',
      'tickets' => n == 1 ? 'ticket' : 'tickets',
      _ => 'Luck token${n == 1 ? '' : 's'}',
    };

String tokenHelp(String k) => switch (k) {
      'pirate' => 'Pirate token: while on, purchases in the Store, Night Market or the limited drop are free (one token each). You need the WishCoins for the item, but they aren\'t taken.',
      'rare' => 'Rare Pirate token: while on, purchases in the Store, Night Market, Vault, bundles or the limited drop are free (one token each), even without the WishCoins.',
      'free' => 'Free Token: while on, each one pays for an opening of anything: packs, singles, cases, crates, Spin and Jackpot.',
      'limited' => 'Limited Token: when your Limited packs of the month are used, each one lets you open one more. You still pay for the pack.',
      'keys' => 'Keys: while on, each key opens a case or crate for free.',
      'tickets' => 'Tickets: while on, each ticket gives a free Spin or Jackpot.',
      _ => 'Luck token: while on, every card of each opening rolls twice and keeps the rarer one (one token per opening).',
    };

class TokenIcon extends StatelessWidget {
  const TokenIcon.luck({super.key, this.size = 22}) : kind = 'luck';
  const TokenIcon.pirate({super.key, this.size = 22}) : kind = 'pirate';
  const TokenIcon.of(this.kind, {super.key, this.size = 22});
  final String kind;
  final double size;
  @override
  Widget build(BuildContext context) {
    final (List<Color> g, Color rim, IconData icon, Color ic) = switch (kind) {
      'pirate' => (const [VColor(0xFF3A0B12), VColor(0xFF14060A)], VColors.gold, Icons.sailing, VColors.gold),
      'rare' => (const [VColor(0xFF8E2DE2), VColor(0xFF2A0845)], const VColor(0xFFFFE08A), Icons.diamond, const VColor(0xFFFFE08A)),
      'free' => (const [VColor(0xFFFF6FB5), VColor(0xFFB0105E)], const VColor(0xFFFFD1E8), Icons.redeem, VColors.white),
      'limited' => (const [VColor(0xFFFFB45C), VColor(0xFF8A3B05)], const VColor(0xFFFFE3BD), Icons.inventory_2, VColors.white),
      'keys' => (const [VColor(0xFFFFD36B), VColor(0xFF9C6B12)], const VColor(0xFFFFF0C2), Icons.vpn_key, const VColor(0xFF3A2500)),
      'tickets' => (const [VColor(0xFF5EEAD4), VColor(0xFF0F766E)], const VColor(0xFFCCFBF1), Icons.confirmation_number, VColors.white),
      _ => (const [VColor(0xFF5BF0AE), VColor(0xFF0B7F4F)], const VColor(0xFFB8FFD9), Icons.eco, VColors.white),
    };
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: g),
        border: Border.all(color: rim, width: size * 0.07),
        boxShadow: [BoxShadow(color: rim.withValues(alpha: 0.45), blurRadius: size * 0.4)],
      ),
      child: Icon(icon, size: size * 0.56, color: ic),
    );
  }
}

/// Your tokens, each with a switch. An armed token stays on until you turn
/// it off or it runs out. [only] limits which kinds show (e.g. on an opening
/// screen); empty shows all you have.
class TokenBar extends StatelessWidget {
  const TokenBar({super.key, this.only = const []});
  final List<String> only;
  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        final kinds = [for (final k in kTokenKinds) if (k != 'limited' && (only.isEmpty || only.contains(k)) && book.tokenCount(k) > 0) k];
        if (kinds.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Wrap(spacing: 8, runSpacing: 6, children: [
            for (final k in kinds) _TokenChip(kind: k, n: book.tokenCount(k), on: book.tokenArmed(k), onTap: () => book.armToken(k, !book.tokenArmed(k))),
          ]),
        );
      });
}

/// The tokens that work on an opening of [cat] ('pack', 'single', 'case',
/// 'crate', 'spin', 'jackpot').
class LuckToggle extends StatelessWidget {
  const LuckToggle({super.key, this.cat = 'pack'});
  final String cat;
  @override
  Widget build(BuildContext context) => TokenBar(only: [
        'luck',
        'free',
        if (cat == 'case' || cat == 'crate') 'keys',
        if (cat == 'spin' || cat == 'jackpot') 'tickets',
      ]);
}

class _TokenChip extends StatelessWidget {
  const _TokenChip({required this.kind, required this.n, required this.on, required this.onTap});
  final String kind;
  final bool on;
  final int n;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = switch (kind) {
      'pirate' => VColors.gold,
      'rare' => const VColor(0xFFB57BFF),
      'free' => const VColor(0xFFFF6FB5),
      'keys' => const VColor(0xFFFFC94D),
      'tickets' => const VColor(0xFF2EC4B6),
      _ => VColors.green,
    };
    final short = switch (kind) { 'pirate' => 'PIRATE', 'rare' => 'RARE PIRATE', 'free' => 'FREE', 'keys' => 'KEYS', 'tickets' => 'TICKETS', _ => 'LUCK' };
    return Tooltip(
      message: tokenHelp(kind),
      child: Material(
        color: on ? c.withValues(alpha: 0.22) : VColors.panel,
        shape: StadiumBorder(side: BorderSide(color: on ? c : c.withValues(alpha: 0.35), width: on ? 1.6 : 1)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () {
            HapticFeedback.selectionClick();
            sfxPlay('chip', volume: 0.5);
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(5, 4, 10, 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              TokenIcon.of(kind, size: 24),
              const SizedBox(width: 7),
              Text('$short ×$n', style: VText.d(14, weight: FontWeight.w900)),
              const SizedBox(width: 8),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: on ? c : VColors.line, borderRadius: BorderRadius.circular(10)),
                child: Text(on ? 'In use' : 'Use', style: VText.b(9, weight: FontWeight.w900, color: on ? VColors.black : VColors.muted)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- screens

class WheelReelScreen extends StatefulWidget {
  const WheelReelScreen({super.key, this.start = 'wheel', this.embedded = false});
  final bool embedded;
  final String start;
  @override
  State<WheelReelScreen> createState() => _WheelReelScreenState();
}

class _WheelReelScreenState extends State<WheelReelScreen> {
  late String kind = widget.start;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: widget.embedded ? Colors.transparent : null,
        appBar: AppBar(
          toolbarHeight: widget.embedded ? 0 : null,
          backgroundColor: widget.embedded ? Colors.transparent : null,
          title: const Text('Wheel & reel'),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(48),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PremiumSwitch<String>(
                segments: const [
                  ButtonSegment(value: 'wheel', label: Text('Wheel'), icon: Icon(Icons.album_outlined)),
                  ButtonSegment(value: 'reel', label: Text('Reel'), icon: Icon(Icons.view_carousel_outlined)),
                ],
                selected: {kind},
                onSelectionChanged: (v) => setState(() => kind = v.first),
              ),
            ),
          ),
        ),
        body: WheelReelTab(key: ValueKey(kind), kind: kind),
      );
}

class WheelReelTab extends StatefulWidget {
  const WheelReelTab({super.key, required this.kind});
  final String kind; // 'wheel' or 'reel'
  @override
  State<WheelReelTab> createState() => _WheelReelTabState();
}

class _WheelReelTabState extends State<WheelReelTab> with TickerProviderStateMixin {
  static const _tile = 112.0;
  final _r = math.Random();
  late final AnimationController ctl = AnimationController(vsync: this, duration: Duration(milliseconds: widget.kind == 'wheel' ? 7000 : 7800));
  late final AnimationController lights = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  bool busy = false;
  int? won;

  /// How many spins at once.
  int times = 1;
  Completer<void>? _landed;

  // Wheel: angle in turns. Reel: offset in tiles.
  double from = 0, to = 0;
  List<int> strip = [];
  int lastTick = 0;

  bool get wheel => widget.kind == 'wheel';
  Color get accent => wheel ? VColors.gold : const VColor(0xFF4FB8E8);

  @override
  void initState() {
    super.initState();
    strip = [for (var k = 0; k < 70; k++) pickPrize(_r)];
    ctl.addListener(_tick);
    ctl.addStatusListener((s) {
      if (s == AnimationStatus.completed && !(_landed?.isCompleted ?? true)) _landed!.complete();
    });
    PackSfx.instance.preload(PackSfx.kSpin);
    PackSfx.instance.preloadTicks();
  }

  @override
  void dispose() {
    PackSfx.instance.stopSpin();
    PackSfx.instance.stop('case-spin');
    ctl.dispose();
    lights.dispose();
    super.dispose();
  }

  double get pos => from + (to - from) * Curves.easeOutQuart.transform(ctl.value);

  void _tick() {
    final n = wheel ? (pos * kSpinPrizes.length).floor() : pos.floor();
    if (n != lastTick) {
      lastTick = n;
      // 27.1: a tick for every tile or segment that passes the pointer.
      if (ctl.isAnimating) PackSfx.instance.tick(volume: wheel ? 0.4 : 0.5);
    }
    setState(() {});
  }

  Future<void> _spin() async {
    if (busy) return;
    final s = AppScope.of(context);
    final book = CardBook(s.data);
    final cost = book.spinsCost(widget.kind, times);
    // The prizes are yours as soon as the spin starts, even if you leave.
    final all = book.spinMany(widget.kind, times, _r);
    if (all == null) {
      toast(context, '${times == 1 ? 'A spin costs' : '$times spins cost'} ${coins(cost)}. You need ${coins(cost - book.coins)} more.');
      return;
    }
    // It lands on the rarest one (they are listed rarest first).
    final i = all.reduce(math.min);
    setState(() {
      busy = true;
      won = null;
    });
    final n = kSpinPrizes.length;
    if (wheel) {
      final cur = pos % 1;
      // Segment i sits at angle i/n (its middle) clockwise from the top; turn so it ends under the pointer.
      final jitter = (_r.nextDouble() - 0.5) * 0.7 / n;
      var target = (1 - (i + 0.5) / n + jitter) % 1;
      if (target < cur) target += 1;
      from = pos;
      to = from - cur + target + 5;
    } else {
      final start = (pos.round() % 20) + 5.0;
      strip = [for (var k = 0; k < 70; k++) pickPrize(_r)];
      strip[60] = i;
      from = start;
      to = 60 + (_r.nextDouble() - 0.5) * 0.7;
    }
    lastTick = wheel ? (from * n).floor() : from.floor();
    // 27.1: the start sound; then every tile or segment ticks as it passes.
    PackSfx.instance.play(wheel ? 'click-confirm' : 'case-unlock', wheel ? 1 : 0.07);
    final landed = _landed = Completer<void>();
    if (StorePrefs.instance.on('wheel.skip')) {
      ctl.value = 0;
      ctl.value = 1;
    } else {
      unawaited(ctl.forward(from: 0).orCancel.catchError((_) {}));
    }
    await landed.future;
    if (!mounted) return;
    final p = kSpinPrizes[i];
    final sfx = PackSfx.instance;
    sfx.stopSpin();
    sfx.stop('case-spin');
    if (p.id == 'none' || p.id == 'minus') {
      sfx.play('win-fail', 0.52);
    } else if (wheel) {
      p.chance < 0.06 ? sfx.play('card-spin-win-grand', 0.22) : sfx.play('card-spin-win-normal', 0.18);
    } else {
      sfx.caseReveal(p.chance < 0.005 ? 4 : p.chance < 0.02 ? 3 : p.chance < 0.06 ? 2 : 1);
    }
    HapticFeedback.mediumImpact();
    setState(() {
      busy = false;
      won = i;
    });
    await showDialog<void>(context: context, barrierColor: VColors.black.withValues(alpha: 0.8), builder: (_) => all.length == 1 ? _PrizeReveal(prize: p) : _PrizesReveal(all));
  }

  /// While it turns: straight to where it lands.
  void _skip() {
    if (busy && ctl.isAnimating) ctl.value = 1;
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        final free = book.dailySpins(widget.kind), left = book.freeSpins(widget.kind), cost = book.spinsCost(widget.kind, times), skip = StorePrefs.instance.on('wheel.skip');
        final secs = CardBook.secondsToNextDay();
        final width = MediaQuery.sizeOf(context).width;
        return ListView(padding: pagePad(context), children: [
          PremiumHero(
            icon: wheel ? Icons.album : Icons.view_carousel,
            title: wheel ? 'WHEEL' : 'REEL',
            subtitle: 'One free spin every day, and the ones you don\'t use add up, to $kFreeSpinsKept. Win WishCoins, free spins, Luck tokens or the very rare Pirate token. About a third of the spins win nothing, and a few cost you 1,500.',
            color: accent,
            stats: [
              (free == 1 ? 'FREE SPIN' : 'FREE SPINS', free > 0 ? '$free' : 'IN ${secs ~/ 3600}H ${(secs % 3600) ~/ 60}M'),
              ('EXTRA SPINS', '${book.extraSpins}'),
              ('LUCK', '${book.luckTokens}'),
              ('PIRATE', '${book.pirateTokens}'),
            ],
          ),
          const SizedBox(height: 18),
          Center(
            child: GestureDetector(onTap: _skip, child: wheel
                ? SizedBox(
                    width: math.min(440.0, width - 40),
                    height: math.min(440.0, width - 40) + 26,
                    child: AnimatedBuilder(
                      animation: lights,
                      builder: (context, _) => CustomPaint(painter: _WheelPainter(angle: pos, lights: lights.value, winner: busy ? null : won)),
                    ),
                  )
                : _reel(width)),
          ),
          const SizedBox(height: 18),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // 45.0: several spins in one go.
                Wrap(alignment: WrapAlignment.center, spacing: 7, runSpacing: 7, children: [
                  for (final n in {1, 5, 10, 25, 50, if (left > 1 && left <= 200) left}.toList()..sort())
                    PremiumChip(label: Text(n == left && left > 1 ? 'All $n free' : '$n×'), selected: times == n, onSelected: busy ? null : (_) => setState(() => times = n)),
                ]),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: cost == 0 ? VColors.green : accent, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(vertical: 18), shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(topLeft: Radius.circular(10), bottomRight: Radius.circular(10)))),
                  onPressed: busy ? _skip : _spin,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                            busy
                                ? 'Skip'
                                : cost == 0
                                    ? (times == 1 ? 'Use a free spin ($left left)' : 'Use $times free spins ($left left)')
                                    : left > 0
                                        ? 'Spin $times times, $left free  '
                                        : times == 1
                                            ? 'Spin  '
                                            : 'Spin $times times  ',
                            style: VText.d(18, weight: FontWeight.w900, color: VColors.black)),
                      ),
                    ),
                    if (!busy && cost > 0) CoinAmount(cost, size: 16, color: VColors.black),
                  ]),
                ),
                SwitchListTile(
                  contentPadding: const EdgeInsets.only(top: 4),
                  value: skip,
                  onChanged: (v) => setState(() => StorePrefs.instance.put('wheel.skip', v)),
                  title: Text('Skip the animation', style: VText.b(15, weight: FontWeight.w800)),
                  subtitle: Text('Shows what you won right away', style: VText.b(12.5, color: VColors.muted)),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 22),
          Text('Prizes', style: VText.m(11)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final p in kSpinPrizes) _PrizeRow(prize: p, width: width >= 700 ? 320 : width - 32)]),
          const SizedBox(height: 10),
          Muted('Each prize\'s chance is shown. Extra free spins are used before WishCoins. ${book.wheelSpins} spins so far.', size: 11),
        ]);
      });

  Widget _reel(double width) {
    final w = math.min(900.0, width - 24);
    return SizedBox(
      width: w,
      height: 170,
      child: Stack(children: [
        Positioned.fill(
          child: Container(
            decoration: ShapeDecoration(
              shape: cutShape(cut: 12, side: BorderSide(color: accent.withValues(alpha: 0.6), width: 1.4)),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xFF10161F), VColor(0xFF070A0F)]),
            ),
          ),
        ),
        Positioned.fill(
          child: ClipRect(
            child: Stack(children: [
              for (var k = 0; k < strip.length; k++)
                if (((k - pos) * _tile).abs() < w / 2 + _tile)
                  Positioned(
                    left: w / 2 + (k - pos) * _tile - _tile / 2 + 4,
                    top: 18,
                    width: _tile - 8,
                    height: 134,
                    child: _PrizeTile(prize: kSpinPrizes[strip[k]], glow: !busy && won != null && k == 60),
                  ),
            ]),
          ),
        ),
        // Fades and the gold marker.
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.black.withValues(alpha: 0.85), Colors.transparent, Colors.transparent, VColors.black.withValues(alpha: 0.85)], stops: const [0, 0.22, 0.78, 1])),
            ),
          ),
        ),
        Positioned(
          left: w / 2 - 1.5,
          top: 6,
          bottom: 6,
          child: Container(width: 3, decoration: BoxDecoration(color: VColors.gold, boxShadow: [BoxShadow(color: VColors.gold.withValues(alpha: 0.8), blurRadius: 12)])),
        ),
      ]),
    );
  }
}

Widget _prizeIcon(SpinPrize p, double size) => p.rare > 0
    ? TokenIcon.of('rare', size: size)
    : p.pirate > 0
        ? TokenIcon.pirate(size: size)
        : p.free > 0
            ? TokenIcon.of('free', size: size)
            : p.keys > 0
                ? TokenIcon.of('keys', size: size)
                : p.tickets > 0
                    ? TokenIcon.of('tickets', size: size)
                    : p.luck > 0
                        ? TokenIcon.luck(size: size)
                        : Icon(p.icon, size: size, color: Color(p.color));

/// 27.4: what a prize is, with its odds.
void showPrizeInfo(BuildContext context, SpinPrize p) {
  final pct = p.chance * 100;
  showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      icon: _prizeIcon(p, 52),
      title: Text(p.sub.toUpperCase(), textAlign: TextAlign.center),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(p.info, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Text('${p.rarity} · ${pct >= 1 ? pct.toStringAsFixed(1) : pct >= 0.1 ? pct.toStringAsFixed(2) : pct.toStringAsFixed(3)}% a spin', style: VText.b(12, weight: FontWeight.w800, color: Color(p.color))),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Got it'))],
    ),
  );
}

class _PrizeTile extends StatelessWidget {
  const _PrizeTile({required this.prize, this.glow = false});
  final SpinPrize prize;
  final bool glow;
  @override
  Widget build(BuildContext context) {
    final c = Color(prize.color);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.35), const VColor(0xFF0D1218)]),
        border: Border(bottom: BorderSide(color: c, width: 4), top: BorderSide(color: glow ? VColors.gold : VColors.white10, width: glow ? 2 : 1)),
        boxShadow: glow ? [BoxShadow(color: c.withValues(alpha: 0.8), blurRadius: 22)] : null,
      ),
      padding: const EdgeInsets.all(8),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        _prizeIcon(prize, 40),
        const SizedBox(height: 8),
        Text(prize.label, style: VText.d(20, weight: FontWeight.w900)),
        Text(prize.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(10, color: VColors.white70)),
      ]),
    );
  }
}

class _PrizeRow extends StatelessWidget {
  const _PrizeRow({required this.prize, required this.width});
  final SpinPrize prize;
  final double width;
  @override
  Widget build(BuildContext context) {
    final c = Color(prize.color);
    final pct = prize.chance * 100;
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: ShapeDecoration(shape: cutShape(cut: 6, side: BorderSide(color: c.withValues(alpha: 0.4))), color: Color.alphaBlend(c.withValues(alpha: 0.08), VColors.panel)),
      child: Row(children: [
        _prizeIcon(prize, 26),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(prize.sub, style: VText.b(13, weight: FontWeight.w800)),
          Text(prize.rarity, style: VText.b(10, color: c, weight: FontWeight.w700)),
        ])),
        Text('${pct >= 1 ? pct.toStringAsFixed(1) : pct >= 0.1 ? pct.toStringAsFixed(2) : pct.toStringAsFixed(3)}%', style: VText.d(15, weight: FontWeight.w900, color: VColors.white70)),
        IconButton(
          tooltip: 'What is this?',
          visualDensity: VisualDensity.compact,
          onPressed: () => showPrizeInfo(context, prize),
          icon: const Icon(Icons.help_outline, size: 20, color: VColors.white70),
        ),
      ]),
    );
  }
}

class _PrizeReveal extends StatelessWidget {
  const _PrizeReveal({required this.prize});
  final SpinPrize prize;
  @override
  Widget build(BuildContext context) {
    final c = Color(prize.color);
    return Dialog(
      backgroundColor: Colors.transparent,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.5, end: 1),
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutBack,
        builder: (context, v, child) => Transform.scale(scale: v, child: child),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: ShapeDecoration(
              shape: cutShape(cut: 18, side: BorderSide(color: c, width: 1.6)),
              gradient: RadialGradient(center: const Alignment(0, -0.5), radius: 1.2, colors: [Color.alphaBlend(c.withValues(alpha: 0.35), VColors.panel), VColors.panel]),
              shadows: [BoxShadow(color: c.withValues(alpha: 0.45), blurRadius: 50)],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(prize.rarity.toUpperCase(), style: VText.m(11).copyWith(color: c)),
              const SizedBox(height: 14),
              _prizeIcon(prize, 86),
              const SizedBox(height: 14),
              Text(prize.coins > 0 ? '+${fmt(prize.coins)}' : prize.label, style: VText.d(40, weight: FontWeight.w900)),
              Text(prize.sub, style: VText.b(14, color: VColors.white70)),
              if (prize.pirate > 0) const Padding(padding: EdgeInsets.only(top: 8), child: Muted('Turn it on in the shop and your next Store, Night Market or limited drop purchase is free.', size: 11)),
              if (prize.luck > 0) const Padding(padding: EdgeInsets.only(top: 8), child: Muted('Turn one on before an opening and every card is rolled twice, keeping the rarer one.', size: 11)),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: c, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Collect'),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 45.0: what several spins won, the rarest first.
class _PrizesReveal extends StatelessWidget {
  const _PrizesReveal(this.all);
  final List<int> all;
  @override
  Widget build(BuildContext context) {
    final n = <int, int>{};
    for (final i in all) {
      n[i] = (n[i] ?? 0) + 1;
    }
    final l = n.keys.toList()..sort(), coins = all.fold<int>(0, (a, i) => a + kSpinPrizes[i].coins), spins = all.fold<int>(0, (a, i) => a + kSpinPrizes[i].spins);
    final c = Color(kSpinPrizes[l.first].color);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 520, maxHeight: MediaQuery.sizeOf(context).height * 0.84),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: ShapeDecoration(
            shape: cutShape(cut: 18, side: BorderSide(color: c, width: 1.6)),
            gradient: RadialGradient(center: const Alignment(0, -0.8), radius: 1.3, colors: [Color.alphaBlend(c.withValues(alpha: 0.3), VColors.panel), VColors.panel]),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${all.length} spins', textAlign: TextAlign.center, style: VText.d(28, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text([if (coins != 0) '${coins > 0 ? '+' : '-'}${fmt(coins.abs())} WishCoins', if (spins > 0) '$spins more free spins'].join(' and '), textAlign: TextAlign.center, style: VText.b(15, weight: FontWeight.w800, color: coins < 0 ? VColors.red : VColors.gold)),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                  for (final i in l)
                    SizedBox(
                      width: 112,
                      height: 128,
                      child: Stack(children: [
                        Positioned.fill(child: _PrizeTile(prize: kSpinPrizes[i])),
                        Positioned(top: 6, right: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2), decoration: ShapeDecoration(color: Color(kSpinPrizes[i].color), shape: cutShape(cut: 5)), child: Text('×${n[i]}', style: VText.d(15, weight: FontWeight.w900, color: Colors.white)))),
                      ]),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(style: FilledButton.styleFrom(backgroundColor: c, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)), onPressed: () => Navigator.pop(context), child: const Text('Collect')),
          ]),
        ),
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter({required this.angle, required this.lights, required this.winner});
  final double angle, lights;
  final int? winner;

  @override
  void paint(Canvas canvas, Size size) {
    final n = kSpinPrizes.length;
    final r = math.min(size.width, size.height - 26) / 2;
    final c = Offset(size.width / 2, 26 + r);
    // Outer glow and rim.
    canvas.drawCircle(c, r, Paint()..color = VColors.gold.withValues(alpha: 0.25)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24));
    canvas.drawCircle(c, r, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFFFFE08A), VColor(0xFF9C6B12), VColor(0xFFFFD45A)]).createShader(Rect.fromCircle(center: c, radius: r)));
    final inner = r * 0.9;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle * 2 * math.pi);
    final seg = 2 * math.pi / n;
    for (var i = 0; i < n; i++) {
      final p = kSpinPrizes[i];
      final col = Color(p.color);
      final start = -math.pi / 2 + i * seg;
      final rect = Rect.fromCircle(center: Offset.zero, radius: inner);
      canvas.drawArc(rect, start, seg, true, Paint()..shader = RadialGradient(colors: [Color.lerp(col, VColors.black, 0.45)!, col, Color.lerp(col, VColors.white, 0.15)!], stops: const [0.2, 0.75, 1]).createShader(rect));
      if (winner == i) canvas.drawArc(rect, start, seg, true, Paint()..color = VColors.white.withValues(alpha: 0.25));
      canvas.drawLine(Offset.zero, Offset(math.cos(start) * inner, math.sin(start) * inner), Paint()..color = const VColor(0xFFFFE08A)..strokeWidth = 2);
      // Label along the middle of the segment.
      canvas.save();
      canvas.rotate(start + seg / 2);
      final icon = TextPainter(text: TextSpan(text: String.fromCharCode(p.icon.codePoint), style: TextStyle(fontFamily: p.icon.fontFamily, package: p.icon.fontPackage, fontSize: inner * 0.12 * math.min(1.0, 13 / n), color: VColors.white)), textDirection: TextDirection.ltr)..layout();
      final label = TextPainter(text: TextSpan(text: p.label, style: TextStyle(fontSize: inner * (p.label.length > 4 ? 0.075 : 0.1) * math.min(1.0, 13 / n), fontWeight: FontWeight.w900, color: VColors.white, shadows: const [Shadow(color: VColors.black54, blurRadius: 4)])), textDirection: TextDirection.ltr)..layout();
      canvas.translate(inner * 0.62, 0);
      canvas.rotate(math.pi / 2);
      label.paint(canvas, Offset(-label.width / 2, -label.height / 2 - inner * 0.02));
      icon.paint(canvas, Offset(-icon.width / 2, label.height / 2 + inner * 0.01 - inner * 0.02));
      canvas.restore();
    }
    canvas.restore();
    // Bulbs on the rim.
    const bulbs = 24;
    for (var k = 0; k < bulbs; k++) {
      final a = k / bulbs * 2 * math.pi;
      final on = ((k + (lights * 2).floor()) % 2) == 0;
      final p = c + Offset(math.cos(a), math.sin(a)) * (r * 0.95);
      canvas.drawCircle(p, r * 0.022, Paint()..color = on ? VColors.white : const VColor(0xFF8A5A10));
      if (on) canvas.drawCircle(p, r * 0.045, Paint()..color = VColors.white.withValues(alpha: 0.25));
    }
    // Hub.
    canvas.drawCircle(c, r * 0.16, Paint()..shader = const RadialGradient(colors: [VColor(0xFFFFE9A8), VColor(0xFFB07A18)]).createShader(Rect.fromCircle(center: c, radius: r * 0.16)));
    canvas.drawCircle(c, r * 0.11, Paint()..color = const VColor(0xFF15110A));
    final v = TextPainter(text: TextSpan(text: 'V', style: TextStyle(fontSize: r * 0.13, fontWeight: FontWeight.w900, color: VColors.gold)), textDirection: TextDirection.ltr)..layout();
    v.paint(canvas, c - Offset(v.width / 2, v.height / 2));
    // Pointer at the top.
    final tip = Path()
      ..moveTo(c.dx, 26 + r * 0.14)
      ..lineTo(c.dx - r * 0.08, 6)
      ..lineTo(c.dx + r * 0.08, 6)
      ..close();
    canvas.drawPath(tip, Paint()..color = VColors.black.withValues(alpha: 0.4)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    canvas.drawPath(tip, Paint()..color = VColors.red);
    canvas.drawPath(tip, Paint()
      ..color = VColors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_WheelPainter o) => o.angle != angle || o.lights != lights || o.winner != winner;
}
