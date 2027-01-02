import 'package:flutter/material.dart';

Future<DateTimeRange?> showHistoryDateRange(
  BuildContext context, {
  DateTimeRange? initialRange,
  DateTime? firstDate,
  DateTime? lastDate,
  String title = 'Date range',
}) {
  final today = DateUtils.dateOnly(DateTime.now());
  var from = initialRange?.start;
  var to = initialRange?.end;
  return showDialog<DateTimeRange>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final dates = MaterialLocalizations.of(context);
        final invalid = from != null && to != null && to!.isBefore(from!);

        Widget field(
          String label,
          DateTime? date,
          ValueChanged<DateTime> onPick,
        ) {
          return InkWell(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                helpText: label,
                initialDate: date ?? from ?? to ?? today,
                firstDate: firstDate ?? DateTime(1900),
                lastDate: lastDate ?? today,
              );
              if (context.mounted && picked != null) {
                setState(() => onPick(picked));
              }
            },
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: label,
                suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
              ),
              child: Text(
                date == null ? 'Select date' : dates.formatMediumDate(date),
              ),
            ),
          );
        }

        return AlertDialog(
          title: Text(title),
          scrollable: true,
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                field('From', from, (date) => from = date),
                const SizedBox(height: 16),
                field('To', to, (date) => to = date),
                if (invalid) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Choose a To date on or after the From date.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: from == null || to == null || invalid
                  ? null
                  : () => Navigator.pop(
                      context,
                      DateTimeRange(start: from!, end: to!),
                    ),
              child: const Text('Apply'),
            ),
          ],
        );
      },
    ),
  );
}
