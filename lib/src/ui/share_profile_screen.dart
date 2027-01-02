// Sharing your profile's one link, saving your name, and what to do with lists
// made before you had a Riot account. The Edit profile page is in edit_profile.dart.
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
import 'theme.dart';
import 'widgets.dart';

/// Shares or copies a profile link.
Future<void> shareProfileLink(BuildContext context, String link, {String name = '', bool copy = false, bool me = false}) async {
  final s = AppScope.of(context);
  if (me && shareAll(s.data) && shareOf(s.data)['on'] == false) {
    toast(context, 'Your profile is private. Make it public in Edit profile first.');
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
                label: const Text('Share'),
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
                label: const Text('Copy'),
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

// ---------------------------------------------------------------- lists from before a Riot account

bool _asking = false;

/// "Decide later" asks again the next time VALOWISH opens.
bool oldListsLater = false;

/// What to do with lists that no Riot account uses.
Future<void> askOldLists(BuildContext context) async {
  if (_asking) return;
  _asking = true;
  try {
    await _oldLists(context, AppScope.of(context));
  } finally {
    _asking = false;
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
        TextButton(onPressed: () => Navigator.pop(c, 'later'), child: const Text('Decide later')),
        OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: VColors.red), onPressed: () => Navigator.pop(c, 'delete'), child: const Text('Start fresh')),
        FilledButton(onPressed: () => Navigator.pop(c, 'move'), child: const Text('Move my lists')),
      ],
    ),
  );
  if (!context.mounted) return;
  if (pick == 'move') {
    d.moveOwnLists(to);
    toast(context, 'Your lists are in $toName now');
  } else if (pick == 'delete') {
    if (await confirm(context, title: 'Delete them forever?', message: '${what.join(', ')}. They are deleted from this device, your VALOWISH account and your other devices, and can\'t be brought back.', ok: 'Delete', danger: true)) {
      d.deleteOwnLists();
      if (context.mounted) toast(context, 'Deleted');
    } else if (context.mounted) {
      await _oldLists(context, s);
    }
  } else {
    oldListsLater = true;
  }
}
