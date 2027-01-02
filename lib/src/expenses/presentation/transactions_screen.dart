import 'dart:convert';
import 'dart:math';

import 'package:file_picker/file_picker.dart' as picker;
import 'package:flutter/material.dart';
import '../../common/history_date_range.dart';
import '../../theme/app_theme.dart';
import '../data/finance_api_client.dart';
import 'finance_report_export.dart';
import 'account_file_link.dart';

typedef _Row = Map<String, dynamic>;

enum _TransactionTab { requests, register, accounts }

const _requestTypes = {
  'All': 'All',
  'DEPOSIT': 'Deposits',
  'WITHDRAWAL': 'Withdrawals',
  'TRANSFER': 'Transfers',
};

const _categories = {
  'All': 'All',
  'RECEIPT': 'Receipts',
  'PAYMENT': 'Payments',
  'MOVEMENT': 'Money movements',
  'CORRECTION': 'Corrections',
};

const _columns = [
  'Date',
  'Transaction',
  'Reference',
  'Method / route',
  'Person',
  'Status',
  'Amount',
];

String _rowStatus(_Row row) {
  final movement = row['movement'] as _Row?;
  return movement == null ? 'Recorded' : _status(movement['status']);
}

String _reference(_Row row) {
  if (row['movement'] != null) return row['key'];
  final reference = (row['reference'] as String? ?? '').trim();
  if (reference.length <= 14) return reference;
  final prefix = reference.split('-').first;
  final tail = reference.substring(reference.length - 8);
  return prefix.length <= 5 ? '$prefix-…$tail' : '…$tail';
}

String _route(_Row row) {
  final movement = row['movement'] as _Row?;
  if (movement == null) {
    return (row['method'] as String? ?? '').replaceAll('_', ' ');
  }
  String account(String label) => label.split(' · ••••').first;
  return "${account(movement['source'])} → ${account(movement['destination'])}";
}

String _rowText(_Row row, int column) => switch (column) {
  0 => _date(row['date']),
  1 => row['description'] ?? 'Transaction',
  2 => _reference(row),
  3 => _route(row),
  4 => row['recordedBy'] ?? '',
  5 => _rowStatus(row),
  _ => _money(row['amount']),
};

List<_Row> _rows(dynamic value) => (value as List? ?? const []).cast<_Row>();

String _money(num value) {
  final text = value.toStringAsFixed(2);
  return 'GH¢${text.endsWith('.00') ? text.split('.').first : text}';
}

String _date(dynamic value) {
  if (value is List && value.length >= 3) {
    return DateTime(
      value[0],
      value[1],
      value[2],
    ).toIso8601String().split('T').first;
  }
  if (value is DateTime) return value.toIso8601String().split('T').first;
  return (value?.toString() ?? '').split(RegExp(r'[T ]')).first;
}

int? _cents(String input) {
  final text = input.trim();
  if (!RegExp(r'^\d{1,17}(\.\d{1,2})?$').hasMatch(text)) return null;
  final parts = text.split('.');
  final amount = int.tryParse(
    parts.first + (parts.length == 2 ? parts.last.padRight(2, '0') : '00'),
  );
  return amount == null || amount <= 0 ? null : amount;
}

String _label(String kind) => switch (kind) {
  'DEPOSIT' => 'Bank deposit',
  'WITHDRAWAL' => 'Bank withdrawal',
  _ => 'Account transfer',
};

String _status(String status) => switch (status) {
  'PENDING_APPROVAL' => 'Pending approval',
  'APPROVED' => 'Approved · Awaiting recording',
  'AWAITING_RECEIPT' => 'Awaiting cash confirmation',
  'COMPLETED' => 'Recorded',
  'REJECTED' => 'Rejected',
  'CANCELLED' => 'Cancelled',
  _ => status,
};

String _recordAction(String kind) => switch (kind) {
  'DEPOSIT' => 'Record deposit',
  'WITHDRAWAL' => 'Record withdrawal',
  _ => 'Record transfer',
};

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({
    super.key,
    required this.schoolId,
    this.accessToken,
    this.onRefreshAccessToken,
    this.initialMovementId,
    this.initialAccountId,
    this.onChanged,
    this.api,
  });

  final String schoolId;
  final String? accessToken;
  final Future<String?> Function()? onRefreshAccessToken;
  final int? initialMovementId;
  final int? initialAccountId;
  final VoidCallback? onChanged;
  final FinanceApiClient? api;

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  late final _api =
      widget.api ??
      FinanceApiClient(
        accessToken: widget.accessToken,
        onRefreshAccessToken: widget.onRefreshAccessToken,
      );
  String get _path => '/api/schools/${widget.schoolId}/finance/register';
  _Row? _register;
  _Row? _history;
  String? _error;
  bool _loading = false;
  bool _opening = false;
  late _TransactionTab _tab = widget.initialAccountId != null
      ? _TransactionTab.accounts
      : widget.initialMovementId != null
      ? _TransactionTab.requests
      : _TransactionTab.register;
  bool get _requests => _tab == _TransactionTab.requests;
  List<_Row> get _accounts => _rows(_register?['accounts']);
  List<_Row> get _approved =>
      _accounts.where((account) => account['status'] == 'APPROVED').toList();
  final _requestFilters = _TransactionFilters();
  final _registerFilters = _TransactionFilters();
  _TransactionFilters get _filtersForTab =>
      _requests ? _requestFilters : _registerFilters;
  static const _pageSize = 10;

  @override
  void initState() {
    super.initState();
    _load(openId: widget.initialMovementId, accountId: widget.initialAccountId);
  }

  Future<void> _load({int? openId, int? accountId}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final register = await _api.get(_path) as _Row;
      final period = _registerFilters.period;
      final history = period == null ? null : await _loadHistory(period);
      if (!mounted) return;
      setState(() {
        _register = register;
        _history = history;
        _requestFilters.page = 0;
        _registerFilters.page = 0;
        if (_requestFilters.status != null &&
            !_movements.any(
              (m) => _status(m['status']) == _requestFilters.status,
            )) {
          _requestFilters.status = null;
        }
        _loading = false;
      });
      if (accountId != null) {
        final account = _accounts
            .where((a) => a['id'] == accountId)
            .firstOrNull;
        if (account != null &&
            account['status'] == 'PENDING_APPROVAL' &&
            _canEdit(account)) {
          await _registerAccount(account);
        } else if (account != null) {
          _openAccount(account);
        }
      } else if (openId != null) {
        final item = _rows(
          register['movements'],
        ).where((m) => m['id'] == openId).firstOrNull;
        if (item != null) {
          _openMovement(item);
        } else {
          _message('This movement is outside the current term.');
        }
      }
    } on FinanceApiException catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _show(Widget dialog, {VoidCallback? onEdit}) async {
    if (_opening || _loading) return;
    _opening = true;
    bool? saved;
    try {
      saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => dialog,
      );
      if (saved == true && mounted) {
        widget.onChanged?.call();
        await _load();
      }
    } finally {
      _opening = false;
    }
    if (saved == false && mounted) onEdit?.call();
  }

  Future<void> _registerAccount([_Row? account]) async {
    if (_opening || _loading) return;
    String? number;
    if (account?['status'] == 'PENDING_APPROVAL') {
      setState(() => _loading = true);
      try {
        final details =
            await _api.get("$_path/accounts/${account!['id']}/edit") as _Row;
        if (!mounted) return;
        if (details['stateToken'] != "${account['version']}") {
          _message(
            'The request has changed. Open the updated request to edit it.',
          );
          setState(() => _loading = false);
          await _load();
          return;
        }
        number = details['accountNumber'];
      } on FinanceApiException catch (error) {
        if (mounted) _message(error.message);
        return;
      } finally {
        if (mounted && _loading) setState(() => _loading = false);
      }
    }
    await _show(
      _RegisterAccount(
        account: account,
        initialNumber: number,
        register: _register!,
        submit: (body) => account == null
            ? _api.post('$_path/accounts', body: body)
            : _api.put("$_path/accounts/${account['id']}", body: body),
      ),
    );
  }

  bool _canEdit(_Row account) {
    if (_register?['canRequest'] != true) return false;
    if (account['status'] == 'PENDING_APPROVAL') {
      return account['requesterId'] == _register!['userId'];
    }
    return account['status'] == 'APPROVED' &&
        !_accounts.any(
          (other) =>
              other['revisesId'] == account['id'] &&
              other['status'] == 'PENDING_APPROVAL',
        );
  }

  void _openAccount(_Row account) => _show(
    _MovementForm(
      title: account['label'],
      removeLabel:
          _register?['canRequest'] == true &&
              _register!['userId'] == account['requesterId'] &&
              const {
                'PENDING_APPROVAL',
                'CANCELLED',
              }.contains(account['status'])
          ? account['status'] == 'CANCELLED'
                ? 'Remove request'
                : 'Withdraw and remove'
          : null,
      remove: () => _api.post(
        "$_path/accounts/${account['id']}/remove",
        body: {'stateToken': "${account['version']}"},
      ),
      editLabel: _canEdit(account)
          ? account['status'] == 'PENDING_APPROVAL'
                ? 'Edit request'
                : 'Edit account'
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            account['accountName'],
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          if (account['branch'] != null) Text(account['branch']),
          const SizedBox(height: 12),
          Text(
            _accountStatus(account),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(
            "Requested by ${account['requesterName']} · ${_date(account['requestedAt'])}",
          ),
          Text("Approver · ${account['approverName']}"),
          if (account['decidedAt'] != null)
            Text("Decision · ${_date(account['decidedAt'])}"),
          if (account['decisionNote'] != null) Text(account['decisionNote']),
          for (final file in _rows(account['files']))
            AccountFileLink(file: file, schoolId: widget.schoolId, api: _api),
        ],
      ),
    ),
    onEdit: () => _registerAccount(account),
  );

  Widget _accountList() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                'School accounts',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (_register?['canRequest'] == true)
                FilledButton.icon(
                  onPressed: _loading ? null : _registerAccount,
                  icon: const Icon(Icons.add),
                  label: const Text('Register account'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_accounts.isEmpty)
            const Text(
              'Register a bank account or MoMo wallet and send it for approval.',
            ),
          for (final account in _accounts)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                account['kind'] == 'MOMO'
                    ? Icons.phone_android
                    : Icons.account_balance_outlined,
              ),
              title: Text(_accountLabel(account)),
              subtitle: Text(
                "${account['accountName']} · ${_accountStatus(account)}"
                "${_rows(account['files']).isEmpty ? '' : ' · ${_rows(account['files']).length} attached'}",
              ),
              trailing:
                  account['status'] == 'PENDING_APPROVAL' && _canEdit(account)
                  ? TextButton.icon(
                      onPressed: _loading
                          ? null
                          : () => _registerAccount(account),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Edit request'),
                    )
                  : const Icon(Icons.chevron_right),
              onTap: () => _openAccount(account),
            ),
        ],
      ),
    ),
  );

  void _request(String kind) => _show(
    _RequestMovement(
      register: _register!,
      kind: kind,
      submit: (body) => _api.post('$_path/movements', body: body),
    ),
  );

  void _openMovement(_Row movement) => _show(
    _MovementDetails(
      item: movement,
      register: _register!,
      allowAction: _requests,
      slipLink: movement['slipFileName'] == null
          ? null
          : FinanceFileLink(
              api: _api,
              path: "$_path/movements/${movement['id']}/slip",
              fileName: movement['slipFileName'],
              mimeType: movement['slipMimeType'],
              label: 'View slip',
            ),
      submit: (action, body) =>
          _api.post('$_path/movements/${movement['id']}/$action', body: body),
    ),
  );

  List<_Row> get _movements => _rows(_register?['movements']);

  List<_Row> get _entries {
    // A date search can span terms. Deposit requests always use the live register.
    final data = _requests ? _register : _history ?? _register;
    final entries = <String, _Row>{
      if (!_requests)
        for (final row in _rows(data?['entries'])) row['key']: row,
      for (final m in _rows(data?['movements']))
        if (_requests || m['recordedAt'] != null)
          "MOV-${m['id']}": {
            'key': "MOV-${m['id']}",
            'date': _requests ? m['requestedAt'] : m['recordedAt'],
            'type': _requests ? m['kind'] : 'MOVEMENT',
            'description': _label(m['kind']),
            'reference': m['reference'] ?? 'MOV-${m['id']}',
            'recordedBy': _requests ? m['requesterName'] : m['operatorName'],
            'method': "${m['source']} → ${m['destination']}",
            'amount': m['amount'],
            'movement': m,
          },
    };
    return entries.values.toList();
  }

  List<_Row> _filteredRows(List<_Row> entries) {
    final query = _filtersForTab.search.trim().toLowerCase();
    final start = _date(_filtersForTab.period?.start);
    final end = _date(_filtersForTab.period?.end);
    final rows = entries.where((row) {
      if (_filtersForTab.category != 'All' &&
          row['type'] != _filtersForTab.category) {
        return false;
      }
      if (_filtersForTab.status != null &&
          _rowStatus(row) != _filtersForTab.status) {
        return false;
      }
      final date = _date(row['date']);
      if (_filtersForTab.period != null &&
          (date.compareTo(start) < 0 || date.compareTo(end) > 0)) {
        return false;
      }
      if (query.isEmpty) return true;
      final movement = row['movement'] as _Row?;
      return [
        for (var i = 0; i < _columns.length; i++) _rowText(row, i),
        row['key'],
        row['reference'],
        row['method'],
        row['details'],
        row['linkedTo'],
        row['amount'],
        movement?['purpose'],
        movement?['requesterName'],
        movement?['approverName'],
        movement?['recipientName'],
        movement?['allocations'],
      ].join(' ').toLowerCase().contains(query);
    }).toList();
    rows.sort((a, b) {
      final comparison = _filtersForTab.sortColumn == 6
          ? (a['amount'] as num).compareTo(b['amount'])
          : _rowText(a, _filtersForTab.sortColumn).toLowerCase().compareTo(
              _rowText(b, _filtersForTab.sortColumn).toLowerCase(),
            );
      if (comparison != 0) {
        return _filtersForTab.ascending ? comparison : -comparison;
      }
      final date = _date(b['date']).compareTo(_date(a['date']));
      return date != 0 ? date : (a['key'] as String).compareTo(b['key']);
    });
    return rows;
  }

  Future<_Row> _loadHistory(DateTimeRange period) async {
    return await _api.get('$_path/history', query: {
      'from': _date(period.start),
      'to': _date(period.end),
    }) as _Row;
  }

  Future<void> _choosePeriod() async {
    final filters = _filtersForTab;
    final period = await showHistoryDateRange(
      context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
      initialRange: _filtersForTab.period,
      title: _requests ? 'Request dates' : 'Transaction dates',
    );
    if (!mounted || period == null || _loading) return;
    if (filters == _requestFilters) {
      setState(() {
        filters.period = period;
        filters.page = 0;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final history = await _loadHistory(period);
      if (!mounted) return;
      setState(() {
        _history = history;
        filters.period = period;
        filters.page = 0;
      });
    } on FinanceApiException catch (error) {
      if (mounted) _message(error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _filters(List<_Row> entries) {
    final statuses = entries.map(_rowStatus).toSet().toList()..sort();
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 340,
          child: TextFormField(
            key: ValueKey(_tab),
            initialValue: _filtersForTab.search,
            decoration: InputDecoration(
              hintText: _requests ? 'Search requests' : 'Search transactions',
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: (value) => setState(() {
              _filtersForTab.search = value;
              _filtersForTab.page = 0;
            }),
          ),
        ),
        if (_requests)
          SizedBox(
            width: 245,
            child: DropdownButtonFormField<String>(
              key: ValueKey(_filtersForTab.status),
              isExpanded: true,
              value: _filtersForTab.status ?? '',
              decoration: const InputDecoration(labelText: 'Status'),
              items: [
                const DropdownMenuItem(value: '', child: Text('All statuses')),
                for (final status in statuses)
                  DropdownMenuItem(
                    value: status,
                    child: Text(status, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) => setState(() {
                _filtersForTab.status = value == '' ? null : value;
                _filtersForTab.page = 0;
              }),
            ),
          ),
        OutlinedButton.icon(
          onPressed: _loading ? null : _choosePeriod,
          icon: const Icon(Icons.date_range_outlined),
          label: Text(
            _filtersForTab.period == null
                ? 'All dates'
                : '${_date(_filtersForTab.period!.start)} to ${_date(_filtersForTab.period!.end)}',
          ),
        ),
        if (_filtersForTab.period != null)
          IconButton(
            tooltip: 'Clear dates',
            onPressed: _loading ? null : () => setState(() {
              if (!_requests) _history = null;
              _filtersForTab.period = null;
              _filtersForTab.page = 0;
            }),
            icon: const Icon(Icons.close),
          ),
      ],
    );
  }

  Future<void> _download(List<_Row> rows) async {
    String cell(Object? value) {
      var text = value?.toString() ?? '';
      if (RegExp(r'^[\s]*[=+@-]').hasMatch(text) && value is! num) {
        text = "'$text";
      }
      return '"${text.replaceAll('"', '""')}"';
    }

    final csv = StringBuffer(
      'Date,Type,Record,Description,Reference,Person,Method or route,Amount,Status,Linked records,Requester,Approver,Approved on,Recorded on,Recipient,Confirmed on,Reason\r\n',
    );
    for (final row in rows) {
      final m = row['movement'] as _Row?;
      final allocations = m?['allocations'] as Map?;
      final linked = allocations?.entries
          .map((e) => '${e.key} ${e.value}')
          .join(' | ');
      csv.writeln(
        [
          _date(row['date']),
          row['type'],
          row['key'],
          row['description'],
          row['reference'],
          row['recordedBy'],
          row['method'],
          row['amount'],
          m?['status'] ?? 'RECORDED',
          row['linkedTo'] ?? linked,
          m?['requesterName'],
          m?['approverName'],
          _date(m?['decidedAt']),
          _date(m?['recordedAt']),
          m?['recipientName'],
          _date(m?['receivedAt']),
          m?['purpose'],
        ].map(cell).join(','),
      );
    }
    final saved = await exportFinanceCsv(
      _history == null
          ? 'transactions-${_register!['termId']}.csv'
          : 'transactions-${_date(_registerFilters.period!.start)}-${_date(_registerFilters.period!.end)}.csv',
      csv.toString(),
    );
    if (!saved && mounted) _message('Could not download the register.');
  }

  @override
  Widget build(BuildContext context) {
    if (_register == null && _loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final data = _register;
    final entries = _entries;
    final rows = _filteredRows(entries);
    final pageRows = rows.skip(_filtersForTab.page * _pageSize).take(_pageSize);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Transactions',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _loading ? null : () => _load(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: AppColors.red)),
          if (data != null) ...[
            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<_TransactionTab>(
                segments: const [
                  ButtonSegment(
                    value: _TransactionTab.requests,
                    label: Text('Money requests'),
                  ),
                  ButtonSegment(
                    value: _TransactionTab.register,
                    label: Text('Register'),
                  ),
                  ButtonSegment(
                    value: _TransactionTab.accounts,
                    label: Text('Accounts'),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (value) =>
                    setState(() => _tab = value.single),
              ),
            ),
            const SizedBox(height: 14),
            if (_tab == _TransactionTab.accounts)
              _accountList()
            else ...[
              if (_requests &&
                  data['canRequest'] == true &&
                  _approved.length < 2)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _approved.isEmpty
                        ? 'Register an account under Accounts and get it approved to request a movement.'
                        : 'Transfers require two approved accounts.',
                  ),
                ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _requests ? 'Request status' : 'Transaction register',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (!_requests && _history == null)
                            const Text('Current term'),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (data['canRequest'] == true &&
                                  (_requests ||
                                      _filtersForTab.category == 'RECEIPT'))
                                FilledButton(
                                  onPressed: _loading || _approved.isEmpty
                                      ? null
                                      : () => _request('DEPOSIT'),
                                  child: const Text('Request deposit'),
                                ),
                              if (_requests && data['canRequest'] == true) ...[
                                OutlinedButton(
                                  onPressed: _loading || _approved.isEmpty
                                      ? null
                                      : () => _request('WITHDRAWAL'),
                                  child: const Text('Request withdrawal'),
                                ),
                                OutlinedButton(
                                  onPressed: _loading || _approved.length < 2
                                      ? null
                                      : () => _request('TRANSFER'),
                                  child: const Text('Request transfer'),
                                ),
                              ],
                              if (!_requests)
                                OutlinedButton.icon(
                                  onPressed: rows.isEmpty
                                      ? null
                                      : () => _download(rows),
                                  icon: const Icon(Icons.download_outlined),
                                  label: const Text('Download CSV'),
                                ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final option
                              in (_requests ? _requestTypes : _categories)
                                  .entries)
                            ChoiceChip(
                              label: Text(option.value),
                              selected: _filtersForTab.category == option.key,
                              onSelected: (_) => setState(() {
                                _filtersForTab.category = option.key;
                                _filtersForTab.page = 0;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _filters(entries),
                      const SizedBox(height: 14),
                      if (rows.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            _requests
                                ? 'No matching requests.'
                                : 'No transactions for this selection.',
                          ),
                        )
                      else ...[
                        _table(pageRows),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Flexible(
                              child: Text(
                                '${_filtersForTab.page * _pageSize + 1}–${min((_filtersForTab.page + 1) * _pageSize, rows.length)} of ${rows.length}',
                              ),
                            ),
                            if (rows.length > _pageSize) ...[
                              IconButton(
                                tooltip: 'Previous',
                                onPressed: _filtersForTab.page == 0
                                    ? null
                                    : () =>
                                          setState(() => _filtersForTab.page--),
                                icon: const Icon(Icons.chevron_left),
                              ),
                              IconButton(
                                tooltip: 'Next',
                                onPressed:
                                    (_filtersForTab.page + 1) * _pageSize >=
                                        rows.length
                                    ? null
                                    : () =>
                                          setState(() => _filtersForTab.page++),
                                icon: const Icon(Icons.chevron_right),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _table(Iterable<_Row> rows) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: constraints.maxWidth),
        child: DataTable(
          sortColumnIndex: _filtersForTab.sortColumn,
          sortAscending: _filtersForTab.ascending,
          showCheckboxColumn: false,
          horizontalMargin: 12,
          columnSpacing: 18,
          headingRowHeight: 44,
          dataRowMinHeight: 52,
          dataRowMaxHeight: double.infinity,
          headingRowColor: const WidgetStatePropertyAll(Color(0xFFF1F5F4)),
          headingTextStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            color: AppColors.muted,
          ),
          columns: [
            for (var i = 0; i < _columns.length; i++)
              DataColumn(
                label: Text(
                  _requests && i == 0
                      ? 'Requested'
                      : _requests && i == 4
                      ? 'Requester'
                      : _columns[i],
                ),
                numeric: i == 6,
                onSort: (index, ascending) => setState(() {
                  _filtersForTab.sortColumn = index;
                  _filtersForTab.ascending = ascending;
                  _filtersForTab.page = 0;
                }),
              ),
          ],
          rows: rows.map(_entry).toList(),
        ),
      ),
    ),
  );

  DataRow _entry(_Row row) {
    final m = row['movement'] as _Row?;
    final status = m?['status'];
    final user = _register!['userId'];
    final action = !_requests
        ? null
        : status == 'APPROVED' && m?['operatorId'] == user
        ? _recordAction(m!['kind'])
        : status == 'AWAITING_RECEIPT' && m?['recipientId'] == user
        ? 'Confirm receipt'
        : null;
    final category = switch (row['type']) {
      'MOVEMENT' => 'Money movement',
      'RECEIPT' => 'Receipt',
      'PAYMENT' => 'Payment',
      _ => 'Correction',
    };
    final reference = _rowText(row, 2);
    final record = row['key'] as String;
    return DataRow(
      key: ValueKey(record),
      onSelectChanged: (_) => m == null ? _openEntry(row) : _openMovement(m),
      cells: [
        DataCell(Text(_rowText(row, 0))),
        DataCell(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _cell(_rowText(row, 1), 185, bold: true),
              if (!_requests && _filtersForTab.category == 'All')
                Text(
                  category,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
            ],
          ),
        ),
        DataCell(_cell(reference, 150)),
        DataCell(_cell(_rowText(row, 3), 225)),
        DataCell(_cell(_rowText(row, 4), 180)),
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _cell(
                status == 'APPROVED' && action != null
                    ? 'Approved'
                    : _rowStatus(row),
                175,
              ),
              if (action != null)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: () => _openMovement(m!),
                  child: Text(action),
                ),
            ],
          ),
        ),
        DataCell(
          Text(
            _money(row['amount']),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _cell(String value, double width, {bool bold = false}) =>
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: Text(
          value.isEmpty ? '—' : value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
          ),
        ),
      );

  void _openEntry(_Row row) {
    final details = (row['details'] as Map? ?? {}).cast<String, dynamic>();
    final requisition =
        details['Requisition'] ??
        (row['reference']?.toString().startsWith('REQ-') == true
            ? row['reference']
            : null);
    final related = _rows((_history ?? _register!)['entries']).where((entry) {
      if (entry['key'] == row['key']) return false;
      if (entry['key'] == row['linkedTo'] || entry['linkedTo'] == row['key']) {
        return true;
      }
      return requisition != null &&
          (entry['reference'] == requisition ||
              entry['details']?['Requisition'] == requisition);
    }).toList();
    _show(
      _MovementForm(
        title: _rowText(row, 1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _money(row['amount']),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            _Details({
              'Date': _date(row['date']),
              'Reference': row['reference'],
              'Method': _route(row),
              if (!details.containsKey('Released by') &&
                  !details.containsKey('Received by'))
                'Recorded by': row['recordedBy'],
              ...details,
              if (row['available'] != null && row['available'] > 0)
                'Available to deposit': _money(row['available']),
            }),
            if (related.isNotEmpty) ...[
              const Divider(height: 24),
              const Text(
                'Related transactions',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final entry in related)
                _Details({
                  _rowText(entry, 1): [
                    _money(entry['amount']),
                    _date(entry['date']),
                    if (entry['reference'] != row['reference'])
                      entry['reference'],
                  ].join(' · '),
                }),
            ],
          ],
        ),
      ),
    );
  }
}

class _TransactionFilters {
  int page = 0;
  String category = 'All';
  String search = '';
  String? status;
  DateTimeRange? period;
  int sortColumn = 0;
  bool ascending = false;
}

class _Details extends StatelessWidget {
  const _Details(this.values);
  final _Row values;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final field in values.entries)
        if (field.value != null && field.value.toString().trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    field.key,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: SelectableText(field.value.toString()),
                ),
              ],
            ),
          ),
    ],
  );
}

class _MovementForm extends StatefulWidget {
  const _MovementForm({
    required this.title,
    required this.child,
    this.action,
    this.submit,
    this.editLabel,
    this.removeLabel,
    this.remove,
    this.review,
    this.summary,
  });
  final String title;
  final Widget child;
  final String? action;
  final String? editLabel;
  final String? removeLabel;
  final Widget? review;
  final Widget? summary;
  final Future<dynamic> Function()? remove;
  final Future<dynamic> Function()? submit;

  @override
  State<_MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends State<_MovementForm> {
  bool _busy = false;
  bool _reviewing = false;
  final _contentStart = GlobalKey();
  String? _error;

  void _setReviewing(bool value) {
    FocusScope.of(context).unfocus();
    setState(() {
      _reviewing = value;
      _error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final start = _contentStart.currentContext;
      if (start != null) Scrollable.ensureVisible(start);
    });
  }

  Future<void> _confirmRemoval() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${widget.removeLabel}?'),
        content: Text(
          '${widget.title}\n\n'
          '${widget.removeLabel == 'Withdraw and remove' ? 'This withdraws the request from approval. ' : ''}'
          'The request will disappear from Accounts. You can still find it in approval history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Back'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _submit(widget.remove!);
  }

  Future<void> _submit(Future<dynamic> Function() submit) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await submit();
      if (mounted) Navigator.pop(context, true);
    } on FinanceApiException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(
        _reviewing ? 'Review deposit' : widget.title,
        key: _contentStart,
      ),
      scrollable: true,
      content: SizedBox(
        width: widget.review == null ? 520 : 820,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            IgnorePointer(
              ignoring: _busy,
              child: _reviewing ? widget.review! : widget.child,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: const TextStyle(color: AppColors.red),
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (widget.summary != null)
          Semantics(container: true, liveRegion: true, child: widget.summary),
        if (widget.removeLabel != null)
          TextButton(
            onPressed: _busy ? null : _confirmRemoval,
            style: TextButton.styleFrom(foregroundColor: AppColors.red),
            child: Text(_busy ? 'Removing…' : widget.removeLabel!),
          ),
        TextButton(
          onPressed: _busy
              ? null
              : _reviewing
              ? () => _setReviewing(false)
              : () => Navigator.pop(context),
          child: Text(
            _reviewing
                ? 'Back'
                : widget.action == null
                ? 'Close'
                : 'Cancel',
          ),
        ),
        if (widget.action != null)
          FilledButton(
            onPressed: _busy || widget.submit == null
                ? null
                : widget.review != null && !_reviewing
                ? () => _setReviewing(true)
                : () => _submit(widget.submit!),
            child: Text(
              _busy
                  ? 'Saving…'
                  : widget.review != null && !_reviewing
                  ? 'Review deposit'
                  : widget.action!,
            ),
          ),
        if (widget.editLabel != null)
          FilledButton(
            onPressed: _busy ? null : () => Navigator.pop(context, false),
            child: Text(widget.editLabel!),
          ),
      ],
    ),
  );
}

String _accountLabel(_Row account) {
  final type = account['kind'] == 'MOMO' ? 'MoMo' : 'Bank';
  return "$type · ${account['label']}";
}

String _accountStatus(_Row account) => switch (account['status']) {
  'APPROVED' => 'Approved',
  'SUPERSEDED' => 'Previous version',
  'PENDING_APPROVAL' when account['revisesId'] != null =>
    'Changes awaiting approval',
  _ => _status(account['status']),
};

List<_Row> _approvers(_Row register) => _rows(
  register['actors']['approvers'],
).where((actor) => actor['id'] != register['userId']).toList();

Widget _picker(
  String label,
  int? value,
  List<_Row> options,
  ValueChanged<int?> onChanged, {
  bool account = false,
  String? error,
}) => DropdownButtonFormField<int>(
  value: value,
  isExpanded: true,
  decoration: InputDecoration(labelText: label, errorText: error),
  items: [
    for (final option in options)
      DropdownMenuItem<int>(
        value: option['id'],
        child: Text(
          account ? _accountLabel(option) : option['name'],
          overflow: TextOverflow.ellipsis,
        ),
      ),
  ],
  onChanged: onChanged,
);

Future<picker.FilePickerResult?> _pickDocuments({bool multiple = false}) =>
    picker.FilePicker.pickFiles(
      type: picker.FileType.custom,
      allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
      allowMultiple: multiple,
      withData: true,
    );

_Row _upload(picker.PlatformFile file) => {
  'fileName': file.name,
  'content': base64Encode(file.bytes!),
};

class _RegisterAccount extends StatefulWidget {
  const _RegisterAccount({
    required this.register,
    required this.submit,
    this.account,
    this.initialNumber,
  });
  final String? initialNumber;
  final _Row? account;
  final _Row register;
  final Future<dynamic> Function(_Row body) submit;

  @override
  State<_RegisterAccount> createState() => _RegisterAccountState();
}

class _RegisterAccountState extends State<_RegisterAccount> {
  late String _kind = widget.account?['kind'] ?? 'BANK';
  late String _provider = widget.account?['provider'] ?? '';
  late String _name = widget.account?['accountName'] ?? '';
  late String _number = widget.initialNumber ?? '';
  late String _branch = widget.account?['branch'] ?? '';
  late int? _approver = _approvers(
    widget.register,
  ).where((a) => a['id'] == widget.account?['approverId']).firstOrNull?['id'];
  final _files = <picker.PlatformFile>[];
  final _removed = <int>{};
  String? _fileError;
  bool _picking = false;
  bool get _pending => widget.account?['status'] == 'PENDING_APPROVAL';
  List<_Row> get _attached => _rows(
    widget.account?['files'],
  ).where((file) => !_removed.contains(file['id'])).toList();

  Future<void> _attach() async {
    setState(() => _picking = true);
    try {
      final result = await _pickDocuments(multiple: true);
      if (!mounted || result == null) return;
      final selected = [..._files, ...result.files];
      if (selected.length > 5 ||
          selected.any((f) => f.bytes == null || f.size == 0) ||
          selected.fold<int>(0, (sum, f) => sum + f.size) > 5 * 1024 * 1024) {
        setState(
          () => _fileError = 'Choose up to five files totalling 5 MB or less.',
        );
        return;
      }
      setState(() {
        _files.addAll(result.files);
        _fileError = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _fileError = 'Could not read the selected files.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wallet = _kind == 'MOMO';
    final approvers = _approvers(widget.register);
    final number = _number.replaceAll(RegExp(r'[\s-]'), '');
    final keepNumber =
        widget.account != null &&
        !_pending &&
        _kind == widget.account!['kind'] &&
        number.isEmpty;
    final validNumber =
        keepNumber ||
        (wallet ? RegExp(r'^\+?\d{9,15}$') : RegExp(r'^[A-Za-z0-9]{4,34}$'))
            .hasMatch(number);
    final ready =
        _provider.trim().isNotEmpty &&
        _name.trim().isNotEmpty &&
        validNumber &&
        _approver != null &&
        !_picking;
    return _MovementForm(
      title: widget.account == null
          ? 'Register account'
          : _pending
          ? 'Edit account request'
          : 'Edit account',
      action: _pending ? 'Save changes' : 'Send for approval',
      submit: ready
          ? () => widget.submit({
              'kind': _kind,
              'provider': _provider.trim(),
              'accountName': _name.trim(),
              if (!keepNumber) 'accountNumber': number,
              if (widget.account != null)
                'stateToken': "${widget.account!['version']}",
              if (_removed.isNotEmpty) 'removedFileIds': _removed.toList(),
              if (_files.isNotEmpty)
                'files': [for (final file in _files) _upload(file)],
              if (!wallet) 'branch': _branch.trim(),
              'approverId': _approver,
            })
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.account != null) ...[
            Text(
              widget.account!['label'],
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              _pending
                  ? 'The approver will review your updated request.'
                  : 'The current account stays in use until the changes are approved.',
            ),
            const SizedBox(height: 12),
          ],
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'BANK', label: Text('Bank account')),
              ButtonSegment(value: 'MOMO', label: Text('MoMo wallet')),
            ],
            selected: {_kind},
            onSelectionChanged: (value) => setState(() {
              _kind = value.single;
              _provider = _number = _branch = '';
            }),
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: ValueKey(_kind),
            initialValue: _provider,
            decoration: InputDecoration(
              labelText: wallet ? 'Network' : 'Bank name',
            ),
            maxLength: 60,
            onChanged: (v) => setState(() => _provider = v),
          ),
          TextFormField(
            initialValue: _name,
            decoration: const InputDecoration(labelText: 'Account name'),
            maxLength: 120,
            onChanged: (v) => setState(() => _name = v),
          ),
          TextFormField(
            key: ValueKey('number-$_kind'),
            initialValue: _number,
            decoration: InputDecoration(
              labelText: wallet ? 'Wallet number' : 'Account number',
              helperText: keepNumber
                  ? 'Leave blank to keep the current number.'
                  : null,
              errorText: (!_pending && _number.isEmpty) || validNumber
                  ? null
                  : 'Check the number.',
            ),
            maxLength: 64,
            keyboardType: wallet ? TextInputType.phone : TextInputType.text,
            onChanged: (v) => setState(() => _number = v),
          ),
          if (!wallet)
            TextFormField(
              initialValue: _branch,
              decoration: const InputDecoration(labelText: 'Branch (optional)'),
              maxLength: 80,
              onChanged: (v) => _branch = v,
            ),
          _picker(
            'Approver',
            _approver,
            approvers,
            (v) => setState(() => _approver = v),
          ),
          if (approvers.isEmpty)
            const Text('No independent approver is available.'),
          const SizedBox(height: 12),
          for (final file in _attached)
            ListTile(
              title: Text(file['fileName']),
              trailing: _pending && file['accountId'] == widget.account?['id']
                  ? IconButton(
                      tooltip: 'Remove file',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _removed.add(file['id'])),
                    )
                  : null,
            ),
          for (final file in _files)
            ListTile(
              title: Text(file.name),
              trailing: IconButton(
                tooltip: 'Remove file',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _files.remove(file)),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _picking ? null : _attach,
              icon: const Icon(Icons.attach_file),
              label: const Text('Attach files'),
            ),
          ),
          Text(
            _fileError ?? 'PDF, JPG or PNG · Up to 5 MB total',
            style: TextStyle(
              color: _fileError == null ? AppColors.muted : AppColors.red,
            ),
          ),
        ],
      ),
    );
  }
}

class _RequestMovement extends StatefulWidget {
  const _RequestMovement({
    required this.register,
    required this.kind,
    required this.submit,
  });
  final _Row register;
  final String kind;
  final Future<dynamic> Function(_Row body) submit;
  @override
  State<_RequestMovement> createState() => _RequestMovementState();
}

class _RequestMovementState extends State<_RequestMovement> {
  late final _key =
      'MOV-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 31)}';
  final _selected = <String>{};
  int? _source;
  int? _destination;
  String _amount = '';
  String _purpose = '';
  int? _approver;
  late int? _operator =
      _actors('disbursers').any((a) => a['id'] == widget.register['userId'])
      ? widget.register['userId']
      : null;
  int? _recipient;
  bool get _deposit => widget.kind == 'DEPOSIT';
  bool get _withdrawal => widget.kind == 'WITHDRAWAL';
  List<_Row> _actors(String role) => _rows(widget.register['actors'][role]);

  Widget _actor(
    String label,
    int? value,
    List<_Row> people,
    ValueChanged<int?> onChange,
  ) =>
      _picker(label, value, people, (value) => setState(() => onChange(value)));

  static const _pageSize = 25;
  late final _cash = _rows(
    widget.register['entries'],
  ).where((row) => row['available'] > 0).toList();
  String _query = '';
  String _collectionType = 'All';
  DateTimeRange? _dates;
  int _page = 0;

  List<_Row> get _matching {
    final query = _query.trim().toLowerCase();
    final start = _date(_dates?.start);
    final end = _date(_dates?.end);
    return _cash.where((row) {
      if (_collectionType != 'All' && row['type'] != _collectionType) {
        return false;
      }
      final date = _date(row['date']);
      if (_dates != null &&
          (date.compareTo(start) < 0 || date.compareTo(end) > 0)) {
        return false;
      }
      return query.isEmpty ||
          "${row['reference']} ${row['description']}".toLowerCase().contains(
            query,
          );
    }).toList();
  }

  Future<void> _chooseDates() async {
    final range = await showHistoryDateRange(
      context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
      initialRange: _dates,
      title: 'Collection dates',
    );
    if (range != null && mounted) {
      setState(() {
        _dates = range;
        _page = 0;
      });
    }
  }

  void _select(Iterable<_Row> rows) {
    setState(() => _selected.addAll(rows.map((row) => row['key'] as String)));
  }

  Widget _collections() {
    if (_cash.isEmpty) {
      return const Text('No available cash fees or confirmed shop handovers.');
    }
    final matching = _matching;
    final page = matching.skip(_page * _pageSize).take(_pageSize).toList();
    final hidden =
        _selected.length -
        matching.where((row) => _selected.contains(row['key'])).length;
    final allSelected = matching.every((row) => _selected.contains(row['key']));
    final pageSelected = page.every((row) => _selected.contains(row['key']));
    final label = switch (matching
        .map((row) => row['type'])
        .toSet()
        .singleOrNull) {
      'RECEIPT' => 'receipts',
      'MOVEMENT' => 'handovers',
      _ => 'collections',
    };
    final wide = MediaQuery.sizeOf(context).width >= 948;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flex(
          direction: wide ? Axis.horizontal : Axis.vertical,
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 255,
              child: TextFormField(
                initialValue: _query,
                decoration: const InputDecoration(
                  hintText: 'Search receipts',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) => setState(() {
                  _query = value;
                  _page = 0;
                }),
              ),
            ),
            SizedBox(
              width: 202,
              child: DropdownButtonFormField<String>(
                value: _collectionType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Collection type'),
                items: const [
                  DropdownMenuItem(
                    value: 'All',
                    child: Text('All collections'),
                  ),
                  DropdownMenuItem(
                    value: 'RECEIPT',
                    child: Text('School fees'),
                  ),
                  DropdownMenuItem(
                    value: 'MOVEMENT',
                    child: Text('Shop handovers'),
                  ),
                ],
                onChanged: (value) => setState(() {
                  _collectionType = value!;
                  _page = 0;
                }),
              ),
            ),
            Flexible(
              flex: wide ? 1 : 0,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: OutlinedButton.icon(
                      onPressed: _chooseDates,
                      icon: const Icon(Icons.date_range_outlined),
                      label: Text(
                        _dates == null
                            ? 'All dates'
                            : '${_date(_dates!.start)} to ${_date(_dates!.end)}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  if (_dates != null)
                    IconButton(
                      tooltip: 'Clear dates',
                      onPressed: () => setState(() {
                        _dates = null;
                        _page = 0;
                      }),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            if (matching.isNotEmpty) ...[
              TextButton(
                onPressed: allSelected ? null : () => _select(matching),
                child: Text('Select all ${matching.length} matching $label'),
              ),
              TextButton(
                onPressed: pageSelected ? null : () => _select(page),
                child: const Text('Select this page'),
              ),
            ],
            if (_selected.isNotEmpty)
              TextButton(
                onPressed: () => setState(_selected.clear),
                child: const Text('Clear selection'),
              ),
          ],
        ),
        if (hidden > 0)
          Text(
            '$hidden selected outside these filters',
            style: const TextStyle(color: AppColors.muted),
          ),
        if (matching.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text('No matching collections.'),
          )
        else ...[
          _DepositTable(
            rows: page,
            selected: _selected,
            onToggle: (row) {
              if (_selected.contains(row['key'])) {
                setState(() => _selected.remove(row['key']));
              } else {
                _select([row]);
              }
            },
          ),
          _DepositPages(
            page: _page,
            count: matching.length,
            pageSize: _pageSize,
            onPage: (value) => setState(() => _page = value),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final actors = _actors('disbursers');
    final approvers = _approvers(widget.register);
    final accounts = _rows(
      widget.register['accounts'],
    ).where((a) => a['status'] == 'APPROVED').toList();
    final sameAccount = _source != null && _source == _destination;
    final allocations = <String, num>{};
    int total = 0;
    final selectedRows = _cash
        .where((row) => _selected.contains(row['key']))
        .toList();
    for (final row in selectedRows) {
      final key = row['key'] as String;
      final cents = (row['available'] * 100).round() as int;
      allocations[key] = cents / 100;
      total += cents;
    }
    final amount = _deposit ? total : _cents(_amount);
    final ready =
        amount != null &&
        amount > 0 &&
        _operator != null &&
        _approver != null &&
        _purpose.trim().isNotEmpty &&
        (_deposit || _source != null) &&
        (_withdrawal || _destination != null) &&
        !sameAccount;
    return _MovementForm(
      title: 'Request ${_label(widget.kind).toLowerCase()}',
      action: 'Send for approval',
      summary: _deposit
          ? Text(
              '${_selected.length} selected · ${_money(total / 100)}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.green,
              ),
            )
          : null,
      review: _deposit
          ? _DepositReview(
              rows: selectedRows,
              account: accounts
                  .where((a) => a['id'] == _destination)
                  .firstOrNull,
              purpose: _purpose.trim(),
              operator:
                  actors
                      .where((a) => a['id'] == _operator)
                      .firstOrNull?['name'] ??
                  '',
              approver:
                  approvers
                      .where((a) => a['id'] == _approver)
                      .firstOrNull?['name'] ??
                  '',
            )
          : null,
      submit: ready
          ? () => widget.submit({
              'requestKey': _key,
              'kind': widget.kind,
              if (!_deposit) 'sourceAccountId': _source,
              if (!_withdrawal) 'destinationAccountId': _destination,
              'amount': amount / 100,
              'purpose': _purpose.trim(),
              'operatorId': _operator,
              'approverId': _approver,
              if (_recipient != null) 'recipientId': _recipient,
              if (_deposit) 'allocations': allocations,
            })
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_deposit)
            _picker(
              _withdrawal ? 'Account' : 'From account',
              _source,
              accounts,
              (v) => setState(() => _source = v),
              account: true,
            ),
          if (!_deposit && !_withdrawal) const SizedBox(height: 12),
          if (!_withdrawal)
            _picker(
              _deposit ? 'Account' : 'To account',
              _destination,
              accounts,
              (v) => setState(() => _destination = v),
              account: true,
              error: sameAccount ? 'Choose a different account.' : null,
            ),
          const SizedBox(height: 12),
          if (_deposit) ...[
            const Text(
              'Cash available to deposit',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            _collections(),
          ] else
            TextField(
              decoration: InputDecoration(
                labelText: 'Amount',
                prefixText: 'GH¢ ',
                errorText: _amount.isNotEmpty && amount == null
                    ? 'Enter a positive amount with up to two decimals.'
                    : null,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (v) => setState(() => _amount = v),
            ),
          const SizedBox(height: 12),
          TextFormField(
            initialValue: _purpose,
            decoration: const InputDecoration(labelText: 'Purpose'),
            maxLength: 500,
            onChanged: (v) => setState(() => _purpose = v),
          ),
          _actor(
            _deposit
                ? 'Who will deposit?'
                : _withdrawal
                ? 'Who will collect the cash?'
                : 'Who will transfer?',
            _operator,
            actors,
            (v) => _operator = v,
          ),
          if (_withdrawal) ...[
            const SizedBox(height: 12),
            _actor(
              'Cash recipient (optional)',
              _recipient,
              actors,
              (v) => _recipient = v,
            ),
          ],
          const SizedBox(height: 12),
          _actor('Approver', _approver, approvers, (v) => _approver = v),
          if (approvers.isEmpty)
            const Text('No independent approver is available.'),
        ],
      ),
    );
  }
}

class _DepositPages extends StatelessWidget {
  const _DepositPages({
    required this.page,
    required this.count,
    required this.pageSize,
    required this.onPage,
  });
  final int page;
  final int count;
  final int pageSize;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    final start = page * pageSize;
    final end = min(start + pageSize, count);
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text('${start + 1}–$end of $count'),
        if (count > pageSize) ...[
          IconButton(
            tooltip: 'Previous page',
            onPressed: page == 0 ? null : () => onPage(page - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: 'Next page',
            onPressed: end == count ? null : () => onPage(page + 1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ],
    );
  }
}

class _DepositTable extends StatelessWidget {
  const _DepositTable({
    required this.rows,
    this.selected = const {},
    this.onToggle,
  });
  final List<_Row> rows;
  final Set<String> selected;
  final ValueChanged<_Row>? onToggle;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 650),
      child: DataTable(
        horizontalMargin: 8,
        columnSpacing: 18,
        headingRowHeight: 40,
        dataRowMinHeight: 46,
        dataRowMaxHeight: double.infinity,
        showCheckboxColumn: false,
        headingRowColor: const WidgetStatePropertyAll(Color(0xFFF1F5F4)),
        columns: [
          if (onToggle != null) const DataColumn(label: Text('Select')),
          const DataColumn(label: Text('Receipt / handover')),
          const DataColumn(label: Text('Date')),
          const DataColumn(label: Text('Description')),
          DataColumn(
            label: Text(onToggle == null ? 'To deposit' : 'Available'),
            numeric: true,
          ),
        ],
        rows: rows.map(_row).toList(),
      ),
    ),
  );

  DataRow _row(_Row row) {
    final key = row['key'] as String;
    final checked = selected.contains(key);
    final available = row['available'] as num;
    return DataRow(
      key: ValueKey(key),
      selected: checked && onToggle != null,
      onSelectChanged: onToggle == null ? null : (_) => onToggle!(row),
      cells: [
        if (onToggle != null)
          DataCell(Checkbox(value: checked, onChanged: (_) => onToggle!(row))),
        DataCell(Text(row['reference'] ?? '—')),
        DataCell(Text(_date(row['date']))),
        DataCell(Text(row['description'])),
        DataCell(Text(_money(available))),
      ],
    );
  }
}

class _DepositReview extends StatefulWidget {
  const _DepositReview({
    required this.rows,
    required this.account,
    required this.purpose,
    required this.operator,
    required this.approver,
  });
  final List<_Row> rows;
  final _Row? account;
  final String purpose;
  final String operator;
  final String approver;

  @override
  State<_DepositReview> createState() => _DepositReviewState();
}

class _DepositReviewState extends State<_DepositReview> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    const size = _RequestMovementState._pageSize;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Details({
          if (widget.account != null) 'Account': _accountLabel(widget.account!),
          'Purpose': widget.purpose,
          'Deposited by': widget.operator,
          'Approver': widget.approver,
        }),
        const SizedBox(height: 16),
        const Text('Check the selected amounts against the cash in hand.'),
        const SizedBox(height: 10),
        _DepositTable(rows: widget.rows.skip(_page * size).take(size).toList()),
        _DepositPages(
          page: _page,
          pageSize: size,
          count: widget.rows.length,
          onPage: (p) => setState(() => _page = p),
        ),
      ],
    );
  }
}

class _MovementDetails extends StatefulWidget {
  const _MovementDetails({
    required this.item,
    required this.register,
    required this.submit,
    required this.allowAction,
    required this.slipLink,
  });
  final Widget? slipLink;
  final bool allowAction;
  final _Row item;
  final _Row register;
  final Future<dynamic> Function(String action, _Row body) submit;
  @override
  State<_MovementDetails> createState() => _MovementDetailsState();
}

class _MovementDetailsState extends State<_MovementDetails> {
  String _reference = '';
  String _amount = '';
  bool _confirmed = false;
  picker.PlatformFile? _slip;
  bool _picking = false;
  String? _slipError;

  Future<void> _attachSlip() async {
    setState(() => _picking = true);
    try {
      final result = await _pickDocuments();
      if (!mounted || result == null) return;
      final file = result.files.single;
      if (file.bytes == null || file.size == 0 || file.size > 5 * 1024 * 1024) {
        setState(() => _slipError = 'Choose a PDF, JPG or PNG up to 5 MB.');
        return;
      }
      setState(() {
        _slip = file;
        _slipError = null;
      });
    } catch (_) {
      if (mounted) setState(() => _slipError = 'Could not read this file.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final status = item['status'] as String;
    final kind = item['kind'] as String;
    final user = widget.register['userId'];
    final record =
        widget.allowAction &&
        status == 'APPROVED' &&
        item['operatorId'] == user;
    final receive =
        widget.allowAction &&
        status == 'AWAITING_RECEIPT' &&
        item['recipientId'] == user;
    final amount = item['amount'] as num;
    final matches = _cents(_amount) == (amount * 100).round();
    final wallet = _rows(widget.register['accounts']).any(
      (account) =>
          account['kind'] == 'MOMO' &&
          (account['id'] == item['sourceAccountId'] ||
              account['id'] == item['destinationAccountId']),
    );
    final referenceLabel = wallet
        ? 'MoMo transaction ID'
        : kind == 'DEPOSIT'
        ? 'Deposit slip reference'
        : 'Bank reference';
    final validReference = _reference.trim().isNotEmpty;
    final ready =
        (receive || record) &&
        matches &&
        _confirmed &&
        !_picking &&
        (receive || validReference);
    final allocations = item['allocations'] as Map? ?? {};
    return _MovementForm(
      title: "${_label(kind)} · MOV-${item['id']}",
      action: record
          ? _recordAction(kind)
          : receive
          ? 'Confirm receipt'
          : null,
      submit: ready
          ? () => widget.submit(receive ? 'receive' : 'record', {
              'amount': _cents(_amount)! / 100,
              'confirmed': _confirmed,
              if (record) 'reference': _reference.trim(),
              if (record && _slip != null) 'slip': _upload(_slip!),
            })
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _status(status),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            _money(amount),
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(color: AppColors.green),
          ),
          const SizedBox(height: 12),
          if (item['reference'] != null)
            _Details({referenceLabel: item['reference']}),
          if (widget.slipLink != null)
            Align(alignment: Alignment.centerLeft, child: widget.slipLink),
          _Details({
            'From': item['source'],
            'To': item['destination'],
            'Purpose': item['purpose'],
            'Requested by':
                "${item['requesterName']} · ${_date(item['requestedAt'])}",
            'Approver': item['approverName'],
            'Decision date': _date(item['decidedAt']),
            'Decision note': item['decisionNote'],
            'Handled by': item['operatorName'],
            'Recorded on': _date(item['recordedAt']),
            'Cash recipient': item['recipientName'],
            'Receipt confirmed': _date(item['receivedAt']),
          }),
          if (allocations.isNotEmpty)
            ExpansionTile(
              title: const Text('Linked collections'),
              tilePadding: EdgeInsets.zero,
              children: [
                for (final part in allocations.entries)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_collectionReference(part.key)),
                    trailing: Text(_money(part.value)),
                  ),
              ],
            ),
          if (record || receive) ...[
            const SizedBox(height: 16),
            TextField(
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: receive ? 'Amount received' : 'Actual amount',
                prefixText: 'GH¢ ',
                errorText: _amount.isNotEmpty && !matches
                    ? 'Enter exactly ${_money(amount)}.'
                    : null,
              ),
              onChanged: (v) => setState(() {
                _amount = v;
                _confirmed = false;
              }),
            ),
            if (record) ...[
              const SizedBox(height: 12),
              TextField(
                maxLength: 120,
                decoration: InputDecoration(
                  labelText: referenceLabel,
                  helperText: wallet
                      ? 'Use the ID from your MoMo confirmation.'
                      : 'Use the transaction, slip or cheque number.',
                  errorText: _reference.isNotEmpty && !validReference
                      ? 'Enter the reference as issued.'
                      : null,
                ),
                onChanged: (v) => setState(() => _reference = v),
              ),
              if (_slip == null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _picking ? null : _attachSlip,
                    icon: const Icon(Icons.attach_file),
                    label: Text(
                      wallet
                          ? 'Attach confirmation (optional)'
                          : 'Attach slip (optional)',
                    ),
                  ),
                )
              else
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.attach_file),
                  title: Text(
                    _slip!.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove slip',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _slip = null),
                  ),
                ),
              Text(
                _slipError ?? 'Photo or scan · PDF, JPG or PNG up to 5 MB',
                style: TextStyle(
                  color: _slipError == null ? AppColors.muted : AppColors.red,
                ),
              ),
            ],
            CheckboxListTile(
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              value: _confirmed,
              onChanged: matches
                  ? (v) => setState(() => _confirmed = v == true)
                  : null,
              title: Text(
                receive
                    ? "I confirm that I received exactly ${_money(amount)} from ${item['operatorName']} and the cash is in my possession."
                    : "I confirm that I moved exactly ${_money(amount)} from ${item['source']} to ${item['destination']}.",
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _collectionReference(String key) {
    final row = _rows(
      widget.register['entries'],
    ).where((r) => r['key'] == key).firstOrNull;
    return row == null ? key : "${row['description']} · ${row['reference']}";
  }
}
