import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/expenses/data/finance_api_client.dart';
import 'package:school_management_app/src/expenses/presentation/transactions_screen.dart';

void main() {
  testWidgets(
    'cash deposit reserves selected amounts and records only after approval',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final movements = <Map<String, dynamic>>[];
      final requests = <String>[];
      final api = FinanceApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/register/history')) {
            expect(request.url.queryParameters, {
              'from': '2026-12-25',
              'to': '2026-12-25',
            });
            return http.Response(
              jsonEncode({
                'data': {
                  'movements': [],
                  'entries': [
                    {
                      'key': 'FEE:1',
                      'type': 'RECEIPT',
                      'date': '2026-12-25',
                      'description': 'School fees',
                      'reference': 'RC-1',
                      'amount': 100,
                      'available': 0,
                    },
                  ],
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (request.method == 'POST') {
            requests.add(path);
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            if (path.endsWith('/movements')) {
              expect(body['allocations'], {'FEE:7': 2000, 'HANDOVER:3': 800});
              expect(body['amount'], 2800);
              expect(body['approverId'], 2);
              expect(body['operatorId'], 1);
              expect(body['destinationAccountId'], 11);
              expect(body.containsKey('sourceAccountId'), isFalse);
              movements.add({
                ...body,
                'id': 7,
                'status': 'PENDING_APPROVAL',
                'source': 'Office cash',
                'destination': 'Operating · •••• 1842 · ACC-11',
                'requesterName': 'Ama',
                'approverName': 'Ben',
                'operatorName': 'Ama',
                'requestedAt': '2026-12-24',
              });
            } else {
              expect(path, endsWith('/movements/7/record'));
              expect(body, {
                'amount': 2800,
                'confirmed': true,
                'reference': 'DEP-10',
              });
              movements.single.addAll({
                'status': 'COMPLETED',
                'recordedAt': '2026-12-24',
                'reference': 'DEP-10',
              });
            }
            return http.Response(
              jsonEncode({'data': movements.single}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(
            jsonEncode({
              'data': {
                'termId': 10,
                'userId': 1,
                'canRequest': true,
                'accounts': [
                  {
                    'id': 11,
                    'kind': 'BANK',
                    'label': 'Operating · •••• 1842 · ACC-11',
                    'status': 'APPROVED',
                  },
                  {
                    'id': 13,
                    'kind': 'MOMO',
                    'label': 'MTN · •••• 0099 · ACC-13',
                    'status': 'APPROVED',
                  },
                  {
                    'id': 12,
                    'label': 'Pending bank',
                    'status': 'PENDING_APPROVAL',
                  },
                ],
                'movements': movements,
                'actors': {
                  'approvers': [
                    {'id': 2, 'name': 'Ben'},
                  ],
                  'disbursers': [
                    {'id': 1, 'name': 'Ama'},
                  ],
                },
                'entries': [
                  {
                    'key': 'FEE:7',
                    'type': 'RECEIPT',
                    'date': '2026-12-24',
                    'description': 'School fees',
                    'reference': 'RC-7',
                    'details': {'Paid by': 'Ama'},
                    'amount': 2000,
                    'available': movements.isEmpty ? 2000 : 0,
                  },
                  {
                    'key': 'FEE:9',
                    'type': 'RECEIPT',
                    'date': '2026-12-24',
                    'description': 'School fees',
                    'reference': 'RC-9',
                    'amount': 3000,
                    'available': 0,
                  },
                  {
                    'key': 'SALE:3',
                    'type': 'RECEIPT',
                    'date': '2026-12-24',
                    'description': 'Shop sale',
                    'reference': 'SHOP-3',
                    'amount': 800,
                    'available': 0,
                  },
                  {
                    'key': 'HANDOVER:3',
                    'type': 'MOVEMENT',
                    'date': '2026-12-24',
                    'description': 'Shop cash handover',
                    'reference': 'REM-3',
                    'amount': 800,
                    'available': movements.isEmpty ? 800 : 0,
                  },
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      Future<void> enter(String label, String value) async {
        await tester.enterText(find.widgetWithText(TextField, label), value);
        await tester.pumpAndSettle();
      }

      Future<void> selectDate(String field, String date) async {
        await tester.tap(find.widgetWithText(InkWell, field));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Switch to input'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.byType(TextField),
          ),
          date,
        );
        await tap('OK');
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransactionsScreen(schoolId: 'SCH-1', api: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Transaction register'), findsOneWidget);
      await tap('All dates');
      await selectDate('From', '12/25/2026');
      await selectDate('To', '12/24/2026');
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply')).onPressed,
        isNull,
      );
      await selectDate('To', '12/25/2026');
      await tap('Apply');
      expect(find.text('RC-7'), findsNothing);
      expect(find.text('RC-1'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear dates'));
      await tester.pumpAndSettle();
      expect(find.text('RC-7'), findsOneWidget);
      expect(find.text('RC-1'), findsNothing);
      expect(find.text('Request deposit'), findsNothing);
      await tap('Receipts');
      expect(find.text('Request deposit'), findsOneWidget);
      expect(find.text('Request withdrawal'), findsNothing);
      await tap('Request deposit');
      expect(find.text('Request bank deposit'), findsOneWidget);
      await tap('Cancel');
      await tap('All');
      await tap('Money requests');
      expect(find.text('Transaction register'), findsNothing);
      expect(find.text('Download CSV'), findsNothing);
      expect(find.text('Request withdrawal'), findsOneWidget);
      expect(find.text('Request transfer'), findsOneWidget);
      await tap('Request deposit');
      expect(find.text('RC-9'), findsNothing);
      expect(find.text('SHOP-3'), findsNothing);
      await tap('Account');
      expect(find.text('Pending bank'), findsNothing);
      expect(find.text('MoMo · MTN · •••• 0099 · ACC-13'), findsOneWidget);
      await tap('Bank · Operating · •••• 1842 · ACC-11');
      await tester.tap(find.text('All dates').last);
      await tester.pumpAndSettle();
      await selectDate('From', '12/24/2026');
      await selectDate('To', '01/09/2027');
      await tap('Apply');
      for (final width in [1400.0, 900.0, 390.0]) {
        tester.view.physicalSize = Size(width, 1100);
        await tester.pumpAndSettle();
        expect(find.text('2026-12-24 to 2027-01-09'), findsOneWidget);
        expect(find.text('Select all 2 matching collections'), findsOneWidget);
      }
      tester.view.physicalSize = const Size(1400, 1100);
      await tester.pumpAndSettle();
      await tap('Select this page');
      expect(find.text('2 selected · GH¢2800'), findsOneWidget);
      expect(find.text('To deposit'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(DataTable),
          matching: find.byType(TextField),
        ),
        findsNothing,
      );
      await tap('RC-7');
      expect(find.text('1 selected · GH¢800'), findsOneWidget);
      await tap('RC-7');
      expect(find.text('2 selected · GH¢2800'), findsOneWidget);
      await enter('Purpose', 'Daily banking');
      await tap('Approver');
      await tap('Ben');
      await tap('Review deposit');
      expect(requests, isEmpty);
      expect(find.text('GH¢2000'), findsOneWidget);
      expect(find.text('GH¢800'), findsOneWidget);
      await tap('Back');
      expect(find.text('2 selected · GH¢2800'), findsOneWidget);
      await tap('Review deposit');
      await tap('Send for approval');
      expect(find.textContaining('Pending approval'), findsOneWidget);
      expect(find.text('Record deposit'), findsNothing);
      await tap('Register');
      expect(find.text('MOV-7'), findsNothing);
      await tap('Money requests');
      await tap('Request deposit');
      expect(
        find.text('No available cash fees or confirmed shop handovers.'),
        findsOneWidget,
      );
      expect(find.text('REM-3'), findsNothing);
      await tap('Cancel');
      movements.single['status'] = 'APPROVED';
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      await tap('Register');
      expect(find.text('MOV-7'), findsNothing);
      await tap('Money requests');
      await tap('Record deposit');
      expect(find.text('Attach slip (optional)'), findsOneWidget);
      await enter('Actual amount', '2799');
      expect(find.text('Enter exactly GH¢2800.'), findsOneWidget);
      await enter('Actual amount', '2800');
      await enter('Deposit slip reference', '   ');
      expect(find.text('Enter the reference as issued.'), findsOneWidget);
      final submit = find.widgetWithText(FilledButton, 'Record deposit');
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await enter('Deposit slip reference', '00012345');
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
      await enter('Deposit slip reference', 'ABCXYZ');
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
      await enter('Deposit slip reference', 'DEP-10');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(requests.length, 2);
      expect(find.text('MOV-7'), findsOneWidget);
      await tap('Register');
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(find.textContaining('DEP-10'), findsNothing);
      expect(find.text('MOV-7'), findsOneWidget);
      await tap('MOV-7');
      expect(find.text('DEP-10'), findsOneWidget);
      expect(find.text('Deposit slip reference'), findsOneWidget);
      await tap('Close');
      await tap('RC-7');
      expect(find.text('Paid by'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Ama'),
        ),
        findsOneWidget,
      );
      await tap('Close');
      expect(find.text('Bank deposit'), findsOneWidget);
      expect(find.text('Shop sale'), findsOneWidget);
      expect(find.text('School fees'), findsNWidgets(2));
      await tap('Amount');
      expect(
        tester.getTopLeft(find.text('GH¢800').first).dy,
        lessThan(tester.getTopLeft(find.text('GH¢3000')).dy),
      );
      await tap('Amount');
      expect(
        tester.getTopLeft(find.text('GH¢800').first).dy,
        greaterThan(tester.getTopLeft(find.text('GH¢3000')).dy),
      );
      await tap('Money movements');
      expect(find.text('School fees'), findsNothing);
      expect(find.text('Bank deposit'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'dep-10');
      await tester.pumpAndSettle();
      expect(find.text('Bank deposit'), findsOneWidget);
      expect(find.text('Shop cash handover'), findsNothing);
      await tester.enterText(find.byType(TextField), 'unmatched');
      await tester.pumpAndSettle();
      expect(find.text('No transactions for this selection.'), findsOneWidget);
    },
  );
}
