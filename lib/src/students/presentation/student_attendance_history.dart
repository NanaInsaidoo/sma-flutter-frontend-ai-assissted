import 'package:flutter/material.dart';

import '../../attendance/presentation/attendance_change_history_dialog.dart';
import '../domain/student_models.dart';

class StudentAttendanceHistory extends StatefulWidget {
  const StudentAttendanceHistory({
    super.key,
    required this.studentId,
    required this.repository,
  });

  final String studentId;
  final StudentAttendanceHistoryRepository repository;

  @override
  State<StudentAttendanceHistory> createState() =>
      _StudentAttendanceHistoryState();
}

class _StudentAttendanceHistoryState extends State<StudentAttendanceHistory> {
  DateTimeRange? _dates;
  Future<List<StudentAttendanceEntry>>? _records;
  bool _absencesOnly = false;

  Future<void> _chooseDates() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      initialDateRange: _dates,
    );
    if (!mounted || range == null) return;
    setState(() {
      _dates = range;
      _records = widget.repository.attendanceHistory(
        widget.studentId,
        range.start,
        range.end,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final dates = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _chooseDates,
              icon: const Icon(Icons.date_range_outlined),
              label: Text(
                _dates == null
                    ? 'Attendance history'
                    : '${dates.formatMediumDate(_dates!.start)} – ${dates.formatMediumDate(_dates!.end)}',
              ),
            ),
            if (_dates != null)
              FilterChip(
                label: const Text('Absences only'),
                selected: _absencesOnly,
                onSelected: (value) => setState(() => _absencesOnly = value),
              ),
          ],
        ),
        if (_records != null)
          FutureBuilder<List<StudentAttendanceEntry>>(
            future: _records,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return const Text(
                  'Could not load attendance. Select the dates again.',
                );
              }
              final entries = snapshot.requireData
                  .where((entry) => !_absencesOnly || entry.status == 'ABSENT')
                  .toList();
              if (entries.isEmpty) {
                return const Text('No matching attendance records.');
              }
              return Column(
                children: [
                  for (final entry in entries)
                    ListTile(
                      title: Text(dates.formatMediumDate(entry.date)),
                      subtitle: Text(
                        [
                          entry.status,
                          entry.note,
                        ].where((text) => text.isNotEmpty).join(' · '),
                      ),
                      trailing: entry.streamId == null
                          ? null
                          : TextButton(
                              onPressed: () => showAttendanceChangeHistory(
                                context: context,
                                registerName: widget.studentId,
                                date: entry.date,
                                loadHistory: () =>
                                    widget.repository.attendanceChanges(
                                      widget.studentId,
                                      entry.streamId!,
                                      entry.date,
                                    ),
                              ),
                              child: const Text('Corrections'),
                            ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}
