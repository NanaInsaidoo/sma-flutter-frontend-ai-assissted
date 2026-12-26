/// A guardian's birthday, optionally including the year of birth.
class GuardianBirthDate {
  const GuardianBirthDate._(this.day, this.month, this.year);

  final int day;
  final int month;
  final int? year;

  static const monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static GuardianBirthDate? fromParts(int day, int month, int? year) {
    if (year != null && (year < 1 || year > 9999)) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    // Use a leap year only to validate a birthday supplied without a year.
    final calendarYear = year ?? 2000;
    final date = DateTime.utc(calendarYear, month, day);
    if (date.month != month || date.day != day) return null;
    return GuardianBirthDate._(day, month, year);
  }

  static GuardianBirthDate? tryParse(String value) {
    final match = RegExp(
      r'^(?:(\d{4})-|--)(\d{2})-(\d{2})$',
    ).firstMatch(value.trim());
    if (match == null) return null;
    return fromParts(
      int.parse(match[3]!),
      int.parse(match[2]!),
      int.tryParse(match[1] ?? ''),
    );
  }

  String get apiValue {
    final monthDay =
        '${month.toString().padLeft(2, '0')}-'
        '${day.toString().padLeft(2, '0')}';
    final birthYear = year;
    return birthYear == null
        ? '--$monthDay'
        : '${birthYear.toString().padLeft(4, '0')}-$monthDay';
  }

  String get label {
    final monthName = monthNames[month - 1];
    final birthday = '$day ${monthName.substring(0, 3)}';
    return year == null ? '$birthday (year not provided)' : '$birthday $year';
  }
}

String guardianBirthDateLabel(String value) {
  if (value.trim().isEmpty) return 'Not provided';
  return GuardianBirthDate.tryParse(value)?.label ?? value;
}
