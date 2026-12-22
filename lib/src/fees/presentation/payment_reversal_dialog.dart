import 'package:flutter/material.dart';

import '../../common/approver_picker.dart';
import '../../theme/app_theme.dart';
import '../data/fee_api_client.dart';
import '../domain/fee_models.dart';
import '../../assessments/presentation/report_pdf_download_stub.dart'
    if (dart.library.html) '../../assessments/presentation/report_pdf_download_web.dart';

class PaymentReversalDialog extends StatefulWidget {
  const PaymentReversalDialog({
    super.key,
    required this.receiptNumber,
    required this.amount,
    required this.loadApprovers,
    required this.create,
    this.currentUserId = 0,
    this.existing,
    this.performAction,
    this.downloadConfirmation,
  }) : assert(
         existing == null ||
             (performAction != null && downloadConfirmation != null),
       );

  final String receiptNumber;
  final double amount;
  final Future<List<FeeAdjustmentApprover>> Function() loadApprovers;
  final Future<PaymentReversal> Function(
    String reason,
    int? approverId,
    bool submit,
  )
  create;
  final int currentUserId;
  final PaymentReversal? existing;
  final Future<PaymentReversal> Function(
    String action,
    String reason,
    int? approverId,
  )?
  performAction;
  final Future<List<int>> Function()? downloadConfirmation;

  @override
  State<PaymentReversalDialog> createState() => _PaymentReversalDialogState();
}

class _PaymentReversalDialogState extends State<PaymentReversalDialog> {
  late final TextEditingController _reason;
  late final TextEditingController _actionReason;
  late Future<List<FeeAdjustmentApprover>> _approvers;
  int? _approverId;
  bool _saving = false;
  String? _error;

  bool get _requester =>
      widget.existing?.requestedBy == '${widget.currentUserId}';
  bool get _approver =>
      !_requester && widget.existing?.approverId == widget.currentUserId;
  bool get _canSelectApprover => widget.existing == null || _requester;

  @override
  void initState() {
    super.initState();
    _reason = TextEditingController(text: widget.existing?.reason ?? '');
    _actionReason = TextEditingController();
    _approverId = widget.existing?.approverId == 0
        ? null
        : widget.existing?.approverId;
    _approvers = widget.loadApprovers();
  }

  @override
  void dispose() {
    _reason.dispose();
    _actionReason.dispose();
    super.dispose();
  }

  Future<void> _create(bool submit) async {
    if (_reason.text.trim().length < 10) {
      setState(
        () => _error = 'Enter a reversal reason of at least 10 characters.',
      );
      return;
    }
    if (submit && _approverId == null) {
      setState(
        () => _error = 'Select an approver or save the reversal as a draft.',
      );
      return;
    }
    await _run(() => widget.create(_reason.text.trim(), _approverId, submit));
  }

  Future<void> _action(String action) async {
    final reasonRequired = const {
      'CANCEL',
      'REASSIGN',
      'REJECT',
    }.contains(action);
    if (reasonRequired && _actionReason.text.trim().length < 5) {
      setState(
        () =>
            _error = 'Enter a reason of at least 5 characters for this action.',
      );
      return;
    }
    if ((action == 'SUBMIT' || action == 'REASSIGN') && _approverId == null) {
      setState(() => _error = 'Select an approver first.');
      return;
    }
    await _run(
      () => widget.performAction!(
        action,
        _actionReason.text.trim().isEmpty
            ? 'Approved'
            : _actionReason.text.trim(),
        _approverId,
      ),
    );
  }

  Future<void> _run(Future<PaymentReversal> Function() operation) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await operation();
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$error';
        });
      }
    }
  }

  Future<void> _downloadConfirmation() async {
    final reversal = widget.existing!;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final bytes = await widget.downloadConfirmation!();
      final reference = reversal.reversalReference.trim().isEmpty
          ? 'payment-reversal-${reversal.id}'
          : reversal.reversalReference.trim();
      final downloaded = await downloadReportPdf('$reference.pdf', bytes);
      if (!downloaded) {
        throw const FeeApiException(
          'The confirmation could not be downloaded.',
        );
      }
      if (mounted) setState(() => _saving = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    final active = existing?.isActive ?? true;
    return AlertDialog(
      title: Text(
        existing == null ? 'Request payment reversal' : 'Reversal request',
      ),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${widget.receiptNumber} · GH₵ ${widget.amount.toStringAsFixed(2)}\nApproval reverses the payment and retains the original receipt.',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 16),
              if (existing != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color:
                        (existing.status == 'APPROVED'
                                ? AppColors.green
                                : AppColors.amber)
                            .withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    existing.status.replaceAll('_', ' '),
                    style: TextStyle(
                      color: existing.status == 'APPROVED'
                          ? AppColors.green
                          : AppColors.amber,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                if (existing.reversalReference.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Reversal reference: ${existing.reversalReference}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
                const SizedBox(height: 14),
              ],
              TextField(
                key: const Key('payment-reversal-reason'),
                controller: _reason,
                enabled: existing == null,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Reason for reversal *',
                  alignLabelWithHint: true,
                ),
              ),
              if (active) ...[
                const SizedBox(height: 14),
                FutureBuilder<List<FeeAdjustmentApprover>>(
                  future: _approvers,
                  builder: (context, snapshot) {
                    final approvers =
                        (snapshot.data ?? const <FeeAdjustmentApprover>[])
                            .where(
                              (item) =>
                                  !_canSelectApprover ||
                                  item.id != widget.currentUserId,
                            )
                            .toList();
                    return ApproverFormField<int>(
                      key: const Key('payment-reversal-approver'),
                      value: approvers.any((item) => item.id == _approverId)
                          ? _approverId
                          : null,
                      decoration: const InputDecoration(labelText: 'Approver'),
                      options: approvers
                          .map(
                            (item) => ApproverOption(
                              value: item.id,
                              name: item.name,
                              role: item.role,
                            ),
                          )
                          .toList(),
                      onChanged: _saving || !_canSelectApprover
                          ? null
                          : (value) => setState(() => _approverId = value),
                    );
                  },
                ),
              ],
              if (existing != null && active) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _actionReason,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Action reason',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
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
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Close'),
        ),
        if (existing == null) ...[
          OutlinedButton(
            key: const Key('save-reversal-draft'),
            onPressed: _saving ? null : () => _create(false),
            child: const Text('Save draft'),
          ),
          FilledButton(
            key: const Key('submit-reversal'),
            onPressed: _saving ? null : () => _create(true),
            child: const Text('Submit for approval'),
          ),
        ] else if (existing.status == 'DRAFT' && _requester) ...[
          OutlinedButton(
            onPressed: _saving ? null : () => _action('CANCEL'),
            child: const Text('Cancel request'),
          ),
          FilledButton(
            onPressed: _saving ? null : () => _action('SUBMIT'),
            child: const Text('Submit for approval'),
          ),
        ] else if (existing.status == 'PENDING_APPROVAL') ...[
          if (_requester) ...[
            OutlinedButton(
              onPressed: _saving ? null : () => _action('CANCEL'),
              child: const Text('Cancel request'),
            ),
            OutlinedButton(
              onPressed: _saving ? null : () => _action('REASSIGN'),
              child: const Text('Change approver'),
            ),
          ],
          if (_approver) ...[
            OutlinedButton(
              onPressed: _saving ? null : () => _action('REJECT'),
              child: const Text('Reject'),
            ),
            FilledButton(
              key: const Key('approve-reversal'),
              onPressed: _saving ? null : () => _action('APPROVE'),
              child: const Text('Approve reversal'),
            ),
          ],
        ] else if (existing.status == 'APPROVED') ...[
          FilledButton.icon(
            key: const Key('download-reversal-confirmation'),
            onPressed: _saving ? null : _downloadConfirmation,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Download confirmation'),
          ),
        ],
      ],
    );
  }
}

class PaymentReversalMenu extends StatelessWidget {
  const PaymentReversalMenu({
    super.key,
    required this.onRequest,
    this.enabled = true,
  });

  final VoidCallback onRequest;
  final bool enabled;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    enabled: enabled,
    tooltip: 'Payment actions',
    icon: const Icon(
      Icons.more_horiz_rounded,
      color: AppColors.muted,
      size: 20,
    ),
    padding: EdgeInsets.zero,
    onSelected: (_) => onRequest(),
    itemBuilder: (_) => const [
      PopupMenuItem(value: 'reverse', child: Text('Request reversal')),
    ],
  );
}
