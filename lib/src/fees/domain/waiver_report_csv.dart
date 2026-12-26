String encodeWaiverReportCsv(Iterable<Iterable<Object>> rows) =>
    rows.map((row) => row.map(_csvCell).join(',')).join('\r\n');

String _csvCell(Object value) {
  // Keep genuine financial amounts numeric, including credits and reductions.
  if (value is double) return value.toStringAsFixed(2);
  if (value is int) return '$value';

  final content = value.toString();
  // Protect spreadsheet users from formula-like names and free-text reasons.
  final formula =
      RegExp(r'^\s*[=+@-]').hasMatch(content) ||
      content.startsWith('\t') ||
      content.startsWith('\r') ||
      content.startsWith('\n');
  final text = formula ? "'$content" : content;
  return '"${text.replaceAll('"', '""')}"';
}
