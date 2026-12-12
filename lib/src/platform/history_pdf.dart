// Store History as a PDF: a dated table of offers, wished items marked.
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

/// [rows]: (date, how it was recorded, offers as (name, wished)).
Future<Uint8List> buildStoreHistoryPdf({required String title, required String subtitle, required List<(String, String, List<(String, bool)>)> rows}) async {
  const red = PdfColor.fromInt(0xFFFF4655);
  const muted = PdfColor.fromInt(0xFF6B7682);
  final doc = pw.Document(title: title, author: 'VALOWISH');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    header: (c) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text(title, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
      pw.Text(subtitle, style: const pw.TextStyle(fontSize: 9, color: muted)),
      pw.SizedBox(height: 10),
    ]),
    footer: (c) => pw.Row(children: [
      pw.Text('* on your wishlist or priority list', style: const pw.TextStyle(fontSize: 8, color: muted)),
      pw.Spacer(),
      pw.Text('Page ${c.pageNumber} of ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: muted)),
    ]),
    build: (c) => [
      if (rows.isEmpty) pw.Text('No days match these filters.'),
      if (rows.isNotEmpty)
        pw.Table(
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5)),
          columnWidths: const {0: pw.FixedColumnWidth(80), 1: pw.FixedColumnWidth(62), 2: pw.FlexColumnWidth()},
          children: [
            pw.TableRow(children: [
              for (final h in const ['DATE (UTC)', 'RECORDED', 'OFFERS'])
                pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 4), child: pw.Text(h, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: muted))),
            ]),
            for (final r in rows)
              pw.TableRow(children: [
                pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 4), child: pw.Text(r.$1, style: const pw.TextStyle(fontSize: 9))),
                pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 4), child: pw.Text(r.$2, style: const pw.TextStyle(fontSize: 8, color: muted))),
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 4),
                  child: pw.Wrap(spacing: 8, runSpacing: 2, children: [
                    for (final o in r.$3)
                      pw.Text(o.$2 ? '${o.$1} *' : o.$1, style: pw.TextStyle(fontSize: 9, color: o.$2 ? red : PdfColors.black, fontWeight: o.$2 ? pw.FontWeight.bold : pw.FontWeight.normal)),
                  ]),
                ),
              ]),
          ],
        ),
    ],
  ));
  return doc.save();
}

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
