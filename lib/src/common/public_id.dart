/// Public ID grouping is presentation only. Models and API requests keep canonical IDs.
const publicIdAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
const publicIdFamilies = {
  'SCH',
  'STU',
  'ADM',
  'GUA',
  'HHD',
  'INC',
  'EXP',
  'REQ',
  'REF',
  'REV',
  'TRF',
  'TOP',
  'REC',
  'RET',
  'ADJ',
  'FUP',
  'PAY',
  'RCP',
  'SRE',
  'ITM',
  'SAL',
  'PUR',
  'CST',
  'MOV',
  'SRC',
  'SPR',
  'SAD',
  'REM',
  'SRT',
  'SBR',
  'LVE',
  'FAD',
  'IRC',
  'PRV',
};
final _canonicalId = RegExp('^([A-Z]{3})([$publicIdAlphabet]{10})\$');
final _displayId = RegExp(
  '^([A-Z]{3})-([$publicIdAlphabet]{4})-([$publicIdAlphabet]{2})-([$publicIdAlphabet]{4})\$',
);
final _embeddedId = RegExp(
  '(?<![A-Za-z0-9_-])([A-Z]{3})([$publicIdAlphabet]{10})(?![A-Za-z0-9_-])',
  caseSensitive: false,
);

String normalizePublicId(String value) {
  final upper = value.trim().toUpperCase();
  final canonical = _canonicalId.firstMatch(upper);
  if (canonical != null && publicIdFamilies.contains(canonical[1])) {
    return upper;
  }
  final display = _displayId.firstMatch(upper);
  if (display != null && publicIdFamilies.contains(display[1])) {
    return '${display[1]}${display[2]}${display[3]}${display[4]}';
  }
  return value;
}

String displayPublicId(String value) {
  final canonical = normalizePublicId(value);
  final match = _canonicalId.firstMatch(canonical);
  if (match == null || !publicIdFamilies.contains(match[1])) return value;
  final payload = match[2]!;
  return '${match[1]}-${payload.substring(0, 4)}-${payload.substring(4, 6)}-${payload.substring(6)}';
}

/// Also handles captions containing a reference alongside a name or date.
String displayPublicIds(String value) =>
    value.replaceAllMapped(_embeddedId, (match) => displayPublicId(match[0]!));

/// Matches complete pasted IDs in either form as well as partial references.
bool publicIdMatches(String value, String query) {
  if (value.toLowerCase().contains(query.toLowerCase())) return true;
  final canonical = normalizePublicId(value);
  if (_canonicalId.hasMatch(canonical) &&
      publicIdFamilies.contains(canonical.substring(0, 3))) {
    return canonical.toLowerCase().contains(
      query.trim().replaceAll('-', '').toLowerCase(),
    );
  }
  return false;
}
