// VALOWISH 35.0: Minigames notifications: everything you received, with a tab
// for each kind, and the banners that show it the moment it arrives.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/catalog.dart' show Item;
import '../data/json_util.dart';
import '../data/notices.dart';
import '../data/people.dart' show nameOf;
import '../data/perf.dart';
import '../data/store_prefs.dart';
import '../data/tcg_book.dart';
import '../data/vw_friends.dart';
import '../engine/engine.dart' show fmt;
import 'admin_screen.dart' show applyReward, redeemCode, rewardNotice, showReward;
import 'card_deck.dart' show DeckPill, DeckTitle;
import 'card_market.dart' show TradesPanel;
import 'card_shop.dart' show CoinAmount, CollectCard, openCardViewer, pagePad;
import 'friends_list.dart' show FriendRow;
import 'multiplayer_screen.dart' show answerInvite;
import 'online_ui.dart' show answerAsk;
import 'pack_rip.dart' show sfxPlay;
import 'person.dart';
import 'premium_tabs.dart' show TabCount, TabPlate;
import 'theme.dart';
import 'vw_badges.dart' show badgeChip;
import 'wheel_reel.dart' show TokenIcon, tokenName;
import 'widgets.dart';

(IconData, Color) noticeLook(String kind) => switch (kind) {
      'trade' => (Icons.swap_horiz, VColors.green),
      'gift' => (Icons.card_giftcard, const VColor(0xFFFF6FB5)),
      'sold' => (Icons.storefront_outlined, VColors.gold),
      'code' => (Icons.redeem, VColors.violet),
      'drop' => (Icons.campaign_outlined, VColors.red),
      'party' => (Icons.groups, const VColor(0xFF4FB8E8)),
      'friend' => (Icons.person_add_alt_1, const VColor(0xFFFF8A4C)),
      _ => (Icons.notifications_none, VColors.muted),
    };

String agoText(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays < 30) return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
  final l = t.toLocal();
  return '${l.day}/${l.month}/${l.year}';
}

Future<void> openNotices(BuildContext context, [String tab = 'all']) =>
    Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'Notifications'), builder: (_) => NoticesScreen(tab: tab)));

/// The bell with how many are new.
class NoticeBell extends StatelessWidget {
  const NoticeBell({super.key, this.size = 46});
  final double size;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Notices.instance,
        builder: (context, _) {
          final n = Notices.instance.unread();
          return Tooltip(
            message: 'Notifications',
            child: Stack(clipBehavior: Clip.none, children: [
              Material(
                color: n > 0 ? VColors.red.withValues(alpha: 0.18) : VColors.panel2,
                shape: cutShape(cut: 9, side: BorderSide(color: n > 0 ? VColors.red : VColors.lineHi)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(onTap: () => openNotices(context), child: SizedBox(width: size, height: size, child: Icon(n > 0 ? Icons.notifications_active : Icons.notifications_none, size: size * 0.5, color: n > 0 ? VColors.red : VColors.text))),
              ),
              if (n > 0)
                Positioned(
                  right: -5,
                  top: -5,
                  child: IgnorePointer(
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 20),
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: ShapeDecoration(color: VColors.red, shape: cutShape(cut: 4, side: const BorderSide(color: VColors.bg, width: 1.5))),
                      child: Text(n > 99 ? '99+' : '$n', textAlign: TextAlign.center, style: VText.b(11, weight: FontWeight.w900, color: Colors.white)),
                    ),
                  ),
                ),
            ]),
          );
        },
      );
}

class NoticesScreen extends StatefulWidget {
  const NoticesScreen({super.key, this.tab = 'all', this.embedded = false});
  final String tab;

  /// Inside the VALOWISH tab, without its own top bar.
  final bool embedded;
  @override
  State<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends State<NoticesScreen> {
  late String tab = widget.tab;

  /// What was new when you came in keeps its mark until you leave.
  final Set<String> fresh = {};
  Timer? _seen;

  static const _tabs = [
    ('all', 'All', Icons.all_inbox_outlined),
    ('friend', 'Friends', Icons.person_add_alt_1),
    ('trade', 'Trades', Icons.swap_horiz),
    ('gift', 'Gifts', Icons.card_giftcard),
    ('drop', 'Drops', Icons.campaign_outlined),
    ('sold', 'Market', Icons.storefront_outlined),
    ('code', 'Codes', Icons.redeem),
    ('msg', 'Messages', Icons.chat_bubble_outline),
    ('party', 'Invites', Icons.groups),
  ];

  @override
  void initState() {
    super.initState();
    Notices.instance.refresh(force: true);
    _look();
  }

  @override
  void dispose() {
    _seen?.cancel();
    super.dispose();
  }

  /// Reading a tab for a moment marks it as read.
  void _look() {
    _seen?.cancel();
    _seen = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      final n = Notices.instance;
      for (final x in n.all) {
        if (!x.read) fresh.add(x.id);
      }
      for (final d in n.drops) {
        if (n.dropNew(d)) fresh.add('d${d['id']}');
      }
      for (final f in VwFriends.instance.incoming) {
        if (n.friendNew(f)) fresh.add('f${f['username']}');
      }
      n.markRead(tab == 'all' ? null : tab == 'msg' ? 'drop' : tab);
    });
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final n = Notices.instance;
        final wide = MediaQuery.sizeOf(context).width >= 900;
        return ListenableBuilder(
          listenable: Listenable.merge([n, TcgBook.instance, VwFriends.instance]),
          builder: (context, _) {
            Widget chip((String, String, IconData) t) {
              final c = t.$1 == 'all' ? VColors.text : t.$1 == 'msg' ? VColors.violet : noticeLook(t.$1).$2;
              final count = t.$1 == 'msg' ? 0 : n.unread(t.$1 == 'all' ? null : t.$1);
              return DeckPill(icon: t.$3, label: count > 0 ? '${t.$2}  $count' : t.$2, on: tab == t.$1, color: c == VColors.text ? VColors.red : c, onTap: () => setState(() {
                    tab = t.$1;
                    _look();
                  }));
            }

            final tools = [
              IconButton(tooltip: 'Notification settings', onPressed: () => showNoticeSettings(context), icon: const Icon(Icons.tune)),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'read') n.markRead();
                  if (v == 'clear' && await confirm(context, title: 'Clear the history?', message: 'Removes ${tab == 'all' ? 'every notification' : 'this tab\'s notifications'}. What you received stays yours, and offers and requests waiting for you stay too.', ok: 'Clear')) n.clear(tab == 'all' ? null : tab);
                },
                itemBuilder: (_) => const [PopupMenuItem(value: 'read', child: Text('Mark all as read')), PopupMenuItem(value: 'clear', child: Text('Clear the history'))],
              ),
            ];
            final tabs = [for (final t in _tabs) if (minigamesOn() || t.$1 == 'all' || t.$1 == 'friend') t];
            // 42.0: with room, the kinds stand beside the list and the list has columns.
            if (MediaQuery.sizeOf(context).width >= 1000) {
              Widget kind((String, String, IconData) t) {
                final c = t.$1 == 'all' ? VColors.red : t.$1 == 'msg' ? VColors.violet : noticeLook(t.$1).$2, on = tab == t.$1;
                final count = t.$1 == 'msg' ? 0 : n.unread(t.$1 == 'all' ? null : t.$1);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Stack(children: [
                    if (on) Positioned.fill(child: TabPlate(sub: true, color: c)),
                    Material(
                      color: Colors.transparent,
                      shape: cutShape(cut: 8),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => setState(() {
                          tab = t.$1;
                          _look();
                        }),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                          child: Row(children: [
                            Icon(t.$3, size: 20, color: on ? c : VColors.muted),
                            const SizedBox(width: 12),
                            Expanded(child: Text(t.$2, style: VText.d(16.5, weight: FontWeight.w800, color: on ? VColors.text : VColors.muted))),
                            if (count > 0) TabCount(count),
                          ]),
                        ),
                      ),
                    ),
                  ]),
                );
              }

              final side = pagePad(context).left;
              return Scaffold(
                backgroundColor: widget.embedded ? Colors.transparent : null,
                appBar: widget.embedded ? null : AppBar(title: const Text('Notifications')),
                body: Padding(
                  padding: EdgeInsets.fromLTRB(side, widget.embedded ? 12 : 6, side, 0),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(
                      width: 236,
                      child: SingleChildScrollView(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (widget.embedded) Padding(padding: const EdgeInsets.only(left: 4, bottom: 10), child: Text('Notifications', style: VText.d(28, weight: FontWeight.w900))),
                          Panel(padding: const EdgeInsets.fromLTRB(8, 8, 8, 4), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final t in tabs) kind(t)])),
                          Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: tools)),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: ListView(padding: EdgeInsets.only(bottom: widget.embedded ? 90 : 60), children: [
                        if (s.cloud.user == null)
                          const _Empty(Icons.lock_outline, 'Log in to receive', 'Friend requests, gifts, trades and drops are sent to your VALOWISH account.')
                        else
                          ..._body(context, s, n, wide: true),
                      ]),
                    ),
                  ]),
                ),
              );
            }
            return Scaffold(
              backgroundColor: widget.embedded ? Colors.transparent : null,
              appBar: widget.embedded ? null : AppBar(title: const Text('Notifications'), actions: tools),
              body: RefreshIndicator(
                onRefresh: () => n.refresh(force: true),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: pagePad(context, top: widget.embedded ? 10 : 4, bottom: widget.embedded ? 180 : 60).copyWith(left: wide ? (MediaQuery.sizeOf(context).width - 860) / 2 : 16, right: wide ? (MediaQuery.sizeOf(context).width - 860) / 2 : 16),
                  children: [
                    if (widget.embedded) Row(children: [Expanded(child: Text('Notifications', style: VText.d(28, weight: FontWeight.w900))), ...tools]),
                    SizedBox(height: 44, child: ListView(scrollDirection: Axis.horizontal, children: [for (final t in _tabs) if (minigamesOn() || t.$1 == 'all' || t.$1 == 'friend') Padding(padding: const EdgeInsets.only(right: 7), child: Center(child: chip(t)))])),
                    const SizedBox(height: 14),
                    if (s.cloud.user == null)
                      const _Empty(Icons.lock_outline, 'Log in to receive', 'Friend requests, gifts, trades and drops are sent to your VALOWISH account.')
                    else
                      ..._body(context, s, n),
                  ],
                ),
              ),
            );
          },
        );
      });

  List<Widget> _body(BuildContext context, AppScope s, Notices n, {bool wide = false}) {
    for (final x in n.all) {
      for (final id in [...x.cards, '${x.m['card'] ?? ''}']) {
        TcgBook.instance.ensureCards([id]);
      }
    }
    // One timeline: history and drops together, newest first.
    final rows = <(DateTime, Widget)>[
      for (final x in n.all)
        if (tab == 'all' || x.kind == tab || (tab == 'msg' && x.body.isNotEmpty && (x.kind == 'gift' || x.kind == 'drop' || x.kind == 'code'))) (x.at, NoticeTile(x, fresh: !x.read || fresh.contains(x.id))),
      if (tab == 'all' || tab == 'drop' || tab == 'msg')
        for (final d in n.drops)
          if (tab != 'msg' || '${d['body'] ?? ''}'.isNotEmpty) (DateTime.tryParse('${d['at']}') ?? DateTime.now(), DropCard(d, fresh: n.dropNew(d) || fresh.contains('d${d['id']}'))),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    final waiting = [for (final t in n.trades) if (t['incoming'] == true) t].length;
    String day(DateTime t) {
      final l = t.toLocal(), now = DateTime.now();
      final d = DateTime(now.year, now.month, now.day).difference(DateTime(l.year, l.month, l.day)).inDays;
      return d <= 0 ? 'Today' : d == 1 ? 'Yesterday' : d < 7 ? 'This week' : 'Earlier';
    }

    final out = <Widget>[];
    if (tab == 'trade') {
      out.addAll([const TradesPanel(header: false), const SizedBox(height: 10), if (rows.isNotEmpty) const DeckTitle('ANSWERS', icon: Icons.history, color: VColors.muted)]);
    } else if (tab == 'all' && waiting > 0) {
      out.add(_Waiting(waiting, onTap: () => setState(() {
            tab = 'trade';
            _look();
          })));
    }
    if (tab == 'friend' || tab == 'all') {
      // 36.0: who wants to be friends, answered right here.
      final f = VwFriends.instance;
      final inc = tab == 'all' ? f.incoming.take(3).toList() : f.incoming;
      if (inc.isNotEmpty) {
        out.add(DeckTitle('FRIEND REQUESTS', icon: Icons.person_add_alt_1, color: noticeLook('friend').$2, sub: '${f.incoming.length} waiting for your answer'));
        out.addAll([for (final x in inc) FriendRow(x, 'incoming', key: ValueKey('in${x['username']}'))]);
        if (f.incoming.length > inc.length) {
          out.add(TextButton(
              onPressed: () => setState(() {
                    tab = 'friend';
                    _look();
                  }),
              child: Text('See all ${f.incoming.length} requests')));
        }
        out.add(const SizedBox(height: 10));
      }
      if (tab == 'friend') {
        if (f.sent.isNotEmpty) {
          out.add(DeckTitle('SENT', icon: Icons.schedule, color: VColors.muted, sub: '${f.sent.length} waiting for their answer'));
          out.addAll([for (final x in f.sent) FriendRow(x, 'sent', key: ValueKey('out${x['username']}'))]);
          out.add(const SizedBox(height: 10));
        }
        if (rows.isNotEmpty) out.add(const DeckTitle('ACCEPTED', icon: Icons.check, color: VColors.green));
        if (rows.isEmpty && f.incoming.isEmpty && f.sent.isEmpty) out.add(const _Empty(Icons.person_add_alt_1, 'No friend requests', 'When someone adds you, you can accept or deny it here. Requests you sent wait here too.'));
      }
    }
    if (tab == 'code') {
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: VColors.violet, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: () => redeemCode(context),
          icon: const Icon(Icons.redeem),
          label: const Text('Redeem a code'),
        ),
      ));
    }
    if (wide) {
      final days = <String, List<Widget>>{};
      for (final (at, w) in rows) {
        days.putIfAbsent(day(at), () => []).add(w);
      }
      for (final d in days.entries) {
        out.add(Padding(padding: const EdgeInsets.fromLTRB(2, 6, 0, 8), child: Text(d.key, style: VText.d(18, weight: FontWeight.w900, color: VColors.muted))));
        out.add(_Columns(d.value));
        out.add(const SizedBox(height: 10));
      }
    } else {
      var last = '';
      for (final (at, w) in rows) {
        final d = day(at);
        if (d != last) {
          last = d;
          out.add(Padding(padding: const EdgeInsets.fromLTRB(2, 8, 0, 8), child: Text(d, style: VText.b(13, weight: FontWeight.w800, color: VColors.muted))));
        }
        out.add(Padding(padding: const EdgeInsets.only(bottom: 9), child: w));
      }
    }
    if (rows.isEmpty && tab != 'trade' && tab != 'friend' && (tab != 'all' || VwFriends.instance.incoming.isEmpty)) {
      out.add(!n.loaded && tab != 'code'
          ? const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
          : switch (tab) {
              'gift' => const _Empty(Icons.card_giftcard, 'No gifts yet', 'When a player sends you WishCoins, cards or tokens, it shows here with their message.'),
              'drop' => const _Empty(Icons.campaign_outlined, 'No drops yet', 'Messages, codes and prizes from VALOWISH arrive here.'),
              'sold' => const _Empty(Icons.storefront_outlined, 'Nothing sold yet', 'When someone buys your card, you see who it was and how much you got.'),
              'code' => const _Empty(Icons.redeem, 'No codes redeemed yet', 'Every code you redeem from now on is kept here with its prizes.'),
              'msg' => const _Empty(Icons.chat_bubble_outline, 'No messages yet', 'Messages that come with gifts, codes and drops.'),
              'party' => const _Empty(Icons.groups, 'No invites yet', 'Friends can invite you to their party in Multiplayer.'),
              _ => const _Empty(Icons.notifications_none, 'Nothing here yet', 'Friend requests, gifts, trades, sales, codes, drops and invites all arrive here.'),
            });
    }
    return out;
  }
}

/// Cards of any height in as many columns as fit, dealt left to right.
class _Columns extends StatelessWidget {
  const _Columns(this.children);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final per = (c.maxWidth / 430).floor().clamp(1, 4);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var k = 0; k < per; k++) ...[
            if (k > 0) const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = k; i < children.length; i += per) Padding(padding: const EdgeInsets.only(bottom: 12), child: children[i]),
              ]),
            ),
          ],
        ]);
      });
}

class _Empty extends StatelessWidget {
  const _Empty(this.icon, this.title, this.sub);
  final IconData icon;
  final String title, sub;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 54, horizontal: 20),
        child: Column(children: [
          Icon(icon, size: 46, color: VColors.dim),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center, style: VText.d(23, weight: FontWeight.w900)),
          const SizedBox(height: 4),
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: Text(sub, textAlign: TextAlign.center, style: VText.b(13, color: VColors.muted))),
        ]),
      );
}

class _Waiting extends StatelessWidget {
  const _Waiting(this.n, {required this.onTap});
  final int n;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: VColors.green.withValues(alpha: 0.13),
          shape: cutShape(cut: 11, side: const BorderSide(color: VColors.green)),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(Icons.swap_horiz, color: VColors.green, size: 28),
            title: Text('$n trade offer${n == 1 ? '' : 's'} waiting for your answer', style: VText.d(18, weight: FontWeight.w900)),
            trailing: const Icon(Icons.chevron_right),
            onTap: onTap,
          ),
        ),
      );
}

/// WishCoins, XP, tokens, badges and cards in one line of chips and a strip.
class PrizeStrip extends StatelessWidget {
  const PrizeStrip({super.key, required this.coins, this.xp = 0, this.tokens = const {}, this.cards = const [], this.pictures = const [], this.badges = const [], this.plus = true});
  final int coins, xp;
  final Map<String, int> tokens;
  final List<String> cards, pictures, badges;
  final bool plus;

  factory PrizeStrip.of(Map r) => PrizeStrip(
        coins: (r['coins'] as num?)?.toInt() ?? 0,
        xp: (r['xp'] as num?)?.toInt() ?? 0,
        tokens: {for (final k in const ['luck', 'pirate', 'rare', 'free', 'keys', 'tickets', 'limited']) if ((r[k] as num? ?? asMap(r['tokens'])[k] as num? ?? 0) > 0) k: ((r[k] ?? asMap(r['tokens'])[k]) as num).toInt()},
        cards: [for (final x in asList(r['cards'])) '$x'],
        pictures: [for (final x in asList(r['pictures'])) '$x'],
        badges: [for (final x in asList(r['badges'])) '$x'],
      );

  bool get isEmpty => coins <= 0 && xp <= 0 && tokens.values.every((v) => v <= 0) && cards.isEmpty && pictures.isEmpty && badges.isEmpty;

  @override
  Widget build(BuildContext context) {
    if (isEmpty) return const SizedBox.shrink();
    final s = AppScope.of(context);
    for (final id in cards) {
      TcgBook.instance.ensureCards([id]);
    }
    Widget chip(Widget icon, String t, Color c) => Container(
          padding: const EdgeInsets.fromLTRB(8, 5, 11, 5),
          decoration: ShapeDecoration(color: c.withValues(alpha: 0.13), shape: cutShape(cut: 6, side: BorderSide(color: c.withValues(alpha: 0.5)))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [icon, const SizedBox(width: 6), Text(t, style: VText.d(15, weight: FontWeight.w800))]),
        );
    final items = [for (final id in cards) cardItem(s.catalog, id)];
    final p = plus ? '+' : '';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (coins > 0 || xp > 0 || tokens.isNotEmpty || pictures.isNotEmpty || badges.isNotEmpty)
        Wrap(spacing: 7, runSpacing: 7, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (coins > 0) Container(padding: const EdgeInsets.fromLTRB(9, 5, 11, 5), decoration: ShapeDecoration(color: VColors.gold.withValues(alpha: 0.14), shape: cutShape(cut: 6, side: BorderSide(color: VColors.gold.withValues(alpha: 0.6)))), child: Row(mainAxisSize: MainAxisSize.min, children: [if (plus) Text('+', style: VText.d(16, weight: FontWeight.w900, color: VColors.gold)), CoinAmount(coins, size: 16)])),
          if (xp > 0) chip(const Icon(Icons.trending_up, size: 17, color: VColors.green), '$p${fmt(xp)} XP', VColors.green),
          for (final e in tokens.entries)
            if (e.value > 0) chip(TokenIcon.of(e.key, size: 18), '$p${e.value} ${tokenName(e.key, e.value)}', VColors.violet),
          if (pictures.isNotEmpty) chip(const Icon(Icons.account_circle_outlined, size: 17, color: VColors.violet), '${pictures.length} picture${pictures.length == 1 ? '' : 's'}', VColors.violet),
          for (final b in badges) badgeChip(b),
        ]),
      if (items.isNotEmpty) ...[
        const SizedBox(height: 9),
        SizedBox(
          height: 170,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => SizedBox(width: 122, child: CollectCard(item: items[i], onTap: () => openCardViewer(context, items, i))),
          ),
        ),
      ],
    ]);
  }
}

/// One line of the history.
class NoticeTile extends StatelessWidget {
  const NoticeTile(this.n, {super.key, this.fresh = false});
  final Notice n;
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final (icon, c) = noticeLook(n.kind);
    final (title, _) = Notices.words(n);
    final prizes = PrizeStrip.of(n.m);
    final Item? sold = n.kind == 'sold' && n.m['card'] != null ? cardItem(s.catalog, '${n.m['card']}') : null;
    final live = n.kind == 'party' && Notices.instance.invites.any((x) => x.id == n.id);
    final wants = n.kind == 'party' && Notices.instance.asks.any((x) => x.id == n.id);
    return Dismissible(
      key: ValueKey(n.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => Notices.instance.remove(n.id),
      background: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 22), child: const Icon(Icons.delete_outline, color: VColors.red)),
      child: Container(
        decoration: ShapeDecoration(
          gradient: LinearGradient(colors: [c.withValues(alpha: fresh ? 0.2 : 0.08), VColors.panel, VColors.panel], stops: const [0, 0.5, 1]),
          shape: cutShape(cut: 12, side: BorderSide(color: fresh ? c.withValues(alpha: 0.75) : VColors.line)),
        ),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Stack(clipBehavior: Clip.none, children: [
              if (n.from.isNotEmpty)
                InkWell(onTap: () => openPerson(context, n.from), child: PersonPic(n.from, size: 46, border: c))
              else
                Container(width: 46, height: 46, decoration: ShapeDecoration(color: c.withValues(alpha: 0.16), shape: cutShape(cut: 8, side: BorderSide(color: c.withValues(alpha: 0.6)))), child: Icon(icon, color: c)),
              if (n.from.isNotEmpty) Positioned(right: -5, bottom: -5, child: Container(padding: const EdgeInsets.all(3), decoration: ShapeDecoration(color: c, shape: cutShape(cut: 4)), child: Icon(icon, size: 13, color: Colors.black))),
            ]),
            const SizedBox(width: 13),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: VText.d(18, weight: FontWeight.w900)),
                if (n.body.isNotEmpty && n.kind != 'party')
                  Padding(padding: const EdgeInsets.only(top: 3), child: SelectableText(n.kind == 'gift' ? '"${n.body}"' : n.body, style: VText.b(14, weight: FontWeight.w500)))
                else if (n.body.isNotEmpty)
                  Text(n.body, style: VText.b(13, color: VColors.muted)),
                if (n.kind == 'party' && n.m['code'] != null && !live) Text(n.m['answer'] == 'yes' ? 'You joined' : n.m['answer'] == 'no' ? 'You said no' : 'This invite has ended', style: VText.b(13, color: VColors.muted)),
                Text(agoText(n.at), style: VText.b(12, color: VColors.muted)),
              ]),
            ),
            if (fresh) Container(width: 9, height: 9, margin: const EdgeInsets.only(top: 6, left: 6), decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          ]),
          if (sold != null)
            Padding(
              padding: const EdgeInsets.only(top: 11),
              child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                SizedBox(width: 92, height: 128, child: CollectCard(item: sold, onTap: () => openCardViewer(context, [sold], 0))),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${n.m['name'] ?? sold.name}', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text('Sold for', style: VText.b(12, color: VColors.muted)),
                    CoinAmount(n.coins, size: 26),
                  ]),
                ),
              ]),
            )
          else if (!prizes.isEmpty)
            Padding(padding: const EdgeInsets.only(top: 11), child: prizes),
          if (wants)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(children: [
                Expanded(child: FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: Colors.black), onPressed: () => answerAsk(context, n, true), icon: const Icon(Icons.check, size: 18), label: const Text('Let them in'))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(onPressed: () => answerAsk(context, n, false), child: const Text('Not now'))),
              ]),
            ),
          if (live)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(children: [
                Expanded(child: FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: Colors.black), onPressed: () => answerInvite(context, n, true), icon: const Icon(Icons.login, size: 18), label: const Text('Join'))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(onPressed: () => answerInvite(context, n, false), child: const Text('Not now'))),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// Something VALOWISH sent: a message, a code, a prize to claim, or all three.
class DropCard extends StatefulWidget {
  const DropCard(this.d, {super.key, this.fresh = false});
  final Map<String, dynamic> d;
  final bool fresh;
  @override
  State<DropCard> createState() => _DropCardState();
}

class _DropCardState extends State<DropCard> {
  bool busy = false;

  Future<void> _claim() async {
    final s = AppScope.of(context), d = widget.d;
    setState(() => busy = true);
    try {
      final r = applyReward(s, asMap(await Supabase.instance.client.rpc('vw_cast_claim', params: {'cast_no': d['id']})), 'Drop: ${d['title']}');
      d['claimed'] = true;
      Notices.instance.add('drop', {'title': 'You claimed ${d['title']}', 'read': true, ...rewardNotice(r)}, quiet: true);
      if (mounted) await showReward(context, r, heading: 'DROP CLAIMED', code: '${d['title']}');
    } catch (e) {
      if (mounted) toast(context, e is PostgrestException ? e.message : 'That didn\'t go through. Check your connection and try again.');
      await Notices.instance.refresh(force: true);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final reward = asMap(d['reward']), code = '${d['code'] ?? ''}', body = '${d['body'] ?? ''}';
    final claimed = d['claimed'] == true, over = Notices.ended(d);
    final can = Notices.instance.claimable(d);
    final ends = DateTime.tryParse('${d['expires'] ?? ''}')?.toLocal();
    final c = can ? VColors.gold : VColors.red;
    return Container(
      decoration: ShapeDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: can ? 0.26 : 0.16), VColors.panel, VColors.panel], stops: const [0, 0.55, 1]),
        shape: cutShape(cut: 14, side: BorderSide(color: can ? VColors.gold : widget.fresh ? VColors.red.withValues(alpha: 0.75) : VColors.line, width: can ? 1.5 : 1)),
        shadows: [if (can && !liteEffects) BoxShadow(color: VColors.gold.withValues(alpha: 0.18), blurRadius: 22)],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 46,
            height: 46,
            padding: const EdgeInsets.all(9),
            decoration: ShapeDecoration(color: const Color(0xFF11161D), shape: cutShape(cut: 8, side: BorderSide(color: c.withValues(alpha: 0.8)))),
            child: Image.asset('assets/branding/valowish-mark-256.png', filterQuality: FilterQuality.medium),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${d['title']}', style: VText.d(20, weight: FontWeight.w900)),
              Text(['VALOWISH', agoText(DateTime.tryParse('${d['at']}') ?? DateTime.now()), if (over) 'ended' else if (ends != null) 'until ${ends.day}/${ends.month} ${ends.hour.toString().padLeft(2, '0')}:${ends.minute.toString().padLeft(2, '0')}'].join(' · '), style: VText.b(12, color: VColors.muted)),
            ]),
          ),
          if (widget.fresh) Container(width: 9, height: 9, margin: const EdgeInsets.only(top: 6, left: 6), decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        ]),
        if (body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 11), child: SelectableText(body, style: VText.b(14.5, weight: FontWeight.w500))),
        if (reward.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: PrizeStrip.of(reward)),
        if (code.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            decoration: ShapeDecoration(color: VColors.violet.withValues(alpha: 0.12), shape: cutShape(cut: 9, side: BorderSide(color: VColors.violet.withValues(alpha: 0.6)))),
            child: Row(children: [
              Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: SelectableText(code, style: VText.d(22, weight: FontWeight.w900, spacing: 2)))),
              IconButton(
                tooltip: 'Copy',
                icon: const Icon(Icons.copy, size: 18),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: code));
                  toast(context, 'Code copied');
                },
              ),
              FilledButton(style: FilledButton.styleFrom(backgroundColor: VColors.violet, foregroundColor: Colors.white), onPressed: over ? null : () => redeemCode(context, known: code), child: const Text('Redeem')),
            ]),
          ),
        if (reward.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 13),
            child: can
                ? FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: VColors.gold, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: busy ? null : _claim,
                    icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.redeem),
                    label: Text('Claim', style: VText.d(18, weight: FontWeight.w900, color: Colors.black)),
                  )
                : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(claimed ? Icons.check_circle : Icons.timer_off_outlined, size: 18, color: claimed ? VColors.green : VColors.muted),
                    const SizedBox(width: 7),
                    Text(claimed ? 'Claimed' : 'This drop has ended', style: VText.d(16, weight: FontWeight.w800, color: claimed ? VColors.green : VColors.muted)),
                  ]),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- banners

OverlayEntry? _banner;
Timer? _bannerOff;

void _closeBanner() {
  _bannerOff?.cancel();
  _banner?.remove();
  _banner = null;
}

/// An invite that was answered somewhere else has nothing left to ask.
void closeInviteBanner() => _closeBanner();

Future<void> _friend(String u, bool yes) async {
  try {
    await VwFriends.instance.answer(u, yes);
    if (yes) showAppToast('You and ${nameOf(u)} are friends now');
  } catch (_) {
    showAppToast('That didn\'t go through. Try again in Notifications.');
  }
}

/// Slides in at the top wherever you are in the app.
void showNoticeBanner(Notice n) {
  final overlay = appNavigatorKey.currentState?.overlay;
  if (overlay == null) return;
  _closeBanner();
  sfxPlay(n.kind == 'party' ? 'spin_land' : 'hit_2');
  final entry = OverlayEntry(builder: (_) => _Banner(n));
  _banner = entry;
  overlay.insert(entry);
  _bannerOff = Timer(Duration(seconds: n.kind == 'party' ? 25 : n.kind == 'friend' ? 12 : 6), _closeBanner);
}

class _Banner extends StatelessWidget {
  const _Banner(this.n);
  final Notice n;
  @override
  Widget build(BuildContext context) {
    final (icon, c) = noticeLook(n.kind);
    final (title, body) = Notices.words(n);
    final party = n.kind == 'party' && n.m['code'] != null;
    final asks = n.kind == 'friend' && VwFriends.instance.isIncoming(n.from);
    final wants = n.kind == 'party' && n.m['ask'] != null && n.m['code'] == null;
    BuildContext nav() => appNavigatorKey.currentContext ?? context;
    return Positioned(
      left: 0,
      right: 0,
      top: MediaQuery.paddingOf(context).top + 8,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: liteEffects ? 0 : 320),
            curve: Curves.easeOutBack,
            builder: (_, v, child) => Transform.translate(offset: Offset(0, (1 - v) * -110), child: child),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Dismissible(
                key: ValueKey('b${n.id}'),
                direction: DismissDirection.up,
                onDismissed: (_) => _closeBanner(),
                child: Material(
                  color: VColors.raised,
                  elevation: 14,
                  shape: cutShape(cut: 14, side: BorderSide(color: c, width: 1.5)),
                  clipBehavior: Clip.antiAlias,
                  child: Ink(
                    decoration: BoxDecoration(gradient: LinearGradient(colors: [c.withValues(alpha: 0.28), VColors.raised, VColors.raised], stops: const [0, 0.6, 1])),
                    child: InkWell(
                      onTap: () {
                        _closeBanner();
                        openNotices(nav(), n.kind);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Row(children: [
                            if (n.from.isNotEmpty) PersonPic(n.from, size: 44, border: c) else SizedBox(width: 44, height: 44, child: Icon(icon, color: c, size: 28)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900)),
                                if (body.isNotEmpty) Text(body, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
                              ]),
                            ),
                            IconButton(tooltip: 'Close', visualDensity: VisualDensity.compact, onPressed: _closeBanner, icon: const Icon(Icons.close, size: 18, color: VColors.muted)),
                          ]),
                          if (party || asks || wants)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Row(children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: Colors.black),
                                    onPressed: () {
                                      _closeBanner();
                                      asks ? _friend(n.from, true) : wants ? answerAsk(nav(), n, true) : answerInvite(nav(), n, true);
                                    },
                                    icon: Icon(asks || wants ? Icons.check : Icons.login, size: 18),
                                    label: Text(wants ? 'Let them in' : 'Accept'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () {
                                      _closeBanner();
                                      asks ? _friend(n.from, false) : wants ? answerAsk(nav(), n, false) : answerInvite(nav(), n, false);
                                    },
                                    child: const Text('Deny'),
                                  ),
                                ),
                              ]),
                            ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- settings

Future<void> showNoticeSettings(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: VColors.bg,
      isScrollControlled: true,
      constraints: BoxConstraints(maxWidth: 560, maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      builder: (_) => const SafeArea(child: SingleChildScrollView(padding: EdgeInsets.fromLTRB(16, 18, 16, 12), child: NoticeSettings())),
    );

/// Settings › Minigames, and the button on the notifications page.
class NoticeSettings extends StatelessWidget {
  const NoticeSettings({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: StorePrefs.instance,
        builder: (context, _) {
          final p = StorePrefs.instance;
          final on = p.on('notice.on');
          Future<void> put(String k, bool v) async {
            await p.put(k, v);
            Notices.instance.settingsChanged();
          }

          Widget row(String k, IconData i, Color c, String t, String sub, {bool enabled = true}) => SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(i, color: enabled ? c : VColors.dim),
                value: p.on(k),
                onChanged: enabled ? (v) => put(k, v) : null,
                title: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(sub, style: const TextStyle(fontSize: 11, color: VColors.muted)),
              );
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            row('notice.on', Icons.notifications_active_outlined, VColors.red, 'VALOWISH notifications', 'Off: everything still arrives and is kept in Notifications, without banners or numbers.'),
            row('notice.system', Icons.phonelink_ring_outlined, VColors.gold, 'Also when VALOWISH isn\'t in front', 'A notification on this device. On Android it also works while VALOWISH is closed, as long as its background service is on.', enabled: on),
            const Divider(height: 18),
            for (final k in kNoticeKinds) row('notice.${k.$1}', noticeLook(k.$1).$1, noticeLook(k.$1).$2, k.$2, k.$3, enabled: on),
          ]);
        },
      );
}
