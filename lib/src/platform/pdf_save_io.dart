import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Phones: the share sheet. Computers: saved to Downloads (or Documents).
Future<String> saveOrSharePdf(Uint8List bytes, String name) async {
  if (Platform.isAndroid || Platform.isIOS) {
    final f = File('${(await getTemporaryDirectory()).path}/$name.pdf');
    await f.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')], text: 'My VALORANT Store History');
    return 'PDF ready to share';
  }
  final dir = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  final f = File('${dir.path}/$name.pdf');
  await f.writeAsBytes(bytes, flush: true);
  return 'Saved to ${f.path}';
}
