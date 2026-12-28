import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/account_cards.dart';
import 'icons.dart';
import 'riot_screens.dart';
import '../data/identity.dart';
import '../data/json_util.dart';
import 'profile_tools.dart' show RankPair;
import 'net_image.dart';
import '../data/store_prefs.dart';
import 'riot_link_ui.dart' show RiotLinkBar;
import 'theme.dart';
import 'ui_sfx.dart';
import 'profile_picture.dart' show myPicture, myBackground, pictureArt, pictureId, PicArt;
import 'collectors.dart' show parseBg, bgArt;
import '../data/tcg_book.dart' show cardItem, TcgBook, tcgGameOf;
import 'widgets.dart';

/// Switches profile: '' is the VALOWISH profile, otherwise a Riot account's puuid.
/// A Riot profile also makes that Riot account the active one and loads its store.
/// Everything is loaded for the new account (store, wallet, Locker, gear,
/// rank, level, matches), the same from the top bar, Profile or Settings.
Future<void> activateProfile(AppScope s, String id) async {
  s.data.switchProfile(id);
  if (id.isEmpty) return;
  if (!s.riot.accounts.any((a) => a.puuid == id)) return;
  await s.riot.switchTo(id);
  final a = s.riot.active;
  if (a == null || a.needsSignIn) return;
  await s.riot.loadStore(s.data, s.catalog);
  Future<void> safe(Future<Object?> f) async {
    try {
      await f;
    } catch (_) {}
  }

  await Future.wait([
    safe(s.riot.loadOwnedExtras(s.catalog)),
    safe(s.riot.loadProfile(s.content, force: true)),
    safe(AccountCards.instance.refresh(s.riot.client, a)),
  ]);
}

/// Riot profiles in your account order. 10.0: the order is synced with your
/// VALOWISH account (root 'riotOrder'), so every device, the web app and your
/// picture's default follow the same order; then this device's Riot accounts,
/// then any other profile.
List<MapEntry<String, dynamic>> orderedRiotProfiles(AppScope s) {
  final all = s.data.riotProfiles;
  final synced = [for (final x in asList(s.data.root['riotOrder'])) '$x'];
  final order = [...synced, for (final a in s.riot.accounts) if (!synced.contains(a.puuid)) a.puuid];
  final list = all.entries.toList();
  int pos(String id) {
    final i = order.indexOf(id);
    return i < 0 ? 1 << 20 : i;
  }

  list.sort((a, b) => pos(a.key).compareTo(pos(b.key)));
  return list;
}

/// Saves the account order for every device and puts this device's accounts in it.
Future<void> saveAccountOrder(AppScope s, List<String> ids) async {
  s.data.root['riotOrder'] = ids;
  s.data.save();
  await s.riot.applyOrder(ids);
}

/// Whether the VALOWISH profile is listed in the account switcher (9.0):
/// off by default, switched on in Settings → VALOWISH account. It always shows
/// while it's the active profile, and until a Riot account is linked.
bool showValowishProfile(AppScope s) =>
    StorePrefs.instance.on('profile.showValowish') || s.data.profileId.isEmpty || s.data.riotProfiles.isEmpty;

/// VALOWISH-only mode: no Riot account is signed in on this device.
bool valowishOnly(AppScope s) => s.riot.accounts.isEmpty;

/// Whether the active profile is a Riot profile signed in on this device.
bool riotLive(AppScope s) => s.data.isRiotProfile && s.riot.active?.puuid == s.data.profileId;

/// 27.1.1: the name the VALOWISH profile shows: your display name, else
/// @username, else VALOWISH when you're not logged in.
String valowishName(AppScope s) => s.cloud.displayName.isNotEmpty ? s.cloud.displayName : (s.cloud.username.isNotEmpty ? '@${s.cloud.username}' : 'VALOWISH');

/// 27.0: the VALOWISH profile's look: your VALOWISH picture (the one you pick
/// in the VALOWISH tab) and a background: that picture's banner for a player
/// card, otherwise your collector background, otherwise the picture itself.
({String thumb, String banner}) valowishLook(AppScope s) {
  // 35.0: the same background as the VALOWISH section, first.
  final pfp = myPicture(s), id = pictureId(pfp);
  final thumb = pictureArt(s, pfp);
  var banner = '';
  final bg = parseBg(myBackground(s));
  if (bg.id.isNotEmpty) {
    if (bg.id.startsWith('tcg:')) TcgBook.instance.ensure(tcgGameOf(bg.id));
    final it = cardItem(s.catalog, bg.id);
    if (it.known) banner = bgArt(it);
  }
  if (banner.isEmpty && id.isNotEmpty && !id.contains(':')) {
    final it = s.catalog.item('playercards:$id');
    if (it.known && it.hero.isNotEmpty) banner = it.hero;
  }
  return (thumb: thumb, banner: banner.isEmpty ? thumb : banner);
}

/// The header chip that shows and switches the active profile.
/// 10.0: the full Riot ID (name and tag), and a swipe left or right on it goes
/// to the next or previous account, in the switcher's order.
class ProfileChip extends StatefulWidget {
  const ProfileChip({super.key});
  @override
  State<ProfileChip> createState() => _ProfileChipState();
}

class _ProfileChipState extends State<ProfileChip> {
  int _dir = 1;
  double _drag = 0;

  /// Every profile the switcher lists, in its order.
  List<String> _order(AppScope s) => [if (showValowishProfile(s)) '', for (final e in orderedRiotProfiles(s)) e.key];

  Future<void> _step(AppScope s, int by) async {
    final l = _order(s);
    if (l.length < 2) return;
    final i = l.indexOf(s.data.profileId);
    final next = l[((i < 0 ? 0 : i) + by) % l.length];
    setState(() => _dir = by);
    HapticFeedback.selectionClick();
    UiSfx.instance.play('swipe');
    final acc = s.riot.accounts.any((a) => a.puuid == next);
    if (next.isNotEmpty && !acc && !kIsWeb) {
      // A Riot profile not signed in on this device: still switch its lists.
      s.data.switchProfile(next);
      return;
    }
    await activateProfile(s, next);
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final riot = s.data.isRiotProfile;
      // 27.1.1: the VALOWISH profile shows your name, not "VALOWISH".
      final full = riot ? s.data.profileName : valowishName(s);
      final i = full.lastIndexOf('#');
      final name = i < 0 ? full : full.substring(0, i);
      final tag = i < 0 ? '' : full.substring(i + 1);
      final count = _order(s).length;
      final narrow = MediaQuery.sizeOf(context).width < 420;
      final maxW = narrow ? 160.0 : 300.0;
      final h = narrow ? 44.0 : 50.0;
      return SfxTag('switch', child: GestureDetector(
        onHorizontalDragStart: (_) => _drag = 0,
        onHorizontalDragUpdate: (d) => _drag += d.delta.dx,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (_drag.abs() < 24 && v.abs() < 300) return;
          _step(s, (_drag + v / 10) < 0 ? 1 : -1);
        },
        child: Tooltip(
          message: count > 1 ? 'Tap to switch · swipe for the next or previous account' : 'Switch account',
          child: InkWell(
            onTap: () => showProfileSwitcher(context),
            customBorder: cutShape(cut: 8),
            // 18.0.1: the Riot account's player card and banner, with the Riot ID on it.
            child: Builder(builder: (context) {
              s.catalog.ensure('playercards');
              final ident = riot ? Identities.of(s, s.data.profileId) : const Identity('', '', 0);
              final card = ident.card.isEmpty ? null : s.catalog.item('playercards:${ident.card}');
              final hasCard = card != null && card.known;
              final vw = riot ? null : valowishLook(s);
              final banner = vw != null ? vw.banner : hasCard && card.hero.isNotEmpty ? card.hero : (ident.card.isEmpty ? '' : 'https://media.valorant-api.com/playercards/${ident.card}/wideart.png');
              final thumb = vw != null ? vw.thumb : hasCard && card.small.isNotEmpty ? card.small : (ident.card.isEmpty ? '' : 'https://media.valorant-api.com/playercards/${ident.card}/smallart.png');
              final accent = riot ? VColors.red : VColors.gold;
              return Container(
                height: h,
                decoration: ShapeDecoration(
                  shape: cutShape(cut: 10, side: BorderSide(color: accent.withValues(alpha: 0.85), width: 1.4)),
                  gradient: LinearGradient(colors: riot ? [const VColor(0xFF2A0F14), VColors.panel] : [const VColor(0xFF231C0E), VColors.panel]),
                  shadows: [BoxShadow(color: accent.withValues(alpha: 0.28), blurRadius: 18, spreadRadius: 1)],
                ),
                child: ClipPath(
                  clipper: ShapeBorderClipper(shape: cutShape(cut: 8)),
                  child: Stack(children: [
                    if (banner.isNotEmpty)
                      Positioned.fill(child: Opacity(opacity: 0.6, child: webImage(banner, fit: BoxFit.cover, alignment: Alignment.centerLeft, errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
                    // A soft shine across the top edge.
                    Positioned(left: 0, right: 0, top: 0, height: h * 0.45, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColors.white.withValues(alpha: 0.10), VColors.white.withValues(alpha: 0)])))),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.black.withValues(alpha: 0.15), VColors.black.withValues(alpha: 0.55), VColors.black.withValues(alpha: 0.75)], stops: const [0, 0.5, 1])),
                      ),
                    ),
                    Positioned(left: 0, right: 0, bottom: 0, height: 2.5, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [accent, accent.withValues(alpha: 0.2)])))),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          width: h - 8,
                          height: h - 8,
                          decoration: ShapeDecoration(shape: cutShape(cut: 6, side: BorderSide(color: accent.withValues(alpha: 0.9), width: 1.2))),
                          child: !riot && thumb.isNotEmpty
                              ? CutClip(cut: 6, child: PicArt(pfp: myPicture(s), fallback: Image.asset('assets/branding/valowish-mark-256.png')))
                              : thumb.isNotEmpty
                              ? CutClip(cut: 6, child: webImage(thumb, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Center(child: riot ? const VIcon(VGlyph.riot, size: 17, color: VColors.red) : Image.asset('assets/branding/valowish-mark-256.png'))))
                              : riot
                                  ? const Center(child: VIcon(VGlyph.riot, size: 17, color: VColors.red, active: true))
                                  : Padding(padding: const EdgeInsets.all(4), child: Image.asset('assets/branding/valowish-mark-256.png', filterQuality: FilterQuality.medium)),
                        ),
                        const SizedBox(width: 9),
                        Flexible(
                          child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: maxW),
                          child: ClipRect(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              transitionBuilder: (child, a) => SlideTransition(
                                position: Tween(begin: Offset(_dir * 0.6, 0), end: Offset.zero).animate(a),
                                child: FadeTransition(opacity: a, child: child),
                              ),
                              child: FittedBox(
                                key: ValueKey(full),
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text.rich(
                                  TextSpan(children: [
                                    TextSpan(text: name.toUpperCase(), style: VText.d(narrow ? 17 : 20, color: VColors.white, weight: FontWeight.w900, spacing: 0.5).copyWith(shadows: const [Shadow(color: VColors.black, blurRadius: 6)])),
                                    if (tag.isNotEmpty) TextSpan(text: ' #$tag', style: VText.b(12, color: VColors.white70, weight: FontWeight.w700).copyWith(shadows: const [Shadow(color: VColors.black, blurRadius: 6)])),
                                  ]),
                                  maxLines: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(color: accent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(4)),
                          child: Icon(count > 1 ? Icons.swap_horiz : Icons.unfold_more, size: 16, color: VColors.white),
                        ),
                      ]),
                    ),
                  ]),
                ),
              );
            }),
          ),
        ),
      ));
    });
  }
}

Future<void> showProfileSwitcher(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: Live(builder: (context, s) {
        final d = s.data;
        final profiles = orderedRiotProfiles(s);
        // Cards, titles and levels straight from Riot, for every signed-in account.
        WidgetsBinding.instance.addPostFrameCallback((_) => Identities.refresh(s));
        s.catalog.ensure('playercards');
        // One compact row: banner, player card, name, level, server, rank and peak.
        Widget row(String id, String title, String sub, {required bool riot}) {
          final active = d.profileId == id;
          final acc = s.riot.accounts.where((a) => a.puuid == id).firstOrNull;
          final signedIn = !riot || acc != null;
          final ident = riot ? Identities.of(s, id) : const Identity('', '', 0);
          final card = ident.card.isEmpty ? null : s.catalog.item('playercards:${ident.card}');
          final vw = riot ? null : valowishLook(s);
          final level = ident.level;
          final region = (acc?.region ?? '${asMap(d.riotProfiles[id])['region'] ?? ''}').toUpperCase();
          final i = title.lastIndexOf('#');
          return SfxTag('switch', child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: VColors.panel,
              shape: cutShape(cut: 8, side: BorderSide(color: active ? VColors.red : VColors.line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () async {
                  Navigator.pop(context);
                  // The web app can't sign in to Riot: it shows the profile's synced data.
                  if (riot && !signedIn && !kIsWeb) {
                    riotSignIn(context, newAccount: true);
                  } else {
                    await activateProfile(s, id);
                  }
                },
                child: SizedBox(
                  height: 58,
                  child: Stack(children: [
                    if (vw != null && vw.banner.isNotEmpty)
                      Positioned.fill(child: Opacity(opacity: 0.4, child: webImage(vw.banner, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink())))
                    else if (card != null && card.known && card.hero.isNotEmpty)
                      Positioned.fill(child: Opacity(opacity: 0.35, child: webImage(card.hero, fit: BoxFit.cover))),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.panel.withValues(alpha: 0.95), VColors.panel.withValues(alpha: 0.55)])),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 7, 10, 7),
                      child: Row(children: [
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: !riot
                              ? (vw != null && vw.thumb.isNotEmpty
                                  ? CutClip(cut: 6, child: PicArt(pfp: myPicture(s), fallback: Image.asset('assets/branding/valowish-mark-256.png')))
                                  : Padding(padding: const EdgeInsets.all(6), child: Image.asset('assets/branding/valowish-mark-256.png', filterQuality: FilterQuality.medium)))
                              : card != null && card.known && card.small.isNotEmpty
                                  ? CutClip(cut: 6, child: webImage(card.small, fit: BoxFit.cover))
                                  : Center(child: VIcon(VGlyph.riot, size: 22, color: VColors.muted)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text.rich(
                              TextSpan(children: [
                                TextSpan(text: (i < 0 ? title : title.substring(0, i)).toUpperCase(), style: VText.d(17, weight: FontWeight.w900)),
                                if (i >= 0) TextSpan(text: ' #${title.substring(i + 1)}', style: VText.b(11, color: VColors.muted)),
                              ]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              riot ? [if (level > 0) 'LVL $level', if (region.isNotEmpty) region, if (!signedIn && !kIsWeb) 'TAP TO SIGN IN'].join(' · ') : sub,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: VText.m(9, color: signedIn ? VColors.muted : VColors.amber),
                            ),
                          ]),
                        ),
                        if (riot && signedIn) RankPair(puuid: id, size: 22, names: false),
                        if (active) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check, color: VColors.red, size: 18)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ));
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('SWITCH ACCOUNT', style: VText.d(22, weight: FontWeight.w900)),
            const SizedBox(height: 8),
            if (kIsWeb && s.cloud.user != null) const RiotLinkBar(),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                // 9.0: only when switched on in Settings, when you're on it, or with no Riot profile.
                if (showValowishProfile(s)) row('', valowishName(s), 'VALOWISH · YOUR OWN LISTS', riot: false),
                for (final e in profiles)
                  row(e.key, '${(e.value as Map)['riotId'] ?? 'Riot account'}',
                      s.riot.accounts.any((a) => a.puuid == e.key) ? 'RIOT · LOCKER FOLLOWS YOUR ACCOUNT' : 'RIOT · NOT SIGNED IN ON THIS DEVICE',
                      riot: true),
              ]),
            ),
            const SizedBox(height: 6),
            // Three actions on one line, as tiles: add, reorder, copy.
            Row(children: [
              for (final b in [
                (Icons.person_add_alt_1, 'ADD RIOT', 'account', () {
                  Navigator.pop(context);
                  riotSignIn(context, newAccount: true);
                }),
                (Icons.swap_vert, 'REORDER', 'accounts', profiles.length < 2
                    ? null
                    : () {
                        Navigator.pop(context);
                        showAccountOrder(context);
                      }),
                (Icons.copy_all, 'COPY', 'lists', profiles.isEmpty
                    ? null
                    : () {
                        Navigator.pop(context);
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CopyProfilesScreen()));
                      }),
              ]) ...[
                Expanded(
                  child: Material(
                    color: VColors.panel,
                    shape: cutShape(cut: 9, side: const BorderSide(color: VColors.line)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: b.$4,
                      child: Opacity(
                        opacity: b.$4 == null ? 0.4 : 1,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(b.$1, color: VColors.red, size: 18),
                            const SizedBox(width: 6),
                            Text(b.$2, style: VText.d(14, weight: FontWeight.w900, spacing: 1)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
                if (b.$2 != 'COPY') const SizedBox(width: 8),
              ],
            ]),
          ]),
        );
      }),
    ),
  );
}

/// Drag your Riot accounts into the order you want in the switcher.
Future<void> showAccountOrder(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: Live(builder: (context, s) {
        final list = orderedRiotProfiles(s);
        String riotId(MapEntry<String, dynamic> e) => '${asMap(e.value)['riotId'] ?? 'Riot account'}';
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('ACCOUNT ORDER', style: VText.d(26, weight: FontWeight.w900)),
            Text('DRAG TO REORDER · THE SWITCHER, SWIPES AND EVERY DEVICE FOLLOW THIS ORDER', style: VText.m(10)),
            const SizedBox(height: 12),
            Flexible(
              child: ReorderableListView(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                onReorder: (a, b) {
                  final ids = [for (final e in list) e.key];
                  final x = ids.removeAt(a);
                  ids.insert((b > a ? b - 1 : b).clamp(0, ids.length), x);
                  saveAccountOrder(s, ids);
                },
                children: [
                  for (var i = 0; i < list.length; i++)
                    Padding(
                      key: ValueKey(list[i].key),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Ink(
                        decoration: ShapeDecoration(shape: cutShape(cut: 10, side: BorderSide(color: list[i].key == s.data.profileId ? VColors.red : VColors.line)), color: VColors.panel),
                        child: ListTile(
                          leading: Text('${i + 1}', style: VText.d(22, weight: FontWeight.w900, color: VColors.muted)),
                          title: Text(riotId(list[i]).toUpperCase(), style: VText.d(18, weight: FontWeight.w800)),
                          subtitle: Text([
                            '${asMap(list[i].value)['region'] ?? ''}'.toUpperCase(),
                            if (!s.riot.accounts.any((a) => a.puuid == list[i].key)) 'NOT SIGNED IN HERE',
                          ].where((x) => x.isNotEmpty).join(' · '), style: VText.m(10)),
                          trailing: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle, color: VColors.muted)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ]),
        );
      }),
    ),
  );
}

const _parts = [
  ('wishlist', 'Wishlist'),
  ('priority', 'Priority (with per-weapon order and levels)'),
  ('favorites', 'Favorites'),
  ('tierLists', 'Tier lists'),
  ('buyingPlans', 'Buying plans'),
  ('loadouts', 'Loadouts'),
  ('goals', 'Goals'),
  ('bundleReserve', 'Bundle Reserve'),
  ('strategy', 'Store rules (strategy presets)'),
  ('notes', 'Notes and tags'),
  ('prices', 'Custom prices'),
  ('owned', 'Locker (VALOWISH profile only — Riot Lockers are automatic)'),
];

/// Copy wishlists, Priority, plans, rules and more from one profile to another.
class CopyProfilesScreen extends StatefulWidget {
  const CopyProfilesScreen({super.key});
  @override
  State<CopyProfilesScreen> createState() => _CopyProfilesScreenState();
}

class _CopyProfilesScreenState extends State<CopyProfilesScreen> {
  String? from, to;
  final Set<String> parts = {'wishlist', 'priority'};
  bool replace = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('COPY BETWEEN PROFILES')),
      body: Live(builder: (context, s) {
        final d = s.data;
        final options = <(String, String)>[('', 'VALOWISH'), for (final e in orderedRiotProfiles(s)) (e.key, '${(e.value as Map)['riotId'] ?? 'Riot account'}')];
        from ??= d.profileId;
        to ??= options.firstWhere((o) => o.$1 != from, orElse: () => options.first).$1;
        final toRiot = to!.isNotEmpty;
        Widget pick(String label, String value, ValueChanged<String> on) => InputDecorator(
              decoration: InputDecoration(labelText: label, isDense: true),
              child: DropdownButtonHideUnderline(child: DropdownButton<String>(
                isExpanded: true,
                value: value,
                items: [for (final o in options) DropdownMenuItem(value: o.$1, child: Text(o.$2.toUpperCase(), style: VText.d(17, weight: FontWeight.w800)))],
                onChanged: (v) => setState(() => on(v ?? '')),
              )),
            );
        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
          pick('FROM', from!, (v) => from = v),
          const SizedBox(height: 10),
          pick('TO', to!, (v) => to = v),
          const SizedBox(height: 16),
          Text('WHAT TO COPY', style: VText.m(11)),
          for (final p in _parts)
            if (!(p.$1 == 'owned' && toRiot))
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: VColors.red,
                value: parts.contains(p.$1),
                onChanged: (v) => setState(() => v == true ? parts.add(p.$1) : parts.remove(p.$1)),
                title: Text(p.$2, style: VText.b(14)),
              ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: replace,
            onChanged: (v) => setState(() => replace = v),
            title: Text('Replace instead of adding', style: VText.b(14, weight: FontWeight.w600)),
            subtitle: Text(replace ? 'The target\'s lists become exact copies' : 'Only adds what the target doesn\'t have', style: VText.b(11, color: VColors.muted)),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: from == to || parts.isEmpty
                ? null
                : () async {
                    final target = options.firstWhere((o) => o.$1 == to).$2;
                    if (replace && !await confirm(context, title: 'REPLACE IN $target?', ok: 'REPLACE',
                        message: 'The selected lists in $target are replaced by the ones from ${options.firstWhere((o) => o.$1 == from).$2}.')) {
                      return;
                    }
                    final n = d.copyBetween(from!, to!, parts.where((p) => !(p == 'owned' && toRiot)).toSet(), replace: replace);
                    if (context.mounted) toast(context, replace ? 'Copied to $target' : 'Added $n item${n == 1 ? '' : 's'} to $target');
                  },
            child: Text(from == to ? 'PICK TWO DIFFERENT PROFILES' : 'COPY'),
          ),
          if (d.isRiotProfile) ...[
            const SizedBox(height: 28),
            OutlinedButton(
              onPressed: () async {
                if (await confirm(context, title: 'DELETE ${d.profileName.toUpperCase()} PROFILE?', ok: 'DELETE',
                    message: 'Deletes this Riot profile\'s lists, rules and purchases from VALOWISH on every device. Your Riot account itself is not touched.')) {
                  d.deleteRiotProfile(d.profileId);
                }
              },
              child: Text('DELETE THE ${d.profileName.toUpperCase()} PROFILE', style: VText.d(14, color: VColors.red, weight: FontWeight.w700)),
            ),
          ],
        ]);
      }),
    );
  }
}

/// VALOWISH-only mode (9.0): a page that needs Riot explains why and offers sign-in.
class RiotNeeded extends StatelessWidget {
  const RiotNeeded({super.key, required this.title, required this.why});
  final String title, why;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final none = s.riot.accounts.isEmpty;
    return Panel(
      accent: VColors.red,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const VIcon(VGlyph.riot, size: 22, color: VColors.red, active: true),
          const SizedBox(width: 8),
          Expanded(child: Text(title.toUpperCase(), style: VText.d(22, weight: FontWeight.w900))),
        ]),
        const SizedBox(height: 6),
        Muted(none ? '$why You are using VALOWISH without a Riot account: your lists, collection and plans work, and Riot pages open once you add one.' : '$why Switch to a signed-in Riot profile to see it.'),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(onPressed: () => riotSignIn(context, newAccount: true), icon: const Icon(Icons.person_add_alt_1, size: 18), label: const Text('ADD A RIOT ACCOUNT')),
          if (!none) OutlinedButton(onPressed: () => showProfileSwitcher(context), child: const Text('SWITCH PROFILE')),
        ]),
      ]),
    );
  }
}
