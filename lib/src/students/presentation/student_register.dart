import 'dart:async';

import 'package:flutter/material.dart';

import '../../common/public_id.dart';
import '../../theme/app_theme.dart';
import '../domain/student_models.dart';

class StudentRegister extends StatefulWidget {
  const StudentRegister({
    super.key,
    required this.repository,
    required this.registerSelector,
    required this.autofocus,
    required this.onOpen,
    required this.onOpenFormer,
    required this.onWithdrawals,
  });

  final StudentRegisterRepository repository;
  final Widget? registerSelector;
  final bool autofocus;
  final ValueChanged<String> onOpen;
  final Future<void> Function(String id) onOpenFormer;
  final Future<void> Function()? onWithdrawals;

  @override
  State<StudentRegister> createState() => _StudentRegisterState();
}

class _StudentRegisterState extends State<StudentRegister> {
  final _search = TextEditingController();
  Future<StudentRegisterPage>? _recentPage;
  StudentRegisterView _view = StudentRegisterView.assessed;
  String _query = '';
  String _grade = '';
  int _page = 0;
  Timer? _debounce;
  late Future<StudentRegisterPage> _results = _request();
  bool get _browsing => _view == StudentRegisterView.browse;
  bool get _paged => _browsing || _query.isNotEmpty;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<StudentRegisterPage> _request() {
    Future<StudentRegisterPage> fetch() => widget.repository.getRegister(
      view: _view,
      search: _query,
      grade: _grade,
      page: _page,
    );
    return _paged ? fetch() : (_recentPage ??= fetch());
  }

  void _reload() {
    _debounce?.cancel();
    setState(() {
      _results = _request();
    });
  }

  void _refresh() {
    _recentPage = null;
    _reload();
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    setState(() {
      _query = value.trim();
      _page = 0;
      if (_query.isEmpty) _grade = '';
    });
    if (_query.isEmpty) {
      _reload();
    } else {
      _debounce = Timer(const Duration(milliseconds: 300), _reload);
    }
  }

  void _changeView(StudentRegisterView view) {
    _search.clear();
    _query = '';
    _grade = '';
    _page = 0;
    _view = view;
    _reload();
  }

  void _open(StudentRegisterEntry student) async {
    if (!student.former) {
      widget.onOpen(student.id);
      return;
    }
    try {
      await widget.onOpenFormer(student.id);
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open this record. Refresh and try again.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Students',
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (widget.registerSelector != null) widget.registerSelector!,
              if (widget.onWithdrawals != null)
                OutlinedButton.icon(
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Withdrawal requests'),
                  onPressed: () async {
                    await widget.onWithdrawals!();
                    if (mounted) _refresh();
                  },
                ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('students-search'),
                  controller: _search,
                  autofocus: widget.autofocus,
                  onChanged: _searchChanged,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Search all students by name or student ID',
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _search.clear();
                              _searchChanged('');
                            },
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _refresh,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 20),
          FutureBuilder<StudentRegisterPage>(
            future: _results,
            builder: (context, snapshot) {
              final page = snapshot.data;
              return Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(18),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 12,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _query.isNotEmpty
                                ? 'Search results'
                                : _browsing
                                ? 'All students'
                                : 'Recently assessed',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          if (_paged && page != null)
                            SizedBox(
                              width: 190,
                              child: DropdownButtonFormField<String>(
                                key: ValueKey(_grade),
                                value: page.grades.contains(_grade)
                                    ? _grade
                                    : '',
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Class',
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: '',
                                    child: Text('All classes'),
                                  ),
                                  for (final grade in page.grades)
                                    DropdownMenuItem(
                                      value: grade,
                                      child: Text(grade),
                                    ),
                                ],
                                onChanged: (grade) {
                                  _grade = grade ?? '';
                                  _page = 0;
                                  _reload();
                                },
                              ),
                            ),
                          FilledButton(
                            onPressed: () => _changeView(
                              _paged
                                  ? StudentRegisterView.assessed
                                  : StudentRegisterView.browse,
                            ),
                            child: Text(
                              _paged
                                  ? 'Back to recent students'
                                  : 'Browse all students',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    if (_debounce?.isActive == true ||
                        snapshot.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator()
                    else if (snapshot.hasError)
                      Center(
                        child: TextButton(
                          onPressed: _refresh,
                          child: const Text(
                            'Could not load students. Try again',
                          ),
                        ),
                      )
                    else if (page != null) ...[
                      if (page.students.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(26),
                          child: Text(
                            _paged
                                ? 'No matching students.'
                                : 'No assessments recorded yet.',
                          ),
                        )
                      else
                        _table(page.students),
                      if (_paged && (_page > 0 || page.hasNext))
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Wrap(
                            spacing: 10,
                            alignment: WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text('Page ${_page + 1}'),
                              OutlinedButton(
                                onPressed: _page == 0
                                    ? null
                                    : () {
                                        _page--;
                                        _reload();
                                      },
                                child: const Text('Previous'),
                              ),
                              OutlinedButton(
                                onPressed: !page.hasNext
                                    ? null
                                    : () {
                                        _page++;
                                        _reload();
                                      },
                                child: const Text('Next'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _table(List<StudentRegisterEntry> students) {
    final dates = MaterialLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              showCheckboxColumn: false,
              dataRowMinHeight: 66,
              dataRowMaxHeight: 76,
              columnSpacing: 24,
              columns: const [
                DataColumn(label: Text('Student')),
                DataColumn(label: Text('Class')),
                DataColumn(label: Text('Latest assessment')),
                DataColumn(label: Text('Assessed on')),
              ],
              rows: students.map((student) {
                final date = student.assessedAt;
                return DataRow(
                  key: ValueKey(student.id),
                  onSelectChanged: (_) => _open(student),
                  cells: [
                    DataCell(
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            student.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            displayPublicId(student.id),
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    DataCell(Text(student.className)),
                    DataCell(
                      Text(
                        student.former
                            ? (student.status == 'ALUMNI'
                                  ? 'Graduated'
                                  : 'Withdrawn')
                            : student.subject.isEmpty
                            ? '—'
                            : student.subject,
                      ),
                    ),
                    DataCell(
                      Text(date == null ? '—' : dates.formatMediumDate(date)),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }
}
