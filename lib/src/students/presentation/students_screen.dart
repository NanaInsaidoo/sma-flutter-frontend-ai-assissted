import '../../common/profile_photos.dart';
import '../../common/public_id.dart';
import 'package:flutter/material.dart';

import '../../common/active_view_refresh.dart';
import '../../common/impersonation_bar.dart';
import '../../common/approver_picker.dart';
import '../../common/responsive_section_navigation.dart';
import '../../theme/app_theme.dart';
import '../domain/student_models.dart';
import '../../fees/data/fee_api_client.dart';
import '../../fees/domain/fee_models.dart';
import '../../fees/domain/class_requirement_models.dart';
import '../../fees/presentation/student_requirement_dialogs.dart';
import '../../fees/presentation/payment_reversal_dialog.dart';
import '../../assessments/presentation/report_pdf_download.dart';
import '../../platform/presentation/document_opener.dart';
import 'former_students_directory.dart';
import 'student_attendance_history.dart';
import 'student_academic_history.dart';
import '../../incidents/data/incident_api_client.dart';
import '../../incidents/presentation/incidents_screen.dart';
import 'student_register.dart';
import 'student_transfer_dialog.dart';
import 'student_withdrawal_dialog.dart';
import 'student_fee_adjustment_sheet.dart';
import '../../admissions/data/admissions_api_client.dart';
import '../../admissions/presentation/admissions_screen.dart'
    show
        showStudentRecordEditor,
        StudentDocumentsPanel,
        openStudentHousehold,
        openGuardianProfile;
import '../../admissions/presentation/student_record_changes.dart';

const _allClasses = 'All classes';
const _allStatuses = 'All statuses';

enum _StudentSortColumn {
  student,
  className,
  guardian,
  attendance,
  feeBalance,
  requirements,
  status,
}

class StudentsScreen extends StatefulWidget {
  const StudentsScreen({
    super.key,
    required this.term,
    required this.academicYear,
    required this.repository,
    this.onOpenHousehold,
    this.onCollectPayment,
    this.focusSearchOnLoad = false,
    this.initialStudentId,
    this.onApprovalChanged,
    this.admissionsApi,
    this.customSchoolId,
    this.viewerRole,
    this.incidentApi,
  });

  final String term;
  final String academicYear;
  final StudentsRepository repository;
  final VoidCallback? onOpenHousehold;
  final Future<bool?> Function(BuildContext, EnrolledStudent)? onCollectPayment;
  final bool focusSearchOnLoad;
  final String? initialStudentId;
  final VoidCallback? onApprovalChanged;
  final AdmissionsApiClient? admissionsApi;
  final String? customSchoolId;
  final String? viewerRole;
  final IncidentApiClient? incidentApi;

  bool get teacherView {
    final role = viewerRole?.trim().toUpperCase();
    return role == 'CLASS_TEACHER' || role == 'SUBJECT_TEACHER';
  }

  bool get subjectTeacherView =>
      viewerRole?.trim().toUpperCase() == 'SUBJECT_TEACHER';

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  late Future<List<EnrolledStudent>> _studentsFuture;
  StudentRegisterRepository? get _register =>
      widget.repository is StudentRegisterRepository
          ? widget.repository as StudentRegisterRepository
          : null;

  Future<List<EnrolledStudent>> _loadLegacyRegister() =>
      _register == null ? widget.repository.getEnrolledStudents() : Future.value(const []);
  String _query = '';
  String _selectedClass = _allClasses;
  String _selectedStatus = _allStatuses;
  bool _newThisTermOnly = false;
  bool _showFormerStudents = false;
  EnrolledStudent? _selectedStudent;
  Future<EnrolledStudent>? _selectedStudentFuture;
  String? _selectedStudentId;

  @override
  void initState() {
    super.initState();
    _studentsFuture = _loadLegacyRegister();
    final studentId = widget.initialStudentId?.trim() ?? '';
    if (studentId.isNotEmpty) _openStudent(studentId);
  }

  void _retry() {
    setState(() {
      _studentsFuture = _loadLegacyRegister();
    });
  }

  void _openStudent(String studentId) {
    setState(() {
      _selectedStudent = null;
      _selectedStudentId = studentId;
      _selectedStudentFuture = widget.repository.getStudent(studentId);
    });
  }

  void _refreshAfterTransfer(String studentId) {
    setState(() {
      // Refresh both views from the same confirmed backend state. Without
      // this, the profile changed but the register retained its old class.
      _studentsFuture = _loadLegacyRegister();
      _selectedStudent = null;
      _selectedStudentId = studentId;
      _selectedStudentFuture = widget.repository.getStudent(studentId);
    });
  }

  Future<bool?> _collectPaymentFromProfile(
    BuildContext source,
    EnrolledStudent student,
  ) async {
    final saved = await widget.onCollectPayment?.call(source, student);
    if (saved == true && mounted) {
      final refreshed = _loadLegacyRegister();
      setState(() {
        _studentsFuture = refreshed;
      });
    }
    return saved;
  }

  void _closeStudent() {
    setState(() {
      _selectedStudent = null;
      _selectedStudentId = null;
      _selectedStudentFuture = null;
      _studentsFuture = _loadLegacyRegister();
    });
  }

  Future<void> _refreshRegister() async {
    final previous = _studentsFuture;
    final students = await widget.repository.getEnrolledStudents();
    if (mounted && _selectedStudentId == null && _studentsFuture == previous) {
      setState(() {
        _studentsFuture = Future.value(students);
      });
    }
  }

  List<EnrolledStudent> _visibleStudents(List<EnrolledStudent> students) {
    final query = _query.trim().toLowerCase();
    return students.where((student) {
      if (_selectedClass != _allClasses &&
          student.className != _selectedClass) {
        return false;
      }
      if (_selectedStatus != _allStatuses &&
          _statusLabel(student.status) != _selectedStatus) {
        return false;
      }
      if (_newThisTermOnly && !student.newThisTerm) return false;
      if (query.isEmpty) return true;
      return student.name.toLowerCase().contains(query) ||
          publicIdMatches(student.id, query) ||
          student.guardianName.toLowerCase().contains(query) ||
          publicIdMatches(student.householdId, query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (_selectedStudentFuture case final future?) {
      return FutureBuilder<EnrolledStudent>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const _StudentProfileLoadingView();
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return _StudentProfileErrorView(
              onBack: _closeStudent,
              onRetry: () => _openStudent(_selectedStudentId!),
            );
          }
          _selectedStudent = snapshot.requireData;
          return StudentProfileView(
            incidentApi: widget.incidentApi,
            student: snapshot.requireData,
            admissionsApi: widget.admissionsApi,
            customSchoolId: widget.customSchoolId,
            term: widget.term,
            academicYear: widget.academicYear,
            onBack: _closeStudent,
            onOpenStudent: _openStudent,
            onStudentTransferred: _refreshAfterTransfer,
            onOpenHousehold: widget.onOpenHousehold,
            onCollectPayment: widget.onCollectPayment == null
                ? null
                : _collectPaymentFromProfile,
            repository: widget.repository,
            onApprovalChanged: widget.onApprovalChanged,
            viewerRole: widget.viewerRole,
          );
        },
      );
    }
    if (_selectedStudent != null) {
      return StudentProfileView(
        incidentApi: widget.incidentApi,
        student: _selectedStudent!,
        admissionsApi: widget.admissionsApi,
        customSchoolId: widget.customSchoolId,
        term: widget.term,
        academicYear: widget.academicYear,
        onBack: _closeStudent,
        onOpenStudent: _openStudent,
        onStudentTransferred: _refreshAfterTransfer,
        onOpenHousehold: widget.onOpenHousehold,
        onCollectPayment: widget.onCollectPayment == null
                ? null
                : _collectPaymentFromProfile,
        repository: widget.repository,
        onApprovalChanged: widget.onApprovalChanged,
        viewerRole: widget.viewerRole,
      );
    }

    final registerSelector = canCollectFeesForRole(widget.viewerRole)
        ? SizedBox(
            width: 240,
            child: DropdownButtonFormField<bool>(
              value: _showFormerStudents,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Student register'),
              items: const [
                DropdownMenuItem(value: false, child: Text('Active students')),
                DropdownMenuItem(value: true, child: Text('Former students')),
              ],
              onChanged: (former) {
                if (former == null || former == _showFormerStudents) return;
                setState(() {
                  _showFormerStudents = former;
                  if (!former) {
                    _studentsFuture = _loadLegacyRegister();
                  }
                });
              },
            ),
          )
        : null;
    if (_showFormerStudents && registerSelector != null) {
      return FormerStudentsDirectory(
        incidentApi: widget.incidentApi,
        key: ValueKey(widget.customSchoolId),
        repository: widget.repository,
        registerSelector: registerSelector,
        onCollectPayment: widget.onCollectPayment,
      );
    }

    final register = _register;
    if (register != null) {
      return StudentRegister(
        key: ValueKey(widget.customSchoolId),
        repository: register,
        registerSelector: registerSelector,
        autofocus: widget.focusSearchOnLoad,
        onOpen: _openStudent,
        onOpenFormer: (id) async {
          final student = await register.getFormerStudent(id);
          if (!mounted) return;
          await showFormerStudentProfile(
            incidentApi: widget.incidentApi,
            context: context,
            student: student,
            repository: widget.repository,
            onCollectPayment: widget.onCollectPayment,
            onReport: student.term.isEmpty ? null : () => loadAndOpenDocument(
              () => widget.repository.getFinalReport(id),
              'application/pdf',
              'Final-report-$id.pdf',
            ),
          );
        },
        onWithdrawals: !SchoolAdminImpersonationScope.active(context) && canManageWithdrawals(widget.viewerRole) &&
                widget.admissionsApi != null && widget.customSchoolId != null
            ? () => showStudentWithdrawal(context, widget.admissionsApi!, widget.customSchoolId!)
            : null,
      );
    }
    return ActiveViewRefresh(
      onRefresh: _refreshRegister,
      // Loading the full register also loads student details and attendance.
      // Refresh it on return to the view rather than for every table click.
      onInteraction: false,
      interval: null,
      child: FutureBuilder<List<EnrolledStudent>>(
        future: _studentsFuture,
        builder: (context, snapshot) {
          if (!snapshot.hasData && !snapshot.hasError) {
            return const _StudentsLoadingView();
          }
          if (snapshot.hasError) {
            return _StudentsErrorView(onRetry: _retry);
          }

          final students = snapshot.data ?? const <EnrolledStudent>[];
          final classes = students.map((student) => student.className).toSet()
            ..add(_allClasses);
          final visible = _visibleStudents(students);
          return LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 850;
              final compactRegister = constraints.maxWidth < 1240;
              return SingleChildScrollView(
                padding: EdgeInsets.all(compact ? 16 : 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _StudentsHeader(
                      teacherView: widget.teacherView,
                      onWithdrawals: !SchoolAdminImpersonationScope.active(context) && canManageWithdrawals(widget.viewerRole) &&
                              widget.admissionsApi != null && widget.customSchoolId != null
                          ? () async {
                              await showStudentWithdrawal(
                                context, widget.admissionsApi!, widget.customSchoolId!,
                              );
                              if (mounted) _retry();
                            }
                          : null,
                    ),
                    const SizedBox(height: 20),
                    if (registerSelector != null) ...[
                      registerSelector,
                      const SizedBox(height: 20),
                    ],
                    _StudentSummary(
                      students: students,
                      teacherView: widget.teacherView,
                    ),
                    const SizedBox(height: 20),
                    _StudentFilters(
                      teacherView: widget.teacherView,
                      classes: classes.toList()..sort(),
                      selectedClass: _selectedClass,
                      selectedStatus: _selectedStatus,
                      newThisTermOnly: _newThisTermOnly,
                      autofocusSearch: widget.focusSearchOnLoad,
                      onSearchChanged: (value) => setState(() => _query = value),
                      onClassChanged: (value) =>
                          setState(() => _selectedClass = value),
                      onStatusChanged: (value) =>
                          setState(() => _selectedStatus = value),
                      onNewThisTermChanged: (value) =>
                          setState(() => _newThisTermOnly = value),
                      onClear: () => setState(() {
                        _query = '';
                        _selectedClass = _allClasses;
                        _selectedStatus = _allStatuses;
                        _newThisTermOnly = false;
                      }),
                    ),
                    const SizedBox(height: 14),
                    if (widget.teacherView)
                      _TeacherStudentsRegister(
                        students: visible,
                        totalStudents: students.length,
                        showGuardian: !widget.subjectTeacherView,
                        onSelected: (student) => _openStudent(student.id),
                      )
                    else
                      _StudentsRegister(
                        students: visible,
                        totalStudents: students.length,
                        compact: compactRegister,
                        onSelected: (student) => _openStudent(student.id),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _StudentsHeader extends StatelessWidget {
  const _StudentsHeader({required this.teacherView, this.onWithdrawals});

  final VoidCallback? onWithdrawals;

  final bool teacherView;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 16,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                teacherView ? 'My Students' : 'Students',
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (onWithdrawals != null)
                OutlinedButton.icon(
                  onPressed: onWithdrawals,
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Withdrawal requests'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            teacherView
                ? 'Students connected to your active teaching assignments.'
                : 'Enrolled student register and current-term progress.',
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 16,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _StudentSummary extends StatelessWidget {
  const _StudentSummary({required this.students, this.teacherView = false});

  final List<EnrolledStudent> students;
  final bool teacherView;

  @override
  Widget build(BuildContext context) {
    final active = students
        .where((student) => student.status == EnrolledStudentStatus.active)
        .length;
    final newThisTerm = students.where((student) => student.newThisTerm).length;
    final attention = students
        .where(
          (student) =>
              student.attendanceRate < 90 ||
              (!teacherView &&
                  (student.feeBalance > 0 ||
                      student.requirementsOutstanding > 0)),
        )
        .length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = constraints.maxWidth >= 1050
            ? 4
            : constraints.maxWidth >= 620
            ? 2
            : 1;
        final width = (constraints.maxWidth - ((count - 1) * 14)) / count;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            _SummaryCard(
              width: width,
              label: 'Total enrolled',
              value: '${students.length}',
              caption: teacherView
                  ? 'Connected to your assignments'
                  : 'Students in the register',
              icon: Icons.school_rounded,
              color: AppColors.green,
            ),
            _SummaryCard(
              width: width,
              label: 'Active students',
              value: '$active',
              caption: 'Currently attending',
              icon: Icons.verified_rounded,
              color: AppColors.blue,
            ),
            _SummaryCard(
              width: width,
              label: 'New this term',
              value: '$newThisTerm',
              caption: 'Recently enrolled',
              icon: Icons.person_add_alt_1_rounded,
              color: AppColors.purple,
            ),
            _SummaryCard(
              width: width,
              label: 'Needs attention',
              value: '$attention',
              caption: teacherView
                  ? 'Attendance requiring follow-up'
                  : 'Fees, attendance or supplies',
              icon: Icons.notification_important_rounded,
              color: AppColors.amber,
            ),
          ],
        );
      },
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.width,
    required this.label,
    required this.value,
    required this.caption,
    required this.icon,
    required this.color,
  });

  final double width;
  final String label;
  final String value;
  final String caption;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label.toUpperCase(),
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      displayPublicIds(value),
                      style: const TextStyle(
                        color: AppColors.text,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      caption,
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudentFilters extends StatelessWidget {
  const _StudentFilters({
    this.teacherView = false,
    required this.classes,
    required this.selectedClass,
    required this.selectedStatus,
    required this.newThisTermOnly,
    required this.autofocusSearch,
    required this.onSearchChanged,
    required this.onClassChanged,
    required this.onStatusChanged,
    required this.onNewThisTermChanged,
    required this.onClear,
  });

  final List<String> classes;
  final bool teacherView;
  final String selectedClass;
  final String selectedStatus;
  final bool newThisTermOnly;
  final bool autofocusSearch;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onClassChanged;
  final ValueChanged<String> onStatusChanged;
  final ValueChanged<bool> onNewThisTermChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked = constraints.maxWidth < 850;
            final search = TextField(
              key: const Key('students-search'),
              autofocus: autofocusSearch,
              onChanged: onSearchChanged,
              decoration: InputDecoration(
                hintText: teacherView
                    ? 'Search by student or ID'
                    : 'Search by student, ID, guardian or household',
                prefixIcon: const Icon(Icons.search_rounded),
              ),
            );
            final controls = [
              SizedBox(
                width: stacked ? double.infinity : 190,
                child: DropdownButtonFormField<String>(
                  value: selectedClass,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Class'),
                  items: classes
                      .map(
                        (item) =>
                            DropdownMenuItem(value: item, child: Text(item)),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) onClassChanged(value);
                  },
                ),
              ),
              SizedBox(
                width: stacked ? double.infinity : 175,
                child: DropdownButtonFormField<String>(
                  value: selectedStatus,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items:
                      const [_allStatuses, 'Active', 'Inactive', 'Transferred']
                          .map(
                            (item) => DropdownMenuItem(
                              value: item,
                              child: Text(item),
                            ),
                          )
                          .toList(),
                  onChanged: (value) {
                    if (value != null) onStatusChanged(value);
                  },
                ),
              ),
              FilterChip(
                selected: newThisTermOnly,
                label: const Text('New this term'),
                avatar: const Icon(Icons.auto_awesome_rounded, size: 17),
                onSelected: onNewThisTermChanged,
              ),
              TextButton.icon(
                onPressed: onClear,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Clear'),
              ),
            ];

            if (stacked) {
              return Column(
                children: [
                  search,
                  const SizedBox(height: 12),
                  ...controls.expand(
                    (control) => [control, const SizedBox(height: 10)],
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: search),
                const SizedBox(width: 12),
                ...controls.expand(
                  (control) => [control, const SizedBox(width: 10)],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TeacherStudentsRegister extends StatelessWidget {
  const _TeacherStudentsRegister({
    required this.students,
    required this.totalStudents,
    required this.showGuardian,
    required this.onSelected,
  });

  final List<EnrolledStudent> students;
  final int totalStudents;
  final bool showGuardian;
  final ValueChanged<EnrolledStudent> onSelected;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Assigned students (${students.length})',
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  students.length == totalStudents
                      ? 'My current register'
                      : 'Filtered from $totalStudents',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (students.isEmpty)
            const _EmptyRegister()
          else
            ...students.map(
              (student) => InkWell(
                key: Key('student-row-${student.id}'),
                onTap: () => onSelected(student),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 15,
                  ),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: AppColors.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: _StudentIdentity(
                          student: student,
                          showHousehold: false,
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          student.className,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (showGuardian)
                        Expanded(
                          flex: 3,
                          child: Text(
                            student.guardianName.trim().isEmpty
                                ? 'Guardian not provided'
                                : '${student.guardianName} · ${student.guardianPhone}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppColors.muted),
                          ),
                        ),
                      Expanded(
                        flex: 2,
                        child: _AttendanceValue(rate: student.attendanceRate),
                      ),
                      Expanded(child: _StatusBadge(status: student.status)),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StudentsRegister extends StatefulWidget {
  const _StudentsRegister({
    required this.students,
    required this.totalStudents,
    required this.compact,
    required this.onSelected,
  });

  final List<EnrolledStudent> students;
  final int totalStudents;
  final bool compact;
  final ValueChanged<EnrolledStudent> onSelected;

  @override
  State<_StudentsRegister> createState() => _StudentsRegisterState();
}

class _StudentsRegisterState extends State<_StudentsRegister> {
  _StudentSortColumn _sortColumn = _StudentSortColumn.student;
  bool _sortAscending = true;

  List<EnrolledStudent> _sortedStudents() {
    final result = List<EnrolledStudent>.of(widget.students);
    result.sort((left, right) {
      final comparison = switch (_sortColumn) {
        _StudentSortColumn.student => _compareStudentText(
          left.name,
          right.name,
        ),
        _StudentSortColumn.className => _compareStudentText(
          left.className,
          right.className,
        ),
        _StudentSortColumn.guardian => _compareStudentText(
          left.guardianName,
          right.guardianName,
          emptyLast: true,
        ),
        _StudentSortColumn.attendance => left.attendanceRate.compareTo(
          right.attendanceRate,
        ),
        _StudentSortColumn.feeBalance => left.feeBalance.compareTo(
          right.feeBalance,
        ),
        _StudentSortColumn.requirements => _requirementProgress(
          left,
        ).compareTo(_requirementProgress(right)),
        _StudentSortColumn.status => _compareStudentText(
          _statusLabel(left.status),
          _statusLabel(right.status),
        ),
      };
      if (comparison != 0) return _sortAscending ? comparison : -comparison;
      return _compareStudentText(left.name, right.name);
    });
    return result;
  }

  void _sortBy(_StudentSortColumn column) {
    setState(() {
      if (_sortColumn == column) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = column;
        _sortAscending = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final sortedStudents = _sortedStudents();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final title = Text(
                'Enrolled students (${widget.students.length})',
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              );
              final sortMenu = widget.compact
                  ? _StudentSortMenu(
                      sortColumn: _sortColumn,
                      onSelected: (column) {
                        if (column != _sortColumn) _sortBy(column);
                      },
                    )
                  : const Text(
                      'Select a column heading to sort',
                      style: TextStyle(color: AppColors.muted, fontSize: 12),
                    );
              final direction = widget.compact
                  ? IconButton.outlined(
                      key: const Key('students-sort-direction'),
                      tooltip: _sortAscending
                          ? 'Sorted ascending. Change to descending'
                          : 'Sorted descending. Change to ascending',
                      onPressed: () => _sortBy(_sortColumn),
                      icon: Icon(
                        _sortAscending
                            ? Icons.arrow_upward_rounded
                            : Icons.arrow_downward_rounded,
                        size: 18,
                      ),
                    )
                  : null;
              final summary = Text(
                widget.students.length == widget.totalStudents
                    ? 'Current register'
                    : 'Filtered from ${widget.totalStudents}',
                style: const TextStyle(color: AppColors.muted),
              );

              if (constraints.maxWidth < 520) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Flexible(child: sortMenu),
                          if (direction != null) ...[
                            const SizedBox(width: 6),
                            direction,
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      summary,
                    ],
                  ),
                );
              }

              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Wrap(
                  spacing: 18,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    title,
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        sortMenu,
                        if (direction != null) ...[
                          const SizedBox(width: 6),
                          direction,
                        ],
                        const SizedBox(width: 12),
                        summary,
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
          const Divider(height: 1),
          if (widget.students.isEmpty)
            const _EmptyRegister()
          else if (widget.compact)
            ...sortedStudents.map(
              (student) => _StudentCompactRow(
                student: student,
                onTap: () => widget.onSelected(student),
              ),
            )
          else
            _StudentTable(
              students: sortedStudents,
              sortColumn: _sortColumn,
              sortAscending: _sortAscending,
              onSort: _sortBy,
              onSelected: widget.onSelected,
            ),
        ],
      ),
    );
  }
}

class _StudentSortMenu extends StatelessWidget {
  const _StudentSortMenu({required this.sortColumn, required this.onSelected});

  final _StudentSortColumn sortColumn;
  final ValueChanged<_StudentSortColumn> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_StudentSortColumn>(
      key: const Key('students-compact-sort-menu'),
      tooltip: 'Sort student register',
      initialValue: sortColumn,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final column in _StudentSortColumn.values)
          PopupMenuItem(
            value: column,
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: column == sortColumn
                      ? const Icon(Icons.check_rounded, size: 18)
                      : null,
                ),
                Text(_studentSortLabel(column)),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.sort_rounded, size: 18, color: AppColors.green),
            const SizedBox(width: 7),
            Text(
              'Sort: ${_studentSortLabel(sortColumn)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudentTable extends StatefulWidget {
  const _StudentTable({
    required this.students,
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
    required this.onSelected,
  });

  final List<EnrolledStudent> students;
  final _StudentSortColumn sortColumn;
  final bool sortAscending;
  final ValueChanged<_StudentSortColumn> onSort;
  final ValueChanged<EnrolledStudent> onSelected;

  @override
  State<_StudentTable> createState() => _StudentTableState();
}

class _StudentTableState extends State<_StudentTable> {
  static const _minimumWidth = 1180.0;
  static const _maximumWidth = 1440.0;

  final ScrollController _horizontalController = ScrollController();

  @override
  void dispose() {
    _horizontalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        final tableWidth = availableWidth
            .clamp(_minimumWidth, _maximumWidth)
            .toDouble();
        final centeringPadding = availableWidth > _maximumWidth
            ? (availableWidth - _maximumWidth) / 2
            : 0.0;
        final needsHorizontalScroll = availableWidth < _minimumWidth;

        return Scrollbar(
          controller: _horizontalController,
          thumbVisibility: needsHorizontalScroll,
          scrollbarOrientation: ScrollbarOrientation.bottom,
          child: SingleChildScrollView(
            key: const Key('students-table-horizontal-scroll'),
            controller: _horizontalController,
            scrollDirection: Axis.horizontal,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                centeringPadding,
                0,
                centeringPadding,
                needsHorizontalScroll ? 10 : 0,
              ),
              child: SizedBox(
                key: const Key('students-table-content'),
                width: tableWidth,
                child: Column(
                  children: [
                    _StudentTableHeader(
                      sortColumn: widget.sortColumn,
                      sortAscending: widget.sortAscending,
                      onSort: widget.onSort,
                    ),
                    for (var index = 0; index < widget.students.length; index++)
                      _StudentTableRow(
                        index: index,
                        student: widget.students[index],
                        onTap: () => widget.onSelected(widget.students[index]),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StudentTableHeader extends StatelessWidget {
  const _StudentTableHeader({
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
  });

  final _StudentSortColumn sortColumn;
  final bool sortAscending;
  final ValueChanged<_StudentSortColumn> onSort;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFF5F8F8),
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
      child: Row(
        children: [
          Expanded(
            flex: 25,
            child: _header('Student', _StudentSortColumn.student),
          ),
          Expanded(
            flex: 14,
            child: _header('Class', _StudentSortColumn.className),
          ),
          Expanded(
            flex: 20,
            child: _header('Primary guardian', _StudentSortColumn.guardian),
          ),
          Expanded(
            flex: 11,
            child: _header('Attendance', _StudentSortColumn.attendance),
          ),
          Expanded(
            flex: 12,
            child: _header('Fee balance', _StudentSortColumn.feeBalance),
          ),
          Expanded(
            flex: 14,
            child: _header('Items & supplies', _StudentSortColumn.requirements),
          ),
          Expanded(
            flex: 10,
            child: _header('Status', _StudentSortColumn.status),
          ),
          const SizedBox(width: 36),
        ],
      ),
    );
  }

  Widget _header(String label, _StudentSortColumn column) {
    return _SortableStudentHeader(
      label: label,
      column: column,
      active: sortColumn == column,
      ascending: sortAscending,
      onSort: onSort,
    );
  }
}

class _SortableStudentHeader extends StatelessWidget {
  const _SortableStudentHeader({
    required this.label,
    required this.column,
    required this.active,
    required this.ascending,
    required this.onSort,
  });

  final String label;
  final _StudentSortColumn column;
  final bool active;
  final bool ascending;
  final ValueChanged<_StudentSortColumn> onSort;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: active
          ? 'Sort ${ascending ? 'descending' : 'ascending'} by $label'
          : 'Sort by $label',
      child: InkWell(
        key: Key('student-sort-${column.name}'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => onSort(column),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? AppColors.green : AppColors.muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.45,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                active
                    ? ascending
                          ? Icons.arrow_upward_rounded
                          : Icons.arrow_downward_rounded
                    : Icons.unfold_more_rounded,
                key: active ? const Key('students-active-sort-icon') : null,
                size: 14,
                color: active ? AppColors.green : AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudentTableRow extends StatelessWidget {
  const _StudentTableRow({
    required this.index,
    required this.student,
    required this.onTap,
  });

  final int index;
  final EnrolledStudent student;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: index.isOdd ? const Color(0xFFFBFCFC) : Colors.white,
      child: InkWell(
        key: Key('student-row-${student.id}'),
        onTap: onTap,
        hoverColor: AppColors.greenSoft.withValues(alpha: 0.55),
        child: Container(
          constraints: const BoxConstraints(minHeight: 78),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              Expanded(flex: 25, child: _StudentIdentity(student: student)),
              Expanded(
                flex: 14,
                child: Text(
                  student.className,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Expanded(
                flex: 20,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      student.guardianName.trim().isEmpty
                          ? 'Not provided'
                          : student.guardianName.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (_joinStudentDetails([
                      student.guardianRelationship,
                      student.guardianPhone,
                    ]).isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        _joinStudentDetails([
                          student.guardianRelationship,
                          student.guardianPhone,
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                flex: 11,
                child: _AttendanceValue(rate: student.attendanceRate),
              ),
              Expanded(
                flex: 12,
                child: Text(
                  student.feeBalance == 0
                      ? 'Paid'
                      : _projectedMoney(student.feeBalance),
                  style: TextStyle(
                    color: student.feeBalance > 0
                        ? AppColors.red
                        : AppColors.green,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Expanded(flex: 14, child: _RequirementValue(student: student)),
              Expanded(flex: 10, child: _StatusBadge(status: student.status)),
              const SizedBox(
                width: 36,
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudentCompactRow extends StatelessWidget {
  const _StudentCompactRow({required this.student, required this.onTap});

  final EnrolledStudent student;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: Key('student-row-${student.id}'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: _StudentIdentity(student: student)),
                _StatusBadge(status: student.status),
                const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                _MiniValue(icon: Icons.class_rounded, label: student.className),
                _MiniValue(
                  icon: Icons.person_outline_rounded,
                  label: student.guardianName,
                ),
                _MiniValue(
                  icon: Icons.fact_check_outlined,
                  label:
                      '${student.attendanceRate.toStringAsFixed(1)}% attendance',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StudentIdentity extends StatelessWidget {
  const _StudentIdentity({required this.student, this.showHousehold = true});

  final EnrolledStudent student;
  final bool showHousehold;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ProfilePortrait(
          kind: 'STUDENT',
          id: student.id,
          child: _InitialsAvatar(name: student.name),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      student.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.text,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (student.newThisTerm) ...[
                    const SizedBox(width: 7),
                    const _NewBadge(),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Text(
                displayPublicIds(
                  showHousehold
                      ? _joinStudentDetails([student.id, student.householdId])
                      : student.id,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _joinStudentDetails(Iterable<String> values) => values
    .map((value) => value.trim())
    .where((value) => value.isNotEmpty)
    .join(' · ');

int _compareStudentText(String left, String right, {bool emptyLast = false}) {
  final normalizedLeft = left.trim().toLowerCase();
  final normalizedRight = right.trim().toLowerCase();
  if (emptyLast) {
    if (normalizedLeft.isEmpty && normalizedRight.isNotEmpty) return 1;
    if (normalizedRight.isEmpty && normalizedLeft.isNotEmpty) return -1;
  }
  return normalizedLeft.compareTo(normalizedRight);
}

double _requirementProgress(EnrolledStudent student) =>
    student.activeRequirementsTotal == 0
    ? -1
    : student.requirementsCompleted / student.activeRequirementsTotal;

String _studentSortLabel(_StudentSortColumn column) => switch (column) {
  _StudentSortColumn.student => 'Student',
  _StudentSortColumn.className => 'Class',
  _StudentSortColumn.guardian => 'Primary guardian',
  _StudentSortColumn.attendance => 'Attendance',
  _StudentSortColumn.feeBalance => 'Fee balance',
  _StudentSortColumn.requirements => 'Items & supplies',
  _StudentSortColumn.status => 'Status',
};

class _InitialsAvatar extends StatelessWidget {
  const _InitialsAvatar({required this.name, this.size = 40});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .split(' ')
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.greenSoft,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Text(
        initials,
        style: TextStyle(
          color: AppColors.green,
          fontSize: size * 0.34,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _NewBadge extends StatelessWidget {
  const _NewBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.purple.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        'NEW',
        style: TextStyle(
          color: AppColors.purple,
          fontSize: 9,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _AttendanceValue extends StatelessWidget {
  const _AttendanceValue({required this.rate});

  final double rate;

  @override
  Widget build(BuildContext context) {
    final color = rate >= 95
        ? AppColors.green
        : rate >= 90
        ? AppColors.amber
        : AppColors.red;
    return Text(
      '${rate.toStringAsFixed(1)}%',
      style: TextStyle(color: color, fontWeight: FontWeight.w800),
    );
  }
}

class _RequirementValue extends StatelessWidget {
  const _RequirementValue({required this.student});

  final EnrolledStudent student;

  @override
  Widget build(BuildContext context) {
    final empty = student.requirementsTotal == 0;
    final awaiting = student.requirementsPendingActivation;
    final activeTotal = student.activeRequirementsTotal;
    final complete =
        activeTotal > 0 &&
        student.requirementsOutstanding == 0 &&
        awaiting == 0;
    return Text(
      empty
          ? 'Not configured'
          : activeTotal == 0 && awaiting > 0
          ? _pendingRequirementsLabel(student)
          : activeTotal == 0
          ? 'No active requirements'
          : complete
          ? 'Complete'
          : '${student.requirementsCompleted}/$activeTotal received'
                '${awaiting > 0 ? ' · ${_pendingRequirementsLabel(student)}' : ''}',
      style: TextStyle(
        color: complete ? AppColors.green : AppColors.amber,
        fontWeight: FontWeight.w800,
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final EnrolledStudentStatus status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      EnrolledStudentStatus.active => AppColors.green,
      EnrolledStudentStatus.inactive => AppColors.muted,
      EnrolledStudentStatus.transferred => AppColors.blue,
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          _statusLabel(status),
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _MiniValue extends StatelessWidget {
  const _MiniValue({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.muted),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.muted),
          ),
        ),
      ],
    );
  }
}

class _EmptyRegister extends StatelessWidget {
  const _EmptyRegister();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 58, horizontal: 20),
      child: Center(
        child: Column(
          children: [
            Icon(Icons.search_off_rounded, size: 42, color: AppColors.muted),
            SizedBox(height: 12),
            Text(
              'No enrolled students match these filters.',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            SizedBox(height: 5),
            Text(
              'Clear one or more filters to view the register.',
              style: TextStyle(color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

enum _StudentProfileTab {
  overview,
  medical,
  attendance,
  incidents,
  academicHistory,
  fees,
  requirements,
  documents,
}

class StudentProfileView extends StatefulWidget {
  const StudentProfileView({
    super.key,
    required this.student,
    required this.term,
    required this.academicYear,
    required this.onBack,
    required this.onOpenStudent,
    this.onStudentTransferred,
    this.onOpenHousehold,
    this.onCollectPayment,
    this.repository,
    this.onApprovalChanged,
    this.admissionsApi,
    this.customSchoolId,
    this.viewerRole,
    this.incidentApi,
  });

  final EnrolledStudent student;
  final String term;
  final String academicYear;
  final VoidCallback onBack;
  final ValueChanged<String> onOpenStudent;
  final ValueChanged<String>? onStudentTransferred;
  final VoidCallback? onOpenHousehold;
  final Future<bool?> Function(BuildContext, EnrolledStudent)? onCollectPayment;
  final StudentsRepository? repository;
  final VoidCallback? onApprovalChanged;
  final AdmissionsApiClient? admissionsApi;
  final String? customSchoolId;
  final String? viewerRole;
  final IncidentApiClient? incidentApi;

  bool get teacherView {
    final role = viewerRole?.trim().toUpperCase();
    return role == 'CLASS_TEACHER' || role == 'SUBJECT_TEACHER';
  }

  bool get subjectTeacherView =>
      viewerRole?.trim().toUpperCase() == 'SUBJECT_TEACHER';

  @override
  State<StudentProfileView> createState() => _StudentProfileViewState();
}

class _StudentProfileViewState extends State<StudentProfileView> {
  _StudentProfileTab _tab = _StudentProfileTab.overview;
  EnrolledStudent? _refreshedStudent;
  bool _collectingItems = false;
  bool _updatingStudentRequirement = false;
  bool _editingRecord = false;
  int _recordRefreshGeneration = 0;
  bool _recordRefreshing = false;

  Future<void> _collectPayment() async {
    final saved = await widget.onCollectPayment?.call(context, _student);
    if (saved == true && mounted) await _refreshRecord(refreshRegister: false);
  }

  Future<void> _openHousehold() async {
    try {
      await openStudentHousehold(
        context: context,
        api: widget.admissionsApi!,
        school: widget.customSchoolId!,
        studentId: _student.id,
      );
      if (mounted) await _refreshRecord();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _openGuardian(String guardianId) async {
    await openGuardianProfile(
      context: context,
      api: widget.admissionsApi!,
      school: widget.customSchoolId!,
      guardianId: guardianId,
    );
    if (mounted) await _refreshRecord();
  }

  Future<void> _editRecord({int initialStep = 0}) async {
    if (_editingRecord ||
        widget.admissionsApi == null ||
        widget.customSchoolId == null) {
      return;
    }
    setState(() => _editingRecord = true);
    try {
      await showStudentRecordEditor(
        context: context,
        api: widget.admissionsApi!,
        school: widget.customSchoolId!,
        studentId: _student.id,
        initialStep: initialStep,
      );
      if (!mounted) return;
      await _refreshRecord();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _editingRecord = false);
    }
  }

  Future<void> _openRecordHistory() {
    final api = widget.admissionsApi!;
    final school = widget.customSchoolId!;
    final student = _student.id;
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change history'),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PhotoHistoryButton(
                  kind: 'STUDENT',
                  id: student,
                  label: 'Photo history',
                ),
                StudentRecordHistoryPanel(
                  api: api,
                  school: school,
                  student: student,
                  collapsible: false,
                  onChanged: () {
                    if (mounted) _refreshRecord();
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshRecord({
    bool refreshRegister = true,
    bool notifyWorkflow = true,
    bool background = false,
  }) async {
    if (background && _recordRefreshing) return;
    final generation = ++_recordRefreshGeneration;
    final studentId = widget.student.id;
    _recordRefreshing = true;
    try {
      final updated = await widget.repository?.getStudent(studentId);
      if (!mounted || generation != _recordRefreshGeneration) return;
      setState(() => _refreshedStudent = updated);
      if (refreshRegister) widget.onStudentTransferred?.call(studentId);
      if (notifyWorkflow) widget.onApprovalChanged?.call();
    } catch (error) {
      if (mounted && generation == _recordRefreshGeneration && !background) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not refresh the student record: $error'),
          ),
        );
      }
    } finally {
      if (generation == _recordRefreshGeneration) _recordRefreshing = false;
    }
  }

  Future<void> _refreshVisibleRecord() => _refreshRecord(
    refreshRegister: false,
    notifyWorkflow: false,
    background: true,
  );

  EnrolledStudent get _student => _refreshedStudent ?? widget.student;
  late final Future<List<StudentPlacement>>? _placementHistory =
      widget.teacherView
      ? null
      : widget.repository?.getPlacementHistory(widget.student.id);
  Future<List<StudentItemCollectionReceipt>>? _itemReceiptHistory;

  @override
  void initState() {
    super.initState();
    _refreshItemReceiptHistory(notify: false);
  }

  @override
  void didUpdateWidget(covariant StudentProfileView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.student != widget.student ||
        oldWidget.customSchoolId != widget.customSchoolId ||
        oldWidget.viewerRole != widget.viewerRole) {
      ++_recordRefreshGeneration;
      _recordRefreshing = false;
      _refreshedStudent = null;
      _refreshItemReceiptHistory(notify: false);
    }
  }

  void _refreshItemReceiptHistory({bool notify = true}) {
    if (widget.teacherView) {
      if (notify && mounted) {
        setState(() => _itemReceiptHistory = null);
      } else {
        _itemReceiptHistory = null;
      }
      return;
    }
    final repository = widget.repository;
    final future = repository?.getStudentItemReceipts(
      studentId: widget.student.id,
    );
    if (notify && mounted) {
      setState(() => _itemReceiptHistory = future);
    } else {
      _itemReceiptHistory = future;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ActiveViewRefresh(
      enabled: widget.repository != null &&
          !widget.teacherView &&
          (_tab == _StudentProfileTab.overview ||
              _tab == _StudentProfileTab.fees),
      onRefresh: _refreshVisibleRecord,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 900;
          final readOnly = SchoolAdminImpersonationScope.active(context);
          final canUseRecordActions =
              !widget.teacherView &&
              widget.admissionsApi != null &&
              widget.customSchoolId != null;
          return SingleChildScrollView(
            padding: EdgeInsets.all(compact ? 16 : 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextButton.icon(
                  key: const Key('back-to-students'),
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: const Text('Back to students'),
                ),
                const SizedBox(height: 8),
                _StudentProfileHeader(
                  student: _student,
                  teacherView: widget.teacherView,
                  onEdit: !readOnly && canUseRecordActions && !_editingRecord
                      ? _editRecord
                      : null,
                  onOpenHistory: canUseRecordActions ? _openRecordHistory : null,
                  onCollectPayment: widget.onCollectPayment == null
                      ? null
                      : _collectPayment,
                  onWithdrawal: !readOnly && canManageWithdrawals(widget.viewerRole) &&
                          widget.admissionsApi != null && widget.customSchoolId != null
                      ? () async {
                          await showStudentWithdrawal(
                            context, widget.admissionsApi!, widget.customSchoolId!,
                            studentId: _student.id,
                          );
                          if (mounted) await _refreshRecord();
                        }
                      : null,
                  onTransfer: readOnly || _student.status != EnrolledStudentStatus.active ||
                          widget.teacherView || widget.repository == null
                      ? null
                      : _transfer,
                ),
                if (!widget.teacherView && _placementHistory != null) ...[
                  const SizedBox(height: 12),
                  _PlacementHistoryPanel(future: _placementHistory),
                ],
                const SizedBox(height: 16),
                _ProfileTabs(
                  showIncidents: widget.incidentApi != null,
                  showAcademicHistory: widget.repository is StudentAcademicHistoryRepository &&
                      (widget.repository as StudentAcademicHistoryRepository).canViewAcademicHistory,
                  selected: _tab,
                  teacherView: widget.teacherView,
                  onSelected: (tab) {
                    setState(() => _tab = tab);
                    if (!widget.teacherView &&
                        widget.repository != null &&
                        (tab == _StudentProfileTab.overview ||
                            tab == _StudentProfileTab.fees)) {
                      _refreshVisibleRecord();
                    }
                  },
                ),
                const SizedBox(height: 16),
                switch (_tab) {
                  _StudentProfileTab.overview => _OverviewTab(
                    student: _student,
                    compact: compact,
                    teacherView: widget.teacherView,
                    subjectTeacherView: widget.subjectTeacherView,
                    onOpenStudent: widget.onOpenStudent,
                    onOpenHousehold:
                        widget.admissionsApi != null &&
                            widget.customSchoolId != null
                        ? _openHousehold
                        : widget.onOpenHousehold,
                    onOpenGuardian:
                        widget.admissionsApi != null &&
                            widget.customSchoolId != null
                        ? _openGuardian
                        : null,
                  ),
                  _StudentProfileTab.medical => _MedicalTab(
                    student: _student,
                    api: widget.admissionsApi,
                  ),
                  _StudentProfileTab.attendance => _AttendanceTab(
                    repository: widget.repository,
                    student: _student,
                  ),
                  _StudentProfileTab.academicHistory => StudentAcademicHistory(
                    key: ValueKey(_student.id),
                    studentId: _student.id,
                    repository: widget.repository as StudentAcademicHistoryRepository,
                  ),
                  _StudentProfileTab.incidents => StudentIncidentHistory(
                    api: widget.incidentApi!,
                    studentId: _student.id,
                  ),
                  _StudentProfileTab.fees => _FeesTab(
                    student: _student,
                    canRequestReversals:
                        !readOnly && canAccessPaymentsForRole(widget.viewerRole),
                    term: widget.term,
                    academicYear: widget.academicYear,
                    repository: widget.repository,
                    onPaymentChanged: () =>
                        _refreshRecord(refreshRegister: false),
                  ),
                  _StudentProfileTab.requirements => _RequirementsTab(
                    student: _student,
                    collecting: _collectingItems,
                    receiptHistory: _itemReceiptHistory,
                    updatingStudentRequirement: _updatingStudentRequirement,
                    onAddStudentRequirement:
                        widget.repository != null &&
                            _student.status == EnrolledStudentStatus.active
                        ? () => _showStudentRequirementForm()
                        : null,
                    onStudentRequirementAction: widget.repository == null
                        ? null
                        : _handleStudentRequirementAction,
                    onCollect: widget.repository == null ? null : _collectItems,
                    onExempt: widget.repository == null
                        ? null
                        : (item) =>
                              _requestItemChange(item, quantityChange: false),
                    onAdjustQuantity: widget.repository == null
                        ? null
                        : (item) =>
                              _requestItemChange(item, quantityChange: true),
                    onViewAdjustments: widget.repository == null
                        ? null
                        : _showItemAdjustmentHistory,
                    onDownloadReceipt: widget.repository == null
                        ? null
                        : _downloadItemReceipt,
                    onDownloadReceipts: widget.repository == null
                        ? null
                        : _downloadItemReceipts,
                    onRefreshHistory: () => _refreshItemReceiptHistory(),
                  ),
                  _StudentProfileTab.documents => _DocumentsTab(
                    student: _student,
                    api: widget.admissionsApi,
                    school: widget.customSchoolId,
                    onEdit: () => _editRecord(initialStep: 5),
                  ),
                },
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _collectItems() async {
    final collectable = _student.requirements
        .where(
          (item) =>
              item.id.isNotEmpty &&
              (item.status == StudentRequirementStatus.outstanding ||
                  item.status == StudentRequirementStatus.partial) &&
              item.receivedQuantity < item.requiredQuantity,
        )
        .toList();
    if (collectable.isEmpty) return;
    final draft = await showDialog<_ItemCollectionDraft>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _CollectStudentItemsDialog(student: _student, items: collectable),
    );
    if (draft == null || !mounted) return;
    setState(() => _collectingItems = true);
    try {
      final receipt = await widget.repository!.collectStudentItems(
        studentId: _student.id,
        idempotencyKey:
            '${_student.id}-${DateTime.now().microsecondsSinceEpoch}',
        items: draft.items,
        notes: draft.notes,
      );
      final refreshed = await widget.repository!.getStudent(_student.id);
      if (!mounted) return;
      setState(() {
        _refreshedStudent = refreshed;
        _collectingItems = false;
        _itemReceiptHistory = widget.repository!.getStudentItemReceipts(
          studentId: refreshed.id,
        );
      });
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _ItemCollectionReceiptDialog(
          receipt: receipt,
          onDownload: () => _downloadItemReceipt(receipt),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Items could not be collected. $error')),
      );
    } finally {
      if (mounted) setState(() => _collectingItems = false);
    }
  }

  Future<void> _downloadItemReceipt(
    StudentItemCollectionReceipt receipt,
  ) async {
    try {
      final bytes = await widget.repository!.downloadStudentItemReceipt(
        studentId: receipt.studentId,
        receiptId: receipt.id,
      );
      final downloaded = await downloadReportPdf(
        '${receipt.number}.pdf',
        bytes,
      );
      if (!downloaded && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Receipt download is available on web.'),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Receipt could not be downloaded. $error')),
      );
    }
  }

  Future<void> _downloadItemReceipts(
    List<StudentItemCollectionReceipt> receipts,
  ) async {
    if (receipts.isEmpty) return;
    try {
      final bytes = await widget.repository!.downloadStudentItemReceipts(
        studentId: _student.id,
        receiptIds: receipts.map((receipt) => receipt.id).toList(),
      );
      final downloaded = await downloadReportPdf(
        '${_student.id}-item-receipts.pdf',
        bytes,
      );
      if (!downloaded && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Receipt download is available on web.'),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Receipts could not be downloaded. $error')),
      );
    }
  }

  Future<void> _requestItemChange(
    StudentRequirement item, {
    required bool quantityChange,
  }) async {
    try {
      final approvers = await widget.repository!.getItemExemptionApprovers(
        studentId: _student.id,
      );
      if (!mounted) return;
      final request = await showDialog<_StudentItemChangeDraft>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _StudentItemChangeDialog(
          studentName: _student.name,
          item: item,
          approvers: approvers,
          quantityChange: quantityChange,
        ),
      );
      if (request == null || !mounted) return;
      if (quantityChange) {
        await widget.repository!.adjustStudentItemQuantity(
          studentId: _student.id,
          requirementId: item.id,
          adjustedQuantity: request.adjustedQuantity!,
          reason: request.reason,
          approverId: request.approverId,
          submit: request.submit,
        );
      } else {
        await widget.repository!.exemptStudentFromItem(
          studentId: _student.id,
          requirementId: item.id,
          reason: request.reason,
          approverId: request.approverId,
          submit: request.submit,
        );
      }
      final refreshed = await widget.repository!.getStudent(_student.id);
      if (!mounted) return;
      setState(() => _refreshedStudent = refreshed);
      widget.onApprovalChanged?.call();
      final change = quantityChange ? 'quantity adjustment' : 'exemption';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            request.submit
                ? '${item.name} $change submitted for approval.'
                : '${item.name} $change saved as Draft.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('The item change could not be saved. $error')),
      );
    }
  }

  Future<void> _showItemAdjustmentHistory(StudentRequirement item) async {
    final history = widget.repository!.getItemAdjustmentHistory(
      studentId: _student.id,
      requirementId: item.id,
    );
    await showDialog<void>(
      context: context,
      builder: (_) =>
          _ItemAdjustmentHistoryDialog(item: item, history: history),
    );
  }

  Future<void> _showStudentRequirementForm([
    StudentCustomRequirement? initial,
  ]) async {
    if (_updatingStudentRequirement) return;
    final student = _student;
    if (student.feeTermId <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Set up the current academic term before adding or editing an item.',
          ),
        ),
      );
      return;
    }
    final result = await showDialog<StudentRequirementFormResult>(
      context: context,
      builder: (_) => StudentCustomRequirementDialog(
        lockedStudentId: student.id,
        lockedStudentName: student.name,
        lockedClassName: student.className,
        initialRequirement: initial,
      ),
    );
    if (result == null || !mounted) return;
    await _updateStudentRequirement(
      () => widget.repository!.saveStudentRequirement(
        requirement: result.requirement,
        academicTermId: student.feeTermId,
        editing: initial != null,
      ),
      initial == null
          ? 'Student-specific item saved as Draft.'
          : 'Student-specific item updated.',
    );
  }

  Future<void> _handleStudentRequirementAction(
    StudentCustomRequirement requirement,
    String action,
  ) async {
    final repository = widget.repository!;
    try {
      switch (action) {
        case 'edit':
          await _showStudentRequirementForm(requirement);
        case 'submit':
          final approvers = await repository.getStudentRequirementApprovers();
          if (!mounted) return;
          if (approvers.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Add another active Administrator or Headmaster before submitting.',
                ),
              ),
            );
            return;
          }
          final submission = await showDialog<StudentRequirementSubmission>(
            context: context,
            barrierDismissible: false,
            builder: (_) => StudentRequirementSubmissionDialog(
              requirement: requirement,
              approvers: approvers,
            ),
          );
          if (submission == null || !mounted) return;
          await _updateStudentRequirement(
            () => repository.submitStudentRequirement(
              requirement.id,
              submission.approverId,
              note: submission.note,
            ),
            'Student-specific item submitted for approval.',
          );
        case 'withdraw':
          await _updateStudentRequirement(
            () => repository.withdrawStudentRequirement(requirement.id),
            'Approval request withdrawn. The item is now Draft.',
          );
        case 'delete':
          if (!await confirmRemoveStudentRequirement(context, requirement) ||
              !mounted)
            return;
          await _updateStudentRequirement(
            () => repository.deleteStudentRequirement(requirement.id),
            'Student-specific item removed.',
          );
        case 'view':
        case 'review':
          final decision = await showDialog<String>(
            context: context,
            builder: (_) =>
                StudentRequirementReviewDialog(requirement: requirement),
          );
          if (!mounted) return;
          if (decision == 'approve') {
            await _updateStudentRequirement(
              () => repository.approveStudentRequirement(requirement.id),
              'Student-specific item approved.',
            );
          } else if (decision == 'reject') {
            final reason = await showRequirementRejectionReason(context);
            if (reason == null || !mounted) return;
            await _updateStudentRequirement(
              () => repository.rejectStudentRequirement(requirement.id, reason),
              'Student-specific item returned for changes.',
            );
          }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _updateStudentRequirement(
    Future<void> Function() update,
    String message,
  ) async {
    if (_updatingStudentRequirement) return;
    setState(() => _updatingStudentRequirement = true);
    try {
      await update();
      if (!mounted) return;
      await _refreshRecord(refreshRegister: false);
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _updatingStudentRequirement = false);
    }
  }

  Future<void> _transfer() async {
    final outcome = await showDialog<StudentTransferOutcome>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StudentTransferDialog(
        student: widget.student,
        repository: widget.repository!,
      ),
    );
    if (outcome != null && mounted) {
      widget.onApprovalChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            outcome.pendingApproval
                ? (outcome.message.isEmpty
                      ? 'Grade-change request submitted for approval.'
                      : outcome.message)
                : 'Student class changed successfully.',
          ),
        ),
      );
      if (!outcome.pendingApproval) {
        (widget.onStudentTransferred ?? widget.onOpenStudent)(
          widget.student.id,
        );
      }
    }
  }
}

class _PlacementHistoryPanel extends StatelessWidget {
  const _PlacementHistoryPanel({required this.future});
  final Future<List<StudentPlacement>> future;
  @override
  Widget build(BuildContext context) => FutureBuilder<List<StudentPlacement>>(
    future: future,
    builder: (context, snapshot) {
      if (!snapshot.hasData || snapshot.requireData.isEmpty) {
        return const SizedBox.shrink();
      }
      final history = snapshot.requireData;
      return ExpansionTile(
        key: const Key('placement-history'),
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        title: const Text(
          'Placement history',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          '${history.length} placement record${history.length == 1 ? '' : 's'}',
        ),
        children: history
            .map(
              (p) => ListTile(
                leading: Icon(
                  p.active ? Icons.school : Icons.history,
                  color: p.active ? AppColors.green : AppColors.muted,
                ),
                title: Text(p.label),
                subtitle: Text(
                  '${_shortDate(p.effectiveFrom)}${p.effectiveTo == null ? ' — current' : ' — ${_shortDate(p.effectiveTo!)}'}${p.reason.isEmpty ? '' : '\n${p.reason}'}',
                ),
                isThreeLine: p.reason.isNotEmpty,
              ),
            )
            .toList(),
      );
    },
  );
}

String _shortDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

class _StudentProfileHeader extends StatelessWidget {
  const _StudentProfileHeader({
    required this.student,
    this.teacherView = false,
    this.onCollectPayment,
    this.onTransfer,
    this.onWithdrawal,
    this.onEdit,
    this.onOpenHistory,
  });

  final EnrolledStudent student;
  final bool teacherView;
  final VoidCallback? onCollectPayment;
  final VoidCallback? onTransfer;
  final VoidCallback? onWithdrawal;
  final VoidCallback? onEdit;
  final VoidCallback? onOpenHistory;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact =
                constraints.maxWidth <
                (onTransfer != null || onWithdrawal != null ? 1180 : 760);
            final identity = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ProfilePortrait(
                  kind: 'STUDENT',
                  id: student.id,
                  name: student.name,
                  edit: true,
                  size: 64,
                  child: _InitialsAvatar(name: student.name, size: 64),
                ),
                const SizedBox(width: 16),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        student.name,
                        style: const TextStyle(
                          color: AppColors.text,
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        displayPublicIds(
                          teacherView
                              ? '${student.id} · ${student.className}'
                              : '${student.id} · ${student.className} · ${student.householdId}',
                        ),
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            );
            final contextBadge = Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (onEdit != null)
                  FilledButton.icon(
                    key: const Key('edit-student-record'),
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit profile'),
                  ),
                if (onCollectPayment != null)
                  FilledButton.icon(
                    key: const Key('collect-student-payment'),
                    onPressed: onCollectPayment,
                    icon: const Icon(Icons.payments_rounded),
                    label: const Text('Collect fees'),
                  ),
                if (onTransfer != null) ...[
                  OutlinedButton.icon(
                    key: const Key('change-class-grade'),
                    onPressed: onTransfer,
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Change class/grade'),
                  ),
                ],
                if (onWithdrawal != null)
                  OutlinedButton.icon(
                    onPressed: onWithdrawal,
                    icon: const Icon(Icons.person_remove_outlined),
                    label: Text(student.status == EnrolledStudentStatus.active
                        ? 'Withdraw student' : 'Withdrawal history'),
                  ),
                if (onOpenHistory != null)
                  IconButton(
                    tooltip: 'Change history',
                    onPressed: onOpenHistory,
                    icon: const Icon(
                      Icons.history_rounded,
                      color: AppColors.muted,
                    ),
                  ),
                _StatusBadge(status: student.status),
              ],
            );
            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [identity, const SizedBox(height: 16), contextBadge],
              );
            }
            return Row(
              children: [
                Expanded(child: identity),
                const SizedBox(width: 16),
                Flexible(flex: 2, child: contextBadge),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ProfileTabs extends StatelessWidget {
  const _ProfileTabs({
    required this.selected,
    required this.onSelected,
    this.teacherView = false,
    required this.showIncidents,
    required this.showAcademicHistory,
  });

  final _StudentProfileTab selected;
  final ValueChanged<_StudentProfileTab> onSelected;
  final bool teacherView;
  final bool showIncidents;
  final bool showAcademicHistory;

  @override
  Widget build(BuildContext context) {
    final labels = {
      _StudentProfileTab.overview: 'Overview',
      _StudentProfileTab.medical: 'Medical',
      _StudentProfileTab.attendance: 'Attendance',
      if (showIncidents) _StudentProfileTab.incidents: 'Incidents',
      if (showAcademicHistory) _StudentProfileTab.academicHistory: 'Academic history',
      _StudentProfileTab.fees: 'Fees',
      _StudentProfileTab.requirements: 'Items & Supplies',
      _StudentProfileTab.documents: 'Documents',
    };
    final visibleLabels = labels.entries
        .where(
          (entry) =>
              !teacherView ||
              entry.key == _StudentProfileTab.overview ||
              entry.key == _StudentProfileTab.attendance,
        )
        .toList(growable: false);
    return ResponsiveSectionNavigation<_StudentProfileTab>(
      selected: selected,
      label: 'Student section',
      selectorKey: const ValueKey('student-profile-section-selector'),
      items: visibleLabels
          .map(
            (entry) => ResponsiveSectionNavigationItem(
              value: entry.key,
              label: entry.value,
            ),
          )
          .toList(growable: false),
      onChanged: onSelected,
      wideNavigation: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: visibleLabels.map((entry) {
            final active = selected == entry.key;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: OutlinedButton(
                key: Key('student-tab-${entry.key.name}'),
                onPressed: () => onSelected(entry.key),
                style: OutlinedButton.styleFrom(
                  backgroundColor: active ? AppColors.greenSoft : Colors.white,
                  foregroundColor: active ? AppColors.green : AppColors.muted,
                  side: BorderSide(
                    color: active ? AppColors.green : AppColors.border,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 15,
                  ),
                ),
                child: Text(
                  entry.value,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({
    required this.student,
    required this.compact,
    required this.onOpenStudent,
    this.onOpenHousehold,
    this.onOpenGuardian,
    this.teacherView = false,
    this.subjectTeacherView = false,
  });

  final EnrolledStudent student;
  final bool compact;
  final ValueChanged<String> onOpenStudent;
  final VoidCallback? onOpenHousehold;
  final ValueChanged<String>? onOpenGuardian;
  final bool teacherView;
  final bool subjectTeacherView;

  @override
  Widget build(BuildContext context) {
    final primary = Column(
      children: [
        _SectionCard(
          title: 'Personal information',
          icon: Icons.person_outline_rounded,
          child: _InfoGrid(
            values: {
              'Full name': student.name,
              'Date of birth': _formatDate(student.dateOfBirth),
              'Gender': student.gender,
              if (!teacherView) ...{
                'Religion': student.religion,
                'Country of birth': student.countryOfBirth,
                'City of birth': student.cityOfBirth,
              },
            },
          ),
        ),
        const SizedBox(height: 14),
        _SectionCard(
          title: 'Enrollment information',
          icon: Icons.school_outlined,
          child: _InfoGrid(
            values: {
              'Student ID': student.id,
              'Current class & section': student.className,
              'Enrollment status': _statusLabel(student.status),
              if (!teacherView) ...{
                'Enrolled on': _formatDate(student.enrolledOn),
                'Household ID': student.householdId,
                'Address': student.address,
              },
            },
          ),
        ),
      ],
    );
    final secondary = Column(
      children: [
        _SectionCard(
          title: 'Current-term snapshot',
          icon: Icons.insights_rounded,
          child: Column(
            children: [
              _SnapshotRow(
                label: 'Attendance',
                value: '${student.attendanceRate.toStringAsFixed(1)}%',
                color: student.attendanceRate >= 90
                    ? AppColors.green
                    : AppColors.red,
              ),
              if (!teacherView) ...[
                _SnapshotRow(
                  label: 'Fee balance',
                  value: student.feeBalance == 0
                      ? 'Paid'
                      : student.feeBalance > 0
                      ? '${_money(student.feeBalance)} due'
                      : _projectedMoney(student.feeBalance),
                  color: student.feeBalance > 0
                      ? AppColors.red
                      : AppColors.green,
                ),
                _SnapshotRow(
                  label: 'Items & supplies',
                  value: _requirementsSummary(student),
                  color:
                      student.requirementsTotal > 0 &&
                          student.requirementsOutstanding == 0 &&
                          student.requirementsPendingActivation == 0
                      ? AppColors.green
                      : AppColors.amber,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (!teacherView) ...[
          _HouseholdMembersCard(
            student: student,
            onOpenStudent: onOpenStudent,
            onOpenHousehold: onOpenHousehold,
            onOpenGuardian: onOpenGuardian,
          ),
          const SizedBox(height: 14),
        ] else if (!subjectTeacherView &&
            student.guardianName.trim().isNotEmpty) ...[
          _SectionCard(
            title: 'Primary guardian contact',
            icon: Icons.contact_phone_outlined,
            child: _InfoGrid(
              values: {
                'Guardian': student.guardianName,
                'Relationship': student.guardianRelationship,
                'Phone': student.guardianPhone,
              },
            ),
          ),
          const SizedBox(height: 14),
        ],
        _SectionCard(
          title: 'Medical alerts',
          icon: Icons.medical_information_outlined,
          child: student.medicalAlerts.isEmpty
              ? const Text(
                  'No medical alerts recorded.',
                  style: TextStyle(color: AppColors.muted),
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: student.medicalAlerts
                      .map(
                        (alert) => Chip(
                          avatar: const Icon(
                            Icons.warning_amber_rounded,
                            size: 17,
                            color: AppColors.red,
                          ),
                          label: Text(alert),
                          backgroundColor: AppColors.red.withValues(
                            alpha: 0.08,
                          ),
                          side: BorderSide.none,
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
    if (compact) {
      return Column(children: [primary, const SizedBox(height: 14), secondary]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 2, child: primary),
        const SizedBox(width: 14),
        Expanded(child: secondary),
      ],
    );
  }
}

class _HouseholdMembersCard extends StatelessWidget {
  const _HouseholdMembersCard({
    required this.student,
    required this.onOpenStudent,
    this.onOpenHousehold,
    this.onOpenGuardian,
  });

  final EnrolledStudent student;
  final ValueChanged<String> onOpenStudent;
  final VoidCallback? onOpenHousehold;
  final ValueChanged<String>? onOpenGuardian;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: 'Household members',
      icon: Icons.family_restroom_rounded,
      action: TextButton.icon(
        key: const Key('open-student-household'),
        onPressed: onOpenHousehold,
        icon: const Icon(Icons.open_in_new, size: 16),
        label: const Text('Open household'),
      ),
      child: Column(
        children: student.householdMembers.map((member) {
          final isStudent = member.type == StudentHouseholdMemberType.student;
          final isCurrentStudent = isStudent && member.id == student.id;
          return _HouseholdMemberRow(
            key: Key('household-member-${member.id}'),
            member: member,
            currentStudent: isCurrentStudent,
            onTap: isStudent
                ? () => onOpenStudent(member.id)
                : onOpenGuardian == null
                ? null
                : () => onOpenGuardian!(member.id),
          );
        }).toList(),
      ),
    );
  }
}

class _HouseholdMemberRow extends StatelessWidget {
  const _HouseholdMemberRow({
    super.key,
    required this.member,
    required this.currentStudent,
    this.onTap,
  });

  final StudentHouseholdMember member;
  final bool currentStudent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final guardian = member.type == StudentHouseholdMemberType.guardian;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Material(
        color: guardian
            ? AppColors.greenSoft
            : AppColors.blue.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 19,
                  backgroundColor: Colors.white,
                  foregroundColor: guardian ? AppColors.green : AppColors.blue,
                  child: Icon(
                    guardian
                        ? Icons.supervisor_account_outlined
                        : Icons.school_outlined,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              member.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (member.primary) ...[
                            const SizedBox(width: 7),
                            const _SmallPill(
                              label: 'Primary',
                              color: AppColors.green,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${member.relationship} · ${member.subtitle}${currentStudent ? ' · Current student' : ''}',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onTap != null) ...[
                  Text(
                    'View profile',
                    style: TextStyle(
                      color: guardian ? AppColors.green : AppColors.blue,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: guardian ? AppColors.green : AppColors.blue,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MedicalTab extends StatefulWidget {
  const _MedicalTab({required this.student, this.api});

  final EnrolledStudent student;
  final AdmissionsApiClient? api;

  @override
  State<_MedicalTab> createState() => _MedicalTabState();
}

class _MedicalTabState extends State<_MedicalTab> {
  late var _vaccinationOptions = widget.api?.getDefaultVaccinations();

  @override
  void didUpdateWidget(covariant _MedicalTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api) {
      _vaccinationOptions = widget.api?.getDefaultVaccinations();
    }
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<AdmissionVaccinationOption>>(
        future: _vaccinationOptions,
        builder: (context, snapshot) => _buildMedical(
          context,
          snapshot.data ?? const [],
          snapshot.connectionState == ConnectionState.waiting,
          snapshot.hasError,
        ),
      );

  Widget _buildMedical(
    BuildContext context,
    List<AdmissionVaccinationOption> options,
    bool loading,
    bool catalogueError,
  ) {
    final student = widget.student;
    final vaccinationIds = student.vaccinations.map((item) => item.id).toSet();
    final vaccinationNames = student.vaccinations
        .map((item) => item.name.trim().toLowerCase())
        .toSet();
    final vaccinations = [
      ...student.vaccinations,
      for (final option in options)
        if (!(option.id != null && vaccinationIds.contains(option.id)) &&
            !vaccinationNames.contains(option.name.trim().toLowerCase()))
          StudentVaccination(
            id: option.id,
            name: option.name,
            status: StudentVaccinationStatus.unanswered,
            required: option.isRequired,
          ),
    ];
    final receivedVaccinations = vaccinations
        .where((item) => item.status == StudentVaccinationStatus.received)
        .length;
    final activeConditions = student.medicalConditions
        .where((condition) => condition.hasCondition == true)
        .toList();
    final activeConditionNames = activeConditions
        .map((condition) => condition.name.trim().toLowerCase())
        .toSet();
    final additionalAlerts = {
      for (final alert in student.medicalAlerts)
        if (alert.trim().isNotEmpty &&
            !activeConditionNames.contains(alert.trim().toLowerCase()))
          alert.trim(),
    };
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SectionCard(
              title: 'Active alerts',
              icon: Icons.warning_amber_rounded,
              child: activeConditions.isEmpty && additionalAlerts.isEmpty
                  ? const Text(
                      'No active alerts recorded.',
                      style: TextStyle(color: AppColors.muted),
                    )
                  : Column(
                      children: [
                        for (final condition in activeConditions)
                          _MedicalConditionRow(condition: condition),
                        for (final alert in additionalAlerts)
                          _DetailListRow(
                            title: alert,
                            subtitle: '',
                            badge: 'Active',
                            badgeColor: AppColors.red,
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 245,
                  child: _MiniMetric(
                    label: 'Blood group',
                    value: student.bloodGroup.trim().isEmpty
                        ? 'Not provided'
                        : student.bloodGroup,
                    color: AppColors.red,
                  ),
                ),
                SizedBox(
                  width: 245,
                  child: _MiniMetric(
                    label: 'Vaccinations recorded',
                    value: loading
                        ? 'Loading'
                        : vaccinations.isEmpty
                        ? 'Not recorded'
                        : '$receivedVaccinations/${vaccinations.length}',
                    color: AppColors.green,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Card(
              child: ExpansionTile(
                key: ValueKey('student-medical-checklist-${student.id}'),
                tilePadding: const EdgeInsets.symmetric(horizontal: 18),
                leading: const Icon(
                  Icons.medical_information_outlined,
                  color: AppColors.green,
                  size: 20,
                ),
                title: const Text(
                  'View all conditions',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                children: [
                  _MedicalConditionsChecklist(
                    recorded: student.medicalConditions,
                    api: widget.api,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _SectionCard(
              title: 'Allergies',
              icon: Icons.health_and_safety_outlined,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _AllergyGroup(label: 'Food', items: student.allergies.food),
                  const SizedBox(height: 14),
                  _AllergyGroup(
                    label: 'Medication',
                    items: student.allergies.medication,
                  ),
                  const SizedBox(height: 14),
                  _AllergyGroup(
                    label: 'Environmental',
                    items: student.allergies.environmental,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _SectionCard(
              title: 'Vaccination records',
              icon: Icons.vaccines_outlined,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (loading) const LinearProgressIndicator(),
                  if (catalogueError)
                    const Text(
                      'Could not load the full vaccination checklist. Showing recorded answers.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  if (vaccinations.isEmpty && !loading)
                    const Text(
                      'No vaccination records available.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  for (final vaccination in vaccinations)
                    _VaccinationRow(vaccination: vaccination),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MedicalConditionsChecklist extends StatefulWidget {
  const _MedicalConditionsChecklist({required this.recorded, this.api});

  final List<StudentMedicalCondition> recorded;
  final AdmissionsApiClient? api;

  @override
  State<_MedicalConditionsChecklist> createState() =>
      _MedicalConditionsChecklistState();
}

class _MedicalConditionsChecklistState
    extends State<_MedicalConditionsChecklist> {
  late var _options = widget.api?.getDefaultMedicalConditions();

  @override
  void didUpdateWidget(covariant _MedicalConditionsChecklist oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api) {
      _options = widget.api?.getDefaultMedicalConditions();
    }
  }

  @override
  Widget build(BuildContext context) {
    final recordedIds = widget.recorded
        .map((item) => item.conditionTypeId)
        .whereType<int>()
        .toSet();
    final recordedNames = widget.recorded
        .map((item) => item.name.trim().toLowerCase())
        .toSet();
    return FutureBuilder<List<AdmissionMedicalConditionOption>>(
      future: _options,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting;
        final conditions = [
          ...widget.recorded,
          for (final option in snapshot.data ?? const [])
            if (!recordedIds.contains(option.id) &&
                !recordedNames.contains(option.name.trim().toLowerCase()))
              StudentMedicalCondition(name: option.name, hasCondition: null),
        ];
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (loading) const LinearProgressIndicator(),
              if (snapshot.hasError)
                const Text(
                  'Could not load the full checklist. Showing recorded answers.',
                  style: TextStyle(color: AppColors.muted),
                ),
              if (conditions.isEmpty && !loading)
                const Text(
                  'No medical conditions recorded.',
                  style: TextStyle(color: AppColors.muted),
                ),
              for (final condition in conditions)
                _MedicalConditionRow(condition: condition),
            ],
          ),
        );
      },
    );
  }
}

class _MedicalConditionRow extends StatelessWidget {
  const _MedicalConditionRow({required this.condition});

  final StudentMedicalCondition condition;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (condition.hasCondition) {
      true => ('Yes', AppColors.red),
      false => ('No', AppColors.green),
      null => ('Unanswered', AppColors.muted),
    };
    return _DetailListRow(
      title: condition.name,
      subtitle: condition.notes,
      badge: label,
      badgeColor: color,
    );
  }
}

class _AllergyGroup extends StatelessWidget {
  const _AllergyGroup({required this.label, required this.items});

  final String label;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          const Text('None recorded', style: TextStyle(color: AppColors.muted))
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: items
                .map(
                  (item) => Chip(
                    label: Text(item),
                    avatar: const Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: AppColors.amber,
                    ),
                    side: BorderSide.none,
                    backgroundColor: AppColors.amber.withValues(alpha: 0.1),
                  ),
                )
                .toList(),
          ),
      ],
    );
  }
}

class _VaccinationRow extends StatelessWidget {
  const _VaccinationRow({required this.vaccination});

  final StudentVaccination vaccination;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (vaccination.status) {
      StudentVaccinationStatus.received => ('Received', AppColors.green),
      StudentVaccinationStatus.pending => ('Pending', AppColors.amber),
      StudentVaccinationStatus.notReceived => ('Not received', AppColors.red),
      StudentVaccinationStatus.unanswered => ('Unanswered', AppColors.muted),
    };
    final details = <String>[
      if (vaccination.required) 'Required',
      if (vaccination.receivedOn != null)
        'Received ${_formatDate(vaccination.receivedOn!)}',
      if (vaccination.notes.isNotEmpty) vaccination.notes,
    ].join(' · ');
    return _DetailListRow(
      title: vaccination.name,
      subtitle: details,
      trailing: label,
      color: color,
    );
  }
}

class _AttendanceTab extends StatelessWidget {
  const _AttendanceTab({required this.student, required this.repository});
  final StudentsRepository? repository;

  final EnrolledStudent student;

  @override
  Widget build(BuildContext context) {
    final present = student.attendance
        .where((item) => const {'PRESENT', 'LATE'}.contains(item.status.trim().toUpperCase()))
        .length;
    final absent = student.attendance
        .where((item) => item.status.trim().toUpperCase() == 'ABSENT')
        .length;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _MiniMetric(
                label: 'Attendance rate',
                value: '${student.attendanceRate.toStringAsFixed(1)}%',
                color: AppColors.green,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MiniMetric(
                label: 'Present days shown',
                value: '$present',
                color: AppColors.blue,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MiniMetric(
                label: 'Absent days shown',
                value: '$absent',
                color: AppColors.red,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (repository is StudentAttendanceHistoryRepository) ...[
          StudentAttendanceHistory(
            key: ValueKey(student.id),
            studentId: student.id,
            repository: repository as StudentAttendanceHistoryRepository,
          ),
          const SizedBox(height: 14),
        ],
        _SectionCard(
          title: 'Recent attendance',
          icon: Icons.fact_check_outlined,
          child: Column(
            children: student.attendance
                .map((entry) {
                  final (label, color) = switch (entry.status.trim().toUpperCase()) {
                    'PRESENT' => ('Present', AppColors.green),
                    'LATE' => ('Late', AppColors.amber),
                    'ABSENT' => ('Absent', AppColors.red),
                    _ => (entry.status, AppColors.muted),
                  };
                  return _DetailListRow(
                    title: _formatDate(entry.date),
                    subtitle: entry.note,
                    trailing: label,
                    color: color,
                  );
                })
                .toList(),
          ),
        ),
      ],
    );
  }
}

class _FeesTab extends StatefulWidget {
  const _FeesTab({
    required this.student,
    required this.canRequestReversals,
    required this.term,
    required this.academicYear,
    this.repository,
    this.onPaymentChanged,
  });

  final EnrolledStudent student;
  final String term;
  final String academicYear;
  final StudentsRepository? repository;
  final Future<void> Function()? onPaymentChanged;
  final bool canRequestReversals;

  @override
  State<_FeesTab> createState() => _FeesTabState();
}

class _FeesTabState extends State<_FeesTab> {
  late List<StudentFeeAdjustment> _adjustments;
  final GlobalKey _adjustmentHistoryKey = GlobalKey();
  bool _highlightAdjustmentHistory = false;
  bool _cancellingAdjustment = false;

  EnrolledStudent get student => widget.student;

  @override
  void initState() {
    super.initState();
    _adjustments = [...student.feeAdjustments];
  }

  @override
  void didUpdateWidget(covariant _FeesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.student != student) {
      _adjustments = [...student.feeAdjustments];
    }
  }

  double get _originalFees =>
      student.fees.fold(0, (sum, fee) => sum + fee.amount);

  double get _paid =>
      student.payments.fold(0, (sum, payment) => sum + payment.amount);

  double get _approvedDiscounts => _adjustments
      .where(
        (item) =>
            item.affectsBalance &&
            item.type == StudentFeeAdjustmentType.discount,
      )
      .fold(0, (sum, item) => sum + item.amount.abs());

  double get _approvedSurcharges => _adjustments
      .where(
        (item) =>
            item.affectsBalance &&
            item.type == StudentFeeAdjustmentType.surcharge,
      )
      .fold(0, (sum, item) => sum + item.amount.abs());

  double get _adjustedFees =>
      _originalFees - _approvedDiscounts + _approvedSurcharges;

  double get _balance => _adjustedFees - _paid;

  Future<void> _openAdjustmentForm([StudentFeeAdjustment? existing]) async {
    if (widget.repository == null) {
      _showAdjustmentMessage('Fee adjustments are unavailable from this view.');
      return;
    }
    final adjustment = await showStudentFeeAdjustmentForm(
      context,
      studentId: student.id,
      studentName: student.name,
      termId: student.feeTermId,
      term: widget.term,
      academicYear: widget.academicYear,
      fees: student.fees,
      currentAdjustments: _adjustments,
      repository: widget.repository!,
      initialAdjustment: existing,
    );
    if (adjustment == null || !mounted) return;
    setState(() {
      if (existing == null) {
        _adjustments.insert(0, adjustment);
      } else {
        final index = _adjustments.indexWhere((item) => item.id == existing.id);
        if (index >= 0) _adjustments[index] = adjustment;
      }
    });
    await widget.onPaymentChanged?.call();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(switch (adjustment.status) {
          StudentFeeAdjustmentStatus.draft => 'Fee adjustment draft saved.',
          StudentFeeAdjustmentStatus.pending =>
            'Fee adjustment submitted for approval.',
          StudentFeeAdjustmentStatus.cancelled => 'Adjustment cancelled.',
          _ => 'Fee adjustment applied.',
        }),
        backgroundColor: AppColors.green,
      ),
    );
  }

  Future<void> _openReversalForm(StudentFeeAdjustment original) async {
    if (widget.repository == null) return;
    final reversal = await showStudentFeeAdjustmentForm(
      context,
      studentId: student.id,
      studentName: student.name,
      termId: student.feeTermId,
      term: widget.term,
      academicYear: widget.academicYear,
      fees: student.fees,
      currentAdjustments: _adjustments,
      repository: widget.repository!,
      reversingAdjustment: original,
    );
    if (reversal == null || !mounted) return;
    setState(() {
      final index = _adjustments.indexWhere((item) => item.id == original.id);
      if (index >= 0) {
        _adjustments[index] = original.copyWith(
          status: StudentFeeAdjustmentStatus.reversed,
        );
      }
      _adjustments.insert(0, reversal);
    });
    await widget.onPaymentChanged?.call();
    if (!mounted) return;
    _showAdjustmentMessage('Adjustment reversed with an audit entry.');
  }

  Future<void> _handleAdjustmentAction(
    StudentFeeAdjustment adjustment,
    _StudentAdjustmentAction action,
  ) async {
    if (action == _StudentAdjustmentAction.edit) {
      await _openAdjustmentForm(adjustment);
      return;
    }
    if (action == _StudentAdjustmentAction.cancel) {
      final repository = widget.repository;
      if (repository == null || _cancellingAdjustment) return;
      setState(() => _cancellingAdjustment = true);
      try {
        final reason = await requestAdjustmentCancellation(context);
        if (reason == null || !mounted) return;
        final cancelled = await repository.cancelFeeAdjustment(
          adjustment: adjustment,
          reason: reason,
        );
        if (!mounted) return;
        setState(() {
          final index = _adjustments.indexWhere((item) => item.id == adjustment.id);
          if (index >= 0) _adjustments[index] = cancelled;
        });
        await widget.onPaymentChanged?.call();
        if (!mounted) return;
        _showAdjustmentMessage('Adjustment cancelled.');
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error'), backgroundColor: AppColors.red),
        );
      } finally {
        if (mounted) setState(() => _cancellingAdjustment = false);
      }
      return;
    }
    if (action == _StudentAdjustmentAction.delete) {
      final confirmed = await _confirmAdjustmentAction(
        title: 'Delete adjustment?',
        message: 'This permanently removes the unapproved adjustment.',
        actionLabel: 'Delete',
      );
      if (!confirmed || !mounted) return;
      setState(
        () => _adjustments.removeWhere((item) => item.id == adjustment.id),
      );
      _showAdjustmentMessage('Adjustment deleted.');
      return;
    }
    if (action == _StudentAdjustmentAction.reverse) {
      await _openReversalForm(adjustment);
      return;
    }
    if (action == _StudentAdjustmentAction.duplicate) {
      setState(() {
        _adjustments.insert(
          0,
          adjustment.copyWith(
            id: 'ADJ-${DateTime.now().millisecondsSinceEpoch}',
            status: StudentFeeAdjustmentStatus.draft,
            createdOn: DateTime.now(),
            createdBy: 'Current administrator',
          ),
        );
      });
      _showAdjustmentMessage('A draft copy was created for revision.');
      return;
    }

    final status = switch (action) {
      _StudentAdjustmentAction.submit ||
      _StudentAdjustmentAction.resubmit => StudentFeeAdjustmentStatus.pending,
      _StudentAdjustmentAction.withdraw => StudentFeeAdjustmentStatus.draft,
      _ => adjustment.status,
    };
    setState(() {
      final index = _adjustments.indexWhere((item) => item.id == adjustment.id);
      if (index >= 0) {
        _adjustments[index] = adjustment.copyWith(status: status);
      }
    });
    _showAdjustmentMessage(
      action == _StudentAdjustmentAction.withdraw
          ? 'Adjustment withdrawn to draft.'
          : 'Adjustment submitted for approval.',
    );
  }

  Future<bool> _confirmAdjustmentAction({
    required String title,
    required String message,
    required String actionLabel,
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
                child: Text(actionLabel),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _showAdjustmentMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.green),
    );
  }

  Future<void> _showPendingAdjustments() async {
    setState(() => _highlightAdjustmentHistory = true);
    final target = _adjustmentHistoryKey.currentContext;
    if (target != null) {
      await Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        alignment: .08,
      );
    }
  }

  Future<void> _showFeeBreakdown() async {
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760, maxHeight: 760),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(2),
            child: _FeeStatementCard(
              student: student,
              adjustments: _adjustments,
              onAdjust: () {
                Navigator.pop(context);
                _openAdjustmentForm();
              },
              onPendingTap: () {
                Navigator.pop(context);
                _showPendingAdjustments();
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showFeeDetails(StudentFeeItem fee) => showDialog<void>(
    context: context,
    builder: (context) => _StudentFeeChargeDialog(
      student: student,
      fee: fee,
      term: widget.term,
      onOpenReceipt: widget.repository == null ? null : _openFeeReceipt,
    ),
  );

  Future<void> _showPaymentDetails(StudentPayment payment) async {
    final request = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Payment details'),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: _FeeReceiptSummary(
            payment: payment,
            onOpenReceipt: widget.repository == null ? null : _openFeeReceipt,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (widget.canRequestReversals &&
              widget.repository != null &&
              _canRequestReversal(student, payment))
            OutlinedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Request reversal'),
            ),
        ],
      ),
    );
    if (request == true && mounted) await _requestPaymentReversal(payment);
  }

  Future<void> _requestPaymentReversal(StudentPayment payment) async {
    final repository = widget.repository;
    if (!widget.canRequestReversals ||
        repository == null ||
        !_canRequestReversal(student, payment)) {
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PaymentReversalDialog(
        receiptNumber: payment.receiptNumber.isEmpty
            ? 'Payment ${payment.id}'
            : payment.receiptNumber,
        amount: payment.recordedAmount > 0
            ? payment.recordedAmount
            : payment.amount,
        loadApprovers: repository.getFeeAdjustmentApprovers,
        create: (reason, approverId, submit) =>
            repository.createPaymentReversal(
              paymentId: payment.id,
              reason: reason,
              approverId: approverId,
              submitForApproval: submit,
            ),
      ),
    );
    if (changed == true && mounted) {
      await widget.onPaymentChanged?.call();
      if (mounted) _showAdjustmentMessage('Payment reversal request saved.');
    }
  }

  Future<void> _openFeeReceipt(StudentPayment payment) async {
    final repository = widget.repository!;
    await loadAndOpenDocument(
      () async {
        final bytes = await repository.downloadFeePaymentReceipt(payment.id);
        if (bytes.isEmpty) {
          throw const FeeApiException('The generated receipt is empty.');
        }
        return bytes;
      },
      'application/pdf',
      '${payment.receiptNumber}.pdf',
    );
  }

  @override
  Widget build(BuildContext context) {
    final pending = _adjustments
        .where((item) => item.status == StudentFeeAdjustmentStatus.pending)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 980
                ? 5
                : constraints.maxWidth >= 620
                ? 3
                : 1;
            final width =
                (constraints.maxWidth - ((columns - 1) * 12)) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _FeeMetric(
                  width: width,
                  label: 'Original fees',
                  value: _money(_originalFees),
                  color: AppColors.text,
                ),
                _FeeMetric(
                  width: width,
                  label: 'Net adjustments',
                  value: _signedMoney(_approvedSurcharges - _approvedDiscounts),
                  color: AppColors.purple,
                  pendingCount: pending,
                  onPendingTap: _showPendingAdjustments,
                ),
                _FeeMetric(
                  width: width,
                  label: 'Adjusted fees',
                  value: _money(_adjustedFees),
                  color: AppColors.blue,
                ),
                _FeeMetric(
                  width: width,
                  label: 'Paid',
                  value: _money(_paid),
                  color: AppColors.green,
                ),
                _FeeMetric(
                  width: width,
                  label: 'Balance',
                  value: _projectedMoney(_balance),
                  color: _balance > 0 ? AppColors.red : AppColors.green,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        AnimatedContainer(
          key: _adjustmentHistoryKey,
          duration: const Duration(milliseconds: 250),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: _highlightAdjustmentHistory
                ? [
                    BoxShadow(
                      color: AppColors.amber.withValues(alpha: .35),
                      blurRadius: 18,
                      spreadRadius: 2,
                    ),
                  ]
                : const [],
          ),
          child: _FinancialLedger(
            student: student,
            adjustments: _adjustments,
            pendingCount: pending,
            onViewBreakdown: _showFeeBreakdown,
            onOpenFee: _showFeeDetails,
            onOpenPayment: _showPaymentDetails,
            onRequestPaymentReversal:
                widget.canRequestReversals && widget.repository != null
                ? _requestPaymentReversal
                : null,
            onCreateAdjustment: _openAdjustmentForm,
            onOpenAdjustment: _openAdjustmentForm,
            onAdjustmentAction: _handleAdjustmentAction,
          ),
        ),
      ],
    );
  }
}

class _FeeMetric extends StatelessWidget {
  const _FeeMetric({
    required this.width,
    required this.label,
    required this.value,
    required this.color,
    this.pendingCount = 0,
    this.onPendingTap,
  });

  final double width;
  final String label;
  final String value;
  final Color color;
  final int pendingCount;
  final VoidCallback? onPendingTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label.toUpperCase(),
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .5,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                displayPublicIds(value),
                style: TextStyle(
                  color: color,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (pendingCount > 0) ...[
                const SizedBox(height: 7),
                TextButton.icon(
                  key: const Key('pending-adjustments-summary'),
                  onPressed: onPendingTap,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.amber,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.schedule_rounded, size: 15),
                  label: Text(
                    'Pending: $pendingCount ${pendingCount == 1 ? 'adjustment' : 'adjustments'}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FeeStatementCard extends StatelessWidget {
  const _FeeStatementCard({
    required this.student,
    required this.adjustments,
    required this.onAdjust,
    required this.onPendingTap,
  });

  final EnrolledStudent student;
  final List<StudentFeeAdjustment> adjustments;
  final VoidCallback onAdjust;
  final VoidCallback onPendingTap;

  List<StudentFeeAdjustment> get _approvedAdjustments =>
      adjustments.where((item) => item.affectsBalance).toList(growable: false);

  int _pendingFor(String feeName) => adjustments
      .where(
        (item) =>
            item.status == StudentFeeAdjustmentStatus.pending &&
            item.feeName == feeName,
      )
      .length;

  double get _originalTotal =>
      student.fees.fold(0, (sum, fee) => sum + fee.amount);

  double get _netAdjustment =>
      _approvedAdjustments.fold(0, (sum, item) => sum + item.signedAmount);

  double get _totalFees => _originalTotal + _netAdjustment;

  double get _paid =>
      student.payments.fold(0, (sum, payment) => sum + payment.amount);

  double get _balance => _totalFees - _paid;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                const Icon(
                  Icons.receipt_long_outlined,
                  size: 20,
                  color: AppColors.green,
                ),
                const SizedBox(width: 9),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Fee statement',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Original fee items and approved adjustments for this term.',
                        style: TextStyle(color: AppColors.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  key: const Key('create-fee-adjustment-from-breakdown'),
                  onPressed: onAdjust,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Create adjustment'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _StatementSectionLabel('Original fee items'),
                const SizedBox(height: 6),
                ...student.fees.map((fee) {
                  final pendingCount = _pendingFor(fee.name);
                  return _StatementLine(
                    title: fee.name,
                    amount: _money(fee.amount),
                    pendingCount: pendingCount,
                    onPendingTap: onPendingTap,
                  );
                }),
                const SizedBox(height: 18),
                const _StatementSectionLabel('Approved adjustments'),
                const SizedBox(height: 6),
                if (_approvedAdjustments.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'No approved adjustments.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  )
                else
                  ..._approvedAdjustments.map(
                    (item) => _StatementLine(
                      title:
                          '${item.type == StudentFeeAdjustmentType.discount ? 'Discount' : 'Surcharge'} · ${item.feeName}',
                      subtitle: item.description,
                      amount: _statementAdjustmentMoney(item),
                      amountColor:
                          item.type == StudentFeeAdjustmentType.discount
                          ? AppColors.green
                          : AppColors.red,
                      adjustment: true,
                    ),
                  ),
                const Divider(height: 34),
                _StatementTotalLine(
                  label: 'Original fees',
                  value: _money(_originalTotal),
                ),
                _StatementTotalLine(
                  label: 'Net adjustments',
                  value: _statementSignedMoney(_netAdjustment),
                  valueColor: _netAdjustment <= 0
                      ? AppColors.green
                      : AppColors.red,
                ),
                _StatementTotalLine(
                  label: 'Total fees',
                  value: _money(_totalFees),
                  emphasized: true,
                ),
                const Divider(height: 24),
                _StatementTotalLine(
                  label: 'Amount paid',
                  value: _money(_paid),
                  valueColor: AppColors.green,
                ),
                _StatementTotalLine(
                  label: 'Balance due',
                  value: _projectedMoney(_balance),
                  valueColor: _balance > 0 ? AppColors.red : AppColors.green,
                  emphasized: true,
                ),
                if (_balance < 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        'Payments exceed adjusted fees by ${_money(_balance)}.',
                        style: const TextStyle(
                          color: AppColors.green,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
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

class _StatementSectionLabel extends StatelessWidget {
  const _StatementSectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      style: const TextStyle(
        color: AppColors.muted,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: .6,
      ),
    );
  }
}

class _StatementLine extends StatelessWidget {
  const _StatementLine({
    required this.title,
    required this.amount,
    this.subtitle,
    this.amountColor = AppColors.text,
    this.adjustment = false,
    this.pendingCount = 0,
    this.onPendingTap,
  });

  final String title;
  final String amount;
  final String? subtitle;
  final Color amountColor;
  final bool adjustment;
  final int pendingCount;
  final VoidCallback? onPendingTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(adjustment ? 14 : 0, 11, 0, 11),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (adjustment) ...[
            Container(
              width: 3,
              height: subtitle == null ? 20 : 36,
              decoration: BoxDecoration(
                color: amountColor,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 11),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ],
                if (pendingCount > 0) ...[
                  const SizedBox(height: 3),
                  InkWell(
                    key: Key('pending-fee-$title'),
                    onTap: onPendingTap,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '$pendingCount pending ${pendingCount == 1 ? 'adjustment' : 'adjustments'}',
                        style: const TextStyle(
                          color: AppColors.amber,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          Text(
            amount,
            style: TextStyle(color: amountColor, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _StatementTotalLine extends StatelessWidget {
  const _StatementTotalLine({
    required this.label,
    required this.value,
    this.valueColor = AppColors.text,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final Color valueColor;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              emphasized ? label.toUpperCase() : label,
              style: TextStyle(
                fontSize: emphasized ? 15 : 14,
                fontWeight: emphasized ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          Text(
            displayPublicIds(value),
            style: TextStyle(
              color: valueColor,
              fontSize: emphasized ? 17 : 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

enum _StudentAdjustmentAction {
  edit,
  cancel,
  delete,
  submit,
  withdraw,
  resubmit,
  reverse,
  duplicate,
}

class _LedgerAdjustmentMenu extends StatelessWidget {
  const _LedgerAdjustmentMenu({
    required this.adjustment,
    required this.onSelected,
  });

  final StudentFeeAdjustment adjustment;
  final ValueChanged<_StudentAdjustmentAction> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_StudentAdjustmentAction>(
    key: Key('adjustment-menu-${adjustment.id}'),
    tooltip: 'Adjustment actions',
    padding: EdgeInsets.zero,
    onSelected: onSelected,
    itemBuilder: (context) => [
      for (final action in const [
        _StudentAdjustmentAction.edit,
        _StudentAdjustmentAction.cancel,
      ])
        PopupMenuItem(
          value: action,
          child: Text(_studentAdjustmentActionLabel(action)),
        ),
    ],
  );
}

class _StudentFeeChargeDialog extends StatelessWidget {
  const _StudentFeeChargeDialog({
    required this.student,
    required this.fee,
    required this.term,
    required this.onOpenReceipt,
  });

  final EnrolledStudent student;
  final StudentFeeItem fee;
  final String term;
  final Future<void> Function(StudentPayment)? onOpenReceipt;

  @override
  Widget build(BuildContext context) {
    final linkedPayments = student.payments
        .where((payment) => payment.allocations.any((line) => line.assessmentId == fee.id))
        .toList(growable: false);
    return AlertDialog(
      title: Text(fee.name),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${student.name} · $term', style: const TextStyle(color: AppColors.muted)),
            if (fee.category.isNotEmpty || fee.dueDate != null) ...[
              const SizedBox(height: 6),
              Text([
                if (fee.category.isNotEmpty) fee.category,
                if (fee.dueDate != null) 'Due ${_formatDate(fee.dueDate!)}',
              ].join(' · ')),
            ],
            if (fee.description.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(fee.description),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                _FeeMetric(width: 148, label: 'Original charge', value: _money(fee.amount), color: AppColors.text),
                _FeeMetric(width: 148, label: 'Applied payments', value: _money(fee.paid), color: AppColors.green),
              ],
            ),
            const SizedBox(height: 20),
            const Text('Linked payments and receipts', style: TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            if (linkedPayments.isEmpty)
              const Text('No payments are linked to this fee.'),
            for (final payment in linkedPayments) ...[
              const Divider(height: 16),
              _FeeReceiptSummary(
                payment: payment,
                allocations: payment.allocations.where((line) => line.assessmentId == fee.id),
                onOpenReceipt: onOpenReceipt,
              ),
            ],
            if (student.payments.any((payment) => payment.allocations.isEmpty)) ...[
              const SizedBox(height: 12),
              const Text(
                'Payments without a fee allocation are listed in Financial activity.',
                style: TextStyle(color: AppColors.muted),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      ],
    );
  }
}

class _FeeReceiptSummary extends StatefulWidget {
  const _FeeReceiptSummary({
    required this.payment,
    this.allocations,
    required this.onOpenReceipt,
  });

  final StudentPayment payment;
  final Iterable<FeePaymentAllocation>? allocations;
  final Future<void> Function(StudentPayment)? onOpenReceipt;

  @override
  State<_FeeReceiptSummary> createState() => _FeeReceiptSummaryState();
}

class _FeeReceiptSummaryState extends State<_FeeReceiptSummary> {
  bool _opening = false;
  String? _error;

  Future<void> _openReceipt() async {
    if (_opening || widget.onOpenReceipt == null) return;
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      await widget.onOpenReceipt!(widget.payment);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is FeeApiException
              ? error.message
              : 'Could not open the receipt preview. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final payment = widget.payment;
    final lines = widget.allocations;
    final recorded = lines == null
        ? (payment.recordedAmount > 0 ? payment.recordedAmount : payment.amount)
        : lines.fold(0.0, (sum, line) => sum + line.amount);
    final applied = lines == null
        ? payment.amount
        : lines.fold(0.0, (sum, line) => sum + line.appliedAmount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          payment.receiptNumber.isEmpty ? 'Payment ${payment.id}' : payment.receiptNumber,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          '${_formatDate(payment.date)} · ${payment.method} · ${_paymentStatusLabel(payment.status)}',
          style: const TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 4),
        Text(lines == null
            ? '${_money(recorded)} recorded'
            : '${_money(recorded)} allocated to this fee'),
        if (applied != recorded) Text('${_money(applied)} applied'),
        if (lines == null && payment.receivedBy.isNotEmpty)
          Text('Received by ${payment.receivedBy}'),
        if (lines == null && payment.overpaymentAmount > 0)
          Text('${_money(payment.overpaymentAmount)} overpayment credit'),
        if (lines == null && payment.overpaymentReason.isNotEmpty)
          Text(payment.overpaymentReason),
        if (lines == null && payment.statusReason.isNotEmpty)
          Text(payment.statusReason),
        if (payment.hasOfficialReceipt && widget.onOpenReceipt != null) ...[
          TextButton.icon(
            onPressed: _opening ? null : _openReceipt,
            icon: _opening
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.open_in_new_rounded),
            label: Text(_opening ? 'Opening receipt...' : 'View receipt'),
          ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ],
    );
  }
}

enum _FinancialSortColumn { date, type, activity, reference, status, amount }

class _FinancialActivityEntry {
  const _FinancialActivityEntry({
    required this.date,
    required this.type,
    required this.activity,
    required this.reference,
    required this.status,
    required this.amount,
    required this.description,
    this.adjustment,
    this.fee,
    this.payment,
    this.onRequestReversal,
  });

  final DateTime? date;
  final String type;
  final String activity;
  final String reference;
  final String status;

  /// Positive values increase the balance; negative values reduce it.
  final double amount;
  final String description;
  final StudentFeeAdjustment? adjustment;
  final StudentFeeItem? fee;
  final StudentPayment? payment;
  final VoidCallback? onRequestReversal;
}

bool _canRequestReversal(EnrolledStudent student, StudentPayment payment) =>
    payment.isEligibleForReversal &&
    !student.paymentReversals.any(
      (reversal) => reversal.paymentId == payment.id && reversal.isActive,
    );

class _FinancialLedger extends StatefulWidget {
  const _FinancialLedger({
    required this.student,
    required this.adjustments,
    required this.pendingCount,
    required this.onViewBreakdown,
    required this.onOpenFee,
    required this.onOpenPayment,
    this.onRequestPaymentReversal,
    required this.onCreateAdjustment,
    required this.onOpenAdjustment,
    required this.onAdjustmentAction,
  });

  final EnrolledStudent student;
  final List<StudentFeeAdjustment> adjustments;
  final int pendingCount;
  final VoidCallback onViewBreakdown;
  final ValueChanged<StudentFeeItem> onOpenFee;
  final ValueChanged<StudentPayment> onOpenPayment;
  final ValueChanged<StudentPayment>? onRequestPaymentReversal;
  final VoidCallback onCreateAdjustment;
  final ValueChanged<StudentFeeAdjustment> onOpenAdjustment;
  final void Function(StudentFeeAdjustment, _StudentAdjustmentAction)
  onAdjustmentAction;

  @override
  State<_FinancialLedger> createState() => _FinancialLedgerState();
}

class _FinancialLedgerState extends State<_FinancialLedger> {
  _FinancialSortColumn _sortColumn = _FinancialSortColumn.date;
  bool _ascending = false;
  String _typeFilter = 'All types';
  String _statusFilter = 'All statuses';
  String? _expandedReference;

  List<_FinancialActivityEntry> get _entries {
    final entries = <_FinancialActivityEntry>[
      ...widget.student.fees.map(
        (fee) => _FinancialActivityEntry(
          date: null,
          type: 'Charge',
          activity: fee.name,
          reference: fee.id > 0 ? 'FEE-${fee.id}' : 'Term fee',
          status: 'Active',
          amount: fee.amount,
          description: fee.description,
          fee: fee,
        ),
      ),
      ...widget.adjustments.map((item) {
        final discount = item.type == StudentFeeAdjustmentType.discount;
        return _FinancialActivityEntry(
          date: item.createdOn,
          type: discount ? 'Discount' : 'Surcharge',
          activity: item.description,
          reference: item.displayReference,
          status: _adjustmentStatusLabel(item.status),
          amount: discount ? -item.amount.abs() : item.amount.abs(),
          description: [
            '${item.feeName} ${discount ? 'discount' : 'surcharge'}',
            if (item.createdBy.isNotEmpty) 'Requested by ${item.createdBy}',
            if (item.assignedApproverName.isNotEmpty)
              'Approver ${item.assignedApproverName}',
          ].join(' · '),
          adjustment: item,
        );
      }),
      ...widget.student.payments.map(
        (payment) => _FinancialActivityEntry(
          date: payment.date,
          type: 'Payment',
          payment: payment,
          onRequestReversal:
              widget.onRequestPaymentReversal != null &&
                  _canRequestReversal(widget.student, payment)
              ? () => widget.onRequestPaymentReversal!(payment)
              : null,
          activity: '${payment.method} payment',
          reference: payment.receiptNumber.isEmpty
              ? 'Payment ${payment.id}'
              : payment.receiptNumber,
          status: _paymentStatusLabel(payment.status),
          amount: -(payment.recordedAmount > 0
              ? payment.recordedAmount
              : payment.amount),
          description: [
            if (payment.receivedBy.isNotEmpty)
              'Received by ${payment.receivedBy}',
            if (payment.overpaymentAmount > 0)
              '${_money(payment.overpaymentAmount)} overpayment credit',
            if (payment.overpaymentReason.isNotEmpty) payment.overpaymentReason,
            if (payment.statusReason.isNotEmpty) payment.statusReason,
          ].join(' · '),
        ),
      ),
      ...widget.student.paymentReversals.map(
        (reversal) => _FinancialActivityEntry(
          date: reversal.decidedAt ?? reversal.createdAt,
          type: 'Reversal',
          activity: 'Payment reversal',
          reference: reversal.reversalReference.isNotEmpty
              ? reversal.reversalReference
              : reversal.paymentReference,
          status: _reversalStatusLabel(reversal.status),
          amount: reversal.amount.abs(),
          description: [
            if (reversal.receiptNumber.isNotEmpty)
              'Receipt ${reversal.receiptNumber}'
            else if (reversal.paymentReference.isNotEmpty)
              'Payment reference ${reversal.paymentReference}',
            if (reversal.reason.isNotEmpty) reversal.reason,
            if (reversal.requesterName.isNotEmpty)
              'Requested by ${reversal.requesterName}',
            if (reversal.decidedByName.isNotEmpty)
              'Decided by ${reversal.decidedByName}'
            else if (reversal.approverName.isNotEmpty)
              'Approver ${reversal.approverName}',
            if (reversal.decisionReason.isNotEmpty &&
                reversal.decisionReason.toLowerCase() != 'approved')
              reversal.decisionReason,
          ].join(' · '),
        ),
      ),
    ];

    final reversalPaymentIds = widget.student.paymentReversals
        .map((item) => item.paymentId)
        .toSet();
    for (final payment in widget.student.payments) {
      if (payment.refundedAmount <= 0 ||
          reversalPaymentIds.contains(payment.id)) {
        continue;
      }
      entries.add(
        _FinancialActivityEntry(
          date: payment.date,
          type: 'Reversal',
          activity: 'Payment reversal',
          reference: payment.receiptNumber,
          status: 'Reversed',
          amount: payment.refundedAmount.abs(),
          description: payment.statusReason,
        ),
      );
    }
    return entries;
  }

  List<_FinancialActivityEntry> get _visibleEntries {
    final result = _entries.where((entry) {
      final matchesType =
          _typeFilter == 'All types' || entry.type == _typeFilter;
      final matchesStatus =
          _statusFilter == 'All statuses' || entry.status == _statusFilter;
      return matchesType && matchesStatus;
    }).toList();
    result.sort((a, b) {
      final comparison = switch (_sortColumn) {
        _FinancialSortColumn.date => _compareDates(a.date, b.date),
        _FinancialSortColumn.type => _compareText(a.type, b.type),
        _FinancialSortColumn.activity => _compareText(a.activity, b.activity),
        _FinancialSortColumn.reference => _compareText(
          a.reference,
          b.reference,
        ),
        _FinancialSortColumn.status => _compareText(a.status, b.status),
        _FinancialSortColumn.amount => a.amount.abs().compareTo(b.amount.abs()),
      };
      return _ascending ? comparison : -comparison;
    });
    return result;
  }

  int _compareDates(DateTime? a, DateTime? b) {
    if (a == null && b == null) return 0;
    if (a == null) return -1;
    if (b == null) return 1;
    return a.compareTo(b);
  }

  int _compareText(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  List<String> get _types {
    final values = {
      if (_typeFilter != 'All types') _typeFilter,
      ..._entries.map((entry) => entry.type),
    }.toList()..sort();
    return ['All types', ...values];
  }

  List<String> get _statuses {
    final values = {
      if (_statusFilter != 'All statuses') _statusFilter,
      ..._entries.map((entry) => entry.status),
    }.toList()..sort();
    return ['All statuses', ...values];
  }

  void _sortBy(_FinancialSortColumn column) {
    setState(() {
      if (_sortColumn == column) {
        _ascending = !_ascending;
      } else {
        _sortColumn = column;
        _ascending = column != _FinancialSortColumn.date;
      }
    });
  }

  void _toggleExpanded(_FinancialActivityEntry entry) {
    if (entry.fee case final fee?) {
      widget.onOpenFee(fee);
      return;
    }
    if (entry.payment case final payment?) {
      widget.onOpenPayment(payment);
      return;
    }
    final adjustment = entry.adjustment;
    if (adjustment != null &&
        (adjustment.status == StudentFeeAdjustmentStatus.draft ||
            adjustment.status == StudentFeeAdjustmentStatus.pending)) {
      widget.onOpenAdjustment(adjustment);
      return;
    }
    setState(() {
      _expandedReference = _expandedReference == entry.reference
          ? null
          : entry.reference;
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = _visibleEntries;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final heading = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 9,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Icon(
                          Icons.account_balance_wallet_outlined,
                          size: 20,
                          color: AppColors.green,
                        ),
                        const Text(
                          'Financial activity',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (widget.pendingCount > 0)
                          _SmallPill(
                            label:
                                '${widget.pendingCount} pending ${widget.pendingCount == 1 ? 'adjustment' : 'adjustments'}',
                            color: AppColors.amber,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'All charges, adjustments, payments and reversals in one place.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                  ],
                );
                final actions = Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('view-fee-breakdown'),
                      onPressed: widget.onViewBreakdown,
                      icon: const Icon(Icons.receipt_long_outlined, size: 17),
                      label: const Text('Fee breakdown'),
                    ),
                    FilledButton.icon(
                      key: const Key('create-fee-adjustment'),
                      onPressed: widget.onCreateAdjustment,
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('Create adjustment'),
                    ),
                  ],
                );
                if (constraints.maxWidth < 690) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [heading, const SizedBox(height: 14), actions],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: 16),
                    actions,
                  ],
                );
              },
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _FinancialFilter(
                  key: const Key('financial-type-filter'),
                  icon: Icons.filter_list_rounded,
                  value: _typeFilter,
                  values: _types,
                  onChanged: (value) => setState(() => _typeFilter = value),
                ),
                _FinancialFilter(
                  key: const Key('financial-status-filter'),
                  icon: Icons.check_circle_outline_rounded,
                  value: _statusFilter,
                  values: _statuses,
                  onChanged: (value) => setState(() => _statusFilter = value),
                ),
                if (_typeFilter != 'All types' ||
                    _statusFilter != 'All statuses')
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _typeFilter = 'All types';
                      _statusFilter = 'All statuses';
                    }),
                    icon: const Icon(Icons.close_rounded, size: 17),
                    label: const Text('Clear'),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (entries.isEmpty)
            const _EmptyFeeState(
              title: 'No matching activity',
              description: 'Change or clear the filters to see more records.',
            )
          else
            LayoutBuilder(
              builder: (context, constraints) => constraints.maxWidth >= 920
                  ? _FinancialActivityTable(
                      entries: entries,
                      sortColumn: _sortColumn,
                      ascending: _ascending,
                      expandedReference: _expandedReference,
                      onSort: _sortBy,
                      onOpen: _toggleExpanded,
                      onAdjustmentAction: widget.onAdjustmentAction,
                    )
                  : _FinancialActivityList(
                      entries: entries,
                      sortColumn: _sortColumn,
                      ascending: _ascending,
                      expandedReference: _expandedReference,
                      onSort: _sortBy,
                      onOpen: _toggleExpanded,
                      onAdjustmentAction: widget.onAdjustmentAction,
                    ),
            ),
        ],
      ),
    );
  }
}

class _FinancialFilter extends StatelessWidget {
  const _FinancialFilter({
    super.key,
    required this.icon,
    required this.value,
    required this.values,
    required this.onChanged,
  });

  final IconData icon;
  final String value;
  final List<String> values;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          borderRadius: BorderRadius.circular(12),
          icon: const Icon(Icons.expand_more_rounded, size: 18),
          items: values
              .map(
                (item) => DropdownMenuItem(
                  value: item,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 16, color: AppColors.muted),
                      const SizedBox(width: 8),
                      Text(item),
                    ],
                  ),
                ),
              )
              .toList(),
          onChanged: (value) {
            if (value != null) onChanged(value);
          },
        ),
      ),
    );
  }
}

class _FinancialActivityTable extends StatelessWidget {
  const _FinancialActivityTable({
    required this.entries,
    required this.sortColumn,
    required this.ascending,
    required this.expandedReference,
    required this.onSort,
    required this.onOpen,
    required this.onAdjustmentAction,
  });

  final List<_FinancialActivityEntry> entries;
  final _FinancialSortColumn sortColumn;
  final bool ascending;
  final String? expandedReference;
  final ValueChanged<_FinancialSortColumn> onSort;
  final ValueChanged<_FinancialActivityEntry> onOpen;
  final void Function(StudentFeeAdjustment, _StudentAdjustmentAction)
  onAdjustmentAction;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          color: AppColors.background,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          child: Row(
            children: [
              _SortableLedgerHeader(
                width: 104,
                label: 'Date',
                column: _FinancialSortColumn.date,
                activeColumn: sortColumn,
                ascending: ascending,
                onSort: onSort,
              ),
              _SortableLedgerHeader(
                width: 112,
                label: 'Type',
                column: _FinancialSortColumn.type,
                activeColumn: sortColumn,
                ascending: ascending,
                onSort: onSort,
              ),
              Expanded(
                flex: 3,
                child: _SortableLedgerHeader(
                  label: 'Activity',
                  column: _FinancialSortColumn.activity,
                  activeColumn: sortColumn,
                  ascending: ascending,
                  onSort: onSort,
                ),
              ),
              Expanded(
                flex: 2,
                child: _SortableLedgerHeader(
                  label: 'Reference',
                  column: _FinancialSortColumn.reference,
                  activeColumn: sortColumn,
                  ascending: ascending,
                  onSort: onSort,
                ),
              ),
              _SortableLedgerHeader(
                width: 112,
                label: 'Status',
                column: _FinancialSortColumn.status,
                activeColumn: sortColumn,
                ascending: ascending,
                onSort: onSort,
              ),
              _SortableLedgerHeader(
                width: 124,
                label: 'Amount',
                column: _FinancialSortColumn.amount,
                activeColumn: sortColumn,
                ascending: ascending,
                alignment: Alignment.centerRight,
                onSort: onSort,
              ),
              const SizedBox(width: 34),
            ],
          ),
        ),
        ...entries.map(
          (entry) => _FinancialActivityTableRow(
            entry: entry,
            expanded: expandedReference == entry.reference,
            onOpen: () => onOpen(entry),
            onAdjustmentAction: onAdjustmentAction,
          ),
        ),
      ],
    );
  }
}

class _SortableLedgerHeader extends StatelessWidget {
  const _SortableLedgerHeader({
    this.width,
    required this.label,
    required this.column,
    required this.activeColumn,
    required this.ascending,
    required this.onSort,
    this.alignment = Alignment.centerLeft,
  });

  final double? width;
  final String label;
  final _FinancialSortColumn column;
  final _FinancialSortColumn activeColumn;
  final bool ascending;
  final ValueChanged<_FinancialSortColumn> onSort;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final active = column == activeColumn;
    final child = InkWell(
      key: Key('financial-sort-${column.name}'),
      onTap: () => onSort(column),
      borderRadius: BorderRadius.circular(7),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Align(
          alignment: alignment,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label.toUpperCase(),
                style: TextStyle(
                  color: active ? AppColors.green : AppColors.muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .5,
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                active
                    ? (ascending
                          ? Icons.arrow_upward_rounded
                          : Icons.arrow_downward_rounded)
                    : Icons.unfold_more_rounded,
                size: 13,
                color: active ? AppColors.green : AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
    return width == null ? child : SizedBox(width: width, child: child);
  }
}

class _FinancialActivityTableRow extends StatelessWidget {
  const _FinancialActivityTableRow({
    required this.entry,
    required this.expanded,
    required this.onOpen,
    required this.onAdjustmentAction,
  });

  final _FinancialActivityEntry entry;
  final bool expanded;
  final VoidCallback onOpen;
  final void Function(StudentFeeAdjustment, _StudentAdjustmentAction)
  onAdjustmentAction;

  @override
  Widget build(BuildContext context) {
    final adjustment = entry.adjustment;
    return Column(
      children: [
        InkWell(
          key: adjustment == null
              ? Key('financial-row-${entry.reference}')
              : Key('adjustment-row-${adjustment.id}'),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                SizedBox(
                  width: 104,
                  child: Text(
                    entry.date == null
                        ? 'Term start'
                        : _formatDate(entry.date!),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                SizedBox(
                  width: 112,
                  child: _ActivityTypePill(type: entry.type),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    entry.activity,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    displayPublicIds(entry.reference),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ),
                SizedBox(
                  width: 112,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _SmallPill(
                      label: entry.status,
                      color: adjustment == null
                          ? _financialStatusColor(entry.status)
                          : _adjustmentStatusColor(adjustment.status),
                    ),
                  ),
                ),
                SizedBox(
                  width: 124,
                  child: Text(
                    _financialAmount(entry.amount),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: entry.amount > 0 ? AppColors.red : AppColors.green,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                SizedBox(
                  width: 34,
                  child: entry.onRequestReversal != null
                      ? PaymentReversalMenu(
                          key: Key(
                            'student-payment-reversal-${entry.payment!.id}',
                          ),
                          onRequest: entry.onRequestReversal!,
                        )
                      : adjustment != null &&
                            (adjustment.status ==
                                    StudentFeeAdjustmentStatus.draft ||
                                adjustment.status ==
                                    StudentFeeAdjustmentStatus.pending)
                      ? _LedgerAdjustmentMenu(
                          adjustment: adjustment,
                          onSelected: (action) =>
                              onAdjustmentAction(adjustment, action),
                        )
                      : Icon(
                          entry.fee != null || entry.payment != null
                              ? Icons.chevron_right_rounded
                              : expanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: AppColors.muted,
                        ),
                ),
              ],
            ),
          ),
        ),
        if (expanded) _FinancialActivityDescription(entry: entry),
        const Divider(height: 1),
      ],
    );
  }
}

class _FinancialActivityList extends StatelessWidget {
  const _FinancialActivityList({
    required this.entries,
    required this.sortColumn,
    required this.ascending,
    required this.expandedReference,
    required this.onSort,
    required this.onOpen,
    required this.onAdjustmentAction,
  });

  final List<_FinancialActivityEntry> entries;
  final _FinancialSortColumn sortColumn;
  final bool ascending;
  final String? expandedReference;
  final ValueChanged<_FinancialSortColumn> onSort;
  final ValueChanged<_FinancialActivityEntry> onOpen;
  final void Function(StudentFeeAdjustment, _StudentAdjustmentAction)
  onAdjustmentAction;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
          child: Row(
            children: [
              const Text(
                'Sort by',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              const SizedBox(width: 8),
              DropdownButtonHideUnderline(
                child: DropdownButton<_FinancialSortColumn>(
                  key: const Key('financial-mobile-sort'),
                  value: sortColumn,
                  items: _FinancialSortColumn.values
                      .map(
                        (column) => DropdownMenuItem(
                          value: column,
                          child: Text(_financialSortLabel(column)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) onSort(value);
                  },
                ),
              ),
              IconButton(
                tooltip: ascending ? 'Ascending' : 'Descending',
                onPressed: () => onSort(sortColumn),
                icon: Icon(
                  ascending
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  size: 18,
                ),
              ),
            ],
          ),
        ),
        ...entries.map((entry) {
          final adjustment = entry.adjustment;
          return Column(
            children: [
              InkWell(
                key: adjustment == null
                    ? Key('financial-row-${entry.reference}')
                    : Key('adjustment-row-${adjustment.id}'),
                onTap: () => onOpen(entry),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ActivityTypeIcon(type: entry.type),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    entry.activity,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                Text(
                                  _financialAmount(entry.amount),
                                  style: TextStyle(
                                    color: entry.amount > 0
                                        ? AppColors.red
                                        : AppColors.green,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              displayPublicIds(
                                '${entry.date == null ? 'Term start' : _formatDate(entry.date!)} · ${entry.reference}',
                              ),
                              style: const TextStyle(
                                color: AppColors.muted,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 7),
                            Wrap(
                              spacing: 7,
                              runSpacing: 5,
                              children: [
                                _ActivityTypePill(type: entry.type),
                                _SmallPill(
                                  label: entry.status,
                                  color: adjustment == null
                                      ? _financialStatusColor(entry.status)
                                      : _adjustmentStatusColor(
                                          adjustment.status,
                                        ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (entry.onRequestReversal != null)
                        PaymentReversalMenu(
                          key: Key(
                            'student-payment-reversal-${entry.payment!.id}',
                          ),
                          onRequest: entry.onRequestReversal!,
                        )
                      else if (adjustment != null &&
                          (adjustment.status ==
                                  StudentFeeAdjustmentStatus.draft ||
                              adjustment.status ==
                                  StudentFeeAdjustmentStatus.pending))
                        _LedgerAdjustmentMenu(
                          adjustment: adjustment,
                          onSelected: (action) =>
                              onAdjustmentAction(adjustment, action),
                        )
                      else
                        Icon(
                          expandedReference == entry.reference
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: AppColors.muted,
                        ),
                    ],
                  ),
                ),
              ),
              if (expandedReference == entry.reference)
                _FinancialActivityDescription(entry: entry),
              const Divider(height: 1),
            ],
          );
        }),
      ],
    );
  }
}

class _FinancialActivityDescription extends StatelessWidget {
  const _FinancialActivityDescription({required this.entry});

  final _FinancialActivityEntry entry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppColors.background,
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
      child: Text(
        entry.description.isEmpty
            ? 'No additional information for this activity.'
            : entry.description,
        style: const TextStyle(
          color: AppColors.muted,
          fontSize: 12,
          height: 1.45,
        ),
      ),
    );
  }
}

class _ActivityTypePill extends StatelessWidget {
  const _ActivityTypePill({required this.type});

  final String type;

  @override
  Widget build(BuildContext context) {
    final color = _financialTypeColor(type);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        type,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _ActivityTypeIcon extends StatelessWidget {
  const _ActivityTypeIcon({required this.type});

  final String type;

  @override
  Widget build(BuildContext context) {
    final color = _financialTypeColor(type);
    final icon = switch (type) {
      'Payment' => Icons.payments_outlined,
      'Reversal' => Icons.undo_rounded,
      'Discount' => Icons.remove_rounded,
      'Surcharge' => Icons.add_rounded,
      _ => Icons.receipt_long_outlined,
    };
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: color, size: 19),
    );
  }
}

Color _financialTypeColor(String type) => switch (type) {
  'Payment' || 'Discount' => AppColors.green,
  'Reversal' => AppColors.purple,
  'Surcharge' || 'Charge' => AppColors.red,
  _ => AppColors.blue,
};

Color _financialStatusColor(String status) {
  final normalized = status.toLowerCase();
  if (normalized.contains('pending') || normalized.contains('draft')) {
    return AppColors.amber;
  }
  if (normalized.contains('reversed') ||
      normalized.contains('rejected') ||
      normalized.contains('cancelled')) {
    return AppColors.red;
  }
  return AppColors.green;
}

String _financialAmount(double amount) =>
    '${amount > 0 ? '+' : '−'} ${_money(amount.abs())}';

String _financialSortLabel(_FinancialSortColumn column) => switch (column) {
  _FinancialSortColumn.date => 'Date',
  _FinancialSortColumn.type => 'Type',
  _FinancialSortColumn.activity => 'Activity',
  _FinancialSortColumn.reference => 'Reference',
  _FinancialSortColumn.status => 'Status',
  _FinancialSortColumn.amount => 'Amount',
};

// Kept temporarily while older fee-screen golden fixtures are retired.
// ignore: unused_element
class _LegacyFinancialLedger extends StatelessWidget {
  const _LegacyFinancialLedger({
    required this.student,
    required this.adjustments,
  });

  final EnrolledStudent student;
  final List<StudentFeeAdjustment> adjustments;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ...student.fees.map(
          (fee) => _LedgerRow(
            title: fee.name,
            subtitle: 'Term fee assigned',
            type: 'Charge',
            debit: fee.amount,
          ),
        ),
        ...adjustments.map(
          (item) => _LedgerRow(
            title: item.description,
            subtitle:
                '${item.feeName} · ${_formatDate(item.createdOn)} · ${_adjustmentStatusLabel(item.status)}',
            type: item.type == StudentFeeAdjustmentType.discount
                ? 'Discount'
                : 'Surcharge',
            debit: item.type == StudentFeeAdjustmentType.surcharge
                ? item.amount
                : null,
            credit: item.type == StudentFeeAdjustmentType.discount
                ? item.amount
                : null,
            muted: !item.affectsBalance,
          ),
        ),
        ...student.payments.expand(
          (payment) => [
            _LedgerRow(
              title: '${payment.method} payment',
              subtitle:
                  '${_formatDate(payment.date)} · ${payment.receiptNumber} · ${_paymentStatusLabel(payment.status)}',
              type: 'Payment',
              credit: payment.recordedAmount > 0
                  ? payment.recordedAmount
                  : payment.amount,
              muted: payment.isPending,
            ),
            if (payment.refundedAmount > 0)
              _LedgerRow(
                title: 'Payment reversal',
                subtitle: payment.statusReason.isEmpty
                    ? payment.receiptNumber
                    : '${payment.receiptNumber} · ${payment.statusReason}',
                type: 'Reversal',
                debit: payment.refundedAmount,
              ),
          ],
        ),
      ],
    );
  }
}

// Kept temporarily while older fee-screen golden fixtures are retired.
// ignore: unused_element
class _StudentPaymentHistory extends StatelessWidget {
  const _StudentPaymentHistory({
    required this.payments,
    required this.reversals,
  });

  final List<StudentPayment> payments;
  final List<StudentPaymentReversal> reversals;

  @override
  Widget build(BuildContext context) {
    if (payments.isEmpty && reversals.isEmpty) {
      return const _EmptyFeeState(
        title: 'No payments recorded',
        description:
            'Payments and any reversal requests for this student will appear here.',
      );
    }
    final paymentIds = payments.map((item) => item.id).toSet();
    return Column(
      children: [
        ...payments.map(
          (payment) => _StudentPaymentHistoryRow(
            payment: payment,
            reversals: reversals
                .where((item) => item.paymentId == payment.id)
                .toList(growable: false),
          ),
        ),
        ...reversals
            .where((item) => !paymentIds.contains(item.paymentId))
            .map((item) => _StandalonePaymentReversalRow(reversal: item)),
      ],
    );
  }
}

class _StudentPaymentHistoryRow extends StatelessWidget {
  const _StudentPaymentHistoryRow({
    required this.payment,
    required this.reversals,
  });

  final StudentPayment payment;
  final List<StudentPaymentReversal> reversals;

  @override
  Widget build(BuildContext context) {
    final recordedAmount = payment.recordedAmount > 0
        ? payment.recordedAmount
        : payment.amount;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.greenSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.receipt_long_outlined,
                  size: 20,
                  color: AppColors.green,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      payment.receiptNumber.isEmpty
                          ? 'Payment receipt'
                          : payment.receiptNumber,
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        _formatDate(payment.date),
                        if (payment.method.isNotEmpty) payment.method,
                        if (payment.receivedBy.isNotEmpty)
                          'Received by ${payment.receivedBy}',
                      ].join(' · '),
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _money(recordedAmount),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _SmallPill(
                    label: _paymentStatusLabel(payment.status),
                    color: _paymentStatusColor(payment.status),
                  ),
                ],
              ),
            ],
          ),
          if (payment.overpaymentAmount > 0) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.greenSoft,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                'Included ${_money(payment.overpaymentAmount)} overpayment credit'
                '${payment.overpaymentReason.isEmpty ? '' : ' · ${payment.overpaymentReason}'}',
                style: const TextStyle(
                  color: AppColors.green,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          ...reversals.map(
            (item) => Padding(
              padding: const EdgeInsets.only(top: 12, left: 50),
              child: _PaymentReversalDetails(reversal: item),
            ),
          ),
        ],
      ),
    );
  }
}

class _StandalonePaymentReversalRow extends StatelessWidget {
  const _StandalonePaymentReversalRow({required this.reversal});

  final StudentPaymentReversal reversal;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: _PaymentReversalDetails(reversal: reversal),
  );
}

class _PaymentReversalDetails extends StatelessWidget {
  const _PaymentReversalDetails({required this.reversal});

  final StudentPaymentReversal reversal;

  @override
  Widget build(BuildContext context) {
    final effectiveDate = reversal.decidedAt ?? reversal.createdAt;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.red.withValues(alpha: .055),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.red.withValues(alpha: .18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.undo_rounded, size: 18, color: AppColors.red),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  displayPublicIds(
                    reversal.reversalReference.isEmpty
                        ? 'Payment reversal request'
                        : reversal.reversalReference,
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
              Text(
                _money(reversal.amount),
                style: const TextStyle(
                  color: AppColors.red,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 8),
              _SmallPill(
                label: _reversalStatusLabel(reversal.status),
                color: _reversalStatusColor(reversal.status),
              ),
            ],
          ),
          if (reversal.reason.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(
              reversal.reason,
              style: const TextStyle(fontSize: 12, height: 1.35),
            ),
          ],
          const SizedBox(height: 7),
          Text(
            [
              if (effectiveDate != null) _formatDate(effectiveDate),
              if (reversal.requesterName.isNotEmpty)
                'Requested by ${reversal.requesterName}',
              if (reversal.decidedByName.isNotEmpty)
                'Decided by ${reversal.decidedByName}'
              else if (reversal.approverName.isNotEmpty)
                'Approver ${reversal.approverName}',
            ].join(' · '),
            style: const TextStyle(color: AppColors.muted, fontSize: 11),
          ),
          if (reversal.decisionReason.isNotEmpty &&
              reversal.decisionReason.toLowerCase() != 'approved') ...[
            const SizedBox(height: 4),
            Text(
              'Decision note: ${reversal.decisionReason}',
              style: const TextStyle(color: AppColors.muted, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    required this.title,
    required this.subtitle,
    required this.type,
    this.debit,
    this.credit,
    this.muted = false,
  });

  final String title;
  final String subtitle;
  final String type;
  final double? debit;
  final double? credit;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: muted ? .58 : 1,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 94,
              child: _SmallPill(
                label: muted ? '$type · Pending' : type,
                color: muted ? AppColors.amber : AppColors.blue,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (debit != null)
              SizedBox(
                width: 115,
                child: Text(
                  '+ ${_money(debit!)}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: AppColors.red,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            if (credit != null)
              SizedBox(
                width: 115,
                child: Text(
                  '- ${_money(credit!)}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: AppColors.green,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyFeeState extends StatelessWidget {
  const _EmptyFeeState({required this.title, required this.description});

  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Column(
        children: [
          const Icon(Icons.tune_rounded, color: AppColors.muted, size: 34),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            description,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _RequirementsTab extends StatelessWidget {
  const _RequirementsTab({
    required this.student,
    required this.collecting,
    required this.receiptHistory,
    required this.updatingStudentRequirement,
    this.onAddStudentRequirement,
    this.onStudentRequirementAction,
    this.onCollect,
    this.onExempt,
    this.onAdjustQuantity,
    this.onViewAdjustments,
    this.onDownloadReceipt,
    this.onDownloadReceipts,
    this.onRefreshHistory,
  });

  final EnrolledStudent student;
  final bool collecting;
  final bool updatingStudentRequirement;
  final Future<List<StudentItemCollectionReceipt>>? receiptHistory;
  final VoidCallback? onAddStudentRequirement;
  final void Function(StudentCustomRequirement, String)?
  onStudentRequirementAction;
  final VoidCallback? onCollect;
  final ValueChanged<StudentRequirement>? onExempt;
  final ValueChanged<StudentRequirement>? onAdjustQuantity;
  final ValueChanged<StudentRequirement>? onViewAdjustments;
  final ValueChanged<StudentItemCollectionReceipt>? onDownloadReceipt;
  final Future<void> Function(List<StudentItemCollectionReceipt>)?
  onDownloadReceipts;
  final VoidCallback? onRefreshHistory;

  @override
  Widget build(BuildContext context) {
    final awaiting = student.requirementsPendingActivation;
    final activeTotal = student.activeRequirementsTotal;
    final progress = activeTotal == 0
        ? 0.0
        : student.requirementsCompleted / activeTotal;
    final outstanding = student.requirements.where(
      (item) =>
          item.id.isNotEmpty &&
          (item.status == StudentRequirementStatus.outstanding ||
              item.status == StudentRequirementStatus.partial) &&
          item.receivedQuantity < item.requiredQuantity,
    );
    return Column(
      children: [
        _SectionCard(
          title: 'Items & supplies progress',
          icon: Icons.inventory_2_outlined,
          action: onAddStudentRequirement == null
              ? null
              : OutlinedButton.icon(
                  key: const Key('add-student-only-item'),
                  onPressed: updatingStudentRequirement
                      ? null
                      : onAddStudentRequirement,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add student-only item'),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (student.requirements.isEmpty)
                const _ProfileEmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'No items configured for this student',
                  message:
                      'Published class items and approved student-only items will appear here for the current term.',
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Student item account',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            outstanding.isEmpty
                                ? 'No outstanding items to collect.'
                                : '${outstanding.length} outstanding ${outstanding.length == 1 ? 'item' : 'items'} can be collected together.',
                            style: const TextStyle(color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    FilledButton.icon(
                      key: const Key('collect-student-items'),
                      onPressed: collecting || outstanding.isEmpty
                          ? null
                          : onCollect,
                      icon: collecting
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.inventory_2_outlined),
                      label: Text(
                        collecting ? 'Collecting...' : 'Collect items',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (awaiting > 0) ...[
                  _RequirementPublicationNotice(itemCount: awaiting),
                  const SizedBox(height: 16),
                ],
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 9,
                          backgroundColor: AppColors.border,
                          color: AppColors.green,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      activeTotal == 0
                          ? (awaiting > 0
                                ? _pendingRequirementsLabel(student)
                                : 'No active requirements')
                          : '${student.requirementsCompleted}/$activeTotal complete',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                ...student.requirements.map((item) {
                  final custom = item.customRequirement;
                  final customStatus = custom?.status;
                  final customActions =
                      custom == null || onStudentRequirementAction == null
                      ? const <PopupMenuEntry<String>>[]
                      : studentRequirementMenuEntries(custom);
                  final adjustment = item.quantityAdjustment;
                  final adjustmentStatus = adjustment?.workflowStatus;
                  final fulfillmentColor = switch (item.status) {
                    StudentRequirementStatus.complete => AppColors.green,
                    StudentRequirementStatus.partial => AppColors.amber,
                    StudentRequirementStatus.outstanding => AppColors.red,
                    StudentRequirementStatus.waived => AppColors.blue,
                    StudentRequirementStatus.awaitingPublication =>
                      AppColors.amber,
                    StudentRequirementStatus.inactive => AppColors.muted,
                  };
                  final workflowStatus =
                      customStatus != null &&
                          customStatus !=
                              StudentSpecificRequirementStatus.active
                      ? customStatus
                      : adjustmentStatus;
                  final color = switch (workflowStatus) {
                    StudentSpecificRequirementStatus.pendingApproval =>
                      AppColors.amber,
                    StudentSpecificRequirementStatus.draft => AppColors.blue,
                    StudentSpecificRequirementStatus.changesRequested =>
                      AppColors.red,
                    _ => fulfillmentColor,
                  };
                  final quantity = switch (item.exemptionStatus) {
                    StudentItemExemptionStatus.pendingApproval =>
                      'Exemption pending approval',
                    StudentItemExemptionStatus.draft =>
                      'Exemption request saved as Draft',
                    StudentItemExemptionStatus.changesRequested =>
                      'Exemption changes requested',
                    _ => switch (item.status) {
                      StudentRequirementStatus.awaitingPublication =>
                        '${item.requiredQuantity} ${item.unit} ${custom == null ? 'required' : 'proposed'}',
                      StudentRequirementStatus.waived =>
                        'Exempted from this item',
                      _ =>
                        '${item.receivedQuantity} of ${item.requiredQuantity} ${item.unit} received',
                    },
                  };
                  final source =
                      item.isFromPreviousTerm && item.sourceTerm.isNotEmpty
                      ? 'From ${item.sourceTerm} · '
                      : '';
                  final adjustmentLabel = item.hasAppliedAdjustment
                      ? 'Adjusted'
                      : 'Details';
                  final canChange =
                      item.id.isNotEmpty &&
                      item.status != StudentRequirementStatus.waived &&
                      item.status !=
                          StudentRequirementStatus.awaitingPublication &&
                      item.status != StudentRequirementStatus.inactive &&
                      !item.hasPendingItemChange;
                  final canAdjust =
                      canChange &&
                      !item.isFromPreviousTerm &&
                      onAdjustQuantity != null;
                  final canExempt =
                      canChange &&
                      item.status != StudentRequirementStatus.complete &&
                      onExempt != null;
                  return _DetailListRow(
                    title: item.name,
                    subtitle: [
                      '$source$quantity',
                      if (custom != null) 'Due ${_formatDate(custom.dueDate)}',
                      if (custom == null &&
                          !item.hasAdjustmentHistory &&
                          item.note.isNotEmpty)
                        item.note,
                    ].join(' · '),
                    subtitleAction: item.hasAdjustmentHistory
                        ? onViewAdjustments == null || item.id.isEmpty
                              ? Text(
                                  adjustmentLabel,
                                  style: const TextStyle(
                                    color: AppColors.muted,
                                  ),
                                )
                              : Tooltip(
                                  message: 'View adjustment history',
                                  child: TextButton.icon(
                                    key: Key(
                                      'item-adjustment-history-${item.id}',
                                    ),
                                    onPressed: () => onViewAdjustments!(item),
                                    icon: const Icon(
                                      Icons.info_outline,
                                      size: 15,
                                    ),
                                    label: Text(adjustmentLabel),
                                    iconAlignment: IconAlignment.end,
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 3,
                                      ),
                                      minimumSize: const Size(0, 28),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                  ),
                                )
                        : null,
                    trailing: switch (workflowStatus) {
                      StudentSpecificRequirementStatus.pendingApproval =>
                        'Pending approval',
                      StudentSpecificRequirementStatus.draft =>
                        customStatus == StudentSpecificRequirementStatus.draft
                            ? 'Draft'
                            : 'Draft adjustment',
                      StudentSpecificRequirementStatus.changesRequested =>
                        'Changes requested',
                      _ => switch (item.exemptionStatus) {
                        StudentItemExemptionStatus.pendingApproval =>
                          'Pending approval',
                        StudentItemExemptionStatus.draft => 'Draft exemption',
                        StudentItemExemptionStatus.changesRequested =>
                          'Changes requested',
                        _ => _requirementStatusLabel(item.status),
                      },
                    },
                    color: color,
                    badge: item.isFromPreviousTerm
                        ? 'Previous term'
                        : item.studentSpecific
                        ? 'Student-specific'
                        : null,
                    badgeColor: item.isFromPreviousTerm
                        ? AppColors.amber
                        : AppColors.green,
                    action: !canAdjust && !canExempt && customActions.isEmpty
                        ? null
                        : PopupMenuButton<String>(
                            key: Key('requirement-actions-${item.id}'),
                            tooltip: 'Item actions',
                            enabled: !updatingStudentRequirement,
                            constraints: const BoxConstraints(
                              minWidth: 300,
                              maxWidth: 340,
                            ),
                            onSelected: (value) {
                              if (value == 'exempt')
                                onExempt?.call(item);
                              else if (value == 'adjust')
                                onAdjustQuantity?.call(item);
                              else if (custom != null)
                                onStudentRequirementAction?.call(custom, value);
                            },
                            itemBuilder: (_) => [
                              if (canAdjust)
                                PopupMenuItem(
                                  value: 'adjust',
                                  child: Row(
                                    children: [
                                      const Icon(Icons.tune_rounded, size: 19),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Text(
                                          adjustmentStatus ==
                                                      StudentSpecificRequirementStatus
                                                          .draft ||
                                                  adjustmentStatus ==
                                                      StudentSpecificRequirementStatus
                                                          .changesRequested
                                              ? 'Edit quantity adjustment'
                                              : 'Adjust quantity',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (canExempt)
                                PopupMenuItem(
                                  value: 'exempt',
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.person_off_outlined,
                                        size: 19,
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Text(
                                          item.exemptionStatus == null
                                              ? 'Exempt student from this item'
                                              : 'Edit exemption request',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ...customActions,
                            ],
                          ),
                  );
                }),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        _ItemCollectionHistory(
          history: receiptHistory,
          onDownloadReceipt: onDownloadReceipt,
          onDownloadReceipts: onDownloadReceipts,
          onRefresh: onRefreshHistory,
        ),
      ],
    );
  }
}

class _ItemAdjustmentHistoryDialog extends StatelessWidget {
  const _ItemAdjustmentHistoryDialog({
    required this.item,
    required this.history,
  });

  final StudentRequirement item;
  final Future<List<StudentRequirementAdjustment>> history;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Adjustment history'),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.name, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          FutureBuilder<List<StudentRequirementAdjustment>>(
            future: history,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return const Text(
                  'Could not load the adjustment history. Please try again.',
                );
              }
              final adjustments = snapshot.data ?? const [];
              // The oldest applied quantity change records the requirement
              // before any of the student's subsequent adjustments.
              final firstQuantityChange = adjustments.reversed.where((change) {
                if (change.workflowStatus != null &&
                    change.workflowStatus !=
                        StudentSpecificRequirementStatus.active) {
                  return false;
                }
                return switch (change.type) {
                  RequirementAdjustmentType.increasedQuantity ||
                  RequirementAdjustmentType.reducedQuantity ||
                  RequirementAdjustmentType.partialWaiver ||
                  RequirementAdjustmentType.fullWaiver => true,
                  _ => false,
                };
              }).firstOrNull;
              final originalQuantity = firstQuantityChange != null
                  ? firstQuantityChange.previousQuantity
                  : adjustments.isEmpty && item.quantityAdjusted
                  ? null
                  : item.requiredQuantity;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.greenSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Original quantity',
                                style: TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                originalQuantity == null
                                    ? 'Not recorded'
                                    : '$originalQuantity ${item.unit}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Icon(
                            Icons.arrow_forward,
                            size: 18,
                            color: AppColors.muted,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Current quantity',
                                style: TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${item.requiredQuantity} ${item.unit}',
                                style: const TextStyle(
                                  color: AppColors.green,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (adjustments.isEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('No adjustment history is available.'),
                  ],
                  for (final adjustment in adjustments) ...[
                    const Divider(height: 20),
                    _ItemAdjustmentHistoryEntry(
                      adjustment: adjustment,
                      unit: item.unit,
                    ),
                  ],
                ],
              );
            },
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
  );
}

class _ItemAdjustmentHistoryEntry extends StatelessWidget {
  const _ItemAdjustmentHistoryEntry({
    required this.adjustment,
    required this.unit,
  });

  final StudentRequirementAdjustment adjustment;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final previous = adjustment.previousQuantity;
    final adjusted = adjustment.adjustedQuantity;
    final quantity = adjusted == null
        ? ''
        : previous == null
        ? '$adjusted $unit'
        : '$previous → $adjusted $unit';
    final title = switch (adjustment.type) {
      RequirementAdjustmentType.increasedQuantity ||
      RequirementAdjustmentType.reducedQuantity ||
      RequirementAdjustmentType.partialWaiver =>
        quantity.isEmpty ? 'Quantity adjustment' : quantity,
      RequirementAdjustmentType.fullWaiver => 'Item exemption',
      RequirementAdjustmentType.dueDateExtension =>
        'Due date extended to ${_formatDate(adjustment.extendedDueDate)}',
      RequirementAdjustmentType.cashEquivalent => 'Cash equivalent received',
    };
    final (status, color) = switch (adjustment.workflowStatus) {
      StudentSpecificRequirementStatus.pendingApproval => (
        'Pending approval',
        AppColors.amber,
      ),
      StudentSpecificRequirementStatus.draft => ('Draft', AppColors.blue),
      StudentSpecificRequirementStatus.changesRequested => (
        'Changes requested',
        AppColors.red,
      ),
      StudentSpecificRequirementStatus.active => ('Approved', AppColors.green),
      StudentSpecificRequirementStatus.inactive => (
        'Inactive',
        AppColors.muted,
      ),
      null => ('Applied', AppColors.green),
    };
    final reason = adjustment.reason.trim();
    final notes = adjustment.notes.trim();
    final requested = [
      if (adjustment.requesterName.isNotEmpty) 'By ${adjustment.requesterName}',
      if (adjustment.createdAt != null) _formatDate(adjustment.createdAt),
    ].join(' · ');
    final reviewed = [
      if (adjustment.reviewerName.isNotEmpty)
        '${adjustment.workflowStatus == StudentSpecificRequirementStatus.active ? 'Approved' : 'Reviewed'} by ${adjustment.reviewerName}',
      if (adjustment.reviewedAt != null) _formatDate(adjustment.reviewedAt),
    ].join(' · ');
    const detailStyle = TextStyle(color: AppColors.muted, fontSize: 12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            _SmallPill(label: status, color: color),
          ],
        ),
        if (adjustment.type == RequirementAdjustmentType.fullWaiver &&
            quantity.isNotEmpty)
          Text(quantity),
        if (reason.isNotEmpty) ...[const SizedBox(height: 5), Text(reason)],
        if (notes.isNotEmpty && notes != reason) Text(notes),
        if (adjustment.paymentReference?.isNotEmpty == true)
          Text('Payment reference ${adjustment.paymentReference}'),
        if (requested.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(requested, style: detailStyle),
        ],
        if (reviewed.isNotEmpty)
          Text(reviewed, style: detailStyle)
        else if (adjustment.assignedApproverName.isNotEmpty)
          Text(
            'Assigned to ${adjustment.assignedApproverName}',
            style: detailStyle,
          ),
        if (adjustment.rejectionReason.isNotEmpty)
          Text(
            adjustment.rejectionReason,
            style: const TextStyle(color: AppColors.red),
          ),
      ],
    );
  }
}

class _ItemCollectionHistory extends StatefulWidget {
  const _ItemCollectionHistory({
    required this.history,
    this.onDownloadReceipt,
    this.onDownloadReceipts,
    this.onRefresh,
  });

  final Future<List<StudentItemCollectionReceipt>>? history;
  final ValueChanged<StudentItemCollectionReceipt>? onDownloadReceipt;
  final Future<void> Function(List<StudentItemCollectionReceipt>)?
  onDownloadReceipts;
  final VoidCallback? onRefresh;

  @override
  State<_ItemCollectionHistory> createState() => _ItemCollectionHistoryState();
}

class _ItemCollectionHistoryState extends State<_ItemCollectionHistory> {
  static const _pageSize = 6;
  final _search = TextEditingController();
  final Set<int> _selected = {};
  int _page = 0;
  bool _downloading = false;

  @override
  void didUpdateWidget(covariant _ItemCollectionHistory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.history != widget.history) {
      _selected.clear();
      _page = 0;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: 'Collection history',
      icon: Icons.receipt_long_outlined,
      child: widget.history == null
          ? const _ProfileEmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'Collection history is unavailable',
              message:
                  'Connect this screen to student records to view receipts.',
            )
          : FutureBuilder<List<StudentItemCollectionReceipt>>(
              future: widget.history,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 30),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return _HistoryError(onRetry: widget.onRefresh);
                }
                final receipts = snapshot.data ?? const [];
                if (receipts.isEmpty) {
                  return const _ProfileEmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No item collections yet',
                    message:
                        'Receipts will appear here after items are collected from this student.',
                  );
                }
                final query = _search.text.trim().toLowerCase();
                final filtered = receipts.where((receipt) {
                  if (query.isEmpty) return true;
                  return receipt.number.toLowerCase().contains(query) ||
                      receipt.collectedBy.toLowerCase().contains(query) ||
                      receipt.lines.any(
                        (line) => line.itemName.toLowerCase().contains(query),
                      );
                }).toList();
                final pageCount = (filtered.length / _pageSize).ceil();
                if (pageCount > 0 && _page >= pageCount) _page = pageCount - 1;
                final start = _page * _pageSize;
                final visible = filtered.skip(start).take(_pageSize).toList();
                final selectedReceipts = receipts
                    .where((receipt) => _selected.contains(receipt.id))
                    .toList();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final search = TextField(
                          key: const Key('item-receipt-search'),
                          controller: _search,
                          onChanged: (_) => setState(() => _page = 0),
                          decoration: const InputDecoration(
                            hintText: 'Search receipt, item or collector',
                            prefixIcon: Icon(Icons.search_rounded),
                            isDense: true,
                          ),
                        );
                        final download = FilledButton.icon(
                          key: const Key('download-selected-item-receipts'),
                          onPressed: _downloading || selectedReceipts.isEmpty
                              ? null
                              : () => _downloadSelected(selectedReceipts),
                          icon: _downloading
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.download_rounded),
                          label: Text(
                            selectedReceipts.isEmpty
                                ? 'Download selected'
                                : 'Download selected (${selectedReceipts.length})',
                          ),
                        );
                        if (constraints.maxWidth < 680) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              search,
                              const SizedBox(height: 10),
                              download,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: search),
                            const SizedBox(width: 12),
                            download,
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    ...visible.map(
                      (receipt) => _ItemReceiptHistoryRow(
                        receipt: receipt,
                        selected: _selected.contains(receipt.id),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            _selected.add(receipt.id);
                          } else {
                            _selected.remove(receipt.id);
                          }
                        }),
                        onView: () => _showReceipt(receipt),
                        onDownload: widget.onDownloadReceipt == null
                            ? null
                            : () => widget.onDownloadReceipt!(receipt),
                      ),
                    ),
                    if (filtered.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            'No collection receipts match your search.',
                            style: TextStyle(color: AppColors.muted),
                          ),
                        ),
                      ),
                    if (pageCount > 1) ...[
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            'Page ${_page + 1} of $pageCount',
                            style: const TextStyle(color: AppColors.muted),
                          ),
                          IconButton(
                            tooltip: 'Previous page',
                            onPressed: _page == 0
                                ? null
                                : () => setState(() => _page--),
                            icon: const Icon(Icons.chevron_left_rounded),
                          ),
                          IconButton(
                            tooltip: 'Next page',
                            onPressed: _page + 1 >= pageCount
                                ? null
                                : () => setState(() => _page++),
                            icon: const Icon(Icons.chevron_right_rounded),
                          ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
    );
  }

  Future<void> _downloadSelected(
    List<StudentItemCollectionReceipt> receipts,
  ) async {
    setState(() => _downloading = true);
    await widget.onDownloadReceipts?.call(receipts);
    if (mounted) setState(() => _downloading = false);
  }

  Future<void> _showReceipt(StudentItemCollectionReceipt receipt) =>
      showDialog<void>(
        context: context,
        builder: (_) => _ItemCollectionReceiptDialog(
          receipt: receipt,
          onDownload: () async => widget.onDownloadReceipt?.call(receipt),
        ),
      );
}

class _ItemReceiptHistoryRow extends StatelessWidget {
  const _ItemReceiptHistoryRow({
    required this.receipt,
    required this.selected,
    required this.onSelected,
    required this.onView,
    this.onDownload,
  });

  final StudentItemCollectionReceipt receipt;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final VoidCallback onView;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final itemNames = receipt.lines.map((line) => line.itemName).join(', ');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: selected ? AppColors.greenSoft : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? AppColors.green : AppColors.border,
        ),
      ),
      child: Row(
        children: [
          Checkbox(
            key: Key('select-item-receipt-${receipt.id}'),
            value: selected,
            onChanged: (value) => onSelected(value ?? false),
          ),
          const SizedBox(width: 4),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  displayPublicIds(receipt.number),
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 3),
                Text(
                  _itemReceiptDate(receipt.collectedAt),
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  itemNames,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  '${receipt.lines.length} ${receipt.lines.length == 1 ? 'item' : 'items'} · ${receipt.totalQuantityCollected} units · ${receipt.collectedBy}',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onView, child: const Text('View')),
          IconButton(
            tooltip: 'Download receipt',
            onPressed: onDownload,
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
    );
  }
}

class _HistoryError extends StatelessWidget {
  const _HistoryError({this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Center(
      child: Column(
        children: [
          const Text('Collection history could not be loaded.'),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ],
      ),
    ),
  );
}

class _RequirementPublicationNotice extends StatelessWidget {
  const _RequirementPublicationNotice({required this.itemCount});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.amber.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.amber.withValues(alpha: .35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.schedule_send_outlined, color: AppColors.amber),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$itemCount ${itemCount == 1 ? 'item is' : 'items are'} awaiting approval or publication. Collection and quantity adjustments become available when active.',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemCollectionDraft {
  const _ItemCollectionDraft({required this.items, required this.notes});

  final List<StudentItemCollectionEntry> items;
  final String notes;
}

class _StudentItemChangeDialog extends StatefulWidget {
  const _StudentItemChangeDialog({
    required this.studentName,
    required this.item,
    required this.approvers,
    required this.quantityChange,
  });

  final String studentName;
  final StudentRequirement item;
  final List<FeeAdjustmentApprover> approvers;
  final bool quantityChange;

  @override
  State<_StudentItemChangeDialog> createState() =>
      _StudentItemChangeDialogState();
}

class _StudentItemChangeDraft {
  const _StudentItemChangeDraft({
    required this.reason,
    required this.submit,
    this.approverId,
    this.adjustedQuantity,
  });
  final String reason;
  final bool submit;
  final int? approverId;
  final int? adjustedQuantity;
}

class _StudentItemChangeDialogState extends State<_StudentItemChangeDialog> {
  StudentRequirementAdjustment? get _editableAdjustment {
    final adjustment = widget.item.quantityAdjustment;
    return adjustment?.workflowStatus ==
                StudentSpecificRequirementStatus.draft ||
            adjustment?.workflowStatus ==
                StudentSpecificRequirementStatus.changesRequested
        ? adjustment
        : null;
  }

  late final _reason = TextEditingController(
    text: widget.quantityChange
        ? _editableAdjustment?.reason ?? ''
        : widget.item.note,
  );
  late final _quantity = TextEditingController(
    text:
        '${_editableAdjustment?.adjustedQuantity ?? widget.item.requiredQuantity}',
  );
  int? _approverId;
  String? _error;
  String? _quantityError;
  String? _approverError;

  @override
  void dispose() {
    _reason.dispose();
    _quantity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final quantityChange = widget.quantityChange;
    return AlertDialog(
      title: Text(
        quantityChange ? 'Adjust quantity' : 'Exempt student from item?',
      ),
      scrollable: true,
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (quantityChange) ...[
              Text(
                '${widget.studentName} · ${item.name}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                '${item.requiredQuantity} ${item.unit} required · ${item.receivedQuantity} ${item.unit} received',
                style: const TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('student-item-adjustment-quantity'),
                controller: _quantity,
                autofocus: true,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() => _quantityError = null),
                decoration: InputDecoration(
                  labelText: 'New required quantity *',
                  helperText:
                      'Enter the total quantity this student should provide.',
                  errorText: _quantityError,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'The new quantity applies after approval. Items already received count towards it.',
                style: const TextStyle(color: AppColors.muted),
              ),
            ] else
              Text(
                '${widget.studentName} will remain responsible for ${item.name} until another authorized person approves this request.',
                style: const TextStyle(color: AppColors.muted),
              ),
            const SizedBox(height: 12),
            ApproverFormField<int>(
              key: Key(
                quantityChange
                    ? 'student-item-adjustment-approver'
                    : 'student-item-exemption-approver',
              ),
              value: _approverId,
              decoration: InputDecoration(
                labelText: 'Approver',
                helperText: widget.approvers.isEmpty
                    ? 'No other Administrator or Headmaster is available. You can save a draft.'
                    : 'Required when submitting for approval',
                errorText: _approverError,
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
              onChanged: (value) => setState(() {
                _approverId = value;
                _approverError = null;
              }),
            ),
            const SizedBox(height: 16),
            TextField(
              key: Key(
                quantityChange
                    ? 'student-item-adjustment-reason'
                    : 'student-item-exemption-reason',
              ),
              controller: _reason,
              autofocus: !quantityChange,
              maxLength: quantityChange ? 255 : 1000,
              maxLines: 3,
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(
                labelText: 'Reason *',
                hintText: quantityChange
                    ? 'Why should the required quantity change?'
                    : 'Why is this student exempted?',
                errorText: _error,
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
        OutlinedButton(
          key: Key(
            quantityChange
                ? 'save-student-item-adjustment-draft'
                : 'save-student-item-exemption-draft',
          ),
          onPressed: () => _finish(false),
          child: const Text('Save draft'),
        ),
        FilledButton(
          key: Key(
            quantityChange
                ? 'confirm-student-item-adjustment'
                : 'confirm-student-item-exemption',
          ),
          onPressed: widget.approvers.isEmpty ? null : () => _finish(true),
          child: const Text('Submit for approval'),
        ),
      ],
    );
  }

  void _finish(bool submit) {
    int? adjustedQuantity;
    if (widget.quantityChange) {
      adjustedQuantity = int.tryParse(_quantity.text.trim());
      if (adjustedQuantity == null ||
          adjustedQuantity < 1 ||
          adjustedQuantity > 2147483647) {
        setState(
          () => _quantityError =
              'Enter a positive whole number. Use exemption for zero.',
        );
        return;
      }
      if (adjustedQuantity < widget.item.receivedQuantity) {
        setState(
          () => _quantityError =
              'At least ${widget.item.receivedQuantity} already received.',
        );
        return;
      }
      if (adjustedQuantity == widget.item.requiredQuantity) {
        setState(() => _quantityError = 'Enter a different quantity.');
        return;
      }
    }
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(
        () => _error = widget.quantityChange
            ? 'Enter a reason for the quantity adjustment.'
            : 'Enter an exemption reason.',
      );
      return;
    }
    if (submit && _approverId == null) {
      setState(() => _approverError = 'Select an approver before submitting.');
      return;
    }
    Navigator.pop(
      context,
      _StudentItemChangeDraft(
        reason: reason,
        submit: submit,
        approverId: _approverId,
        adjustedQuantity: adjustedQuantity,
      ),
    );
  }
}

class _CollectStudentItemsDialog extends StatefulWidget {
  const _CollectStudentItemsDialog({
    required this.student,
    required this.items,
  });

  final EnrolledStudent student;
  final List<StudentRequirement> items;

  @override
  State<_CollectStudentItemsDialog> createState() =>
      _CollectStudentItemsDialogState();
}

class _CollectStudentItemsDialogState
    extends State<_CollectStudentItemsDialog> {
  late final Map<String, TextEditingController> _quantities = {
    for (final item in widget.items) item.id: TextEditingController(text: '0'),
  };
  final _notes = TextEditingController();
  String? _error;

  @override
  void dispose() {
    for (final controller in _quantities.values) {
      controller.dispose();
    }
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedCount = widget.items.where((item) {
      return (int.tryParse(_quantities[item.id]!.text) ?? 0) > 0;
    }).length;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 780),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 16, 18),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.greenSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.inventory_2_outlined,
                      color: AppColors.green,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Collect items',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          displayPublicIds(
                            '${widget.student.name} · ${widget.student.id}',
                          ),
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Enter what the school received today',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Use 0 for items that were not delivered. Quantities are added to the student’s existing totals.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                    const SizedBox(height: 16),
                    ...widget.items.map(_itemRow),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _notes,
                      maxLength: 1000,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Collection note (optional)',
                        hintText: 'Condition, package details, or other note',
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: AppColors.red,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      selectedCount == 0
                          ? 'No quantities entered'
                          : '$selectedCount ${selectedCount == 1 ? 'item type' : 'item types'} selected',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const Key('confirm-item-collection'),
                    onPressed: _submit,
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Collect & create receipt'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _itemRow(StudentRequirement item) {
    final remaining = item.requiredQuantity - item.receivedQuantity;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 3),
                Text(
                  '${item.receivedQuantity} received · $remaining ${item.unit} remaining',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          SizedBox(
            width: 150,
            child: TextField(
              key: Key('collect-quantity-${item.id}'),
              controller: _quantities[item.id],
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(
                labelText: 'Received now',
                suffixText: item.unit,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _submit() {
    final values = <StudentItemCollectionEntry>[];
    for (final item in widget.items) {
      final quantity = int.tryParse(_quantities[item.id]!.text.trim());
      if (quantity == null || quantity < 0) {
        setState(() => _error = 'Enter a valid quantity for ${item.name}.');
        return;
      }
      final remaining = item.requiredQuantity - item.receivedQuantity;
      if (quantity > remaining) {
        setState(
          () =>
              _error = 'Only $remaining ${item.unit} remain for ${item.name}.',
        );
        return;
      }
      if (quantity > 0) {
        values.add(
          StudentItemCollectionEntry(
            requirementId: item.id,
            quantityReceived: quantity,
          ),
        );
      }
    }
    if (values.isEmpty) {
      setState(() => _error = 'Enter a quantity for at least one item.');
      return;
    }
    Navigator.pop(
      context,
      _ItemCollectionDraft(items: values, notes: _notes.text.trim()),
    );
  }
}

class _ItemCollectionReceiptDialog extends StatefulWidget {
  const _ItemCollectionReceiptDialog({
    required this.receipt,
    required this.onDownload,
  });

  final StudentItemCollectionReceipt receipt;
  final Future<void> Function() onDownload;

  @override
  State<_ItemCollectionReceiptDialog> createState() =>
      _ItemCollectionReceiptDialogState();
}

class _ItemCollectionReceiptDialogState
    extends State<_ItemCollectionReceiptDialog> {
  bool _downloading = false;

  @override
  Widget build(BuildContext context) {
    final receipt = widget.receipt;
    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.greenSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.check_rounded, color: AppColors.green),
          ),
          const SizedBox(width: 12),
          const Expanded(child: Text('Items collected')),
        ],
      ),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.greenSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'RECEIPT NUMBER',
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      displayPublicIds(receipt.number),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      displayPublicIds(
                        '${receipt.studentName} · ${receipt.studentId}\n${_itemReceiptDate(receipt.collectedAt)} · ${receipt.collectedBy}',
                      ),
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ...receipt.lines.map(
                (line) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          line.itemName,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Text(
                        '+${line.quantityReceived} ${line.unit}',
                        style: const TextStyle(
                          color: AppColors.green,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        '${line.totalReceived}/${line.requiredQuantity}',
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
              ),
              if (receipt.notes.isNotEmpty) ...[
                const Divider(),
                Text('Note: ${receipt.notes}'),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
        FilledButton.icon(
          key: const Key('download-item-receipt'),
          onPressed: _downloading
              ? null
              : () async {
                  setState(() => _downloading = true);
                  await widget.onDownload();
                  if (mounted) setState(() => _downloading = false);
                },
          icon: _downloading
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.download_rounded),
          label: Text(_downloading ? 'Preparing...' : 'Download receipt'),
        ),
      ],
    );
  }
}

String _itemReceiptDate(DateTime value) {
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
  final hour = value.hour == 0
      ? 12
      : value.hour > 12
      ? value.hour - 12
      : value.hour;
  final minute = value.minute.toString().padLeft(2, '0');
  final period = value.hour >= 12 ? 'PM' : 'AM';
  return '${value.day} ${months[value.month - 1]} ${value.year}, $hour:$minute $period';
}

class _ProfileEmptyState extends StatelessWidget {
  const _ProfileEmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Icon(icon, color: AppColors.muted, size: 32),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _DocumentsTab extends StatelessWidget {
  const _DocumentsTab({
    required this.student,
    this.api,
    this.school,
    this.onEdit,
  });

  final EnrolledStudent student;
  final AdmissionsApiClient? api;
  final String? school;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: 'Student documents',
      action: api == null || school == null
          ? null
          : TextButton(onPressed: onEdit, child: const Text('Edit documents')),
      icon: Icons.folder_copy_outlined,
      child: api != null && school != null
          ? StudentDocumentsPanel(
              key: ValueKey('student-documents-${student.id}'),
              api: api!,
              customSchoolId: school!,
              customStudentId: student.id,
              readOnly: true,
            )
          : Column(
              children: student.documents
                  .map(
                    (document) => _DetailListRow(
                      title: document.name,
                      subtitle:
                          '${document.fileName} · Updated ${_formatDate(document.updatedOn)}',
                      trailing: document.status,
                      color: AppColors.green,
                    ),
                  )
                  .toList(),
            ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
    this.action,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Icon(icon, size: 20, color: AppColors.green),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (action != null) action!,
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(padding: const EdgeInsets.all(18), child: child),
        ],
      ),
    );
  }
}

class _InfoGrid extends StatelessWidget {
  const _InfoGrid({required this.values});

  final Map<String, String> values;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 600 ? 2 : 1;
        final width = (constraints.maxWidth - ((columns - 1) * 18)) / columns;
        return Wrap(
          spacing: 18,
          runSpacing: 18,
          children: values.entries
              .map(
                (entry) => SizedBox(
                  width: width,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.key.toUpperCase(),
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        entry.value,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _SnapshotRow extends StatelessWidget {
  const _SnapshotRow({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: AppColors.muted)),
          ),
          Text(
            displayPublicIds(value),
            style: TextStyle(color: color, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _SmallPill extends StatelessWidget {
  const _SmallPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label.toUpperCase(),
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              displayPublicIds(value),
              style: TextStyle(
                color: color,
                fontSize: 24,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailListRow extends StatelessWidget {
  const _DetailListRow({
    required this.title,
    required this.subtitle,
    this.trailing,
    this.color = AppColors.muted,
    this.badge,
    this.badgeColor,
    this.subtitleAction,
    this.action,
  });

  final String title;
  final String subtitle;
  final String? trailing;
  final Color color;
  final String? badge;
  final Color? badgeColor;
  final Widget? subtitleAction;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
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
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (badge != null) ...[
                      const SizedBox(width: 8),
                      _SmallPill(
                        label: badge!,
                        color: badgeColor ?? AppColors.amber,
                      ),
                    ],
                  ],
                ),
                if (subtitle.isNotEmpty || subtitleAction != null) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      if (subtitleAction != null) subtitleAction!,
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (trailing case final value?) ...[
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                value,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
          if (action != null) ...[const SizedBox(width: 4), action!],
        ],
      ),
    );
  }
}

class _StudentsLoadingView extends StatelessWidget {
  const _StudentsLoadingView();

  @override
  Widget build(BuildContext context) {
    return const Center(child: CircularProgressIndicator());
  }
}

class _StudentProfileLoadingView extends StatelessWidget {
  const _StudentProfileLoadingView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 14),
          Text(
            'Loading the student profile...',
            style: TextStyle(color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _StudentProfileErrorView extends StatelessWidget {
  const _StudentProfileErrorView({required this.onBack, required this.onRetry});

  final VoidCallback onBack;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 44,
                color: AppColors.red,
              ),
              const SizedBox(height: 12),
              const Text(
                'Unable to load this student profile',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                children: [
                  OutlinedButton(
                    onPressed: onBack,
                    child: const Text('Back to students'),
                  ),
                  FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Try again'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudentsErrorView extends StatelessWidget {
  const _StudentsErrorView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 44,
                color: AppColors.red,
              ),
              const SizedBox(height: 12),
              const Text(
                'Unable to load enrolled students',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _statusLabel(EnrolledStudentStatus status) => switch (status) {
  EnrolledStudentStatus.active => 'Active',
  EnrolledStudentStatus.inactive => 'Inactive',
  EnrolledStudentStatus.transferred => 'Transferred',
};

String _requirementStatusLabel(StudentRequirementStatus status) =>
    switch (status) {
      StudentRequirementStatus.complete => 'Complete',
      StudentRequirementStatus.partial => 'Partial',
      StudentRequirementStatus.outstanding => 'Outstanding',
      StudentRequirementStatus.waived => 'Exempted',
      StudentRequirementStatus.awaitingPublication => 'Awaiting publication',
      StudentRequirementStatus.inactive => 'Inactive',
    };

String _requirementsSummary(EnrolledStudent student) {
  if (student.requirementsTotal == 0) return 'Not configured';
  final awaiting = student.requirementsPendingActivation;
  final activeTotal = student.activeRequirementsTotal;
  if (activeTotal == 0)
    return awaiting > 0
        ? _pendingRequirementsLabel(student)
        : 'No active requirements';
  return '${student.requirementsCompleted}/$activeTotal complete';
}

String _pendingRequirementsLabel(EnrolledStudent student) {
  final pending = student.requirementsPendingActivation;
  return pending == student.requirementsAwaitingPublication
      ? '$pending awaiting publication'
      : '$pending pending';
}

String _formatDate(DateTime? value) {
  if (value == null) return 'Not provided';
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
  return '${value.day} ${months[value.month - 1]} ${value.year}';
}

String _money(double value) {
  final amount = value.abs();
  return 'GH\u20b5 ${amount.toStringAsFixed(amount % 1 == 0 ? 0 : 2)}';
}

String _projectedMoney(double value) =>
    value < 0 ? '-${_money(value)}' : _money(value);

String _signedMoney(double value) {
  if (value == 0) return _money(0);
  return '${value < 0 ? '-' : '+'}${_money(value)}';
}

String _statementSignedMoney(double value) {
  if (value == 0) return _money(0);
  return value < 0 ? '(${_money(value)})' : _money(value);
}

String _statementAdjustmentMoney(StudentFeeAdjustment adjustment) {
  return adjustment.type == StudentFeeAdjustmentType.discount
      ? '(${_money(adjustment.amount)})'
      : _money(adjustment.amount);
}

String _adjustmentStatusLabel(StudentFeeAdjustmentStatus status) =>
    switch (status) {
      StudentFeeAdjustmentStatus.draft => 'Draft',
      StudentFeeAdjustmentStatus.pending => 'Pending',
      StudentFeeAdjustmentStatus.changesRequested => 'Changes requested',
      StudentFeeAdjustmentStatus.approved => 'Approved',
      StudentFeeAdjustmentStatus.complete => 'Complete',
      StudentFeeAdjustmentStatus.rejected => 'Rejected',
      StudentFeeAdjustmentStatus.reversed => 'Reversed',
      StudentFeeAdjustmentStatus.cancelled => 'Cancelled',
    };

Color _adjustmentStatusColor(StudentFeeAdjustmentStatus status) =>
    switch (status) {
      StudentFeeAdjustmentStatus.draft => AppColors.muted,
      StudentFeeAdjustmentStatus.pending => AppColors.amber,
      StudentFeeAdjustmentStatus.changesRequested => AppColors.purple,
      StudentFeeAdjustmentStatus.approved => AppColors.blue,
      StudentFeeAdjustmentStatus.complete => AppColors.green,
      StudentFeeAdjustmentStatus.rejected => AppColors.red,
      StudentFeeAdjustmentStatus.reversed => AppColors.red,
      StudentFeeAdjustmentStatus.cancelled => AppColors.muted,
    };

String _paymentStatusLabel(String status) => switch (status.toUpperCase()) {
  'COMPLETED' => 'Completed',
  'PENDING' => 'Pending clearance',
  'FAILED' => 'Failed',
  'REVERSED' => 'Reversed',
  _ => status.trim().isEmpty ? 'Recorded' : status,
};

Color _paymentStatusColor(String status) => switch (status.toUpperCase()) {
  'COMPLETED' => AppColors.green,
  'PENDING' => AppColors.amber,
  'FAILED' || 'REVERSED' => AppColors.red,
  _ => AppColors.muted,
};

String _reversalStatusLabel(String status) => switch (status.toUpperCase()) {
  'DRAFT' => 'Draft',
  'PENDING' || 'PENDING_APPROVAL' => 'Pending approval',
  'APPROVED' => 'Approved',
  'REJECTED' => 'Rejected',
  'WITHDRAWN' || 'CANCELLED' => 'Withdrawn',
  _ => status.trim().isEmpty ? 'Recorded' : status,
};

Color _reversalStatusColor(String status) => switch (status.toUpperCase()) {
  'APPROVED' => AppColors.green,
  'PENDING' || 'PENDING_APPROVAL' => AppColors.amber,
  'REJECTED' => AppColors.red,
  _ => AppColors.muted,
};

String _studentAdjustmentActionLabel(_StudentAdjustmentAction action) =>
    switch (action) {
      _StudentAdjustmentAction.edit => 'Edit',
      _StudentAdjustmentAction.cancel => 'Cancel adjustment',
      _StudentAdjustmentAction.delete => 'Delete',
      _StudentAdjustmentAction.submit => 'Submit for approval',
      _StudentAdjustmentAction.withdraw => 'Move to draft',
      _StudentAdjustmentAction.resubmit => 'Resubmit for approval',
      _StudentAdjustmentAction.reverse => 'Reverse adjustment',
      _StudentAdjustmentAction.duplicate => 'Duplicate and revise',
    };
