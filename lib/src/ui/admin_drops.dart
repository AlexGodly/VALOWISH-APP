// VALOWISH 35.0, Admin › Drops: send a message, a gift code or a prize to
// everyone, to some users, or to everyone with a badge.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/json_util.dart';
import '../data/tcg_book.dart' show kTcgGames;
import '../engine/engine.dart' show fmt;
import 'admin_picker.dart' show pickPrizeItems;
import 'admin_screen.dart' show rewardText;
import 'card_deck.dart' show DeckTitle;
import 'notices_screen.dart' show DropCard, agoText;
import 'theme.dart';
import 'vw_badges.dart';
import 'wheel_reel.dart' show TokenIcon, tokenName;
import 'widgets.dart';
import 'wishcoin.dart' show WishCoin;
import 'premium_tabs.dart';

SupabaseClient get _db => Supabase.instance.client;
String _err(Object e) => e is PostgrestException ? e.message : 'That didn\'t go through. Check your connection and try again.';

String _who(Map a) => switch ('${a['kind']}') {
      'users' => asList(a['users']).map((u) => '@$u').join(', '),
      'badges' => 'Everyone with ${asList(a['badges']).map((b) => BadgeDefs.instance.nameOf('$b')).join(' or ')}',
      _ => 'Everyone',
    };

/// Writes a drop. [from]: edit it, or with [copy] start a new one like it.
Future<bool> openDropEditor(BuildContext context, {Map<String, dynamic>? from, bool copy = false, List<String> users = const []}) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _DropEditor(from: from, copy: copy, users: users))) ?? false;

class DropsAdminTab extends StatefulWidget {
  const DropsAdminTab({super.key});
  @override
  State<DropsAdminTab> createState() => _DropsAdminTabState();
}

class _DropsAdminTabState extends State<DropsAdminTab> {
  List<Map<String, dynamic>>? list;
  String q = '', show = 'all';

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

  Future<void> _open({Map<String, dynamic>? from, bool copy = false}) async {
    if (await openDropEditor(context, from: from, copy: copy)) _load();
  }

  Future<void> _delete(Map c) async {
    if (!await confirm(context, title: 'DELETE THIS DROP?', message: 'It disappears for everyone. What people already claimed stays theirs.', ok: 'DELETE', danger: true)) return;
    try {
      await _db.rpc('vw_admin_cast_delete', params: {'cast_no': c['id']});
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
    _load();
  }

  static bool _over(Map c) => DateTime.tryParse('${c['expires'] ?? ''}')?.isBefore(DateTime.now()) ?? false;

  @override
  Widget build(BuildContext context) {
    final words = q.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    final l = list == null
        ? null
        : [
            for (final c in list!)
              if (words.every('${c['title']} ${c['body']} ${c['code']} ${_who(asMap(c['audience']))}'.toLowerCase().contains))
                if (show == 'all' || (show == 'on') != _over(c)) c,
          ];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
      Row(children: [
        Expanded(child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search what was sent', isDense: true))),
        const SizedBox(width: 9),
        SizedBox(height: 48, child: FilledButton.icon(onPressed: _open, icon: const Icon(Icons.add, size: 19), label: const Text('NEW'))),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 7, runSpacing: 7, children: [
        for (final (k, t) in const [('all', 'All'), ('on', 'Still open'), ('over', 'Over')]) PremiumChip(showCheckmark: false, label: Text(t), selected: show == k, onSelected: (_) => setState(() => show = k)),
      ]),
      const SizedBox(height: 12),
      if (l == null)
        const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
      else if (l.isEmpty)
        Padding(padding: const EdgeInsets.all(26), child: Center(child: Muted(list!.isEmpty ? 'Nothing sent yet. Send a message, a gift code or prizes people claim.' : 'Nothing matches.')))
      else
        for (final c in l) Padding(padding: const EdgeInsets.only(bottom: 10), child: _card(c)),
    ]);
  }

  Widget _card(Map<String, dynamic> c) {
    final reward = asMap(c['reward']), over = _over(c), ends = DateTime.tryParse('${c['expires'] ?? ''}')?.toLocal();
    final claims = (c['claims'] as num?)?.toInt() ?? 0, reach = (c['reach'] as num?)?.toInt() ?? 0;
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 11, side: BorderSide(color: over ? VColors.line : VColors.gold.withValues(alpha: 0.55))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(from: c),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 13, 6, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${c['title']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900, height: 1.1))),
              PopupMenuButton<String>(
                tooltip: 'More',
                icon: const Icon(Icons.more_vert, color: VColors.muted),
                onSelected: (v) => switch (v) { 'edit' => _open(from: c), 'copy' => _open(from: c, copy: true), _ => _delete(c) },
                itemBuilder: (_) => const [PopupMenuItem(value: 'edit', child: Text('Edit')), PopupMenuItem(value: 'copy', child: Text('Send one like it')), PopupMenuItem(value: 'delete', child: Text('Delete'))],
              ),
            ]),
            Padding(
              padding: const EdgeInsets.only(right: 9),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('To ${_who(asMap(c['audience'])).replaceFirst('Everyone', 'everyone')}, ${agoText(DateTime.tryParse('${c['at']}') ?? DateTime.now())}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700, color: VColors.gold)),
                if ('${c['body']}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: Text('${c['body']}', maxLines: 3, overflow: TextOverflow.ellipsis, style: VText.b(14))),
                if (reward.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: Text(rewardText(reward), style: VText.b(14, weight: FontWeight.w800))),
                if ('${c['code']}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: Text('Code ${c['code']}', style: VText.d(17, weight: FontWeight.w800, color: VColors.violet))),
                const SizedBox(height: 10),
                if (reward.isNotEmpty) ...[
                  ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: reach == 0 ? 0 : (claims / reach).clamp(0.0, 1.0), minHeight: 6, backgroundColor: VColors.line, color: over ? VColors.muted : VColors.green)),
                  const SizedBox(height: 5),
                ],
                Text(
                  '${reward.isEmpty ? 'Sent to ${fmt(reach)}' : '${fmt(claims)} of ${fmt(reach)} claimed'}${ends == null ? '' : over ? ', over since ${ends.day}/${ends.month}' : ', until ${ends.day}/${ends.month}/${ends.year}'}',
                  style: VText.b(13, color: VColors.muted),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _DropEditor extends StatefulWidget {
  const _DropEditor({this.from, this.copy = false, this.users = const []});
  final Map<String, dynamic>? from;
  final bool copy;
  final List<String> users;
  bool get editing => from != null && !copy;
  @override
  State<_DropEditor> createState() => _DropEditorState();
}

class _DropEditorState extends State<_DropEditor> {
  final title = TextEditingController(), body = TextEditingController(), code = TextEditingController(), user = TextEditingController();
  final n = {for (final k in const ['coins', 'xp', 'luck', 'pirate', 'rare', 'free', 'keys', 'tickets', 'limited']) k: TextEditingController()};
  String kind = 'all';
  final List<String> users = [];
  final Set<String> badges = {}, giveBadges = {};
  List<String> cards = [], pictures = [];
  List<Map<String, dynamic>> codes = const [];
  int days = 0;

  /// When the drop being edited ends; [days] counts from now instead.
  DateTime? ends;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    BadgeDefs.instance.load();
    if (widget.users.isNotEmpty) {
      kind = 'users';
      users.addAll(widget.users);
    }
    if (widget.from case final c?) {
      title.text = '${c['title'] ?? ''}';
      body.text = '${c['body'] ?? ''}';
      code.text = '${c['code'] ?? ''}';
      final r = asMap(c['reward']), a = asMap(c['audience']);
      for (final k in n.keys) {
        if ((r[k] as num? ?? 0) > 0) n[k]!.text = '${r[k]}';
      }
      cards = [for (final x in asList(r['cards'])) '$x'];
      pictures = [for (final x in asList(r['pictures'])) '$x'];
      giveBadges.addAll([for (final x in asList(r['badges'])) '$x']);
      kind = '${a['kind'] ?? 'all'}';
      users.addAll([for (final x in asList(a['users'])) '$x']);
      badges.addAll([for (final x in asList(a['badges'])) '$x']);
      if (widget.editing) ends = DateTime.tryParse('${c['expires'] ?? ''}');
    }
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
    final edit = widget.editing;
    if (!await confirm(context, title: edit ? 'SAVE THE CHANGES?' : 'SEND THIS DROP?', message: '${edit ? 'For' : 'To'} ${_who(audience).replaceFirst('Everyone', 'everyone')}: ${what.isEmpty ? 'only the title' : what}. ${edit ? 'Whoever claimed it already keeps what they got.' : 'They get it right away.'}', ok: edit ? 'SAVE' : 'SEND')) return;
    setState(() => busy = true);
    try {
      final until = days > 0 ? DateTime.now().add(Duration(days: days)) : ends;
      await _db.rpc(edit ? 'vw_admin_cast_edit' : 'vw_admin_cast_save', params: {
        if (edit) 'cast_no': widget.from!['id'],
        'c': {
          'title': title.text.trim(),
          'body': body.text.trim(),
          'code': code.text.trim().toUpperCase(),
          'reward': reward,
          'audience': audience,
          'expires': until?.toUtc().toIso8601String() ?? '',
        }
      });
      if (mounted) {
        toast(context, edit ? 'Saved for everyone who has it' : 'Drop sent');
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
        appBar: AppBar(title: Text(widget.editing ? 'EDIT DROP' : 'NEW DROP')),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
              onPressed: busy ? null : _send,
              icon: Icon(widget.editing ? Icons.save_outlined : Icons.send),
              label: Text(widget.editing ? 'SAVE CHANGES' : 'Send to ${kind == 'all' ? 'everyone' : kind == 'users' ? '${users.length} USER${users.length == 1 ? '' : 's'}' : '${badges.length} BADGE${badges.length == 1 ? '' : 's'}'}'),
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
                if (widget.editing) Muted('${_who(audience)}. Send one like it to reach someone else.', size: 13.5) else ...[
                Wrap(spacing: 7, runSpacing: 7, children: [
                  for (final (k, l) in const [('all', 'Everyone'), ('users', 'Specific users'), ('badges', 'By badge')]) PremiumChip(label: Text(l), selected: kind == k, onSelected: (_) => setState(() => kind = k)),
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
                    for (final b in BadgeDefs.instance.defs.keys) PremiumChip(label: Text(BadgeDefs.instance.nameOf(b)), selected: badges.contains(b), onSelected: (v) => setState(() => v ? badges.add(b) : badges.remove(b))),
                  ]),
                ],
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
                    for (final b in BadgeDefs.instance.defs.keys) PremiumChip(label: Text(BadgeDefs.instance.nameOf(b)), selected: giveBadges.contains(b), onSelected: (v) => setState(() => v ? giveBadges.add(b) : giveBadges.remove(b))),
                  ]),
                ],
                const SizedBox(height: 22),
                const DeckTitle('HOW LONG', icon: Icons.timer_outlined, color: VColors.muted),
                Wrap(spacing: 7, runSpacing: 7, children: [
                  if (ends != null) PremiumChip(label: Text('Until ${ends!.toLocal().day}/${ends!.toLocal().month}, as it was'), selected: days == 0, onSelected: (_) => setState(() => days = 0)),
                  for (final d in const [0, 1, 3, 7, 30])
                    if (d > 0 || ends == null || !widget.editing)
                      PremiumChip(label: Text(d == 0 ? 'No end' : '$d day${d == 1 ? '' : 's'}${widget.editing ? ' from now' : ''}'), selected: days == d && (d > 0 || ends == null), onSelected: (_) => setState(() => days = d)),
                  if (ends != null)
                    ActionChip(
                      label: const Text('Take the end off'),
                      onPressed: () => setState(() {
                        ends = null;
                        days = 0;
                      }),
                    ),
                ]),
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
                    if (days > 0 || ends != null) 'expires': (days > 0 ? DateTime.now().add(Duration(days: days)) : ends!).toIso8601String(),
                  }),
                ),
              ]),
            ),
          ),
        ),
      );
}
