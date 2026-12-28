// VALOWISH 27.7: the admins' badge studio: every badge (Owner and OG too)
// with a live preview editor: text, icon or picture or letters, icon and
// text colours, a solid or gradient background, border, glow and animation.

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';

SupabaseClient get _db => Supabase.instance.client;

String _err(Object e) => e is PostgrestException ? e.message : '$e';

const _swatches = [
  '#FFFFFF', '#000000', '#FF4655', '#B8860B', '#F0B232', '#FFF4C2', '#FFE8A3', '#3A2600',
  '#0E6E66', '#6C4BD8', '#9EF0E1', '#2EC4B6', '#3FA9E0', '#1E40AF', '#7A1FA2', '#FF2E9A',
  '#FF6FB5', '#22C55E', '#14532D', '#F97316', '#EF4444', '#64748B', '#1F2937', '#0B0F14',
];

/// The Badges tab: every badge as a card, with edit and delete.
class BadgesAdminTab extends StatefulWidget {
  const BadgesAdminTab({super.key});
  @override
  State<BadgesAdminTab> createState() => _BadgesAdminTabState();
}

class _BadgesAdminTabState extends State<BadgesAdminTab> {
  String q = '';
  Map<String, int> given = const {};

  @override
  void initState() {
    super.initState();
    BadgeDefs.instance.load(force: true);
    _count();
  }

  Future<void> _count() async {
    try {
      final r = await _db.rpc('vw_admin_badge_counts');
      if (mounted && r is Map) setState(() => given = {for (final e in r.entries) '${e.key}': (e.value as num).toInt()});
    } catch (_) {}
  }

  Future<void> _who(Map b) async {
    await showDialog<void>(context: context, builder: (_) => _Holders('${b['id']}', '${b['name']}'));
    _count();
  }

  Future<void> _edit([Map? b]) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => BadgeEditor(existing: b)));
    if (saved == true) BadgeDefs.instance.load(force: true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: BadgeDefs.instance,
        builder: (context, _) {
          final ql = q.toLowerCase();
          final all = BadgeDefs.instance.defs.values.where((b) => ql.isEmpty || '${b['name']} ${b['id']}'.toLowerCase().contains(ql)).toList();
          final w = MediaQuery.sizeOf(context).width;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 80), children: [
            Row(children: [
              Expanded(child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search badges', isDense: true), onChanged: (v) => setState(() => q = v))),
              const SizedBox(width: 10),
              FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('NEW BADGE')),
            ]),
            const SizedBox(height: 8),
            const Muted('Tap a badge to change it. Give them to a user in Users, or put them in gift codes and drops.', size: 13.5),
            const SizedBox(height: 12),
            if (all.isEmpty)
              const Padding(padding: EdgeInsets.all(30), child: Center(child: Muted('No badges yet.')))
            else
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final b in all)
                  SizedBox(
                    width: w >= 900 ? 300 : (w >= 600 ? (w - 52) / 2 : w - 32),
                    child: Material(
                      color: VColors.panel,
                      shape: cutShape(cut: 12, side: BorderSide(color: (badgeHex(b['color']) ?? VColors.red).withValues(alpha: 0.5))),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _edit(b),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              badgeChip('${b['id']}'),
                              const Spacer(),
                              IconButton(tooltip: 'Edit', visualDensity: VisualDensity.compact, onPressed: () => _edit(b), icon: const Icon(Icons.edit_outlined, size: 18)),
                              IconButton(
                                tooltip: 'Delete',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.delete_outline, size: 18, color: VColors.red),
                                onPressed: () async {
                                  if (!await confirm(context, title: 'DELETE ${b['name']}?', message: 'Everyone who has it loses it.', ok: 'DELETE', danger: true)) return;
                                  try {
                                    await _db.rpc('vw_admin_delete_badge', params: {'badge': '${b['id']}'});
                                  } catch (e) {
                                    if (context.mounted) toast(context, _err(e));
                                  }
                                  BadgeDefs.instance.load(force: true);
                                },
                              ),
                            ]),
                            const SizedBox(height: 8),
                            Text('${b['name']}', style: VText.d(18, weight: FontWeight.w900)),
                            Text('${b['description'] ?? ''}'.isEmpty ? 'No description' : '${b['description']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
                            const SizedBox(height: 6),
                            TextButton.icon(
                              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4), visualDensity: VisualDensity.compact),
                              onPressed: () => _who(b),
                              icon: const Icon(Icons.people_outline, size: 18),
                              label: Text((given['${b['id']}'] ?? 0) == 0 ? 'NOT GIVEN YET' : 'GIVEN TO ${given['${b['id']}']}'),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
          ]);
        },
      );
}

/// Who was given a badge; take it back, or give it to someone by username.
class _Holders extends StatefulWidget {
  const _Holders(this.id, this.name);
  final String id, name;
  @override
  State<_Holders> createState() => _HoldersState();
}

class _HoldersState extends State<_Holders> {
  List<Map>? l;
  String q = '';
  final add = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    add.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('vw_admin_badge_users', params: {'b': widget.id});
      if (mounted) setState(() => l = [for (final x in (r is List ? r : const [])) if (x is Map) x]);
    } catch (e) {
      if (mounted) {
        setState(() => l = const []);
        toast(context, _err(e));
      }
    }
  }

  Future<void> _set(String user, bool on) async {
    try {
      await _db.rpc('vw_admin_give_badge', params: {'target': user, 'badge': widget.id, 'on_': on});
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
    await _load();
  }

  Future<void> _give() async {
    final u = add.text.trim().toLowerCase().replaceFirst('@', '');
    if (u.isEmpty) return;
    try {
      final r = await _db.rpc('vw_admin_people', params: {'q': u, 'sort': 'name', 'only_': '', 'lim': 50, 'off': 0});
      final m = [for (final x in (r is Map && r['l'] is List ? r['l'] as List : const [])) if (x is Map && x['username'] == u) x].firstOrNull;
      if (m == null) {
        if (mounted) toast(context, 'No VALOWISH user is called @$u');
        return;
      }
      add.clear();
      await _set('${m['id']}', true);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = [for (final x in l ?? const <Map>[]) if ('${x['u']}'.contains(q)) x];
    return AlertDialog(
      title: Text('WHO HAS ${widget.name.toUpperCase()}'),
      content: SizedBox(
        width: 420,
        height: 430,
        child: Column(children: [
          TextField(controller: add, onSubmitted: (_) => _give(), decoration: InputDecoration(prefixIcon: const Icon(Icons.person_add_alt), hintText: 'Give it to a username', isDense: true, suffixIcon: IconButton(tooltip: 'Give', onPressed: _give, icon: const Icon(Icons.check)))),
          const SizedBox(height: 8),
          TextField(onChanged: (v) => setState(() => q = v.trim().toLowerCase()), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search who has it', isDense: true)),
          const SizedBox(height: 8),
          Expanded(
            child: l == null
                ? const Center(child: CircularProgressIndicator())
                : shown.isEmpty
                    ? Center(child: Muted(l!.isEmpty ? 'Nobody was given it yet.' : 'Nobody matches.'))
                    : ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (_, i) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('@${shown[i]['u']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          trailing: TextButton(onPressed: () => _set('${shown[i]['id']}', false), child: const Text('TAKE BACK')),
                        ),
                      ),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('DONE'))],
    );
  }
}

/// Make or edit a badge, with a live preview on dark and light.
class BadgeEditor extends StatefulWidget {
  const BadgeEditor({super.key, this.existing});
  final Map? existing;
  @override
  State<BadgeEditor> createState() => _BadgeEditorState();
}

class _BadgeEditorState extends State<BadgeEditor> {
  late final Map<String, dynamic> st = Map<String, dynamic>.from((widget.existing?['style'] as Map?) ?? const {
    'icon': 'star',
    'iconColor': '#FFFFFF',
    'textColor': '#FFFFFF',
    'bg': ['#FF4655', '#7A1FA2'],
    'border': '#FFB3BC',
    'anim': 'none',
  });
  late final id = TextEditingController(text: '${widget.existing?['id'] ?? ''}');
  late final name = TextEditingController(text: '${widget.existing?['name'] ?? ''}');
  late final desc = TextEditingController(text: '${widget.existing?['description'] ?? ''}');
  late final text = TextEditingController(text: '${st['text'] ?? ''}');
  late final picture = TextEditingController(text: '${widget.existing?['icon'] ?? ''}');
  late final letters = TextEditingController(text: '${widget.existing?['label'] ?? ''}');
  late String iconMode = '${st['icon'] ?? ''}'.isNotEmpty ? 'icon' : (picture.text.isNotEmpty ? 'picture' : (letters.text.isNotEmpty ? 'letters' : 'none'));
  bool busy = false;

  List<String> get bg => [for (final x in (st['bg'] is List ? st['bg'] as List : const [])) '$x'];

  Map<String, dynamic> get _def => {
        'id': id.text.trim().toLowerCase(),
        'name': name.text.trim().isEmpty ? 'Badge' : name.text.trim(),
        'description': desc.text.trim(),
        'icon': iconMode == 'picture' ? picture.text.trim() : '',
        'label': iconMode == 'letters' ? letters.text.trim() : '',
        'color': bg.isNotEmpty ? bg.first : '#FF4655',
        'style': {
          ...st,
          'icon': iconMode == 'icon' ? (st['icon'] ?? 'star') : '',
          'text': text.text.trim(),
        },
      };

  Future<void> _save() async {
    final d = _def;
    if (!RegExp(r'^[a-z0-9_-]{2,24}$').hasMatch('${d['id']}')) {
      toast(context, 'The id is 2 to 24 letters, numbers, - or _.');
      return;
    }
    if (name.text.trim().isEmpty) {
      toast(context, 'Give the badge a name.');
      return;
    }
    setState(() => busy = true);
    try {
      await _db.rpc('vw_admin_save_badge', params: {'b': d});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        toast(context, _err(e));
      }
    }
  }

  Future<String?> _pickColor(String title, String? cur) => showDialog<String>(
        context: context,
        builder: (c) {
          final hex = TextEditingController(text: cur ?? '#FFFFFF');
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 340,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final h in _swatches)
                    InkWell(
                      onTap: () => Navigator.pop(c, h),
                      child: Container(width: 32, height: 32, decoration: BoxDecoration(color: badgeHex(h), borderRadius: BorderRadius.circular(6), border: Border.all(color: h == cur ? VColors.white : VColors.white24, width: h == cur ? 2 : 1))),
                    ),
                ]),
                const SizedBox(height: 12),
                TextField(controller: hex, decoration: const InputDecoration(labelText: 'Or a colour code (#RRGGBB)')),
              ]),
            ),
            actions: [
              if (cur != null) TextButton(onPressed: () => Navigator.pop(c, ''), child: const Text('NONE')),
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('CANCEL')),
              FilledButton(
                onPressed: () {
                  final v = hex.text.trim().toUpperCase();
                  Navigator.pop(c, RegExp(r'^#[0-9A-F]{6}$').hasMatch(v) ? v : null);
                },
                child: const Text('USE'),
              ),
            ],
          );
        },
      );

  Widget _colorRow(String label, String key, {bool optional = false}) {
    final v = st[key] as String?;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: Text(v == null || v.isEmpty ? (optional ? 'None' : 'Default') : v, style: VText.b(11, color: VColors.muted)),
      trailing: Container(width: 34, height: 34, decoration: BoxDecoration(color: badgeHex(v) ?? Colors.transparent, borderRadius: BorderRadius.circular(8), border: Border.all(color: VColors.white38))),
      onTap: () async {
        final r = await _pickColor(label.toUpperCase(), v);
        if (r == null) return;
        setState(() => r.isEmpty ? st.remove(key) : st[key] = r);
      },
    );
  }

  Widget _section(String t, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t, style: VText.m(10, color: VColors.gold)),
          const SizedBox(height: 8),
          ...children,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final def = _def;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final preview = Container(
      padding: const EdgeInsets.all(18),
      decoration: ShapeDecoration(
        gradient: const LinearGradient(colors: [VColor(0xFF1A1F27), VColors.bg]),
        shape: cutShape(cut: 14, side: BorderSide(color: VColors.gold.withValues(alpha: 0.5))),
      ),
      child: Column(children: [
        Text('PREVIEW', style: VText.m(10, color: VColors.gold)),
        const SizedBox(height: 14),
        StyledBadge(key: ValueKey(def.toString()), def: def),
        const SizedBox(height: 10),
        StyledBadge(key: ValueKey('c${def.toString()}'), def: def, compact: true),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const VColor(0xFFECEFF3), borderRadius: BorderRadius.circular(8)),
          child: StyledBadge(key: ValueKey('l${def.toString()}'), def: def),
        ),
      ]),
    );
    final form = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _section('BADGE', [
        TextField(controller: id, enabled: widget.existing == null, decoration: const InputDecoration(labelText: 'Id (a-z, 0-9, - or _)'), onChanged: (_) => setState(() {})),
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Name'), onChanged: (_) => setState(() {})),
        TextField(controller: text, decoration: const InputDecoration(labelText: 'Text on the badge (empty = the name)'), onChanged: (_) => setState(() {})),
        TextField(controller: desc, maxLength: 200, decoration: const InputDecoration(labelText: 'Description (shown when you hold or hover it)')),
      ]),
      _section('ICON', [
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'icon', label: Text('ICON')),
            ButtonSegment(value: 'picture', label: Text('PICTURE')),
            ButtonSegment(value: 'letters', label: Text('LETTERS')),
            ButtonSegment(value: 'none', label: Text('NONE')),
          ],
          selected: {iconMode},
          onSelectionChanged: (v) => setState(() => iconMode = v.first),
        ),
        const SizedBox(height: 10),
        if (iconMode == 'icon')
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in kBadgeIcons.entries)
              InkWell(
                onTap: () => setState(() => st['icon'] = e.key),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: st['icon'] == e.key ? VColors.gold.withValues(alpha: 0.25) : VColors.black26,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: st['icon'] == e.key ? VColors.gold : VColors.line),
                  ),
                  child: Icon(e.value, size: 20),
                ),
              ),
          ]),
        if (iconMode == 'picture') TextField(controller: picture, decoration: const InputDecoration(labelText: 'Picture link'), onChanged: (_) => setState(() {})),
        if (iconMode == 'letters') TextField(controller: letters, maxLength: 4, decoration: const InputDecoration(labelText: 'Letters or an emoji (up to 4)'), onChanged: (_) => setState(() {})),
      ]),
      _section('COLOURS', [
        _colorRow('Icon colour', 'iconColor'),
        _colorRow('Text colour', 'textColor'),
        _colorRow('Border', 'border'),
        _colorRow('Glow', 'glow', optional: true),
      ]),
      _section('BACKGROUND', [
        const Muted('One colour for a solid background, 2 to 4 for a gradient.', size: 11),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final (i, h) in bg.indexed)
            InputChip(
              avatar: CircleAvatar(backgroundColor: badgeHex(h), radius: 9),
              label: Text(h),
              onPressed: () async {
                final r = await _pickColor('BACKGROUND COLOUR ${i + 1}', h);
                if (r == null || r.isEmpty) return;
                setState(() => st['bg'] = [...bg]..[i] = r);
              },
              onDeleted: bg.length <= 1 ? null : () => setState(() => st['bg'] = [...bg]..removeAt(i)),
            ),
          if (bg.length < 4)
            ActionChip(
              avatar: const Icon(Icons.add, size: 16),
              label: const Text('ADD COLOUR'),
              onPressed: () async {
                final r = await _pickColor('BACKGROUND COLOUR ${bg.length + 1}', null);
                if (r == null || r.isEmpty) return;
                setState(() => st['bg'] = [...bg, r]);
              },
            ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          const Text('Gradient angle'),
          Expanded(child: Slider(value: ((st['angle'] as num?) ?? 0).toDouble(), min: 0, max: 360, divisions: 24, label: '${((st['angle'] as num?) ?? 0).round()}°', onChanged: (v) => setState(() => st['angle'] = v.round()))),
        ]),
      ]),
      _section('ANIMATION', [
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final a in kBadgeAnims) ChoiceChip(label: Text(a.$2), selected: (st['anim'] ?? 'none') == a.$1, onSelected: (_) => setState(() => st['anim'] = a.$1)),
        ]),
      ]),
    ]);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'NEW BADGE' : 'EDIT ${widget.existing!['name']}'.toUpperCase()),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.icon(
              onPressed: busy ? null : _save,
              icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_outlined, size: 18),
              label: const Text('SAVE'),
            ),
          ),
        ],
      ),
      body: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 3, child: ListView(padding: const EdgeInsets.all(16), children: [form])),
              SizedBox(width: 340, child: Padding(padding: const EdgeInsets.all(16), child: preview)),
            ])
          : ListView(padding: const EdgeInsets.all(16), children: [preview, const SizedBox(height: 12), form]),
    );
  }
}
