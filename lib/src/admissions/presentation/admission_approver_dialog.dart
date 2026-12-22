import 'package:flutter/material.dart';

import '../../common/approver_picker.dart';
import '../domain/admission_approvers.dart';

Future<List<int>?> showAdmissionApproverPicker({
  required BuildContext context,
  required AdmissionApproverOptions options,
  bool changing = false,
}) {
  final eligible = options.approvers.map((person) => person.id).toSet();
  final selected = options.selectedIds.intersection(eligible);
  return showDialog<List<int>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(changing ? 'Change approvers' : 'Select approvers'),
        scrollable: true,
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Any selected approver can approve, return, or reject the application.',
              ),
              const SizedBox(height: 12),
              if (options.approvers.isEmpty)
                const Text(
                  'No eligible approvers are available for this application.',
                )
              else
                ApproverPicker<int>(
                  triggerKey: const Key('admission-approvers-dropdown'),
                  multiple: true,
                  options: [
                    for (final person in options.approvers)
                      ApproverOption(
                        value: person.id,
                        name: person.name,
                        role: person.role,
                      ),
                  ],
                  selected: selected,
                  onChanged: (id, checked) => setState(() {
                    if (checked) {
                      selected.add(id);
                    } else {
                      selected.remove(id);
                    }
                  }),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: selected.isEmpty
                ? null
                : () => Navigator.pop(context, selected.toList()),
            child: Text(changing ? 'Save approvers' : 'Send for approval'),
          ),
        ],
      ),
    ),
  );
}
