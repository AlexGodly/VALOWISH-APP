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
      if (sh['on'] == true) _refresh();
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
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 10)),
                  child: SelectableText(shareUrl(id), style: VText.b(13, weight: FontWeight.w700)),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.icon(onPressed: () => Share.share('My VALORANT profile on VALOWISH: ${shareUrl(id)}'), icon: const Icon(Icons.ios_share, size: 16), label: const Text('SHARE')),
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: shareUrl(id)));
                      toast(context, 'Link copied');
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('COPY'),
                  ),
                  OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(shareUrl(id)), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('OPEN')),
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
                    value: sec[x.$1] == true,
                    onChanged: !signedIn ? null : (v) => setShare(s, section: x.$1, sectionOn: v),
                    title: Text(x.$2, style: VText.b(14, weight: FontWeight.w700)),
                    subtitle: x.$3.isEmpty ? null : Text(x.$3, style: VText.b(11, color: VColors.muted)),
                  ),
              ]),
            ),
          ],
          Padding(padding: const EdgeInsets.fromLTRB(2, 14, 0, 6), child: Text('ACCOUNTS ON THE PAGE', style: VText.m(10))),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(children: [
              SwitchListTile(
                dense: true,
                value: accOn[''] != false,
                onChanged: !signedIn ? null : (v) => setShare(s, account: '', accountOn: v),
                title: Text('VALOWISH profile', style: VText.b(14, weight: FontWeight.w700)),
              ),
              for (final e in s.data.riotProfiles.entries)
                SwitchListTile(
                  dense: true,
                  value: accOn[e.key] != false,
                  onChanged: !signedIn ? null : (v) => setShare(s, account: e.key, accountOn: v),
                  title: Text('${asMap(e.value)['riotId'] ?? 'Riot account'}', style: VText.b(14, weight: FontWeight.w700)),
                ),
            ]),
          ),
        ]),
      );
    });
  }
}
