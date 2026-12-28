import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_management_app/src/assessments/data/assessment_api_client.dart';
import 'package:school_management_app/src/assessments/presentation/assessment_workflow_screen.dart';

class _KgDashboardApi extends AssessmentApiClient {
  _KgDashboardApi() : super(accessToken: 'test');
  Future<void>? readinessDelay;

  @override
  Future<AssessmentFormSetup> getFormSetup(String customSchoolId) async =>
      const AssessmentFormSetup(
        streams: [
          AssessmentStreamOption(
            id: 41,
            gradeLevelId: 1,
            gradeName: 'KG1',
            streamName: 'Section 1',
            studentCount: 3,
          ),
          AssessmentStreamOption(
            id: 52,
            gradeLevelId: 2,
            gradeName: 'KG2',
            streamName: 'Section 1',
            studentCount: 3,
          ),
        ],
        gradeLevels: [],
        subjects: [
          AssessmentSubjectOption(
            id: 101,
            gradeLevelId: 1,
            name: 'Language and Literacy',
            availableStreamIds: {41},
          ),
          AssessmentSubjectOption(
            id: 102,
            gradeLevelId: 1,
            name: 'Our World and Our People',
            availableStreamIds: {41},
          ),
          AssessmentSubjectOption(
            id: 201,
            gradeLevelId: 2,
            name: 'Language and Literacy',
            availableStreamIds: {52},
          ),
          AssessmentSubjectOption(
            id: 202,
            gradeLevelId: 2,
            name: 'Our World and Our People',
            availableStreamIds: {52},
          ),
        ],
        academicYearId: 1,
        academicYearName: '2026-2027',
        termId: 2,
        termName: 'Second Term',
        termSequence: 2,
        termClosed: false,
      );

  @override
  Future<List<Map<String, dynamic>>> getAssessments({
    required String customSchoolId,
    required int streamId,
    required int term,
    required int academicYearId,
  }) async => [
    for (int i = 0; i < (streamId == 41 ? 1 : 4); i++)
      {
        'assessmentId': 'A$streamId-$i',
        'createdAt': streamId == 41
            ? '2027-01-20T10:00:00'
            : [2027, 1, 21, 10, i],
        'title': 'Assignment $i',
        'streamId': streamId,
        'subjectName': 'Mathematics',
        'totalStudents': 3,
        'scoresEntered': 3,
        'maxScore': i == 0 ? 5 : null,
        'status': 'COMPLETE',
      },
  ];

  @override
  Future<Map<String, dynamic>> getStreamReportReadiness({
    required String customSchoolId,
    required int streamId,
    required int term,
    required int academicYearId,
    int? academicTermId,
  }) async {
    await readinessDelay;
    return {
      'totalStudents': 3,
      'studentReadinessDetails': [
        for (int i = 0; i < 3; i++)
          {
            'customStudentId': 'S$i',
            'studentName': 'Student $i',
            'reportStatus': i == 0 ? 'GENERATED' : 'NOT_GENERATED',
            'assessmentDataReady': true,
            'evaluationReady': true,
            'classTeacherCommentReady': true,
            'canGenerateReport': true,
          },
      ],
      'subjectBreakdown': [
        for (int i = 0; i < 6; i++)
          {
            'subjectName': 'Subject $i',
            'assessmentBreakdown': {
              'KG_OBSERVATION': {
                'exists': true,
                'totalStudents': 3,
                'studentsScored': streamId == 41 && i == 0 ? 2 : 3,
              },
            },
          },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> getTermEvaluationDashboard({
    required String schoolId,
    required int termId,
  }) async => {};

  @override
  Future<List<Map<String, dynamic>>> getReportCardRemarks({
    required String customSchoolId,
    required int termId,
  }) async => [
    {'customStudentId': 'S0', 'promotedTo': 'Grade 1'},
  ];

  @override
  Future<List<Map<String, dynamic>>> getStreamGrades({
    required String customSchoolId,
    required int streamId,
    required int term,
    required int academicYearId,
  }) async => [];

  @override
  Future<List<Map<String, dynamic>>> getReportCorrections({
    required String customSchoolId,
    String? status,
    String? studentId,
  }) async => [];

  @override
  Future<List<Map<String, dynamic>>> getStudentEvaluations({
    required String customStudentId,
    required int termId,
  }) async => [];
}

void main() {
  testWidgets('bulk progression includes ready pupils before generation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CompleteAssessmentWorkflow(
            api: _KgDashboardApi(),
            schoolName: 'SMA School',
            term: 'Second Term',
            academicYear: '2026-2027',
            customSchoolId: 'SCH',
            accessToken: 'test',
            viewerName: 'Test Administrator',
            viewerRole: 'Administrator',
            openFinalReportsOnLoad: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open class').last);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('select-all-visible-report-students')),
    );
    await tester.pumpAndSettle();
    expect(find.text('3 selected'), findsOneWidget);
    expect(find.text('Generate (2)'), findsOneWidget);
    expect(find.text('Publish (0)'), findsOneWidget);
    final selectAll = find.byKey(
      const ValueKey('select-all-visible-report-students'),
    );
    final rowCheckbox = find.descendant(
      of: find.byKey(const ValueKey('report-card-row-S0')),
      matching: find.byType(Checkbox),
    );
    expect(
      tester.getCenter(selectAll).dx,
      closeTo(tester.getCenter(rowCheckbox).dx, 0.5),
    );
    expect(
      tester.getCenter(selectAll).dy,
      tester.getCenter(find.text('Generate (2)')).dy,
    );
    expect(
      tester.getCenter(find.text('All Students')).dy,
      lessThan(tester.getCenter(selectAll).dy),
    );
    expect(
      tester.getCenter(find.text('Refresh')).dy,
      lessThan(tester.getCenter(selectAll).dy),
    );
    await tester.tap(find.text('Set Progression (3)'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('2 of 3 students need a decision'),
      findsOneWidget,
    );
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
  });

  testWidgets(
    'admin dashboard shows school totals and one latest assessment per section',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _KgDashboardApi();
      Widget workflow(int revision) => CompleteAssessmentWorkflow(
        key: ValueKey(revision),
        api: api,
        schoolName: 'SMA School',
        term: 'Second Term',
        academicYear: '2026-2027',
        customSchoolId: 'SCH',
        accessToken: 'test',
        viewerName: 'Test Administrator',
        viewerRole: 'Administrator',
      );
      final revision = ValueNotifier(0);
      addTearDown(revision.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<int>(
              valueListenable: revision,
              builder: (_, value, _) => workflow(value),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('AVG SCORE'), findsNothing);
      expect(find.text('15 of 15 entries recorded'), findsOneWidget);
      expect(find.text('Assignment 3'), findsOneWidget);
      expect(find.text('Assignment 1'), findsNothing);
      expect(find.text('21 Jan 2027'), findsOneWidget);
      expect(find.text('20 Jan 2027'), findsOneWidget);
      expect(find.text('KG1 - Section 1'), findsOneWidget);
      expect(find.text('KG2 - Section 1'), findsOneWidget);
      await tester.tap(find.text('Manage Assessments'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('KG1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('KG2').last);
      await tester.pumpAndSettle();
      final readiness = Completer<void>();
      api.readinessDelay = readiness.future;
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('KG2 - Section 1'), findsOneWidget);
      expect(find.text('Review term progress'), findsOneWidget);
      expect(find.text('Across 2 classes'), findsNothing);
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      readiness.complete();
      await tester.pumpAndSettle();
      for (int i = 0; i < 2; i++) {
        expect(find.text('Assessment Dashboard'), findsOneWidget);
        expect(find.text('15 of 15 entries recorded'), findsOneWidget);
        expect(find.text('FINAL SUBJECT RATINGS'), findsNothing);
        for (final metric in ['ACTIVE ASSESSMENTS', 'FULLY GRADED']) {
          expect(
            find.descendant(
              of: find.byKey(ValueKey(metric)),
              matching: find.text('5'),
            ),
            findsOneWidget,
          );
        }
        revision.value++;
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'KG assignments guide teachers to name the language in the title',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final stream in [41, 52]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CompleteAssessmentWorkflow(
                key: ValueKey(stream),
                initialStreamId: stream,
                api: _KgDashboardApi(),
                schoolName: 'SMA School',
                term: 'Second Term',
                academicYear: '2026-2027',
                customSchoolId: 'SCH',
                accessToken: 'test',
                viewerName: 'Test Administrator',
                viewerRole: 'Administrator',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('New Assessment'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Select Subject'));
        await tester.pumpAndSettle();
        expect(find.text('Our World and Our People'), findsOneWidget);
        await tester.tap(find.text('Language and Literacy'));
        await tester.pumpAndSettle();
        expect(
          find.text('Include the language and skill in the title.'),
          findsOneWidget,
        );
        expect(find.text('Learning indicators (optional)'), findsOneWidget);
        await tester.enterText(
          find.byType(TextFormField).first,
          'Ga – naming objects',
        );
        expect(find.text('Ga – naming objects'), findsOneWidget);
      }
    },
  );

  Future<void> pumpWorkflow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CompleteAssessmentWorkflow(
            schoolName: 'SMA School',
            term: 'Term 1',
            academicYear: '2024 Academic Year',
            customSchoolId: '',
            accessToken: null,
            viewerName: 'Test Administrator',
            viewerRole: 'Administrator',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpTeacherWorkflow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CompleteAssessmentWorkflow(
            schoolName: 'SMA School',
            term: 'First Term',
            academicYear: '2026-2027',
            customSchoolId: '',
            accessToken: null,
            viewerName: 'Sena Owusu',
            viewerRole: 'CLASS_TEACHER',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('does not render fabricated assessment records', (tester) async {
    await pumpWorkflow(tester);

    expect(find.text('ACTIVE ASSESSMENTS'), findsOneWidget);
    expect(find.text('CAT 1 – Number & Algebra'), findsNothing);
    expect(find.text('Environmental Science Project'), findsNothing);
    expect(find.text('Ama Boateng'), findsNothing);
    expect(find.text('Student Evaluations'), findsNothing);
  });

  testWidgets('requires a real school before opening assessment data', (
    tester,
  ) async {
    await pumpWorkflow(tester);

    await tester.tap(find.text('Manage Assessments').first);
    await tester.pumpAndSettle();

    expect(
      find.text('A school must be selected before loading assessments.'),
      findsOneWidget,
    );
  });

  testWidgets('teacher dashboard contains the full assessment register', (
    tester,
  ) async {
    await pumpTeacherWorkflow(tester);

    expect(find.text('My Assessments'), findsOneWidget);
    expect(find.text('Assessment register'), findsOneWidget);
    expect(find.text('New Assessment'), findsOneWidget);
    expect(find.text('Check grading requirements'), findsOneWidget);
    expect(find.text('Quick Actions'), findsNothing);
    expect(find.text('My Recent Assessments'), findsNothing);
    expect(find.text('Assessment Completion'), findsNothing);
    expect(
      find.byKey(const ValueKey('grading-requirements-banner')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('grading-requirements-loading')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('grading-requirements-unavailable')),
      findsNothing,
    );

    await tester.tap(find.text('Check grading requirements'));
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    expect(
      find.descendant(
        of: dialog,
        matching: find.text('Grading requirements not met'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Required assessments')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Score entry')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('View details')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Incomplete')),
      findsNWidgets(2),
    );
    expect(
      find.descendant(
        of: dialog,
        matching: find.text(
          'No grading requirements are available for this class yet.',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.textContaining('evaluation')),
      findsNothing,
    );
    expect(
      find.descendant(of: dialog, matching: find.textContaining('progression')),
      findsNothing,
    );
  });

  testWidgets('assessment filters allow multiple selections', (tester) async {
    await pumpTeacherWorkflow(tester);

    await tester.tap(find.text('All Types'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Class Exercise'));
    await tester.tap(find.text('Homework'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(find.text('2 types selected'), findsOneWidget);
    expect(find.text('Clear all'), findsOneWidget);

    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();

    expect(find.text('All Types'), findsOneWidget);
    expect(find.text('Clear all'), findsNothing);
  });
}
