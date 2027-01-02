import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/fees/data/fee_api_client.dart';
import 'package:school_management_app/src/fees/presentation/fee_management_screen.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  testWidgets(
    'student fee drawer offers fee adjustments and a payment reversal menu',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? createdAdjustment;
      var reversedByAnotherAdministrator = false;
      http.Response reply(Object body) => http.Response(jsonEncode(body), 200);
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/academic-context/current')) {
          return reply({
            'academicTerm': {
              'id': 44,
              'termType': {'name': 'First Term'},
            },
            'academicYear': {'year': '2026-2027'},
          });
        }
        if (path.endsWith('/api/academic-terms')) {
          return reply([
            {
              'id': 44,
              'termName': 'First Term',
              'academicYear': '2026-2027',
              'isCurrentTerm': true,
            },
          ]);
        }
        if (path.endsWith('/fee-management/overview')) {
          return reply({
            'termId': 44,
            'termName': 'First Term',
            'academicYear': '2026-2027',
          });
        }
        if (path.endsWith('/api/grade-levels/school/SCH-001')) {
          return reply([
            {'id': 7, 'gradeName': 'Nursery 1'},
          ]);
        }
        if (path.endsWith('/fee-management/students')) {
          return reply({
            'content': [
              {
                'studentId': 1,
                'customStudentId': 'STU-001',
                'studentName': 'Ama Mensah',
                'className': 'Nursery 1',
                'gradeLevelId': 7,
                'totalFees': 100,
                'paid': reversedByAnotherAdministrator ? 0 : 25,
                'balance': reversedByAnotherAdministrator ? 100 : 75,
                'paymentStatus': reversedByAnotherAdministrator
                    ? 'UNPAID'
                    : 'PARTIAL',
              },
            ],
            'totalElements': 1,
            'totalPages': 1,
            'number': 0,
            'size': 100,
          });
        }
        if (path.endsWith('/api/lookup/payment-methods')) {
          return reply([
            {'id': 1, 'method': 'Cash'},
          ]);
        }
        if (path.endsWith('/students/STU-001/fee-account')) {
          return reply({
            'termId': 44,
            'termName': 'First Term',
            'academicYear': '2026-2027',
            'customStudentId': 'STU-001',
            'studentName': 'Ama Mensah',
            'className': 'Nursery 1',
            'totalFees': 100,
            'totalExpected': 100,
            'totalPaid': reversedByAnotherAdministrator ? 0 : 25,
            'balance': reversedByAnotherAdministrator ? 100 : 75,
            'assessments': [
              {
                'assessmentId': 71,
                'feeName': 'Tuition',
                'amount': 100,
                'status': 'ACTIVE',
              },
            ],
            'payments': [
              {
                'id': 70,
                'amount': 25,
                'netAmount': reversedByAnotherAdministrator ? 0 : 25,
                'refundedAmount': reversedByAnotherAdministrator ? 25 : 0,
                'paymentDate': '2026-12-17',
                'paymentMethod': 'Cash',
                'referenceNumber': 'REC-20261217-000070',
                'receivedBy': 'School Administrator',
                'status': reversedByAnotherAdministrator
                    ? 'REVERSED'
                    : 'COMPLETED',
                'termId': 44,
              },
              {
                'id': 71,
                'amount': 15,
                'netAmount': 0,
                'paymentDate': '2026-12-16',
                'paymentMethod': 'Cheque',
                'referenceNumber': 'PAY-71',
                'receivedBy': 'School Administrator',
                'chequeBank': 'Example Bank',
                'chequeNumber': '000071',
                'chequeDate': '2026-12-16',
                'status': 'PENDING',
                'termId': 44,
              },
              {
                'id': 72,
                'amount': 20,
                'netAmount': 0,
                'paymentDate': '2026-12-15',
                'paymentMethod': 'Cash',
                'referenceNumber': 'REC-0072',
                'status': 'REVERSED',
                'termId': 44,
              },
            ],
          });
        }
        if (path.endsWith('/70/reversals') || path.endsWith('/71/reversals')) {
          return reply([]);
        }
        if (path.endsWith('/72/reversals')) {
          return reply([
            {
              'id': 13,
              'paymentId': 72,
              'amount': 20,
              'status': 'APPROVED',
              'approverId': 12,
              'approverName': 'Efua Nyarko',
            },
          ]);
        }
        if (path.endsWith('/fee-adjustments/approvers'))
          return reply([
            {'id': 12, 'name': 'Efua Nyarko', 'role': 'Administrator'},
          ]);
        if (path.endsWith('/fee-adjustments') && request.method == 'POST') {
          createdAdjustment = jsonDecode(request.body) as Map<String, dynamic>;
          return reply({
            'id': 42,
            'feeName': 'Tuition',
            'adjustmentType': 'DISCOUNT',
            'description': createdAdjustment!['description'],
            'amount': createdAdjustment!['amount'],
            'status': 'DRAFT',
            'createdDate': '2026-12-18',
          });
        }
        return http.Response('Not found: $path', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: FeeManagementScreen(
              role: 'BURSAR',
              customSchoolId: 'SCH-001',
              schoolName: 'Test School',
              accessToken: 'token',
              api: FeeApiClient(accessToken: 'token', client: client),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Student Fees'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ama Mensah'));
      await tester.pumpAndSettle();

      expect(find.text('Assign waiver or discount'), findsNothing);
      expect(
        find.byKey(const Key('add-student-fee-adjustment')),
        findsOneWidget,
      );

      final card = find.byKey(const Key('payment-history-70-COMPLETED'));
      Finder cardText(String value) =>
          find.descendant(of: card, matching: find.text(value));
      final amount = find.byKey(const Key('payment-amount-70'));
      final date = cardText('17 Dec 2026');
      final receipt = cardText('REC-20261217-000070');
      final collector = cardText('School Administrator');
      expect(cardText('Cash'), findsOneWidget);
      expect(cardText('Receipt'), findsOneWidget);
      expect(cardText('Recorded by'), findsOneWidget);
      expect(date, findsOneWidget);
      expect(receipt, findsOneWidget);
      expect(collector, findsOneWidget);
      expect(cardText('Current term'), findsNothing);
      expect(tester.widget<Text>(amount).data, 'GH₵ 25');
      expect(
        tester.getRect(amount).bottom,
        lessThan(tester.getRect(receipt).top),
      );
      expect(
        tester.getRect(date).bottom,
        lessThan(tester.getRect(receipt).top),
      );
      expect(
        tester.getRect(receipt).bottom,
        lessThan(tester.getRect(collector).top),
      );
      expect(
        tester.getSize(receipt).height,
        closeTo(tester.getSize(collector).height, 1),
      );

      final pendingCard = find.byKey(const Key('payment-history-71-PENDING'));
      expect(
        tester.widget<Text>(find.byKey(const Key('payment-amount-71'))).data,
        'GH₵ 15',
      );
      expect(
        find.descendant(
          of: pendingCard,
          matching: find.text('Pending clearance · Balance unchanged'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: pendingCard, matching: find.text('Mark cleared')),
        findsOneWidget,
      );
      final reversedCard = find.byKey(const Key('payment-history-72-REVERSED'));
      expect(
        tester.widget<Text>(find.byKey(const Key('payment-amount-72'))).data,
        'GH₵ 20',
      );
      expect(
        find.descendant(of: reversedCard, matching: find.text('Net GH₵ 0')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: reversedCard,
          matching: find.text('Payment reversed'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('payment-reversal-72')), findsOneWidget);
      expect(find.byKey(const Key('reverse-payment-72')), findsNothing);
      expect(tester.takeException(), isNull);

      final reverseMenu = find.byKey(const Key('reverse-payment-70'));
      expect(reverseMenu, findsOneWidget);
      await tester.tap(reverseMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request reversal'));
      await tester.pumpAndSettle();
      expect(find.text('Request payment reversal'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add-student-fee-adjustment')));
      await tester.pumpAndSettle();
      expect(find.text('Create fee adjustment'), findsOneWidget);
      expect(find.text('Ama Mensah · STU-001'), findsOneWidget);
      expect(find.text('Discount'), findsOneWidget);
      expect(find.text('Surcharge'), findsOneWidget);
      await tester.tap(find.byKey(const Key('adjustment-fee-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tuition · GH₵ 100').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('adjustment-amount')), '10');
      await tester.enterText(
        find.byKey(const Key('adjustment-reason')),
        'Family discount',
      );
      final processing = find.byKey(const Key('adjustment-processing'));
      await tester.ensureVisible(processing);
      await tester.tap(processing);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save as draft').last);
      await tester.pumpAndSettle();
      final save = find.byKey(const Key('save-fee-adjustment'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(createdAdjustment?['customStudentId'], 'STU-001');
      expect(createdAdjustment?['termId'], 44);
      expect(createdAdjustment?['feeId'], 71);
      expect(createdAdjustment?['amount'], -10);
      expect(createdAdjustment?['status'], 'DRAFT');

      // Another administrator approved the reversal while the fee drawer was
      // open. Interaction must reload both the account and payment status.
      reversedByAnotherAdministrator = true;
      await tester.tap(find.text('Fee Details'));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('payment-history-70-REVERSED')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('reverse-payment-70')), findsNothing);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Student Fees'));
      await tester.pumpAndSettle();
      expect(find.text('Unpaid'), findsOneWidget);
      expect(find.text('GH₵ 100'), findsWidgets);
    },
  );

  testWidgets(
    'student fee columns request both sort directions and reset paging',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final feeRequests = <Map<String, String>>[];
      http.Response reply(Object body) => http.Response(jsonEncode(body), 200);
      Map<String, dynamic> student(int id, String name, int balance) => {
        'studentId': id,
        'customStudentId': 'STU-$id',
        'studentName': name,
        'className': 'Nursery 1',
        'totalFees': balance,
        'balance': balance,
        'paymentStatus': 'UNPAID',
      };
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/academic-context/current')) {
          return reply({
            'academicTerm': {
              'id': 44,
              'termType': {'name': 'First Term'},
            },
            'academicYear': {'year': '2026-2027'},
          });
        }
        if (path.endsWith('/api/academic-terms')) return reply([]);
        if (path.endsWith('/fee-management/overview')) {
          return reply({'termId': 44, 'termName': 'First Term'});
        }
        if (path.endsWith('/api/grade-levels/school/SCH-001')) return reply([]);
        if (path.endsWith('/api/lookup/payment-methods')) return reply([]);
        if (path.endsWith('/fee-management/students')) {
          final query = request.url.queryParameters;
          feeRequests.add(query);
          final page = int.parse(query['page']!);
          final rows = [
            student(1, 'Ama Mensah', 5),
            student(2, 'Ben Owusu', 100),
            student(3, 'Kwame Adu', 1000),
          ];
          final sorted = query['ascending'] == 'false'
              ? rows.reversed.toList()
              : rows;
          return reply({
            'content': sorted.skip(page * 2).take(2).toList(),
            'totalElements': 3,
            'totalPages': 2,
            'currentPage': page,
            'pageSize': 2,
          });
        }
        return http.Response('Not found: $path', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: FeeManagementScreen(
              role: 'BURSAR',
              customSchoolId: 'SCH-001',
              schoolName: 'Test School',
              accessToken: 'token',
              api: FeeApiClient(accessToken: 'token', client: client),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Student Fees'));
      await tester.pumpAndSettle();

      DataTable table() => tester.widget<DataTable>(find.byType(DataTable));
      expect(
        table().columns.take(7).every((column) => column.onSort != null),
        isTrue,
      );
      expect(table().columns.last.onSort, isNull);
      expect(table().sortColumnIndex, 0);
      expect(table().sortAscending, isTrue);
      expect(find.text('3 Students'), findsOneWidget);
      expect(feeRequests.last['sortBy'], 'studentName');

      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(feeRequests.last['page'], '1');
      expect(find.text('Page 2 of 2'), findsOneWidget);

      await tester.tap(find.text('BALANCE'));
      await tester.pumpAndSettle();
      expect(feeRequests.last['sortBy'], 'balance');
      expect(feeRequests.last['ascending'], 'true');
      expect(feeRequests.last['page'], '0');
      expect(table().sortColumnIndex, 4);
      expect(table().sortAscending, isTrue);
      expect(
        tester.getTopLeft(find.text('Ama Mensah')).dy,
        lessThan(tester.getTopLeft(find.text('Ben Owusu')).dy),
      );

      await tester.tap(find.text('BALANCE'));
      await tester.pumpAndSettle();
      expect(feeRequests.last['ascending'], 'false');
      expect(table().sortAscending, isFalse);
      expect(
        tester.getTopLeft(find.text('Kwame Adu')).dy,
        lessThan(tester.getTopLeft(find.text('Ben Owusu')).dy),
      );

      await tester.enterText(
        find.byKey(const ValueKey('student-fee-search-')),
        'Ben',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(feeRequests.last['search'], 'Ben');
      expect(feeRequests.last['sortBy'], 'balance');
      expect(feeRequests.last['ascending'], 'false');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'student quick action opens fee collection with student selected',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final feeItemsReady = Completer<void>();
      var feeItemsRequested = false;
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/allocation-options')) {
          feeItemsRequested = true;
          await feeItemsReady.future;
          return http.Response(
            jsonEncode({
              'customStudentId': 'STU-001',
              'studentName': 'Ama Mensah',
              'balance': 800,
              'items': [
                {
                  'assessmentId': 71,
                  'feeName': 'Tuition',
                  'outstandingAmount': 600,
                },
                {
                  'assessmentId': 72,
                  'feeName': 'Transport',
                  'outstandingAmount': 200,
                },
              ],
            }),
            200,
          );
        }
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
        if (path.endsWith('/fee-management/students')) {
          final search = request.url.queryParameters['search'];
          if (search != null) {
            expect(search, 'STU-001');
          }
          return http.Response(
            jsonEncode({
              'content': [
                {
                  'studentId': 1,
                  'customStudentId': 'STU-001',
                  'studentName': 'Ama Mensah',
                  'gradeLevelId': 7,
                  'className': 'Basic 6 · Stream A',
                  'totalFees': 1200,
                  'totalAdjustments': 0,
                  'paid': 400,
                  'balance': 800,
                  'paymentStatus': 'PARTIAL',
                },
              ],
              'totalElements': 1,
              'totalPages': 1,
              'currentPage': 0,
              'pageSize': 100,
            }),
            200,
          );
        }
        if (path.endsWith('/api/lookup/payment-methods')) {
          return http.Response(
            jsonEncode([
              {'id': 1, 'method': 'Cash', 'description': 'Cash payment'},
            ]),
            200,
          );
        }
        return http.Response('Not found: $path', 404);
      });
      var requestConsumed = false;
      var openRequest = true;
      String? requestedStudentId = 'STU-001';

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => FeeManagementScreen(
                role: 'BURSAR',
                customSchoolId: 'SCH-001',
                schoolName: 'Test School',
                accessToken: 'token',
                openRecordPaymentOnLoad: openRequest,
                recordPaymentStudentId: requestedStudentId,
                onRecordPaymentRequestConsumed: () {
                  requestConsumed = true;
                  setState(() {
                    openRequest = false;
                    requestedStudentId = null;
                  });
                },
                api: FeeApiClient(accessToken: 'token', client: client),
              ),
            ),
          ),
        ),
      );
      // The fee item is populated asynchronously after the dialog opens.
      for (var frame = 0; frame < 30 && !feeItemsRequested; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(feeItemsRequested, isTrue);
      await tester.pump(const Duration(milliseconds: 300));
      final amountField = find.byKey(const ValueKey('payment-amount'));
      final loadingAmount = tester.widget<EditableText>(
        find.descendant(of: amountField, matching: find.byType(EditableText)),
      );
      expect(loadingAmount.focusNode.hasFocus, isFalse);
      feeItemsReady.complete();
      await tester.pumpAndSettle();

      expect(requestConsumed, isTrue);
      expect(find.text('Collect Fees'), findsOneWidget);
      expect(find.text('Collecting fees from Ama Mensah'), findsOneWidget);
      expect(
        find.textContaining('STU-001 · Basic 6 · Stream A'),
        findsOneWidget,
      );
      final scopedAmountField = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const ValueKey('payment-amount')),
          matching: find.byType(EditableText),
        ),
      );
      expect(scopedAmountField.focusNode.hasFocus, isFalse);
      expect(scopedAmountField.controller.text, isEmpty);
      expect(find.text('Fee item *'), findsOneWidget);
      final feeField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(DropdownButtonFormField<int>),
      );
      expect(
        find.descendant(
          of: feeField,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Focus && widget.focusNode?.hasPrimaryFocus == true,
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Save Payment'));
      await tester.pumpAndSettle();
      expect(find.text('Select the fee item being paid.'), findsOneWidget);
      await tester.ensureVisible(feeField);
      await tester.tap(feeField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tuition · GH₵ 600.00 due').last);
      await tester.pumpAndSettle();
      expect(scopedAmountField.controller.text, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('payment-amount')),
        '1000',
      );
      await tester.pump();
      expect(
        find.text('Amount exceeds the selected fee item’s balance.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('overpayment-warning')), findsNothing);
      expect(find.text('Physical receipt (optional)'), findsOneWidget);
      expect(
        find.text('Images, PDF, DOC or DOCX · up to 5 MB.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: FeeManagementScreen(
              role: 'BURSAR',
              key: const ValueKey('general-collection-screen'),
              customSchoolId: 'SCH-001',
              schoolName: 'Test School',
              accessToken: 'token',
              openRecordPaymentOnLoad: true,
              api: FeeApiClient(accessToken: 'token', client: client),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final studentSearchField = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const ValueKey('payment-student-search')),
          matching: find.byType(EditableText),
        ),
      );
      expect(studentSearchField.focusNode.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
