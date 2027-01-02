import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../data/app_data.dart' show deviceKind;
import '../data/prices.dart';
import '../riot/riot_client.dart';
import '../platform/crash_log.dart';
import '../platform/store_check.dart';
import '../riot/riot_web_auth.dart';
import '../data/account_cards.dart';
import 'alerts_screen.dart';
import 'profiles.dart';
import 'riot_link_ui.dart' show RiotLinkBar;
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';

/// Riot's login page can be shown inside the app on Android, iOS, Mac and Windows.
bool get inAppRiotLogin => riotWebViewSupported;


const _kSignedIn = '#signed-in';

/// Signs in to a Riot account (in the app where possible, otherwise in your browser).
/// Works from the app's root, so it keeps going even if the button that started
/// it (a sheet, a menu) is already closed.
Future<void> riotSignIn(BuildContext context, {bool newAccount = false}) async {
  // 9.0 web app: browsers can't talk to Riot, so Riot sign-in lives in the apps.
  if (kIsWeb) {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add it in the app'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: const [
          RiotLinkBar(),
          Text('Your Riot accounts come from the VALOWISH app, with no Riot login here. Log in to the same VALOWISH account in both, add your Riot account in the app on your phone or computer, and it shows here by itself while the app is open.'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close')),
          FilledButton(onPressed: () => launchUrl(Uri.parse('https://alexgodly.github.io/VALOWISH/#download')), child: const Text('Get the app')),
        ],
      ),
    );
    return;
  }
  final s = AppScope.of(context);
  final root = appNavigatorKey.currentContext ?? context;
  if (inAppRiotLogin && await riotWebViewAvailable()) {
    final url = await Navigator.of(root).push<String>(MaterialPageRoute(settings: const RouteSettings(name: 'Riot sign-in page'), builder: (_) => RiotLoginPage(clearCookies: newAccount)));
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
      title: Text('Sign in with Riot', style: VText.d(26, weight: FontWeight.w900)),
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
                label: const Text('Open Riot login'),
              ),
              FilledButton.icon(
                onPressed: _busy ? null : _paste,
                icon: const Icon(Icons.content_paste, size: 18),
                label: const Text('Paste & sign in'),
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
                Text('Signing in…', style: VText.m(11, color: VColors.text)),
              ])
            else if (_error != null)
              Text(_error!, style: VText.b(12, color: VColors.amber))
            else if (_ctl.text.trim().isNotEmpty)
              Text(valid ? 'Login found · press sign in' : 'No login in this address yet', style: VText.m(11, color: valid ? VColors.green : VColors.amber)),
            const SizedBox(height: 8),
            const Muted('To add a different account, sign out on Riot\'s page first. The login lasts about an hour; after that, sign in again the same way.', size: 11),
          ]),
        ),
      ),
      actions: [
        OutlinedButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _signIn, child: const Text('Sign in')),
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

/// Instead of a page whose process Android ended (mostly for memory).
class WebPageGone extends StatelessWidget {
  const WebPageGone({super.key, required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.refresh, size: 34, color: VColors.muted),
            const SizedBox(height: 10),
            Text('This page stopped', style: VText.d(22, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Text('Your phone ended it, most likely to free memory. Open it again, and close other apps if it keeps happening.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: VColors.muted)),
            const SizedBox(height: 14),
            FilledButton(onPressed: onRetry, child: const Text('Open it again')),
          ]),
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
  bool _done = false, _loading = true, _ready = false, _gone = false;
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
          useOnRenderProcessGone: true,
        ),
        // 38.0: Android closed all of VALOWISH when this page ran out of memory.
        onRenderProcessGone: (c, _) => _died(),
        shouldOverrideUrlLoading: (c, action) async =>
            _check(action.request.url?.toString() ?? '') ? NavigationActionPolicy.CANCEL : NavigationActionPolicy.ALLOW,
        onLoadStart: (c, u) => _check(u?.toString() ?? ''),
        onUpdateVisitedHistory: (c, u, _) => _check(u?.toString() ?? ''),
        onLoadStop: (c, u) {
          _check(u?.toString() ?? '');
          if (mounted) setState(() => _loading = false);
        },
      );

  void _died() {
    CrashLog.instance.breadcrumb('the Riot page stopped');
    if (mounted) setState(() => _gone = true);
  }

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
        title: const Text('Riot login'),
        bottom: _loading && !_gone ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: Column(children: [
        Container(
          width: double.infinity,
          color: VColors.panel2,
          padding: const EdgeInsets.all(10),
          child: const Text('This is Riot\'s own sign-in page. VALOWISH never sees your password. '
              'Tick Stay signed in on it and VALOWISH keeps you signed in from now on.',
              style: TextStyle(fontSize: 12, color: VColors.muted)),
        ),
        Expanded(child: _gone ? WebPageGone(onRetry: () => setState(() {
                  _gone = false;
                  _loading = true;
                })) : _ready ? _view() : const Center(child: CircularProgressIndicator())),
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
            child: const Text('Page not showing? Use my browser instead'),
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
    status: 'Signed in for $left',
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
      appBar: AppBar(title: const Text('Riot accounts')),
      body: Live(builder: (context, s) {
        final r = s.riot;
        final book = PriceBook.instance;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ListenableBuilder(listenable: AccountCards.instance, builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
              const SignInTips(),
              if (r.accounts.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('Hold and drag ≡ to reorder · profile and the top-bar switcher use the same order', style: VText.m(10)),
                ),
              // Same order as Profile → Riot accounts and the profile switcher.
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorder: (from, to) => r.reorder(from, to > from ? to - 1 : to),
                children: [
                  for (final (i, a) in r.accounts.indexed)
                    Padding(
                      key: ValueKey(a.puuid),
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Stack(children: [
                        _AccountCard(account: a),
                        if (r.accounts.length > 1)
                          Positioned(
                            right: 48,
                            top: 6,
                            child: ReorderableDragStartListener(
                              index: i,
                              child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle, color: VColors.muted)),
                            ),
                          ),
                      ]),
                    ),
                ],
              ),
              FilledButton.icon(
                onPressed: r.busy ? null : () => riotSignIn(context, newAccount: true),
                icon: const Icon(Icons.person_add_alt),
                label: Text(r.accounts.isEmpty ? 'Sign in with Riot' : 'Add another account'),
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
                    : book.lastError == 'removed' || book.lastError.contains('404')
                        ? 'Riot no longer gives out its full price list (it was removed from the game\'s servers, for every app). Nothing is wrong with your account. VALOWISH still knows prices from every store it sees (yours and other VALOWISH players\'), Riot\'s standard prices for each edition, and the bundle price lists, so prices keep working.'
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
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountSafetyScreen())),
                  icon: const Icon(Icons.shield_outlined, size: 18),
                  label: const Text('Is my account safe?'),
                ),
              ),
            ])),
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
      return bar(Icons.person_outline, VColors.muted, 'Open one of your Riot accounts for its real store.', 'OPEN', () => showProfileSwitcher(context));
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


/// One Riot account: player card, level, rank, server, status and actions
/// (use, sign in, reload store, refresh details, rename, pin, alerts, remove).
class _AccountCard extends StatefulWidget {
  const _AccountCard({required this.account});
  final RiotAccount account;
  @override
  State<_AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends State<_AccountCard> {
  @override
  void initState() {
    super.initState();
    AccountCards.instance.load().then((_) {
      if (!mounted) return;
      final s = AppScope.of(context);
      final a = widget.account;
      final c = AccountCards.instance.of(a.puuid);
      s.content.ensureRanks();
      // Read once a day; the button refreshes on demand.
      if (c.at == null || DateTime.now().difference(c.at!) > const Duration(hours: 24)) AccountCards.instance.refresh(s.riot.client, a);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.riot;
    final a = widget.account;
    final c = AccountCards.instance.of(a.puuid);
    final st = riotAccountState(s, a);
    final current = a.puuid == r.active?.puuid && s.data.profileId == a.puuid;
    final rank = c.tier == null ? null : s.content.rank(c.tier!);
    final busy = AccountCards.instance.busy(a.puuid);
    return Panel(
      accent: current ? VColors.red : null,
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Banner: the player card's wide art behind the name.
        SizedBox(
          height: 96,
          child: Stack(fit: StackFit.expand, children: [
            if (c.wideArt.isNotEmpty)
              webImage(c.wideArt, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: VColors.panel2))
            else
              const ColoredBox(color: VColors.panel2),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [VColor(0xEE0F1923), VColor(0x660F1923)]))),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
              child: Row(children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(border: Border.all(color: current ? VColors.red : VColors.lineHi, width: 2), color: VColors.panel),
                  child: c.smallArt.isEmpty
                      ? const Icon(Icons.person, color: VColors.muted, size: 36)
                      : webImage(c.smallArt, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.person, color: VColors.muted)),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (c.pinned) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.push_pin, size: 14, color: VColors.gold)),
                    Flexible(child: Text(c.nick.isNotEmpty ? c.nick : a.riotId, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(22, weight: FontWeight.w900))),
                  ]),
                  if (c.nick.isNotEmpty) Text(a.riotId, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(10, color: VColors.text)),
                  Text('${a.region.toUpperCase()} server${current ? ' · active profile' : ''}', style: VText.m(10)),
                ])),
                PopupMenuButton<String>(
                  tooltip: 'Account options',
                  onSelected: (v) async {
                    switch (v) {
                      case 'rename':
                        final name = await askText(context, title: 'Nickname', initial: c.nick, hint: 'Shown on this card, e.g. Main or Smurf (empty = Riot ID)');
                        if (name != null) AccountCards.instance.update(a.puuid, (x) => x.copyWith(nick: name.trim()));
                      case 'pin':
                        // Moves the account to the top of your order (everywhere).
                        final i = r.accounts.indexWhere((x) => x.puuid == a.puuid);
                        if (i > 0) await r.reorder(i, 0);
                      case 'alerts':
                        openAlertSettings(context, a.puuid);
                      case 'relogin':
                        // 27.2.3: a fresh Riot sign-in for this account, any time.
                        showAppToast('Sign in as ${a.riotId} on Riot\'s page.');
                        await riotSignIn(context, newAccount: true);
                      case 'refresh':
                        final e = await AccountCards.instance.refresh(r.client, a);
                        if (context.mounted) toast(context, e ?? 'Details updated');
                      case 'remove':
                        if (await confirm(context, title: 'Remove ${a.riotId}?', ok: 'Remove', danger: true,
                            message: 'Signs this account out on this device and forgets its Riot session. Your VALOWISH data stays.')) {
                          r.remove(a.puuid);
                        }
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'rename', child: ListTile(dense: true, leading: Icon(Icons.edit_outlined), title: Text('Rename'))),
                    PopupMenuItem(value: 'pin', child: ListTile(dense: true, leading: Icon(Icons.vertical_align_top), title: Text('Move to top'))),
                    const PopupMenuItem(value: 'alerts', child: ListTile(dense: true, leading: Icon(Icons.notifications_outlined), title: Text('Alert settings'))),
                    const PopupMenuItem(value: 'relogin', child: ListTile(dense: true, leading: Icon(Icons.login), title: Text('Sign in again'))),
                    const PopupMenuItem(value: 'refresh', child: ListTile(dense: true, leading: Icon(Icons.refresh), title: Text('Refresh level and rank'))),
                    const PopupMenuItem(value: 'remove', child: ListTile(dense: true, leading: Icon(Icons.delete_outline, color: VColors.red), title: Text('Remove from this device'))),
                  ],
                ),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: _Fact(label: 'Level', child: Text(c.level == null ? '—' : '${c.level}', style: VText.d(20, weight: FontWeight.w900)))),
              Expanded(
                child: _Fact(
                  label: 'Rank',
                  child: Row(children: [
                    if (rank != null && rank.icon.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 6), child: webImage(rank.icon, width: 22, height: 22)),
                    Flexible(child: Text(rank?.name ?? (c.tier == null ? '—' : 'Unranked'), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: VText.d(16, color: rank == null ? VColors.text : Color(rank.color), weight: FontWeight.w800))),
                  ]),
                ),
              ),
              Expanded(child: _Fact(label: 'Server', child: Text(a.region.toUpperCase(), style: VText.d(20, weight: FontWeight.w900)))),
              if (busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Icon(st.color == VColors.green ? Icons.verified_user : Icons.info_outline, color: st.color, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(st.status, style: VText.d(16, color: st.color, weight: FontWeight.w800))),
            ]),
            const SizedBox(height: 2),
            Muted(st.detail, size: 12),
            if (current && r.error != null && !a.needsSignIn) ...[
              const SizedBox(height: 6),
              Text(r.error!, style: VText.b(12, color: const VColor(0xFFFF7B84))),
            ],
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (st.action != null) FilledButton(onPressed: r.busy ? null : () => riotSignIn(context), child: Text(st.action!)),
              if (!current) OutlinedButton(onPressed: () => activateProfile(s, a.puuid), child: const Text('Use this account')),
              if (current && !a.needsSignIn)
                OutlinedButton.icon(
                  onPressed: r.busy
                      ? null
                      : () async {
                          final e = await r.loadStore(s.data, s.catalog);
                          if (context.mounted) toast(context, e ?? 'Store reloaded');
                        },
                  icon: r.busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh, size: 18),
                  label: const Text('Reload store'),
                ),
              OutlinedButton.icon(onPressed: () => openAlertSettings(context, a.puuid), icon: const Icon(Icons.notifications_outlined, size: 18), label: const Text('Alerts')),
              // 27.3: sign in to this account again, any time.
              OutlinedButton.icon(
                onPressed: () async {
                  showAppToast('Sign in as ${a.riotId} on Riot\'s page.');
                  await riotSignIn(context, newAccount: true);
                },
                icon: const Icon(Icons.login, size: 18),
                label: const Text('Sign in again'),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.child});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: VText.m(9)), child]);
}

/// Tips to stay signed in longer, with Don't show again.
class SignInTips extends StatefulWidget {
  const SignInTips({super.key});
  @override
  State<SignInTips> createState() => _SignInTipsState();
}

class _SignInTipsState extends State<SignInTips> {
  bool? hidden;
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => hidden = p.getBool('valowish_signin_tips_hidden') ?? false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (hidden != false) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        accent: VColors.gold,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.tips_and_updates_outlined, color: VColors.gold),
            const SizedBox(width: 8),
            Expanded(child: Text('Stay signed in longer', style: VText.d(18, weight: FontWeight.w900))),
          ]),
          const SizedBox(height: 8),
          for (final t in const [
            'Tick "Keep me signed in" on Riot\'s sign-in page. VALOWISH then renews your login by itself for weeks.',
            'On a personal device, let Riot remember it so you skip the 2-step code next time.',
            'Signing out of Riot on the website or changing your password ends every session, VALOWISH\'s included: just sign in again.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(top: 5), child: Icon(Icons.circle, size: 6, color: VColors.gold)),
                const SizedBox(width: 8),
                Expanded(child: Text(t, style: VText.b(12))),
              ]),
            ),
          Wrap(spacing: 8, children: [
            TextButton(
              onPressed: () async {
                (await SharedPreferences.getInstance()).setBool('valowish_signin_tips_hidden', true);
                if (mounted) setState(() => hidden = true);
              },
              child: const Text('Don\'t show again'),
            ),
            TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountSafetyScreen())), child: const Text('Is my account safe?')),
          ]),
        ]),
      ),
    );
  }
}

/// What VALOWISH can and can't do with your Riot sign-in.
class AccountSafetyScreen extends StatelessWidget {
  const AccountSafetyScreen({super.key});
  @override
  Widget build(BuildContext context) {
    Widget part(String title, IconData icon, Color color, List<String> lines) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Panel(
            accent: color,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Icon(icon, color: color), const SizedBox(width: 8), Expanded(child: Text(title, style: VText.d(18, weight: FontWeight.w900)))]),
              const SizedBox(height: 8),
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.only(top: 5), child: Icon(Icons.circle, size: 6, color: color)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(l, style: VText.b(13))),
                  ]),
                ),
            ]),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Is my account safe?')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
            part('YOUR PASSWORD', Icons.password, VColors.green, const [
              'You type it on Riot\'s own sign-in page (auth.riotgames.com). VALOWISH never sees it and never stores it.',
              'What VALOWISH keeps is the sign-in token Riot gives back, the same kind the game client uses.',
            ]),
            part('WHERE IT\'S KEPT', Icons.phone_android, VColors.green, const [
              'Only on this device. Your Riot sign-in is never sent to the VALOWISH cloud or to anyone else.',
              'Removing the account here deletes it from this device. Signing out on Riot\'s website or changing your password ends it everywhere.',
            ]),
            part('WHAT VALOWISH CAN DO', Icons.check_circle_outline, VColors.green, const [
              'Read your store, Night Market, accessories and bundles, your wallet, your owned skins, rank, matches and Battle Pass.',
              'Equip a loadout preset and back up or restore your in-game settings, only when you tap the button.',
            ]),
            part('WHAT IT CAN\'T DO', Icons.block, VColors.red, const [
              'Buy anything or spend your VP: purchases happen in the game only.',
              'Change your password, email, Riot ID or security settings, or see your payment details.',
              'Play, chat or queue for you.',
            ]),
            part('THE FINE PRINT', Icons.info_outline, VColors.gold, const [
              'VALOWISH uses Riot\'s unofficial game endpoints, like other VALORANT companion apps. It isn\'t endorsed by Riot Games.',
              'Use 2-step verification on your Riot account: it keeps your account safe whatever apps you use.',
            ]),
          ]),
        ),
      ),
    );
  }
}
