import 'package:flutter/material.dart';

import '../domain/waiver_application_models.dart';
import '../domain/waiver_skipped_students_report.dart';
import 'waiver_report_download.dart';

typedef WaiverSkippedStudentsCsvDownloader =
    Future<bool> Function(String fileName, String contents);

Future<void> showWaiverSkippedStudentsReport(
  BuildContext context, {
  required String schoolId,
  required Future<WaiverApplication> Function() loadApplication,
  WaiverSkippedStudentsCsvDownloader? downloadCsv,
}) => showDialog<void>(
  context: context,
  builder: (_) => _SkippedStudentsDialog(
    schoolId: schoolId,
    loadApplication: loadApplication,
    downloadCsv: downloadCsv ?? saveWaiverReportCsv,
  ),
);

class _SkippedStudentsDialog extends StatefulWidget {
  const _SkippedStudentsDialog({
    required this.schoolId,
    required this.loadApplication,
    required this.downloadCsv,
  });
  final String schoolId;
  final Future<WaiverApplication> Function() loadApplication;
  final WaiverSkippedStudentsCsvDownloader downloadCsv;

  @override
  State<_SkippedStudentsDialog> createState() => _SkippedStudentsDialogState();
}

class _SkippedStudentsDialogState extends State<_SkippedStudentsDialog> {
  late Future<WaiverSkippedStudentsReport> _report = _load();
  final _scroll = ScrollController();
  String _query = '';
  String? _downloadMessage;
  bool _downloading = false, _downloadFailed = false;

  Future<WaiverSkippedStudentsReport> _load() async =>
      WaiverSkippedStudentsReport(
        schoolId: widget.schoolId,
        application: await widget.loadApplication(),
      );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _download(WaiverSkippedStudentsReport report) async {
    setState(() {
      _downloading = true;
      _downloadMessage = null;
      _downloadFailed = false;
    });
    try {
      final saved = await widget.downloadCsv(report.fileName, report.toCsv());
      if (mounted && saved) {
        setState(
          () => _downloadMessage = 'Skipped students report downloaded.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _downloadFailed = true;
          _downloadMessage = 'Could not download the report. $error';
        });
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 880,
          maxHeight: MediaQuery.sizeOf(context).height * .88,
        ),
        child: SizedBox(
          width: 860,
          child: FutureBuilder<WaiverSkippedStudentsReport>(
            future: _report,
            builder: (context, snapshot) {
              final loading = snapshot.connectionState != ConnectionState.done;
              final report = loading ? null : snapshot.data;
              final compact = MediaQuery.sizeOf(context).width < 670;
              final height = report == null
                  ? 280.0
                  : report.students.isEmpty
                  ? 320.0
                  : (compact ? 350.0 : 365.0) +
                        report.students.length.clamp(1, 7) *
                            (compact ? 120.0 : 88.0);
              return SizedBox(
                height: height,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 12, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Skipped students report',
                              style: theme.textTheme.headlineSmall,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close report',
                            onPressed: _downloading
                                ? null
                                : () => Navigator.pop(context),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: loading
                          ? const Center(child: CircularProgressIndicator())
                          : snapshot.hasError
                          ? Center(
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Could not load the skipped-students report. ${snapshot.error}',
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
                            )
                          : report == null
                          ? const Center(child: CircularProgressIndicator())
                          : _buildReport(context, report),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_downloadMessage != null) ...[
                            Text(
                              _downloadMessage!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: _downloadFailed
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
                                onPressed: _downloading
                                    ? null
                                    : () => Navigator.pop(context),
                                child: const Text('Close'),
                              ),
                              FilledButton.icon(
                                key: const Key('download-skipped-students-csv'),
                                onPressed:
                                    _downloading ||
                                        report == null ||
                                        report.students.isEmpty
                                    ? null
                                    : () => _download(report),
                                icon: _downloading
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.download_outlined),
                                label: Text(
                                  _downloading
                                      ? 'Preparing…'
                                      : 'Download full CSV',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildReport(
    BuildContext context,
    WaiverSkippedStudentsReport report,
  ) {
    final theme = Theme.of(context);
    final app = report.application;
    final approvedDate = app.decidedAt;
    final matches = report.students
        .where(
          (student) =>
              '${student.studentName} ${student.studentId} ${student.sectionName} ${student.reason}'
                  .toLowerCase()
                  .contains(_query),
        )
        .toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 628;
        return Scrollbar(
          controller: _scroll,
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        app.preview.templateName,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${app.preview.targetLabel} · ${app.preview.coverage}',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Application ${app.id} · Revision ${app.revisionNumber}${approvedDate == null ? '' : ' · Approved ${approvedDate.day}/${approvedDate.month}/${approvedDate.year}'}',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '${report.students.length} ${report.students.length == 1 ? 'student' : 'students'} ${app.recordedSkippedStudents > app.preview.skippedStudents ? 'skipped or exempted' : 'skipped at approval'}',
                        style: theme.textTheme.titleMedium,
                      ),
                      if (report.students.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'No students were skipped for this approved application.',
                          ),
                        )
                      else ...[
                        const SizedBox(height: 10),
                        TextField(
                          decoration: const InputDecoration(
                            hintText: 'Search student, section or reason',
                            prefixIcon: Icon(Icons.search),
                          ),
                          onChanged: (value) {
                            setState(() => _query = value.trim().toLowerCase());
                            if (_scroll.hasClients) _scroll.jumpTo(0);
                          },
                        ),
                        if (_query.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            '${matches.length} of ${report.students.length} shown',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                        if (matches.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Text('No matching skipped students.'),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              if (matches.isNotEmpty && wide)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  sliver: SliverToBoxAdapter(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(10),
                        ),
                      ),
                      child: DefaultTextStyle.merge(
                        style: const TextStyle(fontWeight: FontWeight.w700),
                        child: const Row(
                          children: [
                            Expanded(flex: 3, child: Text('Student')),
                            Expanded(flex: 2, child: Text('Class / section')),
                            Expanded(flex: 4, child: Text('Reason skipped')),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (matches.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                  sliver: SliverList.separated(
                    itemCount: matches.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) =>
                        _SkippedStudentRow(student: matches[index], wide: wide),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SkippedStudentRow extends StatelessWidget {
  const _SkippedStudentRow({required this.student, required this.wide});
  final WaiverStudentImpact student;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).textTheme.bodySmall;
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          student.studentName,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        if (student.studentId.isNotEmpty)
          Text(student.studentId, style: secondary),
      ],
    );
    return Padding(
      padding: const EdgeInsets.all(14),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: name,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(student.sectionName),
                  ),
                ),
                Expanded(flex: 4, child: Text(student.reason)),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                name,
                const SizedBox(height: 4),
                Text(student.sectionName, style: secondary),
                const SizedBox(height: 6),
                Text(student.reason),
              ],
            ),
    );
  }
}
