import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../domain/data_export_models.dart';
import 'data_export_download.dart';

class DataExportsPanel extends StatefulWidget {
  const DataExportsPanel({
    super.key,
    required this.schoolId,
    required this.repository,
  });

  final String schoolId;
  final DataExportRepository repository;

  @override
  State<DataExportsPanel> createState() => _DataExportsPanelState();
}

class _DataExportsPanelState extends State<DataExportsPanel> {
  DataExportOptions? _options;
  String? _activeDatasetCode;
  final _searchController = TextEditingController();
  final _startDateController = TextEditingController();
  final _endDateController = TextEditingController();
  String _defaultAcademicYear = 'All years';
  String _defaultTermOrDate = 'All terms';
  String _academicYear = 'All years';
  String _termOrDate = 'All terms';
  DateTime? _startDate;
  DateTime? _endDate;
  bool _loading = true;
  String? _generatingFile;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _startDateController.dispose();
    _endDateController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final options = await widget.repository.dataExportOptions(
        widget.schoolId,
      );
      if (!mounted) return;
      DataExportTerm? currentTerm;
      for (final term in options.terms) {
        if (term.current) {
          currentTerm = term;
          break;
        }
      }
      currentTerm ??= options.terms.isEmpty ? null : options.terms.first;
      final defaultYear = currentTerm?.academicYear.isNotEmpty == true
          ? currentTerm!.academicYear
          : 'All years';
      final defaultTerm = currentTerm?.term.isNotEmpty == true
          ? currentTerm!.term
          : 'All terms';
      setState(() {
        _options = options;
        _defaultAcademicYear = defaultYear;
        _defaultTermOrDate = defaultTerm;
        _academicYear = defaultYear;
        _termOrDate = defaultTerm;
        _activeDatasetCode = options.datasets.isEmpty
            ? null
            : options.datasets.first.code;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 80),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return _MessageCard(
        icon: Icons.error_outline,
        title: 'Data exports could not be loaded',
        text: _error!,
        action: TextButton(
          onPressed: () {
            setState(() {
              _loading = true;
              _error = null;
            });
            _load();
          },
          child: const Text('Try again'),
        ),
      );
    }

    final options = _options!;
    return Column(
      key: const ValueKey('data-exports-panel'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _intro(),
        const SizedBox(height: 20),
        _filtersCard(options),
        const SizedBox(height: 28),
        const Text(
          'Choose the records to download',
          style: TextStyle(
            color: AppColors.text,
            fontWeight: FontWeight.w800,
            fontSize: 22,
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          'Select a category, then download the exact CSV you need.',
          style: TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 14),
        _catalogue(options),
      ],
    );
  }

  Widget _intro() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: const Color(0xFFF0F7F6),
      border: Border.all(color: const Color(0xFFCFE6E2)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.table_view_outlined, color: AppColors.green),
        SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Download recorded data for further analysis',
                style: TextStyle(
                  color: AppColors.text,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              SizedBox(height: 5),
              Text(
                'Choose a term or date range once, then download any CSV directly. Status, category and payment details remain as columns in the file.',
                style: TextStyle(color: AppColors.muted, height: 1.4),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _catalogue(DataExportOptions options) {
    if (options.datasets.isEmpty) {
      return const _MessageCard(
        icon: Icons.info_outline,
        title: 'No data exports are available',
        text: 'No recorded data is available for your role yet.',
      );
    }
    final query = _searchController.text.trim().toLowerCase();
    if (query.isNotEmpty) return _searchResults(options, query);
    final active = options.datasets.firstWhere(
      (dataset) => dataset.code == _activeDatasetCode,
      orElse: () => options.datasets.first,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 820) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 54,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: options.datasets.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) =>
                      _categoryButton(options.datasets[index], compact: true),
                ),
              ),
              const SizedBox(height: 12),
              _categoryContent(active),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 280,
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: options.datasets
                      .map((dataset) => _categoryButton(dataset))
                      .toList(),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(child: _categoryContent(active)),
          ],
        );
      },
    );
  }

  Widget _searchResults(DataExportOptions options, String query) {
    final results = <({DataExportDataset dataset, DataExportFile file})>[];
    for (final dataset in options.datasets) {
      final areaMatches =
          '${dataset.label} ${dataset.description} ${dataset.code}'
              .toLowerCase()
              .contains(query);
      for (final file in dataset.exports) {
        final fileMatches =
            '${file.label} ${file.description} ${file.code} ${file.fileName}'
                .toLowerCase()
                .contains(query);
        if (areaMatches || fileMatches) {
          results.add((dataset: dataset, file: file));
        }
      }
    }
    if (results.isEmpty) {
      return _MessageCard(
        icon: Icons.search_off_rounded,
        title: 'No matching downloads',
        text: 'Try another record name or category.',
        action: TextButton(
          onPressed: () {
            _searchController.clear();
            setState(() {});
          },
          child: const Text('Clear search'),
        ),
      );
    }
    return Card(
      key: const ValueKey('data-export-search-results'),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${results.length} ${results.length == 1 ? 'download' : 'downloads'} found',
              style: const TextStyle(
                color: AppColors.text,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Results from all data categories',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 10),
            ...results.map(
              (result) =>
                  _fileRow(result.dataset, result.file, showCategory: true),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryButton(DataExportDataset dataset, {bool compact = false}) {
    final selected = dataset.code == _activeDatasetCode;
    if (compact) {
      return ChoiceChip(
        key: ValueKey('data-export-area-${dataset.code}'),
        selected: selected,
        onSelected: (_) => setState(() => _activeDatasetCode = dataset.code),
        avatar: Icon(_areaIcon(dataset.code), size: 18),
        label: Text('${dataset.label} (${dataset.exports.length})'),
        selectedColor: AppColors.greenSoft,
      );
    }
    return Material(
      key: ValueKey('data-export-area-${dataset.code}'),
      color: selected ? AppColors.greenSoft : Colors.white,
      child: InkWell(
        onTap: () => setState(() => _activeDatasetCode = dataset.code),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(
                _areaIcon(dataset.code),
                color: selected ? AppColors.green : AppColors.muted,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  dataset.label,
                  style: TextStyle(
                    color: AppColors.text,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: selected ? Colors.white : const Color(0xFFF2F5F5),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${dataset.exports.length}',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categoryContent(DataExportDataset dataset) => Card(
    key: ValueKey('data-export-category-content-${dataset.code}'),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.greenSoft,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(_areaIcon(dataset.code), color: AppColors.green),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dataset.label,
                      style: const TextStyle(
                        color: AppColors.text,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      dataset.description,
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          if (dataset.exports.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 14),
              child: Text(
                'No recorded CSV is available in this category yet.',
                style: TextStyle(color: AppColors.muted),
              ),
            )
          else
            ...dataset.exports.map((file) => _fileRow(dataset, file)),
        ],
      ),
    ),
  );

  Widget _fileRow(
    DataExportDataset dataset,
    DataExportFile file, {
    bool showCategory = false,
  }) => Container(
    key: ValueKey('data-export-file-${file.code}'),
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(13),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final details = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(
                Icons.description_outlined,
                color: AppColors.green,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    file.label,
                    style: const TextStyle(
                      color: AppColors.text,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    file.description,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 8,
                    runSpacing: 5,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (showCategory) _meta(dataset.label),
                      _meta(
                        file.supportsPeriod
                            ? _periodLabel()
                            : 'Current snapshot',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
        final action = FilledButton.icon(
          key: ValueKey('select-data-export-${file.code}'),
          onPressed: _generatingFile == null
              ? () => _generate(dataset, file)
              : null,
          icon: _generatingFile == file.code
              ? const SizedBox.square(
                  dimension: 17,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.download_outlined),
          label: Text(
            _generatingFile == file.code ? 'Preparing…' : 'Download CSV',
          ),
        );
        if (constraints.maxWidth < 680) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [details, const SizedBox(height: 14), action],
          );
        }
        return Row(
          children: [
            Expanded(child: details),
            const SizedBox(width: 18),
            action,
          ],
        );
      },
    ),
  );

  Widget _meta(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: const Color(0xFFF2F5F5),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: AppColors.muted,
        fontSize: 11,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _filtersCard(DataExportOptions options) {
    final years = <String>[
      'All years',
      ...options.terms
          .map((term) => term.academicYear)
          .where((year) => year.isNotEmpty)
          .toSet(),
    ];
    final visibleTerms = options.terms.where(
      (term) =>
          _academicYear == 'All years' || term.academicYear == _academicYear,
    );
    final termChoices = <String>[
      'All terms',
      ...visibleTerms
          .map((term) => term.term)
          .where((term) => term.isNotEmpty)
          .toSet(),
      'Custom date range',
    ];
    final search = TextField(
      key: const ValueKey('data-export-search'),
      controller: _searchController,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: 'Search data downloads',
        hintText: 'e.g. payments, attendance, incidents',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _searchController.text.isEmpty
            ? null
            : IconButton(
                key: const ValueKey('clear-data-export-search'),
                tooltip: 'Clear search',
                onPressed: () {
                  _searchController.clear();
                  setState(() {});
                },
                icon: const Icon(Icons.close_rounded),
              ),
      ),
    );
    final year = DropdownButtonFormField<String>(
      key: const ValueKey('data-export-academic-year'),
      value: _academicYear,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Academic year'),
      items: years
          .map((item) => DropdownMenuItem(value: item, child: Text(item)))
          .toList(),
      onChanged: (value) {
        if (value == null) return;
        setState(() {
          _academicYear = value;
          if (_termOrDate == 'Custom date range') {
            _termOrDate = 'All terms';
            _startDate = null;
            _endDate = null;
            _startDateController.clear();
            _endDateController.clear();
          }
          final available = options.terms
              .where(
                (term) => value == 'All years' || term.academicYear == value,
              )
              .map((term) => term.term)
              .toSet();
          if (_termOrDate != 'All terms' &&
              _termOrDate != 'Custom date range' &&
              !available.contains(_termOrDate)) {
            _termOrDate = 'All terms';
          }
        });
      },
    );
    final term = DropdownButtonFormField<String>(
      key: const ValueKey('data-export-term-filter'),
      value: termChoices.contains(_termOrDate) ? _termOrDate : 'All terms',
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Term / date'),
      items: termChoices
          .map((item) => DropdownMenuItem(value: item, child: Text(item)))
          .toList(),
      onChanged: (value) => setState(() {
        _termOrDate = value ?? 'All terms';
        if (_termOrDate == 'Custom date range') {
          _academicYear = 'All years';
        } else {
          _startDate = null;
          _endDate = null;
          _startDateController.clear();
          _endDateController.clear();
        }
      }),
    );
    return Card(
      key: const ValueKey('data-export-filter-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (constraints.maxWidth < 820) ...[
                search,
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: year),
                    const SizedBox(width: 10),
                    Expanded(child: term),
                  ],
                ),
              ] else
                Row(
                  children: [
                    Expanded(flex: 2, child: search),
                    const SizedBox(width: 12),
                    Expanded(child: year),
                    const SizedBox(width: 12),
                    Expanded(child: term),
                  ],
                ),
              if (_termOrDate == 'Custom date range') ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [_dateField(start: true), _dateField(start: false)],
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const ValueKey('clear-data-export-filters'),
                  onPressed: _hasActiveFilters ? _clearFilters : null,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                  label: const Text('Clear filters'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool get _hasActiveFilters =>
      _searchController.text.isNotEmpty ||
      _academicYear != _defaultAcademicYear ||
      _termOrDate != _defaultTermOrDate ||
      _startDateController.text.isNotEmpty ||
      _endDateController.text.isNotEmpty;

  void _clearFilters() {
    setState(() {
      _searchController.clear();
      _academicYear = _defaultAcademicYear;
      _termOrDate = _defaultTermOrDate;
      _startDate = null;
      _endDate = null;
      _startDateController.clear();
      _endDateController.clear();
    });
  }

  Future<void> _generate(DataExportDataset area, DataExportFile file) async {
    final request = _request(area, file, showErrors: true);
    if (request == null) return;
    setState(() => _generatingFile = file.code);
    try {
      final export = await widget.repository.createDataExport(
        widget.schoolId,
        request,
      );
      final downloaded = await downloadDataExportFile(
        export.fileName,
        export.bytes,
      );
      if (!mounted) return;
      setState(() => _generatingFile = null);
      _message(
        downloaded
            ? 'CSV downloaded.'
            : 'The CSV was prepared, but downloads are not available on this device.',
      );
    } catch (error) {
      if (mounted) setState(() => _generatingFile = null);
      _message(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  DataExportRequest? _request(
    DataExportDataset area,
    DataExportFile file, {
    required bool showErrors,
  }) {
    final customDates = _termOrDate == 'Custom date range';
    final allTerms = _academicYear == 'All years' && _termOrDate == 'All terms';
    final termIds = file.supportsPeriod && !customDates && !allTerms
        ? _selectedTermIds()
        : <int>[];
    if (file.supportsPeriod && !customDates && !allTerms && termIds.isEmpty) {
      if (showErrors) _message('No term is available for this selection.');
      return null;
    }
    if (file.supportsPeriod &&
        customDates &&
        (_startDate == null || _endDate == null)) {
      if (showErrors) {
        _message('Enter both dates in DD/MM/YYYY format.');
      }
      return null;
    }
    if (_startDate != null &&
        _endDate != null &&
        _startDate!.isAfter(_endDate!)) {
      if (showErrors) _message('The start date must be before the end date.');
      return null;
    }
    return DataExportRequest(
      datasets: [area.code],
      exportFile: file.code,
      termIds: termIds,
      startDate: file.supportsPeriod && customDates ? _startDate : null,
      endDate: file.supportsPeriod && customDates ? _endDate : null,
      classIds: const [],
      statuses: const [],
      paymentMethodIds: const [],
      allAvailable: !file.supportsPeriod || allTerms,
      anonymized: !_options!.canIncludeIdentities,
      includeAnalysisColumns: true,
      includeDataDictionary: false,
    );
  }

  List<int> _selectedTermIds() => _options!.terms
      .where(
        (term) =>
            (_academicYear == 'All years' ||
                term.academicYear == _academicYear) &&
            (_termOrDate == 'All terms' || term.term == _termOrDate),
      )
      .map((term) => term.id)
      .toList();

  Future<void> _pickDate(bool start) async {
    final initial = start
        ? (_startDate ?? DateTime.now())
        : (_endDate ?? _startDate ?? DateTime.now());
    final value = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (value != null) {
      setState(() {
        if (start) {
          _startDate = value;
          _startDateController.text = _formatInputDate(value);
        } else {
          _endDate = value;
          _endDateController.text = _formatInputDate(value);
        }
      });
    }
  }

  Widget _dateField({required bool start}) => SizedBox(
    width: 240,
    child: TextField(
      key: ValueKey(start ? 'data-export-start-date' : 'data-export-end-date'),
      controller: start ? _startDateController : _endDateController,
      keyboardType: TextInputType.datetime,
      textInputAction: start ? TextInputAction.next : TextInputAction.done,
      decoration: InputDecoration(
        labelText: start ? 'Start date' : 'End date',
        hintText: 'DD/MM/YYYY',
        suffixIcon: IconButton(
          tooltip: 'Choose ${start ? 'start' : 'end'} date',
          onPressed: () => _pickDate(start),
          icon: const Icon(Icons.calendar_today_outlined, size: 18),
        ),
      ),
      onChanged: (value) => setState(() {
        final parsed = _parseDate(value);
        if (start) {
          _startDate = parsed;
        } else {
          _endDate = parsed;
        }
      }),
    ),
  );

  DateTime? _parseDate(String raw) {
    final value = raw.trim();
    final parts = value.split(RegExp(r'[/.-]'));
    if (parts.length != 3) return null;
    final first = int.tryParse(parts[0]);
    final second = int.tryParse(parts[1]);
    final third = int.tryParse(parts[2]);
    if (first == null || second == null || third == null) return null;
    final yearFirst = parts[0].length == 4;
    final year = yearFirst ? first : third;
    final month = second;
    final day = yearFirst ? third : first;
    if (year < 2000 || year > 2100 || month < 1 || month > 12 || day < 1) {
      return null;
    }
    final parsed = DateTime(year, month, day);
    return parsed.year == year && parsed.month == month && parsed.day == day
        ? parsed
        : null;
  }

  String _formatInputDate(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

  void _message(String text) {
    if (!mounted) return;
    final success = text == 'CSV downloaded.';
    final validation =
        text.startsWith('Enter ') ||
        text.startsWith('No term') ||
        text.startsWith('The start date');
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          success
              ? Icons.check_circle_outline_rounded
              : validation
              ? Icons.info_outline_rounded
              : Icons.error_outline_rounded,
          color: success
              ? AppColors.green
              : validation
              ? AppColors.blue
              : AppColors.red,
          size: 34,
        ),
        title: Text(
          success
              ? 'Download complete'
              : validation
              ? 'Check the download details'
              : 'Download unsuccessful',
        ),
        content: Text(
          success ? 'The CSV file has been downloaded.' : text,
          textAlign: TextAlign.center,
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  IconData _areaIcon(String code) => switch (code) {
    'FEES_PAYMENTS' => Icons.payments_outlined,
    'PETTY_CASH' => Icons.account_balance_wallet_outlined,
    'EXPENSES' => Icons.receipt_long_outlined,
    'SHOP' => Icons.storefront_outlined,
    'STUDENT_ATTENDANCE' => Icons.fact_check_outlined,
    'STAFF_ATTENDANCE' => Icons.badge_outlined,
    'ADMISSIONS' => Icons.person_add_alt_outlined,
    'ASSESSMENTS' => Icons.school_outlined,
    'INCIDENTS' => Icons.warning_amber_outlined,
    'STAFF_REVIEWS' => Icons.rate_review_outlined,
    'FACILITIES' => Icons.apartment_outlined,
    _ => Icons.table_view_outlined,
  };

  String _periodLabel() {
    if (_termOrDate == 'Custom date range') return 'Custom dates';
    if (_academicYear == 'All years' && _termOrDate == 'All terms') {
      return 'All terms';
    }
    if (_academicYear == 'All years') return _termOrDate;
    if (_termOrDate == 'All terms') return _academicYear;
    return '$_termOrDate · $_academicYear';
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.title,
    required this.text,
    this.action,
  });

  final IconData icon;
  final String title;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      children: [
        Icon(icon, color: AppColors.muted, size: 30),
        const SizedBox(height: 8),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.text,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.muted),
        ),
        if (action != null) action!,
      ],
    ),
  );
}
