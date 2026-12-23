import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<String> saveOrShareFile(Uint8List bytes, String name, String ext, String mime, {String text = ''}) async {
  if (Platform.isAndroid || Platform.isIOS) {
    final f = File('${(await getTemporaryDirectory()).path}/$name.$ext');
    await f.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(f.path, mimeType: mime)], text: text);
    return 'Ready to share';
  }
  final path = await FilePicker.platform.saveFile(fileName: '$name.$ext', type: FileType.custom, allowedExtensions: [ext], bytes: bytes);
  if (path == null) return 'Not saved';
  final f = File(path.toLowerCase().endsWith('.$ext') ? path : '$path.$ext');
  await f.writeAsBytes(bytes, flush: true);
  return 'Saved to ${f.path}';
}
