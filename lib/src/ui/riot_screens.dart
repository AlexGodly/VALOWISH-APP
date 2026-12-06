import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../data/app_data.dart' show deviceKind;
import '../data/prices.dart';
import '../riot/riot_client.dart';
import '../platform/store_check.dart';
import '../riot/riot_web_auth.dart';
import 'profiles.dart';
import 'theme.dart';
import 'widgets.dart';

/// Riot's login page can be shown inside the app on Android, iOS, Mac and Windows.
bool get inAppRiotLogin => riotWebViewSupported;


const _kSignedIn = '#signed-in';

/// Signs in to a Riot account (in the app where possible, otherwise in your browser).
/// Works from the app's root, so it keeps going even if the button that started
/// it (a sheet, a menu) is already closed.
Future<void> riotSignIn(BuildContext context, {bool newAccount = false}) async {
  final s = AppScope.of(context);
  final root = appNavigatorKey.currentContext ?? context;
  if (inAppRiotLogin && await riotWebViewAvailable()) {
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
  s.data.ensureRiotProfile(a.puuid, a.riotId, a.region, device: deviceKind());
  await activateProfile(s, a.puuid);
  showAppToast('Signed in as ${a.riotId} — switched to its profile');
  setupBackgroundStoreCheck(on: s.riot.autoLoad);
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
  WebViewEnvironment? _env;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    _env = await riotWebEnvironment();
    if (widget.clearCookies) await clearRiotCookies();
    if (mounted) setState(() => _ready = true);
  }

  Widget _view() => InAppWebView(
        webViewEnvironment: _env,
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

/// What's true about one Riot account right now, in plain words, and what to do.
({String status, String detail, Color color, String? action}) riotAccountState(AppScope s, RiotAccount a) {
  final r = s.riot;
  if (a.needsSignIn) {
    return (status: 'SIGN IN AGAIN', detail: 'Riot ended this login (it ran out, or the session was closed). Sign in once more.', color: VColors.amber, action: 'SIGN IN AGAIN');
  }
  if (a.staysSignedIn) {
    final loaded = r.storeFor == a.puuid && r.store != null;
    return (
      status: 'SIGNED IN · STAYS SIGNED IN',
      detail: loaded
          ? 'Store loaded at ${_clock(r.store!.fetchedAt)}. VALOWISH renews the login by itself.'
          : 'VALOWISH renews the login by itself. Nothing to do.',
      color: VColors.green,
      action: null,
    );
  }
  final mins = ((a.expiresAt - DateTime.now().millisecondsSinceEpoch) / 60000).floor();
  final left = mins >= 60 ? '${mins ~/ 60}h ${mins % 60}m' : '${mins}m';
  return (
    status: 'SIGNED IN FOR $left',
    detail: inAppRiotLogin
        ? 'This login can\'t renew itself. Sign in again here with STAY SIGNED IN ticked and you won\'t have to again.'
        : 'Signed in through your browser, which can\'t keep the session: after about an hour you\'ll need to sign in again.',
    color: VColors.amber,
    action: inAppRiotLogin ? 'KEEP ME SIGNED IN' : null,
  );
}

String _clock(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// Settings → Riot accounts: every account with its real status and what to do.
class RiotAccountsScreen extends StatelessWidget {
  const RiotAccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('RIOT ACCOUNTS')),
      body: Live(builder: (context, s) {
        final r = s.riot;
        final book = PriceBook.instance;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
              for (final a in r.accounts) ...[
                Builder(builder: (context) {
                  final st = riotAccountState(s, a);
                  final current = a.puuid == r.active?.puuid && s.data.profileId == a.puuid;
                  return Panel(
                    accent: current ? VColors.red : null,
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(a.riotId, style: VText.d(22, weight: FontWeight.w900)),
                          Text('${a.region.toUpperCase()}${current ? ' · ACTIVE PROFILE' : ''}', style: VText.m(10)),
                        ])),
                        IconButton(
                          tooltip: 'Remove from this device',
                          icon: const Icon(Icons.delete_outline, color: VColors.red),
                          onPressed: () async {
                            if (await confirm(context, title: 'REMOVE ${a.riotId}?', ok: 'REMOVE', message: 'Signs this account out on this device and forgets its Riot session. Your VALOWISH data stays.')) {
                              r.remove(a.puuid);
                            }
                          },
                        ),
                      ]),
                      const SizedBox(height: 8),
                      Row(children: [
                        Icon(st.color == VColors.green ? Icons.verified_user : Icons.info_outline, color: st.color, size: 18),
                        const SizedBox(width: 8),
                        Expanded(child: Text(st.status, style: VText.d(16, color: st.color, weight: FontWeight.w800))),
                      ]),
                      const SizedBox(height: 2),
                      Muted(st.detail, size: 12),
                      if (current && r.error != null && !a.needsSignIn) ...[
                        const SizedBox(height: 6),
                        Text(r.error!, style: VText.b(12, color: const Color(0xFFFF7B84))),
                      ],
                      const SizedBox(height: 10),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        if (st.action != null) FilledButton(onPressed: r.busy ? null : () => riotSignIn(context), child: Text(st.action!)),
                        if (!current) OutlinedButton(onPressed: () => activateProfile(s, a.puuid), child: const Text('USE THIS ACCOUNT')),
                        if (current && !a.needsSignIn)
                          OutlinedButton.icon(
                            onPressed: r.busy
                                ? null
                                : () async {
                                    final e = await r.loadStore(s.data, s.catalog);
                                    if (context.mounted) toast(context, e ?? 'Store reloaded');
                                  },
                            icon: r.busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh, size: 18),
                            label: const Text('RELOAD STORE'),
                          ),
                      ]),
                    ]),
                  );
                }),
                const SizedBox(height: 10),
              ],
              FilledButton.icon(
                onPressed: r.busy ? null : () => riotSignIn(context, newAccount: true),
                icon: const Icon(Icons.person_add_alt),
                label: Text(r.accounts.isEmpty ? 'SIGN IN WITH RIOT' : 'ADD ANOTHER ACCOUNT'),
              ),
              const SizedBox(height: 18),
              const Eyebrow('options'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: r.autoLoad,
                onChanged: (v) {
                  r.setOptions(autoLoad: v);
                  setupBackgroundStoreCheck(on: v && r.accounts.isNotEmpty);
                },
                title: const Text('Load my store automatically', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('When the app opens, when you switch to a Riot profile and after the daily reset (on Android also in the background, for Shop History and wishlist alerts)',
                    style: TextStyle(fontSize: 11, color: VColors.muted)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: r.useRealVp,
                onChanged: (v) => r.setOptions(useRealVp: v),
                title: const Text('Use my real VP balance', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Replaces the tracked VP with your wallet when the store loads', style: TextStyle(fontSize: 11, color: VColors.muted)),
              ),
              const SizedBox(height: 12),
              const Eyebrow('price list'),
              const SizedBox(height: 6),
              Panel(child: Text(
                book.rotationKnown
                    ? 'Riot\'s price list: ${book.rotation.length} skins can show up in the daily store (read ${book.riotAt == null ? '' : _clock(book.riotAt!)}).'
                    : book.lastError.isNotEmpty
                        ? 'Riot\'s price list couldn\'t be read: ${book.lastError}'
                        : 'Riot\'s price list is read once a day with a signed-in account.',
                style: VText.b(12),
              )),
              if (!inAppRiotLogin) ...[
                const SizedBox(height: 12),
                const Muted('On this computer, signing in opens Riot\'s login in your browser; you then paste the address you land on.', size: 11),
              ],
              const SizedBox(height: 12),
              const Muted('Your Riot login stays on this device and is never synced. VALOWISH uses Riot\'s unofficial game endpoints, like other VALORANT companion apps.', size: 11),
            ]),
          ),
        );
      }),
    );
  }
}

/// Above the store: only shows when something needs you (no account, sign in again,
/// or the store couldn't load). Everything else lives in Settings → Riot accounts.
class RiotStorePanel extends StatelessWidget {
  const RiotStorePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.riot;
    final a = riotLive(s) ? r.active : null;
    void accounts() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RiotAccountsScreen(), settings: const RouteSettings(name: 'Riot accounts')));
    Widget bar(IconData icon, Color color, String text, String button, VoidCallback onTap) => Panel(
          accent: color,
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
          child: Row(children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: VText.b(12))),
            TextButton(onPressed: onTap, child: Text(button)),
          ]),
        );
    if (a == null && s.data.isRiotProfile) {
      return bar(Icons.login, VColors.red, '${s.data.profileName} isn\'t signed in on this device.', 'SIGN IN', () => riotSignIn(context, newAccount: true));
    }
    if (a == null && r.accounts.isNotEmpty) {
      return bar(Icons.person_outline, VColors.muted, 'VALOWISH profile: store entered by hand. Switch to a Riot profile for your real store.', 'SWITCH', () => showProfileSwitcher(context));
    }
    if (a == null) {
      return bar(Icons.bolt, VColors.red, 'Optional: sign in with Riot to fill in your store automatically.', 'SET UP', accounts);
    }
    if (a.needsSignIn) return bar(Icons.lock_clock, VColors.amber, 'Riot ended the login for ${a.riotId}.', 'SIGN IN AGAIN', () => riotSignIn(context));
    if (r.busy && r.store == null) {
      return const Padding(padding: EdgeInsets.symmetric(vertical: 4), child: LinearProgressIndicator(minHeight: 2));
    }
    if (r.error != null) return bar(Icons.error_outline, VColors.amber, r.error!, 'ACCOUNTS', accounts);
    return const SizedBox.shrink();
  }
}
