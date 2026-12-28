// Riot's login page inside the app, and what keeps you signed in: the
// embedded browser holds Riot's sign-in cookies (ssid), which VALOWISH reads
// once after you sign in and keeps on this device, so it can renew the
// hour-long token itself, like Riot's own client does.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import 'riot_client.dart';

/// Platforms with an embedded browser for Riot's login (Linux and the web use your browser).
bool get riotWebViewSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS || Platform.isWindows);

final WebUri _authUri = WebUri('https://auth.riotgames.com');

WebViewEnvironment? _env;
bool _envTried = false;

/// Windows: the embedded browser (WebView2) needs a folder it can write to.
/// Installed apps live in Program Files, where it can't, which left the login
/// page black and loading forever. VALOWISH gives it a folder in its own data.
Future<WebViewEnvironment?> riotWebEnvironment() async {
  if (kIsWeb || !Platform.isWindows) return null;
  if (_envTried) return _env;
  _envTried = true;
  try {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}webview');
    await dir.create(recursive: true);
    _env = await WebViewEnvironment.create(settings: WebViewEnvironmentSettings(userDataFolder: dir.path));
  } catch (e) {
    debugPrint('WebView2 environment unavailable: $e');
    _env = null;
  }
  return _env;
}

/// False on Windows PCs without Microsoft Edge WebView2 (then sign-in uses the browser).
Future<bool> riotWebViewAvailable() async {
  if (!riotWebViewSupported) return false;
  if (!Platform.isWindows) return true;
  try {
    return await WebViewEnvironment.getAvailableVersion() != null;
  } catch (_) {
    return false;
  }
}

Future<CookieManager> _cookies() async => CookieManager.instance(webViewEnvironment: await riotWebEnvironment());

/// Riot's sign-in cookies from the embedded browser, as a Cookie header ('' if none).
Future<String> readRiotCookies() async {
  if (!riotWebViewSupported) return '';
  try {
    final list = await (await _cookies()).getCookies(url: _authUri);
    final m = <String, String>{};
    for (final c in list) {
      final v = c.value;
      if (c.name.isNotEmpty && v != null && '$v'.isNotEmpty) m[c.name] = '$v';
    }
    return RiotCookies.join(m);
  } catch (_) {
    return '';
  }
}

/// Forgets every sign-in in the embedded browser (to add a different account).
Future<void> clearRiotCookies() async {
  if (!riotWebViewSupported) return;
  try {
    await (await _cookies()).deleteAllCookies();
  } catch (_) {}
}

/// Puts one account's sign-in cookies back in the embedded browser.
Future<void> setRiotCookies(String jar) async {
  if (!riotWebViewSupported || jar.isEmpty) return;
  final cm = await _cookies();
  for (final e in RiotCookies.parse(jar).entries) {
    try {
      await cm.setCookie(url: _authUri, name: e.key, value: e.value, path: '/', isSecure: true, isHttpOnly: true);
    } catch (_) {}
  }
}

/// True when [url] is Riot sending you back with a login in it.
bool isRiotRedirect(String url) => url.contains('playvalorant.com') && url.contains('access_token=');

/// Renews a login in a hidden copy of Riot's login page, using that account's
/// cookies. Riot signs you straight in and redirects with a new token.
Future<({String url, String cookies})?> webReauth(String cookies) async {
  // Not on Windows: a hidden WebView2 there can bring the whole app down.
  if (!riotWebViewSupported || cookies.isEmpty || Platform.isWindows) return null;
  final done = Completer<String?>();
  void check(WebUri? u) {
    final s = u?.toString() ?? '';
    if (!done.isCompleted && isRiotRedirect(s)) done.complete(s);
  }

  HeadlessInAppWebView? view;
  try {
    await setRiotCookies(cookies);
    view = HeadlessInAppWebView(
      webViewEnvironment: await riotWebEnvironment(),
      initialUrlRequest: URLRequest(url: WebUri(kRiotLoginUrl)),
      initialSettings: InAppWebViewSettings(useShouldOverrideUrlLoading: true, javaScriptEnabled: true, useOnRenderProcessGone: true),
      // 38.0: Android ends the whole app when a page's process dies and nobody answers this.
      onRenderProcessGone: (c, _) {
        if (!done.isCompleted) done.complete(null);
      },
      shouldOverrideUrlLoading: (c, action) async {
        check(action.request.url);
        return done.isCompleted ? NavigationActionPolicy.CANCEL : NavigationActionPolicy.ALLOW;
      },
      onLoadStart: (c, u) => check(u),
      onUpdateVisitedHistory: (c, u, _) => check(u),
      onLoadStop: (c, u) {
        check(u);
        // Riot showed its login form instead: this session is over.
        final s = u?.toString() ?? '';
        if (!done.isCompleted && s.contains('authenticate.riotgames.com')) done.complete(null);
      },
    );
    await view.run();
    final url = await done.future.timeout(const Duration(seconds: 25), onTimeout: () => null);
    if (url == null) return null;
    return (url: url, cookies: await readRiotCookies());
  } catch (_) {
    return null;
  } finally {
    try {
      await view?.dispose();
    } catch (_) {}
  }
}
