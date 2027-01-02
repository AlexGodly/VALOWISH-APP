// VALOWISH 38.0: everything about your profile on one page: how it looks, which
// tabs and sections it has and in which order, your Riot accounts, what each of
// them shows, and who can see it. The preview on top follows every change.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../data/accounts_sync.dart';
import '../data/identity.dart';
import '../data/json_util.dart';
import '../data/people.dart';
import '../data/share_profile.dart';
import '../data/vw_friends.dart';
import 'badge_sheet.dart';
import 'card_deck.dart' show DeckPill, DeckTitle;
import 'collectors.dart' show CollectorBackgroundAdjust, CollectorBackgroundPicker, collectorPic, parseBg;
import 'friends_list.dart' show FriendRow;
import 'person.dart' show bgOf;
import 'profile_page.dart' show ProfilePage, kTabIcons;
import 'profile_parts.dart';
import 'profile_stats.dart' show kStatLook;
import 'profile_picture.dart';
import 'profiles.dart' show orderedRiotProfiles, saveAccountOrder, valowishName;
import 'share_profile_screen.dart' show askOldLists, saveMyName, shareProfileLink;
import 'theme.dart';
import 'vw_badges.dart' show badgeChip;
import 'widgets.dart';

/// Opens the page, on one of its parts: 'look', 'layout', 'accounts', 'show' or 'privacy'.
Future<void> showEditProfile(BuildContext context, {String tab = 'look'}) =>
    Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'Edit profile'), builder: (_) => EditProfile(tab: tab)));

const kBlockIcons = <String, IconData>{
  'totals': Icons.account_balance_wallet_outlined,
  'ranks': Icons.military_tech_outlined,
  'accounts': Icons.sports_esports_outlined,
  'stores': Icons.storefront_outlined,
  'matches': Icons.scoreboard_outlined,
  'favorites': Icons.star_border,
  'skins': Icons.diamond_outlined,
  'cards': Icons.style_outlined,
};
const _blockColors = <String, Color>{
  'totals': VColors.red,
  'ranks': VColors.gold,
  'accounts': VColors.red,
  'stores': VColors.amber,
  'matches': VColors.green,
  'favorites': VColors.gold,
  'skins': VColor(0xFF4FB8E8),
  'cards': VColors.violet,
};

class EditProfile extends StatefulWidget {
  const EditProfile({super.key, this.tab = 'look'});
  final String tab;
  @override
  State<EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<EditProfile> {
  late String tab = widget.tab;
  final name = TextEditingController();
  final Set<String> open = {};
  String? wrong;
  bool ready = false, busy = false;

  @override
  void initState() {
    super.initState();
    VwFriends.instance.load();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _saveName(AppScope s) async {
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
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Edit profile')),
        body: Live(builder: (context, s) {
          if (!ready) {
            ready = true;
            name.text = s.data.name;
          }
          s.catalog.ensure('playercards');
          final body = <Widget>[
            ProfileTabs(const [
              ('look', 'Look', Icons.palette_outlined),
              ('layout', 'Layout', Icons.dashboard_customize_outlined),
              ('accounts', 'Riot accounts', Icons.sports_esports_outlined),
              ('show', 'What to show', Icons.visibility_outlined),
              ('privacy', 'Privacy', Icons.lock_outline),
            ], value: tab, onChanged: (v) => setState(() => tab = v)),
            const SizedBox(height: 18),
            KeyedSubtree(
              key: ValueKey(tab),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: switch (tab) {
                'layout' => _layout(s),
                'accounts' => _accounts(s),
                'show' => _show(s),
                'privacy' => _privacy(s),
                _ => _look(s),
              }),
            ),
          ];
          return LayoutBuilder(builder: (context, c) {
            if (c.maxWidth < 1040) {
              return ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 80), children: [_Preview(s), const SizedBox(height: 12), _access(s), const SizedBox(height: 14), ...body]);
            }
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 440, child: ListView(padding: const EdgeInsets.fromLTRB(24, 12, 12, 40), children: [_Preview(s), const SizedBox(height: 12), _access(s)])),
                  Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 24, 80), children: body)),
                ]),
              ),
            );
          });
        }),
      );

  // ---------------------------------------------------------------- who can see it

  Widget _access(AppScope s) {
    final d = s.data, on = shareOf(d)['on'] == true, inOne = s.cloud.user != null, n = hiddenParts(d), money = moneyHidden(d);
    if (!inOne) return const Panel(accent: VColors.amber, child: Muted('Log in to your VALOWISH account first. Your profile reads your synced data.', size: 14));
    Widget pick(bool v, IconData icon, String t, String sub, Color c) {
      final sel = on == v;
      return Expanded(
        child: Material(
          color: Colors.transparent,
          shape: cutShape(cut: 11, side: BorderSide(color: sel ? c : VColors.line, width: sel ? 1.8 : 1)),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [sel ? c.withValues(alpha: 0.28) : VColors.panel, VColors.panel])),
            child: InkWell(
              onTap: sel ? null : () => acceptProfile(d, on: v),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
                child: Row(children: [
                  Icon(icon, size: 24, color: sel ? c : VColors.muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t, style: VText.d(19, weight: FontWeight.w900, color: sel ? VColors.text : VColors.muted)),
                      Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        pick(true, Icons.public, 'Public', 'Anyone can open it', VColors.green),
        const SizedBox(width: 9),
        pick(false, Icons.lock_outline, 'Private', 'Only you', VColors.amber),
      ]),
      const SizedBox(height: 10),
      Text(
        !on
            ? 'Nobody can open your profile or its link. Friends still see your name and picture.'
            : n == 0
                ? 'Everyone sees everything on your profile.'
                : 'Everyone sees your profile, except $n thing${n == 1 ? '' : 's'} you hide.',
        style: VText.b(13.5, weight: FontWeight.w600, color: VColors.muted),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        DeckPill(icon: Icons.done_all, label: 'Show everything', on: n == 0, onTap: () {
          if (n > 0) showEverything(d);
        }),
        DeckPill(
          icon: money ? Icons.money_off : Icons.savings_outlined,
          label: money ? 'Money hidden' : 'Hide money',
          on: money,
          onTap: () {
            for (final k in kMoneySections) {
              setSection(s, k, money);
            }
            toast(context, money ? 'Your balance, purchases and collection value show again' : 'Your balance, purchases, collection value and WishCoins are hidden');
          },
        ),
        DeckPill(icon: Icons.preview_outlined, label: 'See it as others do', on: false, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfilePage(link: s.cloud.username, preview: true)))),
      ]),
    ]);
  }

  // ---------------------------------------------------------------- look

  List<Widget> _look(AppScope s) {
    final bg = parseBg(myBackground(s));
    final own = ownPicture(s);
    void go(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    return [
      const DeckTitle('NAME', icon: Icons.badge_outlined, color: VColors.red, sub: 'Everyone sees this instead of your username'),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TextField(
            controller: name,
            maxLength: kNameLength,
            onChanged: (_) => setState(() => wrong = null),
            onSubmitted: (_) => _saveName(s),
            decoration: InputDecoration(hintText: s.cloud.username.isEmpty ? 'Your name' : s.cloud.username, errorText: wrong, helperText: 'Empty shows ${s.cloud.username.isEmpty ? 'your username' : s.cloud.username}'),
          ),
        ),
        const SizedBox(width: 10),
        Padding(padding: const EdgeInsets.only(top: 4), child: FilledButton(onPressed: busy || cleanName(name.text) == s.data.name ? null : () => _saveName(s), child: const Text('Save'))),
      ]),
      const SizedBox(height: 18),
      const DeckTitle('PICTURE', icon: Icons.account_box_outlined, color: VColor(0xFF4FB8E8), sub: 'Any player card, skin, agent or card you like'),
      Row(children: [
        collectorPic(s, myPicture(s), size: 96, border: VColors.red),
        const SizedBox(width: 15),
        Expanded(
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(onPressed: () => go(const PicturePicker()), icon: const Icon(Icons.image_outlined, size: 18), label: const Text('Change')),
            if (own.isNotEmpty) OutlinedButton.icon(onPressed: () => go(PictureAdjust(pfp: own, onSave: (v) => setMyPicture(s, v))), icon: const Icon(Icons.crop, size: 18), label: const Text('Crop')),
            if (own.isNotEmpty) TextButton(onPressed: () => setMyPicture(s, ''), child: const Text('Use my Riot card')),
          ]),
        ),
      ]),
      const SizedBox(height: 22),
      const DeckTitle('BACKGROUND', icon: Icons.wallpaper, color: VColors.violet, sub: 'Behind your name, at the top of your profile'),
      AspectRatio(
        aspectRatio: 3.4,
        child: Container(
          decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 12, side: const BorderSide(color: VColors.lineHi))),
          clipBehavior: Clip.antiAlias,
          child: bg.id.isEmpty ? const Center(child: Muted('No background yet')) : bgOf(context, myBackground(s)),
        ),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(onPressed: () => go(const CollectorBackgroundPicker()), icon: const Icon(Icons.wallpaper, size: 18), label: const Text('Change')),
        if (bg.id.isNotEmpty) OutlinedButton.icon(onPressed: () => go(const CollectorBackgroundAdjust()), icon: const Icon(Icons.crop, size: 18), label: const Text('Crop')),
        if (bg.id.isNotEmpty) TextButton(onPressed: () => setMyBackground(s, ''), child: const Text('Remove')),
      ]),
      const SizedBox(height: 22),
      const BadgeChoice(),
    ];
  }

  // ---------------------------------------------------------------- layout

  /// A list you drag into order, each line with its own switch.
  Widget _order(List<String> keys, Widget Function(int i, String k) row, void Function(List<String> l) save) => ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        proxyDecorator: (child, _, __) => Material(color: Colors.transparent, child: child),
        onReorder: (a, b) {
          final l = [...keys], x = l.removeAt(a);
          l.insert(b > a ? b - 1 : b, x);
          save(l);
        },
        children: [for (final (i, k) in keys.indexed) KeyedSubtree(key: ValueKey(k), child: row(i, k))],
      );

  Widget _handle(int i) => ReorderableDragStartListener(
        index: i,
        child: const MouseRegion(cursor: SystemMouseCursors.grab, child: Padding(padding: EdgeInsets.fromLTRB(2, 10, 10, 10), child: Icon(Icons.drag_indicator, color: VColors.muted, size: 22))),
      );

  List<Widget> _layout(AppScope s) {
    final d = s.data, l = ProfileLayout.mine(d), inOne = s.cloud.user != null;
    return [
      const DeckTitle('TABS', icon: Icons.tab, color: VColors.red, sub: 'Drag them into your order, and pick the one that opens first'),
      _order(l.tabs, (i, k) {
        final t = kProfileTabs.firstWhere((x) => x.$1 == k), on = !l.tabsOff.contains(k), home = l.home == k;
        return _Line(
          lead: _handle(i),
          icon: kTabIcons[k]!,
          color: k == 'cards' ? VColors.violet : VColors.red,
          title: t.$2,
          sub: t.$3,
          on: on,
          extra: !on || l.shownTabs.length < 2
              ? null
              : InkWell(
                  onTap: home ? null : () => setLayout(d, home: k),
                  customBorder: cutShape(cut: 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: ShapeDecoration(color: home ? VColors.gold : Colors.transparent, shape: cutShape(cut: 6, side: BorderSide(color: home ? VColors.gold : VColors.lineHi))),
                    child: Text(home ? 'Opens first' : 'Open first', style: VText.b(12, weight: FontWeight.w800, color: home ? Colors.black : VColors.muted)),
                  ),
                ),
          onChanged: !inOne ? null : (v) => setLayout(d, tab: (k, v)),
        );
      }, (x) => setLayout(d, tabs: x)),
      if (l.shownTabs.isEmpty) const Padding(padding: EdgeInsets.only(top: 6), child: Muted('With every tab hidden, only your name and picture show.', size: 13.5)),
      const SizedBox(height: 22),
      DeckTitle('OVERVIEW SECTIONS', icon: Icons.view_agenda_outlined, color: VColors.gold, sub: l.tabsOff.contains('overview') ? 'Your Overview tab is hidden right now' : 'Drag them into your order, or switch them off'),
      _order(l.blocks, (i, k) {
        final b = kOverviewBlocks.firstWhere((x) => x.$1 == k);
        return _Line(lead: _handle(i), icon: kBlockIcons[k]!, color: _blockColors[k]!, title: b.$2, sub: b.$3, on: !l.blocksOff.contains(k), onChanged: !inOne ? null : (v) => setLayout(d, block: (k, v)));
      }, (x) => setLayout(d, blocks: x)),
      const SizedBox(height: 22),
      DeckTitle('STATS', icon: Icons.query_stats, color: VColors.violet, sub: l.tabsOff.contains('stats') ? 'Your Stats tab is hidden right now' : l.tabsOff.contains('cards') ? 'Nobody else sees them while your Cards tab is hidden' : 'The numbers of your Stats tab, in your order'),
      _order(l.stats, (i, k) {
        final x = kProfileStats.firstWhere((x) => x.$1 == k), look = kStatLook[k]!;
        return _Line(lead: _handle(i), icon: look.$1, color: look.$2, title: x.$2, sub: x.$3, on: !l.statsOff.contains(k), onChanged: !inOne ? null : (v) => setLayout(d, stat: (k, v)));
      }, (x) => setLayout(d, stats: x)),
      const SizedBox(height: 22),
      const DeckTitle('TOP OF YOUR PROFILE', icon: Icons.view_day_outlined, color: VColors.violet, sub: 'What stands next to your name'),
      for (final (k, t, what) in kHeadParts)
        _Line(
          icon: switch (k) { 'head.level' => Icons.trending_up, 'head.streak' => Icons.local_fire_department, 'head.badges' => Icons.military_tech_outlined, _ => Icons.circle },
          color: switch (k) { 'head.streak' => const VColor(0xFFFF8A3D), 'head.badges' => VColors.gold, 'head.level' => VColors.violet, _ => VColors.green },
          title: t,
          sub: what,
          on: !l.blocksOff.contains(k),
          onChanged: !inOne ? null : (v) => setLayout(d, block: (k, v)),
        ),
      const SizedBox(height: 8),
      const Muted('The sections only change the Overview. To hide something from every tab, use What to show.', size: 13.5),
    ];
  }

  // ---------------------------------------------------------------- Riot accounts

  List<Widget> _accounts(AppScope s) {
    final d = s.data, sh = shareOf(d), l = ProfileLayout.mine(d), inOne = s.cloud.user != null;
    final riots = [for (final e in orderedRiotProfiles(s)) e.key];
    if (riots.isEmpty) return const [ProfileEmpty(Icons.sports_esports_outlined, 'No Riot account yet', 'Add one and it shows here, with everything you can show or hide for it.')];
    final saved = [for (final x in asList(sh['order'])) '$x'].where(riots.contains).toList();
    final order = [...saved, ...riots.where((x) => !saved.contains(x))];
    final hidden = asMap(sh['accounts']);
    return [
      DeckTitle('RIOT ACCOUNTS', icon: Icons.sports_esports_outlined, color: VColors.red, sub: riots.length > 1 ? 'Drag them into your order. Fold the ones you rarely use' : 'What it shows on your profile'),
      const RefreshAccounts(),
      _order(order, (i, k) {
        final on = hidden[k] != false, own = asMap(asMap(sh['accSections'])[k]).length, o = open.contains(k), fold = l.fold.contains(k);
        return Padding(
          padding: const EdgeInsets.only(bottom: 11),
          child: Opacity(
            opacity: on ? 1 : 0.62,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AccountPlate(
                localAccount(s, k),
                height: 88,
                onTap: () => setState(() => o ? open.remove(k) : open.add(k)),
                foot: Container(
                  decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF2A3441)))),
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
                  child: Row(children: [
                    if (order.length > 1) _handle(i),
                    if (order.length > 1)
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: fold ? VColors.gold : Colors.white70, padding: const EdgeInsets.symmetric(horizontal: 8)),
                        onPressed: !inOne ? null : () => setLayout(d, fold: (k, !fold)),
                        icon: Icon(fold ? Icons.unfold_more : Icons.unfold_less, size: 17),
                        label: Text(fold ? 'Folded' : 'Fold'),
                      ),
                    Expanded(
                      child: TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 8)),
                        onPressed: () => setState(() => o ? open.remove(k) : open.add(k)),
                        icon: Icon(o ? Icons.expand_less : Icons.tune, size: 18, color: VColors.red),
                        label: FittedBox(fit: BoxFit.scaleDown, child: Text(own == 0 ? 'What it shows' : '$own hidden')),
                      ),
                    ),
                    Switch(value: on, onChanged: !inOne ? null : (v) => setShare(s, account: k, accountOn: v)),
                  ]),
                ),
              ),
              if (o)
                Padding(
                  padding: const EdgeInsets.only(top: 10, left: 6, right: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Muted('Only for ${asMap(d.riotProfiles[k])['riotId'] ?? 'this account'}. Your other accounts keep showing it.', size: 13.5),
                    const SizedBox(height: 10),
                    for (final g in kShareGroups) _group(s, g.$1, g.$2, account: k),
                  ]),
                ),
            ]),
          ),
        );
      }, (x) {
        setShare(s, order: x);
        saveAccountOrder(s, x);
      }),
    ];
  }

  // ---------------------------------------------------------------- what to show

  static const _groupLook = <String, (String, IconData, Color)>{
    'PROFILE': ('RANK AND STATS', Icons.military_tech_outlined, VColors.gold),
    'STORE': ('STORES AND WALLET', Icons.storefront_outlined, VColors.amber),
    'PROGRESS': ('PROGRESS', Icons.trending_up, VColors.green),
    'COLLECTION': ('COLLECTION', Icons.diamond_outlined, VColor(0xFF4FB8E8)),
    'VALOWISH': ('LOADOUT, LISTS AND PURCHASES', Icons.format_list_bulleted, VColors.red),
    'CARDS': ('CARDS', Icons.style_outlined, VColors.violet),
  };

  Widget _group(AppScope s, String key, List<(String, String, String)> rows, {String? account, bool dead = false}) {
    final d = s.data, look = _groupLook[key]!, inOne = s.cloud.user != null;
    bool on(String k) => shareSection(d, k, account: account);
    final n = rows.where((r) => on(r.$1)).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: VColors.panel,
        shape: cutShape(cut: 12, side: BorderSide(color: look.$3.withValues(alpha: 0.35))),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Ink(
            decoration: BoxDecoration(gradient: LinearGradient(colors: [look.$3.withValues(alpha: 0.2), VColors.panel])),
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(children: [
              Icon(look.$2, size: 20, color: look.$3),
              const SizedBox(width: 10),
              Expanded(child: Text(look.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900))),
              TextButton(
                onPressed: !inOne || dead
                    ? null
                    : () {
                        for (final r in rows) {
                          // What is hidden for every account stays hidden here.
                          if (account == null || shareSection(d, r.$1)) setSection(s, r.$1, n == 0, account: account);
                        }
                      },
                child: Text(n == 0 ? 'Show all' : 'Hide all'),
              ),
            ]),
          ),
          for (final r in rows)
            Builder(builder: (context) {
              final everywhere = account != null && !shareSection(d, r.$1);
              return SwitchListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                value: on(r.$1) && !dead,
                onChanged: !inOne || everywhere || dead ? null : (v) => setSection(s, r.$1, v, account: account),
                title: Text(r.$2, style: VText.b(15, weight: FontWeight.w700)),
                subtitle: everywhere ? Text('Hidden for every account', style: VText.b(12.5, color: VColors.muted)) : r.$3.isEmpty ? null : Text(r.$3, style: VText.b(12.5, color: VColors.muted)),
              );
            }),
          const SizedBox(height: 4),
        ]),
      ),
    );
  }

  List<Widget> _show(AppScope s) {
    final off = ProfileLayout.mine(s.data).tabsOff.contains('cards');
    final all = [for (final g in kShareGroups) _group(s, g.$1, g.$2), _group(s, 'CARDS', kCardSections, dead: off)];
    return [
      DeckTitle('WHAT TO SHOW', icon: Icons.visibility_outlined, color: VColors.green, sub: 'For every Riot account. Hidden things never leave our server', trailing: s.data.riotProfiles.length > 1 ? OutlinedButton(onPressed: () => setState(() => tab = 'accounts'), child: const Text('One account')) : null),
      LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < 760) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: all);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(children: [for (final i in const [0, 1, 2]) all[i]])),
          const SizedBox(width: 14),
          Expanded(child: Column(children: [for (final i in const [3, 4, 5]) all[i]])),
        ]);
      }),
      if (off) const Padding(padding: EdgeInsets.only(bottom: 10), child: Muted('Your Cards tab is hidden, so nothing about your cards shows.', size: 13.5)),
      const Muted('Your Riot login, chats and private notes are never on your profile.', size: 13.5),
    ];
  }

  // ---------------------------------------------------------------- privacy

  List<Widget> _privacy(AppScope s) {
    final d = s.data, sh = shareOf(d), on = sh['on'] == true, inOne = s.cloud.user != null;
    return [
      const DeckTitle('YOUR LINK', icon: Icons.link, color: VColor(0xFF4FB8E8), sub: 'One link for everything, also without the app or an account'),
      if (!on)
        const Muted('Your profile is private, so its link doesn\'t open.', size: 14)
      else ...[
        Container(
          padding: const EdgeInsets.fromLTRB(14, 5, 5, 5),
          decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line))),
          child: Row(children: [
            Expanded(child: SelectableText(shareLink(s), maxLines: 1, style: VText.b(14, weight: FontWeight.w700))),
            IconButton(tooltip: 'Copy', onPressed: () => shareProfileLink(context, shareLink(s), copy: true), icon: const Icon(Icons.copy, size: 19)),
            IconButton(tooltip: 'Share', onPressed: () => shareProfileLink(context, shareLink(s), me: true), icon: const Icon(Icons.ios_share, size: 19)),
          ]),
        ),
        const SizedBox(height: 9),
      ],
      _Line(
        icon: Icons.person_search_outlined,
        color: VColors.green,
        title: 'People can find me',
        sub: sh['byName'] == true ? 'Search finds your name and username, and your link uses your username' : 'Search doesn\'t find you. Only people with your random link can open your profile',
        on: sh['byName'] == true,
        onChanged: !inOne || s.cloud.username.isEmpty ? null : (v) => setShare(s, byName: v),
      ),
      _Line(
        icon: Icons.sports_esports_outlined,
        color: VColors.red,
        title: 'Open it from my Riot accounts',
        sub: 'People who meet your Riot account in a match or a friends list can open your profile',
        on: sh['findable'] != false,
        onChanged: !inOne ? null : (v) => setShare(s, findable: v),
      ),
      if (sh['byName'] != true)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () async {
              if (await confirm(context, title: 'New link?', ok: 'New link', message: 'The old link stops working. Anyone you shared it with needs the new one.')) setShare(s, newLink: true);
            },
            child: const Text('Make a new random link'),
          ),
        ),
      const SizedBox(height: 20),
      ListenableBuilder(
        listenable: VwFriends.instance,
        builder: (context, _) {
          final l = VwFriends.instance.blocked;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DeckTitle('BLOCKED', icon: Icons.block, color: VColors.red, sub: l.isEmpty ? 'Nobody. You can block someone from their profile' : '${l.length} ${l.length == 1 ? 'person' : 'people'}. They aren\'t told'),
            for (final x in l) FriendRow(x, 'blocked', key: ValueKey('b${x['username']}')),
          ]);
        },
      ),
      if (d.oldListsWaiting) ...[
        const SizedBox(height: 20),
        DeckTitle('YOUR OLDER LISTS', icon: Icons.inventory_2_outlined, color: VColors.gold, sub: 'Lists that no Riot account uses', trailing: OutlinedButton(onPressed: () => askOldLists(context), child: const Text('Open'))),
      ],
    ];
  }
}

/// One of your accounts the way a profile shows it, from what this device has.
Map<String, dynamic> localAccount(AppScope s, String id) {
  final p = asMap(s.data.riotProfiles[id]), live = asMap(asMap(s.data.root['riotLive'])[id]), i = Identities.of(s, id);
  return {
    'riotId': p['riotId'],
    'region': p['region'] ?? live['region'],
    'gear': {'card': i.card, 'title': i.title, 'level': i.level},
    'stats': {'rank': asMap(live['stats'])['rank']},
    'at': live['at'],
  };
}

/// Reads every signed-in account again, one after the other so Riot never
/// counts it as too many requests. Not on the website: it has no Riot login.
class RefreshAccounts extends StatelessWidget {
  const RefreshAccounts({super.key, this.pad = const EdgeInsets.only(bottom: 12), this.onDone});
  final EdgeInsets pad;
  final VoidCallback? onDone;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (kIsWeb || s.riot.accounts.isEmpty || s.cloud.user == null) return const SizedBox.shrink();
    return Padding(
      padding: pad,
      child: ValueListenableBuilder(
        valueListenable: AccountsSync.progress,
        builder: (context, p, _) {
          if (p != null) {
            return Panel(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Reading ${p.$3}, ${p.$1} of ${p.$2}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w700)),
                const SizedBox(height: 8),
                ProgressLine(p.$1 / p.$2, color: VColors.green),
              ]),
            );
          }
          return Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () async {
                final w = AccountsSync.wait;
                if (w > Duration.zero) return toast(context, 'You did this a moment ago. Try again in ${w.inMinutes + 1} min.');
                final e = await AccountsSync.run(s, all: true);
                if (context.mounted) toast(context, e ?? 'Every account is up to date');
                onDone?.call();
              },
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(s.riot.accounts.length > 1 ? 'Refresh all accounts' : 'Refresh'),
            ),
          );
        },
      ),
    );
  }
}

/// A line with an icon plate, what it is, and its switch.
class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.color, required this.title, required this.sub, required this.on, required this.onChanged, this.lead, this.extra});
  final IconData icon;
  final Color color;
  final String title, sub;
  final bool on;
  final ValueChanged<bool>? onChanged;
  final Widget? lead, extra;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Colors.transparent,
          shape: cutShape(cut: 11, side: BorderSide(color: on ? color.withValues(alpha: 0.45) : VColors.line)),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(gradient: LinearGradient(colors: [on ? color.withValues(alpha: 0.16) : VColors.panel, VColors.panel])),
            child: InkWell(
              onTap: onChanged == null ? null : () => onChanged!(!on),
              child: Padding(
                padding: EdgeInsets.fromLTRB(lead == null ? 13 : 6, 8, 8, 8),
                child: Row(children: [
                  if (lead != null) lead!,
                  Icon(icon, size: 23, color: on ? color : VColors.dim),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: VText.b(15.5, weight: FontWeight.w800, color: on ? VColors.text : VColors.muted)),
                      Text(sub, style: VText.b(12.5, color: VColors.muted)),
                      if (extra != null && MediaQuery.sizeOf(context).width < 520) Padding(padding: const EdgeInsets.only(top: 7), child: extra),
                    ]),
                  ),
                  if (extra != null && MediaQuery.sizeOf(context).width >= 520) Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: extra),
                  Switch(value: on, onChanged: onChanged),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// Your profile in small: header, tabs and sections in the order they have now.
class _Preview extends StatelessWidget {
  const _Preview(this.s);
  final AppScope s;
  @override
  Widget build(BuildContext context) {
    final l = ProfileLayout.mine(s.data), sh = shareOf(s.data), private = sh['on'] != true;
    final accs = s.data.riotProfiles.keys.where((k) => asMap(sh['accounts'])[k] != false).length;
    final badge = '${s.data.root['badge'] ?? ''}', name = valowishName(s), u = s.cloud.username;
    final over = l.shownTabs.contains('overview');
    return Container(
      decoration: ShapeDecoration(color: const Color(0xFF0D1218), shape: cutShape(cut: 15, side: BorderSide(color: VColors.red.withValues(alpha: 0.6), width: 1.3))),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: MediaQuery.sizeOf(context).width < 1040 ? 128 : 160,
          child: Stack(fit: StackFit.expand, children: [
            bgOf(context, myBackground(s)),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x1A000000), Color(0xEB0A0D12)]))),
            Positioned(
              left: 14,
              right: 14,
              bottom: 12,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                collectorPic(s, myPicture(s), size: 66, border: VColors.red),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(27, weight: FontWeight.w900, color: Colors.white)),
                    Row(children: [
                      if (u.isNotEmpty && u != name) Flexible(child: Text('@$u', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, weight: FontWeight.w600, color: Colors.white70))),
                      if (badge.isNotEmpty) ...[const SizedBox(width: 8), badgeChip(badge, compact: true)],
                    ]),
                  ]),
                ),
                if (private) Tooltip(message: 'Private', child: Container(padding: const EdgeInsets.all(6), decoration: ShapeDecoration(color: VColors.amber, shape: cutShape(cut: 5)), child: const Icon(Icons.lock, size: 15, color: Colors.black))),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (l.shownTabs.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('Only your name and picture', textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)))
            else if (l.shownTabs.length > 1)
              Row(children: [
                for (final (i, t) in l.shownTabs.indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: 32,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(color: t == l.home ? VColors.red : const Color(0xFF1A222C), shape: cutShape(cut: 7)),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(children: [Icon(kTabIcons[t], size: 14, color: Colors.white), const SizedBox(width: 5), Text(kProfileTabs.firstWhere((x) => x.$1 == t).$2, style: VText.d(14, weight: FontWeight.w900, color: Colors.white))]),
                      ),
                    ),
                  ),
                ],
              ]),
            if (over && l.shownBlocks.isNotEmpty) ...[
              const SizedBox(height: 9),
              Builder(builder: (context) {
                final chips = <Widget>[
                for (final (i, b) in l.shownBlocks.indexed)
                  if (b != 'cards' || !l.tabsOff.contains('cards'))
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: ShapeDecoration(color: _blockColors[b]!.withValues(alpha: 0.18), shape: cutShape(cut: 6, side: BorderSide(color: _blockColors[b]!.withValues(alpha: 0.5)))),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(kBlockIcons[b], size: 14, color: _blockColors[b]),
                        const SizedBox(width: 5),
                        Text('${i + 1}. ${kOverviewBlocks.firstWhere((x) => x.$1 == b).$2}${b == 'accounts' && accs > 1 ? ' ($accs)' : ''}', style: VText.b(12, weight: FontWeight.w700, color: Colors.white)),
                      ]),
                    ),
                ];
                // One line that scrolls on phones, so the options below start higher.
                if (MediaQuery.sizeOf(context).width >= 1040) return Wrap(spacing: 6, runSpacing: 6, children: chips);
                return SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [for (final (i, c) in chips.indexed) ...[if (i > 0) const SizedBox(width: 6), c]]));
              }),
            ],
          ]),
        ),
      ]),
    );
  }
}
