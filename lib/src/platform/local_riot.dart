// 13.1.2: the Riot Client on this PC (Windows): its own session for the
// signed-in account, used for Riot's settings service, which can refuse the
// web sign-in. Null on phones, the web, or when the Riot Client isn't running.
export 'local_riot_io.dart' if (dart.library.js_interop) 'local_riot_web.dart' show localRiotSession;
