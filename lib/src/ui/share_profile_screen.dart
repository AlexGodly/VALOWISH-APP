// Profile → Share profile (4.0): a live public link to your VALOWISH profile,
// with every section switchable. Same screen as the website's.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/json_util.dart';
import '../data/share_profile.dart';
import 'profiles.dart' show riotLive;
import 'theme.dart';
import 'player_profile.dart' show openMyProfile;
import 'shared_profile_view.dart' show openRiotPageLink;
import 'widgets.dart';

Future<void> openShareProfile(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ShareProfileScreen()));

class ShareProfileScreen extends StatefulWidget {
  const ShareProfileScreen({super.key});
  @override
  State<ShareProfileScreen> createState() => _ShareProfileScreenState();
}

class _ShareProfileScreenState extends State<ShareProfileScreen> {
  bool busy = false;

  Future<void> _refresh() async {
    final s = AppScope.of(context);
    if (!riotLive(s)) return;
    setState(() => busy = true);
    try {
      await refreshShareRiot(s);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = AppScope.of(context);
      final sh = shareOf(s.data);
      final a = s.riot.active;
      if (sh['on'] == true || (a != null && shareLiveFor(s.data, a.puuid))) _refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final sh = shareOf(s.data);
      final on = sh['on'] == true;
      final id = '${sh['id'] ?? ''}';
      final sec = {...kShareDefaults, ...asMap(sh['sections'])};
      final accOn = asMap(sh['accounts']);
      final riot = asMap(asMap(asMap(s.data.root['riotLive'])[s.riot.active?.puuid ?? ''])['stats']);
      final signedIn = s.cloud.user != null;
      final at = DateTime.tryParse('${riot['at'] ?? ''}')?.toLocal();
      return Scaffold(
        appBar: AppBar(title: const Text('Share profile')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Panel(
            accent: on ? VColors.green : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.public, color: VColors.red),
                const SizedBox(width: 10),
                Expanded(child: Text('PUBLIC PROFILE LINK', style: VText.d(20, weight: FontWeight.w900))),
                Switch(
                  value: on,
                  onChanged: !signedIn
                      ? null
                      : (v) async {
                          setShare(s, on: v);
                          if (v) await _refresh();
                        },
                ),
              ]),
              const SizedBox(height: 4),
              Muted(
                  !signedIn
                      ? 'Sign in to your VALOWISH account first: the link reads your synced data.'
                      : 'Anyone with the link sees the parts you switch on below, read live from your synced data: nothing is copied, and the parts you switch off never leave the database. Turning this off stops the link right away.',
                  size: 12),
              if (on && id.isNotEmpty) ...[
                const SizedBox(height: 12),
                // Link: your VALOWISH username or a random code.
                Row(children: [
                  for (final x in [(false, 'RANDOM CODE'), (true, 'MY USERNAME')])
                    Padding(
                      padding: const EdgeInsets.only(right: 6, bottom: 8),
                      child: CutChip(
                        label: x.$2,
                        selected: (sh['byName'] == true) == x.$1,
                        onTap: () {
                          if (x.$1 && s.cloud.username.isEmpty) {
                            toast(context, 'Set a VALOWISH username first (Settings → Account).');
                            return;
                          }
                          setShare(s, byName: x.$1);
                        },
                      ),
                    ),
                ]),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 10)),
                  child: SelectableText(shareLink(s), style: VText.b(13, weight: FontWeight.w700)),
                ),
                InfoSwitch(
                  icon: Icons.travel_explore,
                  title: 'Show my page on my Riot profile',
                  info: 'When someone opens one of your Riot accounts in VALOWISH (a friend, a teammate, a player in your match), they see your VALOWISH page there too, only the parts and accounts you share. Off: only people with your link see it.',
                  value: sh['findable'] != false,
                  onChanged: (v) => setShare(s, findable: v),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.icon(onPressed: () => Share.share('My VALORANT profile on VALOWISH: ${shareLink(s)}'), icon: const Icon(Icons.ios_share, size: 16), label: const Text('SHARE')),
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: shareLink(s)));
                      toast(context, 'Link copied');
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('COPY'),
                  ),
                  FilledButton.icon(
                    onPressed: () => openMyProfile(context),
                    icon: const Icon(Icons.visibility_outlined, size: 16),
                    label: const Text('VIEW MY PAGE'),
                  ),
                  OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(shareLink(s)), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('OPEN WEBSITE')),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: VColors.red),
                    onPressed: () async {
                      final ok = await confirm(context, title: 'DELETE WEB PROFILE?', ok: 'DELETE', message: 'The link stops working and what it showed is removed. You can make a new one any time.');
                      if (!ok) return;
                      setShare(s, on: false, newLink: true);
                      final sh = Map<String, dynamic>.from(shareOf(s.data))..remove('public');
                      s.data.root['share'] = sh;
                      s.data.save();
                    },
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: const Text('DELETE WEB PROFILE'),
                  ),
                  TextButton(
                    onPressed: () async {
                      final ok = await confirm(context, title: 'NEW LINK?', ok: 'NEW LINK', message: 'The old link stops working. Anyone you shared it with needs the new one.');
                      if (ok) setShare(s, newLink: true);
                    },
                    child: const Text('NEW LINK'),
                  ),
                ]),
              ],
            ]),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Text('What to show', style: VText.d(20, weight: FontWeight.w900))),
            if (riotLive(s))
              TextButton.icon(
                onPressed: busy ? null : _refresh,
                icon: busy ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh, size: 16),
                label: Text(at == null ? 'UPDATE RIOT DATA' : 'UPDATED ${TimeOfDay.fromDateTime(at).format(context)}'),
              ),
          ]),
          if (!riotLive(s))
            const Padding(padding: EdgeInsets.only(bottom: 6), child: Muted('Rank, acts, combat stats and Premier come from your Riot account: switch to your Riot profile to update them.', size: 11)),
          for (final g in kShareGroups) ...[
            Padding(padding: const EdgeInsets.fromLTRB(2, 10, 0, 6), child: Text(g.$1, style: VText.m(10))),
            Panel(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (final x in g.$2)
                  SwitchListTile(
                    dense: true,
                    value: shareSection(sec, x.$1),
                    onChanged: !signedIn ? null : (v) => setShare(s, section: x.$1, sectionOn: v),
                    title: Text(x.$2, style: VText.b(14, weight: FontWeight.w700)),
                    subtitle: x.$3.isEmpty ? null : Text(x.$3, style: VText.b(11, color: VColors.muted)),
                  ),
              ]),
            ),
          ],
          Padding(padding: const EdgeInsets.fromLTRB(2, 14, 0, 6), child: Text('ACCOUNTS ON THE PAGE · DRAG TO ORDER', style: VText.m(10))),
          Builder(builder: (context) {
            final ids = ['', ...s.data.riotProfiles.keys];
            final saved = [for (final x in (sh['order'] as List? ?? const [])) '$x'].where(ids.contains).toList();
            final order = [...saved, ...ids.where((x) => !saved.contains(x))];
            return Panel(
              padding: EdgeInsets.zero,
              child: ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorder: (a, b) {
                  final l = [...order];
                  final x = l.removeAt(a);
                  l.insert(b > a ? b - 1 : b, x);
                  setShare(s, order: l);
                },
                children: [
                  for (var i = 0; i < order.length; i++)
                    SwitchListTile(
                      key: ValueKey('acc-${order[i]}'),
                      dense: true,
                      secondary: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle, color: VColors.muted)),
                      value: accOn[order[i]] != false,
                      onChanged: !signedIn ? null : (v) => setShare(s, account: order[i], accountOn: v),
                      title: Text(order[i].isEmpty ? 'VALOWISH profile' : '${asMap(s.data.riotProfiles[order[i]])['riotId'] ?? 'Riot account'}',
                          style: VText.b(14, weight: FontWeight.w700)),
                    ),
                ],
              ),
            );
          }),
          // 12.1: every Riot account can have its own page too.
          if (s.data.riotProfiles.isNotEmpty) ...[
            Padding(padding: const EdgeInsets.fromLTRB(2, 18, 0, 4), child: Text('RIOT ACCOUNT PAGES', style: VText.m(10))),
            const Padding(
              padding: EdgeInsets.fromLTRB(2, 0, 2, 8),
              child: Muted('Give a Riot account its own page and link, to share just that account while your VALOWISH profile stays as it is. It shows the parts switched on in What to show. Nothing is copied: it reads the same synced data.', size: 11),
            ),
            // Same order as "Accounts on the page" above.
            for (final id in [
              for (final x in [for (final x in (sh['order'] as List? ?? const [])) '$x']) if (s.data.riotProfiles.containsKey(x)) x,
              ...s.data.riotProfiles.keys.where((x) => !(sh['order'] as List? ?? const []).map((e) => '$e').contains(x)),
            ])
              Padding(padding: const EdgeInsets.only(bottom: 10), child: _RiotPageCard(puuid: id, enabled: signedIn)),
          ],
        ]),
      );
    });
  }
}

class _RiotPageCard extends StatelessWidget {
  const _RiotPageCard({required this.puuid, required this.enabled});
  final String puuid;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = riotShareOf(s.data, puuid);
    final on = r['on'] == true;
    final show = riotShowOf(s.data, puuid);
    final link = riotPageUrl('${r['id'] ?? ''}');
    final name = '${asMap(s.data.riotProfiles[puuid])['riotId'] ?? 'Riot account'}';
    final profileOn = shareOf(s.data)['on'] == true;
    return Panel(
      accent: on ? VColors.green : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.person_outline, color: VColors.red, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900))),
          Text(on ? 'OWN LINK ON' : 'OWN LINK OFF', style: VText.m(9, color: on ? VColors.green : VColors.muted)),
          Switch(value: on, onChanged: !enabled ? null : (v) => setRiotShare(s, puuid, on: v)),
        ]),
        if (on) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 10)),
            child: SelectableText(link, style: VText.b(13, weight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(onPressed: () => Share.share('$name on VALOWISH: $link'), icon: const Icon(Icons.ios_share, size: 16), label: const Text('SHARE')),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: link));
                toast(context, 'Link copied');
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('COPY'),
            ),
            FilledButton.tonalIcon(onPressed: () => openRiotPageLink(context, '${r['id']}'), icon: const Icon(Icons.visibility_outlined, size: 16), label: const Text('VIEW')),
            OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('OPEN WEBSITE')),
            TextButton(
              onPressed: () async {
                final ok = await confirm(context, title: 'NEW LINK?', ok: 'NEW LINK', message: 'The old link for $name stops working. Anyone you shared it with needs the new one.');
                if (ok) setRiotShare(s, puuid, newLink: true);
              },
              child: const Text('NEW LINK'),
            ),
          ]),
        ],
        const SizedBox(height: 12),
        Text('WHEN SOMEONE OPENS THIS ACCOUNT\'S PLAYER PROFILE, THEY SEE', style: VText.m(9)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'profile', icon: Icon(Icons.badge_outlined, size: 16), label: Text('VALOWISH profile')),
            ButtonSegment(value: 'own', icon: Icon(Icons.person_outline, size: 16), label: Text('This account')),
            ButtonSegment(value: 'none', icon: Icon(Icons.visibility_off_outlined, size: 16), label: Text('Nothing')),
          ],
          selected: {show},
          onSelectionChanged: !enabled ? null : (v) => setRiotShare(s, puuid, show: v.first),
        ),
        const SizedBox(height: 6),
        Muted(
          switch (show) {
            'own' => 'Only this account\'s page, with the parts in What to show. Your VALOWISH profile and other accounts stay out of it.',
            'none' => 'No VALOWISH page on this account\'s player profile.',
            _ => profileOn
                ? 'Your whole VALOWISH profile with every account you show on it, opened on this one${shareOf(s.data)['findable'] == false ? ' (turn on "Show my page on my Riot profile" above for this)' : ''}.'
                : 'Your whole VALOWISH profile, once your public profile link is on.',
          },
          size: 11,
        ),
      ]),
    );
  }
}
