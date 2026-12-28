// VALOWISH 38.0: badges on a profile. A tap on someone's badge opens all of
// theirs; you choose which of yours show, their order, and with that the one
// next to your name.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/app_data.dart';
import '../data/json_util.dart';
import 'card_deck.dart' show DeckTitle;
import 'theme.dart';
import 'vw_badges.dart';
import 'widgets.dart';

/// Your badges in your order: the one next to your name first.
List<String> orderedBadges(AppData d, List<String> all) {
  final first = '${d.root['badge'] ?? ''}', order = [for (final x in asList(d.root['badgeOrder'])) '$x'];
  int at(String b) => b == first ? -1 : order.contains(b) ? order.indexOf(b) : order.length + all.indexOf(b);
  return [...all]..sort((a, b) => at(a).compareTo(at(b)));
}

Set<String> hiddenBadges(AppData d) => {for (final x in asList(d.root['badgesOff'])) '$x'};

/// What everyone sees of them.
List<String> shownBadges(AppData d, List<String> all) {
  final off = hiddenBadges(d);
  return [for (final b in orderedBadges(d, all)) if (!off.contains(b)) b];
}

void saveBadges(AppData d, List<String> order, Set<String> off) {
  d.root['badgeOrder'] = order;
  d.root['badgesOff'] = [...off];
  // The first one that shows is the one next to your name.
  d.root['badge'] = order.firstWhere((b) => !off.contains(b), orElse: () => '');
  d.save();
}

/// Every badge you have, asked once per session and account.
class MyBadges extends ChangeNotifier {
  MyBadges._();
  static final MyBadges instance = MyBadges._();
  String _who = '';
  List<String>? _all;
  bool failed = false, _busy = false;

  List<String>? of(String user) => user.isNotEmpty && user == _who ? _all : null;

  Future<void> load(String user, {bool force = false}) async {
    if (user.isEmpty || _busy || (!force && user == _who && _all != null)) return;
    _busy = true;
    try {
      final r = await Supabase.instance.client.rpc('vw_my_badges');
      _all = [for (final x in (r is List ? r : const [])) '$x'];
      _who = user;
      failed = false;
    } catch (_) {
      failed = true;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}

/// All badges of a profile ({name, badges, joined}).
Future<void> showBadges(BuildContext context, {required String name, required List<String> badges, Widget? picture, VoidCallback? onEdit, int hidden = 0}) {
  BadgeDefs.instance.load();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    constraints: BoxConstraints(maxWidth: 680, maxHeight: MediaQuery.sizeOf(context).height * 0.86),
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (picture != null) ...[picture, const SizedBox(width: 13)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(26, weight: FontWeight.w900)),
                Muted(badges.length == 1 ? '1 badge' : '${badges.length} badges', size: 13.5),
              ]),
            ),
            IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close)),
          ]),
          const SizedBox(height: 16),
          ListenableBuilder(
            listenable: BadgeDefs.instance,
            builder: (context, _) => LayoutBuilder(builder: (context, box) {
              final two = box.maxWidth >= 540 && badges.length > 1, w = two ? (box.maxWidth - 10) / 2 : box.maxWidth;
              return Wrap(spacing: 10, runSpacing: 10, children: [for (final b in badges) SizedBox(width: w, child: _BadgeTile(b))]);
            }),
          ),
          if (onEdit != null) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(c);
                onEdit();
              },
              icon: const Icon(Icons.tune, size: 18),
              label: Text(hidden > 0 ? 'CHOOSE WHAT SHOWS ($hidden HIDDEN)' : 'CHOOSE WHAT SHOWS'),
            ),
          ],
        ]),
      ),
    ),
  );
}

Color _colorOf(String id) => switch (id) {
      _ when BadgeDefs.instance.defs[id] != null => Color(int.tryParse('FF${'${BadgeDefs.instance.defs[id]!['color']}'.replaceFirst('#', '')}', radix: 16) ?? 0xFFFF4655),
      'owner' => VColors.gold,
      _ => VColors.red,
    };

class _BadgeTile extends StatelessWidget {
  const _BadgeTile(this.id);
  final String id;
  @override
  Widget build(BuildContext context) {
    final c = _colorOf(id), text = BadgeDefs.instance.descriptionOf(id);
    return Container(
      padding: const EdgeInsets.fromLTRB(15, 15, 15, 14),
      decoration: ShapeDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(c.withValues(alpha: 0.26), VColors.panel), VColors.panel], stops: const [0, 0.75]),
        shape: cutShape(cut: 12, side: BorderSide(color: c.withValues(alpha: 0.6))),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        badgeChip(id),
        const SizedBox(height: 11),
        Text(BadgeDefs.instance.nameOf(id), style: VText.d(20, weight: FontWeight.w900)),
        if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(text, style: VText.b(14, color: VColors.muted, weight: FontWeight.w600))),
      ]),
    );
  }
}

/// Your badges: drag them into your order, switch off the ones nobody should see.
class BadgeChoice extends StatefulWidget {
  const BadgeChoice({super.key, this.title = true});
  final bool title;
  @override
  State<BadgeChoice> createState() => _BadgeChoiceState();
}

class _BadgeChoiceState extends State<BadgeChoice> {
  @override
  void initState() {
    super.initState();
    BadgeDefs.instance.load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) MyBadges.instance.load(AppScope.of(context).cloud.username, force: true);
    });
  }

  @override
  Widget build(BuildContext context) => Live(
        builder: (context, s) => ListenableBuilder(
          listenable: Listenable.merge([BadgeDefs.instance, MyBadges.instance]),
          builder: (context, _) {
            final all = MyBadges.instance.of(s.cloud.username);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.title) const DeckTitle('BADGES', icon: Icons.workspace_premium_outlined, color: VColors.gold, sub: 'The first one shows next to your name, a tap on it shows the rest'),
              if (s.cloud.user == null)
                const Muted('Log in to your VALOWISH account to get badges.', size: 13.5)
              else if (all == null && MyBadges.instance.failed)
                Row(children: [
                  const Expanded(child: Muted('Your badges didn\'t load.', size: 13.5)),
                  TextButton(onPressed: () => MyBadges.instance.load(s.cloud.username, force: true), child: const Text('TRY AGAIN')),
                ])
              else if (all == null)
                const Padding(padding: EdgeInsets.all(14), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))))
              else if (all.isEmpty)
                const Muted('No badges yet. Badges come from VALOWISH events and gift codes.', size: 13.5)
              else
                _list(s.data, orderedBadges(s.data, all), hiddenBadges(s.data)),
            ]);
          },
        ),
      );

  Widget _list(AppData d, List<String> l, Set<String> off) {
    final first = l.where((b) => !off.contains(b)).firstOrNull;
    return ReorderableListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      proxyDecorator: (child, _, __) => Material(color: Colors.transparent, child: child),
      onReorder: (a, b) {
        final x = l.removeAt(a);
        l.insert(b > a ? b - 1 : b, x);
        saveBadges(d, l, off);
      },
      children: [
        for (final (i, b) in l.indexed)
          Padding(
            key: ValueKey(b),
            padding: const EdgeInsets.only(bottom: 8),
            child: _row(d, l, off, i, b, first == b),
          ),
      ],
    );
  }

  Widget _row(AppData d, List<String> l, Set<String> off, int i, String b, bool first) {
    final on = !off.contains(b), c = _colorOf(b), text = BadgeDefs.instance.descriptionOf(b);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
      decoration: ShapeDecoration(
        gradient: LinearGradient(colors: [Color.alphaBlend(c.withValues(alpha: on ? 0.22 : 0.05), VColors.panel), VColors.panel], stops: const [0, 0.8]),
        shape: cutShape(cut: 9, side: BorderSide(color: on ? c.withValues(alpha: 0.55) : VColors.line)),
      ),
      child: Row(children: [
        ReorderableDragStartListener(
          index: i,
          child: const MouseRegion(cursor: SystemMouseCursors.grab, child: Padding(padding: EdgeInsets.fromLTRB(2, 10, 10, 10), child: Icon(Icons.drag_indicator, color: VColors.muted, size: 22))),
        ),
        Expanded(
          child: Opacity(
            opacity: on ? 1 : 0.45,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [
                badgeChip(b),
                if (first) Text('Next to your name', style: VText.b(12.5, color: VColors.gold, weight: FontWeight.w800)),
              ]),
              if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text(text, style: VText.b(13, color: VColors.muted, weight: FontWeight.w600))),
            ]),
          ),
        ),
        if (on && !first)
          IconButton(
            tooltip: 'Show this one next to your name',
            onPressed: () => saveBadges(d, [b, ...l.where((x) => x != b)], off),
            icon: const Icon(Icons.vertical_align_top, size: 20, color: VColors.muted),
          ),
        Switch(value: on, onChanged: (v) => saveBadges(d, l, v ? ({...off}..remove(b)) : {...off, b})),
      ]),
    );
  }
}
