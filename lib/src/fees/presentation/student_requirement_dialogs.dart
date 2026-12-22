import 'package:flutter/material.dart';

import '../../common/approver_picker.dart';
import '../../theme/app_theme.dart';
import '../domain/class_requirement_models.dart';
import '../domain/fee_models.dart';

class StudentRequirementSubmission {
  const StudentRequirementSubmission(this.approverId, this.note);

  final int approverId;
  final String note;
}

class StudentRequirementFormResult {
  const StudentRequirementFormResult({
    required this.studentId,
    required this.requirement,
  });

  final String studentId;
  final StudentCustomRequirement requirement;
}

class StudentCustomRequirementDialog extends StatefulWidget {
  const StudentCustomRequirementDialog({
    this.candidates = const [],
    this.initialRequirement,
    this.lockedStudentId = '',
    this.lockedStudentName,
    this.lockedClassName,
  });

  final List<StudentRequirementCandidate> candidates;
  final StudentCustomRequirement? initialRequirement;
  final String lockedStudentId;
  final String? lockedStudentName;
  final String? lockedClassName;

  @override
  State<StudentCustomRequirementDialog> createState() =>
      _StudentCustomRequirementDialogState();
}

class _StudentCustomRequirementDialogState
    extends State<StudentCustomRequirementDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _unit = TextEditingController(text: 'piece');
  final _unitPrice = TextEditingController();
  final _notes = TextEditingController();
  late DateTime _dueDate;
  String? _studentId;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialRequirement;
    _studentId = initial?.studentId.isNotEmpty == true
        ? initial!.studentId
        : widget.lockedStudentId.isNotEmpty
        ? widget.lockedStudentId
        : null;
    _name.text = initial?.name ?? '';
    _quantity.text = '${initial?.quantity ?? 1}';
    _unit.text = initial?.unit ?? 'piece';
    _unitPrice.text = initial == null || initial.estimatedUnitPrice == 0
        ? ''
        : '${initial.estimatedUnitPrice}';
    _notes.text = initial?.notes ?? '';
    _dueDate = initial?.dueDate ?? DateTime.now().add(const Duration(days: 14));
  }

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    _unit.dispose();
    _unitPrice.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.initialRequirement == null
            ? 'Add student-specific requirement'
            : 'Edit student-specific requirement',
      ),
      content: SizedBox(
        width: 560,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.lockedStudentId.isNotEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.greenSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.lockedStudentName ?? 'Selected student',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                        if (widget.lockedClassName?.isNotEmpty == true) ...[
                          const SizedBox(height: 3),
                          Text(
                            widget.lockedClassName!,
                            style: const TextStyle(color: AppColors.muted),
                          ),
                        ],
                      ],
                    ),
                  )
                else
                  DropdownButtonFormField<String>(
                    value: _studentId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Student *',
                      hintText: 'Select a student',
                      prefixIcon: Icon(Icons.person_search_outlined),
                    ),
                    items: widget.candidates
                        .map(
                          (student) => DropdownMenuItem(
                            value: student.studentId,
                            child: Text(
                              '${student.studentName} · ${student.className}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: widget.initialRequirement == null
                        ? (value) => setState(() => _studentId = value)
                        : null,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) => value == null || value.isEmpty
                        ? 'Select a student'
                        : null,
                  ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('student-only-item-name'),
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Item name *'),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: requiredRequirementField,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        key: const Key('student-only-item-quantity'),
                        controller: _quantity,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Quantity *',
                        ),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: (value) {
                          final quantity = int.tryParse(value?.trim() ?? '');
                          return quantity == null || quantity < 1
                              ? 'Enter at least 1'
                              : null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        key: const Key('student-only-item-unit'),
                        controller: _unit,
                        decoration: const InputDecoration(labelText: 'Unit *'),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: requiredRequirementField,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _unitPrice,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Suggested unit price (optional)',
                    prefixText: 'GH₵ ',
                  ),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (value) {
                    if ((value ?? '').trim().isEmpty) return null;
                    final amount = double.tryParse(value!.trim());
                    return amount == null || !amount.isFinite || amount < 0
                        ? 'Enter a valid amount'
                        : null;
                  },
                ),
                const SizedBox(height: 14),
                RequirementDateField(
                  label: 'Due date *',
                  date: _dueDate,
                  onChanged: (value) => setState(() => _dueDate = value),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('student-only-item-reason'),
                  controller: _notes,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Reason or instructions *',
                  ),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: requiredRequirementField,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
              context,
              StudentRequirementFormResult(
                studentId: _studentId!,
                requirement: StudentCustomRequirement(
                  id:
                      widget.initialRequirement?.id ??
                      'custom-${DateTime.now().microsecondsSinceEpoch}',
                  name: _name.text.trim(),
                  quantity: int.parse(_quantity.text),
                  unit: _unit.text.trim(),
                  dueDate: _dueDate,
                  notes: _notes.text.trim(),
                  studentId: _studentId!,
                  studentName:
                      widget.initialRequirement?.studentName ??
                      widget.lockedStudentName ??
                      widget.candidates
                          .where((item) => item.studentId == _studentId)
                          .map((item) => item.studentName)
                          .firstOrNull ??
                      '',
                  className:
                      widget.initialRequirement?.className ??
                      widget.lockedClassName ??
                      widget.candidates
                          .where((item) => item.studentId == _studentId)
                          .map((item) => item.className)
                          .firstOrNull ??
                      '',
                  receivedQuantity:
                      widget.initialRequirement?.receivedQuantity ?? 0,
                  estimatedUnitPrice:
                      double.tryParse(_unitPrice.text.trim()) ?? 0,
                  status:
                      widget.initialRequirement?.status ??
                      StudentSpecificRequirementStatus.draft,
                  creatorOwned: widget.initialRequirement?.creatorOwned ?? true,
                  requesterName: widget.initialRequirement?.requesterName ?? '',
                  requesterNote: widget.initialRequirement?.requesterNote ?? '',
                  rejectionReason:
                      widget.initialRequirement?.rejectionReason ?? '',
                ),
              ),
            );
          },
          child: Text(
            widget.initialRequirement == null
                ? 'Save as Draft'
                : 'Save changes',
          ),
        ),
      ],
    );
  }
}

class StudentRequirementSubmissionDialog extends StatefulWidget {
  const StudentRequirementSubmissionDialog({
    required this.requirement,
    required this.approvers,
  });

  final StudentCustomRequirement requirement;
  final List<FeeApprover> approvers;

  @override
  State<StudentRequirementSubmissionDialog> createState() =>
      _StudentRequirementSubmissionDialogState();
}

class _StudentRequirementSubmissionDialogState
    extends State<StudentRequirementSubmissionDialog> {
  int? _approverId;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(
        Icons.approval_outlined,
        color: AppColors.green,
        size: 32,
      ),
      title: const Text('Submit for approval'),
      scrollable: true,
      content: SizedBox(
        width: 470,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.requirement.quantity} ${widget.requirement.unit} of ${widget.requirement.name} for ${widget.requirement.studentName}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 18),
            ApproverFormField<int>(
              key: const Key('student-only-item-approver'),
              value: _approverId,
              decoration: const InputDecoration(
                labelText: 'Approver *',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
              options: widget.approvers
                  .map(
                    (approver) => ApproverOption(
                      value: approver.id,
                      name: approver.name,
                      role: approver.role,
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _approverId = value),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _note,
              maxLines: 3,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'Note for approver (optional)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _approverId == null
              ? null
              : () => Navigator.pop(
                  context,
                  StudentRequirementSubmission(_approverId!, _note.text.trim()),
                ),
          icon: const Icon(Icons.send_outlined),
          label: const Text('Submit'),
        ),
      ],
    );
  }
}

class StudentRequirementReviewDialog extends StatelessWidget {
  const StudentRequirementReviewDialog({required this.requirement});
  final StudentCustomRequirement requirement;

  @override
  Widget build(BuildContext context) {
    final canDecide =
        requirement.canApprove &&
        requirement.status == StudentSpecificRequirementStatus.pendingApproval;
    return AlertDialog(
      title: Text(canDecide ? 'Review requirement' : 'Requirement details'),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.greenSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    requirement.studentName,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    requirement.className,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text(
              requirement.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _ReviewFact(
                    label: 'QUANTITY REQUIRED',
                    value: '${requirement.quantity} ${requirement.unit}',
                    prominent: true,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _ReviewFact(
                    label: 'DUE DATE',
                    value: formatRequirementDate(requirement.dueDate),
                  ),
                ),
              ],
            ),
            if (requirement.estimatedUnitPrice > 0) ...[
              const SizedBox(height: 14),
              _ReviewFact(
                label: 'SUGGESTED PRICE',
                value:
                    '${formatRequirementMoney(requirement.estimatedUnitPrice)} per ${singularRequirementUnit(requirement.unit)}',
              ),
            ],
            if (requirement.notes.isNotEmpty) ...[
              const SizedBox(height: 14),
              _ReviewFact(label: 'INSTRUCTIONS', value: requirement.notes),
            ],
            if (requirement.requesterNote.isNotEmpty) ...[
              const SizedBox(height: 14),
              _ReviewFact(
                label: 'REQUESTER NOTE',
                value: requirement.requesterNote,
              ),
            ],
            if (requirement.rejectionReason.isNotEmpty) ...[
              const SizedBox(height: 14),
              _ReviewFact(
                label: 'CHANGES REQUESTED',
                value: requirement.rejectionReason,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        if (canDecide) ...[
          OutlinedButton(
            onPressed: () => Navigator.pop(context, 'reject'),
            child: const Text('Request changes'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, 'approve'),
            icon: const Icon(Icons.check_rounded),
            label: const Text('Approve'),
          ),
        ],
      ],
    );
  }
}

class _ReviewFact extends StatelessWidget {
  const _ReviewFact({
    required this.label,
    required this.value,
    this.prominent = false,
  });
  final String label;
  final String value;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: 10,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: prominent ? AppColors.green : AppColors.text,
            fontSize: prominent ? 18 : 14,
            fontWeight: prominent ? FontWeight.w900 : FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class RequirementDateField extends StatelessWidget {
  const RequirementDateField({
    required this.label,
    required this.date,
    required this.onChanged,
  });

  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final today = DateUtils.dateOnly(DateTime.now());
        final first = today.subtract(const Duration(days: 30));
        final last = today.add(const Duration(days: 730));
        final selected = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: date.isBefore(first) ? date : first,
          lastDate: date.isAfter(last) ? date : last,
        );
        if (selected != null) onChanged(selected);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.calendar_today_outlined),
        ),
        child: Text(formatRequirementDate(date)),
      ),
    );
  }
}

String formatRequirementDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

String formatRequirementMoney(double amount) {
  final formatted = amount == amount.roundToDouble()
      ? amount.toStringAsFixed(0)
      : amount.toStringAsFixed(2);
  return 'GH₵ $formatted';
}

String singularRequirementUnit(String unit) {
  if (unit.endsWith('ies')) return '${unit.substring(0, unit.length - 3)}y';
  if (unit.endsWith('s') && unit.length > 1) {
    return unit.substring(0, unit.length - 1);
  }
  return unit;
}

String? requiredRequirementField(String? value) {
  return value == null || value.trim().isEmpty
      ? 'This field is required'
      : null;
}

Future<String?> showRequirementRejectionReason(BuildContext context) async {
  final controller = TextEditingController();
  String? errorText;
  final result = await showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('Why are these items being rejected?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          onChanged: (value) {
            if (errorText != null && value.trim().isNotEmpty) {
              setDialogState(() => errorText = null);
            }
          },
          decoration: InputDecoration(
            labelText: 'Reason',
            errorText: errorText,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final reason = controller.text.trim();
              if (reason.isEmpty) {
                setDialogState(
                  () => errorText = 'Enter a reason before rejecting.',
                );
                return;
              }
              Navigator.pop(context, reason);
            },
            child: const Text('Reject'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
  return result;
}

Future<bool> confirmRemoveStudentRequirement(
  BuildContext context,
  StudentCustomRequirement requirement,
) async {
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Remove student-specific requirement?'),
          content: Text(
            'Remove ${requirement.name} from ${requirement.studentName}? This cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.red),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      ) ==
      true;
}

List<PopupMenuEntry<String>> studentRequirementMenuEntries(
  StudentCustomRequirement requirement,
) {
  final actions = <PopupMenuEntry<String>>[];
  final editable =
      requirement.creatorOwned &&
      (requirement.status == StudentSpecificRequirementStatus.draft ||
          requirement.status ==
              StudentSpecificRequirementStatus.changesRequested);
  if (editable) {
    actions.addAll(const [
      PopupMenuItem(value: 'edit', child: Text('Edit')),
      PopupMenuItem(value: 'submit', child: Text('Submit for approval')),
      PopupMenuItem(value: 'view', child: Text('View details')),
      PopupMenuItem(value: 'delete', child: Text('Remove')),
    ]);
  } else if (requirement.canApprove &&
      requirement.status == StudentSpecificRequirementStatus.pendingApproval) {
    actions.add(
      const PopupMenuItem(value: 'review', child: Text('Review request')),
    );
  } else if (requirement.canWithdraw) {
    actions.addAll(const [
      PopupMenuItem(value: 'view', child: Text('View details')),
      PopupMenuItem(
        value: 'withdraw',
        child: Text('Withdraw approval request'),
      ),
    ]);
  } else {
    actions.add(
      const PopupMenuItem(value: 'view', child: Text('View details')),
    );
  }
  return actions;
}
