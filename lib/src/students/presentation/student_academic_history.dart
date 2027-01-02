import 'package:flutter/material.dart';

import '../../platform/presentation/document_opener.dart';
import '../../theme/app_theme.dart';
import '../domain/student_models.dart';

class StudentAcademicHistory extends StatefulWidget {
  const StudentAcademicHistory({
    super.key,
    required this.studentId,
    required this.repository,
  });

  final String studentId;
  final StudentAcademicHistoryRepository repository;

  @override
  State<StudentAcademicHistory> createState() => _StudentAcademicHistoryState();
}

class _StudentAcademicHistoryState extends State<StudentAcademicHistory> {
  late Future<List<Map<String, dynamic>>> _periods = widget.repository
      .academicPeriods(widget.studentId);
  int? _term;
  Future<Map<String, dynamic>>? _records;

  void _select(int? term) {
    if (term == null) return;
    setState(() {
      _term = term;
      _records = widget.repository.academicHistory(widget.studentId, term);
    });
  }

  Future<void> _report(int? version) async {
    final term = _term!;
    try {
      await loadAndOpenDocument(
        () => widget.repository.academicReport(widget.studentId, term, version),
        'application/pdf',
        'Report-${widget.studentId}-$term-${version ?? 'recreated'}.pdf',
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the report. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: FutureBuilder(
        future: _periods,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return TextButton(
              onPressed: () => setState(
                () => _periods = widget.repository.academicPeriods(
                  widget.studentId,
                ),
              ),
              child: const Text('Could not load academic history. Retry'),
            );
          }
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final periods = snapshot.requireData;
          if (periods.isEmpty) {
            return const Text('No academic records for this student.');
          }
          final section = periods
              .where((period) => period['id'] == _term)
              .firstOrNull?['section'];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 360,
                child: DropdownButtonFormField<int>(
                  value: _term,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Academic year and term',
                  ),
                  items: [
                    for (final period in periods)
                      DropdownMenuItem(
                        value: period['id'] as int,
                        child: Text(period['label'] as String),
                      ),
                  ],
                  onChanged: _select,
                ),
              ),
              if (section is String && section.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(section, style: Theme.of(context).textTheme.titleMedium),
              ],
              if (_records != null)
                FutureBuilder(
                  future: _records,
                  builder: (context, result) {
                    if (result.connectionState != ConnectionState.done) {
                      return const LinearProgressIndicator();
                    }
                    if (result.hasError) {
                      return TextButton(
                        onPressed: () => _select(_term),
                        child: const Text('Could not load term records. Retry'),
                      );
                    }
                    return _history(result.requireData);
                  },
                ),
            ],
          );
        },
      ),
    ),
  );

  Widget _history(Map<String, dynamic> data) {
    final versions = (data['versions'] as List).cast<Map<String, dynamic>>();
    final results = (data['results'] as List).cast<Map<String, dynamic>>();
    final dates = MaterialLocalizations.of(context);
    String? subject;
    final rows = <Widget>[];
    for (final result in results) {
      final date = result['date'] as DateTime?;
      final observation = '${result['observation'] ?? ''}';
      final score = result['score'];
      final maximum = result['maximum'];
      if (subject != result['subject']) {
        subject = result['subject'] as String;
        rows.add(
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              subject,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        );
      }
      rows.add(
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(result['title'] as String),
          subtitle: Text(
            [
              if (date != null) dates.formatMediumDate(date),
              '${result['type']}'.replaceAll('_', ' '),
              if (result['status'] != 'SUBMITTED') '${result['status']}',
              if (observation.isNotEmpty) observation,
            ].join(' · '),
          ),
          trailing: Text(
            score == null
                ? (observation.isEmpty ? 'Pending' : 'Observation')
                : maximum == null
                ? '$score'
                : '$score / $maximum',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: AppColors.green,
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 28),
        Text('Report card', style: Theme.of(context).textTheme.titleMedium),
        if (data['legacyPublished'] == true)
          TextButton.icon(
            onPressed: () => _report(null),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Recreated from historical records'),
          )
        else if (versions.isEmpty)
          const Text('No published report for this term.')
        else
          for (final (index, version) in versions.indexed)
            TextButton.icon(
              onPressed: () => _report(version['id'] as int),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(
                [
                  index == 0 ? 'Latest published report' : 'Earlier version',
                  if (version['publishedAt'] is DateTime)
                    dates.formatMediumDate(version['publishedAt'] as DateTime),
                  if (version['recreated'] == true)
                    'Recreated from historical records',
                ].join(' · '),
              ),
            ),
        const Divider(height: 28),
        Text('Assessments', style: Theme.of(context).textTheme.titleMedium),
        if (rows.isEmpty) const Text('No assessments recorded for this term.'),
        ...rows,
      ],
    );
  }
}
