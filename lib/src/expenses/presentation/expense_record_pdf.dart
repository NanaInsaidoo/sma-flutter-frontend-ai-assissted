import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

Future<Uint8List> buildExpenseRecordPdf({
  required String schoolId,
  required String reference,
  required String description,
  required List<(String, List<(String, String)>)> sections,
}) async {
  final regular = await rootBundle.load(
    'assets/report_fonts/NotoSans-Regular.ttf',
  );
  final bold = await rootBundle.load('assets/report_fonts/NotoSans-Bold.ttf');
  final document = pw.Document(title: 'Expense record $reference');
  final muted = PdfColor.fromHex('#52616B');
  final green = PdfColor.fromHex('#00695C');

  document.addPage(
    pw.MultiPage(
      margin: const pw.EdgeInsets.all(40),
      pageFormat: PdfPageFormat.a4,
      theme: pw.ThemeData.withFont(
        base: pw.Font.ttf(regular),
        bold: pw.Font.ttf(bold),
      ),
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Page ${context.pageNumber} of ${context.pagesCount}',
          style: pw.TextStyle(fontSize: 9, color: muted),
        ),
      ),
      build: (_) => [
        pw.Text(
          'Expense record',
          style: pw.TextStyle(fontSize: 11, color: green),
        ),
        pw.SizedBox(height: 5),
        pw.Text(
          description,
          style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text('$reference · $schoolId', style: pw.TextStyle(color: muted)),
        for (final (title, fields) in sections) ...[
          pw.SizedBox(height: 16),
          pw.Text(
            title,
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.Divider(color: PdfColors.grey300),
          for (final (label, value) in fields)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.SizedBox(
                    width: 115,
                    child: pw.Text(label, style: pw.TextStyle(color: muted)),
                  ),
                  pw.Expanded(child: pw.Text(value)),
                ],
              ),
            ),
        ],
      ],
    ),
  );

  return document.save();
}
