import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../domain/attendance_change_history.dart';

Future<void> showAttendanceChangeHistory({
  required BuildContext context,
  required String registerName,
  required DateTime date,
  required Future<List<AttendanceChangeHistoryEntry>> Function() loadHistory,
}) => showDialog<void>(
  context: context,
  builder: (_) => _AttendanceChangeHistoryDialog(
    registerName: registerName,
    date: date,
    loadHistory: loadHistory,
  ),
);

class _AttendanceChangeHistoryDialog extends StatefulWidget {
  const _AttendanceChangeHistoryDialog({
    required this.registerName,
    required this.date,
    required this.loadHistory,
  });

  final String registerName;
  final DateTime date;
  final Future<List<AttendanceChangeHistoryEntry>> Function() loadHistory;

  @override
  State<_AttendanceChangeHistoryDialog> createState() =>
      _AttendanceChangeHistoryDialogState();
}

class _AttendanceChangeHistoryDialogState
    extends State<_AttendanceChangeHistoryDialog> {
  late Future<List<AttendanceChangeHistoryEntry>> _history;

  @override
  void initState() {
    super.initState();
    _history = widget.loadHistory();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Change history'),
      content: SizedBox(
        width: 500,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${widget.registerName} · ${_dateLabel(widget.date)}',
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            FutureBuilder<List<AttendanceChangeHistoryEntry>>(
              future: _history,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Change history could not be loaded.'),
                      TextButton(
                        onPressed: () =>
                            setState(() => _history = widget.loadHistory()),
                        child: const Text('Try again'),
                      ),
                    ],
                  );
                }
                final entries = snapshot.data ?? const [];
                if (entries.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No changes have been recorded for this register.',
                    ),
                  );
                }
                return Column(
                  children: [
                    for (var index = 0; index < entries.length; index++) ...[
                      if (index > 0) const SizedBox(height: 12),
                      _historyEntry(entries[index]),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _historyEntry(AttendanceChangeHistoryEntry entry) {
    final date = entry.changedAt;
    final changedBy = entry.changedBy.isEmpty
        ? 'Unknown user'
        : entry.changedBy;
    final title = switch (entry.action) {
      'CREATE' || 'BULK_CREATE' => 'Attendance submitted',
      'ACKNOWLEDGE' => 'Attendance acknowledged',
      'CORRECTION_ADD' || 'BULK_CORRECTION_ADD' => 'Attendance added',
      'CORRECTION_DELETE' => 'Attendance removed',
      _ => 'Attendance corrected',
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          Text(
            'By $changedBy',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (date != null)
            Text(
              '${_dateLabel(date)} · ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          if (entry.reason.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              entry.action == 'ACKNOWLEDGE' ? 'Note' : 'Reason',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            Text(entry.reason),
          ],
          for (final person in entry.changes) ...[
            const Divider(height: 22),
            Text(
              person.personName.isEmpty ? person.personId : person.personName,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            for (final field in person.fields) ...[
              const SizedBox(height: 5),
              Text(
                field.field,
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              Text(
                entry.detailsRecorded
                    ? '${field.before ?? '—'} → ${field.after ?? '—'}'
                    : field.before ?? '—',
              ),
            ],
          ],
          if (entry.isCorrection && !entry.detailsRecorded) ...[
            const SizedBox(height: 10),
            Text(
              entry.changes.isNotEmpty
                  ? 'Earlier correction. Only the previous values were recorded.'
                  : '${entry.recordCount} attendance records included. Individual changes were unavailable.',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ] else if (entry.isCorrection && entry.changes.isEmpty) ...[
            const SizedBox(height: 8),
            const Text('No attendance values changed.'),
          ] else if (entry.action == 'CREATE' ||
              entry.action == 'BULK_CREATE') ...[
            const SizedBox(height: 8),
            Text('${entry.recordCount} attendance records submitted.'),
          ],
        ],
      ),
    );
  }

  String _dateLabel(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }
}
