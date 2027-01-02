import '../../common/public_id.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../common/active_view_refresh.dart';
import '../../common/approver_picker.dart';
import '../../assessments/presentation/report_pdf_download_stub.dart'
    if (dart.library.html) '../../assessments/presentation/report_pdf_download_web.dart';
import '../../theme/app_theme.dart';
import '../data/fee_api_client.dart';
import '../domain/fee_models.dart';
import 'fee_activity_table.dart';

class PaymentReversalsContent extends StatefulWidget {
  const PaymentReversalsContent({
    super.key,
    required this.api,
    required this.customSchoolId,
    required this.currentTermId,
    required this.currentUserId,
    required this.onChanged,
  });

  final FeeApiClient api;
  final String customSchoolId;
  final int currentTermId;
  final int currentUserId;
  final Future<void> Function() onChanged;

  @override
  State<PaymentReversalsContent> createState() =>
      _PaymentReversalsContentState();
}

class _PaymentReversalsContentState extends State<PaymentReversalsContent> {
  final _tableScroll = ScrollController();
  List<PaymentReversal> _rows = const [];
  bool _loading = true;
  int _loadGeneration = 0;
  String? _error;
  String _query = '';
  String _status = 'ALL';
  String _term = 'CURRENT';
  String _requester = 'ALL';
  String _approver = 'ALL';
  int _page = 0;
  _ReversalColumn _sortColumn = _ReversalColumn.requested;
  bool _ascending = false;
  static const _pageSize = 10;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _tableScroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool background = false}) async {
    if (background && _loading) return;
    final generation = ++_loadGeneration;
    if (!background) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final rows = await widget.api.getSchoolPaymentReversals(
        customSchoolId: widget.customSchoolId,
      );
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _rows = rows;
          _loading = false;
          _error = null;
          if (!background) _page = 0;
        });
      }
    } catch (error) {
      if (mounted && generation == _loadGeneration && !background) {
        setState(() {
          _loading = false;
          _error = '$error';
        });
      }
    }
  }

  List<PaymentReversal> get _filtered {
    final query = _query.trim().toLowerCase();
    final values = _rows.where((row) {
      if (_status != 'ALL' && row.status != _status) return false;
      if (_term == 'CURRENT' && row.termId != widget.currentTermId) {
        return false;
      }
      if (_requester != 'ALL' && row.requesterName != _requester) return false;
      if (_approver != 'ALL' && row.approverName != _approver) return false;
      if (query.isEmpty) return true;
      return row.studentName.toLowerCase().contains(query) ||
          publicIdMatches(row.customStudentId, query) ||
          publicIdMatches(row.receiptNumber, query) ||
          publicIdMatches(row.paymentReference, query) ||
          publicIdMatches(row.reversalReference, query);
    }).toList();
    values.sort((a, b) {
      final result = _sortColumn.compare(a, b);
      return result == 0
          ? b.id.compareTo(a.id)
          : (_ascending ? result : -result);
    });
    return values;
  }

  bool _openingReversal = false;

  Future<void> _open(PaymentReversal reversal) async {
    if (_openingReversal) return;
    _openingReversal = true;
    try {
      final changed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _ReversalQueueDialog(
          api: widget.api,
          customSchoolId: widget.customSchoolId,
          currentUserId: widget.currentUserId,
          reversal: reversal,
        ),
      );
      if (changed == true) {
        if (!mounted) return;
        await _load();
        if (mounted) await widget.onChanged();
      }
    } finally {
      _openingReversal = false;
    }
  }

  int _count(String status) =>
      _rows.where((row) => row.status == status).length;

  @override
  Widget build(BuildContext context) {
    return ActiveViewRefresh(
      onRefresh: () => _load(background: true),
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 90),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          children: [
            Text('Could not load reversals: $_error'),
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    final filtered = _filtered;
    final pageCount = filtered.isEmpty
        ? 1
        : (filtered.length / _pageSize).ceil();
    if (_page >= pageCount) _page = pageCount - 1;
    final start = _page * _pageSize;
    final pageRows = filtered.skip(start).take(_pageSize).toList();
    final requesters =
        _rows
            .map((row) => row.requesterName)
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final approvers =
        _rows
            .map((row) => row.approverName)
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Payment Reversals',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Track reversal requests and their approval status.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Refresh'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _Metric(
              label: 'Draft',
              count: _count('DRAFT'),
              color: AppColors.muted,
              onTap: () => setState(() {
                _status = 'DRAFT';
                _page = 0;
              }),
            ),
            _Metric(
              label: 'Pending approval',
              count: _count('PENDING_APPROVAL'),
              color: AppColors.amber,
              onTap: () => setState(() {
                _status = 'PENDING_APPROVAL';
                _page = 0;
              }),
            ),
            _Metric(
              label: 'Approved',
              count: _count('APPROVED'),
              color: AppColors.green,
              onTap: () => setState(() {
                _status = 'APPROVED';
                _page = 0;
              }),
            ),
            _Metric(
              label: 'Rejected',
              count: _count('REJECTED'),
              color: AppColors.red,
              onTap: () => setState(() {
                _status = 'REJECTED';
                _page = 0;
              }),
            ),
            _Metric(
              label: 'Cancelled',
              count: _count('CANCELLED'),
              color: AppColors.muted,
              onTap: () => setState(() {
                _status = 'CANCELLED';
                _page = 0;
              }),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 300,
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'Student, receipt or reversal reference',
                    ),
                    onChanged: (value) => setState(() {
                      _query = value;
                      _page = 0;
                    }),
                  ),
                ),
                _Filter(
                  value: _status,
                  label: 'Status',
                  values: const {
                    'ALL': 'All statuses',
                    'DRAFT': 'Draft',
                    'PENDING_APPROVAL': 'Pending approval',
                    'APPROVED': 'Approved',
                    'REJECTED': 'Rejected',
                    'CANCELLED': 'Cancelled',
                  },
                  onChanged: (value) => setState(() {
                    _status = value;
                    _page = 0;
                  }),
                ),
                _Filter(
                  value: _term,
                  label: 'Term',
                  values: const {'CURRENT': 'Current term', 'ALL': 'All terms'},
                  onChanged: (value) => setState(() {
                    _term = value;
                    _page = 0;
                  }),
                ),
                _NameFilter(
                  value: _requester,
                  label: 'Requester',
                  names: requesters,
                  onChanged: (value) => setState(() {
                    _requester = value;
                    _page = 0;
                  }),
                ),
                _NameFilter(
                  value: _approver,
                  label: 'Approver',
                  names: approvers,
                  onChanged: (value) => setState(() {
                    _approver = value;
                    _page = 0;
                  }),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (pageRows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(48),
                  child: Text(
                    'No reversal requests match these filters.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                )
              else
                FeeActivityTable(
                  columns: [
                    for (final column in _ReversalColumn.values) column.layout,
                  ],
                  rows: [for (final row in pageRows) _tableRow(row)],
                  scrollController: _tableScroll,
                  sortColumn: _sortColumn.index,
                  ascending: _ascending,
                  onSort: (index, ascending) => setState(() {
                    _sortColumn = _ReversalColumn.values[index];
                    _ascending = ascending;
                    _page = 0;
                  }),
                ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Text(
                      '${filtered.length} request${filtered.length == 1 ? '' : 's'}',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Previous page',
                          onPressed: _page == 0
                              ? null
                              : () => setState(() => _page--),
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        Text('Page ${_page + 1} of $pageCount'),
                        IconButton(
                          tooltip: 'Next page',
                          onPressed: _page + 1 >= pageCount
                              ? null
                              : () => setState(() => _page++),
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  DataRow _tableRow(PaymentReversal row) {
    final access = _ReversalAccess.forUser(row, widget.currentUserId);
    return DataRow(
      key: ValueKey(row.id),
      onSelectChanged: (_) => _open(row),
      cells: [
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FeeTableText(
                _studentName(row),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              if (row.studentName.isNotEmpty && row.customStudentId.isNotEmpty)
                FeeTableText(
                  displayPublicId(row.customStudentId),
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
            ],
          ),
        ),
        DataCell(FeeTableText(_receiptReference(row))),
        DataCell(
          FeeTableText(
            _money(row.amount),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        DataCell(_StatusPill(status: row.status)),
        DataCell(FeeTableText(_approverName(row), maxLines: 2)),
        DataCell(FeeTableText(_date(row.createdAt))),
        DataCell(
          TextButton(
            key: ValueKey('open-payment-reversal-${row.id}'),
            onPressed: () => _open(row),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Text(access.label),
          ),
        ),
      ],
    );
  }
}

enum _ReversalColumn {
  student(FeeTableColumn('Student', 170)),
  receipt(FeeTableColumn('Original receipt', 174)),
  amount(FeeTableColumn('Amount', 112, numeric: true)),
  status(FeeTableColumn('Status', 126)),
  approver(FeeTableColumn('Approver', 140)),
  requested(FeeTableColumn('Requested', 122));

  const _ReversalColumn(this.layout);

  final FeeTableColumn layout;

  int compare(PaymentReversal a, PaymentReversal b) {
    int byText(String left, String right) =>
        left.toLowerCase().compareTo(right.toLowerCase());

    return switch (this) {
      student => byText(_studentName(a), _studentName(b)),
      receipt => byText(_receiptReference(a), _receiptReference(b)),
      amount => a.amount.compareTo(b.amount),
      status => byText(_statusLabel(a.status), _statusLabel(b.status)),
      approver => byText(_approverName(a), _approverName(b)),
      requested =>
        a.createdAt == null
            ? (b.createdAt == null ? 0 : -1)
            : (b.createdAt == null ? 1 : a.createdAt!.compareTo(b.createdAt!)),
    };
  }
}

enum _ReversalAccess {
  review('Review', 'Review payment reversal'),
  manage('Manage', 'Manage payment reversal'),
  view('View details', 'Payment reversal details');

  const _ReversalAccess(this.label, this.title);

  final String label;
  final String title;

  static _ReversalAccess forUser(PaymentReversal row, int userId) {
    if (!row.isActive || userId <= 0) return view;
    if (row.requestedBy == '$userId') return manage;
    return row.status == 'PENDING_APPROVAL' && row.approverId == userId
        ? review
        : view;
  }
}

String _studentName(PaymentReversal row) => row.studentName.isEmpty
    ? (row.customStudentId.isEmpty
          ? 'Student unavailable'
          : row.customStudentId)
    : row.studentName;

String _receiptReference(PaymentReversal row) => row.receiptNumber.isEmpty
    ? 'Receipt unavailable'
    : displayPublicId(row.receiptNumber);

String _approverName(PaymentReversal row) =>
    row.approverName.isEmpty ? 'Not assigned' : row.approverName;

String _money(double amount) => 'GH₵ ${amount.toStringAsFixed(2)}';

String _statusLabel(String status) => switch (status) {
  'PENDING_APPROVAL' => 'Pending approval',
  'DRAFT' => 'Draft',
  'APPROVED' => 'Approved',
  'REJECTED' => 'Rejected',
  'CANCELLED' => 'Cancelled',
  _ => 'Unknown',
};

class _ReversalQueueDialog extends StatefulWidget {
  const _ReversalQueueDialog({
    required this.api,
    required this.customSchoolId,
    required this.currentUserId,
    required this.reversal,
  });
  final FeeApiClient api;
  final String customSchoolId;
  final int currentUserId;
  final PaymentReversal reversal;
  @override
  State<_ReversalQueueDialog> createState() => _ReversalQueueDialogState();
}

class _ReversalQueueDialogState extends State<_ReversalQueueDialog> {
  final _reason = TextEditingController();
  bool _busy = false;
  String? _error;
  int? _approverId;
  Future<List<FeeAdjustmentApprover>>? _approvers;
  @override
  void initState() {
    super.initState();
    _approverId = widget.reversal.approverId == 0
        ? null
        : widget.reversal.approverId;
    if (_access == _ReversalAccess.manage) {
      _approvers = widget.api.getFeeAdjustmentApprovers(widget.customSchoolId);
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  _ReversalAccess get _access =>
      _ReversalAccess.forUser(widget.reversal, widget.currentUserId);

  Future<void> _action(String action) async {
    if (const {'REJECT', 'CANCEL', 'REASSIGN'}.contains(action) &&
        _reason.text.trim().length < 5) {
      setState(() => _error = 'Enter a reason of at least 5 characters.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.performPaymentReversalAction(
        customSchoolId: widget.customSchoolId,
        reversalId: widget.reversal.id,
        action: action,
        reason: _reason.text.trim().isEmpty ? 'Approved' : _reason.text,
        approverId: _approverId,
      );
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$error';
        });
      }
    }
  }

  Future<void> _receipt() async {
    await _download(
      widget.api.downloadPaymentReceipts(
        customSchoolId: widget.customSchoolId,
        paymentIds: [widget.reversal.paymentId],
      ),
      '${_receiptReference(widget.reversal)}.pdf',
    );
  }

  Future<void> _confirmation() async {
    await _download(
      widget.api.downloadPaymentReversalConfirmation(
        customSchoolId: widget.customSchoolId,
        reversalId: widget.reversal.id,
      ),
      '${widget.reversal.reversalReference}.pdf',
    );
  }

  Future<void> _download(Future<List<int>> future, String name) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await downloadReportPdf(name, await future);
      if (!ok) {
        throw const FeeApiException('The document could not be downloaded.');
      }
      if (mounted) {
        setState(() => _busy = false);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reversal;
    return AlertDialog(
      title: Text(_access.title),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _StatusPill(status: r.status),
                  const Spacer(),
                  Text(
                    _money(r.amount),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _Line('Student', _studentName(r)),
              _Line('Original receipt', _receiptReference(r)),
              if (r.paymentReference.isNotEmpty)
                _Line('Payment reference', r.paymentReference),
              _Line(
                'Requested by',
                r.requesterName.isEmpty ? 'Former user' : r.requesterName,
              ),
              _Line('Assigned approver', _approverName(r)),
              _Line('Reason', r.reason),
              if (r.decisionReason.isNotEmpty)
                _Line('Decision reason', r.decisionReason),
              if (r.decidedByName.isNotEmpty)
                _Line('Decision made by', r.decidedByName),
              if (r.reversalReference.isNotEmpty)
                _Line('Reversal reference', r.reversalReference),
              if (_access == _ReversalAccess.manage) ...[
                const SizedBox(height: 12),
                FutureBuilder<List<FeeAdjustmentApprover>>(
                  future: _approvers,
                  builder: (context, snapshot) {
                    final rows =
                        (snapshot.data ?? const <FeeAdjustmentApprover>[])
                            .where((item) => item.id != widget.currentUserId)
                            .toList();
                    return ApproverFormField<int>(
                      value: rows.any((item) => item.id == _approverId)
                          ? _approverId
                          : null,
                      decoration: const InputDecoration(labelText: 'Approver'),
                      options: rows
                          .map(
                            (item) => ApproverOption(
                              value: item.id,
                              name: item.name,
                              role: item.role,
                            ),
                          )
                          .toList(),
                      onChanged: _busy
                          ? null
                          : (value) => setState(() => _approverId = value),
                    );
                  },
                ),
              ],
              if (_access != _ReversalAccess.view) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _reason,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Action reason',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: AppColors.red,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Close'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _receipt,
          icon: const Icon(Icons.receipt_long_outlined),
          label: const Text('Original receipt'),
        ),
        if (r.status == 'APPROVED')
          FilledButton.icon(
            onPressed: _busy ? null : _confirmation,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Confirmation'),
          ),
        if (r.status == 'DRAFT' && _access == _ReversalAccess.manage)
          FilledButton(
            onPressed: _busy || _approverId == null
                ? null
                : () => _action('SUBMIT'),
            child: const Text('Submit'),
          ),
        if (r.status == 'PENDING_APPROVAL' &&
            _access == _ReversalAccess.manage) ...[
          OutlinedButton(
            onPressed: _busy ? null : () => _action('CANCEL'),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: _busy || _approverId == null
                ? null
                : () => _action('REASSIGN'),
            child: const Text('Change approver'),
          ),
        ],
        if (_access == _ReversalAccess.review) ...[
          OutlinedButton(
            onPressed: _busy ? null : () => _action('REJECT'),
            child: const Text('Reject'),
          ),
          FilledButton(
            onPressed: _busy ? null : () => _action('APPROVE'),
            child: const Text('Approve'),
          ),
        ],
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.count,
    required this.color,
    required this.onTap,
  });
  final String label;
  final int count;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      width: 190,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: color.withValues(alpha: .35)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          Text(
            '$count',
            style: TextStyle(
              color: color,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Filter extends StatelessWidget {
  const _Filter({
    required this.value,
    required this.label,
    required this.values,
    required this.onChanged,
  });
  final String value, label;
  final Map<String, String> values;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 175,
    child: DropdownButtonFormField<String>(
      value: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: values.entries
          .map(
            (e) => DropdownMenuItem(
              value: e.key,
              child: Text(
                e.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: (value) {
        if (value != null) onChanged(value);
      },
    ),
  );
}

class _NameFilter extends StatelessWidget {
  const _NameFilter({
    required this.value,
    required this.label,
    required this.names,
    required this.onChanged,
  });
  final String value, label;
  final List<String> names;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => _Filter(
    value: value,
    label: label,
    values: {
      'ALL': 'All ${label.toLowerCase()}s',
      if (value != 'ALL') value: value,
      for (final name in names) name: name,
    },
    onChanged: onChanged,
  );
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});
  final String status;
  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'APPROVED' => AppColors.green,
      'PENDING_APPROVAL' => AppColors.amber,
      'REJECTED' => AppColors.red,
      _ => AppColors.muted,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        _statusLabel(status),
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 150,
          child: Text(
            label.toUpperCase(),
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        Expanded(
          child: Text(
            displayPublicIds(value),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

String _date(DateTime? value) => value == null
    ? 'Not recorded'
    : '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
