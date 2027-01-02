import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/admissions/data/admissions_api_client.dart';
import 'package:school_management_app/src/students/presentation/student_withdrawal_dialog.dart';

void main() {
  testWidgets(
    'Household requests include both pupils and expose each final report',
    (tester) async {
      const pupils = [
        {'id': 'STU-1', 'name': 'Sam', 'section': 'JHS 1', 'balance': 350},
        {'id': 'STU-2', 'name': 'Ama', 'section': 'Basic 1', 'balance': 0},
      ];
      const date = [2026, 12, 30];
      const reason = 'Moving to another school';
      String? status;
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          if (request.method == 'POST') {
            expect(jsonDecode(request.body), {
              'householdId': 139,
              'studentIds': ['STU-1', 'STU-2'],
              'lastDay': '2026-12-30',
              'reason': reason,
            });
            status = 'PENDING_APPROVAL';
            return http.Response('{}', 200);
          }
          return http.Response(
            jsonEncode({
              'active': pupils,
              'today': date,
              'earliest': [2026, 12, 1],
              'canRequest': status == null,
              'requests': [
                if (status != null)
                  {
                    'id': 'ABC',
                    'status': status,
                    'lastDay': date,
                    'requester': 'Nana',
                    'reason': reason,
                    'pupils': pupils,
                    'canReview': false,
                  },
              ],
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showStudentWithdrawal(
                  context,
                  api,
                  'SCH',
                  householdId: 139,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Sam'), findsOneWidget);
      expect(find.text('Ama'), findsOneWidget);
      final send = find.widgetWithText(FilledButton, 'Send for approval');
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await tester.enterText(find.byType(TextField), reason);
      await tester.pumpAndSettle();
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(find.text('Awaiting headmaster approval'), findsOneWidget);
      expect(find.text('Final report'), findsNWidgets(2));
      expect(find.text('Download all final reports'), findsOneWidget);
      expect(find.text('Approve withdrawal'), findsNothing);
    },
  );

  testWidgets(
    'Reviewed pupils are searchable in history after leaving the roster',
    (tester) async {
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          expect(request.url.path, endsWith('/withdrawals/history'));
          return http.Response(
            jsonEncode([
              for (final status in ['PENDING_APPROVAL', 'APPROVED'])
                {
                  'id': status,
                  'status': status,
                  'lastDay': [2026, 12, 30],
                  'requester': 'Nana',
                  'reason': 'Moving',
                  'pupils': [
                    {
                      'id': 'STU-1',
                      'name': status == 'APPROVED' ? 'Sam Owusu' : 'Ama',
                      'section': 'JHS 1',
                    },
                  ],
                  'canReview': false,
                },
            ]),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showStudentWithdrawal(context, api, 'SCH'),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Ama'), findsOneWidget);
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Sam Owusu'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Ama');
      await tester.pumpAndSettle();
      expect(find.text('Sam Owusu'), findsNothing);
      await tester.enterText(find.byType(TextField), 'owusu');
      await tester.pumpAndSettle();
      expect(find.text('Sam Owusu'), findsOneWidget);
      expect(find.text('Final report'), findsOneWidget);
      expect(find.text('Approve withdrawal'), findsNothing);
    },
  );
}
