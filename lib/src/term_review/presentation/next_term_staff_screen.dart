import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';

import '../../common/display_formatters.dart';
import '../../theme/app_theme.dart';

typedef StaffDuty = ({
  String staffId,
  int sectionId,
  int? subjectId,
  bool primary,
});

class StaffPlan {
  StaffPlan(Map<String, dynamic> data)
    : members = List<Map<String, dynamic>>.from(data['members']),
      sections = List<Map<String, dynamic>>.from(data['sections']),
      confirmed = data['confirmed'] == true,
      version = data['version'] as int,
      revision = data['revision'] as int,
      warning = data['warning'] as String?,
      duties = {
        for (final row in data['duties'] as List)
          (
            staffId: row['staffId'] as String,
            sectionId: row['sectionId'] as int,
            subjectId: row['subjectId'] as int?,
            primary: row['primary'] == true,
          ),
      };

  final List<Map<String, dynamic>> members, sections;
  final Set<StaffDuty> duties;
  final int version, revision;
  final bool confirmed;
  final String? warning;

  Map<String, dynamic> draft(Set<StaffDuty> changes, bool confirm) => {
    'version': version,
    'revision': revision,
    'confirmed': confirm,
    'duties': [
      for (final duty in changes)
        {
          'staffId': duty.staffId,
          'sectionId': duty.sectionId,
          'subjectId': duty.subjectId,
          'primary': duty.primary,
        },
    ],
  };

  String memberName(String id) =>
      members.firstWhere((m) => m['id'] == id)['name'];
  String sectionName(int id) =>
      sections.firstWhere((s) => s['id'] == id)['name'];
  String responsibility(StaffDuty duty) {
    if (duty.subjectId == null) {
      return duty.primary ? 'Class teacher' : 'Supporting class teacher';
    }
    final section = sections.firstWhere((s) => s['id'] == duty.sectionId);
    final subjects = section['subjects'] as List;
    return subjects.firstWhere((s) => s['id'] == duty.subjectId)['name'];
  }
}

class NextTermStaffScreen extends StatefulWidget {
  const NextTermStaffScreen({
    super.key,
    required this.termName,
    required this.plan,
    required this.save,
    required this.receiving,
  });

  final String termName;
  final StaffPlan plan;
  final Future<StaffPlan> Function(Map<String, dynamic> draft) save;
  final Set<int> receiving;

  @override
  State<NextTermStaffScreen> createState() => _NextTermStaffScreenState();
}

class _NextTermStaffScreenState extends State<NextTermStaffScreen> {
  late StaffPlan plan = widget.plan;
  late Set<StaffDuty> duties = Set.of(plan.duties);
  bool bySection = false;
  bool saving = false;
  String query = '';
  String? error;

  bool get changed => !setEquals(plan.duties, duties);
  Set<int> get uncovered => widget.receiving.difference({
    for (final duty in duties)
      if (duty.primary) duty.sectionId,
  });

  Future<void> save(bool confirm) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final saved = await widget.save(plan.draft(duties, confirm));
      if (!mounted) return;
      setState(() {
        plan = saved;
        duties = Set.of(saved.duties);
      });
      if (confirm && saved.confirmed) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> edit(Map<String, dynamic> row) async {
    final edited = await showDialog<Set<StaffDuty>>(
      context: context,
      builder: (_) => _AssignmentEditor(
        plan: plan,
        duties: duties,
        staffId: bySection ? null : row['id'] as String,
        sectionId: bySection ? row['id'] as int : null,
      ),
    );
    if (mounted && edited != null) setState(() => duties = edited);
  }

  Widget row(Map<String, dynamic> item) {
    final assigned = duties.where(
      (d) => bySection ? d.sectionId == item['id'] : d.staffId == item['id'],
    );
    final name = item['name'] as String;
    final missing = bySection && uncovered.contains(item['id']);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 10,
        children: [
          SizedBox(
            width: 220,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (!bySection)
                  Text(
                    displayRoleName(item['role']),
                    style: const TextStyle(color: AppColors.muted),
                  ),
                if (missing)
                  const Text(
                    'Primary teacher needed',
                    style: TextStyle(color: Colors.brown),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 480,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (assigned.isEmpty)
                  const Text(
                    'No teaching assignments',
                    style: TextStyle(color: AppColors.muted),
                  ),
                for (final duty in assigned)
                  Text(
                    '${plan.responsibility(duty)} · ${bySection ? plan.memberName(duty.staffId) : plan.sectionName(duty.sectionId)}',
                  ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: saving ? null : () => edit(item),
            child: const Text('Edit'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = (bySection ? plan.sections : plan.members).where(
      (row) => (row['name'] as String).toLowerCase().contains(query),
    );
    final missing = uncovered.length;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text('Staff assignments · ${widget.termName}')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Review class teachers and subjects',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text(
                'Make changes here, then confirm the full list. Assignments take effect when the new term begins.',
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 16,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('By staff')),
                      ButtonSegment(value: true, label: Text('By section')),
                    ],
                    selected: {bySection},
                    onSelectionChanged: (value) =>
                        setState(() => bySection = value.first),
                  ),
                  SizedBox(
                    width: 260,
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search by name',
                      ),
                      onChanged: (v) =>
                          setState(() => query = v.trim().toLowerCase()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (plan.warning != null)
                Text(
                  plan.warning!,
                  style: const TextStyle(color: Colors.brown),
                ),
              Card(
                child: Column(
                  children: [
                    for (final item in items) row(item),
                    if (items.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('No matches'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: Material(
        color: Colors.white,
        elevation: 3,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 10,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      changed
                          ? 'Unsaved changes'
                          : plan.confirmed
                          ? 'Assignments confirmed'
                          : plan.version > 0
                          ? 'Draft saved'
                          : 'Review the proposed assignments',
                    ),
                    if (missing > 0)
                      Text(
                        '$missing receiving sections need a primary class teacher.',
                        style: const TextStyle(color: Colors.brown),
                      ),
                    if (error != null)
                      Text(
                        error!,
                        style: const TextStyle(color: AppColors.red),
                      ),
                  ],
                ),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: saving ? null : () => save(false),
                      child: const Text('Save draft'),
                    ),
                    FilledButton(
                      onPressed: saving || missing > 0
                          ? null
                          : () => save(true),
                      child: Text(saving ? 'Saving…' : 'Confirm assignments'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AssignmentEditor extends StatefulWidget {
  const _AssignmentEditor({
    required this.plan,
    required this.duties,
    this.staffId,
    this.sectionId,
  });
  final StaffPlan plan;
  final Set<StaffDuty> duties;
  final String? staffId;
  final int? sectionId;
  @override
  State<_AssignmentEditor> createState() => _AssignmentEditorState();
}

class _AssignmentEditorState extends State<_AssignmentEditor> {
  late Set<StaffDuty> duties = Set.of(widget.duties);
  late String? staff = widget.staffId;
  late int? section = widget.sectionId;
  int? subject;
  bool primary = true;
  bool get isClass => subject == null;

  void add() {
    final duty = (
      staffId: staff!,
      sectionId: section!,
      subjectId: subject,
      primary: isClass && primary,
    );
    setState(() {
      duties.removeWhere(
        (d) =>
            d.sectionId == section &&
            d.subjectId == subject &&
            (d.staffId == staff || (duty.primary && d.primary)),
      );
      duties.add(duty);
    });
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final subjects = section == null
        ? const []
        : plan.sections.firstWhere((s) => s['id'] == section)['subjects']
              as List;
    final current = duties.where(
      (d) => widget.staffId != null
          ? d.staffId == widget.staffId
          : d.sectionId == widget.sectionId,
    );
    final other = duties.where(
      (d) => d.primary && d.sectionId == section && d.staffId != staff,
    );
    return AlertDialog(
      title: Text(
        widget.staffId != null
            ? plan.memberName(widget.staffId!)
            : plan.sectionName(widget.sectionId!),
      ),
      scrollable: true,
      content: SizedBox(
        width: 500,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final duty in current)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(plan.responsibility(duty)),
                subtitle: Text(
                  widget.staffId != null
                      ? plan.sectionName(duty.sectionId)
                      : plan.memberName(duty.staffId),
                ),
                trailing: IconButton(
                  tooltip: 'Remove assignment',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () => setState(() => duties.remove(duty)),
                ),
              ),
            const Divider(height: 28),
            if (widget.staffId == null)
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: staff,
                decoration: const InputDecoration(labelText: 'Staff member'),
                items: [
                  for (final m in plan.members)
                    DropdownMenuItem(
                      value: m['id'] as String,
                      child: Text(m['name']),
                    ),
                ],
                onChanged: (id) => setState(() => staff = id),
              ),
            if (widget.sectionId == null)
              DropdownButtonFormField<int>(
                isExpanded: true,
                value: section,
                decoration: const InputDecoration(labelText: 'Section'),
                items: [
                  for (final s in plan.sections)
                    DropdownMenuItem(
                      value: s['id'] as int,
                      child: Text(s['name']),
                    ),
                ],
                onChanged: (id) => setState(() {
                  section = id;
                  subject = null;
                }),
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: ValueKey(section),
              isExpanded: true,
              value: subject ?? 0,
              decoration: const InputDecoration(labelText: 'Responsibility'),
              items: [
                const DropdownMenuItem(value: 0, child: Text('Class teacher')),
                for (final s in subjects)
                  DropdownMenuItem(
                    value: s['id'] as int,
                    child: Text(s['name']),
                  ),
              ],
              onChanged: section == null
                  ? null
                  : (id) => setState(() => subject = id == 0 ? null : id),
            ),
            if (isClass)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Primary class teacher'),
                value: primary,
                onChanged: (v) => setState(() => primary = v!),
              ),
            if (isClass && primary && other.isNotEmpty)
              Text(
                'This replaces ${plan.memberName(other.first.staffId)} as the primary class teacher.',
                style: const TextStyle(color: Colors.brown),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: staff == null || section == null ? null : add,
              icon: const Icon(Icons.add),
              label: const Text('Add assignment'),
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
          onPressed: () => Navigator.pop(context, duties),
          child: const Text('Apply changes'),
        ),
      ],
    );
  }
}
