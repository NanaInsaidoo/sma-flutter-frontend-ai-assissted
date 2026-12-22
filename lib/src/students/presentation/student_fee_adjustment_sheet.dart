import 'package:flutter/material.dart';

import '../../common/approver_picker.dart';
import '../../fees/domain/fee_models.dart';
import '../../theme/app_theme.dart';
import '../domain/student_models.dart';

Future<StudentFeeAdjustment?> showStudentFeeAdjustmentForm(
  BuildContext context, {
  required String studentId,
  required String studentName,
  required int termId,
  required String term,
  required String academicYear,
  required List<StudentFeeItem> fees,
  required List<StudentFeeAdjustment> currentAdjustments,
  required StudentsRepository repository,
  StudentFeeAdjustment? initialAdjustment,
  StudentFeeAdjustment? reversingAdjustment,
}) async {
  final approvers = await repository.getFeeAdjustmentApprovers();
  if (!context.mounted) return null;
  return showGeneralDialog<StudentFeeAdjustment>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Close fee adjustment form',
    barrierColor: Colors.black.withValues(alpha: .44),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (context, animation, secondaryAnimation) => Align(
      alignment: Alignment.centerRight,
      child: _FeeAdjustmentSheet(
        studentId: studentId,
        studentName: studentName,
        feeTermId: termId,
        fees: fees,
        term: term,
        academicYear: academicYear,
        currentAdjustments: currentAdjustments,
        repository: repository,
        approvers: approvers,
        initialAdjustment: initialAdjustment,
        reversingAdjustment: reversingAdjustment,
      ),
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        SlideTransition(
          position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
              .animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
          child: child,
        ),
  );
}

Future<String?> requestAdjustmentCancellation(BuildContext context) {
  var reason = '';
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Cancel adjustment request?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The request will be closed and kept in the audit history.',
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('cancel-adjustment-reason'),
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Reason *'),
              onChanged: (value) => setState(() => reason = value.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep request'),
          ),
          FilledButton(
            onPressed: reason.isEmpty
                ? null
                : () => Navigator.pop(context, reason),
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            child: const Text('Cancel request'),
          ),
        ],
      ),
    ),
  );
}

class _FeeAdjustmentSheet extends StatefulWidget {
  const _FeeAdjustmentSheet({
    required this.studentId,
    required this.studentName,
    required this.feeTermId,
    required this.fees,
    required this.term,
    required this.academicYear,
    required this.currentAdjustments,
    required this.repository,
    required this.approvers,
    this.initialAdjustment,
    this.reversingAdjustment,
  });

  final String studentId;
  final String studentName;
  final int feeTermId;
  final List<StudentFeeItem> fees;
  final String term;
  final String academicYear;
  final List<StudentFeeAdjustment> currentAdjustments;
  final StudentsRepository repository;
  final List<FeeAdjustmentApprover> approvers;
  final StudentFeeAdjustment? initialAdjustment;
  final StudentFeeAdjustment? reversingAdjustment;

  @override
  State<_FeeAdjustmentSheet> createState() => _FeeAdjustmentSheetState();
}

class _FeeAdjustmentSheetState extends State<_FeeAdjustmentSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _reasonController = TextEditingController();
  final _changeReasonController = TextEditingController();
  String? _feeName;
  StudentFeeAdjustmentType _type = StudentFeeAdjustmentType.discount;
  StudentFeeAdjustmentStatus _status = StudentFeeAdjustmentStatus.pending;
  int? _approverId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final reversing = widget.reversingAdjustment;
    if (reversing != null) {
      _feeName = reversing.feeName;
      _type = reversing.type == StudentFeeAdjustmentType.discount
          ? StudentFeeAdjustmentType.surcharge
          : StudentFeeAdjustmentType.discount;
      _status = StudentFeeAdjustmentStatus.complete;
      _amountController.text = reversing.amount.toStringAsFixed(
        reversing.amount % 1 == 0 ? 0 : 2,
      );
      _reasonController.text = 'Reversal of ${reversing.id}: ';
      return;
    }
    final initial = widget.initialAdjustment;
    if (initial == null) return;
    _feeName = initial.feeName;
    _type = initial.type;
    _status = initial.status == StudentFeeAdjustmentStatus.changesRequested
        ? StudentFeeAdjustmentStatus.draft
        : initial.status;
    _amountController.text = initial.amount.toStringAsFixed(
      initial.amount % 1 == 0 ? 0 : 2,
    );
    _reasonController.text = initial.description;
    _approverId = initial.assignedApproverId > 0
        ? initial.assignedApproverId
        : null;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _reasonController.dispose();
    _changeReasonController.dispose();
    super.dispose();
  }

  double? get _currentAdjustedFee {
    final feeName = _feeName;
    if (feeName == null) return null;
    final original = widget.fees
        .where((fee) => fee.name == feeName)
        .fold<double>(0, (sum, fee) => sum + fee.amount);
    final approved = widget.currentAdjustments
        .where(
          (item) =>
              item.affectsBalance &&
              item.feeName == feeName &&
              item.id != widget.initialAdjustment?.id,
        )
        .fold<double>(0, (sum, item) => sum + item.signedAmount);
    return original + approved;
  }

  double? get _proposedEffect {
    final amount = double.tryParse(_amountController.text.trim());
    if (amount == null || amount <= 0) return null;
    return _type == StudentFeeAdjustmentType.discount
        ? -amount.abs()
        : amount.abs();
  }

  double? get _projectedFee {
    final current = _currentAdjustedFee;
    final proposed = _proposedEffect;
    if (current == null || proposed == null) return null;
    return current + proposed;
  }

  Future<void> _save() async {
    final valid = _formKey.currentState?.validate() ?? false;
    if (_status == StudentFeeAdjustmentStatus.pending && _approverId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Select an approver to submit this request, or save it as a draft.',
          ),
          backgroundColor: AppColors.amber,
        ),
      );
      return;
    }
    if (!valid) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final amount = double.parse(_amountController.text.trim());
    final fee = widget.fees.firstWhere((item) => item.name == _feeName);
    setState(() => _saving = true);
    try {
      final initial = widget.initialAdjustment;
      final result = initial == null
          ? await widget.repository.createFeeAdjustment(
              customStudentId: widget.studentId,
              termId: widget.feeTermId,
              feeId: fee.id,
              type: _type,
              amount: amount,
              description: _reasonController.text.trim(),
              status: _status,
              approverId: _approverId,
            )
          : await widget.repository.updateFeeAdjustment(
              adjustment: initial,
              feeId: fee.id,
              amount: amount,
              description: _reasonController.text.trim(),
              changeReason: _changeReasonController.text.trim(),
              approverId: _approverId,
            );
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error'), backgroundColor: AppColors.red),
      );
    }
  }

  Future<void> _cancelRequest() async {
    final adjustment = widget.initialAdjustment;
    if (adjustment == null) return;
    final reason = await requestAdjustmentCancellation(context);
    if (reason == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final cancelled = await widget.repository.cancelFeeAdjustment(
        adjustment: adjustment,
        reason: reason,
      );
      if (mounted) Navigator.of(context).pop(cancelled);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error'), backgroundColor: AppColors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final reversing = widget.reversingAdjustment != null;
    final editing = widget.initialAdjustment != null;
    final actionLabel = reversing
        ? 'Record reversal'
        : editing
        ? _status == StudentFeeAdjustmentStatus.pending &&
                  widget.initialAdjustment?.status ==
                      StudentFeeAdjustmentStatus.draft
              ? 'Submit for approval'
              : 'Save changes'
        : switch (_status) {
            StudentFeeAdjustmentStatus.pending => 'Submit for approval',
            _ => 'Save adjustment',
          };
    return Material(
      color: Colors.white,
      child: SafeArea(
        child: SizedBox(
          width: 500,
          height: double.infinity,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 14, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            reversing
                                ? 'Reverse fee adjustment'
                                : widget.initialAdjustment == null
                                ? 'Create fee adjustment'
                                : 'Edit fee adjustment',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            reversing
                                ? 'Create an equal opposite entry while preserving the original record.'
                                : 'Apply a one-off discount or surcharge.',
                            style: TextStyle(color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(22),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ReadOnlyAdjustmentContext(
                          label: 'Student',
                          value: '${widget.studentName} · ${widget.studentId}',
                        ),
                        const SizedBox(height: 10),
                        _ReadOnlyAdjustmentContext(
                          label: 'Academic period',
                          value: [
                            widget.term,
                            widget.academicYear,
                          ].where((part) => part.isNotEmpty).join(' · '),
                        ),
                        if (reversing) ...[
                          const SizedBox(height: 10),
                          _ReadOnlyAdjustmentContext(
                            key: const Key('reversing-adjustment-context'),
                            label: 'Reversing adjustment',
                            value:
                                '${widget.reversingAdjustment!.id} · ${widget.reversingAdjustment!.description}',
                          ),
                        ],
                        const SizedBox(height: 20),
                        DropdownButtonFormField<String>(
                          key: const Key('adjustment-fee-item'),
                          value: _feeName,
                          decoration: const InputDecoration(
                            labelText: 'Fee item *',
                          ),
                          items: [
                            ...widget.fees.map(
                              (fee) => DropdownMenuItem(
                                key: Key('adjustment-fee-option-${fee.id}'),
                                value: fee.name,
                                child: Text(
                                  '${fee.name} · ${_money(fee.amount)}',
                                ),
                              ),
                            ),
                          ],
                          onChanged: reversing
                              ? null
                              : (value) => setState(() => _feeName = value),
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          validator: (value) => value == null
                              ? 'Select the fee item to adjust'
                              : null,
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'ADJUSTMENT TYPE',
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _AdjustmentTypeButton(
                                label: 'Discount',
                                caption: 'Reduces the fee',
                                icon: Icons.remove_circle_outline_rounded,
                                selected:
                                    _type == StudentFeeAdjustmentType.discount,
                                color: AppColors.green,
                                onTap: reversing || editing
                                    ? null
                                    : () => setState(
                                        () => _type =
                                            StudentFeeAdjustmentType.discount,
                                      ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _AdjustmentTypeButton(
                                label: 'Surcharge',
                                caption: 'Increases the fee',
                                icon: Icons.add_circle_outline_rounded,
                                selected:
                                    _type == StudentFeeAdjustmentType.surcharge,
                                color: AppColors.red,
                                onTap: reversing || editing
                                    ? null
                                    : () => setState(
                                        () => _type =
                                            StudentFeeAdjustmentType.surcharge,
                                      ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        TextFormField(
                          key: const Key('adjustment-amount'),
                          controller: _amountController,
                          readOnly: reversing,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Amount (GH\u20b5) *',
                            prefixText: 'GH\u20b5 ',
                            helperText:
                                'Enter a positive amount. The adjustment type controls the sign.',
                          ),
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          validator: (value) {
                            final amount = double.tryParse(value?.trim() ?? '');
                            if (amount == null || amount <= 0) {
                              return 'Enter an amount greater than zero';
                            }
                            return null;
                          },
                          onChanged: (_) => setState(() {}),
                        ),
                        if (_projectedFee case final projected?) ...[
                          const SizedBox(height: 10),
                          Container(
                            key: const Key('adjustment-fee-preview'),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _AdjustmentPreviewLine(
                                  label: 'Current adjusted fee',
                                  value: _projectedMoney(
                                    _currentAdjustedFee ?? 0,
                                  ),
                                ),
                                const SizedBox(height: 7),
                                _AdjustmentPreviewLine(
                                  label: 'This request',
                                  value:
                                      '${(_proposedEffect ?? 0) >= 0 ? '+' : '−'}${_money((_proposedEffect ?? 0).abs())}',
                                  emphasize: true,
                                ),
                                const Divider(height: 18),
                                _AdjustmentPreviewLine(
                                  label: 'Projected fee if approved',
                                  value: _projectedMoney(projected),
                                  emphasize: true,
                                ),
                                if (projected < 0) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Warning: this adjustment will make the fee negative.',
                                    style: const TextStyle(
                                      color: AppColors.red,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        TextFormField(
                          key: const Key('adjustment-reason'),
                          controller: _reasonController,
                          minLines: 3,
                          maxLines: 5,
                          decoration: const InputDecoration(
                            labelText: 'Reason *',
                            hintText:
                                'Explain why this adjustment is being made',
                          ),
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          validator: (value) => (value?.trim().isEmpty ?? true)
                              ? 'Enter a reason for the adjustment'
                              : null,
                        ),
                        if (editing &&
                            widget.initialAdjustment?.status ==
                                StudentFeeAdjustmentStatus.pending) ...[
                          const SizedBox(height: 18),
                          TextFormField(
                            key: const Key('adjustment-change-reason'),
                            controller: _changeReasonController,
                            minLines: 2,
                            maxLines: 3,
                            decoration: const InputDecoration(
                              labelText: 'Reason for changing this request *',
                            ),
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            validator: (value) =>
                                (value?.trim().isEmpty ?? true)
                                ? 'Explain why the pending request is being changed'
                                : null,
                          ),
                        ],
                        const SizedBox(height: 18),
                        if (!reversing &&
                            (!editing ||
                                widget.initialAdjustment?.status ==
                                    StudentFeeAdjustmentStatus.draft))
                          DropdownButtonFormField<StudentFeeAdjustmentStatus>(
                            key: const Key('adjustment-processing'),
                            value: _status,
                            decoration: const InputDecoration(
                              labelText: 'Processing option *',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: StudentFeeAdjustmentStatus.draft,
                                child: Text('Save as draft'),
                              ),
                              DropdownMenuItem(
                                value: StudentFeeAdjustmentStatus.pending,
                                child: Text('Submit for approval'),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _status = value!),
                          ),
                        if (!reversing &&
                            _status == StudentFeeAdjustmentStatus.pending) ...[
                          const SizedBox(height: 12),
                          ApproverFormField<int>(
                            key: const Key('adjustment-approver'),
                            value: _approverId,
                            decoration: const InputDecoration(
                              labelText: 'Assigned approver *',
                            ),
                            options: widget.approvers
                                .map(
                                  (item) => ApproverOption(
                                    value: item.id,
                                    name: item.name,
                                    role: item.role,
                                  ),
                                )
                                .toList(),
                            validator: (value) => value == null
                                ? 'Select the person who must approve this request'
                                : null,
                            onChanged: (value) =>
                                setState(() => _approverId = value),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: AppColors.blue.withValues(alpha: .08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 18,
                                color: AppColors.blue,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  reversing
                                      ? 'The original adjustment remains in history. This equal opposite entry restores its financial effect.'
                                      : _status ==
                                            StudentFeeAdjustmentStatus.pending
                                      ? 'Pending adjustments are visible in history but do not change the official balance.'
                                      : 'Draft adjustments do not change the student\'s official fee balance.',
                                  style: const TextStyle(
                                    color: AppColors.text,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    if (editing &&
                        (_status == StudentFeeAdjustmentStatus.draft ||
                            _status == StudentFeeAdjustmentStatus.pending)) ...[
                      TextButton(
                        key: const Key('cancel-adjustment-request'),
                        onPressed: _saving ? null : _cancelRequest,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.red,
                        ),
                        child: const Text('Cancel request'),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Close'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('save-fee-adjustment'),
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.check_rounded),
                        label: Text(_saving ? 'Saving...' : actionLabel),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReadOnlyAdjustmentContext extends StatelessWidget {
  const _ReadOnlyAdjustmentContext({
    super.key,
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _AdjustmentPreviewLine extends StatelessWidget {
  const _AdjustmentPreviewLine({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: AppColors.text,
      fontWeight: emphasize ? FontWeight.w900 : FontWeight.w600,
    );
    return Row(
      children: [
        Expanded(child: Text(label, style: style)),
        Text(value, style: style),
      ],
    );
  }
}

class _AdjustmentTypeButton extends StatelessWidget {
  const _AdjustmentTypeButton({
    required this.label,
    required this.caption,
    required this.icon,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final String caption;
  final IconData icon;
  final bool selected;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: .08) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? color : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: selected ? color : AppColors.muted),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    caption,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _money(double value) {
  final amount = value.abs();
  return 'GH\u20b5 ${amount.toStringAsFixed(amount % 1 == 0 ? 0 : 2)}';
}

String _projectedMoney(double value) =>
    value < 0 ? '-${_money(value)}' : _money(value);
