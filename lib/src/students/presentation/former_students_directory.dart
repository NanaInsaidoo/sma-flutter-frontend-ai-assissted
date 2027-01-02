import 'package:flutter/material.dart';

import '../../common/public_id.dart';
import '../../incidents/data/incident_api_client.dart';
import '../../incidents/presentation/incidents_screen.dart';
import '../../platform/presentation/document_opener.dart';
import '../../theme/app_theme.dart';
import '../domain/student_models.dart';
import 'student_attendance_history.dart';
import 'student_academic_history.dart';

class FormerStudentsDirectory extends StatefulWidget {
  const FormerStudentsDirectory({
    super.key,
    required this.repository,
    this.incidentApi,
    required this.registerSelector,
    required this.onCollectPayment,
  });

  final StudentsRepository repository;
  final IncidentApiClient? incidentApi;
  final Widget registerSelector;
  final Future<bool?> Function(BuildContext, EnrolledStudent)? onCollectPayment;

  @override
  State<FormerStudentsDirectory> createState() =>
      _FormerStudentsDirectoryState();
}

class _FormerStudentsDirectoryState extends State<FormerStudentsDirectory> {
  late Future<List<FormerStudent>> _former = widget.repository
      .getFormerStudents();
  final _search = TextEditingController();
  String _query = '';
  int _sortColumn = 0;
  bool _ascending = true;
  String _status = 'All statuses';
  String? _opening;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _search.clear();
    setState(() {
      _query = '';
      _status = 'All statuses';
    });
  }

  int _compare(FormerStudent a, FormerStudent b) {
    final order = switch (_sortColumn) {
      1 => a.id.compareTo(b.id),
      2 => a.grade.toLowerCase().compareTo(b.grade.toLowerCase()),
      3 => a.status.compareTo(b.status),
      4 => (a.leftOn?.millisecondsSinceEpoch ?? 0).compareTo(
        b.leftOn?.millisecondsSinceEpoch ?? 0,
      ),
      5 => a.balance.compareTo(b.balance),
      6 => (a.term.isNotEmpty ? 1 : 0).compareTo(b.term.isNotEmpty ? 1 : 0),
      _ => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    };
    if (order != 0) return _ascending ? order : -order;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  void _sort(int column, bool ascending) {
    setState(() {
      _sortColumn = column;
      _ascending = ascending;
    });
  }

  void _refresh() =>
      setState(() => _former = widget.repository.getFormerStudents());

  Future<void> _viewReport(FormerStudent student) async {
    setState(() => _opening = student.id);
    try {
      await loadAndOpenDocument(
        () => widget.repository.getFinalReport(student.id),
        'application/pdf',
        'Final-report-${student.id}.pdf',
      );
    } on Exception {
      _showError();
    } on StateError {
      _showError();
    } on UnsupportedError {
      _showError();
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  Future<void> _openProfile(FormerStudent student) async {
    final paid = await showFormerStudentProfile(
      incidentApi: widget.incidentApi,
      context: context,
      repository: widget.repository,
      student: student,
      onCollectPayment: widget.onCollectPayment,
      onReport: student.term.isEmpty ? null : () => _viewReport(student),
    );
    if (mounted && paid == true) _refresh();
  }

  void _showError() {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not open the final report. Refresh and try again.',
          ),
        ),
      );
    }
  }

  DataRow _studentRow(FormerStudent student) {
    final withdrawn = student.status == 'Withdrawn';
    final leftOn = student.leftOn;
    return DataRow(
      key: ValueKey(student.id),
      onSelectChanged: (_) => _openProfile(student),
      cells: [
        DataCell(
          Text(
            student.name,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        DataCell(Text(displayPublicId(student.id))),
        DataCell(Text(student.grade.isEmpty ? '—' : student.grade)),
        DataCell(
          Text(
            student.status,
            style: TextStyle(
              color: withdrawn ? AppColors.amber : AppColors.green,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        DataCell(
          Text(
            leftOn == null
                ? '—'
                : MaterialLocalizations.of(context).formatShortDate(leftOn),
          ),
        ),
        DataCell(Text(_balance(student.balance))),
        DataCell(
          student.term.isEmpty
              ? const Text('No published final report')
              : TextButton.icon(
                  onPressed: _opening == null
                      ? () => _viewReport(student)
                      : null,
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: Text(
                    _opening == student.id
                        ? 'Opening…'
                        : withdrawn
                        ? 'View last published report'
                        : 'View final report',
                  ),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Students',
            style: TextStyle(
              color: AppColors.text,
              fontSize: 28,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 16),
          widget.registerSelector,
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 720;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: compact
                        ? constraints.maxWidth
                        : constraints.maxWidth - 384,
                    child: TextField(
                      controller: _search,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search by name or student ID',
                      ),
                      onChanged: (value) =>
                          setState(() => _query = value.trim().toLowerCase()),
                    ),
                  ),
                  SizedBox(
                    width: constraints.maxWidth < 360
                        ? constraints.maxWidth
                        : 180,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(_status),
                      value: _status,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const [
                        DropdownMenuItem(
                          value: 'All statuses',
                          child: Text('All statuses'),
                        ),
                        DropdownMenuItem(
                          value: 'Graduated',
                          child: Text('Graduated'),
                        ),
                        DropdownMenuItem(
                          value: 'Withdrawn',
                          child: Text('Withdrawn'),
                        ),
                      ],
                      onChanged: (status) {
                        if (status != null) setState(() => _status = status);
                      },
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: TextButton(
                      onPressed: _query.isNotEmpty || _status != 'All statuses'
                          ? _clearFilters
                          : null,
                      child: const Text('Clear filters'),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: _refresh,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Expanded(
            child: FutureBuilder<List<FormerStudent>>(
              future: _former,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: _refresh,
                      child: const Text(
                        'Could not load former students. Try again',
                      ),
                    ),
                  );
                }
                final former = snapshot.requireData;
                final matches = former
                    .where(
                      (s) =>
                          (_status == 'All statuses' || _status == s.status) &&
                          (s.name.toLowerCase().contains(_query) ||
                              publicIdMatches(s.id, _query)),
                    )
                    .toList();
                if (matches.isEmpty) {
                  return Center(
                    child: Text(
                      former.isEmpty
                          ? 'No former students yet.'
                          : 'No former students match your search.',
                    ),
                  );
                }
                matches.sort(_compare);
                return LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    child: Card(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minWidth: constraints.maxWidth,
                          ),
                          child: DataTable(
                            showCheckboxColumn: false,
                            sortColumnIndex: _sortColumn,
                            sortAscending: _ascending,
                            columnSpacing: 24,
                            dataRowMinHeight: 60,
                            dataRowMaxHeight: 76,
                            columns: [
                              for (final label in const [
                                'Student',
                                'Student ID',
                                'Last class',
                                'Status',
                                'Date left',
                                'Balance',
                                'Report',
                              ])
                                DataColumn(
                                  label: Text(label),
                                  numeric: label == 'Balance',
                                  onSort: _sort,
                                ),
                            ],
                            rows: matches.map(_studentRow).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

String _money(double amount) => 'GH₵ ${amount.abs().toStringAsFixed(2)}';

String _balance(double value) =>
    value < 0 ? '${_money(value)} credit' : '${_money(value)} owed';

Future<bool?> showFormerStudentProfile({
  required BuildContext context,
  required StudentsRepository repository,
  required FormerStudent student,
  required Future<bool?> Function(BuildContext, EnrolledStudent)?
  onCollectPayment,
  VoidCallback? onReport,
  IncidentApiClient? incidentApi,
}) {
  final profile = repository.getStudent(student.id);
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => FutureBuilder<EnrolledStudent>(
      future: profile,
      builder: (context, snapshot) {
        final detail = snapshot.data;
        final dates = MaterialLocalizations.of(context);
        return AlertDialog(
          title: Text(student.name),
          content: SizedBox(
            width: 540,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${student.status} · ${displayPublicId(student.id)}'),
                  const SizedBox(height: 16),
                  _detail('Last class', student.grade),
                  if (student.leftOn != null)
                    _detail(
                      'Date left',
                      dates.formatMediumDate(student.leftOn!),
                    ),
                  if (detail != null) ...[
                    _detail(
                      'Date of birth',
                      dates.formatMediumDate(detail.dateOfBirth),
                    ),
                    _detail('Household', displayPublicId(detail.householdId)),
                    _detail('Guardian', detail.guardianName),
                    if (detail.guardianPhone.isNotEmpty)
                      _detail('Phone', detail.guardianPhone),
                  ] else if (snapshot.hasError)
                    const Text(
                      'Could not load student details. Close and try again.',
                    )
                  else
                    const LinearProgressIndicator(),
                  const Divider(height: 30),
                  _detail('Account balance', _balance(student.balance)),
                  if (detail != null) ...[
                    for (final fee in detail.fees)
                      _detail(fee.name, _money(fee.amount)),
                    for (final item in detail.feeAdjustments.where(
                      (item) => item.affectsBalance,
                    ))
                      _detail(
                        item.feeName,
                        '${item.signedAmount < 0 ? '−' : '+'}${_money(item.amount)}',
                      ),
                    ...detail.payments
                        .where((payment) => payment.hasOfficialReceipt)
                        .map(
                          (payment) => _detail(
                            'Paid · ${dates.formatMediumDate(payment.date)}',
                            _money(payment.amount),
                          ),
                        ),
                  ],
                  if (repository is StudentAttendanceHistoryRepository)
                    StudentAttendanceHistory(
                      studentId: student.id,
                      repository:
                          repository as StudentAttendanceHistoryRepository,
                    ),
                  if (repository is StudentAcademicHistoryRepository &&
                      (repository as StudentAcademicHistoryRepository)
                          .canViewAcademicHistory)
                    TextButton.icon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(student.name),
                          scrollable: true,
                          content: SizedBox(
                            width: 600,
                            child: StudentAcademicHistory(
                              studentId: student.id,
                              repository:
                                  repository
                                      as StudentAcademicHistoryRepository,
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Close'),
                            ),
                          ],
                        ),
                      ),
                      icon: const Icon(Icons.school_outlined),
                      label: const Text('Academic history'),
                    ),
                  if (incidentApi != null)
                    TextButton.icon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(student.name),
                          scrollable: true,
                          content: SizedBox(
                            width: 600,
                            child: StudentIncidentHistory(
                              api: incidentApi,
                              studentId: student.id,
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Close'),
                            ),
                          ],
                        ),
                      ),
                      icon: const Icon(Icons.history),
                      label: const Text('Incident history'),
                    ),
                  if (onReport != null)
                    TextButton.icon(
                      onPressed: onReport,
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: Text(
                        student.status == 'Withdrawn'
                            ? 'View last published report'
                            : 'View final report',
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
            if (student.canPay && detail != null && onCollectPayment != null)
              FilledButton(
                onPressed: () async {
                  final saved = await onCollectPayment(dialogContext, detail);
                  if (dialogContext.mounted && saved == true) {
                    Navigator.pop(dialogContext, true);
                  }
                },
                child: const Text('Record payment'),
              ),
          ],
        );
      },
    ),
  );
}

Widget _detail(String label, String value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 5),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(label, style: const TextStyle(color: AppColors.muted)),
      ),
      const SizedBox(width: 16),
      Expanded(child: Text(value, textAlign: TextAlign.end)),
    ],
  ),
);
