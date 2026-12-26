import 'package:flutter/material.dart';

import '../domain/admission_finances.dart';

class AdmissionFinancePanel extends StatelessWidget {
  const AdmissionFinancePanel({
    super.key,
    required this.finances,
    required this.adjustments,
    required this.note,
    this.onAdjustmentsChanged,
    this.onGroupExemptionsChanged,
    this.noteController,
    this.readOnly = false,
    this.posted = false,
  });

  final AdmissionFinances finances;
  final List<AdmissionAdjustment> adjustments;
  final String note;
  final ValueChanged<List<AdmissionAdjustment>>? onAdjustmentsChanged;
  final Future<void> Function(List<AdmissionGroupExemption>)?
  onGroupExemptionsChanged;
  final TextEditingController? noteController;
  final bool readOnly, posted;
  static String _money(double amount) =>
      '${amount < 0 ? '−' : ''}GH₵ ${amount.abs().toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canAdjust =
        finances.canEditAdjustments &&
        !readOnly &&
        onAdjustmentsChanged != null;
    final total =
        finances.baseTotal +
        adjustments.fold<double>(0, (sum, entry) => sum + entry.amount) +
        finances.groupTotal;
    final canExempt =
        finances.canEditGroupAdjustments && onGroupExemptionsChanged != null;
    final names = {for (final fee in finances.fees) fee.key: fee.name};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (finances.placement.isNotEmpty || finances.termName.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              [
                finances.placement,
                finances.termName,
              ].where((part) => part.isNotEmpty).join(' · '),
            ),
          ),
        if (finances.needsReview)
          _FinanceMessage(
            readOnly
                ? 'Fees, requirements, placement or group adjustments changed. Withdraw and review the application again before approval.'
                : 'Fees, requirements, placement or group adjustments changed. Review the updated breakdown before submitting.',
          ),
        Text('Published fees', style: theme.textTheme.titleMedium),
        if (!finances.feesPublished)
          const _FinanceMessage(
            'Fees have not been published for this class and section.',
          )
        else ...[
          for (final fee in finances.fees)
            _FinanceLine(
              title: fee.name,
              subtitle: fee.due.isEmpty ? null : 'Due ${fee.due}',
              amount: _money(fee.amount),
            ),
          const Divider(),
          _FinanceLine(
            title: 'Standard fees',
            amount: _money(finances.baseTotal),
            emphasis: true,
          ),
        ],
        const SizedBox(height: 16),
        Text('Discounts and surcharges', style: theme.textTheme.titleMedium),
        if (adjustments.isEmpty && finances.groupAdjustments.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text('No adjustments added.'),
          ),
        for (final (index, entry) in adjustments.indexed)
          _FinanceLine(
            title:
                '${entry.amount < 0 ? 'Discount' : 'Surcharge'} · ${names[entry.feeKey] ?? 'Fee item'}',
            subtitle: entry.note,
            amount: _money(entry.amount),
            onRemove: !canAdjust
                ? null
                : () =>
                      onAdjustmentsChanged!([...adjustments]..removeAt(index)),
          ),
        for (final group in finances.groupAdjustments)
          _FinanceLine(
            key: ValueKey('admission-group-${group.applicationId}'),
            title: '${group.label} · ${group.name}',
            subtitle: group.exemption != null
                ? 'Exempted (${_money(group.amount)}) · ${group.exemption!.reason}'
                : group.skippedReason.isNotEmpty
                ? 'Skipped · ${group.skippedReason}'
                : group.target,
            amount:
                '${group.effectiveAmount > 0 ? '+' : ''}${_money(group.effectiveAmount)}',
            action: canExempt && (group.amount != 0 || group.exemption != null)
                ? TextButton(
                    key: ValueKey(
                      'admission-group-exemption-${group.applicationId}',
                    ),
                    onPressed: () async {
                      final exemptions = finances.groupExemptions
                          .where(
                            (entry) =>
                                entry.applicationId != group.applicationId,
                          )
                          .toList();
                      if (group.exemption == null) {
                        final reason = await showDialog<String>(
                          context: context,
                          builder: (_) => _GroupExemptionDialog(group: group),
                        );
                        if (reason == null || !context.mounted) return;
                        exemptions.add(
                          AdmissionGroupExemption(group.applicationId, reason),
                        );
                      }
                      await onGroupExemptionsChanged!(exemptions);
                    },
                    child: Text(group.exemption == null ? 'Remove' : 'Restore'),
                  )
                : null,
          ),
        if (canAdjust && finances.feesPublished)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: adjustments.length >= 30
                  ? null
                  : () async {
                      final entry = await showDialog<AdmissionAdjustment>(
                        context: context,
                        builder: (_) => _AdmissionAdjustmentDialog(
                          fees: finances.fees,
                          existing: adjustments,
                        ),
                      );
                      if (entry != null && context.mounted) {
                        onAdjustmentsChanged!([...adjustments, entry]);
                      }
                    },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add discount or surcharge'),
            ),
          ),
        if (finances.feesPublished)
          Card(
            margin: const EdgeInsets.symmetric(vertical: 8),
            elevation: 0,
            color: theme.colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: _FinanceLine(
                title: posted ? 'Total at approval' : 'Total if approved',
                subtitle: posted
                    ? null
                    : 'Added to the student’s balance on approval',
                amount: _money(total),
                emphasis: true,
              ),
            ),
          ),
        const SizedBox(height: 12),
        Text('Class requirements', style: theme.textTheme.titleMedium),
        if (finances.requirements.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text('No published requirements.'),
          ),
        for (final requirement in finances.requirements)
          _FinanceLine(
            title: requirement.name,
            subtitle: [
              if (requirement.optional) 'Optional',
              if (requirement.due.isNotEmpty) 'Due ${requirement.due}',
              if (requirement.instructions.isNotEmpty) requirement.instructions,
            ].join(' · '),
            amount: '${requirement.quantity} ${requirement.unit}'.trim(),
          ),
        const SizedBox(height: 16),
        if (noteController != null)
          TextField(
            key: const Key('admission-finance-note'),
            controller: noteController,
            maxLength: 1000,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Notes for the approver (optional)',
            ),
          )
        else if (note.isNotEmpty) ...[
          Text('Notes for the approver', style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(note),
        ],
      ],
    );
  }
}

class _FinanceLine extends StatelessWidget {
  const _FinanceLine({
    super.key,
    required this.title,
    required this.amount,
    this.subtitle,
    this.emphasis = false,
    this.onRemove,
    this.action,
  });

  final String title, amount;
  final String? subtitle;
  final bool emphasis;
  final VoidCallback? onRemove;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final style = emphasis
        ? const TextStyle(fontWeight: FontWeight.w700)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: style),
                if (subtitle?.isNotEmpty == true)
                  Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(amount, style: style),
          if (onRemove != null)
            IconButton(
              tooltip: 'Remove adjustment',
              visualDensity: VisualDensity.compact,
              onPressed: onRemove,
              icon: const Icon(Icons.close, size: 18),
            ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

class _GroupExemptionDialog extends StatefulWidget {
  const _GroupExemptionDialog({required this.group});
  final AdmissionGroupAdjustment group;

  @override
  State<_GroupExemptionDialog> createState() => _GroupExemptionDialogState();
}

class _GroupExemptionDialogState extends State<_GroupExemptionDialog> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Remove ${widget.group.label.toLowerCase()}?'),
    scrollable: true,
    content: Form(
      key: _form,
      child: SizedBox(
        width: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.group.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            const Text('Enter a reason for exempting this student.'),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('group-exemption-reason'),
              controller: _reason,
              autofocus: true,
              maxLength: 500,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Reason *'),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? 'Enter a reason.' : null,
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
        onPressed: () {
          if (_form.currentState?.validate() == true) {
            Navigator.pop(context, _reason.text.trim());
          }
        },
        child: const Text('Remove adjustment'),
      ),
    ],
  );
}

class _FinanceMessage extends StatelessWidget {
  const _FinanceMessage(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.symmetric(vertical: 8),
    child: Padding(padding: const EdgeInsets.all(12), child: Text(text)),
  );
}

class _AdmissionAdjustmentDialog extends StatefulWidget {
  const _AdmissionAdjustmentDialog({
    required this.fees,
    required this.existing,
  });
  final List<AdmissionFeeLine> fees;
  final List<AdmissionAdjustment> existing;

  @override
  State<_AdmissionAdjustmentDialog> createState() =>
      _AdmissionAdjustmentDialogState();
}

class _AdmissionAdjustmentDialogState
    extends State<_AdmissionAdjustmentDialog> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _form = GlobalKey<FormState>();
  late AdmissionFeeLine _fee = widget.fees.first;
  bool _discount = true;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  double? get _enteredAmount =>
      double.tryParse(_amount.text.trim().replaceAll(',', '.'));

  String? _validateAmount(String? value) {
    final amount = _enteredAmount;
    if (amount == null ||
        amount <= 0 ||
        amount > 9999999999.99 ||
        !RegExp(r'^\d+(?:[.,]\d{1,2})?$').hasMatch(value?.trim() ?? '')) {
      return 'Enter a positive amount with up to two decimals.';
    }
    if (_discount) {
      final used = widget.existing
          .where((line) => line.feeKey == _fee.key && line.amount < 0)
          .fold<int>(0, (sum, line) => sum + (-line.amount * 100).round());
      if ((amount * 100).round() + used > (_fee.amount * 100).round()) {
        return 'Discounts cannot exceed the standard fee.';
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add fee adjustment'),
    content: SizedBox(
      width: 380,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            children: [
              DropdownButtonFormField<bool>(
                value: _discount,
                decoration: const InputDecoration(labelText: 'Adjustment type'),
                items: const [
                  DropdownMenuItem(value: true, child: Text('Discount')),
                  DropdownMenuItem(value: false, child: Text('Surcharge')),
                ],
                onChanged: (value) => setState(() => _discount = value!),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _fee.key,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Fee item'),
                items: widget.fees
                    .map(
                      (fee) => DropdownMenuItem(
                        value: fee.key,
                        child: Text(fee.name),
                      ),
                    )
                    .toList(),
                onChanged: (key) => setState(
                  () => _fee = widget.fees.firstWhere((fee) => fee.key == key),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('admission-adjustment-amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Amount (GHS)'),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: _validateAmount,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('admission-adjustment-reason'),
                controller: _note,
                maxLength: 250,
                decoration: const InputDecoration(labelText: 'Reason'),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (value) =>
                    value?.trim().isNotEmpty == true ? null : 'Enter a reason.',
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
          if (!_form.currentState!.validate()) return;
          final amount = _enteredAmount!;
          Navigator.pop(
            context,
            AdmissionAdjustment(
              _fee.key,
              _discount ? -amount : amount,
              _note.text.trim(),
            ),
          );
        },
        child: const Text('Add adjustment'),
      ),
    ],
  );
}
