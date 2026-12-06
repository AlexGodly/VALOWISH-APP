import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/cloud.dart';
import '../engine/engine.dart' show fmt;
import 'match_screen.dart';
import 'profiles.dart';
import 'cosmetics.dart';
import 'riot_screens.dart';
import 'skin_sheets.dart';
import 'theme.dart';
import 'widgets.dart';

/// Your name, stats, purchases and the VALOWISH cloud account (same as the website).
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      Widget stat(String label, String value) => Expanded(child: StatTile(value, label));
      final purchases = d.purchases;
      final riot = riotLive(s) ? s.riot.active : null;
      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        ScreenTitle(riot?.gameName ?? (d.name.isEmpty ? 'Profile' : d.name), eyebrow: riot != null ? 'riot · ${riot.riotId}' : 'profile',
            trailing: IconButton(tooltip: 'Edit VALOWISH name', icon: const Icon(Icons.edit_outlined, color: VColors.muted), onPressed: () async {
              final v = await askText(context, title: 'YOUR NAME', initial: d.name);
              if (v != null) d.setName(v);
            })),
        Row(children: [stat('OWNED', fmt(d.owned.length)), const SizedBox(width: 8), stat('WISHLIST', fmt(d.wishlist.length)), const SizedBox(width: 8), stat('VP', fmt(d.vp))]),
        if (riot != null) ...[
          const SizedBox(height: 16),
          const RiotProfileSection(),
        ],
        const SizedBox(height: 16),
        CloudCard(),
        const SizedBox(height: 12),
        Panel(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            const Icon(Icons.sports_esports, color: VColors.red),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('RIOT ACCOUNTS', style: TextStyle(fontWeight: FontWeight.w900)),
              Muted(s.riot.accounts.isEmpty ? 'Optional · fill in your store automatically' : s.riot.accounts.map((a) => a.riotId).join(' · '), size: 11),
            ])),
            TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RiotAccountsScreen())), child: const Text('OPEN')),
          ]),
        ),
        const SizedBox(height: 16),
        const Eyebrow('purchase history'),
        const SizedBox(height: 6),
        if (purchases.isEmpty) const Muted('Purchases you confirm in the Daily Store show up here.'),
        for (final r in purchases.take(50))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Panel(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                InkWell(
                  onTap: () => showSkin(context, '${r['itemId']}'),
                  child: SizedBox(width: 104, height: 46, child: Art(s.catalog.item('${r['itemId']}'), height: 46)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${r['name'] ?? s.catalog.item('${r['itemId']}').name}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  EditionChip(s.catalog.item('${r['itemId']}'), size: 9),
                  Muted([
                    (DateTime.tryParse('${r['date']}')?.toLocal().toString().substring(0, 10)) ?? '',
                    vpText(r['price'] as num?),
                    if ('${r['storeDate'] ?? ''}'.isNotEmpty) 'from store ${r['storeDate']}',
                    if (r['logged'] == true) 'logged (VP unchanged)',
                    if (!d.owns(r['itemId'])) 'no longer in Locker',
                  ].join(' · '), size: 11),
                ])),
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'undo') {
                      final ok = await confirm(context, title: 'UNDO THIS PURCHASE?', ok: 'UNDO PURCHASE',
                          message: 'Takes it out of your Locker, adds the VP back and puts it back on the lists it was on.');
                      if (ok) d.revertPurchase('${r['id']}');
                    } else {
                      final ok = await confirm(context, title: 'DELETE THIS RECORD?', ok: 'DELETE',
                          message: 'Only the history entry is removed. Your Locker and VP stay as they are.');
                      if (ok) d.deletePurchaseRecord('${r['id']}');
                    }
                  },
                  itemBuilder: (_) => const [PopupMenuItem(value: 'undo', child: Text('Undo purchase')), PopupMenuItem(value: 'delete', child: Text('Delete record'))],
                ),
              ]),
            ),
          ),
      ]);
    });
  }
}

class CloudCard extends StatefulWidget {
  const CloudCard({super.key});
  @override
  State<CloudCard> createState() => _CloudCardState();
}

class _CloudCardState extends State<CloudCard> {
  final email = TextEditingController(), password = TextEditingController(), contact = TextEditingController();
  bool signingUp = false;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    contact.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() fn) async {
    setState(() {
      busy = true;
      error = null;
    });
    final e = await fn();
    if (mounted) {
      setState(() {
        busy = false;
        error = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = s.cloud;
    if (!s.cloudAvailable) {
      return const Panel(child: Muted('Cloud sync is unavailable right now. Your data is saved on this device.'));
    }
    final color = switch (c.status) {
      'synced' => const Color(0xFF6FD27C),
      'conflict' || 'offline' => const Color(0xFFE6A817),
      _ => VColors.muted,
    };
    return Panel(
      accent: c.user != null ? color : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Eyebrow('valowish cloud'),
        const SizedBox(height: 4),
        if (c.user != null) ...[
          Text(c.username.isEmpty ? 'Signed in' : c.username, style: const TextStyle(fontWeight: FontWeight.w900)),
          if (c.contactEmail.isNotEmpty) Text(c.contactEmail, style: VText.m(10)),
          const SizedBox(height: 4),
          Text(c.message, style: TextStyle(color: color, fontSize: 12)),
          const Muted('Saved in the cloud: every profile, Riot accounts included, with their wishlists, priority, notes, plans and purchases. Log in on any device to get them back. Riot itself you sign in to once per device.', size: 11),
          const SizedBox(height: 10),
          if (c.status == 'conflict') ...[
            FilledButton(onPressed: () => c.resolveConflict(keepDevice: false), child: const Text('USE THE CLOUD COPY')),
            const SizedBox(height: 6),
            OutlinedButton(onPressed: () async {
              final ok = await confirm(context, title: 'KEEP THIS DEVICE\'S COPY?', ok: 'KEEP DEVICE COPY',
                  message: 'This device\'s data replaces the cloud copy, removing the items it doesn\'t have.');
              if (ok) c.resolveConflict(keepDevice: true);
            }, child: const Text('KEEP THIS DEVICE\'S COPY')),
            const SizedBox(height: 6),
          ],
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: c.status == 'checking' ? null : () => c.syncNow(), child: const Text('SYNC NOW'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: () => c.signOut(), child: const Text('LOG OUT'))),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (label, title, hint, initial, fn) in [
              ('CHANGE USERNAME', 'NEW USERNAME', '3–20 letters, numbers, _ or .', c.username, c.changeUsername),
              (c.contactEmail.isEmpty ? 'ADD EMAIL' : 'CHANGE EMAIL', 'EMAIL (OPTIONAL)', 'Leave empty to remove it', c.contactEmail, c.changeContactEmail),
            ])
              TextButton(
                onPressed: () async {
                  final v = await askText(context, title: title, hint: hint, initial: initial);
                  if (v == null) return;
                  final e = await fn(v);
                  if (context.mounted) toast(context, e ?? 'Saved');
                },
                child: Text(label),
              ),
            TextButton(
              onPressed: () async {
                final v = await askText(context, title: 'NEW PASSWORD', hint: 'At least six characters');
                if (v == null) return;
                final e = await c.changePassword(v);
                if (context.mounted) toast(context, e ?? 'Password changed');
              },
              child: const Text('CHANGE PASSWORD'),
            ),
          ]),
        ] else ...[
          const Text('KEEP YOUR DATA ON EVERY DEVICE', style: TextStyle(fontWeight: FontWeight.w900)),
          const Text('Without a VALOWISH account, your wishlists, priority, notes and plans (for every profile, Riot accounts included) are saved only on this device. '
              'Uninstall the app or change phones and they\'re gone.', style: TextStyle(color: Color(0xFFE6A817), fontSize: 12)),
          const Muted('Log in or create a free account here. It\'s the same account as the website.', size: 11),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: false, label: Text('LOG IN')), ButtonSegment(value: true, label: Text('CREATE ACCOUNT'))],
            selected: {signingUp},
            onSelectionChanged: (v) => setState(() => signingUp = v.first),
          ),
          const SizedBox(height: 10),
          TextField(controller: email, autofillHints: const [AutofillHints.username],
              decoration: InputDecoration(labelText: 'Username', helperText: signingUp ? '3–20 letters, numbers, _ or .' : 'Older accounts can use their email', isDense: true)),
          const SizedBox(height: 8),
          TextField(controller: password, obscureText: true, autofillHints: [signingUp ? AutofillHints.newPassword : AutofillHints.password],
              decoration: const InputDecoration(labelText: 'Password', isDense: true)),
          if (signingUp) ...[
            const SizedBox(height: 8),
            TextField(controller: contact, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'Email (optional)', helperText: 'No confirmation email. You can add or change it later.', isDense: true)),
          ],
          if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: Color(0xFFFF7B84), fontSize: 12))),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: busy ? null : () => _run(() => signingUp ? c.signUp(email.text, password.text, contactEmail: contact.text) : c.signIn(email.text, password.text)),
            child: Text(signingUp ? 'CREATE ACCOUNT' : 'LOG IN'),
          ),
        ],
      ]),
    );
  }
}

String syncLabel(CloudSync c) => c.user == null ? 'LOCAL' : c.status.toUpperCase();


/// The VALOWISH account on its own page: what it keeps, and log in or sign up.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('VALOWISH ACCOUNT')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
          Text('YOUR DATA, ON EVERY DEVICE', style: VText.d(26, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          for (final (icon, text) in const [
            (Icons.favorite_border, 'Wishlists, priority, favorites, tier lists, loadouts, notes and plans'),
            (Icons.switch_account_outlined, 'Every profile, including each Riot account\'s own lists'),
            (Icons.history, 'Purchases, reviewed stores and your buying rules'),
            (Icons.language, 'The same account as the VALOWISH website'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Icon(icon, color: VColors.gold, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text(text, style: VText.b(14))),
              ]),
            ),
          const SizedBox(height: 8),
          const CloudCard(),
          const SizedBox(height: 18),
          const LinkedRiotAccounts(),
        ]),
      );
}

/// Every Riot account saved with this VALOWISH account: its status, how much
/// is saved, and Delete data / Unlink. Both shrink the cloud copy too.
class LinkedRiotAccounts extends StatelessWidget {
  const LinkedRiotAccounts({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final profiles = d.riotProfiles;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String day(String iso) {
      final x = DateTime.tryParse(iso);
      return x == null ? '' : '${months[x.month - 1]} ${x.day}, ${x.year}';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Eyebrow('linked riot accounts · ${profiles.length}'),
      const SizedBox(height: 6),
      if (profiles.isEmpty)
        const Panel(child: Muted('No Riot accounts yet. Sign in with Riot from the profile switcher and its lists are saved here.'))
      else
        for (final e in profiles.entries)
          Builder(builder: (context) {
            final p = e.value is Map ? Map<String, dynamic>.from(e.value as Map) : <String, dynamic>{};
            final data = p['data'] is Map ? Map<String, dynamic>.from(p['data'] as Map) : <String, dynamic>{};
            int n(String k) => (data[k] as List?)?.length ?? 0;
            final here = s.riot.accounts.where((a) => a.puuid == e.key).toList();
            final signedHere = here.isNotEmpty && !here.first.needsSignIn;
            final saved = n('wishlist') + n('priority') + n('favorites') + n('owned') + n('purchases');
            final bytes = utf8.encode(jsonEncode(data)).length;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                accent: signedHere ? VColors.green : null,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const Icon(Icons.person_outline, color: VColors.red),
                    const SizedBox(width: 8),
                    Expanded(child: Text('${p['riotId'] ?? 'Riot account'}', style: VText.d(20, weight: FontWeight.w900))),
                    if ('${p['region'] ?? ''}'.isNotEmpty) TagChip('${p['region']}'.toUpperCase()),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    [
                      signedHere ? 'Signed in on this device' : here.isNotEmpty ? 'Sign-in expired on this device' : 'Not signed in on this device',
                      if ('${p['lastSeen'] ?? ''}'.isNotEmpty) 'last used ${day('${p['lastSeen']}')}${p['device'] != null ? ' on ${p['device']}' : ''}',
                      if ('${p['createdAt'] ?? ''}'.isNotEmpty) 'linked ${day('${p['createdAt']}')}',
                    ].join(' · '),
                    style: VText.b(12, color: signedHere ? VColors.green : VColors.muted),
                  ),
                  const SizedBox(height: 4),
                  Text('${n('wishlist')} wishlisted · ${n('owned')} in Locker · ${n('priority')} priority · ${n('purchases')} purchases · ${(bytes / 1024).toStringAsFixed(1)} KB saved',
                      style: VText.m(10)),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: OutlinedButton.icon(
                      onPressed: saved == 0 ? null : () async {
                        final ok = await confirm(context, title: 'DELETE THIS ACCOUNT\'S DATA?', ok: 'DELETE DATA',
                            message: 'Empties ${p['riotId']}\'s wishlist, Locker, priority, notes, plans and purchases on every device and in the cloud. '
                                'The account stays linked. This can\'t be undone.');
                        if (ok) {
                          d.clearRiotProfileData(e.key);
                          if (context.mounted) toast(context, 'Data deleted');
                        }
                      },
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: const Text('DELETE DATA'),
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: VColors.red, side: const BorderSide(color: VColors.red)),
                      onPressed: () async {
                        final ok = await confirm(context, title: 'UNLINK ${'${p['riotId'] ?? 'THIS ACCOUNT'}'.toUpperCase()}?', ok: 'UNLINK',
                            message: 'Removes this Riot account and all its data from your VALOWISH account, the cloud and every device, '
                                'and signs it out here. You can sign in with it again later; it starts empty. This can\'t be undone.');
                        if (!ok) return;
                        if (here.isNotEmpty) await s.riot.remove(e.key);
                        d.deleteRiotProfile(e.key);
                        if (context.mounted) toast(context, 'Unlinked');
                      },
                      icon: const Icon(Icons.link_off, size: 18),
                      label: const Text('UNLINK'),
                    )),
                  ]),
                ]),
              ),
            );
          }),
      if (s.cloud.user == null && profiles.isNotEmpty)
        const Muted('Not logged in: these are saved on this device only. Log in above to keep them in the cloud.', size: 11),
    ]);
  }
}
