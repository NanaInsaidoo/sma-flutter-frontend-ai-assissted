import 'package:flutter/material.dart';

typedef FamilyRecord = Map<String, dynamic>;

class FamilyConfirmation extends StatefulWidget {
  const FamilyConfirmation({
    super.key,
    required this.load,
    required this.save,
    required this.onComplete,
    this.assisted = false,
    this.resolve,
  });
  final Future<FamilyRecord> Function() load;
  final Future<FamilyRecord> Function(FamilyRecord) save;
  final Future<FamilyRecord> Function(FamilyRecord)? resolve;
  final VoidCallback onComplete;
  final bool assisted;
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
  String channel = 'PHONE';
  final email = TextEditingController();
  final address = TextEditingController();
  final date = TextEditingController();
  final checks = <String, FamilyRecord>{};
  bool busy = true;
  bool verified = false;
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
      email.text = source['email'] ?? '';
      address.text = source['address'] ?? '';
      date.text = source['guardianDob'] ?? '';
      if (['PHONE', 'OFFICE'].contains(source['channel'])) {
        channel = source['channel'];
      }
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
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final saved = await widget.save({
        'revision': family!['revision'],
        'channel': widget.assisted ? channel : 'PORTAL',
        'email': email.text,
        'guardianDob': date.text,
        'address': address.text,
        'children': checks.values.toList(),
        'confirmed': complete,
      });
      if (!mounted) return;
      setState(() => family = saved);
      if (complete) {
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

  Future<void> resolve(FamilyRecord child, String category) async {
    final controller = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          category == 'BALANCE'
              ? 'Resolve balance query'
              : 'Resolve correction',
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                category == 'BALANCE'
                    ? 'Check the account with the bursar and post any adjustment in Fees first.'
                    : 'Check the student record and complete any necessary correction through Students.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'Resolution'),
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
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Record resolution'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (note == null || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.resolve!({
        'childId': child['id'],
        'category': category,
        'note': note,
      });
      if (mounted) setState(() => family = result);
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
              if (widget.assisted && !confirmed) ...[
                DropdownButtonFormField<String>(
                  value: channel,
                  decoration: const InputDecoration(
                    labelText: 'How are you helping this guardian?',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'PHONE', child: Text('By phone')),
                    DropdownMenuItem(
                      value: 'OFFICE',
                      child: Text('At the school office'),
                    ),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          channel = v!;
                          verified = false;
                        }),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: verified,
                  onChanged: busy
                      ? null
                      : (v) => setState(() => verified = v ?? false),
                  title: const Text(
                    'I verified the guardian’s identity and reviewed the answers with them.',
                  ),
                ),
              ],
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
                    decoration: InputDecoration(labelText: field.$2),
                  ),
                ),
              const SizedBox(height: 10),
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
                      onPressed: busy || widget.assisted && !verified
                          ? null
                          : () => submit(true),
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
                    Text('Resolved · ${child['${item.$1}Resolution']}')
                  else if (widget.resolve != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: busy ? null : () => resolve(child, item.$2),
                        child: const Text('Record resolution'),
                      ),
                    ),
                ],
          ],
        ),
      ),
    );
  }
}
