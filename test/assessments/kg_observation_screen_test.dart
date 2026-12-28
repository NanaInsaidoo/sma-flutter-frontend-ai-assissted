import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_management_app/src/assessments/data/assessment_api_client.dart';
import 'package:school_management_app/src/assessments/presentation/kg_observation_screen.dart';

class FakeKgApi extends AssessmentApiClient {
  FakeKgApi({
    this.locked = false,
    this.closed = false,
    this.fail = false,
    this.early = false,
    this.twoSubjects = false,
  }) : super(accessToken: 'test');
  final bool locked;
  final bool closed;
  final bool fail;
  final bool early;
  final bool twoSubjects;
  int? savedSubject;
  String motorNote = '';
  String? lastReason;
  List<Map<String, dynamic>> saved = [];
  final otherRows = <Map<String, dynamic>>[];
  Map<String, dynamic> row = {
    'studentId': 'STU-1',
    'studentName': 'Ama Test',
    'rating': null,
    'observation': '',
  };
  @override
  Future<AssessmentFormSetup> getFormSetup(String school) async =>
      AssessmentFormSetup(
        streams: const [
          AssessmentStreamOption(
            id: 5,
            gradeLevelId: 1,
            gradeName: 'KG1',
            streamName: 'A',
            studentCount: 1,
          ),
        ],
        gradeLevels: const [
          AssessmentGradeLevelOption(
            id: 1,
            name: 'KG1',
            status: 'ACTIVE',
            displayOrder: 1,
          ),
        ],
        subjects: [
          if (twoSubjects)
            const AssessmentSubjectOption(
              id: 8,
              gradeLevelId: 1,
              name: 'Literacy',
              availableStreamIds: {5},
            ),
          const AssessmentSubjectOption(
            id: 7,
            gradeLevelId: 1,
            name: 'Mathematics',
            availableStreamIds: {5},
          ),
        ],
        academicYearId: 2,
        academicYearName: '2026-2027',
        termId: 9,
        termName: 'First Term',
        termSequence: 1,
        termClosed: closed,
        teachingStartDate: early ? DateTime(2099, 1, 1) : null,
      );
  @override
  Future<Map<String, dynamic>> getHandbookReference() async => {
    'kgRatings': [
      {
        'code': 'G',
        'label': 'Gold',
        'description': 'Independent and flexible application',
      },
      {
        'code': 'S',
        'label': 'Silver',
        'description': 'Sufficient independent application',
      },
      {
        'code': 'B',
        'label': 'Bronze',
        'description': 'Needs guidance or ongoing help',
      },
      {
        'code': 'N',
        'label': 'Not assessed',
        'description': 'Too little evidence to rate the pupil',
      },
    ],
  };
  @override
  Future<List<Map<String, dynamic>>> getKgObservations({
    required String schoolId,
    required int streamId,
    required int subjectId,
    required int term,
    required int academicYearId,
  }) async => [
    {...row, 'reportGenerated': locked, if (subjectId == 8) 'rating': 'S'},
    ...otherRows,
  ];
  @override
  Future<Map<String, dynamic>> getKgMotorNote({
    required String schoolId,
    required int streamId,
    required String studentId,
    required int term,
    required int academicYearId,
  }) async => {'observation': motorNote, 'reportGenerated': locked};

  @override
  Future<void> saveKgMotorNote({
    required String schoolId,
    required int streamId,
    required String studentId,
    required int term,
    required int academicYearId,
    required String observation,
    String? vacationOverrideReason,
  }) async {
    expect(studentId, 'STU-1');
    expect(streamId, 5);
    motorNote = observation;
  }

  @override
  Future<void> saveKgObservations({
    required String schoolId,
    required int streamId,
    required int subjectId,
    required int term,
    required int academicYearId,
    required List<Map<String, dynamic>> entries,
    String? vacationOverrideReason,
  }) async {
    lastReason = vacationOverrideReason;
    expect(schoolId, 'SCH');
    expect(streamId, 5);
    savedSubject = subjectId;
    expect(term, 1);
    expect(academicYearId, 2);
    if (fail) {
      throw const AssessmentApiException(
        'The term was closed while you were editing.',
      );
    }
    saved = entries;
    if (subjectId == 7) row = {...row, ...entries.single};
  }
}

void main() {
  Future<void> start(
    WidgetTester tester,
    FakeKgApi api, {
    ValueChanged<AssessmentStreamOption>? onReviewClass,
  }) async {
    tester.view.physicalSize = const Size(1100, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: KgObservationScreen(
          api: api,
          schoolId: 'SCH',
          onReviewClass: onReviewClass,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    String pupil = 'STU-1',
    int subject = 7,
  }) async {
    final cell = find.byKey(ValueKey('kg-cell-$pupil-$subject'));
    await tester.ensureVisible(cell);
    await tester.tap(cell);
    await tester.pumpAndSettle();
  }

  Future<void> edit(WidgetTester tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('kg-rating-STU-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gold').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('kg-note-STU-1')),
      'Counts objects independently',
    );
    await tester.pump();
  }

  testWidgets('phone layout opens a specific pupil and subject', (
    tester,
  ) async {
    final api = FakeKgApi(twoSubjects: true);
    api.otherRows.add({
      'studentId': 'STU-2',
      'studentName': 'Second Child',
      'rating': 'S',
      'observation': 'Needs a prompt',
      'work': [
        {'title': 'Reading aloud', 'observation': 'Read with help'},
      ],
    });
    await start(tester, api);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await open(tester, pupil: 'STU-2', subject: 8);
    expect(find.text('Second Child · Literacy'), findsOneWidget);
    expect(find.text('Score / Observation'), findsOneWidget);
    expect(find.text('Observation only'), findsOneWidget);
    expect(find.text('Needs a prompt'), findsOneWidget);
    expect(find.byKey(const ValueKey('kg-note-STU-1')), findsNothing);
  });

  testWidgets(
    'motor notes can be saved and reopened without affecting ratings',
    (tester) async {
      final api = FakeKgApi();
      await start(tester, api, onReviewClass: (_) {});
      final motor = find.byKey(const ValueKey('kg-motor-STU-1'));
      await tester.tap(motor);
      await tester.pumpAndSettle();
      expect(find.text('Final subject rating'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('kg-note-STU-1')),
        'Balances on one foot.',
      );
      await tester.tap(find.text('Save observation'));
      await tester.pumpAndSettle();
      expect(api.motorNote, 'Balances on one foot.');
      expect(api.saved, isEmpty);
      expect(find.text('0 of 1'), findsNWidgets(2));
      await tester.tap(motor);
      await tester.pumpAndSettle();
      expect(find.text('Balances on one foot.'), findsOneWidget);
    },
  );

  testWidgets('only saved ratings count toward class review', (tester) async {
    final api = FakeKgApi(twoSubjects: true);
    int? reviewStream;
    await start(
      tester,
      api,
      onReviewClass: (stream) => reviewStream = stream.id,
    );
    final button = find.widgetWithText(FilledButton, 'Submit class for review');
    expect(find.text('1 of 2'), findsOneWidget);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await edit(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.saved, isEmpty);
    expect(find.text('1 of 2'), findsOneWidget);
    await edit(tester);
    await tester.tap(find.text('Save rating'));
    await tester.pumpAndSettle();
    expect(api.savedSubject, 7);
    expect(find.text('2 of 2'), findsOneWidget);
    expect(find.text('Complete'), findsOneWidget);
    expect(find.text('Silver'), findsNWidgets(2));
    await tester.tap(button);
    expect(reviewStream, 5);
  });

  testWidgets('Not assessed needs its own reason and completes the subject', (
    tester,
  ) async {
    final api = FakeKgApi(early: true);
    api.row['observation'] = 'Previous report comment';
    await start(tester, api);
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('kg-rating-STU-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not assessed').last);
    await tester.pumpAndSettle();
    final reason = find.byKey(const ValueKey('kg-unassessed-STU-1'));
    expect(tester.widget<TextField>(reason).controller!.text, isEmpty);
    await tester.enterText(
      find.widgetWithText(TextField, 'Reason for early recording'),
      'Orientation review',
    );
    await tester.enterText(reason, '   ');
    await tester.tap(find.text('Save rating'));
    await tester.pumpAndSettle();
    expect(api.saved, isEmpty);
    expect(
      find.text('Explain why the pupil was not assessed.'),
      findsOneWidget,
    );
    await tester.enterText(reason, '  Joined after the last activity.  ');
    await tester.tap(find.text('Save rating'));
    await tester.pumpAndSettle();
    expect(api.saved.single['rating'], 'N');
    expect(api.saved.single['observation'], 'Joined after the last activity.');
    expect(api.lastReason, 'Orientation review');
    expect(find.text('Complete'), findsOneWidget);
    expect(find.text('1 of 1'), findsNWidgets(2));
    expect(find.text('0'), findsNWidgets(3));
    await open(tester);
    expect(
      tester.widget<TextField>(reason).controller!.text,
      'Joined after the last activity.',
    );
    await tester.tap(find.byKey(const ValueKey('kg-rating-STU-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Silver').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('kg-note-STU-1')), findsOneWidget);
    expect(find.text('Joined after the last activity.'), findsNothing);
  });

  testWidgets('term review shows the work alongside the final rating', (
    tester,
  ) async {
    final api = FakeKgApi();
    api.row['work'] = [
      {
        'title': 'Counting',
        'score': 0,
        'maxScore': 5,
        'observation': 'Needed help',
      },
      {'title': 'Sharing', 'observation': 'Shared independently'},
    ];
    await start(tester, api);
    await open(tester);
    expect(find.text('Work this term'), findsOneWidget);
    expect(find.text('Score / Observation'), findsOneWidget);
    expect(find.text('Counting'), findsOneWidget);
    expect(find.text('0 / 5'), findsOneWidget);
    expect(find.text('Needed help'), findsOneWidget);
    expect(find.text('Shared independently'), findsOneWidget);
    expect(find.text('Final subject rating'), findsOneWidget);
  });

  testWidgets('teacher selects a qualitative rating and saves an observation', (
    tester,
  ) async {
    final api = FakeKgApi();
    await start(tester, api);
    await edit(tester);
    await tester.ensureVisible(find.text('Save rating'));
    await tester.tap(find.text('Save rating'));
    await tester.pumpAndSettle();
    expect(api.saved.single, {
      'studentId': 'STU-1',
      'rating': 'G',
      'observation': 'Counts objects independently',
    });
    expect(find.text('Complete'), findsOneWidget);
    await open(tester);
    expect(find.text('HP'), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('kg-note-STU-1')))
          .controller!
          .text,
      'Counts objects independently',
    );
  });
  testWidgets('generated reports lock ratings and observation text', (
    tester,
  ) async {
    await start(tester, FakeKgApi(locked: true));
    await open(tester);
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const ValueKey('kg-rating-STU-1')),
          )
          .onChanged,
      isNull,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('kg-note-STU-1')))
          .readOnly,
      isTrue,
    );
  });
  testWidgets('closed terms are read only', (tester) async {
    await start(tester, FakeKgApi(closed: true));
    expect(
      find.text('This term is closed. Ratings are read only.'),
      findsOneWidget,
    );
    await open(tester);
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const ValueKey('kg-rating-STU-1')),
          )
          .onChanged,
      isNull,
    );
  });
  testWidgets('failed save preserves edits and shows the server explanation', (
    tester,
  ) async {
    await start(tester, FakeKgApi(fail: true));
    await edit(tester);
    await tester.ensureVisible(find.text('Save rating'));
    await tester.tap(find.text('Save rating'));
    await tester.pumpAndSettle();
    expect(
      find.text('The term was closed while you were editing.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('kg-note-STU-1')))
          .controller!
          .text,
      'Counts objects independently',
    );
  });
  testWidgets('early observations require a reason and send it to the server', (
    tester,
  ) async {
    final api = FakeKgApi(early: true);
    await start(tester, api);
    await edit(tester);
    final reason = find.widgetWithText(TextField, 'Reason for early recording');
    final input = tester.widget<TextField>(reason);
    expect(input.controller!.text, isEmpty);
    expect(
      input.decoration!.floatingLabelBehavior,
      FloatingLabelBehavior.always,
    );
    expect(input.decoration!.hintText, isNotEmpty);
    await tester.ensureVisible(find.text('Save rating'));
    await tester.tap(find.text('Save rating'));
    await tester.pumpAndSettle();
    expect(api.saved, isEmpty);
    expect(find.text('Enter at least 5 characters.'), findsOneWidget);
    await tester.enterText(reason, 'A recorded development observation');
    await tester.ensureVisible(find.text('Save rating'));
    await tester.tap(find.text('Save rating'));
    await tester.pumpAndSettle();
    expect(api.lastReason, 'A recorded development observation');
    expect(api.saved, hasLength(1));
  });
}
