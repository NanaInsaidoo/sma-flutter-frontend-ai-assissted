import 'package:flutter/material.dart';

import 'approver_picker.dart';

/// Kept by the form so changing sections never loses the reason or reviewer.
class ProfileChangeDraft {
  static const reasons = {
    'RECORD_CORRECTION': 'Record correction',
    'PARENT_REQUEST': 'Parent request',
    'STAFF_REQUEST': 'Staff request',
    'UPDATED_DOCUMENT': 'Updated document',
    'OTHER': 'Other',
  };

  String? code;
  String note = '';
  int? reviewer;
  String get description => [
    if (code != null) reasons[code]!,
    if (code == 'OTHER') note.trim(),
  ].join(' — ');

  List<ApproverOption<int>> options(Map<String, dynamic> data) => [
    for (final person in (data['approvers'] as List? ?? []).whereType<Map>())
      if (person['id'] is num)
        ApproverOption(
          value: (person['id'] as num).toInt(),
          name: '${person['name']}',
          role: '${person['role'] ?? ''}',
        ),
  ];

  int? approver(Map<String, dynamic> data) {
    final choices = options(data);
    return choices.length == 1 ? choices.single.value : reviewer;
  }

  String? validate(Map<String, dynamic>? data, {bool parent = false}) {
    if (data == null) return 'Wait for the approval details to load.';
    if (data['pending'] == true) {
      return 'This profile already has a pending change.';
    }
    if (data['requiresApproval'] == false) return null;
    if (code == null) return 'Choose a reason for this change.';
    if (code == 'OTHER' && note.trim().length < 5) {
      return 'Describe the reason in at least five characters.';
    }
    if (!parent && approver(data) == null) {
      return options(data).isEmpty
          ? 'Another authorized administrator is required to approve changes.'
          : 'Choose an approving administrator.';
    }
    return null;
  }

  Map<String, dynamic> request(
    Map<String, dynamic> data,
    Map<String, dynamic> sections,
  ) => {
    'baseVersion': data['baseVersion'],
    'sections': sections,
    if (code != null) 'reason': code,
    if (code == 'OTHER') 'note': note.trim(),
    if (approver(data) != null) 'approverId': approver(data),
  };
}

class ProfileChangeFields extends StatelessWidget {
  const ProfileChangeFields({
    super.key,
    required this.record,
    required this.draft,
    required this.data,
    required this.onChanged,
    this.enabled = true,
    this.parent = false,
    this.reasonOnly = false,
  });

  final String record;
  final ProfileChangeDraft draft;
  final Map<String, dynamic> data;
  final VoidCallback onChanged;
  final bool enabled;
  final bool parent;
  final bool reasonOnly;

  @override
  Widget build(BuildContext context) {
    if (data['requiresApproval'] == false) return const SizedBox.shrink();
    if (data['pending'] == true) {
      return Text(
        parent
            ? 'Your changes are awaiting school approval.'
            : 'A change is already awaiting approval. Check Requests & Approvals.',
      );
    }
    final options = draft.options(data);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          key: Key('$record-edit-reason'),
          isExpanded: true,
          value: draft.code,
          decoration: const InputDecoration(
            labelText: 'Reason for this change',
          ),
          items: [
            for (final reason in ProfileChangeDraft.reasons.entries)
              if ((record == 'staff' || reason.key != 'STAFF_REQUEST') &&
                  (record != 'staff' || reason.key != 'PARENT_REQUEST'))
                DropdownMenuItem(value: reason.key, child: Text(reason.value)),
          ],
          onChanged: enabled
              ? (value) {
                  draft.code = value;
                  onChanged();
                }
              : null,
        ),
        if (draft.code == 'OTHER') ...[
          const SizedBox(height: 12),
          TextFormField(
            initialValue: draft.note,
            enabled: enabled,
            maxLength: 950,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Describe the reason'),
            onChanged: (text) {
              draft.note = text;
              onChanged();
            },
          ),
        ],
        const SizedBox(height: 10),
        if (!parent && options.length > 1)
          ApproverFormField<int>(
            value: draft.reviewer,
            options: options,
            decoration: const InputDecoration(
              labelText: 'Approving administrator',
            ),
            onChanged: enabled
                ? (value) {
                    draft.reviewer = value;
                    onChanged();
                  }
                : null,
          ),
        if (!parent && options.length == 1)
          Text(
            'Approver · ${options.single.label}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        if (!reasonOnly) const SizedBox(height: 4),
        if (!reasonOnly)
          Text(
            !parent && options.isEmpty
                ? 'No other authorized administrator is available. You cannot approve your own changes.'
                : 'The current record stays unchanged until approval.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}
