import 'package:flutter/material.dart';

import '../data/account_cards.dart';
import 'icons.dart';
import 'riot_screens.dart';
import 'theme.dart';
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

/// Riot profiles in the order of your Riot accounts (Settings → Riot accounts),
/// then any profile not signed in on this device.
List<MapEntry<String, dynamic>> orderedRiotProfiles(AppScope s) {
  final all = s.data.riotProfiles;
  final order = [for (final a in s.riot.accounts) a.puuid];
  final list = all.entries.toList();
  int pos(String id) {
    final i = order.indexOf(id);
    return i < 0 ? 1 << 20 : i;
  }

  list.sort((a, b) => pos(a.key).compareTo(pos(b.key)));
  return list;
}

/// Whether the active profile is a Riot profile signed in on this device.
bool riotLive(AppScope s) => s.data.isRiotProfile && s.riot.active?.puuid == s.data.profileId;

/// The header chip that shows and switches the active profile.
class ProfileChip extends StatelessWidget {
  const ProfileChip({super.key});
  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final riot = s.data.isRiotProfile;
      final name = s.data.profileName;
      return InkWell(
        onTap: () => showProfileSwitcher(context),
        customBorder: cutShape(cut: 6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: ShapeDecoration(shape: cutShape(cut: 6, side: BorderSide(color: riot ? VColors.red.withValues(alpha: 0.6) : VColors.lineHi))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            VIcon(riot ? VGlyph.riot : VGlyph.profile, size: 15, color: riot ? VColors.red : VColors.muted, active: riot),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: Text(name.split('#').first.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(15, weight: FontWeight.w800)),
            ),
            const Icon(Icons.unfold_more, size: 16, color: VColors.muted),
          ]),
        ),
      );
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
        Widget row(String id, String title, String sub, {required bool riot}) {
          final active = d.profileId == id;
          final signedIn = !riot || s.riot.accounts.any((a) => a.puuid == id);
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: Colors.transparent,
              shape: cutShape(cut: 10),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () async {
                  Navigator.pop(context);
                  await activateProfile(s, id);
                },
                child: Ink(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  decoration: ShapeDecoration(
                    shape: cutShape(cut: 10, side: BorderSide(color: active ? VColors.red : VColors.line)),
                    color: active ? VColors.red.withValues(alpha: 0.10) : VColors.panel,
                  ),
                  child: Row(children: [
                    VIcon(riot ? VGlyph.riot : VGlyph.profile, size: 22, color: active ? VColors.red : VColors.muted, active: active),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title.toUpperCase(), style: VText.d(19, weight: FontWeight.w800)),
                      Text(sub, style: VText.m(10)),
                    ])),
                    if (riot && !signedIn)
                      TextButton(onPressed: () {
                        Navigator.pop(context);
                        riotSignIn(context, newAccount: true);
                      }, child: const Text('SIGN IN')),
                    if (active) const Icon(Icons.check, color: VColors.red),
                  ]),
                ),
              ),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('PROFILES', style: VText.d(26, weight: FontWeight.w900)),
            Text('EACH PROFILE HAS ITS OWN LOCKER, LISTS, RULES AND PURCHASES', style: VText.m(10)),
            const SizedBox(height: 12),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                row('', 'VALOWISH', 'YOUR OWN LISTS · SAME AS THE WEBSITE', riot: false),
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
                (Icons.swap_vert, 'REORDER', 'accounts', s.riot.accounts.length < 2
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
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Column(children: [
                            Icon(b.$1, color: VColors.red, size: 22),
                            const SizedBox(height: 4),
                            Text(b.$2, style: VText.d(15, weight: FontWeight.w900, spacing: 1)),
                            Text(b.$3.toUpperCase(), style: VText.m(8)),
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
        final list = s.riot.accounts;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('ACCOUNT ORDER', style: VText.d(26, weight: FontWeight.w900)),
            Text('DRAG TO REORDER · THE SWITCHER FOLLOWS THIS ORDER', style: VText.m(10)),
            const SizedBox(height: 12),
            Flexible(
              child: ReorderableListView(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                onReorder: (a, b) => s.riot.reorder(a, b > a ? b - 1 : b),
                children: [
                  for (var i = 0; i < list.length; i++)
                    Padding(
                      key: ValueKey(list[i].puuid),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Ink(
                        decoration: ShapeDecoration(shape: cutShape(cut: 10, side: BorderSide(color: list[i].puuid == s.riot.activeId ? VColors.red : VColors.line)), color: VColors.panel),
                        child: ListTile(
                          leading: Text('${i + 1}', style: VText.d(22, weight: FontWeight.w900, color: VColors.muted)),
                          title: Text(list[i].riotId.toUpperCase(), style: VText.d(18, weight: FontWeight.w800)),
                          subtitle: Text(list[i].region.toUpperCase(), style: VText.m(10)),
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
