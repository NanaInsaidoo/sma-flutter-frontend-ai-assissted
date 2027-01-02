import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:school_management_app/src/common/approver_picker.dart';
import 'package:school_management_app/src/common/profile_change_fields.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/admissions/data/admissions_api_client.dart';
import 'package:school_management_app/src/admissions/presentation/student_record_changes.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  testWidgets(
    'student history approves without a comment and refreshes the audit history',
    (tester) async {
      final decisions = <Map<String, dynamic>>[];
      var refreshes = 0;
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          if (request.method == 'POST') {
            expect(request.url.path, endsWith('/record-changes/1/decision'));
            decisions.add(
              Map<String, dynamic>.from(jsonDecode(request.body) as Map),
            );
            return http.Response('[]', 200);
          }
          return http.Response(
            jsonEncode([
              {
                'id': 1,
                'status': decisions.isEmpty ? 'PENDING_APPROVAL' : 'APPROVED',
                'requesterName': 'Admin One',
                'approverName': 'Admin Two',
                'reason': 'Correct blood group',
                'decisionReason': '',
                'createdAt': '2026-08-30',
                'canApprove': decisions.isEmpty,
                if (decisions.isEmpty)
                  'pendingDocuments': {'PHOTO': 'student.jpg'},
                'canWithdraw': false,
                'before': {},
                'proposed': {},
                'events': decisions.isEmpty
                    ? []
                    : [
                        {
                          'action': 'APPROVED',
                          'actorName': 'Admin Two',
                          'occurredAt': '2026-08-30',
                          'reason': '',
                          'notifications': [],
                        },
                      ],
              },
            ]),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StudentRecordHistoryPanel(
                api: api,
                school: 'SCHOOL',
                student: 'STU-1',
                onChanged: () => refreshes++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('PENDING_APPROVAL · Admin One'));
      await tester.pumpAndSettle();
      expect(find.text('View proposed file · student.jpg'), findsOneWidget);
      await tester.ensureVisible(find.text('Approve'));
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(decisions, [
        {'action': 'APPROVE', 'reason': ''},
      ]);
      expect(refreshes, 1);
      expect(
        find.text('0 pending changes · 1 recorded changes'),
        findsOneWidget,
      );
      await tester.tap(find.text('Change history'));
      await tester.pumpAndSettle();
      expect(find.text('APPROVED · Admin One'), findsOneWidget);
      await tester.tap(find.text('APPROVED · Admin One'));
      await tester.pumpAndSettle();
      expect(find.text('APPROVED · Admin Two'), findsOneWidget);
      expect(find.text('View proposed file · student.jpg'), findsNothing);
      expect(find.text('Approve'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'all established changes require a reason and a different reviewer in the form',
    (tester) async {
      final draft = ProfileChangeDraft();
      final data = {
        'baseVersion': 'v1',
        'approvers': [
          {'id': 2, 'name': 'Admin Two'},
          {'id': 3, 'name': 'Admin Three'},
        ],
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => ProfileChangeFields(
                draft: draft,
                record: 'student',
                data: data,
                onChanged: () => update(() {}),
              ),
            ),
          ),
        ),
      );
      expect(draft.validate(data), contains('Choose a reason'));
      await tester.tap(find.byKey(const Key('student-edit-reason')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other').last);
      await tester.pumpAndSettle();
      expect(draft.validate(data), contains('five characters'));
      await tester.enterText(find.byType(TextField), 'Moved home');
      await tester.pumpAndSettle();
      expect(
        draft.validate(data),
        contains('Choose an approving administrator'),
      );
      await tester.tap(find.byType(ApproverFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(RadioListTile<int>, 'Admin Two'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(draft.validate(data), isNull);
      expect(draft.description, 'Other — Moved home');
      expect(
        draft.request(data, {
          'address': {'houseNumber': '12'},
        }),
        {
          'baseVersion': 'v1',
          'reason': 'OTHER',
          'note': 'Moved home',
          'approverId': 2,
          'sections': {
            'address': {'houseNumber': '12'},
          },
        },
      );
    },
  );

  testWidgets('an address change shows an inline before and proposed value', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RecordChangeReview(
            preview: {
              'detailSections': [
                {
                  'title': 'Address',
                  'entries': [
                    {
                      'title': 'House number',
                      'fields': [
                        {'label': 'Before', 'value': '10'},
                        {'label': 'Proposed', 'value': '12'},
                      ],
                    },
                  ],
                },
              ],
            },
            sections: {
              'address': {'houseNumber': '12'},
            },
          ),
        ),
      ),
    );
    expect(find.byType(AlertDialog), findsNothing);
    for (final label in ['Before', 'Proposed', '10', '12', 'House number']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  test(
    'drafts skip review, established records are blocked without a reviewer',
    () {
      final draft = ProfileChangeDraft()..code = 'RECORD_CORRECTION';
      expect(draft.validate({'requiresApproval': false}), isNull);
      expect(draft.validate({'pending': true}), contains('pending change'));
      expect(draft.validate({}), contains('Another authorized administrator'));
    },
  );

  test(
    'skip ID sends only explicit skip, never fabricated identity fields',
    () async {
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          expect(request.method, 'PUT');
          expect(
            request.url.path,
            endsWith('/schools/SCHOOL/guardians/G-1/proof-of-id'),
          );
          expect(jsonDecode(request.body), {'skipped': true});
          return http.Response(
            '{"customGuardianId":"G-1","proofOfIdSkipped":true}',
            200,
          );
        }),
      );
      await api.updateGuardianStep(
        customSchoolId: 'SCHOOL',
        customGuardianId: 'G-1',
        step: 'proof-of-id',
        body: {'skipped': true},
      );
    },
  );

  test(
    'record request includes unchanged version, reason and selected approver',
    () async {
      final body = {
        'baseVersion': 'version-1',
        'reason': 'Correct recorded blood group',
        'approverId': 2,
        'sections': {
          'medical': {'bloodGroupId': 7},
        },
      };
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, endsWith('/students/STU-1/record-changes'));
          expect(jsonDecode(request.body), body);
          return http.Response('{"status":"PENDING_APPROVAL"}', 200);
        }),
      );
      final response = await api.submitStudentRecordChange(
        'SCHOOL',
        'STU-1',
        body,
      );
      expect(response['status'], 'PENDING_APPROVAL');
    },
  );

  testWidgets(
    'history shows withdrawal, not self approval, and notification acknowledgments',
    (tester) async {
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient(
          (request) async => http.Response(
            jsonEncode([
              {
                'id': 1,
                'status': 'PENDING_APPROVAL',
                'requesterName': 'Admin One',
                'reason': 'Correction needed',
                'createdAt': '2026-08-30',
                'approverName': 'Admin Two',
                'canApprove': false,
                'canWithdraw': true,
                'before': {},
                'proposed': {},
                'events': [
                  {
                    'action': 'SUBMITTED',
                    'actorName': 'Admin One',
                    'occurredAt': '2026-08-30',
                    'reason': 'Correction needed',
                    'notifications': [
                      {'recipient': 'Admin Two', 'readAt': null},
                    ],
                  },
                ],
              },
            ]),
            200,
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StudentRecordHistoryPanel(
                api: api,
                school: 'SCHOOL',
                student: 'STU-1',
                onChanged: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('PENDING_APPROVAL · Admin One'));
      await tester.pumpAndSettle();
      expect(find.text('Withdraw request'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(
        find.textContaining('Delivered, unread'),
        findsOneWidget,
      );
    },
  );

  testWidgets('change reason is required before continuing', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  requestStudentChangeReason(context, 'Record change'),
              child: const Text('Edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), 'Correct address');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNotNull,
    );
  });
}
