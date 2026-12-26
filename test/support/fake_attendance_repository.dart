import 'package:school_management_app/src/attendance/domain/attendance_change_history.dart';
import 'package:school_management_app/src/attendance/domain/attendance_models.dart';

class FakeAttendanceRepository implements AttendanceRepository {
  final Map<String, List<AttendanceRecord>> _savedRecords = {};

  @override
  Future<List<AttendanceChangeHistoryEntry>> getChangeHistory({
    required String customSchoolId,
    required int streamId,
    required DateTime date,
  }) async => const [];

  static const grades = [
    AttendanceGradeLevel(id: 1, name: 'KG 1'),
    AttendanceGradeLevel(id: 2, name: 'KG 2'),
    AttendanceGradeLevel(id: 3, name: 'Basic 1'),
    AttendanceGradeLevel(id: 4, name: 'Basic 2'),
    AttendanceGradeLevel(id: 5, name: 'Basic 3'),
    AttendanceGradeLevel(id: 6, name: 'Basic 4'),
    AttendanceGradeLevel(id: 7, name: 'Basic 5'),
    AttendanceGradeLevel(id: 8, name: 'Basic 6'),
    AttendanceGradeLevel(id: 9, name: 'JHS 1'),
    AttendanceGradeLevel(id: 10, name: 'JHS 2'),
    AttendanceGradeLevel(id: 11, name: 'JHS 3'),
  ];

  static final streams = [
    for (final grade in grades)
      for (var index = 0; index < 2; index++)
        AttendanceStream(
          id: grade.id * 10 + index + 1,
          name: 'Stream ${index == 0 ? 'A' : 'B'}',
          gradeLevelId: grade.id,
        ),
  ];

  static const _names = [
    ('Kofi', 'Agyemang'),
    ('David', 'Akoto'),
    ('Kwaku', 'Boakye'),
    ('Afia', 'Frimpong'),
    ('Deborah', 'Gyasi'),
    ('Ama', 'Boateng'),
    ('Yaw', 'Asante'),
    ('Adwoa', 'Mensah'),
    ('Kojo', 'Owusu'),
    ('Esi', 'Darko'),
    ('Nana', 'Adu'),
    ('Akua', 'Bonsu'),
    ('Kwame', 'Adjei'),
    ('Abena', 'Amoah'),
    ('Fiifi', 'Antwi'),
  ];

  @override
  Future<AttendanceDashboardOverview> getOverview(String customSchoolId) async {
    await _pause();
    final currentDate = DateTime.now();
    final classes = streams
        .map(
          (stream) => AttendanceClassSummary(
            gradeId: stream.gradeLevelId,
            gradeName: grades
                .firstWhere((grade) => grade.id == stream.gradeLevelId)
                .name,
            streamId: stream.id,
            streamName: stream.name,
            totalStudents: 15,
            teacherName: '',
            present: 0,
            absent: 0,
            late: 0,
            attendanceRate: 0,
            submitted: false,
          ),
        )
        .toList();
    return AttendanceDashboardOverview(
      currentDate: currentDate,
      schoolDay: true,
      today: const AttendancePeriodSummary(
        attendanceRate: 0,
        present: 0,
        absent: 0,
        late: 0,
        totalStudents: 330,
      ),
      week: const AttendancePeriodSummary(
        attendanceRate: 0,
        present: 0,
        absent: 0,
        late: 0,
        totalStudents: 330,
      ),
      month: const AttendancePeriodSummary(
        attendanceRate: 0,
        present: 0,
        absent: 0,
        late: 0,
        totalStudents: 330,
      ),
      classes: classes,
      alerts: const [],
      streamsPending: classes.length,
      recentSchoolDates: _recentWeekdays(currentDate),
    );
  }

  @override
  Future<List<AttendanceLateConcern>> getLateConcerns({
    required String customSchoolId,
    required int gradeLevelId,
    required int streamId,
    required DateTime date,
  }) async => const [];

  @override
  Future<AttendanceLateConcern> escalateLateConcern({
    required String customSchoolId,
    required int gradeLevelId,
    required int streamId,
    required String customStudentId,
    required DateTime date,
    required String note,
  }) => throw UnimplementedError('No repeated-lateness concerns in this fake.');

  @override
  Future<AttendanceDashboardOverview> getOverviewForDate(
    String customSchoolId,
    DateTime date,
  ) async {
    final overview = await getOverview(customSchoolId);
    return AttendanceDashboardOverview(
      currentDate: date,
      schoolDay: date.weekday <= DateTime.friday,
      today: overview.today,
      week: overview.week,
      month: overview.month,
      classes: overview.classes,
      alerts: overview.alerts,
      streamsPending: overview.streamsPending,
      recentSchoolDates: overview.recentSchoolDates,
      calendarMessage: date.weekday <= DateTime.friday
          ? ''
          : 'This date is not an official school day per the school calendar.',
    );
  }

  static List<DateTime> _recentWeekdays(DateTime today) {
    final dates = <DateTime>[];
    var date = DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(const Duration(days: 1));
    while (dates.length < 5) {
      if (date.weekday <= DateTime.friday) dates.add(date);
      date = date.subtract(const Duration(days: 1));
    }
    return dates;
  }

  @override
  Future<List<AttendanceGradeLevel>> getGradeLevels(
    String customSchoolId,
  ) async {
    await _pause();
    return grades;
  }

  @override
  Future<List<AttendanceStream>> getStreams({
    required String customSchoolId,
    required int gradeLevelId,
  }) async {
    await _pause();
    return streams
        .where((stream) => stream.gradeLevelId == gradeLevelId)
        .toList();
  }

  @override
  Future<AttendanceRoster> getRoster({
    required String customSchoolId,
    required int gradeLevelId,
    required int streamId,
    required DateTime date,
  }) async {
    await _pause();
    final grade = grades.firstWhere((grade) => grade.id == gradeLevelId);
    final stream = streams.firstWhere((stream) => stream.id == streamId);
    final students = List.generate(15, (index) {
      final name = _names[(index + streamId) % _names.length];
      return AttendanceStudent(
        customStudentId:
            'STU-${grade.name.replaceAll(' ', '').toUpperCase()}-${stream.name.substring(stream.name.length - 1)}-${(index + 1).toString().padLeft(3, '0')}',
        firstName: name.$1,
        lastName: name.$2,
        gradeLevelId: gradeLevelId,
        streamId: streamId,
        streamName: stream.name,
      );
    });
    return AttendanceRoster(
      students: students,
      records: _savedRecords[_key(streamId, date)] ?? const [],
    );
  }

  @override
  Future<AttendanceEntryContext> getEntryContext({
    required String customSchoolId,
    required int streamId,
    required DateTime date,
  }) async {
    final submitted = _savedRecords.containsKey(_key(streamId, date));
    return AttendanceEntryContext(
      date: date,
      currentDate: DateTime(date.year, date.month, date.day),
      futureDate: false,
      schoolDay: true,
      assignedClassTeacher: true,
      permissionAffirmationRequired: false,
      submitted: submitted,
      registerStatus: submitted
          ? AttendanceRegisterStatus.awaitingAcknowledgment
          : AttendanceRegisterStatus.notSubmitted,
    );
  }

  @override
  Future<AttendanceTermHistory> getTermHistory({
    required String customSchoolId,
    required int gradeLevelId,
    required int streamId,
  }) async {
    final today = DateTime.now();
    return AttendanceTermHistory(
      termId: 1,
      teachingStartDate: today.subtract(const Duration(days: 30)),
      teachingEndDate: today.add(const Duration(days: 30)),
      expectedStudents: 15,
      days: [
        AttendanceDaySummary(
          date: today,
          status: AttendanceDayStatus.missing,
          expectedStudents: 15,
        ),
      ],
    );
  }

  @override
  Future<void> markNonSchoolDay({
    required String customSchoolId,
    required int termId,
    required DateTime date,
    required String name,
    required String type,
    String? description,
  }) async {}

  @override
  Future<void> markClassNonSchoolDay({
    required String customSchoolId,
    required int termId,
    required int streamId,
    required DateTime date,
    required String name,
    required String reason,
  }) async {}

  @override
  Future<void> acknowledgeAttendance({
    required String customSchoolId,
    required DateTime date,
    required List<int> streamIds,
    String? note,
  }) async {}

  @override
  Future<void> saveAttendance({
    required String customSchoolId,
    required int gradeLevelId,
    required int streamId,
    required DateTime date,
    required List<AttendanceEntry> entries,
    required bool updateExisting,
    String? vacationOverrideReason,
    bool permissionAffirmed = false,
    String? authorizationStatement,
    String? correctionReason,
  }) async {
    await _pause();
    final key = _key(streamId, date);
    final changed = entries
        .map(
          (entry) => AttendanceRecord(
            attendanceId:
                entry.attendanceId ??
                'ATT-$streamId-${entry.student.customStudentId}',
            customStudentId: entry.student.customStudentId,
            mark: entry.mark,
            minutesLate: entry.minutesLate,
            remarks: entry.remarks,
          ),
        )
        .toList();
    _savedRecords[key] = [
      if (updateExisting)
        for (final record in _savedRecords[key] ?? const <AttendanceRecord>[])
          if (!changed.any(
            (entry) => entry.customStudentId == record.customStudentId,
          ))
            record,
      ...changed,
    ];
  }

  static String _key(int streamId, DateTime date) =>
      '$streamId-${date.year}-${date.month}-${date.day}';

  static Future<void> _pause() =>
      Future<void>.delayed(const Duration(milliseconds: 40));
}
