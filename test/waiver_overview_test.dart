import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/fees/data/fee_api_client.dart';
import 'package:school_management_app/src/fees/presentation/fee_management_screen.dart';
import 'package:school_management_app/src/fees/presentation/waiver_applications_content.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  testWidgets('waiver overview summarizes active and pending records', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/academic-context/current')) {
        return http.Response(
          jsonEncode({
            'academicTerm': {
              'id': 44,
              'termType': {'name': 'First Term'},
            },
            'academicYear': {'year': '2026-2027'},
          }),
          200,
        );
      }
      if (path.endsWith('/api/academic-terms')) {
        return http.Response(
          jsonEncode([
            {
              'id': 44,
              'termName': 'First Term',
              'academicYear': '2026-2027',
              'isCurrentTerm': true,
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/fee-management/overview')) {
        return http.Response(
          jsonEncode({
            'termId': 44,
            'termName': 'First Term',
            'academicYear': '2026-2027',
            'collectionByClass': <dynamic>[],
            'outstandingArrears': <dynamic>[],
          }),
          200,
        );
      }
      if (path.endsWith('/fee-adjustments/paginated')) {
        return http.Response(
          jsonEncode({'content': [], 'totalElements': 0}),
          200,
        );
      }
      if (path.endsWith('/waiver-applications')) {
        return http.Response(jsonEncode([]), 200);
      }
      if (path.endsWith('/waiver-types')) {
        return http.Response(
          jsonEncode([
            {
              'id': 9,
              'name': 'Partial bursary',
              'description': 'Tuition support',
              'valueType': 'FIXED_AMOUNT',
              'defaultValue': 250,
              'scope': 'ALL_FEES',
              'active': true,
            },
          ]),
          200,
        );
      }
      if (path.endsWith('/fee-management/students')) {
        return http.Response(
          jsonEncode({
            'content': [
              {
                'customStudentId': 'STU-066',
                'studentName': 'Serwah Attah',
                'className': 'Nursery 1',
              },
            ],
            'totalElements': 1,
          }),
          200,
        );
      }
      if (path.endsWith('/students/STU-066/fee-account')) {
        return http.Response(
          jsonEncode({
            'customStudentId': 'STU-066',
            'studentName': 'Serwah Attah',
            'totalFees': 4,
            'totalAdjustments': 200,
            'totalExpected': 204,
            'totalPaid': 100,
            'balance': 104,
            'assessments': [
              {
                'assessmentId': 9,
                'feeName': 'Activities Fee',
                'amount': 2,
                'adjustedAmount': 502,
              },
              {
                'assessmentId': 10,
                'feeName': 'Admission Fee',
                'amount': 2,
                'adjustedAmount': -298,
              },
            ],
          }),
          200,
        );
      }
      if (path.endsWith('/student-waivers')) {
        return http.Response(
          jsonEncode([
            _waiver(
              id: 71,
              studentId: 'STU-044',
              studentName: 'Ama Mensah',
              amount: 250,
              status: 'ACTIVE',
            ),
            _waiver(
              id: 72,
              studentId: 'STU-052',
              studentName: 'Kojo Boateng',
              amount: 100,
              status: 'PENDING_APPROVAL',
            ),
            _waiver(
              id: 73,
              studentId: 'STU-044',
              studentName: 'Ama Mensah',
              amount: 50,
              status: 'ACTIVE',
            ),
            {
              ..._waiver(
                id: 74,
                studentId: 'STU-044',
                studentName: 'Ama Mensah',
                amount: -75,
                status: 'ACTIVE',
              ),
              'adjustmentType': 'SURCHARGE',
              'applicationId': 25,
              'value': 75,
            },
          ]),
          200,
        );
      }
      return http.Response('Not found: $path', 404);
    });

    String? openedStudentId;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: FeeManagementScreen(
            customSchoolId: 'SCH-001',
            schoolName: 'Test School',
            accessToken: 'token',
            api: FeeApiClient(accessToken: 'token', client: client),
            onOpenStudent: (studentId) => openedStudentId = studentId,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final adjustmentsMenu = find.byKey(const ValueKey('fee-adjustments-menu'));
    expect(adjustmentsMenu, findsOneWidget);
    expect(find.text('Fee Adjustments'), findsNothing);
    expect(find.text('Group Adjustments'), findsNothing);
    await tester.tap(adjustmentsMenu);
    await tester.pumpAndSettle();
    expect(find.text('Individual'), findsOneWidget);
    expect(find.text('Group'), findsOneWidget);
    await tester.tap(find.text('Individual'));
    await tester.pumpAndSettle();
    expect(find.text('Individual fee adjustments'), findsOneWidget);

    await tester.tap(adjustmentsMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Group'));
    await tester.pumpAndSettle();

    expect(find.text('Group fee adjustments'), findsOneWidget);
    expect(find.text('Individual fee adjustments'), findsNothing);
    final applyTemplate = find.byKey(const Key('apply-group-template'));
    final createTemplate = find.byKey(const Key('add-waiver-type'));
    final individualDiscount = find.byKey(
      const Key('assign-individual-discount'),
    );
    expect(tester.widget(applyTemplate), isA<FilledButton>());
    expect(tester.widget(createTemplate), isA<OutlinedButton>());
    expect(individualDiscount, findsNothing);
    expect(find.byKey(const Key('waiver-summary-total')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('waiver-summary-total')),
        matching: find.text('GH₵ 300'),
      ),
      findsOneWidget,
    );
    expect(find.text('Partial bursary'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('group-adjustment-summary-surcharges')),
        matching: find.text('GH₵ 75'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('waiver-summary-students')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('waiver-summary-pending')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('waiver-view-applications')));
    await tester.pumpAndSettle();
    expect(applyTemplate, findsOneWidget);
    expect(createTemplate, findsNothing);
    expect(individualDiscount, findsNothing);

    await tester.tap(find.byKey(const Key('waiver-view-students')));
    await tester.pumpAndSettle();

    expect(applyTemplate, findsOneWidget);
    expect(createTemplate, findsNothing);
    expect(tester.widget(individualDiscount), isA<TextButton>());
    expect(find.text('Ama Mensah'), findsOneWidget);
    expect(find.text('STU-044'), findsOneWidget);
    expect(find.text('GH₵ 300'), findsWidgets);
    expect(find.text('Kojo Boateng'), findsOneWidget);

    await tester.tap(find.text('Ama Mensah'));
    expect(openedStudentId, 'STU-044');

    await tester.tap(find.text('Individual discount'));
    await tester.pumpAndSettle();
    expect(find.text('Template discount'), findsOneWidget);
    expect(find.text('GH₵ 250 discount'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Amount (GH₵) *'), findsNothing);
    await tester.enterText(
      find.byKey(const Key('waiver-student-search')),
      'Serwah',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('waiver-student-STU-066')));
    await tester.pumpAndSettle();
    final summary = find.byType(FeeAdjustmentSummary);
    expect(
      find.descendant(
        of: summary,
        matching: find.text('Fees eligible for discount'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summary, matching: find.text('GH₵ 204')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: summary,
        matching: find.text('Discount (fixed amount)'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summary, matching: find.text('−GH₵ 204')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summary, matching: find.text('Total payable')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summary, matching: find.text('GH₵ 0')),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('mobile fee navigation groups individual and group adjustments', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final calls = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      calls.add(path);
      Object body;
      if (path.endsWith('/academic-context/current')) {
        body = {
          'academicTerm': {
            'id': 44,
            'termType': {'name': 'First Term'},
          },
          'academicYear': {'year': '2026-2027'},
        };
      } else if (path.endsWith('/academic-terms')) {
        body = [
          {
            'id': 44,
            'termName': 'First Term',
            'academicYear': '2026-2027',
            'isCurrentTerm': true,
          },
        ];
      } else if (path.endsWith('/fee-management/overview')) {
        body = {
          'termId': 44,
          'termName': 'First Term',
          'academicYear': '2026-2027',
          'collectionByClass': [],
          'outstandingArrears': [],
        };
      } else if (path.endsWith('/fee-adjustments/paginated')) {
        body = {'content': [], 'totalElements': 0};
      } else if (path.endsWith('/waiver-types') ||
          path.endsWith('/student-waivers') ||
          path.endsWith('/waiver-applications')) {
        body = [];
      } else {
        return http.Response('Not found: $path', 404);
      }
      return http.Response(jsonEncode(body), 200);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: FeeManagementScreen(
            customSchoolId: 'SCH-001',
            schoolName: 'Test School',
            accessToken: 'token',
            api: FeeApiClient(accessToken: 'token', client: client),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final selector = find.byKey(const ValueKey('fee-section-selector'));
    final submenu = find.byKey(const ValueKey('fee-adjustments-submenu'));
    expect(selector, findsOneWidget);
    expect(submenu, findsNothing);
    expect(find.byKey(const ValueKey('fee-adjustments-menu')), findsNothing);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(find.text('Adjustments'), findsOneWidget);
    expect(find.text('Group Adjustments'), findsNothing);
    expect(find.text('Fee Adjustments'), findsNothing);
    await tester.tap(find.text('Adjustments'));
    await tester.pumpAndSettle();
    expect(submenu, findsOneWidget);
    expect(find.text('Individual fee adjustments'), findsOneWidget);
    expect(calls.any((path) => path.endsWith('/waiver-applications')), isFalse);

    await tester.tap(
      find.descendant(of: submenu, matching: find.text('Group')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Group fee adjustments'), findsOneWidget);
    expect(find.text('Individual fee adjustments'), findsNothing);
    expect(calls.any((path) => path.endsWith('/waiver-applications')), isTrue);
    await tester.tap(
      find.descendant(of: submenu, matching: find.text('Individual')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Individual fee adjustments'), findsOneWidget);

    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Overview').last);
    await tester.pumpAndSettle();
    expect(submenu, findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Map<String, dynamic> _waiver({
  required int id,
  required String studentId,
  required String studentName,
  required double amount,
  required String status,
}) {
  return {
    'id': id,
    'academicTermId': 44,
    'customStudentId': studentId,
    'studentName': studentName,
    'className': 'Basic 6',
    'waiverTypeId': 9,
    'waiverType': 'Partial bursary',
    'valueType': 'FIXED_AMOUNT',
    'value': amount,
    'scope': 'ALL_FEES',
    'eligibleAmount': 500,
    'waivedAmount': amount,
    'reason': 'Approved support',
    'status': status,
    'createdById': 12,
    'createdByName': 'Kofi Nketia',
    'assignedApproverId': 18,
    'assignedApproverName': 'Adjoa Mensah',
    'changeType': 'NEW',
    'creatorOwned': status != 'ACTIVE',
    'canApprove': false,
    'createdAt': '2026-08-30T10:00:00Z',
    'assessments': <dynamic>[],
  };
}
