import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import '../../theme/app_theme.dart';
import '../data/admissions_api_client.dart';
import 'imported_families.dart';
import 'student_import_checks.dart';
import 'register_drop_stub.dart'
    if (dart.library.html) 'register_drop_web.dart'
    as drop;

typedef RecordMap = Map<String, dynamic>;

class StudentOnboarding extends StatefulWidget {
  const StudentOnboarding({
    super.key,
    required this.school,
    required this.api,
    this.onOpenStudents,
    this.onOpenHousehold,
  });
  final String school;
  final AdmissionsApiClient api;
  final VoidCallback? onOpenStudents;
  final OpenProfileHousehold? onOpenHousehold;

  @override
  State<StudentOnboarding> createState() => _StudentOnboardingState();
}

enum _Stage { upload, check, done }

class _StudentOnboardingState extends State<StudentOnboarding> {
  RecordMap? setup;
  RecordMap plan = {};
  List<RecordMap> history = [];
  final replacements = <String, List<int>>{};
  List<RecordMap> reviewers = [];
  int get replacementCount =>
      replacements.values.fold(0, (n, rows) => n + rows.length);
  _Stage stage = _Stage.upload;
  _Stage? returnStage;
  RecordMap? previous;
  String filter = 'ALL';
  String search = '';
  String? placement;
  int sortColumn = 0;
  bool ascending = true;
  int page = 0;
  bool busy = false;
  bool checkingFile = false;
  bool showingErrors = false;
  int get pendingApprovals => plan['pendingApprovals'] as int? ?? 0;
  String? error;
  final scroll = ScrollController();
  final dropArea = GlobalKey();
  late final VoidCallback stopListening;
  static const pageSize = 25;

  AdmissionsApiClient get api => widget.api;
  String get school => widget.school;
  List<RecordMap> get files =>
      List<RecordMap>.from(plan['batches'] as List? ?? []);
  RecordMap get file => previous ?? files.first;
  String get version => plan['version'] as String;

  @override
  void initState() {
    super.initState();
    stopListening = drop.listenForDrop(dropArea, (name, bytes) {
      if (mounted && stage == _Stage.upload && pendingApprovals == 0) {
        run(() => upload(name, bytes));
      }
    });
    run(load);
  }

  @override
  void dispose() {
    stopListening();
    scroll.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        error = e.toString();
        if (scroll.hasClients) scroll.jumpTo(0);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    final current = await api.registerRequest(school, 'setup');
    final draft = await api.registerRequest(school, 'plan');
    final earlier = await api.registerList(school, 'batches');
    if (!mounted) return;
    setup = current;
    replacements.clear();
    reviewers = [];
    plan = draft;
    history = earlier;
    await _openDraft();
  }

  Future<void> _openDraft() async {
    if (pendingApprovals > 0) {
      goTo(_Stage.upload);
      return;
    }
    if (files.isNotEmpty &&
        (ImportFindings(_rows(files.first)).spreadsheetIssues ||
            _allExact(files.first))) {
      goTo(_Stage.upload);
      // The plan has already revalidated the saved file. Show the same result
      // as a fresh upload without sending it or comparing it a second time.
      await _showChecks(file['fileName'] as String, () async => plan);
      return;
    }
    goTo(files.isEmpty ? _Stage.upload : _Stage.check);
  }

  void goTo(_Stage next, {RecordMap? old}) {
    if (!mounted) return;
    setState(() {
      if (old != null && previous == null) returnStage = stage;
      stage = next;
      previous = old;
      page = 0;
      search = '';
      placement = null;
      sortColumn = 0;
      ascending = true;
      filter = next == _Stage.check && _issues(file) > 0 ? 'ERROR' : 'ALL';
      showingErrors = filter == 'ERROR' && previous == null;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> download() async {
    final bytes = await api.registerTemplate(school);
    await FilePicker.saveFile(
      fileName: '${setup!['school']} - Student register.xlsx',
      bytes: bytes,
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
    );
  }

  Future<void> chooseFile({String? replaceId}) async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'csv'],
      withData: true,
    );
    if (picked == null || !mounted) return;
    final file = picked.files.single;
    await upload(file.name, file.bytes ?? Uint8List(0), replaceId: replaceId);
  }

  Future<void> upload(String name, Uint8List bytes, {String? replaceId}) async {
    if (bytes.isEmpty) {
      await showEmptyFile(name);
      return;
    }
    String? balanceDate;
    if (name.toLowerCase().endsWith('.csv')) {
      final start = DateTime.parse(setup!['start'] as String);
      final today = DateTime.now().toUtc();
      final date = await showDatePicker(
        context: context,
        helpText: 'Balance as of',
        firstDate: start,
        lastDate: today.isBefore(start) ? start : today,
        initialDate: files.isEmpty
            ? start
            : DateTime.parse(file['balanceDate'] as String),
      );
      if (date == null || !mounted) return;
      balanceDate = date.toIso8601String().split('T').first;
    }
    Future<RecordMap> send([List<int>? mapping]) => api.uploadRegister(
      school,
      name,
      bytes,
      balanceDate: balanceDate,
      mapping: mapping,
      version: version,
      replaceId: replaceId,
    );
    Future<RecordMap?> validate() async {
      if (bytes.length > 2 * 1024 * 1024) {
        throw const AdmissionsApiException(
          'Choose one Excel or CSV file up to 2 MB.',
          statusCode: 400,
        );
      }
      final result = await send();
      if (result['headers'] is! List || !mounted) return result;
      final mapping = await showDialog<List<int>>(
        context: context,
        builder: (_) => _ColumnMapping(
          columns: List<String>.from(setup!['columns'] as List),
          headers: List<String>.from(result['headers'] as List),
        ),
      );
      if (mapping == null || !mounted) return null;
      return send(mapping);
    }

    await _showChecks(name, validate);
  }

  Future<void> _showChecks(
    String name,
    Future<RecordMap?> Function() validate,
  ) async {
    setState(() => checkingFile = true);
    final result = await showDialog<ImportCheckResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StudentImportChecks(
        fileName: name,
        validate: validate,
        match: () => api.registerRequest(school, 'plan'),
      ),
    );
    if (!mounted) return;
    setState(() => checkingFile = false);
    if (result == null) return;
    if (result.plan == null) {
      await load();
      return;
    }
    plan = result.plan!;
    replacements.clear();
    goTo(_Stage.check);
    if (result.discard) await _discardDraft(file);
  }

  Future<void> _reviewWarnings() async {
    final updated = await api.registerRequest(
      school,
      'batches/${file['id']}/review-warnings',
      method: 'POST',
      body: {'version': version},
    );
    if (!mounted) return;
    plan = updated;
    replacements.clear();
    await _openDraft();
  }

  Future<void> showEmptyFile(String name) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('No student records found'),
      content: Text(
        'Add at least one student below the column headings in $name, then upload the file again.',
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('OK'),
        ),
      ],
    ),
  );

  Future<void> confirmImport() async {
    final count = _ready(file);
    final confirmed = await showDialog<RecordMap>(
      context: context,
      builder: (_) => _Approval(
        ready: count,
        replacing: replacementCount,
        reviewers: reviewers,
      ),
    );
    if (!mounted || confirmed == null) return;
    await finishImport(confirmed);
    if (!mounted || stage != _Stage.done || replacements.isEmpty) return;
    final added = file['imported'] as int;
    final unchanged = _existing(file) - replacementCount;
    final openStudents = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Changes sent for approval'),
        content: Text(
          [
            if (added > 0) '${_students(added)} added.',
            '$replacementCount ${replacementCount == 1 ? 'replacement sent' : 'replacements sent'} for approval.',
            if (unchanged > 0) '$unchanged unchanged.',
            'Wait for all decisions before importing another file.',
          ].join(' '),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
          if (widget.onOpenStudents != null)
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Go to students'),
            ),
        ],
      ),
    );
    if (mounted && openStudents == true) _goToStudents();
  }

  Future<void> finishImport(RecordMap confirmed) async {
    final count = _ready(file);
    await run(() async {
      final response = await api.registerRequest(
        school,
        'batches/${file['id']}/import',
        method: 'POST',
        body: {
          'version': version,
          'ready': count,
          'total': file['balance'],
          'confirmed': true,
          if (replacements.isNotEmpty) ...{
            'replacements': replacements,
            ...confirmed,
          },
        },
      );
      if (!mounted) return;
      plan = response;
      goTo(_Stage.done);
    });
  }

  Future<void> cancelImport(RecordMap file) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Cancel import?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialog).colorScheme.error,
            ),
            child: const Text('Cancel import'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await run(() => _discardDraft(file));
  }

  Future<void> _discardDraft(RecordMap draft) async {
    final updated = await api.registerRequest(
      school,
      'batches/${draft['id']}',
      method: 'DELETE',
      body: {'version': version},
    );
    if (!mounted) return;
    plan = updated;
    replacements.remove(draft['id']);
    goTo(files.isEmpty ? _Stage.upload : _Stage.check);
  }

  Future<void> replaceExisting(RecordMap file) async {
    final endpoint = 'batches/${file['id']}/replacements';
    RecordMap? review;
    await run(() async {
      final latest = await api.registerRequest(school, endpoint);
      if (!mounted) return;
      if (latest['version'] != version) {
        await load();
        throw 'The records changed. Review the latest file before continuing.';
      }
      review = latest;
    });
    if (!mounted || review == null) return;
    final rows = List<RecordMap>.from(review!['students'] as List);
    if (rows.isEmpty) {
      await run(load);
      return;
    }
    reviewers = List<RecordMap>.from(review!['approvers'] as List);
    replacements[file['id'] as String] = rows
        .map((row) => row['row'] as int)
        .toList();
    await confirmImport();
    if (mounted && stage == _Stage.check) replacements.clear();
  }

  void _goToStudents() {
    Navigator.pop(context);
    widget.onOpenStudents!();
  }

  Future<void> showHistory() async {
    if (stage == _Stage.done) {
      await run(() async {
        history = await api.registerList(school, 'batches');
      });
      if (!mounted || error != null) return;
    }
    final id = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Import history'),
        content: SizedBox(
          width: 540,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: history.length,
            itemBuilder: (_, i) {
              final item = history[i];
              return ListTile(
                title: Text(item['fileName'] as String),
                subtitle: Text(
                  '${item['balanceDate']} · ${item['imported']} of ${item['total']} imported',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(dialog, item['id']),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (mounted && id != null) {
      await run(() async {
        final old = await api.registerRequest(school, 'batches/$id');
        goTo(_Stage.check, old: old);
      });
    }
  }

  void families() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ImportedFamilies(
        api: api,
        school: school,
        onOpenHousehold: widget.onOpenHousehold,
      ),
    ),
  );

  List<RecordMap> _rows(RecordMap file) =>
      List<RecordMap>.from(file['rows'] as List);
  int _ready(RecordMap file) =>
      _rows(file).where((r) => r['status'] == 'READY').length;
  int _existing(RecordMap file) =>
      _rows(file).where((r) => r['status'] == 'EXISTING').length;
  bool _changed(RecordMap row) => (row['changes'] as List?)?.isNotEmpty == true;
  bool _allExact(RecordMap file) {
    final rows = _rows(file);
    return rows.isNotEmpty &&
        rows.every(
          (row) =>
              row['status'] == 'EXISTING' &&
              !_changed(row) &&
              row['pending'] != true,
        );
  }

  int _replaceable(RecordMap file) =>
      _rows(file).where((r) => _changed(r) && r['pending'] != true).length;
  int _issues(RecordMap file) =>
      _rows(file).where((r) => (r['issues'] as List).isNotEmpty).length;
  String _money(num amount) => 'GH₵${amount.toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    final screen = Scaffold(
      appBar: AppBar(title: const Text('Import existing students')),
      body: SingleChildScrollView(
        controller: showingErrors ? null : scroll,
        primary: false,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!showingErrors) ..._feedback(),
                if (setup != null) ...[
                  Text(
                    '${setup!['school']} · ${setup!['term']} · ${setup!['year']}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                  if (previous == null && pendingApprovals == 0) ...[
                    _steps(),
                    const SizedBox(height: 22),
                  ],
                  switch (stage) {
                    _Stage.upload =>
                      pendingApprovals > 0
                          ? _awaitingApproval()
                          : _uploadPage(),
                    _Stage.check => _checkPage(),
                    _Stage.done => _donePage(),
                  },
                  if (stage == _Stage.upload && history.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const Divider(),
                    _actions([
                      TextButton.icon(
                        onPressed: busy ? null : showHistory,
                        icon: const Icon(Icons.history),
                        label: const Text('Import history'),
                      ),
                      TextButton.icon(
                        onPressed: busy ? null : families,
                        icon: const Icon(Icons.groups_outlined),
                        label: const Text(ImportedFamilies.title),
                      ),
                    ]),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (!showingErrors) return screen;
    void closeDetails() {
      if (!busy) setState(() => showingErrors = false);
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(child: screen),
        ModalBarrier(
          dismissible: !busy,
          onDismiss: closeDetails,
          color: checkingFile ? Colors.transparent : Colors.black54,
        ),
        if (!checkingFile)
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): closeDetails,
            },
            child: SafeArea(
              child: Dialog(
                insetPadding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: 1060,
                  child: SingleChildScrollView(
                    controller: scroll,
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ..._feedback(),
                        _checkPage(inDialog: true, onClose: closeDetails),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _feedback() => [
    if (busy && !checkingFile) const LinearProgressIndicator(),
    if (error != null)
      Card(
        child: ListTile(
          leading: const Icon(Icons.error_outline, color: Colors.red),
          title: Text(error!),
          trailing: TextButton(
            onPressed: busy ? null : () => run(load),
            child: const Text('Refresh'),
          ),
        ),
      ),
  ];

  Widget _steps() {
    final steps = ['Upload file', 'Review', 'Import finished'];
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final (index, title) in steps.indexed)
          DecoratedBox(
            decoration: BoxDecoration(
              color: index == stage.index
                  ? AppColors.greenSoft
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Text(
                '${index + 1}. $title',
                style: TextStyle(
                  color: index == stage.index
                      ? Theme.of(context).colorScheme.primary
                      : AppColors.muted,
                  fontWeight: index == stage.index
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _title(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 5),
      Text(subtitle, style: const TextStyle(color: AppColors.muted)),
      const SizedBox(height: 18),
    ],
  );

  Widget _awaitingApproval() => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: const Color(0xfffff8e7),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xffffdf99)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.pending_actions_outlined, color: Color(0xff92520a)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Student import awaiting approval',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                '$pendingApprovals ${pendingApprovals == 1 ? 'change needs' : 'changes need'} a decision in Requests & Approvals. '
                'You can import another file once all the decisions are recorded.',
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: busy ? null : () => run(load),
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh status'),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _uploadPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _title(
        'Add your students',
        'Upload one file at a time. You can import another file when you finish.',
      ),
      Container(
        key: dropArea,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.green, width: 1.4),
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 16),
        child: Column(
          children: [
            const Icon(
              Icons.upload_file_outlined,
              color: AppColors.green,
              size: 36,
            ),
            const SizedBox(height: 14),
            Text(
              drop.supportsDrop
                  ? 'Drop your Excel or CSV file here'
                  : 'Choose an Excel or CSV file',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Up to 5,000 students and 2 MB per file',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                FilledButton(
                  onPressed: busy ? null : () => run(chooseFile),
                  child: const Text('Choose file'),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => run(download),
                  icon: const Icon(Icons.download),
                  label: const Text('Download template'),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Before you upload',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Divider(height: 24),
              const Text(
                'Use one row per student. Include the admission number, name, birth date, gender, class and section.',
              ),
              const SizedBox(height: 12),
              const Text(
                'Use the same guardian ID and contact details for siblings, even across files.',
              ),
              const SizedBox(height: 12),
              const Text(
                'Enter what each child owes, including zero, as of the balance date in the file.',
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _actions(List<Widget> actions) => Wrap(
    alignment: WrapAlignment.end,
    spacing: 12,
    runSpacing: 10,
    children: actions,
  );

  Widget _notice(String text, {bool isError = false}) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: isError
          ? Theme.of(context).colorScheme.errorContainer
          : AppColors.greenSoft,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      text,
      style: isError
          ? TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)
          : null,
    ),
  );

  Widget _existingWarning(
    int count, {
    required bool all,
    int changed = 0,
    int pending = 0,
  }) {
    final title = count == 1
        ? 'This student is already in SMA.'
        : '${all ? 'All ' : ''}$count students are already in SMA.';
    return StudentImportWarning(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            changed > 0
                ? 'Changes detected for ${_students(changed)}. Select Replace existing to review the totals.'
                : pending > 0
                ? 'Changes for ${_students(pending)} are awaiting approval.'
                : all
                ? 'All records match exactly. There are no changes to import.'
                : 'Only new students will be added. Existing records match this file.',
          ),
        ],
      ),
    );
  }

  Widget _checkPage({bool inDialog = false, VoidCallback? onClose}) {
    final errors = _issues(file);
    final findings = ImportFindings(_rows(file));
    final warnings = findings.onlyWarnings;
    final schoolConflicts = findings.schoolConflicts > 0;
    final ready = _ready(file);
    final existing = _existing(file);
    final imported = file['imported'] as int;
    final existingOnly = existing > 0 && existing == _rows(file).length;
    final changed = _replaceable(file);
    final pending = _rows(file).where((r) => r['pending'] == true).length;
    final exact = existing - changed - pending;
    final summaryOnly = errors > 0 && previous == null && !inDialog;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _title(
                previous != null
                    ? 'Import history'
                    : errors > 0 && !summaryOnly
                    ? warnings
                          ? 'Review spreadsheet warnings'
                          : schoolConflicts
                          ? 'Resolve conflicts with SMA'
                          : findings.onlyCopies
                          ? findings.copyCount
                          : 'Fix spreadsheet errors'
                    : 'Review',
                '${file['fileName']} · ${_rows(file).length} rows · Balances as of ${file['balanceDate']}',
              ),
            ),
            if (onClose != null)
              IconButton(
                autofocus: true,
                tooltip: 'Close error details',
                icon: const Icon(Icons.close),
                onPressed: busy ? null : onClose,
              ),
          ],
        ),
        if (warnings)
          StudentImportWarning(
            child: Text(
              'Check the highlighted details in Excel. If they are correct, continue to compare the file with SMA. No students will be imported yet.',
            ),
          )
        else if (errors > 0)
          _notice(
            findings.onlyCopies
                ? '${findings.copySummary}. Keep one copy of each student in Excel and upload the corrected file. SMA comparison skipped.'
                : schoolConflicts
                ? 'The spreadsheet passed validation. Check the conflicts below against the school’s records before importing.'
                : '${errors == 1 ? '1 row needs' : '$errors rows need'} review. Correct the errors in your spreadsheet and upload it again. SMA comparison skipped.',
            isError: true,
          ),
        if (errors == 0 && existing > 0) ...[
          _existingWarning(
            existing,
            all: existingOnly,
            changed: changed,
            pending: pending,
          ),
          if (ready > 0) const SizedBox(height: 12),
        ],
        if (errors == 0 && ready > 0 && previous == null)
          _notice(
            '${_students(ready)} ready · ${_households(file['households'] as int)} · ${_money(file['balance'] as num)} owed',
          ),
        const SizedBox(height: 14),
        if (errors == 0)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in [
                ('ALL', 'All', _rows(file).length),
                ('READY', 'Ready', ready),
                ('EXISTING', 'Already exists', existing),
                if (exact > 0 && changed > 0) ('EXACT', 'Exact matches', exact),
                if (changed > 0) ('CHANGED', 'Changes found', changed),
                if (imported > 0) ('IMPORTED', 'Imported', imported),
              ])
                ChoiceChip(
                  label: Text('${item.$2} (${item.$3})'),
                  labelStyle: TextStyle(
                    color: _statusColors(item.$1)?.text,
                    fontWeight: FontWeight.w400,
                  ),
                  selectedColor: _statusColors(item.$1)?.background,
                  checkmarkColor: _statusColors(item.$1)?.text,
                  selected: filter == item.$1,
                  onSelected: (_) => setState(() {
                    filter = item.$1;
                    placement = null;
                    page = 0;
                    sortColumn = 0;
                    ascending = true;
                  }),
                ),
            ],
          ),
        if (!summaryOnly) ...[const SizedBox(height: 12), _studentTable(file)],
        const SizedBox(height: 20),
        if (!summaryOnly || !showingErrors)
          _actions([
            if (previous != null)
              TextButton(
                onPressed: busy ? null : () => goTo(returnStage!),
                child: const Text('Back'),
              ),
            if (previous == null)
              OutlinedButton.icon(
                onPressed: busy ? null : () => cancelImport(file),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                icon: const Icon(Icons.close),
                label: const Text('Cancel import'),
              ),
            if (summaryOnly)
              FilledButton(
                onPressed: busy ? null : () => goTo(_Stage.check),
                child: Text(warnings ? 'View warnings' : 'View errors'),
              )
            else if (previous == null && warnings) ...[
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => run(
                        () => chooseFile(replaceId: file['id'] as String),
                      ),
                child: const Text('Upload corrected file'),
              ),
              FilledButton(
                onPressed: busy ? null : () => run(_reviewWarnings),
                child: const Text('Continue to SMA check'),
              ),
            ] else if (previous == null && errors > 0)
              FilledButton(
                onPressed: busy
                    ? null
                    : () => run(
                        () => chooseFile(replaceId: file['id'] as String),
                      ),
                child: const Text('Upload corrected file'),
              )
            else if (previous == null && changed > 0)
              FilledButton(
                onPressed: busy ? null : () => replaceExisting(file),
                child: const Text('Replace existing'),
              )
            else if (previous == null && existingOnly && pending > 0)
              OutlinedButton.icon(
                onPressed: busy ? null : () => run(load),
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh status'),
              )
            else if (previous == null && ready > 0)
              FilledButton(
                onPressed: busy ? null : confirmImport,
                child: const Text('Confirm import'),
              ),
          ]),
      ],
    );
  }

  Widget _donePage() {
    final added = file['imported'] as int;
    final unchanged = _existing(file) - replacementCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(
          pendingApprovals > 0 ? 'Import submitted' : 'Import finished',
          file['fileName'] as String,
        ),
        if (pendingApprovals > 0) ...[
          _awaitingApproval(),
          const SizedBox(height: 16),
        ],
        _table(
          ['Students added', 'Replacements sent for approval', 'Unchanged'],
          [2, 3, 2],
          [
            [Text('$added'), Text('$replacementCount'), Text('$unchanged')],
          ],
        ),
        if (added > 0) ...[
          const SizedBox(height: 16),
          _notice(
            'Opening balances recorded · ${_money(file['balance'] as num)}',
          ),
        ],
        const SizedBox(height: 20),
        _actions([
          TextButton(
            onPressed: busy ? null : showHistory,
            child: const Text('Import history'),
          ),
          if (pendingApprovals == 0)
            OutlinedButton(
              onPressed: busy ? null : () => run(load),
              child: const Text('Import another file'),
            ),
          if (widget.onOpenStudents != null)
            OutlinedButton(
              onPressed: busy ? null : _goToStudents,
              child: const Text('Go to students'),
            ),
          FilledButton.icon(
            onPressed: busy ? null : families,
            icon: const Icon(Icons.groups_outlined),
            label: const Text(ImportedFamilies.title),
          ),
        ]),
      ],
    );
  }

  Widget _studentTable(RecordMap file) {
    final errors = filter == 'ERROR';
    final visible = <RecordMap>[];
    final placements = <String>{};
    for (final r in _rows(file)) {
      if (errors && (r['issues'] as List).isEmpty) continue;
      final matches = switch (filter) {
        'ALL' || 'ERROR' => true,
        'CHANGED' => _changed(r) && r['pending'] != true,
        'EXACT' =>
          r['status'] == 'EXISTING' && !_changed(r) && r['pending'] != true,
        _ => r['status'] == filter,
      };
      if (!matches) continue;
      final values = r['values'] as List;
      final section = '${values[6]} · ${values[7]}';
      if (values[6] != '' && values[7] != '') placements.add(section);
      if (placement != null && placement != section) continue;
      if (search.isNotEmpty &&
          !values.join(' ').toLowerCase().contains(search)) {
        continue;
      }
      visible.add(r);
    }
    final options = placements.toList()..sort();
    visible.sort((a, b) {
      final x = a['values'] as List;
      final y = b['values'] as List;
      int compare(int start, int end) => x
          .sublist(start, end)
          .join(' ')
          .toLowerCase()
          .compareTo(y.sublist(start, end).join(' ').toLowerCase());
      final result = switch (sortColumn) {
        0 => (a['row'] as int).compareTo(b['row']),
        1 => compare(1, 4),
        2 when errors => _problem(a).compareTo(_problem(b)),
        2 => compare(6, 8),
        3 => compare(9, 11),
        4 => (_amount(x) ?? -1).compareTo(_amount(y) ?? -1),
        _ => _statusText(a).compareTo(_statusText(b)),
      };
      if (result != 0) return ascending ? result : -result;
      return (a['row'] as int).compareTo(b['row']);
    });
    final headers = errors
        ? ['Row', 'Student', 'Details']
        : [
            'Row',
            'Student',
            'Grade / section',
            'Guardian',
            'Amount owed',
            'Status',
          ];
    final widths = errors ? [1, 3, 7] : [1, 3, 3, 3, 2, 3];
    final first = page * pageSize;
    final entries = visible.skip(first).take(pageSize).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            SizedBox(
              width: 360,
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search student, admission number or guardian',
                ),
                onChanged: (value) => setState(() {
                  search = value.trim().toLowerCase();
                  page = 0;
                }),
              ),
            ),
            SizedBox(
              width: 250,
              child: DropdownButtonFormField<String>(
                key: ValueKey(filter),
                isExpanded: true,
                value: placement ?? '',
                decoration: const InputDecoration(labelText: 'Grade / section'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('All sections'),
                  ),
                  for (final option in options)
                    DropdownMenuItem(
                      value: option,
                      child: Text(option, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) => setState(() {
                  placement = value == '' ? null : value;
                  page = 0;
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text('No students match this view.'),
            ),
          )
        else
          _table(headers, widths, [
            for (final row in entries) _studentCells(row, errors),
          ], sortable: true),
        if (visible.length > pageSize)
          _actions([
            TextButton(
              onPressed: page > 0 ? () => _changePage(page - 1) : null,
              child: const Text('Previous'),
            ),
            Text('${first + 1}–${first + entries.length} of ${visible.length}'),
            TextButton(
              onPressed: first + entries.length < visible.length
                  ? () => _changePage(page + 1)
                  : null,
              child: const Text('Next'),
            ),
          ]),
      ],
    );
  }

  void _changePage(int index) {
    setState(() => page = index);
    scroll.jumpTo(0);
  }

  num? _amount(List values) =>
      num.tryParse((values[14] as String).replaceAll(',', ''));

  ({Color background, Color text})? _statusColors(String status) =>
      switch (status) {
        'READY' => (
          background: AppColors.greenSoft,
          text: const Color(0xff096c5f),
        ),
        'EXISTING' || 'CHANGED' || 'EXACT' => (
          background: const Color(0xfffff5d9),
          text: const Color(0xff92520a),
        ),
        _ => null,
      };

  String _statusText(RecordMap row) => switch (row['status']) {
    'READY' => 'Ready',
    'EXISTING' when row['pending'] == true =>
      'Already exists (awaiting approval)',
    'EXISTING' when _changed(row) => 'Already exists (changes detected)',
    'EXISTING' => 'Already exists (exact match)',
    'IMPORTED' => 'Imported',
    _ => 'Needs correction',
  };

  String _problem(RecordMap row) => List<RecordMap>.from(row['issues'] as List)
      .map(
        (issue) =>
            '${spreadsheetCell(issue['column'] as int, row['row'] as int)}  ${issue['warning'] == true ? 'Warning · ' : ''}${issue['message']}',
      )
      .join('\n');

  List<Widget> _studentCells(RecordMap row, bool errors) {
    final v = List<String>.from(row['values'] as List);
    final name = v.sublist(1, 4).where((s) => s.isNotEmpty).join(' ');
    final amount = _amount(v);
    final colors = _statusColors(row['status'] as String);
    return [
      Text('${row['row']}'),
      Text('${name.isEmpty ? 'Name missing' : name}\n${v[0]}'),
      if (errors)
        Text(_problem(row))
      else ...[
        Text('${v[6]} · ${v[7]}'),
        Text('${v[9]} ${v[10]}\n${v[8]}'),
        Text(amount == null ? '—' : _money(amount)),
        if (colors != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: colors.background,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _statusText(row),
              style: TextStyle(fontWeight: FontWeight.w400, color: colors.text),
            ),
          )
        else
          Text(_statusText(row)),
      ],
    ];
  }

  Widget _table(
    List<String> headers,
    List<int> widths,
    List<List<Widget>> rows, {
    bool sortable = false,
  }) {
    final style = Theme.of(context).textTheme.titleSmall;
    Widget heading(int i) {
      if (!sortable) return Text(headers[i], style: style);
      final active = sortColumn == i;
      return InkWell(
        onTap: () => setState(() {
          ascending = active ? !ascending : true;
          sortColumn = i;
          page = 0;
        }),
        child: Row(
          children: [
            Flexible(child: Text(headers[i], style: style)),
            const SizedBox(width: 4),
            Icon(
              active
                  ? (ascending ? Icons.arrow_upward : Icons.arrow_downward)
                  : Icons.unfold_more,
              size: 16,
              color: active ? AppColors.green : AppColors.muted,
            ),
          ],
        ),
      );
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 700) {
            return Column(
              children: [
                if (sortable)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 10,
                      children: [
                        for (final (i, _) in headers.indexed)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [Flexible(child: heading(i))],
                          ),
                      ],
                    ),
                  ),
                for (final (i, cells) in rows.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        for (final (j, cell) in cells.indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: Text(headers[j], style: style)),
                                Expanded(flex: 2, child: cell),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          }
          TableRow line(List<Widget> cells, {bool heading = false}) => TableRow(
            decoration: BoxDecoration(
              color: heading ? const Color(0xfff3f6f6) : Colors.white,
              border: Border(
                bottom: BorderSide(
                  color: Theme.of(context).dividerColor.withAlpha(80),
                ),
              ),
            ),
            children: [
              for (final cell in cells)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 13,
                  ),
                  child: cell,
                ),
            ],
          );
          return Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            columnWidths: {
              for (final (i, w) in widths.indexed)
                i: FlexColumnWidth(w.toDouble()),
            },
            children: [
              line([
                for (final (i, _) in headers.indexed) heading(i),
              ], heading: true),
              for (final cells in rows) line(cells),
            ],
          );
        },
      ),
    );
  }
}

class _ColumnMapping extends StatefulWidget {
  const _ColumnMapping({required this.headers, required this.columns});
  final List<String> headers, columns;
  @override
  State<_ColumnMapping> createState() => _ColumnMappingState();
}

class _ColumnMappingState extends State<_ColumnMapping> {
  late final mapping = widget.columns
      .map((col) => widget.headers.indexOf(col))
      .toList();
  @override
  Widget build(BuildContext context) {
    final selected = mapping.where((i) => i >= 0).toList();
    final valid =
        selected.toSet().length == selected.length &&
        mapping.indexed.every((p) => p.$2 >= 0 || p.$1 == 2 || p.$1 == 13);
    return AlertDialog(
      title: const Text('Match CSV columns'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            children: [
              for (final (i, label) in widget.columns.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: DropdownButtonFormField<int>(
                    isExpanded: true,
                    value: mapping[i],
                    decoration: InputDecoration(labelText: label),
                    items: [
                      DropdownMenuItem(
                        value: -1,
                        child: Text(
                          i == 2 || i == 13
                              ? 'Skip optional field'
                              : 'Choose a column',
                        ),
                      ),
                      for (final (j, name) in widget.headers.indexed)
                        DropdownMenuItem(
                          value: j,
                          child: Text(
                            '${j + 1}. $name',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => setState(() => mapping[i] = value!),
                  ),
                ),
              if (!valid)
                const Text('Match each required field to a different column.'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: valid ? () => Navigator.pop(context, mapping) : null,
          child: const Text('Review rows'),
        ),
      ],
    );
  }
}

class _Approval extends StatefulWidget {
  const _Approval({
    required this.ready,
    required this.replacing,
    required this.reviewers,
  });
  final int ready, replacing;
  final List<RecordMap> reviewers;
  @override
  State<_Approval> createState() => _ApprovalState();
}

class _ApprovalState extends State<_Approval> {
  late int? approver = widget.reviewers.length == 1
      ? widget.reviewers.first['id'] as int
      : null;
  String reason = '';
  @override
  Widget build(BuildContext context) {
    final changes = widget.replacing > 0;
    final canSubmit = changes
        ? approver != null && reason.length >= 5
        : widget.ready > 0;
    return AlertDialog(
      title: Text(changes ? 'Replace existing' : 'Confirm import'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.ready > 0)
                Text(
                  '${_students(widget.ready)} will be imported.',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              if (changes) ...[
                if (widget.ready > 0) const Divider(height: 24),
                Text(
                  '${widget.replacing} ${widget.replacing == 1 ? 'record will' : 'records will'} be replaced after approval.',
                ),
                const SizedBox(height: 16),
                if (widget.reviewers.isEmpty)
                  const Text(
                    'Another authorized administrator is required to approve these changes.',
                  )
                else ...[
                  DropdownButtonFormField<int>(
                    value: approver,
                    decoration: const InputDecoration(labelText: 'Approver'),
                    items: [
                      for (final user in widget.reviewers)
                        DropdownMenuItem(
                          value: user['id'] as int,
                          child: Text(user['name'] as String),
                        ),
                    ],
                    onChanged: (value) => setState(() => approver = value),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Reason for changes',
                      hintText: 'Enter at least 5 characters',
                    ),
                    maxLength: 1000,
                    onChanged: (text) => setState(() => reason = text.trim()),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Back'),
        ),
        FilledButton(
          onPressed: canSubmit
              ? () => Navigator.pop(context, <String, dynamic>{
                  if (changes) 'approverId': approver,
                  if (changes) 'reason': reason,
                })
              : null,
          child: Text(
            changes
                ? widget.ready == 0
                      ? 'Send for approval'
                      : 'Import and send for approval'
                : 'Import',
          ),
        ),
      ],
    );
  }
}

String _students(int count) => '$count ${count == 1 ? 'student' : 'students'}';
String _households(int count) =>
    '$count ${count == 1 ? 'household' : 'households'}';
