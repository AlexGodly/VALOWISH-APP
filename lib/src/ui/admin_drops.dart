// VALOWISH 35.0, Admin › Drops: send a message, a gift code or a prize to
// everyone, to some users, or to everyone with a badge.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/json_util.dart';
import '../data/tcg_book.dart' show kTcgGames;
import '../engine/engine.dart' show fmt;
import 'admin_screen.dart' show pickPrizeItems, rewardText;
import 'card_deck.dart' show DeckTitle;
import 'notices_screen.dart' show DropCard, agoText;
import 'theme.dart';
import 'vw_badges.dart';
import 'wheel_reel.dart' show TokenIcon, tokenName;
import 'widgets.dart';
import 'wishcoin.dart' show WishCoin;

SupabaseClient get _db => Supabase.instance.client;
String _err(Object e) => e is PostgrestException ? e.message : 'That didn\'t go through. Check your connection and try again.';

String _who(Map a) => switch ('${a['kind']}') {
      'users' => asList(a['users']).map((u) => '@$u').join(', '),
      'badges' => 'Everyone with ${asList(a['badges']).map((b) => BadgeDefs.instance.nameOf('$b')).join(' or ')}',
      _ => 'Everyone',
    };

class DropsAdminTab extends StatefulWidget {
  const DropsAdminTab({super.key});
  @override
  State<DropsAdminTab> createState() => _DropsAdminTabState();
}

class _DropsAdminTabState extends State<DropsAdminTab> {
  List<Map<String, dynamic>>? list;

  @override
  void initState() {
    super.initState();
    BadgeDefs.instance.load();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('vw_admin_casts');
      if (mounted) setState(() => list = [for (final x in asList(r)) if (x is Map) asMap(x)]);
    } catch (e) {
      if (mounted) {
        setState(() => list = const []);
        toast(context, _err(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = list;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 80), children: [
      FilledButton.icon(
        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
        onPressed: () async {
          final r = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const _DropEditor()));
          if (r == true) _load();
        },
        icon: const Icon(Icons.campaign_outlined),
        label: const Text('NEW DROP'),
      ),
      const SizedBox(height: 14),
      if (l == null)
        const Center(child: CircularProgressIndicator())
      else if (l.isEmpty)
        const Muted('Nothing sent yet. A drop can be just a message, a gift code, or prizes people claim.')
      else
        for (final c in l)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${c['title']}', style: VText.d(20, weight: FontWeight.w900))),
                  IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (!await confirm(context, title: 'DELETE THIS DROP?', message: 'It disappears for everyone. What people already claimed stays theirs.', ok: 'DELETE', danger: true)) return;
                      try {
                        await _db.rpc('vw_admin_cast_delete', params: {'cast_no': c['id']});
                      } catch (e) {
                        if (context.mounted) toast(context, _err(e));
                      }
                      _load();
                    },
                  ),
                ]),
                Text('${_who(asMap(c['audience']))} · ${agoText(DateTime.tryParse('${c['at']}') ?? DateTime.now())}', style: VText.b(12, color: VColors.gold)),
                if ('${c['body']}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${c['body']}', maxLines: 4, overflow: TextOverflow.ellipsis, style: VText.b(13))),
                if (asMap(c['reward']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(rewardText(asMap(c['reward'])), style: VText.b(13, weight: FontWeight.w700))),
                if ('${c['code']}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Code ${c['code']}', style: VText.d(16, weight: FontWeight.w800, color: VColors.violet))),
                const SizedBox(height: 8),
                Text(asMap(c['reward']).isEmpty ? 'Sent to ${fmt(c['reach'] as num? ?? 0)}' : '${fmt(c['claims'] as num? ?? 0)} of ${fmt(c['reach'] as num? ?? 0)} claimed', style: VText.b(12, color: VColors.muted)),
              ]),
            ),
          ),
    ]);
  }
}

class _DropEditor extends StatefulWidget {
  const _DropEditor();
  @override
  State<_DropEditor> createState() => _DropEditorState();
}

class _DropEditorState extends State<_DropEditor> {
  final title = TextEditingController(), body = TextEditingController(), code = TextEditingController(), user = TextEditingController();
  final n = {for (final k in const ['coins', 'xp', 'luck', 'pirate', 'rare', 'free', 'keys', 'tickets']) k: TextEditingController()};
  String kind = 'all';
  final List<String> users = [];
  final Set<String> badges = {}, giveBadges = {};
  List<String> cards = [], pictures = [];
  List<Map<String, dynamic>> codes = const [];
  int days = 0;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    BadgeDefs.instance.load();
    _db.rpc('vw_admin_codes').then((r) {
      if (mounted) setState(() => codes = [for (final x in asList(r)) if (x is Map) asMap(x)]);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    for (final c in [title, body, code, user, ...n.values]) {
      c.dispose();
    }
    super.dispose();
  }

  int _n(String k) => int.tryParse(n[k]!.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  Map<String, dynamic> get reward => {
        for (final k in n.keys) if (_n(k) > 0) k: _n(k),
        if (cards.isNotEmpty) 'cards': cards,
        if (pictures.isNotEmpty) 'pictures': pictures,
        if (giveBadges.isNotEmpty) 'badges': giveBadges.toList(),
      };

  Map<String, dynamic> get audience => switch (kind) { 'users' => {'kind': 'users', 'users': users}, 'badges' => {'kind': 'badges', 'badges': badges.toList()}, _ => {'kind': 'all'} };

  void _addUser() {
    for (final u in user.text.toLowerCase().split(RegExp(r'[\s,]+'))) {
      final x = u.replaceFirst('@', '').trim();
      if (x.isNotEmpty && !users.contains(x)) users.add(x);
    }
    setState(() => user.clear());
  }

  Future<void> _send() async {
    if (kind == 'users' && user.text.trim().isNotEmpty) _addUser();
    if (title.text.trim().isEmpty) return toast(context, 'Give the drop a title.');
    if (kind == 'users' && users.isEmpty) return toast(context, 'Add at least one username.');
    if (kind == 'badges' && badges.isEmpty) return toast(context, 'Pick at least one badge.');
    final what = [if (body.text.trim().isNotEmpty) 'a message', if (code.text.trim().isNotEmpty) 'code ${code.text.trim().toUpperCase()}', if (reward.isNotEmpty) rewardText(reward)].join(', ');
    if (!await confirm(context, title: 'SEND THIS DROP?', message: 'To ${_who(audience)}: ${what.isEmpty ? 'only the title' : what}. They get it right away.', ok: 'SEND')) return;
    setState(() => busy = true);
    try {
      await _db.rpc('vw_admin_cast_save', params: {
        'c': {
          'title': title.text.trim(),
          'body': body.text.trim(),
          'code': code.text.trim().toUpperCase(),
          'reward': reward,
          'audience': audience,
          'expires': days == 0 ? '' : DateTime.now().add(Duration(days: days)).toUtc().toIso8601String(),
        }
      });
      if (mounted) {
        toast(context, 'Drop sent');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        toast(context, _err(e));
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('NEW DROP')),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
              onPressed: busy ? null : _send,
              icon: const Icon(Icons.send),
              label: Text('SEND TO ${kind == 'all' ? 'EVERYONE' : kind == 'users' ? '${users.length} USER${users.length == 1 ? '' : 'S'}' : '${badges.length} BADGE${badges.length == 1 ? '' : 'S'}'}'),
            ),
          ),
        ),
        body: ListenableBuilder(
          listenable: BadgeDefs.instance,
          builder: (context, _) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                const DeckTitle('WHO GETS IT', icon: Icons.people_outline, color: VColors.red),
                Wrap(spacing: 7, runSpacing: 7, children: [
                  for (final (k, l) in const [('all', 'Everyone'), ('users', 'Specific users'), ('badges', 'By badge')]) ChoiceChip(label: Text(l), selected: kind == k, onSelected: (_) => setState(() => kind = k)),
                ]),
                if (kind == 'users') ...[
                  const SizedBox(height: 10),
                  TextField(controller: user, onSubmitted: (_) => _addUser(), decoration: InputDecoration(labelText: 'Username (several with commas)', suffixIcon: IconButton(icon: const Icon(Icons.add), onPressed: _addUser))),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [for (final u in users) InputChip(label: Text('@$u'), onDeleted: () => setState(() => users.remove(u)))]),
                ],
                if (kind == 'badges') ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final b in BadgeDefs.instance.defs.keys) FilterChip(label: Text(BadgeDefs.instance.nameOf(b)), selected: badges.contains(b), onSelected: (v) => setState(() => v ? badges.add(b) : badges.remove(b))),
                  ]),
                ],
                const SizedBox(height: 22),
                const DeckTitle('MESSAGE', icon: Icons.chat_bubble_outline, color: VColors.violet),
                TextField(controller: title, maxLength: 80, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Title')),
                TextField(controller: body, maxLength: 2000, minLines: 3, maxLines: 10, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Message (optional)')),
                const SizedBox(height: 14),
                const DeckTitle('GIFT CODE', icon: Icons.redeem, color: VColors.violet, sub: 'Optional: people redeem it with one tap'),
                TextField(controller: code, textCapitalization: TextCapitalization.characters, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Code')),
                if (codes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(spacing: 6, runSpacing: 6, children: [for (final c in codes.take(12)) ActionChip(label: Text('${c['code']}'), onPressed: () => setState(() => code.text = '${c['code']}'))]),
                  ),
                const SizedBox(height: 22),
                const DeckTitle('PRIZES', icon: Icons.card_giftcard, color: VColors.gold, sub: 'Optional: everyone who gets the drop can claim them once'),
                LayoutBuilder(builder: (context, box) {
                  final cols = box.maxWidth >= 620 ? 4 : 2, w = (box.maxWidth - (cols - 1) * 10) / cols;
                  return Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final k in n.keys)
                      SizedBox(
                        width: w,
                        child: TextField(
                          controller: n[k],
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: k == 'coins' ? 'WishCoins' : k == 'xp' ? 'XP' : tokenName(k, 2),
                            prefixIcon: Padding(padding: const EdgeInsets.all(12), child: k == 'coins' ? const WishCoin(size: 20) : k == 'xp' ? const Icon(Icons.trending_up, size: 20, color: VColors.green) : TokenIcon.of(k, size: 20)),
                          ),
                        ),
                      ),
                  ]);
                }),
                const SizedBox(height: 6),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.style_outlined),
                  title: Text(cards.isEmpty ? 'Cards: none' : 'Cards: ${cards.length}'),
                  subtitle: const Text('Any VALORANT or card game card'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final r = await pickPrizeItems(context, 'CARDS IN THIS DROP', ['skins', 'buddies', 'playercards', 'sprays', 'playertitles', 'flex', for (final g in kTcgGames) 'tcg:${g.id}'], cards);
                    if (r != null) setState(() => cards = r);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.account_circle_outlined),
                  title: Text(pictures.isEmpty ? 'VALOWISH pictures: none' : 'VALOWISH pictures: ${pictures.length}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final r = await pickPrizeItems(context, 'PICTURES IN THIS DROP', const ['playercards'], [for (final p in pictures) 'playercards:$p']);
                    if (r != null) setState(() => pictures = [for (final id in r) id.split(':').last]);
                  },
                ),
                if (BadgeDefs.instance.defs.isNotEmpty) ...[
                  Text('Badges to give', style: VText.b(13, weight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final b in BadgeDefs.instance.defs.keys) FilterChip(label: Text(BadgeDefs.instance.nameOf(b)), selected: giveBadges.contains(b), onSelected: (v) => setState(() => v ? giveBadges.add(b) : giveBadges.remove(b))),
                  ]),
                ],
                const SizedBox(height: 22),
                const DeckTitle('HOW LONG', icon: Icons.timer_outlined, color: VColors.muted),
                Wrap(spacing: 7, runSpacing: 7, children: [for (final d in const [0, 1, 3, 7, 30]) ChoiceChip(label: Text(d == 0 ? 'No end' : '$d day${d == 1 ? '' : 's'}'), selected: days == d, onSelected: (_) => setState(() => days = d))]),
                const SizedBox(height: 22),
                const DeckTitle('PREVIEW', icon: Icons.visibility_outlined, color: VColors.muted, sub: 'What they see'),
                IgnorePointer(
                  child: DropCard({
                    'id': 0,
                    'title': title.text.trim().isEmpty ? 'Title' : title.text.trim(),
                    'body': body.text.trim(),
                    'code': code.text.trim().toUpperCase(),
                    'reward': reward,
                    'at': DateTime.now().toIso8601String(),
                    if (days > 0) 'expires': DateTime.now().add(Duration(days: days)).toIso8601String(),
                  }),
                ),
              ]),
            ),
          ),
        ),
      );
}
