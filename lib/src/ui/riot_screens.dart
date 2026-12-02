import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../riot/riot_client.dart';
import 'profiles.dart';
import 'skin_sheets.dart';
import 'theme.dart';
import 'widgets.dart';

/// Riot's login page can be shown inside the app on Android, iOS and Mac.
bool get inAppRiotLogin => !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

String _left(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60;
  return h >= 24 ? '${h ~/ 24}d ${h % 24}h' : '${h}h ${m}m';
}

/// Signs in to a Riot account (in the app where possible, otherwise in your browser).
Future<void> riotSignIn(BuildContext context, {bool newAccount = false}) async {
  final s = AppScope.of(context);
  String? url;
  if (inAppRiotLogin) {
    url = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => RiotLoginPage(clearCookies: newAccount)));
  } else {
    url = await _pasteDialog(context);
  }
  if (url == null || url.isEmpty) return;
  final err = await s.riot.addFromRedirect(url);
  if (!context.mounted) return;
  if (err != null) {
    toast(context, err);
    return;
  }
  final a = s.riot.active!;
  toast(context, 'Signed in as ${a.riotId} — switched to its profile');
  s.data.ensureRiotProfile(a.puuid, a.riotId, a.region);
  await activateProfile(s, a.puuid);
}

Future<String?> _pasteDialog(BuildContext context) {
  final ctl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: VColors.panel,
      title: const Text('SIGN IN WITH RIOT', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1)),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('1. Open Riot\'s login page and sign in.\n'
              '2. You land on a playvalorant.com page. Copy the whole address from the address bar (it is long and has access_token in it).\n'
              '3. Paste it here.', style: TextStyle(fontSize: 13, height: 1.5)),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => launchUrl(Uri.parse(kRiotLoginUrl), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('OPEN RIOT LOGIN'),
          ),
          const SizedBox(height: 10),
          TextField(controller: ctl, maxLines: 3, decoration: const InputDecoration(hintText: 'https://playvalorant.com/opt_in#access_token=…')),
          const SizedBox(height: 8),
          const Muted('If you are already signed in to a different Riot account in your browser, sign out on Riot\'s page first.', size: 11),
        ]),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c), child: const Text('CANCEL')),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: const Text('SIGN IN')),
      ],
    ),
  );
}

/// Riot's own login page inside the app. VALOWISH never sees your password:
/// it only reads the address Riot sends you to afterwards.
class RiotLoginPage extends StatefulWidget {
  const RiotLoginPage({super.key, this.clearCookies = false});
  final bool clearCookies;
  @override
  State<RiotLoginPage> createState() => _RiotLoginPageState();
}

class _RiotLoginPageState extends State<RiotLoginPage> {
  WebViewController? _c;
  bool _done = false, _loading = true;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    if (widget.clearCookies) {
      try {
        await WebViewCookieManager().clearCookies();
      } catch (_) {}
    }
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (req) {
          if (_check(req.url)) return NavigationDecision.prevent;
          return NavigationDecision.navigate;
        },
        onUrlChange: (ch) => _check(ch.url ?? ''),
        onPageStarted: (u) => _check(u),
        onPageFinished: (u) {
          _check(u);
          if (mounted) setState(() => _loading = false);
        },
      ))
      ..loadRequest(Uri.parse(kRiotLoginUrl));
    if (mounted) setState(() => _c = c);
  }

  /// Android: hybrid composition draws the page reliably (the default mode shows
  /// a black page on some phones).
  Widget _view(WebViewController c) {
    if (c.platform is AndroidWebViewController) {
      return WebViewWidget.fromPlatformCreationParams(
        params: AndroidWebViewWidgetCreationParams(controller: c.platform, displayWithHybridComposition: true),
      );
    }
    return WebViewWidget(controller: c);
  }

  bool _check(String url) {
    if (_done || !url.startsWith(kRiotRedirectPrefix) || !url.contains('access_token')) return false;
    _done = true;
    if (mounted) Navigator.of(context).pop(url);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('RIOT LOGIN'),
        bottom: _loading ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: Column(children: [
        Container(
          width: double.infinity,
          color: VColors.panel2,
          padding: const EdgeInsets.all(10),
          child: const Text('This is Riot\'s own sign-in page. VALOWISH never sees your password.',
              style: TextStyle(fontSize: 12, color: VColors.muted)),
        ),
        Expanded(child: _c == null ? const Center(child: CircularProgressIndicator()) : _view(_c!)),
        SafeArea(
          top: false,
          child: TextButton(
            onPressed: () async {
              final url = await _pasteDialog(context);
              if (url != null && url.isNotEmpty && context.mounted && !_done) {
                _done = true;
                Navigator.of(context).pop(url);
              }
            },
            child: const Text('PAGE NOT SHOWING? USE MY BROWSER INSTEAD'),
          ),
        ),
      ]),
    );
  }
}

/// Profile → Riot accounts.
class RiotAccountsScreen extends StatelessWidget {
  const RiotAccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('RIOT ACCOUNTS')),
      body: Live(builder: (context, s) {
        final r = s.riot;
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
          const Panel(child: Muted(
            'Optional. Signing in lets VALOWISH fill in your daily store and Night Market, read your real VP and import the skins you own. '
            'It uses Riot\'s unofficial game endpoints (like other VALORANT companion apps), which Riot can change at any time. '
            'Your Riot login stays on this device and is never synced. Logins last about an hour; after that, sign in again.',
            size: 12,
          )),
          const SizedBox(height: 12),
          for (final a in r.accounts) ...[
            Panel(
              accent: a.puuid == r.active?.puuid ? VColors.red : null,
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                IconButton(
                  tooltip: 'Use this account',
                  icon: Icon(a.puuid == r.active?.puuid ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: VColors.red),
                  onPressed: () => activateProfile(s, a.puuid),
                ),
                Expanded(child: InkWell(
                  onTap: () => activateProfile(s, a.puuid),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(a.riotId, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    Muted('${a.region.toUpperCase()} · ${a.expired ? 'login expired' : 'signed in'}', size: 11),
                  ]),
                )),
                if (a.expired) TextButton(onPressed: () => riotSignIn(context), child: const Text('SIGN IN AGAIN')),
                IconButton(
                  tooltip: 'Remove from this device',
                  icon: const Icon(Icons.delete_outline, color: VColors.red),
                  onPressed: () async {
                    if (await confirm(context, title: 'REMOVE ${a.riotId}?', ok: 'REMOVE', message: 'Removes this Riot login from this device. Your VALOWISH data stays.')) {
                      r.remove(a.puuid);
                    }
                  },
                ),
              ]),
            ),
            const SizedBox(height: 8),
          ],
          FilledButton.icon(
            onPressed: r.busy ? null : () => riotSignIn(context, newAccount: true),
            icon: const Icon(Icons.person_add_alt),
            label: Text(r.accounts.isEmpty ? 'SIGN IN WITH RIOT' : 'ADD ANOTHER ACCOUNT'),
          ),
          if (r.error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(r.error!, style: const TextStyle(color: Color(0xFFFF7B84), fontSize: 12))),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: r.autoLoad,
            onChanged: (v) => r.setOptions(autoLoad: v),
            title: const Text('Load my store automatically', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('When you open the app and your login is still valid', style: TextStyle(fontSize: 11, color: VColors.muted)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: r.useRealVp,
            onChanged: (v) => r.setOptions(useRealVp: v),
            title: const Text('Use my real VP balance', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Replaces the tracked VP with your wallet when the store loads', style: TextStyle(fontSize: 11, color: VColors.muted)),
          ),
          if (r.active != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: r.busy
                  ? null
                  : () async {
                      final msg = await r.importOwned(s.data, s.catalog);
                      if (context.mounted) toast(context, msg);
                    },
              icon: const Icon(Icons.download),
              label: const Text('IMPORT MY OWNED SKINS TO LOCKER'),
            ),
          ],
          if (!inAppRiotLogin) ...[
            const SizedBox(height: 12),
            const Muted('On this computer, signing in opens Riot\'s login in your browser; you then paste the address you land on.', size: 11),
          ],
        ]);
      }),
    );
  }
}

/// Store tab: your real store and Night Market from Riot.
class RiotStorePanel extends StatelessWidget {
  const RiotStorePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.riot;
    final a = riotLive(s) ? r.active : null;
    if (a == null && s.data.isRiotProfile) {
      return Panel(
        accent: VColors.red,
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(child: Text('${s.data.profileName} isn\'t signed in on this device.', style: VText.b(13))),
          FilledButton(onPressed: () => riotSignIn(context, newAccount: true), child: const Text('SIGN IN')),
        ]),
      );
    }
    if (a == null && r.accounts.isNotEmpty) {
      return Panel(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(child: Text('VALOWISH profile: your own lists, store entered by hand. Switch to a Riot profile for your real store.', style: VText.b(12, color: VColors.muted))),
          TextButton(onPressed: () => showProfileSwitcher(context), child: const Text('SWITCH')),
        ]),
      );
    }
    if (a == null) {
      return Panel(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          const Icon(Icons.bolt, color: VColors.red),
          const SizedBox(width: 10),
          const Expanded(child: Muted('Optional: sign in with Riot to fill in your store and Night Market automatically.', size: 12)),
          TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RiotAccountsScreen())), child: const Text('SET UP')),
        ]),
      );
    }
    final store = r.storeFor == a.puuid ? r.store : null;
    final night = store?.nightMarket ?? const [];
    return Panel(
      accent: VColors.red,
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Eyebrow('riot account'),
            Text(a.riotId, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            Muted([
              if (store != null) 'Store loaded · resets in ${_left(store.dailySecondsLeft - DateTime.now().difference(store.fetchedAt).inSeconds)}',
              if (r.wallet != null) '${vpText(r.wallet!.vp)} · ${r.wallet!.radianite} RP',
              if (a.expired) 'Login expired',
            ].join(' · '), size: 11),
          ])),
          if (r.accounts.length > 1)
            PopupMenuButton<String>(
              tooltip: 'Switch Riot account',
              icon: const Icon(Icons.switch_account),
              onSelected: (v) => activateProfile(s, v),
              itemBuilder: (_) => [for (final x in r.accounts) PopupMenuItem(value: x.puuid, child: Text(x.riotId))],
            ),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (a.expired)
            FilledButton(onPressed: r.busy ? null : () => riotSignIn(context), child: const Text('SIGN IN AGAIN'))
          else
            FilledButton.icon(
              onPressed: r.busy
                  ? null
                  : () async {
                      final e = await r.loadStore(s.data, s.catalog);
                      if (context.mounted) toast(context, e ?? 'Store loaded from Riot');
                    },
              icon: r.busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh, size: 18),
              label: Text(store == null ? 'LOAD MY STORE' : 'RELOAD'),
            ),
          OutlinedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RiotAccountsScreen())), child: const Text('ACCOUNTS')),
        ]),
        if (r.error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(r.error!, style: const TextStyle(color: Color(0xFFFF7B84), fontSize: 12))),
        if (night.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(children: [
            const Expanded(child: Heading('Night Market', size: 18, color: Color(0xFFB98CFF))),
            if (store?.nightMarketSecondsLeft != null) Muted('ends in ${_left(store!.nightMarketSecondsLeft! - DateTime.now().difference(store.fetchedAt).inSeconds)}', size: 11),
          ]),
          const SizedBox(height: 6),
          for (final o in night)
            Builder(builder: (context) {
              final skinId = s.catalog.skinForLevel(o.itemId);
              final it = s.catalog.item(skinId ?? o.itemId);
              final wanted = skinId != null && (s.data.wishlist.contains(skinId) || s.data.priority.contains(skinId));
              final owned = skinId != null && s.data.owned.contains(skinId);
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: InkWell(
                  onTap: skinId == null ? null : () => showSkin(context, skinId),
                  child: Container(
                    color: VColors.panel2,
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      SizedBox(width: 80, child: Art(it, height: 34)),
                      const SizedBox(width: 10),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text('${vpText(o.discountedCost ?? o.cost)}  ·  was ${vpText(o.cost)}  ·  -${o.discountPercent ?? 0}%',
                            style: const TextStyle(fontSize: 11, color: Color(0xFFB98CFF))),
                      ])),
                      if (wanted) const Badge2('ON YOUR LIST', VColors.red, small: true),
                      if (owned) const Badge2('OWNED', Color(0xFF508A87), small: true),
                    ]),
                  ),
                ),
              );
            }),
        ],
      ]),
    );
  }
}

