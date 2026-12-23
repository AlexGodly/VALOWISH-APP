// Store History as a PDF (11.0): each day with the pictures of its offers,
// wished items marked.
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

export 'pdf_save_io.dart' if (dart.library.js_interop) 'pdf_save_web.dart' show saveOrSharePdf;

/// One offer in the PDF: its name, edition, whether it's wished, and its picture.
class PdfOffer {
  const PdfOffer({required this.name, this.detail = '', this.wished = false, this.image, this.wide = false});
  final String name, detail;
  final bool wished;
  final Uint8List? image;
  /// Bundles and banners: a wide picture.
  final bool wide;
}

/// [rows]: (date, how it was recorded, section, offers).
Future<Uint8List> buildStoreHistoryPdf({required String title, required String subtitle, required List<(String, String, String, List<PdfOffer>)> rows}) async {
  const red = PdfColor.fromInt(0xFFFF4655);
  const muted = PdfColor.fromInt(0xFF6B7682);
  const ink = PdfColor.fromInt(0xFF0F1923);
  const card = PdfColor.fromInt(0xFF1B2733);
  final doc = pw.Document(title: title, author: 'VALOWISH');
  // Each picture is put in the file once, however many days it appears.
  final pics = <Uint8List, pw.MemoryImage>{};
  pw.MemoryImage? pic(Uint8List? b) => b == null ? null : pics.putIfAbsent(b, () => pw.MemoryImage(b));

  pw.Widget offer(PdfOffer o, double w) {
    final img = pic(o.image);
    return pw.Container(
      width: w,
      decoration: pw.BoxDecoration(
        color: card,
        border: pw.Border.all(color: o.wished ? red : const PdfColor.fromInt(0xFF2A3743), width: o.wished ? 1.5 : 0.6),
      ),
      padding: const pw.EdgeInsets.all(5),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Container(
          height: o.wide ? 60 : 48,
          alignment: pw.Alignment.center,
          child: img == null
              ? pw.Text('No picture', style: const pw.TextStyle(fontSize: 7, color: muted))
              : pw.Image(img, fit: o.wide ? pw.BoxFit.cover : pw.BoxFit.contain),
        ),
        pw.SizedBox(height: 4),
        pw.Text(o.name, maxLines: 2, style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: o.wished ? red : PdfColors.white)),
        if (o.detail.isNotEmpty || o.wished)
          pw.Text([if (o.detail.isNotEmpty) o.detail, if (o.wished) 'On your wishlist'].join(' · '), maxLines: 1, style: const pw.TextStyle(fontSize: 6.5, color: PdfColor.fromInt(0xFF9AA5B1))),
      ]),
    );
  }

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(28),
    header: (c) => pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 10),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(title, style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: ink)),
            pw.Text(subtitle, style: const pw.TextStyle(fontSize: 8.5, color: muted)),
          ]),
        ),
        pw.Container(width: 26, height: 3, color: red),
      ]),
    ),
    footer: (c) => pw.Row(children: [
      pw.Text('Red border: on your wishlist or priority list', style: const pw.TextStyle(fontSize: 7.5, color: muted)),
      pw.Spacer(),
      pw.Text('Page ${c.pageNumber} of ${c.pagesCount}', style: const pw.TextStyle(fontSize: 7.5, color: muted)),
    ]),
    build: (c) {
      if (rows.isEmpty) return [pw.Text('No days match these filters.')];
      final width = PdfPageFormat.a4.width - 56;
      final out = <pw.Widget>[];
      for (final r in rows) {
        final wide = r.$4.isNotEmpty && r.$4.first.wide;
        final perRow = wide ? 2 : 4;
        final w = (width - 6 * (perRow - 1)) / perRow;
        out.add(pw.Container(
          margin: const pw.EdgeInsets.only(top: 8, bottom: 5),
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          color: ink,
          child: pw.Row(children: [
            pw.Text(r.$1, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
            if (r.$3.isNotEmpty) pw.Text('   ${r.$3}', style: const pw.TextStyle(fontSize: 8, color: red)),
            pw.Spacer(),
            pw.Text(r.$2, style: const pw.TextStyle(fontSize: 7.5, color: PdfColor.fromInt(0xFF9AA5B1))),
          ]),
        ));
        out.add(pw.Wrap(spacing: 6, runSpacing: 6, children: [for (final o in r.$4) offer(o, w)]));
      }
      return out;
    },
  ));
  return doc.save();
}

/// 13.0: the same, built away from the screen so the app stays smooth.
Future<Uint8List> buildStoreHistoryPdfInBackground({required String title, required String subtitle, required List<(String, String, String, List<PdfOffer>)> rows}) =>
    compute(_build, (title, subtitle, [for (final r in rows) (r.$1, r.$2, r.$3, [for (final o in r.$4) (o.name, o.detail, o.wished, o.image, o.wide)])]));

Future<Uint8List> _build((String, String, List<(String, String, String, List<(String, String, bool, Uint8List?, bool)>)>) a) => buildStoreHistoryPdf(
      title: a.$1,
      subtitle: a.$2,
      rows: [for (final r in a.$3) (r.$1, r.$2, r.$3, [for (final o in r.$4) PdfOffer(name: o.$1, detail: o.$2, wished: o.$3, image: o.$4, wide: o.$5)])],
    );
