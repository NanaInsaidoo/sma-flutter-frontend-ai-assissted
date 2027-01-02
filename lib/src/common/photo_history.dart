import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../assessments/presentation/report_pdf_download.dart';
import '../audit/presentation/audit_csv_export.dart';
import '../messaging/messaging_api.dart';

typedef PhotoLogRow = Map<String, String>;

String _time(Object? raw) {
  final date = DateTime.tryParse(raw?.toString() ?? '');
  return date == null ? '' : date.toLocal().toString().split('.').first;
}

String _ref(Object? value) => value == null ? 'None' : '#$value';

PhotoLogRow photoLogRow(MessageJson item) => {
  'Action': '${item['action']}',
  'Status': switch (item['status']) {
    'APPLIED' => 'Saved directly',
    'PENDING_APPROVAL' => 'Awaiting approval',
    'APPROVED' => 'Approved',
    'REJECTED' => 'Rejected',
    'WITHDRAWN' => 'Withdrawn',
    _ => '${item['status']}',
  },
  'Name': '${item['name']}',
  'Record type': '${item['kind']}',
  'Record ID': '${item['target']}',
  'School': '${item['school']}',
  'Change ID': '${item['id']}',
  'Submitted by': '${item['requestedBy']}',
  'Submitted at': _time(item['createdAt']),
  'Reason': '${item['reason']}',
  'Previous photo': _ref(item['previousPhoto']),
  'New photo': _ref(item['newPhoto']),
  'Reviewer': item['reviewer']?.toString() ?? '',
  'Decision time': _time(item['decidedAt']),
  'Decision note': item['decisionNote']?.toString() ?? '',
};

String photoLogCsv(List<PhotoLogRow> rows) {
  String cell(String value) {
    final safe = RegExp(r'^\s*[=+@\-]').hasMatch(value) ? "'$value" : value;
    return '"${safe.replaceAll('"', '""')}"';
  }

  return [
    rows.first.keys,
    for (final row in rows) row.values,
  ].map((fields) => fields.map(cell).join(',')).join('\r\n');
}

Future<Uint8List> photoLogPdf(List<PhotoLogRow> rows) async {
  final font = pw.Font.ttf(
    await rootBundle.load('assets/report_fonts/NotoSans-Regular.ttf'),
  );
  final bold = pw.Font.ttf(
    await rootBundle.load('assets/report_fonts/NotoSans-Bold.ttf'),
  );
  final pdf = pw.Document(
    theme: pw.ThemeData.withFont(base: font, bold: bold),
  );
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      maxPages: rows.length * 2 + 2,
      header: (_) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 16),
        child: pw.Text(
          'Profile photo change history',
          style: pw.TextStyle(font: bold, fontSize: 18),
        ),
      ),
      footer: (context) => pw.Text(
        'School records   ·   Page ${context.pageNumber} of ${context.pagesCount}',
      ),
      build: (_) => [
        for (final row in rows) ...[
          pw.TableHelper.fromTextArray(
            headerCount: 0,
            data: [
              for (final field in row.entries)
                if (field.value.isNotEmpty) [field.key, field.value],
            ],
            columnWidths: {0: const pw.FixedColumnWidth(115)},
            cellAlignment: pw.Alignment.centerLeft,
            cellStyle: pw.TextStyle(font: font, fontSize: 10),
            border: null,
            oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
          ),
          pw.SizedBox(height: 18),
        ],
      ],
    ),
  );
  return pdf.save();
}

Future<void> printPhotoLog(BuildContext context, List<PhotoLogRow> rows) async {
  try {
    final bytes = await photoLogPdf(rows);
    if (!context.mounted) return;
    if (kIsWeb && !(await Printing.info()).canPrint) {
      await downloadReportPdf('photo-history.pdf', bytes);
    } else {
      await Printing.layoutPdf(
        name: 'photo-history.pdf',
        onLayout: (_) async => bytes,
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not print photo history. Please try again.'),
        ),
      );
    }
  }
}

Future<void> _export(BuildContext context, List<PhotoLogRow> rows) async {
  try {
    final csv = photoLogCsv(rows);
    if (kIsWeb) {
      await exportAuditCsv('photo-history.csv', csv);
    } else {
      await FilePicker.saveFile(
        fileName: 'photo-history.csv',
        bytes: Uint8List.fromList(utf8.encode(csv)),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not export photo history. Please try again.'),
        ),
      );
    }
  }
}

Future<void> showPhotoHistory(
  BuildContext context,
  MessagingApi api,
  String kind,
  String id,
) {
  final future = api
      .request('/photos/$kind/${Uri.encodeComponent(id)}/history')
      .then(
        (result) =>
            (result as List).cast<MessageJson>().map(photoLogRow).toList(),
      );
  return showDialog<void>(
    context: context,
    builder: (context) => FutureBuilder(
      future: future,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <PhotoLogRow>[];
        return AlertDialog(
          title: const Text('Photo change history'),
          insetPadding: const EdgeInsets.all(16),
          content: SizedBox(
            width: 510,
            child: snapshot.hasError
                ? const Text('Could not load this photo history.')
                : !snapshot.hasData
                ? const LinearProgressIndicator()
                : rows.isEmpty
                ? const Text('No photo changes yet.')
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      return ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text("${row['Action']} · ${row['Status']}"),
                        subtitle: Text(
                          "${row['Submitted by']} · ${row['Submitted at']}",
                        ),
                        children: [
                          for (final field in row.entries.skip(2))
                            if (field.value.isNotEmpty)
                              ListTile(
                                dense: true,
                                title: Text(field.key),
                                subtitle: SelectableText(field.value),
                              ),
                        ],
                      );
                    },
                  ),
          ),
          actions: [
            if (rows.isNotEmpty) ...[
              TextButton.icon(
                onPressed: () => printPhotoLog(context, rows),
                icon: const Icon(Icons.print_outlined),
                label: const Text('Print'),
              ),
              TextButton.icon(
                onPressed: () => _export(context, rows),
                icon: const Icon(Icons.download_outlined),
                label: const Text('Export CSV'),
              ),
            ],
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    ),
  );
}
