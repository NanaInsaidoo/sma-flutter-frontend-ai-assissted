const _months = [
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

DateTime? parseLeaveDate(Object? value) {
  if (value is DateTime) return value;
  if (value is List && value.length >= 3 && value.every((v) => v is int)) {
    int part(int i) => i < value.length ? value[i] as int : 0;
    return DateTime(part(0), part(1), part(2), part(3), part(4), part(5));
  }
  return DateTime.tryParse(value?.toString() ?? '');
}

/// Calendar leave dates are displayed without applying timezone conversions.
String formatLeaveDate(Object? value) {
  final date = parseLeaveDate(value);
  if (date == null) return 'Not recorded';
  return '${date.day} ${_months[date.month - 1]} ${date.year}';
}

String formatLeaveDateRange(Object? start, Object? end) =>
    '${formatLeaveDate(start)} – ${formatLeaveDate(end)}';

String formatLeaveDateTime(Object? value) {
  final date = parseLeaveDate(value);
  if (date == null) return 'Not recorded';
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  return '${formatLeaveDate(date)} · $hour:$minute ${date.hour < 12 ? 'AM' : 'PM'}';
}

int countLeaveDays(DateTime start, DateTime end) {
  var date = DateTime.utc(start.year, start.month, start.day);
  final lastDate = DateTime.utc(end.year, end.month, end.day);
  var days = 0;
  while (!date.isAfter(lastDate)) {
    if (date.weekday <= DateTime.friday) days++;
    date = date.add(const Duration(days: 1));
  }
  return days;
}

String formatLeaveDayCount(Object? value) {
  final days = value is int ? value : int.tryParse('$value');
  if (days == null) return 'Leave days not recorded';
  return '$days leave ${days == 1 ? 'day' : 'days'}';
}

String? leavePeriodLabel(Object? period) => switch (period) {
  'UPCOMING' => 'Upcoming',
  'ONGOING' => 'Ongoing',
  'PAST' => 'Past',
  _ => null,
};

/// Approval summaries contain an ISO date range alongside the leave type.
String formatLeaveSummaryDates(String text) => text.replaceAllMapped(
  RegExp(r'\b\d{4}-\d{2}-\d{2}\b'),
  (match) => formatLeaveDate(match.group(0)),
);
