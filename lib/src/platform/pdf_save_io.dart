import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// 11.2: you choose where the PDF goes (the system's save dialog, on phones too).
Future<String> saveOrSharePdf(Uint8List bytes, String name) async {
  final path = await FilePicker.platform.saveFile(
    dialogTitle: 'Save your Store History',
    fileName: '$name.pdf',
    type: FileType.custom,
    allowedExtensions: const ['pdf'],
    bytes: bytes,
  );
  if (path == null) return 'Not saved';
  // Computers get only the path back: write the file there.
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    final f = File(path.toLowerCase().endsWith('.pdf') ? path : '$path.pdf');
    await f.writeAsBytes(bytes, flush: true);
    return 'Saved to ${f.path}';
  }
  return 'PDF saved';
}
