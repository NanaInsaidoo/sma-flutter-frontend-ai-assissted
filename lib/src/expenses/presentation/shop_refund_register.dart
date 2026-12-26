import 'package:flutter/material.dart';

import '../../common/active_view_refresh.dart';
import '../../theme/app_theme.dart';
import '../../shop/domain/shop_refund_status.dart';
import '../../shop/presentation/shop_review_summary.dart';
import '../data/finance_api_client.dart';

Future<bool> showShopRefundPaymentDialog({
  required BuildContext context,
  required FinanceApiClient api,
  required String schoolId,
  required Map<String, dynamic> row,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _ShopRefundPaymentDialog(api: api, schoolId: schoolId, row: row),
    ) ==
    true;

class ShopRefundRegister extends StatefulWidget {
  const ShopRefundRegister({
    super.key,
    required this.api,
    required this.schoolId,
    required this.onPendingCountChanged,
  });

  final FinanceApiClient api;
  final String schoolId;
  final ValueChanged<int> onPendingCountChanged;

  static String path(String schoolId) =>
      '/api/schools/${Uri.encodeComponent(schoolId)}/finance/shop-refunds';

  static Future<List<Map<String, dynamic>>> load(
    FinanceApiClient api,
    String schoolId,
  ) async {
    final response = await api.get(path(schoolId));
    return (response as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  @override
  State<ShopRefundRegister> createState() => _ShopRefundRegisterState();
}

class _ShopRefundRegisterState extends State<ShopRefundRegister> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = false;
  bool _paying = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final rows = await ShopRefundRegister.load(widget.api, widget.schoolId);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _error = null;
      });
      widget.onPendingCountChanged(
        rows.where((row) => row['status'] == 'REFUND_PENDING').length,
      );
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _recordPayment(Map<String, dynamic> row) async {
    if (_paying || _loading) return;
    setState(() => _paying = true);
    try {
      final changed = await showShopRefundPaymentDialog(
        context: context,
        api: widget.api,
        schoolId: widget.schoolId,
        row: row,
      );
      if (changed && mounted) await _load();
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = _rows.where((row) => row['status'] == 'REFUND_PENDING');
    final paid = _rows.where((row) => row['status'] == 'COMPLETED');
    return ActiveViewRefresh(
      onInteraction: false,
      enabled: !_paying,
      onRefresh: _load,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Shop refunds',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                onPressed: _loading ? null : _load,
                tooltip: 'Refresh shop refunds',
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const Text(
            'Pay approved refunds from the main school account, then record the payment reference here.',
            style: TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: AppColors.red)),
          if ((!_loading || _rows.isNotEmpty) && _error == null) ...[
            _table('Awaiting payment', pending.toList(), true),
            const SizedBox(height: 16),
            _table('Paid refunds', paid.toList(), false),
          ],
        ],
      ),
    );
  }

  Widget _table(
    String title,
    List<Map<String, dynamic>> rows,
    bool payable,
  ) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Text('No refunds in this section.'),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: [
                  const DataColumn(label: Text('Receipt')),
                  const DataColumn(label: Text('Requisition')),
                  const DataColumn(label: Text('Customer')),
                  const DataColumn(label: Text('Approver')),
                  const DataColumn(
                    label: Text('Approved amount'),
                    numeric: true,
                  ),
                  const DataColumn(label: Text('Refund status')),
                  if (!payable) ...const [
                    DataColumn(label: Text('Payment date')),
                    DataColumn(label: Text('Book / account')),
                    DataColumn(label: Text('Payment reference')),
                    DataColumn(label: Text('Recorded by')),
                  ],
                  if (payable) const DataColumn(label: Text('Action')),
                ],
                rows: rows
                    .map(
                      (row) => DataRow(
                        cells: [
                          DataCell(Text('${row['receiptReference'] ?? "—"}')),
                          DataCell(Text('${row['requisitionCode'] ?? "—"}')),
                          DataCell(Text('${row['buyerName'] ?? "—"}')),
                          DataCell(Text('${row['approverName'] ?? "—"}')),
                          DataCell(Text(_money(row['refundAmount']))),
                          DataCell(
                            Text(
                              shopRefundStatusLabel(
                                    shopReturnStatusCode(row),
                                  ) ??
                                  (payable ? 'Refund pending' : 'Paid'),
                            ),
                          ),
                          if (!payable) ...[
                            DataCell(
                              Text(
                                _dateText(
                                  row['accountingPaymentDate'] ??
                                      row['refundedAt'],
                                ),
                              ),
                            ),
                            DataCell(Text('${row['accountingBook'] ?? "—"}')),
                            DataCell(Text('${row['refundReference'] ?? "—"}')),
                            DataCell(Text('${row['refundedByName'] ?? "—"}')),
                          ],
                          if (payable)
                            DataCell(
                              row['canRecordPayment'] == false
                                  ? const Text('Awaiting Accounting')
                                  : FilledButton(
                                      key: ValueKey(
                                        'accounting-pay-shop-refund-${row['id']}',
                                      ),
                                      onPressed: _paying || _loading
                                          ? null
                                          : () => _recordPayment(row),
                                      child: const Text('Record paid refund'),
                                    ),
                            ),
                        ],
                      ),
                    )
                    .toList(),
              ),
            ),
        ],
      ),
    ),
  );
}

class _ShopRefundPaymentDialog extends StatefulWidget {
  const _ShopRefundPaymentDialog({
    required this.api,
    required this.schoolId,
    required this.row,
  });

  final FinanceApiClient api;
  final String schoolId;
  final Map<String, dynamic> row;

  @override
  State<_ShopRefundPaymentDialog> createState() =>
      _ShopRefundPaymentDialogState();
}

class _ShopRefundPaymentDialogState extends State<_ShopRefundPaymentDialog> {
  final _form = GlobalKey<FormState>();
  final _reference = TextEditingController();
  String _method = 'BANK_TRANSFER';
  DateTime _paymentDate = DateTime.now();
  bool _paid = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;

  Future<void> _save() async {
    if (_saving || !_paid || _form.currentState?.validate() != true) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.post(
        '${ShopRefundRegister.path(widget.schoolId)}/${widget.row['id']}/payment',
        body: {
          'version': widget.row['version'],
          'amount': widget.row['refundAmount'],
          'method': _method,
          'reference': _reference.text.trim(),
          'paymentDate': _paymentDate.toIso8601String().split('T').first,
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: const Text('Record customer refund payment'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${widget.row['buyerName']}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '${widget.row['receiptReference']}',
                style: const TextStyle(color: AppColors.muted),
              ),
              if (widget.row['requisitionCode'] != null)
                Text('Requisition ${widget.row['requisitionCode']}'),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: ShopReviewSummary(
                  key: const ValueKey('accounting-refund-amount-summary'),
                  label: 'Approved refund amount',
                  value: _money(widget.row['refundAmount']),
                ),
              ),
              DropdownButtonFormField<String>(
                key: const ValueKey('accounting-refund-method'),
                value: _method,
                decoration: const InputDecoration(labelText: 'Payment method'),
                items: const [
                  DropdownMenuItem(
                    value: 'SCHOOL_CASH',
                    child: Text('School cash'),
                  ),
                  DropdownMenuItem(
                    value: 'DIRECT_MOMO',
                    child: Text('School Mobile Money'),
                  ),
                  DropdownMenuItem(
                    value: 'BANK_TRANSFER',
                    child: Text('Bank transfer'),
                  ),
                  DropdownMenuItem(value: 'CHEQUE', child: Text('Cheque')),
                ],
                onChanged: _saving
                    ? null
                    : (value) =>
                          setState(() => _method = value ?? 'BANK_TRANSFER'),
              ),
              const SizedBox(height: 12),
              const InputDecorator(
                decoration: InputDecoration(labelText: 'Funding account'),
                child: Text('Main school account'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('accounting-refund-reference'),
                controller: _reference,
                readOnly: _saving,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Payment or voucher reference',
                ),
                validator: _required,
                autovalidateMode: AutovalidateMode.onUserInteraction,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Payment date'),
                subtitle: Text(_dateText(_paymentDate.toIso8601String())),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: _saving
                    ? null
                    : () async {
                        final date = await showDatePicker(
                          context: context,
                          initialDate: _paymentDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now(),
                        );
                        if (date != null && mounted) {
                          setState(() => _paymentDate = date);
                        }
                      },
              ),
              CheckboxListTile(
                key: const ValueKey('accounting-refund-paid'),
                contentPadding: EdgeInsets.zero,
                value: _paid,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _paid = value == true),
                title: const Text(
                  'I confirm the approved amount has been paid to the customer.',
                ),
              ),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: AppColors.red)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('accounting-refund-submit'),
          onPressed: !_paid || _saving ? null : _save,
          child: Text(_saving ? 'Recording…' : 'Record payment'),
        ),
      ],
    ),
  );
}

String _money(dynamic amount) =>
    'GHS ${(num.tryParse('$amount') ?? 0).toStringAsFixed(2)}';

String _dateText(dynamic value) {
  if (value == null) return '—';
  if (value is List && value.length >= 3) {
    return '${value[0]}-${value[1].toString().padLeft(2, '0')}-${value[2].toString().padLeft(2, '0')}';
  }
  return '$value'.split('T').first;
}
