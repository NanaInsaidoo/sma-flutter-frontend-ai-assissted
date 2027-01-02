import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../data/admissions_api_client.dart';

typedef _Record = Map<String, dynamic>;
typedef ImportCheckResult = ({Map<String, dynamic>? plan, bool discard});

String spreadsheetCell(int column, int row) {
  var letters = '';
  for (var i = column + 1; i > 0; i = (i - 1) ~/ 26) {
    letters = String.fromCharCode(65 + (i - 1) % 26) + letters;
  }
  return '$letters$row';
}

enum _Check { waiting, running, passed, warning, failed }

/// These counts refer to cells and extra copies, not everyone with a shared ID.
class ImportFindings {
  ImportFindings(List<Map<String, dynamic>> rows) : total = rows.length {
    for (final row in rows) {
      for (final issue in (row['issues'] as List).cast<_Record>()) {
        final category = issue['category'] as String?;
        if (category == 'SMA') schoolConflicts++;
        if (issue['duplicateOf'] != null) {
          copies++;
          originals.add(issue['duplicateOf'] as int);
        }
        final count = issue['warning'] == true ? warnings : errors;
        count.update(category ?? '', (n) => n + 1, ifAbsent: () => 1);
      }
    }
  }

  static const checks = {
    'FILE': 'File and template',
    'REQUIRED': 'Required fields',
    'STUDENT': 'Student details and placement',
    'GUARDIAN': 'Guardian details',
    'BALANCE': 'Opening balances',
    'DUPLICATE': 'Duplicates within the spreadsheet',
  };
  final int total;
  final errors = <String, int>{}, warnings = <String, int>{};
  final originals = <int>{};
  int copies = 0, schoolConflicts = 0;
  int get errorCount => errors.values.fold(0, (sum, n) => sum + n);
  int get warningCount => warnings.values.fold(0, (sum, n) => sum + n);
  bool get spreadsheetIssues => checks.keys.any(
    (key) => errors.containsKey(key) || warnings.containsKey(key),
  );
  bool get onlyWarnings => warnings.isNotEmpty && errors.isEmpty;
  bool get onlyCopies => copies > 0 && copies == errorCount && warnings.isEmpty;
  String get copyCount =>
      '$copies duplicate ${copies == 1 ? 'row' : 'rows'} found';
  String get rowCount => '$total ${total == 1 ? 'row' : 'rows'} checked';
  String get copySummary =>
      '$rowCount · ${originals.length} ${originals.length == 1 ? 'row has' : 'rows have'} extra copies';
}

class StudentImportWarning extends StatelessWidget {
  const StudentImportWarning({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xfffff5d9),
      border: Border.all(color: const Color(0xffeac878)),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.warning_amber_rounded,
          color: Color(0xff92520a),
          semanticLabel: 'Warning',
        ),
        const SizedBox(width: 12),
        Expanded(child: child),
      ],
    ),
  );
}

class StudentImportChecks extends StatefulWidget {
  const StudentImportChecks({
    super.key,
    required this.fileName,
    required this.validate,
    required this.match,
  });

  final String fileName;
  final Future<Map<String, dynamic>?> Function() validate;
  final Future<Map<String, dynamic>> Function() match;

  @override
  State<StudentImportChecks> createState() => _StudentImportChecksState();
}

class _StudentImportChecksState extends State<StudentImportChecks> {
  static const _idPreviewLimit = 3;

  _Check validation = _Check.running;
  _Check duplicates = _Check.waiting;
  _Record? plan;
  String? problem;
  bool empty = false, refresh = false;
  ImportFindings? findings;
  int get errorCount => findings?.errorCount ?? 0;
  bool get onlyWarnings => findings?.onlyWarnings ?? false;
  final exact = <String>[], changed = <String>[];
  int ready = 0, total = 0, pending = 0;

  bool get checking =>
      validation == _Check.running || duplicates == _Check.running;
  int get existing => exact.length + changed.length + pending;
  bool get allExact => total > 0 && exact.length == total && pending == 0;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final first = await widget.validate();
      if (!mounted) return;
      if (first == null) {
        Navigator.pop(context);
        return;
      }
      if (first['empty'] == true) {
        setState(() {
          empty = true;
          validation = _Check.failed;
          problem =
              'Add at least one student below the column headings and upload the file again.';
        });
        return;
      }
      final passed = first['validationPassed'] == true;
      if (passed) {
        setState(() {
          validation = _Check.passed;
          duplicates = _Check.running;
        });
      }
      final result = passed ? await widget.match() : first;
      if (!mounted) return;
      final files = result['batches'] as List;
      if ((result['pendingApprovals'] as int? ?? 0) > 0 ||
          files.isEmpty ||
          passed &&
              (files.first['id'] != first['id'] ||
                  files.first['revision'] != first['revision'])) {
        throw const AdmissionsApiException(
          'The school’s import changed during the check. Refresh to see its current status.',
        );
      }
      final rows = (files.first['rows'] as List).cast<_Record>();
      final checks = ImportFindings(rows);
      total = rows.length;
      for (final row in rows) {
        if (row['status'] == 'READY') ready++;
        if (row['status'] == 'EXISTING') {
          final id = row['values'][0] as String;
          if (row['pending'] == true) {
            pending++;
          } else if ((row['changes'] as List?)?.isNotEmpty == true) {
            changed.add(id);
          } else {
            exact.add(id);
          }
        }
      }
      setState(() {
        plan = result;
        findings = checks;
        if (checks.spreadsheetIssues ||
            (!passed && errorCount > 0 && checks.schoolConflicts == 0)) {
          validation = onlyWarnings ? _Check.warning : _Check.failed;
          duplicates = _Check.waiting;
        } else {
          validation = _Check.passed;
          duplicates = existing > 0 || errorCount > 0
              ? _Check.warning
              : _Check.passed;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        problem = e.toString();
        refresh = e is! AdmissionsApiException || e.statusCode != 400;
        if (duplicates == _Check.running) {
          duplicates = _Check.failed;
        } else {
          validation = _Check.failed;
        }
      });
    }
  }

  String get title {
    if (checking) return 'Checking your file';
    if (empty) return 'No student records found';
    if (refresh) return 'Check interrupted';
    if (onlyWarnings) return 'Review spreadsheet warnings';
    if (findings?.onlyCopies == true) return 'Duplicate rows in your file';
    if ((findings?.schoolConflicts ?? 0) > 0) {
      return 'Conflicts with SMA records';
    }
    if (problem != null || errorCount > 0) return 'Errors detected';
    if (allExact) {
      return total == 1
          ? 'Student already exists'
          : 'All $total students already exist';
    }
    return existing > 0 ? 'Existing students found' : 'Checks complete';
  }

  Widget step(
    _Check state,
    String label,
    String detail, {
    VoidCallback? onDetails,
  }) {
    if (state == _Check.warning) {
      return StudentImportWarning(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 3),
            Text(detail, style: const TextStyle(color: Color(0xff92520a))),
          ],
        ),
      );
    }
    final color = switch (state) {
      _Check.failed => Theme.of(context).colorScheme.error,
      _Check.waiting => AppColors.muted,
      _ => AppColors.green,
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox.square(
          dimension: 22,
          child: state == _Check.running
              ? const CircularProgressIndicator(strokeWidth: 2.5)
              : Icon(
                  switch (state) {
                    _Check.passed => Icons.check_circle_rounded,
                    _Check.failed => Icons.error_outline,
                    _ => Icons.radio_button_unchecked,
                  },
                  color: color,
                  size: 22,
                ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.titleSmall),
              if (onDetails == null) ...[
                const SizedBox(height: 3),
                Text(detail, style: TextStyle(color: color)),
              ] else
                TextButton(
                  onPressed: onDetails,
                  style: TextButton.styleFrom(
                    foregroundColor: color,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    detail,
                    style: TextStyle(
                      decoration: TextDecoration.underline,
                      decorationColor: color,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _spreadsheetResults(ImportFindings checks) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Spreadsheet validation',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 4),
      Text(
        checks.onlyCopies ? checks.copySummary : checks.rowCount,
        style: const TextStyle(color: AppColors.muted),
      ),
      const SizedBox(height: 10),
      for (final entry in ImportFindings.checks.entries)
        _category(
          entry.value,
          checks.errors[entry.key] ?? 0,
          checks.warnings[entry.key] ?? 0,
          entry.key == 'DUPLICATE' && checks.onlyCopies
              ? checks.copyCount
              : null,
        ),
    ],
  );

  Widget _category(String label, int errors, int warnings, String? detail) {
    final passed = errors == 0 && warnings == 0;
    final color = passed
        ? AppColors.green
        : errors > 0
        ? Theme.of(context).colorScheme.error
        : const Color(0xff92520a);
    final count = [
      if (errors > 0) '$errors ${errors == 1 ? 'error' : 'errors'}',
      if (warnings > 0) '$warnings ${warnings == 1 ? 'warning' : 'warnings'}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            passed
                ? Icons.check_circle_rounded
                : errors > 0
                ? Icons.error_outline
                : Icons.warning_amber_rounded,
            semanticLabel: passed
                ? 'Passed'
                : errors > 0
                ? 'Failed'
                : 'Warning',
            size: 20,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: passed
                      ? null
                      : TextStyle(color: color, fontWeight: FontWeight.w600),
                ),
                if (!passed)
                  TextButton(
                    onPressed: finish,
                    style: TextButton.styleFrom(
                      foregroundColor: color,
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: EdgeInsets.zero,
                    ),
                    child: Text(
                      detail ?? '$count found',
                      style: TextStyle(
                        decoration: TextDecoration.underline,
                        decorationColor: color,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget ids(String label, List<String> numbers) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${numbers.length} $label',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 3),
        Text.rich(
          TextSpan(
            text: numbers.take(_idPreviewLimit).join(', '),
            children: [
              if (numbers.length > _idPreviewLimit)
                TextSpan(
                  text: ' +${numbers.length - _idPreviewLimit} more',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  void finish({bool discard = false}) {
    Navigator.pop<ImportCheckResult>(
      context,
      problem != null && !refresh ? null : (plan: plan, discard: discard),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        scrollable: true,
        title: Semantics(liveRegion: true, child: Text(title)),
        content: SizedBox(
          width: 490,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.fileName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 20),
              if (findings?.spreadsheetIssues == true)
                _spreadsheetResults(findings!)
              else
                step(
                  validation,
                  'Spreadsheet validation',
                  switch (validation) {
                    _Check.passed => 'Validation passed',
                    _Check.failed =>
                      problem ??
                          '$errorCount ${errorCount == 1 ? 'error' : 'errors'} found',
                    _ => 'Checking file format and every student row…',
                  },
                  onDetails:
                      validation == _Check.failed &&
                          plan != null &&
                          errorCount > 0
                      ? finish
                      : null,
                ),
              const Divider(height: 30),
              step(duplicates, 'Compare with SMA', switch (duplicates) {
                _Check.waiting =>
                  onlyWarnings
                      ? 'Waiting for you to review the warnings'
                      : validation == _Check.failed
                      ? 'Skipped until validation passes'
                      : 'Waiting for validation',
                _Check.running =>
                  'Comparing admission numbers and student details…',
                _Check.failed => problem ?? 'Could not check for duplicates.',
                _Check.warning =>
                  errorCount > 0
                      ? 'Review the conflicting records before importing.'
                      : '$existing of $total already in SMA',
                _Check.passed => 'No existing students found',
              }),
              if (plan != null && errorCount == 0 && !onlyWarnings) ...[
                if (exact.isNotEmpty)
                  ids(
                    exact.length == 1 ? 'exact match' : 'exact matches',
                    exact,
                  ),
                if (changed.isNotEmpty) ids('with changes', changed),
                if (pending > 0) Text('$pending awaiting approval'),
                if (ready > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text('$ready new · Ready to import'),
                  ),
                if (allExact)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'Every row matches SMA exactly. There is nothing to import.',
                    ),
                  ),
              ],
            ],
          ),
        ),
        actions: checking
            ? null
            : [
                if (allExact)
                  TextButton(
                    onPressed: finish,
                    child: const Text('View matches'),
                  ),
                FilledButton(
                  onPressed: () => finish(discard: allExact),
                  child: Text(
                    refresh
                        ? 'Refresh status'
                        : problem != null
                        ? 'Close'
                        : onlyWarnings
                        ? 'View warnings'
                        : errorCount > 0
                        ? 'View errors'
                        : allExact
                        ? 'Cancel import'
                        : 'Review students',
                  ),
                ),
              ],
      ),
    );
  }
}
