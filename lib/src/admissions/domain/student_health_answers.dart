bool? medicalConditionAnswer(Object? value, [Object? description]) {
  if (value is bool) return value;
  final code = _answerCode(value);
  return switch (code) {
    '1' || 'YES' => true,
    '2' || 'NO' => false,
    '3' ||
    'NO_ANSWER' ||
    'NO_ANSWERE' ||
    'NOT_ANSWERED' ||
    'UNANSWERED' => null,
    _ => switch (_answerCode(description)) {
      'YES' => true,
      'NO' => false,
      _ => null,
    },
  };
}

bool? vaccinationAnswer(Object? value) => switch (_answerCode(value)) {
  'YES' || 'RECEIVED' || 'VACCINATED' => true,
  'NO' || 'NOT_RECEIVED' || 'NOT_VACCINATED' => false,
  _ => null,
};

String _answerCode(Object? value) =>
    (value?.toString().trim().toUpperCase() ?? '').replaceAll(' ', '_');
