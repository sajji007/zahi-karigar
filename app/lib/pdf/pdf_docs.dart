import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Paper sizes offered when printing or saving a document.
enum Paper { a4, roll80, roll58 }

PdfPageFormat pageFormat(Paper p) => switch (p) {
      Paper.a4 => PdfPageFormat.a4,
      Paper.roll80 => PdfPageFormat.roll80,
      Paper.roll58 => PdfPageFormat.roll57,
    };

class PdfFonts {
  final pw.Font regular, bold, urdu;
  PdfFonts(ByteData regularTtf, ByteData boldTtf, ByteData urduTtf)
      : regular = pw.Font.ttf(regularTtf),
        bold = pw.Font.ttf(boldTtf),
        urdu = pw.Font.ttf(urduTtf);
}

class BusinessHeader {
  final String name;
  final String? phone, address, city, tagline;
  final Uint8List? logo;
  BusinessHeader({required this.name, this.phone, this.address, this.city, this.tagline, this.logo});
}

/// A printable document in a layout-neutral form: the same model is drawn on
/// A4 or a thermal roll.
class DocModel {
  final String title;
  final String? number;
  final List<MapEntry<String, String>> meta; // left block: customer, date ...
  final List<String> columns;
  final List<int> numericColumns; // right-aligned
  final List<List<String>> rows;
  final List<MapEntry<String, String>> totals;
  final List<String> notes;
  final String? footer;
  final bool rtl;
  DocModel({required this.title, this.number, this.meta = const [], this.columns = const [], this.numericColumns = const [],
      this.rows = const [], this.totals = const [], this.notes = const [], this.footer, this.rtl = false});
}

Future<Uint8List> buildPdf(DocModel d, BusinessHeader b, PdfFonts f, Paper paper) async {
  final theme = pw.ThemeData.withFont(base: f.regular, bold: f.bold, fontFallback: [f.urdu]);
  final doc = pw.Document(theme: theme, title: '${d.title} ${d.number ?? ''}', author: b.name, creator: 'Zahi Karigar');
  final dir = d.rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr;
  final thermal = paper != Paper.a4;
  final fs = thermal ? (paper == Paper.roll58 ? 7.0 : 8.0) : 10.0;
  final blue = PdfColor.fromInt(0xFF1565C0);

  pw.Widget header() {
    final info = [b.address, b.city].where((e) => e != null && e.isNotEmpty).join(', ');
    final lines = <pw.Widget>[
      pw.Text(b.name, style: pw.TextStyle(fontSize: thermal ? fs + 4 : 18, fontWeight: pw.FontWeight.bold, color: thermal ? null : blue),
          textAlign: thermal ? pw.TextAlign.center : null),
      if (b.tagline != null && b.tagline!.isNotEmpty) pw.Text(b.tagline!, style: pw.TextStyle(fontSize: fs)),
      if (info.isNotEmpty) pw.Text(info, style: pw.TextStyle(fontSize: fs), textAlign: thermal ? pw.TextAlign.center : null),
      if (b.phone != null && b.phone!.isNotEmpty) pw.Text(b.phone!, style: pw.TextStyle(fontSize: fs)),
    ];
    final logo = b.logo == null ? null : pw.Image(pw.MemoryImage(b.logo!), width: thermal ? 40 : 60, height: thermal ? 40 : 60);
    if (thermal) {
      return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [?logo, ...lines]);
    }
    return pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      if (logo != null) ...[logo, pw.SizedBox(width: 12)],
      pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: lines)),
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Text(d.title.toUpperCase(), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        if (d.number != null) pw.Text(d.number!, style: pw.TextStyle(fontSize: 11)),
      ]),
    ]);
  }

  pw.Widget metaBlock() => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        for (final m in d.meta)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 1),
            child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.SizedBox(width: thermal ? 52 : 110, child: pw.Text(m.key, style: pw.TextStyle(fontSize: fs, color: PdfColors.grey700))),
              pw.Expanded(child: pw.Text(m.value, style: pw.TextStyle(fontSize: fs))),
            ]),
          ),
      ]);

  pw.Widget table() {
    if (d.columns.isEmpty) return pw.SizedBox();
    final align = {
      for (var i = 0; i < d.columns.length; i++) i: d.numericColumns.contains(i) ? pw.Alignment.centerRight : pw.Alignment.centerLeft
    };
    return pw.TableHelper.fromTextArray(
      headers: d.columns,
      data: d.rows,
      headerStyle: pw.TextStyle(fontSize: fs, fontWeight: pw.FontWeight.bold, color: thermal ? null : PdfColors.white),
      headerDecoration: thermal ? null : pw.BoxDecoration(color: blue),
      cellStyle: pw.TextStyle(fontSize: fs),
      cellAlignments: align,
      headerAlignments: align,
      border: thermal ? null : pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
      cellPadding: pw.EdgeInsets.symmetric(horizontal: thermal ? 1 : 4, vertical: thermal ? 1 : 3),
    );
  }

  pw.Widget totals() => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Container(
          width: thermal ? double.infinity : 230,
          child: pw.Column(children: [
            for (var i = 0; i < d.totals.length; i++)
              pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                pw.Text(d.totals[i].key, style: pw.TextStyle(fontSize: fs + (i == d.totals.length - 1 ? 1 : 0))),
                pw.Text(d.totals[i].value, style: pw.TextStyle(fontSize: fs + 1, fontWeight: pw.FontWeight.bold)),
              ]),
          ]),
        ),
      );

  final body = <pw.Widget>[
    header(),
    if (thermal) ...[
      pw.Divider(thickness: 0.5),
      pw.Center(child: pw.Text('${d.title}${d.number == null ? '' : '  ${d.number}'}', style: pw.TextStyle(fontSize: fs + 1, fontWeight: pw.FontWeight.bold))),
    ],
    pw.SizedBox(height: thermal ? 4 : 14),
    metaBlock(),
    pw.SizedBox(height: thermal ? 4 : 10),
    table(),
    pw.SizedBox(height: 6),
    if (d.totals.isNotEmpty) totals(),
    for (final n in d.notes) pw.Padding(padding: const pw.EdgeInsets.only(top: 4), child: pw.Text(n, style: pw.TextStyle(fontSize: fs))),
    if (d.footer != null) ...[
      pw.SizedBox(height: thermal ? 6 : 18),
      pw.Center(child: pw.Text(d.footer!, style: pw.TextStyle(fontSize: fs, color: PdfColors.grey700), textAlign: pw.TextAlign.center)),
    ],
  ];

  if (thermal) {
    doc.addPage(pw.Page(
      pageFormat: pageFormat(paper).copyWith(marginLeft: 6, marginRight: 6, marginTop: 8, marginBottom: 8),
      textDirection: dir,
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: body),
    ));
  } else {
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.copyWith(marginLeft: 36, marginRight: 36, marginTop: 36, marginBottom: 36),
      textDirection: dir,
      footer: (c) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text('${c.pageNumber}/${c.pagesCount}  ·  Zahi Karigar', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600))),
      build: (_) => body,
    ));
  }
  return doc.save();
}
