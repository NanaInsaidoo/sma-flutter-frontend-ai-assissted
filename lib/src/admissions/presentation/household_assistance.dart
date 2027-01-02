import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'family_confirmation.dart';

class HouseholdProfiles {
  HouseholdProfiles(FamilyRecord data)
    : summary = data['summary'] as FamilyRecord,
      members = {
        for (final row in List<FamilyRecord>.from(data['members']))
          row['id'] as String: row,
      };

  final FamilyRecord summary;
  final Map<String, FamilyRecord> members;

  String progress(bool students) {
    final group = members.values.where((m) => m['student'] == students);
    final done = group.where((m) => m['complete'] == true).length;
    return '$done of ${group.length} complete';
  }
}

String lastPortalLogin(BuildContext context, FamilyRecord family) {
  final time = DateTime.tryParse('${family['lastLogin'] ?? ''}')?.toLocal();
  if (time == null) return 'Never';
  final locale = MaterialLocalizations.of(context);
  return '${locale.formatShortDate(time)} · ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
}

class ProfileCompletion extends StatelessWidget {
  const ProfileCompletion(this.complete, {super.key});
  final bool complete;

  @override
  Widget build(BuildContext context) {
    final color = complete ? const Color(0xFF116958) : const Color(0xFF985309);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          complete ? Icons.check_circle_outline : Icons.error_outline,
          size: 17,
          color: color,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            complete ? 'Complete' : 'Incomplete',
            style: TextStyle(color: color, fontSize: 14),
          ),
        ),
      ],
    );
  }
}

class PortalStage extends StatelessWidget {
  const PortalStage(this.status, {super.key});
  final String? status;
  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      'INVITATION_NEEDED' => 'Invitation needed',
      'VERIFICATION_PENDING' => 'Verification pending',
      'PASSWORD_PENDING' => 'Password setup pending',
      'FIRST_LOGIN_PENDING' => 'First login pending',
      'APPROVAL_PENDING' => 'Approval pending',
      'BLOCKED' => 'Access blocked',
      'SUSPENDED' => 'Access suspended',
      'DELIVERY_FAILED' => 'Resend invitation',
      'EXPIRED' => 'Invitation expired',
      'SETUP_PENDING' => 'Setup pending',
      'INACTIVE' => 'Account inactive',
      'ACTIVE' => 'Active',
      _ => 'Check access',
    };
    final active = status == 'ACTIVE';
    final color = active ? const Color(0xFF096556) : const Color(0xFF915208);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: active ? AppColors.greenSoft : const Color(0xFFFFF3DB),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
    );
  }
}

class HouseholdPortalCard extends StatelessWidget {
  const HouseholdPortalCard({
    super.key,
    required this.family,
    required this.onGuardian,
    required this.onFollowUp,
  });
  final FamilyRecord family;
  final VoidCallback onGuardian;
  final VoidCallback onFollowUp;
  @override
  Widget build(BuildContext context) {
    final imported = family['reference'] != null;
    final confirmed = family['confirmed'] == true;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Parent portal access',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Text(family['name']),
            const SizedBox(height: 7),
            Align(
              alignment: Alignment.centerLeft,
              child: PortalStage(family['portalStatus']),
            ),
            const SizedBox(height: 10),
            Text(
              'Last login · ${lastPortalLogin(context, family)}',
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onGuardian,
              icon: const Icon(Icons.person_outline, size: 18),
              label: const Text('Open guardian profile'),
            ),
            if (imported) ...[
              const Divider(height: 30),
              Text(
                confirmed ? 'Family confirmed' : 'Awaiting family confirmation',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if ((family['disputes'] ?? 0) > 0)
                Text("${family['disputes']} balance queries"),
              if ((family['corrections'] ?? 0) > 0)
                Text("${family['corrections']} corrections to review"),
              if (hasFamilyQueries(family)) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: onFollowUp,
                  child: const Text('View family queries'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

bool hasFamilyQueries(FamilyRecord family) =>
    (family['disputes'] ?? 0) > 0 || (family['corrections'] ?? 0) > 0;

bool canConfirmFamily(FamilyRecord family) =>
    family['reference'] != null &&
    family['confirmed'] != true &&
    family['blocked'] != true &&
    (family['children'] ?? 0) > 0;

class EndAssistanceDialog extends StatefulWidget {
  const EndAssistanceDialog({
    super.key,
    required this.family,
    required this.channel,
    required this.onEnd,
  });

  final FamilyRecord family;
  final String channel;
  final Future<void> Function(bool confirm) onEnd;

  @override
  State<EndAssistanceDialog> createState() => _EndAssistanceDialogState();
}

class _EndAssistanceDialogState extends State<EndAssistanceDialog> {
  bool verified = false;
  bool saving = false;
  String? error;

  Future<void> finish() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.onEnd(verified);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final family = widget.family;
    final confirmed = family['confirmed'] == true;
    final canConfirm = canConfirmFamily(family);
    return PopScope<bool>(
      canPop: !saving,
      child: AlertDialog(
        title: const Text('End assistance session?'),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "${family['name']} · ${widget.channel == 'OFFICE' ? 'School office' : 'By phone'}",
                style: const TextStyle(color: AppColors.muted),
              ),
              if (canConfirm) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: verified,
                  onChanged: saving
                      ? null
                      : (value) => setState(() {
                          verified = value == true;
                          error = null;
                        }),
                  title: const Text(
                    'I verified the guardian’s identity and reviewed the family details with them.',
                  ),
                  subtitle: const Text(
                    'Optional. Leave unchecked to keep confirmation pending.',
                  ),
                ),
              ] else if (confirmed && family['reference'] != null) ...[
                const SizedBox(height: 12),
                const Text('Family already confirmed.'),
              ],
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context, false),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: saving ? null : finish,
            child: Text(saving ? 'Ending session…' : 'End session'),
          ),
        ],
      ),
    );
  }
}

class AssistanceBanner extends StatelessWidget {
  const AssistanceBanner({
    super.key,
    required this.name,
    required this.channel,
    required this.onChanged,
  });
  final String name, channel;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    decoration: BoxDecoration(
      color: AppColors.greenSoft,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 14,
      runSpacing: 12,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Assisting $name',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 3),
            const Text('Staff session · Parent login history stays unchanged'),
          ],
        ),
        SizedBox(
          width: 240,
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            value: channel,
            decoration: const InputDecoration(labelText: 'Contact'),
            items: const [
              DropdownMenuItem(value: 'PHONE', child: Text('By phone')),
              DropdownMenuItem(value: 'OFFICE', child: Text('School office')),
            ],
            onChanged: (value) {
              if (value != null) onChanged(value);
            },
          ),
        ),
      ],
    ),
  );
}
