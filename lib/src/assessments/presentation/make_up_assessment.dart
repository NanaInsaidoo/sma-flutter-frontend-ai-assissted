import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common/public_id.dart';
import '../../platform/presentation/document_opener.dart';
import '../../theme/app_theme.dart';
import '../data/assessment_api_client.dart';

class MakeUpPanel extends StatelessWidget {
  const MakeUpPanel({
    super.key,
    required this.api,
    required this.school,
    required this.assessment,
    required this.title,
    required this.subject,
    this.className = '',
    required this.originalDate,
    required this.teachingStart,
    required this.maxScore,
    required this.makeUps,
    required this.closed,
    required this.onChanged,
  });

  final AssessmentApiClient api;
  final String school, assessment, title, subject, className;
  final DateTime originalDate;
  final DateTime? teachingStart;
  final num maxScore;
  final List<AssessmentMakeUp> makeUps;
  final bool closed;
  final Future<void> Function() onChanged;

  Future<void> _open(BuildContext context, [int? id]) async {
    final changed = await showMakeUpAssessment(
      context: context,
      api: api,
      school: school,
      assessment: assessment,
      title: title,
      subject: subject,
      className: className,
      originalDate: originalDate,
      teachingStart: teachingStart,
      maxScore: maxScore,
      makeUpId: id,
      closed: closed,
    );
    if (changed && context.mounted) await onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final dates = MaterialLocalizations.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Make-up assessments',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                IconButton(
                  tooltip: 'How make-ups work',
                  icon: const Icon(Icons.help_outline),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (dialog) => AlertDialog(
                      title: const Text('How make-ups work'),
                      content: const SizedBox(
                        width: 430,
                        child: SingleChildScrollView(
                          child: Text(
                            'Use a make-up when a student missed the original assessment. Select only the students who missed it, choose a date and attach a different paper if needed.\n\n'
                            'Open the make-up to enter results for those students. The original score sheet shows each result once, with a Make-up link. Other students keep their marks.\n\n'
                            'A missing required CAT or exam score keeps that student’s grade incomplete. Optional work can remain pending. Students with an existing result are ineligible for a make-up.\n\n'
                            'For a generated report, use Request correction on the original score sheet.',
                          ),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialog),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: closed ? null : () => _open(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Create make-up'),
                ),
              ],
            ),
            for (final item in makeUps)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: Text('Make-up · ${dates.formatMediumDate(item.date)}'),
                subtitle: Text(
                  [
                    '${item.studentIds.length} student${item.studentIds.length == 1 ? '' : 's'}',
                    if (item.paperName.isNotEmpty) item.paperName,
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, item.id),
              ),
          ],
        ),
      ),
    );
  }
}

Future<bool> showMakeUpAssessment({
  required BuildContext context,
  required AssessmentApiClient api,
  required String school,
  required String assessment,
  required String title,
  required String subject,
  String className = '',
  required num maxScore,
  DateTime? originalDate,
  DateTime? teachingStart,
  int? makeUpId,
  bool closed = false,
}) async {
  try {
    final sheet = await api.getScoreSheet(
      customSchoolId: school,
      assessmentId: assessment,
    );
    if (!context.mounted) return false;
    final makeUps = (sheet.assessment['makeUps'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AssessmentMakeUp.fromJson);
    final existing = makeUps.where((m) => m.id == makeUpId).firstOrNull;
    if (makeUpId != null && existing == null) {
      throw const AssessmentApiException(
        'This make-up has changed. Refresh the assessment.',
      );
    }
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _MakeUpDialog(
            api: api,
            school: school,
            assessment: assessment,
            title: title,
            subject: subject,
            className: className,
            maxScore: maxScore,
            originalDate: originalDate,
            teachingStart: teachingStart,
            existing: existing,
            students: sheet.students,
            closed: closed,
          ),
        ) ??
        false;
  } on AssessmentApiException catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
    return false;
  }
}

class _MakeUpDialog extends StatefulWidget {
  const _MakeUpDialog({
    required this.api,
    required this.school,
    required this.assessment,
    required this.title,
    required this.subject,
    required this.className,
    required this.maxScore,
    required this.originalDate,
    required this.teachingStart,
    required this.existing,
    required this.students,
    required this.closed,
  });

  final AssessmentApiClient api;
  final String school, assessment, title, subject, className;
  final num maxScore;
  final DateTime? originalDate, teachingStart;
  final AssessmentMakeUp? existing;
  final List<AssessmentStudentScore> students;
  final bool closed;

  @override
  State<_MakeUpDialog> createState() => _MakeUpDialogState();
}

class _MakeUpDialogState extends State<_MakeUpDialog> {
  final _selected = <String>{};
  String _query = '';
  final _reason = TextEditingController();
  final _entries = <String, TextEditingController>{};
  late final _missing = widget.students
      .where(
        (s) =>
            s.score == null &&
            s.remarks.trim().isEmpty &&
            s.makeUpId == null &&
            !s.reportGenerated,
      )
      .toList();
  late AssessmentMakeUp? _makeUp = widget.existing;
  late DateTime _date = widget.originalDate ?? DateTime.now();
  PlatformFile? _paper;
  bool _busy = false;
  bool _changed = false;
  String? _error;
  bool get _scored => widget.maxScore > 0;
  bool get _early =>
      widget.teachingStart != null && _date.isBefore(widget.teachingStart!);
  List<AssessmentStudentScore> get _roster => widget.students
      .where((s) => _makeUp!.studentIds.contains(s.studentId))
      .toList();
  bool get _hasResults =>
      _roster.any((s) => s.score != null || s.remarks.isNotEmpty);

  @override
  void dispose() {
    _reason.dispose();
    for (final controller in _entries.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPaper() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      withData: true,
    );
    if (!mounted || result == null) return;
    final file = result.files.single;
    setState(() {
      _error = file.bytes == null || file.size > 5 * 1024 * 1024
          ? 'Choose a PDF up to 5 MB.'
          : null;
      if (_error == null) _paper = file;
    });
  }

  Future<void> _run(Future<void> Function() operation) async {
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await operation();
    } on AssessmentApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not complete the request. Try again.');
      }
    } on StateError {
      if (mounted) {
        setState(() => _error = 'Could not open the paper. Try again.');
      }
    } on UnsupportedError {
      if (mounted) {
        setState(() => _error = 'Paper preview is unavailable on this device.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final item = await widget.api.createMakeUp(
      school: widget.school,
      assessment: widget.assessment,
      date: _date,
      studentIds: _selected.toList(),
      paperName: _paper?.name,
      paper: _paper?.bytes,
      vacationOverrideReason: _early ? _reason.text.trim() : null,
    );
    if (mounted) {
      setState(() {
        _makeUp = item;
        _changed = true;
      });
    }
  }

  Future<void> _save() async {
    final scores = <Map<String, dynamic>>[];
    for (final student in _roster) {
      if (student.reportGenerated) continue;
      final text = _entries[student.studentId]!.text.trim();
      if (text.isEmpty) continue;
      final score = double.tryParse(text);
      if (_scored &&
          (score == null ||
              !score.isFinite ||
              score < 0 ||
              score > widget.maxScore)) {
        setState(
          () => _error =
              'Enter a score from 0 to ${widget.maxScore} for ${student.name}.',
        );
        return;
      }
      if (_scored ? score == student.score : text == student.remarks.trim()) {
        continue;
      }
      scores.add({
        'studentId': student.studentId,
        'score': _scored ? score : null,
        'remarks': _scored ? student.remarks : text,
      });
    }
    if (scores.isEmpty) {
      setState(() => _error = 'Enter at least one new or changed result.');
      return;
    }
    await widget.api.saveMakeUpScores(
      widget.school,
      widget.assessment,
      _makeUp!.id,
      scores,
    );
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _cancel() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Cancel this make-up?'),
        content: const Text(
          'The selected students will be available for another make-up.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Keep make-up'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Cancel make-up'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _run(() async {
      await widget.api.cancelMakeUp(
        widget.school,
        widget.assessment,
        _makeUp!.id,
      );
      if (mounted) Navigator.pop(context, true);
    });
  }

  Widget _contextCard() {
    final dates = MaterialLocalizations.of(context);
    final details = [
      widget.className,
      if (!widget.title.toLowerCase().contains(widget.subject.toLowerCase()))
        widget.subject,
      _scored ? 'Maximum ${widget.maxScore} marks' : 'Observation only',
    ].where((text) => text.isNotEmpty).join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.greenSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 17,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(details, style: const TextStyle(color: Color(0xFF375B56))),
          if (_makeUp != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(dates.formatMediumDate(_makeUp!.date)),
                if (_makeUp!.paperName.isNotEmpty)
                  TextButton.icon(
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                    label: Text(
                      _makeUp!.paperName,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: _busy
                        ? null
                        : () => _run(
                            () => loadAndOpenDocument(
                              () => widget.api.getMakeUpPaper(
                                widget.school,
                                widget.assessment,
                                _makeUp!.id,
                              ),
                              'application/pdf',
                              _makeUp!.paperName,
                            ),
                          ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _dateField() {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: _busy
          ? null
          : () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: widget.originalDate ?? DateTime(2000),
                lastDate: DateTime(2100),
              );
              if (picked != null && mounted) setState(() => _date = picked);
            },
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Make-up date',
          suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
        ),
        child: Text(MaterialLocalizations.of(context).formatMediumDate(_date)),
      ),
    );
  }

  Widget _paperField() {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: _busy ? null : () => _run(_pickPaper),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Assessment paper (optional)',
          suffixIcon: _paper == null
              ? const Icon(Icons.upload_file_outlined, size: 20)
              : IconButton(
                  tooltip: 'Remove paper',
                  onPressed: _busy ? null : () => setState(() => _paper = null),
                  icon: const Icon(Icons.close, size: 18),
                ),
        ),
        child: Text(
          _paper?.name ?? 'Choose PDF · up to 5 MB',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  Widget _studentLabel(AssessmentStudentScore student) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(student.name, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        Text(
          displayPublicId(student.studentId),
          style: const TextStyle(fontSize: 12, color: Color(0xFF536678)),
        ),
      ],
    );
  }

  Widget _sectionTitle(String title, String count) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      Text(
        count,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          color: Color(0xFF17685F),
        ),
      ),
    ],
  );

  Widget _creation() {
    if (_missing.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            const Icon(
              Icons.fact_check_outlined,
              size: 36,
              color: AppColors.green,
            ),
            const SizedBox(height: 12),
            Text(
              'No students available for a make-up',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              widget.students.isEmpty
                  ? 'There are no students on this assessment.'
                  : widget.students.every(
                      (s) => s.score != null || s.remarks.trim().isNotEmpty,
                    )
                  ? 'Every student already has a score or observation.'
                  : 'Students with missing results may already have a make-up scheduled or a report generated.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }
    final visible = _missing
        .where(
          (s) =>
              s.name.toLowerCase().contains(_query) ||
              publicIdMatches(s.studentId, _query),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth < 510) {
              return Column(
                children: [
                  _dateField(),
                  const SizedBox(height: 16),
                  _paperField(),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: _dateField()),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: _paperField()),
              ],
            );
          },
        ),
        if (_early) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _reason,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Reason for early recording',
            ),
          ),
        ],
        const SizedBox(height: 24),
        _sectionTitle(
          'Students with missing entries',
          '${_selected.length} selected',
        ),
        const SizedBox(height: 12),
        if (_missing.length > 6) ...[
          TextField(
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search by name or student ID',
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (visible.isEmpty) const Text('No matching students.'),
        for (final student in visible)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: CheckboxListTile(
              shape: RoundedRectangleBorder(
                side: BorderSide(
                  color: _selected.contains(student.studentId)
                      ? AppColors.green
                      : AppColors.border,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              selectedTileColor: AppColors.greenSoft,
              selected: _selected.contains(student.studentId),
              controlAffinity: ListTileControlAffinity.leading,
              title: _studentLabel(student),
              value: _selected.contains(student.studentId),
              onChanged: _busy
                  ? null
                  : (checked) => setState(() {
                      if (checked == true) {
                        _selected.add(student.studentId);
                      } else {
                        _selected.remove(student.studentId);
                      }
                    }),
            ),
          ),
      ],
    );
  }

  Widget _resultRow(AssessmentStudentScore student) {
    final entry = TextField(
      controller: _entries.putIfAbsent(
        student.studentId,
        () => TextEditingController(
          text: _scored ? student.score?.toString() ?? '' : student.remarks,
        ),
      ),
      readOnly: widget.closed || student.reportGenerated || _busy,
      maxLength: _scored ? null : 500,
      maxLines: _scored ? 1 : 3,
      keyboardType: _scored
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      inputFormatters: _scored
          ? [
              TextInputFormatter.withFunction(
                (previous, next) =>
                    RegExp(r'^\d{0,3}(\.\d{0,2})?$').hasMatch(next.text)
                    ? next
                    : previous,
              ),
            ]
          : null,
      decoration: InputDecoration(
        labelText: _scored ? 'Score' : 'Observation',
        suffixText: _scored ? '/ ${widget.maxScore}' : null,
        hintText: _scored ? '—' : 'What did the student demonstrate?',
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: LayoutBuilder(
        builder: (context, box) {
          final label = _studentLabel(student);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (box.maxWidth < 400 || !_scored) ...[
                label,
                const SizedBox(height: 12),
                entry,
              ] else
                Row(
                  children: [
                    Expanded(child: label),
                    const SizedBox(width: 16),
                    SizedBox(width: 160, child: entry),
                  ],
                ),
              if (student.reportGenerated)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Report generated. Use Request correction on the score sheet.',
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final existing = _makeUp;
    final editing =
        existing != null &&
        !widget.closed &&
        _roster.any((s) => !s.reportGenerated);
    return PopScope(
      canPop: !_busy && !_changed,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        contentPadding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
        title: Text(existing == null ? 'Create make-up' : 'Make-up assessment'),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _contextCard(),
                const SizedBox(height: 20),
                if (existing == null)
                  _creation()
                else ...[
                  _sectionTitle(
                    'Student results',
                    '${_roster.length} student${_roster.length == 1 ? '' : 's'}',
                  ),
                  const SizedBox(height: 6),
                  for (final student in _roster) ...[
                    const Divider(height: 1),
                    _resultRow(student),
                  ],
                  if (_roster.length != existing.studentIds.length)
                    const Text('Some students are no longer in this class.'),
                ],
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (_busy) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
        actions: [
          if (existing != null && editing && !_hasResults)
            TextButton(
              onPressed: _busy ? null : _cancel,
              child: const Text('Cancel make-up'),
            ),
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context, _changed),
            child: Text(existing == null ? 'Cancel' : 'Close'),
          ),
          if (existing == null && _missing.isNotEmpty)
            FilledButton(
              onPressed: _busy || _selected.isEmpty
                  ? null
                  : () => _run(_create),
              child: const Text('Create make-up'),
            )
          else if (editing)
            FilledButton(
              onPressed: _busy ? null : () => _run(_save),
              child: const Text('Save results'),
            ),
        ],
      ),
    );
  }
}
