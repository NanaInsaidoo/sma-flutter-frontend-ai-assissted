import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/approvals/data/approval_api_client.dart';
import 'package:school_management_app/src/expenses/data/finance_api_client.dart';
import 'package:school_management_app/src/expenses/presentation/expenses_screen.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  testWidgets('completed counts show the audit record without a second close action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = MockClient((request) async {
      final path = request.url.path;
      Object data = <dynamic>[];
      if (path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (path.endsWith('/finance/overview')) {
        data = {
          'cycle': {'status': 'ACTIVE', 'floatCeiling': 100},
          'pockets': {'cash': 80, 'momo': 0},
        };
      } else if (path.endsWith('/finance/reconciliations')) {
        data = {
          'content': [
            {
              'id': 51,
              'reconciliationCode': 'REC-FINAL',
              'status': 'VARIANCE_CLOSED',
              'requestedAt': '2026-11-12T10:00:00',
              'confirmedAt': '2026-11-12T11:00:00',
              'expectedCash': 80,
              'expectedMomo': 0,
              'actualCash': 80,
              'actualMomo': 0,
              'closedAt': '2026-11-12T12:00:00',
            },
          ],
        };
      }
      return http.Response(jsonEncode({'data': data}), 200);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 1,
            role: 'ADMINISTRATOR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Petty Cash'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reconciliations').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('REC-FINAL'));
    await tester.tap(find.text('REC-FINAL'));
    await tester.pumpAndSettle();
    expect(find.text('Reconciliation closed'), findsOneWidget);
    expect(find.text('Close reconciliation'), findsNothing);
  });
  testWidgets(
    'an unfinished requisition can be saved and resumed without approval',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final writes = <String>[];
      Map<String, dynamic>? saved;
      final client = MockClient((request) async {
        final path = request.url.path;
        dynamic data = [];
        if (path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (path.endsWith('/finance/overview')) {
          data = {
            'cycle': {'status': 'ACTIVE', 'floatCeiling': 300},
          };
        } else if (request.method != 'GET') {
          writes.add('${request.method} ${path.split('/finance/').last}');
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          saved = {
            ...payload,
            'id': 77,
            'requisitionCode': 'REQ-DRAFT-77',
            'requesterUserId': 7,
            'description': 'Paper',
            'status': 'DRAFT',
            'fundingSource': payload['fundingSource'] ?? 'UNSELECTED',
            'requestedAmount': 0,
            'requestedAt': '2026-09-25',
          };
          data = saved;
        } else if (path.endsWith('/finance/requisitions')) {
          data = {
            'content': [if (saved != null) saved],
          };
        }
        return http.Response(jsonEncode({'data': data}), 200);
      });
      Future<void> loadWorkspace() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ExpensesScreen(
                customSchoolId: 'SCH-001',
                accessToken: 'test-token',
                currentUserId: 7,
                role: 'BURSAR',
                financeApi: FinanceApiClient(
                  accessToken: 'test-token',
                  client: client,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final name = find.byKey(const ValueKey('purchase-item-name'));
      final price = find.byKey(const ValueKey('purchase-price'));
      final quantity = find.byKey(const ValueKey('purchase-quantity'));
      await loadWorkspace();
      await tap(find.text('New requisition').first);
      await tester.enterText(name, 'Paper');
      await tester.enterText(quantity, '');
      await tester.enterText(price, '4.');
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Close'));
      await tap(find.text('Keep editing'));
      expect(find.text('4.'), findsOneWidget);
      expect(writes, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(find.text('Save draft'));
      expect(writes, ['POST requisitions']);
      expect(saved?['purchaseDetails']['draftItems'], [
        {'name': 'Paper', 'quantity': '', 'unitPrice': '4.', 'category': ''},
      ]);
      expect(find.text('Not submitted'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await loadWorkspace();
      await tap(find.text('Requisitions'));
      await tap(find.text('Continue editing'));
      expect(find.text('4.'), findsOneWidget);
      expect(find.text('Select category'), findsOneWidget);
      expect(tester.widget<TextFormField>(quantity).initialValue, '');
      await tester.enterText(name, 'Unwanted change');
      await tap(find.text('Cancel'));
      await tap(find.text('Discard'));
      await tap(find.text('Continue editing'));
      expect(find.text('Unwanted change'), findsNothing);
      await tester.enterText(price, '4.50');
      await tap(find.byTooltip('Close'));
      await tap(find.text('Save draft'));
      expect(writes, ['POST requisitions', 'PUT requisitions/77']);
      expect(
        saved?['purchaseDetails']['draftItems'].single['unitPrice'],
        '4.50',
      );
      expect(find.text('Not submitted'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('expense quick action opens a new requisition after loading', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? created;
    final client = MockClient((request) async {
      if (request.method == 'POST' &&
          request.url.path.endsWith('/finance/requisitions')) {
        created = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'data': {'id': 42},
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/finance/requisitions/42/submit')) {
        return http.Response(
          jsonEncode({
            'data': {'status': 'APPROVED'},
          }),
          200,
        );
      }
      final body = request.url.path.endsWith('/academic-context/current')
          ? {
              'data': {'academicTermId': 10},
            }
          : request.url.path.endsWith('/finance/overview')
          ? {
              'data': {
                'cycle': {
                  'status': 'ACTIVE',
                  'floatCeiling': 300,
                  'requisitionExpiryDays': 7,
                  'autoApprovePettyCash': true,
                  'autoApprovalLimit': 50,
                },
                'pockets': {'cash': 1000, 'momo': 500},
              },
            }
          : {'data': <dynamic>[]};
      return http.Response(
        jsonEncode(body),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    var consumed = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            role: 'BURSAR',
            openNewRequisitionOnLoad: true,
            onNewRequisitionRequestConsumed: () => consumed = true,
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(consumed, isTrue);
    expect(find.text('Request reconciliation'), findsNothing);
    expect(find.text('New requisition'), findsWidgets);
    expect(find.text('Get approval before you spend'), findsOneWidget);
    expect(find.text('Send for approval'), findsOneWidget);
    for (final tab in const [
      'Overview',
      'Requisitions',
      'School Expenses',
      'Petty Cash',
      'Approvals',
      'Reports',
    ]) {
      expect(find.text(tab), findsWidgets);
    }
    expect(find.text('Pay from'), findsOneWidget);
    expect(find.text('School funds'), findsWidgets);
    expect(find.text('Petty cash'), findsWidgets);
    await tester.tap(find.text('Petty cash').last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Approval reserves the requested amount in the selected pocket',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Standard requests up to GH¢50 are eligible for automatic approval',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('requisition-petty-cash-pocket')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('requisition-advance-to-requester')),
      findsNothing,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Send for approval'));
    await tester.pumpAndSettle();

    expect(find.text('Description'), findsNothing);
    expect(find.text('Vendor'), findsNothing);
    expect(find.text('Enter a name.'), findsOneWidget);
    expect(find.text('Select a category.'), findsOneWidget);
    expect(find.text('Explain why this request is needed.'), findsOneWidget);
    expect(find.text('Select an approver.'), findsOneWidget);
    expect(find.text('Enter amount only'), findsNothing);
    final amount = find.byKey(const ValueKey('purchase-price'));
    final category = find.byKey(const ValueKey('purchase-category'));
    Future<void> chooseCategory(String name) async {
      await tester.ensureVisible(category);
      await tester.pumpAndSettle();
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    await tester.enterText(
      find.byKey(const ValueKey('purchase-item-name')),
      'Markers',
    );
    await chooseCategory('Supplies');
    await tester.enterText(amount, '50.01');
    await tester.pumpAndSettle();
    expect(find.text('GH¢50.01'), findsNWidgets(2));
    expect(find.text('Select approver'), findsOneWidget);
    await tester.enterText(amount, '50.00');
    await tester.pumpAndSettle();
    expect(find.text('Select approver'), findsNothing);
    expect(find.text('Select an approver.'), findsNothing);
    expect(
      find.text('No approver is required at this amount.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Emergency purchase'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Emergency purchase'));
    await tester.pumpAndSettle();
    expect(find.text('Select ratifying approver'), findsOneWidget);
    final verbal = find.widgetWithText(
      TextFormField,
      'Who gave verbal authorisation?',
    );
    final affirmation = find.byKey(
      const ValueKey('verbal-authorization-confirmation'),
    );
    await tester.enterText(verbal, 'Julis Attaka');
    await tester.pumpAndSettle();
    expect(
      find.text(
        'I confirm that Julis Attaka verbally authorised GH¢50 for this purchase.',
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(affirmation);
    await tester.pumpAndSettle();
    await tester.tap(affirmation);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(affirmation).value, isTrue);
    await tester.enterText(amount, '49');
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(affirmation).value, isFalse);
    await tester.ensureVisible(affirmation);
    await tester.pumpAndSettle();
    await tester.tap(affirmation);
    await tester.pumpAndSettle();
    await tester.enterText(verbal, 'Adjoa Mensah');
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(affirmation).value, isFalse);
    await tester.enterText(amount, '50');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Standard approval'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Standard approval'));
    await tester.pumpAndSettle();
    expect(find.text('Select approver'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('purchase-reason')),
      'Teaching',
    );
    expect(find.text('Estimated amount'), findsNothing);
    expect(find.text('Estimated total'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('purchase-quantity')),
      '10',
    );
    await tester.enterText(
      find.byKey(const ValueKey('purchase-price')),
      '5.10',
    );
    await tester.pumpAndSettle();
    expect(find.text('Select approver'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('purchase-price')), '5');
    await tester.pumpAndSettle();
    expect(find.text('Select approver'), findsNothing);
    expect(find.text('GH¢50'), findsWidgets);
    expect(
      tester.getCenter(find.text('Qty')).dy,
      closeTo(tester.getCenter(find.text('Unit price (GH¢)')).dy, 1),
    );
    await tester.ensureVisible(find.text('Add item'));
    await tester.tap(find.text('Add item'));
    await tester.pumpAndSettle();
    expect(find.text('Markers · 10 × GH¢5 · Supplies'), findsOneWidget);
    expect(find.byKey(const ValueKey('purchase-item-name')), findsOneWidget);
    expect(find.text('GH¢50'), findsNWidgets(2));
    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('purchase-item-name')),
      'Paper',
    );
    await chooseCategory('Teaching Materials');
    await tester.enterText(
      find.byKey(const ValueKey('purchase-price')),
      '7.50',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('purchase-item-name')), findsNothing);
    expect(find.text('GH¢57.50'), findsOneWidget);
    await tester.ensureVisible(find.text('Markers · 10 × GH¢5 · Supplies'));
    await tester.tap(find.text('Markers · 10 × GH¢5 · Supplies'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('purchase-item-name')), findsOneWidget);
    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Remove item').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove item').last);
    await tester.pumpAndSettle();
    expect(find.text('GH¢50'), findsNWidgets(2));
    expect(find.byTooltip('Remove item'), findsNothing);
    await tester.ensureVisible(find.text('Submit request'));
    await tester.tap(find.widgetWithText(FilledButton, 'Submit request'));
    await tester.pumpAndSettle();
    expect(created?['requestedAmount'], 50);
    expect(created?['description'], 'Markers');
    expect(created, isNot(contains('vendor')));
    expect(created?['purchaseDetails']['items'], [
      {
        'name': 'Markers',
        'quantity': 10,
        'unitPrice': 5,
        'category': 'Supplies',
      },
    ]);
    expect(created, isNot(contains('approverUserId')));
    expect(
      find.textContaining(
        'automatically approved under the school petty-cash policy',
      ),
      findsOneWidget,
    );
    expect(find.text('Expense register'), findsNothing);
    expect(find.text('Financial follow-ups'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'advance receipt requires the exact amount or a discrepancy report',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var state = 'AWAITING_ADVANCE_RECEIPT';
      final postedAmounts = <String, num>{};
      final client = MockClient((request) async {
        final path = request.url.path;
        dynamic data = <dynamic>[];
        if (path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (path.endsWith('/finance/overview')) {
          data = {
            'cycle': {'id': 12, 'status': 'ACTIVE'},
            'pockets': {'cash': 300, 'momo': 100},
          };
        } else if (path.endsWith('/finance/requisitions')) {
          data = {
            'content': [
              {
                'id': 93,
                'requisitionCode': 'REQ-ADVANCE-1',
                'description': 'Transport advance',
                'requesterUserId': 7,
                'approverUserId': 8,
                'requestedAmount': 189,
                'approvedAmount': 189,
                'advanceToRequester': true,
                'advanceAmount': 189,
                'advanceDisburserId': 8,
                'advanceDisburserName': 'Ben Benasco',
                'advanceChannel': 'BANK_TRANSFER',
                'status': state,
                'fundingSource': 'SCHOOL_FUNDS',
              },
            ],
          };
        } else if (request.method == 'POST') {
          postedAmounts[path.split('/').last] =
              (jsonDecode(request.body) as Map<String, dynamic>)['amount']
                  as num;
          state = 'DISBURSEMENT_DISPUTED';
          data = <String, dynamic>{};
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 7,
              role: 'BURSAR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Requisitions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Record actual spend'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm receipt'));
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('advance-received-amount'));
      final confirm = find.widgetWithText(FilledButton, 'Confirm receipt');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(input, '189.00');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(
        find.text('I confirm that I received exactly GH¢189 from Ben Benasco.'),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      await tester.enterText(input, '180.00');
      await tester.pumpAndSettle();
      expect(confirm, findsNothing);
      final report = find.widgetWithText(FilledButton, 'Report discrepancy');
      await tester.tap(report);
      await tester.pumpAndSettle();
      expect(postedAmounts, isEmpty);
      final reason = find.byKey(const ValueKey('advance-action-reason'));
      await tester.enterText(reason, 'Counted only GHS 180.');
      await tester.tap(report);
      await tester.pumpAndSettle();
      expect(postedAmounts, {'dispute-advance': 180});
      expect(find.text('Record actual spend'), findsNothing);
    },
  );

  testWidgets('top-up requester cannot select themselves as the approver', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = MockClient((request) async {
      dynamic data;
      if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/finance/overview')) {
        data = {
          'cycle': {
            'id': 12,
            'status': 'ACTIVE',
            'floatApprovedAmount': 1000,
            'floatCeiling': 300,
          },
          'pockets': {'cash': 0, 'momo': 0},
        };
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {
          'approvers': [
            {
              'id': 7,
              'name': 'Adjoa Mensah',
              'username': 'adjoa',
              'role': 'ADMINISTRATOR',
            },
            {
              'id': 8,
              'name': 'Kofi Nketia',
              'username': 'kofi',
              'role': 'ADMINISTRATOR',
            },
          ],
          'disbursers': <dynamic>[],
        };
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 7,
            recordedBy: 'Adjoa Mensah',
            role: 'ADMINISTRATOR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Petty Cash'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage float'));
    await tester.pumpAndSettle();
    final requestTopUp = find.text('Request top-up');
    await tester.ensureVisible(requestTopUp);
    await tester.tap(requestTopUp);
    await tester.pumpAndSettle();

    expect(find.text('Request petty-cash top-up'), findsOneWidget);
    expect(
      find.textContaining('the requester cannot approve their own top-up'),
      findsOneWidget,
    );
    expect(find.text('Choose someone other than yourself.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('top-up-request-approver')));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(RadioListTile<int>, 'Kofi Nketia'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(RadioListTile<int>, 'Adjoa Mensah'),
      findsNothing,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'top-up request shows a blocking dialog when no independent approver exists',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final client = MockClient((request) async {
        dynamic data;
        if (request.url.path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (request.url.path.endsWith('/finance/overview')) {
          data = {
            'cycle': {
              'id': 12,
              'status': 'ACTIVE',
              'floatApprovedAmount': 1000,
              'floatCeiling': 300,
            },
            'pockets': {'cash': 0, 'momo': 0},
          };
        } else if (request.url.path.endsWith('/finance/top-up-actors')) {
          data = {
            'approvers': [
              {
                'id': 7,
                'name': 'Adjoa Mensah',
                'username': 'adjoa',
                'role': 'ADMINISTRATOR',
              },
            ],
            'disbursers': <dynamic>[],
          };
        } else {
          data = <dynamic>[];
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 7,
              role: 'ADMINISTRATOR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Petty Cash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manage float'));
      await tester.pumpAndSettle();
      final requestTopUp = find.text('Request top-up');
      await tester.ensureVisible(requestTopUp);
      await tester.tap(requestTopUp);
      await tester.pumpAndSettle();

      expect(find.text('Independent approver required'), findsOneWidget);
      expect(
        find.textContaining('You cannot approve your own top-up request'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Okay'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'assigned disburser can submit a cash and MoMo split without a UI error',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var disbursed = false;
      Map<String, dynamic>? disbursementBody;
      final client = MockClient((request) async {
        dynamic data;
        if (request.url.path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (request.url.path.endsWith('/finance/overview')) {
          data = {
            'cycle': {'status': 'ACTIVE', 'momoWalletNumber': '0240000000'},
            'pockets': {'cash': 100, 'momo': 50},
          };
        } else if (request.url.path.endsWith('/finance/top-ups')) {
          data = [
            {
              'id': 71,
              'transactionCode': 'TOP-71',
              'status': disbursed ? 'DISBURSED' : 'APPROVED',
              'requestedAmount': 1000,
              'approvedAmount': 1000,
              'requestedAt': '2026-09-10T09:00:00',
              'requesterName': 'Kofi Nketia',
              'requesterUserId': 88,
              'approverName': 'Head Teacher',
              'approverUserId': 99,
              'disburserName': 'Adjoa Mensah',
              'disburserUserId': 7,
              'receiverName': 'Kofi Nketia',
              'receiverUserId': 88,
              if (disbursed) 'cashAmount': 600,
              if (disbursed) 'momoAmount': 400,
              if (disbursed) 'momoWalletNumber': '0240000000',
            },
          ];
        } else if (request.url.path.endsWith('/finance/top-ups/71/disburse')) {
          disbursementBody = jsonDecode(request.body) as Map<String, dynamic>;
          disbursed = true;
          data = <String, dynamic>{};
        } else if (request.url.path.endsWith('/finance/top-up-actors')) {
          data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
        } else {
          data = <dynamic>[];
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 7,
              role: 'BURSAR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('expense-tab-badge-Approvals')),
        findsOneWidget,
      );
      expect(find.text('1'), findsWidgets);

      await tester.tap(find.text('Approvals'));
      await tester.pumpAndSettle();
      expect(find.text('Disburse TOP-71'), findsOneWidget);
      expect(find.text('Approval history'), findsOneWidget);
      expect(find.text('TOP-71 · Petty-cash top-up'), findsOneWidget);
      expect(find.textContaining('Approved by Head Teacher'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'approvals queue');

      await tester.tap(find.widgetWithText(FilledButton, 'Disburse'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'disbursement dialog');
      final cash = find.byKey(const ValueKey('disbursement-cash-amount'));
      final momo = find.byKey(const ValueKey('disbursement-momo-amount'));
      await tester.enterText(cash, '600');
      expect(tester.takeException(), isNull, reason: 'cash edit');
      await tester.enterText(momo, '500');
      await tester.pumpAndSettle();
      final splitError = find.textContaining(
        'Cash and MoMo must total GH¢1000.',
      );
      expect(splitError, findsOneWidget);
      expect(
        tester.getSize(splitError).width,
        greaterThan(tester.getSize(momo).width),
      );
      expect(
        tester.renderObject<RenderParagraph>(splitError).didExceedMaxLines,
        isFalse,
      );

      tester.view.physicalSize = const Size(390, 808);
      await tester.pumpAndSettle();
      await tester.ensureVisible(splitError);
      expect(
        tester.renderObject<RenderParagraph>(splitError).didExceedMaxLines,
        isFalse,
      );
      expect(tester.getSize(splitError).height, greaterThan(20));
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(1600, 1000);
      await tester.pumpAndSettle();
      await tester.enterText(momo, '400');
      await tester.pumpAndSettle();
      expect(splitError, findsNothing);

      expect(tester.widget<TextFormField>(cash).controller?.text, '600');
      expect(tester.widget<TextFormField>(momo).controller?.text, '400');
      expect(find.text('MoMo wallet number'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'MoMo edit');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'MoMo wallet number'),
        '0240000000',
      );

      await tester.tap(
        find.widgetWithText(FilledButton, 'Confirm disbursement'),
      );
      await tester.pump();
      final noteError = find.text('Add a disbursement note.');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('disbursement-reference')),
          matching: noteError,
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('disbursement-note')),
          matching: noteError,
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Select receiver of funds'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kofi Nketia · Requester').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Disbursement note'),
        'Mixed cash and MoMo disbursement.',
      );
      await tester.enterText(cash, '599');
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Confirm disbursement'),
      );
      await tester.pumpAndSettle();
      expect(disbursementBody, isNull);
      expect(splitError, findsOneWidget);

      await tester.enterText(cash, '600');
      await tester.pumpAndSettle();
      expect(splitError, findsNothing);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Confirm disbursement'),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: 'mixed disbursement');
      expect(
        find.text('Confirm the requester as the receiver of funds.'),
        findsNothing,
      );
      expect(splitError, findsNothing);
      expect(find.text('Enter the MoMo wallet number.'), findsNothing);
      expect(find.text('Add a disbursement note.'), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'Confirm disbursement'),
        findsNothing,
        reason: 'the valid form should close after submission',
      );
      expect(disbursementBody?['cashAmount'], 600);
      expect(disbursementBody?['momoAmount'], 400);
      expect(disbursementBody?['receiverUserId'], 88);
      expect(find.text('Disburse TOP-71'), findsNothing);
    },
  );

  for (final split in [false, true]) {
    testWidgets(
      'top-up confirmation requires the typed ${split ? 'Cash and MoMo split' : 'cash-only allocation'}',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Map<String, dynamic>? confirmation;
        final client = MockClient((request) async {
          final path = request.url.path;
          dynamic data = <dynamic>[];
          if (path.endsWith('/academic-context/current')) {
            data = {'academicTermId': 10};
          } else if (path.endsWith('/finance/overview')) {
            data = {
              'cycle': {'id': 12, 'status': 'ACTIVE'},
            };
          } else if (path.endsWith('/finance/top-ups')) {
            data = [
              {
                'id': 71,
                'transactionCode': 'TOP-71',
                'status': confirmation != null
                    ? 'CONFIRMED'
                    : split
                    ? 'CORRECTION_AWAITING_REQUESTER_CONFIRMATION'
                    : 'DISBURSED',
                'requestedAmount': 500,
                'approvedAmount': 500,
                'requesterName': 'Ama Receiver',
                'requesterUserId': 7,
                'disburserName': 'Kofi Disburser',
                'disburserUserId': 8,
                'cashAmount': split ? 300 : 500,
                'momoAmount': split ? 200 : 0,
                if (split) 'momoWalletNumber': '0240000000',
              },
            ];
          } else if (path.endsWith('/finance/top-ups/71/confirm')) {
            confirmation = jsonDecode(request.body) as Map<String, dynamic>;
          }
          return http.Response(
            jsonEncode({'data': data}),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ExpensesScreen(
                customSchoolId: 'SCH-001',
                accessToken: 'test-token',
                currentUserId: 7,
                role: 'BURSAR',
                financeApi: FinanceApiClient(
                  accessToken: 'test-token',
                  client: client,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Approvals'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Confirm received'));
        await tester.pumpAndSettle();

        final dialog = find.byType(Dialog);
        final confirm = find.descendant(
          of: dialog,
          matching: find.widgetWithText(FilledButton, 'Confirm received'),
        );
        final cash = find.byKey(const ValueKey('top-up-received-Cash'));
        final momo = find.byKey(const ValueKey('top-up-received-MoMo'));
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        expect(find.text('Report a problem'), findsOneWidget);
        await tester.enterText(cash, split ? '500' : '499.99');
        await tester.enterText(momo, '0.00');
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        expect(
          find.text('Must match GH¢${split ? 300 : 500}.'),
          findsOneWidget,
        );
        expect(confirmation, isNull);

        await tester.enterText(cash, split ? '300.00' : '500.00');
        await tester.enterText(momo, '');
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.enterText(momo, split ? '200.00' : '0.00');
        await tester.enterText(
          find.widgetWithText(TextField, 'Confirmation note'),
          'Counted the cash and checked the MoMo receipt.',
        );
        await tester.pumpAndSettle();
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(confirmation?['cashAmount'], split ? 300 : 500);
        expect(confirmation?['momoAmount'], split ? 200 : 0);
        expect(confirmation?['momoWalletNumber'], split ? '0240000000' : null);
        expect(find.byType(Dialog), findsNothing);
      },
    );
  }

  for (final viewportWidth in [1600.0, 319.0]) {
    testWidgets(
      'top-up approval stays readable and usable at $viewportWidth pixels',
      (tester) async {
        tester.view.physicalSize = Size(viewportWidth, 808);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var approved = false;
        var approvalCalls = 0;
        final reasonGate = Completer<void>();
        Map<String, dynamic>? approvalBody;
        Map<String, dynamic> topUp() => {
          'id': 72,
          'transactionCode': 'TOP-REVIEW-72',
          'status': approved ? 'APPROVED' : 'PENDING',
          'requestedAmount': 2000,
          if (approved) 'approvedAmount': 2000,
          'requestedAt': '2026-09-13T09:00:00',
          'createdAt': '2026-09-13T09:00:00',
          'updatedAt': approved ? '2026-09-13T10:00:00' : '2026-09-13T09:00:00',
          'requesterName': 'Adjoa Mensah',
          'requesterUserId': 8,
          'approverName': 'Kofi Approver',
          'approverUserId': 7,
          if (approved) 'approvedAt': '2026-09-13T10:00:00',
          if (approved) 'disburserName': 'Kofi Approver',
          if (approved) 'disburserUserId': 7,
          'expensesCount': 0,
        };

        final client = MockClient((request) async {
          dynamic data;
          if (request.url.path.endsWith('/academic-context/current')) {
            data = {'academicTermId': 10};
          } else if (request.url.path.endsWith('/finance/overview')) {
            data = {
              'cycle': {
                'id': 12,
                'status': 'ACTIVE',
                'floatApprovedAmount': 2000,
              },
              'pockets': {'cash': 0, 'momo': 0},
            };
          } else if (request.method == 'POST' &&
              request.url.path.endsWith('/finance/top-ups/72/approve')) {
            approvalCalls++;
            approvalBody = jsonDecode(request.body) as Map<String, dynamic>;
            approved = true;
            data = topUp();
          } else if (request.url.path.endsWith('/finance/top-ups/72/events')) {
            await reasonGate.future;
            data = [
              {
                'eventType': 'REQUESTED',
                'actor': 'Adjoa Mensah',
                'note': 'Restore the float for approved petty-cash spending.',
                'createdAt': '2026-09-13T09:00:00',
              },
              if (approved)
                {
                  'eventType': 'APPROVED',
                  'actor': 'Kofi Approver',
                  'note': 'Request and supporting records verified.',
                  'createdAt': '2026-09-13T10:00:00',
                },
            ];
          } else if (request.url.path.endsWith('/finance/top-ups')) {
            data = [topUp()];
          } else if (request.url.path.endsWith('/finance/top-up-actors')) {
            data = {
              'approvers': [
                {
                  'id': 7,
                  'name': 'Kofi Approver',
                  'username': 'kofi',
                  'role': 'ADMINISTRATOR',
                },
              ],
              'disbursers': [
                {
                  'id': 7,
                  'name': 'Kofi Approver',
                  'username': 'kofi',
                  'role': 'ADMINISTRATOR',
                },
              ],
            };
          } else if (request.url.path.endsWith('/finance/requisitions')) {
            data = {'content': <dynamic>[]};
          } else if (request.url.path.endsWith('/finance/transactions')) {
            data = {'content': <dynamic>[]};
          } else {
            data = <dynamic>[];
          }
          return http.Response(
            jsonEncode({'data': data}),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ExpensesScreen(
                customSchoolId: 'SCH-001',
                accessToken: 'test-token',
                currentUserId: 7,
                role: 'ADMINISTRATOR',
                financeApi: FinanceApiClient(
                  accessToken: 'test-token',
                  client: client,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Approvals'));
        expect(tester.takeException(), isNull, reason: 'initial screen');
        await tester.tap(find.text('Approvals'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'approval queue');
        expect(find.text('TOP-REVIEW-72'), findsOneWidget);
        expect(find.text('GH¢2000'), findsOneWidget);
        expect(
          find.textContaining('Top-up request · Requested by Adjoa Mensah'),
          findsOneWidget,
        );
        expect(find.text('Review request'), findsOneWidget);
        expect(
          tester.getSize(find.text('TOP-REVIEW-72')).width,
          greaterThan(120),
        );
        expect(find.widgetWithText(FilledButton, 'Approve'), findsNothing);
        expect(approvalCalls, 0);

        await tester.ensureVisible(
          find.byKey(const ValueKey('review-top-up-72')),
        );
        await tester.tap(find.byKey(const ValueKey('review-top-up-72')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Loading request reason…'), findsOneWidget);
        reasonGate.complete();
        await tester.pumpAndSettle();

        expect(
          find.text('Review this petty cash top-up before approval.'),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.text('TOP-REVIEW-72'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull, reason: 'approval dialog');
        expect(find.text('Top-up requested'), findsOneWidget);
        for (final label in ['Decline', 'Cancel', 'Approve request']) {
          final button = find.descendant(
            of: find.byType(Dialog),
            matching: find.text(label),
          );
          final bounds = tester.getRect(button);
          expect(bounds.left, greaterThanOrEqualTo(0));
          expect(bounds.right, lessThanOrEqualTo(viewportWidth));
        }
        expect(find.text('REQUEST SUMMARY'), findsOneWidget);
        expect(find.text('REQUEST REASON'), findsOneWidget);
        expect(
          find.text('Restore the float for approved petty-cash spending.'),
          findsOneWidget,
        );
        expect(find.text('Current float'), findsOneWidget);
        expect(find.text('Float after top-up'), findsOneWidget);
        expect(find.text('Approved float'), findsOneWidget);
        expect(find.text('How this request moves'), findsNothing);
        expect(find.text('Approval & disbursement history'), findsNothing);
        expect(find.text('Cycle transactions'), findsNothing);
        expect(approvalCalls, 0);

        await tester.ensureVisible(
          find.byKey(const ValueKey('top-up-approval-disburser')),
        );
        await tester.tap(
          find.byKey(const ValueKey('top-up-approval-disburser')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.text('Kofi Approver · Administrator').last,
        );
        await tester.tap(find.text('Kofi Approver · Administrator').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('top-up-approval-note')),
          'Request and supporting records verified.',
        );
        await tester.ensureVisible(
          find.widgetWithText(FilledButton, 'Approve request'),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Approve request'));
        await tester.pumpAndSettle();

        expect(approvalCalls, 1);
        expect(approvalBody?['disburserUserId'], 7);
        expect(
          approvalBody?['notes'],
          'Request and supporting records verified.',
        );
        expect(find.widgetWithText(FilledButton, 'Disburse'), findsOneWidget);
        expect(
          find.text('Review this petty cash top-up before approval.'),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('approver must confirm before a requisition is approved', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var approved = false;
    var approvalCalls = 0;
    Map<String, dynamic>? approvalBody;
    Map<String, dynamic> requisition() => {
      'id': 91,
      'requisitionCode': 'REQ-CONFIRM-1',
      'description': 'Science materials',
      'category': 'Supplies',
      'vendor': 'School supplier',
      'purchaseDetails': {
        'items': [
          {
            'name': 'Blue pens',
            'quantity': 10,
            'unitPrice': 45,
            'category': 'Supplies',
          },
        ],
      },
      'requestedBy': 'Ama Requester',
      'requesterUserId': 8,
      'approverName': 'Kofi Approver',
      'approverUserId': 7,
      'requestedAmount': 450,
      'approvedAmount': approved ? 450 : null,
      'requestedAt': '2026-09-10T09:00:00',
      'approvedAt': approved ? '2026-09-10T10:00:00' : null,
      'updatedAt': '2026-09-10T10:00:00',
      'status': approved ? 'APPROVED' : 'PENDING',
      'fundingSource': 'PETTY_CASH',
      'reason': 'Required for the science practical.',
    };

    final client = MockClient((request) async {
      dynamic data;
      if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/finance/overview')) {
        data = {
          'cycle': {'id': 12, 'status': 'ACTIVE'},
          'pockets': {'cash': 500, 'momo': 100},
        };
      } else if (request.method == 'GET' &&
          request.url.path.endsWith('/finance/requisitions')) {
        data = {
          'totalPages': 2,
          'content': request.url.queryParameters['page'] == '0'
              ? [
                  {
                    ...requisition(),
                    'id': 92,
                    'requisitionCode': 'REQ-FULFILLED-92',
                    'status': 'FULFILLED',
                  },
                  {
                    ...requisition(),
                    'id': 93,
                    'requisitionCode': 'REQ-DRAFT-93',
                    'status': 'DRAFT',
                  },
                ]
              : [requisition()],
        };
      } else if (request.method == 'POST' &&
          request.url.path.endsWith('/finance/requisitions/91/approve')) {
        approvalCalls++;
        approvalBody = jsonDecode(request.body) as Map<String, dynamic>;
        approved = true;
        data = requisition();
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 7,
            role: 'ADMINISTRATOR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final requisitionBadge = find.byKey(
      const ValueKey('expense-tab-badge-Requisitions'),
    );
    expect(
      tester.widget<Tooltip>(requisitionBadge).message,
      '1 requisition awaiting approval',
    );
    expect(
      find.descendant(of: requisitionBadge, matching: find.text('1')),
      findsOneWidget,
    );
    await tester.tap(find.text('Requisitions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open').last);
    await tester.pumpAndSettle();

    expect(approvalCalls, 0);
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);
    expect(find.text('Confirm requisition approval'), findsOneWidget);
    expect(find.text('Science materials · REQ-CONFIRM-1'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(Dialog), matching: find.text('GH¢450')),
      findsNWidgets(2),
    );
    expect(find.text('Ama Requester'), findsOneWidget);

    expect(find.text('Blue pens'), findsOneWidget);
    expect(find.text('10 × GH¢45 · Supplies'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
    await tester.tap(find.text('Add approval note'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Optional note'),
      'Budget and request details verified.',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm approval'));
    await tester.pumpAndSettle();

    expect(approvalCalls, 1);
    expect(requisitionBadge, findsNothing);
    expect(approvalBody?['notes'], 'Budget and request details verified.');
    await tester.tap(find.text('Approvals'));
    await tester.pumpAndSettle();
    expect(find.text('No finance actions waiting'), findsOneWidget);
    expect(find.text('REQ-CONFIRM-1 · Science materials'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final scenario in ['self', 'assigned', 'assign']) {
    final delegated = scenario == 'assigned';
    final assigning = scenario == 'assign';
    testWidgets(
      assigning
          ? 'Approver assigns another disburser without payment details'
          : '${delegated ? 'Assigned disburser' : 'Approver'} must type the exact requested amount',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final releaseLabel = delegated
            ? 'Record disbursement'
            : 'Approve and disburse';
        final endpoint = delegated ? 'disburse' : 'approve';
        var releaseCalls = 0;
        Map<String, dynamic>? releaseBody;
        final client = MockClient((request) async {
          final path = request.url.path;
          dynamic data = <dynamic>[];
          if (path.endsWith('/academic-context/current')) {
            data = {'academicTermId': 10};
          } else if (path.endsWith('/finance/overview')) {
            data = {
              'cycle': {'id': 12, 'status': 'ACTIVE'},
            };
          } else if (path.endsWith('/finance/requisitions')) {
            data = {
              'content': [
                {
                  'id': 91,
                  'requisitionCode': 'REQ-ADVANCE-91',
                  'description': 'Food truck',
                  'requestedBy': 'Ama Requester',
                  'requesterUserId': 8,
                  'approverUserId': delegated ? 9 : 7,
                  if (delegated) 'advanceDisburserId': 7,
                  'purchaseDetails': {
                    'items': [
                      {
                        'name': 'Food truck rental',
                        'category': 'Transport',
                        'quantity': 1,
                        'unitPrice': 5000.25,
                      },
                    ],
                  },
                  'requestedAmount': 5000.25,
                  'fundingSource': 'SCHOOL_FUNDS',
                  'advanceToRequester': delegated,
                  'status': releaseCalls > 0
                      ? 'AWAITING_ADVANCE_RECEIPT'
                      : delegated
                      ? 'AWAITING_DISBURSEMENT'
                      : 'PENDING',
                },
              ],
            };
          } else if (path.endsWith('/finance/top-up-actors')) {
            data = {
              'disbursers': [
                {'id': 7, 'name': 'Kofi Disburser', 'role': 'ADMINISTRATOR'},
                {'id': 9, 'name': 'Other Disburser', 'role': 'BURSAR'},
              ],
              'approvers': <dynamic>[],
            };
          } else if (path.endsWith('/finance/requisitions/91/$endpoint')) {
            releaseCalls++;
            releaseBody = jsonDecode(request.body) as Map<String, dynamic>;
          }
          return http.Response(
            jsonEncode({'data': data}),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ExpensesScreen(
                customSchoolId: 'SCH-001',
                accessToken: 'test-token',
                currentUserId: 7,
                role: 'ADMINISTRATOR',
                initialRequisitionId: assigning ? 91 : null,
                financeApi: FinanceApiClient(
                  accessToken: 'test-token',
                  client: client,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (!assigning) {
          await tester.tap(find.text('Approvals'));
          await tester.pumpAndSettle();
          await tester.tap(
            find.widgetWithText(
              FilledButton,
              delegated ? releaseLabel : 'Review advance',
            ),
          );
          await tester.pumpAndSettle();
        } else {
          expect(find.byType(Dialog), findsOneWidget);
          expect(find.text('Review requisition'), findsOneWidget);
          expect(find.text('Reject'), findsOneWidget);
          expect(releaseCalls, 0);
        }

        final method = find.byKey(const ValueKey('advance-payment-method'));
        final amount = find.byKey(const ValueKey('advance-released-amount'));
        if (!delegated) {
          expect(find.text('Food truck rental'), findsOneWidget);
          expect(find.text('1 × GH¢5000.25 · Transport'), findsOneWidget);
          expect(method, findsNothing);
          final disburser = find.byKey(const ValueKey('advance-disburser'));
          await tester.tap(disburser);
          await tester.pumpAndSettle();
          await tester.tap(
            find
                .text(assigning ? 'Other Disburser' : 'Kofi Disburser (me)')
                .last,
          );
          await tester.pumpAndSettle();
          if (assigning) {
            expect(method, findsNothing);
            expect(amount, findsNothing);
            expect(find.byType(EditableText), findsNothing);
            expect(
              find.byKey(const ValueKey('advance-payment-reference')),
              findsNothing,
            );
            expect(
              find.byKey(const ValueKey('advance-release-confirmed')),
              findsNothing,
            );
            await tester.tap(
              find.widgetWithText(FilledButton, 'Assign disburser'),
            );
            await tester.pumpAndSettle();
            expect(releaseCalls, 1);
            expect(releaseBody?['advance'], {
              'disburserUserId': 9,
              'released': false,
            });
            return;
          }
        }
        expect(amount, findsNothing);
        await tester.ensureVisible(method);
        await tester.tap(method);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bank transfer').last);
        await tester.pumpAndSettle();
        final dialog = find.byType(Dialog);
        final confirm = find.descendant(
          of: dialog,
          matching: find.widgetWithText(FilledButton, releaseLabel),
        );
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.enterText(amount, '5000.24');
        await tester.pumpAndSettle();
        expect(find.text('Enter exactly GH¢5000.25.'), findsOneWidget);
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.enterText(amount, '5000.250');
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        expect(releaseCalls, 0);

        await tester.enterText(amount, '5,000.25');
        await tester.pumpAndSettle();
        expect(find.text('Amount matches the request.'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('advance-payment-reference')),
          'BANK-91',
        );
        final checkbox = find.byKey(
          const ValueKey('advance-release-confirmed'),
        );
        await tester.ensureVisible(checkbox);
        await tester.tap(checkbox);
        await tester.pumpAndSettle();
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(releaseCalls, 1);
        final release = delegated
            ? releaseBody!
            : releaseBody!['advance'] as Map<String, dynamic>;
        expect(release['paymentChannel'], 'BANK_TRANSFER');
        expect(release['amount'], 5000.25);
        expect(release['reference'], 'BANK-91');
        expect(release['released'], isTrue);
      },
    );
  }

  testWidgets('ratification shows the request and spend before affirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var ratified = false;
    var ratificationCalls = 0;
    Map<String, dynamic>? ratificationBody;
    final client = MockClient((request) async {
      dynamic data;
      if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/finance/overview')) {
        data = {
          'cycle': {'id': 12, 'status': 'ACTIVE'},
          'pockets': {'cash': 500, 'momo': 300},
        };
      } else if (request.url.path.endsWith('/finance/requisitions')) {
        data = {
          'content': [
            {
              'id': 201,
              'requisitionCode': 'REQ-EMERGENCY-201',
              'description': 'Urgent plumbing repair',
              'category': 'Repairs & Maintenance',
              'vendor': 'Julius the plumber',
              'requestedBy': 'Adjoa Mensah',
              'requesterUserId': 8,
              'approverName': 'Kofi Approver',
              'approverUserId': 7,
              'requestedAmount': 90,
              'requestedAt': '2026-09-14T09:00:00',
              'updatedAt': '2026-09-14T09:00:00',
              'status': 'APPROVED',
              'fundingSource': 'PETTY_CASH',
              'reason': 'Stop an active leak in the kitchen.',
              'emergency': true,
              'verbalApprover': 'Yaw Asante',
            },
          ],
        };
      } else if (request.url.path.endsWith('/finance/transactions')) {
        data = {
          'content': [
            {
              'id': 601,
              'transactionCode': 'EXP-EMERGENCY-601',
              'transactionType': 'EXPENSE',
              'requisitionId': 201,
              'description': 'Urgent plumbing repair',
              'category': 'Repairs & Maintenance',
              'vendor': 'Julius the plumber',
              'requestedAmount': 90,
              'actualAmount': 110,
              'sourcePocket': 'MOMO',
              'paymentChannel': 'MOMO',
              'status': ratified ? 'RATIFIED' : 'PENDING_RATIFICATION',
              'requiresRatification': !ratified,
              'emergency': true,
              'receiptNumber': 'MOMO-7781',
              'receiptStorageKey': 'finance/SCH-001/receipts/601.pdf',
              'receiptFileName': 'plumbing-receipt.pdf',
              'transactionDate': '2026-09-14',
            },
          ],
        };
      } else if (request.method == 'POST' &&
          request.url.path.endsWith('/finance/transactions/601/ratify')) {
        ratificationCalls++;
        ratificationBody = jsonDecode(request.body) as Map<String, dynamic>;
        ratified = true;
        data = <String, dynamic>{};
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 7,
            role: 'ADMINISTRATOR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approvals'));
    await tester.pumpAndSettle();

    expect(
      find.text('Urgent plumbing repair requires ratification'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Ratify'));
    await tester.pumpAndSettle();

    expect(find.text('Review emergency expense'), findsOneWidget);
    expect(
      find.text('EXP-EMERGENCY-601 · approval after payment'),
      findsOneWidget,
    );
    expect(find.text('APPROVAL CHECK'), findsOneWidget);
    expect(find.text('Amount requested'), findsOneWidget);
    expect(find.text('GH¢90'), findsOneWidget);
    expect(find.text('Amount spent'), findsWidgets);
    expect(find.text('GH¢110'), findsWidgets);
    expect(find.text('Julius the plumber'), findsOneWidget);
    expect(find.text('Float - MoMo'), findsWidgets);
    expect(find.text('MOMO-7781'), findsOneWidget);
    expect(find.text('View receipt'), findsOneWidget);
    expect(find.text('Given by Yaw Asante'), findsOneWidget);
    expect(ratificationCalls, 0);

    await tester.tap(find.widgetWithText(FilledButton, 'Affirm and ratify'));
    await tester.pumpAndSettle();
    expect(ratificationCalls, 0);
    expect(
      find.text('Confirm the approval statement before ratifying.'),
      findsOneWidget,
    );
    expect(
      find.text('Add a ratification note before continuing.'),
      findsOneWidget,
    );

    final affirmation = find.descendant(
      of: find.byKey(const ValueKey('ratification-affirmation')),
      matching: find.byType(Checkbox),
    );
    await tester.ensureVisible(affirmation);
    await tester.pumpAndSettle();
    await tester.tap(affirmation);
    final approvalNote = find.widgetWithText(TextFormField, 'Approval note *');
    await tester.ensureVisible(approvalNote);
    await tester.pumpAndSettle();
    await tester.enterText(
      approvalNote,
      'Emergency need and prior verbal authorisation verified.',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Affirm and ratify'));
    await tester.pumpAndSettle();

    expect(ratificationCalls, 1);
    expect(
      ratificationBody?['note'],
      'Emergency need and prior verbal authorisation verified.',
    );
    expect(find.text('Review emergency expense'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'petty-cash spend uses the reserved pocket without receipt confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var actualSpendCalls = 0;
      var historyLoads = 0;
      Map<String, dynamic>? actualSpendBody;
      final client = MockClient((request) async {
        dynamic data;
        if (request.url.path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (request.url.path.endsWith('/finance/overview')) {
          data = {
            'cycle': {
              'id': 12,
              'status': 'ACTIVE',
              'floatCeiling': 2000,
              'varianceTolerancePercent': 5,
              'captureTransactionFees': true,
            },
            'pockets': {'cash': 400, 'momo': 1500},
            'availablePockets': {'cash': 400, 'momo': 40},
            'reservedPockets': {'cash': 0, 'momo': 1460},
          };
        } else if (request.url.path.endsWith('/finance/requisitions')) {
          data = {
            'content': [
              {
                'id': 92,
                'requisitionCode': 'REQ-BALANCE-1',
                'description': 'Office supplies',
                'category': 'Supplies',
                'vendor': 'School supplier',
                'requestedBy': 'Ama Requester',
                'requesterUserId': 7,
                'approverName': 'Kofi Approver',
                'approverUserId': 8,
                'requestedAmount': 100,
                'approvedAmount': 100,
                'requestedAt': '2026-09-10T09:00:00',
                'approvedAt': '2026-09-10T10:00:00',
                'expiresAt': '2099-09-17T09:00:00',
                'status': 'APPROVED',
                'fundingSource': 'PETTY_CASH',
                'pettyCashPocket': 'MOMO',
                'reason': 'Needed for daily administration.',
              },
            ],
          };
        } else if (request.method == 'POST' &&
            request.url.path.endsWith(
              '/finance/requisitions/92/actual-spend',
            )) {
          actualSpendCalls += 1;
          actualSpendBody = jsonDecode(request.body) as Map<String, dynamic>;
          data = <String, dynamic>{};
        } else if (request.url.path.endsWith('/finance/notes') &&
            request.url.queryParameters['parentId'] == '92') {
          historyLoads++;
          data = <dynamic>[];
        } else if (request.url.path.endsWith('/finance/top-up-actors')) {
          data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
        } else {
          data = <dynamic>[];
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 7,
              role: 'ADMINISTRATOR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Requisitions'));
      await tester.pumpAndSettle();
      expect(find.text('Awaiting spend record'), findsOneWidget);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final requisitionDialog = find.byType(Dialog);
      for (final text in [
        'Office supplies',
        'REQ-BALANCE-1',
        'Awaiting spend record',
        'Approved amount',
        'GH¢100',
        'School supplier',
      ]) {
        expect(
          find.descendant(of: requisitionDialog, matching: find.text(text)),
          findsOneWidget,
        );
      }
      expect(find.text('APPROVAL HISTORY'), findsNothing);
      expect(find.text('Edit requisition'), findsNothing);
      expect(historyLoads, 0);
      expect(find.text('Record actual spend').hitTestable(), findsOneWidget);
      expect(find.text('Confirm receipt'), findsNothing);
      expect(find.text('Reserved from'), findsOneWidget);
      expect(find.text('Purpose'), findsNothing);
      expect(find.text('Requested by'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Record actual spend')).dy,
        lessThan(tester.getTopLeft(find.text('Approved amount')).dy),
      );
      await tester.tap(find.text('More details'));
      await tester.pumpAndSettle();
      expect(historyLoads, 1);
      expect(find.text('Purpose'), findsOneWidget);
      expect(find.text('Requested by'), findsOneWidget);
      expect(find.text('APPROVAL HISTORY'), findsOneWidget);
      expect(find.text('Edit requisition'), findsOneWidget);
      expect(find.text('Record actual spend').hitTestable(), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record actual spend'));
      await tester.pumpAndSettle();

      final spendDialog = find.byType(Dialog).last;
      for (final detail in [
        'Office supplies',
        'School supplier',
        'Payment method',
      ]) {
        expect(
          find.descendant(of: spendDialog, matching: find.text(detail)),
          findsWidgets,
        );
      }
      expect(
        find.descendant(of: spendDialog, matching: find.byType(TextFormField)),
        findsNWidgets(3),
      );
      expect(
        find.descendant(of: spendDialog, matching: find.byType(DropdownButton)),
        findsNothing,
      );
      expect(find.text('Float - MoMo · GH¢140 available'), findsOneWidget);
      expect(find.text('Were there MoMo charges?'), findsOneWidget);
      final variance = find.byKey(const ValueKey('actual-spend-variance'));
      final price = find.byKey(const ValueKey('purchase-price'));
      final quantity = find.byKey(const ValueKey('purchase-quantity'));
      Future<void> checkVariance(String expected) async {
        await tester.pump();
        expect(variance.hitTestable(), findsOneWidget);
        expect(tester.widget<Text>(variance).data, expected);
      }

      await checkVariance('Matches the approved amount.');
      await tester.enterText(price, '');
      await checkVariance('Enter a quantity and unit price for each item.');
      await tester.enterText(price, '95');
      await checkVariance('GH¢5 below approval (5%). Within the 5% tolerance.');
      await tester.enterText(price, '94.99');
      await checkVariance(
        'GH¢5.01 below approval (5.01%). Variance review required.',
      );
      await tester.enterText(price, '50');
      await tester.enterText(quantity, '2');
      await checkVariance('Matches the approved amount.');
      await tester.enterText(quantity, '1');
      await tester.enterText(price, '105');
      await checkVariance('GH¢5 above approval (5%). Within the 5% tolerance.');
      await tester.enterText(price, '100');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('momo-charge-yes')));
      await tester.tap(find.byKey(const ValueKey('momo-charge-yes')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('momo-charge-amount')),
        '5',
      );
      await tester.enterText(price, '80');
      await checkVariance(
        'GH¢20 below approval (20%). Variance review required.',
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('actual-spend-change-reason')),
        'Supplier discount',
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.text('Variance check')).style?.color,
        AppColors.red,
      );
      await tester.ensureVisible(find.text('Record spend'));
      await tester.tap(find.text('Record spend'));
      await tester.pumpAndSettle();

      expect(find.text('Confirm actual spend'), findsOneWidget);
      expect(find.text('Float - MoMo · GH¢5 charge'), findsOneWidget);
      expect(find.text('Total MoMo deduction'), findsOneWidget);
      expect(find.text('GH¢85'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Dialog).last,
          matching: find.text(
            'GH¢20 below approval (20%). Variance review required.',
          ),
        ),
        findsOneWidget,
      );
      expect(actualSpendCalls, 0);

      await tester.tap(find.text('Affirm and record'));
      await tester.pumpAndSettle();
      expect(actualSpendCalls, 1);
      expect(actualSpendBody?['actualAmount'], 80);
      expect(actualSpendBody?['feeAmount'], 5);
      expect(actualSpendBody?['paymentChannel'], 'MOMO');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('school expense can be recorded with cash payment method', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? actualSpendBody;
    final client = MockClient((request) async {
      dynamic data;
      if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/finance/overview')) {
        data = {
          'cycle': {
            'id': 12,
            'status': 'ACTIVE',
            'varianceTolerancePercent': 5,
          },
          'pockets': {'cash': 400, 'momo': 1500},
        };
      } else if (request.url.path.endsWith('/finance/requisitions')) {
        data = {
          'content': [
            {
              'id': 93,
              'requisitionCode': 'REQ-SCHOOL-CASH',
              'description': 'School bus repair',
              'category': 'Repairs & Maintenance',
              'requestedBy': 'Ama Requester',
              'requesterUserId': 7,
              'approverName': 'Kofi Approver',
              'approverUserId': 8,
              'requestedAmount': 30000,
              'approvedAmount': 30000,
              'requestedAt': '2026-09-10T09:00:00',
              'approvedAt': '2026-09-10T10:00:00',
              'expiresAt': '2099-09-17T09:00:00',
              'status': 'APPROVED',
              'fundingSource': 'SCHOOL_FUNDS',
              'reason': 'Repair the school bus.',
            },
          ],
        };
      } else if (request.method == 'POST' &&
          request.url.path.endsWith('/finance/requisitions/93/actual-spend')) {
        actualSpendBody = jsonDecode(request.body) as Map<String, dynamic>;
        data = <String, dynamic>{};
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 7,
            role: 'ADMINISTRATOR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Requisitions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Record actual spend'));
    await tester.tap(find.text('Record actual spend'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('actual-spend-vendor')),
      'Toyota',
    );
    await tester.pumpAndSettle();
    expect(find.text('Payment method'), findsOneWidget);
    await tester.ensureVisible(find.text('Bank transfer'));
    await tester.tap(find.text('Bank transfer'));
    await tester.pumpAndSettle();
    expect(find.text('Cash'), findsWidgets);
    await tester.tap(find.text('Cash'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Record spend'));
    await tester.tap(find.text('Record spend'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm actual spend'), findsOneWidget);
    expect(find.text('Payment method'), findsWidgets);
    expect(find.text('Cash'), findsWidgets);
    await tester.tap(find.text('Confirm and record'));
    await tester.pumpAndSettle();

    expect(actualSpendBody?['paymentChannel'], 'SCHOOL_CASH');
    expect(actualSpendBody?['vendor'], 'Toyota');
    expect(actualSpendBody?.containsKey('pocket'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'requester records the expense and reports change before disburser confirms it',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var status = 'AWAITING_ADVANCE_RECEIPT';
      var outsideList = false;
      final history = <Map<String, dynamic>>[];
      final writes = <String, Map<String, dynamic>>{};
      final client = MockClient((request) async {
        final path = request.url.path;
        dynamic data = <dynamic>[];
        if (path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (path.endsWith('/finance/overview')) {
          data = {
            'cycle': {
              'id': 12,
              'status': 'ACTIVE',
              'varianceTolerancePercent': 5,
            },
            'pockets': {'cash': 400, 'momo': 1500},
          };
        } else if (path.endsWith('/finance/requisitions') ||
            path.endsWith('/finance/requisitions/93')) {
          data = {
            'content': [
              {
                'id': 93,
                'requisitionCode': 'REQ-CHANGE-93',
                'description': 'Tyre',
                'purchaseDetails': {
                  'items': [
                    {
                      'name': 'Tyre',
                      'quantity': 2,
                      'unitPrice': 350,
                      'category': 'Transport',
                    },
                  ],
                },
                'requesterName': 'Ama Requester',
                'requesterUserId': 7,
                'approverUserId': 8,
                'advanceToRequester': true,
                'advanceDisburserId': 8,
                'advanceDisburserName': 'Kofi Approver',
                'advanceAmount': 700,
                'advanceChannel': 'SCHOOL_CASH',
                'requestedAmount': 700,
                'approvedAmount': 700,
                'requestedAt': '2026-09-10',
                'approvedAt': '2026-09-11',
                'status': status,
                'fundingSource': 'SCHOOL_FUNDS',
                if (writes.containsKey('actual-spend'))
                  'advanceChangeAmount': 20,
                if (status == 'CHANGE_DISPUTED') 'advanceReportedAmount': 15,
              },
            ],
          };
          if (path.endsWith('/93')) {
            data = data['content'].first;
          } else if (outsideList && status != 'FULFILLED') {
            data = {'content': []};
          }
        } else if (path.endsWith('/finance/notes')) {
          expect(request.url.queryParameters, {
            'parentType': 'REQUISITION',
            'parentId': '93',
          });
          data = history;
        } else if (request.method == 'POST') {
          final action = request.url.pathSegments.last;
          if (action != 'report-change') {
            expect(writes.containsKey(action), isFalse);
          }
          writes[action] = jsonDecode(request.body) as Map<String, dynamic>;
          final event = switch (action) {
            'report-change' => 'ADVANCE_CHANGE_REPORTED',
            'dispute-change' => 'ADVANCE_CHANGE_DISCREPANCY',
            'confirm-change' => 'ADVANCE_CHANGE_RETURNED',
            _ => null,
          };
          if (event != null) {
            history.add({
              'eventType': event,
              'author': action == 'report-change' ? 'ama' : 'kofi',
              'eventAmount': writes[action]!['amount'],
              'createdAt': [2026, 9, 11, 14, 5, history.length + 1],
            });
          }
          status = switch (action) {
            'confirm-advance' => 'APPROVED',
            'actual-spend' => 'CHANGE_DUE',
            'report-change' => 'AWAITING_CHANGE_CONFIRMATION',
            'dispute-change' => 'CHANGE_DISPUTED',
            'confirm-change' => 'FULFILLED',
            _ => throw StateError('Unexpected action: $action'),
          };
          data = {'id': 101, 'status': status};
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      Future<void> open(int user) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ExpensesScreen(
                key: ValueKey(user),
                customSchoolId: 'SCH-001',
                accessToken: 'test-token',
                currentUserId: user,
                initialRequisitionId: outsideList ? 93 : null,
                role: 'ADMINISTRATOR',
                financeApi: FinanceApiClient(
                  accessToken: 'test-token',
                  client: client,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (outsideList) return;
        await tester.tap(find.text('Requisitions').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
      }

      await open(8);
      expect(find.text('Record actual spend'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Awaiting receipt confirmation'),
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Close'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await open(7);
      await tester.tap(find.text('Confirm receipt'));
      await tester.pumpAndSettle();
      final receipt = find.byKey(const ValueKey('advance-receipt-confirmed'));
      final received = find.byKey(const ValueKey('advance-received-amount'));
      final confirm = find.widgetWithText(FilledButton, 'Confirm receipt');
      expect(
        find.text(
          'I confirm that I received exactly GH¢700 from Kofi Approver.',
        ),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(received, '700.00');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(receipt);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      await tester.enterText(received, '699');
      await tester.pumpAndSettle();
      expect(receipt, findsNothing);
      expect(confirm, findsNothing);
      expect(find.text('Report discrepancy'), findsOneWidget);
      await tester.enterText(received, '700');
      await tester.pumpAndSettle();
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(receipt);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(writes.remove('confirm-advance'), {'amount': 700});
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record actual spend'));
      await tester.pumpAndSettle();
      expect(find.text('Requested items'), findsOneWidget);
      expect(find.text('Actual amount (GH¢)'), findsNothing);
      expect(find.text('Actual total'), findsOneWidget);
      expect(find.text('GH¢700'), findsWidgets);
      final itemCategory = find.byKey(const ValueKey('purchase-category'));
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(itemCategory)
            .initialValue,
        'Transport',
      );
      await tester.ensureVisible(itemCategory);
      await tester.tap(itemCategory);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Repairs & Maintenance').last);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('actual-spend-change-reason')),
        findsOneWidget,
      );
      await tester.tap(find.text('Record spend'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a reason for the changes.'), findsOneWidget);
      expect(writes, isEmpty);
      await tester.enterText(
        find.byKey(const ValueKey('purchase-price')),
        '340',
      );
      await tester.pumpAndSettle();
      expect(find.text('GH¢680'), findsWidgets);
      expect(find.text('Change to return'), findsOneWidget);
      expect(
        find
            .text('GH¢20 below approval (2.86%). Within the 5% tolerance.')
            .hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.text('Record spend'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a reason for the changes.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('actual-spend-change-reason')),
        'Lower repair price',
      );
      await tester.pumpAndSettle();
      expect(find.text('Enter a reason for the changes.'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('actual-spend-vendor')),
        'Toyota',
      );
      await tester.pumpAndSettle();
      final addReceipts = find.text('Add supplier receipts');
      await tester.ensureVisible(addReceipts);
      await tester.tap(addReceipts);
      await tester.pumpAndSettle();
      expect(find.text('One attachment for all receipts'), findsOneWidget);
      expect(find.text('Supplier'), findsOneWidget);
      expect(find.text('Amount (GH¢)'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('purchase-reference')),
        'A-10',
      );
      await tester.enterText(
        find.byKey(const ValueKey('purchase-receipt-amount')),
        '340',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record spend'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Must match GH¢680'), findsOneWidget);
      expect(writes, isEmpty);
      await tester.ensureVisible(find.text('Add receipt'));
      await tester.tap(find.text('Add receipt'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('purchase-supplier')),
        'Second supplier',
      );
      await tester.enterText(
        find.byKey(const ValueKey('purchase-reference')),
        'B-11',
      );
      await tester.enterText(
        find.byKey(const ValueKey('purchase-receipt-amount')),
        '340',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record spend'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Affirm and record'));
      await tester.pumpAndSettle();
      expect(writes['actual-spend']?['actualAmount'], 680);
      expect(writes['actual-spend']?['vendor'], isNull);
      expect(
        writes['actual-spend']?['purchaseDetails']['items'].single['category'],
        'Repairs & Maintenance',
      );
      expect(writes['actual-spend']?['purchaseDetails']['receipts'], [
        {'vendor': 'Toyota', 'reference': 'A-10', 'amount': 340},
        {'vendor': 'Second supplier', 'reference': 'B-11', 'amount': 340},
      ]);
      expect(
        writes['actual-spend']?['purchaseDetails']['changeReason'],
        'Lower repair price',
      );
      expect(writes['actual-spend'], isNot(contains('changeReturned')));
      expect(writes.keys, ['actual-spend']);
      expect(find.text('Report change returned'), findsOneWidget);
      await tester.tap(find.text('Report change returned'));
      await tester.pumpAndSettle();
      final possession = find.text(
        'I confirm that GH¢20 is now in the possession of Kofi Approver.',
      );
      final report = find.widgetWithText(FilledButton, 'Report return');
      expect(possession, findsOneWidget);
      expect(tester.widget<FilledButton>(report).onPressed, isNull);
      await tester.tap(possession);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(report).onPressed, isNotNull);
      await tester.tap(find.text('Report return'));
      await tester.pumpAndSettle();
      expect(writes.keys, ['actual-spend', 'report-change']);
      expect(writes['report-change'], {
        'amount': 20,
        'disburserUserId': 8,
        'possessionConfirmed': true,
      });
      expect(find.text('Awaiting change confirmation'), findsOneWidget);
      await open(7);
      expect(find.text('Confirm change received'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Close'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await open(8);
      await tester.tap(find.text('Confirm change received'));
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('advance-change-received'));
      expect(tester.widget<TextField>(input).controller?.text ?? '', isEmpty);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(input, '25.00');
      await tester.pumpAndSettle();
      expect(
        find.text('GH¢5 over. The full GH¢20 remains due.'),
        findsOneWidget,
      );
      expect(confirm, findsNothing);
      expect(find.text('Report discrepancy'), findsOneWidget);
      await tester.enterText(input, '15');
      await tester.pumpAndSettle();
      expect(
        find.text('GH¢5 short. The full GH¢20 remains due.'),
        findsOneWidget,
      );
      expect(confirm, findsNothing);
      await tester.tap(find.text('Report discrepancy'));
      await tester.pumpAndSettle();
      expect(writes['dispute-change'], {'amount': 15});
      expect(writes.containsKey('confirm-change'), isFalse);
      expect(find.text('Change discrepancy'), findsOneWidget);
      outsideList = true;
      await open(7);
      expect(find.text('Full amount due'), findsOneWidget);
      expect(find.text('Disburser counted'), findsOneWidget);
      expect(find.text('GH¢15'), findsOneWidget);
      await tester.tap(find.text('Report change returned'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(report).onPressed, isNull);
      await tester.tap(possession);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report return'));
      await tester.pumpAndSettle();
      await open(9);
      expect(input, findsNothing);
      await open(8);
      expect(input, findsOneWidget);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(input, '20.00');
      await tester.pumpAndSettle();
      expect(find.text('Report discrepancy'), findsNothing);
      final statement = find.text(
        'I confirm that I received exactly GH¢20 from Ama Requester and that the money is now in my possession.',
      );
      expect(statement, findsOneWidget);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(statement);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      await tester.enterText(input, '20');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      expect(writes.containsKey('confirm-change'), isFalse);
      await tester.tap(statement);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(writes['confirm-change'], {
        'amount': 20,
        'possessionConfirmed': true,
      });
      outsideList = false;
      await open(7);
      expect(find.text('Change received'), findsOneWidget);
      expect(find.text('Confirm change received'), findsNothing);
      await tester.tap(find.text('More details'));
      await tester.pumpAndSettle();
      expect(find.text('Requester confirmed handover'), findsNWidgets(2));
      expect(find.text('Disburser reported a discrepancy'), findsOneWidget);
      expect(find.text('Disburser confirmed receipt'), findsOneWidget);
      expect(
        find.text('Ama Requester · GH¢20 · 11 Sep 2026 · 2:05:01 pm'),
        findsOneWidget,
      );
      expect(
        find.text('Kofi Approver · GH¢15 · 11 Sep 2026 · 2:05:02 pm'),
        findsOneWidget,
      );
      expect(
        find.text('Ama Requester · GH¢20 · 11 Sep 2026 · 2:05:03 pm'),
        findsOneWidget,
      );
      expect(
        find.text('Kofi Approver · GH¢20 · 11 Sep 2026 · 2:05:04 pm'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pocket transfer requires a concise final confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var transferCalls = 0;
    Map<String, dynamic>? transferBody;
    final client = MockClient((request) async {
      dynamic data;
      if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/finance/overview')) {
        data = {
          'cycle': {
            'id': 12,
            'status': 'ACTIVE',
            'floatApprovedAmount': 2000,
            'floatCeiling': 2000,
          },
          'pockets': {'cash': 400, 'momo': 1500},
        };
      } else if (request.method == 'POST' &&
          request.url.path.endsWith('/finance/pocket-transfers')) {
        transferCalls += 1;
        transferBody = jsonDecode(request.body) as Map<String, dynamic>;
        data = <String, dynamic>{};
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 1,
            role: 'ADMINISTRATOR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Petty Cash'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage float'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transfer between pockets'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '200');
    await tester.enterText(fields.at(1), 'Agent withdrawal 001');
    await tester.enterText(fields.at(2), '10');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Record transfer'));
    await tester.tap(find.text('Record transfer'));
    await tester.pumpAndSettle();

    expect(find.text('Confirm pocket transfer'), findsOneWidget);
    expect(find.text('MoMo to Cash'), findsWidgets);
    expect(find.text('GH¢600'), findsOneWidget);
    expect(find.text('GH¢1290'), findsOneWidget);
    expect(find.text('GH¢1890'), findsWidgets);
    expect(
      find.text(
        'I confirm that this transfer direction and amount are correct.',
      ),
      findsOneWidget,
    );
    expect(transferCalls, 0);

    await tester.tap(find.text('Confirm transfer'));
    await tester.pumpAndSettle();
    expect(transferCalls, 1);
    expect(transferBody?['sourcePocket'], 'MOMO');
    expect(transferBody?['destinationPocket'], 'CASH');
    expect(transferBody?['amount'], 200);
    expect(transferBody?['feeAmount'], 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'variance review offers two outcomes and retains the audit note',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Map<String, dynamic>? reviewBody;
      final reviewHistory = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        dynamic data;
        if (request.url.path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (request.url.path.endsWith('/finance/overview')) {
          data = {
            'cycle': {'id': 12, 'status': 'ACTIVE'},
            'pockets': {'cash': 700, 'momo': 100},
          };
        } else if (request.url.path.endsWith('/finance/transactions')) {
          data = [
            {
              'id': 501,
              'transactionCode': 'EXP-VARIANCE-1',
              'transactionType': 'EXPENSE',
              'description': 'Repair classroom door',
              'category': 'Repairs & Maintenance',
              'vendor': 'School carpenter',
              'approvedAmount': 400,
              'actualAmount': 500,
              'sourcePocket': 'CASH',
              'paymentChannel': 'CASH',
              'status': 'TRANSACTION_PENDING_VARIANCE_REVIEW',
              'transactionDate': '2026-09-10',
            },
          ];
        } else if (request.method == 'POST' &&
            request.url.path.endsWith(
              '/finance/transactions/501/resolve-variance',
            )) {
          reviewBody = jsonDecode(request.body) as Map<String, dynamic>;
          reviewHistory.add({
            'eventType': 'VARIANCE_ACCEPTED',
            'author': 'Eric GoM',
            'note': reviewBody?['note'],
            'eventAmount': 100,
            'createdAt': '2026-09-10T13:00:00',
          });
          data = <String, dynamic>{};
        } else if (request.url.path.endsWith('/finance/notes')) {
          data = reviewHistory;
        } else if (request.url.path.endsWith('/finance/top-up-actors')) {
          data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
        } else {
          data = <dynamic>[];
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 1,
              role: 'ADMINISTRATOR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approvals'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review variance'));
      await tester.pumpAndSettle();
      expect(find.text('Accept variance'), findsOneWidget);
      expect(find.text('Escalate to follow-up'), findsOneWidget);
      expect(find.text('Request correction'), findsNothing);
      await tester.ensureVisible(find.text('Save review'));
      await tester.tap(find.text('Save review'));
      await tester.pumpAndSettle();
      expect(
        find.text('Add a review note to keep the decision auditable.'),
        findsOneWidget,
      );
      expect(reviewBody, isNull);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Review note *'),
        'The final supplier amount is valid.',
      );
      await tester.ensureVisible(find.text('Save review'));
      await tester.tap(find.text('Save review'));
      await tester.pumpAndSettle();

      expect(reviewBody?['outcome'], 'ACCEPT');
      expect(reviewBody?['note'], 'The final supplier amount is valid.');
      expect(find.text('Review variance'), findsOneWidget);

      await tester.ensureVisible(find.text('Review variance'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review variance'));
      await tester.pumpAndSettle();
      expect(find.text('PREVIOUS REVIEW ACTIVITY'), findsOneWidget);
      expect(find.text('Variance accepted'), findsOneWidget);
      expect(
        find.textContaining('The final supplier amount is valid.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'petty cash leads with spendable funds and keeps audited controls available',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var overviewLoads = 0;
      final client = MockClient((request) async {
        dynamic data;
        if (request.url.path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (request.url.path.endsWith('/finance/overview')) {
          overviewLoads++;
          data = {
            'cycle': {
              'id': 12,
              'status': 'ACTIVE',
              'floatApprovedAmount': 1000,
              'floatCeiling': 300,
              'floatThreshold': 250,
              'varianceTolerancePercent': 5,
              'requisitionExpiryDays': 7,
              'autoApprovePettyCash': true,
              'autoApprovalLimit': 100,
              'captureTransactionFees': true,
              'selfDisburse': false,
            },
            'pockets': {'cash': 620, 'momo': 100},
            'availablePockets': {
              'cash': overviewLoads == 1 ? 500 : 450,
              'momo': 100,
            },
            'reservedPockets': {'cash': 120, 'momo': 0},
          };
        } else if (request.url.path.endsWith('/finance/notes')) {
          data = [
            {
              'eventType': 'SETTINGS_UPDATED',
              'author': 'Eric GoM',
              'note': 'Automatic approval enabled up to GH₵ 100.00.',
              'createdAt': '2026-09-10T10:00:00',
            },
          ];
        } else if (request.url.path.endsWith('/finance/top-up-actors')) {
          data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
        } else {
          data = <dynamic>[];
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 1,
              role: 'ADMINISTRATOR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Petty Cash'));
      await tester.pumpAndSettle();

      expect(find.text('Available to spend'), findsOneWidget);
      expect(find.text('GH¢600'), findsOneWidget);
      expect(find.text('Cash balance GH¢620'), findsOneWidget);
      expect(find.text('MoMo balance GH¢100'), findsOneWidget);
      expect(find.text('Reserved GH¢120'), findsOneWidget);
      expect(find.text('New requisition'), findsOneWidget);
      expect(find.text('Petty cash controls'), findsNothing);
      expect(find.text('Request reconciliation'), findsNothing);
      expect(find.text('Request top-up'), findsNothing);
      expect(find.byType(Card), findsOneWidget);

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.text('Available to spend'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final refresh = find.byKey(const ValueKey('refresh-finance-page'));
      expect(refresh.hitTestable(), findsOneWidget);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(overviewLoads, 2);
      expect(find.text('Available to spend'), findsOneWidget);
      expect(find.text('GH¢550'), findsOneWidget);
      await tester.ensureVisible(find.text('Manage float'));
      await tester.tap(find.text('Manage float'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Float details'));
      await tester.pumpAndSettle();
      expect(find.text('Up to GH¢100'), findsOneWidget);
      expect(find.text('GH¢1000'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pumpAndSettle();

      tester.view.physicalSize = const Size(1600, 1000);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Top-up history'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Refresh top-up history'));
      await tester.pumpAndSettle();
      expect(find.text('Back to petty cash'), findsOneWidget);
      await tester.tap(find.text('Back to petty cash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pocket transfer history'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Refresh pocket transfers'));
      await tester.pumpAndSettle();
      expect(find.text('Back to petty cash'), findsOneWidget);
      await tester.tap(find.text('Back to petty cash'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('New requisition'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('requisition-petty-cash-pocket')),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Manage float'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(
        find.text('Single petty-cash expense limit (GH¢)'),
        findsOneWidget,
      );
      expect(find.text('Automatically approve small requests'), findsOneWidget);

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Settings updated'), findsOneWidget);
      expect(find.textContaining('Automatic approval enabled'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reconciliation request searches and selects eligible staff', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? submittedBody;
    final client = MockClient((request) async {
      dynamic data;
      if (request.method == 'POST' &&
          request.url.path.endsWith('/finance/reconciliations')) {
        submittedBody = jsonDecode(request.body) as Map<String, dynamic>;
        data = {'id': 91};
      } else if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/finance/overview')) {
        data = {
          'cycle': {
            'id': 12,
            'status': 'ACTIVE',
            'floatApprovedAmount': 1000,
            'floatCeiling': 300,
          },
          'pockets': {'cash': 600, 'momo': 200},
        };
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {
          'approvers': [
            {
              'id': 7,
              'name': 'Kofi Nketia',
              'username': 'kofi.nketia',
              'role': 'ADMINISTRATOR',
            },
          ],
          'disbursers': [
            {
              'id': 11,
              'name': 'Yaw Asante',
              'username': 'yaw.asante',
              'role': 'HEAD_TEACHER',
            },
          ],
        };
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 7,
            recordedBy: 'Kofi Nketia',
            role: 'ADMINISTRATOR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Petty Cash'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reconciliations'));
    await tester.pumpAndSettle();
    expect(find.text('Request reconciliation'), findsOneWidget);
    await tester.tap(find.text('Request reconciliation'));
    await tester.pumpAndSettle();

    final staffSearch = find.byKey(
      const ValueKey('reconciliation-assignee-search'),
    );
    expect(staffSearch, findsOneWidget);
    expect(find.text('Bursar / Accounts officer'), findsNothing);
    await tester.tap(staffSearch);
    await tester.pumpAndSettle();
    final searchInput = find.descendant(
      of: staffSearch,
      matching: find.byType(TextField),
    );
    await tester.enterText(searchInput, 'Yaw');
    await tester.pumpAndSettle();
    expect(find.text('Yaw Asante · Head teacher · yaw.asante'), findsOneWidget);
    expect(find.textContaining('Kofi Nketia'), findsNothing);
    await tester.tap(find.text('Yaw Asante · Head teacher · yaw.asante'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Send request'));
    await tester.pumpAndSettle();

    expect(submittedBody, isNotNull);
    expect(submittedBody!['assignedToUserId'], 11);
    expect(submittedBody!['assignedTo'], 'Yaw Asante');
    expect(submittedBody!['reason'], 'Weekly petty cash close');
    expect(find.text('Request reconciliation'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'other reconciliation issue creates a follow-up without adjusting balances',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var followUpCalls = 0;
      var resolutionCalls = 0;
      Map<String, dynamic>? followUpBody;
      final client = MockClient((request) async {
        dynamic data;
        if (request.url.path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (request.url.path.endsWith('/finance/overview')) {
          data = {
            'cycle': {
              'id': 12,
              'status': 'ACTIVE',
              'floatApprovedAmount': 1000,
              'floatCeiling': 300,
            },
            'pockets': {'cash': 450, 'momo': 100},
          };
        } else if (request.url.path.endsWith('/finance/reconciliations')) {
          data = {
            'content': [
              {
                'id': 51,
                'reconciliationCode': 'REC-OTHER-51',
                'requestedAt': '2026-09-14T09:00:00',
                'requestedBy': 'Adjoa Mensah',
                'assignedTo': 'Administrator / Accounts',
                'reason': 'Routine cash count',
                'status': 'RECON_VARIANCE_OPEN',
                'expectedCash': 500,
                'expectedMomo': 100,
                'actualCash': 450,
                'actualMomo': 100,
                'confirmedAt': '2026-09-14T10:00:00',
              },
            ],
          };
        } else if (request.method == 'POST' &&
            request.url.path.endsWith('/finance/follow-ups')) {
          followUpCalls += 1;
          followUpBody = jsonDecode(request.body) as Map<String, dynamic>;
          data = {'id': 61, 'followUpCode': 'FUP-OTHER-61'};
        } else if (request.method == 'POST' &&
            request.url.path.contains('/finance/reconciliations/51/')) {
          resolutionCalls += 1;
          data = <String, dynamic>{};
        } else if (request.url.path.endsWith('/finance/top-up-actors')) {
          data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
        } else {
          data = <dynamic>[];
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 1,
              role: 'ADMINISTRATOR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Petty Cash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reconciliations').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('REC-OTHER-51'));
      await tester.tap(find.text('REC-OTHER-51'));
      await tester.pumpAndSettle();
      expect(find.text('Close variance').hitTestable(), findsOneWidget);
      expect(find.text('Short GH¢50'), findsOneWidget);
      expect(find.text('Timeline'), findsNothing);
      expect(find.text('More details'), findsOneWidget);
      await tester.tap(find.text('Close variance'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Staff recovery'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other financial issue').last);
      await tester.pumpAndSettle();

      expect(find.text('Issue description'), findsOneWidget);
      expect(find.textContaining('leaves the variance open'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Create follow-up'));
      await tester.pumpAndSettle();
      expect(find.text('Describe the financial issue.'), findsOneWidget);
      expect(followUpCalls, 0);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Issue description'),
        'The source of the difference needs further investigation.',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create follow-up'));
      await tester.pumpAndSettle();

      expect(followUpCalls, 1);
      expect(resolutionCalls, 0);
      expect(followUpBody?['type'], 'OTHER');
      expect(followUpBody?['relatedReference'], 'REC-OTHER-51');
      expect(
        followUpBody?['description'],
        'The source of the difference needs further investigation.',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'requester edits a petty-cash requisition as a draft and resubmits it',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var status = 'PENDING';
      var editStarted = false;
      var draftUpdated = false;
      var resubmitted = false;
      Map<String, dynamic> requisition() => {
        'id': 81,
        'requisitionCode': 'REQ-EDIT-1',
        'description': 'Classroom markers',
        'category': 'Supplies',
        'vendor': 'Stationery shop',
        'requestedBy': 'requester@example.com',
        'requesterUserId': 7,
        'approverName': 'Adjoa Mensah',
        'approverUserId': 99,
        'requestedAmount': 120,
        'requestedAt': '2026-09-10T09:00:00',
        'expiresAt': status == 'DRAFT' ? null : '2026-09-17T09:00:00',
        'status': status,
        'fundingSource': 'PETTY_CASH',
        'reason': 'Markers are needed for lessons.',
        'notes': 'Markers are needed for lessons.',
        'emergency': false,
      };

      final client = MockClient((request) async {
        dynamic data;
        if (request.url.path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (request.url.path.endsWith('/finance/overview')) {
          data = {
            'cycle': {
              'status': 'ACTIVE',
              'floatApprovedAmount': 1000,
              'floatCeiling': 300,
              'floatThreshold': 250,
              'requisitionExpiryDays': 7,
              'autoApprovePettyCash': false,
            },
            'pockets': {'cash': 500, 'momo': 100},
          };
        } else if (request.url.path.endsWith('/finance/top-up-actors')) {
          data = {
            'approvers': [
              {
                'id': 99,
                'name': 'Adjoa Mensah',
                'username': 'adjoa@example.com',
                'role': 'HEAD_TEACHER',
              },
            ],
            'disbursers': <dynamic>[],
          };
        } else if (request.method == 'GET' &&
            request.url.path.endsWith('/finance/requisitions')) {
          data = {
            'content': [requisition()],
          };
        } else if (request.method == 'POST' &&
            request.url.path.endsWith('/finance/requisitions/81/edit')) {
          editStarted = true;
          status = 'DRAFT';
          data = requisition();
        } else if (request.method == 'PUT' &&
            request.url.path.endsWith('/finance/requisitions/81')) {
          draftUpdated = true;
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          expect(payload['fundingSource'], 'SCHOOL_FUNDS');
          expect(payload['advanceToRequester'], isTrue);
          expect(payload['requestedAmount'], 120);
          expect(payload['description'], 'Classroom markers');
          data = requisition();
        } else if (request.method == 'POST' &&
            request.url.path.endsWith('/finance/requisitions/81/submit')) {
          resubmitted = true;
          status = 'PENDING';
          data = requisition();
        } else {
          data = <dynamic>[];
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 7,
              role: 'BURSAR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Requisitions'));
      await tester.pumpAndSettle();
      expect(find.text('Classroom markers'), findsOneWidget);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Edit requisition').hitTestable(), findsOneWidget);
      expect(find.text('Cancel requisition'), findsNothing);
      await tester.tap(find.text('More details'));
      await tester.pumpAndSettle();
      expect(find.text('Edit requisition'), findsOneWidget);
      expect(find.text('Cancel requisition'), findsOneWidget);
      await tester.ensureVisible(find.text('Edit requisition'));
      await tester.tap(find.text('Edit requisition'));
      await tester.pumpAndSettle();

      expect(editStarted, isTrue);
      expect(find.text('Edit requisition'), findsOneWidget);
      expect(
        find.text(
          'REQ-EDIT-1 is now a draft. Save and resubmit it for approval.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('purchase-item-name')),
            )
            .initialValue,
        'Classroom markers',
      );
      expect(find.text('Save and resubmit'), findsOneWidget);

      await tester.tap(find.text('School funds').last);
      await tester.pumpAndSettle();
      expect(find.text('Select approver'), findsOneWidget);
      expect(
        find.text('You receive the money and pay the supplier'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('requisition-advance-to-requester')),
        findsNothing,
      );

      await tester.ensureVisible(find.text('Save and resubmit'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save and resubmit'));
      await tester.pumpAndSettle();

      expect(draftUpdated, isTrue);
      expect(resubmitted, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'petty cash badges and overdue funds reminder show pending work',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final disbursedAt = DateTime.now()
          .subtract(const Duration(minutes: 25))
          .toIso8601String();
      Map<String, dynamic>? overageClosure;
      var eventLoads = 0;

      final client = MockClient((request) async {
        dynamic data;
        if (request.url.path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (request.url.path.endsWith('/finance/overview')) {
          data = {
            'cycle': {
              'id': 12,
              'status': 'ACTIVE',
              'floatApprovedAmount': 1000,
            },
            'pockets': {'cash': 300, 'momo': 200},
          };
        } else if (request.url.path.endsWith('/finance/requisitions') ||
            request.url.path.endsWith('/finance/transactions')) {
          data = <dynamic>[];
        } else if (request.url.path.endsWith('/finance/reconciliations')) {
          data = [
            {
              'id': 71,
              'reconciliationCode': 'REC-71',
              'status': 'REQUESTED',
              'requestedAt': '2026-09-12T12:00:00',
            },
          ];
        } else if (request.method == 'POST' &&
            request.url.path.endsWith('/finance/follow-ups/81/close')) {
          overageClosure = jsonDecode(request.body) as Map<String, dynamic>;
          data = <String, dynamic>{};
        } else if (request.url.path.endsWith('/finance/follow-ups')) {
          data = [
            {
              'id': 81,
              'followUpCode': 'FUP-81',
              'type': 'FLOAT_OVERAGE',
              'status': 'OPEN',
              'amount': 50,
              'responsibleParty': 'Administrator / Accounts',
              'description': 'Move the excess out of petty cash.',
              'createdAt': '2026-09-12T12:00:00',
            },
          ];
        } else if (request.url.path.endsWith('/finance/top-ups/91/events')) {
          eventLoads++;
          data = <dynamic>[];
        } else if (request.url.path.endsWith('/finance/top-ups')) {
          data = [
            {
              'id': 91,
              'transactionCode': 'TOP-91',
              'status': 'TOP_UP_DISBURSED',
              'requestedAmount': 500,
              'approvedAmount': 500,
              'cashAmount': 300,
              'momoAmount': 200,
              'requesterUserId': 1,
              'requesterName': 'Eric GoM',
              'disbursedAt': disbursedAt,
              'createdAt': '2026-09-12T11:00:00',
            },
          ];
        } else if (request.url.path.endsWith('/finance/top-up-actors')) {
          data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
        } else {
          data = <dynamic>[];
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 1,
              role: 'ADMINISTRATOR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('overdue-funds-confirmation-banner')),
        findsOneWidget,
      );
      expect(find.text('Funds-received confirmation overdue'), findsOneWidget);
      expect(find.textContaining('Late by 10 minutes.'), findsOneWidget);
      final pettyCashBadge = find.byKey(
        const ValueKey('expense-tab-badge-Petty Cash'),
      );
      expect(
        find.descendant(of: pettyCashBadge, matching: find.text('2')),
        findsOneWidget,
      );
      expect(
        tester.widget<Tooltip>(pettyCashBadge).message,
        '1 top-up request pending, 1 reconciliation pending',
      );
      final followUpBadge = find.byKey(
        const ValueKey('expense-tab-badge-Financial follow-ups'),
      );
      expect(
        tester.widget<Tooltip>(followUpBadge).message,
        '1 financial follow-up pending',
      );
      expect(
        find.descendant(of: followUpBadge, matching: find.text('1')),
        findsOneWidget,
      );

      await tester.tap(find.text('Petty Cash'));
      await tester.pumpAndSettle();
      expect(find.text('Financial follow-ups'), findsOneWidget);
      for (final entry in const {
        'Float & expenses': '1',
        'Reconciliations': '1',
      }.entries) {
        final badge = find.byKey(ValueKey('expense-tab-badge-${entry.key}'));
        expect(
          find.descendant(of: badge, matching: find.text(entry.value)),
          findsOneWidget,
        );
      }
      expect(
        tester
            .widget<Tooltip>(
              find.byKey(const ValueKey('expense-tab-badge-Float & expenses')),
            )
            .message,
        '1 top-up request pending',
      );
      expect(find.text('Top-up history · 1 request pending'), findsOneWidget);

      await tester.tap(find.text('Top-up history · 1 request pending'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('TOP-91').last);
      await tester.tap(find.text('TOP-91').last);
      await tester.pumpAndSettle();
      final loadsBeforeRefresh = eventLoads;
      await tester.tap(find.byTooltip('Refresh top-up'));
      await tester.pumpAndSettle();
      expect(eventLoads, loadsBeforeRefresh + 1);
      expect(find.text('Top-up TOP-91'), findsOneWidget);
      expect(find.text('Confirm received').hitTestable(), findsOneWidget);
      expect(find.text('More details'), findsOneWidget);
      expect(find.text('Requested on'), findsNothing);
      await tester.tap(find.text('More details'));
      await tester.pumpAndSettle();
      expect(find.text('Requested on'), findsOneWidget);
      await tester.tap(find.text('Back to top-up history'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back to petty cash'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Financial follow-ups'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Refresh Financial follow-ups'), findsOneWidget);
      expect(find.text('Record follow-up'), findsNothing);
      final followUpRow = find.byKey(const ValueKey('follow-up-FUP-81'));
      await tester.ensureVisible(followUpRow);
      tester
          .widget<InkWell>(
            find.descendant(of: followUpRow, matching: find.byType(InkWell)),
          )
          .onTap!();
      await tester.pumpAndSettle();
      final close = find.text('Close follow-up');
      expect(close.hitTestable(), findsOneWidget);
      expect(
        tester.getTopLeft(close).dy,
        lessThan(tester.getTopLeft(find.text('More details')).dy),
      );
      expect(find.text('Opened'), findsNothing);
      await tester.pumpAndSettle();
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Close follow-up'),
          )
          .onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('Close FUP-81'), findsOneWidget);
      expect(find.text('RETURN TO SCHOOL FUNDS'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('overage-cash-returned')),
        '30',
      );
      await tester.enterText(
        find.byKey(const ValueKey('overage-momo-returned')),
        '20',
      );
      await tester.enterText(
        find.byKey(const ValueKey('overage-return-reference')),
        'BANK-SLIP-204',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Resolution note'),
        'Excess returned to the school account and verified.',
      );
      expect(find.text('Amount ready to return'), findsOneWidget);
      await tester.ensureVisible(find.text('Record return & close'));
      await tester.tap(find.text('Record return & close'));
      await tester.pumpAndSettle();
      expect(overageClosure, isNotNull);
      expect(overageClosure!['cashAmount'], 30);
      expect(overageClosure!['momoAmount'], 20);
      expect(overageClosure!['reference'], 'BANK-SLIP-204');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('financial follow-up links to the related expense details', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final followUpNotes = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      dynamic data;
      if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/finance/overview')) {
        data = {
          'cycle': {'status': 'ACTIVE', 'floatApprovedAmount': 1000},
          'pockets': {'cash': 700, 'momo': 100},
        };
      } else if (request.url.path.endsWith('/finance/requisitions')) {
        data = [
          {
            'id': 92,
            'description': 'Mathematics textbooks',
            'requisitionCode': 'REQ-92',
            'fundingSource': 'SCHOOL_FUNDS',
            'requestedAmount': 4000,
            'approvedAmount': 4000,
            'status': 'FULFILLED',
            'purchaseDetails': {
              'items': [
                {'name': 'Textbooks', 'quantity': 4, 'unitPrice': 1000},
              ],
            },
          },
        ];
      } else if (request.url.path.endsWith('/finance/transactions')) {
        data = [
          {
            'id': 501,
            'transactionCode': 'EXP-2026-13FCB119',
            'requisitionId': 92,
            'purchaseDetails': {
              'items': [
                {'name': 'Textbooks', 'quantity': 3, 'unitPrice': 1000},
              ],
              'changeReason': 'Only three in stock.',
            },
            'transactionType': 'EXPENSE',
            'description': 'Mathematics textbooks',
            'category': 'Supplies',
            'actualAmount': 3000,
            'paymentChannel': 'SCHOOL_CASH',
            'status': 'COMPLETED',
            'transactionDate': '2026-09-10',
          },
        ];
      } else if (request.url.path.endsWith('/finance/follow-ups')) {
        data = [
          {
            'id': 601,
            'followUpCode': 'FUP-2026-541787E9',
            'type': 'EXPENSE_VARIANCE',
            'transactionId': 501,
            'responsibleParty': 'Administrator / Accounts',
            'amount': 3000,
            'createdAt': '2026-09-10',
            'dueDate': '2026-09-17',
            'description': 'More information is needed for this variance.',
            'status': 'OPEN',
          },
          {
            'id': 602,
            'followUpCode': 'FUP-602',
            'type': 'OTHER',
            'reconciliationId': 32,
            'responsibleParty': 'Julis Attaka',
            'amount': 200,
            'createdAt': '2026-12-24',
            'dueDate': '2026-12-31',
            'description': 'Review of the petty cash variance.',
            'status': 'CLOSED',
            'resolutionNotes': 'The cash count was verified.',
            'closedBy': 'Ben Benasco',
            'closedAt': '2026-12-25',
          },
          {
            'id': 603,
            'followUpCode': 'FUP-603',
            'type': 'EXPENSE_VARIANCE',
            'transactionId': 490,
            'fundingSource': 'PETTY_CASH',
            'status': 'OPEN',
          },
          {
            'id': 604,
            'followUpCode': 'FUP-604',
            'type': 'OTHER',
            'status': 'OPEN',
          },
        ];
      } else if (request.method == 'POST' &&
          request.url.path.endsWith('/finance/follow-ups/601/notes')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        followUpNotes.add({
          'author': 'Eric GoM',
          'note': body['note'],
          'createdAt': '2026-09-10T12:00:00',
        });
        data = <String, dynamic>{};
      } else if (request.url.path.endsWith('/finance/notes')) {
        data = request.url.queryParameters['parentType'] == 'FOLLOW_UP'
            ? followUpNotes
            : [
                {
                  'eventType': 'VARIANCE_CORRECTION_REQUESTED',
                  'author': 'Eric GoM',
                  'note': 'Corrected receipt requested.',
                  'createdAt': '2026-09-10T11:00:00',
                },
              ];
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 1,
            role: 'ADMINISTRATOR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Financial follow-ups'));
    await tester.pumpAndSettle();
    expect(find.text('Follow-up register'), findsOneWidget);
    final followUpRow = find.byKey(
      const ValueKey('follow-up-FUP-2026-541787E9'),
    );
    final reconciliation = find.byKey(const ValueKey('follow-up-FUP-602'));
    final priorTerm = find.byKey(const ValueKey('follow-up-FUP-603'));
    final unknown = find.byKey(const ValueKey('follow-up-FUP-604'));
    Future<void> filter(String field, String value) async {
      final dropdown = find.byKey(ValueKey('follow-up-$field'));
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(value).last);
      await tester.pumpAndSettle();
    }

    await filter('funding', 'School funds');
    expect(followUpRow, findsOneWidget);
    expect(reconciliation, findsNothing);
    expect(priorTerm, findsNothing);
    expect(unknown, findsNothing);
    await filter('funding', 'Petty cash');
    expect(followUpRow, findsNothing);
    expect(reconciliation, findsOneWidget);
    expect(priorTerm, findsOneWidget);
    await filter('status', 'Closed');
    expect(priorTerm, findsNothing);
    expect(reconciliation, findsOneWidget);
    await filter('status', 'All statuses');
    await filter('funding', 'Unconfirmed');
    expect(unknown, findsOneWidget);
    expect(reconciliation, findsNothing);
    await filter('funding', 'All sources');
    expect(priorTerm, findsOneWidget);
    expect(followUpRow, findsOneWidget);
    await tester.ensureVisible(followUpRow);
    final rowTapTarget = find.descendant(
      of: followUpRow,
      matching: find.byType(InkWell),
    );
    tester.widget<InkWell>(rowTapTarget).onTap!();
    await tester.pumpAndSettle();

    expect(find.text('More details'), findsOneWidget);
    expect(find.text('Opened'), findsNothing);
    expect(find.text('Note or evidence reference'), findsNothing);
    await tester.tap(find.text('More details'));
    await tester.pumpAndSettle();
    expect(find.text('Opened'), findsOneWidget);
    expect(find.text('Related expense · EXP-2026-13FCB119'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Note or evidence reference'),
      'Supplier invoice requested from the bursar.',
    );
    await tester.ensureVisible(find.text('Save update'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save update'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Supplier invoice requested from the bursar.'),
      findsOneWidget,
    );
    expect(find.text('FUP-2026-541787E9'), findsWidgets);
    await tester.tap(find.text('Related expense · EXP-2026-13FCB119'));
    await tester.pumpAndSettle();

    expect(find.text('Mathematics textbooks'), findsOneWidget);
    final details = find.byType(Dialog);
    expect(
      find.descendant(of: details, matching: find.text('EXP-2026-13FCB119')),
      findsOneWidget,
    );
    await tester.tap(find.text('Purchase details'));
    await tester.pumpAndSettle();
    final requested = find.text('Requested items');
    final actual = find.text('Actual items');
    expect(tester.widget<Text>(requested).style?.fontWeight, FontWeight.w800);
    expect(tester.widget<Text>(actual).style?.fontWeight, FontWeight.w800);
    expect(
      tester.getTopLeft(requested).dy,
      lessThan(tester.getTopLeft(actual).dy),
    );
    expect(find.text('4 × GH¢1000'), findsOneWidget);
    expect(find.text('3 × GH¢1000'), findsOneWidget);
    expect(find.text('Only three in stock.'), findsOneWidget);
    await tester.tap(find.text('Purchase details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notes and review'));
    await tester.pumpAndSettle();
    expect(find.text('Correction requested'), findsOneWidget);
    expect(find.textContaining('Corrected receipt requested.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    final closed = find.byKey(const ValueKey('follow-up-FUP-602'));
    await tester.ensureVisible(closed);
    await tester.tap(closed);
    await tester.pumpAndSettle();
    final dialog = find.byType(Dialog);
    Finder inside(String text) =>
        find.descendant(of: dialog, matching: find.text(text));
    expect(inside('FUP-602 · Closed'), findsOneWidget);
    expect(inside('GH¢200'), findsOneWidget);
    expect(inside('Julis Attaka'), findsOneWidget);
    expect(inside('The cash count was verified.'), findsOneWidget);
    expect(inside('Due date'), findsNothing);
    expect(inside('Review of the petty cash variance.'), findsNothing);
    expect(inside('Save update'), findsNothing);
    expect(inside('Close follow-up'), findsNothing);
    await tester.tap(inside('More details'));
    await tester.pumpAndSettle();
    expect(inside('Due date'), findsOneWidget);
    expect(inside('Review of the petty cash variance.'), findsOneWidget);
    expect(inside('Ben Benasco · 25 Dec 2026'), findsOneWidget);
    expect(inside('The cash count was verified.'), findsOneWidget);
    await tester.tap(inside('Done'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('ordinary staff see their requisitions and resulting expenses', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requestedPaths = <String>[];

    final client = MockClient((request) async {
      requestedPaths.add(request.url.path);
      dynamic data;
      if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/finance/policy')) {
        data = {
          'status': 'ACTIVE',
          'floatCeiling': 300,
          'requisitionExpiryDays': 7,
          'autoApprovePettyCash': false,
          'pockets': {'cash': 250, 'momo': 50},
        };
      } else if (request.url.path.endsWith('/finance/requisitions')) {
        data = {
          'content': [
            {
              'id': 81,
              'requisitionCode': 'REQ-MINE-1',
              'description': 'Classroom markers',
              'category': 'Supplies',
              'requestedBy': 'staff@example.com',
              'requesterUserId': 7,
              'requestedAmount': 120,
              'requestedAt': '2026-09-10T09:00:00',
              'status': 'PENDING',
              'fundingSource': 'SCHOOL_FUNDS',
              'reason': 'Markers are needed for lessons.',
            },
            {
              'id': 82,
              'requisitionCode': 'REQ-MINE-2',
              'description': 'Approved classroom supplies',
              'category': 'Supplies',
              'vendor': 'Stationery shop',
              'requestedBy': 'staff@example.com',
              'requesterUserId': 7,
              'approverName': 'Head Teacher',
              'approverUserId': 8,
              'requestedAmount': 120,
              'approvedAmount': 120,
              'requestedAt': '2026-09-10T09:00:00',
              'approvedAt': '2026-09-10T10:00:00',
              'status': 'APPROVED',
              'fundingSource': 'PETTY_CASH',
              'reason': 'Supplies are needed for lessons.',
            },
          ],
        };
      } else if (request.url.path.endsWith('/finance/transactions/mine')) {
        data = {
          'content': [
            {
              'id': 91,
              'transactionCode': 'EXP-MINE-1',
              'transactionType': 'EXPENSE',
              'description': 'Markers purchased',
              'category': 'Supplies',
              'vendor': 'Stationery shop',
              'actualAmount': 110,
              'paymentChannel': 'BANK_TRANSFER',
              'status': 'COMPLETED',
              'transactionDate': '2026-09-11',
              'requisitionId': 81,
              'receiptNumber': 'RCT-91',
            },
          ],
        };
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 7,
            role: 'SECRETARY',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    final requisitionScroll = find.byKey(
      const ValueKey('finance-table-horizontal-scroll'),
    );
    expect(requisitionScroll, findsOneWidget);
    expect(tester.getSize(requisitionScroll).width, lessThan(980));
    expect(
      tester
          .getSize(
            find.descendant(
              of: requisitionScroll,
              matching: find.byType(Table),
            ),
          )
          .width,
      greaterThan(900),
    );
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(1600, 1000);
    await tester.pumpAndSettle();

    expect(find.text('Requisitions'), findsWidgets);
    expect(
      find.byKey(const ValueKey('expense-tab-badge-Requisitions')),
      findsOneWidget,
    );
    expect(find.text('Classroom markers'), findsOneWidget);
    expect(find.text('New requisition'), findsWidgets);
    expect(find.text('My Expenses'), findsOneWidget);
    expect(find.text('Financial follow-ups'), findsNothing);
    expect(find.text('Overview'), findsNothing);
    expect(find.text('School Expenses'), findsNothing);
    expect(find.text('Petty Cash'), findsNothing);
    expect(find.text('Approvals'), findsNothing);
    expect(find.text('Reports'), findsNothing);
    expect(find.text('Request reconciliation'), findsNothing);
    expect(
      requestedPaths.any((path) => path.endsWith('/finance/transactions/mine')),
      isTrue,
    );
    expect(
      requestedPaths.any(
        (path) => path == '/api/schools/SCH-001/finance/transactions',
      ),
      isFalse,
    );
    expect(
      requestedPaths.any((path) => path.endsWith('/finance/overview')),
      isFalse,
    );
    await tester.tap(find.text('My Expenses'));
    await tester.pumpAndSettle();
    expect(find.text('Markers purchased'), findsOneWidget);
    expect(find.text('EXP-MINE-1 · Stationery shop'), findsOneWidget);
    expect(find.text('Record refund'), findsNothing);
    expect(find.text('Request reversal'), findsNothing);

    await tester.tap(find.text('Requisitions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Record actual spend'));
    await tester.tap(find.text('Record actual spend'));
    await tester.pumpAndSettle();
    expect(find.text('Float - Cash · GH¢250 available'), findsOneWidget);
    expect(
      find.textContaining('The selected Cash pocket has GH¢250.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'overview matches net spend and opens the selected reconciliation',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var started = false;
      Map<String, dynamic>? confirmation;
      final client = MockClient((request) async {
        dynamic data;
        if (request.url.path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (request.url.path.endsWith('/finance/overview')) {
          data = {
            'cycle': {'id': 12, 'status': 'ACTIVE'},
            'pockets': {'cash': 500, 'momo': 100},
          };
        } else if (request.url.path.endsWith('/finance/transactions')) {
          data = {
            'content': [
              {
                'id': 1,
                'transactionCode': 'EXP-OLD',
                'transactionType': 'EXPENSE',
                'description': 'Older school expense',
                'category': 'Utilities',
                'vendor': 'ECG',
                'actualAmount': 50,
                'paymentChannel': 'BANK_TRANSFER',
                'status': 'COMPLETED',
                'transactionDate': '2026-09-08',
              },
              {
                'id': 2,
                'transactionCode': 'EXP-NEW',
                'transactionType': 'EXPENSE',
                'description': 'Recent MoMo expense',
                'category': 'Supplies',
                'vendor': 'Vendor',
                'actualAmount': 20,
                'sourcePocket': 'MOMO',
                'paymentChannel': 'FLOAT_MOMO',
                'status': 'COMPLETED',
                'transactionDate': '2026-09-10',
              },
              {
                'id': 3,
                'transactionCode': 'REF-3',
                'transactionType': 'EXPENSE_REFUND',
                'parentTransactionId': 2,
                'actualAmount': -5.25,
                'status': 'COMPLETE',
                'transactionDate': '2026-09-11',
              },
              {
                'id': 4,
                'transactionCode': 'EXP-4',
                'transactionType': 'EXPENSE',
                'description': 'Reversed purchase',
                'actualAmount': 5000,
                'paymentChannel': 'SCHOOL_CASH',
                'status': 'COMPLETE',
                'transactionDate': '2026-09-12',
              },
              {
                'id': 5,
                'transactionCode': 'REV-5',
                'transactionType': 'EXPENSE_REVERSAL',
                'parentTransactionId': 4,
                'actualAmount': -5000,
                'status': 'COMPLETE',
                'transactionDate': '2026-09-13',
              },
            ],
          };
        } else if (request.url.path.endsWith('/finance/reconciliations')) {
          data = [
            for (final id in [81, 82, 83, 84])
              {
                'id': id,
                'reconciliationCode': 'REC-$id',
                'assignedTo': 'Custodian $id',
                'reason': 'Weekly petty cash close',
                'assignedToUserId': id == 81 ? 1 : 2,
                'requestedByUserId': 2,
                'status': id == 83
                    ? 'CONFIRMED'
                    : id == 81 && confirmation != null
                    ? 'AWAITING_REVIEW'
                    : id == 84 || (id == 81 && started)
                    ? 'IN_PROGRESS'
                    : 'REQUESTED',
                if (id == 84 || (id == 81 && started)) ...{
                  'expectedCash': 500,
                  'expectedMomo': 0,
                  'actualCash': confirmation?['actualCash'],
                  'actualMomo': confirmation?['actualMomo'],
                },
                'requestedAt': '2026-09-10',
              },
          ];
        } else if (request.url.path.endsWith(
          '/finance/reconciliations/81/start',
        )) {
          started = true;
          data = {};
        } else if (request.url.path.endsWith(
          '/finance/reconciliations/81/confirm',
        )) {
          confirmation = jsonDecode(request.body) as Map<String, dynamic>;
          data = {};
        } else if (request.url.path.endsWith('/finance/top-up-actors')) {
          data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
        } else {
          data = <dynamic>[];
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 1,
              role: 'ADMINISTRATOR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('School Expenses'), findsWidgets);
      expect(find.text('Petty Cash Expenses'), findsOneWidget);
      expect(find.textContaining('Petty cash · MoMo pocket'), findsOneWidget);
      expect(find.textContaining('School funds · Utilities'), findsOneWidget);
      expect(find.text('Net spending this term'), findsOneWidget);
      expect(find.text('GH¢64.75'), findsOneWidget);
      expect(
        find.text('School funds GH¢50 · Petty cash GH¢14.75'),
        findsOneWidget,
      );
      expect(find.text('Net spend'), findsOneWidget);
      expect(find.text('GH¢14.75'), findsOneWidget);
      expect(find.text('GH¢0'), findsOneWidget);
      expect(find.text('GH¢5000'), findsNothing);
      expect(find.text('View reconciliation'), findsNWidgets(2));
      expect(find.text('Reconciliation requested · REC-81'), findsOneWidget);
      expect(find.text('Reconciliation requested · REC-82'), findsNothing);
      expect(find.textContaining('REC-83'), findsNothing);
      expect(
        tester.getTopLeft(find.text('View reconciliation').first).dy,
        lessThan(tester.getTopLeft(find.text('Petty cash balance')).dy),
      );
      await tester.tap(find.text('Reversed purchase'));
      await tester.pumpAndSettle();
      expect(find.text('GH¢5000'), findsOneWidget);
      expect(find.text('Net GH¢0'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View spending policy'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('record verbal authorisation'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Recent MoMo expense')).dy,
        lessThan(tester.getTopLeft(find.text('Older school expense')).dy),
      );
      await tester.tap(find.text('View reconciliation').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Refresh reconciliation'));
      await tester.pumpAndSettle();
      expect(find.text('Reconciliation REC-82'), findsOneWidget);
      expect(find.text('Reconciliation REC-81'), findsNothing);
      expect(
        find.text('Waiting for Custodian 82 to start the count.'),
        findsOneWidget,
      );
      expect(find.text('Start count'), findsNothing);
      expect(find.text('Weekly petty cash close'), findsOneWidget);
      expect(find.text('Timeline'), findsNothing);
      expect(find.text('Not captured'), findsNothing);
      expect(find.text('Awaiting count'), findsNothing);
      expect(find.text('Evidence reference'), findsNothing);
      expect(find.text('Reconciliation register'), findsNothing);
      await tester.tap(find.text('Back to reconciliations'));
      await tester.pumpAndSettle();
      expect(find.text('Reconciliation register'), findsOneWidget);
      await tester.ensureVisible(find.text('REC-84'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('REC-84'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm balances'), findsNothing);
      expect(
        find.text('Waiting for Custodian 84 to confirm the balances.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Back to reconciliations'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View reconciliation'));
      await tester.pumpAndSettle();
      expect(find.text('Reconciliation REC-81'), findsOneWidget);
      await tester.ensureVisible(find.text('Start count'));
      await tester.tap(find.text('Start count'));
      await tester.pumpAndSettle();
      final confirm = find.text('Confirm balances');
      expect(find.text('Confirm reconciliation'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Cash GH¢500 · MoMo GH¢0'),
        ),
        findsOneWidget,
      );
      final cash = find.widgetWithText(TextFormField, 'Physical cash counted');
      final momo = find.widgetWithText(TextFormField, 'MoMo wallet balance');
      final submit = find.text('Record confirmation');
      String input(Finder field) => tester
          .widget<EditableText>(
            find.descendant(of: field, matching: find.byType(EditableText)),
          )
          .controller
          .text;
      expect(input(cash), isEmpty);
      expect(input(momo), isEmpty);
      expect(find.text('Balances match'), findsNothing);
      expect(find.text('Variance to review'), findsNothing);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(confirmation, isNull);
      expect(find.text('Enter the counted amount or 0.'), findsNWidgets(2));
      await tester.enterText(cash, '500');
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(confirmation, isNull);
      expect(find.text('Balances match'), findsNothing);
      await tester.enterText(cash, '490');
      await tester.enterText(momo, '10');
      await tester.pumpAndSettle();
      expect(find.text('Cash and MoMo differ'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Timeline'), findsNothing);
      expect(find.text('Start count'), findsNothing);
      expect(confirm.hitTestable(), findsOneWidget);
      expect(
        tester.getTopLeft(confirm).dy,
        lessThan(tester.getTopLeft(find.text('Expected total')).dy),
      );
      await tester.tap(find.text('More details'));
      await tester.pumpAndSettle();
      expect(find.text('Timeline'), findsOneWidget);
      await tester.tap(find.text('More details'));
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(input(cash), isEmpty);
      expect(input(momo), isEmpty);
      await tester.enterText(cash, '500');
      await tester.enterText(momo, '0');
      await tester.pumpAndSettle();
      expect(find.text('Balances match'), findsOneWidget);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(confirmation?['actualCash'], 500);
      expect(confirmation?['actualMomo'], 0);
      expect(
        find.textContaining('Awaiting administrator confirmation'),
        findsOneWidget,
      );
      expect(find.text('Confirm count'), findsNothing);
      await tester.tap(find.text('Back to reconciliations'));
      await tester.pumpAndSettle();
      expect(find.text('Reconciliation requested · REC-81'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'only the requesting administrator can give the second confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? review;
      final client = MockClient((request) async {
        final path = request.url.path;
        dynamic data = <dynamic>[];
        if (path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (path.endsWith('/finance/overview')) {
          data = {
            'cycle': {'id': 12, 'status': 'ACTIVE'},
            'pockets': {'cash': 500, 'momo': 100},
          };
        } else if (path.endsWith('/finance/reconciliations')) {
          data = [
            {
              'id': 91,
              'reconciliationCode': 'REC-91',
              'requestedBy': 'Ben Benasco',
              'requestedByUserId': 1,
              'assignedTo': 'Julis Attaka',
              'assignedToUserId': 2,
              'status': review == null ? 'AWAITING_REVIEW' : 'VARIANCE_CLOSED',
              'expectedCash': 500,
              'expectedMomo': 100,
              'actualCash': 500,
              'actualMomo': 100,
              'requestedAt': '2026-09-10',
              'confirmedAt': '2026-09-11',
              'confirmedBy': 'Julis Attaka',
              if (review != null) ...{
                'reviewedAt': '2026-09-11',
                'reviewedBy': 'Ben Benasco',
                'closedAt': '2026-09-11',
                'closedBy': 'Ben Benasco',
              },
            },
          ];
        } else if (path.endsWith('/finance/reconciliations/91/review')) {
          review = jsonDecode(request.body) as Map<String, dynamic>;
          data = {'status': 'VARIANCE_CLOSED'};
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      Future<void> open(int user) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ExpensesScreen(
                key: ValueKey(user),
                customSchoolId: 'SCH-001',
                accessToken: 'test-token',
                currentUserId: user,
                role: 'ADMINISTRATOR',
                financeApi: FinanceApiClient(
                  accessToken: 'test-token',
                  client: client,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open(3);
      expect(find.text('Confirm count · REC-91 · Julis Attaka'), findsNothing);
      await tester.tap(find.text('Petty Cash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reconciliations'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('REC-91'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('REC-91'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm count'), findsNothing);
      await open(1);
      expect(
        find.text('Confirm count · REC-91 · Julis Attaka'),
        findsOneWidget,
      );
      await tester.tap(find.text('View reconciliation'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm count').hitTestable(), findsOneWidget);
      expect(find.text('Matched'), findsOneWidget);
      await tester.tap(find.text('Confirm count'));
      await tester.pumpAndSettle();
      expect(
        find.text('I confirm that I verified these amounts with Julis Attaka.'),
        findsOneWidget,
      );
      expect(review, isNull);
      await tester.tap(find.text('Confirm together'));
      await tester.pumpAndSettle();
      expect(review, {'actualCash': 500, 'actualMomo': 100});
      expect(find.text('Confirm count'), findsNothing);
      expect(find.text('Closed · Julis Attaka'), findsOneWidget);
      expect(find.text('Reconciliation closed'), findsOneWidget);
      expect(find.text('Close reconciliation'), findsNothing);
      await tester.tap(find.text('More details'));
      await tester.pumpAndSettle();
      expect(find.text('Custodian confirmed'), findsOneWidget);
      expect(find.text('Administrator confirmed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Shop refunds keeps the finance header and tabs in place', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = MockClient((request) async {
      final path = request.url.path;
      final Object data;
      if (path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (path.endsWith('/finance/overview')) {
        data = {
          'cycle': {'id': 12, 'status': 'ACTIVE'},
        };
      } else if (path.endsWith('/finance/shop-refunds')) {
        data = [
          {
            'id': 7,
            'receiptReference': 'SHOP-7',
            'status': 'REFUND_PENDING',
            'refundAmount': 42,
          },
        ];
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            role: 'BURSAR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final header = find.text('Expenses & Petty Cash');
    final requisitions = find.text('Requisitions').first;
    await tester.tap(requisitions);
    await tester.pumpAndSettle();
    final headerPosition = tester.getTopLeft(header);
    final tabsPosition = tester.getTopLeft(requisitions);

    await tester.tap(find.text('Shop refunds'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('refresh-finance-page')), findsNothing);
    await tester.tap(find.byTooltip('Refresh shop refunds'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(header), headerPosition);
    expect(tester.getTopLeft(requisitions), tabsPosition);
    expect(find.text('Back to Expenses & Petty Cash'), findsNothing);
    expect(find.text('Awaiting payment'), findsOneWidget);
    expect(find.text('Paid refunds'), findsOneWidget);
    expect(find.text('SHOP-7'), findsOneWidget);

    await tester.tap(requisitions);
    await tester.pumpAndSettle();
    expect(find.text('Awaiting payment'), findsNothing);
    expect(tester.getTopLeft(header), headerPosition);
    expect(tester.takeException(), isNull);
  });

  testWidgets('expense registers are sortable and paginated', (tester) async {
    tester.view.physicalSize = const Size(1800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final transactions = List.generate(10, (index) {
      final number = index + 1;
      return {
        'id': number,
        'transactionCode': 'EXP-$number',
        'transactionType': 'EXPENSE',
        'description': 'Petty expense $number',
        'category': 'Supplies',
        'vendor': 'Vendor $number',
        'actualAmount': number * 10,
        'sourcePocket': 'CASH',
        'paymentChannel': 'FLOAT_CASH',
        'status': 'COMPLETED',
        'transactionDate': '2026-09-${number.toString().padLeft(2, '0')}',
      };
    });
    final schoolExpenses = List.generate(10, (index) {
      final number = index + 1;
      return {
        'id': 100 + number,
        'transactionCode': 'SCHOOL-$number',
        'transactionType': 'EXPENSE',
        'description': 'School purchase $number',
        'vendor': 'School vendor $number',
        'actualAmount': number * 100,
        'paymentChannel': 'BANK_TRANSFER',
        'status': number == 10 ? 'REVERSED' : 'COMPLETED',
        'transactionDate': '2026-09-${number.toString().padLeft(2, '0')}',
      };
    });
    final client = MockClient((request) async {
      dynamic data;
      if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/finance/overview')) {
        data = {
          'cycle': {'id': 12, 'status': 'ACTIVE', 'floatApprovedAmount': 1000},
          'pockets': {'cash': 500, 'momo': 100},
        };
      } else if (request.url.path.endsWith('/finance/transactions')) {
        final page = request.url.queryParameters['page'];
        data = {
          'totalPages': 2,
          'content': page == '0'
              ? [...transactions, ...schoolExpenses.take(8)]
              : [
                  ...schoolExpenses.skip(8),
                  {
                    'id': 111,
                    'transactionType': 'EXPENSE_REFUND',
                    'parentTransactionId': 109,
                    'actualAmount': 50,
                  },
                ],
        };
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 1,
            role: 'ADMINISTRATOR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Petty Cash'));
    await tester.pumpAndSettle();

    expect(find.text('Showing 1-8 of 10'), findsOneWidget);
    expect(find.text('Petty expense 10'), findsOneWidget);
    expect(find.text('Petty expense 1'), findsNothing);

    final next = find.byKey(const ValueKey('petty-cash-expenses-next'));
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Showing 9-10 of 10'), findsOneWidget);
    expect(find.text('Petty expense 1'), findsOneWidget);

    final amountSort = find.byKey(const ValueKey('expense-sort-amount'));
    await tester.ensureVisible(amountSort);
    await tester.tap(amountSort);
    await tester.pumpAndSettle();
    expect(find.text('Showing 1-8 of 10'), findsOneWidget);
    expect(find.text('Petty expense 1'), findsOneWidget);
    expect(find.text('Petty expense 10'), findsNothing);

    await tester.tap(amountSort);
    await tester.pumpAndSettle();
    expect(find.text('Petty expense 10'), findsOneWidget);

    await tester.ensureVisible(find.text('School Expenses'));
    await tester.tap(find.text('School Expenses'));
    await tester.pumpAndSettle();
    final totalCard = find.byKey(const ValueKey('school-expense-total'));
    Finder total(String text) =>
        find.descendant(of: totalCard, matching: find.text(text));
    expect(total('Total school expenses'), findsOneWidget);
    expect(total('GH¢4450'), findsOneWidget);
    expect(total('Net spend · 10 expenses'), findsOneWidget);
    expect(find.text('Showing 1-8 of 10'), findsOneWidget);

    final schoolNext = find.byKey(const ValueKey('school-expenses-next'));
    await tester.ensureVisible(schoolNext);
    await tester.tap(schoolNext);
    await tester.pumpAndSettle();
    expect(find.text('Showing 9-10 of 10'), findsOneWidget);
    expect(total('GH¢4450'), findsOneWidget);

    final search = find.widgetWithText(TextField, 'Search expenses');
    await tester.ensureVisible(search);
    await tester.enterText(search, 'School vendor 9');
    await tester.pumpAndSettle();
    expect(total('Filtered expense total'), findsOneWidget);
    expect(total('GH¢850'), findsOneWidget);
    expect(total('Net spend · 1 expense'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'School Expenses shows net totals and opens compact transaction details',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final transactions = [
        {
          'id': 41,
          'transactionCode': 'EXP-41',
          'transactionType': 'EXPENSE',
          'description': 'Printer for Exam Questions',
          'academicTermId': 10,
          'vendor': 'Print supplier',
          'actualAmount': 4500,
          'approvedAmount': 4500,
          'paymentChannel': 'BANK_TRANSFER',
          'status': 'COMPLETE',
          'transactionDate': '2026-09-24',
          'createdBy': 'Ama Accounts',
          'notes': 'Print the term examinations.',
          'receiptNumber': 'INV-41',
        },
        {
          'id': 42,
          'transactionCode': 'EXP-42',
          'transactionType': 'EXPENSE',
          'description': 'Duplicate repair entry',
          'academicTermId': 10,
          'vendor': 'Repair supplier',
          'actualAmount': 1200,
          'paymentChannel': 'SCHOOL_CASH',
          'status': 'REVERSED',
          'transactionDate': '2026-09-22',
        },
        {
          'id': 51,
          'transactionCode': 'REF-51',
          'transactionType': 'EXPENSE_REFUND',
          'parentTransactionId': 41,
          'academicTermId': 10,
          'actualAmount': -800,
          'paymentChannel': 'CARD',
          'destinationPocket': 'SCHOOL_FUNDS',
          'status': 'COMPLETE',
          'transactionDate': '2026-09-28',
          'createdBy': 'Kofi Accounts',
          'notes': 'Supplier refunded the returned cartridge.',
          'receiptNumber': 'CARD-51',
        },
        {
          'id': 52,
          'transactionCode': 'REF-52',
          'transactionType': 'EXPENSE_REFUND',
          'parentTransactionId': 41,
          'academicTermId': 11,
          'actualAmount': -200,
          'paymentChannel': 'DIRECT_MOMO',
          'destinationPocket': 'SCHOOL_FUNDS',
          'status': 'COMPLETE',
          'transactionDate': '2026-10-02',
          'createdBy': 'Adjoa Accounts',
          'notes': 'Remaining refund received next term.',
        },
        {
          'id': 53,
          'transactionCode': 'REF-53',
          'transactionType': 'EXPENSE_REFUND',
          'parentTransactionId': 41,
          'academicTermId': 11,
          'actualAmount': -500,
          'status': 'PENDING',
        },
        {
          'id': 61,
          'transactionCode': 'REV-61',
          'transactionType': 'EXPENSE_REVERSAL',
          'parentTransactionId': 42,
          'academicTermId': 10,
          'requestedAmount': 1200,
          'actualAmount': -1200,
          'category': 'DUPLICATE_ENTRY',
          'status': 'COMPLETE',
          'transactionDate': '2026-09-23',
          'createdBy': 'Ama Accounts',
          'confirmedBy': 'Ben Approver',
          'confirmedAt': '2026-09-24T09:00:00',
          'notes': 'The same invoice was entered twice.',
        },
      ];

      Map<String, String>? transactionQuery;
      var noteRequests = 0;
      final client = MockClient((request) async {
        final path = request.url.path;
        dynamic data = <dynamic>[];
        if (path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (path.endsWith('/finance/overview')) {
          data = {
            'cycle': {'id': 12, 'status': 'ACTIVE'},
          };
        } else if (path.endsWith('/finance/transactions')) {
          transactionQuery = request.url.queryParameters;
          data = {'content': transactions};
        } else if (path.endsWith('/finance/notes')) {
          noteRequests++;
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 7,
              role: 'BURSAR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('School Expenses').first);
      await tester.pumpAndSettle();
      expect(transactionQuery?['includeSchoolExpenseHistory'], 'true');
      final printerRow = find.byKey(
        const ValueKey('school-expense-row-EXP-41'),
      );
      final reversalRow = find.byKey(
        const ValueKey('school-expense-row-EXP-42'),
      );
      Finder within(Finder section, String label) =>
          find.descendant(of: section, matching: find.text(label));
      expect(within(printerRow, 'GH¢4500'), findsOneWidget);
      expect(within(printerRow, 'GH¢1000'), findsOneWidget);
      expect(within(printerRow, 'GH¢3500'), findsOneWidget);
      expect(within(printerRow, 'Partially refunded'), findsOneWidget);
      expect(within(reversalRow, 'GH¢1200'), findsOneWidget);
      expect(within(reversalRow, 'GH¢0'), findsNWidgets(2));
      expect(within(reversalRow, 'Reversed'), findsOneWidget);
      expect(find.text('Showing 1-2 of 2'), findsOneWidget);
      expect(find.text('Original payment'), findsNothing);

      await tester.tap(within(printerRow, 'GH¢3500'));
      await tester.pumpAndSettle();
      final dialog = find.byType(Dialog);
      expect(within(dialog, 'Actual expense'), findsOneWidget);
      expect(within(dialog, 'Refunded GH¢1000 · Net GH¢3500'), findsOneWidget);
      expect(within(dialog, 'School funds · Bank transfer'), findsOneWidget);
      expect(within(dialog, 'Approved amount GH¢4500'), findsOneWidget);
      expect(within(dialog, 'INV-41'), findsNothing);
      expect(noteRequests, 0);

      await tester.tap(within(dialog, 'Payment record'));
      await tester.pumpAndSettle();
      expect(within(dialog, 'INV-41'), findsOneWidget);
      expect(within(dialog, 'Print supplier'), findsOneWidget);
      await tester.tap(within(dialog, 'Payment record'));
      await tester.pumpAndSettle();
      await tester.tap(within(dialog, 'Approval'));
      await tester.pumpAndSettle();
      expect(within(dialog, 'No variance'), findsOneWidget);
      await tester.tap(within(dialog, 'Approval'));
      await tester.pumpAndSettle();

      final transactionSection = within(dialog, 'Transaction history');
      await tester.tap(transactionSection);
      await tester.pumpAndSettle();
      final printerHistory = find.byKey(
        const ValueKey('expense-transactions-EXP-41'),
      );
      expect(within(printerHistory, 'Original payment'), findsOneWidget);
      expect(within(printerHistory, 'Refund received'), findsNWidgets(2));
      expect(within(printerHistory, 'GH¢800'), findsOneWidget);
      expect(within(printerHistory, 'GH¢200'), findsOneWidget);
      expect(within(printerHistory, 'GH¢500'), findsNothing);
      expect(
        within(printerHistory, 'Recorded by Ama Accounts'),
        findsOneWidget,
      );
      expect(
        within(
          printerHistory,
          'Paid to Print supplier from School funds via Bank transfer',
        ),
        findsOneWidget,
      );
      expect(
        within(printerHistory, 'Recorded by Kofi Accounts'),
        findsOneWidget,
      );
      expect(
        within(printerHistory, 'Received into School funds via Card refund'),
        findsOneWidget,
      );
      expect(
        within(
          printerHistory,
          'Reason · Supplier refunded the returned cartridge.',
        ),
        findsOneWidget,
      );
      expect(within(printerHistory, '2 Oct 2026 · REF-52'), findsOneWidget);

      tester.view.physicalSize = const Size(390, 900);
      await tester.pumpAndSettle();
      expect(printerHistory, findsOneWidget);
      await tester.ensureVisible(transactionSection);
      await tester.tap(transactionSection);
      await tester.pumpAndSettle();
      expect(printerHistory, findsNothing);
      await tester.tap(within(dialog, 'Notes and review'));
      await tester.pumpAndSettle();
      expect(noteRequests, 1);
      expect(within(dialog, 'Print the term examinations.'), findsOneWidget);
      await tester.tap(within(dialog, 'Close'));
      await tester.pumpAndSettle();

      final reversalLabel = within(reversalRow, 'Duplicate repair entry');
      await tester.ensureVisible(reversalLabel);
      await tester.tap(reversalLabel);
      await tester.pumpAndSettle();
      await tester.tap(transactionSection);
      await tester.pumpAndSettle();
      final reversalHistory = find.byKey(
        const ValueKey('expense-transactions-EXP-42'),
      );
      expect(within(reversalHistory, 'Reversal · Approved'), findsOneWidget);
      expect(within(reversalHistory, '23 Sep 2026 · REV-61'), findsOneWidget);
      expect(
        within(reversalHistory, 'Decision on 24 Sep 2026 by Ben Approver'),
        findsOneWidget,
      );
      expect(
        within(reversalHistory, 'Accounting adjustment to School expenses'),
        findsOneWidget,
      );
      expect(
        within(
          reversalHistory,
          'Reason · Duplicate entry · The same invoice was entered twice.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final pettyCash in [false, true]) {
    testWidgets(
      'requester submits a full ${pettyCash ? 'petty-cash' : 'school-funds'} reversal for approval',
      (tester) async {
        tester.view.physicalSize = const Size(1800, 1300);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Map<String, dynamic>? reversalBody;
        var reversalRequested = false;
        final client = MockClient((request) async {
          dynamic data;
          if (request.url.path.endsWith('/academic-context/current')) {
            data = {'academicTermId': 10};
          } else if (request.url.path.endsWith('/finance/overview')) {
            data = {
              'cycle': {
                'id': 12,
                'status': 'ACTIVE',
                'floatApprovedAmount': 1000,
              },
              'pockets': {'cash': 500, 'momo': 100},
            };
          } else if (request.url.path.endsWith('/finance/transactions')) {
            data = {
              'content': [
                {
                  'id': 15,
                  'transactionCode': 'EXP-15',
                  'transactionType': 'EXPENSE',
                  'description': 'Duplicate classroom repair',
                  'category': 'Repairs',
                  'vendor': 'Maintenance Ltd',
                  'actualAmount': 250,
                  if (pettyCash) 'sourcePocket': 'CASH',
                  'paymentChannel': pettyCash ? 'FLOAT_CASH' : 'BANK_TRANSFER',
                  'status': 'COMPLETE',
                  'transactionDate': '2026-09-10',
                },
                if (reversalRequested)
                  {
                    'id': 31,
                    'transactionCode': 'REV-31',
                    'transactionType': 'EXPENSE_REVERSAL',
                    'parentTransactionId': 15,
                    'requestedAmount': 250,
                    'actualAmount': 0,
                    'category': 'DUPLICATE_ENTRY',
                    'notes': 'The invoice was entered twice in the register.',
                    'status': 'PENDING_APPROVAL',
                    'requesterName': 'Kofi Nketia',
                    'requesterUserId': 10,
                    'approverName': 'Adjoa Mensah',
                    'approverUserId': 20,
                    'createdAt': '2026-09-12T10:00:00',
                    'transactionDate': '2026-09-12',
                  },
              ],
            };
          } else if (request.url.path.endsWith('/finance/top-up-actors')) {
            data = {
              'approvers': [
                {
                  'id': 20,
                  'name': 'Adjoa Mensah',
                  'username': 'adjoa',
                  'role': 'Head teacher',
                },
              ],
              'disbursers': <dynamic>[],
            };
          } else if (request.url.path.endsWith(
            '/finance/transactions/15/reversals',
          )) {
            reversalBody = jsonDecode(request.body) as Map<String, dynamic>;
            reversalRequested = true;
            data = <String, dynamic>{};
          } else {
            data = <dynamic>[];
          }
          return http.Response(
            jsonEncode({'data': data}),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ExpensesScreen(
                customSchoolId: 'SCH-001',
                accessToken: 'test-token',
                currentUserId: 10,
                role: 'BURSAR',
                financeApi: FinanceApiClient(
                  accessToken: 'test-token',
                  client: client,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(pettyCash ? 'Petty Cash' : 'School Expenses').first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.more_horiz));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Request reversal'));
        await tester.pumpAndSettle();

        final dialog = find.byType(Dialog);
        expect(find.text('Request expense reversal'), findsOneWidget);
        expect(find.text('Full amount to reverse'), findsOneWidget);
        expect(
          find.descendant(of: dialog, matching: find.text('GH¢250')),
          findsOneWidget,
        );
        expect(
          find.text(
            pettyCash
                ? 'If approved, this amount returns to the Cash pocket.'
                : 'If approved, this amount is removed from school expense totals.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('once the supplier pays the school back'),
          findsOneWidget,
        );
        expect(
          find.text(
            'I confirm this expense was recorded in error, and I want to reverse the entire amount.',
          ),
          findsOneWidget,
        );
        final confirmError = find.text('Confirm the full reversal.');
        final submit = find.byKey(const ValueKey('submit-expense-reversal'));
        expect(confirmError, findsNothing);
        expect(
          find.widgetWithText(FilledButton, 'Send for approval'),
          findsOneWidget,
        );

        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(find.text('Full amount to reverse'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(reversalBody, isNull);
        expect(confirmError, findsOneWidget);

        final errorType = find.byKey(
          const ValueKey('expense-reversal-error-type'),
        );
        await tester.ensureVisible(errorType);
        await tester.tap(errorType);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Duplicate entry').last);
        await tester.pumpAndSettle();

        final reason = find.widgetWithText(
          TextFormField,
          'Reason for reversal *',
        );
        await tester.ensureVisible(reason);
        await tester.enterText(
          reason,
          'The invoice was entered twice in the register.',
        );
        final approverDropdown = find.byKey(
          const ValueKey('expense-reversal-approver'),
        );
        await tester.ensureVisible(approverDropdown);
        await tester.tap(approverDropdown);
        await tester.pumpAndSettle();
        final approverOption = find.widgetWithText(
          RadioListTile<int>,
          'Adjoa Mensah',
        );
        await tester.ensureVisible(approverOption);
        await tester.tap(approverOption);
        await tester.pumpAndSettle();
        final affirmation = find.descendant(
          of: dialog,
          matching: find.byType(Checkbox),
        );
        await tester.ensureVisible(affirmation);
        await tester.pumpAndSettle();
        await tester.tap(affirmation);
        await tester.pumpAndSettle();
        expect(confirmError, findsNothing);
        await tester.tap(submit);
        await tester.pumpAndSettle();

        expect(reversalBody?['reasonCode'], 'DUPLICATE_ENTRY');
        expect(reversalBody?['approverUserId'], 20);
        expect(find.text('Pending reversal'), findsOneWidget);
        expect(find.text('REV-31'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('assigned approver affirms an expense reversal', (tester) async {
    tester.view.physicalSize = const Size(1800, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var approved = false;
    Map<String, dynamic>? approvalBody;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/approvals')) {
        fail(
          'The expense review should use the linked transaction already loaded.',
        );
      }
      if (request.url.path.endsWith(
        '/approvals/FINANCE_EXPENSE_REVERSAL/31/actions',
      )) {
        approvalBody = jsonDecode(request.body) as Map<String, dynamic>;
        approved = true;
        return http.Response(
          jsonEncode({
            'pendingMyApproval': 0,
            'pendingMyRequests': 0,
            'myApprovals': <dynamic>[],
            'myRequests': <dynamic>[],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      dynamic data;
      if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/finance/overview')) {
        data = {
          'cycle': {'id': 12, 'status': 'ACTIVE', 'floatApprovedAmount': 1000},
          'pockets': {'cash': approved ? 750 : 500, 'momo': 100},
        };
      } else if (request.url.path.endsWith('/finance/transactions')) {
        data = {
          'content': [
            {
              'id': 15,
              'transactionCode': 'EXP-15',
              'transactionType': 'EXPENSE',
              'description': 'Duplicate classroom repair',
              'category': 'Repairs',
              'vendor': 'Maintenance Ltd',
              'actualAmount': 250,
              'sourcePocket': 'CASH',
              'paymentChannel': 'FLOAT_CASH',
              'status': approved ? 'REVERSED' : 'COMPLETE',
              'transactionDate': '2026-09-10',
            },
            {
              'id': 31,
              'transactionCode': 'REV-31',
              'transactionType': 'EXPENSE_REVERSAL',
              'parentTransactionId': 15,
              'requestedAmount': 250,
              'actualAmount': approved ? -250 : 0,
              'category': 'DUPLICATE_ENTRY',
              'notes': approved
                  ? 'The invoice was entered twice.\nApproval: Verified against the invoice register.'
                  : 'The invoice was entered twice.',
              'status': approved ? 'COMPLETE' : 'PENDING_APPROVAL',
              'requesterName': 'Kofi Nketia',
              'requesterUserId': 10,
              'approverName': 'Adjoa Mensah',
              'approverUserId': 20,
              'confirmedBy': approved ? 'adjoa' : null,
              'confirmedAt': approved ? '2026-09-12T11:00:00' : null,
              'createdAt': '2026-09-12T10:00:00',
              'transactionDate': '2026-09-12',
            },
          ],
        };
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 20,
            role: 'HEAD_TEACHER',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
            approvalApi: ApprovalApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('expense-tab-badge-Approvals')),
      findsOneWidget,
    );
    await tester.tap(find.text('Approvals'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Reverse expense'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('approve-expense-reversal-31')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('expense-reversal-compact-details')),
      findsOneWidget,
    );
    expect(find.text('Original expense details'), findsOneWidget);
    expect(find.text('Full amount to reverse'), findsOneWidget);
    expect(find.text('The invoice was entered twice.'), findsOneWidget);
    expect(find.text('Maintenance Ltd'), findsNothing);
    expect(approvalBody, isNull);
    await tester.tap(find.text('Approve').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Approve expense reversal'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Decision reason *'),
      'Verified against the invoice register.',
    );
    await tester.tap(find.text('Approve reversal'));
    await tester.pumpAndSettle();

    expect(approvalBody?['action'], 'APPROVE');
    expect(approvalBody?['reason'], 'Verified against the invoice register.');
    expect(find.text('REV-31 · Expense reversal'), findsOneWidget);
    expect(find.text('Approved'), findsWidgets);
    await tester.tap(find.text('Petty Cash'));
    await tester.pumpAndSettle();
    expect(find.text('Reversed'), findsOneWidget);
    expect(find.text('Duplicate classroom repair'), findsOneWidget);
    expect(find.text('REV-31'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('finance reports preview and export records by academic term', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? downloadedCsvName;
    String? downloadedCsv;
    String? downloadedPdfName;
    List<int>? downloadedPdf;
    final pdfReady = Completer<void>();
    const refundReason =
        'The supplier refunded the cost of replacement parts after the school '
        'returned the damaged items and provided the original receipt.';
    final transactions = <Map<String, dynamic>>[
      {
        'id': 701,
        'transactionCode': 'EXP-REPORT-701',
        'transactionType': 'EXPENSE',
        'academicTermId': 10,
        'requisitionId': 601,
        'description': 'Emergency plumbing repair',
        'category': 'Mixed categories',
        'purchaseDetails': {
          'items': [
            {
              'name': 'Pipe',
              'quantity': 2,
              'unitPrice': 35,
              'category': 'Repairs & Maintenance',
            },
            {
              'name': 'Gloves',
              'quantity': 1,
              'unitPrice': 40,
              'category': 'Supplies',
            },
          ],
        },
        'vendor': 'Julius Plumbing',
        'requestedAmount': 100,
        'approvedAmount': 100,
        'actualAmount': 110,
        'feeAmount': 2,
        'sourcePocket': 'MOMO',
        'paymentChannel': 'MOMO',
        'receiptNumber': 'RECEIPT-ABCDEFGHIJ-12345678',
        'status': 'TRANSACTION_PENDING_VARIANCE_REVIEW',
        'transactionDate': '2026-09-14',
      },
      {
        'id': 702,
        'transactionCode': 'EXP-REPORT-702',
        'transactionType': 'EXPENSE',
        'academicTermId': 10,
        'description': 'School bus service',
        'category': 'Transport',
        'vendor': 'Bus Garage',
        'actualAmount': 900,
        'paymentChannel': 'BANK_TRANSFER',
        'receiptNumber': 'INV-702',
        'status': 'COMPLETE',
        'transactionDate': '2026-09-13',
      },
      {
        'id': 703,
        'transactionCode': 'REF-REPORT-703',
        'transactionType': 'EXPENSE_REFUND',
        'academicTermId': 10,
        'parentTransactionId': 702,
        'actualAmount': -100,
        'destinationPocket': 'SCHOOL_FUNDS',
        'paymentChannel': 'BANK_TRANSFER',
        'receiptNumber': 'BANK-703-XY',
        'notes': refundReason,
        'createdBy': 'Kofi Accounts',
        'status': 'COMPLETE',
        'transactionDate': '2026-09-15',
      },
      {
        'id': 704,
        'transactionCode': 'TRF-REPORT-704',
        'transactionType': 'POCKET_TRANSFER',
        'academicTermId': 10,
        'sourcePocket': 'MOMO',
        'destinationPocket': 'CASH',
        'actualAmount': 50,
        'feeAmount': 1,
        'status': 'COMPLETE',
        'transactionDate': '2026-09-12',
      },
    ];
    final client = MockClient((request) async {
      dynamic data;
      if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/academic-terms')) {
        data = [
          {
            'id': 10,
            'termType': 'Third Term',
            'academicYear': '2026-2027',
            'startDate': '2026-12-31',
            'endDate': '2027-01-16',
            'isCurrentTerm': true,
          },
          {
            'id': 9,
            'termType': 'Second Term',
            'academicYear': '2026-2027',
            'startDate': [2026, 12, 1],
            'endDate': [2026, 12, 30],
            'isClosed': true,
          },
        ];
      } else if (request.url.path.endsWith('/finance/cycles/9')) {
        data = {
          'id': 11,
          'academicTermId': 9,
          'customSchoolId': 'SCH-001',
          'status': 'CARRIED_FORWARD',
          'cashBalance': 960,
          'momoBalance': 0,
        };
      } else if (request.url.queryParameters['academicTermId'] == '9') {
        data = request.url.path.endsWith('/finance/transactions')
            ? [
                {
                  'id': 501,
                  'transactionCode': 'TOP-HISTORY-1',
                  'transactionType': 'TOP_UP',
                  'status': 'CONFIRMED',
                  'cashAmount': 1000,
                  'actualAmount': 1000,
                  'confirmedAt': '2026-08-12T10:00:00',
                  'transactionDate': '2026-08-12',
                },
                {
                  'id': 502,
                  'transactionCode': 'EXP-HISTORY-1',
                  'transactionType': 'EXPENSE',
                  'sourcePocket': 'CASH',
                  'paymentChannel': 'CASH',
                  'status': 'COMPLETE',
                  'actualAmount': 40,
                  'transactionDate': '2026-08-13',
                },
              ]
            : [];
      } else if (request.url.path.endsWith('/finance/overview')) {
        data = {
          'cycle': {'id': 12, 'status': 'ACTIVE', 'floatApprovedAmount': 1000},
          'pockets': {'cash': 350, 'momo': 250},
        };
      } else if (request.url.path.endsWith('/finance/transactions')) {
        data = {'content': transactions};
      } else if (request.url.path.endsWith('/finance/requisitions')) {
        data = {
          'content': [
            {
              'id': 601,
              'requisitionCode': 'REQ-REPORT-601',
              'description': 'Emergency plumbing repair',
              'category': 'Repairs & Maintenance',
              'vendor': 'Julius Plumbing',
              'requestedBy': 'Adjoa Mensah',
              'requesterUserId': 8,
              'approverName': 'Kofi Approver',
              'approverUserId': 7,
              'requestedAmount': 100,
              'approvedAmount': 100,
              'requestedAt': '2026-09-14T08:00:00',
              'approvedAt': '2026-09-14T08:30:00',
              'updatedAt': '2026-09-14T08:30:00',
              'expiresAt': '2026-09-21T08:00:00',
              'status': 'FULFILLED',
              'fundingSource': 'PETTY_CASH',
              'reason': 'Stop an active leak.',
            },
          ],
        };
      } else if (request.url.path.endsWith('/finance/top-ups')) {
        data = [
          {
            'id': 801,
            'transactionCode': 'TOP-REPORT-801',
            'status': 'CONFIRMED',
            'requestedAmount': 500,
            'approvedAmount': 500,
            'actualAmount': 500,
            'cashAmount': 300,
            'momoAmount': 200,
            'requesterName': 'Adjoa Mensah',
            'approverName': 'Kofi Approver',
            'disburserName': 'Ama Manager',
            'requestedAt': '2026-09-10T09:00:00',
            'updatedAt': '2026-09-10T10:00:00',
            'confirmedAt': '2026-09-10T11:00:00',
          },
        ];
      } else if (request.url.path.endsWith('/finance/reconciliations')) {
        data = [
          {
            'id': 901,
            'reconciliationCode': 'REC-REPORT-901',
            'status': 'CONFIRMED',
            'requestedAt': '2026-09-11T09:00:00',
            'confirmedAt': '2026-09-11T10:00:00',
            'expectedCash': 350,
            'expectedMomo': 250,
            'actualCash': 350,
            'actualMomo': 250,
          },
        ];
      } else if (request.url.path.endsWith('/finance/follow-ups')) {
        data = [
          {
            'id': 1001,
            'followUpCode': 'FUP-REPORT-1001',
            'type': 'EXPENSE_VARIANCE',
            'status': 'OPEN',
            'amount': 10,
            'responsibleParty': 'Administrator / Accounts',
            'description': 'Review the plumbing variance.',
            'createdAt': '2026-09-14T12:00:00',
          },
        ];
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 7,
            recordedBy: 'Kofi Accounts',
            role: 'ADMINISTRATOR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
            financeCsvDownloader: (name, contents) async {
              downloadedCsvName = name;
              downloadedCsv = contents;
              return true;
            },
            financePdfDownloader: (name, bytes) async {
              downloadedPdfName = name;
              downloadedPdf = bytes;
              pdfReady.complete();
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();

    final reportSelector = find.byKey(const ValueKey('finance-report-type'));
    Future<void> selectReport(String label) async {
      await tester.tap(reportSelector);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    expect(find.text('Expense register'), findsOneWidget);
    expect(find.text('Petty cash ledger'), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('EXP-REPORT-701'), findsOneWidget);
    expect(find.text('Emergency plumbing repair'), findsOneWidget);
    expect(find.text('...12345678'), findsOneWidget);
    expect(find.text('RECEIPT-ABCDEFGHIJ-12345678'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('finance-report-search')),
      'EXP-REPORT-701',
    );
    await tester.pumpAndSettle();
    expect(find.text('EXP-REPORT-702'), findsNothing);
    await tester.tap(find.text('Download CSV'));
    await tester.pumpAndSettle();
    expect(downloadedCsvName, startsWith('expense-register-SCH-001-'));
    expect(downloadedCsv, contains('"Expense ID"'));
    expect(downloadedCsv, contains('"EXP-REPORT-701"'));
    expect(downloadedCsv, contains('"GHS 110.00"'));
    expect(downloadedCsv, contains('"RECEIPT-ABCDEFGHIJ-12345678"'));
    expect(downloadedCsv, isNot(contains('"...12345678"')));
    expect('EXP-REPORT-701'.allMatches(downloadedCsv!).length, 1);
    expect(downloadedCsv, isNot(contains('"EXP-REPORT-702"')));

    Future<void> selectTerm(String label) async {
      await tester.tap(find.byKey(const ValueKey('finance-report-term')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await selectReport('Petty cash ledger');
    await selectTerm('Second Term · 2026-2027');
    expect(find.text('1–30 Dec 2026'), findsOneWidget);
    expect(
      find.text('Closing balance (carried forward) · GH¢960'),
      findsOneWidget,
    );
    expect(find.text('TOP-HISTORY-1'), findsOneWidget);
    expect(find.text('GHS 40.00'), findsOneWidget);
    expect(find.text('TOP-REPORT-801'), findsNothing);
    await tester.tap(find.text('Download CSV'));
    await tester.pumpAndSettle();
    expect(downloadedCsvName, startsWith('petty-cash-ledger-SCH-001-term-9-'));
    expect(
      downloadedCsv,
      contains('"Academic term","Second Term · 2026-2027"'),
    );
    expect(downloadedCsv, contains('"Term dates","1–30 Dec 2026"'));
    expect(
      downloadedCsv,
      contains('"Closing balance (carried forward)","GHS 960.00"'),
    );
    expect(downloadedCsv, contains('"TOP-HISTORY-1"'));
    expect(downloadedCsv, contains('"EXP-HISTORY-1"'));
    expect(downloadedCsv, isNot(contains('TOP-REPORT-801')));
    await selectTerm('Third Term · 2026-2027 (Current)');
    expect(find.text('31 Dec 2026 – 16 Jan 2027'), findsOneWidget);
    expect(find.text('Current pocket balance · GH¢600'), findsOneWidget);
    expect(find.text('TOP-HISTORY-1'), findsNothing);

    for (final (label, reference, fileStem) in [
      ('Petty cash ledger', 'TOP-REPORT-801', 'petty-cash-ledger'),
      ('Approvals & exceptions', 'REQ-REPORT-601', 'approvals-and-exceptions'),
      ('Refunds & reversals', 'REF-REPORT-703', 'refunds-and-reversals'),
    ]) {
      await selectReport(label);
      expect(find.text(reference), findsWidgets);
      await tester.tap(find.text('Download CSV'));
      await tester.pumpAndSettle();
      expect(downloadedCsvName, startsWith(fileStem));
      expect(downloadedCsv, contains(reference));
      if (label == 'Refunds & reversals') {
        expect(downloadedCsv, contains(refundReason));
        expect(find.byIcon(Icons.open_in_new), findsNothing);
        final fitting = find.text('Bank transfer / BANK-703-XY');
        await tester.ensureVisible(fitting);
        expect(
          tester.renderObject<RenderParagraph>(fitting).didExceedMaxLines,
          isFalse,
        );
        await tester.tap(fitting);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        final reason = find.text(refundReason);
        expect(tester.widget<Text>(reason).maxLines, 2);
        expect(
          tester.renderObject<RenderParagraph>(reason).didExceedMaxLines,
          isTrue,
        );
        await tester.ensureVisible(reason);
        await tester.tap(reason);
        await tester.pumpAndSettle();
        final dialog = find.byType(Dialog);
        expect(
          find.descendant(of: dialog, matching: find.text(reference)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: dialog, matching: find.byType(SelectableText)),
          findsOneWidget,
        );
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
      }
    }
    await selectReport('Expense register');
    expect(find.text('EXP-REPORT-702'), findsOneWidget);

    await selectReport('Purchase items');
    expect(find.text('Pipe'), findsOneWidget);
    expect(find.text('Gloves'), findsOneWidget);
    expect(find.text('GHS 70.00'), findsOneWidget);
    expect(find.text('GHS 40.00'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('finance-report-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supplies').last);
    await tester.pumpAndSettle();
    expect(find.text('Item total · GH¢40'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Pipe'), findsNothing);
    await tester.tap(find.text('Download CSV'));
    await tester.pumpAndSettle();
    expect(
      downloadedCsv,
      contains('"Supplies","Gloves","1","GHS 40.00","GHS 40.00"'),
    );
    expect(downloadedCsv, isNot(contains('Pipe')));
    await selectReport('Audit pack');
    expect(find.text('5 reports included'), findsOneWidget);
    await tester.tap(find.text('Download CSV'));
    await tester.pumpAndSettle();
    expect(downloadedCsv, contains('TOP-REPORT-801'));
    expect(downloadedCsv, contains('REF-REPORT-703'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Generate PDF report'));
      await tester.pump();
      await pdfReady.future.timeout(const Duration(seconds: 10));
    });
    await tester.pumpAndSettle();

    expect(downloadedPdfName, startsWith('finance-audit-pack-SCH-001-'));
    expect(downloadedPdf, isNotNull);
    expect(downloadedPdf!.length, greaterThan(1000));
    expect(String.fromCharCodes(downloadedPdf!.take(4)), '%PDF');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'refund requires a typed amount, receipt method and confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Map<String, dynamic>? refundBody;
      final client = MockClient((request) async {
        final path = request.url.path;
        dynamic data = <dynamic>[];
        if (path.endsWith('/academic-context/current')) {
          data = {'academicTermId': 10};
        } else if (path.endsWith('/finance/overview')) {
          data = {
            'cycle': {'id': 12, 'status': 'ACTIVE'},
          };
        } else if (path.endsWith('/finance/transactions')) {
          data = {
            'content': [
              {
                'id': 91,
                'transactionCode': 'EXP-91',
                'transactionType': 'EXPENSE',
                'description': 'Printer supplies',
                'actualAmount': 300,
                'paymentChannel': 'BANK_TRANSFER',
                'status': 'COMPLETE',
                'transactionDate': DateTime.now()
                    .subtract(const Duration(days: 1))
                    .toIso8601String()
                    .split('T')
                    .first,
              },
            ],
          };
        } else if (path.endsWith('/finance/transactions/91/refunds')) {
          refundBody = jsonDecode(request.body) as Map<String, dynamic>;
          data = {'id': 44};
        }
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ExpensesScreen(
              customSchoolId: 'SCH-001',
              accessToken: 'test-token',
              currentUserId: 7,
              role: 'BURSAR',
              financeApi: FinanceApiClient(
                accessToken: 'test-token',
                client: client,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('School Expenses').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Expense actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record refund'));
      await tester.pumpAndSettle();

      final amount = find.byKey(const ValueKey('expense-refund-amount'));
      final method = find.byKey(const ValueKey('expense-refund-method'));
      final submit = find.widgetWithText(FilledButton, 'Record refund');
      final amountEditor = find.descendant(
        of: amount,
        matching: find.byType(EditableText),
      );
      expect(
        tester.widget<EditableText>(amountEditor).controller.text,
        isEmpty,
      );
      await tester.enterText(amount, '50.00');
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Printer supplies'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Expense detail actions'));
      await tester.pumpAndSettle();
      final recordRefund = find.text('Record refund');
      await tester.ensureVisible(recordRefund);
      await tester.tap(recordRefund);
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(amountEditor).controller.text,
        isEmpty,
      );
      expect(find.text('Up to GH¢300 refundable'), findsOneWidget);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(
        find.text('Enter the amount received, up to two decimal places.'),
        findsOneWidget,
      );
      expect(find.text('Select how the refund was received.'), findsOneWidget);
      expect(refundBody, isNull);

      await tester.enterText(amount, '125.25');
      await tester.tap(method);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Card refund').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Receipt reference'),
        'CARD-91',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason'),
        'Supplier refunded the returned items.',
      );
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(refundBody, isNull);
      expect(
        find.text('Confirm the school has received the refund.'),
        findsOneWidget,
      );

      final confirmation = find.byKey(
        const ValueKey('expense-refund-receipt-confirmation'),
      );
      await tester.ensureVisible(confirmation);
      await tester.tap(confirmation);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(refundBody?['amount'], 125.25);
      expect(refundBody?['receiptConfirmed'], isTrue);
      expect(refundBody?['paymentMethod'], 'CARD');
      expect(refundBody?['reference'], 'CARD-91');
      expect(find.text('Record refund received'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('refund register stays focused on received refunds', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final today = now.toIso8601String().split('T').first;
    final thisMonth =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-01';
    final priorMonth = DateTime(
      now.year,
      now.month - 1,
      15,
    ).toIso8601String().split('T').first;
    final transactions = <Map<String, dynamic>>[
      {
        'id': 101,
        'transactionCode': 'EXP-OLD-101',
        'transactionType': 'EXPENSE',
        'academicTermId': 9,
        'cycleId': 9,
        'description': 'Old textbook purchase',
        'vendor': 'Book Supplier',
        'actualAmount': 100,
        'sourcePocket': 'CASH',
        'paymentChannel': 'CASH',
        'status': 'COMPLETE',
        'transactionDate': priorMonth,
      },
      {
        'id': 102,
        'transactionCode': 'EXP-CURRENT-102',
        'transactionType': 'EXPENSE',
        'academicTermId': 10,
        'cycleId': 10,
        'description': 'Current stationery purchase',
        'vendor': 'Stationery Supplier',
        'actualAmount': 100,
        'paymentChannel': 'BANK_TRANSFER',
        'status': 'COMPLETE',
        'transactionDate': thisMonth,
      },
      {
        'id': 103,
        'transactionCode': 'EXP-HISTORY-103',
        'transactionType': 'EXPENSE',
        'academicTermId': 9,
        'cycleId': 9,
        'description': 'Historical repair',
        'vendor': 'Repair Vendor',
        'actualAmount': 200,
        'sourcePocket': 'MOMO',
        'paymentChannel': 'MOMO',
        'status': 'COMPLETE',
        'transactionDate': priorMonth,
      },
      {
        'id': 201,
        'transactionCode': 'REF-201',
        'transactionType': 'EXPENSE_REFUND',
        'academicTermId': 10,
        'cycleId': 10,
        'parentTransactionId': 101,
        'description': 'Refund for old textbook purchase',
        'vendor': 'Book Supplier',
        'actualAmount': -100,
        'destinationPocket': 'SCHOOL_FUNDS',
        'paymentChannel': 'BANK_TRANSFER',
        'receiptNumber': 'BANK-201',
        'notes': 'Supplier returned the payment.',
        'createdBy': 'accounts.user',
        'status': 'COMPLETE',
        'transactionDate': today,
      },
      {
        'id': 202,
        'transactionCode': 'REF-202',
        'transactionType': 'EXPENSE_REFUND',
        'academicTermId': 10,
        'cycleId': 10,
        'parentTransactionId': 102,
        'description': 'Refund for stationery purchase',
        'vendor': 'Stationery Supplier',
        'actualAmount': -50,
        'destinationPocket': 'SCHOOL_FUNDS',
        'paymentChannel': 'CHEQUE',
        'receiptNumber': 'CHQ-202',
        'notes': 'Price adjustment received.',
        'createdBy': 'accounts.user',
        'status': 'COMPLETE',
        'transactionDate': thisMonth,
      },
    ];
    final client = MockClient((request) async {
      dynamic data;
      if (request.url.path.endsWith('/academic-context/current')) {
        data = {'academicTermId': 10};
      } else if (request.url.path.endsWith('/finance/overview')) {
        data = {
          'cycle': {'status': 'ACTIVE', 'floatCeiling': 500},
          'pockets': {'cash': 400, 'momo': 100},
        };
      } else if (request.url.path.endsWith('/finance/transactions') &&
          !request.url.queryParameters.containsKey('academicTermId')) {
        data = {'content': transactions};
      } else if (request.url.path.endsWith('/finance/transactions')) {
        data = {
          'content': transactions
              .where((item) => item['academicTermId'] == 10)
              .toList(),
        };
      } else if (request.url.path.endsWith('/finance/follow-ups')) {
        data = [
          {
            'id': 301,
            'followUpCode': 'FUP-301',
            'type': 'VENDOR_REFUND',
            'status': 'OPEN',
            'amount': 25,
            'description': 'Expected supplier return',
            'createdAt': '${today}T09:00:00',
          },
        ];
      } else if (request.url.path.endsWith('/finance/top-up-actors')) {
        data = {'approvers': <dynamic>[], 'disbursers': <dynamic>[]};
      } else {
        data = <dynamic>[];
      }
      return http.Response(
        jsonEncode({'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ExpensesScreen(
            customSchoolId: 'SCH-001',
            accessToken: 'test-token',
            currentUserId: 7,
            role: 'BURSAR',
            financeApi: FinanceApiClient(
              accessToken: 'test-token',
              client: client,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('finance-report-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refunds & reversals').last);
    await tester.pumpAndSettle();
    expect(find.text('Refunds & reversals'), findsWidgets);
    await tester.tap(find.text('Open refund register'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Refresh refund register'));
    await tester.pumpAndSettle();

    expect(find.text('Received this term'), findsOneWidget);
    expect(find.text('Received this month'), findsOneWidget);
    expect(find.text('Current results'), findsOneWidget);
    expect(find.text('GH¢150'), findsWidgets);
    expect(
      find.textContaining('1 expected return under follow-up'),
      findsOneWidget,
    );
    expect(find.text('School funds'), findsWidgets);
    expect(find.text('REF-201'), findsOneWidget);
    expect(find.text('EXP-OLD-101'), findsOneWidget);
    expect(find.text('Find expense'), findsNothing);
    expect(find.text('Request reconciliation'), findsNothing);
    expect(find.text('New requisition'), findsNothing);
    await tester.tap(find.textContaining('1 expected return under follow-up'));
    await tester.pumpAndSettle();
    expect(find.text('Follow-up register'), findsOneWidget);
    expect(find.text('FUP-301'), findsOneWidget);
    expect(find.text('Float & expenses'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
