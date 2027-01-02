import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../data/headmaster_term_closure_api_client.dart';
import '../domain/headmaster_term_closure_models.dart';
import 'class_placement_screen.dart';
import 'next_term_staff_screen.dart';

class NextTermSetupScreen extends StatefulWidget {
  const NextTermSetupScreen({
    super.key,
    required this.schoolId,
    required this.repository,
    required this.editDates,
    required this.openFees,
    required this.onReturn,
    required this.onStarted,
  });

  final String schoolId;
  final HeadmasterTermClosureApiClient repository;
  final Future<bool> Function(int) editDates;
  final Future<void> Function(int) openFees;
  final VoidCallback onReturn, onStarted;

  @override
  State<NextTermSetupScreen> createState() => _NextTermSetupScreenState();
}

class _Setup {
  _Setup(this.closure, this.staff, this.placements) {
    final saved = placements?['draftSections'] as Map?;
    for (final grade in (placements?['classes'] as List? ?? [])) {
      for (final section in grade['sections'] as List) {
        if (section['feesReady'] == true) published.add(section['id']);
      }
      for (final pupil in grade['students'] as List) {
        final id = pupil['id'] as String;
        sections[id] = saved?[id] ?? pupil['sectionId'];
      }
    }
  }

  final HeadmasterTermClosure closure;
  final StaffPlan? staff;
  final Map<String, dynamic>? placements;
  final sections = <String, int>{};
  final published = <int>{};
  Map<String, dynamic> get preview => closure.transitionPreview;
  String get name => preview['nextTermName'] ?? 'New term';
  int? get nextId => preview['nextTermId'] as int?;
  int get termId => closure.termId;
  Set<int> get receiving => sections.values.toSet();
  int get missingFees => receiving.difference(published).length;
  int get missingTeachers => receiving.difference({
    for (final duty in staff?.duties ?? <StaffDuty>{})
      if (duty.primary) duty.sectionId,
  }).length;
  bool get staffReady => staff?.confirmed == true && missingTeachers == 0;
  bool get placementsReady =>
      placements != null &&
      placements?['draftWarning'] == null &&
      sections.length + (placements?['graduates'] as int? ?? 0) ==
          preview['students'];
  bool get feesReady =>
      placementsReady &&
      (missingFees == 0 || placements?['feesDeferred'] == true);
  bool get ready =>
      nextId != null && staffReady && placementsReady && feesReady;
  int get classTeachers => staff!.duties
      .where((d) => d.subjectId == null)
      .map((d) => d.staffId)
      .toSet()
      .length;
  int get subjects => staff!.duties.where((d) => d.subjectId != null).length;
  int get covered => staff!.duties
      .where((d) => d.primary)
      .map((d) => d.sectionId)
      .toSet()
      .length;
  int get classCount => (placements?['classes'] as List?)?.length ?? 0;
  String get balance => (preview['balancesToCarryForward'] as num? ?? 0)
      .toStringAsFixed(2)
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
}

class _NextTermSetupScreenState extends State<NextTermSetupScreen> {
  late Future<_Setup> future = load();
  bool starting = false;

  Future<_Setup> load() async {
    final repo = widget.repository;
    final school = widget.schoolId;
    final closure = await repo.get(school);
    final preview = closure.transitionPreview;
    if (!closure.termClosed ||
        closure.transition['status'] != 'PENDING_SETUP') {
      throw Exception('There is no pending term setup.');
    }
    if (preview['available'] != true || preview['nextTermId'] == null) {
      return _Setup(closure, null, null);
    }
    final next = preview['nextTermId'] as int;
    final results = await Future.wait([
      repo.staffAssignments(school, closure.termId, next),
      repo.placements(school, closure.termId, next),
    ]);
    return _Setup(closure, StaffPlan(results.first), results.last);
  }

  void refresh() {
    if (!mounted) return;
    setState(() {
      future = load();
    });
  }

  Future<void> editStaff(_Setup setup) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NextTermStaffScreen(
          termName: setup.name,
          plan: setup.staff!,
          receiving: setup.receiving,
          save: (draft) async => StaffPlan(
            await widget.repository.staffAssignments(
              widget.schoolId,
              setup.termId,
              setup.nextId!,
              draft: draft,
            ),
          ),
        ),
      ),
    );
    refresh();
  }

  Future<void> editPlacements(_Setup setup) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ClassPlacementScreen(
          setupOnly: true,
          termName: setup.name,
          load: () => widget.repository.placements(
            widget.schoolId,
            setup.termId,
            setup.nextId,
          ),
          saveDraft: (version, sections) =>
              widget.repository.savePlacementDraft(
                widget.schoolId,
                setup.termId,
                setup.nextId,
                version,
                sections,
              ),
        ),
      ),
    );
    refresh();
  }

  String date(Object? value) {
    final d = value is List
        ? DateTime(value[0], value[1], value[2])
        : DateTime.tryParse('$value');
    if (d == null) return 'Not set';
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
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  Widget row(
    String title,
    Widget body,
    String status,
    String action,
    VoidCallback? onTap, {
    bool attention = false,
    bool pending = false,
  }) {
    final button = attention && onTap != null
        ? FilledButton(onPressed: onTap, child: Text(action))
        : OutlinedButton(onPressed: onTap, child: Text(action));
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        DefaultTextStyle(
          style: const TextStyle(fontSize: 14, color: Color(0xff526477)),
          child: body,
        ),
      ],
    );
    final controls = Wrap(
      spacing: 14,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: attention
                ? const Color(0xffffefd9)
                : pending
                ? const Color(0xffeaf0f6)
                : AppColors.greenSoft,
          ),
          child: Text(
            status,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: attention
                  ? const Color(0xff864501)
                  : pending
                  ? const Color(0xff475b70)
                  : const Color(0xff17665c),
            ),
          ),
        ),
        SizedBox(width: 122, child: button),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 22),
      decoration: BoxDecoration(
        color: attention ? const Color(0xfffffaf2) : Colors.white,
        border: const Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: LayoutBuilder(
        builder: (_, bounds) => bounds.maxWidth < 690
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [details, const SizedBox(height: 12), controls],
              )
            : Row(
                children: [
                  Expanded(child: details),
                  const SizedBox(width: 16),
                  controls,
                ],
              ),
      ),
    );
  }

  Widget dates(_Setup setup) => Wrap(
    spacing: 30,
    runSpacing: 12,
    children: [
      for (final entry in const {
        'Academic work starts': 'teachingStartDate',
        'Academic work ends': 'teachingEndDate',
        'Earliest closing date': 'closingDate',
      }.entries)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(entry.key, style: const TextStyle(fontSize: 13)),
            Text(
              date(setup.preview[entry.value]),
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
          ],
        ),
    ],
  );

  Future<void> showSections(_Setup setup) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Classes and sections · ${setup.name}'),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final grade in setup.placements!['classes'] as List)
              for (final section in grade['sections'] as List)
                ListTile(
                  title: Text(section['name']),
                  trailing: Text(
                    '${setup.sections.values.where((id) => id == section['id']).length} students',
                  ),
                ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );

  Widget checklist(_Setup setup) {
    final staff = setup.staff;
    final preview = setup.preview;
    final missing = setup.missingFees;
    final graduated = setup.placements?['graduates'] as int? ?? 0;
    final feesDeferred = setup.placements?['feesDeferred'] == true;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 12,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Begin ${setup.name}',
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${preview['academicYear'] ?? ''} · ${preview['currentTermName']} is closed',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ],
                    ),
                    TextButton.icon(
                      onPressed: starting ? null : widget.onReturn,
                      icon: const Icon(Icons.arrow_back),
                      label: Text('Return to ${preview['currentTermName']}'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Column(
                    children: [
                      row(
                        'Term dates',
                        staff == null
                            ? Text(
                                preview['detail'] ??
                                    'Choose the next term dates.',
                              )
                            : dates(setup),
                        staff == null ? 'Dates needed' : 'Ready',
                        'Edit dates',
                        () async {
                          if (await widget.editDates(setup.termId)) refresh();
                        },
                        attention: staff == null,
                      ),
                      if (staff != null) ...[
                        row(
                          'Classes and sections',
                          Text(
                            '${setup.classCount} classes · ${staff.sections.length} active sections · ${setup.receiving.length} receiving students',
                          ),
                          'Ready',
                          'Review',
                          () => showSections(setup),
                        ),
                        row(
                          'Student placements',
                          Text(
                            setup.placements?['draftWarning'] ??
                                '${setup.sections.length} students placed${graduated > 0 ? ' · $graduated graduating' : ''} · ${setup.receiving.length} receiving sections',
                          ),
                          setup.placementsReady
                              ? (setup.placements?['draftSections'] != null
                                    ? 'Draft saved'
                                    : 'Ready')
                              : 'Review needed',
                          'Review',
                          () => editPlacements(setup),
                          attention: !setup.placementsReady,
                        ),
                        row(
                          'Staff assignments',
                          Text(
                            staff.warning ??
                                '${setup.classTeachers} class teachers cover ${setup.covered} sections · ${setup.subjects} subject assignments'
                                    '${setup.missingTeachers > 0 ? ' · ${setup.missingTeachers} sections need a primary teacher' : ''}',
                          ),
                          setup.staffReady
                              ? 'Confirmed'
                              : staff.version > 0
                              ? 'Draft saved'
                              : 'To confirm',
                          'Review',
                          () => editStaff(setup),
                          pending: !setup.staffReady,
                        ),
                        row(
                          '${setup.name} fees',
                          Text(
                            missing == 0
                                ? 'Fees published for all receiving sections.'
                                : feesDeferred
                                ? 'Fee setup is deferred for $missing sections.'
                                : 'Publish fees for $missing receiving sections before starting the term.',
                          ),
                          feesDeferred && missing > 0
                              ? 'Deferred'
                              : '${setup.receiving.length - missing} of ${setup.receiving.length} published',
                          'Fee setup',
                          () async {
                            await widget.openFees(setup.nextId!);
                            refresh();
                          },
                          attention: missing > 0 && !feesDeferred,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    Text(
                      setup.ready
                          ? 'All setup checks are complete.'
                          : 'Complete the remaining checks to continue.',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                    FilledButton(
                      onPressed: setup.ready && !starting
                          ? () => confirm(setup)
                          : null,
                      child: Text(
                        starting
                            ? 'Beginning ${setup.name}…'
                            : 'Review and begin ${setup.name}',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> confirm(_Setup setup) async {
    if (starting || !setup.ready) return;
    final preview = setup.preview;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Begin ${setup.name}?'),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${preview['academicYear']} · All checks complete'),
              const SizedBox(height: 16),
              dates(setup),
              const Divider(height: 28),
              Text(
                '${setup.sections.length} students in ${setup.receiving.length} sections',
              ),
              if (setup.placements!['graduates'] > 0)
                Text('${setup.placements!['graduates']} students graduating'),
              Text(
                '${setup.classTeachers} class teachers · ${setup.subjects} subject assignments',
              ),
              Text(
                setup.missingFees > 0
                    ? 'Fees deferred for ${setup.missingFees} sections'
                    : 'Fees published for all ${setup.receiving.length} receiving sections',
              ),
              Text('Outstanding balances · GH₵ ${setup.balance}'),
              const Divider(height: 28),
              Text(
                'SMA will make ${setup.name} current, apply placements and staff assignments, issue published fees and carry forward balances.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Back to checklist'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm and begin'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || starting) return;
    setState(() => starting = true);
    try {
      await widget.repository.beginNextTerm(
        widget.schoolId,
        setup.termId,
        setup.nextId!,
        sections: setup.sections,
        draftVersion: setup.placements!['draftVersion'],
        staffVersion: setup.staff!.version,
      );
      if (!mounted) return;
      widget.onStarted();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
      refresh();
    } finally {
      if (mounted) setState(() => starting = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_Setup>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', '')),
              TextButton(onPressed: refresh, child: const Text('Retry')),
              TextButton(
                onPressed: widget.onReturn,
                child: const Text('Back to dashboard'),
              ),
            ],
          ),
        );
      }
      return AbsorbPointer(
        absorbing: starting,
        child: checklist(snapshot.requireData),
      );
    },
  );
}
