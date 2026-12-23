// Saves or shares bytes as a file: a download on the web, the share sheet on
// phones, a save dialog on computers.
export 'file_out_io.dart' if (dart.library.js_interop) 'file_out_web.dart' show saveOrShareFile;
