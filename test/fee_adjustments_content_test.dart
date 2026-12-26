import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/fees/data/fee_api_client.dart';
import 'package:school_management_app/src/fees/presentation/fee_adjustments_content.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  Future<void> pumpAdjustments(
    WidgetTester tester, {
    required FeeApiClient api,
    double width = 1600,
    int userId = 12,
  }) async {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: FeeAdjustmentsContent(
              api: api,
              customSchoolId: 'SCH-001',
              termId: 44,
              currentUserId: userId,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('loads the real paginated queue and filters the current page', (
    tester,
  ) async {
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient(
        (request) async => http.Response(_pageJson(status: 'PENDING'), 200),
      ),
    );
    await pumpAdjustments(tester, api: api);

    expect(find.text('Individual fee adjustments'), findsOneWidget);
    expect(find.text('Kwame Yaw Asante'), findsOneWidget);
    expect(find.text('Showing 1-1 of 1 adjustments'), findsOneWidget);
    expect(find.text('Prototype data'), findsNothing);
    expect(find.text('Nana Boateng · Administrator'), findsOneWidget);
    expect(find.textContaining('ADMINISTRATOR #7'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('adjustments-search')),
      'no match',
    );
    await tester.pump();

    expect(find.text('Kwame Yaw Asante'), findsNothing);
    expect(
      find.text('No adjustments on this page match the filters.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('clear-adjustment-filters')), findsOneWidget);
  });

  testWidgets('approves a pending adjustment through the backend', (
    tester,
  ) async {
    final requests = <http.Request>[];
    var approved = false;
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'POST' && request.url.path.endsWith('/actions')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['action'], 'APPROVE');
          expect(body['reason'], 'Reviewed and confirmed');
          approved = true;
          return http.Response(_adjustmentJson(status: 'APPROVED'), 200);
        }
        return http.Response(
          _pageJson(status: approved ? 'APPROVED' : 'PENDING_APPROVAL'),
          200,
        );
      }),
    );
    await pumpAdjustments(tester, api: api);

    await tester.tap(find.text('Kwame Yaw Asante'));
    await tester.pumpAndSettle();
    expect(find.text('Adjustment review'), findsOneWidget);

    await tester.tap(find.byKey(const Key('adjustment-action-approve')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).last,
      'Reviewed and confirmed',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
    await tester.pumpAndSettle();

    expect(approved, isTrue);
    expect(find.text('Adjustment approved.'), findsOneWidget);
    expect(find.text('Approved'), findsWidgets);
    expect(
      requests.where(
        (request) =>
            request.method == 'POST' && request.url.path.endsWith('/actions'),
      ),
      hasLength(1),
    );
  });

  testWidgets('allows approval without an optional note', (tester) async {
    var approved = false;
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient((request) async {
        if (request.method == 'POST' && request.url.path.endsWith('/actions')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['action'], 'APPROVE');
          expect(body['reason'], '');
          approved = true;
          return http.Response(_adjustmentJson(status: 'APPROVED'), 200);
        }
        return http.Response(
          _pageJson(status: approved ? 'APPROVED' : 'PENDING_APPROVAL'),
          200,
        );
      }),
    );
    await pumpAdjustments(tester, api: api);

    await tester.tap(find.text('Kwame Yaw Asante'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('adjustment-action-approve')));
    await tester.pumpAndSettle();

    expect(find.text('Approval note (optional)'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
    await tester.pumpAndSettle();

    expect(approved, isTrue);
    expect(find.text('Adjustment approved.'), findsOneWidget);
  });

  testWidgets('historical audit records use people names and readable roles', (
    tester,
  ) async {
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient(
        (request) async => http.Response(_pageJson(status: 'PENDING'), 200),
      ),
    );
    await pumpAdjustments(tester, api: api);

    await tester.tap(find.text('Kwame Yaw Asante'));
    await tester.pumpAndSettle();

    expect(find.text('Nana Boateng · Administrator'), findsWidgets);
    expect(find.text('Submit · Nana Boateng · Administrator'), findsOneWidget);
    expect(find.text('Approver: Unassigned → Efua Nyarko'), findsOneWidget);
    expect(find.textContaining('ADMINISTRATOR #7'), findsNothing);
  });

  testWidgets('only the assigned approver gets Review on a pending row', (
    tester,
  ) async {
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient(
        (request) async => http.Response(
          jsonEncode({
            'content': [
              jsonDecode(_adjustmentJson(status: 'PENDING_APPROVAL')),
              {
                ...jsonDecode(_adjustmentJson(status: 'APPROVED')) as Map,
                'id': 43,
              },
              {
                ...jsonDecode(_adjustmentJson(status: 'CANCELLED')) as Map,
                'id': 44,
              },
              {
                ...jsonDecode(_adjustmentJson(status: 'PENDING_APPROVAL'))
                    as Map,
                'id': 45,
                'assignedApproverId': 8,
              },
              {
                ...jsonDecode(_adjustmentJson(status: 'PENDING_APPROVAL'))
                    as Map,
                'id': 46,
                'assignedApproverId': 8,
                'createdById': 12,
              },
              {
                ...jsonDecode(_adjustmentJson(status: 'PENDING')) as Map,
                'id': 47,
              },
            ],
            'number': 0,
            'size': 20,
            'totalElements': 6,
            'totalPages': 1,
          }),
          200,
        ),
      ),
    );
    await pumpAdjustments(tester, api: api);

    expect(find.text('Review'), findsOneWidget);
    expect(find.text('View details'), findsNWidgets(4));
    expect(find.text('Manage'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    await tester.tap(find.byKey(const Key('review-adjustment-43')));
    await tester.pumpAndSettle();
    expect(find.text('Adjustment details'), findsOneWidget);
    expect(find.byKey(const Key('adjustment-action-approve')), findsNothing);
    expect(find.text('Action history'), findsOneWidget);
  });

  testWidgets('sort ties to the server across pages on a narrow viewport', (
    tester,
  ) async {
    final requests = <Map<String, String>>[];
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient((request) async {
        final query = request.url.queryParameters;
        requests.add(query);
        return http.Response(
          _pageJson(status: 'APPROVED')
              .replaceFirst('"number":0', '"number":${query['page']}')
              .replaceFirst(
                '"totalElements":1,"totalPages":1',
                '"totalElements":21,"totalPages":2',
              ),
          200,
        );
      }),
    );
    await pumpAdjustments(tester, api: api, width: 390);
    expect(tester.takeException(), isNull);
    expect(find.byType(Scrollbar), findsOneWidget);
    expect(requests.last['sortBy'], 'date');
    expect(requests.last['ascending'], 'false');

    final tableViewport = find.byType(Scrollbar);
    await tester.drag(tableViewport, const Offset(-285, 0));
    await tester.pumpAndSettle();
    final amount = find.text('Amount');
    await tester.tap(amount);
    await tester.pumpAndSettle();
    expect(requests.last['sortBy'], 'amount');
    expect(requests.last['ascending'], 'true');
    await tester.tap(amount);
    await tester.pumpAndSettle();
    expect(requests.last['ascending'], 'false');
    final next = find.text('Next');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(requests.last['page'], '1');
    expect(requests.last['sortBy'], 'amount');
    expect(requests.last['ascending'], 'false');
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a useful empty state without fallback records', (
    tester,
  ) async {
    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient(
        (request) async => http.Response(
          '{"content":[],"number":0,"size":20,"totalElements":0,"totalPages":0}',
          200,
        ),
      ),
    );
    await pumpAdjustments(tester, api: api);

    expect(find.text('No fee adjustments for this term'), findsOneWidget);
    expect(find.text('Kwame Yaw Asante'), findsNothing);
  });
}

String _pageJson({required String status}) =>
    '{"content":[${_adjustmentJson(status: status)}],"number":0,"size":20,"totalElements":1,"totalPages":1}';

String _adjustmentJson({required String status}) =>
    '''
{
  "id": 42,
  "customStudentId": "STU-001",
  "studentId": 9,
  "studentName": "Kwame Yaw Asante",
  "termId": 44,
  "termName": "Second Term",
  "feeId": 5,
  "feeName": "Tuition fee",
  "adjustmentTypeId": 1,
  "adjustmentType": "Discount",
  "amount": -50,
  "description": "Sibling discount",
  "status": "$status",
  "createdByType": "ADMINISTRATOR",
  "createdById": 7,
  "createdByName": "Nana Boateng",
  "createdByRole": "Administrator",
  "assignedApproverId": 12,
  "assignedApproverName": "Efua Nyarko",
  "createdDate": "2026-07-18T10:30:00",
  "updatedByType": "",
  "updatedById": null,
  "updatedDate": null,
  "history": [
    {
      "action": "SUBMIT",
      "previousStatus": "DRAFT",
      "newStatus": "PENDING_APPROVAL",
      "actorId": 7,
      "actorName": "Nana Boateng",
      "actorRole": "ADMINISTRATOR",
      "actorRoleDisplay": "Administrator",
      "reason": "Submitted for review",
      "previousApproverName": "",
      "newApproverName": "Efua Nyarko",
      "createdAt": "2026-07-18T10:31:00"
    }
  ]
}
''';
