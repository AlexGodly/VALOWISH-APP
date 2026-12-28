// VALOWISH 36.0: editing your one profile: your name, picture and background,
// what people see of it (for every Riot account or for one), and its one link.
import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../data/app_data.dart';
import '../data/cloud.dart' show CloudSync;
import '../data/json_util.dart';
import '../data/people.dart';
import '../data/share_profile.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckTitle;
import 'collectors.dart' show CollectorBackgroundAdjust, CollectorBackgroundPicker, collectorPic, parseBg;
import 'person.dart' show bgOf;
import 'profile_picture.dart';
import 'profiles.dart' show orderedRiotProfiles, riotLive, valowishName;
import 'theme.dart';
import 'widgets.dart';

Future<void> openWhatPeopleSee(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'What people see'), builder: (_) => const WhatPeopleSee()));

/// Shares or copies a profile link.
Future<void> shareProfileLink(BuildContext context, String link, {String name = '', bool copy = false, bool me = false}) async {
  final s = AppScope.of(context);
  if (me && shareAll(s.data) && shareOf(s.data)['on'] == false) {
    toast(context, 'Your profile is private. Turn it on in What people see first.');
    return;
  }
  if (copy) {
    await Clipboard.setData(ClipboardData(text: link));
    if (context.mounted) toast(context, 'Link copied');
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(me ? 'Share your profile' : 'Share $name', style: VText.d(24, weight: FontWeight.w900)),
          const SizedBox(height: 4),
          const Muted('One link for everything: it opens without the app or an account.', size: 13),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 10)),
            child: SelectableText(link, style: VText.b(14, weight: FontWeight.w700)),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.pop(c);
                  Share.share('${me ? 'My profile' : name} on VALOWISH: $link');
                },
                icon: const Icon(Icons.ios_share, size: 18),
                label: const Text('SHARE'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: link));
                  Navigator.pop(c);
                  toast(context, 'Link copied');
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('COPY'),
              ),
            ),
          ]),
        ]),
      ),
    ),
  );
}

// ---------------------------------------------------------------- name, picture, background

/// Saves your name everywhere: your profile and your VALOWISH account.
Future<String?> saveMyName(AppData d, CloudSync cloud, String v) async {
  final n = cleanName(v);
  final p = nameProblem(n);
  if (p != null) return p;
  d.setName(n);
  People.instance.me(cloud.username, n);
  // Older versions read it from the account; your profile doesn't wait for it.
  if (cloud.user != null) unawaited(cloud.changeDisplayName(n).then((_) {}, onError: (_) {}));
  return null;
}

Future<void> showEditProfile(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: VColors.bg,
      isScrollControlled: true,
      constraints: BoxConstraints(maxWidth: 620, maxHeight: MediaQuery.sizeOf(context).height * 0.92),
      builder: (c) => const SafeArea(child: _EditProfile()),
    );

class _EditProfile extends StatefulWidget {
  const _EditProfile();
  @override
  State<_EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<_EditProfile> {
  final name = TextEditingController();
  String? wrong;
  bool ready = false, busy = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _save(AppScope s) async {
    setState(() => busy = true);
    final r = await saveMyName(s.data, s.cloud, name.text);
    if (!mounted) return;
    setState(() {
      busy = false;
      wrong = r;
    });
    if (r == null) toast(context, 'Name saved');
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        if (!ready) {
          ready = true;
          name.text = s.data.name;
        }
        final bg = parseBg(myBackground(s));
        void go(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 18 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Edit your profile', style: VText.d(28, weight: FontWeight.w900)),
            const SizedBox(height: 14),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: TextField(
                  controller: name,
                  maxLength: kNameLength,
                  onChanged: (_) => setState(() => wrong = null),
                  onSubmitted: (_) => _save(s),
                  decoration: InputDecoration(labelText: 'Your name', hintText: s.cloud.username, errorText: wrong, helperText: 'Everyone sees this instead of your username. Empty shows ${s.cloud.username.isEmpty ? 'your username' : s.cloud.username}.', helperMaxLines: 2),
                ),
              ),
              const SizedBox(width: 10),
              Padding(padding: const EdgeInsets.only(top: 4), child: FilledButton(onPressed: busy || cleanName(name.text) == s.data.name ? null : () => _save(s), child: const Text('SAVE'))),
            ]),
            const SizedBox(height: 14),
            Text('Picture', style: VText.b(14, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            Row(children: [
              collectorPic(s, myPicture(s), size: 86, border: VColors.red),
              const SizedBox(width: 14),
              Expanded(
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.icon(onPressed: () => go(const PicturePicker()), icon: const Icon(Icons.image_outlined, size: 18), label: const Text('CHANGE')),
                  if (ownPicture(s).isNotEmpty) OutlinedButton.icon(onPressed: () => go(PictureAdjust(pfp: ownPicture(s), onSave: (v) => setMyPicture(s, v))), icon: const Icon(Icons.crop, size: 18), label: const Text('CROP')),
                  if (ownPicture(s).isNotEmpty) TextButton(onPressed: () => setMyPicture(s, ''), child: const Text('USE MY RIOT CARD')),
                ]),
              ),
            ]),
            const SizedBox(height: 18),
            Text('Background', style: VText.b(14, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            Container(
              height: 128,
              decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 12, side: const BorderSide(color: VColors.lineHi))),
              clipBehavior: Clip.antiAlias,
              child: Stack(fit: StackFit.expand, children: [if (bg.id.isEmpty) const Center(child: Muted('No background yet')) else bgOf(context, myBackground(s))]),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(onPressed: () => go(const CollectorBackgroundPicker()), icon: const Icon(Icons.wallpaper, size: 18), label: const Text('CHANGE')),
              if (bg.id.isNotEmpty) OutlinedButton.icon(onPressed: () => go(const CollectorBackgroundAdjust()), icon: const Icon(Icons.crop, size: 18), label: const Text('CROP')),
              if (bg.id.isNotEmpty) TextButton(onPressed: () => setMyBackground(s, ''), child: const Text('REMOVE')),
            ]),
            const SizedBox(height: 18),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('DONE')),
          ]),
        );
      });
}

// ---------------------------------------------------------------- what people see

class WhatPeopleSee extends StatefulWidget {
  const WhatPeopleSee({super.key});
  @override
  State<WhatPeopleSee> createState() => _WhatPeopleSeeState();
}

class _WhatPeopleSeeState extends State<WhatPeopleSee> {
  /// '' sets every account at once.
  String account = '';
  bool busy = false;

  Future<void> _refresh(AppScope s) async {
    if (!riotLive(s)) return;
    setState(() => busy = true);
    try {
      await refreshShareRiot(s);
    } catch (_) {}
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final d = s.data, sh = shareOf(d);
        final on = sh['on'] == true, inOne = s.cloud.user != null;
        final riots = orderedRiotProfiles(s);
        if (account.isNotEmpty && !riots.any((e) => e.key == account)) account = '';
        final shownAcc = asMap(sh['accounts']);
        String idOf(String k) => '${asMap(d.riotProfiles[k])['riotId'] ?? 'Riot account'}';
        final wide = MediaQuery.sizeOf(context).width >= 900;

        Widget row(String k, String title, String sub, {bool perAccount = true}) {
          final all = shareSection(d, k), one = account.isEmpty || !perAccount ? all : shareSection(d, k, account: account);
          final blocked = account.isNotEmpty && perAccount && !all;
          return SwitchListTile(
            dense: true,
            value: one,
            onChanged: !inOne || blocked ? null : (v) => setSection(s, k, v, account: perAccount && account.isNotEmpty ? account : null),
            title: Text(title, style: VText.b(15, weight: FontWeight.w700)),
            subtitle: blocked ? Text('Hidden for every account', style: VText.b(12, color: VColors.muted)) : sub.isEmpty ? null : Text(sub, style: VText.b(12, color: VColors.muted)),
          );
        }

        final all = [for (final x in kShareSections) x.$1, for (final x in kCardSections) x.$1];
        final hidden = all.where((k) => !shareSection(d, k)).length;
        final group = [
          for (final g in kShareGroups)
            _Group(switch (g.$1) { 'PROFILE' => 'Rank and stats', 'STORE' => 'Stores', 'PROGRESS' => 'Progress', 'COLLECTION' => 'Collection', _ => 'Loadout and lists' }, [for (final x in g.$2) row(x.$1, x.$2, x.$3)]),
          if (account.isEmpty) _Group('Cards', [for (final x in kCardSections) row(x.$1, x.$2, x.$3, perAccount: false)]),
        ];
        return Scaffold(
          appBar: AppBar(title: const Text('WHAT PEOPLE SEE')),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 60), children: [
                if (!inOne) const Padding(padding: EdgeInsets.only(bottom: 12), child: Panel(accent: VColors.amber, child: Muted('Log in to your VALOWISH account first. Your profile reads your synced data.'))),
                Panel(
                  accent: on ? VColors.green : null,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Icon(on ? Icons.public : Icons.lock_outline, color: on ? VColors.green : VColors.muted, size: 28),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(on ? 'Your profile is public' : 'Your profile is private', style: VText.d(22, weight: FontWeight.w900)),
                          Text(on ? (hidden == 0 ? 'Everyone sees everything on it.' : 'Everyone sees it, except the $hidden part${hidden == 1 ? '' : 's'} you hide.') : 'Nobody can open it or its link. Friends still see your name and picture.', style: VText.b(13, color: VColors.muted)),
                        ]),
                      ),
                      Switch(
                        value: on,
                        onChanged: !inOne
                            ? null
                            : (v) {
                                acceptProfile(d, on: v);
                                if (v) _refresh(s);
                              },
                      ),
                    ]),
                    if (on) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.fromLTRB(13, 4, 4, 4),
                        decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 10)),
                        child: Row(children: [
                          Expanded(child: SelectableText(shareLink(s), maxLines: 1, style: VText.b(13, weight: FontWeight.w700))),
                          IconButton(tooltip: 'Copy', onPressed: () => shareProfileLink(context, shareLink(s), copy: true), icon: const Icon(Icons.copy, size: 19)),
                          IconButton(tooltip: 'Share', onPressed: () => shareProfileLink(context, shareLink(s), me: true), icon: const Icon(Icons.ios_share, size: 19)),
                        ]),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: sh['byName'] == true,
                        onChanged: s.cloud.username.isEmpty ? null : (v) => setShare(s, byName: v),
                        title: Text('People can find me', style: VText.b(15, weight: FontWeight.w700)),
                        subtitle: Text(sh['byName'] == true ? 'Search finds your name and username, and your link uses your username.' : 'Search doesn\'t find you. Only people with your random link can open your profile.', style: VText.b(12, color: VColors.muted)),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: sh['findable'] != false,
                        onChanged: (v) => setShare(s, findable: v),
                        title: Text('Open it from my Riot accounts', style: VText.b(15, weight: FontWeight.w700)),
                        subtitle: Text('Someone who taps your Riot account in a match or a friends list lands on your profile.', style: VText.b(12, color: VColors.muted)),
                      ),
                      if (sh['byName'] != true)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () async {
                              if (await confirm(context, title: 'NEW LINK?', ok: 'NEW LINK', message: 'The old link stops working. Anyone you shared it with needs the new one.')) setShare(s, newLink: true);
                            },
                            child: const Text('MAKE A NEW RANDOM LINK'),
                          ),
                        ),
                    ],
                  ]),
                ),
                const SizedBox(height: 18),
                if (riots.isNotEmpty) ...[
                  DeckTitle('RIOT ACCOUNTS', icon: Icons.sports_esports_outlined, color: VColors.red, sub: 'Drag to change their order on your profile', trailing: riotLive(s) ? TextButton.icon(onPressed: busy ? null : () => _refresh(s), icon: busy ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh, size: 16), label: const Text('UPDATE RANK')) : null),
                  Builder(builder: (context) {
                    final ids = [for (final e in riots) e.key];
                    final saved = [for (final x in asList(sh['order'])) '$x'].where(ids.contains).toList();
                    final order = [...saved, ...ids.where((x) => !saved.contains(x))];
                    return Panel(
                      padding: EdgeInsets.zero,
                      child: ReorderableListView(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        onReorder: (a, b) {
                          final l = [...order], x = l.removeAt(a);
                          l.insert(b > a ? b - 1 : b, x);
                          setShare(s, order: l);
                        },
                        children: [
                          for (final (i, k) in order.indexed)
                            SwitchListTile(
                              key: ValueKey('acc-$k'),
                              secondary: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle, color: VColors.muted)),
                              value: shownAcc[k] != false,
                              onChanged: !inOne ? null : (v) => setShare(s, account: k, accountOn: v),
                              title: Text(idOf(k), style: VText.b(15, weight: FontWeight.w700)),
                              subtitle: Text(shownAcc[k] != false ? 'On your profile' : 'Hidden', style: VText.b(12, color: VColors.muted)),
                            ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 18),
                ],
                DeckTitle('SECTIONS', icon: Icons.tune, color: VColors.gold, sub: account.isEmpty ? 'For everything on your profile' : 'Only for ${idOf(account)}'),
                if (riots.length > 1) ...[
                  Wrap(spacing: 7, runSpacing: 7, children: [
                    ChoiceChip(label: const Text('Every account'), selected: account.isEmpty, onSelected: (_) => setState(() => account = '')),
                    for (final e in riots) ChoiceChip(label: Text(idOf(e.key)), selected: account == e.key, onSelected: (_) => setState(() => account = e.key)),
                  ]),
                  const SizedBox(height: 10),
                ],
                if (account.isEmpty)
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    OutlinedButton(onPressed: !inOne || hidden == 0 ? null : () => showAllSections(d), child: const Text('SHOW EVERYTHING')),
                    OutlinedButton(
                      onPressed: !inOne || hidden == all.length ? null : () {
                        for (final k in all) {
                          setSection(s, k, false);
                        }
                      },
                      child: const Text('HIDE EVERYTHING'),
                    ),
                  ]),
                const SizedBox(height: 10),
                if (wide)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Column(children: [for (final (i, g) in group.indexed) if (i.isEven) g])),
                    const SizedBox(width: 14),
                    Expanded(child: Column(children: [for (final (i, g) in group.indexed) if (i.isOdd) g])),
                  ])
                else
                  ...group,
                const Muted('Your Riot login, chats and private notes are never on your profile.', size: 13),
              ]),
            ),
          ),
        );
      });
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.rows);
  final String title;
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Panel(
          padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(title, style: VText.d(19, weight: FontWeight.w900))), ...rows]),
        ),
      );
}

// ---------------------------------------------------------------- the two questions of 36.0

bool _asking = false;

/// Once for each person, before anything new of theirs is shown: everything on
/// your one profile is public unless you say otherwise. Then, only if they have
/// lists that no Riot account uses, what to do with those.
Future<void> askProfileQuestions(BuildContext context) async {
  if (_asking) return;
  _asking = true;
  try {
    final s = AppScope.of(context);
    final synced = s.cloud.user == null || !shareAll(s.data) || s.cloud.status == 'synced';
    if (s.cloud.user != null && !shareAll(s.data)) await _publicNotice(context, s);
    if (context.mounted && s.data.oldListsWaiting && !oldListsLater && synced) await _oldLists(context, s);
  } finally {
    _asking = false;
  }
}

/// "Decide later" asks again the next time VALOWISH opens.
bool oldListsLater = false;

Future<void> _publicNotice(BuildContext context, AppScope s) async {
  final sh = shareOf(s.data);
  final off = sh['on'] == false;
  final hidden = [for (final x in kShareSections) if (asMap(sh['sections'])[x.$1] == false) x.$2];
  final pick = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (c) => PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: VColors.panel,
        shape: cutShape(cut: 18, side: const BorderSide(color: VColors.red, width: 1.4)),
        title: Text('You have one profile now', style: VText.d(28, weight: FontWeight.w900)),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                collectorPic(s, myPicture(s), size: 64, border: VColors.red),
                const SizedBox(width: 13),
                Expanded(child: Text(valowishName(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(24, weight: FontWeight.w900))),
              ]),
              const SizedBox(height: 14),
              Text('Your VALOWISH, Riot and collector profiles are together in one place, with one link.', style: VText.b(15)),
              const SizedBox(height: 10),
              Text(
                off
                    ? 'You turned your profile off before, so it stays private until you make it public.'
                    : 'It will be public: anyone can see your Riot accounts with their stores, collection, lists, rank and matches, your VP balance, purchases and money spent, and your cards and WishCoins.',
                style: VText.b(15, weight: FontWeight.w700),
              ),
              if (!off && hidden.isNotEmpty) ...[const SizedBox(height: 10), Text('Still hidden, as you had it: ${hidden.join(', ')}.', style: VText.b(14, color: VColors.muted))],
              const SizedBox(height: 10),
              Text('Your Riot login, chats and private notes are never shown.', style: VText.b(14, color: VColors.muted)),
            ]),
          ),
        ),
        actionsOverflowButtonSpacing: 6,
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, off ? 'public' : 'private'), child: Text(off ? 'MAKE IT PUBLIC' : 'KEEP IT PRIVATE')),
          OutlinedButton(onPressed: () => Navigator.pop(c, 'choose'), child: const Text('CHOOSE WHAT TO SHOW')),
          FilledButton(onPressed: () => Navigator.pop(c, off ? 'private' : 'public'), child: Text(off ? 'KEEP IT PRIVATE' : 'OK, SHOW IT')),
        ],
      ),
    ),
  );
  if (pick == null) return;
  // Choosing first: nothing is public until they turn it on themselves there.
  acceptProfile(s.data, on: pick == 'public');
  if (pick == 'choose' && context.mounted) {
    toast(context, 'Hide what you want, then turn your profile on.');
    await openWhatPeopleSee(context);
  }
}

Future<void> _oldLists(BuildContext context, AppScope s) async {
  final d = s.data;
  final n = d.ownLists;
  final what = [for (final e in n.entries) '${fmt(e.value)} ${AppData.kOwnLists[e.key]}${e.value == 1 ? '' : e.key == 'priority' ? '' : 's'}'.replaceFirst('prioritys', 'priorities')];
  final to = d.profileId;
  final toName = '${asMap(d.riotProfiles[to])['riotId'] ?? 'your Riot account'}';
  final pick = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      backgroundColor: VColors.panel,
      shape: cutShape(cut: 18, side: const BorderSide(color: VColors.gold, width: 1.4)),
      title: Text('Your older lists', style: VText.d(26, weight: FontWeight.w900)),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Lists belong to your Riot accounts now. You also have lists that no Riot account uses:', style: VText.b(15)),
          const SizedBox(height: 10),
          Text(what.join(', '), style: VText.b(15, weight: FontWeight.w800, color: VColors.gold)),
          const SizedBox(height: 10),
          Text('Move them into $toName, or start fresh and delete them.', style: VText.b(15)),
        ]),
      ),
      actionsOverflowButtonSpacing: 6,
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, 'later'), child: const Text('DECIDE LATER')),
        OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: VColors.red), onPressed: () => Navigator.pop(c, 'delete'), child: const Text('START FRESH')),
        FilledButton(onPressed: () => Navigator.pop(c, 'move'), child: const Text('MOVE MY LISTS')),
      ],
    ),
  );
  if (!context.mounted) return;
  if (pick == 'move') {
    d.moveOwnLists(to);
    toast(context, 'Your lists are in $toName now');
  } else if (pick == 'delete') {
    if (await confirm(context, title: 'DELETE THEM FOREVER?', message: '${what.join(', ')}. They are deleted from this device, your VALOWISH account and your other devices, and can\'t be brought back.', ok: 'DELETE', danger: true)) {
      d.deleteOwnLists();
      if (context.mounted) toast(context, 'Deleted');
    } else if (context.mounted) {
      await _oldLists(context, s);
    }
  } else {
    oldListsLater = true;
  }
}
