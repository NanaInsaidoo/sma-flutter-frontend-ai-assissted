import '../../common/profile_photos.dart';
import '../../students/presentation/student_withdrawal_dialog.dart';
import '../../students/presentation/former_students_directory.dart';
import '../../common/public_id.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../common/active_view_refresh.dart';
import '../../common/impersonation_bar.dart';
import 'package:flutter/services.dart';

import '../../fees/presentation/fee_management_screen.dart'
    show showHouseholdFeeCollection;
import 'package:file_picker/file_picker.dart';

import '../../auth/data/auth_api_client.dart';
import '../data/admissions_api_client.dart';
import 'student_onboarding.dart';
import 'family_confirmation.dart' show FamilyRecord;
import 'imported_families.dart';
import 'household_assistance.dart';
import 'parent_impersonation.dart';
import '../domain/admission_finances.dart';
import '../domain/admission_medical_vitals.dart';
import '../domain/guardian_birth_date.dart';
import '../domain/student_health_answers.dart';
import 'admission_finance_panel.dart';
import 'admission_approver_dialog.dart';
import 'student_record_changes.dart';
import '../../common/profile_change_fields.dart';
import 'guardian_directory_search.dart';
import '../domain/guardian_directory.dart';
import '../domain/household_dashboard_calculations.dart';
import '../../fees/data/fee_api_client.dart';
import '../../fees/domain/fee_models.dart';
import '../../platform/presentation/document_opener.dart';
import '../../students/domain/student_models.dart';
import '../../students/data/api_students_repository.dart';
import '../../students/presentation/students_screen.dart';
import '../../theme/app_theme.dart';

const _allClassesFilter = 'All classes';

bool _canAssist(String? role) => const {
  'ADMINISTRATOR',
  'ADMIN',
  'HEAD_TEACHER',
  'HEADMASTER',
}.contains(role?.trim().toUpperCase());

Future<void> openProfileHousehold(
  BuildContext context,
  AdmissionsApiClient api,
  String school,
  Map<String, dynamic> family, {
  String? viewerRole,
}) async {
  final primary = GuardianDirectoryEntry.fromJson({
    'customGuardianId': family['id'],
    'firstName': family['name'],
    'householdId': family['householdId'],
    'householdName': family['householdName'],
    'householdPublicId': family['publicId'],
    'isPrimary': true,
    'status': 'APPROVED',
    'phoneNumbers': [if (family['phone'] != null) family['phone']],
  });
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _HouseholdDashboardScreen(
        api: api,
        customSchoolId: school,
        viewerRole: viewerRole,
        fromProfiles: true,
        household: _householdFromDirectory(
          GuardianDirectoryHousehold([primary], family['children'] ?? 0),
        ),
      ),
    ),
  );
}

class _AdmissionDraftChanged extends Notification {
  const _AdmissionDraftChanged();
}

Future<void> openStudentHousehold({
  required BuildContext context,
  required AdmissionsApiClient api,
  required String school,
  required String studentId,
  int? householdId,
}) async {
  final linkedHouseholdId =
      householdId ??
      (await api.getStudentDetails(
        customSchoolId: school,
        customStudentId: studentId,
      )).householdId;
  if (linkedHouseholdId == null) {
    throw const AdmissionsApiException(
      'This student has no household linked yet.',
    );
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _HouseholdDashboardScreen(
        api: api,
        customSchoolId: school,
        household: _HouseholdRecord(
          householdId: linkedHouseholdId,
          householdName: 'Household $linkedHouseholdId',
          primaryGuardian: '',
          phone: '',
          status: 'Active',
          statusColor: AppColors.green,
          students: 0,
          pendingGuardians: 0,
          started: '',
        ),
      ),
    ),
  );
}

Future<void> openGuardianProfile({
  required BuildContext context,
  required AdmissionsApiClient api,
  required String school,
  required String guardianId,
}) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _GuardianDetailScreen(
        guardian: AdmissionGuardian.fromJson({'customGuardianId': guardianId}),
        householdId: null,
        customSchoolId: school,
        admissionsApi: api,
        feeApi: FeeApiClient(
          accessToken: api.accessToken,
          onRefreshAccessToken: api.onRefreshAccessToken,
        ),
      ),
    ),
  );
}

Future<void> openStudentAdmissionProfile({
  required BuildContext context,
  required AdmissionsApiClient api,
  required String school,
  required String studentId,
  DateTime? appliedAt,
  DateTime? submittedAt,
}) async {
  final student = await api.getStudentDetails(
    customSchoolId: school,
    customStudentId: studentId,
  );
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _ApplicantDetailScreen(
        application: _studentApplicationFromAdmission(
          student,
          null,
          appliedAt: appliedAt,
          submittedAt: submittedAt,
        ),
        customSchoolId: school,
        api: api,
      ),
    ),
  );
}

Future<bool> showStudentRecordEditor({
  required BuildContext context,
  required AdmissionsApiClient api,
  required String school,
  required String studentId,
  int? activeHouseholdId,
  int initialStep = 0,
  bool editApplication = false,
  Map<String, dynamic>? resumeNavigation,
}) async {
  final recordContext = await api.getStudentRecordContext(school, studentId);
  if (!context.mounted) return false;
  final student = AdmissionStudent.fromJson(
    Map<String, dynamic>.from(recordContext['student'] as Map),
  );
  if (activeHouseholdId != null &&
      (student.householdId != activeHouseholdId ||
          student.status.toUpperCase() != 'ACTIVE')) {
    throw const AdmissionsApiException(
      'This student is no longer active in this household.',
    );
  }
  if (recordContext['canEditApplication'] == false) {
    throw AdmissionsApiException(
      student.status.toUpperCase() == 'DRAFT'
          ? 'Only the sender can edit the returned application.'
          : 'Rejected applications are retained in History.',
    );
  }
  final pending = _isSubmittedAdmission(student.status);
  if (pending) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Withdraw this application to edit it?'),
        content: const Text(
          'This will take the application out of the approval queue so you can make changes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Withdraw and edit'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return false;
    await api.withdrawStudentApplication(
      customSchoolId: school,
      customStudentId: studentId,
      reviewVersion: student.rawJson['admissionReviewVersion'] as String?,
    );
    if (!context.mounted) return true;
  }
  final draft =
      pending || (editApplication && student.status.toUpperCase() == 'DRAFT');
  final editorContext = pending
      ? await api.getStudentRecordContext(school, studentId)
      : recordContext;
  if (!context.mounted) return pending;
  final editorStudent = pending
      ? AdmissionStudent.fromJson(
          Map<String, dynamic>.from(editorContext['student'] as Map),
        )
      : student;
  if (draft && editorStudent.status.toUpperCase() != 'DRAFT') {
    throw const AdmissionsApiException(
      'The application status changed. Reopen it to view the latest version.',
    );
  }
  var saved = false;
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Close student editor',
    barrierColor: Colors.black.withValues(alpha: 0.48),
    pageBuilder: (context, _, _) => Align(
      alignment: Alignment.centerRight,
      child: _AdmissionSideDrawer(
        flow: _AdmissionFlowKind.student,
        householdName: 'Student household',
        householdId: editorStudent.householdId,
        customSchoolId: school,
        api: api,
        existingStudent: editorStudent,
        initialStep: initialStep,
        recordContext: editorContext,
        editApplicationDraft: draft,
        resumeNavigation: draft ? resumeNavigation : null,
        onSaved: (_) => saved = true,
      ),
    ),
  );
  return pending || saved;
}

enum AdmissionStatusFilter {
  all('All'),
  draft('Draft'),
  pendingApproval('Pending Approval'),
  approved('Approved'),
  rejected('Rejected'),
  active('Active');

  const AdmissionStatusFilter(this.label);
  final String label;
}

enum StudentApplicationStatus {
  draft('Draft', AppColors.muted),
  pendingApproval('Pending Approval', AppColors.amber),
  approved('Approved', AppColors.green),
  rejected('Rejected', AppColors.red),
  active('Active', AppColors.blue);

  const StudentApplicationStatus(this.label, this.color);
  final String label;
  final Color color;

  bool get isAdmitted => this == approved || this == active;
}

class AdmissionsScreen extends StatefulWidget {
  const AdmissionsScreen({
    super.key,
    required this.customSchoolId,
    this.accessToken,
    this.onRefreshAccessToken,
    this.openStartAdmissionOnLoad = false,
    this.onStartAdmissionRequestConsumed,
    this.api,
    this.canImport = false,
    this.onOpenStudents,
  });

  final bool canImport;
  final VoidCallback? onOpenStudents;
  final String customSchoolId;
  final String? accessToken;
  final Future<String?> Function()? onRefreshAccessToken;
  final bool openStartAdmissionOnLoad;
  final VoidCallback? onStartAdmissionRequestConsumed;
  final AdmissionsApiClient? api;

  @override
  State<AdmissionsScreen> createState() => _AdmissionsScreenState();
}

class _AdmissionsScreenState extends State<AdmissionsScreen> {
  AdmissionStatusFilter _filter = AdmissionStatusFilter.all;
  String _search = '';
  String _selectedClass = _allClassesFilter;
  late final AdmissionsApiClient _api;
  late final Future<AdmissionTermContext> _termFuture;
  late Future<List<_StudentApplication>> _applicationsFuture;
  bool _openingStartAdmissionRequest = false;
  StreamSubscription<String>? _studentChanges;
  int _sortColumn = 4;
  bool _sortAscending = false;

  @override
  void initState() {
    super.initState();
    _api =
        widget.api ??
        AdmissionsApiClient(
          accessToken: widget.accessToken,
          onRefreshAccessToken: widget.onRefreshAccessToken,
        );
    _termFuture = _api.getCurrentTerm(widget.customSchoolId);
    _applicationsFuture = _loadApplications();
    _studentChanges = AdmissionsApiClient.studentChanges.listen((school) {
      if (mounted && school == widget.customSchoolId) _reloadApplications();
    });
    _maybeOpenStartAdmissionRequest();
  }

  @override
  void dispose() {
    _studentChanges?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AdmissionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.openStartAdmissionOnLoad &&
        widget.openStartAdmissionOnLoad) {
      _maybeOpenStartAdmissionRequest();
    }
  }

  void _maybeOpenStartAdmissionRequest() {
    if (!widget.openStartAdmissionOnLoad || _openingStartAdmissionRequest) {
      return;
    }
    _openingStartAdmissionRequest = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      widget.onStartAdmissionRequestConsumed?.call();
      if (mounted) await _showStartAdmissionSheet();
      _openingStartAdmissionRequest = false;
    });
  }

  Future<List<_StudentApplication>> _loadApplications() async {
    final term = await _termFuture;
    final items = <AdmissionListItem>[];
    for (var page = 0; ; page++) {
      final batch = await _api.getAdmissions(
        customSchoolId: widget.customSchoolId,
        termId: term.id,
        startDate: term.id == null ? term.startDate : null,
        endDate: term.id == null ? term.endDate : null,
        page: page,
      );
      items.addAll(batch);
      if (batch.length < 100) break;
    }
    return items
        .map(
          (item) => _StudentApplication(
            id: item.id,
            householdId: item.householdId,
            admissionId: item.admissionId,
            studentName: item.displayName.isEmpty
                ? 'Name not provided'
                : item.displayName,
            studentId: item.customStudentId.isEmpty
                ? 'Student ID not assigned'
                : item.customStudentId,
            guardianName: item.guardianName.isEmpty
                ? 'Guardian not provided'
                : item.guardianName,
            guardianPhone: item.guardianPhone,
            applyingFor: item.gradeLevelName.isEmpty
                ? 'Class not provided'
                : item.gradeLevelName,
            type: _titleCase(item.personType),
            appliedAt: _parseBackendDate(item.createdAt),
            rawStatus: item.status,
            status: _studentStatusFromApi(item.status),
          ),
        )
        .toList();
  }

  List<_StudentApplication> _visibleApplications(
    List<_StudentApplication> applications,
  ) {
    final query = _search.trim().toLowerCase();
    final visible = applications.where((application) {
      final matchesFilter = switch (_filter) {
        AdmissionStatusFilter.all => true,
        AdmissionStatusFilter.draft =>
          application.status == StudentApplicationStatus.draft,
        AdmissionStatusFilter.pendingApproval =>
          application.status == StudentApplicationStatus.pendingApproval,
        AdmissionStatusFilter.approved =>
          application.status == StudentApplicationStatus.approved,
        AdmissionStatusFilter.rejected =>
          application.status == StudentApplicationStatus.rejected,
        AdmissionStatusFilter.active =>
          application.status == StudentApplicationStatus.active,
      };
      if (!matchesFilter) return false;
      if (_selectedClass != _allClassesFilter &&
          application.applyingFor != _selectedClass) {
        return false;
      }
      if (query.isEmpty) return true;
      return application.studentName.toLowerCase().contains(query) ||
          application.guardianName.toLowerCase().contains(query) ||
          publicIdMatches(application.studentId, query) ||
          application.applyingFor.toLowerCase().contains(query);
    }).toList();
    String sortValue(_StudentApplication item) => switch (_sortColumn) {
      0 => item.studentName,
      1 => item.guardianName,
      2 => item.applyingFor,
      3 => item.type,
      _ => item.status.label,
    };
    visible.sort((a, b) {
      final comparison = _sortColumn == 4
          ? (a.appliedAt ?? DateTime(1900)).compareTo(
              b.appliedAt ?? DateTime(1900),
            )
          : sortValue(a).toLowerCase().compareTo(sortValue(b).toLowerCase());
      final stable = comparison == 0
          ? a.studentId.compareTo(b.studentId)
          : comparison;
      return _sortAscending ? stable : -stable;
    });
    return visible;
  }

  void _reloadApplications() {
    final nextApplications = _loadApplications();
    setState(() {
      _applicationsFuture = nextApplications;
    });
  }

  Future<void> _openHousehold(
    BuildContext context,
    FamilyRecord family,
  ) => openProfileHousehold(context, _api, widget.customSchoolId, family);

  void _showFamilyOnboarding() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ImportedFamilies(
          api: _api,
          school: widget.customSchoolId,
          onOpenHousehold: _openHousehold,
        ),
      ),
    );
  }

  void _showStudentImport() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StudentOnboarding(
          api: _api,
          school: widget.customSchoolId,
          onOpenStudents: widget.onOpenStudents,
          onOpenHousehold: _openHousehold,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<_StudentApplication>>(
      future: _applicationsFuture,
      builder: (context, snapshot) {
        final applications = snapshot.data ?? const <_StudentApplication>[];
        return LayoutBuilder(
          builder: (context, constraints) {
            final padding = constraints.maxWidth < 650 ? 16.0 : 28.0;
            return SingleChildScrollView(
              padding: EdgeInsets.all(padding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _AdmissionsHeader(
                    title: 'Admissions',
                    subtitle: 'Student applications for the current term.',
                    actions: [
                      if (widget.canImport &&
                          !SchoolAdminImpersonationScope.active(context)) ...[
                        OutlinedButton.icon(
                          onPressed: _showFamilyOnboarding,
                          icon: const Icon(Icons.groups_outlined),
                          label: const Text(ImportedFamilies.title),
                        ),
                        OutlinedButton.icon(
                          onPressed: _showStudentImport,
                          icon: const Icon(Icons.upload_file_outlined),
                          label: const Text('Import existing students'),
                        ),
                      ],
                      if (!SchoolAdminImpersonationScope.active(context))
                        FilledButton.icon(
                          onPressed: _showStartAdmissionSheet,
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Start Admission'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _StatusTabs(
                    selected: _filter,
                    applications: applications,
                    onSelected: (filter) => setState(() => _filter = filter),
                  ),
                  const SizedBox(height: 18),
                  _SummaryCards(applications: applications),
                  const SizedBox(height: 18),
                  _AdmissionsFilters(
                    selectedClass: _selectedClass,
                    classes: {
                      _allClassesFilter,
                      _selectedClass,
                      ...applications
                          .map((item) => item.applyingFor)
                          .where((item) => item != 'Class not provided'),
                    }.toList(),
                    onSearchChanged: (value) => setState(() => _search = value),
                    onClassChanged: (value) =>
                        setState(() => _selectedClass = value),
                  ),
                  const SizedBox(height: 12),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const _AdmissionsLoadingCard()
                  else if (snapshot.hasError)
                    _AdmissionsErrorCard(
                      message: snapshot.error.toString(),
                      onRetry: _reloadApplications,
                    )
                  else
                    _ApplicationsTable(
                      sortColumn: _sortColumn,
                      sortAscending: _sortAscending,
                      onSort: (column) => setState(() {
                        _sortAscending = column == _sortColumn
                            ? !_sortAscending
                            : true;
                        _sortColumn = column;
                      }),
                      applications: _visibleApplications(applications),
                      customSchoolId: widget.customSchoolId,
                      api: _api,
                      onChanged: _reloadApplications,
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showStartAdmissionSheet() async {
    if (SchoolAdminImpersonationScope.active(context)) return;
    final mode = await showDialog<_AdmissionStartMode>(
      context: context,
      builder: (context) => const _StartAdmissionDialog(),
    );
    if (!mounted || mode == null) return;
    final route = mode == _AdmissionStartMode.newHousehold
        ? _HouseholdDashboardScreen(
            household: _newHouseholdRecord(),
            customSchoolId: widget.customSchoolId,
            api: _api,
          )
        : _HouseholdPickerScreen(
            customSchoolId: widget.customSchoolId,
            api: _api,
          );
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => route));
    if (mounted) _reloadApplications();
  }
}

class HouseholdsGuardiansScreen extends StatefulWidget {
  const HouseholdsGuardiansScreen({
    super.key,
    required this.customSchoolId,
    this.accessToken,
    this.onRefreshAccessToken,
    this.api,
    this.viewerRole,
  });

  final String customSchoolId;
  final String? accessToken;
  final Future<String?> Function()? onRefreshAccessToken;
  final AdmissionsApiClient? api;
  final String? viewerRole;

  @override
  State<HouseholdsGuardiansScreen> createState() =>
      _HouseholdsGuardiansScreenState();
}

class _HouseholdsGuardiansScreenState extends State<HouseholdsGuardiansScreen> {
  String _search = '';
  bool _browseAll = false;
  GuardianSetupStatus? _setupFilter;
  bool get _filtering => _search.trim().isNotEmpty || _setupFilter != null;
  late final AdmissionsApiClient _api;
  late Future<List<_HouseholdRecord>> _householdsFuture;

  @override
  void initState() {
    super.initState();
    _api =
        widget.api ??
        AdmissionsApiClient(
          accessToken: widget.accessToken,
          onRefreshAccessToken: widget.onRefreshAccessToken,
        );
    _householdsFuture = _loadHouseholds();
  }

  Future<List<_HouseholdRecord>> _loadHouseholds() async {
    final directory = await _api.getGuardianDirectory(widget.customSchoolId);
    return directory.households.map(_householdFromDirectory).toList();
  }

  List<_HouseholdRecord> _visibleHouseholds(List<_HouseholdRecord> households) {
    final query = _search.trim().toLowerCase();
    if (!_browseAll && !_filtering) {
      final recent = households.where((household) => household.householdId != null).toList();
      recent.sort((a, b) {
        final first = DateTime.tryParse(a.directoryHousehold!.primary.createdAt);
        final second = DateTime.tryParse(b.directoryHousehold!.primary.createdAt);
        final byDate = (second?.microsecondsSinceEpoch ?? 0)
            .compareTo(first?.microsecondsSinceEpoch ?? 0);
        return byDate != 0 ? byDate : b.householdId!.compareTo(a.householdId!);
      });
      return recent.take(10).toList();
    }
    return households.where((household) {
      if (_setupFilter != null && household.directoryHousehold?.guardianSetup != _setupFilter) {
        return false;
      }
      return query.isEmpty ||
          (household.directoryHousehold?.matches(query) ?? false) ||
          household.householdName.toLowerCase().contains(query) ||
          household.primaryGuardian.toLowerCase().contains(query) ||
          household.phone.toLowerCase().contains(query);
    }).toList();
  }

  void _reloadHouseholds() {
    final nextHouseholds = _loadHouseholds();
    setState(() {
      _householdsFuture = nextHouseholds;
    });
  }

  Future<void> _showProfiles() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ImportedFamilies(
        importedOnly: false,
        api: _api,
        school: widget.customSchoolId,
        onOpenHousehold: (context, family) => openProfileHousehold(
          context, _api, widget.customSchoolId, family,
          viewerRole: widget.viewerRole,
        ),
      ),
    ));
    if (mounted) _reloadHouseholds();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = constraints.maxWidth < 650 ? 16.0 : 28.0;
        return FutureBuilder<List<_HouseholdRecord>>(
          future: _householdsFuture,
          builder: (context, snapshot) {
            final households = snapshot.data ?? const <_HouseholdRecord>[];
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(padding, padding, padding, 0),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _AdmissionsHeader(
                          title: 'Households & Guardians',
                          actions: [
                            if (_canAssist(widget.viewerRole) &&
                                !SchoolAdminImpersonationScope.active(context))
                              OutlinedButton.icon(
                                onPressed: _showProfiles,
                                icon: const Icon(Icons.manage_accounts_outlined),
                                label: const Text(ImportedFamilies.allTitle),
                              ),
                          ],
                          subtitle:
                              'Find existing households, manage guardians, and continue unfinished guardian onboarding.',
                        ),
                        const SizedBox(height: 18),
                        _HouseholdSummaryCards(households: households),
                        const SizedBox(height: 18),
                        _HouseholdFilters(
                          setupFilter: _setupFilter,
                          onSetupChanged: (value) => setState(() => _setupFilter = value),
                          onSearchChanged: (value) =>
                              setState(() => _search = value),
                        ),
                        const SizedBox(height: 12),
                        if (snapshot.hasData)
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 16,
                            children: [
                              Text(
                                _filtering ? 'Matching households' :
                                  _browseAll ? 'All households' : 'Recent households',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              if (!_filtering)
                                TextButton(
                                  onPressed: () => setState(() => _browseAll = !_browseAll),
                                  child: Text(_browseAll ? 'Back to recent households' : 'Browse all households'),
                                ),
                            ],
                          ),
                        if (snapshot.connectionState == ConnectionState.waiting)
                          const _AdmissionsLoadingCard()
                        else if (snapshot.hasError)
                          _AdmissionsErrorCard(
                            message: snapshot.error.toString(),
                            onRetry: _reloadHouseholds,
                          ),
                      ],
                    ),
                  ),
                ),
                if (snapshot.connectionState != ConnectionState.waiting &&
                    !snapshot.hasError)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(padding, 0, padding, padding),
                    sliver: _HouseholdsTable(
                      viewerRole: widget.viewerRole,
                      households: _visibleHouseholds(households),
                      customSchoolId: widget.customSchoolId,
                      api: _api,
                      onChanged: _reloadHouseholds,
                      searchQuery: _search,
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _AdmissionsHeader extends StatelessWidget {
  const _AdmissionsHeader({
    required this.title,
    required this.subtitle,
    required this.actions,
  });

  final String title;
  final String subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 16,
        runSpacing: 14,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(subtitle, style: const TextStyle(color: AppColors.muted)),
              ],
            ),
          ),
          if (actions.isNotEmpty)
            Wrap(spacing: 12, runSpacing: 8, children: actions),
        ],
      ),
    );
  }
}

class _StatusTabs extends StatelessWidget {
  const _StatusTabs({
    required this.selected,
    required this.applications,
    required this.onSelected,
  });

  final AdmissionStatusFilter selected;
  final List<_StudentApplication> applications;
  final ValueChanged<AdmissionStatusFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: AdmissionStatusFilter.values.map((filter) {
          final active = selected == filter;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              selected: active,
              label: Text('${filter.label} ${_countFor(filter)}'),
              onSelected: (_) => onSelected(filter),
              selectedColor: AppColors.greenSoft,
              side: BorderSide(
                color: active ? AppColors.green : AppColors.border,
              ),
              labelStyle: TextStyle(
                color: active ? AppColors.green : AppColors.muted,
                fontWeight: FontWeight.w700,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  int _countFor(AdmissionStatusFilter filter) {
    return switch (filter) {
      AdmissionStatusFilter.all => applications.length,
      AdmissionStatusFilter.draft =>
        applications
            .where((item) => item.status == StudentApplicationStatus.draft)
            .length,
      AdmissionStatusFilter.pendingApproval =>
        applications
            .where(
              (item) => item.status == StudentApplicationStatus.pendingApproval,
            )
            .length,
      AdmissionStatusFilter.approved =>
        applications
            .where((item) => item.status == StudentApplicationStatus.approved)
            .length,
      AdmissionStatusFilter.rejected =>
        applications
            .where((item) => item.status == StudentApplicationStatus.rejected)
            .length,
      AdmissionStatusFilter.active =>
        applications
            .where((item) => item.status == StudentApplicationStatus.active)
            .length,
    };
  }
}

class _SummaryCards extends StatelessWidget {
  const _SummaryCards({required this.applications});
  final List<_StudentApplication> applications;

  @override
  Widget build(BuildContext context) {
    final rows = [
      _SummaryValue(
        'Total',
        applications.length,
        'All student applications',
        AppColors.green,
      ),
      _SummaryValue(
        'Draft',
        _count(StudentApplicationStatus.draft),
        'Saved, not submitted',
        AppColors.muted,
      ),
      _SummaryValue(
        'Pending Approval',
        _count(StudentApplicationStatus.pendingApproval),
        'Awaiting decision',
        AppColors.amber,
      ),
      _SummaryValue(
        'Approved',
        _count(StudentApplicationStatus.approved),
        'Ready to enroll',
        AppColors.green,
      ),
      _SummaryValue(
        'Rejected',
        _count(StudentApplicationStatus.rejected),
        'Not admitted',
        AppColors.red,
      ),
      _SummaryValue(
        'Active',
        _count(StudentApplicationStatus.active),
        'Enrolled students',
        AppColors.blue,
      ),
    ];
    return _ResponsiveCardGrid(
      children: rows
          .map(
            (item) => _SummaryCard(
              title: item.title,
              value: item.value.toString(),
              subtitle: item.subtitle,
              color: item.color,
            ),
          )
          .toList(),
    );
  }

  int _count(StudentApplicationStatus status) {
    return applications.where((item) => item.status == status).length;
  }
}

class _HouseholdSummaryCards extends StatelessWidget {
  const _HouseholdSummaryCards({required this.households});
  final List<_HouseholdRecord> households;

  @override
  Widget build(BuildContext context) {
    final incomplete = households
        .where(
          (item) => item.directoryHousehold?.guardianSetup == GuardianSetupStatus.detailsIncomplete,
        )
        .length;
    final pendingReviews = households.fold<int>(
      0,
      (sum, item) =>
          sum +
          (item.directoryHousehold?.pendingReviewCount ??
              item.pendingGuardians),
    );
    final guardianCount = households.fold<int>(
      0,
      (sum, item) => sum + (item.directoryHousehold?.guardians.length ?? 1),
    );
    return _ResponsiveCardGrid(
      children: [
        _SummaryCard(
          title: 'Households',
          value: households
              .where((item) => item.householdId != null)
              .length
              .toString(),
          subtitle: '$guardianCount guardian accounts',
          color: AppColors.green,
        ),
        _SummaryCard(
          title: 'Guardian setup incomplete',
          value: incomplete.toString(),
          subtitle: 'Unfinished admissions',
          color: AppColors.amber,
        ),
        _SummaryCard(
          title: 'Pending Reviews',
          value: pendingReviews.toString(),
          subtitle: 'Guardians and students',
          color: AppColors.blue,
        ),
      ],
    );
  }
}

class _ResponsiveCardGrid extends StatelessWidget {
  const _ResponsiveCardGrid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = (width / 220).floor().clamp(
          1,
          children.length.clamp(1, 6),
        );
        return GridView.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            mainAxisExtent: 152,
          ),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: children.length,
          itemBuilder: (context, index) => children[index],
        );
      },
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.color,
  });

  final String title;
  final String value;
  final String subtitle;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: color, width: 3)),
          borderRadius: BorderRadius.circular(16),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              title.toUpperCase(),
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: .8,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              displayPublicIds(value),
              style: const TextStyle(
                color: AppColors.text,
                fontSize: 28,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(subtitle, style: const TextStyle(color: AppColors.muted)),
          ],
        ),
      ),
    );
  }
}

class _AdmissionsFilters extends StatelessWidget {
  const _AdmissionsFilters({
    required this.selectedClass,
    required this.classes,
    required this.onSearchChanged,
    required this.onClassChanged,
  });

  final String selectedClass;
  final List<String> classes;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onClassChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 720;
            final search = TextField(
              onChanged: onSearchChanged,
              decoration: const InputDecoration(
                labelText: 'Search applications',
                hintText: 'Student, guardian, class, or application ID',
                prefixIcon: Icon(Icons.search_rounded),
                contentPadding: EdgeInsets.symmetric(vertical: 13),
              ),
            );
            final classFilter = DropdownButtonFormField<String>(
              value: selectedClass,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Class',
                prefixIcon: Icon(Icons.school_outlined),
              ),
              items: classes
                  .map(
                    (item) => DropdownMenuItem(value: item, child: Text(item)),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) onClassChanged(value);
              },
            );
            if (compact) {
              return Column(
                children: [search, const SizedBox(height: 10), classFilter],
              );
            }
            return Row(
              children: [
                Expanded(child: search),
                const SizedBox(width: 12),
                SizedBox(width: 230, child: classFilter),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HouseholdFilters extends StatelessWidget {
  const _HouseholdFilters({
    required this.onSearchChanged,
    required this.setupFilter,
    required this.onSetupChanged,
  });

  final ValueChanged<String> onSearchChanged;
  final GuardianSetupStatus? setupFilter;
  final ValueChanged<GuardianSetupStatus?> onSetupChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 420,
              child: TextField(
                onChanged: onSearchChanged,
                decoration: const InputDecoration(
                  hintText: 'Search by guardian name, phone, or household',
                  prefixIcon: Icon(Icons.search_rounded),
                  contentPadding: EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            ),
            SizedBox(
              width: 216,
              child: DropdownButtonFormField<GuardianSetupStatus>(
                key: const Key('guardian-setup-filter'),
                value: setupFilter,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Guardian setup'),
                hint: const Text('All statuses'),
                items: [
                  const DropdownMenuItem(child: Text('All statuses')),
                  for (final status in GuardianSetupStatus.values)
                    DropdownMenuItem(value: status, child: Text(status.label)),
                ],
                onChanged: onSetupChanged,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ApplicationsTable extends StatelessWidget {
  const _ApplicationsTable({
    required this.applications,
    required this.customSchoolId,
    required this.api,
    required this.onChanged,
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
  });
  final List<_StudentApplication> applications;
  final String customSchoolId;
  final AdmissionsApiClient api;
  final VoidCallback onChanged;
  final int sortColumn;
  final bool sortAscending;
  final ValueChanged<int> onSort;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          _TableHeader(
            sortColumn: sortColumn,
            sortAscending: sortAscending,
            onSort: onSort,
            labels: [
              'Applicant',
              'Guardian',
              'Applying for',
              'Type',
              'Applied',
              'Status',
            ],
          ),
          if (applications.isEmpty)
            const _EmptyState(
              title: 'No student applications found',
              subtitle: 'Try another status or search term.',
            )
          else
            ...applications.map((application) {
              return _ApplicationRow(
                application: application,
                customSchoolId: customSchoolId,
                api: api,
                onChanged: onChanged,
              );
            }),
        ],
      ),
    );
  }
}

class _HouseholdsTable extends StatelessWidget {
  const _HouseholdsTable({
    required this.households,
    required this.customSchoolId,
    required this.api,
    this.viewerRole,
    required this.onChanged,
    this.searchQuery = '',
  });

  final List<_HouseholdRecord> households;
  final String customSchoolId;
  final AdmissionsApiClient api;
  final String? viewerRole;
  final VoidCallback onChanged;
  final String searchQuery;

  @override
  Widget build(BuildContext context) {
    return SliverList.builder(
      itemCount: households.isEmpty ? 2 : households.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return const _TableHeader(
            labels: [
              'Household',
              'Primary guardian',
              'Students',
              'Pending reviews',
              'Started',
              'Guardian setup',
            ],
          );
        }
        if (households.isEmpty) {
          return const _EmptyState(
            title: 'No households found',
            subtitle: 'Try another search term.',
          );
        }
        final household = households[index - 1];
        return Material(
          key: ValueKey(
            'directory-row-${household.directoryHousehold?.key ?? household.householdId}',
          ),
          color: Colors.white,
          child: _HouseholdRow(
            viewerRole: viewerRole,
            household: household,
            customSchoolId: customSchoolId,
            api: api,
            onChanged: onChanged,
            searchQuery: searchQuery,
          ),
        );
      },
    );
  }
}

class _TableHeader extends StatelessWidget {
  const _TableHeader({
    required this.labels,
    this.sortColumn,
    this.sortAscending = true,
    this.onSort,
  });
  final List<String> labels;
  final int? sortColumn;
  final bool sortAscending;
  final ValueChanged<int>? onSort;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        color: Color(0xFFF6F8FA),
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Row(
        children: labels
            .map(
              (label) => Expanded(
                child: InkWell(
                  key: ValueKey('sort-$label'),
                  onTap: onSort == null
                      ? null
                      : () => onSort!(labels.indexOf(label)),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          label.toUpperCase(),
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .7,
                          ),
                        ),
                      ),
                      if (onSort != null)
                        Icon(
                          sortColumn == labels.indexOf(label)
                              ? (sortAscending
                                    ? Icons.arrow_upward
                                    : Icons.arrow_downward)
                              : Icons.unfold_more,
                          size: 14,
                          color: AppColors.muted,
                        ),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

class _ApplicationRow extends StatelessWidget {
  const _ApplicationRow({
    required this.application,
    required this.customSchoolId,
    required this.api,
    required this.onChanged,
  });
  final _StudentApplication application;
  final String customSchoolId;
  final AdmissionsApiClient api;
  final VoidCallback onChanged;

  Future<void> _openApplication(BuildContext context) async {
    if (application.status == StudentApplicationStatus.pendingApproval ||
        application.status == StudentApplicationStatus.rejected) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _ApplicantDetailScreen(
            application: application,
            customSchoolId: customSchoolId,
            api: api,
          ),
        ),
      );
      onChanged();
      return;
    }

    if (application.status.isAdmitted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _StudentProfileScreen(
            application: application,
            customSchoolId: customSchoolId,
            api: api,
          ),
        ),
      );
      onChanged();
      return;
    }

    final householdId = application.householdId;
    if (householdId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This application has no household information yet.'),
        ),
      );
      return;
    }
    final guardianName = application.guardianName == 'Guardian details pending'
        ? 'Applicant'
        : application.guardianName;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _HouseholdDashboardScreen(
          household: _HouseholdRecord(
            householdId: householdId,
            householdName: '$guardianName Household',
            primaryGuardian: application.guardianName,
            phone: application.guardianPhone.isEmpty
                ? 'No phone yet'
                : application.guardianPhone,
            status: application.status.label,
            statusColor: application.status.color,
            students: 1,
            pendingGuardians: 0,
            started: application.appliedDate,
          ),
          customSchoolId: customSchoolId,
          api: api,
        ),
      ),
    );
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: ValueKey('admission-row-${application.studentId}'),
      onTap: () => _openApplication(context),
      child: _ResponsiveRow(
        leadingTitle: application.studentName,
        leadingSubtitle: application.studentId,
        cells: [
          _TwoLine(application.guardianName, application.guardianPhone),
          Text(application.applyingFor),
          Text(application.type),
          Text(application.appliedDate),
          Row(
            children: [
              _StatusPill(
                label: application.status.label,
                color: application.status.color,
              ),
              const Spacer(),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.muted,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GuardianDetailScreen extends StatefulWidget {
  const _GuardianDetailScreen({
    this.inAssistedSession = false,
    required this.guardian,
    required this.householdId,
    required this.customSchoolId,
    required this.admissionsApi,
    required this.feeApi,
  });

  final AdmissionGuardian guardian;
  final bool inAssistedSession;
  final int? householdId;
  final String customSchoolId;
  final AdmissionsApiClient admissionsApi;
  final FeeApiClient feeApi;

  @override
  State<_GuardianDetailScreen> createState() => _GuardianDetailScreenState();
}

class _GuardianDetailScreenState extends State<_GuardianDetailScreen> {
  late Future<_GuardianDetailData> _detailFuture;
  bool _reviewing = false;

  Future<void> _editGuardian(AdmissionGuardian guardian) async {
    if (SchoolAdminImpersonationScope.active(context) ||
        guardian.rawJson['canEditProfile'] != true) {
      return;
    }
    var saved = false;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'Close guardian editor',
      pageBuilder: (_, _, _) => Align(
        alignment: Alignment.centerRight,
        child: _AdmissionSideDrawer(
          flow: _AdmissionFlowKind.additionalGuardian,
          householdName: guardian.displayName,
          householdId: guardian.householdId ?? widget.householdId,
          customSchoolId: widget.customSchoolId,
          api: widget.admissionsApi,
          existingGuardian: guardian,
          onSaved: (_) => saved = true,
        ),
      ),
    );
    if (!mounted || !saved) return;
    _reload();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Guardian changes submitted for approval.')),
    );
  }

  Future<void> _viewParentPortal(int householdId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ParentImpersonation(
          staff: widget.admissionsApi,
          school: widget.customSchoolId,
          householdId: householdId,
          guardianId: widget.guardian.customGuardianId,
        ),
      ),
    );
    if (mounted) _reload();
  }

  @override
  void initState() {
    super.initState();
    _detailFuture = _loadDetail();
  }

  Future<_GuardianDetailData> _loadDetail() async {
    final guardian = await widget.admissionsApi.getGuardianDetails(
      customSchoolId: widget.customSchoolId,
      customGuardianId: widget.guardian.customGuardianId,
    );
    final householdId = guardian.householdId ?? widget.householdId;
    final children = householdId == null
        ? const <AdmissionStudent>[]
        : await widget.admissionsApi.getStudents(
            customSchoolId: widget.customSchoolId,
            householdId: householdId,
          );

    final balances = <String, FeeStudentFeeRow?>{};
    await Future.wait(
      children.map((student) async {
        try {
          final page = await widget.feeApi.getFeeManagementStudents(
            customSchoolId: widget.customSchoolId,
            search: student.customStudentId,
            size: 10,
          );
          FeeStudentFeeRow? match;
          for (final row in page.content) {
            if (row.customStudentId == student.customStudentId) {
              match = row;
              break;
            }
          }
          balances[student.customStudentId] = match;
        } catch (_) {
          balances[student.customStudentId] = null;
        }
      }),
    );
    return _GuardianDetailData(
      guardian: guardian,
      children: children,
      balances: balances,
    );
  }

  void _reload() {
    final next = _loadDetail();
    setState(() {
      _detailFuture = next;
    });
  }

  Future<void> _openStudent(
    AdmissionStudent student,
    AdmissionGuardian guardian,
  ) async {
    final status = _studentStatusFromApi(student.status);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _StudentProfileScreen(
          application: _StudentApplication(
            id: _admissionInt(student.rawJson['id']),
            householdId: student.householdId ?? guardian.householdId,
            admissionId: student.admissionId,
            studentName: student.displayName,
            studentId: student.customStudentId,
            guardianName: guardian.displayName,
            guardianPhone: guardian.phone,
            applyingFor: student.gradeLevel.isEmpty
                ? 'Class pending'
                : student.gradeLevel,
            type: 'Student',
            appliedAt: _studentAppliedAt(student),
            rawStatus: student.status,
            status: status,
          ),
          customSchoolId: widget.customSchoolId,
          api: widget.admissionsApi,
        ),
      ),
    );
  }

  Future<void> _decideGuardianReview(
    AdmissionGuardian guardian, {
    required bool approve,
  }) async {
    if (_reviewing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(approve ? 'Approve guardian?' : 'Reject guardian?'),
        content: Text(
          approve
              ? 'Confirm that you reviewed the information for ${guardian.displayName}.'
              : 'This will mark ${guardian.displayName}’s admission as rejected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: approve
                ? null
                : FilledButton.styleFrom(backgroundColor: AppColors.red),
            child: Text(approve ? 'Confirm approval' : 'Confirm rejection'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _reviewing) return;
    setState(() => _reviewing = true);
    try {
      await widget.admissionsApi.decideAdmissionReview(
        customSchoolId: widget.customSchoolId,
        personId: guardian.customGuardianId,
        guardian: true,
        status: approve ? 'APPROVED' : 'REJECTED',
      );
      if (mounted) {
        _reload();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              approve ? 'Guardian approved.' : 'Guardian rejected.',
            ),
          ),
        );
      }
    } on AdmissionsApiException catch (error) {
      if (mounted) {
        _reload();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  Future<void> _enableParentAccess(AdmissionGuardian guardian) async {
    final raw = guardian.rawJson;
    final emailController = TextEditingController(text: guardian.email);
    final phoneController = TextEditingController(text: guardian.phone);
    final dob = _GuardianBirthDateDraft()
      ..hydrate(raw['dob'] ?? raw['dateOfBirth']);
    String? dobError;
    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Enable parent login'),
          scrollable: true,
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'We will send a restricted SMS invitation. The guardian verifies their own details and chooses their permanent username and password.',
                ),
                const SizedBox(height: 18),
                TextField(
                  key: const Key('guardian-access-email'),
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email address (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone number *',
                  ),
                ),
                const SizedBox(height: 12),
                _GuardianBirthDateField(
                  key: const Key('guardian-access-dob'),
                  draft: dob,
                  optional: true,
                  errorText: dobError,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('enable-guardian-login-confirm'),
              onPressed: () {
                final error = dob.validationError(optional: true);
                if (error != null) {
                  setDialogState(() => dobError = error);
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Send invitation'),
            ),
          ],
        ),
      ),
    );
    if (submitted != true || !mounted) {
      emailController.dispose();
      phoneController.dispose();
      dob.dispose();
      return;
    }
    try {
      final result = await widget.admissionsApi.enableGuardianPortalAccess(
        customSchoolId: widget.customSchoolId,
        customGuardianId: guardian.customGuardianId,
        email: emailController.text,
        phoneNumber: phoneController.text,
        dateOfBirth: dob.payload(optional: true),
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            result.invitationDeliveryStatus == 'FAILED'
                ? 'Parent invitation delivery failed'
                : result.newlyCreated
                ? 'Parent invitation sent'
                : 'Parent access already enabled',
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(result.message),
                const SizedBox(height: 16),
                if (result.invitationDeliveryStatus != 'FAILED' &&
                    result.invitationMaskedPhone.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Sent to',
                    style: TextStyle(color: AppColors.muted),
                  ),
                  Text(
                    result.invitationMaskedPhone,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'The guardian—not the school—will decide whether to reuse a proven guardian account or create separate access.',
                  ),
                ],
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      _reload();
    } on AdmissionsApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      emailController.dispose();
      phoneController.dispose();
      dob.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F8F7),
      body: SafeArea(
        child: Column(
          children: [
            _AdmissionFlowTopBar(
              title: 'Guardian profile',
              subtitle: 'Guardian details, household children, and balances',
              onClose: () => Navigator.pop(context),
            ),
            Expanded(
              child: FutureBuilder<_GuardianDetailData>(
                future: _detailFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: _AdmissionsLoadingCard(),
                    );
                  }
                  if (snapshot.hasError || snapshot.data == null) {
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: _AdmissionsErrorCard(
                        message: snapshot.error.toString(),
                        onRetry: _reload,
                      ),
                    );
                  }
                  final data = snapshot.data!;
                  final guardian = data.guardian;
                  final householdId = guardian.householdId;
                  final delegated = SchoolAdminImpersonationScope.active(context);
                  return _GuardianDetailOverview(
                    data: data,
                    onViewAsParent: !delegated &&
                            !widget.inAssistedSession &&
                            guardian.isPrimary &&
                            householdId != null &&
                            guardian.rawJson['canViewAsParent'] == true
                        ? () => _viewParentPortal(householdId)
                        : null,
                    onEdit: guardian.rawJson['canEditProfile'] == true && !delegated
                        ? () => _editGuardian(data.guardian)
                        : null,
                    importedFamily: data.guardian.rawJson['importedFamily'] is Map<String, dynamic>
                        ? ImportedGuardianAccess(
                            api: widget.admissionsApi,
                            school: widget.customSchoolId,
                            family: data.guardian.rawJson['importedFamily'] as Map<String, dynamic>,
                            refresh: _reload,
                          )
                        : null,
                    reviewing: _reviewing,
                    onApprove: () =>
                        _decideGuardianReview(data.guardian, approve: true),
                    onReject: () =>
                        _decideGuardianReview(data.guardian, approve: false),
                    onOpenStudent: (student) =>
                        _openStudent(student, data.guardian),
                    onEnableParentAccess: () =>
                        _enableParentAccess(data.guardian),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuardianDetailData {
  const _GuardianDetailData({
    required this.guardian,
    required this.children,
    required this.balances,
  });

  final AdmissionGuardian guardian;
  final List<AdmissionStudent> children;
  final Map<String, FeeStudentFeeRow?> balances;
}

class _GuardianDetailOverview extends StatelessWidget {
  const _GuardianDetailOverview({
    required this.data,
    required this.importedFamily,
    required this.onViewAsParent,
    required this.onEdit,
    required this.onOpenStudent,
    required this.onEnableParentAccess,
    required this.onApprove,
    required this.onReject,
    required this.reviewing,
  });

  final _GuardianDetailData data;
  final Widget? importedFamily;
  final VoidCallback? onViewAsParent;
  final VoidCallback? onEdit;
  final ValueChanged<AdmissionStudent> onOpenStudent;
  final VoidCallback onEnableParentAccess;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final bool reviewing;

  @override
  Widget build(BuildContext context) {
    final guardian = data.guardian;
    final raw = guardian.rawJson;
    final contact =
        _admissionMap(raw['contactInfo']) ?? _admissionMap(raw['contact']);
    final address = _admissionMap(raw['address']);
    final proof =
        _admissionMap(raw['proofOfID']) ?? _admissionMap(raw['proofOfId']);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _GuardianProfileHeader(
                guardian: guardian,
                onEdit: onEdit,
                onViewAsParent: onViewAsParent,
              ),
              if (_isSubmittedAdmission(guardian.status) &&
                  !SchoolAdminImpersonationScope.active(context)) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: reviewing ? null : onReject,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.red,
                        ),
                        child: const Text('Reject guardian'),
                      ),
                      FilledButton.icon(
                        onPressed: reviewing ? null : onApprove,
                        icon: const Icon(Icons.check_rounded),
                        label: Text(
                          reviewing ? 'Saving decision…' : 'Approve guardian',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (importedFamily != null)
                importedFamily!
              else if (raw['importedGuardian'] != true)
                _GuardianPortalAccessCard(
                  approved: guardian.status.trim().toUpperCase() == 'APPROVED',
                  enabled:
                      raw['portalAccessEnabled'] == true || raw['userId'] != null,
                  onEnable: onEnableParentAccess,
                ),
              const SizedBox(height: 16),
              _GuardianDetailSection(
                title: 'Personal information',
                icon: Icons.person_outline_rounded,
                fields: [
                  ('Title', _guardianValue(raw['title'])),
                  ('Full name', guardian.displayName),
                  ('Gender', _guardianNamedValue(raw['gender'])),
                  (
                    'Date of birth',
                    guardianBirthDateLabel(
                      _admissionDate(raw['dob'] ?? raw['dateOfBirth']),
                    ),
                  ),
                  ('Relationship', _guardianValue(guardian.relationship)),
                  ('Nationality', _guardianListValue(raw['nationality'])),
                  ('Religion', _guardianNamedValue(raw['religion'])),
                  ('Languages', _guardianListValue(raw['languageSpoken'])),
                ],
              ),
              const SizedBox(height: 16),
              _GuardianDetailSection(
                title: 'Contact information',
                icon: Icons.contact_phone_outlined,
                fields: [
                  (
                    'Phone numbers',
                    _guardianPhoneValue(contact, fallback: guardian.phone),
                  ),
                  ('Work phone', _guardianValue(contact?['workPhoneNumber'])),
                  ('Email addresses', _guardianEmailValue(contact, guardian)),
                  ('Social media', _guardianSocialValue(contact, raw)),
                ],
              ),
              const SizedBox(height: 16),
              _GuardianDetailSection(
                title: 'Address',
                icon: Icons.location_on_outlined,
                fields: [
                  ('House number', _guardianValue(address?['houseNumber'])),
                  ('Street', _guardianValue(address?['streetName'])),
                  (
                    'City',
                    _guardianNamedValue(
                      address?['city'] ?? address?['cityName'],
                    ),
                  ),
                  ('District', _guardianNamedValue(address?['district'])),
                  ('Region', _guardianNamedValue(address?['region'])),
                  ('Country', _guardianNamedValue(address?['country'])),
                  (
                    'Ghana Post address',
                    _guardianValue(address?['ghanaPostAddress']),
                  ),
                  (
                    'Additional directions',
                    _guardianValue(address?['additionalDirection']),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _GuardianDetailSection(
                title: 'Identification',
                icon: Icons.badge_outlined,
                fields: [
                  if (proof == null) ('ID status', 'Not provided · optional'),
                  (
                    'ID type',
                    _guardianNamedValue(
                      proof?['proofOfIDType'] ?? proof?['proofOfIdType'],
                    ),
                  ),
                  ('ID number', _guardianValue(proof?['idNumber'])),
                  ('Issue date', _guardianDate(proof?['issueDate'])),
                  ('Expiry date', _guardianDate(proof?['expirationDate'])),
                  ('Country of issue', _guardianNamedValue(proof?['country'])),
                  ('City of issue', _guardianNamedValue(proof?['city'])),
                ],
              ),
              const SizedBox(height: 16),
              _GuardianDetailSection(
                title: 'Work and skills',
                icon: Icons.work_outline_rounded,
                fields: [
                  (
                    'Occupations',
                    _guardianListValue(raw['occupation'] ?? raw['occupations']),
                  ),
                  ('Skills', _guardianListValue(raw['skills'])),
                ],
              ),
              const SizedBox(height: 16),
              _GuardianChildrenCard(
                children: data.children,
                balances: data.balances,
                onOpenStudent: onOpenStudent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GuardianPortalAccessCard extends StatelessWidget {
  const _GuardianPortalAccessCard({
    required this.approved,
    required this.enabled,
    required this.onEnable,
  });
  final bool approved;
  final bool enabled;
  final VoidCallback onEnable;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.greenSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              enabled
                  ? Icons.verified_user_outlined
                  : Icons.phone_android_outlined,
              color: AppColors.green,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  enabled
                      ? 'Parent portal access is enabled'
                      : 'Parent portal access',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                Text(
                  !approved && !enabled
                      ? 'Approve this guardian before enabling portal access.'
                      : enabled
                      ? 'They can see household children, fees, attendance and published report cards.'
                      : 'Send an invitation to set up a parent login.',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (!SchoolAdminImpersonationScope.active(context))
            OutlinedButton.icon(
              key: const Key('enable-guardian-login'),
              onPressed: approved || enabled ? onEnable : null,
              icon: Icon(
                enabled ? Icons.manage_accounts_outlined : Icons.add_rounded,
              ),
              label: Text(enabled ? 'View login' : 'Enable login'),
            ),
        ],
      ),
    ),
  );
}

class _GuardianProfileHeader extends StatelessWidget {
  const _GuardianProfileHeader({
    required this.guardian,
    required this.onEdit,
    required this.onViewAsParent,
  });
  final VoidCallback? onViewAsParent;
  final VoidCallback? onEdit;
  final AdmissionGuardian guardian;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Wrap(
          spacing: 18,
          runSpacing: 14,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ProfilePortrait(
              kind: 'GUARDIAN',
              id: guardian.customGuardianId,
              name: guardian.displayName,
              edit: true,
              size: 68,
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: AppColors.greenSoft,
                  borderRadius: BorderRadius.circular(18),
                ),
                alignment: Alignment.center,
                child: Text(
                  _initialsForText(guardian.displayName),
                  style: const TextStyle(
                    color: AppColors.green,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 260),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    guardian.displayName,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    displayPublicIds(
                      [
                        guardian.customGuardianId,
                        if (guardian.relationship.isNotEmpty)
                          guardian.relationship,
                      ].join(' · '),
                    ),
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ),
            PhotoHistoryButton(kind: 'GUARDIAN', id: guardian.customGuardianId),
            if (guardian.isPrimary)
              const _StatusPill(
                label: 'Primary guardian',
                color: AppColors.green,
              ),
            _StatusPill(
              label: _guardianStatusLabel(guardian.status),
              color: _guardianStatusColor(guardian.status),
            ),
            if (onEdit != null)
              FilledButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit guardian'),
              ),
            if (onViewAsParent != null)
              OutlinedButton.icon(
                onPressed: onViewAsParent,
                icon: const Icon(Icons.visibility_outlined, size: 18),
                label: const Text('View as parent'),
              ),
          ],
        ),
      ),
    );
  }
}

class _GuardianDetailSection extends StatelessWidget {
  const _GuardianDetailSection({
    required this.title,
    required this.icon,
    required this.fields,
  });

  final String title;
  final IconData icon;
  final List<(String, String)> fields;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: AppColors.green, size: 20),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 900
                    ? 3
                    : constraints.maxWidth >= 560
                    ? 2
                    : 1;
                const gap = 12.0;
                final width =
                    (constraints.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: fields
                      .map(
                        (field) => SizedBox(
                          width: width,
                          child: _StudentProfileValueCard(
                            label: field.$1,
                            value: field.$2,
                          ),
                        ),
                      )
                      .toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _GuardianChildrenCard extends StatelessWidget {
  const _GuardianChildrenCard({
    required this.children,
    required this.balances,
    required this.onOpenStudent,
  });

  final List<AdmissionStudent> children;
  final Map<String, FeeStudentFeeRow?> balances;
  final ValueChanged<AdmissionStudent> onOpenStudent;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                const Icon(
                  Icons.family_restroom_rounded,
                  color: AppColors.blue,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Children in this household',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                ),
                _MiniBadge(
                  label:
                      '${children.length} ${children.length == 1 ? 'child' : 'children'}',
                  color: AppColors.blue,
                  filled: false,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (children.isEmpty)
            const _HouseholdEmptySection(
              icon: Icons.child_care_rounded,
              title: 'No children linked yet',
              subtitle:
                  'Students added to this household will appear in this table.',
            )
          else
            ...children.map(
              (student) => _GuardianChildRow(
                student: student,
                fee: balances[student.customStudentId],
                onOpen: () => onOpenStudent(student),
              ),
            ),
        ],
      ),
    );
  }
}

class _GuardianChildRow extends StatelessWidget {
  const _GuardianChildRow({
    required this.student,
    required this.fee,
    required this.onOpen,
  });

  final AdmissionStudent student;
  final FeeStudentFeeRow? fee;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final className = student.gradeLevel.isEmpty
        ? 'Class pending'
        : student.gradeLevel;
    final balance = fee == null
        ? 'Balance unavailable'
        : _guardianMoney(fee!.balance);
    final balanceCaption = fee == null
        ? 'No fee record returned'
        : fee!.paymentStatus.isEmpty
        ? 'Current term balance'
        : _titleCase(fee!.paymentStatus);

    return InkWell(
      onTap: onOpen,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 720;
          final identity = Row(
            children: [
              ProfilePortrait(
                kind: 'STUDENT',
                id: student.customStudentId,
                child: _InitialAvatar(name: student.displayName),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _TwoLine(student.displayName, student.customStudentId),
              ),
            ],
          );
          if (compact) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  identity,
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 24,
                    runSpacing: 10,
                    children: [
                      _TwoLine(className, _studentStatusLabel(student.status)),
                      _TwoLine(balance, balanceCaption),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: onOpen,
                      icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                      label: const Text('View student'),
                    ),
                  ),
                ],
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              children: [
                Expanded(flex: 3, child: identity),
                Expanded(
                  flex: 2,
                  child: _TwoLine(
                    className,
                    _studentStatusLabel(student.status),
                  ),
                ),
                Expanded(flex: 2, child: _TwoLine(balance, balanceCaption)),
                const SizedBox(width: 12),
                TextButton.icon(
                  onPressed: onOpen,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                  label: const Text('View student'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

String _guardianValue(Object? value) {
  final text = _admissionText(value);
  return text.isEmpty ? 'Not provided' : text;
}

String _guardianNamedValue(Object? value) {
  final map = _admissionMap(value);
  return _guardianValue(
    map?['name'] ??
        map?['countryName'] ??
        map?['religionName'] ??
        map?['typeName'] ??
        value,
  );
}

String _guardianDate(Object? value) {
  final date = _admissionDate(value);
  return date.isEmpty ? 'Not provided' : _formatDateText(date);
}

String _guardianListValue(Object? value) {
  final values = _admissionList(value)
      .map((item) {
        final map = _admissionMap(item);
        return _admissionText(
          map?['name'] ??
              map?['countryName'] ??
              map?['religionName'] ??
              map?['occupationName'] ??
              map?['skillName'] ??
              item,
        );
      })
      .where((item) => item.isNotEmpty)
      .toList();
  return values.isEmpty ? 'Not provided' : values.join(', ');
}

String _guardianPhoneValue(
  Map<String, dynamic>? contact, {
  required String fallback,
}) {
  final phones = _admissionList(
    contact?['personalPhoneNumber'] ?? contact?['personalPhoneNumbers'],
  ).map(_admissionText).where((item) => item.isNotEmpty).toList();
  final networks = _admissionList(
    contact?['phoneNetworks'],
  ).map(_admissionText).toList();
  final values = <String>[];
  for (var index = 0; index < phones.length; index++) {
    final network = index < networks.length ? networks[index] : '';
    values.add(network.isEmpty ? phones[index] : '${phones[index]} ($network)');
  }
  if (values.isEmpty && fallback.trim().isNotEmpty) values.add(fallback.trim());
  return values.isEmpty ? 'Not provided' : values.join(', ');
}

String _guardianEmailValue(
  Map<String, dynamic>? contact,
  AdmissionGuardian guardian,
) {
  final values = _admissionList(
    contact?['emails'],
  ).map(_admissionText).where((item) => item.isNotEmpty).toList();
  final single = _admissionText(contact?['email'] ?? guardian.email);
  if (values.isEmpty && single.isNotEmpty) values.add(single);
  return values.isEmpty ? 'Not provided' : values.join(', ');
}

String _guardianSocialValue(
  Map<String, dynamic>? contact,
  Map<String, dynamic> raw,
) {
  final socials = _admissionList(
    contact?['socialMediaAccount'] ??
        contact?['socialMediaAccounts'] ??
        raw['socialMediaAccount'] ??
        raw['socialMediaAccounts'],
  );
  final values = socials
      .map((item) {
        final map = _admissionMap(item);
        final platform = _guardianNamedValue(map?['platform']);
        final platformId = _admissionText(map?['socialMediaPlatformId']);
        final label = platform == 'Not provided'
            ? (platformId.isEmpty ? 'Social media' : 'Platform $platformId')
            : platform;
        final handle = _admissionText(map?['url'] ?? map?['handle']);
        return handle.isEmpty ? label : '$label: $handle';
      })
      .where((item) => item.isNotEmpty)
      .toList();
  return values.isEmpty ? 'Not provided' : values.join(', ');
}

String _guardianMoney(double amount) {
  final value = amount == amount.roundToDouble()
      ? amount.toStringAsFixed(0)
      : amount.toStringAsFixed(2);
  return 'GH₵ $value';
}

class _StudentProfileScreen extends StatefulWidget {
  const _StudentProfileScreen({
    required this.application,
    required this.customSchoolId,
    required this.api,
  });

  final _StudentApplication application;
  final String customSchoolId;
  final AdmissionsApiClient api;

  @override
  State<_StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends State<_StudentProfileScreen> {
  late Future<_LiveStudentProfileData> _studentFuture;
  late final ApiStudentsRepository _studentsRepository;

  @override
  void initState() {
    super.initState();
    final session = AuthSession.fromJson({'accessToken': widget.api.accessToken});
    _studentsRepository = ApiStudentsRepository(
      customSchoolId: widget.customSchoolId,
      viewerRole:
          session.effectiveRoles.where(canAccessPaymentsForRole).firstOrNull ??
          session.role,
      accessToken: widget.api.accessToken,
      onRefreshAccessToken: widget.api.onRefreshAccessToken,
    );
    _studentFuture = _loadStudent();
  }

  Future<_LiveStudentProfileData> _loadStudent() async {
    final student = await widget.api.getStudentDetails(
      customSchoolId: widget.customSchoolId,
      customStudentId: widget.application.studentId,
    );
    final householdId = student.householdId ?? widget.application.householdId;
    final results = await Future.wait([
      widget.api.getCurrentTerm(widget.customSchoolId),
      if (householdId != null)
        widget.api.getGuardians(
          customSchoolId: widget.customSchoolId,
          householdId: householdId,
        )
      else
        Future.value(const <AdmissionGuardian>[]),
      if (householdId != null)
        widget.api.getStudents(
          customSchoolId: widget.customSchoolId,
          householdId: householdId,
        )
      else
        Future.value(const <AdmissionStudent>[]),
      _studentsRepository.getStudent(student.customStudentId),
    ]);
    final term = results[0] as AdmissionTermContext;
    final guardians = results[1] as List<AdmissionGuardian>;
    final householdStudents = results[2] as List<AdmissionStudent>;
    final enrolledStudent = results[3] as EnrolledStudent;
    return _LiveStudentProfileData(
      student: enrolledStudent,
      admissionStudent: student,
      guardians: guardians,
      householdStudents: householdStudents,
      term: term,
    );
  }

  void _reloadStudent() {
    final nextStudent = _loadStudent();
    setState(() {
      _studentFuture = nextStudent;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F8F7),
      body: SafeArea(
        child: FutureBuilder<_LiveStudentProfileData>(
          future: _studentFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: _AdmissionsLoadingCard(),
              );
            }
            if (snapshot.hasError || snapshot.data == null) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: _AdmissionsErrorCard(
                  message: snapshot.error.toString(),
                  onRetry: _reloadStudent,
                ),
              );
            }
            final data = snapshot.data!;
            final householdId =
                data.student.householdRecordId ??
                widget.application.householdId;
            final status = data.admissionStudent.status.trim().toUpperCase();
            final canCollectFees =
                const {'APPROVED', 'ACTIVE'}.contains(status) &&
                canCollectFeesForRole(_studentsRepository.viewerRole);
            return StudentProfileView(
              student: data.student,
              viewerRole: _studentsRepository.viewerRole,
              admissionsApi: widget.api,
              customSchoolId: widget.customSchoolId,
              term: data.term.term,
              academicYear: data.term.academicYear,
              onBack: () => Navigator.pop(context),
              onOpenStudent: (studentId) =>
                  _openHouseholdStudent(data, studentId),
              onOpenHousehold: () => _openStudentHousehold(data),
              onCollectPayment: householdId != null && canCollectFees
                  ? (context, student) => showHouseholdFeeCollection(
                      context: context,
                      api: FeeApiClient(
                        accessToken: widget.api.accessToken,
                        onRefreshAccessToken: widget.api.onRefreshAccessToken,
                      ),
                      customSchoolId: widget.customSchoolId,
                      householdId: householdId,
                      studentId: student.id,
                    )
                  : null,
              repository: _studentsRepository,
            );
          },
        ),
      ),
    );
  }

  Future<void> _openHouseholdStudent(
    _LiveStudentProfileData data,
    String studentId,
  ) async {
    AdmissionStudent? target;
    for (final student in data.householdStudents) {
      if (student.customStudentId == studentId) {
        target = student;
        break;
      }
    }
    if (target == null || target.customStudentId == data.student.id) return;
    final guardian = data.guardians.isEmpty ? null : data.guardians.first;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _StudentProfileScreen(
          application: _studentApplicationFromAdmission(target!, guardian),
          customSchoolId: widget.customSchoolId,
          api: widget.api,
        ),
      ),
    );
  }

  Future<void> _openStudentHousehold(_LiveStudentProfileData data) async {
    final householdId = data.admissionStudent.householdId;
    if (householdId == null) return;
    final guardian = data.guardians.isEmpty ? null : data.guardians.first;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _HouseholdDashboardScreen(
          household: _HouseholdRecord(
            householdId: householdId,
            householdName: guardian == null
                ? 'Student household'
                : '${guardian.displayName} Household',
            primaryGuardian: guardian?.displayName ?? 'Guardian',
            phone: guardian?.phone ?? 'No phone yet',
            status: 'Active household',
            statusColor: AppColors.green,
            students: data.householdStudents.length,
            pendingGuardians: 0,
            started: _formatDateText(
              data.admissionStudent.rawJson['createdAt'],
            ),
          ),
          customSchoolId: widget.customSchoolId,
          api: widget.api,
        ),
      ),
    );
  }
}

class _LiveStudentProfileData {
  const _LiveStudentProfileData({
    required this.student,
    required this.admissionStudent,
    required this.guardians,
    required this.householdStudents,
    required this.term,
  });

  final EnrolledStudent student;
  final AdmissionStudent admissionStudent;
  final List<AdmissionGuardian> guardians;
  final List<AdmissionStudent> householdStudents;
  final AdmissionTermContext term;
}

_StudentApplication _studentApplicationFromAdmission(
  AdmissionStudent student,
  AdmissionGuardian? guardian, {
  int? householdId,
  DateTime? appliedAt,
  DateTime? submittedAt,
}) {
  return _StudentApplication(
    id: _admissionInt(student.rawJson['id']),
    householdId: student.householdId ?? householdId,
    admissionId: student.admissionId,
    studentName: student.displayName,
    studentId: student.customStudentId,
    guardianName: guardian?.displayName ?? 'Guardian details pending',
    guardianPhone: guardian?.phone ?? '',
    applyingFor: student.classAndSectionLabel,
    type: 'Student',
    appliedAt: appliedAt ?? _studentAppliedAt(student) ?? submittedAt,
    submittedAt: submittedAt,
    rawStatus: student.status,
    status: _studentStatusFromApi(student.status),
  );
}

DateTime? _studentAppliedAt(AdmissionStudent student) =>
    _parseBackendDate(student.rawJson['appliedDate']) ??
    _parseBackendDate(student.rawJson['createdAt']);

class _StudentProfileValueCard extends StatelessWidget {
  const _StudentProfileValueCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label.toUpperCase(),
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: .7,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              displayPublicIds(value),
              style: const TextStyle(
                color: AppColors.text,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HouseholdRow extends StatelessWidget {
  const _HouseholdRow({
    required this.household,
    required this.customSchoolId,
    required this.api,
    this.viewerRole,
    required this.onChanged,
    this.searchQuery = '',
  });

  final _HouseholdRecord household;
  final String customSchoolId;
  final AdmissionsApiClient api;
  final String? viewerRole;
  final VoidCallback onChanged;
  final String searchQuery;

  @override
  Widget build(BuildContext context) {
    final match = household.directoryHousehold?.contactFor(searchQuery);
    final pending =
        household.directoryHousehold?.pendingReviewCount ??
        household.pendingGuardians;
    return InkWell(
      onTap: () async {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                _directoryDestination(household, customSchoolId, api, viewerRole: viewerRole),
          ),
        );
        onChanged();
      },
      child: _ResponsiveRow(
        leadingTitle: household.householdName,
        leadingSubtitle: household.householdId == null
            ? household.phone
            : '${household.displayReference} · ${household.phone}',
        leadingBadge: pending > 0
            ? _StatusPill(
                label: _pendingReviewLabel(pending),
                color: AppColors.blue,
              )
            : null,
        cells: [
          Text(
            displayPublicIds(
              match != null &&
                      match.id != household.directoryHousehold?.primary.id
                  ? '${household.primaryGuardian}\nMatched: ${match.name}'
                  : household.primaryGuardian,
            ),
          ),
          Text('${household.students}'),
          Text('$pending'),
          Text(household.started),
          Align(
            alignment: Alignment.centerLeft,
            child: _StatusPill(
              label: household.status,
              color: household.statusColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _ResponsiveRow extends StatelessWidget {
  const _ResponsiveRow({
    required this.leadingTitle,
    required this.leadingSubtitle,
    required this.cells,
    this.leadingBadge,
  });

  final String leadingTitle;
  final String leadingSubtitle;
  final List<Widget> cells;
  final Widget? leadingBadge;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        final leading = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TwoLine(leadingTitle, leadingSubtitle),
            if (leadingBadge != null) ...[
              const SizedBox(height: 5),
              leadingBadge!,
            ],
          ],
        );
        if (compact) {
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                leading,
                const SizedBox(height: 12),
                Wrap(spacing: 18, runSpacing: 10, children: cells),
              ],
            ),
          );
        }
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              Expanded(child: leading),
              ...cells.map((cell) => Expanded(child: cell)),
            ],
          ),
        );
      },
    );
  }
}

class _TwoLine extends StatelessWidget {
  const _TwoLine(this.title, this.subtitle);
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppColors.text,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(color: AppColors.muted, fontSize: 12),
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
      ),
    );
  }
}

enum _AdmissionStartMode { newHousehold, existingHousehold }

enum _AdmissionFlowKind { primaryGuardian, additionalGuardian, student }

class _StartAdmissionDialog extends StatefulWidget {
  const _StartAdmissionDialog();

  @override
  State<_StartAdmissionDialog> createState() => _StartAdmissionDialogState();
}

class _StartAdmissionDialogState extends State<_StartAdmissionDialog> {
  _AdmissionStartMode? _selected;
  bool _showHelp = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      title: const Text('Start admission'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Select one option'),
              const SizedBox(height: 8),
              for (final (mode, label) in const [
                (_AdmissionStartMode.newHousehold, 'New household'),
                (_AdmissionStartMode.existingHousehold, 'Existing household'),
              ])
                RadioListTile<_AdmissionStartMode>(
                  title: Text(label),
                  value: mode,
                  groupValue: _selected,
                  onChanged: (value) => setState(() => _selected = value),
                  contentPadding: EdgeInsets.zero,
                ),
              TextButton.icon(
                onPressed: () => setState(() => _showHelp = !_showHelp),
                icon: const Icon(Icons.info_outline_rounded, size: 18),
                label: Text(_showHelp ? 'Hide info' : 'More info'),
              ),
              if (_showHelp)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    '• New household: Add the guardian first, then add the student.\n'
                    '• Existing household: Find the household, then add the student.',
                    style: TextStyle(color: AppColors.muted, height: 1.5),
                  ),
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
          onPressed: _selected == null
              ? null
              : () => Navigator.pop(context, _selected),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}

class _HouseholdPickerScreen extends StatefulWidget {
  const _HouseholdPickerScreen({
    required this.customSchoolId,
    required this.api,
  });

  final String customSchoolId;
  final AdmissionsApiClient api;

  @override
  State<_HouseholdPickerScreen> createState() => _HouseholdPickerScreenState();
}

class _HouseholdPickerScreenState extends State<_HouseholdPickerScreen> {
  late Future<SchoolGuardianDirectory> _directoryFuture;
  @override
  void initState() {
    super.initState();
    _directoryFuture = widget.api.getGuardianDirectory(widget.customSchoolId);
  }

  void _reloadHouseholds() => setState(() {
    _directoryFuture = widget.api.getGuardianDirectory(widget.customSchoolId);
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 600;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  compact ? 16 : 24,
                  compact ? 14 : 32,
                  compact ? 16 : 24,
                  16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Back to admissions'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Select household',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: AppColors.navy,
                            fontSize: compact ? 24 : 30,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    SizedBox(height: compact ? 14 : 20),
                    Expanded(
                      child: FutureBuilder<SchoolGuardianDirectory>(
                        future: _directoryFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState !=
                              ConnectionState.done) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (snapshot.hasError) {
                            return _AdmissionsErrorCard(
                              message: snapshot.error.toString(),
                              onRetry: _reloadHouseholds,
                            );
                          }
                          return GuardianDirectorySearch(
                            directory: snapshot.data!,
                            onSelected: (household) =>
                                Navigator.of(context).pushReplacement(
                                  MaterialPageRoute<void>(
                                    builder: (_) => _directoryDestination(
                                      _householdFromDirectory(household),
                                      widget.customSchoolId,
                                      widget.api,
                                    ),
                                  ),
                                ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _HouseholdDashboardScreen extends StatefulWidget {
  const _HouseholdDashboardScreen({
    required this.household,
    required this.customSchoolId,
    required this.api,
    this.viewerRole,
    this.fromProfiles = false,
  });

  final bool fromProfiles;

  final _HouseholdRecord household;
  final String customSchoolId;
  final AdmissionsApiClient api;
  final String? viewerRole;

  @override
  State<_HouseholdDashboardScreen> createState() =>
      _HouseholdDashboardScreenState();
}

class _HouseholdDashboardScreenState extends State<_HouseholdDashboardScreen> {
  late Future<_HouseholdDashboardData> _dashboardFuture;
  late final FeeApiClient _feeApi;
  late _HouseholdRecord _household;
  String? _primaryGuardianKey;
  String? _settingPrimaryGuardianKey;
  bool _deletingHousehold = false;
  int _dashboardLoadGeneration = 0;
  bool _assisting = false;
  bool _endingSession = false;
  bool _openingEditor = false;
  String _channel = 'PHONE';
  HouseholdProfiles? _profiles;

  Future<void> _loadProfiles(int id, int generation) async {
    if (!widget.fromProfiles && !_canAssist(widget.viewerRole)) return;
    try {
      final response = await widget.api.registerRequest(
        widget.customSchoolId,
        'households/$id/profiles',
      );
      if (mounted && generation == _dashboardLoadGeneration) {
        if (response['summary'] == null &&
            (_assisting || widget.fromProfiles)) {
          throw const AdmissionsApiException(
            'This household is no longer available for assistance.',
          );
        }
        _profiles = response['summary'] == null
            ? null
            : HouseholdProfiles(response);
      }
    } on AdmissionsApiException {
      if (widget.fromProfiles || _assisting) rethrow;
      // A draft household may have no approved guardian yet.
      if (generation == _dashboardLoadGeneration) _profiles = null;
    }
  }

  Future<void> _editStudent(AdmissionStudent student) async {
    if (_openingEditor) return;
    _openingEditor = true;
    try {
      await showStudentRecordEditor(
        context: context,
        api: widget.api,
        school: widget.customSchoolId,
        studentId: student.customStudentId,
        activeHouseholdId: _household.householdId,
      );
    } on AdmissionsApiException catch (error) {
      if (mounted) _showHouseholdMessage(error.message);
    } finally {
      _openingEditor = false;
    }
    if (mounted) _reloadDashboard();
  }

  Future<void> _showFamilyQueries() async {
    await showFamilyQueries(
      context,
      widget.api,
      widget.customSchoolId,
      _profiles!.summary['id'],
    );
    if (mounted) _reloadDashboard();
  }

  Future<void> _endSession() async {
    final profiles = _profiles;
    if (_endingSession) return;
    if (profiles == null) {
      Navigator.pop(context);
      return;
    }
    _endingSession = true;
    try {
      final ended = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => EndAssistanceDialog(
          family: profiles.summary,
          channel: _channel,
          onEnd: (confirm) async {
            try {
              await widget.api.registerRequest(
                widget.customSchoolId,
                'households/${_household.householdId}/end-assistance',
                method: 'POST',
                body: {
                  'guardianId': profiles.summary['id'],
                  'channel': _channel,
                  'confirm': confirm,
                  if (confirm)
                    'studentIds': [
                      for (final member in profiles.members.values)
                        if (member['student'] == true) member['id'],
                    ],
                },
              );
            } catch (_) {
              if (confirm) rethrow;
              // Leaving without confirmation must still work when offline.
              if (mounted) {
                _showHouseholdMessage('Session ended. Could not record it in the activity log.');
              }
            }
          },
        ),
      );
      if (mounted && ended == true) Navigator.pop(context);
    } finally {
      _endingSession = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _feeApi = FeeApiClient(
      accessToken: widget.api.accessToken,
      onRefreshAccessToken: widget.api.onRefreshAccessToken,
    );
    _household = widget.household;
    _dashboardFuture = _loadDashboard();
  }

  Future<_HouseholdDashboardData> _loadDashboard() async {
    final generation = ++_dashboardLoadGeneration;
    final householdId = _household.householdId;
    if (householdId == null) {
      return const _HouseholdDashboardData(
        guardians: [],
        students: [],
        feeAccounts: {},
        financeAvailable: true,
      );
    }
    final results = await Future.wait([
      widget.api.getHouseholdGuardianSummaries(
        customSchoolId: widget.customSchoolId,
        householdId: householdId,
      ),
      widget.api.getStudents(
        customSchoolId: widget.customSchoolId,
        householdId: householdId,
      ),
      _loadProfiles(householdId, generation),
    ]);
    final guardians = results[0] as List<AdmissionGuardian>;
    final studentSummaries = results[1] as List<AdmissionStudent>;
    final students = await Future.wait(
      studentSummaries.map(
        (student) => widget.api.getStudentDetails(
          customSchoolId: widget.customSchoolId,
          customStudentId: student.customStudentId,
        ),
      ),
    );
    if (guardians.isNotEmpty &&
        generation == _dashboardLoadGeneration &&
        mounted) {
      final primary = guardians.firstWhere(
        (guardian) => guardian.isPrimary,
        orElse: () => guardians.first,
      );
      final incompleteGuardians = guardians.where((guardian) {
        return _isIncompleteGuardian(guardian.status);
      }).length;
      final pendingGuardians = guardians.where((guardian) {
        return _isSubmittedAdmission(guardian.status);
      }).length;
      final pendingStudents = students.any(
        (student) => _isSubmittedAdmission(student.status),
      );
      final pendingReview = pendingGuardians > 0 || pendingStudents;
      _household = _household.copyWith(
        householdName:
            _household.directoryHousehold?.name ??
            '${primary.displayName} Household',
        primaryGuardian: primary.displayName,
        phone: primary.phone.isEmpty ? 'No phone yet' : primary.phone,
        students: students.length,
        pendingGuardians: pendingGuardians,
        status: pendingReview
            ? 'Pending review'
            : incompleteGuardians > 0
            ? 'Guardian incomplete'
            : students.isEmpty
            ? 'Ready for student'
            : 'Active',
        statusColor: pendingReview
            ? AppColors.blue
            : incompleteGuardians > 0
            ? AppColors.amber
            : AppColors.green,
      );
    }
    final feeAccounts = <String, FeeStudentAccount>{};
    var financeAvailable = students.isEmpty;
    String? financeMessage;
    AdmissionTermContext? term;
    if (students.isNotEmpty) {
      try {
        term = await widget.api.getCurrentTerm(widget.customSchoolId);
        final termId = term.id;
        if (termId == null || termId <= 0) {
          financeMessage = 'The current academic term is not available.';
        } else {
          final entries = await Future.wait(
            students.map((student) async {
              try {
                final account = await _feeApi.getStudentFeeAccount(
                  customSchoolId: widget.customSchoolId,
                  customStudentId: student.customStudentId,
                  academicTermId: termId,
                );
                return MapEntry(student.customStudentId, account);
              } on FeeApiException {
                return null;
              }
            }),
          );
          for (final entry in entries) {
            if (entry != null) feeAccounts[entry.key] = entry.value;
          }
          financeAvailable = feeAccounts.length == students.length;
          if (!financeAvailable) {
            financeMessage =
                'Some student fee accounts are temporarily unavailable.';
          }
        }
      } on AdmissionsApiException catch (error) {
        financeMessage = error.message;
      } on FeeApiException catch (error) {
        financeMessage = error.message;
      }
    }
    return _HouseholdDashboardData(
      guardians: guardians,
      students: students,
      feeAccounts: feeAccounts,
      financeAvailable: financeAvailable,
      financeMessage: financeMessage,
      term: term,
    );
  }

  void _reloadDashboard() {
    final nextDashboard = _loadDashboard();
    setState(() {
      _dashboardFuture = nextDashboard;
    });
  }

  Future<void> _refreshVisibleHousehold() async {
    final previous = _dashboardFuture;
    final dashboard = await _loadDashboard();
    if (mounted &&
        _dashboardFuture == previous &&
        ModalRoute.of(context)?.isCurrent != false) {
      setState(() {
        _dashboardFuture = Future.value(dashboard);
      });
    }
  }

  Future<void> _openDrawer(
    _AdmissionFlowKind flow, {
    AdmissionGuardian? existingGuardian,
    AdmissionStudent? existingStudent,
    bool makePrimary = false,
  }) async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close admission form',
      barrierColor: Colors.black.withValues(alpha: 0.48),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Align(
          alignment: Alignment.centerRight,
          child: _AdmissionSideDrawer(
            flow: flow,
            householdName: _household.householdName,
            householdId: _household.householdId,
            customSchoolId: widget.customSchoolId,
            api: widget.api,
            existingGuardian: existingGuardian,
            makePrimary: makePrimary,
            existingStudent: existingStudent,
            onSaved: (savedHouseholdId) {
              if (_household.householdId == null && savedHouseholdId != null) {
                _household = _household.copyWith(
                  householdId: savedHouseholdId,
                  status: 'Ready for student',
                  statusColor: AppColors.green,
                );
              }
              final nextDashboard = _loadDashboard();
              setState(() {
                _dashboardFuture = nextDashboard;
              });
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    flow == _AdmissionFlowKind.student
                        ? 'Student application submitted for review.'
                        : const {
                            'APPROVED',
                            'ACTIVE',
                          }.contains(existingGuardian?.status.toUpperCase())
                        ? 'Guardian changes submitted for approval.'
                        : 'Guardian saved to this household.',
                  ),
                ),
              );
            },
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  }

  Future<void> _editGuardian(
    AdmissionGuardian guardian, {
    bool makePrimary = false,
  }) async {
    if (_openingEditor) return;
    _openingEditor = true;
    try {
      final details = await widget.api.getGuardianDetails(
        customSchoolId: widget.customSchoolId,
        customGuardianId: guardian.customGuardianId,
      );
      if (!mounted) return;
      if (_assisting &&
          (details.householdId != _household.householdId ||
              details.status.toUpperCase() != 'APPROVED')) {
        _reloadDashboard();
        _showHouseholdMessage(
          'This guardian is no longer available for assistance.',
        );
        return;
      }
      await _openDrawer(
        _AdmissionFlowKind.additionalGuardian,
        existingGuardian: details,
        makePrimary: makePrimary,
      );
    } on AdmissionsApiException catch (error) {
      if (!mounted) return;
      _showHouseholdMessage(error.message);
    } finally {
      _openingEditor = false;
    }
  }

  Future<void> _openGuardianProfile(AdmissionGuardian guardian) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _GuardianDetailScreen(
          guardian: guardian,
          inAssistedSession: _assisting,
          householdId: guardian.householdId ?? _household.householdId,
          customSchoolId: widget.customSchoolId,
          admissionsApi: widget.api,
          feeApi: FeeApiClient(
            accessToken: widget.api.accessToken,
            onRefreshAccessToken: widget.api.onRefreshAccessToken,
          ),
        ),
      ),
    );
    if (mounted) _reloadDashboard();
  }

  Future<void> _openStudentProfile(AdmissionStudent student) async {
    if (const {'WITHDRAWN', 'ALUMNI'}.contains(student.status.toUpperCase())) {
      final repository = ApiStudentsRepository(
        customSchoolId: widget.customSchoolId,
        accessToken: widget.api.accessToken,
        onRefreshAccessToken: widget.api.onRefreshAccessToken,
      );
      try {
        final record = await repository.getFormerStudent(
          student.customStudentId,
        );
        if (!mounted) return;
        final paid = await showFormerStudentProfile(
          context: context,
          repository: repository,
          student: record,
          onCollectPayment: (context, detail) => showHouseholdFeeCollection(
            context: context,
            api: _feeApi,
            customSchoolId: widget.customSchoolId,
            householdId: _household.householdId!,
            studentId: detail.id,
          ),
        );
        if (mounted && paid == true) _reloadDashboard();
      } on ApiStudentsException catch (error) {
        if (mounted) _showHouseholdMessage(error.message);
      }
      return;
    }
    if (student.status.toUpperCase() == 'DRAFT') {
      try {
        final details = await widget.api.getStudentDetails(
          customSchoolId: widget.customSchoolId,
          customStudentId: student.customStudentId,
        );
        if (!mounted) return;
        if (_isSubmittedAdmission(details.status)) {
          await openStudentAdmissionProfile(
            context: context,
            api: widget.api,
            school: widget.customSchoolId,
            studentId: student.customStudentId,
          );
        } else if (details.status.toUpperCase() == 'DRAFT') {
          if (details.rawJson['admissionReviewVersion'] == null) {
            await _openDrawer(
              _AdmissionFlowKind.student,
              existingStudent: details,
            );
          } else {
            await showStudentRecordEditor(
              context: context,
              api: widget.api,
              school: widget.customSchoolId,
              studentId: student.customStudentId,
              editApplication: true,
              resumeNavigation: _admissionMap(details.rawJson['navigation']),
            );
          }
        }
      } on AdmissionsApiException catch (error) {
        if (mounted) _showHouseholdMessage(error.message);
      }
      if (mounted) _reloadDashboard();
      return;
    }
    final application = _studentApplicationFromAdmission(
      student,
      AdmissionGuardian.fromJson({
        'firstName': _household.primaryGuardian,
        'phone': _household.phone,
      }),
      householdId: _household.householdId,
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            _isSubmittedAdmission(student.status) ||
                _studentStatusFromApi(student.status) ==
                    StudentApplicationStatus.rejected
            ? _ApplicantDetailScreen(
                application: application,
                customSchoolId: widget.customSchoolId,
                api: widget.api,
              )
            : _StudentProfileScreen(
                application: application,
                customSchoolId: widget.customSchoolId,
                api: widget.api,
              ),
      ),
    );
    if (mounted) _reloadDashboard();
  }

  Future<void> _deleteGuardian(AdmissionGuardian guardian) async {
    final householdId = guardian.householdId ?? _household.householdId;
    if (householdId == null) {
      _showHouseholdMessage('This guardian has no household identifier.');
      return;
    }
    final confirmed = await _confirmMemberDeletion(
      title: 'Delete guardian?',
      message:
          'This will permanently remove ${guardian.displayName} from this household.',
      confirmLabel: 'Delete guardian',
    );
    if (!confirmed || !mounted) return;
    try {
      await widget.api.deleteGuardian(
        customSchoolId: widget.customSchoolId,
        customGuardianId: guardian.customGuardianId,
        householdId: householdId,
      );
      if (!mounted) return;
      _reloadDashboard();
      _showHouseholdMessage('Guardian deleted.');
    } on AdmissionsApiException catch (error) {
      if (!mounted) return;
      _showHouseholdMessage(error.message);
    }
  }

  Future<void> _deleteStudent(AdmissionStudent student) async {
    final householdId = student.householdId ?? _household.householdId;
    if (householdId == null) {
      _showHouseholdMessage('This student has no household identifier.');
      return;
    }
    final confirmed = await _confirmMemberDeletion(
      title: 'Delete student application?',
      message:
          'This will permanently remove ${student.displayName} and the related admission application.',
      confirmLabel: 'Delete student',
    );
    if (!confirmed || !mounted) return;
    try {
      await widget.api.deleteStudent(
        customSchoolId: widget.customSchoolId,
        householdId: householdId,
        customStudentId: student.customStudentId,
      );
      if (!mounted) return;
      _reloadDashboard();
      _showHouseholdMessage('Student application deleted.');
    } on AdmissionsApiException catch (error) {
      if (!mounted) return;
      _showHouseholdMessage(error.message);
    }
  }

  Future<void> _setPrimaryGuardian(AdmissionGuardian guardian) async {
    final guardianKey = _guardianKey(guardian);
    if (_settingPrimaryGuardianKey != null || guardianKey.isEmpty) return;
    if (const {'APPROVED', 'ACTIVE'}.contains(guardian.status.toUpperCase())) {
      await _editGuardian(guardian, makePrimary: true);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change primary guardian?'),
        content: Text(
          '${guardian.displayName} will replace ${_household.primaryGuardian} as the household’s primary contact. Other guardians and portal access stay unchanged. This change is audited and other administrators are notified.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Make primary guardian'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _settingPrimaryGuardianKey = guardianKey);
    try {
      final updated = await widget.api.setPrimaryGuardian(
        customSchoolId: widget.customSchoolId,
        customGuardianId: guardian.customGuardianId,
      );
      if (!mounted) return;
      setState(() {
        _primaryGuardianKey = guardianKey;
        _settingPrimaryGuardianKey = null;
      });
      _reloadDashboard();
      final guardianName = updated.displayName.trim().isEmpty
          ? guardian.displayName
          : updated.displayName;
      _showHouseholdMessage('$guardianName is now the primary guardian.');
    } on AdmissionsApiException catch (error) {
      if (!mounted) return;
      setState(() => _settingPrimaryGuardianKey = null);
      _showHouseholdMessage(error.message);
    }
  }

  Future<void> _deleteEmptyHousehold() async {
    final householdId = _household.householdId;
    if (householdId == null || _deletingHousehold) return;
    final confirmed = await _confirmMemberDeletion(
      title: 'Delete empty household?',
      message:
          'This will permanently delete this household record. Remove all guardians and students first.',
      confirmLabel: 'Delete household',
    );
    if (!confirmed || !mounted) return;
    setState(() => _deletingHousehold = true);
    try {
      await widget.api.deleteEmptyHousehold(
        customSchoolId: widget.customSchoolId,
        householdId: householdId,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on AdmissionsApiException catch (error) {
      if (!mounted) return;
      _showHouseholdMessage(error.message);
    } finally {
      if (mounted) setState(() => _deletingHousehold = false);
    }
  }

  Future<bool> _confirmMemberDeletion({
    required String title,
    required String message,
    required String confirmLabel,
    Color confirmColor = AppColors.red,
  }) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                style: FilledButton.styleFrom(backgroundColor: confirmColor),
                child: Text(confirmLabel),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _showHouseholdMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !_assisting,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _assisting) _endSession();
    },
    child: _buildDashboard(context),
  );

  Widget _buildDashboard(BuildContext context) {
    return ActiveViewRefresh(
      onRefresh: _refreshVisibleHousehold,
      enabled: !_assisting,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F8F7),
        body: SafeArea(
          child: Column(
            children: [
              _AdmissionFlowTopBar(
                title: 'Household dashboard',
                onClose: () => Navigator.maybePop(context),
              ),
              Expanded(
                child: FutureBuilder<_HouseholdDashboardData>(
                  future: _dashboardFuture,
                  builder: (context, snapshot) {
                    if (!snapshot.hasData && !snapshot.hasError) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: _AdmissionsLoadingCard(),
                      );
                    }
                    if (snapshot.hasError) {
                      return Padding(
                        padding: const EdgeInsets.all(24),
                        child: _AdmissionsErrorCard(
                          message: snapshot.error.toString(),
                          onRetry: _reloadDashboard,
                        ),
                      );
                    }
                    final dashboard =
                        snapshot.data ??
                        const _HouseholdDashboardData(
                          guardians: [],
                          students: [],
                          feeAccounts: {},
                          financeAvailable: false,
                          financeMessage: 'Household data is not available.',
                        );
                    return _HouseholdWorkspace(
                      profiles: _profiles,
                      assisting: _assisting,
                      onAssist: () => setState(() => _assisting = true),
                      onEndSession: _endSession,
                      channel: _channel,
                      onChannel: (value) => setState(() => _channel = value),
                      onEditStudent: _editStudent,
                      onFamilyQueries: _showFamilyQueries,
                      onWithdrawal:
                          canManageWithdrawals(widget.viewerRole) &&
                              _household.householdId != null &&
                              dashboard.students.any(
                                (s) => s.status.toUpperCase() == 'ACTIVE',
                              )
                          ? () async {
                              await showStudentWithdrawal(
                                context,
                                widget.api,
                                widget.customSchoolId,
                                householdId: _household.householdId,
                              );
                              if (mounted) _reloadDashboard();
                            }
                          : null,
                      household: _household,
                      dashboard: dashboard,
                      primaryGuardianKey: _primaryGuardianKey,
                      settingPrimaryGuardianKey: _settingPrimaryGuardianKey,
                      onSetPrimaryGuardian: (guardian) {
                        _setPrimaryGuardian(guardian);
                      },
                      onAddGuardian: () => _openDrawer(
                        dashboard.guardians.isEmpty
                            ? _AdmissionFlowKind.primaryGuardian
                            : _AdmissionFlowKind.additionalGuardian,
                      ),
                      onAddStudent: () =>
                          _openDrawer(_AdmissionFlowKind.student),
                      onOpenGuardian: _openGuardianProfile,
                      onOpenStudent: _openStudentProfile,
                      onEditGuardian: _editGuardian,
                      onDeleteGuardian: _deleteGuardian,
                      onDeleteStudent: _deleteStudent,
                      deletingHousehold: _deletingHousehold,
                      onDeleteEmptyHousehold: _deleteEmptyHousehold,
                      onReceivePayment: (student) async {
                        if (_household.householdId == null) return;
                        final saved = await showHouseholdFeeCollection(
                          context: context,
                          customSchoolId: widget.customSchoolId,
                          householdId: _household.householdId!,
                          studentId: student?.customStudentId,
                          api: _feeApi,
                        );
                        if (saved == true && mounted) _reloadDashboard();
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HouseholdWorkspace extends StatelessWidget {
  const _HouseholdWorkspace({
    required this.profiles,
    required this.assisting,
    required this.onAssist,
    required this.onEndSession,
    required this.channel,
    required this.onChannel,
    required this.onEditStudent,
    required this.onFamilyQueries,
    this.onWithdrawal,
    required this.household,
    required this.dashboard,
    required this.primaryGuardianKey,
    required this.settingPrimaryGuardianKey,
    required this.onSetPrimaryGuardian,
    required this.onAddGuardian,
    required this.onAddStudent,
    required this.onOpenGuardian,
    required this.onOpenStudent,
    required this.onEditGuardian,
    required this.onDeleteGuardian,
    required this.onDeleteStudent,
    required this.deletingHousehold,
    required this.onDeleteEmptyHousehold,
    required this.onReceivePayment,
  });

  final _HouseholdRecord household;
  final _HouseholdDashboardData dashboard;
  final HouseholdProfiles? profiles;
  final bool assisting;
  final VoidCallback onAssist;
  final VoidCallback onEndSession;
  final String channel;
  final ValueChanged<String> onChannel;
  final ValueChanged<AdmissionStudent> onEditStudent;
  final VoidCallback onFamilyQueries;
  final String? primaryGuardianKey;
  final String? settingPrimaryGuardianKey;
  final ValueChanged<AdmissionGuardian> onSetPrimaryGuardian;
  final VoidCallback onAddGuardian;
  final VoidCallback? onWithdrawal;
  final VoidCallback onAddStudent;
  final ValueChanged<AdmissionGuardian> onOpenGuardian;
  final ValueChanged<AdmissionStudent> onOpenStudent;
  final ValueChanged<AdmissionGuardian> onEditGuardian;
  final ValueChanged<AdmissionGuardian> onDeleteGuardian;
  final ValueChanged<AdmissionStudent> onDeleteStudent;
  final bool deletingHousehold;
  final VoidCallback onDeleteEmptyHousehold;
  final ValueChanged<AdmissionStudent?> onReceivePayment;

  List<AdmissionGuardian> get guardians => dashboard.guardians;
  List<AdmissionStudent> get students => dashboard.students
      .where(
        (student) => showInHousehold(
          student.status,
          dashboard.feeAccounts[student.customStudentId],
        ),
      )
      .toList();
  int get activeChildren =>
      students.where((s) => s.status.toUpperCase() == 'ACTIVE').length;
  bool get _hasGuardian => dashboard.guardians.isNotEmpty;
  bool get _hasStudent => dashboard.students.isNotEmpty;

  Widget _assistedRow(
    String id,
    String name,
    String subtitle,
    VoidCallback open,
  ) {
    final profile = profiles?.members[id];
    if (profile == null) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(name),
        subtitle: Text(subtitle),
        trailing: const Text(
          'Unavailable',
          style: TextStyle(color: AppColors.muted),
        ),
      );
    }
    final complete = profile['complete'] == true;
    return _HouseholdProfileRow(
      rowKey: ValueKey('assist-$id'),
      name: name,
      subtitle: subtitle,
      status: ProfileCompletion(complete),
      onOpen: open,
      actions: TextButton.icon(
        onPressed: open,
        icon: const Icon(Icons.edit_outlined, size: 17),
        label: Text(complete ? 'Edit profile' : 'Complete profile'),
      ),
    );
  }

  Widget? _completion(String id) {
    final profile = profiles?.members[id];
    return profile == null
        ? null
        : ProfileCompletion(profile['complete'] == true);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1080;
        final hasUnapprovedStudent = students.any(
          (student) =>
              student.status.toUpperCase() == 'DRAFT' ||
              _isSubmittedAdmission(student.status),
        );
        final pending = [
          ...guardians
              .where((guardian) => _isSubmittedAdmission(guardian.status))
              .map(
                (guardian) => (
                  name: guardian.displayName,
                  role: 'Guardian',
                  open: () => onOpenGuardian(guardian),
                ),
              ),
          ...students
              .where((student) => _isSubmittedAdmission(student.status))
              .map(
                (student) => (
                  name: student.displayName,
                  role: 'Student',
                  open: () => onOpenStudent(student),
                ),
              ),
        ];
        final main = Column(
          children: [
            _HouseholdProfileSection(
              title: 'Children',
              subtitle: profiles?.progress(true) ?? '$activeChildren active',
              count: students.length,
              child: students.isEmpty
                  ? _HouseholdEmptySection(
                      icon: Icons.child_care_rounded,
                      title: _hasGuardian
                          ? 'No children in this household'
                          : 'Add a guardian first',
                      subtitle: _hasGuardian
                          ? 'Add a child to begin their admission and school record.'
                          : 'A household needs a guardian before a child can be added.',
                    )
                  : Column(
                      children: students
                          .map(
                            (student) => assisting
                                ? _assistedRow(
                                    student.customStudentId,
                                    student.displayName,
                                    student.classAndSectionLabel,
                                    () => onEditStudent(student),
                                  )
                                : _HouseholdChildProfileRow(
                                    key: ValueKey(student.customStudentId),
                                    profileStatus: _completion(
                                      student.customStudentId,
                                    ),
                                    student: student,
                                    feeAccount: dashboard
                                        .feeAccounts[student.customStudentId],
                                    onOpen: () => onOpenStudent(student),
                                    onDelete: () => onDeleteStudent(student),
                                    onPayment: () => onReceivePayment(student),
                                  ),
                          )
                          .toList(),
                    ),
            ),
            const SizedBox(height: 16),
            _HouseholdProfileSection(
              title: 'Guardians',
              subtitle: profiles?.progress(false),
              count: guardians.length,
              child: guardians.isEmpty
                  ? const _HouseholdEmptySection(
                      icon: Icons.supervisor_account_rounded,
                      title: 'No guardian added yet',
                      subtitle: 'Add the primary contact for this household.',
                    )
                  : Column(
                      children: guardians.map((guardian) {
                        final isPrimary = primaryGuardianKey == null
                            ? guardian.isPrimary
                            : _guardianKey(guardian) == primaryGuardianKey;
                        if (assisting) {
                          return _assistedRow(
                            guardian.customGuardianId,
                            guardian.displayName,
                            isPrimary ? 'Primary guardian' : 'Guardian',
                            () => onEditGuardian(guardian),
                          );
                        }
                        return _HouseholdGuardianRow(
                          profileStatus: _completion(guardian.customGuardianId),
                          guardian: guardian,
                          isPrimary: isPrimary,
                          isSettingPrimary:
                              _guardianKey(guardian) ==
                              settingPrimaryGuardianKey,
                          onSetPrimary: () => onSetPrimaryGuardian(guardian),
                          onOpen: () => onOpenGuardian(guardian),
                          onEdit: () => onEditGuardian(guardian),
                          onDelete: () => onDeleteGuardian(guardian),
                        );
                      }).toList(),
                    ),
            ),
          ],
        );

        final contact = guardians
            .where((g) => g.customGuardianId == profiles?.summary['id'])
            .firstOrNull;
        final side = Column(
          children: [
            if (profiles != null && contact != null) ...[
              HouseholdPortalCard(
                family: profiles!.summary,
                onGuardian: () => onOpenGuardian(contact),
                onFollowUp: onFamilyQueries,
              ),
              const SizedBox(height: 16),
            ],
            if (!assisting) ...[
              _HouseholdAttentionCard(
                financeAvailable: dashboard.financeAvailable,
                financeMessage: dashboard.financeMessage,
                unassessedStudents: dashboard.unassessedStudents,
                pendingAdmissionFees: dashboard.pendingAdmissionFees,
                outstanding: dashboard.totalOutstanding,
                nextDueDate: dashboard.nextDueDate,
                hasStudents: _hasStudent,
                onPayment: () => onReceivePayment(null),
              ),
              const SizedBox(height: 16),
              _HouseholdRecentActivityCard(items: dashboard.recentActivity),
            ],
          ],
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          child: Column(
            children: [
              _HouseholdProfileHeader(
                assisting: assisting,
                onAssist: profiles == null ? null : onAssist,
                onEndSession: onEndSession,
                household: household,
                guardians: guardians.length,
                students: students.length,
                onAddGuardian: onAddGuardian,
                onAddStudent: _hasGuardian ? onAddStudent : null,
                onWithdrawal: onWithdrawal,
              ),
              const SizedBox(height: 12),
              if (assisting) ...[
                AssistanceBanner(
                  name: profiles!.summary['name'],
                  channel: channel,
                  onChanged: onChannel,
                ),
                const SizedBox(height: 12),
              ],
              if (!assisting && hasUnapprovedStudent) ...[
                const _LookupMessageBox(
                  icon: Icons.info_outline_rounded,
                  color: AppColors.amber,
                  message:
                      'Class fees are added to a student’s balance when their admission is approved.',
                ),
                const SizedBox(height: 16),
              ],
              if (!assisting &&
                  household.householdId != null &&
                  pending.isNotEmpty) ...[
                SizedBox(
                  width: double.infinity,
                  child: _SideCard(
                    title: _pendingReviewLabel(pending.length),
                    child: Column(
                      children: [
                        for (final person in pending)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(person.name),
                            subtitle: Text(person.role),
                            trailing: TextButton(
                              onPressed: person.open,
                              child: const Text('Review profile'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              _HouseholdSummaryStrip(
                guardians: guardians.length,
                students: students.length,
                primaryGuardian: household.primaryGuardian,
                financeAvailable: dashboard.financeAvailable,
                totalOutstanding: dashboard.totalOutstanding,
                unassessedStudents: dashboard.unassessedStudents,
                pendingAdmissionFees: dashboard.pendingAdmissionFees,
                latestPayment: dashboard.latestPayment,
              ),
              const SizedBox(height: 12),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 7, child: main),
                    const SizedBox(width: 16),
                    SizedBox(width: 320, child: side),
                  ],
                )
              else ...[
                main,
                const SizedBox(height: 16),
                side,
              ],
            ],
          ),
        );
      },
    );
  }
}

class _HouseholdProfileHeader extends StatelessWidget {
  const _HouseholdProfileHeader({
    required this.assisting,
    required this.onAssist,
    required this.onEndSession,
    this.onWithdrawal,
    required this.household,
    required this.guardians,
    required this.students,
    required this.onAddGuardian,
    required this.onAddStudent,
  });

  final _HouseholdRecord household;
  final int guardians;
  final int students;
  final bool assisting;
  final VoidCallback? onAssist;
  final VoidCallback onEndSession;
  final VoidCallback onAddGuardian;
  final VoidCallback? onAddStudent;
  final VoidCallback? onWithdrawal;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact =
                constraints.maxWidth <
                (onAssist != null && !assisting ? 1130 : 760);
            final identity = Row(
              children: [
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    color: AppColors.greenSoft,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _initialsForText(household.householdName),
                    style: const TextStyle(
                      color: AppColors.green,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            household.householdName,
                            style: const TextStyle(
                              color: AppColors.text,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          _StatusPill(
                            label: household.status,
                            color: household.statusColor,
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Text(
                        displayPublicIds(
                          'Household ${household.displayReference}  ·  Primary contact: ${household.primaryGuardian}',
                        ),
                        style: const TextStyle(color: AppColors.muted),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${household.phone}  ·  $guardians guardian${guardians == 1 ? '' : 's'}  ·  $students child${students == 1 ? '' : 'ren'}',
                        style: const TextStyle(
                          color: AppColors.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
            final actions = Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (assisting)
                  OutlinedButton.icon(
                    onPressed: onEndSession,
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('End session'),
                  )
                else if (!SchoolAdminImpersonationScope.active(context)) ...[
                  if (onWithdrawal != null)
                    OutlinedButton.icon(
                      onPressed: onWithdrawal,
                      icon: const Icon(Icons.group_remove_outlined, size: 18),
                      label: const Text('Withdraw all students'),
                    ),
                  OutlinedButton.icon(
                    onPressed: onAddGuardian,
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                    label: const Text('Add guardian'),
                  ),
                  FilledButton.icon(
                    onPressed: onAddStudent,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add child'),
                  ),
                  if (onAssist != null)
                    FilledButton.icon(
                      onPressed: onAssist,
                      icon: const Icon(
                        Icons.manage_accounts_outlined,
                        size: 18,
                      ),
                      label: const Text('Assist household'),
                    ),
                ],
              ],
            );
            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [identity, const SizedBox(height: 18), actions],
              );
            }
            return Row(
              children: [
                Expanded(child: identity),
                const SizedBox(width: 20),
                actions,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HouseholdSummaryStrip extends StatelessWidget {
  const _HouseholdSummaryStrip({
    required this.guardians,
    required this.students,
    required this.primaryGuardian,
    required this.financeAvailable,
    required this.totalOutstanding,
    required this.unassessedStudents,
    required this.pendingAdmissionFees,
    required this.latestPayment,
  });

  final int guardians;
  final int students;
  final String primaryGuardian;
  final bool financeAvailable;
  final double totalOutstanding;
  final int unassessedStudents;
  final int pendingAdmissionFees;
  final _HouseholdPaymentActivity? latestPayment;

  @override
  Widget build(BuildContext context) {
    final missingAssessments = unassessedStudents - pendingAdmissionFees;
    final unassessedSummary = [
      if (pendingAdmissionFees > 0)
        '$pendingAdmissionFees admission${pendingAdmissionFees == 1 ? '' : 's'} pending',
      if (missingAssessments > 0)
        '$missingAssessments child${missingAssessments == 1 ? '' : 'ren'} without assessed fees',
    ].join(' · ');
    final items = [
      _HouseholdSummaryItem(
        icon: Icons.child_care_rounded,
        iconColor: AppColors.blue,
        label: 'Children',
        value: '$students',
        supporting: students == 1 ? '1 school record' : 'School records',
      ),
      _HouseholdSummaryItem(
        icon: Icons.supervisor_account_rounded,
        iconColor: AppColors.green,
        label: 'Guardians',
        value: '$guardians',
        supporting: primaryGuardian,
      ),
      _HouseholdSummaryItem(
        icon: Icons.account_balance_wallet_outlined,
        iconColor: !financeAvailable
            ? AppColors.muted
            : totalOutstanding > 0
            ? AppColors.red
            : unassessedStudents > 0
            ? AppColors.amber
            : AppColors.green,
        label: 'Outstanding',
        value: financeAvailable
            ? students > 0 &&
                      unassessedStudents == students &&
                      totalOutstanding <= 0
                  ? (pendingAdmissionFees == students
                        ? 'Pending admission'
                        : 'Not assessed')
                  : _guardianMoney(totalOutstanding)
            : 'Unavailable',
        supporting: financeAvailable
            ? unassessedStudents > 0
                  ? unassessedSummary
                  : totalOutstanding > 0
                  ? 'Across $students child${students == 1 ? '' : 'ren'}'
                  : 'No outstanding balance'
            : 'Fee accounts could not be loaded',
      ),
      _HouseholdSummaryItem(
        icon: Icons.receipt_long_outlined,
        iconColor: AppColors.purple,
        label: 'Last payment',
        value: !financeAvailable
            ? 'Unavailable'
            : latestPayment == null
            ? 'No payments'
            : _guardianMoney(latestPayment!.payment.netAmount),
        supporting: !financeAvailable
            ? 'Payment history could not be loaded'
            : latestPayment == null
            ? 'No payment recorded this term'
            : [
                latestPayment!.studentName,
                if (latestPayment!.payment.paymentDate != null)
                  _formatDateText(
                    latestPayment!.payment.paymentDate!.toIso8601String(),
                  ),
              ].join(' · '),
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 920
            ? 4
            : constraints.maxWidth >= 560
            ? 2
            : 1;
        final spacing = 12.0;
        final width =
            (constraints.maxWidth - (spacing * (columns - 1))) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: items
              .map(
                (item) => SizedBox(
                  width: width,
                  child: _HouseholdSummaryCard(item: item),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _HouseholdSummaryItem {
  const _HouseholdSummaryItem({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.supporting,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final String supporting;
}

class _HouseholdSummaryCard extends StatelessWidget {
  const _HouseholdSummaryCard({required this.item});

  final _HouseholdSummaryItem item;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: item.iconColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(item.icon, color: item.iconColor, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.label.toUpperCase(),
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.value,
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    item.supporting,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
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

class _HouseholdProfileSection extends StatelessWidget {
  const _HouseholdProfileSection({
    required this.title,
    required this.subtitle,
    required this.count,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 4,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: AppColors.text,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    _CountPill(count: count),
                  ],
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: const TextStyle(color: AppColors.muted),
                  ),
              ],
            ),
            SizedBox(height: count == 0 ? 16 : 2),
            child,
          ],
        ),
      ),
    );
  }
}

/// The dashboard and staff assistance use the same member rows. Only the
/// actions change when the staff member starts or ends a session.
class _HouseholdProfileRow extends StatelessWidget {
  const _HouseholdProfileRow({
    this.photo,
    required this.rowKey,
    required this.name,
    required this.subtitle,
    required this.status,
    required this.actions,
    required this.onOpen,
    this.reference,
    this.details,
  });

  final Key rowKey;
  final Widget? photo;
  final String name, subtitle;
  final String? reference;
  final Widget? status, details;
  final Widget actions;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final labels = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          style: const TextStyle(
            color: AppColors.text,
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 2),
        DefaultTextStyle.merge(
          style: const TextStyle(color: AppColors.muted, fontSize: 13),
          child: Wrap(
            spacing: 10,
            runSpacing: 2,
            children: [
              if (subtitle.isNotEmpty) Text(subtitle),
              if (reference != null) Text(reference!),
            ],
          ),
        ),
      ],
    );
    final identity = photo == null
        ? labels
        : Row(
            children: [
              photo!,
              const SizedBox(width: 12),
              Expanded(child: labels),
            ],
          );
    return Column(
      children: [
        const Divider(height: 12),
        InkWell(
          key: rowKey,
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, box) {
                    if (box.maxWidth < 650) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          identity,
                          const SizedBox(height: 5),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 4,
                            children: [if (status != null) status!, actions],
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(flex: 4, child: identity),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: status ?? const SizedBox.shrink(),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 4,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: actions,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                if (details != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: details,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _HouseholdChildProfileRow extends StatefulWidget {
  const _HouseholdChildProfileRow({
    super.key,
    this.profileStatus,
    required this.student,
    required this.feeAccount,
    required this.onOpen,
    required this.onDelete,
    required this.onPayment,
  });

  final AdmissionStudent student;
  final Widget? profileStatus;
  final FeeStudentAccount? feeAccount;
  final VoidCallback onOpen;
  final VoidCallback onDelete;
  final VoidCallback onPayment;

  @override
  State<_HouseholdChildProfileRow> createState() =>
      _HouseholdChildProfileRowState();
}

class _HouseholdChildProfileRowState extends State<_HouseholdChildProfileRow> {
  bool expanded = false;
  AdmissionStudent get student => widget.student;
  FeeStudentAccount? get feeAccount => widget.feeAccount;
  Widget _feeDetails(bool pending) {
    const style = TextStyle(color: AppColors.muted, fontSize: 12);
    final account = feeAccount;
    if (account == null) {
      return const Text('Current-term fees could not be loaded.', style: style);
    }
    if (!householdHasAssessedFees(account)) {
      return Text(
        pending
            ? 'Fees will be assessed after admission approval.'
            : 'No fees assessed for this term.',
        style: style,
      );
    }
    final breakdown = householdFeeAdjustments(account);
    return Wrap(
      spacing: 10,
      runSpacing: 2,
      children: [
        Text('Assessed ${_guardianMoney(account.totalFees)}', style: style),
        if (breakdown.surcharge > 0)
          Text(
            'Surcharge ${_guardianMoney(breakdown.surcharge)}',
            style: style,
          ),
        if (breakdown.discount > 0)
          Text('Discount ${_guardianMoney(breakdown.discount)}', style: style),
        if (breakdown.waiver > 0)
          Text('Waiver ${_guardianMoney(breakdown.waiver)}', style: style),
        Text('Paid ${_guardianMoney(account.totalPaid)}', style: style),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = student.status.toUpperCase() == 'DRAFT';
    final pending = _isSubmittedAdmission(student.status);
    final rejected =
        student.status.toUpperCase() != 'WITHDRAWN' &&
        _studentStatusFromApi(student.status) ==
            StudentApplicationStatus.rejected;
    final feeState = householdFeeState(feeAccount);
    final accountColor = switch (feeState) {
      HouseholdFeeState.unavailable => AppColors.muted,
      HouseholdFeeState.notAssessed => AppColors.amber,
      HouseholdFeeState.due => AppColors.red,
      HouseholdFeeState.settled || HouseholdFeeState.credit => AppColors.green,
    };
    final accountValue = switch (feeState) {
      HouseholdFeeState.unavailable => 'Unavailable',
      HouseholdFeeState.notAssessed =>
        draft || pending ? 'Pending admission' : 'Fees not assessed',
      HouseholdFeeState.due => '${_guardianMoney(feeAccount!.balance)} due',
      HouseholdFeeState.credit =>
        '${_guardianMoney(-feeAccount!.balance)} credit',
      HouseholdFeeState.settled =>
        feeAccount!.totalPaid > 0 && feeAccount!.totalExpected > 0
            ? 'Paid in full'
            : 'No balance due',
    };
    final showApplication = draft || pending || rejected;
    final canExpand = !draft && feeAccount != null;
    return _HouseholdProfileRow(
      photo: ProfilePortrait(
        kind: 'STUDENT',
        id: student.customStudentId,
        child: _InitialAvatar(name: student.displayName),
      ),
      rowKey: Key('open-student-${student.customStudentId}'),
      name: student.displayName,
      subtitle: student.classAndSectionLabel,
      reference: student.customStudentId.isEmpty
          ? 'Student ID pending'
          : displayPublicId(student.customStudentId),
      status:
          widget.profileStatus ??
          _StatusPill(
            label: _studentStatusLabel(student.status),
            color: _studentStatusColor(student.status),
          ),
      onOpen: widget.onOpen,
      details: expanded && canExpand ? _feeDetails(pending) : null,
      actions: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 4,
        children: [
          if (canExpand)
            Tooltip(
              message: expanded ? 'Hide fee details' : 'Show fee details',
              child: TextButton.icon(
                key: ValueKey('fee-details-${student.customStudentId}'),
                onPressed: () => setState(() => expanded = !expanded),
                style: TextButton.styleFrom(
                  foregroundColor: accountColor,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                iconAlignment: IconAlignment.end,
                icon: Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                ),
                label: Text(accountValue),
              ),
            )
          else
            Text(accountValue, style: TextStyle(color: accountColor)),
          if (showApplication)
            TextButton(
              onPressed: widget.onOpen,
              child: Text(draft ? 'Continue application' : 'View application'),
            )
          else if (feeState == HouseholdFeeState.due &&
              !SchoolAdminImpersonationScope.active(context))
            OutlinedButton(
              key: ValueKey('pay-student-${student.customStudentId}'),
              onPressed: widget.onPayment,
              child: const Text('Pay'),
            ),
          if (draft && !SchoolAdminImpersonationScope.active(context))
            PopupMenuButton<String>(
              tooltip: 'More child actions',
              onSelected: (_) => widget.onDelete(),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Delete student application'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _HouseholdGuardianRow extends StatelessWidget {
  const _HouseholdGuardianRow({
    this.profileStatus,
    required this.guardian,
    required this.isPrimary,
    required this.isSettingPrimary,
    required this.onSetPrimary,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  final AdmissionGuardian guardian;
  final Widget? profileStatus;
  final bool isPrimary;
  final bool isSettingPrimary;
  final VoidCallback onSetPrimary;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final pending = _isSubmittedAdmission(guardian.status);
    return _HouseholdProfileRow(
      photo: ProfilePortrait(
        kind: 'GUARDIAN',
        id: guardian.customGuardianId,
        child: _InitialAvatar(name: guardian.displayName),
      ),
      rowKey: ValueKey('open-guardian-${guardian.customGuardianId}'),
      name: guardian.displayName,
      subtitle: isPrimary ? 'Primary guardian' : 'Guardian',
      reference: guardian.phone.isNotEmpty
          ? guardian.phone
          : guardian.email.isNotEmpty
          ? guardian.email
          : null,
      status: pending
          ? const _StatusPill(label: 'Pending review', color: AppColors.blue)
          : profileStatus,
      onOpen: onOpen,
      actions: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton(
            onPressed: onOpen,
            child: Text(pending ? 'Review profile' : 'View profile'),
          ),
          if (!SchoolAdminImpersonationScope.active(context))
            PopupMenuButton<String>(
              tooltip: 'More guardian actions',
              onSelected: (value) {
                if (value == 'edit') onEdit();
                if (value == 'primary') onSetPrimary();
                if (value == 'delete') onDelete();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: Text('Edit guardian'),
                ),
                if (!isPrimary)
                  PopupMenuItem(
                    value: 'primary',
                    enabled: !isSettingPrimary,
                    child: Text(
                      isSettingPrimary ? 'Setting primary…' : 'Set as primary',
                    ),
                  ),
                if (guardian.status.toUpperCase() == 'DRAFT')
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete guardian'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _HouseholdAttentionCard extends StatelessWidget {
  const _HouseholdAttentionCard({
    required this.financeAvailable,
    required this.financeMessage,
    required this.unassessedStudents,
    required this.pendingAdmissionFees,
    required this.outstanding,
    required this.nextDueDate,
    required this.hasStudents,
    required this.onPayment,
  });

  final bool financeAvailable;
  final String? financeMessage;
  final int unassessedStudents;
  final int pendingAdmissionFees;
  final double outstanding;
  final DateTime? nextDueDate;
  final bool hasStudents;
  final VoidCallback onPayment;

  @override
  Widget build(BuildContext context) {
    final paidUp =
        financeAvailable &&
        hasStudents &&
        outstanding <= 0 &&
        unassessedStudents == 0;
    final missingAssessments = unassessedStudents - pendingAdmissionFees;
    final unassessedMessage = [
      if (pendingAdmissionFees > 0)
        'Fees for $pendingAdmissionFees child${pendingAdmissionFees == 1 ? '' : 'ren'} will be added after admission approval.',
      if (missingAssessments > 0)
        '$missingAssessments child${missingAssessments == 1 ? ' has' : 'ren have'} no assessed fees. Check the published fees for their class and section.',
    ].join(' ');
    final title = !financeAvailable
        ? 'Finance unavailable'
        : !hasStudents
        ? 'Household setup'
        : outstanding <= 0 && unassessedStudents > 0
        ? (missingAssessments == 0
              ? 'Fees pending admission'
              : 'Fees not yet assessed')
        : paidUp
        ? 'Accounts are up to date'
        : 'Needs attention';
    final color = !financeAvailable
        ? AppColors.muted
        : paidUp
        ? AppColors.green
        : AppColors.amber;
    final message = !financeAvailable
        ? (financeMessage?.trim().isNotEmpty == true
              ? financeMessage!.trim()
              : 'Fee accounts could not be loaded right now.')
        : !hasStudents
        ? 'Add a child to begin admissions and fee tracking.'
        : paidUp
        ? 'There is no outstanding balance for the current term.'
        : outstanding <= 0 && unassessedStudents > 0
        ? unassessedMessage
        : nextDueDate == null
        ? '${_guardianMoney(outstanding)} remains outstanding for the current term.'
        : '${_guardianMoney(outstanding)} is due by ${_formatDateText(nextDueDate!.toIso8601String())}.';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  !financeAvailable
                      ? Icons.cloud_off_outlined
                      : paidUp
                      ? Icons.check_circle_outline_rounded
                      : Icons.notifications_none_rounded,
                  color: color,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    !financeAvailable
                        ? 'Unable to load fee accounts'
                        : !hasStudents
                        ? 'No children added'
                        : outstanding <= 0 && unassessedStudents > 0
                        ? 'No charges posted yet'
                        : paidUp
                        ? 'No balance due'
                        : 'Term balance due',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(message, style: const TextStyle(color: AppColors.muted)),
                  if (financeAvailable &&
                      outstanding > 0 &&
                      unassessedStudents > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      unassessedMessage,
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ],
                ],
              ),
            ),
            if (financeAvailable && hasStudents &&
                !SchoolAdminImpersonationScope.active(context)) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('split-household-payment'),
                  onPressed: onPayment,
                  icon: const Icon(Icons.payments_outlined, size: 18),
                  label: Text('Receive payment'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HouseholdRecentActivityCard extends StatelessWidget {
  const _HouseholdRecentActivityCard({required this.items});

  final List<_HouseholdActivityItem> items;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Recent activity',
              style: TextStyle(
                color: AppColors.text,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 14),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Text(
                  'No household activity has been recorded yet.',
                  style: TextStyle(color: AppColors.muted),
                ),
              )
            else
              ...items.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: item.color.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(item.icon, color: item.color, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item.detail,
                              style: const TextStyle(
                                color: AppColors.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Retained with the other legacy household layout components.
// ignore: unused_element
class _HouseholdIdentityCard extends StatelessWidget {
  const _HouseholdIdentityCard({required this.household});

  final _HouseholdRecord household;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            height: 76,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF004D40), AppColors.green, AppColors.blue],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Transform.translate(
                  offset: const Offset(0, -24),
                  child: Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: AppColors.green,
                      border: Border.all(color: Colors.white, width: 4),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.green.withValues(alpha: 0.22),
                          blurRadius: 12,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _initialsForText(household.householdName),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          household.householdName,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _StatusPill(
                              label: household.status,
                              color: household.statusColor,
                            ),
                            Text(
                              '${household.primaryGuardian} · ${household.phone} · Started ${household.started}',
                              style: const TextStyle(color: AppColors.muted),
                            ),
                          ],
                        ),
                        if (household.isPreview) ...[
                          const SizedBox(height: 8),
                          const Text(
                            'Preview household: use the drawers to inspect guardian and student form fields.',
                            style: TextStyle(
                              color: AppColors.amber,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _HouseholdSectionCard extends StatelessWidget {
  const _HouseholdSectionCard({
    required this.title,
    required this.count,
    required this.accent,
    required this.actionLabel,
    required this.actionIcon,
    required this.onAction,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.children,
  });

  final String title;
  final int count;
  final Color accent;
  final String actionLabel;
  final IconData actionIcon;
  final VoidCallback? onAction;
  final IconData emptyIcon;
  final String emptyTitle;
  final String emptySubtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 22,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                _CountPill(count: count),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: onAction,
                  icon: Icon(actionIcon, size: 18),
                  label: Text(actionLabel),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (children.isEmpty)
            _HouseholdEmptySection(
              icon: emptyIcon,
              title: emptyTitle,
              subtitle: emptySubtitle,
            )
          else
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(children: children),
            ),
        ],
      ),
    );
  }
}

class _HouseholdEmptySection extends StatelessWidget {
  const _HouseholdEmptySection({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 30),
      child: Column(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              border: Border.all(
                color: AppColors.border,
                width: 2,
                style: BorderStyle.solid,
              ),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AppColors.muted),
          ),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _GuardianWorkspaceRow extends StatelessWidget {
  const _GuardianWorkspaceRow({
    required this.guardian,
    required this.isPrimary,
    required this.isSettingPrimary,
    required this.onSetPrimary,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  final AdmissionGuardian guardian;
  final bool isPrimary;
  final bool isSettingPrimary;
  final VoidCallback onSetPrimary;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final relationship = guardian.relationship.isEmpty
        ? (isPrimary ? 'Primary guardian' : 'Guardian')
        : guardian.relationship;
    return _ContactRecordRow(
      initials: _initialsForText(guardian.displayName),
      name: guardian.displayName,
      relationship: relationship,
      phone: guardian.phone.isEmpty ? 'No phone yet' : guardian.phone,
      email: guardian.email.isEmpty ? 'No email yet' : guardian.email,
      isPrimary: isPrimary,
      isSettingPrimary: isSettingPrimary,
      onSetPrimary: onSetPrimary,
      onOpen: onOpen,
      status: _guardianStatusLabel(guardian.status),
      statusColor: _guardianStatusColor(guardian.status),
      onEdit: onEdit,
      onDelete: onDelete,
    );
  }
}

// ignore: unused_element
class _StudentWorkspaceRow extends StatelessWidget {
  const _StudentWorkspaceRow({
    required this.student,
    required this.onEdit,
    required this.onDelete,
  });

  final AdmissionStudent student;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return _StudentApplicationRow(
      initials: _initialsForText(student.displayName),
      name: student.displayName,
      gender: student.gender.isEmpty ? 'Gender pending' : student.gender,
      dateOfBirth: student.dateOfBirth.isEmpty
          ? 'DOB pending'
          : _formatDateText(student.dateOfBirth),
      gradeLevel: student.gradeLevel.isEmpty
          ? 'Class pending'
          : 'Applying for ${student.gradeLevel}',
      studentId: student.customStudentId.isEmpty
          ? 'Student ID pending'
          : student.customStudentId,
      status: _studentStatusLabel(student.status),
      statusColor: _studentStatusColor(student.status),
      onEdit: onEdit,
      onDelete: onDelete,
    );
  }
}

class _ContactRecordRow extends StatelessWidget {
  const _ContactRecordRow({
    required this.initials,
    required this.name,
    required this.relationship,
    required this.phone,
    required this.email,
    required this.isPrimary,
    required this.isSettingPrimary,
    required this.onSetPrimary,
    required this.onOpen,
    required this.status,
    required this.statusColor,
    required this.onEdit,
    required this.onDelete,
  });

  final String initials;
  final String name;
  final String relationship;
  final String phone;
  final String email;
  final bool isPrimary;
  final bool isSettingPrimary;
  final VoidCallback onSetPrimary;
  final VoidCallback onOpen;
  final String status;
  final Color statusColor;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isPrimary ? AppColors.greenSoft : const Color(0xFFF8FAFB),
        border: Border.all(
          color: isPrimary
              ? AppColors.green.withValues(alpha: 0.24)
              : AppColors.border,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.green,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              initials,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        color: AppColors.text,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    _MiniBadge(
                      label: relationship,
                      color: AppColors.green,
                      filled: false,
                    ),
                    if (isPrimary)
                      const _MiniBadge(
                        label: 'Primary',
                        color: AppColors.green,
                        filled: true,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '$phone · $email',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          _StatusPill(label: status, color: statusColor),
          const SizedBox(width: 6),
          _RecordActionButton(
            label: 'View profile',
            icon: Icons.open_in_new_rounded,
            onPressed: onOpen,
          ),
          const SizedBox(width: 6),
          if (!isPrimary)
            OutlinedButton(
              onPressed: isSettingPrimary ? null : onSetPrimary,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                visualDensity: VisualDensity.compact,
              ),
              child: isSettingPrimary
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 7),
                        Text('Saving...'),
                      ],
                    )
                  : const Text('Set Primary'),
            ),
          if (!isPrimary) const SizedBox(width: 6),
          _RecordActionButton(
            label: 'Edit',
            icon: Icons.edit_outlined,
            onPressed: onEdit,
          ),
          const SizedBox(width: 6),
          _RecordActionButton(
            label: 'Delete',
            icon: Icons.delete_outline_rounded,
            onPressed: onDelete,
            isDestructive: true,
          ),
        ],
      ),
    );
  }
}

class _StudentApplicationRow extends StatelessWidget {
  const _StudentApplicationRow({
    required this.initials,
    required this.name,
    required this.gender,
    required this.dateOfBirth,
    required this.gradeLevel,
    required this.studentId,
    required this.status,
    required this.statusColor,
    required this.onEdit,
    required this.onDelete,
  });

  final String initials;
  final String name;
  final String gender;
  final String dateOfBirth;
  final String gradeLevel;
  final String studentId;
  final String status;
  final Color statusColor;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFB),
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.blue,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              initials,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _InlineMeta(icon: Icons.badge_outlined, label: studentId),
                    _InlineMeta(icon: Icons.person_outline, label: gender),
                    _InlineMeta(icon: Icons.cake_outlined, label: dateOfBirth),
                    _InlineMeta(icon: Icons.school_outlined, label: gradeLevel),
                  ],
                ),
              ],
            ),
          ),
          _StatusPill(label: status, color: statusColor),
          const SizedBox(width: 6),
          _RecordActionButton(
            label: 'Edit',
            icon: Icons.edit_outlined,
            onPressed: onEdit,
          ),
          const SizedBox(width: 6),
          _RecordActionButton(
            label: 'Delete',
            icon: Icons.delete_outline_rounded,
            onPressed: onDelete,
            isDestructive: true,
          ),
        ],
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({
    required this.label,
    required this.color,
    required this.filled,
  });

  final String label;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: filled ? Colors.white : color,
          fontSize: 11,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _InlineMeta extends StatelessWidget {
  const _InlineMeta({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: AppColors.muted),
        const SizedBox(width: 3),
        Text(
          label,
          style: const TextStyle(color: AppColors.muted, fontSize: 12),
        ),
      ],
    );
  }
}

class _RecordActionButton extends StatelessWidget {
  const _RecordActionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.isDestructive = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final color = isDestructive ? AppColors.red : AppColors.green;
    return Tooltip(
      message: label,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 16),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          minimumSize: const Size(72, 38),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          visualDensity: VisualDensity.compact,
          side: BorderSide(color: color.withValues(alpha: 0.42)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
  }
}

class _SideCard extends StatelessWidget {
  const _SideCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title.toUpperCase(),
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.greenSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$count',
        style: const TextStyle(
          color: AppColors.green,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

// ignore: unused_element
class _HouseholdFooterBar extends StatelessWidget {
  const _HouseholdFooterBar({
    required this.guardians,
    required this.students,
    required this.ready,
  });

  final int guardians;
  final int students;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 5,
            backgroundColor: ready ? AppColors.green : AppColors.amber,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$guardians guardians · $students students — ${ready ? 'Ready to submit' : 'Complete the checklist before submission'}',
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_rounded),
            label: const Text('Back to admissions'),
          ),
        ],
      ),
    );
  }
}

class _AdmissionSideDrawer extends StatefulWidget {
  const _AdmissionSideDrawer({
    required this.flow,
    required this.householdName,
    required this.customSchoolId,
    required this.api,
    required this.onSaved,
    this.householdId,
    this.existingGuardian,
    this.makePrimary = false,
    this.existingStudent,
    this.initialStep = 0,
    this.recordContext,
    this.editApplicationDraft = false,
    this.resumeNavigation,
  });

  final _AdmissionFlowKind flow;
  final String householdName;
  final String customSchoolId;
  final AdmissionsApiClient api;
  final ValueChanged<int?> onSaved;
  final int? householdId;
  final AdmissionGuardian? existingGuardian;
  final bool makePrimary;
  final AdmissionStudent? existingStudent;
  final int initialStep;
  final Map<String, dynamic>? recordContext;
  final bool editApplicationDraft;
  final Map<String, dynamic>? resumeNavigation;

  @override
  State<_AdmissionSideDrawer> createState() => _AdmissionSideDrawerState();
}

class _GuardianBirthDateDraft {
  int? day;
  int? month;
  final year = TextEditingController();

  void hydrate(Object? value) {
    final birthday = GuardianBirthDate.tryParse(_admissionDate(value));
    day = birthday?.day;
    month = birthday?.month;
    year.text = birthday?.year?.toString().padLeft(4, '0') ?? '';
  }

  String? validationError({bool optional = false}) {
    final yearText = year.text.trim();
    if (optional && day == null && month == null && yearText.isEmpty) {
      return null;
    }
    if (day == null || month == null) {
      return 'Select the day and month of birth.';
    }
    if (yearText.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(yearText)) {
      return 'Enter a four-digit year or leave it blank.';
    }
    if (GuardianBirthDate.fromParts(day!, month!, int.tryParse(yearText)) ==
        null) {
      return 'Enter a valid date of birth.';
    }
    return null;
  }

  String payload({bool optional = false}) {
    final error = validationError(optional: optional);
    if (error != null) throw AdmissionsApiException(error);
    if (day == null || month == null) return '';
    return GuardianBirthDate.fromParts(
      day!,
      month!,
      int.tryParse(year.text.trim()),
    )!.apiValue;
  }

  void dispose() => year.dispose();
}

class _GuardianAdmissionDraft {
  final title = TextEditingController();
  final firstName = TextEditingController();
  final lastName = TextEditingController();
  final dob = _GuardianBirthDateDraft();
  final religion = TextEditingController();
  final phoneNumbers = <_GuardianPhoneDraft>[
    _GuardianPhoneDraft(isPrimary: true),
  ];
  final workPhone = TextEditingController();
  String workPhoneNetwork = '';
  final emailAddresses = <TextEditingController>[TextEditingController()];
  final socialAccounts = <_GuardianSocialAccountDraft>[
    _GuardianSocialAccountDraft(),
  ];
  final idNumber = TextEditingController();
  final issueDate = TextEditingController();
  final expiryDate = TextEditingController();
  final occupationOther = TextEditingController();
  final addressDraft = _AddressDraft();
  final proofLocationDraft = _AddressDraft();

  String? customGuardianId;
  int? householdId;
  String? admissionId;
  int? genderId;
  int? nationalityId;
  int? religionId;
  String? nationalityCode;
  String nationalityName = '';
  String religionName = '';
  int? proofOfIdTypeId;
  bool hasSavedProofOfId = false;
  bool skipProofOfId = false;
  int? proofCountryId;
  String proofOfIdTypeName = '';
  String proofCountryCode = '';
  String proofCountryName = '';
  String relationship = 'Parent';
  final selectedLanguages = <AdmissionLookupOption>[];
  final selectedOccupations = <AdmissionLookupOption>[];

  void hydrate(AdmissionGuardian guardian) {
    final json = guardian.rawJson;
    customGuardianId = guardian.customGuardianId;
    householdId = guardian.householdId;
    admissionId = _admissionText(json['admissionId']);
    title.text = _admissionText(json['title']);
    firstName.text = _admissionText(json['firstName']);
    lastName.text = _admissionText(json['lastName']);
    dob.hydrate(json['dob'] ?? json['dateOfBirth']);
    relationship = guardian.relationship.isEmpty
        ? 'Parent'
        : guardian.relationship;

    final gender = _admissionMap(json['gender']);
    genderId = _admissionInt(gender?['id'] ?? json['genderId']);
    final religionJson = _admissionMap(json['religion']);
    religionId = _admissionInt(
      religionJson?['religionId'] ?? religionJson?['id'] ?? json['religionId'],
    );
    religionName = _admissionText(
      religionJson?['religionName'] ??
          religionJson?['name'] ??
          json['religionName'],
    );
    religion.text = religionName;

    final nationalities = _admissionList(json['nationality']);
    if (nationalities.isNotEmpty) {
      final nationality = _admissionMap(nationalities.first);
      nationalityId = _admissionInt(
        nationality?['id'] ?? nationality?['nationalityId'],
      );
      nationalityCode = _admissionText(
        nationality?['countryId'] ?? nationality?['code'],
      );
      nationalityName = _admissionText(
        nationality?['countryName'] ?? nationality?['name'],
      );
    }
    selectedLanguages
      ..clear()
      ..addAll(
        _admissionList(
          json['languageSpoken'],
        ).map(_lookupOptionFromValue).where((option) => option.name.isNotEmpty),
      );

    final contact =
        _admissionMap(json['contactInfo']) ?? _admissionMap(json['contact']);
    final phones = _admissionList(contact?['personalPhoneNumber']);
    final networks = _admissionList(contact?['phoneNetworks']);
    for (final phone in phoneNumbers) {
      phone.dispose();
    }
    phoneNumbers
      ..clear()
      ..addAll(
        List.generate(phones.isEmpty ? 1 : phones.length, (index) {
          final phone = _GuardianPhoneDraft(isPrimary: index == 0);
          if (index < phones.length) {
            phone.number.text = _admissionText(phones[index]);
          }
          if (index < networks.length) {
            phone.network = _admissionText(networks[index]);
          }
          return phone;
        }),
      );
    workPhone.text = _admissionText(contact?['workPhoneNumber']);
    workPhoneNetwork = _admissionText(contact?['workPhoneNetwork']);

    final emails = _admissionList(contact?['emails']);
    if (emails.isEmpty && _admissionText(contact?['email']).isNotEmpty) {
      emails.add(contact?['email']);
    }
    for (final email in emailAddresses) {
      email.dispose();
    }
    emailAddresses
      ..clear()
      ..addAll(
        (emails.isEmpty ? const <Object?>[''] : emails).map(
          (value) => TextEditingController(text: _admissionText(value)),
        ),
      );

    final socials = _admissionList(
      contact?['socialMediaAccount'] ??
          contact?['socialMediaAccounts'] ??
          json['socialMediaAccount'] ??
          json['socialMediaAccounts'],
    );
    for (final account in socialAccounts) {
      account.dispose();
    }
    socialAccounts
      ..clear()
      ..addAll(
        (socials.isEmpty ? const <Object?>[null] : socials).map((value) {
          final json = _admissionMap(value);
          final account = _GuardianSocialAccountDraft();
          account.platformId = _admissionInt(
            json?['socialMediaPlatformId'] ??
                _admissionMap(json?['platform'])?['id'],
          );
          account.handle.text = _admissionText(json?['url'] ?? json?['handle']);
          return account;
        }),
      );

    addressDraft.hydrate(_admissionMap(json['address']));
    final proof =
        _admissionMap(json['proofOfID']) ?? _admissionMap(json['proofOfId']);
    hasSavedProofOfId = proof != null;
    final proofType =
        _admissionMap(proof?['proofOfIDType']) ??
        _admissionMap(proof?['proofOfIdType']) ??
        _admissionMap(proof?['type']);
    proofOfIdTypeId = _admissionInt(
      proof?['proofOfIDTypeId'] ??
          proof?['proofOfIdTypeId'] ??
          proofType?['id'],
    );
    proofOfIdTypeName = _admissionText(
      proof?['proofOfIDTypeName'] ??
          proof?['proofOfIdTypeName'] ??
          proofType?['name'] ??
          proofType?['typeName'],
    );
    idNumber.text = _admissionText(proof?['idNumber']);
    issueDate.text = _admissionDate(proof?['issueDate']);
    expiryDate.text = _admissionDate(proof?['expirationDate']);
    final proofCountry = _admissionMap(proof?['country']);
    proofCountryId = _admissionInt(
      proof?['countryId'] ??
          proofCountry?['id'] ??
          proofCountry?['nationalityId'],
    );
    proofCountryCode = _admissionText(
      proofCountry?['countryId'] ?? proofCountry?['code'],
    );
    proofCountryName = _admissionText(
      proofCountry?['countryName'] ?? proofCountry?['name'],
    );
    final proofCity = _admissionMap(proof?['city']);
    proofLocationDraft.cityId = _admissionInt(
      proof?['cityId'] ?? proofCity?['id'],
    );
    proofLocationDraft.cityName = _admissionText(
      proofCity?['name'] ?? proof?['cityName'],
    );

    selectedOccupations
      ..clear()
      ..addAll(
        _admissionList(
          json['occupation'],
        ).map(_lookupOptionFromValue).where((option) => option.name.isNotEmpty),
      );
  }

  void applySaved(AdmissionSavedPerson saved) {
    if (saved.customGuardianId.isNotEmpty) {
      customGuardianId = saved.customGuardianId;
    }
    householdId = saved.householdId ?? householdId;
    if (saved.admissionId.isNotEmpty) admissionId = saved.admissionId;
  }

  String requireGuardianId() {
    final id = customGuardianId;
    if (id == null || id.isEmpty) {
      throw const AdmissionsApiException('Save guardian information first.');
    }
    return id;
  }

  Map<String, dynamic> basicInfoPayload({
    required String customSchoolId,
    required int? householdId,
    required bool isPrimary,
    String? customGuardianId,
  }) {
    _requireAtLeastOne(selectedLanguages, 'Select at least one language.');
    final languages = selectedLanguages
        .map((item) => item.name.trim())
        .where((name) => name.isNotEmpty)
        .toList();
    final payload = <String, dynamic>{
      'title': _requiredText(title.text, 'Select a title.'),
      'firstName': _requiredText(firstName.text, 'Enter guardian first name.'),
      'lastName': _requiredText(lastName.text, 'Enter guardian last name.'),
      'isPrimary': isPrimary,
      'dob': dob.payload(),
      'languageSpoken': languages,
      'religion': {
        'religionId': '${_requiredId(religionId, 'Select religion.')}',
        'religionName': religion.text.trim(),
      },
      'gender': {'id': _requiredId(genderId, 'Select gender.')},
      'genderId': genderId,
      'customSchoolId': customSchoolId,
      if (householdId != null) 'householdId': householdId,
      if (admissionId != null && admissionId!.isNotEmpty)
        'admissionId': admissionId,
      if (customGuardianId != null) 'customGuardianId': customGuardianId,
    };
    if (nationalityId != null) {
      payload['nationality'] = [
        {'countryId': nationalityCode ?? '$nationalityId'},
      ];
    }
    return payload;
  }

  List<String> get enteredEmails => emailAddresses
      .map((controller) => controller.text.trim())
      .where((email) => email.isNotEmpty)
      .toList();

  Map<String, dynamic> contactPayload() {
    final completedPhones = phoneNumbers
        .where((phone) => phone.number.text.trim().isNotEmpty)
        .toList();
    final phones = completedPhones
        .map((phone) => phone.number.text.trim())
        .toList();
    if (phones.isEmpty && workPhone.text.trim().isEmpty) {
      throw const AdmissionsApiException(
        'Enter at least one guardian phone number.',
      );
    }
    final emails = enteredEmails;
    for (final email in emails) {
      if (!_isValidEmailAddress(email)) {
        throw AdmissionsApiException('Enter a valid email address: $email');
      }
    }
    return {
      'personalPhoneNumber': phones,
      'phoneNetworks': completedPhones.map((phone) => phone.network).toList(),
      'workPhoneNumber': workPhone.text.trim(),
      'workPhoneNetwork': workPhoneNetwork,
      'email': emails.firstOrNull,
      'emails': emails,
      'socialMediaAccount': socialAccounts
          .where(
            (account) =>
                account.platformId != null &&
                account.handle.text.trim().isNotEmpty,
          )
          .map(
            (account) => {
              'socialMediaPlatformId': account.platformId,
              'url': account.handle.text.trim(),
            },
          )
          .toList(),
    };
  }

  Map<String, dynamic> addressPayload() => addressDraft.payload();

  bool get shouldSkipProofOfId =>
      !hasSavedProofOfId &&
      (skipProofOfId ||
          (proofOfIdTypeId == null &&
              idNumber.text.trim().isEmpty &&
              issueDate.text.trim().isEmpty &&
              expiryDate.text.trim().isEmpty &&
              proofCountryId == null &&
              proofLocationDraft.cityId == null &&
              proofLocationDraft.cityName.trim().isEmpty));

  Map<String, dynamic> proofOfIdPayload() {
    if (shouldSkipProofOfId) return {'skipped': true};
    final idCountry = proofCountryId ?? nationalityId;
    final payload = <String, dynamic>{
      'proofOfIDTypeId': _requiredId(
        proofOfIdTypeId,
        'Select proof of ID type.',
      ),
      'idNumber': _requiredText(idNumber.text, 'Enter ID number.'),
      'issueDate': _requiredText(issueDate.text, 'Select ID issue date.'),
      'expirationDate': _requiredText(
        expiryDate.text,
        'Select ID expiry date.',
      ),
      'countryId': _requiredId(idCountry, 'Select ID country of issue.'),
    };
    final idCity = proofLocationDraft.cityId;
    if (idCity != null) {
      payload['cityId'] = idCity;
    } else {
      payload['cityName'] = _requiredText(
        proofLocationDraft.cityName,
        'Enter the city of issue.',
      );
    }
    return payload;
  }

  Map<String, dynamic> occupationPayload() {
    _requireAtLeastOne(selectedOccupations, 'Select at least one occupation.');
    return {
      'occupations': selectedOccupations
          .map((occupation) => occupation.name.trim())
          .where((occupation) => occupation.isNotEmpty)
          .toList(),
    };
  }

  void dispose() {
    title.dispose();
    firstName.dispose();
    lastName.dispose();
    dob.dispose();
    religion.dispose();
    for (final phone in phoneNumbers) {
      phone.dispose();
    }
    workPhone.dispose();
    for (final email in emailAddresses) {
      email.dispose();
    }
    for (final account in socialAccounts) {
      account.dispose();
    }
    idNumber.dispose();
    issueDate.dispose();
    expiryDate.dispose();
    occupationOther.dispose();
    addressDraft.dispose();
    proofLocationDraft.dispose();
  }
}

class _GuardianPhoneDraft {
  _GuardianPhoneDraft({this.isPrimary = false});

  final bool isPrimary;
  final number = TextEditingController();
  String network = '';

  void dispose() => number.dispose();
}

class _GuardianSocialAccountDraft {
  final handle = TextEditingController();
  int? platformId;

  void dispose() => handle.dispose();
}

const _otherLeavingReason = 'Other';
const _studentLeavingReasons = [
  'Relocation',
  'Transfer to another school',
  'Financial reasons',
  'Academic reasons',
  'Health reasons',
  'Family circumstances',
  'Completed previous level',
];

const _otherAdmissionSource = 'OTHER';
const _admissionSourceOptions = <String, String>{
  'PARENT_GUARDIAN_REFERRAL': 'Parent or guardian referral',
  'STAFF_REFERRAL': 'Staff referral',
  'COMMUNITY_OUTREACH_EVENT': 'Community outreach or school event',
  'SOCIAL_MEDIA': 'Social media',
  'SCHOOL_WEBSITE_ONLINE_SEARCH': 'School website or online search',
  'WALK_IN_SIGNAGE': 'Walk-in or school signage',
  'PREVIOUS_SCHOOL_RECOMMENDATION': 'Previous school recommendation',
  _otherAdmissionSource: 'Other',
  'PREFER_NOT_TO_SAY': 'Prefer not to say',
};

String _normaliseAdmissionSource(Object? value) {
  final text = _admissionText(value);
  if (text.isEmpty) return '';
  if (_admissionSourceOptions.containsKey(text)) return text;
  for (final entry in _admissionSourceOptions.entries) {
    if (entry.value.toLowerCase() == text.toLowerCase()) return entry.key;
  }
  return _otherAdmissionSource;
}

class _StudentAdmissionDraft {
  final firstName = TextEditingController();
  final middleName = TextEditingController();
  final lastName = TextEditingController();
  final dateOfBirth = TextEditingController();
  final religion = TextEditingController();
  final previousSchoolName = TextEditingController();
  final previousSchoolLocation = TextEditingController();
  final lastGradeAttended = TextEditingController();
  final previousSchoolFees = TextEditingController();
  final reasonForLeaving = TextEditingController();
  final admissionSourceOther = TextEditingController();
  final skillsAndInterests = TextEditingController();
  final birthCityDraft = _AddressDraft();
  final addressDraft = _AddressDraft();

  String? customStudentId;
  int? admissionId;
  int? gradeLevelId;
  int? schoolGradeLevelId;
  int? streamId;
  int? genderId;
  int? religionId;
  int? countryOfBirthId;
  int? cityOfBirthId;
  String reasonForLeavingChoice = '';
  String admissionSource = '';
  final selectedLanguages = <AdmissionLookupOption>[];
  final selectedSkillsAndInterests = <AdmissionLookupOption>[];
  final conditionAnswers = <int, bool>{};
  final conditionNames = <int, String>{};
  final conditionNotes = <int, TextEditingController>{};
  final foodAllergies = <String>{};
  final medicalAllergies = <String>{};
  final environmentalAllergies = <String>{};
  AdmissionMedicalVitals medicalVitals = AdmissionMedicalVitals();
  final vaccinationStatuses = <int, String>{};
  final vaccinationDates = <int, TextEditingController>{};
  final vaccinationNotes = <int, TextEditingController>{};
  bool firstTimeStudent = false;

  void hydrate(AdmissionStudent student) {
    final json = student.rawJson;
    customStudentId = student.customStudentId;
    admissionId = _admissionInt(json['admissionId']);
    firstName.text = _admissionText(json['firstName']);
    middleName.text = _admissionText(json['middleName']);
    lastName.text = _admissionText(json['lastName']);
    dateOfBirth.text = _admissionDate(json['dateOfBirth'] ?? json['dob']);
    final rawAdmissionSource =
        json['admissionSourceCode'] ?? json['admissionSource'];
    admissionSource = _normaliseAdmissionSource(rawAdmissionSource);
    admissionSourceOther.text = _admissionText(
      json['admissionSourceOther'] ??
          (admissionSource == _otherAdmissionSource
              ? rawAdmissionSource
              : null),
    );
    genderId = _admissionInt(
      _admissionMap(json['gender'])?['id'] ?? json['genderId'],
    );
    final religionJson = _admissionMap(json['religion']);
    religionId = _admissionInt(
      religionJson?['religionId'] ?? religionJson?['id'],
    );
    religion.text = _admissionText(
      religionJson?['religionName'] ?? religionJson?['name'],
    );
    final country = _admissionMap(json['countryOfBirth']);
    countryOfBirthId = _admissionInt(
      country?['countryId'] ?? country?['id'] ?? json['countryOfBirthId'],
    );
    final birthCity = _admissionMap(json['cityOfBirth']);
    cityOfBirthId = _admissionInt(birthCity?['id'] ?? json['cityOfBirthId']);
    birthCityDraft
      ..cityId = cityOfBirthId
      ..cityName = _admissionText(
        birthCity?['name'] ?? json['cityOfBirthName'],
      );
    gradeLevelId = _admissionInt(
      json['gradeLevelId'] ?? _admissionMap(json['gradeLevel'])?['id'],
    );
    schoolGradeLevelId = _admissionInt(json['schoolGradeLevelId']);
    streamId = _admissionInt(
      json['streamId'] ?? _admissionMap(json['stream'])?['id'],
    );
    selectedLanguages
      ..clear()
      ..addAll(
        _admissionList(
          json['languageSpoken'],
        ).map(_lookupOptionFromValue).where((option) => option.name.isNotEmpty),
      );

    final address = _admissionMap(json['address']);
    addressDraft
      ..useHouseholdAddress = address == null || address.isEmpty
      ..hydrate(address);

    conditionAnswers.clear();
    conditionNames.clear();
    for (final controller in conditionNotes.values) {
      controller.dispose();
    }
    conditionNotes.clear();
    final medical = _admissionMap(json['medicalCondition']);
    medicalVitals = AdmissionMedicalVitals.fromJson(medical);
    for (final condition in _admissionList(medical?['medicalConditions'])) {
      final item = _admissionMap(condition);
      final id = _admissionInt(item?['conditionTypeId'] ?? item?['id']);
      if (id == null) continue;
      final answer = medicalConditionAnswer(
        item?['value'],
        item?['valueDescription'],
      );
      if (answer != null) conditionAnswers[id] = answer;
      conditionNames[id] = _admissionText(
        item?['conditionName'] ?? item?['name'],
      );
      if (answer == true && _admissionText(item?['notes']).isNotEmpty) {
        notesForCondition(id).text = _admissionText(item?['notes']);
      }
    }
    foodAllergies
      ..clear()
      ..addAll(
        _admissionList(medical?['foodAllergies'])
            .map(_admissionText)
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty),
      );
    medicalAllergies
      ..clear()
      ..addAll(
        _admissionList(medical?['medicalAllergies'])
            .map(_admissionText)
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty),
      );
    environmentalAllergies
      ..clear()
      ..addAll(
        _admissionList(medical?['environmentalAllergies'])
            .map(_admissionText)
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty),
      );

    vaccinationStatuses.clear();
    for (final controller in vaccinationDates.values) {
      controller.dispose();
    }
    vaccinationDates.clear();
    for (final controller in vaccinationNotes.values) {
      controller.dispose();
    }
    vaccinationNotes.clear();
    for (final vaccination in _admissionList(json['vaccinationRecords'])) {
      final item = _admissionMap(vaccination);
      final id = _admissionInt(
        item?['vaccinationId'] ??
            item?['id'] ??
            _admissionMap(item?['vaccination'])?['id'],
      );
      final answer = vaccinationAnswer(item?['status']);
      if (id == null || answer == null) continue;
      vaccinationStatuses[id] = answer ? 'YES' : 'NO';
      if (answer) {
        vaccinationDateFor(id).text = _admissionDate(item?['dateReceived']);
      }
      vaccinationNotesFor(id).text = _admissionText(item?['notes']);
    }
    previousSchoolName.text = _admissionText(json['formerSchoolName']);
    previousSchoolLocation.text = _admissionText(json['formerSchoolLocation']);
    final savedReasonForLeaving = _admissionText(json['reasonForLeaving']);
    reasonForLeavingChoice =
        _studentLeavingReasons.contains(savedReasonForLeaving)
        ? savedReasonForLeaving
        : savedReasonForLeaving.isEmpty
        ? ''
        : _otherLeavingReason;
    reasonForLeaving.text = savedReasonForLeaving;
    lastGradeAttended.text = _admissionText(json['lastGradeAttended']);
    previousSchoolFees.text = _admissionText(json['previousSchoolFees']);
    skillsAndInterests.text = _admissionText(json['skillsAndInterests']);
    selectedSkillsAndInterests
      ..clear()
      ..addAll(
        skillsAndInterests.text
            .split(',')
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .map((value) => AdmissionLookupOption(id: null, name: value)),
      );
    firstTimeStudent = [
      previousSchoolName.text,
      previousSchoolLocation.text,
      reasonForLeaving.text,
      lastGradeAttended.text,
      previousSchoolFees.text,
    ].every((value) => value.trim().isEmpty);
  }

  void applySaved(AdmissionSavedPerson saved) {
    if (saved.customStudentId.isNotEmpty) {
      customStudentId = saved.customStudentId;
    }
  }

  String requireStudentId() {
    final id = customStudentId;
    if (id == null || id.isEmpty) {
      throw const AdmissionsApiException('Save student information first.');
    }
    return id;
  }

  Map<String, dynamic> basicInfoPayload({required bool includePlacement}) {
    _requireAtLeastOne(selectedLanguages, 'Select at least one language.');
    final payload = <String, dynamic>{
      'firstName': _requiredText(firstName.text, 'Enter student first name.'),
      'middleName': middleName.text.trim(),
      'lastName': _requiredText(lastName.text, 'Enter student last name.'),
      'dateOfBirth': _requiredText(
        dateOfBirth.text,
        'Select student date of birth.',
      ),
      if (includePlacement) ...{
        'gradeLevelId': _requiredId(gradeLevelId, 'Select a grade.'),
        'streamId': _requiredId(
          streamId,
          'Select a section in the chosen grade.',
        ),
      },
      'genderId': _requiredId(genderId, 'Select student gender.'),
      'religionId': _requiredId(religionId, 'Select student religion.'),
      'languageSpoken': selectedLanguages
          .map((item) => item.name.trim())
          .where((name) => name.isNotEmpty)
          .toList(),
      if (admissionSource.isNotEmpty) 'admissionSource': admissionSource,
      if (admissionSource == _otherAdmissionSource &&
          admissionSourceOther.text.trim().isNotEmpty)
        'admissionSourceOther': admissionSourceOther.text.trim(),
    };
    if (countryOfBirthId != null) {
      payload['countryOfBirthId'] = countryOfBirthId;
    }
    if (cityOfBirthId != null) {
      payload['cityOfBirthId'] = cityOfBirthId;
    }
    return payload;
  }

  Map<String, dynamic> medicalPayload() {
    return {
      ...medicalVitals.toUpdateJson(),
      'medicalConditions': conditionAnswers.entries
          .map(
            (entry) => {
              'conditionTypeId': entry.key,
              'conditionName': _requiredText(
                conditionNames[entry.key] ?? '',
                'A medical condition name is missing. Reload the form.',
              ),
              'value': entry.value ? '1' : '2',
              'valueDescription': entry.value ? 'Yes' : 'No',
              'notes': entry.value
                  ? (conditionNotes[entry.key]?.text.trim() ?? '')
                  : '',
            },
          )
          .toList(),
      'medicalAllergies': medicalAllergies.toList(),
      'foodAllergies': foodAllergies.toList(),
      'environmentalAllergies': environmentalAllergies.toList(),
    };
  }

  TextEditingController notesForCondition(int conditionId) {
    return conditionNotes.putIfAbsent(conditionId, TextEditingController.new);
  }

  TextEditingController vaccinationDateFor(int vaccinationId) {
    return vaccinationDates.putIfAbsent(
      vaccinationId,
      TextEditingController.new,
    );
  }

  TextEditingController vaccinationNotesFor(int vaccinationId) {
    return vaccinationNotes.putIfAbsent(
      vaccinationId,
      TextEditingController.new,
    );
  }

  Map<String, dynamic> addressPayload() {
    if (addressDraft.useHouseholdAddress) {
      return {
        'useHouseholdAddress': true,
        'householdAddressId': _requiredId(
          addressDraft.householdAddressId,
          'Select a household address or enter another address.',
        ),
      };
    }
    final payload = addressDraft.payload();
    payload['useHouseholdAddress'] = false;
    final gps = payload.remove('gpsLocation');
    if (gps is Map<String, dynamic>) {
      payload['gpsLatitude'] = gps['latitude'];
      payload['gpsLongitude'] = gps['longitude'];
    }
    return payload;
  }

  List<Map<String, dynamic>> vaccinationPayload() {
    return vaccinationStatuses.entries.map((entry) {
      final date = vaccinationDateFor(entry.key).text.trim();
      return {
        'vaccinationId': entry.key,
        'status': entry.value,
        if (entry.value == 'YES' && date.isNotEmpty) 'dateReceived': date,
        if (entry.value != 'NOT_ANSWERED')
          'notes': vaccinationNotesFor(entry.key).text.trim(),
      };
    }).toList();
  }

  Map<String, dynamic> previousSchoolPayload() {
    final selectedSkills = selectedSkillsAndInterests
        .map((item) => item.name.trim())
        .where((name) => name.isNotEmpty)
        .join(', ');
    skillsAndInterests.text = selectedSkills;
    if (firstTimeStudent) {
      return {
        'formerSchoolName': '',
        'formerSchoolLocation': '',
        'reasonForLeaving': '',
        'lastGradeAttended': '',
        'skillsAndInterests': selectedSkills,
      };
    }
    return {
      'formerSchoolName': previousSchoolName.text.trim(),
      'formerSchoolLocation': previousSchoolLocation.text.trim(),
      'reasonForLeaving': resolvedReasonForLeaving,
      'lastGradeAttended': lastGradeAttended.text.trim(),
      if (previousSchoolFees.text.trim().isNotEmpty)
        'previousSchoolFees':
            double.tryParse(previousSchoolFees.text.trim()) ?? 0,
      'skillsAndInterests': selectedSkills,
    };
  }

  String get resolvedReasonForLeaving {
    if (reasonForLeavingChoice == _otherLeavingReason) {
      return reasonForLeaving.text.trim();
    }
    return reasonForLeavingChoice.trim();
  }

  void dispose() {
    firstName.dispose();
    middleName.dispose();
    lastName.dispose();
    dateOfBirth.dispose();
    religion.dispose();
    previousSchoolName.dispose();
    previousSchoolLocation.dispose();
    lastGradeAttended.dispose();
    previousSchoolFees.dispose();
    reasonForLeaving.dispose();
    admissionSourceOther.dispose();
    skillsAndInterests.dispose();
    for (final controller in conditionNotes.values) {
      controller.dispose();
    }
    for (final controller in vaccinationDates.values) {
      controller.dispose();
    }
    for (final controller in vaccinationNotes.values) {
      controller.dispose();
    }
    birthCityDraft.dispose();
    addressDraft.dispose();
  }
}

class _AddressDraft {
  final houseNumber = TextEditingController();
  final streetName = TextEditingController();
  final ghanaPostAddress = TextEditingController();
  final additionalDirections = TextEditingController();
  final latitude = TextEditingController();
  final longitude = TextEditingController();
  String duration = '';
  bool useHouseholdAddress = true;
  int? householdAddressId;
  int? regionId;
  int? districtId;
  int? cityId;
  String cityName = '';

  void hydrate(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return;
    final region = _admissionMap(json['region']);
    final district = _admissionMap(json['district']);
    final city = _admissionMap(json['city']);
    regionId = _admissionInt(json['regionId'] ?? region?['id']);
    districtId = _admissionInt(json['districtId'] ?? district?['id']);
    cityId = _admissionInt(json['cityId'] ?? city?['id']);
    cityName = _admissionText(city?['name'] ?? json['cityName']);
    houseNumber.text = _admissionText(json['houseNumber']);
    streetName.text = _admissionText(json['streetName']);
    ghanaPostAddress.text = _admissionText(json['ghanaPostAddress']);
    additionalDirections.text = _admissionText(
      json['additionalDirection'] ?? json['additionalDirections'],
    );
    final gps = _admissionMap(json['gpsLocation']);
    latitude.text = _admissionText(gps?['latitude'] ?? json['gpsLatitude']);
    longitude.text = _admissionText(gps?['longitude'] ?? json['gpsLongitude']);
    duration = _admissionText(json['howLongStayedInCurrentAddress']);
  }

  Map<String, dynamic> payload() {
    final lat = latitude.text.trim();
    final lon = longitude.text.trim();
    final gpsLatitude = double.tryParse(lat);
    final gpsLongitude = double.tryParse(lon);
    if ((lat.isNotEmpty || lon.isNotEmpty) &&
        (gpsLatitude == null ||
            !gpsLatitude.isFinite ||
            gpsLongitude == null ||
            !gpsLongitude.isFinite)) {
      throw const AdmissionsApiException(
        'Enter both GPS coordinates as numbers or leave both blank.',
      );
    }
    return {
      'districtId': _requiredId(districtId, 'Select district.'),
      if (cityId != null) 'cityId': cityId,
      if (cityId == null)
        'cityName': _requiredText(cityName, 'Enter a city or town.'),
      'regionId': _requiredId(regionId, 'Select region.'),
      'houseNumber': _requiredText(houseNumber.text, 'Enter house number.'),
      'streetName': streetName.text.trim(),
      'additionalDirection': _requiredText(
        additionalDirections.text,
        'Enter additional directions.',
      ),
      'ghanaPostAddress': _requiredText(
        ghanaPostAddress.text,
        'Enter Ghana Post address.',
      ),
      if (gpsLatitude != null && gpsLongitude != null)
        'gpsLocation': {'latitude': gpsLatitude, 'longitude': gpsLongitude},
      'howLongStayedInCurrentAddress': _requiredText(
        duration,
        'Select how long they have lived at this address.',
      ),
    };
  }

  void dispose() {
    houseNumber.dispose();
    streetName.dispose();
    ghanaPostAddress.dispose();
    additionalDirections.dispose();
    latitude.dispose();
    longitude.dispose();
  }
}

String _requiredText(String value, String message) {
  final clean = value.trim();
  if (clean.isEmpty) {
    throw AdmissionsApiException(message);
  }
  return clean;
}

bool _isValidEmailAddress(String value) {
  return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim());
}

int _requiredId(int? value, String message) {
  if (value == null) {
    throw AdmissionsApiException(message);
  }
  return value;
}

void _requireAtLeastOne(List<Object> value, String message) {
  if (value.isEmpty) {
    throw AdmissionsApiException(message);
  }
}

Map<String, dynamic>? _admissionMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry('$key', item));
  }
  return null;
}

List<Object?> _admissionList(Object? value) {
  if (value is List) return List<Object?>.from(value);
  if (value == null) return <Object?>[];
  return <Object?>[value];
}

String _admissionText(Object? value) {
  if (value == null) return '';
  final text = '$value'.trim();
  return text.toLowerCase() == 'null' ? '' : text;
}

int? _admissionInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(_admissionText(value));
}

String _admissionDate(Object? value) {
  if (value is List && value.length >= 3) {
    final year = _admissionInt(value[0]);
    final month = _admissionInt(value[1]);
    final day = _admissionInt(value[2]);
    if (year != null && month != null && day != null) {
      return '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
    }
  }
  final text = _admissionText(value);
  return text.contains('T') ? text.split('T').first : text;
}

AdmissionLookupOption _lookupOptionFromValue(Object? value) {
  final json = _admissionMap(value);
  if (json != null) return AdmissionLookupOption.fromJson(json);
  return AdmissionLookupOption(id: null, name: _admissionText(value));
}

class _AdmissionSideDrawerState extends State<_AdmissionSideDrawer> {
  static const _feesStep = 6;
  static const _reviewStep = 7;
  static const _studentStepCodes = [
    'PERSONAL_INFO',
    'ADDRESS',
    'MEDICAL_INFO',
    'VACCINATION_INFO',
    'PREVIOUS_SCHOOL',
    'DOCUMENTS',
  ];
  int _step = 0;
  bool _saving = false;
  String? _formError;
  final _fieldErrors = <String, String>{};
  int? _liveValidationStep;
  bool _validationUpdateScheduled = false;
  final _contentScrollController = ScrollController();
  late final _GuardianAdmissionDraft _guardianDraft;
  late final _StudentAdmissionDraft _studentDraft;
  final _savedStepStates = <String>[];
  final _completedStudentSteps = <int>{};
  final _financeNote = TextEditingController();
  AdmissionFinances? _finances;
  _ApplicationReviewData? _applicationReview;
  List<AdmissionAdjustment> _adjustments = [];
  bool _financeDirty = false;
  bool _financeNeedsReload = false;

  late final List<_AdmissionFormStep> _steps = switch (widget.flow) {
    _AdmissionFlowKind.primaryGuardian ||
    _AdmissionFlowKind.additionalGuardian => const [
      _AdmissionFormStep('Guardian info', 'Basic details'),
      _AdmissionFormStep('Guardian contact', 'Phone and optional email'),
      _AdmissionFormStep('Guardian address', 'Household location'),
      _AdmissionFormStep('Guardian ID', 'Optional identification details'),
      _AdmissionFormStep('Occupation', 'Work information'),
    ],
    _AdmissionFlowKind.student => [
      const _AdmissionFormStep('Basic Info', 'Student and class details'),
      const _AdmissionFormStep('Student Address', 'Where the student lives'),
      const _AdmissionFormStep('Medical', 'Health conditions and allergies'),
      const _AdmissionFormStep('Vaccinations', 'Vaccination records'),
      const _AdmissionFormStep('School History', 'Previous school details'),
      const _AdmissionFormStep('Documents', 'Required documents'),
      if (_hasFinanceSteps) ...const [
        _AdmissionFormStep(
          'Fees & Requirements',
          'Published fees and proposed adjustments',
        ),
        _AdmissionFormStep(
          'Review & Submit',
          'Confirm the application before approval',
        ),
      ],
    ],
  };

  bool get _isFirst => _step == 0;
  bool get _isLast => _step == _steps.length - 1;
  bool get _isEditing =>
      widget.existingGuardian != null || widget.recordContext != null;
  bool get _editingGuardianProfile => const {
    'APPROVED',
    'ACTIVE',
  }.contains(widget.existingGuardian?.status.toUpperCase());
  final _change = ProfileChangeDraft();
  late bool _makePrimary = widget.makePrimary;
  final _documentChanges = <String, dynamic>{};
  Map<String, dynamic>? _guardianContext;
  Map<String, dynamic>? _preview;
  Map<String, dynamic>? _proposed;
  Map<String, dynamic>? get _approvalData =>
      _editingGuardianProfile ? _guardianContext : widget.recordContext;

  Future<void> _loadGuardianContext() async {
    try {
      final value = await widget.api.guardianChangeContext(
        widget.customSchoolId,
        widget.existingGuardian!.customGuardianId,
      );
      if (mounted) setState(() => _guardianContext = value);
    } catch (error) {
      if (mounted) setState(() => _formError = '$error');
    }
  }

  bool get _needsApproval => _editingGuardianProfile || _placementLocked;

  bool get _hasFinanceSteps =>
      widget.flow == _AdmissionFlowKind.student &&
      (widget.recordContext == null || widget.editApplicationDraft);
  bool get _isStudentApplicationWizard =>
      widget.flow == _AdmissionFlowKind.student && widget.recordContext == null;

  int get _firstIncompleteStudentStep {
    for (var index = 0; index < _reviewStep; index++) {
      if (!_completedStudentSteps.contains(index)) return index;
    }
    return _reviewStep;
  }

  bool get _placementLocked =>
      widget.recordContext != null &&
      !widget.editApplicationDraft &&
      widget.existingStudent?.status.toUpperCase() != 'DRAFT';

  @override
  void initState() {
    super.initState();
    _step = widget.initialStep.clamp(0, _steps.length - 1).toInt();
    _guardianDraft = _GuardianAdmissionDraft();
    _studentDraft = _StudentAdmissionDraft();
    final guardian = widget.existingGuardian;
    if (guardian != null) _guardianDraft.hydrate(guardian);
    if (_editingGuardianProfile) unawaited(_loadGuardianContext());
    final student = widget.existingStudent;
    if (student != null) {
      _studentDraft.hydrate(student);
      final navigation = _isStudentApplicationWizard
          ? _admissionMap(student.rawJson['navigation'])
          : widget.resumeNavigation;
      if (navigation != null) {
        _restoreCompletedStudentSteps(student, navigation);
        _step = _firstIncompleteStudentStep;
      }
    }
    if (_isEditing || _isStudentApplicationWizard) {
      _savedStepStates.addAll(List.generate(_steps.length, _stepDraftState));
    }
    if (_hasFinanceSteps && _step >= _feesStep) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_moveToApplicationReview(_feesStep));
      });
    }
    _financeNote.addListener(() {
      if (_finances?.note != _financeNote.text) _financeDirty = true;
    });
  }

  void _restoreCompletedStudentSteps(
    AdmissionStudent student,
    Map<String, dynamic> navigation,
  ) {
    final storedSteps = _admissionList(
      navigation['completedSteps'],
    ).map(_admissionText).toSet();
    // The backend marks School History alongside the address. A saved
    // first-time student has an empty former school name.
    if (student.rawJson['formerSchoolName'] == null &&
        !storedSteps.contains('DOCUMENTS')) {
      storedSteps.remove('PREVIOUS_SCHOOL');
    }
    for (final (index, code) in _studentStepCodes.indexed) {
      if (storedSteps.contains(code)) _completedStudentSteps.add(index);
    }
  }

  @override
  void dispose() {
    _contentScrollController.dispose();
    _financeNote.dispose();
    _guardianDraft.dispose();
    _studentDraft.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    if (_saving) return;
    if (_hasFinanceSteps && _step == _feesStep) {
      if (_financeNeedsReload) return;
      await _moveToApplicationReview(_reviewStep);
      return;
    }
    if (_hasFinanceSteps && _step == _reviewStep) {
      await _saveApplicationDraft(submit: true);
      return;
    }
    if (_needsApproval) {
      final error = _change.validate(_approvalData);
      if (error != null) {
        setState(() => _formError = error);
        _contentScrollController.jumpTo(0);
        return;
      }
      if (_preview != null) {
        await _submitRecordChanges();
        return;
      }
    }
    if (widget.recordContext != null) {
      await _submitRecordChanges();
      return;
    }
    final selectedStep = _step;
    final stepsToSave = _isEditing
        ? [
            for (var index = 0; index < _steps.length; index++)
              if ((!_editingGuardianProfile && index == selectedStep) ||
                  _stepDraftState(index) != _savedStepStates[index])
                index,
          ]
        : [selectedStep];
    if (stepsToSave.isEmpty && !_makePrimary) {
      setState(() => _formError = 'No guardian details have changed.');
      _contentScrollController.jumpTo(0);
      return;
    }
    for (final index in stepsToSave) {
      _step = index;
      final valid = widget.flow == _AdmissionFlowKind.student
          ? _validateStudentStep()
          : _validateGuardianStep();
      if (!valid) {
        _contentScrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
        return;
      }
    }
    _step = selectedStep;
    if (_editingGuardianProfile) {
      await _submitRecordChanges(guardianSteps: stepsToSave);
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
      _fieldErrors.clear();
    });
    try {
      for (final index in stepsToSave) {
        _step = index;
        await _saveCurrentStep();
        if (!mounted) return;
        if (_isStudentApplicationWizard) _completedStudentSteps.add(index);
        if (_isEditing || _isStudentApplicationWizard) {
          _savedStepStates[index] = _stepDraftState(index);
        }
      }
      final nextStep = _isStudentApplicationWizard
          ? (selectedStep + 1).clamp(0, _firstIncompleteStudentStep).toInt()
          : selectedStep + 1;
      if (_hasFinanceSteps && nextStep == _feesStep) {
        final changed = _changedStudentSteps();
        if (!_validateStudentSteps(changed)) return;
        await _saveChangedApplicationSections(changed);
        if (!mounted) return;
        await _loadApplicationFinances();
        if (mounted) _showStep(_feesStep);
        return;
      }
      if (_isEditing || _isLast) {
        widget.onSaved(_guardianDraft.householdId ?? widget.householdId);
        Navigator.of(context).pop();
        return;
      }
      _showStep(nextStep);
    } on AdmissionsApiException catch (error) {
      if (!mounted) return;
      setState(() => _formError = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _formError = error.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _skipGuardianId() async {
    if (_saving || _guardianDraft.hasSavedProofOfId) return;
    _guardianDraft.skipProofOfId = true;
    try {
      await _next();
    } finally {
      _guardianDraft.skipProofOfId = false;
    }
  }

  List<int> _changedStudentSteps() => [
    for (var index = 0; index < 5; index++)
      if ((_isEditing || _completedStudentSteps.contains(index)) &&
          _stepDraftState(index) != _savedStepStates[index])
        index,
  ];

  Map<String, dynamic> _studentChangeSections(List<int> changedSteps) => {
    for (final index in changedSteps)
      [
        'basic',
        'address',
        'medical',
        'vaccinations',
        'schoolHistory',
      ][index]: switch (index) {
        0 => _studentDraft.basicInfoPayload(
          includePlacement: !_placementLocked,
        ),
        1 => _studentDraft.addressPayload(),
        2 => _studentDraft.medicalPayload(),
        3 => _studentDraft.vaccinationPayload(),
        _ => _studentDraft.previousSchoolPayload(),
      },
  };

  bool _validateStudentSteps(List<int> steps) {
    final selectedStep = _step;
    for (final index in steps) {
      _step = index;
      if (!_validateStudentStep()) {
        if (_contentScrollController.hasClients) {
          _contentScrollController.jumpTo(0);
        }
        return false;
      }
    }
    _step = selectedStep;
    return true;
  }

  Future<void> _saveApplicationDraft({required bool submit}) async {
    if (_saving) return;
    final changedSteps = _changedStudentSteps();
    if (!_validateStudentSteps(changedSteps)) return;
    setState(() {
      _saving = true;
      _formError = null;
      _fieldErrors.clear();
    });
    try {
      final id = _studentDraft.requireStudentId();
      await _saveChangedApplicationSections(changedSteps);
      if (!mounted) return;
      if (changedSteps.contains(0) && _finances != null) {
        await _loadApplicationFinances();
        if (!mounted) return;
      }
      if (_financeDirty) {
        await _persistApplicationFinances();
      }
      if (submit) {
        if (_finances == null ||
            _finances!.draftVersion == null ||
            _finances!.needsReview) {
          throw const AdmissionsApiException(
            'Review Fees & Requirements before submitting.',
          );
        }
        final options = await widget.api.getStudentAdmissionApprovers(
          widget.customSchoolId,
          id,
        );
        if (!mounted) return;
        final approvers = await showAdmissionApproverPicker(
          context: context,
          options: options,
        );
        if (approvers == null || !mounted) return;
        await _submitStudentApplication(id, approvers);
      }
      if (!mounted) return;
      widget.onSaved(widget.householdId);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            submit ? 'Application submitted for approval.' : 'Draft saved.',
          ),
        ),
      );
      Navigator.pop(context);
    } on AdmissionsApiException catch (error) {
      if (mounted) {
        setState(() {
          _formError = error.message;
          if (submit &&
              _step == _reviewStep &&
              error.message.contains("Fees & Requirements")) {
            _step = _feesStep;
            _financeNeedsReload = true;
          }
        });
      }
    } catch (error) {
      if (mounted) setState(() => _formError = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveChangedApplicationSections(List<int> changedSteps) async {
    if (changedSteps.isEmpty) return;
    if (_isStudentApplicationWizard) {
      for (final index in changedSteps) {
        await _saveStudentStep(index);
        if (!mounted) return;
        _savedStepStates[index] = _stepDraftState(index);
      }
      return;
    }
    final id = _studentDraft.requireStudentId();
    final school = widget.customSchoolId;
    final current = await widget.api.getStudentRecordContext(school, id);
    final currentStudent = _admissionMap(current['student']);
    if (_admissionText(currentStudent?['status']).toUpperCase() != 'DRAFT') {
      throw const AdmissionsApiException(
        'This application is no longer a draft. Reopen it to continue.',
      );
    }
    // Documents save separately. Check for concurrent changes to the form sections being saved.
    final savedDraft = _StudentAdmissionDraft()
      ..hydrate(AdmissionStudent.fromJson(currentStudent!));
    try {
      if (changedSteps.any(
        (index) =>
            _stepDraftState(index, student: savedDraft) !=
            _savedStepStates[index],
      )) {
        throw const AdmissionsApiException(
          'This application changed while you were editing. Reopen it before saving.',
        );
      }
    } finally {
      savedDraft.dispose();
    }
    await widget.api.submitStudentRecordChange(school, id, {
      'baseVersion': current['baseVersion'],
      'reason': 'Edited student application draft',
      'draftOnly': true,
      'sections': _studentChangeSections(changedSteps),
    });
    for (final index in changedSteps) {
      _savedStepStates[index] = _stepDraftState(index);
    }
  }

  void _setApplicationFinances(AdmissionFinances finances) {
    _finances = finances;
    _adjustments = [...finances.adjustments];
    _financeNote.text = finances.note;
    _financeDirty = false;
    if (finances.draftVersion != null && !finances.needsReview) {
      _completedStudentSteps.add(_feesStep);
    } else {
      _completedStudentSteps.remove(_feesStep);
    }
  }

  Future<void> _loadApplicationFinances() async {
    final loaded = await widget.api.getAdmissionFinances(
      widget.customSchoolId,
      _studentDraft.requireStudentId(),
    );
    if (mounted &&
        (_financeNeedsReload ||
            !_financeDirty ||
            _finances?.scheduleVersion != loaded.scheduleVersion)) {
      _setApplicationFinances(loaded);
      _financeNeedsReload = false;
    }
  }

  Future<void> _persistApplicationFinances() async {
    final current = _finances;
    if (current == null) return;
    final saved = await widget.api.saveAdmissionFinances(
      widget.customSchoolId,
      _studentDraft.requireStudentId(),
      current.savePayload(_adjustments, _financeNote.text),
    );
    if (mounted) _setApplicationFinances(saved);
  }

  Future<void> _changeApplicationFinances(
    List<AdmissionAdjustment> entries, {
    List<AdmissionGroupExemption>? exemptions,
  }) async {
    final current = _finances;
    if (_saving || current == null) return;
    if (current.groupAdjustments.isEmpty && exemptions == null) {
      setState(() {
        _adjustments = entries;
        _financeDirty = true;
      });
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      // The server recalculates every group amount after changes to the breakdown.
      final saved = await widget.api.saveAdmissionFinances(
        widget.customSchoolId,
        _studentDraft.requireStudentId(),
        current.savePayload(entries, _financeNote.text, exemptions: exemptions),
      );
      if (mounted) setState(() => _setApplicationFinances(saved));
    } on AdmissionsApiException catch (error) {
      if (mounted) {
        setState(() {
          _formError = error.message;
          _financeNeedsReload = true;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _formError = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _moveToApplicationReview(int nextStep) async {
    if (_saving) return;
    final changed = _changedStudentSteps();
    if (!_validateStudentSteps(changed)) return;
    setState(() {
      _saving = true;
      _formError = null;
      _fieldErrors.clear();
    });
    var loadingApplicationReview = false;
    try {
      final scheduleVersion = _finances?.scheduleVersion;
      await _saveChangedApplicationSections(changed);
      if (!mounted) return;
      await _loadApplicationFinances();
      if (!mounted) return;
      if (nextStep == _reviewStep) {
        if (scheduleVersion != _finances?.scheduleVersion) {
          _showStep(_feesStep);
          return;
        }
        if (_financeDirty ||
            _finances?.draftVersion == null ||
            _finances!.needsReview) {
          await _persistApplicationFinances();
        }
        if (!mounted) return;
        loadingApplicationReview = true;
        _applicationReview = await _loadApplicationReview();
      }
      if (mounted) _showStep(nextStep);
    } on AdmissionsApiException catch (error) {
      if (mounted) {
        setState(() {
          _formError = error.message;
          if (nextStep == _reviewStep && !loadingApplicationReview) {
            _financeNeedsReload = true;
          }
        });
      }
    } catch (error) {
      if (mounted) setState(() => _formError = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<_ApplicationReviewData> _loadApplicationReview() async {
    final studentId = _studentDraft.requireStudentId();
    final results = await Future.wait([
      widget.api.getStudentRecordContext(widget.customSchoolId, studentId),
      widget.api.getDefaultMedicalConditions(),
      widget.api.getDefaultVaccinations(),
    ]);
    final recordContext = results[0] as Map<String, dynamic>;
    final rawStudent = _admissionMap(recordContext['student']);
    if (rawStudent == null ||
        _admissionText(rawStudent['customStudentId']) != studentId) {
      throw const AdmissionsApiException(
        'Could not load the saved application details. Try again.',
      );
    }
    return (
      student: AdmissionStudent.fromJson(rawStudent),
      conditionOptions: results[1] as List<AdmissionMedicalConditionOption>,
      vaccinationOptions: results[2] as List<AdmissionVaccinationOption>,
    );
  }

  Map<String, dynamic> _guardianChangeSections(List<int> steps) => {
    if (_makePrimary) 'household-contact': {'primaryGuardian': true},
    for (final index in steps)
      [
        'basic-info',
        'contact-info',
        'address',
        'proof-of-id',
        'occupation',
      ][index]: switch (index) {
        0 => _guardianDraft.basicInfoPayload(
          customSchoolId: widget.customSchoolId,
          customGuardianId: _guardianDraft.requireGuardianId(),
          householdId: widget.householdId ?? _guardianDraft.householdId,
          isPrimary: widget.existingGuardian!.isPrimary,
        ),
        1 => _guardianDraft.contactPayload(),
        2 => _guardianDraft.addressPayload(),
        3 => _guardianDraft.proofOfIdPayload(),
        _ => _guardianDraft.occupationPayload(),
      },
  };

  Future<void> _submitRecordChanges({List<int>? guardianSteps}) async {
    final data = _approvalData!;
    final isGuardian = _editingGuardianProfile;
    final review = _needsApproval && _preview == null;
    final school = widget.customSchoolId;
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      var sections = _proposed;
      if (sections == null) {
        if (isGuardian) {
          sections = _guardianChangeSections(guardianSteps!);
        } else {
          final changed = _changedStudentSteps();
          if (changed.isEmpty && _documentChanges.isEmpty) {
            setState(() => _formError = 'No student details have changed.');
            return;
          }
          if (!_validateStudentSteps(changed)) return;
          sections = {
            ..._studentChangeSections(changed),
            if (_documentChanges.isNotEmpty)
              'documents': Map.of(_documentChanges),
          };
        }
      }

      final body = _change.request(data, sections);
      Map<String, dynamic> result;
      if (isGuardian) {
        result = await widget.api.guardianChange(
          school,
          _guardianDraft.requireGuardianId(),
          body,
          preview: review,
        );
      } else {
        final id = _studentDraft.requireStudentId();
        body['reason'] = _needsApproval
            ? _change.description
            : 'Draft application updated';
        if (!_needsApproval) body['draftOnly'] = true;
        result = review
            ? await widget.api.previewStudentRecordChange(school, id, body)
            : await widget.api.submitStudentRecordChange(school, id, body);
      }
      if (!mounted) return;
      if (review) {
        setState(() {
          _preview = result;
          _proposed = sections;
        });
        _contentScrollController.jumpTo(0);
        return;
      }
      widget.onSaved(
        isGuardian
            ? _guardianDraft.householdId ?? widget.householdId
            : widget.householdId,
      );
      if (!isGuardian) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result['status'] == 'PENDING_APPROVAL'
                  ? 'Changes submitted for approval. The existing record is unchanged.'
                  : 'Student draft saved.',
            ),
          ),
        );
      }
      Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() => _formError = '$error');
        _contentScrollController.jumpTo(0);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _stepDraftState(int index, {_StudentAdmissionDraft? student}) {
    Object options(List<AdmissionLookupOption> values) =>
        values.map((value) => [value.id, value.name]).toList();
    Object answers(Iterable<MapEntry<int, Object>> values) =>
        (values.toList()..sort((left, right) => left.key.compareTo(right.key)))
            .map((entry) => [entry.key, entry.value])
            .toList();
    Object address(_AddressDraft value) => [
      value.houseNumber.text,
      value.streetName.text,
      value.ghanaPostAddress.text,
      value.additionalDirections.text,
      value.latitude.text,
      value.longitude.text,
      value.duration,
      value.useHouseholdAddress,
      value.householdAddressId,
      value.regionId,
      value.districtId,
      value.cityId,
      value.cityName,
    ];
    final g = _guardianDraft;
    final s = student ?? _studentDraft;
    final state = widget.flow == _AdmissionFlowKind.student
        ? switch (index) {
            0 => [
              s.firstName.text,
              s.middleName.text,
              s.lastName.text,
              s.dateOfBirth.text,
              s.gradeLevelId,
              s.streamId,
              s.genderId,
              s.religionId,
              s.countryOfBirthId,
              s.cityOfBirthId,
              s.admissionSource,
              s.admissionSourceOther.text,
              options(s.selectedLanguages),
            ],
            1 => address(s.addressDraft),
            2 => [
              s.medicalVitals.toUpdateJson(),
              answers(s.conditionAnswers.entries),
              answers(
                s.conditionNotes.entries
                    .where(
                      (entry) =>
                          s.conditionAnswers[entry.key] == true &&
                          entry.value.text.trim().isNotEmpty,
                    )
                    .map(
                      (entry) => MapEntry(entry.key, entry.value.text.trim()),
                    ),
              ),
              s.medicalAllergies.toList(),
              s.foodAllergies.toList(),
              s.environmentalAllergies.toList(),
            ],
            3 => [
              answers(
                s.vaccinationStatuses.entries.where(
                  (entry) => entry.value != 'NOT_ANSWERED',
                ),
              ),
              answers(
                s.vaccinationDates.entries
                    .where(
                      (entry) =>
                          s.vaccinationStatuses[entry.key] == 'YES' &&
                          entry.value.text.trim().isNotEmpty,
                    )
                    .map(
                      (entry) => MapEntry(entry.key, entry.value.text.trim()),
                    ),
              ),
              answers(
                s.vaccinationNotes.entries
                    .where(
                      (entry) =>
                          vaccinationAnswer(s.vaccinationStatuses[entry.key]) !=
                              null &&
                          entry.value.text.trim().isNotEmpty,
                    )
                    .map(
                      (entry) => MapEntry(entry.key, entry.value.text.trim()),
                    ),
              ),
            ],
            4 => [
              s.firstTimeStudent,
              s.previousSchoolName.text,
              s.previousSchoolLocation.text,
              s.previousSchoolFees.text,
              s.lastGradeAttended.text,
              s.reasonForLeavingChoice,
              s.reasonForLeaving.text,
              options(s.selectedSkillsAndInterests),
            ],
            _ => const [],
          }
        : switch (index) {
            0 => [
              g.title.text,
              g.firstName.text,
              g.lastName.text,
              g.dob.day,
              g.dob.month,
              g.dob.year.text,
              g.genderId,
              g.nationalityId,
              g.religionId,
              g.relationship,
              options(g.selectedLanguages),
            ],
            1 => [
              g.phoneNumbers
                  .map((phone) => [phone.number.text, phone.network])
                  .toList(),
              g.workPhone.text,
              g.workPhoneNetwork,
              g.emailAddresses.map((email) => email.text).toList(),
              g.socialAccounts
                  .map((account) => [account.platformId, account.handle.text])
                  .toList(),
            ],
            2 => address(g.addressDraft),
            3 => [
              g.skipProofOfId,
              g.proofOfIdTypeId,
              g.idNumber.text,
              g.issueDate.text,
              g.expiryDate.text,
              g.proofCountryId,
              g.proofLocationDraft.cityId,
              g.proofLocationDraft.cityName,
            ],
            4 => [options(g.selectedOccupations)],
            _ => const [],
          };
    return jsonEncode(state);
  }

  bool _canGoToStep(int index) =>
      !_saving &&
      index != _step &&
      (_isEditing ||
          (_isStudentApplicationWizard &&
              (_completedStudentSteps.contains(index) ||
                  index == _firstIncompleteStudentStep)));

  void _goToStep(int index) {
    if (!_canGoToStep(index)) return;
    if (_hasFinanceSteps && index >= _feesStep) {
      unawaited(
        _moveToApplicationReview(
          index == _reviewStep && _finances == null ? _feesStep : index,
        ),
      );
      return;
    }
    _showStep(index);
  }

  void _showStep(int index) {
    setState(() {
      _preview = null;
      _proposed = null;
      _step = index;
      _formError = null;
      _fieldErrors.clear();
      _liveValidationStep = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_contentScrollController.hasClients) {
        _contentScrollController.jumpTo(0);
      }
    });
  }

  bool _validateStudentStep() => _validateStep(_studentStepErrors());

  bool _validateGuardianStep() => _validateStep(_guardianStepErrors());

  bool _validateStep(Map<String, String> errors) {
    _liveValidationStep = errors.isEmpty ? null : _step;
    _updateFieldErrors(errors);
    return errors.isEmpty;
  }

  void _updateFieldErrors(Map<String, String> errors) {
    if (errors.length == _fieldErrors.length &&
        errors.entries.every(
          (entry) => _fieldErrors[entry.key] == entry.value,
        )) {
      return;
    }
    setState(() {
      _fieldErrors
        ..clear()
        ..addAll(errors);
      _formError = errors.isEmpty ? null : errors.values.first;
    });
  }

  void _scheduleStepValidation() {
    if (_saving || _liveValidationStep != _step || _validationUpdateScheduled) {
      return;
    }
    final step = _step;
    _validationUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _validationUpdateScheduled = false;
      if (!mounted || _saving || _step != step || _liveValidationStep != step) {
        return;
      }
      _updateFieldErrors(
        widget.flow == _AdmissionFlowKind.student
            ? _studentStepErrors()
            : _guardianStepErrors(),
      );
    });
  }

  Map<String, String> _studentStepErrors() {
    final errors = <String, String>{};
    switch (_step) {
      case 0:
        if (!_placementLocked) {
          if (_studentDraft.gradeLevelId == null) {
            errors['grade'] = 'Select the grade the student is applying for.';
          } else if (_studentDraft.streamId == null) {
            errors['section'] = 'Select a section in the chosen grade.';
          }
        }
        if (_studentDraft.firstName.text.trim().isEmpty) {
          errors['firstName'] = 'Enter the student\'s first name.';
        }
        if (_studentDraft.lastName.text.trim().isEmpty) {
          errors['lastName'] = 'Enter the student\'s last name.';
        }
        if (_studentDraft.dateOfBirth.text.trim().isEmpty) {
          errors['dateOfBirth'] = 'Select the student\'s date of birth.';
        }
        if (_studentDraft.genderId == null) {
          errors['gender'] = 'Select the student\'s gender.';
        }
        if (_studentDraft.religionId == null) {
          errors['religion'] = 'Select the student\'s religion.';
        }
        if (_studentDraft.selectedLanguages.isEmpty) {
          errors['languages'] = 'Select at least one language.';
        }
        if (_studentDraft.customStudentId == null &&
            _studentDraft.admissionSource.isEmpty) {
          errors['admissionSource'] =
              'Select how the family first heard about the school.';
        }
        if (_studentDraft.admissionSource == _otherAdmissionSource &&
            _studentDraft.admissionSourceOther.text.trim().isEmpty) {
          errors['admissionSourceOther'] =
              'Enter how the family first heard about the school.';
        }
      case 4:
        if (!_studentDraft.firstTimeStudent) {
          if (_studentDraft.previousSchoolName.text.trim().isEmpty) {
            errors['previousSchoolName'] = 'Enter the previous school name.';
          }
          if (_studentDraft.lastGradeAttended.text.trim().isEmpty) {
            errors['lastGrade'] = 'Select the last grade attended.';
          }
          if (_studentDraft.previousSchoolFees.text.trim().isEmpty) {
            errors['previousSchoolFees'] = 'Enter the previous school fees.';
          }
          if (_studentDraft.previousSchoolLocation.text.trim().isEmpty) {
            errors['previousSchoolLocation'] =
                'Enter the previous school address.';
          }
          if (_studentDraft.reasonForLeavingChoice.isEmpty) {
            errors['reasonForLeaving'] =
                'Select the reason the student left the previous school.';
          }
          if (_studentDraft.reasonForLeavingChoice == _otherLeavingReason &&
              _studentDraft.reasonForLeaving.text.trim().isEmpty) {
            errors['reasonForLeavingNote'] =
                'Enter the student\'s reason for leaving.';
          }
        }
    }
    return errors;
  }

  Map<String, String> _guardianStepErrors() {
    final errors = <String, String>{};
    switch (_step) {
      case 0:
        if (_guardianDraft.title.text.trim().isEmpty) {
          errors['title'] = 'Select the guardian\'s title.';
        }
        if (_guardianDraft.genderId == null) {
          errors['gender'] = 'Select the guardian\'s gender.';
        }
        if (_guardianDraft.firstName.text.trim().isEmpty) {
          errors['firstName'] = 'Enter the guardian\'s first name.';
        }
        if (_guardianDraft.lastName.text.trim().isEmpty) {
          errors['lastName'] = 'Enter the guardian\'s last name.';
        }
        final dobError = _guardianDraft.dob.validationError();
        if (dobError != null) errors['dateOfBirth'] = dobError;
        if (_guardianDraft.relationship.trim().isEmpty ||
            _guardianDraft.relationship == 'Select relationship') {
          errors['relationship'] = 'Select the guardian\'s relationship.';
        }
        if (_guardianDraft.nationalityId == null) {
          errors['nationality'] = 'Select the guardian\'s nationality.';
        }
        if (_guardianDraft.religionId == null) {
          errors['religion'] = 'Select the guardian\'s religion.';
        }
        if (_guardianDraft.selectedLanguages.isEmpty) {
          errors['languages'] = 'Select at least one language.';
        }
      case 1:
        final personalPhones = _guardianDraft.phoneNumbers
            .where((phone) => phone.number.text.trim().isNotEmpty)
            .toList();
        if (personalPhones.isEmpty &&
            _guardianDraft.workPhone.text.trim().isEmpty) {
          errors['phones'] = 'Enter at least one guardian phone number.';
        }
        if (personalPhones.any((phone) => phone.network.trim().isEmpty)) {
          errors['phones'] = 'Select a network for every phone number.';
        }
        if (_editingGuardianProfile &&
            _guardianDraft.phoneNumbers.first.number.text.trim().isEmpty &&
            (personalPhones.isNotEmpty || widget.existingGuardian!.phone.isNotEmpty)) {
          errors['phones'] = 'Enter the primary phone number.';
        }
        if (_guardianDraft.enteredEmails.any(
          (email) => !_isValidEmailAddress(email),
        )) {
          errors['emails'] = 'Enter a valid email address.';
        }
        final incompleteSocial = _guardianDraft.socialAccounts.any((account) {
          final hasPlatform = account.platformId != null;
          final hasHandle = account.handle.text.trim().isNotEmpty;
          return hasPlatform != hasHandle;
        });
        if (incompleteSocial) {
          errors['socialMedia'] =
              'Select a platform and enter its handle or URL.';
        }
      case 2:
        final address = _guardianDraft.addressDraft;
        if (address.regionId == null) errors['region'] = 'Select a region.';
        if (address.districtId == null) {
          errors['district'] = 'Select a district.';
        }
        if (address.cityId == null && address.cityName.trim().isEmpty) {
          errors['city'] = 'Enter a city or town.';
        }
        if (address.houseNumber.text.trim().isEmpty) {
          errors['houseNumber'] = 'Enter the house number.';
        }
        if (address.ghanaPostAddress.text.trim().isEmpty) {
          errors['ghanaPostAddress'] = 'Enter the Ghana Post address.';
        }
        if (address.additionalDirections.text.trim().isEmpty) {
          errors['additionalDirections'] = 'Enter additional directions.';
        }
        if (address.duration.trim().isEmpty) {
          errors['duration'] = 'Select how long the guardian has lived here.';
        }
      case 3:
        if (_guardianDraft.shouldSkipProofOfId) break;
        if (_guardianDraft.proofOfIdTypeId == null) {
          errors['proofOfIdType'] = 'Select the ID type.';
        }
        if (_guardianDraft.idNumber.text.trim().isEmpty) {
          errors['idNumber'] = 'Enter the ID number.';
        }
        if (_guardianDraft.issueDate.text.trim().isEmpty) {
          errors['issueDate'] = 'Select the ID issue date.';
        }
        if (_guardianDraft.expiryDate.text.trim().isEmpty) {
          errors['expiryDate'] = 'Select the ID expiry date.';
        }
        if (_guardianDraft.proofCountryId == null) {
          errors['proofCountry'] = 'Select the country of issue.';
        }
        final issueCity = _guardianDraft.proofLocationDraft;
        if (issueCity.cityId == null && issueCity.cityName.trim().isEmpty) {
          errors['proofCity'] = 'Enter the city of issue.';
        } else if (issueCity.cityName.trim().length > 255) {
          errors['proofCity'] = 'Use 255 characters or fewer.';
        }
      case 4:
        if (_guardianDraft.selectedOccupations.isEmpty) {
          errors['occupations'] = 'Select at least one occupation.';
        }
    }
    return errors;
  }

  Future<void> _saveCurrentStep() async {
    if (widget.flow == _AdmissionFlowKind.student) {
      await _saveStudentStep(_step);
    } else {
      await _saveGuardianStep();
    }
  }

  Future<void> _saveGuardianStep() async {
    final customGuardianId = _guardianDraft.customGuardianId;
    switch (_step) {
      case 0:
        final saved = customGuardianId == null
            ? await widget.api.createGuardian(
                additionalGuardian:
                    widget.flow == _AdmissionFlowKind.additionalGuardian,
                customSchoolId: widget.customSchoolId,
                householdId: widget.householdId,
                body: _guardianDraft.basicInfoPayload(
                  customSchoolId: widget.customSchoolId,
                  householdId: widget.householdId,
                  isPrimary:
                      widget.existingGuardian?.isPrimary ??
                      widget.flow == _AdmissionFlowKind.primaryGuardian,
                ),
              )
            : await widget.api.updateGuardianStep(
                customSchoolId: widget.customSchoolId,
                customGuardianId: customGuardianId,
                step: 'basic-info',
                body: _guardianDraft.basicInfoPayload(
                  customSchoolId: widget.customSchoolId,
                  householdId: widget.householdId ?? _guardianDraft.householdId,
                  isPrimary:
                      widget.existingGuardian?.isPrimary ??
                      widget.flow == _AdmissionFlowKind.primaryGuardian,
                  customGuardianId: customGuardianId,
                ),
              );
        _guardianDraft.applySaved(saved);
      case 1:
        await widget.api.updateGuardianStep(
          customSchoolId: widget.customSchoolId,
          customGuardianId: _guardianDraft.requireGuardianId(),
          step: 'contact-info',
          body: _guardianDraft.contactPayload(),
        );
      case 2:
        await widget.api.updateGuardianStep(
          customSchoolId: widget.customSchoolId,
          customGuardianId: _guardianDraft.requireGuardianId(),
          step: 'address',
          body: _guardianDraft.addressPayload(),
        );
      case 3:
        final body = _guardianDraft.proofOfIdPayload();
        await widget.api.updateGuardianStep(
          customSchoolId: widget.customSchoolId,
          customGuardianId: _guardianDraft.requireGuardianId(),
          step: 'proof-of-id',
          body: body,
        );
        _guardianDraft.hasSavedProofOfId = body['skipped'] != true;
      case 4:
        final guardianId = _guardianDraft.requireGuardianId();
        await widget.api.updateGuardianStep(
          customSchoolId: widget.customSchoolId,
          customGuardianId: guardianId,
          step: 'occupation',
          body: _guardianDraft.occupationPayload(),
        );
        if (!_editingGuardianProfile) {
          await widget.api.completeGuardianReview(
            customSchoolId: widget.customSchoolId,
            customGuardianId: guardianId,
          );
        }
    }
  }

  Future<void> _saveStudentStep(int step) async {
    final householdId = widget.householdId ?? _guardianDraft.householdId;
    if (householdId == null) {
      throw const AdmissionsApiException(
        'Create or open a household before adding a student.',
      );
    }
    final customStudentId = _studentDraft.customStudentId;
    switch (step) {
      case 0:
        final body = _studentDraft.basicInfoPayload(includePlacement: true);
        final saved = customStudentId == null
            ? await widget.api.createStudent(
                customSchoolId: widget.customSchoolId,
                householdId: householdId,
                body: body,
              )
            : await widget.api.updateStudentBasicInfo(
                customSchoolId: widget.customSchoolId,
                householdId: householdId,
                customStudentId: customStudentId,
                body: body,
              );
        _studentDraft.applySaved(saved);
        // The creation endpoint does not currently persist religion and
        // languages. Apply the complete basic-info contract immediately so a
        // newly created draft hydrates exactly like a later edit.
        if (customStudentId == null) {
          await widget.api.updateStudentBasicInfo(
            customSchoolId: widget.customSchoolId,
            householdId: householdId,
            customStudentId: _studentDraft.requireStudentId(),
            body: body,
          );
        }
      case 1:
        await widget.api.updateStudentAddress(
          customSchoolId: widget.customSchoolId,
          householdId: householdId,
          customStudentId: _studentDraft.requireStudentId(),
          body: _studentDraft.addressPayload(),
        );
      case 2:
        await widget.api.updateStudentMedicalCondition(
          customSchoolId: widget.customSchoolId,
          householdId: householdId,
          customStudentId: _studentDraft.requireStudentId(),
          body: _studentDraft.medicalPayload(),
        );
      case 3:
        await widget.api.updateStudentVaccinations(
          customSchoolId: widget.customSchoolId,
          householdId: householdId,
          customStudentId: _studentDraft.requireStudentId(),
          body: _studentDraft.vaccinationPayload(),
        );
      case 4:
        await widget.api.updateStudentPreviousSchool(
          customSchoolId: widget.customSchoolId,
          customStudentId: _studentDraft.requireStudentId(),
          body: _studentDraft.previousSchoolPayload(),
        );
      case 5:
        await widget.api.completeStudentDocuments(
          customSchoolId: widget.customSchoolId,
          customStudentId: _studentDraft.requireStudentId(),
        );
    }
  }

  Future<void> _submitStudentApplication(
    String studentId,
    List<int> approvers,
  ) async {
    await widget.api.completeStudentDocuments(
      customSchoolId: widget.customSchoolId,
      customStudentId: studentId,
    );
    final submitted = await widget.api.completeStudentReview(
      customSchoolId: widget.customSchoolId,
      customStudentId: studentId,
      financeDraftVersion: _finances!.draftVersion!,
      approverIds: approvers,
    );
    if (!_isSubmittedAdmission(submitted.status)) {
      throw const AdmissionsApiException(
        'This application is still a draft. Check the previous steps and submit again.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.flow == _AdmissionFlowKind.student
        ? widget.editApplicationDraft
              ? 'Edit student application'
              : _isEditing
              ? 'Edit Student'
              : widget.existingStudent == null
              ? 'Add Student'
              : 'Continue student application'
        : widget.existingGuardian == null
        ? 'Add Guardian'
        : 'Edit Guardian';
    return Material(
      color: const Color(0xFFF8FAFB),
      child: SizedBox(
        width: 520,
        height: double.infinity,
        child: Column(
          children: [
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Semantics(
                          header: true,
                          child: Text.rich(
                            TextSpan(
                              text: 'Step ${_step + 1} of ${_steps.length} — ',
                              children: [
                                TextSpan(
                                  text: _steps[_step].title,
                                  style: const TextStyle(
                                    color: AppColors.text,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFF3F6F8),
                      foregroundColor: AppColors.muted,
                      fixedSize: const Size(34, 34),
                    ),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            _DrawerStepStrip(
              steps: _steps,
              current: _step,
              completedSteps: widget.flow == _AdmissionFlowKind.student
                  ? _completedStudentSteps
                  : {
                      if (!_isEditing)
                        for (var i = 0; i < _step; i++) i,
                    },
              canSelect: _canGoToStep,
              onStepSelected: _goToStep,
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: _contentScrollController,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
                child: Column(
                  children: [
                    if (_formError != null) ...[
                      _LookupErrorBox(message: _formError!),
                      const SizedBox(height: 12),
                    ],
                    if (_needsApproval) ...[
                      if (_approvalData case final data?)
                        ProfileChangeFields(
                          key: const Key('student-edit-approval-notice'),
                          record: _editingGuardianProfile
                              ? 'guardian'
                              : 'student',
                          draft: _change,
                          data: data,
                          enabled: !_saving,
                          onChanged: () => setState(() => _formError = null),
                        )
                      else if (_formError == null)
                        const LinearProgressIndicator()
                      else
                        TextButton(
                          onPressed: _loadGuardianContext,
                          child: const Text('Retry'),
                        ),
                      if (_editingGuardianProfile &&
                          !widget.existingGuardian!.isPrimary &&
                          _step == 0 &&
                          _preview == null)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Make primary guardian'),
                          subtitle: const Text(
                            'This will replace the primary contact for this household after approval.',
                          ),
                          value: _makePrimary,
                          onChanged: _saving
                              ? null
                              : (value) => setState(
                                  () => _makePrimary = value == true,
                                ),
                        ),
                      const Divider(height: 28),
                    ],
                    if (widget.recordContext?['applicationReturnNote']
                        case final String note when note.isNotEmpty) ...[
                      _ApplicationReviewNote(
                        title: 'Returned for changes',
                        note: note,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_preview case final preview?)
                      RecordChangeReview(preview: preview, sections: _proposed!)
                    else if (widget.flow != _AdmissionFlowKind.student ||
                        _step == 0 ||
                        _step == 4)
                      NotificationListener<_AdmissionDraftChanged>(
                        onNotification: (_) {
                          _scheduleStepValidation();
                          return true;
                        },
                        child: Form(
                          key: ValueKey('admission-step-form-$_step'),
                          onChanged: _scheduleStepValidation,
                          child: _buildStepContent(),
                        ),
                      )
                    else
                      _buildStepContent(),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  Text(
                    '${_step + 1} / ${_steps.length}',
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (!_editingGuardianProfile &&
                            widget.flow != _AdmissionFlowKind.student &&
                            _step == 3 &&
                            !_guardianDraft.hasSavedProofOfId)
                          TextButton(
                            onPressed: _saving ? null : _skipGuardianId,
                            child: const Text('Skip for now'),
                          ),
                        if (!_isFirst || _preview != null)
                          OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () => _showStep(
                                    _preview == null ? _step - 1 : _step,
                                  ),
                            child: const Text('Back'),
                          ),
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Cancel'),
                        ),
                        if (widget.editApplicationDraft) ...[
                          OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () => _saveApplicationDraft(submit: false),
                            child: const Text('Save draft'),
                          ),
                          FilledButton(
                            onPressed:
                                _saving ||
                                    (_step == _feesStep && _financeNeedsReload)
                                ? null
                                : _step == _reviewStep
                                ? () => _saveApplicationDraft(submit: true)
                                : () => _moveToApplicationReview(
                                    _step == _feesStep
                                        ? _reviewStep
                                        : _feesStep,
                                  ),
                            child: Text(
                              _saving
                                  ? 'Saving...'
                                  : _step == _reviewStep
                                  ? 'Submit for approval'
                                  : _step == _feesStep
                                  ? 'Review & Submit'
                                  : 'Fees & Requirements',
                            ),
                          ),
                        ] else
                          FilledButton.icon(
                            onPressed:
                                _saving ||
                                    (_step == _feesStep && _financeNeedsReload)
                                ? null
                                : _next,
                            icon: Icon(
                              _saving
                                  ? Icons.hourglass_top_rounded
                                  : _isEditing || _isLast
                                  ? Icons.check_rounded
                                  : Icons.arrow_forward_rounded,
                            ),
                            label: Text(
                              _saving
                                  ? 'Saving...'
                                  : _preview != null
                                  ? 'Submit for approval'
                                  : _needsApproval
                                  ? 'Review changes'
                                  : _isEditing
                                  ? 'Save changes'
                                  : (_step == _feesStep && _hasFinanceSteps
                                        ? 'Review & Submit'
                                        : _isLast
                                        ? widget.flow ==
                                                  _AdmissionFlowKind.student
                                              ? 'Submit for approval'
                                              : 'Save guardian'
                                        : 'Continue'),
                            ),
                          ),
                      ],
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

  Widget _buildStepContent() {
    final title = _steps[_step].title;
    return switch (title) {
      'Guardian info' => _GuardianBasicInfoForm(
        api: widget.api,
        customSchoolId: widget.customSchoolId,
        draft: _guardianDraft,
        showInvitationNote: !_editingGuardianProfile,
        errors: _fieldErrors,
      ),
      'Guardian contact' => _GuardianContactForm(
        api: widget.api,
        draft: _guardianDraft,
        existingProfile: _editingGuardianProfile ? widget.existingGuardian : null,
        errors: _fieldErrors,
      ),
      'Guardian address' => _GuardianAddressForm(
        school: widget.customSchoolId,
        householdId: _guardianDraft.householdId ?? widget.householdId,
        guardianId: _guardianDraft.customGuardianId,
        api: widget.api,
        draft: _guardianDraft.addressDraft,
        errors: _fieldErrors,
      ),
      'Guardian ID' => _GuardianProofOfIdForm(
        api: widget.api,
        draft: _guardianDraft,
        errors: _fieldErrors,
      ),
      'Occupation' => _GuardianOccupationForm(
        api: widget.api,
        draft: _guardianDraft,
        errors: _fieldErrors,
      ),
      'Basic Info' => _StudentBasicInfoForm(
        api: widget.api,
        customSchoolId: widget.customSchoolId,
        draft: _studentDraft,
        errors: _fieldErrors,
        placementLocked: _placementLocked,
      ),
      'Student Address' => _StudentAddressForm(
        school: widget.customSchoolId,
        householdId: widget.householdId ?? _guardianDraft.householdId,
        api: widget.api,
        draft: _studentDraft.addressDraft,
      ),
      'Medical' => _StudentMedicalForm(api: widget.api, draft: _studentDraft),
      'Vaccinations' => _StudentVaccinationForm(
        api: widget.api,
        draft: _studentDraft,
      ),
      'School History' => _PreviousSchoolForm(
        api: widget.api,
        customSchoolId: widget.customSchoolId,
        draft: _studentDraft,
        errors: _fieldErrors,
      ),
      'Documents' => StudentDocumentsPanel(
        api: widget.api,
        customSchoolId: widget.customSchoolId,
        customStudentId: _studentDraft.requireStudentId(),
        proposed: _placementLocked ? _documentChanges : null,
      ),
      'Fees & Requirements' => _buildApplicationFinances(),
      'Review & Submit' => switch (_applicationReview) {
        final review? => _StudentApplicationReview(
          review: review,
          onEditStep: _saving ? null : _goToStep,
          fees: _buildApplicationFinances(reviewing: true),
        ),
        null => _buildApplicationFinances(),
      },
      _ => const SizedBox.shrink(),
    };
  }

  Widget _buildApplicationFinances({bool reviewing = false}) {
    final finances = _finances;
    if (finances == null) {
      return OutlinedButton(
        onPressed: _saving ? null : () => _moveToApplicationReview(_feesStep),
        child: const Text('Load fees and requirements'),
      );
    }
    final panel = AdmissionFinancePanel(
      finances: finances,
      adjustments: _adjustments,
      note: _financeNote.text,
      readOnly: reviewing || _saving,
      noteController: reviewing || _saving || _financeNeedsReload
          ? null
          : _financeNote,
      onAdjustmentsChanged: reviewing || _financeNeedsReload
          ? null
          : (entries) => _changeApplicationFinances(entries),
      onGroupExemptionsChanged: reviewing || _saving || _financeNeedsReload
          ? null
          : (exemptions) => _changeApplicationFinances(
              _adjustments,
              exemptions: exemptions,
            ),
    );
    if (reviewing) {
      return _ApplicantSectionCard(
        title: 'Fees & Requirements',
        onEdit: _saving ? null : () => _goToStep(_feesStep),
        child: panel,
      );
    }
    return _DrawerFormSection(
      title: 'Fees & Requirements',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          panel,
          if (_financeNeedsReload)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _saving
                    ? null
                    : () async {
                        setState(() => _financeDirty = false);
                        await _moveToApplicationReview(_feesStep);
                      },
                icon: const Icon(Icons.refresh),
                label: const Text('Reload breakdown'),
              ),
            ),
        ],
      ),
    );
  }
}

typedef _ApplicationReviewData = ({
  AdmissionStudent student,
  List<AdmissionMedicalConditionOption> conditionOptions,
  List<AdmissionVaccinationOption> vaccinationOptions,
});

class _StudentApplicationReview extends StatelessWidget {
  const _StudentApplicationReview({
    required this.review,
    required this.onEditStep,
    required this.fees,
  });

  final _ApplicationReviewData review;
  final ValueChanged<int>? onEditStep;
  final Widget fees;

  @override
  Widget build(BuildContext context) {
    final student = review.student;
    final raw = student.rawJson;
    final documents = _admissionList(raw['documents'])
        .whereType<Map<String, dynamic>>()
        .map(AdmissionStudentDocument.fromJson)
        .where((document) => document.status.toUpperCase() != 'DELETED')
        .toList();
    final sections = <(String, Widget)>[
      ('Basic Info', _basicInfo(student)),
      ('Student Address', _address(_admissionMap(raw['address']))),
      (
        'Medical',
        _ApplicantMedicalContent(
          student: student,
          conditionOptions: review.conditionOptions,
        ),
      ),
      (
        'Vaccinations',
        _ApplicantVaccinationContent(
          student: student,
          vaccinationOptions: review.vaccinationOptions,
        ),
      ),
      ('School History', _ApplicantSchoolHistory(student: student)),
      ('Documents', _ApplicantDocuments(documents: documents)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, (title, child)) in sections.indexed) ...[
          _ApplicantSectionCard(
            title: title,
            onEdit: onEditStep == null ? null : () => onEditStep!(index),
            child: child,
          ),
          const SizedBox(height: 10),
        ],
        fees,
      ],
    );
  }

  Widget _basicInfo(AdmissionStudent student) {
    final raw = student.rawJson;
    final country = _admissionMap(raw['countryOfBirth']);
    final city = _admissionMap(raw['cityOfBirth']);
    final religion = _admissionMap(raw['religion']);
    final languages = _admissionList(raw['languageSpoken'])
        .map(_lookupOptionFromValue)
        .map((language) => language.name)
        .where((name) => name.isNotEmpty)
        .join(', ');
    final source = _admissionText(
      raw['admissionSourceCode'] ?? raw['admissionSource'],
    );
    final sourceDetails = _admissionText(raw['admissionSourceOther']);
    return _ApplicantDetailGrid(
      minTwoColumnWidth: 360,
      fields: [
        ('Student name', _applicationDetailValue(student.displayName)),
        ('Class and section', student.classAndSectionLabel),
        ('Date of birth', _formatDateText(student.dateOfBirth)),
        ('Gender', _applicationDetailValue(student.gender)),
        (
          'Country of birth',
          _applicationDetailValue(country?['countryName'] ?? country?['name']),
        ),
        ('City of birth', _applicationDetailValue(city?['name'])),
        (
          'Religion',
          _applicationDetailValue(
            religion?['religionName'] ?? religion?['name'],
          ),
        ),
        ('Languages spoken', _applicationDetailValue(languages)),
        (
          'Admission source',
          sourceDetails.isNotEmpty
              ? 'Other · $sourceDetails'
              : _applicationDetailValue(
                  _admissionSourceOptions[source] ?? source,
                ),
        ),
      ],
    );
  }

  Widget _address(Map<String, dynamic>? address) {
    if (address == null || address.isEmpty) {
      return const Text('No student address recorded.');
    }
    final street = _stringList([
      address['houseNumber'],
      address['streetName'],
    ]).join(' ');
    final gps = _admissionMap(address['gpsLocation']);
    final latitude = double.tryParse(_admissionText(gps?['latitude']));
    final longitude = double.tryParse(_admissionText(gps?['longitude']));
    final city = _admissionMap(address['city']);
    final district = _admissionMap(address['district']);
    final region = _admissionMap(address['region']);
    return _ApplicantDetailGrid(
      minTwoColumnWidth: 360,
      fields: [
        ('Street address', _applicationDetailValue(street)),
        (
          'City or town',
          _applicationDetailValue(city?['name'] ?? address['cityName']),
        ),
        (
          'District',
          _applicationDetailValue(district?['name'] ?? address['districtName']),
        ),
        (
          'Region',
          _applicationDetailValue(region?['name'] ?? address['regionName']),
        ),
        (
          'GhanaPost address',
          _applicationDetailValue(address['ghanaPostAddress']),
        ),
        (
          'Time at this address',
          _applicationDetailValue(address['howLongStayedInCurrentAddress']),
        ),
        (
          'Additional directions',
          _applicationDetailValue(address['additionalDirection']),
        ),
        if (latitude != null &&
            longitude != null &&
            (latitude != 0 || longitude != 0))
          ('GPS coordinates', '$latitude, $longitude'),
      ],
    );
  }
}

class _DrawerStepStrip extends StatelessWidget {
  const _DrawerStepStrip({
    required this.steps,
    required this.current,
    required this.completedSteps,
    required this.canSelect,
    required this.onStepSelected,
  });

  final List<_AdmissionFormStep> steps;
  final int current;
  final Set<int> completedSteps;
  final bool Function(int) canSelect;
  final ValueChanged<int> onStepSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(13, 6, 13, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (var index = 0; index < steps.length; index++)
            _DrawerStepPill(
              index: index,
              label: steps[index].title,
              active: index == current,
              done: completedSteps.contains(index),
              onTap: canSelect(index) ? () => onStepSelected(index) : null,
            ),
        ],
      ),
    );
  }
}

class _DrawerStepPill extends StatelessWidget {
  const _DrawerStepPill({
    required this.index,
    required this.label,
    required this.active,
    required this.done,
    this.onTap,
  });

  final int index;
  final String label;
  final bool active;
  final bool done;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final activeOrDone = active || done;
    return Material(
      color: active ? AppColors.greenSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        key: Key('admission-drawer-step-$index'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: activeOrDone ? AppColors.green : Colors.white,
                  border: Border.all(
                    color: activeOrDone
                        ? AppColors.green
                        : const Color(0xFFD7E0E7),
                    width: 1.4,
                  ),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: done
                    ? const Icon(
                        Icons.check_rounded,
                        size: 12,
                        color: Colors.white,
                      )
                    : Text(
                        '${index + 1}',
                        style: TextStyle(
                          color: active ? Colors.white : AppColors.muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: active || onTap != null
                        ? AppColors.text
                        : AppColors.muted,
                    fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Kept briefly while the admissions household screen settles into the new
// workspace design.
// ignore: unused_element
class _HouseholdHeroCard extends StatelessWidget {
  const _HouseholdHeroCard({required this.household});

  final _HouseholdRecord household;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          spacing: 18,
          runSpacing: 14,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: AppColors.greenSoft,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.home_work_rounded,
                color: AppColors.green,
                size: 34,
              ),
            ),
            SizedBox(
              width: 430,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    household.householdName,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${household.primaryGuardian} · ${household.phone} · Started ${household.started}',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                  if (household.isPreview) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Preview household: use Add student to inspect the student admission form fields.',
                      style: TextStyle(
                        color: AppColors.amber,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            _StatusPill(label: household.status, color: household.statusColor),
          ],
        ),
      ),
    );
  }
}

// ignore: unused_element
class _HouseholdActionCards extends StatelessWidget {
  const _HouseholdActionCards({
    required this.household,
    required this.customSchoolId,
    required this.api,
  });

  final _HouseholdRecord household;
  final String customSchoolId;
  final AdmissionsApiClient api;

  @override
  Widget build(BuildContext context) {
    return _ResponsiveCardGrid(
      children: [
        _HouseholdActionCard(
          icon: Icons.person_add_alt_1_rounded,
          title: 'Add guardian',
          subtitle: 'Add another parent or guardian to this household.',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _AdmissionFlowScreen(
                flow: _AdmissionFlowKind.additionalGuardian,
                householdName: household.householdName,
                householdId: household.householdId,
                customSchoolId: customSchoolId,
                api: api,
              ),
            ),
          ),
        ),
        _HouseholdActionCard(
          icon: Icons.school_rounded,
          title: 'Add student',
          subtitle:
              'Start a separate student application under this household.',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _AdmissionFlowScreen(
                flow: _AdmissionFlowKind.student,
                householdName: household.householdName,
                householdId: household.householdId,
                customSchoolId: customSchoolId,
                api: api,
              ),
            ),
          ),
        ),
        _HouseholdActionCard(
          icon: Icons.fact_check_rounded,
          title: 'Review household',
          subtitle: 'Check guardian and student setup before approval.',
          onTap: () {},
        ),
      ],
    );
  }
}

class _HouseholdActionCard extends StatelessWidget {
  const _HouseholdActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.greenSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: AppColors.green),
              ),
              const SizedBox(width: 14),
              Expanded(child: _TwoLine(title, subtitle)),
              const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

// ignore: unused_element
class _HouseholdDashboardGrid extends StatelessWidget {
  const _HouseholdDashboardGrid({
    required this.household,
    required this.guardians,
    required this.students,
  });

  final _HouseholdRecord household;
  final List<AdmissionGuardian> guardians;
  final List<AdmissionStudent> students;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoColumns = constraints.maxWidth >= 980;
        final guardianPanel = _HouseholdGuardiansPanel(guardians: guardians);
        final studentPanel = _HouseholdStudentsPanel(students: students);
        if (!twoColumns) {
          return Column(
            children: [guardianPanel, const SizedBox(height: 18), studentPanel],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: guardianPanel),
            const SizedBox(width: 18),
            Expanded(child: studentPanel),
          ],
        );
      },
    );
  }
}

class _HouseholdGuardiansPanel extends StatelessWidget {
  const _HouseholdGuardiansPanel({required this.guardians});

  final List<AdmissionGuardian> guardians;

  @override
  Widget build(BuildContext context) {
    final members = guardians.map((guardian) {
      return _HouseholdMember(
        name: guardian.displayName,
        subtitle:
            '${guardian.phone.isEmpty ? 'No phone yet' : guardian.phone} · ${guardian.isPrimary ? 'Primary guardian' : 'Additional guardian'}',
        status: _guardianStatusLabel(guardian.status),
        color: _guardianStatusColor(guardian.status),
      );
    }).toList();
    return _HouseholdPanel(
      title: 'Guardians',
      subtitle: '${members.length} guardian record(s)',
      emptyTitle: 'No guardians yet',
      emptySubtitle: 'Guardians will appear here after they are created.',
      children: members
          .map((guardian) => _HouseholdMemberRow(member: guardian))
          .toList(),
    );
  }
}

class _HouseholdStudentsPanel extends StatelessWidget {
  const _HouseholdStudentsPanel({required this.students});

  final List<AdmissionStudent> students;

  @override
  Widget build(BuildContext context) {
    final members = students.map((student) {
      return _HouseholdMember(
        name: student.displayName,
        subtitle:
            '${student.customStudentId.isEmpty ? 'Student ID pending' : student.customStudentId} · ${student.gradeLevel.isEmpty ? 'Class pending' : student.gradeLevel}',
        status: _studentStatusLabel(student.status),
        color: _studentStatusColor(student.status),
      );
    }).toList();
    return _HouseholdPanel(
      title: 'Students / applications',
      subtitle: '${members.length} student application(s)',
      emptyTitle: 'No students added yet',
      emptySubtitle: 'Use Add student to start a separate student application.',
      children: members
          .map((student) => _HouseholdMemberRow(member: student))
          .toList(),
    );
  }
}

class _HouseholdPanel extends StatelessWidget {
  const _HouseholdPanel({
    required this.title,
    required this.subtitle,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.children,
  });

  final String title;
  final String subtitle;
  final String emptyTitle;
  final String emptySubtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(children: [Expanded(child: _TwoLine(title, subtitle))]),
          ),
          const Divider(height: 1),
          if (children.isEmpty)
            _EmptyState(title: emptyTitle, subtitle: emptySubtitle)
          else
            ...children,
        ],
      ),
    );
  }
}

class _HouseholdMemberRow extends StatelessWidget {
  const _HouseholdMemberRow({required this.member});

  final _HouseholdMember member;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: AppColors.greenSoft,
            child: Text(
              _initials(member.name),
              style: const TextStyle(
                color: AppColors.green,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: _TwoLine(member.name, member.subtitle)),
          _StatusPill(label: member.status, color: member.color),
        ],
      ),
    );
  }

  String _initials(String name) {
    final words = name.trim().split(RegExp(r'\s+'));
    if (words.isEmpty) return '-';
    if (words.length == 1) return words.first.substring(0, 1).toUpperCase();
    return '${words.first[0]}${words.last[0]}'.toUpperCase();
  }
}

class _AdmissionFlowScreen extends StatefulWidget {
  const _AdmissionFlowScreen({
    required this.flow,
    required this.householdName,
    required this.customSchoolId,
    required this.api,
    this.householdId,
  });

  final _AdmissionFlowKind flow;
  final String householdName;
  final String customSchoolId;
  final AdmissionsApiClient api;
  final int? householdId;

  @override
  State<_AdmissionFlowScreen> createState() => _AdmissionFlowScreenState();
}

class _AdmissionFlowScreenState extends State<_AdmissionFlowScreen> {
  int _step = 0;
  late final _GuardianAdmissionDraft _guardianDraft = _GuardianAdmissionDraft();
  late final _StudentAdmissionDraft _studentDraft = _StudentAdmissionDraft();

  @override
  void dispose() {
    _guardianDraft.dispose();
    _studentDraft.dispose();
    super.dispose();
  }

  late final List<_AdmissionFormStep> _steps = switch (widget.flow) {
    _AdmissionFlowKind.primaryGuardian ||
    _AdmissionFlowKind.additionalGuardian => const [
      _AdmissionFormStep('Guardian info', 'Primary guardian details'),
      _AdmissionFormStep('Guardian contact', 'Phone, email, and socials'),
      _AdmissionFormStep('Guardian address', 'Household location'),
      _AdmissionFormStep('Guardian ID', 'Optional identification details'),
      _AdmissionFormStep('Occupation', 'Work information'),
      _AdmissionFormStep('Review', 'Confirm guardian details'),
    ],
    _AdmissionFlowKind.student => const [
      _AdmissionFormStep('Student info', 'Student and class details'),
      _AdmissionFormStep('Student address', 'Where the student lives'),
      _AdmissionFormStep('Medical', 'Allergies and medical notes'),
      _AdmissionFormStep('Vaccination', 'Vaccination records'),
      _AdmissionFormStep('Previous school', 'Transfer history'),
      _AdmissionFormStep('Documents', 'Required student documents'),
      _AdmissionFormStep('Review', 'Confirm student application'),
    ],
  };

  bool get _isFirst => _step == 0;
  bool get _isLast => _step == _steps.length - 1;

  void _next() {
    if (_isLast) {
      if (widget.flow == _AdmissionFlowKind.primaryGuardian) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => _HouseholdDashboardScreen(
              household: _HouseholdRecord(
                householdId: widget.householdId,
                householdName: 'New Household',
                primaryGuardian: 'New guardian',
                phone: 'Phone pending',
                status: 'Ready for student',
                statusColor: AppColors.green,
                students: 0,
                pendingGuardians: 0,
                started: 'Today',
              ),
              customSchoolId: widget.customSchoolId,
              api: widget.api,
            ),
          ),
        );
      } else {
        Navigator.pop(context);
      }
      return;
    }
    setState(() => _step++);
  }

  void _back() {
    if (_isFirst) {
      Navigator.pop(context);
      return;
    }
    setState(() => _step--);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F8F7),
      body: SafeArea(
        child: Column(
          children: [
            _AdmissionFlowTopBar(
              title: _flowTitle,
              subtitle:
                  '${widget.householdName} · 2026/2027 Academic Year · Term 1 · 15th July 2026 to 18th December 2026',
              onClose: () => Navigator.pop(context),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 880;
                  final content = _StepFormCard(
                    title: _steps[_step].title,
                    subtitle: _steps[_step].subtitle,
                    child: _buildStepContent(),
                  );
                  if (compact) {
                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          _CompactStepIndicator(
                            current: _step,
                            total: _steps.length,
                            label: _steps[_step].title,
                          ),
                          const SizedBox(height: 14),
                          content,
                        ],
                      ),
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 300,
                        child: _AdmissionStepRail(
                          steps: _steps,
                          currentStep: _step,
                          onStepSelected: (index) =>
                              setState(() => _step = index),
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(24, 24, 32, 120),
                          child: content,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            _AdmissionActionBar(
              isFirst: _isFirst,
              isLast: _isLast,
              lastLabel: _lastActionLabel,
              onBack: _back,
              onNext: _next,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepContent() {
    final title = _steps[_step].title;
    return switch (title) {
      'Guardian info' => _GuardianBasicInfoForm(
        api: widget.api,
        customSchoolId: widget.customSchoolId,
        draft: _guardianDraft,
      ),
      'Guardian contact' => _GuardianContactForm(
        api: widget.api,
        draft: _guardianDraft,
      ),
      'Guardian address' => _AddressForm(
        owner: 'guardian household',
        includeDuration: true,
        api: widget.api,
        draft: _guardianDraft.addressDraft,
      ),
      'Guardian ID' => _GuardianProofOfIdForm(
        api: widget.api,
        draft: _guardianDraft,
      ),
      'Occupation' => _GuardianOccupationForm(
        api: widget.api,
        draft: _guardianDraft,
      ),
      'Student info' => _StudentBasicInfoForm(
        api: widget.api,
        customSchoolId: widget.customSchoolId,
        draft: _studentDraft,
        errors: const {},
      ),
      'Student address' => _StudentAddressForm(
        school: widget.customSchoolId,
        householdId: widget.householdId ?? _guardianDraft.householdId,
        api: widget.api,
        draft: _studentDraft.addressDraft,
      ),
      'Medical' => _StudentMedicalForm(api: widget.api, draft: _studentDraft),
      'Vaccination' => _StudentVaccinationForm(
        api: widget.api,
        draft: _studentDraft,
      ),
      'Previous school' => _PreviousSchoolForm(
        api: widget.api,
        customSchoolId: widget.customSchoolId,
        draft: _studentDraft,
        errors: const {},
      ),
      'Documents' => StudentDocumentsPanel(
        api: widget.api,
        customSchoolId: widget.customSchoolId,
        customStudentId: _studentDraft.customStudentId ?? '',
      ),
      'Review' => _AdmissionReviewForm(
        flow: widget.flow,
        householdName: widget.householdName,
        totalSteps: _steps.length,
      ),
      _ => const SizedBox.shrink(),
    };
  }

  String get _flowTitle {
    return switch (widget.flow) {
      _AdmissionFlowKind.primaryGuardian => 'Create household guardian',
      _AdmissionFlowKind.additionalGuardian => 'Add guardian',
      _AdmissionFlowKind.student => 'Add student application',
    };
  }

  String get _lastActionLabel {
    return switch (widget.flow) {
      _AdmissionFlowKind.primaryGuardian => 'Create household',
      _AdmissionFlowKind.additionalGuardian => 'Save guardian',
      _AdmissionFlowKind.student => 'Submit application',
    };
  }
}

class _AdmissionFormStep {
  const _AdmissionFormStep(this.title, this.subtitle);
  final String title;
  final String subtitle;
}

class _AdmissionFlowTopBar extends StatelessWidget {
  const _AdmissionFlowTopBar({
    required this.title,
    this.subtitle,
    required this.onClose,
  });

  final String title;
  final String? subtitle;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: onClose,
            icon: const Icon(Icons.arrow_back_rounded, color: AppColors.green),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                if (subtitle case final text?) ...[
                  const SizedBox(height: 4),
                  Text(text, style: const TextStyle(color: AppColors.muted)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AdmissionStepRail extends StatelessWidget {
  const _AdmissionStepRail({
    required this.steps,
    required this.currentStep,
    required this.onStepSelected,
  });

  final List<_AdmissionFormStep> steps;
  final int currentStep;
  final ValueChanged<int> onStepSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: double.infinity,
      color: Colors.white,
      child: ListView.separated(
        padding: const EdgeInsets.all(18),
        itemCount: steps.length,
        separatorBuilder: (_, __) => const SizedBox(height: 6),
        itemBuilder: (context, index) {
          final step = steps[index];
          final active = index == currentStep;
          final done = index < currentStep;
          return InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onStepSelected(index),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: active ? AppColors.greenSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: active ? AppColors.green : Colors.transparent,
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: done || active
                        ? AppColors.green
                        : const Color(0xFFE8EEF0),
                    child: done
                        ? const Icon(
                            Icons.check_rounded,
                            size: 17,
                            color: Colors.white,
                          )
                        : Text(
                            '${index + 1}',
                            style: TextStyle(
                              color: active ? Colors.white : AppColors.muted,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          step.title,
                          style: TextStyle(
                            color: active ? AppColors.green : AppColors.text,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          step.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CompactStepIndicator extends StatelessWidget {
  const _CompactStepIndicator({
    required this.current,
    required this.total,
    required this.label,
  });

  final int current;
  final int total;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Text(
              'Step ${current + 1} of $total',
              style: const TextStyle(
                color: AppColors.green,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(label)),
          ],
        ),
      ),
    );
  }
}

class _StepFormCard extends StatelessWidget {
  const _StepFormCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 22),
            child,
          ],
        ),
      ),
    );
  }
}

class _AdmissionActionBar extends StatelessWidget {
  const _AdmissionActionBar({
    required this.isFirst,
    required this.isLast,
    required this.lastLabel,
    required this.onBack,
    required this.onNext,
  });

  final bool isFirst;
  final bool isLast;
  final String lastLabel;
  final VoidCallback onBack;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          OutlinedButton(
            onPressed: onBack,
            child: Text(isFirst ? 'Cancel' : 'Back'),
          ),
          const Spacer(),
          FilledButton.icon(
            onPressed: onNext,
            icon: Icon(
              isLast ? Icons.check_rounded : Icons.arrow_forward_rounded,
            ),
            label: Text(isLast ? lastLabel : 'Save and continue'),
          ),
        ],
      ),
    );
  }
}

class _GuardianBasicInfoForm extends StatefulWidget {
  const _GuardianBasicInfoForm({
    required this.api,
    required this.customSchoolId,
    required this.draft,
    this.showInvitationNote = true,
    this.errors = const {},
  });

  final AdmissionsApiClient api;
  final String customSchoolId;
  final _GuardianAdmissionDraft draft;
  final bool showInvitationNote;
  final Map<String, String> errors;

  @override
  State<_GuardianBasicInfoForm> createState() => _GuardianBasicInfoFormState();
}

class _GuardianBasicInfoFormState extends State<_GuardianBasicInfoForm> {
  late final Future<List<AdmissionLookupOption>> _gendersFuture;
  late final Future<List<AdmissionLookupOption>> _nationalitiesFuture;
  late final Future<List<AdmissionLookupOption>> _religionsFuture;
  late final Future<List<AdmissionLookupOption>> _languagesFuture;

  static const _titles = ['Select title', 'Mr.', 'Mrs.', 'Ms.', 'Dr.'];
  static const _relationships = [
    'Select relationship',
    'Parent',
    'Father',
    'Mother',
    'Guardian',
    'Aunt',
    'Uncle',
  ];

  @override
  void initState() {
    super.initState();
    _gendersFuture = widget.api.getGenders();
    _nationalitiesFuture = widget.api.getNationalities();
    _religionsFuture = widget.api.getReligions();
    _languagesFuture = widget.api.getLanguages();
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    return Column(
      children: [
        if (widget.showInvitationNote) ...[
          const _DrawerFormSection(
            title: 'Parent portal invitation',
            child: Text(
              'After this guardian record is completed, SMA sends a restricted SMS invitation. The guardian—not the school—will verify the details and choose whether to reuse a proven guardian account or create separate access.',
              style: TextStyle(color: AppColors.muted, height: 1.4),
            ),
          ),
          const SizedBox(height: 12),
        ],
        _DrawerFormSection(
          title: 'Personal Information',
          child: _ResponsiveFormGrid(
            children: [
              _SelectField(
                label: 'Title',
                value: 'Select title',
                options: _titles,
                selectedValue: draft.title.text.isEmpty
                    ? 'Select title'
                    : draft.title.text,
                onChanged: (value) => draft.title.text = value == 'Select title'
                    ? ''
                    : (value ?? ''),
                errorText: widget.errors['title'],
              ),
              _LookupSingleChoiceField(
                label: 'Gender',
                future: _gendersFuture,
                value: draft.genderId,
                errorText: widget.errors['gender'],
                onChanged: (value) => setState(() {
                  draft.genderId = value?.id;
                }),
              ),
              _Field(
                label: 'First name',
                hint: 'e.g. Ama',
                controller: draft.firstName,
                errorText: widget.errors['firstName'],
              ),
              _Field(
                label: 'Last name',
                hint: 'e.g. Mensah',
                controller: draft.lastName,
                errorText: widget.errors['lastName'],
              ),
              _GuardianBirthDateField(
                draft: draft.dob,
                errorText: widget.errors['dateOfBirth'],
              ),
              _SelectField(
                label: 'Relationship',
                value: 'Select relationship',
                options: _relationships,
                selectedValue: draft.relationship,
                onChanged: (value) => draft.relationship = value ?? 'Parent',
                errorText: widget.errors['relationship'],
              ),
              _LookupSelectField(
                label: 'Nationality',
                placeholder: 'Select nationality',
                future: _nationalitiesFuture,
                value: draft.nationalityId,
                fallbackName: draft.nationalityName,
                fallbackCode: draft.nationalityCode,
                errorText: widget.errors['nationality'],
                onResolved: (value) {
                  draft.nationalityId = value.id;
                  draft.nationalityCode = value.code;
                  draft.nationalityName = value.name;
                },
                onChanged: (value) {
                  draft.nationalityId = value?.id;
                  draft.nationalityCode = value?.code;
                  draft.nationalityName = value?.name ?? '';
                },
              ),
              _LookupSelectField(
                label: 'Religion',
                placeholder: 'Select religion',
                future: _religionsFuture,
                value: draft.religionId,
                fallbackName: draft.religionName,
                errorText: widget.errors['religion'],
                onResolved: (value) {
                  draft.religionId = value.id;
                  draft.religionName = value.name;
                  draft.religion.text = value.name;
                },
                onChanged: (value) {
                  draft.religionId = value?.id;
                  draft.religionName = value?.name ?? '';
                  draft.religion.text = value?.name ?? '';
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _DrawerFormSection(
          title: 'Languages Spoken',
          errorText: widget.errors['languages'],
          child: _LookupTagSelectionGrid(
            future: _languagesFuture,
            selected: draft.selectedLanguages,
            onChanged: (values) => setState(() {
              draft.selectedLanguages
                ..clear()
                ..addAll(values);
            }),
            emptyMessage: 'No languages are configured in the backend.',
            customHint: 'Add other language',
          ),
        ),
      ],
    );
  }
}

class _GuardianContactForm extends StatefulWidget {
  const _GuardianContactForm({
    this.existingProfile,
    required this.api,
    required this.draft,
    this.errors = const {},
  });

  final AdmissionsApiClient api;
  final AdmissionGuardian? existingProfile;
  final _GuardianAdmissionDraft draft;
  final Map<String, String> errors;

  @override
  State<_GuardianContactForm> createState() => _GuardianContactFormState();
}

class _GuardianContactFormState extends State<_GuardianContactForm> {
  late final Future<List<AdmissionLookupOption>> _socialPlatformsFuture;

  static const _networks = [
    'Select network',
    'MTN',
    'Telecel',
    'AirtelTigo',
    'Glo',
    'Landline',
    'Other',
  ];

  @override
  void initState() {
    super.initState();
    _socialPlatformsFuture = widget.api.getSocialMediaPlatforms();
  }

  String _phoneGuidance(AdmissionGuardian profile) {
    final data = profile.rawJson;
    if (data['portalAccessEnabled'] == true || data['userId'] != null) {
      return 'This updates the school contact number. The parent manages their own sign-in details.';
    }
    if (data['importedGuardian'] == true) {
      return 'Verify the primary number. Approval cancels any pending invitation and clears the previous family review. You can send a new invitation from the guardian profile.';
    }
    return 'Changing the primary number cancels any pending invitation. You can send a new one from the guardian profile.';
  }

  void _addPhone() {
    if (widget.draft.phoneNumbers.length >= 5) return;
    setState(() => widget.draft.phoneNumbers.add(_GuardianPhoneDraft()));
  }

  void _removePhone(int index) {
    if (widget.draft.phoneNumbers.length == 1) return;
    setState(() {
      widget.draft.phoneNumbers.removeAt(index).dispose();
    });
    const _AdmissionDraftChanged().dispatch(context);
  }

  void _addEmail() {
    if (widget.draft.emailAddresses.length >= 5) return;
    setState(() => widget.draft.emailAddresses.add(TextEditingController()));
  }

  void _removeEmail(int index) {
    if (widget.draft.emailAddresses.length == 1) return;
    setState(() {
      widget.draft.emailAddresses.removeAt(index).dispose();
    });
    const _AdmissionDraftChanged().dispatch(context);
  }

  void _addSocialAccount() {
    if (widget.draft.socialAccounts.length >= 5) return;
    setState(
      () => widget.draft.socialAccounts.add(_GuardianSocialAccountDraft()),
    );
  }

  void _removeSocialAccount(int index) {
    if (widget.draft.socialAccounts.length == 1) return;
    setState(() {
      widget.draft.socialAccounts.removeAt(index).dispose();
    });
    const _AdmissionDraftChanged().dispatch(context);
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    return Column(
      children: [
        _DrawerFormSection(
          title: 'Email & Phone',
          errorText: widget.errors['phones'] ?? widget.errors['emails'],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _FormGroupLabel('Phone numbers'),
              const SizedBox(height: 8),
              for (
                var index = 0;
                index < draft.phoneNumbers.length;
                index++
              ) ...[
                _PhoneNetworkRow(
                  controller: draft.phoneNumbers[index].number,
                  network: draft.phoneNumbers[index].network,
                  index: index,
                  networks: _networks,
                  onNetworkChanged: (value) => setState(() {
                    draft.phoneNumbers[index].network =
                        value == 'Select network' ? '' : (value ?? '');
                  }),
                  onRemove: index == 0 ? null : () => _removePhone(index),
                  errorText: widget.errors['phones'],
                ),
                if (index == 0 && widget.existingProfile != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _phoneGuidance(widget.existingProfile!),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (index < draft.phoneNumbers.length - 1)
                  const SizedBox(height: 10),
              ],
              const SizedBox(height: 6),
              _AddInlineButton(
                label: 'Add another phone',
                onPressed: draft.phoneNumbers.length >= 5 ? null : _addPhone,
              ),
              const SizedBox(height: 14),
              _PhoneNetworkRow(
                controller: draft.workPhone,
                network: draft.workPhoneNetwork,
                label: 'Work phone',
                networks: _networks,
                onNetworkChanged: (value) => setState(() {
                  draft.workPhoneNetwork = value == 'Select network'
                      ? ''
                      : (value ?? '');
                }),
              ),
              const SizedBox(height: 18),
              const _FormGroupLabel('Email addresses (optional)'),
              const SizedBox(height: 8),
              for (
                var index = 0;
                index < draft.emailAddresses.length;
                index++
              ) ...[
                _RemovableFieldRow(
                  onRemove: index == 0 ? null : () => _removeEmail(index),
                  child: _Field(
                    label: index == 0
                        ? 'Primary email address'
                        : 'Additional email address',
                    hint: 'guardian@email.com',
                    controller: draft.emailAddresses[index],
                    keyboardType: TextInputType.emailAddress,
                    errorText: widget.errors['emails'],
                  ),
                ),
                if (index < draft.emailAddresses.length - 1)
                  const SizedBox(height: 10),
              ],
              const SizedBox(height: 6),
              _AddInlineButton(
                label: 'Add another email address',
                onPressed: draft.emailAddresses.length >= 5 ? null : _addEmail,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _DrawerFormSection(
          title: 'Social Media',
          errorText: widget.errors['socialMedia'],
          child: Column(
            children: [
              for (
                var index = 0;
                index < draft.socialAccounts.length;
                index++
              ) ...[
                _SocialAccountRow(
                  platformsFuture: _socialPlatformsFuture,
                  account: draft.socialAccounts[index],
                  onPlatformChanged: (value) => setState(() {
                    draft.socialAccounts[index].platformId = value?.id;
                  }),
                  onRemove: index == 0
                      ? null
                      : () => _removeSocialAccount(index),
                ),
                if (index < draft.socialAccounts.length - 1)
                  const SizedBox(height: 10),
              ],
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: _AddInlineButton(
                  label: 'Add account',
                  onPressed: draft.socialAccounts.length >= 5
                      ? null
                      : _addSocialAccount,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GuardianAddressForm extends StatefulWidget {
  const _GuardianAddressForm({
    required this.school,
    required this.householdId,
    required this.guardianId,
    required this.api,
    required this.draft,
    required this.errors,
  });
  final String school;
  final int? householdId;
  final String? guardianId;
  final AdmissionsApiClient api;
  final _AddressDraft draft;
  final Map<String, String> errors;
  @override
  State<_GuardianAddressForm> createState() => _GuardianAddressFormState();
}

class _GuardianAddressFormState extends State<_GuardianAddressForm> {
  late final Future<List<AdmissionGuardian>> _guardians;
  String _source = 'new';
  @override
  void initState() {
    super.initState();
    _guardians = _load();
  }

  Future<List<AdmissionGuardian>> _load() async {
    if (widget.householdId == null) return [];
    final members = await widget.api.getGuardians(
      customSchoolId: widget.school,
      householdId: widget.householdId,
    );
    final details = await Future.wait(
      members
          .where((member) => member.customGuardianId != widget.guardianId)
          .map(
            (member) => widget.api.getGuardianDetails(
              customSchoolId: widget.school,
              customGuardianId: member.customGuardianId,
            ),
          ),
    );
    return details.where((member) {
      final address = _admissionMap(member.rawJson['address']);
      return address != null &&
          [
            _admissionText(address['houseNumber']),
            _admissionText(address['streetName']),
            _admissionText(address['ghanaPostAddress']),
          ].any((value) => value.isNotEmpty);
    }).toList();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FutureBuilder<List<AdmissionGuardian>>(
        future: _guardians,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(),
            );
          }
          if (snapshot.hasError) {
            return const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Existing household addresses could not be loaded. You can still enter a new address below.',
              ),
            );
          }
          final members = snapshot.data ?? [];
          if (members.isEmpty) return const SizedBox.shrink();
          return _DrawerFormSection(
            title: 'Address source',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  key: const Key('guardian-address-source'),
                  value: _source,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Use an existing address or enter a new one',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 'new',
                      child: Text('Enter new address'),
                    ),
                    ...members.map(
                      (member) => DropdownMenuItem(
                        value: member.customGuardianId,
                        child: Text(
                          'Use ${member.displayName}’s address',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() {
                      _source = value;
                      if (value == 'new') {
                        widget.draft.hydrate({
                          'houseNumber': '',
                          'streetName': '',
                          'regionId': null,
                          'districtId': null,
                          'cityId': null,
                        });
                      } else {
                        final member = members.firstWhere(
                          (member) => member.customGuardianId == value,
                        );
                        widget.draft.hydrate(
                          _admissionMap(member.rawJson['address']),
                        );
                      }
                    });
                  },
                ),
                const SizedBox(height: 8),
                const Text(
                  'An existing address is copied into this form. You can adjust it without changing the other guardian’s address.',
                ),
              ],
            ),
          );
        },
      ),
      const SizedBox(height: 12),
      _AddressForm(
        key: ValueKey(_source),
        owner: 'guardian',
        includeDuration: true,
        api: widget.api,
        draft: widget.draft,
        errors: widget.errors,
      ),
    ],
  );
}

class _StudentAddressForm extends StatefulWidget {
  const _StudentAddressForm({
    required this.school,
    required this.householdId,
    required this.api,
    required this.draft,
  });
  final String school;
  final int? householdId;
  final AdmissionsApiClient api;
  final _AddressDraft draft;

  @override
  State<_StudentAddressForm> createState() => _StudentAddressFormState();
}

class _StudentAddressFormState extends State<_StudentAddressForm> {
  static final _addressWhitespace = RegExp(r'\s+');
  static const _addressFields = [
    'houseNumber',
    'streetName',
    'cityName',
    'districtName',
    'regionName',
    'countryName',
    'ghanaPostAddress',
    'additionalDirection',
  ];

  late Future<List<Map<String, dynamic>>> _addresses;
  @override
  void initState() {
    super.initState();
    _addresses = _load();
  }

  Future<List<Map<String, dynamic>>> _load() => widget.householdId == null
      ? Future.value([])
      : widget.api.getHouseholdAddresses(
          customSchoolId: widget.school,
          householdId: widget.householdId!,
        );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _DrawerFormSection(
        title: 'Address source',
        child: Column(
          children: [
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _addresses,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return Column(
                    children: [
                      const Text(
                        'Household addresses could not be loaded. Retry or enter another address.',
                      ),
                      TextButton(
                        onPressed: () => setState(() => _addresses = _load()),
                        child: const Text('Retry addresses'),
                      ),
                    ],
                  );
                }
                final selectedId = widget.draft.useHouseholdAddress
                    ? widget.draft.householdAddressId
                    : null;
                final addresses = <String, ({int id, String label})>{};
                for (final address in snapshot.data ?? []) {
                  final id = _admissionInt(address['id']);
                  if (id == null) continue;
                  final parts = [
                    for (final field in _addressFields)
                      _admissionText(
                        address[field],
                      ).replaceAll(_addressWhitespace, ' '),
                  ];
                  final label = parts
                      .where((part) => part.isNotEmpty)
                      .join(' · ');
                  if (label.isEmpty) continue;
                  final key = jsonEncode(
                    parts.map((part) => part.toLowerCase()).toList(),
                  );
                  if (id == selectedId || !addresses.containsKey(key)) {
                    addresses[key] = (id: id, label: label);
                  }
                }
                if (addresses.isEmpty) {
                  return const Text(
                    'No household addresses saved yet. Enter another address below.',
                  );
                }
                return Column(
                  children: [
                    const Text(
                      'Select a saved household address. A copy will be saved for this student.',
                    ),
                    for (final address in addresses.values)
                      RadioListTile<int>(
                        key: ValueKey('household-address-${address.id}'),
                        contentPadding: EdgeInsets.zero,
                        value: address.id,
                        groupValue: selectedId,
                        title: Text(address.label),
                        onChanged: (value) => setState(() {
                          widget.draft.useHouseholdAddress = true;
                          widget.draft.householdAddressId = value;
                        }),
                      ),
                  ],
                );
              },
            ),
            RadioListTile<bool>(
              key: const Key('student-new-address'),
              contentPadding: EdgeInsets.zero,
              value: false,
              groupValue: widget.draft.useHouseholdAddress,
              title: const Text('Enter another address'),
              onChanged: (_) => setState(() {
                widget.draft.useHouseholdAddress = false;
                widget.draft.householdAddressId = null;
              }),
            ),
          ],
        ),
      ),
      if (!widget.draft.useHouseholdAddress) ...[
        const SizedBox(height: 12),
        _AddressForm(
          owner: 'student',
          includeDuration: true,
          api: widget.api,
          draft: widget.draft,
        ),
      ],
    ],
  );
}

class _AddressForm extends StatelessWidget {
  const _AddressForm({
    super.key,
    required this.owner,
    this.includeDuration = false,
    required this.api,
    required this.draft,
    this.errors = const {},
  });
  final String owner;
  final bool includeDuration;
  final AdmissionsApiClient api;
  final _AddressDraft draft;
  final Map<String, String> errors;

  @override
  Widget build(BuildContext context) {
    return StatefulBuilder(
      builder: (context, setAddressState) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (owner != 'student' || !draft.useHouseholdAddress) ...[
            _DrawerFormSection(
              title: 'Physical Address',
              child: _ResponsiveFormGrid(
                children: [
                  _Field(
                    label: 'House number',
                    hint: 'e.g. H123',
                    controller: draft.houseNumber,
                    errorText: errors['houseNumber'],
                  ),
                  _Field(
                    label: 'Street name (optional)',
                    hint: 'e.g. Main Street',
                    controller: draft.streetName,
                  ),
                  _LookupSelectField(
                    label: 'Region',
                    placeholder: 'Select region',
                    future: api.getRegions(),
                    value: draft.regionId,
                    errorText: errors['region'],
                    onChanged: (value) {
                      setAddressState(() {
                        draft.regionId = value?.id;
                        draft.districtId = null;
                        draft.cityId = null;
                        draft.cityName = '';
                      });
                    },
                  ),
                  _DistrictSelectField(
                    api: api,
                    draft: draft,
                    errorText: errors['district'],
                    onChanged: (value) {
                      setAddressState(() {
                        draft.districtId = value?.id;
                        draft.cityId = null;
                        draft.cityName = '';
                      });
                    },
                  ),
                  _CitySearchField(
                    key: ValueKey(
                      'address-city-${draft.regionId}-${draft.districtId}',
                    ),
                    api: api,
                    draft: draft,
                    requiresLocationScope: true,
                    allowFreeText: true,
                    errorText: errors['city'],
                  ),
                  _Field(
                    label: 'Ghana Post address',
                    hint: 'GA-123-4567',
                    controller: draft.ghanaPostAddress,
                    errorText: errors['ghanaPostAddress'],
                  ),
                  if (includeDuration)
                    _SelectField(
                      label: 'How long stayed here',
                      value: 'Select duration',
                      options: const [
                        'Select duration',
                        'Less than 1 year',
                        '1-3 years',
                        '4-10 years',
                        'More than 10 years',
                      ],
                      selectedValue: draft.duration.isEmpty
                          ? 'Select duration'
                          : draft.duration,
                      onChanged: (value) => draft.duration =
                          value == 'Select duration' ? '' : (value ?? ''),
                      errorText: errors['duration'],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _DrawerFormSection(
              title: 'Location Details',
              child: Column(
                children: [
                  _Field(
                    label: 'Additional directions',
                    hint: 'Describe how to locate the house',
                    maxLines: 4,
                    controller: draft.additionalDirections,
                    errorText: errors['additionalDirections'],
                  ),
                  SizedBox(height: 12),
                  _ResponsiveFormGrid(
                    minTwoColumnWidth: 420,
                    children: [
                      _Field(
                        label: 'GPS latitude',
                        hint: '5.6037',
                        controller: draft.latitude,
                        keyboardType: TextInputType.number,
                      ),
                      _Field(
                        label: 'GPS longitude',
                        hint: '-0.1870',
                        controller: draft.longitude,
                        keyboardType: TextInputType.number,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GuardianProofOfIdForm extends StatelessWidget {
  const _GuardianProofOfIdForm({
    required this.api,
    required this.draft,
    this.errors = const {},
  });

  final AdmissionsApiClient api;
  final _GuardianAdmissionDraft draft;
  final Map<String, String> errors;

  @override
  Widget build(BuildContext context) {
    return _DrawerFormSection(
      title: 'Proof of Identity (optional)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            draft.hasSavedProofOfId
                ? 'An ID is already recorded. You can update its details below.'
                : 'Leave these fields blank to continue. You can add an ID later from the guardian profile.',
            style: const TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          _ResponsiveFormGrid(
            children: [
              _LookupSelectField(
                label: 'ID type',
                placeholder: 'Select ID type',
                future: api.getProofOfIdTypes(),
                value: draft.proofOfIdTypeId,
                fallbackName: draft.proofOfIdTypeName,
                errorText: errors['proofOfIdType'],
                onResolved: (value) {
                  draft.proofOfIdTypeId = value.id;
                  draft.proofOfIdTypeName = value.name;
                },
                onChanged: (value) {
                  draft.proofOfIdTypeId = value?.id;
                  draft.proofOfIdTypeName = value?.name ?? '';
                },
              ),
              _Field(
                label: 'ID number',
                hint: 'Enter ID number',
                controller: draft.idNumber,
                errorText: errors['idNumber'],
              ),
              _DateField(
                label: 'Issue date',
                controller: draft.issueDate,
                errorText: errors['issueDate'],
              ),
              _DateField(
                label: 'Expiry date',
                controller: draft.expiryDate,
                errorText: errors['expiryDate'],
              ),
              _LookupSelectField(
                label: 'Country of issue',
                placeholder: 'Select country',
                future: api.getNationalities(),
                value: draft.proofCountryId,
                fallbackName: draft.proofCountryName,
                fallbackCode: draft.proofCountryCode,
                errorText: errors['proofCountry'],
                onResolved: (value) {
                  draft.proofCountryId = value.id;
                  draft.proofCountryCode = value.code ?? '';
                  draft.proofCountryName = value.name;
                },
                onChanged: (value) {
                  draft.proofCountryId = value?.id;
                  draft.proofCountryCode = value?.code ?? '';
                  draft.proofCountryName = value?.name ?? '';
                },
              ),
              _CitySearchField(
                api: api,
                draft: draft.proofLocationDraft,
                label: 'City of issue',
                allowFreeText: true,
                errorText: errors['proofCity'],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GuardianOccupationForm extends StatefulWidget {
  const _GuardianOccupationForm({
    required this.api,
    required this.draft,
    this.errors = const {},
  });

  final AdmissionsApiClient api;
  final _GuardianAdmissionDraft draft;
  final Map<String, String> errors;

  @override
  State<_GuardianOccupationForm> createState() =>
      _GuardianOccupationFormState();
}

class _GuardianOccupationFormState extends State<_GuardianOccupationForm> {
  late final Future<List<AdmissionLookupOption>> _occupationsFuture;

  @override
  void initState() {
    super.initState();
    _occupationsFuture = widget.api.getOccupations();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _DrawerFormSection(
          title: 'Occupations',
          errorText: widget.errors['occupations'],
          child: _LookupTagSelectionGrid(
            future: _occupationsFuture,
            selected: widget.draft.selectedOccupations,
            maxSelections: 5,
            customHint: 'Add other occupation',
            onChanged: (value) => setState(() {
              widget.draft.selectedOccupations
                ..clear()
                ..addAll(value);
            }),
            emptyMessage: 'No occupations are configured in the backend.',
          ),
        ),
      ],
    );
  }
}

class _StudentBasicInfoForm extends StatefulWidget {
  const _StudentBasicInfoForm({
    required this.api,
    required this.customSchoolId,
    required this.draft,
    required this.errors,
    this.placementLocked = false,
  });

  final AdmissionsApiClient api;
  final String customSchoolId;
  final _StudentAdmissionDraft draft;
  final Map<String, String> errors;
  final bool placementLocked;

  @override
  State<_StudentBasicInfoForm> createState() => _StudentBasicInfoFormState();
}

class _StudentBasicInfoFormState extends State<_StudentBasicInfoForm> {
  late final Future<List<AdmissionLookupOption>> _gradeLevelsFuture;
  late final Future<List<AdmissionLookupOption>> _gendersFuture;
  late final Future<List<AdmissionLookupOption>> _nationalitiesFuture;
  late final Future<List<AdmissionLookupOption>> _religionsFuture;
  late final Future<List<AdmissionLookupOption>> _languagesFuture;
  Future<List<AdmissionLookupOption>>? _streamsFuture;

  @override
  void initState() {
    super.initState();
    _gradeLevelsFuture = widget.api.getSchoolGradeLevels(widget.customSchoolId);
    _gendersFuture = widget.api.getGenders();
    _nationalitiesFuture = widget.api.getNationalities();
    _religionsFuture = widget.api.getReligions();
    _languagesFuture = widget.api.getLanguages();
    _prepareStreamsLookup();
  }

  void _prepareStreamsLookup() {
    final gradeLevelId =
        widget.draft.schoolGradeLevelId ?? widget.draft.gradeLevelId;
    _streamsFuture = gradeLevelId == null
        ? null
        : widget.api.getGradeLevelStreams(
            customSchoolId: widget.customSchoolId,
            gradeLevelId: gradeLevelId,
          );
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    return Column(
      children: [
        if (widget.placementLocked)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'To change class or section, use Change class/grade on the student page.',
            ),
          ),
        _ResponsiveFormGrid(
          children: [
            if (!widget.placementLocked) ...[
              _LookupSelectField(
                key: const Key('admission-grade'),
                label: 'Applying for grade',
                placeholder: 'Select grade',
                future: _gradeLevelsFuture,
                value: draft.gradeLevelId,
                errorText: widget.errors['grade'],
                onChanged: (value) => setState(() {
                  draft.gradeLevelId = value?.id;
                  draft.schoolGradeLevelId = int.tryParse(value?.code ?? '');
                  draft.streamId = null;
                  _prepareStreamsLookup();
                }),
              ),
              if (draft.gradeLevelId == null || _streamsFuture == null)
                _SelectField(
                  label: 'Section',
                  value: 'Select grade first',
                  options: const ['Select grade first'],
                  onChanged: (_) {},
                )
              else
                _LookupSelectField(
                  key: ValueKey('admission-section-${draft.gradeLevelId}'),
                  label: 'Section',
                  placeholder: 'Select section',
                  future: _streamsFuture!,
                  value: draft.streamId,
                  errorText: widget.errors['section'],
                  onChanged: (value) => draft.streamId = value?.id,
                ),
            ],
            _Field(
              label: 'First name',
              hint: 'e.g. Kofi',
              controller: draft.firstName,
              errorText: widget.errors['firstName'],
            ),
            _Field(
              label: 'Middle name',
              hint: 'Optional',
              controller: draft.middleName,
            ),
            _Field(
              label: 'Last name',
              hint: 'e.g. Mensah',
              controller: draft.lastName,
              errorText: widget.errors['lastName'],
            ),
            _DateField(
              label: 'Date of birth',
              controller: draft.dateOfBirth,
              errorText: widget.errors['dateOfBirth'],
            ),
            _LookupSingleChoiceField(
              label: 'Gender',
              future: _gendersFuture,
              value: draft.genderId,
              errorText: widget.errors['gender'],
              onChanged: (value) => setState(() {
                draft.genderId = value?.id;
              }),
            ),
            _LookupSelectField(
              label: 'Country of birth',
              placeholder: 'Select country',
              future: _nationalitiesFuture,
              value: draft.countryOfBirthId,
              onChanged: (value) => draft.countryOfBirthId = value?.id,
            ),
            _CitySearchField(
              api: widget.api,
              draft: draft.birthCityDraft,
              label: 'City of birth',
              onSelected: (value) => draft.cityOfBirthId = value?.id,
            ),
            _LookupSelectField(
              label: 'Religion',
              placeholder: 'Select religion',
              future: _religionsFuture,
              value: draft.religionId,
              errorText: widget.errors['religion'],
              onChanged: (value) {
                draft.religionId = value?.id;
                draft.religion.text = value?.name ?? '';
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        _DrawerFormSection(
          title: 'Admission source',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                key: const Key('admission-source'),
                value:
                    _admissionSourceOptions.containsKey(draft.admissionSource)
                    ? draft.admissionSource
                    : null,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'How did the family hear about the school? *',
                  hintText: 'Select one source',
                  errorText: widget.errors['admissionSource'],
                ),
                items: _admissionSourceOptions.entries
                    .map(
                      (entry) => DropdownMenuItem<String>(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() {
                  draft.admissionSource = value ?? '';
                  if (value != _otherAdmissionSource) {
                    draft.admissionSourceOther.clear();
                  }
                }),
              ),
              if (draft.admissionSource == _otherAdmissionSource) ...[
                const SizedBox(height: 12),
                _Field(
                  label: 'Please specify *',
                  hint: 'Enter the source',
                  controller: draft.admissionSourceOther,
                  errorText: widget.errors['admissionSourceOther'],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _DrawerFormSection(
          title: 'Languages Spoken',
          errorText: widget.errors['languages'],
          child: _LookupTagSelectionGrid(
            future: _languagesFuture,
            selected: draft.selectedLanguages,
            onChanged: (values) => setState(() {
              draft.selectedLanguages
                ..clear()
                ..addAll(values);
            }),
            emptyMessage: 'No languages are configured in the backend.',
            customHint: 'Add other language',
          ),
        ),
      ],
    );
  }
}

class _StudentMedicalForm extends StatefulWidget {
  const _StudentMedicalForm({required this.api, required this.draft});

  final AdmissionsApiClient api;
  final _StudentAdmissionDraft draft;

  @override
  State<_StudentMedicalForm> createState() => _StudentMedicalFormState();
}

class _StudentMedicalFormState extends State<_StudentMedicalForm> {
  late final Future<List<AdmissionMedicalConditionOption>> _conditionsFuture;
  late final Future<List<AdmissionLookupOption>> _bloodGroupsFuture;
  int _bloodGroupFieldRevision = 0;

  @override
  void initState() {
    super.initState();
    _conditionsFuture = widget.api.getDefaultMedicalConditions();
    _bloodGroupsFuture = widget.api.getBloodGroups();
  }

  Future<void> _selectBloodGroup(AdmissionLookupOption? option) async {
    final vitals = widget.draft.medicalVitals;
    if (option != null &&
        option.id != vitals.bloodGroupId &&
        option.name.trim().toLowerCase() != 'unknown') {
      // Keep the previous selection visible until the user confirms the change.
      setState(() => _bloodGroupFieldRevision++);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Confirm blood group'),
          content: Text.rich(
            TextSpan(
              text: 'I verified that ',
              children: [
                TextSpan(
                  text: option.name,
                  style: const TextStyle(
                    backgroundColor: AppColors.greenSoft,
                    color: AppColors.text,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const TextSpan(
                  text:
                      ' is this student’s blood group using a signed or '
                      'official medical record.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('I confirm'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    setState(() {
      vitals
        ..bloodGroupId = option?.id
        ..bloodGroupName = option?.name ?? '';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _DrawerFormSection(
          title: 'Blood Group',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _LookupSelectField(
                key: ValueKey(_bloodGroupFieldRevision),
                label: 'Blood group (optional)',
                placeholder: 'Select blood group',
                future: _bloodGroupsFuture,
                value: widget.draft.medicalVitals.bloodGroupId,
                fallbackName: widget.draft.medicalVitals.bloodGroupName,
                onChanged: _selectBloodGroup,
              ),
              const SizedBox(height: 8),
              const Text(
                'Choose Unknown or leave this blank if you don’t have a verified blood group.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _DrawerFormSection(
          title: 'Medical Conditions',
          child: FutureBuilder<List<AdmissionMedicalConditionOption>>(
            future: _conditionsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const _LookupLoadingRows(message: 'Loading conditions');
              }
              if (snapshot.hasError) {
                return _LookupErrorBox(
                  message:
                      'Could not load medical conditions from the backend.',
                );
              }
              final conditions = snapshot.data ?? const [];
              if (conditions.isEmpty) {
                return const _LookupEmptyBox(
                  message:
                      'No medical conditions are configured in the backend.',
                );
              }
              for (final condition in conditions) {
                final conditionId = condition.id;
                if (conditionId != null) {
                  widget.draft.conditionNames.putIfAbsent(
                    conditionId,
                    () => condition.name,
                  );
                }
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _unansweredHelp,
                  for (final condition in conditions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _MedicalConditionChoiceRow(
                        key: ValueKey(
                          'medical-condition-${condition.id ?? condition.name}',
                        ),
                        condition: condition,
                        value: condition.id == null
                            ? null
                            : widget.draft.conditionAnswers[condition.id],
                        notesController: condition.id == null
                            ? null
                            : widget.draft.notesForCondition(condition.id!),
                        onChanged: condition.id == null
                            ? null
                            : (value) => setState(() {
                                final id = condition.id!;
                                if (value == null) {
                                  widget.draft.conditionAnswers.remove(id);
                                  widget.draft.notesForCondition(id).clear();
                                } else {
                                  widget.draft.conditionAnswers[id] = value;
                                }
                              }),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        _AllergyChecklistSection(
          title: 'Food Allergies',
          selected: widget.draft.foodAllergies,
          options: const [
            'Peanuts',
            'Tree Nuts',
            'Shellfish',
            'Fish',
            'Eggs',
            'Milk',
            'Soy',
            'Wheat',
          ],
        ),
        const SizedBox(height: 12),
        _AllergyChecklistSection(
          title: 'Medical Allergies',
          selected: widget.draft.medicalAllergies,
          options: const [
            'Penicillin',
            'Aspirin',
            'Ibuprofen',
            'Codeine',
            'Sulfa Drugs',
            'Latex',
          ],
        ),
        const SizedBox(height: 12),
        _AllergyChecklistSection(
          title: 'Environmental Allergies',
          selected: widget.draft.environmentalAllergies,
          options: const [
            'Pollen',
            'Dust Mites',
            'Pet Dander',
            'Mold',
            'Grass',
            'Smoke',
            'Perfumes',
            'Cold Air',
          ],
        ),
      ],
    );
  }
}

class _StudentVaccinationForm extends StatefulWidget {
  const _StudentVaccinationForm({required this.api, required this.draft});

  final AdmissionsApiClient api;
  final _StudentAdmissionDraft draft;

  @override
  State<_StudentVaccinationForm> createState() =>
      _StudentVaccinationFormState();
}

class _StudentVaccinationFormState extends State<_StudentVaccinationForm> {
  late final Future<List<AdmissionVaccinationOption>> _vaccinationsFuture;

  @override
  void initState() {
    super.initState();
    _vaccinationsFuture = widget.api.getDefaultVaccinations();
  }

  @override
  Widget build(BuildContext context) {
    return _DrawerFormSection(
      title: 'Vaccination Records',
      child: FutureBuilder<List<AdmissionVaccinationOption>>(
        future: _vaccinationsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const _LookupLoadingRows(message: 'Loading vaccinations');
          }
          if (snapshot.hasError) {
            return const _LookupErrorBox(
              message: 'Could not load vaccinations from the backend.',
            );
          }
          final vaccinations = snapshot.data ?? const [];
          if (vaccinations.isEmpty) {
            return const _LookupEmptyBox(
              message: 'No vaccinations are configured in the backend.',
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _unansweredHelp,
              for (final vaccination in vaccinations)
                Padding(
                  key: ValueKey(
                    'vaccination-${vaccination.id ?? vaccination.name}',
                  ),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _VaccinationRecordCard(
                    vaccination: vaccination,
                    status: vaccination.id == null
                        ? null
                        : widget.draft.vaccinationStatuses[vaccination.id],
                    dateController: vaccination.id == null
                        ? null
                        : widget.draft.vaccinationDateFor(vaccination.id!),
                    notesController: vaccination.id == null
                        ? null
                        : widget.draft.vaccinationNotesFor(vaccination.id!),
                    onChanged: vaccination.id == null
                        ? null
                        : (value) => setState(() {
                            final id = vaccination.id!;
                            widget.draft.vaccinationStatuses[id] =
                                switch (value) {
                                  true => 'YES',
                                  false => 'NO',
                                  null => 'NOT_ANSWERED',
                                };
                            if (value != true) {
                              widget.draft.vaccinationDateFor(id).clear();
                            }
                            if (value == null) {
                              widget.draft.vaccinationNotesFor(id).clear();
                            }
                          }),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _DrawerFormSection extends StatelessWidget {
  const _DrawerFormSection({
    required this.title,
    required this.child,
    this.errorText,
  });

  final String title;
  final Widget child;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: errorText == null ? AppColors.border : AppColors.red,
          width: errorText == null ? 1 : 1.5,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              color: AppColors.muted,
              fontWeight: FontWeight.w900,
              fontSize: 12,
              letterSpacing: .9,
            ),
          ),
          const SizedBox(height: 10),
          child,
          if (errorText != null) ...[
            const SizedBox(height: 8),
            Text(
              errorText!,
              style: const TextStyle(
                color: AppColors.red,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LookupSelectField extends StatelessWidget {
  const _LookupSelectField({
    super.key,
    required this.label,
    required this.placeholder,
    required this.future,
    required this.onChanged,
    this.value,
    this.errorText,
    this.fallbackName,
    this.fallbackCode,
    this.onResolved,
  });

  final String label;
  final String placeholder;
  final Future<List<AdmissionLookupOption>> future;
  final int? value;
  final ValueChanged<AdmissionLookupOption?> onChanged;
  final String? errorText;
  final String? fallbackName;
  final String? fallbackCode;
  final ValueChanged<AdmissionLookupOption>? onResolved;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AdmissionLookupOption>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return TextField(
            enabled: false,
            decoration: InputDecoration(
              labelText: label,
              hintText: 'Loading...',
              errorText: errorText,
            ),
          );
        }
        final options = snapshot.data ?? const [];
        if (snapshot.hasError || options.isEmpty) {
          return TextField(
            enabled: false,
            decoration: InputDecoration(
              labelText: label,
              hintText: snapshot.hasError
                  ? 'Could not load from backend'
                  : 'No backend options found',
              errorText: errorText,
            ),
          );
        }
        final selected = options.where((item) => item.id == value).firstOrNull;
        final fallback = selected != null
            ? null
            : options.where((item) {
                final wantedName = fallbackName?.trim().toLowerCase() ?? '';
                final wantedCode = fallbackCode?.trim().toLowerCase() ?? '';
                return (wantedName.isNotEmpty &&
                        item.name.trim().toLowerCase() == wantedName) ||
                    (wantedCode.isNotEmpty &&
                        item.code?.trim().toLowerCase() == wantedCode);
              }).firstOrNull;
        if (value == null && fallback?.id != null && onResolved != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            onResolved!(fallback!);
          });
        }
        final effectiveValue = selected?.id ?? fallback?.id;
        return DropdownButtonFormField<int>(
          value: effectiveValue,
          decoration: InputDecoration(labelText: label, errorText: errorText),
          hint: Text(placeholder),
          items: options
              .map(
                (option) => DropdownMenuItem<int>(
                  value: option.id,
                  child: Text(option.name),
                ),
              )
              .toList(),
          onChanged: (id) => onChanged(
            id == null
                ? null
                : options.where((option) => option.id == id).firstOrNull,
          ),
        );
      },
    );
  }
}

class _LookupSingleChoiceField extends StatelessWidget {
  const _LookupSingleChoiceField({
    required this.label,
    required this.future,
    required this.onChanged,
    this.value,
    this.errorText,
  });

  final String label;
  final Future<List<AdmissionLookupOption>> future;
  final int? value;
  final ValueChanged<AdmissionLookupOption?> onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AdmissionLookupOption>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return TextField(
            enabled: false,
            decoration: InputDecoration(
              labelText: label,
              hintText: 'Loading...',
              errorText: errorText,
            ),
          );
        }

        final options = snapshot.data ?? const [];
        if (snapshot.hasError || options.isEmpty) {
          return TextField(
            enabled: false,
            decoration: InputDecoration(
              labelText: label,
              hintText: snapshot.hasError
                  ? 'Could not load from backend'
                  : 'No backend options found',
              errorText: errorText,
            ),
          );
        }

        return InputDecorator(
          decoration: InputDecoration(labelText: label, errorText: errorText),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: options
                .map(
                  (option) => ChoiceChip(
                    label: Text(option.name),
                    selected: option.id == value,
                    onSelected: (_) {
                      onChanged(option);
                      const _AdmissionDraftChanged().dispatch(context);
                    },
                  ),
                )
                .toList(),
          ),
        );
      },
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

class _LookupTagSelectionGrid extends StatefulWidget {
  const _LookupTagSelectionGrid({
    required this.future,
    required this.selected,
    required this.onChanged,
    required this.emptyMessage,
    this.maxSelections,
    this.customHint,
  });

  final Future<List<AdmissionLookupOption>> future;
  final List<AdmissionLookupOption> selected;
  final ValueChanged<List<AdmissionLookupOption>> onChanged;
  final String emptyMessage;
  final int? maxSelections;
  final String? customHint;

  @override
  State<_LookupTagSelectionGrid> createState() =>
      _LookupTagSelectionGridState();
}

class _LookupTagSelectionGridState extends State<_LookupTagSelectionGrid> {
  final _customController = TextEditingController();

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  String _key(AdmissionLookupOption option) =>
      'name:${option.name.trim().toLowerCase()}';

  void _toggle(AdmissionLookupOption option) {
    final active = widget.selected.any((item) => _key(item) == _key(option));
    final next = [...widget.selected];
    if (active) {
      next.removeWhere((item) => _key(item) == _key(option));
    } else {
      if (widget.maxSelections != null &&
          next.length >= widget.maxSelections!) {
        _showLimitMessage();
        return;
      }
      next.add(option);
    }
    widget.onChanged(next);
    const _AdmissionDraftChanged().dispatch(context);
  }

  void _addCustom() {
    final name = _customController.text.trim();
    if (name.isEmpty) return;
    if (widget.selected.any(
      (item) => item.name.trim().toLowerCase() == name.toLowerCase(),
    )) {
      _customController.clear();
      return;
    }
    if (widget.maxSelections != null &&
        widget.selected.length >= widget.maxSelections!) {
      _showLimitMessage();
      return;
    }
    widget.onChanged([
      ...widget.selected,
      AdmissionLookupOption(id: null, name: name),
    ]);
    const _AdmissionDraftChanged().dispatch(context);
    _customController.clear();
  }

  void _showLimitMessage() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('You can select up to ${widget.maxSelections} items.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AdmissionLookupOption>>(
      future: widget.future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _LookupLoadingRows(message: 'Loading options');
        }
        final options = snapshot.data ?? const [];
        final visible = <AdmissionLookupOption>[
          ...options,
          ...widget.selected.where(
            (selected) => !options.any((item) => _key(item) == _key(selected)),
          ),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (snapshot.hasError)
              const _LookupErrorBox(
                message: 'Could not load options from the backend.',
              )
            else if (visible.isEmpty)
              _LookupEmptyBox(message: widget.emptyMessage)
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: visible.map((option) {
                  final active = widget.selected.any(
                    (item) => _key(item) == _key(option),
                  );
                  return _SelectionPill(
                    label: option.name,
                    selected: active,
                    onTap: () => _toggle(option),
                  );
                }).toList(),
              ),
            if (widget.customHint != null) ...[
              const SizedBox(height: 16),
              _CustomSelectionInput(
                controller: _customController,
                hintText: '${widget.customHint}...',
                onAdd: _addCustom,
              ),
              const SizedBox(height: 12),
              _SelectedItemsSummary(
                labels: widget.selected.map((item) => item.name).toList(),
                onRemove: (label) {
                  final matches = widget.selected.where(
                    (item) => item.name == label,
                  );
                  if (matches.isNotEmpty) _toggle(matches.first);
                },
                footer: widget.maxSelections == null
                    ? null
                    : '${widget.selected.length} of ${widget.maxSelections} selected',
              ),
            ],
          ],
        );
      },
    );
  }
}

class _SelectionPill extends StatelessWidget {
  const _SelectionPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.green : Colors.white,
          border: Border.all(
            color: selected ? AppColors.green : const Color(0xFFD7DEE3),
            width: 1.5,
          ),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : AppColors.text,
            fontWeight: FontWeight.w800,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

class _CustomSelectionInput extends StatelessWidget {
  const _CustomSelectionInput({
    required this.controller,
    required this.hintText,
    required this.onAdd,
  });

  final TextEditingController controller;
  final String hintText;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              onSubmitted: (_) => onAdd(),
              decoration: InputDecoration(hintText: hintText),
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add'),
          ),
        ],
      ),
    );
  }
}

class _SelectedItemsSummary extends StatelessWidget {
  const _SelectedItemsSummary({
    required this.labels,
    required this.onRemove,
    this.footer,
  });

  final List<String> labels;
  final ValueChanged<String> onRemove;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F8F9),
        borderRadius: BorderRadius.circular(10),
      ),
      child: labels.isEmpty
          ? const Text(
              'No items selected',
              style: TextStyle(
                color: AppColors.muted,
                fontWeight: FontWeight.w700,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: labels
                      .map(
                        (label) => InputChip(
                          label: Text(label),
                          onDeleted: () => onRemove(label),
                          deleteIconColor: AppColors.green,
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFFD8E2EA)),
                          labelStyle: const TextStyle(
                            color: AppColors.text,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      )
                      .toList(),
                ),
                if (footer != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    footer!,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _DistrictSelectField extends StatefulWidget {
  const _DistrictSelectField({
    required this.api,
    required this.draft,
    required this.onChanged,
    this.errorText,
  });

  final AdmissionsApiClient api;
  final _AddressDraft draft;
  final ValueChanged<AdmissionLookupOption?> onChanged;
  final String? errorText;

  @override
  State<_DistrictSelectField> createState() => _DistrictSelectFieldState();
}

class _DistrictSelectFieldState extends State<_DistrictSelectField> {
  int? _loadedRegionId;
  Future<List<AdmissionLookupOption>>? _districtsFuture;

  @override
  Widget build(BuildContext context) {
    final regionId = widget.draft.regionId;
    if (regionId == null) {
      _loadedRegionId = null;
      _districtsFuture = null;
      return TextField(
        enabled: false,
        decoration: InputDecoration(
          labelText: 'District',
          hintText: 'Select region first',
          errorText: widget.errorText,
        ),
      );
    }
    if (_loadedRegionId != regionId || _districtsFuture == null) {
      _loadedRegionId = regionId;
      _districtsFuture = widget.api.getDistricts(regionId);
    }
    return _LookupSelectField(
      label: 'District',
      placeholder: 'Select district',
      future: _districtsFuture!,
      value: widget.draft.districtId,
      errorText: widget.errorText,
      onChanged: widget.onChanged,
    );
  }
}

class _CitySearchField extends StatefulWidget {
  const _CitySearchField({
    super.key,
    required this.api,
    required this.draft,
    this.label = 'City / town',
    this.onSelected,
    this.requiresLocationScope = false,
    this.allowFreeText = false,
    this.errorText,
  });

  final AdmissionsApiClient api;
  final _AddressDraft draft;
  final String label;
  final ValueChanged<AdmissionLookupOption?>? onSelected;
  final bool requiresLocationScope;
  final bool allowFreeText;
  final String? errorText;

  @override
  State<_CitySearchField> createState() => _CitySearchFieldState();
}

class _CitySearchFieldState extends State<_CitySearchField> {
  final _controller = TextEditingController();
  List<AdmissionLookupOption> _options = const [];
  bool _loading = false;
  int _searchRevision = 0;

  @override
  void initState() {
    super.initState();
    _controller.text = widget.draft.cityName;
  }

  @override
  void didUpdateWidget(covariant _CitySearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.draft, oldWidget.draft)) {
      _searchRevision++;
      _options = const [];
      _loading = false;
      _controller.text = widget.draft.cityName;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search(String value) async {
    final cleanValue = value.trim();
    final revision = ++_searchRevision;
    if (cleanValue != widget.draft.cityName) {
      widget.draft.cityId = null;
      widget.draft.cityName = widget.allowFreeText ? cleanValue : '';
      widget.onSelected?.call(null);
      const _AdmissionDraftChanged().dispatch(context);
    }
    if (cleanValue.length < 3) {
      setState(() {
        _options = const [];
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final results = await widget.api.searchCities(cleanValue);
      if (mounted && revision == _searchRevision) {
        setState(() => _options = results.take(5).toList());
      }
    } catch (_) {
      if (mounted && revision == _searchRevision) {
        setState(() => _options = const []);
      }
    } finally {
      if (mounted && revision == _searchRevision) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final locationScopeReady =
        !widget.requiresLocationScope ||
        (widget.draft.regionId != null && widget.draft.districtId != null);
    return Column(
      children: [
        TextField(
          enabled: locationScopeReady,
          controller: _controller,
          onChanged: _search,
          decoration: InputDecoration(
            labelText: widget.label,
            helperText: widget.allowFreeText
                ? 'Choose a suggestion or keep the city / town you type.'
                : null,
            helperMaxLines: 2,
            hintText: locationScopeReady
                ? 'Type at least 3 letters'
                : 'Select region and district first',
            suffixIcon: _loading
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : widget.draft.cityId != null
                ? const Icon(Icons.check_circle_rounded, color: AppColors.green)
                : null,
            errorText: widget.errorText,
          ),
        ),
        if (_options.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _options
                .map(
                  (option) => ActionChip(
                    label: Text(option.name),
                    onPressed: () {
                      _searchRevision++;
                      setState(() {
                        _loading = false;
                        widget.draft.cityId = option.id;
                        widget.draft.cityName = option.name;
                        _controller.text = option.name;
                        _controller.selection = TextSelection.collapsed(
                          offset: option.name.length,
                        );
                        _options = const [];
                      });
                      widget.onSelected?.call(option);
                      const _AdmissionDraftChanged().dispatch(context);
                    },
                  ),
                )
                .toList(),
          ),
        ],
      ],
    );
  }
}

class _AddInlineButton extends StatelessWidget {
  const _AddInlineButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: AppColors.green,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        textStyle: const TextStyle(fontWeight: FontWeight.w900),
      ),
      icon: const Icon(Icons.add_rounded, size: 16),
      label: Text(label),
    );
  }
}

class _FormGroupLabel extends StatelessWidget {
  const _FormGroupLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      style: const TextStyle(
        color: AppColors.muted,
        fontSize: 11,
        fontWeight: FontWeight.w900,
        letterSpacing: .8,
      ),
    );
  }
}

class _PhoneNetworkRow extends StatelessWidget {
  const _PhoneNetworkRow({
    required this.controller,
    required this.network,
    required this.networks,
    required this.onNetworkChanged,
    this.index,
    this.label,
    this.onRemove,
    this.errorText,
  });

  final TextEditingController controller;
  final String network;
  final List<String> networks;
  final ValueChanged<String?> onNetworkChanged;
  final int? index;
  final String? label;
  final VoidCallback? onRemove;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final phoneLabel =
        label ?? (index == 0 ? 'Primary phone number' : 'Phone number');
    final phone = _Field(
      label: phoneLabel,
      hint: '+233 24 000 0000',
      controller: controller,
      keyboardType: TextInputType.phone,
      errorText: errorText,
    );
    final networkField = _SelectField(
      label: 'Network',
      value: 'Select network',
      options: networks,
      selectedValue: network.isEmpty ? 'Select network' : network,
      onChanged: onNetworkChanged,
      errorText: errorText,
    );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFB),
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fields = constraints.maxWidth >= 280
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: phone),
                    const SizedBox(width: 10),
                    Expanded(flex: 2, child: networkField),
                  ],
                )
              : Column(
                  children: [phone, const SizedBox(height: 10), networkField],
                );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: fields),
              if (onRemove != null) ...[
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Remove phone number',
                  onPressed: onRemove,
                  color: AppColors.red,
                  icon: const Icon(Icons.close_rounded, size: 19),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _RemovableFieldRow extends StatelessWidget {
  const _RemovableFieldRow({required this.child, this.onRemove});

  final Widget child;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: child),
        if (onRemove != null) ...[
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Remove',
            onPressed: onRemove,
            color: AppColors.red,
            icon: const Icon(Icons.close_rounded, size: 19),
          ),
        ],
      ],
    );
  }
}

class _SocialAccountRow extends StatelessWidget {
  const _SocialAccountRow({
    required this.platformsFuture,
    required this.account,
    required this.onPlatformChanged,
    this.onRemove,
  });

  final Future<List<AdmissionLookupOption>> platformsFuture;
  final _GuardianSocialAccountDraft account;
  final ValueChanged<AdmissionLookupOption?> onPlatformChanged;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final platform = _LookupSelectField(
      label: 'Platform',
      placeholder: 'Select platform',
      future: platformsFuture,
      value: account.platformId,
      onChanged: onPlatformChanged,
    );
    final handle = _Field(
      label: 'Handle or URL',
      hint: '@name or https://...',
      controller: account.handle,
      keyboardType: TextInputType.url,
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFB),
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fields = constraints.maxWidth >= 280
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 2, child: platform),
                    const SizedBox(width: 10),
                    Expanded(flex: 3, child: handle),
                  ],
                )
              : Column(
                  children: [platform, const SizedBox(height: 10), handle],
                );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: fields),
              if (onRemove != null) ...[
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Remove social media account',
                  onPressed: onRemove,
                  color: AppColors.red,
                  icon: const Icon(Icons.close_rounded, size: 19),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _MedicalConditionChoiceRow extends StatelessWidget {
  const _MedicalConditionChoiceRow({
    super.key,
    required this.condition,
    required this.value,
    required this.notesController,
    required this.onChanged,
  });

  final AdmissionMedicalConditionOption condition;
  final bool? value;
  final TextEditingController? notesController;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 8, 9),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFD8E2EA)),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MedicalAnswerRow(
            heading: condition.description.isEmpty
                ? Text(
                    condition.name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  )
                : _TwoLine(condition.name, condition.description),
            value: value,
            onChanged: onChanged,
          ),
          if (value == true && notesController != null) ...[
            const SizedBox(height: 10),
            _Field(
              label: 'Notes for ${condition.name}',
              hint: 'Add relevant details, treatment or support needs',
              controller: notesController,
              maxLines: 3,
            ),
          ],
        ],
      ),
    );
  }
}

class _AllergyChecklistSection extends StatefulWidget {
  const _AllergyChecklistSection({
    required this.title,
    required this.options,
    required this.selected,
  });

  final String title;
  final List<String> options;
  final Set<String> selected;

  @override
  State<_AllergyChecklistSection> createState() =>
      _AllergyChecklistSectionState();
}

class _AllergyChecklistSectionState extends State<_AllergyChecklistSection> {
  final _customController = TextEditingController();
  final _customOptions = <String>[];

  String _key(String value) => value.trim().toLowerCase();

  String? _selectedValue(String option) {
    final optionKey = _key(option);
    for (final selected in widget.selected) {
      if (_key(selected) == optionKey) return selected;
    }
    return null;
  }

  List<String> get _visibleOptions {
    final values = <String>[...widget.options, ..._customOptions];
    final knownKeys = values.map(_key).toSet();
    for (final selected in widget.selected) {
      final cleanValue = selected.trim();
      if (cleanValue.isEmpty || !knownKeys.add(_key(cleanValue))) continue;
      values.add(cleanValue);
    }
    return values;
  }

  @override
  void initState() {
    super.initState();
    _syncCustomOptions();
  }

  @override
  void didUpdateWidget(covariant _AllergyChecklistSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncCustomOptions();
  }

  void _syncCustomOptions() {
    final standardKeys = widget.options.map(_key).toSet();
    for (final value in widget.selected) {
      final cleanValue = value.trim();
      if (cleanValue.isEmpty || standardKeys.contains(_key(cleanValue))) {
        continue;
      }
      if (!_customOptions.any((option) => _key(option) == _key(cleanValue))) {
        _customOptions.add(cleanValue);
      }
    }
  }

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  void _toggle(String option) {
    setState(() {
      final selectedValue = _selectedValue(option);
      if (selectedValue != null) {
        widget.selected.remove(selectedValue);
      } else {
        widget.selected.add(option.trim());
      }
    });
  }

  void _addCustom() {
    final value = _customController.text.trim();
    if (value.isEmpty) return;
    setState(() {
      if (_selectedValue(value) == null) widget.selected.add(value);
      if (!widget.options.any((option) => _key(option) == _key(value)) &&
          !_customOptions.any((option) => _key(option) == _key(value))) {
        _customOptions.add(value);
      }
      _customController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return _DrawerFormSection(
      title: widget.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _visibleOptions
                .map(
                  (option) => _SelectionPill(
                    label: option,
                    selected: _selectedValue(option) != null,
                    onTap: () => _toggle(option),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 16),
          _CustomSelectionInput(
            controller: _customController,
            hintText: 'Add other...',
            onAdd: _addCustom,
          ),
          const SizedBox(height: 12),
          _SelectedItemsSummary(
            labels: widget.selected.toList(),
            onRemove: _toggle,
          ),
        ],
      ),
    );
  }
}

class _VaccinationRecordCard extends StatefulWidget {
  const _VaccinationRecordCard({
    required this.vaccination,
    required this.status,
    required this.onChanged,
    required this.dateController,
    required this.notesController,
  });

  final AdmissionVaccinationOption vaccination;
  final String? status;
  final ValueChanged<bool?>? onChanged;
  final TextEditingController? dateController;
  final TextEditingController? notesController;

  @override
  State<_VaccinationRecordCard> createState() => _VaccinationRecordCardState();
}

class _VaccinationRecordCardState extends State<_VaccinationRecordCard> {
  bool _commentExpanded = false;

  @override
  Widget build(BuildContext context) {
    final vaccination = widget.vaccination;
    final answer = vaccinationAnswer(widget.status);
    final received = answer == true;
    final hasDetails =
        (widget.dateController?.text.trim().isNotEmpty ?? false) ||
        (widget.notesController?.text.trim().isNotEmpty ?? false);
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          vaccination.name,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        if (vaccination.protectedDisease.isNotEmpty ||
            vaccination.recommendedAge.isNotEmpty ||
            vaccination.isRequired)
          Text(
            [
              if (vaccination.protectedDisease.isNotEmpty)
                vaccination.protectedDisease,
              if (vaccination.recommendedAge.isNotEmpty)
                'Age: ${vaccination.recommendedAge}',
              if (vaccination.isRequired) 'Required',
            ].join(' · '),
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFD8E2EA)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MedicalAnswerRow(
            heading: heading,
            value: answer,
            onChanged: widget.onChanged == null
                ? null
                : (value) {
                    if (value != true && _commentExpanded) {
                      setState(() => _commentExpanded = false);
                    }
                    widget.onChanged!(value);
                  },
          ),
          if (received) ...[
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _commentExpanded = !_commentExpanded),
                icon: const Icon(Icons.comment_outlined, size: 16),
                label: Text(
                  _commentExpanded
                      ? 'Hide comment'
                      : hasDetails
                      ? 'Edit comment'
                      : 'Add comment',
                ),
              ),
            ),
            if (_commentExpanded)
              _ResponsiveFormGrid(
                children: [
                  _DateField(
                    label: 'Date received (optional)',
                    controller: widget.dateController,
                  ),
                  _Field(
                    label: 'Notes (optional)',
                    hint: 'Vaccination details',
                    controller: widget.notesController,
                    maxLines: 3,
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

const _unansweredHelp = Padding(
  padding: EdgeInsets.only(bottom: 10),
  child: Text(
    'Leave Unanswered selected if you’re unsure.',
    style: TextStyle(color: AppColors.muted, fontSize: 12),
  ),
);

class _MedicalAnswerRow extends StatelessWidget {
  const _MedicalAnswerRow({
    required this.heading,
    required this.value,
    required this.onChanged,
  });

  final Widget heading;
  final bool? value;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final choices = Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final (answer, label) in const [
          (true, 'Yes'),
          (false, 'No'),
          (null, 'Unanswered'),
        ])
          ChoiceChip(
            label: Text(label),
            labelStyle: const TextStyle(fontSize: 12),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 3),
            shape: const StadiumBorder(),
            selected: value == answer,
            selectedColor: answer == null
                ? const Color(0xFFE8EDF2)
                : AppColors.greenSoft,
            side: BorderSide(
              color: value != answer
                  ? AppColors.border
                  : answer == null
                  ? AppColors.muted
                  : AppColors.green,
            ),
            onSelected: onChanged == null
                ? null
                : (selected) {
                    if (selected) onChanged!(answer);
                  },
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 360
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [heading, const SizedBox(height: 6), choices],
            )
          : Row(
              children: [
                Expanded(child: heading),
                const SizedBox(width: 10),
                Flexible(child: choices),
              ],
            ),
    );
  }
}

class _LookupLoadingRows extends StatelessWidget {
  const _LookupLoadingRows({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              message,
              style: const TextStyle(
                color: AppColors.muted,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (var index = 0; index < 3; index++)
          Container(
            height: 38,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F6F8),
              borderRadius: BorderRadius.circular(7),
            ),
          ),
      ],
    );
  }
}

class _LookupErrorBox extends StatelessWidget {
  const _LookupErrorBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return _LookupMessageBox(
      icon: Icons.cloud_off_rounded,
      color: AppColors.red,
      message: message,
    );
  }
}

class _LookupEmptyBox extends StatelessWidget {
  const _LookupEmptyBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return _LookupMessageBox(
      icon: Icons.info_outline_rounded,
      color: AppColors.muted,
      message: message,
    );
  }
}

class _LookupMessageBox extends StatelessWidget {
  const _LookupMessageBox({
    required this.icon,
    required this.color,
    required this.message,
  });

  final IconData icon;
  final Color color;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.text,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviousSchoolForm extends StatefulWidget {
  const _PreviousSchoolForm({
    required this.api,
    required this.customSchoolId,
    required this.draft,
    required this.errors,
  });

  final AdmissionsApiClient api;
  final String customSchoolId;
  final _StudentAdmissionDraft draft;
  final Map<String, String> errors;

  @override
  State<_PreviousSchoolForm> createState() => _PreviousSchoolFormState();
}

class _PreviousSchoolFormState extends State<_PreviousSchoolForm> {
  late final Future<List<AdmissionLookupOption>> _gradeLevelsFuture;
  late final Future<List<AdmissionLookupOption>> _skillsFuture;

  @override
  void initState() {
    super.initState();
    _gradeLevelsFuture = widget.api.getSchoolGradeLevels(widget.customSchoolId);
    _skillsFuture = widget.api.getSkills(audience: 'STUDENT');
  }

  void _setFirstTimeStudent(bool value) {
    setState(() {
      widget.draft.firstTimeStudent = value;
      if (value) {
        widget.draft.previousSchoolName.clear();
        widget.draft.previousSchoolLocation.clear();
        widget.draft.lastGradeAttended.clear();
        widget.draft.previousSchoolFees.clear();
        widget.draft.reasonForLeaving.clear();
        widget.draft.reasonForLeavingChoice = '';
      }
    });
    const _AdmissionDraftChanged().dispatch(context);
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    return Column(
      children: [
        _DrawerFormSection(
          title: 'First-time student',
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'First-time student?',
              style: TextStyle(
                color: AppColors.text,
                fontWeight: FontWeight.w800,
              ),
            ),
            subtitle: const Text(
              'Turn on if the student has never attended school before.',
            ),
            value: draft.firstTimeStudent,
            onChanged: _setFirstTimeStudent,
          ),
        ),
        if (!draft.firstTimeStudent) ...[
          const SizedBox(height: 12),
          _DrawerFormSection(
            title: 'Previous school',
            child: _ResponsiveFormGrid(
              children: [
                _Field(
                  label: 'School name',
                  hint: 'e.g. Achimota Basic School',
                  controller: draft.previousSchoolName,
                  errorText: widget.errors['previousSchoolName'],
                ),
                _LastGradeSelectField(
                  label: 'Last grade',
                  future: _gradeLevelsFuture,
                  controller: draft.lastGradeAttended,
                  errorText: widget.errors['lastGrade'],
                ),
                _Field(
                  label: 'School fees (GH\u00a2)',
                  hint: 'e.g. 350',
                  controller: draft.previousSchoolFees,
                  keyboardType: TextInputType.number,
                  errorText: widget.errors['previousSchoolFees'],
                ),
                _Field(
                  label: 'School address',
                  hint: 'e.g. Achimota, Accra',
                  controller: draft.previousSchoolLocation,
                  errorText: widget.errors['previousSchoolLocation'],
                ),
                _SelectField(
                  label: 'Reason for leaving',
                  value: 'Select reason',
                  options: const [
                    'Select reason',
                    ..._studentLeavingReasons,
                    _otherLeavingReason,
                  ],
                  selectedValue: draft.reasonForLeavingChoice.isEmpty
                      ? 'Select reason'
                      : draft.reasonForLeavingChoice,
                  onChanged: (value) => setState(() {
                    final next = value == 'Select reason' ? '' : (value ?? '');
                    final wasKnownReason = _studentLeavingReasons.contains(
                      draft.reasonForLeaving.text,
                    );
                    draft.reasonForLeavingChoice = next;
                    if (_studentLeavingReasons.contains(next)) {
                      draft.reasonForLeaving.text = next;
                    } else if (next == _otherLeavingReason && wasKnownReason) {
                      draft.reasonForLeaving.clear();
                    } else if (next.isEmpty) {
                      draft.reasonForLeaving.clear();
                    }
                  }),
                  errorText: widget.errors['reasonForLeaving'],
                ),
                if (draft.reasonForLeavingChoice == _otherLeavingReason)
                  _Field(
                    label: 'Other reason',
                    hint: 'Enter the reason for leaving',
                    controller: draft.reasonForLeaving,
                    maxLines: 3,
                    errorText: widget.errors['reasonForLeavingNote'],
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        _DrawerFormSection(
          title: 'Interests and talents',
          child: _LookupTagSelectionGrid(
            future: _skillsFuture,
            selected: draft.selectedSkillsAndInterests,
            onChanged: (values) => setState(() {
              draft.selectedSkillsAndInterests
                ..clear()
                ..addAll(values);
            }),
            emptyMessage: 'No suggested interests or talents are available.',
            customHint: 'Add another interest or talent',
          ),
        ),
      ],
    );
  }
}

class _LastGradeSelectField extends StatefulWidget {
  const _LastGradeSelectField({
    required this.label,
    required this.future,
    required this.controller,
    this.errorText,
  });

  final String label;
  final Future<List<AdmissionLookupOption>> future;
  final TextEditingController controller;
  final String? errorText;

  @override
  State<_LastGradeSelectField> createState() => _LastGradeSelectFieldState();
}

class _LastGradeSelectFieldState extends State<_LastGradeSelectField> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AdmissionLookupOption>>(
      future: widget.future,
      builder: (context, snapshot) {
        final options = (snapshot.data ?? const <AdmissionLookupOption>[])
            .map((option) => option.name.trim())
            .where((name) => name.isNotEmpty)
            .toSet()
            .toList();
        final savedValue = widget.controller.text.trim();
        final effectiveSelection =
            _selected ??
            (savedValue.isEmpty
                ? null
                : options.contains(savedValue)
                ? savedValue
                : _otherLeavingReason);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              value: effectiveSelection,
              decoration: InputDecoration(
                labelText: widget.label,
                hintText: 'Select last grade',
                errorText: widget.errorText,
              ),
              items: [
                ...options.map(
                  (name) => DropdownMenuItem(value: name, child: Text(name)),
                ),
                const DropdownMenuItem(
                  value: _otherLeavingReason,
                  child: Text('Other'),
                ),
              ],
              onChanged: snapshot.connectionState != ConnectionState.done
                  ? null
                  : (value) => setState(() {
                      _selected = value;
                      if (value == null || value == _otherLeavingReason) {
                        widget.controller.clear();
                      } else {
                        widget.controller.text = value;
                      }
                    }),
            ),
            if (snapshot.connectionState != ConnectionState.done) ...[
              const SizedBox(height: 8),
              const Text(
                'Loading grades...',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
            if (snapshot.connectionState == ConnectionState.done &&
                effectiveSelection == _otherLeavingReason) ...[
              const SizedBox(height: 8),
              TextField(
                controller: widget.controller,
                decoration: const InputDecoration(
                  labelText: 'Other grade',
                  hintText: 'Enter the last grade attended',
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

Future<void> _openStudentDocument(
  AdmissionsApiClient api,
  String url,
  String fileName,
) async {
  if (!url.startsWith('/api/students/')) {
    await openDocumentUrl(url);
    return;
  }
  final bytes = await api.getLocalStudentDocumentBytes(url);
  final mimeType =
      AdmissionsApiClient.studentDocumentMimeTypes[fileName
          .split('.')
          .last
          .toLowerCase()] ??
      'application/octet-stream';
  await openDocumentBytes(bytes, mimeType, fileName);
}

class StudentDocumentsPanel extends StatefulWidget {
  const StudentDocumentsPanel({
    super.key,
    required this.api,
    required this.customSchoolId,
    required this.customStudentId,
    this.onChanged,
    this.proposed,
    this.readOnly = false,
  });

  final bool readOnly;
  final Map<String, dynamic>? proposed;
  final AdmissionsApiClient api;
  final String customSchoolId;
  final String customStudentId;
  final VoidCallback? onChanged;

  @override
  State<StudentDocumentsPanel> createState() => _StudentDocumentsFormState();
}

class _StudentDocumentsFormState extends State<StudentDocumentsPanel> {
  static const _maxDocumentBytes = 5 * 1024 * 1024;
  static const _documentTypes = [
    (title: 'Student photo', type: 'PHOTO'),
    (title: 'Birth certificate', type: 'BIRTH_CERTIFICATE'),
    (title: 'Weighing card', type: 'WEIGHING_CARD'),
    (title: 'Immunization card', type: 'IMMUNIZATION_CARD'),
  ];

  late Future<List<AdmissionStudentDocument>> _documentsFuture;
  bool _choosingFile = false;
  String? _uploadingType;
  String? _deletingType;
  String? _uploadError;
  Completer<String?>? _draftReason;
  String _actionTitle = '';
  ProfileChangeDraft _reason = ProfileChangeDraft();

  Future<String?> _askDraftReason(String title) {
    final pending = Completer<String?>();
    setState(() {
      _draftReason = pending;
      _actionTitle = title;
      _reason = ProfileChangeDraft();
    });
    return pending.future;
  }

  void _finishDraftReason(String? value) {
    _draftReason?.complete(value);
    setState(() => _draftReason = null);
  }

  @override
  void dispose() {
    _draftReason?.complete(null);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _documentsFuture = _loadDocuments();
  }

  Future<List<AdmissionStudentDocument>> _loadDocuments() {
    if (widget.customStudentId.trim().isEmpty) {
      return Future.value(const <AdmissionStudentDocument>[]);
    }
    return widget.api.getStudentDocuments(
      customSchoolId: widget.customSchoolId,
      customStudentId: widget.customStudentId,
    );
  }

  void _reloadDocuments() {
    final nextDocuments = _loadDocuments();
    setState(() {
      _documentsFuture = nextDocuments;
    });
  }

  Future<void> _pickAndUpload(
    String documentType, {
    required bool replacing,
  }) async {
    if (_choosingFile || _uploadingType != null || _deletingType != null) {
      return;
    }
    _choosingFile = true;
    if (_uploadError != null) setState(() => _uploadError = null);
    try {
      final result = await FilePicker.pickFiles(
        allowMultiple: false,
        type: FileType.custom,
        allowedExtensions: AdmissionsApiClient.studentDocumentMimeTypes.keys
            .toList(),
        withData: true,
        cancelUploadOnWindowBlur: false,
      );
      if (!mounted || result == null || result.files.isEmpty) return;
      final file = result.files.single;
      if (file.size > _maxDocumentBytes) {
        setState(() => _uploadError = 'File must be 5 MB or smaller.');
        return;
      }
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        setState(() => _uploadError = 'The selected file could not be read.');
        return;
      }
      if (widget.proposed case final proposed?) {
        setState(() {
          proposed[documentType] = {
            'action': 'upload',
            'fileName': file.name,
            'content': base64Encode(bytes),
          };
        });
        return;
      }
      String? reason;
      if (replacing) {
        reason = await _askDraftReason('Replace student document');
        if (reason == null || !mounted) return;
      }
      setState(() => _uploadingType = documentType);
      await widget.api.uploadStudentDocument(
        customSchoolId: widget.customSchoolId,
        customStudentId: widget.customStudentId,
        documentType: documentType,
        fileName: file.name,
        bytes: bytes,
        changeReason: reason,
      );
      if (!mounted) return;
      _reloadDocuments();
      _showMessage('Document uploaded successfully.');
      widget.onChanged?.call();
    } on AdmissionsApiException catch (error) {
      if (mounted) setState(() => _uploadError = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _uploadError = 'Could not upload this document. Please retry.',
        );
      }
    } finally {
      _choosingFile = false;
      if (mounted) setState(() => _uploadingType = null);
    }
  }

  Future<void> _viewDocument(AdmissionStudentDocument document) async {
    if (document.documentId.trim().isEmpty) {
      _showMessage('The uploaded document link is unavailable.');
      return;
    }
    prepareDocumentWindow();
    try {
      final downloadUrl = await widget.api.getStudentDocumentDownloadUrl(
        customSchoolId: widget.customSchoolId,
        customStudentId: widget.customStudentId,
        documentId: document.documentId,
      );
      await _openStudentDocument(widget.api, downloadUrl, document.fileName);
    } on AdmissionsApiException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (_) {
      if (mounted) _showMessage('Could not open this document securely.');
    }
  }

  Future<void> _removeDocument(AdmissionStudentDocument document) async {
    if (_choosingFile || _deletingType != null || _uploadingType != null) {
      return;
    }
    if (widget.proposed case final proposed?) {
      setState(() => proposed[document.documentType] = {'action': 'remove'});
      return;
    }
    final isPhoto = document.documentType.toUpperCase() == 'PHOTO';
    final title = isPhoto
        ? 'Remove student photo?'
        : 'Delete ${document.fileName.isEmpty ? 'this document' : document.fileName}?';
    final reason = await _askDraftReason(title);
    if (reason == null || !mounted) return;
    setState(() => _deletingType = document.documentType);
    try {
      await widget.api.deleteStudentDocument(
        customSchoolId: widget.customSchoolId,
        customStudentId: widget.customStudentId,
        fileUrl: document.fileUrl,
        changeReason: reason,
      );
      if (!mounted) return;
      _reloadDocuments();
      _showMessage(isPhoto ? 'Student photo removed.' : 'Document removed.');
      widget.onChanged?.call();
    } on AdmissionsApiException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (_) {
      if (mounted) {
        _showMessage('Could not delete this document. Please retry.');
      }
    } finally {
      if (mounted) setState(() => _deletingType = null);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.customStudentId.trim().isEmpty) {
      return const _LookupEmptyBox(
        message: 'Save the student information before uploading documents.',
      );
    }
    return FutureBuilder<List<AdmissionStudentDocument>>(
      future: _documentsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _LookupLoadingRows(message: 'Loading documents');
        }
        if (snapshot.hasError) {
          return Column(
            children: [
              const _LookupErrorBox(
                message: 'Could not load the student documents.',
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _reloadDocuments,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try again'),
              ),
            ],
          );
        }
        final byType = {
          for (final document in snapshot.data ?? const [])
            document.documentType.toUpperCase(): document,
        };
        return Column(
          children: [
            if (_uploadError case final error?) ...[
              _LookupErrorBox(message: error),
              const SizedBox(height: 10),
            ],
            if (_draftReason != null) ...[
              Text(
                _actionTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              ProfileChangeFields(
                record: 'document',
                draft: _reason,
                data: const {},
                reasonOnly: true,
                onChanged: () => setState(() {}),
              ),
              Wrap(
                spacing: 10,
                children: [
                  TextButton(
                    onPressed: () => _finishDraftReason(null),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: _reason.validate(const {}, parent: true) != null
                        ? null
                        : () => _finishDraftReason(_reason.description),
                    child: const Text('Continue'),
                  ),
                ],
              ),
              const Divider(height: 24),
            ],
            for (final spec in _documentTypes) ...[
              _StudentDocumentTile(
                title: spec.title,
                documentType: spec.type,
                document: byType[spec.type],
                uploading: _uploadingType == spec.type,
                deleting: _deletingType == spec.type,
                onUpload: widget.readOnly || _draftReason != null
                    ? null
                    : () => _pickAndUpload(
                        spec.type,
                        replacing: byType.containsKey(spec.type),
                      ),
                onView: byType[spec.type] == null
                    ? null
                    : () => _viewDocument(byType[spec.type]!),
                onRemove:
                    widget.readOnly ||
                        _draftReason != null ||
                        byType[spec.type] == null
                    ? null
                    : () => _removeDocument(byType[spec.type]!),
              ),
              if (widget.proposed?[spec.type] case final Map change)
                ListTile(
                  title: Text(
                    change['action'] == 'remove'
                        ? 'Removal proposed'
                        : "Proposed file · ${change['fileName']}",
                  ),
                  trailing: TextButton(
                    onPressed: () =>
                        setState(() => widget.proposed!.remove(spec.type)),
                    child: const Text('Undo'),
                  ),
                ),
              if (spec != _documentTypes.last) const SizedBox(height: 10),
            ],
          ],
        );
      },
    );
  }
}

class _AdmissionReviewForm extends StatelessWidget {
  const _AdmissionReviewForm({
    required this.flow,
    required this.householdName,
    required this.totalSteps,
  });

  final _AdmissionFlowKind flow;
  final String householdName;
  final int totalSteps;

  @override
  Widget build(BuildContext context) {
    final reviewTitle = switch (flow) {
      _AdmissionFlowKind.primaryGuardian => 'Household path',
      _AdmissionFlowKind.additionalGuardian => 'Guardian path',
      _AdmissionFlowKind.student => 'Student path',
    };
    final reviewValue = switch (flow) {
      _AdmissionFlowKind.primaryGuardian =>
        'Create a new household with this primary guardian',
      _AdmissionFlowKind.additionalGuardian =>
        'Add this guardian to $householdName',
      _AdmissionFlowKind.student => 'Add this student to $householdName',
    };
    final nextAction = switch (flow) {
      _AdmissionFlowKind.primaryGuardian =>
        'Create household dashboard and return there',
      _AdmissionFlowKind.additionalGuardian =>
        'Save guardian and return to household dashboard',
      _AdmissionFlowKind.student =>
        'Submit student onboarding for school review',
    };
    return Column(
      children: [
        _ReviewBlock(title: reviewTitle, value: reviewValue),
        _ReviewBlock(
          title: 'Setup progress',
          value: '$totalSteps sections ready for confirmation',
        ),
        _ReviewBlock(title: 'Next backend action', value: nextAction),
        const SizedBox(height: 8),
        CheckboxListTile(
          value: false,
          onChanged: (_) {},
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(
            flow == _AdmissionFlowKind.student
                ? 'I confirm that the student information is accurate.'
                : 'I confirm that the guardian information is accurate.',
          ),
        ),
      ],
    );
  }
}

class _ReviewBlock extends StatelessWidget {
  const _ReviewBlock({required this.title, required this.value});
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFB),
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: _TwoLine(title, value),
    );
  }
}

class _StudentDocumentTile extends StatelessWidget {
  const _StudentDocumentTile({
    required this.title,
    required this.documentType,
    required this.document,
    required this.uploading,
    required this.deleting,
    required this.onUpload,
    required this.onView,
    required this.onRemove,
  });

  final String title;
  final String documentType;
  final AdmissionStudentDocument? document;
  final bool uploading;
  final bool deleting;
  final VoidCallback? onUpload;
  final VoidCallback? onView;
  final VoidCallback? onRemove;

  String _formatSize(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final saved = document;
    final busy = uploading || deleting;
    final summary = Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: saved == null
                ? const Color(0xFFF1F5F7)
                : AppColors.greenSoft,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(
            saved == null
                ? Icons.upload_file_outlined
                : Icons.description_outlined,
            color: saved == null ? AppColors.muted : AppColors.green,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppColors.text,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                saved == null
                    ? 'PDF, image, or Word document · max 5 MB'
                    : [
                        saved.fileName.isEmpty ? documentType : saved.fileName,
                        _formatSize(saved.fileSize),
                      ].where((value) => value.isNotEmpty).join(' · '),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: saved == null ? AppColors.muted : AppColors.green,
                  fontSize: 11,
                  fontWeight: saved == null ? FontWeight.w600 : FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final actions = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        if (busy)
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else ...[
          if (saved != null)
            IconButton(
              tooltip: 'View document',
              onPressed: onView,
              icon: const Icon(Icons.open_in_new_rounded),
            ),
          if (onUpload != null)
            OutlinedButton(
              onPressed: onUpload,
              child: Text(saved == null ? 'Upload' : 'Replace'),
            ),
          if (saved != null && onRemove != null)
            if (documentType == 'PHOTO')
              TextButton(
                onPressed: onRemove,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.red,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const Text('Remove photo'),
              )
            else
              IconButton(
                tooltip: 'Remove document',
                color: AppColors.red,
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
        ],
      ],
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (saved != null && constraints.maxWidth < 460) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [summary, const SizedBox(height: 8), actions],
            );
          }
          return Row(
            children: [
              Expanded(child: summary),
              const SizedBox(width: 8),
              actions,
            ],
          );
        },
      ),
    );
  }
}

class _ResponsiveFormGrid extends StatelessWidget {
  const _ResponsiveFormGrid({
    required this.children,
    this.minTwoColumnWidth = 720,
  });
  final List<Widget> children;
  final double minTwoColumnWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoColumns = constraints.maxWidth >= minTwoColumnWidth;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: children
              .map(
                (child) => SizedBox(
                  width: twoColumns
                      ? (constraints.maxWidth - 14) / 2
                      : constraints.maxWidth,
                  child: child,
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.hint,
    this.maxLines = 1,
    this.controller,
    this.keyboardType,
    this.errorText,
  });

  final String label;
  final String hint;
  final int maxLines;
  final TextEditingController? controller;
  final TextInputType? keyboardType;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      onChanged: (_) => const _AdmissionDraftChanged().dispatch(context),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        errorText: errorText,
      ),
    );
  }
}

class _SelectField extends StatelessWidget {
  const _SelectField({
    required this.label,
    required this.value,
    this.options,
    this.selectedValue,
    this.onChanged,
    this.errorText,
  });
  final String label;
  final String value;
  final List<String>? options;
  final String? selectedValue;
  final ValueChanged<String?>? onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final items = options ?? [value];
    final current = selectedValue != null && items.contains(selectedValue)
        ? selectedValue
        : value;
    return DropdownButtonFormField<String>(
      value: items.contains(current) ? current : items.first,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, errorText: errorText),
      items: items
          .map((item) => DropdownMenuItem(value: item, child: Text(item)))
          .toList(),
      onChanged: onChanged,
    );
  }
}

class _GuardianBirthDateField extends StatefulWidget {
  const _GuardianBirthDateField({
    super.key,
    required this.draft,
    this.optional = false,
    this.errorText,
  });

  final _GuardianBirthDateDraft draft;
  final bool optional;
  final String? errorText;

  @override
  State<_GuardianBirthDateField> createState() =>
      _GuardianBirthDateFieldState();
}

class _GuardianBirthDateFieldState extends State<_GuardianBirthDateField> {
  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final dateFields = [
      Expanded(
        flex: 2,
        child: DropdownButtonFormField<int>(
          key: const Key('guardian-birth-day'),
          value: draft.day,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Day'),
          items: [
            if (widget.optional) const DropdownMenuItem(child: Text('—')),
            for (var day = 1; day <= 31; day++)
              DropdownMenuItem(value: day, child: Text('$day')),
          ],
          onChanged: (day) => setState(() => draft.day = day),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        flex: 4,
        child: DropdownButtonFormField<int>(
          key: const Key('guardian-birth-month'),
          value: draft.month,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Month'),
          items: [
            if (widget.optional) const DropdownMenuItem(child: Text('—')),
            for (final (index, name) in GuardianBirthDate.monthNames.indexed)
              DropdownMenuItem(value: index + 1, child: Text(name)),
          ],
          onChanged: (month) => setState(() => draft.month = month),
        ),
      ),
    ];
    final yearField = TextField(
      key: const Key('guardian-birth-year'),
      controller: draft.year,
      onChanged: (_) => const _AdmissionDraftChanged().dispatch(context),
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(4),
      ],
      decoration: const InputDecoration(
        labelText: 'Year (optional)',
        hintText: 'YYYY',
      ),
    );
    final stackedFields = Column(
      children: [
        Row(children: dateFields),
        const SizedBox(height: 8),
        yearField,
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.optional ? 'Date of birth (optional)' : 'Date of birth'),
        const SizedBox(height: 8),
        if (widget.optional)
          stackedFields
        else
          LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth < 380
                ? stackedFields
                : Row(
                    children: [
                      ...dateFields,
                      const SizedBox(width: 8),
                      Expanded(flex: 3, child: yearField),
                    ],
                  ),
          ),
        if (widget.errorText case final error?) ...[
          const SizedBox(height: 4),
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({required this.label, this.controller, this.errorText});
  final String label;
  final TextEditingController? controller;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    Future<void> chooseDate() async {
      final now = DateTime.now();
      final current = DateTime.tryParse(controller?.text.trim() ?? '');
      final selected = await showDatePicker(
        context: context,
        initialDate: current ?? now,
        firstDate: DateTime(1900),
        lastDate: DateTime(now.year + 20),
      );
      if (selected != null) {
        controller?.text = selected.toIso8601String().split('T').first;
        if (context.mounted) const _AdmissionDraftChanged().dispatch(context);
      }
    }

    return TextField(
      controller: controller,
      keyboardType: TextInputType.datetime,
      onChanged: (_) => const _AdmissionDraftChanged().dispatch(context),
      decoration: InputDecoration(
        labelText: label,
        hintText: 'YYYY-MM-DD',
        suffixIcon: IconButton(
          tooltip: 'Choose $label',
          onPressed: chooseDate,
          icon: const Icon(Icons.calendar_today_rounded),
        ),
        errorText: errorText,
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        children: [
          const Icon(Icons.inbox_outlined, color: AppColors.muted, size: 36),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(color: AppColors.muted)),
        ],
      ),
    );
  }
}

class _AdmissionsLoadingCard extends StatelessWidget {
  const _AdmissionsLoadingCard();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(28),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            SizedBox(width: 14),
            Flexible(
              child: Text(
                'Loading admissions data...',
                style: TextStyle(color: AppColors.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdmissionsErrorCard extends StatelessWidget {
  const _AdmissionsErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Card(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 230),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 36),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  color: AppColors.red,
                  size: 44,
                ),
                const SizedBox(height: 14),
                const Text(
                  'Unable to load admissions data',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ApplicantDetailScreen extends StatefulWidget {
  const _ApplicantDetailScreen({
    required this.application,
    required this.customSchoolId,
    required this.api,
  });

  final _StudentApplication application;
  final String customSchoolId;
  final AdmissionsApiClient api;

  @override
  State<_ApplicantDetailScreen> createState() => _ApplicantDetailScreenState();
}

class _ApplicantDetailScreenState extends State<_ApplicantDetailScreen> {
  late Future<_ApplicantDetailData> _detailFuture;
  late StudentApplicationStatus _status;
  bool _updatingStatus = false;

  @override
  void initState() {
    super.initState();
    _status = widget.application.status;
    _detailFuture = _loadDetail();
  }

  Future<_ApplicantDetailData> _loadDetail() async {
    final student = await widget.api.getStudentDetails(
      customSchoolId: widget.customSchoolId,
      customStudentId: widget.application.studentId,
    );
    if (mounted) {
      setState(() => _status = _studentStatusFromApi(student.status));
    }
    final householdId = student.householdId ?? widget.application.householdId;
    final results = await Future.wait([
      if (householdId != null)
        widget.api.getGuardians(
          customSchoolId: widget.customSchoolId,
          householdId: householdId,
        )
      else
        Future.value(const <AdmissionGuardian>[]),
      if (householdId != null)
        widget.api.getStudents(
          customSchoolId: widget.customSchoolId,
          householdId: householdId,
        )
      else
        Future.value(const <AdmissionStudent>[]),
      widget.api.getStudentDocuments(
        customSchoolId: widget.customSchoolId,
        customStudentId: student.customStudentId,
      ),
      widget.api.getDefaultMedicalConditions(),
      widget.api.getDefaultVaccinations(),
      if (_admissionText(student.rawJson['admissionId']).isNotEmpty)
        widget.api.getAdmissionFinances(
          widget.customSchoolId,
          student.customStudentId,
        )
      else
        Future<AdmissionFinances?>.value(),
    ]);
    final guardians = results[0] as List<AdmissionGuardian>;
    AdmissionGuardian? guardian;
    if (guardians.isNotEmpty) {
      final summary = guardians.firstWhere(
        (item) => item.isPrimary,
        orElse: () => guardians.first,
      );
      guardian = await widget.api.getGuardianDetails(
        customSchoolId: widget.customSchoolId,
        customGuardianId: summary.customGuardianId,
      );
    }
    return _ApplicantDetailData(
      student: student,
      guardian: guardian,
      householdStudents: results[1] as List<AdmissionStudent>,
      documents: results[2] as List<AdmissionStudentDocument>,
      conditionOptions: results[3] as List<AdmissionMedicalConditionOption>,
      vaccinationOptions: results[4] as List<AdmissionVaccinationOption>,
      finances: results[5] as AdmissionFinances?,
    );
  }

  void _reloadDetail() {
    final nextDetail = _loadDetail();
    setState(() {
      _detailFuture = nextDetail;
    });
  }

  Future<void> _editApplication(
    AdmissionStudent student, {
    int initialStep = 0,
  }) async {
    if (_updatingStatus) return;
    setState(() => _updatingStatus = true);
    try {
      await showStudentRecordEditor(
        context: context,
        api: widget.api,
        school: widget.customSchoolId,
        studentId: student.customStudentId,
        initialStep: initialStep,
        editApplication: true,
      );
      if (mounted) _reloadDetail();
    } catch (error) {
      if (mounted) {
        _reloadDetail();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _updatingStatus = false);
    }
  }

  Future<void> _reviewApplication(
    _StudentReviewDecision decision,
    String? reviewVersion,
  ) async {
    if (_updatingStatus) return;
    final note = await showDialog<String>(
      context: context,
      builder: (context) => _StudentReviewDialog(decision: decision),
    );
    if (note == null || !mounted) return;
    setState(() => _updatingStatus = true);
    try {
      if (decision == _StudentReviewDecision.returnForChanges) {
        await widget.api.returnStudentApplicationForChanges(
          school: widget.customSchoolId,
          studentId: widget.application.studentId,
          reviewVersion: reviewVersion,
          note: note,
        );
      } else {
        await widget.api.decideAdmissionReview(
          customSchoolId: widget.customSchoolId,
          personId: widget.application.studentId,
          guardian: false,
          reviewVersion: reviewVersion,
          decisionNote: note,
          status: decision == _StudentReviewDecision.approve
              ? 'APPROVED'
              : 'REJECTED',
        );
      }
      if (!mounted) return;
      _reloadDetail();
      _showMessage(switch (decision) {
        _StudentReviewDecision.approve => 'Application approved.',
        _StudentReviewDecision.returnForChanges =>
          'Application returned to the sender.',
        _StudentReviewDecision.reject => 'Application rejected.',
      });
    } on AdmissionsApiException catch (error) {
      if (mounted) {
        _showMessage(error.message);
        _reloadDetail();
      }
    } finally {
      if (mounted) setState(() => _updatingStatus = false);
    }
  }

  Future<void> _changeReviewGroupExemptions(
    AdmissionFinances finances,
    String? reviewVersion,
    List<AdmissionGroupExemption> exemptions,
  ) async {
    if (_updatingStatus) return;
    setState(() => _updatingStatus = true);
    try {
      await widget.api.saveAdmissionReviewGroupExemptions(
        widget.customSchoolId,
        widget.application.studentId,
        finances.reviewExemptionsPayload(reviewVersion, exemptions),
      );
      if (mounted) _reloadDetail();
    } on AdmissionsApiException catch (error) {
      if (mounted) {
        _showMessage(error.message);
        _reloadDetail();
      }
    } catch (error) {
      if (mounted) _showMessage('$error');
    } finally {
      if (mounted) setState(() => _updatingStatus = false);
    }
  }

  Future<void> _viewDocument(AdmissionStudentDocument document) async {
    if (document.documentId.trim().isEmpty) {
      _showMessage('The uploaded document link is unavailable.');
      return;
    }
    prepareDocumentWindow();
    try {
      final url = await widget.api.getStudentDocumentDownloadUrl(
        customSchoolId: widget.customSchoolId,
        customStudentId: widget.application.studentId,
        documentId: document.documentId,
      );
      await _openStudentDocument(widget.api, url, document.fileName);
    } on AdmissionsApiException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (_) {
      if (mounted) _showMessage('Could not open this document securely.');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F8F7),
      body: SafeArea(
        child: Column(
          children: [
            _ApplicantDetailTopBar(
              application: widget.application,
              status: _status,
              onBack: () => Navigator.pop(context),
            ),
            Expanded(
              child: FutureBuilder<_ApplicantDetailData>(
                future: _detailFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: _AdmissionsLoadingCard(),
                    );
                  }
                  if (snapshot.hasError || snapshot.data == null) {
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: _AdmissionsErrorCard(
                        message: snapshot.error.toString(),
                        onRetry: _reloadDetail,
                      ),
                    );
                  }
                  final data = snapshot.data!;
                  final householdId =
                      data.student.householdId ??
                      widget.application.householdId;
                  final reviewVersion =
                      data.student.rawJson['admissionReviewVersion'] as String?;
                  final readOnly = SchoolAdminImpersonationScope.active(context);
                  return _ApplicantDetailWorkspace(
                    application: widget.application,
                    data: data,
                    status: _status,
                    updatingStatus: _updatingStatus,
                    canEdit:
                        !readOnly &&
                        _status != StudentApplicationStatus.rejected &&
                        data.finances?.canWithdraw != false,
                    canDecide: !readOnly && data.finances?.canDecide != false,
                    onEdit: () => _editApplication(data.student),
                    onEditStep: (step) =>
                        _editApplication(data.student, initialStep: step),
                    onGroupExemptionsChanged:
                        !readOnly && !_updatingStatus &&
                            _isSubmittedAdmission(data.student.status) &&
                            data.finances?.canEditGroupAdjustments == true
                        ? (exemptions) => _changeReviewGroupExemptions(
                            data.finances!,
                            reviewVersion,
                            exemptions,
                          )
                        : null,
                    onOpenHousehold: householdId != null
                        ? () async {
                            await openStudentHousehold(
                              context: context,
                              api: widget.api,
                              school: widget.customSchoolId,
                              studentId: data.student.customStudentId,
                              householdId: householdId,
                            );
                            if (mounted) _reloadDetail();
                          }
                        : null,
                    onApprove: data.finances?.canApprove == false
                        ? null
                        : () => _reviewApplication(
                            _StudentReviewDecision.approve,
                            reviewVersion,
                          ),
                    onReturn: data.finances?.canReturnForChanges == true
                        ? () => _reviewApplication(
                            _StudentReviewDecision.returnForChanges,
                            reviewVersion,
                          )
                        : null,
                    onReject: () => _reviewApplication(
                      _StudentReviewDecision.reject,
                      reviewVersion,
                    ),
                    onViewDocument: _viewDocument,
                    history:
                        data.student.rawJson['admissionReviewVersion'] == null
                        ? null
                        : StudentRecordHistoryPanel(
                            api: widget.api,
                            school: widget.customSchoolId,
                            student: data.student.customStudentId,
                            onChanged: () {
                              if (mounted) _reloadDetail();
                            },
                          ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _StudentReviewDecision { approve, returnForChanges, reject }

class _StudentReviewDialog extends StatefulWidget {
  const _StudentReviewDialog({required this.decision});

  final _StudentReviewDecision decision;

  @override
  State<_StudentReviewDialog> createState() => _StudentReviewDialogState();
}

class _StudentReviewDialogState extends State<_StudentReviewDialog> {
  final _form = GlobalKey<FormState>();
  String _note = '';

  @override
  Widget build(BuildContext context) {
    final (label, message, noteLabel) = switch (widget.decision) {
      _StudentReviewDecision.approve => (
        'Approve application',
        'This activates the student record and posts the fees and adjustments shown.',
        'Decision note (optional)',
      ),
      _StudentReviewDecision.returnForChanges => (
        'Return for changes',
        'The sender can read your note, edit the application and submit it for review again.',
        'What needs to change? (required)',
      ),
      _StudentReviewDecision.reject => (
        'Reject application',
        'This closes the application and records your reason in History. Proposed fees and adjustments will not be posted.',
        'Reason for rejection (required)',
      ),
    };
    final required = widget.decision != _StudentReviewDecision.approve;
    return AlertDialog(
      title: Text('$label?'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message),
              const SizedBox(height: 12),
              TextFormField(
                maxLength: 500,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(labelText: noteLabel),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (value) => required && (value ?? '').trim().isEmpty
                    ? 'Enter a note before continuing.'
                    : null,
                onSaved: (value) => _note = (value ?? '').trim(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Back'),
        ),
        FilledButton(
          style: widget.decision == _StudentReviewDecision.reject
              ? FilledButton.styleFrom(backgroundColor: AppColors.red)
              : null,
          onPressed: () {
            final form = _form.currentState!;
            if (!form.validate()) return;
            form.save();
            Navigator.pop(context, _note);
          },
          child: Text(label),
        ),
      ],
    );
  }
}

class _ApplicationReviewNote extends StatelessWidget {
  const _ApplicationReviewNote({required this.title, required this.note});

  final String title;
  final String note;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.amber.withValues(alpha: .09),
      border: Border.all(color: AppColors.amber.withValues(alpha: .35)),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(note),
      ],
    ),
  );
}

class _ApplicantDetailTopBar extends StatelessWidget {
  const _ApplicantDetailTopBar({
    required this.application,
    required this.status,
    required this.onBack,
  });

  final _StudentApplication application;
  final StudentApplicationStatus status;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 74),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 6),
          _InitialAvatar(name: application.studentName),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  application.studentName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  displayPublicIds(
                    'Application ${application.admissionId ?? application.id ?? ''} · ${application.studentId}',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ),
          _StatusPill(label: status.label, color: status.color),
        ],
      ),
    );
  }
}

class _ApplicantDetailWorkspace extends StatelessWidget {
  const _ApplicantDetailWorkspace({
    required this.application,
    required this.data,
    required this.status,
    required this.updatingStatus,
    required this.canEdit,
    required this.canDecide,
    required this.onEdit,
    required this.onEditStep,
    required this.onGroupExemptionsChanged,
    required this.onOpenHousehold,
    required this.onApprove,
    required this.onReject,
    required this.onReturn,
    required this.onViewDocument,
    required this.history,
  });

  final _StudentApplication application;
  final _ApplicantDetailData data;
  final StudentApplicationStatus status;
  final bool updatingStatus;
  final bool canEdit;
  final bool canDecide;
  final VoidCallback onEdit;
  final ValueChanged<int> onEditStep;
  final Future<void> Function(List<AdmissionGroupExemption>)?
  onGroupExemptionsChanged;
  final VoidCallback? onOpenHousehold;
  final VoidCallback? onApprove;
  final VoidCallback onReject;
  final VoidCallback? onReturn;
  final ValueChanged<AdmissionStudentDocument> onViewDocument;
  final Widget? history;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1040;
        final returned = data.finances?.returnedForChanges == true;
        final rejected = status == StudentApplicationStatus.rejected;
        final note = data.finances?.reviewNote ?? '';
        final content = Column(
          children: [
            if (note.isNotEmpty && (returned || rejected)) ...[
              _ApplicationReviewNote(
                title: returned
                    ? 'Returned for changes'
                    : 'Reason for rejection',
                note: note,
              ),
              const SizedBox(height: 14),
            ],
            _ApplicantInformationColumn(
              application: application,
              data: data,
              onEditStep: canEdit ? onEditStep : null,
              onGroupExemptionsChanged: onGroupExemptionsChanged,
              onViewDocument: onViewDocument,
              history: history,
            ),
          ],
        );
        final sidebar = _ApplicantDecisionSidebar(
          status: status,
          updating: updatingStatus,
          canEdit: canEdit,
          canDecide: canDecide,
          application: application,
          onEdit: onEdit,
          onOpenHousehold: onOpenHousehold,
          onApprove: onApprove,
          financeApprovalMessage: data.finances?.canApprove != false
              ? null
              : data.finances!.needsReview
              ? 'The fee breakdown changed. Withdraw and review the application again.'
              : 'A different authorized finance approver must approve the proposed adjustments.',
          onReject: onReject,
          onReturn: onReturn,
          returnedForChanges: data.finances?.returnedForChanges == true,
        );
        return SingleChildScrollView(
          padding: EdgeInsets.all(wide ? 24 : 16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1500),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: content),
                        const SizedBox(width: 18),
                        SizedBox(width: 310, child: sidebar),
                      ],
                    )
                  : Column(
                      children: [content, const SizedBox(height: 16), sidebar],
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _ApplicantInformationColumn extends StatelessWidget {
  const _ApplicantInformationColumn({
    required this.application,
    required this.data,
    required this.onEditStep,
    required this.onGroupExemptionsChanged,
    required this.onViewDocument,
    required this.history,
  });

  final _StudentApplication application;
  final _ApplicantDetailData data;
  final ValueChanged<int>? onEditStep;
  final Future<void> Function(List<AdmissionGroupExemption>)?
  onGroupExemptionsChanged;
  final ValueChanged<AdmissionStudentDocument> onViewDocument;
  final Widget? history;

  @override
  Widget build(BuildContext context) {
    final student = data.student;
    final raw = student.rawJson;
    final country = _admissionMap(raw['countryOfBirth']);
    final city = _admissionMap(raw['cityOfBirth']);
    return Column(
      children: [
        if (data.finances case final finances?) ...[
          _ApplicantSectionCard(
            title: 'Fees & Requirements',
            onEdit:
                onEditStep != null &&
                    (_isSubmittedAdmission(student.status) ||
                        student.status.toUpperCase() == 'DRAFT')
                ? () => onEditStep!(_AdmissionSideDrawerState._feesStep)
                : null,
            child: AdmissionFinancePanel(
              finances: finances,
              adjustments: finances.adjustments,
              note: finances.note,
              readOnly: true,
              posted: student.status.toUpperCase() == 'ACTIVE',
              onGroupExemptionsChanged: onGroupExemptionsChanged,
            ),
          ),
          const SizedBox(height: 14),
        ],
        _ApplicantSectionCard(
          number: 1,
          title: 'Student Information',
          onEdit: onEditStep == null ? null : () => onEditStep!(0),
          child: _ApplicantDetailGrid(
            fields: [
              ('First name', _applicationDetailValue(raw['firstName'])),
              ('Last name', _applicationDetailValue(raw['lastName'])),
              ('Middle name', _applicationDetailValue(raw['middleName'])),
              ('Gender', _applicationDetailValue(student.gender)),
              ('Date of birth', _formatDateText(student.dateOfBirth)),
              ('Applying for class & section', student.classAndSectionLabel),
              (
                'Country of birth',
                _applicationDetailValue(
                  country?['name'] ?? country?['countryName'],
                ),
              ),
              ('City of birth', _applicationDetailValue(city?['name'])),
              ('Application type', application.type),
              ('Applied date', application.appliedDate),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _ApplicantSectionCard(
          number: 2,
          title: 'Medical Conditions & Allergies',
          onEdit: onEditStep == null ? null : () => onEditStep!(2),
          child: _ApplicantMedicalContent(
            student: student,
            conditionOptions: data.conditionOptions,
          ),
        ),
        const SizedBox(height: 14),
        _ApplicantSectionCard(
          number: 3,
          title: 'Vaccination Records',
          onEdit: onEditStep == null ? null : () => onEditStep!(3),
          child: _ApplicantVaccinationContent(
            student: student,
            vaccinationOptions: data.vaccinationOptions,
          ),
        ),
        const SizedBox(height: 14),
        _ApplicantSectionCard(
          number: 4,
          title: 'School History',
          onEdit: onEditStep == null ? null : () => onEditStep!(4),
          child: _ApplicantSchoolHistory(student: student),
        ),
        const SizedBox(height: 14),
        _ApplicantSectionCard(
          number: 5,
          title: 'Required Documents',
          onEdit: onEditStep == null ? null : () => onEditStep!(5),
          child: _ApplicantDocuments(
            documents: data.documents,
            onViewDocument: onViewDocument,
          ),
        ),
        const SizedBox(height: 14),
        _ApplicantSectionCard(
          title: 'Guardian / Parent',
          child: _ApplicantGuardianContent(guardian: data.guardian),
        ),
        if (data.otherApplications.isNotEmpty) ...[
          const SizedBox(height: 14),
          _ApplicantSectionCard(
            title: 'Other Applications from this Household',
            child: Column(
              children: data.otherApplications
                  .map((student) => _RelatedApplicationRow(student: student))
                  .toList(),
            ),
          ),
        ],
        if (history != null) ...[const SizedBox(height: 14), history!],
      ],
    );
  }
}

String _applicationDetailValue(Object? value) {
  final text = _admissionText(value);
  return text.isEmpty ? 'Not provided' : text;
}

class _ApplicantDecisionSidebar extends StatelessWidget {
  const _ApplicantDecisionSidebar({
    required this.status,
    required this.updating,
    required this.application,
    required this.onEdit,
    required this.onOpenHousehold,
    required this.onApprove,
    required this.financeApprovalMessage,
    required this.canEdit,
    required this.canDecide,
    required this.onReject,
    required this.onReturn,
    required this.returnedForChanges,
  });

  final StudentApplicationStatus status;
  final bool updating;
  final _StudentApplication application;
  final VoidCallback onEdit;
  final VoidCallback? onOpenHousehold;
  final VoidCallback? onApprove;
  final String? financeApprovalMessage;
  final bool canEdit;
  final bool canDecide;
  final VoidCallback onReject;
  final VoidCallback? onReturn;
  final bool returnedForChanges;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'ACTIONS',
                  style: TextStyle(
                    color: AppColors.muted,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                    letterSpacing: .8,
                  ),
                ),
                const SizedBox(height: 14),
                if (updating)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      'Updating application…',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  )
                else ...[
                  if (status == StudentApplicationStatus.pendingApproval &&
                      !canDecide)
                    const Text(
                      'Awaiting a decision from an assigned approver.',
                    ),
                  if (status == StudentApplicationStatus.pendingApproval &&
                      canDecide) ...[
                    if (financeApprovalMessage != null) ...[
                      Text(financeApprovalMessage!),
                      const SizedBox(height: 9),
                    ],
                    FilledButton.icon(
                      onPressed: onApprove,
                      icon: const Icon(Icons.check_circle_outline_rounded),
                      label: const Text('Approve Application'),
                    ),
                    if (onReturn != null) ...[
                      const SizedBox(height: 9),
                      OutlinedButton.icon(
                        onPressed: onReturn,
                        icon: const Icon(Icons.assignment_return_outlined),
                        label: const Text('Return for changes'),
                      ),
                    ],
                    const SizedBox(height: 9),
                    OutlinedButton.icon(
                      onPressed: onReject,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.red,
                      ),
                      icon: const Icon(Icons.close_rounded),
                      label: const Text('Reject Application'),
                    ),
                  ],
                  if (status == StudentApplicationStatus.approved)
                    const _ApplicantApprovedNotice(),
                  if (status == StudentApplicationStatus.rejected)
                    const Text('Application rejected.'),
                  if (status == StudentApplicationStatus.draft)
                    Text(
                      returnedForChanges
                          ? canEdit
                                ? 'Make the requested changes and submit for review again.'
                                : 'The sender can edit and resubmit this application.'
                          : 'Complete the application before submitting it for review.',
                      style: const TextStyle(
                        color: AppColors.muted,
                        height: 1.45,
                      ),
                    ),
                  if (status != StudentApplicationStatus.pendingApproval &&
                      status != StudentApplicationStatus.rejected)
                    const SizedBox(height: 4),
                  if (canEdit &&
                      status != StudentApplicationStatus.rejected) ...[
                    const SizedBox(height: 9),
                    OutlinedButton.icon(
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit Application'),
                    ),
                  ],
                  if (onOpenHousehold != null) ...[
                    const SizedBox(height: 9),
                    OutlinedButton.icon(
                      onPressed: onOpenHousehold,
                      icon: const Icon(Icons.home_outlined, size: 18),
                      label: const Text('Go to Household'),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'TIMELINE',
                  style: TextStyle(
                    color: AppColors.muted,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                    letterSpacing: .8,
                  ),
                ),
                const SizedBox(height: 14),
                ..._timelineItems().map(
                  (item) => _TimelineItem(
                    label: item.$1,
                    detail: item.$2,
                    state: item.$3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<(String, String, _TimelineState)> _timelineItems() {
    final submitted = (
      'Application submitted',
      application.submittedDate,
      _TimelineState.done,
    );
    if (returnedForChanges) {
      return [
        submitted,
        ('Returned for changes', 'Awaiting edits', _TimelineState.current),
        ('Submit for review again', 'Pending', _TimelineState.pending),
      ];
    }
    if (status == StudentApplicationStatus.draft) {
      return [
        ('Application started', application.appliedDate, _TimelineState.done),
        ('Submit for review', 'Not yet submitted', _TimelineState.current),
      ];
    }
    if (status == StudentApplicationStatus.rejected) {
      return [
        submitted,
        ('Under review', 'Reviewed', _TimelineState.done),
        ('Application rejected', 'Not approved', _TimelineState.rejected),
      ];
    }
    final approved = status.isAdmitted;
    return [
      submitted,
      (
        'Under review',
        approved ? 'Reviewed' : 'Awaiting decision',
        approved ? _TimelineState.done : _TimelineState.current,
      ),
      (
        'Application approved',
        approved ? 'Approved' : 'Pending',
        approved ? _TimelineState.done : _TimelineState.pending,
      ),
      (
        'Student record activated',
        approved ? 'Active after approval' : 'Pending approval',
        approved ? _TimelineState.done : _TimelineState.pending,
      ),
    ];
  }
}

class _ApplicantApprovedNotice extends StatelessWidget {
  const _ApplicantApprovedNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.green.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.green.withValues(alpha: .25)),
      ),
      child: const Column(
        children: [
          Icon(Icons.verified_rounded, color: AppColors.green),
          SizedBox(height: 6),
          Text(
            'Application approved',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          SizedBox(height: 3),
          Text(
            'The student record is active.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ApplicantSectionCard extends StatelessWidget {
  const _ApplicantSectionCard({
    required this.title,
    required this.child,
    this.number,
    this.onEdit,
  });

  final int? number;
  final String title;
  final Widget child;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                if (number != null) ...[
                  CircleAvatar(
                    radius: 11,
                    backgroundColor: AppColors.green,
                    child: Text(
                      '$number',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                ],
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
                if (onEdit != null)
                  TextButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text('Edit'),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(padding: const EdgeInsets.all(16), child: child),
        ],
      ),
    );
  }
}

class _ApplicantDetailGrid extends StatelessWidget {
  const _ApplicantDetailGrid({
    required this.fields,
    this.minTwoColumnWidth = 650,
  });
  final List<(String, String)> fields;
  final double minTwoColumnWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth >= minTwoColumnWidth
            ? (constraints.maxWidth - 24) / 2
            : constraints.maxWidth;
        return Wrap(
          spacing: 24,
          runSpacing: 16,
          children: fields
              .map(
                (field) => SizedBox(
                  width: width,
                  child: _ApplicantDetailField(
                    label: field.$1,
                    value: field.$2,
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _ApplicantDetailField extends StatelessWidget {
  const _ApplicantDetailField({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: .65,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          displayPublicIds(value),
          style: TextStyle(
            color: value == 'Not provided' ? AppColors.muted : AppColors.text,
            fontStyle: value == 'Not provided'
                ? FontStyle.italic
                : FontStyle.normal,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _ApplicantMedicalContent extends StatelessWidget {
  const _ApplicantMedicalContent({
    required this.student,
    required this.conditionOptions,
  });
  final AdmissionStudent student;
  final List<AdmissionMedicalConditionOption> conditionOptions;

  @override
  Widget build(BuildContext context) {
    final medical = _admissionMap(student.rawJson['medicalCondition']);
    final vitals = AdmissionMedicalVitals.fromJson(medical);
    final records = <int, Map<String, dynamic>>{};
    final custom = <Map<String, dynamic>>[];
    for (final raw in _admissionList(medical?['medicalConditions'])) {
      final item = _admissionMap(raw);
      if (item == null) continue;
      final id = _admissionInt(item['conditionTypeId'] ?? item['id']);
      if (id == null) {
        custom.add(item);
      } else {
        records[id] = item;
      }
    }
    final conditions = <Map<String, dynamic>>[
      ...conditionOptions.map(
        (option) => records.remove(option.id) ?? {'conditionName': option.name},
      ),
      ...records.values,
      ...custom,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ApplicantDetailField(
          label: 'Blood group',
          value: vitals.bloodGroupName.isEmpty
              ? 'Not recorded'
              : vitals.bloodGroupName,
        ),
        const SizedBox(height: 16),
        const _ApplicantSubheading('Medical conditions'),
        if (conditions.isEmpty) const Text('No medical conditions recorded.'),
        ...conditions.map((item) => _MedicalConditionRow(item: item)),
        const SizedBox(height: 16),
        _AllergyGroup(
          title: 'Food allergies',
          values: _stringList(medical?['foodAllergies']),
          color: AppColors.amber,
        ),
        const SizedBox(height: 14),
        _AllergyGroup(
          title: 'Medical allergies',
          values: _stringList(medical?['medicalAllergies']),
          color: AppColors.red,
        ),
        const SizedBox(height: 14),
        _AllergyGroup(
          title: 'Environmental allergies',
          values: _stringList(medical?['environmentalAllergies']),
          color: AppColors.blue,
        ),
      ],
    );
  }
}

class _MedicalConditionRow extends StatelessWidget {
  const _MedicalConditionRow({required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final name = _admissionText(item['conditionName'] ?? item['name']);
    final (label, color) = switch (medicalConditionAnswer(
      item['value'],
      item['valueDescription'],
    )) {
      true => ('Yes', AppColors.green),
      false => ('No', AppColors.red),
      null => ('Unanswered', AppColors.muted),
    };
    final notes = _admissionText(item['notes']);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name.isEmpty ? 'Medical condition' : name),
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    notes,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          _SmallValuePill(label: label, color: color),
        ],
      ),
    );
  }
}

class _AllergyGroup extends StatelessWidget {
  const _AllergyGroup({
    required this.title,
    required this.values,
    required this.color,
  });
  final String title;
  final List<String> values;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ApplicantSubheading(title),
        const SizedBox(height: 7),
        if (values.isEmpty)
          const Text('None recorded', style: TextStyle(color: AppColors.muted))
        else
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: values
                .map((value) => _SmallValuePill(label: value, color: color))
                .toList(),
          ),
      ],
    );
  }
}

class _ApplicantVaccinationContent extends StatelessWidget {
  const _ApplicantVaccinationContent({
    required this.student,
    required this.vaccinationOptions,
  });
  final AdmissionStudent student;
  final List<AdmissionVaccinationOption> vaccinationOptions;

  @override
  Widget build(BuildContext context) {
    final records = <int, Map<String, dynamic>>{};
    for (final raw in _admissionList(student.rawJson['vaccinationRecords'])) {
      final item = _admissionMap(raw);
      final id = _admissionInt(
        item?['vaccinationId'] ??
            item?['id'] ??
            _admissionMap(item?['vaccination'])?['id'],
      );
      if (id != null && item != null) records[id] = item;
    }
    final catalogueIds = vaccinationOptions.map((option) => option.id).toSet();
    final options = [
      ...vaccinationOptions,
      for (final record in records.entries)
        if (!catalogueIds.contains(record.key))
          AdmissionVaccinationOption.fromJson({
            ...?_admissionMap(record.value['vaccination']),
            ...record.value,
            'id': record.key,
          }),
    ];
    if (options.isEmpty) {
      return const Text(
        'No vaccination records available.',
        style: TextStyle(color: AppColors.muted),
      );
    }
    return Column(
      children: options.map((option) {
        final record = records[option.id];
        final (label, color) = switch (vaccinationAnswer(record?['status'])) {
          true => ('Vaccinated', AppColors.green),
          false => ('Not vaccinated', AppColors.red),
          null => ('Unanswered', AppColors.muted),
        };
        final date = _admissionDate(record?['dateReceived']);
        final notes = _admissionText(record?['notes']);
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            option.name.isEmpty ? 'Vaccination' : option.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (option.isRequired) ...[
                          const SizedBox(width: 6),
                          _SmallValuePill(
                            label: 'Required',
                            color: AppColors.amber,
                          ),
                        ],
                      ],
                    ),
                    if (option.protectedDisease.isNotEmpty)
                      Text(
                        option.protectedDisease,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    if (date.isNotEmpty || notes.isNotEmpty)
                      Text(
                        [
                          if (date.isNotEmpty) _formatDateText(date),
                          if (notes.isNotEmpty) notes,
                        ].join(' · '),
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              _SmallValuePill(label: label, color: color),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _ApplicantSchoolHistory extends StatelessWidget {
  const _ApplicantSchoolHistory({required this.student});
  final AdmissionStudent student;

  @override
  Widget build(BuildContext context) {
    final raw = student.rawJson;
    final formerSchool = _admissionText(raw['formerSchoolName']);
    final location = _admissionText(raw['formerSchoolLocation']);
    final reason = _admissionText(raw['reasonForLeaving']);
    final lastGrade = _admissionText(raw['lastGradeAttended']);
    final fees = _admissionText(raw['previousSchoolFees']);
    final firstTime = [
      formerSchool,
      location,
      reason,
      lastGrade,
      fees,
    ].every((value) => value.isEmpty);
    final skills = _admissionText(raw['skillsAndInterests'])
        .split(',')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ApplicantDetailGrid(
          fields: [
            (
              'First-time student',
              firstTime ? 'Yes - no previous school' : 'No - attended school',
            ),
            (
              'Previous school',
              formerSchool.isEmpty ? 'Not provided' : formerSchool,
            ),
            ('Last grade', lastGrade.isEmpty ? 'Not provided' : lastGrade),
            ('Previous fees (GH₵)', fees.isEmpty ? 'Not provided' : fees),
            ('School address', location.isEmpty ? 'Not provided' : location),
            ('Reason for leaving', reason.isEmpty ? 'Not provided' : reason),
          ],
        ),
        const SizedBox(height: 16),
        _AllergyGroup(
          title: 'Interests and talents',
          values: skills,
          color: AppColors.green,
        ),
      ],
    );
  }
}

class _ApplicantDocuments extends StatelessWidget {
  const _ApplicantDocuments({required this.documents, this.onViewDocument});
  final List<AdmissionStudentDocument> documents;
  final ValueChanged<AdmissionStudentDocument>? onViewDocument;

  static const _required = [
    ('PHOTO', 'Student photo'),
    ('BIRTH_CERTIFICATE', 'Birth certificate'),
    ('WEIGHING_CARD', 'Weighing card'),
    ('IMMUNIZATION_CARD', 'Immunization card'),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: _required.map((definition) {
        AdmissionStudentDocument? document;
        for (final item in documents) {
          if (item.documentType.toUpperCase() == definition.$1) {
            document = item;
            break;
          }
        }
        final uploaded = document != null;
        final canView = uploaded && onViewDocument != null;
        return InkWell(
          onTap: canView ? () => onViewDocument!(document!) : null,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F9FA),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Icon(
                  uploaded
                      ? Icons.description_outlined
                      : Icons.file_present_outlined,
                  color: uploaded ? AppColors.green : AppColors.muted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        definition.$2,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        uploaded ? document.fileName : 'Not uploaded',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                _SmallValuePill(
                  label: canView
                      ? 'View'
                      : uploaded
                      ? 'Uploaded'
                      : 'Missing',
                  color: uploaded ? AppColors.green : AppColors.muted,
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _ApplicantGuardianContent extends StatelessWidget {
  const _ApplicantGuardianContent({required this.guardian});
  final AdmissionGuardian? guardian;

  @override
  Widget build(BuildContext context) {
    final value = guardian;
    if (value == null) {
      return const Text(
        'Guardian details are not available for this application.',
        style: TextStyle(color: AppColors.muted),
      );
    }
    final raw = value.rawJson;
    final address = _admissionMap(raw['address']);
    final occupationValues =
        _admissionList(raw['occupations'] ?? raw['occupation'])
            .map((item) {
              final map = _admissionMap(item);
              return _admissionText(
                map?['name'] ?? map?['occupationName'] ?? item,
              );
            })
            .where((item) => item.isNotEmpty)
            .join(', ');
    final addressText = [
      _admissionText(address?['houseNumber']),
      _admissionText(address?['streetName']),
      _admissionText(
        _admissionMap(address?['city'])?['name'] ?? address?['cityName'],
      ),
    ].where((item) => item.isNotEmpty).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _InitialAvatar(name: value.displayName),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  Text(
                    displayPublicIds(
                      [
                        if (value.relationship.isNotEmpty) value.relationship,
                        value.customGuardianId,
                      ].join(' · '),
                    ),
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ),
            if (value.isPrimary)
              _SmallValuePill(label: 'Primary', color: AppColors.green),
          ],
        ),
        const SizedBox(height: 16),
        _ApplicantDetailGrid(
          fields: [
            ('Phone', value.phone.isEmpty ? 'Not provided' : value.phone),
            ('Email', value.email.isEmpty ? 'Not provided' : value.email),
            ('Address', addressText.isEmpty ? 'Not provided' : addressText),
            (
              'Occupation',
              occupationValues.isEmpty ? 'Not provided' : occupationValues,
            ),
          ],
        ),
      ],
    );
  }
}

class _RelatedApplicationRow extends StatelessWidget {
  const _RelatedApplicationRow({required this.student});
  final AdmissionStudent student;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          ProfilePortrait(
            kind: 'STUDENT',
            id: student.customStudentId,
            child: _InitialAvatar(name: student.displayName),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  student.displayName,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  displayPublicIds(
                    '${student.gradeLevel.isEmpty ? 'Class pending' : student.gradeLevel} · ${student.customStudentId}',
                  ),
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          _SmallValuePill(
            label: _studentStatusLabel(student.status),
            color: _studentStatusColor(student.status),
          ),
        ],
      ),
    );
  }
}

class _ApplicantSubheading extends StatelessWidget {
  const _ApplicantSubheading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: const TextStyle(
        color: AppColors.muted,
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: .7,
      ),
    );
  }
}

class _SmallValuePill extends StatelessWidget {
  const _SmallValuePill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .11),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _InitialAvatar extends StatelessWidget {
  const _InitialAvatar({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();
    return Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.green.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        initials.isEmpty ? '?' : initials,
        style: const TextStyle(
          color: AppColors.green,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

enum _TimelineState { done, current, pending, rejected }

class _TimelineItem extends StatelessWidget {
  const _TimelineItem({
    required this.label,
    required this.detail,
    required this.state,
  });
  final String label;
  final String detail;
  final _TimelineState state;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      _TimelineState.done => AppColors.green,
      _TimelineState.current => AppColors.blue,
      _TimelineState.rejected => AppColors.red,
      _TimelineState.pending => AppColors.border,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 23,
            height: 23,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: state == _TimelineState.pending ? Colors.white : color,
              border: Border.all(color: color, width: 2),
            ),
            child: state == _TimelineState.done
                ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
                : state == _TimelineState.current
                ? const Icon(Icons.circle, size: 8, color: Colors.white)
                : state == _TimelineState.rejected
                ? const Icon(Icons.close_rounded, size: 14, color: Colors.white)
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  detail,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ApplicantDetailData {
  const _ApplicantDetailData({
    required this.student,
    required this.guardian,
    required this.householdStudents,
    required this.documents,
    required this.conditionOptions,
    required this.vaccinationOptions,
    required this.finances,
  });

  final AdmissionStudent student;
  final AdmissionGuardian? guardian;
  final List<AdmissionStudent> householdStudents;
  final List<AdmissionStudentDocument> documents;
  final List<AdmissionMedicalConditionOption> conditionOptions;
  final List<AdmissionVaccinationOption> vaccinationOptions;
  final AdmissionFinances? finances;

  List<AdmissionStudent> get otherApplications => householdStudents
      .where((item) => item.customStudentId != student.customStudentId)
      .toList();
}

List<String> _stringList(Object? value) {
  return _admissionList(value)
      .map(_admissionText)
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList();
}

class _StudentApplication {
  const _StudentApplication({
    required this.id,
    required this.householdId,
    required this.admissionId,
    required this.studentName,
    required this.studentId,
    required this.guardianName,
    required this.guardianPhone,
    required this.applyingFor,
    required this.type,
    required this.appliedAt,
    this.submittedAt,
    required this.rawStatus,
    required this.status,
  });

  final int? id;
  final int? householdId;
  final int? admissionId;
  final String studentName;
  final String studentId;
  final String guardianName;
  final String guardianPhone;
  final String applyingFor;
  final String type;
  final DateTime? appliedAt;
  final DateTime? submittedAt;
  final String rawStatus;
  final StudentApplicationStatus status;

  String get appliedDate => _formatDateText(appliedAt?.toLocal());
  String get submittedDate =>
      _formatDateText((submittedAt ?? appliedAt)?.toLocal());
}

class _HouseholdRecord {
  const _HouseholdRecord({
    this.directoryHousehold,
    this.householdId,
    this.admissionId,
    this.isPreview = false,
    required this.householdName,
    required this.primaryGuardian,
    required this.phone,
    required this.status,
    required this.statusColor,
    required this.students,
    required this.pendingGuardians,
    required this.started,
  });

  final int? householdId;
  final GuardianDirectoryHousehold? directoryHousehold;
  String get displayReference {
    final reference = directoryHousehold?.publicId ?? '';
    if (reference.isNotEmpty) return displayPublicId(reference);
    return householdId == null ? 'ID pending' : '#$householdId';
  }
  final int? admissionId;
  final bool isPreview;
  final String householdName;
  final String primaryGuardian;
  final String phone;
  final String status;
  final Color statusColor;
  final int students;
  final int pendingGuardians;
  final String started;

  _HouseholdRecord copyWith({
    int? householdId,
    int? admissionId,
    bool? isPreview,
    String? householdName,
    String? primaryGuardian,
    String? phone,
    String? status,
    Color? statusColor,
    int? students,
    int? pendingGuardians,
    String? started,
  }) {
    return _HouseholdRecord(
      directoryHousehold: directoryHousehold,
      householdId: householdId ?? this.householdId,
      admissionId: admissionId ?? this.admissionId,
      isPreview: isPreview ?? this.isPreview,
      householdName: householdName ?? this.householdName,
      primaryGuardian: primaryGuardian ?? this.primaryGuardian,
      phone: phone ?? this.phone,
      status: status ?? this.status,
      statusColor: statusColor ?? this.statusColor,
      students: students ?? this.students,
      pendingGuardians: pendingGuardians ?? this.pendingGuardians,
      started: started ?? this.started,
    );
  }
}

String _initialsForText(String value) {
  final words = value
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return '-';
  if (words.length == 1) return words.first.substring(0, 1).toUpperCase();
  return '${words.first[0]}${words.last[0]}'.toUpperCase();
}

_HouseholdRecord _newHouseholdRecord() {
  return const _HouseholdRecord(
    householdName: 'New Household',
    primaryGuardian: 'Guardian pending',
    phone: 'Phone pending',
    status: 'Draft',
    statusColor: AppColors.muted,
    students: 0,
    pendingGuardians: 0,
    started: 'Today',
  );
}

String _guardianKey(AdmissionGuardian guardian) {
  final id = guardian.customGuardianId.trim();
  if (id.isNotEmpty) return id;
  final admissionId = guardian.admissionId;
  if (admissionId != null) return 'admission-$admissionId';
  return '${guardian.displayName}|${guardian.phone}|${guardian.email}';
}

class _HouseholdMember {
  const _HouseholdMember({
    required this.name,
    required this.subtitle,
    required this.status,
    required this.color,
  });

  final String name;
  final String subtitle;
  final String status;
  final Color color;
}

class _HouseholdDashboardData {
  const _HouseholdDashboardData({
    required this.guardians,
    required this.students,
    required this.feeAccounts,
    required this.financeAvailable,
    this.financeMessage,
    this.term,
  });

  final List<AdmissionGuardian> guardians;
  final List<AdmissionStudent> students;
  final Map<String, FeeStudentAccount> feeAccounts;
  final bool financeAvailable;
  final String? financeMessage;
  final AdmissionTermContext? term;

  double get totalOutstanding => householdOutstandingTotal(feeAccounts.values);

  int get unassessedStudents => students.where((student) {
    final account = feeAccounts[student.customStudentId];
    return account != null && showInHousehold(student.status, account) &&
        !householdHasAssessedFees(account);
  }).length;

  int get pendingAdmissionFees => students.where((student) {
    final account = feeAccounts[student.customStudentId];
    return account != null &&
        !householdHasAssessedFees(account) &&
        (student.status.toUpperCase() == 'DRAFT' ||
            _isSubmittedAdmission(student.status));
  }).length;

  DateTime? get nextDueDate => householdNextDueDate(feeAccounts.values);

  _HouseholdPaymentActivity? get latestPayment {
    final payments =
        _paymentActivity
            .where((item) => householdPaymentCountsAsReceived(item.payment))
            .toList()
          ..sort(_comparePaymentActivity);
    return payments.isEmpty ? null : payments.first;
  }

  List<_HouseholdActivityItem> get recentActivity {
    final items = <_HouseholdActivityItem>[];
    for (final activity in _paymentActivity) {
      final date = activity.payment.paymentDate;
      if (date == null) continue;
      final status = activity.payment.status.trim().toUpperCase();
      final reversed =
          status.contains('REVERSED') ||
          status.contains('CANCELLED') ||
          status.contains('REJECTED');
      final pending = status.contains('PENDING');
      final displayAmount = reversed
          ? activity.payment.amount > 0
                ? activity.payment.amount
                : activity.payment.refundedAmount
          : activity.payment.netAmount;
      items.add(
        _HouseholdActivityItem(
          title: reversed
              ? 'Payment reversed'
              : pending
              ? 'Payment pending'
              : 'Payment received',
          detail:
              '${activity.studentName} · ${_guardianMoney(displayAmount)} · ${_formatDateText(date.toIso8601String())}',
          occurredAt: date,
          icon: reversed
              ? Icons.undo_rounded
              : pending
              ? Icons.schedule_rounded
              : Icons.payments_outlined,
          color: reversed
              ? AppColors.red
              : pending
              ? AppColors.amber
              : AppColors.green,
        ),
      );
    }
    for (final guardian in guardians) {
      final date = DateTime.tryParse(guardian.createdAt);
      if (date == null) continue;
      items.add(
        _HouseholdActivityItem(
          title: 'Guardian added',
          detail:
              '${guardian.displayName} · ${_formatDateText(date.toIso8601String())}',
          occurredAt: date,
          icon: Icons.person_add_alt_1_rounded,
          color: AppColors.green,
        ),
      );
    }
    for (final student in students) {
      final date = _parseBackendDate(student.rawJson['createdAt']);
      if (date == null) continue;
      items.add(
        _HouseholdActivityItem(
          title: 'Student added',
          detail:
              '${student.displayName} · ${_formatDateText(date.toIso8601String())}',
          occurredAt: date,
          icon: Icons.child_care_rounded,
          color: AppColors.blue,
        ),
      );
    }
    items.sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    return items.take(4).toList();
  }

  List<_HouseholdPaymentActivity> get _paymentActivity {
    final studentNames = {
      for (final student in students)
        student.customStudentId: student.displayName,
    };
    return feeAccounts.entries
        .expand(
          (entry) => entry.value.payments.map(
            (payment) => _HouseholdPaymentActivity(
              payment: payment,
              studentName: studentNames[entry.key] ?? entry.value.studentName,
            ),
          ),
        )
        .toList();
  }

  static int _comparePaymentActivity(
    _HouseholdPaymentActivity a,
    _HouseholdPaymentActivity b,
  ) {
    final aDate =
        a.payment.paymentDate ?? DateTime.fromMillisecondsSinceEpoch(0);
    final bDate =
        b.payment.paymentDate ?? DateTime.fromMillisecondsSinceEpoch(0);
    return bDate.compareTo(aDate);
  }
}

class _HouseholdPaymentActivity {
  const _HouseholdPaymentActivity({
    required this.payment,
    required this.studentName,
  });

  final FeeStudentPayment payment;
  final String studentName;
}

class _HouseholdActivityItem {
  const _HouseholdActivityItem({
    required this.title,
    required this.detail,
    required this.occurredAt,
    required this.icon,
    required this.color,
  });

  final String title;
  final String detail;
  final DateTime occurredAt;
  final IconData icon;
  final Color color;
}

class _SummaryValue {
  const _SummaryValue(this.title, this.value, this.subtitle, this.color);
  final String title;
  final int value;
  final String subtitle;
  final Color color;
}

_HouseholdRecord _householdFromDirectory(GuardianDirectoryHousehold household) {
  return _HouseholdRecord(
    directoryHousehold: household,
    householdId: household.id,
    householdName: household.name,
    primaryGuardian: household.primary.name,
    phone: household.primary.phone.isEmpty
        ? 'No phone yet'
        : household.primary.phone,
    status: household.guardianSetup.label,
    statusColor: switch (household.guardianSetup) {
      GuardianSetupStatus.complete => AppColors.green,
      GuardianSetupStatus.awaitingApproval => AppColors.blue,
      _ => AppColors.amber,
    },
    students: household.studentCount,
    pendingGuardians: household.pendingCount,
    started: _formatDateText(household.primary.createdAt),
  );
}

Widget _directoryDestination(
  _HouseholdRecord household,
  String school,
  AdmissionsApiClient api, {
  String? viewerRole,
}) {
  if (household.householdId == null && household.directoryHousehold != null) {
    final entry = household.directoryHousehold!.primary;
    return _GuardianDetailScreen(
      guardian: AdmissionGuardian.fromJson({
        'customGuardianId': entry.id,
        'firstName': entry.name,
      }),
      householdId: null,
      customSchoolId: school,
      admissionsApi: api,
      feeApi: FeeApiClient(
        accessToken: api.accessToken,
        onRefreshAccessToken: api.onRefreshAccessToken,
      ),
    );
  }
  return _HouseholdDashboardScreen(
    viewerRole: viewerRole,
    household: household,
    customSchoolId: school,
    api: api,
  );
}

bool _isIncompleteGuardian(String status) {
  final normalized = status.toUpperCase();
  return normalized.contains('DRAFT') || normalized.contains('INCOMPLETE');
}

String _pendingReviewLabel(int count) =>
    '$count pending review${count == 1 ? '' : 's'}';

bool _isSubmittedAdmission(String status) =>
    status.toUpperCase() == 'PENDING_REVIEW' ||
    status.toUpperCase() == 'PENDING_APPROVAL';

StudentApplicationStatus _studentStatusFromApi(String status) {
  final normalized = status.toUpperCase();
  if (normalized.contains('PENDING')) {
    return StudentApplicationStatus.pendingApproval;
  }
  if (normalized.contains('APPROVED')) return StudentApplicationStatus.approved;
  if (normalized.contains('REJECTED') || normalized == 'WITHDRAWN') {
    return StudentApplicationStatus.rejected;
  }
  if (normalized.contains('ACTIVE')) return StudentApplicationStatus.active;
  return StudentApplicationStatus.draft;
}

String _guardianStatusLabel(String status) {
  final normalized = status.trim();
  if (normalized.isEmpty) return 'In progress';
  return _titleCase(normalized.replaceAll('_', ' '));
}

Color _guardianStatusColor(String status) {
  final normalized = status.toUpperCase();
  if (normalized.contains('APPROVED') || normalized.contains('ACTIVE')) {
    return AppColors.green;
  }
  if (normalized.contains('REJECTED')) return AppColors.red;
  if (normalized.contains('PENDING')) return AppColors.amber;
  return AppColors.blue;
}

String _studentStatusLabel(String status) {
  final normalized = status.trim();
  if (normalized.toUpperCase() == 'ALUMNI') return 'Graduated';
  if (normalized.isEmpty) return 'In progress';
  return _titleCase(normalized.replaceAll('_', ' '));
}

Color _studentStatusColor(String status) {
  final normalized = status.toUpperCase();
  if (normalized.contains('ACTIVE') || normalized.contains('APPROVED')) {
    return AppColors.green;
  }
  if (normalized.contains('REJECTED')) return AppColors.red;
  if (normalized.contains('PENDING')) return AppColors.amber;
  return AppColors.blue;
}

String _titleCase(String value) {
  return value
      .split(RegExp(r'[\s_]+'))
      .where((part) => part.trim().isNotEmpty)
      .map((part) {
        final lower = part.toLowerCase();
        return '${lower[0].toUpperCase()}${lower.substring(1)}';
      })
      .join(' ');
}

String _formatDateText(Object? value) {
  final parsed = _parseBackendDate(value);
  if (parsed == null) return 'Not provided';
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
  return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year}';
}

DateTime? _parseBackendDate(Object? value) {
  if (value is DateTime) return value;
  if (value is List) {
    if (value.length < 3 || value.length > 7) return null;
    final parts = value.map(_admissionInt).toList();
    if (parts.any((part) => part == null)) return null;
    final year = parts[0]!;
    final month = parts[1]!;
    final day = parts[2]!;
    final hour = parts.length > 3 ? parts[3]! : 0;
    final minute = parts.length > 4 ? parts[4]! : 0;
    final second = parts.length > 5 ? parts[5]! : 0;
    final nanos = parts.length > 6 ? parts[6]! : 0;
    if (nanos < 0 || nanos >= 1000000000) return null;
    final parsed = DateTime(
      year,
      month,
      day,
      hour,
      minute,
      second,
      0,
      nanos ~/ 1000,
    );
    return parsed.year == year &&
            parsed.month == month &&
            parsed.day == day &&
            parsed.hour == hour &&
            parsed.minute == minute &&
            parsed.second == second
        ? parsed
        : null;
  }

  final text = _admissionText(value);
  final isoDate = DateTime.tryParse(text);
  if (isoDate != null) return isoDate;
  final match = RegExp(r'^\[?(\d{4})\D+(\d{1,2})\D+(\d{1,2})').firstMatch(text);
  if (match == null) return null;

  final year = int.tryParse(match.group(1) ?? '');
  final month = int.tryParse(match.group(2) ?? '');
  final day = int.tryParse(match.group(3) ?? '');
  if (year == null || month == null || day == null) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;

  final parsed = DateTime(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    return null;
  }
  return parsed;
}
