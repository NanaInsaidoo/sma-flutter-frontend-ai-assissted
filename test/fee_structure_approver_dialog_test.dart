import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/fees/data/fee_api_client.dart';
import 'package:school_management_app/src/fees/presentation/fee_structure_workflow_content.dart';

void main() {
  for (final (label, userId, creatorOwned) in [
    ('assigned approver', 8, false),
    ('requester', 7, true),
    ('other viewer', 9, false),
  ]) {
    testWidgets('Stream Fees approval for the $label', (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1;
      // Let the test font's wider glyphs fit within the status column.
      tester.platformDispatcher.textScaleFactorTestValue = .75;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      var approvalCalls = 0;
      var workflowRefreshes = 0;
      Map<String, Object?> structure() => {
        'structureId': 41,
        'streamId': 33,
        'status': approvalCalls == 0 ? 'PENDING_APPROVAL' : 'APPROVED',
        'assignedApproverId': 8,
        'assignedApproverName': 'Akosua Owusu',
        'updatedAt': [2026, 12, 12, 1, 11, 46, 99598000],
        'creatorOwned': creatorOwned,
        'totalPerTerm': 100,
        'feeItems': [
          {
            'itemId': 50,
            'feeName': 'Activities Fee',
            'amount': 100,
            'active': true,
          },
        ],
      };

      final api = FeeApiClient(
        accessToken: 'token',
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/all-streams')) {
            return http.Response(
              jsonEncode([
                {
                  'streamId': 33,
                  'streamName': 'Stream A',
                  'gradeLevelId': 12,
                  'gradeLevelName': 'Basic 6',
                  'isActive': true,
                },
                {
                  'streamId': 34,
                  'streamName': 'Stream B',
                  'gradeLevelId': 12,
                  'gradeLevelName': 'Basic 6',
                  'isActive': true,
                },
              ]),
              200,
            );
          }
          if (path.endsWith('/fee-structures/41/approve')) {
            expect(request.method, 'POST');
            expect(
              request.url.queryParameters['expectedUpdatedAt'],
              '2026-12-12T01:11:46.099598000',
            );
            approvalCalls++;
            return http.Response(jsonEncode(structure()), 200);
          }
          if (path.endsWith('/fee-structures')) {
            return http.Response(jsonEncode([structure()]), 200);
          }
          if (path.endsWith('/fee-structures/workflow-summary')) {
            return http.Response('{}', 200);
          }
          if (path.endsWith('/fee-master') || path.endsWith('/approvers')) {
            return http.Response('[]', 200);
          }
          fail('Unexpected request: ${request.method} $path');
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FeeStructureWorkflowContent(
                api: api,
                customSchoolId: 'SCH-001',
                termId: 44,
                termName: 'First Term',
                currentUserId: userId,
                money: (amount) => 'GH₵${amount.toStringAsFixed(0)}',
                onChanged: () async {
                  workflowRefreshes++;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final inactiveLabel = find.text('Fees not active');
      final inactivePill = find
          .ancestor(
            of: inactiveLabel,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Container && widget.decoration is BoxDecoration,
            ),
          )
          .first;
      final labelWidth = tester
          .renderObject<RenderBox>(inactiveLabel)
          .getMaxIntrinsicWidth(double.infinity);
      expect(tester.getSize(inactivePill).width, closeTo(labelWidth + 20, .01));

      await tester.tap(find.text('Stream A'));
      await tester.pumpAndSettle();

      expect(find.text('Proposed fees'), findsOneWidget);
      final approve = find.text('Approve');
      if (userId == 8) {
        expect(approve, findsOneWidget);
        await tester.tap(approve);
        await tester.pumpAndSettle();
        expect(approvalCalls, 1);
        expect(workflowRefreshes, 1);
        expect(find.text('Stream Fees'), findsOneWidget);
        expect(approve, findsNothing);
        expect(find.text('Publish'), findsOneWidget);
      } else {
        expect(approve, findsNothing);
        expect(approvalCalls, 0);
      }
    });
  }

  testWidgets('approver is selected in a modal only after submit is pressed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = FeeApiClient(
      accessToken: 'token',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/all-streams')) {
          return http.Response(
            jsonEncode([
              {
                'streamId': 33,
                'streamName': 'Stream A',
                'gradeLevelId': 12,
                'gradeLevelName': 'Basic 6',
                'isActive': true,
                'studentCount': 5,
              },
            ]),
            200,
          );
        }
        if (path.endsWith('/fee-master')) {
          return http.Response(
            jsonEncode([
              {
                'id': 100,
                'code': 'TUITION',
                'itemName': 'Tuition Fee',
                'category': 'Tuition',
                'description': 'Academic tuition for the term',
                'active': true,
                'status': 'APPROVED',
                'hasApprovedVersion': true,
                'hasPendingChange': false,
                'systemDefined': true,
              },
            ]),
            200,
          );
        }
        if (path.endsWith('/fee-structures/approvers')) {
          return http.Response(
            jsonEncode([
              {'id': 8, 'name': 'Akosua Owusu', 'role': 'Administrator'},
              {'id': 9, 'name': 'Nana Boateng', 'role': 'Headmaster'},
            ]),
            200,
          );
        }
        if (path.endsWith('/fee-structures/workflow-summary')) {
          return http.Response(
            jsonEncode({
              'pendingMyApproval': 0,
              'pendingAll': 0,
              'masterPendingMyApproval': 0,
              'masterPendingAll': 0,
              'requiredItemsPendingMyApproval': 0,
              'requiredItemsPendingAll': 0,
              'myDrafts': 0,
              'approvedNotPublished': 0,
              'streamsWithoutActiveFees': 1,
              'activeStreams': 1,
              'activeStreamsWithFees': 0,
            }),
            200,
          );
        }
        if (path.endsWith('/fee-structures') && request.method == 'GET') {
          return http.Response('[]', 200);
        }
        return http.Response('Not found: $path', 404);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FeeStructureWorkflowContent(
              api: api,
              customSchoolId: 'SCH-001',
              termId: 44,
              termName: 'First Term 2026-2027',
              currentUserId: 7,
              money: (amount) => 'GH₵${amount.toStringAsFixed(0)}',
              onChanged: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Approvals'), findsNothing);
    await tester.tap(find.text('Stream A'));
    await tester.pumpAndSettle();

    expect(find.text('Approver for submission'), findsNothing);
    await tester.tap(find.text('Submit for approval'));
    await tester.pumpAndSettle();

    expect(find.text('Submit for approval'), findsWidgets);
    expect(
      find.byKey(const Key('fee-editor-approver-dialog-dropdown')),
      findsOneWidget,
    );
    expect(find.textContaining('Choose who should review'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('fee-editor-confirm-approver')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets(
    'fee revision leads with changes and keeps published details available',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = FeeApiClient(
        accessToken: 'token',
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/all-streams')) {
            return http.Response(
              jsonEncode([
                {
                  'streamId': 33,
                  'streamName': 'Stream A',
                  'gradeLevelId': 12,
                  'gradeLevelName': 'Basic 6',
                  'isActive': true,
                  'studentCount': 5,
                },
              ]),
              200,
            );
          }
          if (path.endsWith('/fee-master')) {
            return http.Response('[]', 200);
          }
          if (path.endsWith('/fee-structures/approvers')) {
            return http.Response('[]', 200);
          }
          if (path.endsWith('/fee-structures/workflow-summary')) {
            return http.Response(
              jsonEncode({
                'pendingMyApproval': 0,
                'pendingAll': 0,
                'masterPendingMyApproval': 0,
                'masterPendingAll': 0,
                'requiredItemsPendingMyApproval': 0,
                'requiredItemsPendingAll': 0,
                'myDrafts': 0,
                'approvedNotPublished': 1,
                'streamsWithoutActiveFees': 0,
                'activeStreams': 1,
                'activeStreamsWithFees': 1,
              }),
              200,
            );
          }
          if (path.endsWith('/fee-structures') && request.method == 'GET') {
            return http.Response(
              jsonEncode([
                {
                  'structureId': 91,
                  'gradeLevelId': 12,
                  'streamId': 33,
                  'streamName': 'Stream A',
                  'levelCode': 'B6',
                  'fullName': 'Basic 6',
                  'studentCount': 5,
                  'version': 2,
                  'status': 'APPROVED',
                  'totalPerTerm': 650,
                  'hasPublishedVersion': true,
                  'creatorOwned': true,
                  'revisionReason': 'Adjust term transport fees',
                  'feeItems': [
                    {
                      'itemId': 501,
                      'itemKey': 'tuition-key',
                      'feeName': 'Tuition Fee',
                      'category': 'Tuition',
                      'amount': 550,
                      'active': true,
                    },
                    {
                      'itemId': 502,
                      'itemKey': 'bus-key',
                      'feeName': 'Bus Fee',
                      'category': 'Transport',
                      'amount': 100,
                      'active': true,
                    },
                  ],
                  'publishedFeeItems': [
                    {
                      'itemId': 401,
                      'itemKey': 'tuition-key',
                      'feeName': 'Tuition Fee',
                      'category': 'Tuition',
                      'amount': 500,
                      'active': true,
                      'lifecycleAction': 'ADDED',
                      'lifecycleAt': '2026-08-20T09:00:00',
                      'lifecycleBy': 'Kofi Nketia',
                    },
                    {
                      'itemId': 402,
                      'itemKey': 'exam-key',
                      'feeName': 'Examination Fee',
                      'category': 'Assessment',
                      'amount': 50,
                      'active': true,
                    },
                  ],
                },
              ]),
              200,
            );
          }
          return http.Response('Not found: $path', 404);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FeeStructureWorkflowContent(
                api: api,
                customSchoolId: 'SCH-001',
                termId: 44,
                termName: 'First Term 2026-2027',
                currentUserId: 7,
                money: (amount) => 'GH₵${amount.toStringAsFixed(0)}',
                onChanged: () async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Stream A'));
      await tester.pumpAndSettle();
      final changes = find.byKey(const Key('working-fees-section'));
      final published = find.text('View published fees');
      expect(
        tester.getTopLeft(changes).dy,
        lessThan(tester.getTopLeft(published).dy),
      );
      expect(find.text('Proposed changes'), findsOneWidget);
      expect(find.text('GH₵500 → GH₵550'), findsOneWidget);
      expect(find.text('GH₵550 → GH₵650'), findsOneWidget);
      expect(find.text('Adjust term transport fees'), findsOneWidget);
      expect(find.text('NEW FEE'), findsOneWidget);
      expect(find.text('REMOVING'), findsOneWidget);
      expect(find.text('Tuition Fee'), findsOneWidget);
      expect(find.text('Added 20 Aug 2026 by Kofi Nketia'), findsNothing);

      await tester.tap(published);
      await tester.pumpAndSettle();
      expect(find.text('Tuition Fee'), findsNWidgets(2));
      expect(find.text('Added 20 Aug 2026 by Kofi Nketia'), findsOneWidget);

      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(find.text('Review and publish fees'), findsOneWidget);
      expect(find.text('GH₵500  →  GH₵550'), findsOneWidget);
      expect(find.text('ADDED'), findsOneWidget);
      expect(find.text('REMOVED'), findsOneWidget);
      expect(find.byKey(const Key('confirm-publish-fees')), findsOneWidget);
    },
  );
}
