// VALOWISH 10.0: Discord status on phones, with Discord's official Social SDK.
//
// Link your Discord account once (Discord's own sign-in, through the Discord app
// when it's installed). VALOWISH then publishes the same status the computer apps
// show: "Playing VALOWISH" while you use the app, "Playing VALORANT" with map, mode,
// lobby / queue / agent select / score, agent or rank and party while your game is
// open, for the Riot account selected in VALOWISH. On Android it keeps going from
// the background service when the app is closed.
//
// The SDK is reached through dart:ffi (its C interface, cdiscord.h). Its callbacks
// run on this isolate when Discord_RunCallbacks is called, so plain isolate-local
// callables are enough. Builds without the SDK (no key) simply say it's missing.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext, VoidCallback;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/game_content.dart';
import '../riot/riot_accounts.dart';
import 'discord_handoff.dart';
import 'discord_rpc.dart';

final class DString extends Struct {
  external Pointer<Uint8> ptr;
  @Size()
  external int size;
}

typedef _StatusCbN = Void Function(Int32 status, Int32 error, Int32 detail, Pointer<Void> ud);
typedef _ResultCbN = Void Function(Pointer<Void> result, Pointer<Void> ud);
typedef _AuthCbN = Void Function(Pointer<Void> result, DString code, DString redirectUri, Pointer<Void> ud);
typedef _TokenCbN = Void Function(Pointer<Void> result, DString access, DString refresh, Int32 type, Int32 expiresIn, DString scopes, Pointer<Void> ud);

typedef _V1 = Void Function(Pointer<Void>);
typedef _D1 = void Function(Pointer<Void>);
typedef _VS = Void Function(Pointer<Void>, DString);
typedef _DS = void Function(Pointer<Void>, DString);
typedef _VPS = Void Function(Pointer<Void>, Pointer<DString>);
typedef _DPS = void Function(Pointer<Void>, Pointer<DString>);
typedef _VPP = Void Function(Pointer<Void>, Pointer<Void>);
typedef _DPP = void Function(Pointer<Void>, Pointer<Void>);
typedef _VI = Void Function(Pointer<Void>, Int32);
typedef _DI = void Function(Pointer<Void>, int);
typedef _VU = Void Function(Pointer<Void>, Uint64);
typedef _DU = void Function(Pointer<Void>, int);

/// The C functions VALOWISH uses.
class _Sdk {
  _Sdk(DynamicLibrary l)
      : runCallbacks = l.lookupFunction<Void Function(), void Function()>('Discord_RunCallbacks'),
        free = l.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('Discord_Free'),
        clientInit = l.lookupFunction<_V1, _D1>('Discord_Client_Init'),
        setAppId = l.lookupFunction<_VU, _DU>('Discord_Client_SetApplicationId'),
        setStatusCb = l.lookupFunction<Void Function(Pointer<Void>, Pointer<NativeFunction<_StatusCbN>>, Pointer<Void>, Pointer<Void>),
            void Function(Pointer<Void>, Pointer<NativeFunction<_StatusCbN>>, Pointer<Void>, Pointer<Void>)>('Discord_Client_SetStatusChangedCallback'),
        getStatus = l.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>('Discord_Client_GetStatus'),
        connect = l.lookupFunction<_V1, _D1>('Discord_Client_Connect'),
        disconnect = l.lookupFunction<_V1, _D1>('Discord_Client_Disconnect'),
        defaultScopes = l.lookupFunction<Void Function(Pointer<DString>), void Function(Pointer<DString>)>('Discord_Client_GetDefaultPresenceScopes'),
        createVerifier = l.lookupFunction<_VPP, _DPP>('Discord_Client_CreateAuthorizationCodeVerifier'),
        verifierChallenge = l.lookupFunction<_VPP, _DPP>('Discord_AuthorizationCodeVerifier_Challenge'),
        verifierString = l.lookupFunction<_VPS, _DPS>('Discord_AuthorizationCodeVerifier_Verifier'),
        verifierDrop = l.lookupFunction<_V1, _D1>('Discord_AuthorizationCodeVerifier_Drop'),
        challengeDrop = l.lookupFunction<_V1, _D1>('Discord_AuthorizationCodeChallenge_Drop'),
        argsInit = l.lookupFunction<_V1, _D1>('Discord_AuthorizationArgs_Init'),
        argsDrop = l.lookupFunction<_V1, _D1>('Discord_AuthorizationArgs_Drop'),
        argsClientId = l.lookupFunction<_VU, _DU>('Discord_AuthorizationArgs_SetClientId'),
        argsScopes = l.lookupFunction<_VS, _DS>('Discord_AuthorizationArgs_SetScopes'),
        argsChallenge = l.lookupFunction<_VPP, _DPP>('Discord_AuthorizationArgs_SetCodeChallenge'),
        authorize = l.lookupFunction<Void Function(Pointer<Void>, Pointer<Void>, Pointer<NativeFunction<_AuthCbN>>, Pointer<Void>, Pointer<Void>),
            void Function(Pointer<Void>, Pointer<Void>, Pointer<NativeFunction<_AuthCbN>>, Pointer<Void>, Pointer<Void>)>('Discord_Client_Authorize'),
        getToken = l.lookupFunction<
            Void Function(Pointer<Void>, Uint64, DString, DString, DString, Pointer<NativeFunction<_TokenCbN>>, Pointer<Void>, Pointer<Void>),
            void Function(Pointer<Void>, int, DString, DString, DString, Pointer<NativeFunction<_TokenCbN>>, Pointer<Void>, Pointer<Void>)>('Discord_Client_GetToken'),
        refreshToken = l.lookupFunction<Void Function(Pointer<Void>, Uint64, DString, Pointer<NativeFunction<_TokenCbN>>, Pointer<Void>, Pointer<Void>),
            void Function(Pointer<Void>, int, DString, Pointer<NativeFunction<_TokenCbN>>, Pointer<Void>, Pointer<Void>)>('Discord_Client_RefreshToken'),
        updateToken = l.lookupFunction<Void Function(Pointer<Void>, Int32, DString, Pointer<NativeFunction<_ResultCbN>>, Pointer<Void>, Pointer<Void>),
            void Function(Pointer<Void>, int, DString, Pointer<NativeFunction<_ResultCbN>>, Pointer<Void>, Pointer<Void>)>('Discord_Client_UpdateToken'),
        resultOk = l.lookupFunction<Bool Function(Pointer<Void>), bool Function(Pointer<Void>)>('Discord_ClientResult_Successful'),
        resultError = l.lookupFunction<_VPS, _DPS>('Discord_ClientResult_Error'),
        currentUser = l.lookupFunction<Bool Function(Pointer<Void>, Pointer<Void>), bool Function(Pointer<Void>, Pointer<Void>)>('Discord_Client_GetCurrentUserV2'),
        userDisplayName = l.lookupFunction<_VPS, _DPS>('Discord_UserHandle_DisplayName'),
        userDrop = l.lookupFunction<_V1, _D1>('Discord_UserHandle_Drop'),
        activityInit = l.lookupFunction<_V1, _D1>('Discord_Activity_Init'),
        activityDrop = l.lookupFunction<_V1, _D1>('Discord_Activity_Drop'),
        activityName = l.lookupFunction<_VS, _DS>('Discord_Activity_SetName'),
        activityType = l.lookupFunction<_VI, _DI>('Discord_Activity_SetType'),
        activityDetails = l.lookupFunction<_VPS, _DPS>('Discord_Activity_SetDetails'),
        activityState = l.lookupFunction<_VPS, _DPS>('Discord_Activity_SetState'),
        activityAssets = l.lookupFunction<_VPP, _DPP>('Discord_Activity_SetAssets'),
        activityTimestamps = l.lookupFunction<_VPP, _DPP>('Discord_Activity_SetTimestamps'),
        activityParty = l.lookupFunction<_VPP, _DPP>('Discord_Activity_SetParty'),
        activityAddButton = l.lookupFunction<_VPP, _DPP>('Discord_Activity_AddButton'),
        assetsInit = l.lookupFunction<_V1, _D1>('Discord_ActivityAssets_Init'),
        assetsDrop = l.lookupFunction<_V1, _D1>('Discord_ActivityAssets_Drop'),
        largeImage = l.lookupFunction<_VPS, _DPS>('Discord_ActivityAssets_SetLargeImage'),
        largeText = l.lookupFunction<_VPS, _DPS>('Discord_ActivityAssets_SetLargeText'),
        smallImage = l.lookupFunction<_VPS, _DPS>('Discord_ActivityAssets_SetSmallImage'),
        smallText = l.lookupFunction<_VPS, _DPS>('Discord_ActivityAssets_SetSmallText'),
        timesInit = l.lookupFunction<_V1, _D1>('Discord_ActivityTimestamps_Init'),
        timesDrop = l.lookupFunction<_V1, _D1>('Discord_ActivityTimestamps_Drop'),
        timesStart = l.lookupFunction<_VU, _DU>('Discord_ActivityTimestamps_SetStart'),
        partyInit = l.lookupFunction<_V1, _D1>('Discord_ActivityParty_Init'),
        partyDrop = l.lookupFunction<_V1, _D1>('Discord_ActivityParty_Drop'),
        partyId = l.lookupFunction<_VS, _DS>('Discord_ActivityParty_SetId'),
        partySize = l.lookupFunction<_VI, _DI>('Discord_ActivityParty_SetCurrentSize'),
        partyMax = l.lookupFunction<_VI, _DI>('Discord_ActivityParty_SetMaxSize'),
        buttonInit = l.lookupFunction<_V1, _D1>('Discord_ActivityButton_Init'),
        buttonDrop = l.lookupFunction<_V1, _D1>('Discord_ActivityButton_Drop'),
        buttonLabel = l.lookupFunction<_VS, _DS>('Discord_ActivityButton_SetLabel'),
        buttonUrl = l.lookupFunction<_VS, _DS>('Discord_ActivityButton_SetUrl'),
        updatePresence = l.lookupFunction<Void Function(Pointer<Void>, Pointer<Void>, Pointer<NativeFunction<_ResultCbN>>, Pointer<Void>, Pointer<Void>),
            void Function(Pointer<Void>, Pointer<Void>, Pointer<NativeFunction<_ResultCbN>>, Pointer<Void>, Pointer<Void>)>('Discord_Client_UpdateRichPresence'),
        clearPresence = l.lookupFunction<_V1, _D1>('Discord_Client_ClearRichPresence');

  final void Function() runCallbacks;
  final void Function(Pointer<Void>) free;
  final _D1 clientInit, connect, disconnect, verifierDrop, challengeDrop, argsInit, argsDrop, userDrop, activityInit, activityDrop, assetsInit, assetsDrop,
      timesInit, timesDrop, partyInit, partyDrop, buttonInit, buttonDrop, clearPresence;
  final _DU setAppId, argsClientId, timesStart;
  final void Function(Pointer<Void>, Pointer<NativeFunction<_StatusCbN>>, Pointer<Void>, Pointer<Void>) setStatusCb;
  final int Function(Pointer<Void>) getStatus;
  final void Function(Pointer<DString>) defaultScopes;
  final _DPP createVerifier, verifierChallenge, argsChallenge, activityAssets, activityTimestamps, activityParty, activityAddButton;
  final _DPS verifierString, resultError, userDisplayName, activityDetails, activityState, largeImage, largeText, smallImage, smallText;
  final _DS argsScopes, activityName, partyId, buttonLabel, buttonUrl;
  final _DI activityType, partySize, partyMax;
  final void Function(Pointer<Void>, Pointer<Void>, Pointer<NativeFunction<_AuthCbN>>, Pointer<Void>, Pointer<Void>) authorize;
  final void Function(Pointer<Void>, int, DString, DString, DString, Pointer<NativeFunction<_TokenCbN>>, Pointer<Void>, Pointer<Void>) getToken;
  final void Function(Pointer<Void>, int, DString, Pointer<NativeFunction<_TokenCbN>>, Pointer<Void>, Pointer<Void>) refreshToken;
  final void Function(Pointer<Void>, int, DString, Pointer<NativeFunction<_ResultCbN>>, Pointer<Void>, Pointer<Void>) updateToken;
  final bool Function(Pointer<Void>) resultOk;
  final bool Function(Pointer<Void>, Pointer<Void>) currentUser;
  final void Function(Pointer<Void>, Pointer<Void>, Pointer<NativeFunction<_ResultCbN>>, Pointer<Void>, Pointer<Void>) updatePresence;

  static _Sdk? load() {
    if (kIsWeb) return null;
    final names = Platform.isAndroid
        ? ['libdiscord_partner_sdk.so']
        : Platform.isIOS
            ? ['discord_partner_sdk.framework/discord_partner_sdk', '@rpath/discord_partner_sdk.framework/discord_partner_sdk']
            : const <String>[];
    for (final n in names) {
      try {
        return _Sdk(DynamicLibrary.open(n));
      } catch (_) {}
    }
    if (Platform.isIOS) {
      try {
        return _Sdk(DynamicLibrary.process());
      } catch (_) {}
    }
    return null;
  }
}

/// A Discord_String the SDK reads (we own the bytes until freed).
class _Str {
  _Str(String s) {
    final b = utf8.encode(s);
    bytes = calloc<Uint8>(b.isEmpty ? 1 : b.length);
    bytes.asTypedList(b.isEmpty ? 1 : b.length).setRange(0, b.length, b);
    p = calloc<DString>();
    p.ref
      ..ptr = bytes
      ..size = b.length;
  }
  late final Pointer<Uint8> bytes;
  late final Pointer<DString> p;
  DString get v => p.ref;
  void free() {
    calloc.free(bytes);
    calloc.free(p);
  }
}

String _read(DString s) {
  if (s.ptr == nullptr || s.size == 0) return '';
  try {
    return utf8.decode(s.ptr.asTypedList(s.size), allowMalformed: true);
  } catch (_) {
    return '';
  }
}

class DiscordMobile extends ChangeNotifier {
  DiscordMobile._();
  static final DiscordMobile instance = DiscordMobile._();

  static const _kRefresh = 'discord.mobile.refresh', _kUser = 'discord.mobile.user';
  static final int _appId = int.parse(kDiscordValowishApp);

  _Sdk? _sdk;
  bool _tried = false;
  Pointer<Void> _client = nullptr;
  Timer? _pump, _tick;
  bool presenceHere = false, _busy = false, _connecting = false;
  String _lastSig = '';
  RiotAccounts? _riot;

  bool linked = false;
  String user = '';
  String status = 'Not linked';

  /// What the isolate that publishes (Android's background service) last reported.
  static const _kState = 'discord.mobile.state';
  Timer? _watch;

  @override
  void notifyListeners() {
    super.notifyListeners();
    if (presenceHere) unawaited(_share());
  }

  Future<void> _share() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kState, jsonEncode({'linked': linked, 'expired': expired, 'user': user, 'status': status, 'at': DateTime.now().millisecondsSinceEpoch}));
    } catch (_) {}
  }

  /// The app shows the background service's Discord link while the service publishes.
  void watchService() {
    _watch ??= Timer.periodic(const Duration(seconds: 2), (_) => _readShared());
    unawaited(_readShared());
  }

  void stopWatching() {
    _watch?.cancel();
    _watch = null;
  }

  Future<void> _readShared() async {
    if (presenceHere || _linking) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final raw = p.getString(_kState);
      final hasLink = (p.getString(_kRefresh) ?? '').isNotEmpty;
      var l = false, u = p.getString(_kUser) ?? '', st = hasLink ? 'Starting in the background…' : 'Not linked';
      if (raw != null) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        final fresh = DateTime.now().millisecondsSinceEpoch - ((m['at'] as num?)?.toInt() ?? 0) < 20000;
        if (fresh) {
          l = m['linked'] == true;
          expired = m['expired'] == true;
          u = (m['user'] as String?)?.isNotEmpty == true ? m['user'] as String : u;
          st = m['status'] as String? ?? st;
        }
      }
      if (!hasLink && !l) st = 'Not linked';
      if (l != linked || u != user || st != status) {
        linked = l;
        user = u;
        status = st;
        super.notifyListeners();
      }
    } catch (_) {}
  }

  bool _linking = false;

  /// The saved link stopped working: link Discord again.
  bool expired = false;
  bool _usingSaved = false;

  /// Android keeps the status going from the background service.
  bool get androidBackground => !kIsWeb && Platform.isAndroid;

  /// Whether this build has the Discord SDK for this phone.
  bool get available {
    if (_appOnAndroid) return _probe ??= _Sdk.load() != null;
    _ensure();
    return _sdk != null;
  }

  bool? _probe;

  /// 11.0.2: true in Android's background service. On Android only the service talks to
  /// Discord (one connection per phone): it links, connects and shows your status, and
  /// keeps running while you're in Discord's app. The app screen shows what it reports.
  static bool serviceSide = false;
  bool get _appOnAndroid => !kIsWeb && Platform.isAndroid && !serviceSide;

  /// The app asks the background service to link (Android).
  Future<void> Function()? onLinkRequest;

  // Kept alive for as long as the SDK may call them.
  NativeCallable<_StatusCbN>? _statusCb;
  NativeCallable<_AuthCbN>? _authCb;
  NativeCallable<_TokenCbN>? _tokenCb;
  NativeCallable<_ResultCbN>? _updateTokenCb, _presenceCb;
  Completer<(String, String)>? _authDone;
  Completer<(String, String, int, int)>? _tokenDone;
  Completer<bool>? _updateDone;

  void _ensure() {
    if (_tried) return;
    _tried = true;
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    _sdk = _Sdk.load();
    if (_sdk == null) {
      status = 'This build has no Discord SDK.';
      return;
    }
    status = 'Not linked';
    _client = calloc<Pointer<Void>>().cast();
    _sdk!.clientInit(_client);
    _sdk!.setAppId(_client, _appId);
    _statusCb = NativeCallable<_StatusCbN>.isolateLocal(_onStatus);
    _sdk!.setStatusCb(_client, _statusCb!.nativeFunction, nullptr, nullptr);
    _authCb = NativeCallable<_AuthCbN>.isolateLocal(_onAuth);
    _tokenCb = NativeCallable<_TokenCbN>.isolateLocal(_onToken);
    _updateTokenCb = NativeCallable<_ResultCbN>.isolateLocal(_onUpdateToken);
    _presenceCb = NativeCallable<_ResultCbN>.isolateLocal(_onPresence);
    _startPump();
  }

  /// Discord's callbacks run when we ask for them, ten times a second.
  void _startPump() {
    // 31.0: four times a second from the background service (lighter on phones).
    _pump ??= Timer.periodic(Duration(milliseconds: serviceSide ? 250 : 100), (_) {
      try {
        _sdk?.runCallbacks();
      } catch (_) {}
    });
  }

  String _error(Pointer<Void> result) {
    final s = calloc<DString>();
    try {
      _sdk!.resultError(result, s);
      final t = _read(s.ref);
      if (s.ref.ptr != nullptr) _sdk!.free(s.ref.ptr.cast());
      return t;
    } finally {
      calloc.free(s);
    }
  }

  void _onStatus(int st, int error, int detail, Pointer<Void> ud) {
    // 0 disconnected, 1 connecting, 2 connected, 3 ready, 4 reconnecting, 5 disconnecting, 6 waiting
    if (st == 3) {
      linked = true;
      expired = false;
      _usingSaved = false;
      _connecting = false;
      final u = calloc<Pointer<Void>>().cast<Void>();
      try {
        if (_sdk!.currentUser(_client, u)) {
          final s = calloc<DString>();
          _sdk!.userDisplayName(u, s);
          user = _read(s.ref);
          if (s.ref.ptr != nullptr) _sdk!.free(s.ref.ptr.cast());
          calloc.free(s);
          _sdk!.userDrop(u);
          SharedPreferences.getInstance().then((p) => p.setString(_kUser, user));
        }
      } catch (_) {}
      calloc.free(u);
      status = 'Connected';
      _lastSig = '';
      unawaited(update());
    } else if (st == 0 && error != 0 && _usingSaved) {
      // Discord refused the saved access token: forget it and refresh instead.
      _usingSaved = false;
      _connecting = false;
      SharedPreferences.getInstance().then((p) async {
        await p.remove(_kAccess);
        await resume();
      });
      return;
    } else if (st == 0) {
      _connecting = false;
      status = error == 0 ? 'Disconnected' : 'Disconnected (error $error)';
    } else if (st == 1 || st == 4) {
      status = 'Connecting…';
    }
    notifyListeners();
  }

  void _onAuth(Pointer<Void> result, DString code, DString redirect, Pointer<Void> ud) {
    final c = _authDone;
    _authDone = null;
    if (c == null || c.isCompleted) return;
    if (!_sdk!.resultOk(result)) {
      c.completeError(_error(result));
      return;
    }
    c.complete((_read(code), _read(redirect)));
  }

  void _onToken(Pointer<Void> result, DString access, DString refresh, int type, int expiresIn, DString scopes, Pointer<Void> ud) {
    final c = _tokenDone;
    _tokenDone = null;
    if (c == null || c.isCompleted) return;
    if (!_sdk!.resultOk(result)) {
      c.completeError(_error(result));
      return;
    }
    c.complete((_read(access), _read(refresh), type, expiresIn));
  }

  void _onUpdateToken(Pointer<Void> result, Pointer<Void> ud) {
    final c = _updateDone;
    _updateDone = null;
    if (c != null && !c.isCompleted) c.complete(_sdk!.resultOk(result));
  }

  void _onPresence(Pointer<Void> result, Pointer<Void> ud) {
    if (!_sdk!.resultOk(result)) {
      status = 'Discord didn\'t take the status: ${_error(result)}';
      _lastSig = '';
      notifyListeners();
    }
  }

  /// Gives the token to the SDK and connects.
  Future<bool> _useToken(String access, int type) async {
    final t = _Str(access);
    _updateDone = Completer<bool>();
    _sdk!.updateToken(_client, type, t.v, _updateTokenCb!.nativeFunction, nullptr, nullptr);
    t.free();
    final ok = await _updateDone!.future.timeout(const Duration(seconds: 20), onTimeout: () => false);
    if (!ok) return false;
    _connecting = true;
    _sdk!.connect(_client);
    return true;
  }

  static const _kAccess = 'discord.mobile.access';

  /// 11.0.1: keeps the refresh token and the access token (valid about a week), so
  /// starting VALOWISH reuses the access token instead of refreshing every time.
  /// Discord replaces the refresh token on every refresh, so two refreshes at once
  /// (the app and Android's background service) used to break the link.
  Future<void> _saveRefresh(String refresh, {String access = '', int type = 0, int expiresIn = 0}) async {
    final p = await SharedPreferences.getInstance();
    if (refresh.isEmpty) {
      await p.remove(_kRefresh);
      await p.remove(_kAccess);
    } else {
      await p.setString(_kRefresh, refresh);
      if (access.isNotEmpty) {
        final until = DateTime.now().add(Duration(seconds: expiresIn > 0 ? expiresIn : 86400)).millisecondsSinceEpoch;
        await p.setString(_kAccess, jsonEncode({'t': access, 'type': type, 'until': until}));
      }
    }
  }

  /// The saved access token if it's good for at least another hour.
  (String, int)? _savedAccess(SharedPreferences p) {
    try {
      final j = jsonDecode(p.getString(_kAccess) ?? '') as Map;
      if (((j['until'] as num?) ?? 0) - DateTime.now().millisecondsSinceEpoch < 3600000) return null;
      return ('${j['t']}', (j['type'] as num?)?.toInt() ?? 1);
    } catch (_) {
      return null;
    }
  }

  Future<(String, String, int, int)> _refresh(String refresh) async {
    final r = _Str(refresh);
    _tokenDone = Completer();
    _sdk!.refreshToken(_client, _appId, r.v, _tokenCb!.nativeFunction, nullptr, nullptr);
    r.free();
    return _tokenDone!.future.timeout(const Duration(seconds: 30));
  }

  /// Signs in with the saved link (refresh token), if any.
  Future<void> resume() async {
    if (_appOnAndroid) {
      watchService();
      return;
    }
    _ensure();
    if (_sdk == null || _connecting || linked) return;
    _startPump();
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final refresh = p.getString(_kRefresh) ?? '';
    user = p.getString(_kUser) ?? '';
    if (refresh.isEmpty) {
      status = 'Not linked';
      notifyListeners();
      return;
    }
    status = 'Connecting…';
    notifyListeners();
    // A good access token: no refresh needed (the app and the service can share it).
    final saved = _savedAccess(p);
    _usingSaved = saved != null;
    if (saved != null && await _useToken(saved.$1, saved.$2)) return;
    _usingSaved = false;
    try {
      final (access, newRefresh, type, exp) = await _refresh(refresh);
      await _saveRefresh(newRefresh, access: access, type: type, expiresIn: exp);
      await _useToken(access, type);
    } catch (e) {
      // The other side (app or background service) may have just refreshed: use its tokens.
      await Future.delayed(const Duration(seconds: 2));
      await p.reload();
      final again = _savedAccess(p);
      final other = p.getString(_kRefresh) ?? '';
      if (again != null && await _useToken(again.$1, again.$2)) return;
      if (other.isNotEmpty && other != refresh) {
        try {
          final (access, newRefresh, type, exp) = await _refresh(other);
          await _saveRefresh(newRefresh, access: access, type: type, expiresIn: exp);
          await _useToken(access, type);
          return;
        } catch (_) {}
      }
      expired = true;
      status = 'The Discord link expired. Link Discord again.';
      linked = false;
      notifyListeners();
    }
  }

  /// Links your Discord account (Discord's own sign-in, then back to VALOWISH).
  Future<void> link([BuildContext? context]) async {
    if (_appOnAndroid) {
      status = 'Opening Discord…';
      linked = false;
      super.notifyListeners();
      await onLinkRequest?.call();
      watchService();
      return;
    }
    if (_linking) return;
    _ensure();
    if (_sdk == null) return;
    _startPump();
    _linking = true;
    status = 'Opening Discord…';
    super.notifyListeners();
    final verifier = calloc<Pointer<Void>>().cast<Void>(), challenge = calloc<Pointer<Void>>().cast<Void>(), args = calloc<Pointer<Void>>().cast<Void>();
    final scopes = calloc<DString>(), verStr = calloc<DString>();
    try {
      _sdk!.createVerifier(_client, verifier);
      _sdk!.verifierChallenge(verifier, challenge);
      _sdk!.argsInit(args);
      _sdk!.argsClientId(args, _appId);
      _sdk!.defaultScopes(scopes);
      _sdk!.argsScopes(args, scopes.ref);
      _sdk!.argsChallenge(args, challenge);
      _authDone = Completer();
      _sdk!.authorize(_client, args, _authCb!.nativeFunction, nullptr, nullptr);
      final (code, redirect) = await _authDone!.future.timeout(const Duration(minutes: 5));
      _sdk!.verifierString(verifier, verStr);
      final c = _Str(code), r = _Str(redirect);
      _tokenDone = Completer();
      _sdk!.getToken(_client, _appId, c.v, verStr.ref, r.v, _tokenCb!.nativeFunction, nullptr, nullptr);
      c.free();
      r.free();
      final (access, refresh, type, exp) = await _tokenDone!.future.timeout(const Duration(seconds: 30));
      await _saveRefresh(refresh, access: access, type: type, expiresIn: exp);
      expired = false;
      status = 'Connecting…';
      super.notifyListeners();
      if (presenceHere || serviceSide) {
        if (!await _useToken(access, type)) throw 'Discord didn\'t accept the sign-in';
        onLinked?.call();
      } else {
        // Android's background service publishes: it signs in with the saved link.
        _linking = false;
        status = 'Linked · Starting in the background…';
        super.notifyListeners();
        onLinked?.call();
        watchService();
      }
    } on TimeoutException {
      status = 'Linking timed out. Try again, and come back to VALOWISH after you press Authorize.';
      super.notifyListeners();
    } catch (e) {
      status = 'Linking didn\'t finish${'$e'.isEmpty ? '' : ': $e'}';
      super.notifyListeners();
    } finally {
      _linking = false;
      try {
        if (scopes.ref.ptr != nullptr) _sdk!.free(scopes.ref.ptr.cast());
        if (verStr.ref.ptr != nullptr) _sdk!.free(verStr.ref.ptr.cast());
        _sdk!.argsDrop(args);
        _sdk!.challengeDrop(challenge);
        _sdk!.verifierDrop(verifier);
      } catch (_) {}
      calloc.free(scopes);
      calloc.free(verStr);
      calloc.free(args);
      calloc.free(challenge);
      calloc.free(verifier);
    }
  }

  /// Called after linking (the app tells the background service to pick it up).
  VoidCallback? onLinked;

  Future<void> unlink() async {
    if (_appOnAndroid) {
      final p = await SharedPreferences.getInstance();
      for (final k in [_kRefresh, _kAccess, _kUser, _kState, 'discord.linkRequest']) {
        await p.remove(k);
      }
      linked = false;
      expired = false;
      user = '';
      status = 'Not linked';
      super.notifyListeners();
      return;
    }
    _ensure();
    if (_sdk == null) return;
    try {
      _sdk!.clearPresence(_client);
      _sdk!.disconnect(_client);
    } catch (_) {}
    await _saveRefresh('');
    final p = await SharedPreferences.getInstance();
    await p.remove(_kUser);
    await p.remove(_kState);
    linked = false;
    user = '';
    status = 'Not linked';
    notifyListeners();
  }

  /// This isolate publishes the status (the app, or Android's background service).
  Future<void> start(RiotAccounts riot, GameContent content) async {
    if (_appOnAndroid) {
      watchService();
      return;
    }
    _ensure();
    if (_sdk == null) return;
    _riot = riot;
    presenceHere = true;
    await DiscordRpc.instance.attach(riot, content);
    DiscordHandoff.instance.onChange = () {
      _lastSig = '';
      unawaited(update());
    };
    unawaited(DiscordHandoff.instance.listen());
    await resume();
    stopWatching();
    _tick ??= Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_share());
      update();
    });
  }

  /// Stops publishing here (another isolate takes over).
  Future<void> stop() async {
    presenceHere = false;
    // Keep pumping only while something may still answer (linking in the app).
    if (!linked) {
      _pump?.cancel();
      _pump = null;
    }
    _tick?.cancel();
    _tick = null;
    try {
      if (_sdk != null && linked) _sdk!.disconnect(_client);
    } catch (_) {}
    linked = false;
    if (androidBackground) watchService();
  }

  Future<void> settingsChanged() async {
    _lastSig = '';
    await update();
  }

  Future<void> update() async {
    if (!presenceHere || _sdk == null || !linked || _busy || _riot == null) return;
    _busy = true;
    try {
      final (app, a0) = await DiscordRpc.instance.build();
      // 11.0.1: your PC already shows your status: step back so there's one.
      final pcShows = DiscordHandoff.instance.pcActive;
      final a = pcShows ? null : a0;
      final sig = pcShows ? 'pc' : a == null ? '' : '$app|$a';
      if (sig == _lastSig) return;
      _lastSig = sig;
      if (pcShows) {
        _sdk!.clearPresence(_client);
        status = 'Connected · Your PC is showing your status';
        notifyListeners();
        return;
      }
      if (a == null) {
        _sdk!.clearPresence(_client);
        status = 'Connected · Nothing to show';
        notifyListeners();
        return;
      }
      _publish(app == kDiscordValorantApp ? 'VALORANT' : 'VALOWISH', a);
      status = 'Playing ${app == kDiscordValorantApp ? 'VALORANT' : 'VALOWISH'} · ${a['details'] ?? ''}';
      notifyListeners();
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  void _publish(String name, Map a) {
    final sdk = _sdk!;
    final act = calloc<Pointer<Void>>().cast<Void>(), assets = calloc<Pointer<Void>>().cast<Void>(), times = calloc<Pointer<Void>>().cast<Void>();
    final party = calloc<Pointer<Void>>().cast<Void>();
    final strs = <_Str>[];
    _Str s(String v) {
      final x = _Str(v);
      strs.add(x);
      return x;
    }
    try {
      sdk.activityInit(act);
      sdk.activityType(act, 0);
      sdk.activityName(act, s(name).v);
      if ('${a['details'] ?? ''}'.isNotEmpty) sdk.activityDetails(act, s('${a['details']}').p);
      if ('${a['state'] ?? ''}'.isNotEmpty) sdk.activityState(act, s('${a['state']}').p);
      final as = (a['assets'] as Map?) ?? const {};
      sdk.assetsInit(assets);
      if ('${as['large_image'] ?? ''}'.isNotEmpty) sdk.largeImage(assets, s('${as['large_image']}').p);
      if ('${as['large_text'] ?? ''}'.isNotEmpty) sdk.largeText(assets, s('${as['large_text']}').p);
      if ('${as['small_image'] ?? ''}'.isNotEmpty) sdk.smallImage(assets, s('${as['small_image']}').p);
      if ('${as['small_text'] ?? ''}'.isNotEmpty) sdk.smallText(assets, s('${as['small_text']}').p);
      sdk.activityAssets(act, assets);
      final start = ((a['timestamps'] as Map?)?['start'] as num?)?.toInt();
      if (start != null) {
        sdk.timesInit(times);
        sdk.timesStart(times, start);
        sdk.activityTimestamps(act, times);
      }
      final pt = a['party'] as Map?;
      final size = pt?['size'] as List?;
      if (pt != null && size != null && size.length == 2) {
        sdk.partyInit(party);
        sdk.partyId(party, s('${pt['id']}').v);
        sdk.partySize(party, (size[0] as num).toInt());
        sdk.partyMax(party, (size[1] as num).toInt());
        sdk.activityParty(act, party);
      }
      for (final b in (a['buttons'] as List? ?? const []).whereType<Map>()) {
        final btn = calloc<Pointer<Void>>().cast<Void>();
        sdk.buttonInit(btn);
        sdk.buttonLabel(btn, s('${b['label']}').v);
        sdk.buttonUrl(btn, s('${b['url']}').v);
        sdk.activityAddButton(act, btn);
        sdk.buttonDrop(btn);
        calloc.free(btn);
      }
      sdk.updatePresence(_client, act, _presenceCb!.nativeFunction, nullptr, nullptr);
    } finally {
      try {
        sdk.assetsDrop(assets);
        if (_hasStart(a)) sdk.timesDrop(times);
        if (a['party'] != null) sdk.partyDrop(party);
        sdk.activityDrop(act);
      } catch (_) {}
      for (final x in strs) {
        x.free();
      }
      calloc.free(act);
      calloc.free(assets);
      calloc.free(times);
      calloc.free(party);
    }
  }

  static bool _hasStart(Map a) => ((a['timestamps'] as Map?)?['start']) != null;
}
