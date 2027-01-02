import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/assessments/data/assessment_api_client.dart';
import 'package:school_management_app/src/assessments/presentation/assessment_workflow_screen.dart';
import 'package:school_management_app/src/assessments/presentation/make_up_assessment.dart';

class _KgDashboardApi extends AssessmentApiClient {
  _KgDashboardApi({this.termSequence = 2}) : super(accessToken: 'test');
  final int termSequence;
  bool allGenerated = false;
  final published = <String>[];

  @override
  Future<Map<String, dynamic>> publishStudentReportCard({
    required String customSchoolId,
    required String customStudentId,
    required int termId,
    required int term,
    required int academicYearId,
    required String publishedBy,
  }) async {
    published.add(customStudentId);
    return {};
  }

  String get termName => switch (termSequence) {
    1 => 'First Term',
    3 => 'Third Term',
    _ => 'Second Term',
  };
  final progressionSaves = <String>[];
  final headComments = <String, String>{};
  final regenerated = <String>[];
  bool teacherReady = true;

  @override
  Future<Map<String, dynamic>> saveHeadTeacherComment({
    required String customSchoolId,
    required String studentId,
    required int termId,
    required String comment,
    required String expectedComment,
    required bool regenerate,
  }) async {
    expect(customSchoolId, 'SCH');
    expect(termId, 2);
    expect(expectedComment, headComments[studentId] ?? '');
    expect(regenerate, studentId == 'S0');
    headComments[studentId] = comment;
    return {
      'customStudentId': studentId,
      'headTeacherRemarks': comment,
      if (studentId == 'S0') 'promotedTo': 'Grade 1',
    };
  }

  @override
  Future<Map<String, dynamic>> generateStreamReports({
    required String customSchoolId,
    required int streamId,
    required int term,
    required int academicYearId,
    required String generatedBy,
    List<String> customStudentIds = const [],
    String? vacationOverrideReason,
  }) async {
    regenerated.addAll(customStudentIds);
    return {
      'generationResults': {'reportsGenerated': customStudentIds.length},
      'failedStudents': [],
    };
  }

  Future<void>? readinessDelay;

  @override
  Future<Map<String, dynamic>> saveReportProgression({
    required String customSchoolId,
    required String studentId,
    required int termId,
    required String decision,
  }) async {
    progressionSaves.add(studentId);
    return {};
  }

  @override
  Future<AssessmentFormSetup> getFormSetup(String customSchoolId) async =>
      AssessmentFormSetup(
        streams: const [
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
        gradeLevels: const [
          AssessmentGradeLevelOption(id: 1, name: 'KG1', status: 'ACTIVE'),
          AssessmentGradeLevelOption(id: 2, name: 'KG2', status: 'ACTIVE'),
          AssessmentGradeLevelOption(id: 3, name: 'Basic 1', status: 'ACTIVE'),
        ],
        subjects: const [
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
        termName: termName,
        termSequence: termSequence,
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
            'reportStatus': allGenerated || i == 0
                ? 'GENERATED'
                : 'NOT_GENERATED',
            'assessmentDataReady': true,
            'evaluationReady': teacherReady,
            'classTeacherCommentReady': teacherReady,
            'canGenerateReport': teacherReady,
          },
      ],
      'subjectBreakdown': [
        for (int i = 0; i < 6; i++)
          {
            'subjectId': 101 + i,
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
    {
      'customStudentId': 'S0',
      'promotedTo': 'Grade 1',
      'headTeacherRemarks': headComments['S0'],
    },
    for (final entry in headComments.entries)
      if (entry.key != 'S0')
        {'customStudentId': entry.key, 'headTeacherRemarks': entry.value},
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
  Future<Map<String, dynamic>> getStudentReportCard({
    required String customSchoolId,
    required String customStudentId,
    required int termId,
    required int academicYearId,
  }) async => {
    'conductItems': [
      {'criterion': 'Homework Habits', 'rating': 'Excellent'},
      {'criterion': 'Attentiveness', 'rating': 'Good'},
      {'criterion': 'Teamwork', 'rating': 'Not observed'},
      {'criterion': 'Class Participation', 'rating': 'Good'},
      {'criterion': 'Respect & Discipline', 'rating': 'Needs improvement'},
      {'criterion': 'Neatness', 'rating': 'Needs improvement'},
    ],
  };

  @override
  Future<List<Map<String, dynamic>>> getStudentEvaluations({
    required String customStudentId,
    required int termId,
  }) async => [];
}

class _JhsDashboardApi extends _KgDashboardApi {
  _JhsDashboardApi({required super.termSequence});

  @override
  Future<List<Map<String, dynamic>>> getReportCardRemarks({
    required String customSchoolId,
    required int termId,
  }) async => [];

  @override
  Future<AssessmentFormSetup> getFormSetup(String customSchoolId) async =>
      AssessmentFormSetup(
        streams: const [
          AssessmentStreamOption(
            id: 52, gradeLevelId: 2, gradeName: 'JHS 3',
            streamName: 'Section 1', studentCount: 3,
          ),
        ],
        gradeLevels: const [
          AssessmentGradeLevelOption(id: 2, name: 'JHS 3', status: 'ACTIVE', finalGrade: true),
        ],
        subjects: const [],
        academicYearId: 1,
        academicYearName: '2026-2027',
        termId: 2,
        termName: termName,
        termSequence: termSequence,
        termClosed: false,
      );
}

void main() {
  testWidgets('make-up only offers missing students and saves a linked score', (tester) async {
    final api = AssessmentApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(jsonEncode({
            'assessment': {},
            'scores': [
              {'studentId': 'S1', 'firstName': 'Sam'},
              {'studentId': 'S2', 'firstName': 'Ama', 'score': 10},
              {'studentId': 'S3', 'firstName': 'Yaw', 'makeUpId': 2},
            ],
          }), 200);
        }
        final body = jsonDecode(request.body);
        if (request.method == 'POST') {
          expect(body['studentIds'], ['S1']);
          return http.Response(jsonEncode({'id': 7, 'date': [2026, 12, 31], 'studentIds': ['S1']}), 201);
        }
        expect(request.url.path, endsWith('/make-ups/7/scores'));
        expect(body['scores'].single['score'], 18);
        expect(body['scores'].single['studentId'], 'S1');
        return http.Response('{}', 200);
      }),
    );
    var refreshed = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MakeUpPanel(
      api: api, school: 'SCH', assessment: 'ASM-1', title: 'CAT 1', subject: 'Mathematics',
      originalDate: DateTime(2026, 12, 31), teachingStart: null,
      maxScore: 25, makeUps: const [], closed: false,
      onChanged: () async { refreshed = true; },
    ))));
    await tester.tap(find.byTooltip('How make-ups work'));
    await tester.pumpAndSettle();
    expect(find.text('How make-ups work'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create make-up'));
    await tester.pumpAndSettle();
    expect(find.text('Ama'), findsNothing);
    expect(find.text('Yaw'), findsNothing);
    await tester.tap(find.text('Sam'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create make-up'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '18');
    await tester.tap(find.text('Save results'));
    await tester.pumpAndSettle();
    expect(refreshed, isTrue);
  });

  Future<void> openReportClass(WidgetTester tester, _KgDashboardApi api) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CompleteAssessmentWorkflow(
            api: api,
            schoolName: 'SMA School',
            term: api.termName,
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
  }

  Future<void> chooseProgression(
    WidgetTester tester, [
    String decision = 'Basic 1',
  ]) async {
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(DropdownButtonFormField<String>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(decision).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply decision'));
    await tester.pumpAndSettle();
  }

  testWidgets('JHS 3 section graduation requires Third Term and confirmation', (tester) async {
    for (final sequence in [2, 3]) {
      final api = _JhsDashboardApi(termSequence: sequence);
      await openReportClass(tester, api);
      await tester.tap(find.text('Set Progression'));
      await tester.pumpAndSettle();
      await chooseProgression(tester, 'Graduate');
      expect(api.progressionSaves, isEmpty);
      if (sequence == 2) {
        expect(find.text('Graduation unavailable'), findsOneWidget);
        await tester.tap(find.text('OK'));
      } else {
        expect(find.text('Graduate from school?'), findsOneWidget);
        await tester.tap(find.text('Confirm graduation'));
      }
      await tester.pumpAndSettle();
      expect(api.progressionSaves.length, sequence == 3 ? 3 : 0);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
    'headmaster comments can be added, read and edited before generation',
    (tester) async {
      final api = _KgDashboardApi();
      await openReportClass(tester, api);
      final strip = find.byKey(const ValueKey('head-comment-S1'));
      final field = find.byType(TextFormField);
      expect(
        find.text('0 of 3 students have headmaster comments'),
        findsOneWidget,
      );
      expect(find.text('Add comment'), findsNWidgets(3));
      await tester.ensureVisible(strip);
      await tester.tap(strip);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Student 1'),
        ),
        findsOneWidget,
      );
      expect(find.text('0/140'), findsOneWidget);
      await tester.enterText(field, 'A good term. Keep it up.');
      await tester.pump();
      expect(find.text('24/140'), findsOneWidget);
      await tester.tap(find.text('Save comment'));
      await tester.pumpAndSettle();
      expect(find.text('“A good term. Keep it up.”'), findsOneWidget);
      expect(
        find.text('1 of 3 students have headmaster comments'),
        findsOneWidget,
      );
      expect(find.text('Generate Results (2)'), findsOneWidget);
      await tester.tap(find.byTooltip('Edit comment'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextFormField>(field).initialValue,
        'A good term. Keep it up.',
      );
      await tester.enterText(field, 'Cancelled change');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(api.headComments['S1'], 'A good term. Keep it up.');
      await tester.tap(strip);
      await tester.pumpAndSettle();
      await tester.enterText(field, 'A good term.\n' * 12);
      await tester.pump();
      expect(find.text('140/140'), findsOneWidget);
      await tester.tap(find.text('Save comment'));
      await tester.pumpAndSettle();
      expect(api.headComments['S1']!.length, 140);
      expect(find.text('Show more'), findsOneWidget);
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.text('Show less'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Refresh'));
      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();
      expect(
        find.text('1 of 3 students have headmaster comments'),
        findsOneWidget,
      );
      tester.view.physicalSize = const Size(620, 1000);
      await tester.pumpAndSettle();
      await tester.ensureVisible(strip);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: strip, matching: find.text('HEADMASTER’S COMMENT')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(field, '');
      await tester.tap(find.text('Save comment'));
      await tester.pumpAndSettle();
      expect(
        find.text('0 of 3 students have headmaster comments'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'student report shows readable locked remarks and stacked evaluation ratings',
    (tester) async {
      final api = _KgDashboardApi()..headComments['S0'] = 'Keep it up.';
      await openReportClass(tester, api);
      await tester.ensureVisible(find.text('View report'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View report'));
      await tester.pumpAndSettle();
      final head = find.byKey(const ValueKey('S0-head-report-remark'));
      final teacher = find.byKey(const ValueKey('S0-class-report-remark'));
      await tester.ensureVisible(head);
      await tester.pumpAndSettle();
      for (final field in [head, teacher]) {
        final editor = tester.widget<TextField>(
          find.descendant(of: field, matching: find.byType(TextField)),
        );
        expect(editor.enabled, isNot(false));
        expect(editor.readOnly, isTrue);
        expect(editor.decoration!.suffixIcon, isA<Icon>());
      }
      expect(tester.widget<TextFormField>(head).initialValue, 'Keep it up.');
      for (final width in [1440.0, 620.0]) {
        tester.view.physicalSize = Size(width, 1000);
        await tester.pumpAndSettle();
        final label = find.text('Respect & Discipline');
        await tester.ensureVisible(label);
        await tester.pumpAndSettle();
        expect(
          tester.getBottomLeft(label).dy,
          lessThan(tester.getTopLeft(find.text('Needs improvement').first).dy),
        );
        expect(tester.getSize(label).width, greaterThan(100));
      }
    },
  );

  testWidgets('a headmaster comment can be saved before a teacher comment', (
    tester,
  ) async {
    final api = _KgDashboardApi()..teacherReady = false;
    await openReportClass(tester, api);
    final strip = find.byKey(const ValueKey('head-comment-S1'));
    await tester.ensureVisible(strip);
    await tester.pumpAndSettle();
    await tester.tap(strip);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Keep it up.');
    await tester.tap(find.text('Save comment'));
    await tester.pumpAndSettle();
    expect(api.headComments['S1'], 'Keep it up.');
    expect(api.regenerated, isEmpty);
    expect(find.text('Generate Results (0)'), findsOneWidget);
  });

  testWidgets(
    'a generated draft prompts before saving and regenerating only that report',
    (tester) async {
      final api = _KgDashboardApi();
      await openReportClass(tester, api);
      final strip = find.byKey(const ValueKey('head-comment-S0'));
      await tester.ensureVisible(strip);
      await tester.pumpAndSettle();
      for (final action in ['Cancel', 'Regenerate report']) {
        await tester.tap(strip);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('This report has already been generated'),
          findsOneWidget,
        );
        await tester.enterText(find.byType(TextFormField), 'A good term.');
        expect(api.headComments, isEmpty);
        expect(api.regenerated, isEmpty);
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
      }
      expect(api.headComments, {'S0': 'A good term.'});
      expect(api.regenerated, ['S0']);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('“A good term.”'), findsOneWidget);
      expect(find.text('Grade 1'), findsOneWidget);
    },
  );

  testWidgets('bulk progression includes ready pupils before generation', (
    tester,
  ) async {
    final api = _KgDashboardApi();
    await openReportClass(tester, api);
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
      find.textContaining('2 of 3 students have no decision'),
      findsOneWidget,
    );
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
    await chooseProgression(tester);
    expect(find.text('Progression outside Third Term'), findsOneWidget);
    expect(find.textContaining('Basic 1 for 2 students'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.progressionSaves, isEmpty);
    expect(find.text('3 selected'), findsOneWidget);
    await tester.tap(find.text('Set Progression (3)'));
    await tester.pumpAndSettle();
    await chooseProgression(tester);
    await tester.tap(find.text('Confirm progression'));
    await tester.pumpAndSettle();
    expect(api.progressionSaves, unorderedEquals(['S1', 'S2']));
  });

  testWidgets('publishing without promotion warns only in Third Term', (
    tester,
  ) async {
    for (final term in [1, 2, 3]) {
      final api = _KgDashboardApi(termSequence: term)..allGenerated = true;
      await openReportClass(tester, api);
      await tester.tap(
        find.byKey(const ValueKey('select-all-visible-report-students')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish (3)'));
      await tester.pumpAndSettle();
      final warning = find.textContaining('without promoting 2 students');
      expect(warning, term == 3 ? findsOneWidget : findsNothing);
      if (term == 3) {
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(api.published, isEmpty);
        await tester.tap(find.text('Publish (3)'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('confirm-bulk-publish')));
      await tester.pumpAndSettle();
      expect(api.published, unorderedEquals(['S0', 'S1', 'S2']));
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
    'Third Term asks before keeping students in their current grade',
    (tester) async {
      final api = _KgDashboardApi(termSequence: 3);
      await openReportClass(tester, api);
      await tester.tap(
        find.byKey(const ValueKey('select-all-visible-report-students')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set Progression (3)'));
      await tester.pumpAndSettle();
      await chooseProgression(tester, 'No progression');
      expect(find.text('Third Term · No progression'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(api.progressionSaves, isEmpty);
    },
  );

  testWidgets(
    'single promotion asks for confirmation only outside Third Term',
    (tester) async {
      for (final term in [1, 2, 3]) {
        final api = _KgDashboardApi(termSequence: term);
        await openReportClass(tester, api);
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('report-card-row-S1')),
            matching: find.byType(Checkbox),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Set Progression (1)'));
        await tester.pumpAndSettle();
        await chooseProgression(tester);
        if (term != 3) {
          expect(find.textContaining('Basic 1 for 1 student'), findsOneWidget);
          expect(api.progressionSaves, isEmpty);
          await tester.tap(find.text('Confirm progression'));
          await tester.pumpAndSettle();
        }
        expect(find.text('Confirm progression'), findsNothing);
        expect(api.progressionSaves, ['S1']);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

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

  testWidgets('subject teacher sees only assigned ratings in the compact row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final workspace = MockClient((request) async {
      expect(request.url.path, endsWith('/teacher-workspace'));
      return http.Response(
        jsonEncode({
          'role': 'SUBJECT_TEACHER',
          'classes': [],
          'subjects': [
            {'streamId': 41, 'subjectId': 101, 'active': true},
          ],
        }),
        200,
      );
    });
    await http.runWithClient(
      () => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CompleteAssessmentWorkflow(
              api: _KgDashboardApi(),
              initialStreamId: 41,
              schoolName: 'SMA School',
              term: 'Second Term',
              academicYear: '2026-2027',
              customSchoolId: 'SCH',
              accessToken: 'test',
              viewerName: 'Subject teacher',
              viewerRole: 'SUBJECT_TEACHER',
            ),
          ),
        ),
      ),
      () => workspace,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('2 of 3  ratings entered'), findsOneWidget);
    expect(find.text('View breakdown'), findsOneWidget);
    expect(find.text('Completed assignments by type'), findsNothing);
    await tester.tap(find.text('View breakdown'));
    await tester.pumpAndSettle();
    expect(find.text('Completed assignments by type'), findsOneWidget);
  });

  testWidgets('teacher dashboard contains the full assessment register', (
    tester,
  ) async {
    await pumpTeacherWorkflow(tester);

    expect(find.text('My Assessments'), findsOneWidget);
    expect(find.text('MY ASSESSMENTS'), findsNothing);
    expect(find.text('AVG SCORE'), findsNothing);
    expect(find.text('All Types'), findsOneWidget);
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
