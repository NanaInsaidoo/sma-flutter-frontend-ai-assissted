import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../data/admissions_api_client.dart';
import 'imported_families.dart';

typedef RecordMap = Map<String, dynamic>;

class StudentOnboarding extends StatefulWidget {
  const StudentOnboarding({
    super.key,
    required this.school,
    required this.api,
    this.onOpenHousehold,
  });
  final OpenProfileHousehold? onOpenHousehold;
  final String school;
  final AdmissionsApiClient api;

  @override
  State<StudentOnboarding> createState() => _StudentOnboardingState();
}

class _StudentOnboardingState extends State<StudentOnboarding> {
  RecordMap? setup;
  List<RecordMap> batches = [];
  RecordMap? batch;
  String filter = 'ERROR';
  bool busy = false;
  String? error;
  final scroll = ScrollController();

  AdmissionsApiClient get api => widget.api;
  String get school => widget.school;
  List<String> get columns => List<String>.from(setup!['columns'] as List);
  List<RecordMap> get rows => List<RecordMap>.from(batch!['rows'] as List);
  List<RecordMap> get ready =>
      rows.where((r) => r['status'] == 'READY').toList();
  int get pending =>
      rows.where((r) => ['ERROR', 'HELD'].contains(r['status'])).length;
  int get existing => rows.where((r) => r['status'] == 'EXISTING').length;
  String get path => 'batches/${batch!['id']}';

  @override
  void initState() {
    super.initState();
    run(load);
  }

  @override
  void dispose() {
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
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    final current = await api.registerRequest(school, 'setup');
    final recent = await api.registerList(school, 'batches');
    if (!mounted) return;
    setup = current;
    batches = recent;
    batch = null;
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void showBatch(RecordMap review) {
    if (!mounted) return;
    batch = review;
    filter = pending > 0
        ? 'ERROR'
        : ready.isNotEmpty
        ? 'READY'
        : existing > 0
        ? 'EXISTING'
        : 'IMPORTED';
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

  Future<void> upload() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'csv'],
      withData: true,
    );
    if (picked == null || !mounted) return;
    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty || bytes.length > 2 * 1024 * 1024) {
      throw const AdmissionsApiException(
        'Choose a non-empty register up to 2 MB.',
      );
    }
    String? balanceDate;
    if (file.name.toLowerCase().endsWith('.csv')) {
      final start = DateTime.parse(setup!['start'] as String);
      final today = DateTime.now().toUtc();
      final date = await showDatePicker(
        context: context,
        helpText: 'Balance as of',
        firstDate: start,
        lastDate: today.isBefore(start) ? start : today,
        initialDate: start,
      );
      if (date == null || !mounted) return;
      balanceDate = date.toIso8601String().split('T').first;
    }
    var result = await api.uploadRegister(
      school,
      file.name,
      bytes,
      balanceDate: balanceDate,
    );
    if (result['headers'] is List && mounted) {
      final mapping = await showDialog<List<int>>(
        context: context,
        builder: (_) => _ColumnMapping(
          columns: columns,
          headers: List<String>.from(result['headers'] as List),
        ),
      );
      if (mapping == null || !mounted) return;
      result = await api.uploadRegister(
        school,
        file.name,
        bytes,
        balanceDate: balanceDate,
        mapping: mapping,
      );
    }
    showBatch(result);
  }

  Future<void> edit(RecordMap row) async {
    final values = await showDialog<List<String>>(
      context: context,
      builder: (_) => _RowEditor(row: row, setup: setup!, columns: columns),
    );
    if (values == null || !mounted) return;
    await run(() async {
      final result = await api.registerRequest(
        school,
        path,
        method: 'PUT',
        body: {
          'revision': batch!['revision'],
          'row': row['row'],
          'values': values,
        },
      );
      if (!mounted) return;
      batch = result;
      if (pending == 0 && ready.isNotEmpty) filter = 'READY';
    });
  }

  Future<void> approve() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _Approval(
        batch: batch!,
        ready: ready.length,
        pending: pending,
        existing: existing,
      ),
    );
    if (confirmed != true || !mounted) return;
    await run(() async {
      final count = ready.length;
      final result = await api.registerRequest(
        school,
        '$path/approve',
        method: 'POST',
        body: {
          'revision': batch!['revision'],
          'readyRows': ready.map((r) => r['row']).toList(),
          'total': batch!['balance'],
          'confirmed': true,
        },
      );
      if (!mounted) return;
      showBatch(result);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${_students(count)} added. Review imported families to send invitations.',
          ),
        ),
      );
    });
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Import existing students')),
      body: SingleChildScrollView(
        controller: scroll,
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (busy) const LinearProgressIndicator(),
                if (error != null)
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.error_outline,
                        color: Colors.red,
                      ),
                      title: Text(error!),
                      trailing: TextButton(
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                if (batch == null) {
                                  await load();
                                } else {
                                  showBatch(
                                    await api.registerRequest(school, path),
                                  );
                                }
                              }),
                        child: const Text('Refresh'),
                      ),
                    ),
                  ),
                if (setup != null) ...[
                  Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${setup!['school']} · ${setup!['term']} · ${setup!['year']}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      OutlinedButton.icon(
                        onPressed: busy ? null : families,
                        icon: const Icon(Icons.groups_outlined),
                        label: const Text('Imported families'),
                      ),
                      if (batch != null)
                        TextButton(
                          onPressed: busy ? null : () => run(load),
                          child: const Text('All batches'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (batch == null) ...home() else ...review(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> home() => [
    Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Student register',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'Use one row per child and the same guardian ID for siblings. Ask the bursar to confirm each balance.',
            ),
            const SizedBox(height: 8),
            const Text(
              'Excel or CSV · Up to 500 students per file · 2 MB maximum',
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                OutlinedButton.icon(
                  onPressed: busy ? null : () => run(download),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Download Excel template'),
                ),
                FilledButton.icon(
                  onPressed: busy ? null : () => run(upload),
                  icon: const Icon(Icons.upload_file_outlined),
                  label: const Text('Upload Excel or CSV'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 16),
    if (batches.isNotEmpty)
      Text('Saved batches', style: Theme.of(context).textTheme.titleMedium),
    for (final b in batches)
      Card(
        child: ListTile(
          title: Text(b['fileName'] as String),
          subtitle: Text(
            '${b['total']} rows · ${b['imported']} imported · Balances as of ${b['balanceDate']}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: busy
              ? null
              : () => run(
                  () async => showBatch(
                    await api.registerRequest(school, 'batches/${b['id']}'),
                  ),
                ),
        ),
      ),
  ];

  List<Widget> review() {
    final imported = batch!['imported'] as int;
    final total = rows.length;
    final visible = rows
        .where(
          (r) => filter == 'ERROR'
              ? ['ERROR', 'HELD'].contains(r['status'])
              : r['status'] == filter,
        )
        .toList();
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            runSpacing: 12,
            spacing: 16,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    batch!['fileName'] as String,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text('$total rows · Balances as of ${batch!['balanceDate']}'),
                ],
              ),
              if (ready.isNotEmpty)
                FilledButton(
                  onPressed: busy ? null : approve,
                  child: Text('Review import (${ready.length})'),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          for (final pair in [
            ('READY', 'Ready to import', ready.length),
            ('ERROR', 'Need correction', pending),
            ('EXISTING', 'Already in SMA', existing),
            if (imported > 0) ('IMPORTED', 'Imported', imported),
          ])
            ChoiceChip(
              selected: filter == pair.$1,
              label: Text('${pair.$2} (${pair.$3})'),
              selectedColor: pair.$1 == 'ERROR'
                  ? const Color(0xffffebcf)
                  : AppColors.greenSoft,
              onSelected: busy ? null : (_) => setState(() => filter = pair.$1),
            ),
        ],
      ),
      const SizedBox(height: 14),
      Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (visible.isEmpty)
              const Padding(
                padding: EdgeInsets.all(18),
                child: Text('No students in this group.'),
              ),
            for (final r in visible) ...[
              if (r != visible.first) const Divider(height: 1),
              _row(r),
            ],
          ],
        ),
      ),
      if (ready.isNotEmpty)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: busy ? null : approve,
            child: const Text('Check totals and approve'),
          ),
        ),
    ];
  }

  Widget _row(RecordMap row) {
    final v = List<String>.from(row['values'] as List);
    final issues = List<RecordMap>.from(row['issues'] as List);
    final canEdit = ['READY', 'ERROR', 'HELD'].contains(row['status']);
    final name = [v[1], v[2], v[3]].where((s) => s.isNotEmpty).join(' ');
    final issueText = issues
        .map(
          (i) =>
              '${String.fromCharCode(65 + (i['column'] as int))}${row['row']}   ${i['message']}',
        )
        .join('\n');
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Row ${row['row']}   ${name.isEmpty ? 'Student name missing' : name}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  [
                    v[0],
                    v[6],
                    v[7],
                    v[8],
                  ].where((s) => s.isNotEmpty).join(' · '),
                  style: const TextStyle(color: AppColors.muted),
                ),
                if (issues.isNotEmpty)
                  Text(
                    issueText,
                    style: const TextStyle(color: Color(0xff9a5105)),
                  ),
              ],
            ),
          ),
          if (canEdit)
            OutlinedButton(
              onPressed: busy ? null : () => edit(row),
              child: Text(issues.isEmpty ? 'Edit' : 'Fix row'),
            ),
        ],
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

class _RowEditor extends StatefulWidget {
  const _RowEditor({
    required this.row,
    required this.setup,
    required this.columns,
  });
  final RecordMap row, setup;
  final List<String> columns;
  @override
  State<_RowEditor> createState() => _RowEditorState();
}

class _RowEditorState extends State<_RowEditor> {
  late final values = List<String>.from(widget.row['values'] as List);
  late final issues = List<RecordMap>.from(widget.row['issues'] as List);
  late final controllers = values
      .map((value) => TextEditingController(text: value))
      .toList();
  bool all = false;
  @override
  void dispose() {
    for (final controller in controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fields = issues.map((e) => e['column'] as int).toSet();
    if (fields.contains(6)) fields.add(7);
    if (fields.contains(8)) fields.addAll([9, 10, 12, 13]);
    if (all || issues.isEmpty) fields.addAll(List.generate(15, (i) => i));
    final classes = widget.setup['classes'] as Map;
    return AlertDialog(
      title: Text('Correct row ${widget.row['row']}'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final error in issues)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '${String.fromCharCode(65 + (error['column'] as int))}${widget.row['row']}   ${error['message']}',
                    style: const TextStyle(color: Color(0xff985109)),
                  ),
                ),
              for (final i in fields.toList()..sort())
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: field(i, switch (i) {
                    5 => widget.setup['genders'] as List,
                    6 => classes.keys.toList(),
                    7 => classes[values[6]] as List? ?? [],
                    11 => widget.setup['relationships'] as List,
                    _ => null,
                  }),
                ),
              if (!all && issues.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() => all = true),
                  child: const Text('Show all fields'),
                ),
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
          onPressed: () => Navigator.pop(context, values),
          child: const Text('Save correction'),
        ),
      ],
    );
  }

  Widget field(int i, List? choices) {
    final decoration = InputDecoration(
      labelText: widget.columns[i],
      hintText: i == 4 ? 'YYYY-MM-DD' : null,
    );
    if (choices == null) {
      return TextField(
        controller: controllers[i],
        decoration: decoration,
        keyboardType: i == 14
            ? const TextInputType.numberWithOptions(decimal: true)
            : i == 12
            ? TextInputType.phone
            : TextInputType.text,
        onChanged: (text) => values[i] = text,
      );
    }
    return DropdownButtonFormField<String>(
      key: ValueKey('${i}_${i == 7 ? values[6] : ''}'),
      isExpanded: true,
      decoration: decoration,
      value: choices.contains(values[i]) ? values[i] : null,
      items: choices
          .map(
            (x) => DropdownMenuItem(
              value: x as String,
              child: Text(x, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: (value) => setState(() {
        values[i] = value!;
        if (i == 6) values[7] = '';
      }),
    );
  }
}

class _Approval extends StatefulWidget {
  const _Approval({
    required this.batch,
    required this.ready,
    required this.pending,
    required this.existing,
  });
  final RecordMap batch;
  final int ready, pending, existing;
  @override
  State<_Approval> createState() => _ApprovalState();
}

class _ApprovalState extends State<_Approval> {
  bool checked = false;
  @override
  Widget build(BuildContext context) {
    final placements = widget.batch['placements'] as Map;
    final households = widget.batch['households'] as int;
    return AlertDialog(
      title: const Text('Approve student import'),
      content: SizedBox(
        width: 550,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${_students(widget.ready)} · $households ${households == 1 ? 'household' : 'households'}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                'Amount owed as of ${widget.batch['balanceDate']}  GH₵${(widget.batch['balance'] as num).toStringAsFixed(2)}',
              ),
              const Divider(height: 24),
              for (final entry in placements.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(child: Text(entry.key.toString())),
                      Text(entry.value.toString()),
                    ],
                  ),
                ),
              const Divider(height: 24),
              if (widget.pending > 0)
                Text(
                  '${_students(widget.pending)} will stay in this batch for correction.',
                ),
              if (widget.existing > 0)
                Text(
                  '${widget.existing} existing ${widget.existing == 1 ? 'student' : 'students'} will be skipped.',
                ),
              const SizedBox(height: 12),
              const Text(
                'Approval activates these students. Send invitations separately from Imported families.',
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: checked,
                onChanged: (v) => setState(() => checked = v ?? false),
                title: const Text(
                  'I checked the placements and the bursar verified each child’s balance.',
                ),
              ),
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
          onPressed: checked ? () => Navigator.pop(context, true) : null,
          child: Text('Approve ${_students(widget.ready)}'),
        ),
      ],
    );
  }
}

String _students(int count) => '$count ${count == 1 ? 'student' : 'students'}';
