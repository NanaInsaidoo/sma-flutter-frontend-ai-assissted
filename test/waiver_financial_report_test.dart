import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/approvals/data/approval_api_client.dart';
import 'package:school_management_app/src/approvals/domain/approval_models.dart';
import 'package:school_management_app/src/approvals/presentation/approvals_screen.dart';
import 'package:school_management_app/src/fees/data/fee_api_client.dart';
import 'package:school_management_app/src/fees/domain/waiver_application_models.dart';
import 'package:school_management_app/src/fees/domain/waiver_financial_report.dart';
import 'package:school_management_app/src/fees/domain/waiver_skipped_students_report.dart';
import 'package:school_management_app/src/fees/presentation/waiver_applications_content.dart';
import 'package:school_management_app/src/fees/presentation/waiver_financial_report_dialog.dart';
import 'package:school_management_app/src/fees/presentation/waiver_financial_report_pdf.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'reports include later admission decisions and their recorded financial impact',
    () async {
      final data = _application()
        ..addAll({
          'admissionAdjustmentTotal': 25,
          'admissionAppliedStudents': 1,
          'admissionExemptedStudents': 1,
          'admissionEvents': [
            {
              'outcome': 'APPLIED',
              'approvedBy': 'Admissions reviewer',
              'approvedAt': [2026, 12, 19, 20, 0],
              'impact': _student(
                'STU-NEW',
                'New student',
                eligible: true,
                reason: 'Applied at admission',
                eligibleAmount: 100,
                afterDiscount: 25,
                previousPayable: 100,
                afterPayable: 75,
              ),
            },
            {
              'outcome': 'EXEMPTED',
              'approvedBy': 'Admissions reviewer',
              'removedBy': 'School admin',
              'exemptionReason': 'Family opted out',
              'approvedAt': [2026, 12, 19, 20, 30],
              'impact': _student(
                'STU-EXEMPT',
                'Exempt student',
                eligible: false,
                reason: 'Exempted at admission · Family opted out',
                previousPayable: 100,
                afterPayable: 100,
              ),
            },
          ],
        });
      final report = _report(data);
      expect(report.adjustmentTotal, 45);
      expect(report.application.recordedAdjustmentTotal, 70);
      expect(report.application.recordedEligibleStudents, 3);
      final csv = report.toCsv();
      expect(csv, contains('Admissions after approval (GHS)'));
      expect(csv, contains('"Total applied discount",70.00'));
      expect(csv, contains('Family opted out'));
      expect(csv, contains('Admissions reviewer'));
      expect(
        csv,
        contains('"Eligible fees","Discount","Payable with adjustment"'),
      );
      expect(
        csv,
        contains(
          '"Applied at admission","Applied at admission",100.00,25.00,75.00',
        ),
      );
      final skipped = WaiverSkippedStudentsReport(
        schoolId: 'SCH-QA',
        application: report.application,
      );
      expect(skipped.students.length, 3);
      expect(
        skipped.toCsv(),
        contains('Exempted at admission · Family opted out'),
      );
      final pdf = await buildWaiverFinancialReportPdf(report);
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    },
  );

  test(
    'surcharge exports label the additional charge and record increased payable',
    () {
      final application = _application(
        students: [
          _student(
            'STU-1',
            'Ama',
            eligible: true,
            eligibleAmount: 100,
            afterDiscount: 25,
            previousPayable: 100,
            afterPayable: 125,
            paid: 100,
            reason: 'Eligible',
            fees: [_fee(101, 100, 100, 0, 25)],
          ),
          _student(
            'STU-2',
            'Kojo',
            eligible: false,
            reason: 'Selected fee has not been assessed',
          ),
        ],
      );
      final preview = application['preview'] as Map<String, dynamic>;
      (preview['definition'] as Map<String, dynamic>)['adjustmentType'] =
          'SURCHARGE';
      final report = _report(application);
      expect(report.fileNameBase, 'surcharge-41-revision-1-financial-impact');
      expect(report.adjustmentTotal, 25);
      expect(report.totalPayable, 125);
      expect(report.toCsv(), contains('"Final payable",125.00'));
      expect(
        report.toCsv(),
        contains('"Eligible fees","Surcharge","Final payable"'),
      );
      expect(
        report.toCsv(),
        contains(
          '"Ama","Primary 1 A","Applied","Eligible",100.00,25.00,125.00',
        ),
      );
      expect(report.toCsv(), isNot(contains('"Surcharge before"')));
      expect(report.toCsv(), isNot(contains('"Paid"')));
      expect(report.toCsv(), isNot(contains('"Balance before"')));
      final skipped = WaiverSkippedStudentsReport(
        schoolId: 'SCH-QA',
        application: report.application,
      );
      expect(skipped.fileName, 'surcharge-41-revision-1-skipped-students.csv');
      expect(skipped.students.single.studentName, 'Kojo');
    },
  );

  test('report shows eligible fees, discount and recorded final payable', () {
    final report = _report(_application());
    expect(report.snapshotAt, DateTime(2026, 12, 10, 13, 30, 55));
    expect(report.generatedAt, DateTime(2026, 12, 19, 15));
    expect(report.payableLabel, 'Final payable');
    expect(report.preview.totalEligibleFees, 180);
    expect(report.adjustmentTotal, 45);
    expect(report.totalPayable, 245);
    expect(report.feeTotals.single.feeName, 'Tuition');
    expect(report.feeTotals.single.eligibleFees, 180);
    expect(report.feeTotals.single.adjustmentAmount, 45);
    final csv = report.toCsv();
    expect(csv, contains('"Eligible fees",180.00'));
    expect(csv, contains('"Total discount",45.00'));
    expect(csv, contains('"Final payable",245.00'));
    expect(csv, isNot(contains('"Before"')));
    expect(csv, isNot(contains('"Payments recorded"')));
    expect(csv, contains('"Snapshot recorded at","10 Dec 2026, 13:30:55"'));
    expect(csv, contains('"Report generated at","19 Dec 2026, 15:00:00"'));
    expect(
      csv,
      contains(
        '"STU-1","Ɛsi Ɔfori","Primary 1 A","Applied","Eligible",100.00,25.00,125.00',
      ),
    );
    expect(
      csv,
      contains(
        '"STU-3","\'=SUM(1+1)","Primary 1 B","Skipped","Selected fee has not been assessed, ""verify"""',
      ),
    );
    expect(csv, contains('"Tuition","101",100.00,25.00'));
  });

  test(
    'fee totals reconcile when a skipped student has eligible fee lines',
    () {
      final report = _report(
        _application(
          students: [
            ..._students,
            _student(
              'STU-5',
              'Test Skipped',
              eligible: false,
              eligibleAmount: 30,
              reason: 'No further discount is available',
              fees: [_fee(105, 30, 30, 0, 0)],
            ),
          ],
        ),
      );
      expect(report.preview.totalEligibleFees, 180);
      expect(report.feeTotals.single.eligibleFees, 180);
      expect(report.toCsv(), contains('"Tuition","105",0.00,0.00'));
    },
  );

  test(
    'revocation report shows a removed discount and the resulting payable',
    () {
      final report = _report(
        _application(
          status: 'REVOKED',
          changeType: 'REVOCATION',
          revision: 3,
          students: [
            _student(
              'STU-1',
              'Ɛsi Ɔfori',
              eligible: true,
              previousDiscount: 25,
              previousPayable: 75,
              afterPayable: 100,
              paid: 90,
              reason: 'Discount will be revoked',
              fees: [_fee(101, 100, 0, 25, 0)],
            ),
          ],
        ),
      );
      expect(report.approved, isTrue);
      expect(report.affectedLabel, 'Affected students');
      expect(report.reductionLabel, 'Revoke previously approved discount');
      expect(report.adjustmentTotal, 0);
      expect(report.totalPayable, 100);
      expect(report.studentResult(report.students.single), 'Removed');
      expect(
        report.toCsv(),
        contains('"Removed","Discount will be revoked",0.00,0.00,100.00'),
      );
    },
  );

  test(
    'proposal reports keep the submission date and applied history keeps the approval date',
    () {
      for (final status in ['PENDING_APPROVAL', 'REJECTED', 'CANCELLED']) {
        final report = _report(_application(status: status));
        expect(report.approved, isFalse);
        expect(report.snapshotAt, DateTime(2026, 12, 10, 10, 1));
        expect(report.payableLabel, 'Proposed payable');
        expect(report.toCsv(), contains('Submitted financial snapshot'));
      }
      final old = _report(_application(status: 'SUPERSEDED'));
      expect(old.approved, isTrue);
      expect(old.snapshotAt, DateTime(2026, 12, 10, 13, 30, 55));
      expect(old.toCsv(), contains('"Status","Superseded"'));
      expect(() => _report(_application(summary: true)), throwsStateError);
    },
  );

  test(
    'PDF generates a multi-page report with bundled fonts for a school-wide application',
    () async {
      final students = [
        for (var i = 0; i < 120; i++)
          _student(
            'STU-${1000 + i}',
            'Ɛsi Ɔfori ${1000 + i}',
            eligible: i.isEven,
            eligibleAmount: i.isEven ? 100 : 0,
            afterDiscount: i.isEven ? 25 : 0,
            previousPayable: 100,
            afterPayable: i.isEven ? 75 : 100,
            paid: 90,
            reason: i.isEven ? 'Eligible' : 'Already has this discount',
            fees: i.isEven ? [_fee(1000 + i, 100, 100, 0, 25)] : const [],
          ),
      ];
      final bytes = await buildWaiverFinancialReportPdf(
        _report(_application(students: students)),
      );
      expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
      expect(bytes.length, greaterThan(10000));
    },
    // The Chrome unit-test runner times out on rootBundle font reads.
    // The deployed web app's actual PDF download is exercised in Chrome.
    skip: kIsWeb,
  );

  testWidgets('financial report downloads its CSV snapshot', (tester) async {
    _surface(tester, const Size(1440, 1000));
    final downloads = <String, Uint8List>{};
    await tester.pumpWidget(
      _launcher(
        load: () async => WaiverApplication.fromJson(_application()),
        download: (name, bytes) async {
          downloads[name] = bytes;
          return true;
        },
      ),
    );
    await tester.tap(find.text('Open report'));
    await tester.pumpAndSettle();
    expect(find.text('Financial impact report'), findsOneWidget);
    expect(
      find.textContaining('Approved financial snapshot · 10 Dec 2026'),
      findsOneWidget,
    );
    expect(find.text('Final payable'), findsOneWidget);
    expect(find.text('Eligible fees'), findsOneWidget);
    expect(find.text('Total discount'), findsOneWidget);
    expect(find.text('Before'), findsNothing);
    expect(find.text('GHS 245.00'), findsOneWidget);
    await tester.tap(find.byKey(const Key('download-waiver-financial-csv')));
    await tester.pumpAndSettle();
    expect(
      utf8.decode(downloads['discount-41-revision-1-financial-impact.csv']!),
      contains('"Final payable",245.00'),
    );
    expect(find.text('CSV report downloaded.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('financial report downloads its rendered PDF snapshot', (
    tester,
  ) async {
    _surface(tester, const Size(1440, 1000));
    String? fileName;
    Uint8List? pdf;
    Completer<void>? pdfDownloaded;
    await tester.pumpWidget(
      _launcher(
        load: () async => WaiverApplication.fromJson(_application()),
        download: (name, bytes) async {
          fileName = name;
          pdf = bytes;
          pdfDownloaded?.complete();
          return true;
        },
      ),
    );
    await tester.tap(find.text('Open report'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      pdfDownloaded = Completer<void>();
      await tester.tap(find.byKey(const Key('download-waiver-financial-pdf')));
      await pdfDownloaded!.future.timeout(const Duration(seconds: 15));
    });
    await tester.pumpAndSettle();
    expect(fileName, 'discount-41-revision-1-financial-impact.pdf');
    expect(pdf, isNotNull);
    expect(ascii.decode(pdf!.take(5).toList()), '%PDF-');
    expect(find.text('PDF report downloaded.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: kIsWeb);

  testWidgets(
    'report stays accessible on mobile and refuses a partial snapshot',
    (tester) async {
      _surface(tester, const Size(360, 600));
      var loads = 0;
      await tester.pumpWidget(
        _launcher(
          load: () async =>
              WaiverApplication.fromJson(_application(summary: ++loads == 1)),
          download: (_, _) async => true,
        ),
      );
      await tester.tap(find.text('Open report'));
      await tester.pumpAndSettle();
      final csv = find.byKey(const Key('download-waiver-financial-csv'));
      final pdf = find.byKey(const Key('download-waiver-financial-pdf'));
      expect(tester.widget<OutlinedButton>(csv).onPressed, isNull);
      expect(tester.widget<FilledButton>(pdf).onPressed, isNull);
      expect(
        find.textContaining('recorded student list is incomplete'),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Financial impact report'), findsOneWidget);
      expect(csv.hitTestable(), findsOneWidget);
      expect(pdf.hitTestable(), findsOneWidget);
      expect(tester.widget<FilledButton>(pdf).onPressed, isNotNull);
      await tester.ensureVisible(find.text('Final payable'));
      expect(find.text('Final payable').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'application and history actions load the specific saved revision',
    (tester) async {
      _surface(tester, const Size(1440, 1000));
      final previous = _application(status: 'ACTIVE');
      final pending = _application(
        id: 42,
        revision: 2,
        status: 'PENDING_APPROVAL',
        changeType: 'REVISION',
      );
      final requests = <String>[];
      final api = FeeApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          requests.add(request.url.path);
          if (request.url.path.endsWith('/history')) {
            return _json([pending, previous]);
          }
          if (request.url.path.endsWith('/42')) return _json(pending);
          if (request.url.path.endsWith('/41')) return _json(previous);
          return http.Response('Unexpected endpoint', 404);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: WaiverApplicationsContent(
              applications: [
                WaiverApplication.fromJson(_application(summary: true)),
                WaiverApplication.fromJson(
                  _application(
                    id: 42,
                    revision: 2,
                    status: 'PENDING_APPROVAL',
                    changeType: 'REVISION',
                    summary: true,
                  ),
                ),
              ],
              error: null,
              api: api,
              schoolId: 'SCH-QA',
              schoolName: 'Training School',
              termId: 5,
              termLabel: 'First Term',
              templates: const [],
              userId: 1,
              onRefresh: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<DataTable>(find.byType(DataTable)).rows,
        hasLength(1),
      );
      await tester.tap(find.byKey(const ValueKey('waiver-actions-42')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('waiver-financial-report-42')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Application 42 · Revision 2 · Pending approval'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Submitted financial snapshot'),
        findsOneWidget,
      );
      expect(requests.last, endsWith('/waiver-applications/42'));
      await tester.tap(find.byTooltip('Close report'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('waiver-actions-42')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('waiver-history-financial-report-41')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Application 41 · Revision 1 · Active'), findsOneWidget);
      expect(
        find.textContaining('Approved financial snapshot'),
        findsOneWidget,
      );
      expect(requests.last, endsWith('/waiver-applications/41'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'approval history opens the financial report using the application ID',
    (tester) async {
      _surface(tester, const Size(1440, 1000));
      final requests = <String>[];
      final api = ApprovalApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          requests.add(request.url.path);
          return _json(_application(status: 'SUPERSEDED'));
        }),
      );
      final item = ApprovalItem.fromJson({
        'key': 'WAIVER_APPLICATION:41',
        'type': 'WAIVER_APPLICATION',
        'entityId': 41,
        'category': 'Waivers',
        'title': 'New discount · Tuition support',
        'status': 'APPROVED',
        'academicPeriod': 'First Term',
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () => showApprovalItemPanel(
                  context: context,
                  item: item,
                  onAction: (_, _) async {},
                  correctionRepository: api,
                  schoolId: 'SCH-QA',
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
      final button = find.byKey(const Key('waiver-detail-financial-report'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        requests.single,
        endsWith('/api/schools/SCH-QA/waiver-applications/41'),
      );
      expect(
        find.text('Application 41 · Revision 1 · Superseded'),
        findsOneWidget,
      );
      expect(find.text('Financial impact report'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

WaiverFinancialReport _report(Map<String, dynamic> application) =>
    WaiverFinancialReport(
      schoolId: 'SCH-QA',
      schoolName: 'Training School',
      termLabel: 'First Term 2026-2027',
      generatedAt: DateTime(2026, 12, 19, 15),
      application: WaiverApplication.fromJson(application),
    );

void _surface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _launcher({
  required Future<WaiverApplication> Function() load,
  required WaiverReportFileDownloader download,
}) => MaterialApp(
  theme: AppTheme.light,
  home: Scaffold(
    body: Builder(
      builder: (context) => FilledButton(
        onPressed: () => showWaiverFinancialReport(
          context,
          schoolId: 'SCH-QA',
          schoolName: 'Training School',
          termLabel: 'First Term',
          loadApplication: load,
          downloadFile: download,
        ),
        child: const Text('Open report'),
      ),
    ),
  ),
);

http.Response _json(Object data) => http.Response(
  jsonEncode(data),
  200,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _fee(
  int id,
  num assessed,
  num eligible,
  num before,
  num after,
) => {
  'assessmentId': id,
  'feeName': 'Tuition',
  'assessedAmount': assessed,
  'eligibleAmount': eligible,
  'previousDiscount': before,
  'proposedDiscount': after,
};

Map<String, dynamic> _student(
  String id,
  String name, {
  required bool eligible,
  required String reason,
  num eligibleAmount = 0,
  num previousDiscount = 0,
  num afterDiscount = 0,
  num previousPayable = 0,
  num afterPayable = 0,
  num paid = 0,
  String section = 'Primary 1 A',
  List<Map<String, dynamic>> fees = const [],
}) => {
  'customStudentId': id,
  'studentName': name,
  'sectionName': section,
  'eligible': eligible,
  'reason': reason,
  'eligibleAmount': eligibleAmount,
  'previousDiscount': previousDiscount,
  'proposedDiscount': afterDiscount,
  'previousPayable': previousPayable,
  'proposedPayable': afterPayable,
  'paid': paid,
  'previousBalance': previousPayable - paid,
  'proposedBalance': afterPayable - paid,
  'fees': fees,
};

List<Map<String, dynamic>> get _students => [
  _student(
    'STU-1',
    'Ɛsi Ɔfori',
    eligible: true,
    eligibleAmount: 100,
    afterDiscount: 25,
    previousPayable: 150,
    afterPayable: 125,
    paid: 130,
    reason: 'Eligible',
    fees: [_fee(101, 100, 100, 0, 25)],
  ),
  _student(
    'STU-2',
    'Ama Mensah',
    eligible: true,
    eligibleAmount: 80,
    afterDiscount: 20,
    previousPayable: 80,
    afterPayable: 60,
    reason: 'Eligible',
    fees: [_fee(102, 80, 80, 0, 20)],
  ),
  _student(
    'STU-3',
    '=SUM(1+1)',
    eligible: false,
    reason: 'Selected fee has not been assessed, "verify"',
    previousPayable: 60,
    afterPayable: 60,
    paid: 50,
    section: 'Primary 1 B',
  ),
  _student(
    'STU-4',
    'Test Student',
    eligible: false,
    reason: 'No active fee assessments',
    section: 'Primary 1 B',
  ),
];

Map<String, dynamic> _application({
  int id = 41,
  int revision = 1,
  String status = 'ACTIVE',
  String changeType = 'NEW',
  bool summary = false,
  List<Map<String, dynamic>>? students,
}) {
  final rows = students ?? _students;
  final eligible = rows.where((student) => student['eligible'] == true).length;
  num sum(String key) =>
      rows.fold<num>(0, (total, student) => total + (student[key] as num));
  return {
    'id': id,
    'groupKey': 'qa-group',
    'revisionNumber': revision,
    'status': status,
    'changeType': changeType,
    'version': 1,
    'requesterName': 'Finance QA',
    'approverName': 'Approver QA',
    'createdAt': [2026, 12, 10, 10, 1],
    if (status != 'PENDING_APPROVAL') 'decidedAt': [2026, 12, 10, 13, 30, 55],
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
        'reason': 'Approved tuition support for selected students',
        'revoke': changeType == 'REVOCATION',
        if (revision > 1) 'previousApplicationId': 41,
      },
      'eligibleStudents': eligible,
      'skippedStudents': rows.length - eligible,
      'totalEligibleFees': rows
          .where((student) => student['eligible'] == true)
          .fold<num>(
            0,
            (total, student) => total + (student['eligibleAmount'] as num),
          ),
      'previousDiscount': sum('previousDiscount'),
      'proposedDiscount': sum('proposedDiscount'),
      'discountChange': sum('proposedDiscount') - sum('previousDiscount'),
      'students': summary ? [] : rows,
    },
  };
}
