import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/dashboard/data/api_dashboard_repository.dart';
import 'package:school_management_app/src/fees/data/fee_api_client.dart';
import 'package:school_management_app/src/fees/presentation/payment_reversals_content.dart';

void main() {
  test(
    'dashboard only requests reversals in an authorised workspace',
    () async {
      var requests = 0;
      final repository = ApiDashboardRepository(
        accessToken: 'demo',
        administratorName: 'Demo',
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/api/payments/schools/SCH-001/reversals')) {
            requests++;
            return http.Response(
              jsonEncode([
                {'id': 1, 'termId': 44, 'status': 'PENDING_APPROVAL'},
              ]),
              200,
            );
          }
          if (path.endsWith('/academic-context/current')) {
            return http.Response('{"id":44}', 200);
          }
          if (path.endsWith('/student-waivers') || path.endsWith('/search')) {
            return http.Response('[]', 200);
          }
          return http.Response('{}', 200);
        }),
      );

      Future<void> check(String role, bool allowed) async {
        final previous = requests;
        final dashboard = await repository.getAdministratorDashboard(
          'SCH-001',
          activeRole: role,
        );
        expect(requests - previous, allowed ? 1 : 0, reason: role);
        expect(
          dashboard.alerts.any((alert) => alert.title.contains('reversals')),
          allowed,
          reason: role,
        );
      }

      for (final role in [
        'SECRETARY',
        'ASSISTANT_HEAD_TEACHER',
        'CLASS_TEACHER',
        'ACCOUNTANT',
        '',
      ]) {
        await check(role, false);
      }
      for (final role in [
        'ADMINISTRATOR',
        'HEAD_TEACHER',
        'HEADMASTER',
        'ADMIN',
        ' bursar ',
      ]) {
        await check(role, true);
      }
      await check('SECRETARY', false);
    },
  );

  Future<void> openPendingReversal(
    WidgetTester tester, {
    required int currentUserId,
    String status = 'PENDING_APPROVAL',
  }) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var reversalLoads = 0;
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/fee-adjustments/approvers')) {
          return http.Response(
            jsonEncode([
              {'id': 7, 'name': 'Nana Boateng', 'role': 'ADMINISTRATOR'},
              {'id': 8, 'name': 'Akosua Owusu', 'role': 'ADMINISTRATOR'},
            ]),
            200,
          );
        }
        reversalLoads++;
        return http.Response(
          jsonEncode([
            {
              'id': 41,
              'paymentId': 6,
              'paymentReference': 'PAY303DMS8H8F',
              'receiptNumber': 'RCP5R99CH7255',
              'customStudentId': 'STU-001-1730',
              'studentName': 'Ama Serwaa Ofori',
              'termId': 3,
              'amount': 100,
              'status': status,
              'reason': 'Duplicate payment entered for audit testing',
              'requestedBy': '7',
              'requesterName': 'Nana Boateng',
              'approverId': 8,
              'approverName': 'Akosua Owusu',
              'createdAt': '2026-08-22T09:00:00',
            },
          ]),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1400,
            height: 900,
            child: SingleChildScrollView(
              child: PaymentReversalsContent(
                api: api,
                customSchoolId: 'SMA-DEMO-001',
                currentTermId: 3,
                currentUserId: currentUserId,
                onChanged: () async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'RCP-5R99-CH-7255');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(DataTable),
        matching: find.text('RCP-5R99-CH-7255'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Ama Serwaa Ofori'));
    await tester.pumpAndSettle();
    expect(reversalLoads, 1);
  }

  testWidgets('requester sees requester actions but not approval actions', (
    tester,
  ) async {
    await openPendingReversal(tester, currentUserId: 7);

    expect(find.text('Manage payment reversal'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Change approver'), findsOneWidget);
    expect(find.text('Reject'), findsNothing);
    expect(find.text('Approve'), findsNothing);
  });

  testWidgets('assigned approver sees approval actions only', (tester) async {
    await openPendingReversal(tester, currentUserId: 8);

    expect(find.text('Review payment reversal'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    expect(find.text('Change approver'), findsNothing);
    expect(find.text('Reject'), findsOneWidget);
    expect(find.text('Approve'), findsOneWidget);
  });
  testWidgets('unassigned viewer sees read-only details', (tester) async {
    await openPendingReversal(tester, currentUserId: 9);

    expect(find.text('Payment reversal details'), findsOneWidget);
    expect(find.text('Action reason'), findsNothing);
    expect(find.text('Approve'), findsNothing);
    expect(find.text('Reject'), findsNothing);
  });

  testWidgets('completed reversal is read-only for its approver', (
    tester,
  ) async {
    await openPendingReversal(tester, currentUserId: 8, status: 'APPROVED');

    expect(find.text('Payment reversal details'), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.text('RCP-5R99-CH-7255')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('PAY-303D-MS-8H8F')),
      findsOneWidget,
    );
    expect(find.text('Confirmation'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);
  });
}
