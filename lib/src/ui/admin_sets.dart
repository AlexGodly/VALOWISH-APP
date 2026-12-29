// VALOWISH 42.0, Admin › Code sets: many codes made at once, every one
// different and good for one person, all with the same prize. To hand out one by
// one: a giveaway, winners, a video.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/json_util.dart';
import '../engine/engine.dart' show fmt;
import '../platform/file_out.dart';
import 'admin_screen.dart' show openSetEditor, rewardText;
import 'notices_screen.dart' show agoText;
import 'premium_tabs.dart';
import 'profile_parts.dart' show ProfileTile, ProgressLine, TileGrid;
import 'theme.dart';
import 'widgets.dart';

SupabaseClient get _db => Supabase.instance.client;
String _err(Object e) => e is PostgrestException ? e.message : 'That didn\'t go through. Check your connection and try again.';
int _n(Object? v) => (v as num?)?.toInt() ?? 0;

/// 'on', 'off', 'over' or 'empty' (every code redeemed).
String setWorks(Map s) => s['off'] == true
    ? 'off'
    : (DateTime.tryParse('${s['expires'] ?? ''}')?.isBefore(DateTime.now()) ?? false)
        ? 'over'
        : _n(s['n']) > 0 && _n(s['used']) >= _n(s['n'])
            ? 'empty'
            : 'on';

class CodeSetsAdminTab extends StatefulWidget {
  const CodeSetsAdminTab({super.key});
  @override
  State<CodeSetsAdminTab> createState() => _CodeSetsAdminTabState();
}

class _CodeSetsAdminTabState extends State<CodeSetsAdminTab> {
  List<Map<String, dynamic>>? sets;
  String q = '', show = 'all';
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('vw_admin_sets');
      if (mounted) {
        setState(() {
          sets = [for (final x in asList(r)) if (x is Map) asMap(x)];
          error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          sets ??= const [];
          error = _err(e);
        });
      }
    }
  }

  Future<void> _new([Map? like]) async {
    final id = await openSetEditor(context, existing: like, copy: like != null);
    if (id == null) return;
    await _load();
    final made = (sets ?? const []).where((s) => s['id'] == id).firstOrNull;
    if (made != null && mounted) await _open(made);
  }

  Future<void> _open(Map<String, dynamic> s) async {
    final like = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _SetPage(s)));
    if (!mounted) return;
    await _load();
    if (like == true && mounted) await _new(s);
  }

  @override
  Widget build(BuildContext context) {
    final words = q.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    final l = sets == null ? null : [for (final s in sets!) if ((show == 'all' || (show == 'on') == (setWorks(s) == 'on')) && words.every('${s['name']} ${s['prefix']} ${s['note']} ${rewardText(asMap(s['reward']))}'.toLowerCase().contains)) s];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
      Row(children: [
        Expanded(child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search sets, prizes and notes', isDense: true))),
        const SizedBox(width: 9),
        SizedBox(height: 48, child: FilledButton.icon(onPressed: _new, icon: const Icon(Icons.add, size: 19), label: const Text('NEW SET'))),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 7, runSpacing: 7, children: [
        for (final (k, t) in const [('all', 'All'), ('on', 'Working'), ('done', 'Not working')]) PremiumChip(label: Text(t), selected: show == k, onSelected: (_) => setState(() => show = k)),
      ]),
      const SizedBox(height: 12),
      if (error != null) Panel(accent: VColors.red, child: Row(children: [Expanded(child: Text(error!)), TextButton(onPressed: _load, child: const Text('TRY AGAIN'))])),
      if (l == null)
        const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
      else if (l.isEmpty && error == null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Column(children: [
            const Icon(Icons.confirmation_number_outlined, size: 46, color: VColors.dim),
            const SizedBox(height: 11),
            Text(sets!.isEmpty ? 'No sets yet' : 'No set matches', style: VText.d(23, weight: FontWeight.w900)),
            if (sets!.isEmpty) ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Text('Make up to 1,000 different codes at once, all with the same prize. Each one works for one person.', textAlign: TextAlign.center, style: VText.b(14, color: VColors.muted))),
          ]),
        )
      else
        LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth >= 860 ? 2 : 1, w = (box.maxWidth - (cols - 1) * 10) / cols - 0.01;
          return Wrap(spacing: 10, runSpacing: 10, children: [for (final s in l) SizedBox(width: w, child: _card(s))]);
        }),
    ]);
  }

  Widget _card(Map<String, dynamic> s) {
    final st = setWorks(s), n = _n(s['n']), used = _n(s['used']);
    final (word, color) = switch (st) { 'on' => ('Working', VColors.green), 'off' => ('Paused', VColors.amber), 'over' => ('Ended', VColors.muted), _ => ('All redeemed', VColors.muted) };
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 11, side: BorderSide(color: st == 'on' ? VColors.gold.withValues(alpha: 0.6) : VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColors.gold.withValues(alpha: st == 'on' ? 0.16 : 0.03), VColors.panel])),
        child: InkWell(
          onTap: () => _open(s),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('${s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(21, weight: FontWeight.w900))),
                Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
                const SizedBox(width: 7),
                Text(word, style: VText.b(13, weight: FontWeight.w700, color: VColors.muted)),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right, color: VColors.muted),
              ]),
              const SizedBox(height: 4),
              Text(rewardText(asMap(s['reward'])).isEmpty ? 'No prize yet' : rewardText(asMap(s['reward'])), maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(14.5, weight: FontWeight.w800)),
              const SizedBox(height: 11),
              ProgressLine(n == 0 ? 0 : used / n, color: VColors.gold),
              const SizedBox(height: 7),
              Text('${fmt(used)} of ${fmt(n)} redeemed', style: VText.b(13, color: VColors.muted)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One set: its codes, who redeemed them, and what to do with it.
class _SetPage extends StatefulWidget {
  const _SetPage(this.set);
  final Map<String, dynamic> set;
  @override
  State<_SetPage> createState() => _SetPageState();
}

class _SetPageState extends State<_SetPage> {
  late Map<String, dynamic> s = widget.set;
  List<List>? codes;
  String show = 'free', q = '';
  bool busy = false;
  int per = 60;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('vw_admin_set_codes', params: {'set_no': s['id']});
      if (mounted) {
        setState(() {
          codes = [for (final x in asList(r)) if (x is List) x];
          s = {...s, 'n': codes!.length, 'used': codes!.where((c) => c.length > 1).length};
        });
      }
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  List<List> get _free => [for (final c in codes ?? const <List>[]) if (c.length == 1) c];

  Future<void> _copy(Iterable<String> l) async {
    if (l.isEmpty) return toast(context, 'There is no code left to copy');
    await Clipboard.setData(ClipboardData(text: l.join('\n')));
    if (mounted) toast(context, '${fmt(l.length)} code${l.length == 1 ? '' : 's'} copied, one on each line');
  }

  Future<void> _file(String ext) async {
    final all = codes ?? const <List>[];
    final text = ext == 'txt'
        ? _free.map((c) => c[0]).join('\r\n')
        : ['code,redeemed by,when', for (final c in all) '${c[0]},${c.length > 1 ? '${c[1]},${c[2]}' : ','}'].join('\r\n');
    final name = 'valowish-codes-${'${s['name']}'.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-')}';
    try {
      final r = await saveOrShareFile(Uint8List.fromList(utf8.encode(text)), name, ext, ext == 'txt' ? 'text/plain' : 'text/csv');
      if (mounted) toast(context, r);
    } catch (e) {
      if (mounted) toast(context, 'Couldn\'t save the file: $e');
    }
  }

  Future<void> _more() async {
    final v = await askText(context, title: 'HOW MANY MORE CODES', number: true, hint: 'Up to ${1000 - _n(s['n'])}');
    final n = int.tryParse((v ?? '').trim());
    if (n == null || n < 1) return;
    setState(() => busy = true);
    try {
      await _db.rpc('vw_admin_set_more', params: {'set_no': s['id'], 'n': n});
      await _load();
      if (mounted) toast(context, '${fmt(n)} new code${n == 1 ? '' : 's'}');
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _save(Map<String, dynamic> change, String done) async {
    final next = {...s, ...change};
    try {
      await _db.rpc('vw_admin_set_save', params: {'b': {for (final k in const ['id', 'name', 'reward', 'expires', 'each', 'note', 'off']) k: next[k] ?? (k == 'expires' ? '' : null)}});
      if (!mounted) return;
      setState(() => s = next);
      toast(context, done);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  Future<void> _edit() async {
    final id = await openSetEditor(context, existing: s);
    if (id == null || !mounted) return;
    try {
      final r = await _db.rpc('vw_admin_sets');
      final m = [for (final x in asList(r)) if (x is Map && x['id'] == s['id']) asMap(x)].firstOrNull;
      if (m != null && mounted) setState(() => s = m);
    } catch (_) {}
  }

  Future<void> _delete() async {
    final left = _free.length;
    if (!await confirm(context, title: 'DELETE ${'${s['name']}'.toUpperCase()}?', message: '${left == 0 ? 'Its codes are all redeemed.' : 'The ${fmt(left)} code${left == 1 ? '' : 's'} nobody redeemed stop working.'} What people already got stays theirs. This can\'t be undone.', ok: 'DELETE', danger: true)) return;
    try {
      await _db.rpc('vw_admin_set_delete', params: {'set_no': s['id']});
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = codes, ql = q.trim().toLowerCase();
    final l = [
      for (final c in all ?? const <List>[])
        if ((show == 'all' || (show == 'free') == (c.length == 1)) && (ql.isEmpty || '${c[0]} ${c.length > 1 ? c[1] : ''}'.toLowerCase().contains(ql))) c,
    ];
    final n = _n(s['n']), used = _n(s['used']), each = _n(s['each']), ends = DateTime.tryParse('${s['expires'] ?? ''}')?.toLocal();
    final st = setWorks(s);
    return Scaffold(
      appBar: AppBar(title: Text('${s['name']}'.toUpperCase()), actions: [
        IconButton(tooltip: 'Edit', onPressed: _edit, icon: const Icon(Icons.edit_outlined)),
        PopupMenuButton<String>(
          onSelected: (v) => switch (v) {
            'copy' => Navigator.pop(context, true),
            'off' => _save({'off': s['off'] != true}, s['off'] == true ? 'The codes work again' : 'Paused: nobody can redeem them'),
            _ => _delete(),
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'off', child: Text(s['off'] == true ? 'Let them work again' : 'Pause every code')),
            const PopupMenuItem(value: 'copy', child: Text('Make a set like it')),
            const PopupMenuItem(value: 'delete', child: Text('Delete the set')),
          ],
        ),
      ]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
            Panel(
              accent: st == 'on' ? VColors.gold : VColors.muted,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(switch (st) { 'on' => 'Every code gives', 'off' => 'Paused. Every code would give', 'over' => 'Ended. Every code gave', _ => 'All redeemed. Every code gave' }, style: VText.b(13, weight: FontWeight.w700, color: VColors.muted)),
                const SizedBox(height: 3),
                Text(rewardText(asMap(s['reward'])).isEmpty ? 'Nothing yet: add a prize' : rewardText(asMap(s['reward'])), style: VText.d(21, weight: FontWeight.w900)),
                const SizedBox(height: 7),
                Text(
                  '${each == 0 ? 'One person can redeem as many as they get' : each == 1 ? 'One code for each person' : 'Up to $each codes for each person'}${ends == null ? ', no end' : ', until ${ends.day}/${ends.month}/${ends.year} at ${ends.hour}:${ends.minute.toString().padLeft(2, '0')}'}.',
                  style: VText.b(13.5, color: VColors.muted),
                ),
                if ('${s['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text('${s['note']}', style: VText.b(13.5, color: VColors.muted))),
              ]),
            ),
            const SizedBox(height: 12),
            TileGrid([
              ProfileTile('Codes', ProfileTile.number(fmt(n)), icon: Icons.confirmation_number_outlined, color: VColors.gold),
              ProfileTile('Redeemed', ProfileTile.number(fmt(used)), icon: Icons.redeem, color: VColors.green),
              ProfileTile('Left', ProfileTile.number(fmt(n - used)), icon: Icons.hourglass_empty, color: VColors.red),
            ], phone: 3, tablet: 3, wide: 3),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(onPressed: all == null ? null : () => _copy(_free.map((c) => '${c[0]}')), icon: const Icon(Icons.copy_all, size: 19), label: const Text('COPY ALL THAT ARE LEFT')),
              OutlinedButton.icon(onPressed: all == null ? null : () => _copy(_free.take(1).map((c) => '${c[0]}')), icon: const Icon(Icons.copy, size: 18), label: const Text('COPY ONE')),
              OutlinedButton.icon(onPressed: all == null ? null : () => _file('txt'), icon: const Icon(Icons.description_outlined, size: 19), label: const Text('TEXT FILE')),
              OutlinedButton.icon(onPressed: all == null ? null : () => _file('csv'), icon: const Icon(Icons.table_chart_outlined, size: 19), label: const Text('SHEET WITH WHO')),
              if (n < 1000) OutlinedButton.icon(onPressed: busy ? null : _more, icon: const Icon(Icons.add, size: 19), label: const Text('MORE CODES')),
            ]),
            const SizedBox(height: 18),
            PremiumTabs(
              [PTab('free', 'Left', Icons.hourglass_empty, count: n - used), PTab('used', 'Redeemed', Icons.redeem, count: used), PTab('all', 'All', Icons.list, count: n)],
              value: show,
              sub: true,
              counts: true,
              color: VColors.gold,
              onChanged: (v) => setState(() {
                show = v;
                per = 60;
              }),
            ),
            const SizedBox(height: 10),
            TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search a code or who redeemed it', isDense: true)),
            const SizedBox(height: 12),
            if (all == null)
              const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
            else if (l.isEmpty)
              Padding(padding: const EdgeInsets.all(26), child: Center(child: Muted(ql.isNotEmpty ? 'No code matches.' : show == 'used' ? 'Nobody redeemed one yet.' : 'Every code is redeemed.')))
            else
              LayoutBuilder(builder: (context, box) {
                final cols = (box.maxWidth / 270).floor().clamp(1, 4), w = (box.maxWidth - (cols - 1) * 8) / cols - 0.01;
                return Wrap(spacing: 8, runSpacing: 8, children: [for (final c in l.take(per)) SizedBox(width: w, child: _code(c))]);
              }),
            if (l.length > per) Padding(padding: const EdgeInsets.only(top: 12), child: OutlinedButton(onPressed: () => setState(() => per += 120), child: Text('SHOW MORE (${fmt(l.length - per)} LEFT)'))),
          ]),
        ),
      ),
    );
  }

  Widget _code(List c) {
    final used = c.length > 1;
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 8, side: BorderSide(color: used ? VColors.line : VColors.gold.withValues(alpha: 0.5))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Clipboard.setData(ClipboardData(text: '${c[0]}'));
          toast(context, '${c[0]} copied');
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 10, 11, 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(fit: BoxFit.scaleDown, child: Text('${c[0]}', style: VText.d(18, weight: FontWeight.w900, spacing: 0.8, color: used ? VColors.muted : VColors.text))),
                if (used) Text('@${c[1]}, ${agoText(DateTime.tryParse('${c[2]}')?.toLocal() ?? DateTime.now())}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, weight: FontWeight.w600, color: VColors.green)),
              ]),
            ),
            Icon(used ? Icons.check_circle : Icons.copy, size: 18, color: used ? VColors.green : VColors.muted),
          ]),
        ),
      ),
    );
  }
}
