import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/admissions/data/admissions_api_client.dart';
import 'package:school_management_app/src/students/presentation/students_screen.dart';
import 'package:school_management_app/src/students/data/api_students_repository.dart';
import 'package:school_management_app/src/students/domain/student_models.dart';
import 'package:school_management_app/src/fees/data/fee_api_client.dart';
import 'package:school_management_app/src/fees/domain/class_requirement_models.dart';
import 'package:school_management_app/src/fees/domain/fee_models.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

import 'support/fake_students_repository.dart';

class _LiveReversalStudentsRepository extends FakeStudentsRepository {
  bool reversed = false;

  EnrolledStudent get _record => EnrolledStudent(
    id: 'STU-FA1BC0-9043',
    name: 'Kwame Yaw Asante',
    className: 'JHS 1A',
    gender: 'Male',
    dateOfBirth: DateTime(2015, 3, 15),
    guardianName: 'Kofi Asante',
    guardianRelationship: 'Father',
    guardianPhone: '024 123 4567',
    householdId: 'HH-1042',
    status: EnrolledStudentStatus.active,
    enrolledOn: DateTime(2023, 9, 5),
    newThisTerm: false,
    attendanceRate: 96,
    feeBalance: reversed ? 100 : 75,
    requirementsCompleted: 0,
    requirementsTotal: 0,
    countryOfBirth: 'Ghana',
    cityOfBirth: 'Accra',
    religion: '',
    address: '',
    bloodGroup: '',
    medicalAlerts: const [],
    medicalConditions: const [],
    allergies: const StudentAllergies(),
    vaccinations: const [],
    householdMembers: const [],
    attendance: const [],
    fees: [
      StudentFeeItem(
        id: 501,
        name: 'Tuition',
        amount: 100,
        paid: reversed ? 0 : 25,
      ),
    ],
    feeAdjustments: const [],
    payments: [
      StudentPayment(
        id: 70,
        date: DateTime(2026, 7, 10),
        amount: reversed ? 0 : 25,
        recordedAmount: 25,
        refundedAmount: reversed ? 25 : 0,
        method: 'Cash',
        receiptNumber: 'REC-0070',
        status: reversed ? 'REVERSED' : 'COMPLETED',
      ),
    ],
    paymentReversals: [
      if (reversed)
        StudentPaymentReversal(
          id: 91,
          paymentId: 70,
          paymentReference: 'REC-0070',
          amount: 25,
          status: 'APPROVED',
          reason: 'Payment entered in error',
          requesterName: 'Cashier',
          approverName: 'Administrator',
          decisionReason: 'Approved',
          decidedByName: 'Administrator',
          reversalReference: 'REV-0070',
          createdAt: DateTime(2026, 7, 11),
          decidedAt: DateTime(2026, 7, 11),
        ),
    ],
    requirements: const [],
    documents: const [],
    activity: const [],
    feeTermId: 44,
  );

  @override
  Future<List<EnrolledStudent>> getEnrolledStudents() async => [_record];

  @override
  Future<EnrolledStudent> getStudent(String studentId) async => _record;
}

class _FormerStudentsRepository extends FakeStudentsRepository {
  @override
  Future<List<FormerStudent>> getFormerStudents() async => const [
    FormerStudent(status: 'Graduated', id: 'STU9TABH8WY0G', name: 'Kofi Amoah', grade: 'JHS 3', term: 'Third Term', year: '2026-2027'),
    FormerStudent(status: 'Withdrawn', id: 'STUA123456789', name: 'Ama Addo', grade: 'JHS 3', term: '', year: ''),
  ];
}

void main() {
  Future<void> pumpStudents(
    WidgetTester tester, {
    VoidCallback? onOpenHousehold,
    StudentsRepository repository = const FakeStudentsRepository(),
    bool focusSearchOnLoad = false,
    Future<bool?> Function(BuildContext, EnrolledStudent)? onCollectPayment,
    AdmissionsApiClient? admissionsApi,
    String? viewerRole,
    Size viewportSize = const Size(1600, 1000),
  }) async {
    tester.view.physicalSize = viewportSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StudentsScreen(
            term: 'Term 2',
            academicYear: '2025/26',
            repository: repository,
            onOpenHousehold: onOpenHousehold,
            onCollectPayment: onCollectPayment,
            focusSearchOnLoad: focusSearchOnLoad,
            admissionsApi: admissionsApi,
            customSchoolId: admissionsApi == null ? null : 'SCHOOL',
            viewerRole: viewerRole,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the live register only requests recent rows until search or browse', (tester) async {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      expect(request.url.path, endsWith('/schools/SCH/student-register'));
      final params = request.url.queryParameters;
      final rows = params['search'] == 'Kofi' ? ['Kofi Amoah'] :
          List.generate(params['view'] == 'BROWSE' ? 20 : 5, (i) => 'Student $i');
      return http.Response(jsonEncode({
        'students': [
          for (final name in rows) {
            'id': 'STU-${rows.indexOf(name)}', 'name': name, 'status': 'ACTIVE', 'grade': 'JHS 3',
            'section': 'Section 1', 'subject': 'Science', 'assessedAt': '2026-12-30T12:00:00',
          }
        ],
        'grades': ['JHS 3'],
        'hasNext': params['view'] == 'BROWSE',
      }), 200);
    });
    await pumpStudents(tester, viewerRole: 'ADMINISTRATOR', repository: ApiStudentsRepository(
      customSchoolId: 'SCH', accessToken: 'test', viewerRole: 'ADMINISTRATOR', client: client,
    ));
    expect(requests.single.queryParameters, {'view': 'ASSESSED'});
    expect(tester.widget<DataTable>(find.byType(DataTable)).rows, hasLength(5));
    await tester.enterText(find.byKey(const Key('students-search')), 'Kofi');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['search'], 'Kofi');
    expect(find.text('Kofi Amoah'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    await tester.tap(find.text('Browse all students'));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['view'], 'BROWSE');
    expect(tester.widget<DataTable>(find.byType(DataTable)).rows, hasLength(20));
    await tester.ensureVisible(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['page'], '1');
  });

  testWidgets('Former students search matches names and formatted IDs and shows published reports only', (tester) async {
    await pumpStudents(tester, viewerRole: 'ADMINISTRATOR', repository: _FormerStudentsRepository());
    await tester.tap(find.text('Active students'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Former students').last);
    await tester.pumpAndSettle();
    expect(find.text('View final report'), findsOneWidget);
    expect(find.text('No published final report'), findsOneWidget);
    await tester.tap(find.text('All statuses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Withdrawn').last);
    await tester.pumpAndSettle();
    expect(find.text('Kofi Amoah'), findsNothing);
    expect(find.text('Ama Addo'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'amoah');
    await tester.pump();
    expect(find.text('No former students match your search.'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('All statuses'), findsOneWidget);
    expect(find.text('Ama Addo'), findsOneWidget);
    expect(find.text('Kofi Amoah'), findsOneWidget);
    await tester.tap(find.text('Status').last);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Kofi Amoah')).dy,
        lessThan(tester.getTopLeft(find.text('Ama Addo')).dy));
    await tester.tap(find.text('Status').last);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Kofi Amoah')).dy,
        greaterThan(tester.getTopLeft(find.text('Ama Addo')).dy));
    await tester.enterText(find.byType(TextField), 'amoah');
    await tester.pump();
    expect(find.text('Ama Addo'), findsNothing);
    await tester.enterText(find.byType(TextField), 'STU-9TAB-H8-WY0G');
    await tester.pump();
    expect(find.text('Kofi Amoah'), findsOneWidget);
    await tester.tap(find.text('Former students'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Active students').last);
    await tester.pumpAndSettle();
    expect(find.text('Enrolled students (6)'), findsOneWidget);
  });

  testWidgets('shows enrolled register and filters students', (tester) async {
    await pumpStudents(tester);

    expect(find.text('Students'), findsOneWidget);
    expect(find.text('Enrolled students (6)'), findsOneWidget);
    expect(find.text('Kwame Yaw Asante'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('students-search')), 'Akosua');
    await tester.pump();

    expect(find.text('Enrolled students (1)'), findsOneWidget);
    expect(find.text('Akosua Owusu'), findsOneWidget);
    expect(find.text('Kwame Yaw Asante'), findsNothing);
  });

  testWidgets('keeps the desktop student table compact and fully readable', (
    tester,
  ) async {
    await pumpStudents(tester);

    expect(find.byKey(const Key('students-table-content')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('students-table-content'))).width,
      1440,
    );
    expect(find.text('ITEMS & SUPPLIES'), findsOneWidget);
    expect(find.text('STATUS'), findsOneWidget);
    for (final column in [
      'student',
      'className',
      'guardian',
      'attendance',
      'feeBalance',
      'requirements',
      'status',
    ]) {
      expect(find.byKey(Key('student-sort-$column')), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('sorts the desktop student register in both directions', (
    tester,
  ) async {
    await pumpStudents(tester);

    final abena = find.byKey(const Key('student-row-STU-FA1BC0-3391'));
    final kwame = find.byKey(const Key('student-row-STU-FA1BC0-9043'));
    final esi = find.byKey(const Key('student-row-STU-FA1BC0-9348'));

    expect(tester.getTopLeft(abena).dy, lessThan(tester.getTopLeft(kwame).dy));

    await tester.tap(find.byKey(const Key('student-sort-attendance')));
    await tester.pump();
    expect(tester.getTopLeft(esi).dy, lessThan(tester.getTopLeft(abena).dy));

    await tester.tap(find.byKey(const Key('student-sort-attendance')));
    await tester.pump();
    expect(tester.getTopLeft(abena).dy, lessThan(tester.getTopLeft(esi).dy));
    expect(find.byKey(const Key('students-active-sort-icon')), findsOneWidget);
  });

  testWidgets('uses readable student cards at tablet widths', (tester) async {
    await pumpStudents(tester, viewportSize: const Size(1000, 1000));

    expect(find.byKey(const Key('students-table-content')), findsNothing);
    expect(
      find.byKey(const Key('student-row-STU-FA1BC0-9043')),
      findsOneWidget,
    );
    expect(find.text('JHS 1A'), findsWidgets);
    expect(find.text('Sort: Student'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sorts the compact student register without a desktop table', (
    tester,
  ) async {
    await pumpStudents(tester, viewportSize: const Size(1000, 1000));

    final abena = find.byKey(const Key('student-row-STU-FA1BC0-3391'));
    final esi = find.byKey(const Key('student-row-STU-FA1BC0-9348'));
    await tester.tap(find.byKey(const Key('students-compact-sort-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Attendance').last);
    await tester.pumpAndSettle();

    expect(find.text('Sort: Attendance'), findsOneWidget);
    expect(tester.getTopLeft(esi).dy, lessThan(tester.getTopLeft(abena).dy));

    await tester.tap(find.byKey(const Key('students-sort-direction')));
    await tester.pump();
    expect(tester.getTopLeft(abena).dy, lessThan(tester.getTopLeft(esi).dy));
  });

  testWidgets('uses readable student cards on narrow screens', (tester) async {
    await pumpStudents(tester, viewportSize: const Size(820, 1000));

    expect(find.byKey(const Key('students-table-content')), findsNothing);
    expect(
      find.byKey(const Key('student-row-STU-FA1BC0-9043')),
      findsOneWidget,
    );
    expect(find.text('JHS 1A'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('student register fits a phone viewport', (tester) async {
    await pumpStudents(tester, viewportSize: const Size(390, 1100));

    final subtitle = find.text(
      'Enrolled student register and current-term progress.',
    );
    expect(subtitle, findsOneWidget);
    expect(tester.getSize(subtitle).width, lessThanOrEqualTo(358));
    expect(
      tester.widget<Text>(subtitle).style?.fontSize,
      greaterThanOrEqualTo(16),
    );
    expect(find.byKey(const Key('students-table-content')), findsNothing);
    expect(
      find.byKey(const Key('student-row-STU-FA1BC0-9043')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('focuses student search when opened from a quick action', (
    tester,
  ) async {
    await pumpStudents(tester, focusSearchOnLoad: true);

    final editable = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const Key('students-search')),
        matching: find.byType(EditableText),
      ),
    );
    expect(editable.focusNode.hasFocus, isTrue);
  });

  testWidgets('class teacher gets a focused read-only assigned register', (
    tester,
  ) async {
    final repository = _TeacherBoundaryStudentsRepository();
    await pumpStudents(
      tester,
      repository: repository,
      viewerRole: 'CLASS_TEACHER',
    );

    expect(find.text('My Students'), findsOneWidget);
    expect(find.text('Assigned students (6)'), findsOneWidget);
    expect(find.textContaining('Kofi Asante'), findsOneWidget);
    expect(find.textContaining('Household'), findsNothing);
    expect(find.text('Fee balance'), findsNothing);
    expect(find.text('Items & supplies'), findsNothing);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();

    expect(find.text('Primary guardian contact'), findsOneWidget);
    expect(find.textContaining('Household'), findsNothing);
    expect(find.text('Medical alerts'), findsOneWidget);
    expect(find.text('Edit profile'), findsNothing);
    expect(find.byKey(const Key('change-class-grade')), findsNothing);
    expect(find.byKey(const Key('student-tab-medical')), findsNothing);
    expect(find.byKey(const Key('student-tab-fees')), findsNothing);
    expect(find.byKey(const Key('student-tab-requirements')), findsNothing);
    expect(find.byKey(const Key('student-tab-documents')), findsNothing);
    expect(repository.placementLoads, 0);
    expect(repository.itemReceiptLoads, 0);
  });

  testWidgets('subject teacher cannot see guardian or finance details', (
    tester,
  ) async {
    final repository = _TeacherBoundaryStudentsRepository();
    await pumpStudents(
      tester,
      repository: repository,
      viewerRole: 'SUBJECT_TEACHER',
    );

    expect(find.text('My Students'), findsOneWidget);
    expect(find.textContaining('Kofi Asante'), findsNothing);
    expect(find.textContaining('Household'), findsNothing);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();

    expect(find.text('Primary guardian contact'), findsNothing);
    expect(find.textContaining('Household'), findsNothing);
    expect(find.text('Fee balance'), findsNothing);
    expect(find.text('Items & supplies'), findsNothing);
    expect(find.text('Medical alerts'), findsOneWidget);
    expect(repository.placementLoads, 0);
    expect(repository.itemReceiptLoads, 0);
  });

  testWidgets('opens student profile tabs and returns to register', (
    tester,
  ) async {
    await pumpStudents(tester);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();

    expect(find.text('Personal information'), findsOneWidget);
    expect(find.text('Current-term snapshot'), findsOneWidget);

    await tester.tap(find.byKey(const Key('student-tab-requirements')));
    await tester.pumpAndSettle();
    expect(find.text('Items & supplies progress'), findsOneWidget);
    expect(find.text('Exercise books'), findsOneWidget);
    expect(find.text('Previous term'), findsOneWidget);
    expect(find.textContaining('From Term 1 · 2025/26'), findsOneWidget);

    await tester.tap(find.byKey(const Key('back-to-students')));
    await tester.pumpAndSettle();
    expect(find.text('Enrolled students (6)'), findsOneWidget);
  });

  testWidgets('collect payment quick action returns the selected student', (
    tester,
  ) async {
    EnrolledStudent? selectedStudent;
    await pumpStudents(
      tester,
      onCollectPayment: (_, student) async {
        selectedStudent = student;
        return true;
      },
    );

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();

    expect(find.text('Collect fees'), findsOneWidget);
    await tester.tap(find.byKey(const Key('collect-student-payment')));
    await tester.pump();

    expect(selectedStudent?.id, 'STU-FA1BC0-9043');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('collect-student-payment')), findsOneWidget);
  });

  testWidgets(
    'one Edit profile action opens the editor with all stages available',
    (tester) async {
      final requests = <http.Request>[];
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/record-changes/context')) {
            return http.Response(
              jsonEncode({
                'student': {
                  'customStudentId': 'STU-FA1BC0-9043',
                  'householdId': 1042,
                  'firstName': 'Kwame',
                  'lastName': 'Asante',
                  'status': 'ACTIVE',
                },
                'baseVersion': 'version-1',
                'approvers': [],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/record-changes')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 1,
                  'status': 'APPLIED',
                  'requesterName': 'Admin Two',
                  'createdAt': '2026-12-12',
                  'reason': 'Corrected spelling',
                },
              ]),
              200,
            );
          }
          return http.Response('[]', 200);
        }),
      );
      await pumpStudents(tester, admissionsApi: api);
      await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
      await tester.pumpAndSettle();

      expect(find.text('Edit profile'), findsOneWidget);
      expect(find.text('Edit student'), findsNothing);
      for (final label in [
        'Edit personal details',
        'Edit address',
        'Edit medical details',
        'Edit vaccinations',
        'Edit school history',
        'Edit documents',
      ]) {
        expect(find.text(label), findsNothing);
      }
      final historyAction = find.byTooltip('Change history');
      expect(historyAction, findsOneWidget);
      expect(find.text('Personal information'), findsOneWidget);
      final historyRequests = requests.where(
        (request) => request.url.path.endsWith('/record-changes'),
      );
      expect(historyRequests, isEmpty);
      await tester.tap(historyAction);
      await tester.pumpAndSettle();
      final historyDialog = find.byType(AlertDialog);
      expect(
        find.descendant(
          of: historyDialog,
          matching: find.text('Change history'),
        ),
        findsOneWidget,
      );
      expect(find.text('APPLIED · Admin Two'), findsOneWidget);
      expect(historyRequests, hasLength(1));
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(historyDialog, findsNothing);

      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Student'), findsOneWidget);
      expect(
        find.byKey(const Key('student-edit-approval-notice')),
        findsOneWidget,
      );
      expect(
        find.textContaining('No other authorized administrator is available'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('student-edit-reason')), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      for (var step = 0; step < 6; step++) {
        expect(find.byKey(Key('admission-drawer-step-$step')), findsOneWidget);
      }
      await tester.tap(find.byKey(const Key('admission-drawer-step-2')));
      await tester.pumpAndSettle();
      expect(find.text('Step 3 of 6 — Medical'), findsOneWidget);
      await tester.tap(find.byKey(const Key('admission-drawer-step-0')));
      await tester.pumpAndSettle();
      expect(find.text('Step 1 of 6 — Basic Info'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Edit profile'), findsOneWidget);
      expect(requests.where((request) => request.method != 'GET'), isEmpty);
    },
  );

  testWidgets('reviews and confirms a same-grade stream transfer', (
    tester,
  ) async {
    final repository = _CountingStudentsRepository();
    await pumpStudents(tester, repository: repository);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('change-class-grade')));
    await tester.pumpAndSettle();
    expect(find.text('Change class/grade'), findsWidgets);
    expect(find.byKey(const Key('transfer-student-summary')), findsOneWidget);
    expect(find.byKey(const Key('transfer-from-to')), findsOneWidget);
    expect(find.text('FROM'), findsOneWidget);
    expect(find.text('TO'), findsOneWidget);
    expect(find.text('Transfer type'), findsNothing);
    expect(find.text('Same grade, different stream'), findsNothing);
    expect(find.text('Different grade level'), findsNothing);
    expect(find.text('Select date'), findsOneWidget);
    await tester.tap(find.byKey(const Key('transfer-destination')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('JHS 1 — B').last);
    final transferDate = find.byKey(const Key('transfer-date'));
    await tester.dragFrom(const Offset(800, 500), const Offset(0, -260));
    await tester.pumpAndSettle();
    await tester.ensureVisible(transferDate);
    await tester.tap(transferDate);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Select date'), findsNothing);
    await tester.enterText(
      find.byKey(const Key('transfer-reason')),
      'Move to the other stream.',
    );
    await tester.tap(find.text('Review transfer'));
    await tester.pumpAndSettle();
    expect(find.text('Review transfer'), findsOneWidget);
    expect(find.text('No grade-level fee change is expected.'), findsOneWidget);
    expect(
      repository.lastPreviewInput?.type,
      StudentTransferType.sameGradeDifferentStream,
    );
    await tester.tap(find.text('Confirm transfer'));
    await tester.pumpAndSettle();
    expect(find.text('Student class changed successfully.'), findsOneWidget);
    expect(repository.registerLoads, 2);
  });

  testWidgets('infers a different-grade transfer from the destination', (
    tester,
  ) async {
    final repository = _CountingStudentsRepository();
    await pumpStudents(tester, repository: repository);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('change-class-grade')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('transfer-destination')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('JHS 2 — A').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('transfer-approver')), findsOneWidget);
    await tester.tap(find.byKey(const Key('transfer-approver')));
    await tester.pumpAndSettle();
    final transferApprover = find.widgetWithText(
      RadioListTile<StudentTransferApprover>,
      'Adjoa Mensah',
    );
    await tester.ensureVisible(transferApprover);
    await tester.tap(transferApprover);
    await tester.dragFrom(const Offset(800, 500), const Offset(0, -260));
    await tester.pumpAndSettle();
    final transferDate = find.byKey(const Key('transfer-date'));
    await tester.ensureVisible(transferDate);
    await tester.tap(transferDate);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('transfer-reason')),
      'Promote to the next grade.',
    );
    await tester.tap(find.text('Review transfer'));
    await tester.pumpAndSettle();

    expect(
      repository.lastPreviewInput?.type,
      StudentTransferType.differentGrade,
    );
    expect(
      find.text(
        'Fees will be recalculated only after approval. Existing discounts and waivers will then be cancelled and must be reapplied manually. Payments and receipts remain recorded.',
      ),
      findsOneWidget,
    );
    expect(find.text('Submit for approval'), findsOneWidget);
    await tester.tap(find.text('Submit for approval'));
    await tester.pumpAndSettle();
    expect(
      find.text('Grade-change request submitted for approval.'),
      findsOneWidget,
    );
    expect(repository.registerLoads, 1);
  });

  testWidgets('unfunded destination is labelled and cannot be selected', (
    tester,
  ) async {
    await pumpStudents(tester);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('change-class-grade')));
    await tester.pumpAndSettle();

    expect(find.text('Blocked classes need active fees.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('transfer-destination')));
    await tester.pumpAndSettle();

    final blocked = find.byKey(const Key('blocked-transfer-destination-13'));
    expect(blocked, findsOneWidget);
    expect(find.text('JHS 1 — C'), findsOneWidget);
    expect(find.text('Fees are not active'), findsOneWidget);
    expect(find.text('Blocked'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    await tester.tap(blocked);
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<DropdownButtonFormField<StudentTransferDestination>>(
            find.byKey(const Key('transfer-destination')),
          )
          .initialValue,
      isNull,
    );
  });

  testWidgets('requires the user to choose an effective transfer date', (
    tester,
  ) async {
    await pumpStudents(tester);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('change-class-grade')));
    await tester.pumpAndSettle();

    expect(find.text('Select date'), findsOneWidget);
    await tester.tap(find.byKey(const Key('transfer-destination')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('JHS 1 — B').last);
    await tester.enterText(
      find.byKey(const Key('transfer-reason')),
      'Move to the other stream.',
    );
    await tester.tap(find.text('Review transfer'));
    await tester.pumpAndSettle();

    expect(find.text('Select an effective date.'), findsOneWidget);
    expect(find.text('Review transfer'), findsOneWidget);
  });

  testWidgets('shows medical conditions, allergies, and vaccinations', (
    tester,
  ) async {
    await pumpStudents(tester);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-medical')));
    await tester.pumpAndSettle();

    expect(find.text('Active alerts'), findsOneWidget);
    expect(find.text('Asthma'), findsOneWidget);
    expect(find.text('Peanut allergy'), findsOneWidget);
    expect(find.text('Epilepsy'), findsNothing);
    final checklist = find.text('View all conditions');
    expect(checklist, findsOneWidget);
    await tester.tap(checklist);
    await tester.pumpAndSettle();
    expect(find.text('Epilepsy'), findsOneWidget);
    await tester.tap(checklist);
    await tester.pumpAndSettle();
    expect(find.text('Epilepsy'), findsNothing);
    expect(find.text('Allergies'), findsOneWidget);
    expect(find.text('Peanuts'), findsOneWidget);
    expect(find.text('Vaccination records'), findsOneWidget);
    expect(find.text('Yellow Fever'), findsOneWidget);
  });

  testWidgets('shows missing vaccinations as unanswered from the catalogue', (tester) async {
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/vaccinations/default')) {
          return http.Response(jsonEncode([
            {'id': 1, 'name': 'BCG', 'required': true},
            {'id': 2, 'name': 'OPV 1', 'required': true},
          ]), 200);
        }
        return http.Response('[]', 200);
      }),
    );
    await pumpStudents(tester, admissionsApi: api);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-medical')));
    await tester.pumpAndSettle();
    expect(find.text('BCG'), findsOneWidget);
    expect(find.text('OPV 1'), findsOneWidget);
    expect(find.text('Unanswered'), findsOneWidget);
    expect(find.text('3/6'), findsOneWidget);
  });

  testWidgets('attendance treats uppercase present and late records as attended days', (tester) async {
    await pumpStudents(tester);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-attendance')));
    await tester.pumpAndSettle();
    final presentCard = find.ancestor(
      of: find.text('PRESENT DAYS SHOWN'), matching: find.byType(Card),
    ).first;
    final absentCard = find.ancestor(
      of: find.text('ABSENT DAYS SHOWN'), matching: find.byType(Card),
    ).first;
    expect(find.descendant(of: presentCard, matching: find.text('4')), findsOneWidget);
    expect(find.descendant(of: absentCard, matching: find.text('0')), findsOneWidget);
    expect(find.text('Late'), findsOneWidget);
    expect(find.text('Present'), findsNWidgets(3));
  });

  testWidgets('household header opens household and sibling opens profile', (
    tester,
  ) async {
    var householdOpened = false;
    await pumpStudents(tester, onOpenHousehold: () => householdOpened = true);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();

    final household = find.byKey(const Key('open-student-household'));
    await tester.ensureVisible(household);
    await tester.tap(household);
    expect(householdOpened, isTrue);

    final sibling = find.byKey(const Key('household-member-STU-FA1BC0-3391'));
    await tester.ensureVisible(sibling);
    await tester.tap(sibling);
    await tester.pumpAndSettle();

    expect(find.text('Abena Asante'), findsWidgets);
    expect(find.text('Basic 4B'), findsWidgets);
  });

  testWidgets('shows unified financial activity and creates an adjustment', (
    tester,
  ) async {
    await pumpStudents(tester);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-fees')));
    await tester.pumpAndSettle();

    expect(find.text('ORIGINAL FEES'), findsOneWidget);
    expect(find.text('Financial activity'), findsOneWidget);
    expect(find.text('Fee statement'), findsNothing);
    expect(find.text('Payments & reversals'), findsNothing);
    expect(find.textContaining('Adjustment history'), findsNothing);
    expect(find.text('All types'), findsOneWidget);
    expect(find.text('All statuses'), findsOneWidget);
    expect(find.text('REC-0070'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('REC-0071'), findsOneWidget);
    expect(find.text('REV-0071'), findsOneWidget);
    expect(find.text('Reversed'), findsWidgets);
    final reversalRow = find.byKey(const Key('financial-row-REV-0071'));
    await tester.ensureVisible(reversalRow);
    await tester.tap(reversalRow);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Payment was recorded against the wrong student.'),
      findsOneWidget,
    );
    expect(
      find.text('Sibling discount for two enrolled children'),
      findsWidgets,
    );

    await tester.tap(find.byKey(const Key('create-fee-adjustment')));
    await tester.pumpAndSettle();
    expect(find.text('Create fee adjustment'), findsOneWidget);

    await tester.tap(find.byKey(const Key('save-fee-adjustment')));
    await tester.pumpAndSettle();
    expect(find.text('Select the fee item to adjust'), findsOneWidget);
    expect(find.text('Enter an amount greater than zero'), findsOneWidget);
    expect(find.text('Enter a reason for the adjustment'), findsOneWidget);

    await tester.tap(find.byKey(const Key('adjustment-fee-item')));
    await tester.pumpAndSettle();
    final tuitionOption = find.byKey(const Key('adjustment-fee-option-501'));
    await tester.ensureVisible(tuitionOption);
    await tester.tap(tuitionOption);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('adjustment-amount')), '35.25');
    await tester.pumpAndSettle();
    expect(find.text('−GH₵ 35.25'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('adjustment-reason')),
      'Short-term hardship support',
    );
    final save = find.byKey(const Key('save-fee-adjustment'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      find.text('Select the person who must approve this request'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Select an approver to submit this request, or save it as a draft.',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final approver = find.byKey(const Key('adjustment-approver'));
    await tester.ensureVisible(approver);
    await tester.tap(approver);
    await tester.pumpAndSettle();
    final approverOption = find.widgetWithText(RadioListTile<int>, 'Efua Nyarko');
    await tester.ensureVisible(approverOption);
    await tester.tap(approverOption);
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(find.text('Short-term hardship support'), findsWidgets);
    expect(find.textContaining('Tuition fee'), findsWidgets);
    expect(find.text('Fee adjustment submitted for approval.'), findsOneWidget);
  });

  testWidgets('pending adjustment is visible and editable', (tester) async {
    await pumpStudents(tester);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-fees')));
    await tester.pumpAndSettle();

    expect(find.text('Pending: 1 adjustment'), findsOneWidget);
    expect(find.text('1 pending adjustment'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pending-adjustments-summary')));
    await tester.pumpAndSettle();
    expect(find.text('Financial activity'), findsOneWidget);
    expect(find.text('1 pending adjustment'), findsOneWidget);

    final menu = find.byKey(const Key('adjustment-menu-ADJ-1042-03'));
    expect(menu, findsOneWidget);
    await tester.tap(find.byKey(const Key('adjustment-row-ADJ-1042-03')));
    await tester.pumpAndSettle();
    expect(find.text('Edit fee adjustment'), findsOneWidget);
    expect(find.byKey(const Key('cancel-adjustment-request')), findsOneWidget);
    expect(
      tester
          .widget<FormField<int>>(
            find.byKey(const Key('adjustment-approver')),
          )
          .enabled,
      isTrue,
    );
    expect(find.byKey(const Key('adjustment-change-reason')), findsOneWidget);
    expect(find.byKey(const Key('adjustment-fee-preview')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('adjustment-amount')), '200');
    await tester.pump();
    expect(
      find.text('Warning: this adjustment will make the fee negative.'),
      findsOneWidget,
    );
    expect(find.text('-GH₵ 150'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('adjustment-change-reason')),
      'Correcting the requested amount',
    );
    await tester.enterText(find.byKey(const Key('adjustment-amount')), '20');
    final saveChanges = find.byKey(const Key('save-fee-adjustment'));
    await tester.ensureVisible(saveChanges);
    await tester.tap(saveChanges);
    await tester.pumpAndSettle();
    expect(find.textContaining('GH₵ 20'), findsWidgets);
    expect(find.text('Pending'), findsWidgets);
  });

  for (final width in [1600.0, 760.0]) {
    testWidgets('financial activity can cancel a pending adjustment at width $width', (
      tester,
    ) async {
      await pumpStudents(tester, viewportSize: Size(width, 1000));
      final student = find.byKey(const Key('student-row-STU-FA1BC0-9043'));
      await tester.ensureVisible(student);
      await tester.tap(student);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('student-tab-fees')));
      await tester.pumpAndSettle();

      final menu = find.byKey(const Key('adjustment-menu-ADJ-1042-03'));
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      await tester.tap(find.text('Cancel adjustment'));
      await tester.pumpAndSettle();
      final confirm = find.widgetWithText(FilledButton, 'Cancel request');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(find.text('Keep request'));
      await tester.pumpAndSettle();
      expect(menu, findsOneWidget);

      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel adjustment'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('cancel-adjustment-reason')), 'Duplicate request');
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.text('1 pending adjustment'), findsNothing);
      expect(menu, findsNothing);
    });
  }

  testWidgets('fee charge opens the receipts linked to that assessment', (
    tester,
  ) async {
    await pumpStudents(tester);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-fees')));
    await tester.pumpAndSettle();

    final charge = find.byKey(const Key('financial-row-FEE-501'));
    await tester.ensureVisible(charge);
    await tester.tap(charge);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    Finder inDialog(String text) =>
        find.descendant(of: dialog, matching: find.text(text));
    expect(inDialog('Tuition fee'), findsOneWidget);
    expect(inDialog('REC-0070'), findsOneWidget);
    expect(inDialog('REC-0071'), findsNothing);
    expect(inDialog('View receipt'), findsOneWidget);

    await tester.tap(inDialog('Close'));
    await tester.pumpAndSettle();
    final other = find.byKey(const Key('financial-row-FEE-502'));
    await tester.ensureVisible(other);
    await tester.tap(other);
    await tester.pumpAndSettle();
    expect(inDialog('No payments are linked to this fee.'), findsOneWidget);
    expect(inDialog('View receipt'), findsNothing);
  });

  testWidgets('student fees and register refresh after another administrator reverses a payment', (
    tester,
  ) async {
    final repository = _LiveReversalStudentsRepository();
    await pumpStudents(tester, repository: repository);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-fees')));
    await tester.pumpAndSettle();
    expect(find.text('GH₵ 75'), findsWidgets);
    expect(find.text('Completed'), findsOneWidget);

    final statusFilter = find.byKey(const Key('financial-status-filter'));
    await tester.tap(statusFilter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Completed').last);
    await tester.pumpAndSettle();

    repository.reversed = true;
    await tester.tap(find.byKey(const Key('financial-sort-amount')));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('financial-row-REC-0070')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Completed'), findsNothing);
    expect(find.text('Reversed'), findsOneWidget);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('GH₵ 100'), findsWidgets);

    await tester.tap(find.byKey(const Key('back-to-students')));
    await tester.pumpAndSettle();
    expect(find.text('GH₵ 100'), findsWidgets);
  });

  testWidgets('payment receipt shows a loading state and supports retry after a storage error', (
    tester,
  ) async {
    final repository = _ReceiptLoadingStudentsRepository();
    await pumpStudents(tester, repository: repository);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-fees')));
    await tester.pumpAndSettle();

    final payment = find.byKey(const Key('financial-row-REC-0070'));
    await tester.ensureVisible(payment);
    await tester.tap(payment);
    await tester.pumpAndSettle();
    expect(find.text('Payment details'), findsOneWidget);

    const unavailable = 'Receipt storage is temporarily unavailable.';
    await tester.tap(find.text('View receipt'));
    await tester.pump();
    expect(find.text('Opening receipt...'), findsOneWidget);
    expect(find.text('View receipt'), findsNothing);
    expect(repository.paymentIds, [70]);

    repository.pending[0].completeError(const FeeApiException(unavailable));
    await tester.pumpAndSettle();
    expect(find.text(unavailable), findsOneWidget);
    expect(find.text('View receipt'), findsOneWidget);

    await tester.tap(find.text('View receipt'));
    await tester.pump();
    expect(find.text(unavailable), findsNothing);
    expect(find.text('Opening receipt...'), findsOneWidget);
    expect(repository.paymentIds, [70, 70]);

    repository.pending[1].complete([]);
    await tester.pumpAndSettle();
    expect(find.text('The generated receipt is empty.'), findsOneWidget);
    expect(find.text('View receipt'), findsOneWidget);
  });

  testWidgets('financial activity columns sort in both directions', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpStudents(tester);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-fees')));
    await tester.pumpAndSettle();

    final amountHeader = find.byKey(const Key('financial-sort-amount'));
    await tester.ensureVisible(amountHeader);
    await tester.tap(amountHeader);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('ADJ-1042-02')).dy,
      lessThan(tester.getTopLeft(find.text('ADJ-1042-01')).dy),
    );

    await tester.tap(amountHeader);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('ADJ-1042-01')).dy,
      lessThan(tester.getTopLeft(find.text('ADJ-1042-02')).dy),
    );
  });

  testWidgets('saved draft can later be submitted with an approver', (
    tester,
  ) async {
    await pumpStudents(tester);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-fees')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create-fee-adjustment')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('adjustment-fee-item')));
    await tester.pumpAndSettle();
    final tuitionOption = find.byKey(const Key('adjustment-fee-option-501'));
    await tester.ensureVisible(tuitionOption);
    await tester.tap(tuitionOption);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('adjustment-amount')), '35');
    await tester.enterText(
      find.byKey(const Key('adjustment-reason')),
      'Draft hardship support request',
    );
    final processing = find.byKey(const Key('adjustment-processing'));
    await tester.ensureVisible(processing);
    await tester.tap(processing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save as draft').last);
    await tester.pumpAndSettle();
    final create = find.byKey(const Key('save-fee-adjustment'));
    await tester.ensureVisible(create);
    await tester.tap(create);
    await tester.pumpAndSettle();

    expect(find.text('Draft hardship support request'), findsWidgets);
    final draftMenu = find.byKey(const Key('adjustment-menu-ADJ-SERVER-1'));
    await tester.ensureVisible(draftMenu);
    await tester.tap(draftMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('adjustment-processing')), findsOneWidget);

    final draftProcessing = find.byKey(const Key('adjustment-processing'));
    await tester.ensureVisible(draftProcessing);
    await tester.tap(draftProcessing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit for approval').last);
    await tester.pumpAndSettle();
    final approver = find.byKey(const Key('adjustment-approver'));
    await tester.ensureVisible(approver);
    await tester.tap(approver);
    await tester.pumpAndSettle();
    final approverOption = find.widgetWithText(RadioListTile<int>, 'Efua Nyarko');
    await tester.ensureVisible(approverOption);
    await tester.tap(approverOption);
    await tester.pumpAndSettle();
    final submit = find.byKey(const Key('save-fee-adjustment'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('Pending'), findsWidgets);
  });

  testWidgets('approved adjustments cannot be mutated from student profile', (
    tester,
  ) async {
    await pumpStudents(tester);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-fees')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('adjustment-menu-ADJ-1042-01')), findsNothing);
    expect(find.text('Approved'), findsWidgets);
  });

  testWidgets('collects several student items and creates one receipt', (
    tester,
  ) async {
    final repository = _ItemTrackingStudentsRepository();
    await pumpStudents(tester, repository: repository);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-7591')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-requirements')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('collect-student-items')));
    await tester.pumpAndSettle();

    expect(find.text('Enter what the school received today'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('collect-quantity-REQ-UNIFORM')),
      '1',
    );
    await tester.enterText(
      find.byKey(const Key('collect-quantity-REQ-ART')),
      '2',
    );
    await tester.tap(find.byKey(const Key('confirm-item-collection')));
    await tester.pumpAndSettle();

    expect(repository.collectedItems, hasLength(2));
    expect(find.text('Items collected'), findsOneWidget);
    expect(find.text('ITEM-20260829-DEMO0001'), findsOneWidget);
  });

  testWidgets('adds and submits a student-only item from the student profile', (
    tester,
  ) async {
    final repository = _ProfileWorkflowsRepository();
    await pumpStudents(tester, repository: repository);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-requirements')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-student-only-item')));
    await tester.pumpAndSettle();

    expect(find.text('Add student-specific requirement'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('student-only-item-name')),
      'Art apron',
    );
    await tester.enterText(
      find.byKey(const Key('student-only-item-quantity')),
      '2',
    );
    await tester.enterText(
      find.byKey(const Key('student-only-item-unit')),
      'pieces',
    );
    await tester.enterText(
      find.byKey(const Key('student-only-item-reason')),
      'Individual art class supplies',
    );
    await tester.tap(find.text('Save as Draft'));
    await tester.pumpAndSettle();
    expect(repository.savedTermId, 44);
    expect(repository.customRequirement?.studentId, 'STU-FA1BC0-9043');
    expect(
      repository.customRequirement?.status,
      StudentSpecificRequirementStatus.draft,
    );
    expect(find.text('Art apron'), findsOneWidget);
    expect(find.textContaining('2 pieces proposed'), findsOneWidget);

    final actions = find.byKey(const Key('requirement-actions-901'));
    await tester.ensureVisible(actions);
    await tester.tap(actions);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit for approval'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-only-item-approver')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(RadioListTile<int>, 'Efua Nyarko'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(
      repository.customRequirement?.status,
      StudentSpecificRequirementStatus.pendingApproval,
    );
    expect(repository.customRequirement?.assignedApproverId, 12);
    expect(find.text('Art apron'), findsOneWidget);
    expect(find.textContaining('2 pieces proposed'), findsOneWidget);
  });

  for (final width in [1600.0, 760.0]) {
    testWidgets(
      'requests a payment reversal from financial activity at width $width',
      (tester) async {
        final repository = _ProfileWorkflowsRepository();
        await pumpStudents(
          tester,
          repository: repository,
          viewerRole: 'ADMINISTRATOR',
          viewportSize: Size(width, 1000),
        );
        final row = find.byKey(const Key('student-row-STU-FA1BC0-9043'));
        await tester.ensureVisible(row);
        await tester.tap(row);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('student-tab-fees')));
        await tester.pumpAndSettle();

        final menu = find.byKey(const Key('student-payment-reversal-70'));
        expect(menu, findsOneWidget);
        expect(
          find.byKey(const Key('student-payment-reversal-71')),
          findsNothing,
        );
        await tester.ensureVisible(menu);
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Request reversal'));
        await tester.pumpAndSettle();
        expect(find.text('Request payment reversal'), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('payment-reversal-reason')),
          'Payment was entered twice',
        );
        await tester.tap(find.byKey(const Key('payment-reversal-approver')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(RadioListTile<int>, 'Efua Nyarko'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('submit-reversal')));
        await tester.pumpAndSettle();

        expect(repository.createdReversal?.paymentId, 70);
        expect(repository.createdReversal?.approverId, 12);
        expect(repository.createdReversal?.status, 'PENDING_APPROVAL');
        expect(
          find.byKey(const Key('student-payment-reversal-70')),
          findsNothing,
        );
        expect(find.text('Payment reversal'), findsWidgets);
      },
    );
  }

  testWidgets('exempts one item from the student row action', (tester) async {
    final repository = _ItemTrackingStudentsRepository();
    await pumpStudents(tester, repository: repository);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-requirements')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('requirement-actions-REQ-ART')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exempt student from this item'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('student-item-exemption-reason')),
      'Approved by the school office',
    );
    await tester.tap(find.byKey(const Key('student-item-exemption-approver')));
    await tester.pumpAndSettle();
    final approverOption = find.widgetWithText(RadioListTile<int>, 'Efua Nyarko');
    await tester.ensureVisible(approverOption);
    await tester.tap(approverOption);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-student-item-exemption')));
    await tester.pumpAndSettle();

    expect(repository.exemptedRequirementId, 'REQ-ART');
    expect(repository.exemptionReason, 'Approved by the school office');
  });

  testWidgets('requests a student item quantity adjustment with an approver', (
    tester,
  ) async {
    final repository = _ItemTrackingStudentsRepository();
    await pumpStudents(tester, repository: repository);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-requirements')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('requirement-actions-REQ-ART')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adjust quantity'));
    await tester.pumpAndSettle();

    final quantity = find.byKey(const Key('student-item-adjustment-quantity'));
    final submit = find.byKey(const Key('confirm-student-item-adjustment'));
    await tester.enterText(quantity, '5');
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('At least 6 already received.'), findsOneWidget);
    expect(repository.adjustedQuantity, isNull);

    await tester.enterText(quantity, '7');
    await tester.enterText(
      find.byKey(const Key('student-item-adjustment-reason')),
      'Individual classroom requirement',
    );
    await tester.tap(find.byKey(const Key('student-item-adjustment-approver')));
    await tester.pumpAndSettle();
    final approverOption = find.widgetWithText(
      RadioListTile<int>,
      'Efua Nyarko',
    );
    await tester.ensureVisible(approverOption);
    await tester.tap(approverOption);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(repository.adjustedRequirementId, 'REQ-ART');
    expect(repository.adjustedQuantity, 7);
    expect(repository.adjustmentApproverId, 12);
    expect(repository.adjustmentReason, 'Individual classroom requirement');
    expect(repository.adjustmentSubmitted, isTrue);
    expect(find.textContaining('6 of 10 books received'), findsOneWidget);
    expect(
      find.text('Exercise books quantity adjustment submitted for approval.'),
      findsOneWidget,
    );
  });

  testWidgets('keeps item adjustment reasons in the history dialog', (
    tester,
  ) async {
    await pumpStudents(tester);
    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-requirements')));
    await tester.pumpAndSettle();

    expect(find.text('2 of 2 bottles received'), findsOneWidget);
    expect(find.text('Adjusted'), findsOneWidget);
    expect(
      find.textContaining('Revised classroom supply requirement'),
      findsNothing,
    );
    final history = find.byKey(const Key('item-adjustment-history-REQ-BOOKS'));
    await tester.tap(history);
    await tester.pumpAndSettle();

    expect(find.text('Adjustment history'), findsOneWidget);
    expect(find.text('Original quantity'), findsOneWidget);
    expect(find.text('5 bottles'), findsOneWidget);
    expect(find.text('Current quantity'), findsOneWidget);
    expect(find.text('2 bottles'), findsOneWidget);
    expect(find.text('2 → 4 bottles'), findsOneWidget);
    expect(find.text('3 → 2 bottles'), findsOneWidget);
    expect(find.text('5 → 3 bottles'), findsOneWidget);
    expect(find.text('Revised classroom supply requirement'), findsOneWidget);
    expect(find.text('Initial supply allowance reduced'), findsOneWidget);
    expect(find.text('Additional supplies proposed'), findsOneWidget);
    expect(find.text('Approved by Efua Nyarko · 16 Jul 2026'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Adjusted'), findsOneWidget);
    expect(find.text('Initial supply allowance reduced'), findsNothing);
  });

  testWidgets('shows student item receipt history and downloads selected', (
    tester,
  ) async {
    final repository = _ItemTrackingStudentsRepository();
    await pumpStudents(tester, repository: repository);

    await tester.tap(find.byKey(const Key('student-row-STU-FA1BC0-9043')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('student-tab-requirements')));
    await tester.pumpAndSettle();

    expect(find.text('Collection history'), findsOneWidget);
    expect(find.text('ITEM-20260829-DEMO0002'), findsOneWidget);
    final receipt = find.byKey(const Key('select-item-receipt-2'));
    await tester.ensureVisible(receipt);
    await tester.tap(receipt);
    await tester.pumpAndSettle();
    final download = find.byKey(const Key('download-selected-item-receipts'));
    await tester.ensureVisible(download);
    await tester.tap(download);
    await tester.pumpAndSettle();

    expect(repository.downloadedReceiptIds, [2]);
  });
}

class _ReceiptLoadingStudentsRepository extends FakeStudentsRepository {
  final paymentIds = <int>[];
  final pending = <Completer<List<int>>>[];

  @override
  Future<List<int>> downloadFeePaymentReceipt(int paymentId) {
    paymentIds.add(paymentId);
    final completer = Completer<List<int>>();
    pending.add(completer);
    return completer.future;
  }
}

class _CountingStudentsRepository extends FakeStudentsRepository {
  int registerLoads = 0;
  StudentTransferInput? lastPreviewInput;

  @override
  Future<List<EnrolledStudent>> getEnrolledStudents() {
    registerLoads += 1;
    return super.getEnrolledStudents();
  }

  @override
  Future<StudentTransferPreview> previewTransfer(
    String studentId,
    StudentTransferInput input,
  ) {
    lastPreviewInput = input;
    return super.previewTransfer(studentId, input);
  }
}

class _TeacherBoundaryStudentsRepository extends FakeStudentsRepository {
  int placementLoads = 0;
  int itemReceiptLoads = 0;

  @override
  Future<List<StudentPlacement>> getPlacementHistory(String studentId) {
    placementLoads += 1;
    return super.getPlacementHistory(studentId);
  }

  @override
  Future<List<StudentItemCollectionReceipt>> getStudentItemReceipts({
    required String studentId,
  }) {
    itemReceiptLoads += 1;
    return super.getStudentItemReceipts(studentId: studentId);
  }
}

class _ItemTrackingStudentsRepository extends FakeStudentsRepository {
  List<StudentItemCollectionEntry> collectedItems = const [];
  String? exemptedRequirementId;
  String? exemptionReason;
  String? adjustedRequirementId;
  int? adjustedQuantity;
  String? adjustmentReason;
  int? adjustmentApproverId;
  bool? adjustmentSubmitted;
  List<int> downloadedReceiptIds = const [];

  @override
  Future<StudentItemCollectionReceipt> collectStudentItems({
    required String studentId,
    required String idempotencyKey,
    required List<StudentItemCollectionEntry> items,
    String notes = '',
  }) {
    collectedItems = List.unmodifiable(items);
    return super.collectStudentItems(
      studentId: studentId,
      idempotencyKey: idempotencyKey,
      items: items,
      notes: notes,
    );
  }

  @override
  Future<void> exemptStudentFromItem({
    required String studentId,
    required String requirementId,
    required String reason,
    int? approverId,
    required bool submit,
  }) async {
    exemptedRequirementId = requirementId;
    exemptionReason = reason;
  }

  @override
  Future<void> adjustStudentItemQuantity({
    required String studentId,
    required String requirementId,
    required int adjustedQuantity,
    required String reason,
    int? approverId,
    required bool submit,
  }) async {
    adjustedRequirementId = requirementId;
    this.adjustedQuantity = adjustedQuantity;
    adjustmentReason = reason;
    adjustmentApproverId = approverId;
    adjustmentSubmitted = submit;
  }

  @override
  Future<List<int>> downloadStudentItemReceipts({
    required String studentId,
    required List<int> receiptIds,
  }) async {
    downloadedReceiptIds = List.unmodifiable(receiptIds);
    return const <int>[37, 80, 68, 70];
  }
}

class _ProfileWorkflowsRepository extends FakeStudentsRepository {
  StudentCustomRequirement? customRequirement;
  int? savedTermId;
  PaymentReversal? createdReversal;

  @override
  Future<void> saveStudentRequirement({
    required StudentCustomRequirement requirement,
    required int academicTermId,
    required bool editing,
  }) async {
    savedTermId = academicTermId;
    customRequirement = StudentCustomRequirement(
      id: '901',
      name: requirement.name,
      quantity: requirement.quantity,
      unit: requirement.unit,
      dueDate: requirement.dueDate,
      notes: requirement.notes,
      studentId: requirement.studentId,
      studentName: requirement.studentName,
      className: requirement.className,
      creatorOwned: true,
      status: StudentSpecificRequirementStatus.draft,
    );
  }

  @override
  Future<void> submitStudentRequirement(
    String requirementId,
    int approverId, {
    String note = '',
  }) async {
    final saved = customRequirement!;
    expect(requirementId, saved.id);
    customRequirement = StudentCustomRequirement(
      id: saved.id,
      name: saved.name,
      quantity: saved.quantity,
      unit: saved.unit,
      dueDate: saved.dueDate,
      notes: saved.notes,
      studentId: saved.studentId,
      studentName: saved.studentName,
      className: saved.className,
      creatorOwned: true,
      status: StudentSpecificRequirementStatus.pendingApproval,
      assignedApproverId: approverId,
      assignedApproverName: 'Efua Nyarko',
      canWithdraw: true,
      requesterNote: note,
    );
  }

  @override
  Future<PaymentReversal> createPaymentReversal({
    required int paymentId,
    required String reason,
    int? approverId,
    required bool submitForApproval,
  }) async {
    final reversal = await super.createPaymentReversal(
      paymentId: paymentId,
      reason: reason,
      approverId: approverId,
      submitForApproval: submitForApproval,
    );
    createdReversal = reversal;
    return reversal;
  }

  @override
  Future<EnrolledStudent> getStudent(String studentId) async {
    final student = await super.getStudent(studentId);
    final item = customRequirement;
    final reversal = createdReversal;
    if (studentId != 'STU-FA1BC0-9043' || (item == null && reversal == null))
      return student;
    final requirements = [
      ...student.requirements,
      if (item != null)
        StudentRequirement(
          id: item.id,
          name: item.name,
          requiredQuantity: item.quantity,
          receivedQuantity: 0,
          unit: item.unit,
          status: StudentRequirementStatus.awaitingPublication,
          studentSpecific: true,
          customRequirement: item,
          note: item.notes,
        ),
    ];
    return EnrolledStudent(
      id: student.id,
      name: student.name,
      className: student.className,
      gender: student.gender,
      dateOfBirth: student.dateOfBirth,
      guardianName: student.guardianName,
      guardianRelationship: student.guardianRelationship,
      guardianPhone: student.guardianPhone,
      householdId: student.householdId,
      householdRecordId: student.householdRecordId,
      status: student.status,
      enrolledOn: student.enrolledOn,
      newThisTerm: student.newThisTerm,
      attendanceRate: student.attendanceRate,
      feeBalance: student.feeBalance,
      requirementsCompleted: student.requirementsCompleted,
      requirementsTotal: requirements.length,
      countryOfBirth: student.countryOfBirth,
      cityOfBirth: student.cityOfBirth,
      religion: student.religion,
      address: student.address,
      bloodGroup: student.bloodGroup,
      medicalAlerts: student.medicalAlerts,
      medicalConditions: student.medicalConditions,
      allergies: student.allergies,
      vaccinations: student.vaccinations,
      householdMembers: student.householdMembers,
      attendance: student.attendance,
      fees: student.fees,
      feeAdjustments: student.feeAdjustments,
      payments: student.payments,
      paymentReversals: [
        ...student.paymentReversals,
        if (reversal != null)
          StudentPaymentReversal(
            id: reversal.id,
            paymentId: reversal.paymentId,
            paymentReference: reversal.paymentReference,
            amount: reversal.amount,
            status: reversal.status,
            reason: reversal.reason,
            requesterName: reversal.requesterName,
            approverName: reversal.approverName,
            decisionReason: reversal.decisionReason,
            decidedByName: reversal.decidedByName,
            reversalReference: reversal.reversalReference,
            createdAt: reversal.createdAt,
            decidedAt: reversal.decidedAt,
          ),
      ],
      requirements: requirements,
      documents: student.documents,
      activity: student.activity,
      feeTermId: student.feeTermId,
    );
  }
}
