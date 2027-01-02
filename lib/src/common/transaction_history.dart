import 'dart:async';

import 'package:flutter/material.dart';

import '../fees/domain/fee_models.dart';
import 'history_date_range.dart';

typedef HistoryPage = ({List<Map<String, dynamic>> rows, int total, int pages});

class TransactionHistory extends StatefulWidget {
  const TransactionHistory({
    super.key,
    this.terms,
    required this.load,
    required this.buildRow,
    this.hint,
    this.sources = const {},
  });

  final List<FeeAcademicTermOption>? terms;
  final Future<HistoryPage> Function(
    int page,
    String query,
    int? term,
    DateTimeRange? dates,
    String source,
  )
  load;
  final Widget Function(Map<String, dynamic> row) buildRow;
  final String? hint;
  final Map<String, String> sources;

  @override
  State<TransactionHistory> createState() => _TransactionHistoryState();
}

class _TransactionHistoryState extends State<TransactionHistory> {
  final _search = TextEditingController();
  Timer? _debounce;
  int? _term;
  DateTimeRange? _dates;
  int _page = 0;
  late var _results = _fetch();

  String _source = 'ALL';

  Future<HistoryPage> _fetch() =>
      widget.load(_page, _search.text, _term, _dates, _source);

  void _load([int page = 0]) {
    _debounce?.cancel();
    setState(() {
      _page = page;
      _results = _fetch();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _chooseDates() async {
    final selected = await showHistoryDateRange(context, initialRange: _dates);
    if (!mounted || selected == null) return;
    _dates = selected;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final dates = MaterialLocalizations.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (widget.hint != null)
                  SizedBox(
                    width: 400,
                    child: TextField(
                      controller: _search,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: widget.hint,
                      ),
                      onChanged: (_) {
                        _debounce?.cancel();
                        _debounce = Timer(
                          const Duration(milliseconds: 300),
                          () => _load(),
                        );
                      },
                    ),
                  ),
                if (widget.terms != null)
                  SizedBox(
                    width: 260,
                    child: DropdownButtonFormField<int>(
                      value: _term ?? 0,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Academic term',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 0,
                          child: Text('All terms'),
                        ),
                        for (final term in widget.terms!)
                          DropdownMenuItem(
                            value: term.id,
                            child: Text(term.label),
                          ),
                      ],
                      onChanged: (term) {
                        _term = term == 0 ? null : term;
                        _load();
                      },
                    ),
                  ),
                if (widget.sources.isNotEmpty)
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      value: _source,
                      decoration: const InputDecoration(labelText: 'Source'),
                      items: [
                        for (final item in widget.sources.entries)
                          DropdownMenuItem(
                            value: item.key,
                            child: Text(item.value),
                          ),
                      ],
                      onChanged: (value) {
                        _source = value ?? 'ALL';
                        _load();
                      },
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: _chooseDates,
                  icon: const Icon(Icons.date_range_outlined),
                  label: Text(
                    _dates == null
                        ? 'Date range'
                        : '${dates.formatMediumDate(_dates!.start)} to ${dates.formatMediumDate(_dates!.end)}',
                  ),
                ),
                if (_dates != null)
                  IconButton(
                    tooltip: 'Clear dates',
                    onPressed: () {
                      _dates = null;
                      _load();
                    },
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            FutureBuilder(
              future: _results,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return TextButton(
                    onPressed: _load,
                    child: const Text('Could not load history. Retry'),
                  );
                }
                final data = snapshot.requireData;
                if (data.rows.isEmpty) {
                  return const Text('No matching records.');
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${data.total} records'),
                    for (final row in data.rows) ...[
                      const Divider(height: 22),
                      widget.buildRow(row),
                    ],
                    if (data.pages > 1)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text('Page ${_page + 1} of ${data.pages}'),
                          IconButton(
                            tooltip: 'Previous page',
                            onPressed: _page == 0
                                ? null
                                : () => _load(_page - 1),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          IconButton(
                            tooltip: 'Next page',
                            onPressed: _page + 1 >= data.pages
                                ? null
                                : () => _load(_page + 1),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
