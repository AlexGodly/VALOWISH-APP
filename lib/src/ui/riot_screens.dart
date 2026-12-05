import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../riot/riot_client.dart';
import '../riot/riot_web_auth.dart';
import 'profiles.dart';
import 'skin_sheets.dart';
import 'theme.dart';
import 'widgets.dart';

/// Riot's login page can be shown inside the app on Android, iOS, Mac and Windows.
bool get inAppRiotLogin => riotWebViewSupported;

String _left(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60;
  return h >= 24 ? '${h ~/ 24}d ${h % 24}h' : '${h}h ${m}m';
}

const _kSignedIn = '#signed-in';

/// Signs in to a Riot account (in the app where possible, otherwise in your browser).
/// Works from the app's root, so it keeps going even if the button that started
/// it (a sheet, a menu) is already closed.
Future<void> riotSignIn(BuildContext context, {bool newAccount = false}) async {
  final s = AppScope.of(context);
  final root = appNavigatorKey.currentContext ?? context;
  if (inAppRiotLogin) {
    final url = await Navigator.of(root).push<String>(MaterialPageRoute(builder: (_) => RiotLoginPage(clearCookies: newAccount)));
    if (url == null || url.isEmpty) return;
    if (url != _kSignedIn) {
      showAppToast('Signing in…');
      final err = await s.riot.addFromRedirect(url, cookies: await readRiotCookies());
      if (err != null) {
        showAppToast(err);
        return;
      }
    }
  } else {
    final ok = await showDialog<bool>(context: root, barrierDismissible: false, builder: (_) => _PasteSignIn(scope: s));
    if (ok != true) return;
  }
  final a = s.riot.active!;
  s.data.ensureRiotProfile(a.puuid, a.riotId, a.region);
  await activateProfile(s, a.puuid);
  showAppToast('Signed in as ${a.riotId} — switched to its profile');
}

/// Sign-in on Windows, Linux and the web: sign in on Riot's page in your browser,
/// then paste the address it lands on. The page itself says 404; that is normal.
class _PasteSignIn extends StatefulWidget {
  const _PasteSignIn({required this.scope});
  final AppScope scope;
  @override
  State<_PasteSignIn> createState() => _PasteSignInState();
}

class _PasteSignInState extends State<_PasteSignIn> {
  final _ctl = TextEditingController();
  bool _busy = false;
  String? _error;

  bool get _valid => RiotClient.tokensFromRedirect(_ctl.text) != null;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text?.trim() ?? '';
    if (t.isEmpty) {
      setState(() => _error = 'Your clipboard is empty. Copy the address from your browser first.');
      return;
    }
    _ctl.text = t;
    setState(() => _error = null);
    if (_valid) await _signIn();
  }

  Future<void> _signIn() async {
    if (_busy) return;
    if (_ctl.text.trim().isEmpty) {
      setState(() => _error = 'Paste the address first.');
      return;
    }
    if (!_valid) {
      setState(() => _error = 'That address has no Riot login in it. After signing in, copy the whole address from the address bar: it starts with https://playvalorant.com and contains access_token.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await widget.scope.riot.addFromRedirect(_ctl.text.trim());
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final valid = _valid;
    return AlertDialog(
      backgroundColor: VColors.panel,
      shape: cutShape(cut: 14, side: const BorderSide(color: VColors.line)),
      title: Text('SIGN IN WITH RIOT', style: VText.d(26, weight: FontWeight.w900)),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _step('1', 'Open Riot\'s login page and sign in.'),
            _step('2', 'You land on a playvalorant.com page that says 404 PAGE NOT FOUND. That is normal: the login is in the address.'),
            _step('3', 'Copy the whole address from the address bar (click it, Ctrl+A, Ctrl+C), then press PASTE & SIGN IN.'),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : () => launchUrl(Uri.parse(kRiotLoginUrl), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('OPEN RIOT LOGIN'),
              ),
              FilledButton.icon(
                onPressed: _busy ? null : _paste,
                icon: const Icon(Icons.content_paste, size: 18),
                label: const Text('PASTE & SIGN IN'),
              ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _ctl,
              enabled: !_busy,
              maxLines: 3,
              onChanged: (_) => setState(() => _error = null),
              style: VText.m(11, color: VColors.text),
              decoration: const InputDecoration(hintText: 'https://playvalorant.com/…/opt_in/#access_token=…'),
            ),
            const SizedBox(height: 8),
            if (_busy)
              Row(children: [
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Text('SIGNING IN…', style: VText.m(11, color: VColors.text)),
              ])
            else if (_error != null)
              Text(_error!, style: VText.b(12, color: VColors.amber))
            else if (_ctl.text.trim().isNotEmpty)
              Text(valid ? 'LOGIN FOUND · PRESS SIGN IN' : 'NO LOGIN IN THIS ADDRESS YET', style: VText.m(11, color: valid ? VColors.green : VColors.amber)),
            const SizedBox(height: 8),
            const Muted('To add a different account, sign out on Riot\'s page first. The login lasts about an hour; after that, sign in again the same way.', size: 11),
          ]),
        ),
      ),
      actions: [
        OutlinedButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('CANCEL')),
        FilledButton(onPressed: _busy ? null : _signIn, child: const Text('SIGN IN')),
      ],
    );
  }

  Widget _step(String n, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 20, child: Text(n, style: VText.d(16, color: VColors.red, weight: FontWeight.w900))),
          Expanded(child: Text(text, style: VText.b(13))),
        ]),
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
  bool _done = false, _loading = true, _ready = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    if (widget.clearCookies) await clearRiotCookies();
    if (mounted) setState(() => _ready = true);
  }

  Widget _view() => InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(kRiotLoginUrl)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          useShouldOverrideUrlLoading: true,
          transparentBackground: false,
          // Android: hybrid composition draws the page reliably (others show black on some phones).
          useHybridComposition: true,
        ),
        shouldOverrideUrlLoading: (c, action) async =>
            _check(action.request.url?.toString() ?? '') ? NavigationActionPolicy.CANCEL : NavigationActionPolicy.ALLOW,
        onLoadStart: (c, u) => _check(u?.toString() ?? ''),
        onUpdateVisitedHistory: (c, u, _) => _check(u?.toString() ?? ''),
        onLoadStop: (c, u) {
          _check(u?.toString() ?? '');
          if (mounted) setState(() => _loading = false);
        },
      );

  bool _check(String url) {
    if (_done || !isRiotRedirect(url)) return false;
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
          child: const Text('This is Riot\'s own sign-in page. VALOWISH never sees your password. '
              'Tick STAY SIGNED IN on it and VALOWISH keeps you signed in from now on.',
              style: TextStyle(fontSize: 12, color: VColors.muted)),
        ),
        Expanded(child: _ready ? _view() : const Center(child: CircularProgressIndicator())),
        SafeArea(
          top: false,
          child: TextButton(
            onPressed: () async {
              final ok = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _PasteSignIn(scope: AppScope.of(context)));
              if (ok == true && context.mounted && !_done) {
                _done = true;
                Navigator.of(context).pop(_kSignedIn);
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
            'Your Riot login stays on this device and is never synced. Sign in once: VALOWISH renews the login by itself '
            '(tick STAY SIGNED IN on Riot\'s page), until you remove the account or sign out of Riot everywhere.',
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
                    Muted('${a.region.toUpperCase()} · ${a.needsSignIn ? 'login expired' : a.staysSignedIn ? 'stays signed in' : 'signed in for now'}', size: 11),
                  ]),
                )),
                if (a.needsSignIn)
                  TextButton(onPressed: () => riotSignIn(context), child: const Text('SIGN IN AGAIN'))
                else if (!a.staysSignedIn && inAppRiotLogin)
                  TextButton(onPressed: () => riotSignIn(context), child: const Text('KEEP ME SIGNED IN')),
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
              if (a.needsSignIn) 'Login expired',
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
          if (a.needsSignIn)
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

