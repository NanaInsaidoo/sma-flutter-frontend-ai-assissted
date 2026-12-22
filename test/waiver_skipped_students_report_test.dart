import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/approvals/data/approval_api_client.dart';
import 'package:school_management_app/src/approvals/domain/approval_models.dart';
import 'package:school_management_app/src/approvals/presentation/approvals_screen.dart';
import 'package:school_management_app/src/fees/data/fee_api_client.dart';
import 'package:school_management_app/src/fees/domain/waiver_application_models.dart';
import 'package:school_management_app/src/fees/domain/waiver_skipped_students_report.dart';
import 'package:school_management_app/src/fees/presentation/waiver_applications_content.dart';
import 'package:school_management_app/src/fees/presentation/waiver_skipped_students_report.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  test(
    'approved report uses the recorded skipped students and exports their reasons',
    () {
      final report = WaiverSkippedStudentsReport(
        schoolId: 'SCH-1',
        application: WaiverApplication.fromJson(_application()),
      );
      expect(report.students.map((student) => student.studentId), [
        'STU-2',
        'STU-3',
      ]);
      expect(report.fileName, 'discount-21-revision-1-skipped-students.csv');
      final csv = report.toCsv();
      expect(
        csv,
        contains(
          '"STU-2","Ama, Mensah","Primary 1 A","Selected fee has not been assessed"',
        ),
      );
      expect(
        csv,
        contains(
          '"STU-3","\'=SUM(1+1)","Primary 1 B","Already has this discount, ""quoted"""',
        ),
      );
      expect(
        csv,
        contains('"Tuition support","21","1","2026-12-19T14:00:00.000"'),
      );
      expect(csv, contains('"SCH-1"'));
      expect(csv, isNot(contains('Eligible Child')));
    },
  );

  test(
    'only previously approved versions provide a verified skipped report',
    () {
      expect(
        () => WaiverSkippedStudentsReport(
          schoolId: 'SCH-1',
          application: WaiverApplication.fromJson(
            _application(status: 'PENDING_APPROVAL'),
          ),
        ),
        throwsStateError,
      );
      expect(
        () => WaiverSkippedStudentsReport(
          schoolId: 'SCH-1',
          application: WaiverApplication.fromJson(
            _application(status: 'REJECTED'),
          ),
        ),
        throwsStateError,
      );
      expect(
        () => WaiverSkippedStudentsReport(
          schoolId: 'SCH-1',
          application: WaiverApplication.fromJson(
            _application(status: 'ACTIVE', summary: true),
          ),
        ),
        throwsStateError,
      );
      final previous = WaiverSkippedStudentsReport(
        schoolId: 'SCH-1',
        application: WaiverApplication.fromJson(
          _application(status: 'SUPERSEDED'),
        ),
      );
      expect(previous.students.length, 2);
    },
  );

  testWidgets(
    'staff search the saved report and download the full skipped list',
    (tester) async {
      await _surface(tester, const Size(1440, 1000));
      String? fileName, contents;
      await tester.pumpWidget(
        _reportLauncher(
          load: () async => WaiverApplication.fromJson(_application()),
          download: (name, csv) async {
            fileName = name;
            contents = csv;
            return true;
          },
        ),
      );
      await tester.tap(find.text('Open report'));
      await tester.pumpAndSettle();
      expect(find.text('Skipped students report'), findsOneWidget);
      expect(find.text('2 students skipped at approval'), findsOneWidget);
      expect(find.text('Ama, Mensah'), findsOneWidget);
      expect(find.text('STU-2'), findsOneWidget);
      expect(find.text('Selected fee has not been assessed'), findsOneWidget);
      expect(find.text('=SUM(1+1)'), findsOneWidget);
      expect(find.text('Eligible Child'), findsNothing);
      await tester.enterText(find.byType(TextField), 'already has');
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 shown'), findsOneWidget);
      expect(find.text('Ama, Mensah'), findsNothing);
      expect(find.text('=SUM(1+1)'), findsOneWidget);
      await tester.tap(find.text('Download full CSV'));
      await tester.pumpAndSettle();
      expect(fileName, 'discount-21-revision-1-skipped-students.csv');
      expect(contents, contains('STU-2'));
      expect(contents, contains('STU-3'));
      expect(contents, isNot(contains('STU-1')));
      expect(find.text('Skipped students report downloaded.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'group row opens the approved snapshot even while a revision is pending',
    (tester) async {
      await _surface(tester, const Size(1440, 1000));
      final requestedPaths = <String>[];
      final api = FeeApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          requestedPaths.add(request.url.path);
          if (request.url.path.endsWith('/waiver-applications/21')) {
            return _json(_application());
          }
          return http.Response('Unexpected report request', 404);
        }),
      );
      final pending = _application(
        status: 'PENDING_APPROVAL',
        summary: true,
        id: 22,
        revision: 2,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: WaiverApplicationsContent(
              applications: [
                WaiverApplication.fromJson(pending),
                WaiverApplication.fromJson(_application(summary: true)),
              ],
              error: null,
              api: api,
              schoolId: 'SCH-1',
              termId: 5,
              templates: const [],
              userId: 1,
              onRefresh: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pending approval'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('waiver-actions-22')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('waiver-skipped-report-21')));
      await tester.pumpAndSettle();
      expect(
        requestedPaths.single,
        endsWith('/api/schools/SCH-1/waiver-applications/21'),
      );
      expect(find.text('Skipped students report'), findsOneWidget);
      expect(
        find.textContaining('Application 21 · Revision 1'),
        findsOneWidget,
      );
      expect(find.text('Ama, Mensah'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('approval history provides the approved application report', (
    tester,
  ) async {
    await _surface(tester, const Size(1440, 1000));
    final requests = <String>[];
    final api = ApprovalApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path.endsWith('/waiver-applications/21')) {
          return _json(_application());
        }
        return http.Response('Unexpected endpoint', 404);
      }),
    );
    final approval = ApprovalItem.fromJson({
      'key': 'WAIVER_APPLICATION:21',
      'type': 'WAIVER_APPLICATION',
      'entityId': 21,
      'category': 'Waivers',
      'title': 'New discount · Tuition support',
      'status': 'APPROVED',
      'detailSections': [
        {
          'title': 'Discount application',
          'entries': [
            {
              'fields': [
                {'label': 'Target', 'value': 'Primary 1'},
              ],
            },
          ],
        },
        {
          'title': 'Skipped students',
          'entries': [
            {
              'title': 'Ama Mensah',
              'fields': [
                {
                  'label': 'Result',
                  'value': 'Selected fee has not been assessed',
                },
              ],
            },
          ],
        },
      ],
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => showApprovalItemPanel(
                context: context,
                item: approval,
                onAction: (_, _) async {},
                correctionRepository: api,
                schoolId: 'SCH-1',
                fromHistory: true,
              ),
              child: const Text('Open approval'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open approval'));
    await tester.pumpAndSettle();
    final reportButton = find.byKey(const Key('waiver-detail-skipped-report'));
    await tester.ensureVisible(reportButton);
    await tester.tap(reportButton);
    await tester.pumpAndSettle();
    expect(
      requests.single,
      endsWith('/api/schools/SCH-1/waiver-applications/21'),
    );
    expect(find.text('Skipped students report'), findsOneWidget);
    expect(find.text('2 students skipped at approval'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'report handles an approved application with no skips on a phone',
    (tester) async {
      await _surface(tester, const Size(390, 740));
      final application = _application();
      final preview = application['preview'] as Map<String, dynamic>;
      preview['students'] = [_eligible];
      preview['skippedStudents'] = 0;
      await tester.pumpWidget(
        _reportLauncher(
          load: () async => WaiverApplication.fromJson(application),
          download: (_, _) async => true,
        ),
      );
      await tester.tap(find.text('Open report'));
      await tester.pumpAndSettle();
      expect(find.text('0 students skipped at approval'), findsOneWidget);
      expect(
        find.text('No students were skipped for this approved application.'),
        findsOneWidget,
      );
      final button = tester.widget<FilledButton>(
        find.byKey(const Key('download-skipped-students-csv')),
      );
      expect(button.onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an incomplete approval snapshot cannot be downloaded and can be retried',
    (tester) async {
      await _surface(tester, const Size(1000, 740));
      var loads = 0;
      await tester.pumpWidget(
        _reportLauncher(
          load: () async =>
              WaiverApplication.fromJson(_application(summary: ++loads == 1)),
          download: (_, _) async => true,
        ),
      );
      await tester.tap(find.text('Open report'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('The approved student list is incomplete'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('download-skipped-students-csv')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('2 students skipped at approval'), findsOneWidget);
      expect(find.text('Ama, Mensah'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('long reports scroll on a small screen with download visible', (
    tester,
  ) async {
    await _surface(tester, const Size(360, 600));
    final application = _application();
    final preview = application['preview'] as Map<String, dynamic>;
    final definition = preview['definition'] as Map<String, dynamic>;
    definition['targetLabel'] = List.generate(
      12,
      (i) => 'Primary ${i + 1} A',
    ).join(', ');
    preview['skippedStudents'] = 20;
    preview['students'] = [
      _eligible,
      for (var i = 0; i < 20; i++)
        {
          'customStudentId': 'STU-${100 + i}',
          'studentName': 'Student ${100 + i}',
          'sectionName': 'Primary 1 A',
          'eligible': false,
          'reason': 'Selected fee has not been assessed',
        },
    ];
    await tester.pumpWidget(
      _reportLauncher(
        load: () async => WaiverApplication.fromJson(application),
        download: (_, _) async => true,
      ),
    );
    await tester.tap(find.text('Open report'));
    await tester.pumpAndSettle();
    expect(find.text('20 students skipped at approval'), findsOneWidget);
    final download = find.byKey(const Key('download-skipped-students-csv'));
    expect(tester.widget<FilledButton>(download).onPressed, isNotNull);
    await tester.scrollUntilVisible(
      find.text('Student 119'),
      180,
      scrollable: find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      ),
    );
    expect(find.text('Student 119'), findsOneWidget);
    expect(download.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _surface(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _reportLauncher({
  required Future<WaiverApplication> Function() load,
  required WaiverSkippedStudentsCsvDownloader download,
}) => MaterialApp(
  theme: AppTheme.light,
  home: Scaffold(
    body: Builder(
      builder: (context) => FilledButton(
        onPressed: () => showWaiverSkippedStudentsReport(
          context,
          schoolId: 'SCH-1',
          loadApplication: load,
          downloadCsv: download,
        ),
        child: const Text('Open report'),
      ),
    ),
  ),
);

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

const _eligible = {
  'customStudentId': 'STU-1',
  'studentName': 'Eligible Child',
  'sectionName': 'Primary 1 A',
  'eligible': true,
  'reason': 'Eligible',
};
Map<String, dynamic> _application({
  String status = 'ACTIVE',
  bool summary = false,
  int id = 21,
  int revision = 1,
}) => {
  'id': id,
  'groupKey': 'group-one',
  'revisionNumber': revision,
  'status': status,
  'changeType': revision == 1 ? 'NEW' : 'REVISION',
  'version': 1,
  'decidedAt': [2026, 12, 19, 14, 0],
  'preview': {
    'definition': {
      'academicTermId': 5,
      'templateId': 10,
      'templateName': 'Tuition support',
      'targetScope': 'SELECTED_SECTIONS',
      'targetLabel': 'Primary 1 A, Primary 1 B',
      'feeScope': 'SELECTED_FEE_ITEMS',
      'feeNames': ['Tuition'],
      'valueType': 'PERCENTAGE',
      'value': 25,
    },
    'eligibleStudents': 1,
    'skippedStudents': 2,
    'proposedDiscount': 25,
    'students': summary
        ? []
        : [
            {
              'customStudentId': 'STU-3',
              'studentName': '=SUM(1+1)',
              'sectionName': 'Primary 1 B',
              'eligible': false,
              'reason': 'Already has this discount, "quoted"',
            },
            _eligible,
            {
              'customStudentId': 'STU-2',
              'studentName': 'Ama, Mensah',
              'sectionName': 'Primary 1 A',
              'eligible': false,
              'reason': 'Selected fee has not been assessed',
            },
          ],
  },
};
