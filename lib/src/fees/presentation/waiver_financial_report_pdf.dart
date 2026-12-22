import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/waiver_financial_report.dart';

Future<Uint8List> buildWaiverFinancialReportPdf(
  WaiverFinancialReport report,
) async {
  final regular = pw.Font.ttf(
    await rootBundle.load('assets/report_fonts/NotoSans-Regular.ttf'),
  );
  final bold = pw.Font.ttf(
    await rootBundle.load('assets/report_fonts/NotoSans-Bold.ttf'),
  );
  final app = report.application;
  final preview = report.preview;
  final document = pw.Document(
    title:
        '${preview.adjustmentLabel} financial impact report - ${app.id} / ${app.revisionNumber}',
    author: report.schoolLabel,
    subject: report.snapshotLabel,
  );
  final navy = PdfColor.fromHex('#182638');
  final teal = PdfColor.fromHex('#00695F');
  final muted = PdfColor.fromHex('#59697B');
  final line = PdfColor.fromHex('#D8E3E2');
  final soft = PdfColor.fromHex('#EEF6F5');

  pw.Widget section(String title) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 13, bottom: 6),
    child: pw.Text(
      title,
      style: pw.TextStyle(
        fontSize: 13,
        fontWeight: pw.FontWeight.bold,
        color: navy,
      ),
    ),
  );

  pw.Widget detail(String label, String value) => pw.RichText(
    overflow: pw.TextOverflow.span,
    text: pw.TextSpan(
      style: pw.TextStyle(fontSize: 9, color: navy),
      children: [
        pw.TextSpan(
          text: '$label  ',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
        ),
        pw.TextSpan(text: value),
      ],
    ),
  );

  pw.Widget metric(String label, String value) => pw.Expanded(
    child: pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: soft,
        border: pw.Border.all(color: line, width: .5),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(label, style: pw.TextStyle(fontSize: 8, color: muted)),
          pw.SizedBox(height: 4),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 14,
              fontWeight: pw.FontWeight.bold,
              color: teal,
            ),
          ),
        ],
      ),
    ),
  );

  pw.Table table({
    required List<String> headers,
    required List<List<String>> rows,
    required Map<int, pw.TableColumnWidth> widths,
    required int firstNumericColumn,
  }) => pw.TableHelper.fromTextArray(
    headers: headers,
    data: rows,
    columnWidths: widths,
    cellAlignments: {
      for (var i = firstNumericColumn; i < headers.length; i++)
        i: pw.Alignment.centerRight,
    },
    headerAlignment: pw.Alignment.centerLeft,
    headerDecoration: pw.BoxDecoration(color: teal),
    headerStyle: pw.TextStyle(
      fontSize: 9,
      color: PdfColors.white,
      fontWeight: pw.FontWeight.bold,
    ),
    cellStyle: pw.TextStyle(fontSize: 9, color: navy),
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 5),
    border: pw.TableBorder(
      horizontalInside: pw.BorderSide(color: line, width: .5),
      bottom: pw.BorderSide(color: line, width: .5),
    ),
    oddRowDecoration: pw.BoxDecoration(color: soft),
  );

  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(30, 26, 30, 26),
      maxPages:
          20 +
          report.students.length +
          report.feeTotals.length +
          app.admissionEvents.length,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      header: (context) => context.pageNumber == 1
          ? pw.SizedBox.shrink()
          : pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 10),
              padding: const pw.EdgeInsets.only(bottom: 6),
              decoration: pw.BoxDecoration(
                border: pw.Border(bottom: pw.BorderSide(color: line)),
              ),
              child: pw.Row(
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      '${preview.adjustmentLabel} financial impact report',
                      style: pw.TextStyle(
                        fontSize: 9,
                        color: teal,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                  pw.Text(
                    'Application ${app.id} | Revision ${app.revisionNumber}',
                    style: pw.TextStyle(fontSize: 8, color: muted),
                  ),
                ],
              ),
            ),
      footer: (context) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 9),
        padding: const pw.EdgeInsets.only(top: 6),
        decoration: pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: line, width: .5)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Snapshot ${formatWaiverReportDate(report.snapshotAt)} | Application ${app.id}',
              style: pw.TextStyle(fontSize: 7.5, color: muted),
            ),
            pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: pw.TextStyle(fontSize: 7.5, color: muted),
            ),
          ],
        ),
      ),
      build: (_) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    report.schoolLabel,
                    style: pw.TextStyle(
                      fontSize: 13,
                      color: teal,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    '${preview.adjustmentLabel} financial impact report',
                    style: pw.TextStyle(
                      fontSize: 23,
                      color: navy,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    preview.templateName,
                    style: pw.TextStyle(fontSize: 12, color: navy),
                  ),
                ],
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: soft,
                borderRadius: pw.BorderRadius.circular(5),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    app.statusLabel,
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: teal,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    'Application ${app.id} | Revision ${app.revisionNumber}',
                    style: pw.TextStyle(fontSize: 8.5, color: navy),
                  ),
                  pw.Text(
                    app.changeLabel,
                    style: pw.TextStyle(fontSize: 8.5, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  detail('Academic term', report.academicTermLabel),
                  detail('Target', preview.targetLabel),
                  detail(
                    'Fee coverage',
                    '${preview.coverage} | ${report.reductionLabel}',
                  ),
                ],
              ),
            ),
            pw.SizedBox(width: 12),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  detail(
                    report.snapshotLabel,
                    formatWaiverReportDate(report.snapshotAt),
                  ),
                  detail(
                    'Report generated',
                    formatWaiverReportDate(report.generatedAt),
                  ),
                  detail(
                    'Requested by',
                    '${app.requesterName} | ${formatWaiverReportDate(app.createdAt)}',
                  ),
                  detail(
                    'Approver',
                    '${app.approverName}${app.decidedAt == null ? '' : ' | ${formatWaiverReportDate(app.decidedAt)}'}',
                  ),
                ],
              ),
            ),
          ],
        ),
        if (preview.draft.previousApplicationId != null)
          detail(
            'Previous application',
            '${preview.draft.previousApplicationId}',
          ),
        if (preview.draft.reason.isNotEmpty)
          detail('Application reason', preview.draft.reason),
        if (app.decisionReason.isNotEmpty)
          detail('Decision reason', app.decisionReason),
        pw.SizedBox(height: 12),
        pw.Text(
          '${preview.eligibleStudents} ${report.affectedLabel.toLowerCase()} | ${preview.skippedStudents} skipped',
          style: pw.TextStyle(fontSize: 9, color: muted),
        ),
        pw.SizedBox(height: 5),
        pw.Row(
          children: [
            metric(
              'Eligible fees',
              'GHS ${_amount(preview.totalEligibleFees)}',
            ),
            pw.SizedBox(width: 7),
            metric(
              'Total ${preview.adjustmentNoun}',
              'GHS ${_amount(report.adjustmentTotal)}',
            ),
            pw.SizedBox(width: 7),
            metric(report.payableLabel, 'GHS ${_amount(report.totalPayable)}'),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.Text(
          WaiverFinancialReport.payableExplanation,
          style: pw.TextStyle(fontSize: 8, color: muted),
        ),
        pw.NewPage(freeSpace: 110),
        section('Student financial impact (GHS)'),
        if (report.students.isEmpty)
          pw.Text(
            'No students recorded for this application.',
            style: pw.TextStyle(fontSize: 9, color: muted),
          )
        else ...[
          table(
            headers: [
              'Student / ID',
              'Class / section',
              'Result / reason',
              'Eligible fees',
              preview.adjustmentLabel,
              report.payableLabel,
            ],
            rows: [
              for (final s in report.students)
                [
                  '${s.studentName}\n${s.studentId}',
                  s.sectionName,
                  '${report.studentResult(s)}${s.reason.isEmpty || s.reason == 'Eligible' ? '' : '\n${s.reason}'}',
                  _amount(report.eligibleFeesFor(s)),
                  _amount(s.proposedDiscount),
                  _amount(s.proposedPayable),
                ],
            ],
            widths: const {
              0: pw.FlexColumnWidth(2.2),
              1: pw.FlexColumnWidth(1.7),
              2: pw.FlexColumnWidth(2.5),
              3: pw.FlexColumnWidth(1.2),
              4: pw.FlexColumnWidth(1.2),
              5: pw.FlexColumnWidth(1.3),
            },
            firstNumericColumn: 3,
          ),
        ],
        if (app.admissionEvents.isNotEmpty) ...[
          pw.NewPage(freeSpace: 110),
          section('Admissions after approval (GHS)'),
          pw.Text(
            'Additional ${preview.adjustmentNoun} GHS ${_amount(app.admissionAdjustmentTotal)} | Total applied GHS ${_amount(app.recordedAdjustmentTotal)}',
            style: pw.TextStyle(fontSize: 9, color: muted),
          ),
          pw.SizedBox(height: 5),
          table(
            headers: [
              'Student / ID',
              'Class / section',
              'Result / reason',
              'Approved by / date',
              'Eligible fees',
              preview.adjustmentLabel,
              'Payable with adjustment',
            ],
            rows: [
              for (final event in app.admissionEvents)
                [
                  '${event.impact.studentName}\n${event.impact.studentId}',
                  event.impact.sectionName,
                  event.exemptionReason.isNotEmpty
                      ? '${event.label}\n${event.exemptionReason} (${event.removedBy})'
                      : event.outcome == 'APPLIED'
                      ? event.label
                      : '${event.label}\n${event.impact.reason}',
                  '${event.approvedBy}\n${formatWaiverReportDate(event.approvedAt)}',
                  _amount(report.eligibleFeesFor(event.impact)),
                  _amount(event.impact.proposedDiscount),
                  _amount(event.impact.proposedPayable),
                ],
            ],
            widths: const {
              0: pw.FlexColumnWidth(1.8),
              1: pw.FlexColumnWidth(1.4),
              2: pw.FlexColumnWidth(2.1),
              3: pw.FlexColumnWidth(1.9),
              4: pw.FlexColumnWidth(1.1),
              5: pw.FlexColumnWidth(1.1),
              6: pw.FlexColumnWidth(1.3),
            },
            firstNumericColumn: 4,
          ),
        ],
        if (report.feeTotals.isNotEmpty) ...[
          pw.NewPage(freeSpace: 92),
          section('${preview.adjustmentLabel} by fee (GHS)'),
          table(
            headers: ['Fee', 'Eligible fees', preview.adjustmentLabel],
            rows: [
              for (final fee in report.feeTotals)
                [
                  fee.feeName,
                  _amount(fee.eligibleFees),
                  _amount(fee.adjustmentAmount),
                ],
            ],
            widths: const {
              0: pw.FlexColumnWidth(3),
              1: pw.FlexColumnWidth(1.2),
              2: pw.FlexColumnWidth(1.2),
            },
            firstNumericColumn: 1,
          ),
        ],
      ],
    ),
  );

  return document.save();
}

String _amount(double value) => value.toStringAsFixed(2);
