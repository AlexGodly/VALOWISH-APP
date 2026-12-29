// VALOWISH 27.7: the admins' badge studio: every badge (Owner and OG too).
// 42.0: designs to start from, 150 icons, shapes, patterns, more motion, any
// color, and the badge shown where people meet it.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/json_util.dart';
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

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

  Future<void> _edit([Map? b, bool copy = false]) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => BadgeEditor(existing: b, copy: copy)));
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
                              Expanded(child: Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, child: badgeChip('${b['id']}')))),
                              IconButton(tooltip: 'Edit', visualDensity: VisualDensity.compact, onPressed: () => _edit(b), icon: const Icon(Icons.edit_outlined, size: 18)),
                              IconButton(tooltip: 'Make one like it', visualDensity: VisualDensity.compact, onPressed: () => _edit(b, true), icon: const Icon(Icons.copy_all_outlined, size: 18)),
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

/// Designs to start from.
const _designs = <(String, Map<String, dynamic>)>[
  ('Champion', {'icon': 'emoji_events', 'iconColor': '#FFF4C2', 'textColor': '#FFFFFF', 'textColor2': '#FFE8A3', 'bg': ['#B8860B', '#F0B232', '#7A5200'], 'border': '#FFF4C2', 'inner': true, 'shape': 'hex', 'pattern': 'gloss', 'anim': 'shine', 'glow': '#F0B232'}),
  ('Radiant', {'icon': 'auto_awesome', 'iconColor': '#FFFFFF', 'textColor': '#3A2600', 'bg': ['#FFF4C2', '#FFE8A3', '#9EF0E1'], 'border': '#FFFFFF', 'shape': 'cut', 'pattern': 'rays', 'anim': 'sparkle', 'glow': '#FFE8A3'}),
  ('VALOWISH', {'icon': 'star', 'iconColor': '#FFFFFF', 'textColor': '#FFFFFF', 'bg': ['#FF4655', '#7A1FA2'], 'border': '#FFB3BC', 'shape': 'cut', 'pattern': 'stripes', 'anim': 'shine'}),
  ('Neon', {'icon': 'bolt', 'iconColor': '#2EF2D0', 'textColor': '#2EF2D0', 'bg': ['#06151A', '#0B0F14'], 'border': '#2EF2D0', 'width': 1.5, 'glow': '#2EF2D0', 'shape': 'round', 'font': 'wide', 'anim': 'neon'}),
  ('Singularity', {'icon': 'blur_on', 'iconColor': '#E6D7FF', 'textColor': '#FFFFFF', 'textColor2': '#B79BFF', 'bg': ['#120B24', '#3A1A6B', '#120B24'], 'border': '#8A63F0', 'glow': '#7041E6', 'shape': 'slant', 'pattern': 'grid', 'anim': 'chase'}),
  ('Phoenix', {'icon': 'local_fire_department', 'iconColor': '#FFE8A3', 'textColor': '#FFFFFF', 'bg': ['#7A1F00', '#F97316', '#FFC23D'], 'border': '#FFC23D', 'glow': '#F97316', 'shape': 'ribbon', 'pattern': 'gloss', 'anim': 'pulse'}),
  ('Ice', {'icon': 'ac_unit', 'iconColor': '#FFFFFF', 'textColor': '#07324A', 'bg': ['#E8FAFF', '#8FDCF7', '#3FA9E0'], 'border': '#FFFFFF', 'shape': 'hex', 'pattern': 'gloss', 'anim': 'sparkle'}),
  ('Sakura', {'icon': 'local_florist', 'iconColor': '#FFFFFF', 'textColor': '#FFFFFF', 'bg': ['#FF8FC1', '#FF6FB5', '#B04C9A'], 'border': '#FFD9EC', 'shape': 'pill', 'pattern': 'dots', 'anim': 'float', 'caps': false}),
  ('Hacker', {'icon': 'terminal', 'iconColor': '#22C55E', 'textColor': '#22C55E', 'bg': ['#04120A', '#0B1F14'], 'border': '#14532D', 'shape': 'square', 'pattern': 'scan', 'font': 'wide', 'anim': 'none'}),
  ('Staff', {'icon': 'verified_user', 'iconColor': '#FFFFFF', 'textColor': '#FFFFFF', 'bg': ['#1E40AF', '#3FA9E0'], 'border': '#9ED8FF', 'inner': true, 'shape': 'cut', 'pattern': 'gloss', 'anim': 'none'}),
  ('Rainbow', {'icon': 'celebration', 'iconColor': '#FFFFFF', 'textColor': '#FFFFFF', 'bg': ['#FF4655', '#F0B232', '#22C55E', '#3FA9E0'], 'border': '#FFFFFF', 'shape': 'round', 'pattern': 'gloss', 'anim': 'rainbow'}),
  ('Carbon', {'icon': 'diamond', 'iconColor': '#C9D3DD', 'textColor': '#FFFFFF', 'textColor2': '#9AA7B4', 'bg': ['#2A323B', '#11161B'], 'border': '#64748B', 'inner': true, 'shape': 'slant', 'pattern': 'stripes', 'anim': 'shine'}),
  ('Ticket', {'icon': 'redeem', 'iconColor': '#3A2600', 'textColor': '#3A2600', 'bg': ['#FFE8A3', '#F0B232'], 'border': '#B8860B', 'shape': 'ticket', 'pattern': 'none', 'anim': 'icon'}),
  ('Simple', {'icon': '', 'textColor': '#FFFFFF', 'bg': ['#1F2937'], 'border': '#64748B', 'shape': 'round', 'pattern': 'none', 'anim': 'none', 'caps': false, 'font': 'thin'}),
];

/// Make or edit a badge: designs to start from, then every part of it, with the
/// badge always in sight as people will see it.
class BadgeEditor extends StatefulWidget {
  const BadgeEditor({super.key, this.existing, this.copy = false});
  final Map? existing;

  /// A new badge that looks like [existing].
  final bool copy;
  bool get isNew => existing == null || copy;
  @override
  State<BadgeEditor> createState() => _BadgeEditorState();
}

class _BadgeEditorState extends State<BadgeEditor> {
  late Map<String, dynamic> st = Map<String, dynamic>.from((widget.existing?['style'] as Map?) ?? _designs[2].$2);
  late final id = TextEditingController(text: widget.isNew ? '' : '${widget.existing?['id'] ?? ''}');
  late final name = TextEditingController(text: '${widget.existing?['name'] ?? ''}');
  late final desc = TextEditingController(text: '${widget.existing?['description'] ?? ''}');
  late final text = TextEditingController(text: '${st['text'] ?? ''}');
  late final picture = TextEditingController(text: '${widget.existing?['icon'] ?? ''}');
  late final letters = TextEditingController(text: '${widget.existing?['label'] ?? ''}');
  late String iconMode = '${st['icon'] ?? ''}'.isNotEmpty ? 'icon' : (picture.text.isNotEmpty ? 'picture' : (letters.text.isNotEmpty ? 'letters' : 'none'));
  late String part = widget.isNew && !widget.copy ? 'design' : 'words';
  String iconQ = '', iconGroup = '';
  bool busy = false, _ownId = false;
  final _undo = <Map<String, dynamic>>[];

  @override
  void dispose() {
    for (final c in [id, name, desc, text, picture, letters]) {
      c.dispose();
    }
    super.dispose();
  }

  void _put(VoidCallback f) => setState(() {
        _undo.add({...st});
        if (_undo.length > 60) _undo.removeAt(0);
        f();
      });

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
          'icon': iconMode == 'icon' ? ('${st['icon'] ?? ''}'.isEmpty ? 'star' : st['icon']) : '',
          'text': text.text.trim(),
        },
      };

  /// The id comes from the name until you write one.
  void _named(String v) {
    if (widget.isNew && !_ownId) {
      final slug = v.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
      id.text = slug.length > 24 ? slug.substring(0, 24) : slug;
    }
    setState(() {});
  }

  Future<void> _save() async {
    final d = _def;
    if (name.text.trim().isEmpty) {
      setState(() => part = 'words');
      return toast(context, 'Give the badge a name.');
    }
    if (!RegExp(r'^[a-z0-9_-]{2,24}$').hasMatch('${d['id']}')) {
      setState(() => part = 'words');
      return toast(context, 'The id is 2 to 24 letters, numbers, - or _.');
    }
    if (widget.isNew && BadgeDefs.instance.defs.containsKey(d['id'])) {
      setState(() => part = 'words');
      return toast(context, 'There is a badge with this id already. Change the id.');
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

  /// Another look by chance: colors that go together, any shape and motion.
  void _random() => _put(() {
        final r = math.Random();
        String hex(double h, double sat, double v) => '#${(HSVColor.fromAHSV(1, h % 360, sat, v).toColor().toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
        final h = r.nextDouble() * 360, by = [20.0, 40.0, 150.0, 180.0][r.nextInt(4)], light = r.nextInt(4) == 0;
        T any<T>(List<T> l) => l[r.nextInt(l.length)];
        final ink = light ? hex(h, 0.8, 0.25) : '#FFFFFF';
        st = {
          'icon': any(kBadgeIcons.keys.toList()),
          'iconColor': light ? ink : hex(h + by, 0.2, 1),
          'textColor': ink,
          if (!light && r.nextBool()) 'textColor2': hex(h + by, 0.35, 1),
          'bg': light ? [hex(h, 0.12, 1), hex(h + by, 0.4, 0.95)] : [hex(h, 0.8, 0.75), hex(h + by, 0.75, 0.6), if (r.nextBool()) hex(h, 0.9, 0.3)],
          'angle': any([0, 45, 90, 135]),
          'border': hex(h + by, 0.35, 1),
          if (r.nextBool()) 'glow': hex(h, 0.8, 0.9),
          'inner': r.nextInt(3) == 0,
          'shape': any(kBadgeShapes).$1,
          'pattern': any(kBadgePatterns).$1,
          'anim': any(kBadgeAnims).$1,
        };
        iconMode = 'icon';
      });

  Future<void> _color(String title, String key, {bool optional = false}) async {
    final r = await pickBadgeColor(context, title, st[key] as String?, none: optional, near: [...bg, for (final k in const ['iconColor', 'textColor', 'textColor2', 'border', 'glow']) if ('${st[k] ?? ''}'.isNotEmpty) '${st[k]}']);
    if (r != null) _put(() => r.isEmpty ? st.remove(key) : st[key] = r);
  }

  Widget _colorTile(String label, String key, {bool optional = false}) {
    final v = st[key] as String?;
    return Material(
      color: VColors.panel2,
      shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _color(label, key, optional: optional),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: ShapeDecoration(color: badgeHex(v) ?? Colors.transparent, shape: cutShape(cut: 6, side: const BorderSide(color: VColors.lineHi))),
              child: badgeHex(v) == null ? const Icon(Icons.block, size: 17, color: VColors.muted) : null,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13.5, weight: FontWeight.w800)),
                Text(v == null || v.isEmpty ? (optional ? 'None' : 'As it comes') : v, style: VText.b(12, color: VColors.muted)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _two(List<Widget> l) => LayoutBuilder(builder: (context, box) {
        final cols = box.maxWidth >= 560 ? 3 : 2, w = (box.maxWidth - (cols - 1) * 8) / cols - 0.01;
        return Wrap(spacing: 8, runSpacing: 8, children: [for (final x in l) SizedBox(width: w, child: x)]);
      });

  Widget _section(String t, IconData i, List<Widget> children, {String note = ''}) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Icon(i, size: 19, color: VColors.gold), const SizedBox(width: 9), Text(t, style: VText.d(19, weight: FontWeight.w900))]),
          if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(note, style: VText.b(13, color: VColors.muted))),
          const SizedBox(height: 11),
          ...children,
        ]),
      );

  Widget _choice(String key, List<(String, String)> all, String usual, {IconData Function(String)? icon}) => Wrap(spacing: 7, runSpacing: 7, children: [
        for (final x in all) PremiumChip(avatar: icon == null ? null : Icon(icon(x.$1)), label: Text(x.$2), selected: (st[key] ?? usual) == x.$1, selectedColor: VColors.gold, onSelected: (_) => _put(() => st[key] = x.$1)),
      ]);

  /// Small badges with only one thing changed, to pick by eye.
  Widget _look(String key, List<(String, String)> all, String usual) {
    final d = _def;
    return LayoutBuilder(builder: (context, box) {
      final cols = (box.maxWidth / 150).floor().clamp(2, 5), w = (box.maxWidth - (cols - 1) * 8) / cols - 0.01;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final x in all)
          SizedBox(
            width: w,
            child: Material(
              color: (st[key] ?? usual) == x.$1 ? VColors.gold.withValues(alpha: 0.16) : VColors.panel2,
              shape: cutShape(cut: 8, side: BorderSide(color: (st[key] ?? usual) == x.$1 ? VColors.gold : VColors.line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _put(() => st[key] = x.$1),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 13, 8, 9),
                  child: Column(children: [
                    SizedBox(height: 28, child: FittedBox(fit: BoxFit.scaleDown, child: IgnorePointer(child: StyledBadge(def: {...d, 'style': {...asMap(d['style']), key: x.$1}})))),
                    const SizedBox(height: 9),
                    Text(x.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, weight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
          ),
      ]);
    });
  }

  Widget _slider(String label, String key, double usual, double min, double max, int steps, String Function(double) say) {
    final v = ((st[key] as num?) ?? usual).toDouble().clamp(min, max);
    return Row(children: [
      SizedBox(width: 86, child: Text(label, style: VText.b(13.5, weight: FontWeight.w700))),
      Expanded(child: Slider(value: v, min: min, max: max, divisions: steps, onChanged: (x) => setState(() => st[key] = double.parse(x.toStringAsFixed(2))))),
      SizedBox(width: 62, child: Text(say(v), textAlign: TextAlign.end, style: VText.b(13.5, weight: FontWeight.w800))),
    ]);
  }

  List<Widget> _design() => [
        _section('Start from a design', Icons.auto_awesome_mosaic_outlined, note: 'Its words stay yours. Change anything after.', [
          LayoutBuilder(builder: (context, box) {
            final cols = (box.maxWidth / 170).floor().clamp(2, 5), w = (box.maxWidth - (cols - 1) * 8) / cols - 0.01;
            return Wrap(spacing: 8, runSpacing: 8, children: [
              for (final x in _designs)
                SizedBox(
                  width: w,
                  height: 74,
                  child: Material(
                    color: VColors.panel2,
                    shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _put(() {
                        st = {...x.$2};
                        iconMode = '${st['icon'] ?? ''}'.isEmpty ? 'none' : 'icon';
                      }),
                      child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: IgnorePointer(child: StyledBadge(def: {'name': name.text.trim().isEmpty ? x.$1 : name.text.trim(), 'style': x.$2}, scale: 1.15)))),
                    ),
                  ),
                ),
            ]);
          }),
          const SizedBox(height: 11),
          OutlinedButton.icon(onPressed: _random, icon: const Icon(Icons.casino_outlined, size: 19), label: const Text('SURPRISE ME')),
        ]),
        if (BadgeDefs.instance.defs.values.any((b) => b['style'] is Map && (b['style'] as Map).isNotEmpty))
          _section('Or from one of your badges', Icons.copy_all_outlined, [
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final b in BadgeDefs.instance.defs.values)
                if (b['style'] is Map && (b['style'] as Map).isNotEmpty)
                  InkWell(
                    onTap: () => _put(() {
                      st = {...Map<String, dynamic>.from(b['style'] as Map)}..remove('text');
                      iconMode = '${st['icon'] ?? ''}'.isEmpty ? 'none' : 'icon';
                    }),
                    child: Padding(padding: const EdgeInsets.all(3), child: IgnorePointer(child: StyledBadge(def: b))),
                  ),
            ]),
          ]),
      ];

  List<Widget> _words() => [
        _section('Words', Icons.title, [
          TextField(controller: name, maxLength: 30, decoration: const InputDecoration(labelText: 'Name'), onChanged: _named),
          TextField(controller: text, maxLength: 24, decoration: const InputDecoration(labelText: 'On the badge (empty: its name)'), onChanged: (_) => setState(() {})),
          TextField(controller: desc, maxLength: 200, minLines: 1, maxLines: 3, decoration: const InputDecoration(labelText: 'What it is for', hintText: 'Shown when someone holds or hovers it'), onChanged: (_) => setState(() {})),
          TextField(
            controller: id,
            enabled: widget.isNew,
            decoration: const InputDecoration(labelText: 'Id', helperText: 'Its name for VALOWISH. It can\'t change later.'),
            onChanged: (_) => setState(() => _ownId = true),
          ),
        ]),
        _section('Letters', Icons.text_fields, [
          _choice('font', const [('bold', 'Bold'), ('wide', 'Wide'), ('italic', 'Italic'), ('thin', 'Thin')], 'bold'),
          const SizedBox(height: 6),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: st['caps'] != false, onChanged: (v) => _put(() => st['caps'] = v), title: Text('All capitals', style: VText.b(14.5, weight: FontWeight.w700))),
        ]),
      ];

  List<Widget> _icon() {
    final ql = iconQ.toLowerCase().trim();
    final groups = {
      for (final g in kBadgeIconGroups.entries)
        if (iconGroup.isEmpty || g.key == iconGroup || ql.isNotEmpty) g.key: [for (final e in g.value.entries) if (ql.isEmpty || e.key.replaceAll('_', ' ').contains(ql) || g.key.toLowerCase().contains(ql)) e],
    }..removeWhere((_, l) => l.isEmpty);
    return [
      _section('What goes next to the words', Icons.emoji_symbols, [
        Align(
          alignment: Alignment.centerLeft,
          child: PremiumSwitch<String>(
            color: VColors.gold,
            segments: const [
              ButtonSegment(value: 'icon', icon: Icon(Icons.star), label: Text('Icon')),
              ButtonSegment(value: 'picture', icon: Icon(Icons.image_outlined), label: Text('Picture')),
              ButtonSegment(value: 'letters', icon: Icon(Icons.abc), label: Text('Letters')),
              ButtonSegment(value: 'none', icon: Icon(Icons.block), label: Text('Nothing')),
            ],
            selected: {iconMode},
            onSelectionChanged: (v) => setState(() => iconMode = v.first),
          ),
        ),
        if (iconMode != 'none') ...[
          const SizedBox(height: 11),
          _choice('side', const [('left', 'Before the words'), ('right', 'After them'), ('both', 'Both sides'), ('only', 'No words')], 'left'),
        ],
      ]),
      if (iconMode == 'icon')
        _section('${kBadgeIcons.length} icons', Icons.apps, [
          TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search icons, like fire or crown', isDense: true), onChanged: (v) => setState(() => iconQ = v)),
          const SizedBox(height: 10),
          Wrap(spacing: 7, runSpacing: 7, children: [
            for (final g in ['', ...kBadgeIconGroups.keys]) PremiumChip(label: Text(g.isEmpty ? 'All' : g), selected: iconGroup == g && ql.isEmpty, selectedColor: VColors.gold, onSelected: (_) => setState(() => iconGroup = g)),
          ]),
          for (final g in groups.entries) ...[
            Padding(padding: const EdgeInsets.only(top: 14, bottom: 8), child: Text(g.key, style: VText.d(16, weight: FontWeight.w800, color: VColors.muted))),
            Wrap(spacing: 7, runSpacing: 7, children: [
              for (final e in g.value)
                Tooltip(
                  message: e.key.replaceAll('_', ' '),
                  child: Material(
                    color: st['icon'] == e.key ? VColors.gold.withValues(alpha: 0.26) : VColors.panel2,
                    shape: cutShape(cut: 7, side: BorderSide(color: st['icon'] == e.key ? VColors.gold : VColors.line)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(onTap: () => _put(() => st['icon'] = e.key), child: SizedBox.square(dimension: 46, child: Icon(e.value, size: 23, color: st['icon'] == e.key ? VColors.gold : VColors.text))),
                  ),
                ),
            ]),
          ],
          if (groups.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: Muted('No icon matches.'))),
        ]),
      if (iconMode == 'picture') _section('Picture', Icons.image_outlined, note: 'A link to a square picture, best with a clear background.', [TextField(controller: picture, decoration: const InputDecoration(labelText: 'Link'), onChanged: (_) => setState(() {}))]),
      if (iconMode == 'letters') _section('Letters or an emoji', Icons.abc, [TextField(controller: letters, maxLength: 4, decoration: const InputDecoration(labelText: 'Up to 4'), onChanged: (_) => setState(() {}))]),
    ];
  }

  List<Widget> _colors() => [
        _section('Background', Icons.gradient, note: 'One color, or up to five that run into each other.', [
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final (i, h) in bg.indexed)
              Stack(clipBehavior: Clip.none, children: [
                InkWell(
                  onTap: () async {
                    final r = await pickBadgeColor(context, 'Background, color ${i + 1}', h, near: bg);
                    if (r != null && r.isNotEmpty) _put(() => st['bg'] = [...bg]..[i] = r);
                  },
                  child: Container(width: 58, height: 46, decoration: ShapeDecoration(color: badgeHex(h), shape: cutShape(cut: 8, side: const BorderSide(color: VColors.lineHi)))),
                ),
                if (bg.length > 1)
                  Positioned(
                    right: -6,
                    top: -6,
                    child: InkWell(onTap: () => _put(() => st['bg'] = [...bg]..removeAt(i)), child: const CircleAvatar(radius: 10, backgroundColor: VColors.red, child: Icon(Icons.close, size: 13, color: Colors.white))),
                  ),
              ]),
            if (bg.length < 5)
              Material(
                color: VColors.panel2,
                shape: cutShape(cut: 8, side: const BorderSide(color: VColors.lineHi)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () async {
                    final r = await pickBadgeColor(context, 'Background, color ${bg.length + 1}', bg.lastOrNull, near: bg);
                    if (r != null && r.isNotEmpty) _put(() => st['bg'] = [...bg, r]);
                  },
                  child: const SizedBox(width: 58, height: 46, child: Icon(Icons.add)),
                ),
              ),
            if (bg.length > 1) IconButton(tooltip: 'Turn the colors around', onPressed: () => _put(() => st['bg'] = bg.reversed.toList()), icon: const Icon(Icons.swap_horiz)),
          ]),
          if (bg.length > 1) ...[const SizedBox(height: 8), _slider('Direction', 'angle', 0, 0, 360, 24, (v) => '${v.round()}°')],
        ]),
        _section('Colors', Icons.palette_outlined, [
          _two([
            _colorTile('Icon', 'iconColor'),
            _colorTile('Words', 'textColor'),
            _colorTile('Words, bottom half', 'textColor2', optional: true),
            _colorTile('Edge', 'border'),
            _colorTile('Glow', 'glow', optional: true),
          ]),
        ]),
      ];

  List<Widget> _shape() => [
        _section('Shape', Icons.category_outlined, [_look('shape', kBadgeShapes, 'cut')]),
        _section('Pattern', Icons.texture, [_look('pattern', kBadgePatterns, 'none')]),
        _section('Edge', Icons.border_style, [
          _slider('Thickness', 'width', 1, 0, 3, 6, (v) => v == 0 ? 'None' : v.toStringAsFixed(1)),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: st['inner'] == true, onChanged: (v) => _put(() => st['inner'] = v), title: Text('A second line inside', style: VText.b(14.5, weight: FontWeight.w700))),
        ]),
      ];

  List<Widget> _motion() => [
        _section('Motion', Icons.animation, note: 'People who turned animations off see it still.', [
          _look('anim', kBadgeAnims, 'none'),
          if ((st['anim'] ?? 'none') != 'none') ...[const SizedBox(height: 12), _slider('Speed', 'speed', 1, 0.25, 3, 11, (v) => '${v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')} x')],
        ]),
      ];

  /// The badge where people meet it.
  Widget _preview(bool wide) {
    final def = _def, s = AppScope.of(context), me = s.data.name.isNotEmpty ? s.data.name : s.cloud.username;
    Widget spot(Color c, Color ink, String label) => Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
          decoration: ShapeDecoration(color: c, shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: VText.b(12, weight: FontWeight.w600, color: ink.withValues(alpha: 0.65))),
            const SizedBox(height: 7),
            Row(children: [Flexible(child: Text(me.isEmpty ? 'Player' : me, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(19, weight: FontWeight.w900, color: ink))), const SizedBox(width: 8), StyledBadge(def: def, compact: true)]),
          ]),
        );
    return Container(
      padding: EdgeInsets.all(wide ? 20 : 14),
      decoration: ShapeDecoration(
        gradient: RadialGradient(radius: 1.1, colors: [(badgeHex(def['color']) ?? VColors.red).withValues(alpha: 0.24), VColors.panel]),
        shape: cutShape(cut: 14, side: BorderSide(color: VColors.gold.withValues(alpha: 0.5))),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: Padding(padding: EdgeInsets.symmetric(vertical: wide ? 24 : 9), child: FittedBox(fit: BoxFit.scaleDown, child: StyledBadge(def: def, scale: wide ? 2 : 1.7)))),
        if (wide) ...[
          const SizedBox(height: 8),
          Center(child: StyledBadge(def: def)),
          const SizedBox(height: 18),
          spot(const Color(0xFF0D1218), Colors.white, 'Next to a name, dark'),
          const SizedBox(height: 8),
          spot(const Color(0xFFECEFF3), const Color(0xFF10161D), 'Next to a name, light'),
          if (desc.text.trim().isNotEmpty) ...[const SizedBox(height: 14), Text(desc.text.trim(), textAlign: TextAlign.center, style: VText.b(13.5, color: VColors.muted))],
        ],
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          TextButton.icon(onPressed: _undo.isEmpty ? null : () => setState(() => st = _undo.removeLast()), icon: const Icon(Icons.undo, size: 18), label: const Text('UNDO')),
          TextButton.icon(onPressed: _random, icon: const Icon(Icons.casino_outlined, size: 18), label: const Text('SURPRISE ME')),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final tabs = PremiumTabs(
      const [
        PTab('design', 'Designs', Icons.auto_awesome_mosaic_outlined),
        PTab('words', 'Words', Icons.title),
        PTab('icon', 'Icon', Icons.emoji_symbols),
        PTab('colors', 'Colors', Icons.palette_outlined),
        PTab('shape', 'Shape', Icons.category_outlined),
        PTab('motion', 'Motion', Icons.animation),
      ],
      value: part,
      sub: true,
      color: VColors.gold,
      onChanged: (v) => setState(() => part = v),
    );
    final body = ListView(key: PageStorageKey(part), padding: const EdgeInsets.fromLTRB(16, 4, 16, 60), children: switch (part) { 'words' => _words(), 'icon' => _icon(), 'colors' => _colors(), 'shape' => _shape(), 'motion' => _motion(), _ => _design() });
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? 'NEW BADGE' : 'EDIT ${widget.existing!['name']}'.toUpperCase()),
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
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1240),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 10), child: tabs), Expanded(child: body)])),
                  SizedBox(width: 370, child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(0, 14, 16, 16), child: _preview(true))),
                ]),
              ),
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 0), child: _preview(false)),
              Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 8), child: tabs),
              Expanded(child: body),
            ]),
    );
  }
}

/// Any color: a square to pick from, the hue, a code, and colors at hand.
/// Answers '#RRGGBB', '' for none, null when nothing was picked.
Future<String?> pickBadgeColor(BuildContext context, String title, String? now, {bool none = false, List<String> near = const []}) =>
    showDialog<String>(context: context, builder: (_) => _ColorPick(title: title, now: now, none: none, near: near));

class _ColorPick extends StatefulWidget {
  const _ColorPick({required this.title, required this.now, required this.none, required this.near});
  final String title;
  final String? now;
  final bool none;
  final List<String> near;
  @override
  State<_ColorPick> createState() => _ColorPickState();
}

class _ColorPickState extends State<_ColorPick> {
  late HSVColor c = HSVColor.fromColor(badgeHex(widget.now) ?? const Color(0xFFFF4655));
  late final code = TextEditingController(text: _hex);
  String get _hex => '#${(c.toColor().toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  void _set(HSVColor v) => setState(() {
        c = v;
        code.text = _hex;
      });

  @override
  Widget build(BuildContext context) {
    Widget dot(String h) => InkWell(
          onTap: () => _set(HSVColor.fromColor(badgeHex(h)!)),
          child: Container(width: 30, height: 30, decoration: ShapeDecoration(color: badgeHex(h), shape: cutShape(cut: 6, side: BorderSide(color: h == _hex ? VColors.text : VColors.lineHi, width: h == _hex ? 2 : 1)))),
        );
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LayoutBuilder(builder: (context, box) {
              void at(Offset o) => _set(c.withSaturation((o.dx / box.maxWidth).clamp(0, 1).toDouble()).withValue(1 - (o.dy / 170).clamp(0, 1).toDouble()));
              return GestureDetector(
                onPanDown: (d) => at(d.localPosition),
                onPanUpdate: (d) => at(d.localPosition),
                child: SizedBox(
                  height: 170,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.white, HSVColor.fromAHSV(1, c.hue, 1, 1).toColor()])))),
                    const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black])))),
                    Positioned(
                      left: c.saturation * box.maxWidth - 10,
                      top: (1 - c.value) * 170 - 10,
                      child: Container(width: 20, height: 20, decoration: BoxDecoration(shape: BoxShape.circle, color: c.toColor(), border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(blurRadius: 4)])),
                    ),
                  ]),
                ),
              );
            }),
            const SizedBox(height: 14),
            LayoutBuilder(builder: (context, box) {
              void at(Offset o) => _set(c.withHue((o.dx / box.maxWidth).clamp(0, 1).toDouble() * 359.9));
              return GestureDetector(
                onPanDown: (d) => at(d.localPosition),
                onPanUpdate: (d) => at(d.localPosition),
                child: SizedBox(
                  height: 24,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h % 360 + 0.0, 1, 1).toColor()])))),
                    Positioned(left: c.hue / 360 * box.maxWidth - 5, top: -3, child: Container(width: 10, height: 30, decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(blurRadius: 3)]))),
                  ]),
                ),
              );
            }),
            const SizedBox(height: 16),
            Row(children: [
              Container(width: 46, height: 46, decoration: ShapeDecoration(color: c.toColor(), shape: cutShape(cut: 8, side: const BorderSide(color: VColors.lineHi)))),
              const SizedBox(width: 11),
              Expanded(
                child: TextField(
                  controller: code,
                  decoration: const InputDecoration(labelText: 'Color code', isDense: true),
                  onChanged: (v) {
                    final x = badgeHex(v.trim());
                    if (x != null) setState(() => c = HSVColor.fromColor(x));
                  },
                ),
              ),
            ]),
            if (widget.near.isNotEmpty) ...[
              Padding(padding: const EdgeInsets.only(top: 14, bottom: 7), child: Text('On this badge', style: VText.b(13, weight: FontWeight.w700, color: VColors.muted))),
              Wrap(spacing: 7, runSpacing: 7, children: [for (final h in widget.near.toSet()) if (badgeHex(h) != null) dot(h)]),
            ],
            Padding(padding: const EdgeInsets.only(top: 14, bottom: 7), child: Text('VALOWISH colors', style: VText.b(13, weight: FontWeight.w700, color: VColors.muted))),
            Wrap(spacing: 7, runSpacing: 7, children: [for (final h in _swatches) dot(h)]),
          ]),
        ),
      ),
      actions: [
        if (widget.none) TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('NONE')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
        FilledButton(onPressed: () => Navigator.pop(context, _hex), child: const Text('USE IT')),
      ],
    );
  }
}
