import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_management_app/src/reports/domain/data_export_models.dart';
import 'package:school_management_app/src/reports/domain/management_report_models.dart';
import 'package:school_management_app/src/reports/presentation/data_exports_panel.dart';
import 'package:school_management_app/src/reports/presentation/reports_library_screen.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

class _FakeReports implements ManagementReportRepository, DataExportRepository {
  final downloads = <String>[];
  final dataExportRequests = <DataExportRequest>[];
  final dataExportDownloads = <int>[];
  List<DataExportHistoryItem> exports = [];
  @override
  Future<List<int>> downloadPdf(
    String schoolId,
    int termId,
    String type,
  ) async {
    downloads.add('$schoolId:$termId:$type');
    return [37, 80, 68, 70];
  }

  @override
  Future<List<ManagementReport>> list(String schoolId) async => [
    _report('HEADMASTER', 'Headmaster management report'),
    _report('OWNER', 'Full school term management report'),
    _report(
      'FACILITY',
      'End-of-term facility inspection',
      metrics: const {
        'status': 'Completed',
        'areasRecorded': 53,
        'attentionItems': 3,
      },
    ),
    _report(
      'FINANCE',
      'Comprehensive term financial report',
      category: 'FINANCE',
      metrics: const {
        'billed': 12000.0,
        'collected': 9600.0,
        'collectionRate': '80%',
      },
      sections: const [
        ManagementReportSection(
          title: 'Collection pace',
          headers: ['Period', 'Collected', 'Share of billed', 'Cumulative'],
          rows: [
            ['Days 1–20', 4800.0, '40%', '40%'],
            ['Days 21–40', 2400.0, '20%', '60%'],
          ],
        ),
      ],
    ),
    _report(
      'STUDENT_ATTENDANCE',
      'Student attendance report',
      category: 'OPERATIONS',
    ),
    _report(
      'STUDENT_REPORTS',
      'Student report-card summary',
      category: 'ACADEMIC',
    ),
    _report(
      'ACADEMIC_PERFORMANCE',
      'Academic performance report',
      category: 'ACADEMIC',
    ),
    _report('ADMISSIONS', 'Admissions term report', category: 'OPERATIONS'),
    _report(
      'STAFF_ATTENDANCE',
      'Staff attendance report',
      category: 'OPERATIONS',
    ),
    _report('INCIDENTS', 'Incident report', category: 'OPERATIONS'),
    _report(
      'STAFF_PERFORMANCE',
      'Staff performance review report',
      category: 'OPERATIONS',
    ),
    _report(
      'CONFIDENTIAL_NEW',
      'Unclassified confidential report',
      category: 'OPERATIONS',
    ),
    ManagementReport(
      id: '2:READINESS',
      termId: 2,
      type: 'READINESS',
      title: 'Second Term readiness',
      description: 'Live term dates and readiness.',
      category: 'TERM',
      status: 'LIVE',
      academicYear: '2026-2027',
      term: 'Second Term',
      metrics: const {'operationalStart': '2026-12-12'},
      sections: const [],
      notes: const [],
    ),
  ];

  @override
  Future<DataExportOptions> dataExportOptions(String schoolId) async =>
      DataExportOptions(
        datasets: const [
          DataExportDataset(
            code: 'FEES_PAYMENTS',
            label: 'Fees and payments',
            description: 'Obligations, receipts and allocations',
            exports: [
              DataExportFile(
                code: 'fee-payments.csv',
                fileName: 'fee-payments.csv',
                label: 'Fee-payment receipts',
                description: 'One row for every payment received.',
                fields: ['receipt_number', 'payment_date', 'amount'],
              ),
            ],
          ),
          DataExportDataset(
            code: 'STUDENT_ATTENDANCE',
            label: 'Student attendance',
            description: 'One row per recorded mark',
            exports: [
              DataExportFile(
                code: 'student-attendance-marks.csv',
                fileName: 'student-attendance-marks.csv',
                label: 'Daily student attendance',
                description: 'One student attendance mark for one date.',
                fields: ['student_id', 'attendance_date', 'status'],
              ),
            ],
          ),
        ],
        terms: [
          DataExportTerm(
            id: 2,
            academicYear: '2026-2027',
            term: 'Second Term',
            status: 'ACTIVE',
            current: true,
            startDate: DateTime(2026, 12, 12),
            endDate: DateTime(2027, 4, 30),
          ),
          DataExportTerm(
            id: 1,
            academicYear: '2026-2027',
            term: 'First Term',
            status: 'CLOSED',
            current: false,
            startDate: DateTime(2026, 8, 25),
            endDate: DateTime(2026, 12, 11),
          ),
        ],
        classes: const [DataExportOptionItem(id: 7, name: 'JHS 2 - Section 1')],
        paymentMethods: const [
          DataExportOptionItem(id: 3, name: 'Mobile Money'),
        ],
        statusOptions: const ['COMPLETED', 'PENDING'],
        canIncludeIdentities: true,
        maximumRows: 250000,
      );

  @override
  Future<List<DataExportHistoryItem>> dataExportHistory(
    String schoolId,
  ) async => exports;

  @override
  Future<DataExportPreview> previewDataExport(
    String schoolId,
    DataExportRequest request,
  ) async {
    dataExportRequests.add(request);
    return const DataExportPreview(
      totalRecords: 42,
      files: {'fee-payments.csv': 30, 'payment-allocations.csv': 12},
      overLimit: false,
      period: '2026-12-12 to 2027-04-30',
    );
  }

  @override
  Future<DataExportDownload> createDataExport(
    String schoolId,
    DataExportRequest request,
  ) async {
    dataExportRequests.add(request);
    exports = [
      DataExportHistoryItem(
        id: 9,
        fileName: 'fee-payments-20261015.csv',
        datasets: request.datasets,
        rowCount: 42,
        anonymized: request.anonymized,
        generatedBy: 'Nana Boateng',
        generatedAt: DateTime(2026, 10, 15),
      ),
    ];
    return const DataExportDownload(
      fileName: 'fee-payments-20261015.csv',
      bytes: [105, 100, 44, 97, 109, 111, 117, 110, 116],
    );
  }

  @override
  Future<DataExportDownload> downloadDataExport(
    String schoolId,
    int exportId,
    String fileName,
  ) async {
    dataExportDownloads.add(exportId);
    return DataExportDownload(fileName: fileName, bytes: const [80, 75, 3, 4]);
  }

  static ManagementReport _report(
    String type,
    String title, {
    String category = 'TERM',
    Map<String, Object?> metrics = const {'status': 'Complete'},
    List<ManagementReportSection> sections = const [],
  }) => ManagementReport(
    id: '1:$type',
    termId: 1,
    type: type,
    title: title,
    description: 'Concise report from recorded school data.',
    category: category,
    status: 'FINAL_LOCKED',
    academicYear: '2026-2027',
    term: 'First Term',
    closedAt: DateTime(2026, 10, 11),
    metrics: metrics,
    sections: sections,
    notes: const ['No material exception was identified.'],
  );
}

void main() {
  late _FakeReports reports;
  Widget buildScreen({String role = 'OWNER'}) {
    reports = _FakeReports();
    return MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: ReportsLibraryScreen(
          schoolName: 'SMA Demonstration Academy',
          schoolId: 'SMA-001',
          academicYear: '2026-2027',
          currentTerm: 'Second Term',
          viewerRole: role,
          repository: reports,
          dataExportRepository: reports,
        ),
      ),
    );
  }

  void size(WidgetTester tester) {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('shows live and locked reports loaded from the repository', (
    tester,
  ) async {
    size(tester);
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('reports-library-screen')),
      findsOneWidget,
    );
    expect(find.text('Headmaster management report'), findsWidgets);
    expect(find.text('Full school term management report'), findsWidgets);
    expect(find.text('End-of-term facility inspection'), findsWidgets);
    expect(find.text('Owner / Proprietor report access'), findsOneWidget);
    expect(find.text('Final · Locked'), findsWidgets);
    expect(find.text('Live'), findsWidgets);
  });

  testWidgets('previews real finance metrics and collection pace', (
    tester,
  ) async {
    size(tester);
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();
    final view = find.byKey(const ValueKey('report-view-1-FINANCE'));
    await tester.ensureVisible(view);
    await tester.pumpAndSettle();
    await tester.tap(view);
    await tester.pumpAndSettle();
    expect(find.text('Collection pace'), findsOneWidget);
    expect(find.text('80%'), findsOneWidget);
    expect(find.text('Days 1–20'), findsOneWidget);
    expect(
      find.text(
        'Final snapshot — these figures were locked when the term closed.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('requests the selected backend report PDF', (tester) async {
    size(tester);
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('report-download-1-HEADMASTER')),
    );
    await tester.pumpAndSettle();
    expect(reports.downloads, contains('SMA-001:1:HEADMASTER'));
  });

  testWidgets('downloads one specific CSV directly', (tester) async {
    size(tester);
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Data exports'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('data-exports-panel')), findsOneWidget);
    expect(
      find.text('Download recorded data for further analysis'),
      findsOneWidget,
    );

    final feesArea = find.byKey(
      const ValueKey('data-export-area-FEES_PAYMENTS'),
    );
    await tester.ensureVisible(feesArea);
    await tester.tap(feesArea);
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('select-data-export-fee-payments.csv')),
    );
    await tester.tap(
      find.byKey(const ValueKey('select-data-export-fee-payments.csv')),
    );
    await tester.pumpAndSettle();

    expect(reports.dataExportRequests.single.termIds, [2]);
    expect(reports.dataExportRequests.single.allAvailable, isFalse);
    expect(reports.dataExportRequests.single.datasets, ['FEES_PAYMENTS']);
    expect(reports.dataExportRequests.single.exportFile, 'fee-payments.csv');
    expect(reports.dataExportRequests.single.classIds, isEmpty);
    expect(reports.dataExportRequests.single.statuses, isEmpty);
    expect(reports.dataExportRequests.single.anonymized, isFalse);
    expect(find.text('Names and personal details'), findsNothing);
    expect(find.text('Check records'), findsNothing);
    expect(find.text('Recent CSV downloads'), findsNothing);
  });

  testWidgets('uses the selected period for a direct CSV download', (
    tester,
  ) async {
    size(tester);
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data exports'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('data-export-term-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('First Term').last);
    await tester.pumpAndSettle();
    final mobileFeesArea = find.byKey(
      const ValueKey('data-export-area-FEES_PAYMENTS'),
    );
    await tester.ensureVisible(mobileFeesArea);
    await tester.tap(mobileFeesArea);
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('select-data-export-fee-payments.csv')),
    );
    await tester.tap(
      find.byKey(const ValueKey('select-data-export-fee-payments.csv')),
    );
    await tester.pumpAndSettle();
    expect(reports.dataExportRequests.single.termIds, [1]);
  });

  testWidgets('accepts typed dates for a direct CSV download', (tester) async {
    size(tester);
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data exports'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('data-export-term-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom date range').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('data-export-start-date')),
      '01/10/2026',
    );
    await tester.enterText(
      find.byKey(const ValueKey('data-export-end-date')),
      '31/10/2026',
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('select-data-export-fee-payments.csv')),
    );
    await tester.tap(
      find.byKey(const ValueKey('select-data-export-fee-payments.csv')),
    );
    await tester.pumpAndSettle();
    expect(reports.dataExportRequests.single.startDate, DateTime(2026, 10, 1));
    expect(reports.dataExportRequests.single.endDate, DateTime(2026, 10, 31));
  });

  testWidgets('searches CSV downloads across all categories', (tester) async {
    size(tester);
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data exports'));
    await tester.pumpAndSettle();

    final search = find.byKey(const ValueKey('data-export-search'));
    await tester.ensureVisible(search);
    await tester.enterText(search, 'attendance');
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('data-export-search-results')),
      findsOneWidget,
    );
    expect(find.text('Daily student attendance'), findsOneWidget);
    expect(find.text('Fee-payment receipts'), findsNothing);

    await tester.ensureVisible(
      find.byKey(
        const ValueKey('select-data-export-student-attendance-marks.csv'),
      ),
    );
    await tester.tap(
      find.byKey(
        const ValueKey('select-data-export-student-attendance-marks.csv'),
      ),
    );
    await tester.pumpAndSettle();
    expect(reports.dataExportRequests.single.datasets, ['STUDENT_ATTENDANCE']);
    expect(find.text('Close'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('clear-data-export-filters')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('data-export-search-results')),
      findsNothing,
    );
    expect(find.text('Fee-payment receipts'), findsOneWidget);
  });

  testWidgets('teachers do not see the school-wide raw data export workspace', (
    tester,
  ) async {
    size(tester);
    await tester.pumpWidget(buildScreen(role: 'CLASS_TEACHER'));
    await tester.pumpAndSettle();

    expect(find.text('Data exports'), findsNothing);
    expect(find.byKey(const ValueKey('data-exports-panel')), findsNothing);
  });

  testWidgets('direct raw data exports remain usable on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    reports = _FakeReports();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: DataExportsPanel(schoolId: 'SMA-001', repository: reports),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final mobileFeesArea = find.byKey(
      const ValueKey('data-export-area-FEES_PAYMENTS'),
    );
    await tester.ensureVisible(mobileFeesArea);
    await tester.tap(mobileFeesArea);
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('select-data-export-fee-payments.csv')),
    );
    expect(
      find.byKey(const ValueKey('data-export-filter-card')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('select-data-export-fee-payments.csv')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  final roleCases =
      <
        ({String role, String label, List<String> visible, List<String> hidden})
      >[
        (
          role: 'OWNER',
          label: 'Owner / Proprietor',
          visible: [
            'Full school term management report',
            'Headmaster management report',
            'Comprehensive term financial report',
            'Unclassified confidential report',
          ],
          hidden: [],
        ),
        (
          role: 'HEADMASTER',
          label: 'Headmaster',
          visible: [
            'Full school term management report',
            'Headmaster management report',
            'Comprehensive term financial report',
            'Incident report',
          ],
          hidden: [],
        ),
        (
          role: 'HEAD_TEACHER',
          label: 'Head teacher',
          visible: [
            'Full school term management report',
            'Headmaster management report',
            'Comprehensive term financial report',
            'Academic performance report',
          ],
          hidden: ['Unclassified confidential report'],
        ),
        (
          role: 'ASSISTANT_HEAD_TEACHER',
          label: 'Assistant head teacher',
          visible: [
            'Academic performance report',
            'Student attendance report',
            'End-of-term facility inspection',
          ],
          hidden: [
            'Full school term management report',
            'Headmaster management report',
            'Comprehensive term financial report',
          ],
        ),
        (
          role: 'ADMINISTRATOR',
          label: 'Administrator',
          visible: [
            'Full school term management report',
            'Comprehensive term financial report',
            'Admissions term report',
            'Staff performance review report',
          ],
          hidden: [
            'Headmaster management report',
            'Unclassified confidential report',
          ],
        ),
        (
          role: 'BURSAR',
          label: 'Bursar',
          visible: [
            'Comprehensive term financial report',
            'Second Term readiness',
          ],
          hidden: [
            'Full school term management report',
            'Headmaster management report',
            'Academic performance report',
            'End-of-term facility inspection',
          ],
        ),
        (
          role: 'SECRETARY',
          label: 'Secretary',
          visible: [
            'Admissions term report',
            'Student attendance report',
            'End-of-term facility inspection',
          ],
          hidden: [
            'Full school term management report',
            'Comprehensive term financial report',
            'Incident report',
          ],
        ),
        (
          role: 'CLASS_TEACHER',
          label: 'Teacher',
          visible: ['Student attendance report', 'Student report-card summary'],
          hidden: [
            'Full school term management report',
            'Comprehensive term financial report',
            'Academic performance report',
            'Staff attendance report',
          ],
        ),
        (
          role: 'SUBJECT_TEACHER',
          label: 'Teacher',
          visible: ['Student attendance report', 'Student report-card summary'],
          hidden: [
            'Full school term management report',
            'Comprehensive term financial report',
          ],
        ),
      ];

  for (final roleCase in roleCases) {
    testWidgets('${roleCase.role} sees only assigned reports', (tester) async {
      size(tester);
      await tester.pumpWidget(buildScreen(role: roleCase.role));
      await tester.pumpAndSettle();

      expect(find.text('${roleCase.label} report access'), findsOneWidget);
      for (final title in roleCase.visible) {
        expect(
          find.text(title),
          findsWidgets,
          reason: '$title should be visible',
        );
      }
      for (final title in roleCase.hidden) {
        expect(
          find.text(title),
          findsNothing,
          reason: '$title should be hidden',
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('restricted role downloads only an assigned report', (
    tester,
  ) async {
    size(tester);
    await tester.pumpWidget(buildScreen(role: 'BURSAR'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('report-download-1-OWNER')), findsNothing);
    final financeDownload = find.byKey(
      const ValueKey('report-download-1-FINANCE'),
    );
    await tester.ensureVisible(financeDownload);
    await tester.tap(financeDownload);
    await tester.pumpAndSettle();
    expect(reports.downloads, ['SMA-001:1:FINANCE']);
  });
}
