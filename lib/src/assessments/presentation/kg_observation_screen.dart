import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../data/assessment_api_client.dart';

const _notAssessed = 'N';

class KgObservationScreen extends StatefulWidget {
  const KgObservationScreen({
    super.key,
    required this.api,
    required this.schoolId,
    this.setup,
    this.streamId,
    this.subjectId,
    this.showMotorNotes = true,
    this.onReviewClass,
  });
  final AssessmentApiClient api;
  final String schoolId;
  final AssessmentFormSetup? setup;
  final int? streamId;
  final int? subjectId;
  final bool showMotorNotes;
  final ValueChanged<AssessmentStreamOption>? onReviewClass;

  @override
  State<KgObservationScreen> createState() => _KgObservationScreenState();
}

class _KgObservationScreenState extends State<KgObservationScreen> {
  AssessmentFormSetup? _setup;
  List<Map<String, dynamic>> _options = [];

  final _horizontal = ScrollController();
  int? _stream;
  bool _loading = true;
  String? _error;
  String? _earlyReason;
  List<_Pupil> _pupils = [];

  List<AssessmentStreamOption> get _classes => (_setup?.streams ?? [])
      .where((item) => item.gradeLevelId == 1 || item.gradeLevelId == 2)
      .toList();
  List<AssessmentSubjectOption> get _areas {
    final stream = _classes.where((item) => item.id == _stream).firstOrNull;
    final areas = (_setup?.subjects ?? [])
        .where(
          (item) =>
              item.gradeLevelId == stream?.gradeLevelId &&
              item.isAvailableIn(_stream),
        )
        .toList();
    final selected = areas.indexWhere((area) => area.id == widget.subjectId);
    if (selected > 0) areas.insert(0, areas.removeAt(selected));
    return areas;
  }

  AssessmentStreamOption? get _class =>
      _classes.where((c) => c.id == _stream).firstOrNull;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _horizontal.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      _setup ??= widget.setup ?? await widget.api.getFormSetup(widget.schoolId);
      if (!mounted) return;
      if (_options.isEmpty) {
        final reference = await widget.api.getHandbookReference();
        if (!mounted) return;
        _options = (reference['kgRatings'] as List)
            .cast<Map<String, dynamic>>();
      }
      _stream ??=
          _classes.where((c) => c.id == widget.streamId).firstOrNull?.id ??
          _classes.firstOrNull?.id;
      final areas = _areas;
      final rosters = await Future.wait([
        for (final area in areas)
          widget.api.getKgObservations(
            schoolId: widget.schoolId,
            streamId: _stream!,
            subjectId: area.id,
            term: _setup!.termSequence,
            academicYearId: _setup!.academicYearId,
          ),
      ]);
      if (!mounted) return;
      final pupils = <String, _Pupil>{};
      for (int i = 0; i < areas.length; i++) {
        for (final row in rosters[i]) {
          final id = row['studentId'].toString();
          final pupil = pupils.putIfAbsent(
            id,
            () => _Pupil(id, row['studentName'].toString()),
          );
          pupil.subjects[areas[i].id] = row;
        }
      }
      if (pupils.values.any((p) => p.subjects.length != areas.length)) {
        throw const AssessmentApiException(
          'The class list changed while loading. Please try again.',
        );
      }
      setState(() {
        _pupils = pupils.values.toList();
        _loading = false;
      });
    } on AssessmentApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _open(_Pupil pupil, AssessmentSubjectOption area) async {
    final row = pupil.subjects[area.id]!;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RatingEditor(
        row: row,
        subject: area.name,
        options: _options,
        setup: _setup!,
        reason: _earlyReason,
        onSave: (rating, comment, reason) async {
          await widget.api.saveKgObservations(
            schoolId: widget.schoolId,
            streamId: _stream!,
            subjectId: area.id,
            term: _setup!.termSequence,
            academicYearId: _setup!.academicYearId,
            entries: [
              {'studentId': pupil.id, 'rating': rating, 'observation': comment},
            ],
            vacationOverrideReason: reason,
          );
          _earlyReason = reason;
          row['rating'] = rating;
          row['observation'] = comment;
        },
      ),
    );
    if (mounted && saved == true) setState(() {});
  }

  Future<void> _openMotorNote(_Pupil pupil) async {
    final stream = _stream!;
    final setup = _setup!;
    try {
      final note = await widget.api.getKgMotorNote(
        schoolId: widget.schoolId,
        streamId: stream,
        studentId: pupil.id,
        term: setup.termSequence,
        academicYearId: setup.academicYearId,
      );
      if (!mounted || _stream != stream) return;
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _RatingEditor(
          row: {...note, 'studentId': pupil.id, 'studentName': pupil.name},
          subject: 'Motor skills',
          options: const [],
          setup: setup,
          reason: _earlyReason,
          observationOnly: true,
          onSave: (_, comment, reason) async {
            await widget.api.saveKgMotorNote(
              schoolId: widget.schoolId,
              streamId: stream,
              studentId: pupil.id,
              term: setup.termSequence,
              academicYearId: setup.academicYearId,
              observation: comment,
              vacationOverrideReason: reason,
            );
            _earlyReason = reason;
          },
        ),
      );
    } on AssessmentApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  static const _teal = Color(0xff104e47);
  static const _line = AppColors.border;
  static const _ink = AppColors.text;

  @override
  Widget build(BuildContext context) {
    final areas = _areas;
    final total = areas.length * _pupils.length;
    final counts = <String, int>{};
    int complete = 0;
    int entered = 0;
    for (final pupil in _pupils) {
      if (pupil.remaining == 0) complete++;
      for (final row in pupil.subjects.values) {
        final code = row['rating'] as String?;
        if (code == null) continue;
        counts[code] = (counts[code] ?? 0) + 1;
        entered++;
      }
    }
    final left = total - entered;
    final ready =
        total > 0 &&
        left == 0 &&
        !_loading &&
        _error == null &&
        !_setup!.termClosed;
    final wide = MediaQuery.sizeOf(context).width >= 780;
    final showReview =
        widget.onReviewClass != null &&
        total > 0 &&
        !_loading &&
        _error == null &&
        !_setup!.termClosed;
    final reviewButton = FilledButton(
      onPressed: ready ? () => widget.onReviewClass!(_class!) : null,
      child: const Text('Submit class for review'),
    );
    final remaining = '$left rating${left == 1 ? '' : 's'} left';
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.text,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 84,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _class?.label ?? 'KG',
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            Text(
              'Term progress ratings · ${_setup?.termName ?? ''}',
              style: const TextStyle(fontSize: 14),
            ),
          ],
        ),
        actions: [
          if (wide && showReview) ...[
            if (left > 0)
              Text(remaining, style: const TextStyle(color: AppColors.text)),
            const SizedBox(width: 16),
            reviewButton,
            const SizedBox(width: 8),
          ],
          IconButton(
            tooltip: 'Rating guide',
            icon: const Icon(Icons.help_outline),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Choosing a final rating'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Consider how independently the child applies the skill. Assignment scores do not set the final rating.',
                    ),
                    for (final option in _options)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          "${option['label']} · ${option['description']}",
                        ),
                      ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!),
                  TextButton(onPressed: _load, child: const Text('Try again')),
                ],
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_classes.length > 1 && widget.streamId == null)
                    DropdownButton<int>(
                      value: _stream,
                      items: [
                        for (final c in _classes)
                          DropdownMenuItem(value: c.id, child: Text(c.label)),
                      ],
                      onChanged: (value) {
                        _stream = value;
                        _earlyReason = null;
                        _load();
                      },
                    ),
                  if (_setup!.termClosed)
                    const Text('This term is closed. Ratings are read only.')
                  else if (showReview && !wide)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          reviewButton,
                          Text(
                            left > 0
                                ? remaining
                                : 'Continue to class evaluations and confirm submission.',
                          ),
                        ],
                      ),
                    ),
                  if (_pupils.isEmpty)
                    Text(
                      _class == null
                          ? 'No KG classes available.'
                          : areas.isEmpty
                          ? 'No subjects assigned to this class.'
                          : 'No pupils enrolled.',
                    )
                  else ...[
                    LayoutBuilder(
                      builder: (context, size) {
                        final columns = size.maxWidth >= 960
                            ? _options.length + 2
                            : size.maxWidth >= 520
                            ? 3
                            : 2;
                        final width =
                            (size.maxWidth - 12 * (columns - 1)) / columns;
                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _summary(
                              'Ratings entered',
                              '$entered of $total',
                              width,
                            ),
                            _summary(
                              'Pupils complete',
                              '$complete of ${_pupils.length}',
                              width,
                            ),
                            for (final option in _options)
                              _summary(
                                option['label'].toString(),
                                '${counts[option['code']] ?? 0}',
                                width,
                                option['code'] as String,
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                    _grid(areas),
                    const SizedBox(height: 16),
                    const Text(
                      'Select a rating to review the pupil’s work and report comment. Choose Rate to enter a missing rating.',
                      style: TextStyle(color: Color(0xff435e59)),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _summary(String title, String value, double width, [String? code]) =>
      Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: _fill(code),
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(color: _ink)),
            Text(
              value,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: _ink,
                height: 1.2,
              ),
            ),
          ],
        ),
      );

  Color _fill(String? code) => switch (code) {
    'G' => const Color(0xffffe5a1),
    'S' => const Color(0xffe0e5eb),
    'B' => const Color(0xfff4d2ba),
    _notAssessed => AppColors.greenSoft,
    _ => Colors.white,
  };

  Widget _name(_Pupil pupil) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        pupil.name,
        style: const TextStyle(color: _ink, fontWeight: FontWeight.bold),
      ),
      Text(
        pupil.id,
        style: const TextStyle(fontSize: 12, color: Color(0xff435e59)),
      ),
      if (widget.showMotorNotes)
        TextButton.icon(
          key: ValueKey('kg-motor-${pupil.id}'),
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: () => _openMotorNote(pupil),
          icon: const Icon(Icons.notes_outlined, size: 16),
          label: const Text('Motor skills'),
        ),
    ],
  );

  Widget _status(_Pupil pupil) => Text(
    pupil.remaining == 0 ? 'Complete' : '${pupil.remaining} left',
    textAlign: TextAlign.center,
    style: TextStyle(
      fontWeight: FontWeight.bold,
      color: pupil.remaining == 0 ? _teal : const Color(0xff8a4807),
    ),
  );

  Widget _compactGrid(List<AssessmentSubjectOption> areas) => Column(
    children: [
      for (final pupil in _pupils)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _line),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: _name(pupil)),
                  _status(pupil),
                ],
              ),
              const SizedBox(height: 8),
              for (final area in areas)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        area.name,
                        style: const TextStyle(color: _ink),
                      ),
                    ),
                    _cell(pupil, area),
                  ],
                ),
            ],
          ),
        ),
    ],
  );

  Widget _grid(List<AssessmentSubjectOption> areas) => LayoutBuilder(
    builder: (context, size) {
      if (size.maxWidth < 740) return _compactGrid(areas);
      final minimum = 340.0 + areas.length * 160.0;
      final width = size.maxWidth > minimum ? size.maxWidth : minimum;
      Widget heading(String name) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
        child: Text(
          name,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.bold, color: _ink),
        ),
      );
      return Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Scrollbar(
          controller: _horizontal,
          thumbVisibility: minimum > size.maxWidth,
          child: SingleChildScrollView(
            controller: _horizontal,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              child: Table(
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                columnWidths: const {0: FixedColumnWidth(220)},
                border: const TableBorder(
                  horizontalInside: BorderSide(color: _line),
                ),
                children: [
                  TableRow(
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(left: 20),
                        child: Text(
                          'Pupil',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: _ink,
                          ),
                        ),
                      ),
                      for (final area in areas) heading(area.name),
                      heading('Ratings'),
                    ],
                  ),
                  for (final pupil in _pupils)
                    TableRow(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          child: _name(pupil),
                        ),
                        for (final area in areas) _cell(pupil, area),
                        _status(pupil),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _cell(_Pupil pupil, AssessmentSubjectOption area) {
    final row = pupil.subjects[area.id]!;
    final code = row['rating'] as String?;
    final locked = _setup!.termClosed || row['reportGenerated'] == true;
    final label =
        _options
            .where((o) => o['code'] == code)
            .firstOrNull?['label']
            ?.toString() ??
        (locked ? 'View' : 'Rate');
    final color = switch (code) {
      'G' => const Color(0xff725000),
      'S' => const Color(0xff34414f),
      'B' => const Color(0xff813d14),
      _ => _teal,
    };
    final button = Semantics(
      label: '${pupil.name}, ${area.name}',
      child: OutlinedButton(
        key: ValueKey('kg-cell-${pupil.id}-${area.id}'),
        onPressed: () => _open(pupil, area),
        style: OutlinedButton.styleFrom(
          backgroundColor: _fill(code),
          foregroundColor: color,
          side: label == 'Rate' ? BorderSide.none : BorderSide(color: color),
          minimumSize: const Size(104, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        child: Text(label),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: label == 'Rate'
            ? CustomPaint(painter: const _RateOutline(), child: button)
            : button,
      ),
    );
  }
}

class _RateOutline extends CustomPainter {
  const _RateOutline();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.5),
          Radius.circular(size.height / 2),
        ),
      );
    final paint = Paint()
      ..color = _KgObservationScreenState._teal
      ..style = PaintingStyle.stroke;
    final outline = path.computeMetrics().first;
    for (double start = 0; start < outline.length; start += 6) {
      canvas.drawPath(outline.extractPath(start, start + 3), paint);
    }
  }

  @override
  bool shouldRepaint(_RateOutline oldDelegate) => false;
}

class _Pupil {
  _Pupil(this.id, this.name);
  final String id;
  final String name;
  final subjects = <int, Map<String, dynamic>>{};
  int get remaining => subjects.values.where((r) => r['rating'] == null).length;
}

class _RatingEditor extends StatefulWidget {
  const _RatingEditor({
    this.observationOnly = false,
    required this.row,
    required this.subject,
    required this.options,
    required this.setup,
    required this.reason,
    required this.onSave,
  });
  final Map<String, dynamic> row;
  final String subject;
  final bool observationOnly;
  final List<Map<String, dynamic>> options;
  final AssessmentFormSetup setup;
  final String? reason;
  final Future<void> Function(String? rating, String comment, String? reason)
  onSave;

  @override
  State<_RatingEditor> createState() => _RatingEditorState();
}

class _RatingEditorState extends State<_RatingEditor> {
  late String? _rating = widget.row['rating'] as String?;
  bool get _unassessed => _rating == _notAssessed;
  late final _note = TextEditingController(
    text: widget.row['rating'] == _notAssessed
        ? null
        : widget.row['observation']?.toString(),
  );
  late final _assessmentReason = TextEditingController(
    text: widget.row['rating'] == _notAssessed
        ? widget.row['observation']?.toString()
        : null,
  );
  late final _reason = TextEditingController(text: widget.reason);
  late bool _needsReason =
      widget.setup.teachingStartDate?.isAfter(DateTime.now()) ?? false;
  bool _saving = false;
  String? _error;
  String? _reasonError;
  String? _assessmentReasonError;
  bool get _locked =>
      widget.setup.termClosed || widget.row['reportGenerated'] == true;

  @override
  void dispose() {
    _note.dispose();
    _assessmentReason.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final comment = (_unassessed ? _assessmentReason : _note).text.trim();
    if (widget.observationOnly && comment.isEmpty) {
      setState(() => _assessmentReasonError = 'Enter an observation.');
      return;
    }
    if (_unassessed && comment.isEmpty) {
      setState(
        () =>
            _assessmentReasonError = 'Explain why the pupil was not assessed.',
      );
      return;
    }
    if (_needsReason && _reason.text.trim().length < 5) {
      setState(() => _reasonError = 'Enter at least 5 characters.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _rating,
        comment,
        _needsReason ? _reason.text.trim() : null,
      );
      if (mounted) Navigator.pop(context, true);
    } on AssessmentApiException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          if (error.message.toLowerCase().contains('teaching begins')) {
            _needsReason = true;
            _reasonError = error.message;
          } else {
            _error = error.message;
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final id = row['studentId'].toString();
    final work = (row['work'] as List? ?? const []).whereType<Map>();
    final locked = _locked || _saving;
    final startDate = widget.setup.teachingStartDate;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.all(12),
        title: Text('${row['studentName']} · ${widget.subject}'),
        content: SizedBox(
          width: 580,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(id, style: const TextStyle(color: Color(0xFF536574))),
                const SizedBox(height: 22),
                if (widget.observationOnly)
                  const Text(
                    'Describe the child’s movement, coordination or use of tools. This optional note appears on the terminal report.',
                  )
                else ...[
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Work this term',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      if (work.isNotEmpty)
                        const Expanded(
                          child: Text(
                            'Score / Observation',
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (work.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'No assignments recorded for this learning area yet.',
                      ),
                    ),
                  for (final item in work) ...[
                    const Divider(height: 20),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            item['title']?.toString() ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          item['score'] == null
                              ? 'Observation only'
                              : "${item['score']} / ${item['maxScore']}",
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF24665E),
                          ),
                        ),
                      ],
                    ),
                    if (item['date'] != null)
                      Text(
                        item['date'].toString(),
                        style: const TextStyle(
                          color: Color(0xFF536574),
                          fontSize: 13,
                        ),
                      ),
                    if ((item['skill'] ?? '').toString().isNotEmpty)
                      Text("Skill · ${item['skill']}"),
                    if ((item['observation'] ?? '').toString().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(item['observation'].toString()),
                      ),
                  ],
                  const Divider(height: 32),
                  const Text(
                    'Terminal report',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ],
                if (row['reportGenerated'] == true)
                  const Text('Locked because a report has been generated.'),
                if (widget.subject == 'Language and Literacy' && !locked) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Review how the child communicates in English and the Ghanaian language taught. Include progress in both languages in your comment.',
                  ),
                ],
                const SizedBox(height: 14),
                if (!widget.observationOnly) ...[
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('kg-rating-$id'),
                      value: _rating,
                      decoration: const InputDecoration(
                        labelText: 'Final subject rating',
                      ),
                      items: [
                        for (final item in widget.options)
                          DropdownMenuItem(
                            value: item['code'].toString(),
                            child: Text(item['label'].toString()),
                          ),
                      ],
                      onChanged: locked
                          ? null
                          : (value) => setState(() {
                              _rating = value;
                              _assessmentReasonError = null;
                            }),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                TextField(
                  key: ValueKey(
                    _unassessed ? 'kg-unassessed-$id' : 'kg-note-$id',
                  ),
                  controller: _unassessed ? _assessmentReason : _note,
                  readOnly: locked,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 1000,
                  onChanged: (_) {
                    if (_assessmentReasonError != null) {
                      setState(() => _assessmentReasonError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: widget.observationOnly
                        ? 'Motor skills observation'
                        : _unassessed
                        ? 'Reason for not assessing (required)'
                        : 'Comment for the terminal report',
                    floatingLabelBehavior: _unassessed
                        ? FloatingLabelBehavior.always
                        : FloatingLabelBehavior.auto,
                    hintText: widget.observationOnly
                        ? 'e.g. Balances on one foot without help.'
                        : _unassessed
                        ? 'e.g. The pupil joined after the last activity.'
                        : 'Describe what the child can do and any help needed.',
                    helperText: _unassessed
                        ? 'This reason appears on the terminal report.'
                        : null,
                    helperMaxLines: 2,
                    errorText: _assessmentReasonError,
                    errorMaxLines: 2,
                  ),
                ),
                if (_needsReason && !_locked) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _reason,
                    readOnly: _saving,
                    maxLength: 500,
                    onChanged: (_) {
                      if (_reasonError != null) {
                        setState(() => _reasonError = null);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Reason for early recording',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText:
                          'e.g. We assessed the pupil during orientation.',
                      hintMaxLines: 2,
                      helperText: startDate == null
                          ? null
                          : 'Teaching begins on ${MaterialLocalizations.of(context).formatMediumDate(startDate)}.',
                      helperMaxLines: 2,
                      errorText: _reasonError,
                      errorMaxLines: 3,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text(_locked ? 'Close' : 'Cancel'),
          ),
          if (!_locked)
            FilledButton(
              onPressed: _saving || (!widget.observationOnly && _rating == null)
                  ? null
                  : _save,
              child: Text(
                _saving
                    ? 'Saving…'
                    : widget.observationOnly
                    ? 'Save observation'
                    : 'Save rating',
              ),
            ),
        ],
      ),
    );
  }
}
