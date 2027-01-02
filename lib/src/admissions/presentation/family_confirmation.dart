import 'package:flutter/material.dart';

import '../../common/profile_change_fields.dart';

typedef FamilyRecord = Map<String, dynamic>;

class FamilyConfirmation extends StatefulWidget {
  const FamilyConfirmation({
    super.key,
    required this.load,
    required this.save,
    required this.onComplete,
  });
  final Future<FamilyRecord> Function() load;
  final Future<FamilyRecord> Function(FamilyRecord) save;
  final VoidCallback onComplete;
  @override
  State<FamilyConfirmation> createState() => _FamilyConfirmationState();
}

class _FamilyConfirmationState extends State<FamilyConfirmation> {
  String _balanceDate(Object? value) {
    if (value is List && value.length >= 3) {
      return DateTime(
        value[0] as int,
        value[1] as int,
        value[2] as int,
      ).toIso8601String().split('T').first;
    }
    return value.toString();
  }

  FamilyRecord? family;
  final change = ProfileChangeDraft();

  bool get editingProfile =>
      email.text.trim() != (family?['email'] ?? '') ||
      address.text.trim() != (family?['address'] ?? '') ||
      date.text.trim() != (family?['guardianDob'] ?? '');
  final email = TextEditingController();
  final address = TextEditingController();
  final date = TextEditingController();
  final checks = <String, FamilyRecord>{};
  bool busy = true;
  String? error;
  bool get confirmed => family?['confirmed'] == true;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    email.dispose();
    address.dispose();
    date.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final current = await widget.load();
      if (!mounted) return;
      final draft = current['draft'] as FamilyRecord?;
      final source = draft ?? current;
      change.code = draft?['reason'];
      change.note = draft?['note'] ?? '';
      email.text = source['email'] ?? '';
      address.text = source['address'] ?? '';
      date.text = source['guardianDob'] ?? '';
      checks.clear();
      for (final child in List<FamilyRecord>.from(
        current['children'] as List,
      )) {
        checks[child['id']] = {'id': child['id'], 'reviewed': false};
      }
      for (final check in List<FamilyRecord>.from(draft?['children'] ?? [])) {
        if (checks.containsKey(check['id'])) checks[check['id']] = check;
      }
      setState(() {
        family = current;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit(bool complete) async {
    if (busy) return;
    if (complete && editingProfile) {
      final issue = change.validate(family, parent: true);
      if (issue != null) {
        setState(() => error = issue);
        return;
      }
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final saved = await widget.save({
        'revision': family!['revision'],
        'baseVersion': family!['baseVersion'],
        if (editingProfile && change.code != null) 'reason': change.code,
        if (editingProfile && change.code == 'OTHER')
          'note': change.note.trim(),
        'channel': 'PORTAL',
        'email': email.text,
        'guardianDob': date.text,
        'address': address.text,
        'children': checks.values.toList(),
        'confirmed': complete,
      });
      if (!mounted) return;
      setState(() => family = saved);
      if (complete) {
        if (editingProfile) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Your profile changes are awaiting school approval.',
              ),
            ),
          );
        }
        widget.onComplete();
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Family draft saved')));
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (family == null) {
      return Center(
        child: busy
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error ?? 'Unable to load this family.'),
                  TextButton(onPressed: load, child: const Text('Retry')),
                ],
              ),
      );
    }
    final current = family!;
    final children = List<FamilyRecord>.from(current['children'] as List);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                confirmed ? 'Family confirmed' : 'Confirm your family details',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text('${current['name']} · +${current['phone']}'),
              const SizedBox(height: 14),
              if (confirmed)
                Text(
                  'Confirmed via ${switch (current['channel']) {
                    'PHONE' => 'phone',
                    'OFFICE' => 'school office',
                    _ => 'parent portal',
                  }}',
                ),
              for (final field in [
                (date, 'Guardian date of birth (YYYY-MM-DD)'),
                (address, 'Residential address'),
                (email, 'Email (optional)'),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: TextField(
                    controller: field.$1,
                    readOnly: confirmed || busy,
                    onChanged: (_) => setState(() => error = null),
                    decoration: InputDecoration(labelText: field.$2),
                  ),
                ),
              const SizedBox(height: 10),
              if (!confirmed && editingProfile)
                ProfileChangeFields(
                  record: 'family',
                  parent: true,
                  draft: change,
                  data: current,
                  enabled: !busy,
                  onChanged: () => setState(() => error = null),
                ),
              for (final child in children) childCard(child),
              const SizedBox(height: 14),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (busy) const LinearProgressIndicator(),
              if (!confirmed)
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    OutlinedButton(
                      onPressed: busy ? null : () => submit(false),
                      child: const Text('Save draft'),
                    ),
                    FilledButton(
                      onPressed: busy ? null : () => submit(true),
                      child: const Text('Confirm family details'),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget childCard(FamilyRecord child) {
    final check = checks[child['id']]!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              child['name'] as String,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '${child['placement']} · ${child['dateOfBirth']} · ${child['relationship']}',
            ),
            Text(
              'Balance on ${_balanceDate(child['balanceDate'])}  GH₵${(child['balance'] as num).toStringAsFixed(2)}',
            ),
            if (!confirmed) ...[
              const SizedBox(height: 10),
              TextFormField(
                initialValue: check['correction'],
                enabled: !busy,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Details to correct (optional)',
                ),
                onChanged: (v) => check['correction'] = v,
              ),
              TextFormField(
                initialValue: check['dispute'],
                enabled: !busy,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Balance query for the bursar (optional)',
                ),
                onChanged: (v) => check['dispute'] = v,
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: check['reviewed'] == true,
                onChanged: busy
                    ? null
                    : (v) => setState(() => check['reviewed'] = v ?? false),
                title: const Text(
                  'I reviewed this child’s information and balance.',
                ),
              ),
            ] else
              for (final item in [
                ('correction', 'DETAILS', 'Correction'),
                ('dispute', 'BALANCE', 'Balance query'),
              ])
                if (child[item.$1] != null) ...[
                  Text('${item.$3} · ${child[item.$1]}'),
                  if (child['${item.$1}Resolution'] != null)
                    Text('Resolved · ${child['${item.$1}Resolution']}'),
                ],
          ],
        ),
      ),
    );
  }
}
