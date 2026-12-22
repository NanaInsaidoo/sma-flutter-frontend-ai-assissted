import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../domain/waiver_application_models.dart';
import '../domain/waiver_financial_report.dart';
import 'waiver_financial_report_pdf.dart';
import 'waiver_report_download.dart';

typedef WaiverReportFileDownloader =
    Future<bool> Function(String fileName, Uint8List contents);

Future<void> showWaiverFinancialReport(
  BuildContext context, {
  required String schoolId,
  required Future<WaiverApplication> Function() loadApplication,
  String schoolName = '',
  String termLabel = '',
  WaiverReportFileDownloader? downloadFile,
}) => showDialog<void>(
  context: context,
  builder: (_) => _FinancialReportDialog(
    schoolId: schoolId,
    schoolName: schoolName,
    termLabel: termLabel,
    loadApplication: loadApplication,
    downloadFile: downloadFile ?? saveWaiverReportFile,
  ),
);

enum _ReportFormat { csv, pdf }

class _FinancialReportDialog extends StatefulWidget {
  const _FinancialReportDialog({
    required this.schoolId,
    required this.schoolName,
    required this.termLabel,
    required this.loadApplication,
    required this.downloadFile,
  });

  final String schoolId, schoolName, termLabel;
  final Future<WaiverApplication> Function() loadApplication;
  final WaiverReportFileDownloader downloadFile;

  @override
  State<_FinancialReportDialog> createState() => _FinancialReportDialogState();
}

class _FinancialReportDialogState extends State<_FinancialReportDialog> {
  late Future<WaiverFinancialReport> _report = _load();
  _ReportFormat? _downloading;
  String? _message;
  bool _failed = false;

  Future<WaiverFinancialReport> _load() async => WaiverFinancialReport(
    schoolId: widget.schoolId,
    schoolName: widget.schoolName,
    termLabel: widget.termLabel,
    application: await widget.loadApplication(),
  );

  Future<void> _download(
    WaiverFinancialReport report,
    _ReportFormat format,
  ) async {
    setState(() {
      _downloading = format;
      _message = null;
      _failed = false;
    });
    try {
      final bytes = format == _ReportFormat.pdf
          ? await buildWaiverFinancialReportPdf(report)
          : waiverReportCsvBytes(report.toCsv());
      if (!mounted) return;
      final saved = await widget.downloadFile(
        '${report.fileNameBase}.${format.name}',
        bytes,
      );
      if (saved && mounted) {
        setState(
          () => _message = '${format.name.toUpperCase()} report downloaded.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = 'Could not download the report. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _downloading = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 780,
          maxHeight: MediaQuery.sizeOf(context).height * .88,
        ),
        child: SizedBox(
          width: 760,
          child: FutureBuilder<WaiverFinancialReport>(
            future: _report,
            builder: (context, snapshot) {
              final loading = snapshot.connectionState != ConnectionState.done;
              final report = loading ? null : snapshot.data;
              final canDownload = report != null && _downloading == null;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 14, 12, 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Financial impact report',
                            style: theme.textTheme.headlineSmall,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close report',
                          onPressed: _downloading == null
                              ? () => Navigator.pop(context)
                              : null,
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: report != null
                          ? _FinancialReportSummary(report: report)
                          : loading
                          ? const Center(child: CircularProgressIndicator())
                          : Column(
                              children: [
                                Text(
                                  snapshot.error is StateError
                                      ? (snapshot.error as StateError).message
                                      : 'Could not load the financial impact report.',
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: () => setState(() {
                                    _report = _load();
                                  }),
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_message != null) ...[
                          Text(
                            _message!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: _failed
                                  ? theme.colorScheme.error
                                  : theme.colorScheme.primary,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        OverflowBar(
                          alignment: MainAxisAlignment.end,
                          spacing: 8,
                          overflowSpacing: 8,
                          children: [
                            TextButton(
                              onPressed: _downloading == null
                                  ? () => Navigator.pop(context)
                                  : null,
                              child: const Text('Close'),
                            ),
                            OutlinedButton.icon(
                              key: const Key('download-waiver-financial-csv'),
                              onPressed: canDownload
                                  ? () => _download(report, _ReportFormat.csv)
                                  : null,
                              icon: const Icon(Icons.table_view_outlined),
                              label: Text(
                                _downloading == _ReportFormat.csv
                                    ? 'Preparing CSV…'
                                    : 'Download CSV',
                              ),
                            ),
                            FilledButton.icon(
                              key: const Key('download-waiver-financial-pdf'),
                              onPressed: canDownload
                                  ? () => _download(report, _ReportFormat.pdf)
                                  : null,
                              icon: _downloading == _ReportFormat.pdf
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.picture_as_pdf_outlined),
                              label: Text(
                                _downloading == _ReportFormat.pdf
                                    ? 'Preparing PDF…'
                                    : 'Download PDF',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FinancialReportSummary extends StatelessWidget {
  const _FinancialReportSummary({required this.report});

  final WaiverFinancialReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = report.application;
    final preview = report.preview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(preview.templateName, style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          'Application ${app.id} · Revision ${app.revisionNumber} · ${app.statusLabel}',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Text(
          '${report.snapshotLabel} · ${formatWaiverReportDate(report.snapshotAt)}',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${report.schoolLabel} · ${report.academicTermLabel}',
          style: theme.textTheme.bodySmall,
        ),
        Text(
          '${preview.targetLabel} · ${preview.coverage}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        Text(
          '${preview.eligibleStudents} ${report.affectedLabel.toLowerCase()} · ${preview.skippedStudents} skipped',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth >= 520
                ? (constraints.maxWidth - 20) / 3
                : constraints.maxWidth;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final metric in [
                  _ReportMetric(
                    label: 'Eligible fees',
                    value: _money(preview.totalEligibleFees),
                  ),
                  _ReportMetric(
                    label: 'Total ${preview.adjustmentNoun}',
                    value: _money(report.adjustmentTotal),
                  ),
                  _ReportMetric(
                    label: report.payableLabel,
                    value: _money(report.totalPayable),
                  ),
                ])
                  SizedBox(width: width, child: metric),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Text(
          WaiverFinancialReport.payableExplanation,
          style: theme.textTheme.bodySmall,
        ),
        if (app.admissionEvents.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Admissions after approval', style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            '${app.admissionAppliedStudents} applied · ${app.admissionExemptedStudents} exempted · ${app.admissionSkippedStudents} skipped',
          ),
          Text(
            'Additional ${preview.adjustmentNoun} ${_money(app.admissionAdjustmentTotal)}',
          ),
          Text(
            'Total applied ${preview.adjustmentNoun} ${_money(app.recordedAdjustmentTotal)}',
            style: theme.textTheme.titleSmall,
          ),
        ],
        if (report.feeTotals.isNotEmpty) ...[
          const SizedBox(height: 10),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            title: Text(
              '${preview.adjustmentLabel} by fee (${report.feeTotals.length})',
              style: theme.textTheme.titleMedium,
            ),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Fee', style: theme.textTheme.bodySmall),
                  ),
                  Expanded(
                    child: Text(
                      'Eligible fees',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      preview.adjustmentLabel,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              for (final fee in report.feeTotals)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(child: Text(fee.feeName)),
                      Expanded(
                        child: Text(
                          _money(fee.eligibleFees),
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          _money(fee.adjustmentAmount),
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        Text(
          'Downloads include each student’s eligible fees, ${preview.adjustmentNoun}, payable amount and any exemption or skipped reason.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _ReportMetric extends StatelessWidget {
  const _ReportMetric({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 145),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

String _money(double value) => 'GHS ${value.toStringAsFixed(2)}';
