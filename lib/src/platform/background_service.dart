// The Android background service (flutter_foreground_task) can't compile for the
// web app, so the web gets a stand-in that does nothing.
export 'background_service_io.dart' if (dart.library.js_interop) 'background_service_web.dart';
