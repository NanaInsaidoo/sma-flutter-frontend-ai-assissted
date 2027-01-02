import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/admissions/data/admissions_api_client.dart';
import 'package:school_management_app/src/admissions/presentation/admissions_screen.dart';
import 'package:school_management_app/src/approvals/data/approval_api_client.dart';
import 'package:school_management_app/src/approvals/presentation/approvals_screen.dart';
import 'package:school_management_app/src/students/presentation/students_screen.dart';
import 'package:school_management_app/src/theme/app_theme.dart';
import 'support/fake_students_repository.dart';

http.Response json(Object body) => http.Response(jsonEncode(body), 200);
void wide(WidgetTester tester) {
  tester.view.physicalSize = const Size(1600, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> editor(
  WidgetTester tester,
  AdmissionsApiClient api, {
  int initialStep = 1,
}) async {
  wide(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showStudentRecordEditor(
              context: context,
              api: api,
              school: 'SCHOOL',
              studentId: 'STU-1',
              initialStep: initialStep,
            ),
            child: const Text('Edit'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Edit'));
  await tester.pumpAndSettle();
}

Map<String, Object?> address(int id) => {
  'id': id,
  'ownerId': 'G-$id',
  'ownerName': 'Guardian $id',
  'houseNumber': '$id',
  'streetName': 'Street $id',
  'cityName': 'Town $id',
};

void main() {
  testWidgets(
    'Start Admission asks for one household option and keeps help collapsed',
    (tester) async {
      wide(tester);
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          if (request.url.path.contains('current-term')) {
            return json({
              'id': 1,
              'startDate': '2026-08-25',
              'endDate': '2026-12-18',
            });
          }
          if (request.url.path.endsWith('/directory')) {
            return json({'guardians': [], 'studentCounts': {}});
          }
          return json({'content': []});
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: AdmissionsScreen(customSchoolId: 'SCHOOL', api: api),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start Admission'));
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      final continueButton = find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Continue'),
      );
      expect(find.text('Select one option'), findsOneWidget);
      expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);
      final help = find.textContaining('Add the guardian first');
      expect(help, findsNothing);
      await tester.tap(find.text('More info'));
      await tester.pumpAndSettle();
      expect(help, findsOneWidget);
      await tester.tap(find.text('Hide info'));
      await tester.pumpAndSettle();
      expect(help, findsNothing);

      await tester.tap(find.text('New household'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Existing household'));
      await tester.pumpAndSettle();
      await tester.tap(continueButton);
      await tester.pumpAndSettle();
      expect(find.text('Select household'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start Admission'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New household'));
      await tester.pumpAndSettle();
      await tester.tap(continueButton);
      await tester.pumpAndSettle();
      expect(find.text('Household dashboard'), findsOneWidget);
      expect(find.text('New Household'), findsOneWidget);
    },
  );

  testWidgets(
    'vaccinations show optional dates and notes only under the Yes comment',
    (tester) async {
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/context')) {
            return json({
              'baseVersion': 'v1',
              'student': {
                'customStudentId': 'STU-1',
                'householdId': 10,
                'status': 'DRAFT',
                'vaccinationRecords': [
                  {'vaccinationId': 1, 'status': 'NOT_ANSWERED'},
                ],
              },
            });
          }
          if (request.url.path.endsWith('/vaccinations/default')) {
            return json([
              {'id': 1, 'name': 'BCG', 'diseaseProtected': 'Tuberculosis'},
            ]);
          }
          return json([]);
        }),
      );
      await editor(tester, api, initialStep: 3);
      bool selected(String label) => tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
          .selected;
      expect(find.text('BCG'), findsOneWidget);
      expect(selected('Unanswered'), isTrue);
      expect(selected('Yes'), isFalse);
      expect(selected('No'), isFalse);
      expect(find.text('Pending'), findsNothing);
      expect(find.text('Add comment'), findsNothing);
      expect(find.text('Date received (optional)'), findsNothing);

      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      expect(find.text('Add comment'), findsOneWidget);
      expect(find.text('Notes (optional)'), findsNothing);
      await tester.tap(find.text('Add comment'));
      await tester.pumpAndSettle();
      final date = find.widgetWithText(TextField, 'Date received (optional)');
      final notes = find.widgetWithText(TextField, 'Notes (optional)');
      await tester.enterText(date, '2026-09-01');
      await tester.enterText(notes, 'Recorded on vaccination card');
      await tester.tap(find.text('Hide comment'));
      await tester.pumpAndSettle();
      expect(date, findsNothing);
      await tester.tap(find.text('Edit comment'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(date).controller!.text, '2026-09-01');
      expect(
        tester.widget<TextField>(notes).controller!.text,
        'Recorded on vaccination card',
      );

      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      expect(selected('No'), isTrue);
      expect(date, findsNothing);
      expect(notes, findsNothing);
      expect(find.text('Edit comment'), findsNothing);
      await tester.tap(find.text('Unanswered'));
      await tester.pumpAndSettle();
      expect(selected('Unanswered'), isTrue);
      expect(selected('No'), isFalse);
    },
  );

  testWidgets(
    'health forms preserve unanswered items and save explicit answers',
    (tester) async {
      Map<String, dynamic>? preview;
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/record-changes/context')) {
            return json({
              'baseVersion': 'v1',
              'approvers': [
                {'id': 2, 'name': 'Head Teacher'},
              ],
              'student': {
                'customStudentId': 'STU-1',
                'householdId': 10,
                'status': 'ACTIVE',
                'medicalCondition': {
                  'medicalConditions': [
                    {
                      'conditionTypeId': 5,
                      'conditionName': 'Chronic illness',
                      'value': '1',
                    },
                    {
                      'conditionTypeId': 6,
                      'conditionName': 'Asthma',
                      'value': '3',
                      'valueDescription': 'No',
                    },
                  ],
                },
                'vaccinationRecords': [
                  {
                    'vaccinationId': 1,
                    'status': 'YES',
                    'dateReceived': '2026-09-01',
                    'notes': 'Recorded on vaccination card',
                  },
                ],
              },
            });
          }
          if (path.endsWith('/medical-conditions/default')) {
            return json([
              {'id': 5, 'name': 'Chronic illness'},
              {'id': 6, 'name': 'Asthma'},
              {'id': 7, 'name': 'Diabetes'},
            ]);
          }
          if (path.endsWith('/vaccinations/default')) {
            return json([
              {'id': 1, 'name': 'BCG'},
              {'id': 2, 'name': 'Polio'},
            ]);
          }
          if (path.endsWith('/record-changes/preview')) {
            preview = jsonDecode(request.body) as Map<String, dynamic>;
            return json({'requiresApproval': true, 'before': {}});
          }
          return json([]);
        }),
      );
      await editor(tester, api, initialStep: 2);

      Finder choice(String row, String label) => find.descendant(
        of: find.byKey(ValueKey(row)),
        matching: find.widgetWithText(ChoiceChip, label),
      );
      bool selected(String row, String label) =>
          tester.widget<ChoiceChip>(choice(row, label)).selected;
      Future<void> choose(String row, String label) async {
        final chip = choice(row, label);
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }

      expect(selected('medical-condition-5', 'Yes'), isTrue);
      expect(selected('medical-condition-6', 'Unanswered'), isTrue);
      expect(selected('medical-condition-6', 'No'), isFalse);
      expect(selected('medical-condition-7', 'Unanswered'), isTrue);
      await choose('medical-condition-5', 'Unanswered');
      await choose('medical-condition-7', 'No');
      expect(selected('medical-condition-5', 'Yes'), isFalse);
      expect(selected('medical-condition-7', 'No'), isTrue);

      await tester.tap(find.byKey(const Key('admission-drawer-step-3')));
      await tester.pumpAndSettle();
      expect(selected('vaccination-1', 'Yes'), isTrue);
      expect(selected('vaccination-2', 'Unanswered'), isTrue);
      await choose('vaccination-1', 'Unanswered');
      expect(selected('vaccination-1', 'No'), isFalse);
      expect(find.text('Add comment'), findsNothing);

      final reason = find.byKey(const Key('student-edit-reason'));
      await tester.ensureVisible(reason);
      await tester.pumpAndSettle();
      await tester.tap(reason);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parent request').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review changes'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(preview?['approverId'], 2);
      expect(preview, isNotNull);
      final sections = preview!['sections'] as Map;
      expect(sections['medical']['medicalConditions'], [
        {
          'conditionTypeId': 7,
          'conditionName': 'Diabetes',
          'value': '2',
          'valueDescription': 'No',
          'notes': '',
        },
      ]);
      expect(sections['vaccinations'], [
        {'vaccinationId': 1, 'status': 'NOT_ANSWERED'},
      ]);
    },
  );

  testWidgets('a draft can continue with every vaccination unanswered', (
    tester,
  ) async {
    wide(tester);
    final updates = <Object?>[];
    final draft = {
      'customStudentId': 'STU-1',
      'householdId': 10,
      'firstName': 'Ama',
      'status': 'DRAFT',
      'navigation': {
        'completedSteps': ['PERSONAL_INFO', 'ADDRESS', 'MEDICAL_INFO'],
      },
    };
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/students/STU-1')) return json(draft);
        if (path.endsWith('/students/filter')) return json([draft]);
        if (path.endsWith('/directory')) {
          return json({'guardians': [], 'studentCounts': {}});
        }
        if (path.endsWith('/vaccinations/default')) {
          return json([
            {'id': 1, 'name': 'BCG'},
          ]);
        }
        if (path.endsWith('/vaccination') && request.method == 'PUT') {
          updates.add(jsonDecode(request.body));
          return json(draft);
        }
        return json([]);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openStudentHousehold(
                context: context,
                api: api,
                school: 'SCHOOL',
                studentId: 'STU-1',
              ),
              child: const Text('Open household'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open household'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue application'));
    await tester.pumpAndSettle();
    expect(find.text('Step 4 of 8 — Vaccinations'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Unanswered'))
          .selected,
      isTrue,
    );

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(updates, [<Object?>[]]);
    expect(find.text('Step 5 of 8 — School History'), findsOneWidget);
  });

  testWidgets('requires medical record confirmation to change a blood group', (
    tester,
  ) async {
    Map<String, dynamic>? submitted;
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/context')) {
          return json({
            'baseVersion': 'v1',
            'student': {
              'customStudentId': 'STU-1',
              'householdId': 10,
              'status': 'DRAFT',
              'medicalCondition': {
                'bloodGroup': {'id': 1, 'name': 'A+'},
              },
            },
          });
        }
        if (path.endsWith('/blood-groups')) {
          return json([
            {'id': 1, 'name': 'A+'},
            {'id': 7, 'name': 'O+'},
            {'id': 9, 'name': 'Unknown'},
          ]);
        }
        if (path.endsWith('/preview')) {
          return json({'requiresApproval': false, 'before': {}});
        }
        if (request.method == 'POST') {
          submitted = jsonDecode(request.body) as Map<String, dynamic>;
          return json({'status': 'APPLIED'});
        }
        return json([]);
      }),
    );
    await editor(tester, api, initialStep: 2);
    final dropdown = find.byType(DropdownButton<int>);
    final dialog = find.byType(AlertDialog);
    int? selectedGroup() => tester.widget<DropdownButton<int>>(dropdown).value;

    Future<void> choose(String label) async {
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).hitTestable().last);
      await tester.pumpAndSettle();
    }

    expect(selectedGroup(), 1);
    await choose('O+');
    expect(
      find.textContaining('using a signed or official medical record'),
      findsOneWidget,
    );
    final confirmation = tester.widget<Text>(
      find.textContaining('I verified that O+'),
    );
    final selectedType = (confirmation.textSpan! as TextSpan).children!
        .whereType<TextSpan>()
        .singleWhere((span) => span.text == 'O+');
    expect(selectedType.style?.backgroundColor, AppColors.greenSoft);
    expect(selectedType.style?.fontWeight, FontWeight.w800);
    expect(selectedGroup(), 1);
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('Cancel')),
    );
    await tester.pumpAndSettle();
    expect(selectedGroup(), 1);

    await choose('Unknown');
    expect(dialog, findsNothing);
    expect(selectedGroup(), 9);

    await choose('O+');
    await tester.tap(find.text('I confirm'));
    await tester.pumpAndSettle();
    expect(selectedGroup(), 7);

    expect(find.text('Reason for this change'), findsNothing);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(submitted?['sections']['medical']['bloodGroupId'], 7);
  });

  testWidgets(
    'household routes guardian approval through the profile and keeps drafts',
    (tester) async {
      wide(tester);
      var approved = false;
      var approvals = 0;
      var invitations = 0;
      Map<String, dynamic> guardian() => {
        'customGuardianId': 'GUA-1',
        'householdId': 10,
        'firstName': 'Harriet',
        'lastName': 'Owusu',
        'dob': '--05-11',
        'isPrimary': true,
        'status': approved ? 'APPROVED' : 'PENDING_REVIEW',
      };
      final child = {
        'customStudentId': 'STU-1',
        'householdId': 10,
        'firstName': 'Daniel',
        'lastName': 'Owusu',
        'status': 'DRAFT',
      };
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.contains('/guardian-portal-access/')) {
            expect(request.method, 'POST');
            expect(approved, isTrue);
            expect(jsonDecode(request.body)['dateOfBirth'], '--05-11');
            invitations++;
            return json({'newlyCreated': true, 'message': 'Invitation sent.'});
          }
          if (path.endsWith('/students/STU-1')) return json(child);
          if (path.endsWith('/students/filter')) return json([child]);
          if (path.endsWith('/guardians/GUA-1')) return json(guardian());
          if (path.endsWith('/directory')) {
            return json({
              'guardians': [guardian()],
              'studentCounts': {},
            });
          }
          if (path.endsWith('/GUARDIAN/GUA-1/decision')) {
            expect(request.method, 'POST');
            expect(jsonDecode(request.body)['status'], 'APPROVED');
            approved = true;
            approvals++;
            return json({'status': 'APPROVED'});
          }
          if (path.endsWith('/current-term')) return json({});
          return json([]);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openStudentHousehold(
                  context: context,
                  api: api,
                  school: 'SCHOOL',
                  studentId: 'STU-1',
                ),
                child: const Text('Open household'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open household'));
      await tester.pumpAndSettle();
      expect(find.text('Household dashboard'), findsOneWidget);
      expect(find.text('Harriet Owusu Household'), findsOneWidget);
      expect(find.text('1 PENDING REVIEW'), findsOneWidget);
      expect(find.text('Approve pending members'), findsNothing);
      await tester.tap(find.text('Review profile').first);
      await tester.pumpAndSettle();
      expect(find.text('Guardian profile'), findsOneWidget);
      expect(find.text('11 May (year not provided)'), findsOneWidget);
      final enableLogin = find.byKey(const Key('enable-guardian-login'));
      expect(tester.widget<OutlinedButton>(enableLogin).onPressed, isNull);
      expect(
        find.text('Approve this guardian before enabling portal access.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Approve guardian'));
      await tester.tap(find.text('Approve guardian'));
      await tester.pumpAndSettle();
      expect(approvals, 0);
      await tester.tap(find.text('Confirm approval'));
      await tester.pumpAndSettle();
      expect(approvals, 1);
      expect(invitations, 0);
      expect(tester.widget<OutlinedButton>(enableLogin).onPressed, isNotNull);
      await tester.tap(enableLogin);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send invitation'));
      await tester.pumpAndSettle();
      expect(invitations, 1);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Review profile'), findsNothing);
      expect(find.text('Draft'), findsOneWidget);

      await tester.tap(find.text('Continue application'));
      await tester.pumpAndSettle();
      expect(find.text('Continue student application'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
    },
  );

  testWidgets('shows child actions, placement and itemized fee adjustments', (
    tester,
  ) async {
    wide(tester);
    final draft = {
      'customStudentId': 'STU-DRAFT',
      'householdId': 10,
      'firstName': 'Daniel',
      'lastName': 'Owusu',
      'status': 'DRAFT',
    };
    final active = {
      'customStudentId': 'STU-DUE',
      'householdId': 10,
      'firstName': 'Ama',
      'lastName': 'Owusu',
      'status': 'ACTIVE',
      'dateOfBirth': '2021-04-05',
      'gradeName': 'Nursery 2',
      'streamName': 'Section 1',
    };
    final paymentStudent = {
      'customStudentId': 'STU-DUE',
      'studentName': 'Ama Owusu',
      'balance': 95,
      'items': [
        {'assessmentId': 1, 'feeName': 'Tuition', 'outstandingAmount': 95},
      ],
    };
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/students/STU-DRAFT')) return json(draft);
      if (path.endsWith('/students/STU-DUE')) return json(active);
      if (path.endsWith('/students/filter')) return json([draft, active]);
      if (path.endsWith('/directory')) {
        return json({'guardians': [], 'studentCounts': {}});
      }
      if (path.endsWith('/current-term/SCHOOL') ||
          path.endsWith('/academic-context/current')) {
        return json({
          'id': 7,
          'startDate': '2026-09-01',
          'endDate': '2026-12-18',
        });
      }
      if (path.endsWith('/STU-DUE/fee-account')) {
        return json({
          'totalFees': 100,
          'totalAdjustments': 15,
          'totalExpected': 115,
          'totalPaid': 20,
          'balance': 95,
          'adjustments': [
            {'adjustmentType': 'SURCHARGE', 'status': 'APPROVED', 'amount': 20},
            {'adjustmentType': 'DISCOUNT', 'status': 'APPROVED', 'amount': -5},
          ],
        });
      }
      if (path.endsWith('/STU-DRAFT/fee-account')) return json({});
      if (path.endsWith('/households/10/allocation-options')) {
        return json({
          'termId': 7,
          'students': [paymentStudent],
        });
      }
      if (path.endsWith('/STU-DUE/allocation-options')) {
        return json(paymentStudent);
      }
      if (path.endsWith('/lookup/payment-methods')) {
        return json([
          {'id': 1, 'method': 'Cash'},
        ]);
      }
      return json([]);
    });
    final claims = base64Url.encode(utf8.encode('{"role":"ADMIN"}'));
    final api = AdmissionsApiClient(
      accessToken: 'header.$claims.signature',
      client: client,
    );

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openStudentHousehold(
                  context: context,
                  api: api,
                  school: 'SCHOOL',
                  studentId: 'STU-DRAFT',
                ),
                child: const Text('Open household'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open household'));
      await tester.pumpAndSettle();

      final draftRow = find.byKey(const Key('open-student-STU-DRAFT'));
      final activeRow = find.byKey(const Key('open-student-STU-DUE'));
      Finder rowText(Finder row, String label) =>
          find.descendant(of: row, matching: find.text(label));

      expect(find.text('Continue application'), findsOneWidget);
      expect(rowText(draftRow, 'Continue application'), findsOneWidget);
      expect(rowText(draftRow, 'Pending admission'), findsOneWidget);
      expect(find.text('1 admission pending'), findsOneWidget);
      expect(rowText(activeRow, 'Nursery 2 · Section 1'), findsOneWidget);
      expect(rowText(activeRow, 'STU-DUE'), findsOneWidget);
      final feeDetails = find.byKey(const ValueKey('fee-details-STU-DUE'));
      expect(rowText(activeRow, 'Surcharge GH₵ 20'), findsNothing);
      await tester.tap(feeDetails);
      await tester.pumpAndSettle();
      expect(rowText(activeRow, 'Surcharge GH₵ 20'), findsOneWidget);
      expect(rowText(activeRow, 'Discount GH₵ 5'), findsOneWidget);
      await tester.tap(feeDetails);
      await tester.pumpAndSettle();
      expect(rowText(activeRow, 'Discount GH₵ 5'), findsNothing);
      expect(rowText(draftRow, 'Pay'), findsNothing);
      final pay = find.descendant(
        of: activeRow,
        matching: find.widgetWithText(OutlinedButton, 'Pay'),
      );
      expect(pay, findsOneWidget);

      await tester.tap(pay);
      await tester.pumpAndSettle();
      expect(find.text('Collect Fees'), findsOneWidget);
      expect(find.text('Collecting fees from Ama Owusu'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(rowText(activeRow, 'Ama Owusu'));
      await tester.pumpAndSettle();
      expect(find.text('Personal information'), findsOneWidget);
      expect(find.text('Collect fees'), findsOneWidget);
      final collectFees = find.byKey(const Key('collect-student-payment'));
      expect(collectFees, findsOneWidget);
      await tester.tap(collectFees);
      await tester.pumpAndSettle();
      expect(find.text('Collecting fees from Ama Owusu'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('back-to-students')));
      await tester.pumpAndSettle();
      api.accessToken = 'test';
      await tester.tap(rowText(activeRow, 'Ama Owusu'));
      await tester.pumpAndSettle();
      expect(find.text('Personal information'), findsOneWidget);
      expect(collectFees, findsNothing);
    }, () => client);
  });

  testWidgets('resumes a draft and jumps between completed application steps', (
    tester,
  ) async {
    wide(tester);
    var savedSchoolHistory = false;
    var completedDocuments = false;
    var versionedDraft = false;
    String? financeVersion;
    var savedFinanceNote = '';
    final medicalUpdates = <Map<String, dynamic>>[];
    Map<String, dynamic> student() => {
      'customStudentId': 'STU-1',
      'householdId': 10,
      'firstName': 'Daniel',
      'lastName': 'Owusu',
      'status': 'DRAFT',
      'languageSpoken': ['Twi'],
      'admissionSource': 'STAFF_REFERRAL',
      'address': {
        'houseNumber': '10',
        'streetName': 'Training Road',
        'city': {'id': 3, 'name': 'Accra'},
        'regionId': 1,
        'region': {'id': 1, 'name': 'Greater Accra'},
        'districtId': 2,
        'district': {'id': 2, 'name': 'Accra Metropolitan'},
      },
      'medicalCondition': {
        'bloodGroup': {'id': 7, 'name': 'O+'},
        'medicalConditions': [
          {
            'conditionTypeId': 5,
            'conditionName': 'Asthma',
            'value': '1',
            'notes': 'Inhaler recorded',
          },
        ],
        if (medicalUpdates.isNotEmpty)
          'foodAllergies': medicalUpdates.last['foodAllergies'],
      },
      'vaccinationRecords': [
        {'id': 1, 'name': 'BCG', 'status': 'YES', 'dateReceived': '2020-12-21'},
        {'id': 2, 'name': 'Polio', 'status': 'NOT_ANSWERED'},
      ],
      'documents': [
        {
          'id': 'DOC-1',
          'fileName': 'certificate.pdf',
          'status': 'ACTIVE',
          'documentType': 'BIRTH_CERTIFICATE',
        },
      ],
      if (versionedDraft) 'admissionReviewVersion': 'application-v1',
      if (savedSchoolHistory) 'formerSchoolName': '',
      'navigation': {
        'completedSteps': [
          'PERSONAL_INFO',
          'PREVIOUS_SCHOOL',
          'ADDRESS',
          'MEDICAL_INFO',
          'VACCINATION_INFO',
          if (completedDocuments) 'DOCUMENTS',
        ],
      },
    };
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/record-changes/context')) {
          return json({
            'baseVersion': 'v1',
            'student': student()..remove('navigation'),
          });
        }
        if (path.endsWith('/students/STU-1')) return json(student());
        if (path.endsWith('/students/filter')) return json([student()]);
        if (path.endsWith('/directory')) {
          return json({'guardians': [], 'studentCounts': {}});
        }
        if (path.endsWith('/medical-conditions/default')) {
          return json([
            {'id': 5, 'name': 'Asthma'},
            {'id': 6, 'name': 'Diabetes'},
          ]);
        }
        if (path.endsWith('/vaccinations/default')) {
          return json([
            {'id': 1, 'name': 'BCG'},
            {'id': 2, 'name': 'Polio'},
            {'id': 3, 'name': 'Measles'},
          ]);
        }
        if (path.endsWith('/documents')) return json({'documents': []});
        if (path.endsWith('/previous-school')) {
          savedSchoolHistory = true;
          return json(student());
        }
        if (path.endsWith('/documents/complete')) {
          completedDocuments = true;
          return json(student());
        }
        if (path.endsWith('/medical-condition') && request.method == 'PUT') {
          medicalUpdates.add(jsonDecode(request.body) as Map<String, dynamic>);
          return json(student());
        }
        if (path.endsWith('/STUDENT/STU-1/finances')) {
          if (request.method == 'PUT') {
            savedFinanceNote = jsonDecode(request.body)['note'] as String;
            financeVersion = 'reviewed-fees';
          }
          return json({
            'canEditAdjustments': true,
            'review': {
              'scheduleVersion': 'class-fees',
              'draftVersion': financeVersion,
              'termName': 'First Term',
              'placement': 'Basic 1 - Section 1',
              'feesPublished': true,
              'note': savedFinanceNote,
            },
          });
        }
        return json([]);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openStudentHousehold(
                context: context,
                api: api,
                school: 'SCHOOL',
                studentId: 'STU-1',
              ),
              child: const Text('Open household'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open household'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue application'));
    await tester.pumpAndSettle();
    expect(find.text('Step 5 of 8 — School History'), findsOneWidget);

    Finder step(int index) => find.byKey(Key('admission-drawer-step-$index'));
    Future<void> jump(int index) async {
      await tester.tap(step(index));
      await tester.pumpAndSettle();
    }

    expect(tester.widget<InkWell>(step(5)).onTap, isNull);
    expect(tester.getRect(step(7)).right, lessThanOrEqualTo(1600));
    await jump(2);
    expect(find.text('Step 3 of 8 — Medical'), findsOneWidget);
    await jump(4);
    expect(find.text('Step 5 of 8 — School History'), findsOneWidget);
    expect(medicalUpdates, isEmpty);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Step 6 of 8 — Documents'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Step 7 of 8 — Fees & Requirements'), findsOneWidget);
    expect(tester.widget<InkWell>(step(7)).onTap, isNull);

    final note = find.byKey(const Key('admission-finance-note'));
    await tester.ensureVisible(note);
    await tester.enterText(note, 'Discussed with the family');
    await jump(2);
    final peanuts = find.text('Peanuts');
    await tester.ensureVisible(peanuts);
    await tester.tap(peanuts);
    await tester.pumpAndSettle();
    expect(medicalUpdates, isEmpty);
    await jump(6);
    expect(find.text('Step 7 of 8 — Fees & Requirements'), findsOneWidget);
    expect(medicalUpdates.single['foodAllergies'], ['Peanuts']);
    expect(find.text('Discussed with the family'), findsOneWidget);

    await tester.tap(
      find.ancestor(
        of: find.text('Review & Submit'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Step 8 of 8 — Review & Submit'), findsOneWidget);
    expect(savedFinanceNote, 'Discussed with the family');
    Finder section(String title) => find.widgetWithText(Card, title);
    for (final (title, value) in [
      ('Basic Info', 'Staff referral'),
      ('Student Address', 'Accra'),
      ('Student Address', 'Accra Metropolitan'),
      ('Medical', 'O+'),
      ('Medical', 'Peanuts'),
      ('Medical', 'Diabetes'),
      ('Medical', 'Unanswered'),
      ('Medical', 'Yes'),
      ('Vaccinations', 'BCG'),
      ('Vaccinations', 'Vaccinated'),
      ('Vaccinations', 'Polio'),
      ('Vaccinations', 'Measles'),
      ('Documents', 'certificate.pdf'),
      ('Fees & Requirements', 'Discussed with the family'),
    ]) {
      expect(
        find.descendant(of: section(title), matching: find.text(value)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(
        of: section('Vaccinations'),
        matching: find.text('Unanswered'),
      ),
      findsNWidgets(2),
    );
    expect(section('School History'), findsOneWidget);
    final editMedical = find.descendant(
      of: section('Medical'),
      matching: find.text('Edit'),
    );
    await tester.ensureVisible(editMedical);
    await tester.tap(editMedical);
    await tester.pumpAndSettle();
    expect(find.text('Step 3 of 8 — Medical'), findsOneWidget);
    await jump(7);
    expect(find.text('Step 8 of 8 — Review & Submit'), findsOneWidget);
    expect(medicalUpdates, hasLength(1));

    versionedDraft = true;
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue application'));
    await tester.pumpAndSettle();
    expect(find.text('Step 7 of 8 — Fees & Requirements'), findsOneWidget);
    await jump(2);
    expect(find.text('Step 3 of 8 — Medical'), findsOneWidget);
    await jump(6);
    expect(find.text('Step 7 of 8 — Fees & Requirements'), findsOneWidget);
  });

  testWidgets(
    'inbox opens a student admission profile and refreshes after approval',
    (tester) async {
      wide(tester);
      var studentApproved = false;
      final admissions = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/STUDENT/STU-2/decision')) {
            expect(request.method, 'POST');
            expect(jsonDecode(request.body)['status'], 'APPROVED');
            studentApproved = true;
            return json({'status': 'APPROVED'});
          }
          if (path.endsWith('/students/STU-2')) {
            return json({
              'customStudentId': 'STU-2',
              'firstName': 'Sena',
              'householdId': 10,
              'createdAt': [2026, 12, 13, 14, 18, 5, 250080000],
              'status': studentApproved ? 'ACTIVE' : 'PENDING_APPROVAL',
            });
          }
          if (path.endsWith('/directory')) {
            expect(request.url.queryParameters['householdId'], '10');
            return json({'guardians': [], 'studentCounts': {}});
          }
          if (path.endsWith('/medical-conditions/default')) {
            return json([
              {'id': 1, 'name': 'Asthma'},
            ]);
          }
          if (path.endsWith('/vaccinations/default')) {
            return json([
              {'id': 1, 'name': 'BCG'},
            ]);
          }
          return json([]);
        }),
      );
      final approvals = ApprovalApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          expect(request.method, 'GET');
          return json({
            'pendingMyApproval': studentApproved ? 0 : 1,
            'myApprovals': [
              if (!studentApproved)
                {
                  'key': 'STUDENT_ADMISSION:2',
                  'entityId': 2,
                  'type': 'STUDENT_ADMISSION',
                  'customStudentId': 'STU-2',
                  'title': 'Student review · Sena',
                  'category': 'Admissions',
                  'status': 'PENDING_REVIEW',
                  'createdAt': [2026, 12, 12, 14, 18, 5, 250080000],
                  'submittedAt': '2026-12-14T09:00:00',
                },
            ],
          });
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ApprovalsScreen(
              schoolId: 'SCHOOL',
              repository: approvals,
              admissionsApi: admissions,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Student review · Sena'));
      await tester.pumpAndSettle();
      expect(find.text('Approval details'), findsNothing);
      expect(find.text('APPLIED DATE'), findsOneWidget);
      expect(find.text('12 Dec 2026'), findsOneWidget);
      expect(find.text('14 Dec 2026'), findsOneWidget);
      expect(find.text('13 Dec 2026'), findsNothing);
      for (final section in [
        'Medical Conditions & Allergies',
        'Vaccination Records',
      ]) {
        expect(
          find.descendant(
            of: find.widgetWithText(Card, section),
            matching: find.text('Unanswered'),
          ),
          findsOneWidget,
        );
      }
      final goToHousehold = find.descendant(
        of: find.ancestor(
          of: find.text('ACTIONS'),
          matching: find.byType(Card),
        ),
        matching: find.text('Go to Household'),
      );
      expect(goToHousehold, findsOneWidget);
      await tester.tap(goToHousehold);
      await tester.pumpAndSettle();
      expect(find.text('Household dashboard'), findsOneWidget);
      expect(find.text('Household 10'), findsOneWidget);
      expect(studentApproved, isFalse);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Approve Application'));
      await tester.tap(find.text('Approve Application'));
      await tester.pumpAndSettle();
      expect(studentApproved, isFalse);
      await tester.tap(find.text('Approve application'));
      await tester.pumpAndSettle();
      expect(studentApproved, isTrue);
      expect(goToHousehold, findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Student review · Sena'), findsNothing);
    },
  );

  for (final approve in [true, false]) {
    testWidgets(
      'review admission finances and ${approve ? 'approve' : 'reject'} the application',
      (tester) async {
        wide(tester);
        var status = 'PENDING_APPROVAL';
        var reviewVersion = '2026-12-13T08:00';
        var gradeId = 1;
        var withdrawals = 0;
        var saves = 0;
        var submissions = 0;
        String? financeVersion;
        var financeNote = '';
        List<dynamic> adjustments = [];
        Map<String, dynamic> finances() => {
          'canEditAdjustments': status == 'DRAFT',
          'canApprove': true,
          'review': {
            'scheduleVersion': 'schedule-$gradeId',
            'draftVersion': financeVersion,
            'feesPublished': true,
            'termName': 'First Term',
            'placement': 'Basic $gradeId - Section 1',
            'fees': [
              {'key': 'tuition', 'name': 'Tuition', 'amount': 900},
              {'key': 'activities', 'name': 'Activities', 'amount': 50},
            ],
            'requirements': [
              {'name': 'Exercise books', 'quantity': 4, 'unit': 'books'},
            ],
            'adjustments': adjustments,
            'note': financeNote,
          },
        };
        Map<String, dynamic> student() => {
          'customStudentId': 'STU-2',
          'admissionId': 'AD-1',
          'admissionReviewVersion': reviewVersion,
          'householdId': 10,
          'firstName': 'Sena',
          'lastName': 'Owusu',
          'dateOfBirth': '2020-12-16',
          'genderId': 2,
          'religion': {'id': 3, 'religionName': 'Christian'},
          'languageSpoken': ['English'],
          'gradeLevelId': gradeId,
          'schoolGradeLevelId': gradeId + 10,
          'gradeName': 'Basic $gradeId',
          'streamId': gradeId * 100 + 1,
          'streamName': 'Basic $gradeId - Section 1',
          'status': status,
        };
        final api = AdmissionsApiClient(
          accessToken: 'test',
          client: MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/STUDENT/STU-2/finances')) {
              if (request.method == 'PUT') {
                expect(status, 'DRAFT');
                final body = jsonDecode(request.body);
                expect(body['scheduleVersion'], 'schedule-$gradeId');
                adjustments = body['adjustments'] as List;
                financeNote = body['note'] as String;
                financeVersion = 'financial-review-v1';
              }
              return json(finances());
            }
            if (path.endsWith('/STUDENT/STU-2/withdraw')) {
              expect(status, 'PENDING_APPROVAL');
              expect(jsonDecode(request.body)['reviewVersion'], reviewVersion);
              withdrawals++;
              status = 'DRAFT';
              return json({'status': status});
            }
            if (path.endsWith('/record-changes/context')) {
              return json({'student': student(), 'baseVersion': 'v$saves'});
            }
            if (path.endsWith('/record-changes') && request.method == 'POST') {
              expect(status, 'DRAFT');
              final body = jsonDecode(request.body);
              expect(body['draftOnly'], true);
              expect(body['baseVersion'], 'v$saves');
              final basic = body['sections']['basic'];
              expect(basic['gradeLevelId'], 2);
              expect(basic['streamId'], 201);
              gradeId = 2;
              saves++;
              return json({'status': 'APPLIED'});
            }
            if (path.endsWith('/review/complete')) {
              expect(status, 'DRAFT');
              expect(gradeId, 2);
              expect(jsonDecode(request.body), {
                'financeDraftVersion': 'financial-review-v1',
                'approverIds': [19],
              });
              status = 'PENDING_APPROVAL';
              reviewVersion = '2026-12-13T09:00';
              submissions++;
              return json(student());
            }
            if (path.endsWith('/STUDENT/STU-2/approvers')) {
              return json({
                'approvers': [
                  {'id': 19, 'name': 'Kofi Reviewer', 'role': 'ADMINISTRATOR'},
                ],
                'selectedIds': [],
              });
            }
            if (path.endsWith('/STUDENT/STU-2/decision')) {
              final body = jsonDecode(request.body);
              expect(status, 'PENDING_APPROVAL');
              expect(body['reviewVersion'], reviewVersion);
              if (body['status'] == 'REJECTED') {
                expect(body['note'], 'Please verify the surcharge');
                status = 'WITHDRAWN';
              } else {
                expect(body['status'], 'APPROVED');
                expect(body['note'], 'Confirmed the requested adjustments');
                status = 'ACTIVE';
              }
              return json({'status': body['status']});
            }
            if (path.endsWith('/students/STU-2') ||
                path.endsWith('/documents/complete')) {
              return json(student());
            }
            if (path.endsWith('/api/grade-levels/school/SCHOOL')) {
              return json([
                {'gradeLevelId': 1, 'gradeName': 'Basic 1', 'id': 11},
                {'gradeLevelId': 2, 'gradeName': 'Basic 2', 'id': 12},
              ]);
            }
            if (path.endsWith('/streams')) {
              final grade = request.url.queryParameters['gradeLevelId'] == '11'
                  ? 1
                  : 2;
              return json([
                {'id': grade * 100 + 1, 'name': 'Basic $grade - Section 1'},
              ]);
            }
            return json([]);
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => openStudentAdmissionProfile(
                    context: context,
                    api: api,
                    school: 'SCHOOL',
                    studentId: 'STU-2',
                  ),
                  child: const Text('Open application'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open application'));
        await tester.pumpAndSettle();
        expect(find.text('Approve Application'), findsOneWidget);
        final editStudentInfo = find.descendant(
          of: find
              .ancestor(
                of: find.text('Student Information'),
                matching: find.byType(Card),
              )
              .first,
          matching: find.text('Edit'),
        );
        await tester.ensureVisible(editStudentInfo);
        await tester.tap(editStudentInfo);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Back').last);
        await tester.pumpAndSettle();
        expect(withdrawals, 0);
        await tester.tap(editStudentInfo);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Withdraw and edit'));
        await tester.pumpAndSettle();
        expect(withdrawals, 1);
        expect(find.text('Edit student application'), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('admission-grade')),
            matching: find.byType(DropdownButton<int>),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Basic 2').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save draft'));
        await tester.pumpAndSettle();
        expect(
          find.text('Select a section in the chosen grade.'),
          findsWidgets,
        );
        expect(saves, 0);
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('admission-section-2')),
            matching: find.byType(DropdownButton<int>),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Basic 2 - Section 1').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save draft'));
        await tester.pumpAndSettle();
        expect(saves, 1);
        expect(submissions, 0);
        expect(find.text('Approve Application'), findsNothing);
        expect(find.text('Basic 2 - Section 1'), findsWidgets);

        await tester.tap(find.text('Edit Application'));
        await tester.pumpAndSettle();
        expect(find.text('Withdraw and edit'), findsNothing);
        await tester.tap(
          find.widgetWithText(FilledButton, 'Fees & Requirements'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Exercise books'), findsWidgets);
        expect(find.text('GH₵ 950.00'), findsWidgets);

        Future<void> addAdjustment(
          String amount,
          String reason, {
          bool surcharge = false,
        }) async {
          final add = find.text('Add discount or surcharge');
          await tester.ensureVisible(add);
          await tester.tap(add);
          await tester.pumpAndSettle();
          if (surcharge) {
            await tester.tap(find.text('Discount').last);
            await tester.pumpAndSettle();
            await tester.tap(find.text('Surcharge').last);
            await tester.pumpAndSettle();
          }
          await tester.enterText(
            find.byKey(const Key('admission-adjustment-amount')),
            amount,
          );
          await tester.enterText(
            find.byKey(const Key('admission-adjustment-reason')),
            reason,
          );
          await tester.tap(find.text('Add adjustment'));
          await tester.pumpAndSettle();
        }

        await addAdjustment('100', 'Sibling discount');
        await addAdjustment(
          '25.50',
          'Additional tuition materials',
          surcharge: true,
        );
        final note = find.byKey(const Key('admission-finance-note'));
        await tester.ensureVisible(note);
        await tester.enterText(note, 'Discussed with the family');
        await tester.tap(find.widgetWithText(FilledButton, 'Review & Submit'));
        await tester.pumpAndSettle();
        expect(financeNote, 'Discussed with the family');
        expect(adjustments, [
          {'feeKey': 'tuition', 'amount': -100, 'note': 'Sibling discount'},
          {
            'feeKey': 'tuition',
            'amount': 25.5,
            'note': 'Additional tuition materials',
          },
        ]);
        expect(find.text('GH₵ 875.50'), findsOneWidget);
        await tester.tap(
          find.widgetWithText(FilledButton, 'Submit for approval'),
        );
        await tester.pumpAndSettle();
        final approvers = find.byKey(const Key('admission-approvers-dropdown'));
        await tester.tap(approvers);
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(CheckboxListTile, 'Kofi Reviewer'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Send for approval'));
        await tester.pumpAndSettle();
        expect(withdrawals, 1);
        expect(saves, 1);
        expect(submissions, 1);
        expect(find.text('Approve Application'), findsOneWidget);
        expect(find.text('Basic 2 - Section 1'), findsWidgets);
        expect(find.text('GH₵ 875.50'), findsOneWidget);
        expect(find.text('Sibling discount'), findsOneWidget);
        expect(find.text('Additional tuition materials'), findsOneWidget);
        expect(find.text('Discussed with the family'), findsOneWidget);
        await tester.tap(
          find.text(approve ? 'Approve Application' : 'Reject Application'),
        );
        await tester.pumpAndSettle();
        if (!approve) {
          await tester.tap(find.text('Reject application'));
          await tester.pumpAndSettle();
          expect(find.text('Enter a note before continuing.'), findsOneWidget);
        }
        await tester.enterText(
          find.widgetWithText(
            TextField,
            approve
                ? 'Decision note (optional)'
                : 'Reason for rejection (required)',
          ),
          approve
              ? 'Confirmed the requested adjustments'
              : 'Please verify the surcharge',
        );
        await tester.tap(
          find.text(approve ? 'Approve application' : 'Reject application'),
        );
        await tester.pumpAndSettle();
        expect(status, approve ? 'ACTIVE' : 'WITHDRAWN');
        expect(
          find.text(approve ? 'Total at approval' : 'Application rejected.'),
          findsOneWidget,
        );
        expect(find.text('GH₵ 875.50'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'admission automatically includes group adjustments and both administrators can record exemptions',
    (tester) async {
      wide(tester);
      var status = 'DRAFT';
      var reviewVersion = 'review-1';
      String? financeVersion;
      var financeSaves = 0;
      var reviewerEdits = 0;
      var approved = false;
      Map<int, String> exemptions = {};

      Map<String, dynamic> group(
        int id,
        String name,
        String type,
        int amount,
      ) => {
        'applicationId': id,
        'name': name,
        'target': 'All enrolled students',
        'adjustmentType': type,
        'amount': amount,
        if (exemptions.containsKey(id))
          'exemption': {'applicationId': id, 'reason': exemptions[id]},
      };
      Map<String, dynamic> finances() => {
        'canEditAdjustments': status == 'DRAFT',
        'canEditGroupAdjustments': status != 'ACTIVE',
        'canApprove': status == 'PENDING_APPROVAL',
        'canWithdraw': status == 'DRAFT',
        'canDecide': status == 'PENDING_APPROVAL',
        'review': {
          'scheduleVersion': 'schedule-group',
          'draftVersion': financeVersion,
          'termName': 'First Term',
          'placement': 'Basic 1 - Section 1',
          'feesPublished': true,
          'fees': [
            {'key': 'tuition', 'name': 'Tuition', 'amount': 900},
            {'key': 'activities', 'name': 'Activities', 'amount': 50},
          ],
          'requirements': [],
          'adjustments': [],
          'groupAdjustments': [
            group(21, 'Tuition support', 'DISCOUNT', -90),
            group(22, 'GES contribution', 'SURCHARGE', 40),
          ],
          'note': '',
        },
      };
      Map<String, dynamic> student() => {
        'customStudentId': 'STU-2',
        'admissionId': 'AD-1',
        'admissionReviewVersion': reviewVersion,
        'householdId': 10,
        'firstName': 'Sena',
        'lastName': 'Owusu',
        'dateOfBirth': '2020-12-16',
        'genderId': 2,
        'religion': {'id': 3, 'religionName': 'Christian'},
        'languageSpoken': ['English'],
        'gradeLevelId': 1,
        'schoolGradeLevelId': 11,
        'gradeName': 'Basic 1',
        'streamId': 101,
        'streamName': 'Basic 1 - Section 1',
        'status': status,
      };
      void saveExemptions(Map<String, dynamic> body) {
        expect(body['scheduleVersion'], 'schedule-group');
        expect(body['draftVersion'], financeVersion);
        exemptions = {
          for (final entry in body['groupExemptions'] as List)
            entry['applicationId'] as int: entry['reason'] as String,
        };
        financeVersion = 'finance-${++financeSaves}';
      }

      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/STUDENT/STU-2/finances/group-exemptions')) {
            expect(status, 'PENDING_APPROVAL');
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['reviewVersion'], reviewVersion);
            saveExemptions(body);
            reviewVersion = 'review-${++reviewerEdits + 1}';
            return json(finances());
          }
          if (path.endsWith('/STUDENT/STU-2/finances')) {
            if (request.method == 'PUT') {
              expect(status, 'DRAFT');
              saveExemptions(jsonDecode(request.body) as Map<String, dynamic>);
            }
            return json(finances());
          }
          if (path.endsWith('/STUDENT/STU-2/approvers')) {
            return json({
              'approvers': [
                {'id': 19, 'name': 'Kofi Reviewer', 'role': 'ADMINISTRATOR'},
              ],
              'selectedIds': [],
            });
          }
          if (path.endsWith('/review/complete')) {
            expect(
              jsonDecode(request.body)['financeDraftVersion'],
              financeVersion,
            );
            expect(exemptions, {22: 'Already contributed'});
            status = 'PENDING_APPROVAL';
            return json(student());
          }
          if (path.endsWith('/STUDENT/STU-2/decision')) {
            expect(jsonDecode(request.body)['reviewVersion'], reviewVersion);
            expect(jsonDecode(request.body)['status'], 'APPROVED');
            expect(exemptions, {
              21: 'Discount declined',
              22: 'Already contributed',
            });
            status = 'ACTIVE';
            approved = true;
            return json({'status': 'APPROVED'});
          }
          if (path.endsWith('/record-changes/context')) {
            return json({'student': student(), 'baseVersion': 'record-1'});
          }
          if (path.endsWith('/students/STU-2') ||
              path.endsWith('/documents/complete')) {
            return json(student());
          }
          if (path.endsWith('/api/grade-levels/school/SCHOOL')) {
            return json([
              {'gradeLevelId': 1, 'gradeName': 'Basic 1', 'id': 11},
            ]);
          }
          if (path.endsWith('/streams')) {
            return json([
              {'id': 101, 'name': 'Basic 1 - Section 1'},
            ]);
          }
          return json([]);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openStudentAdmissionProfile(
                  context: context,
                  api: api,
                  school: 'SCHOOL',
                  studentId: 'STU-2',
                ),
                child: const Text('Open application'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open application'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit Application'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Fees & Requirements'),
      );
      await tester.pumpAndSettle();
      expect(find.text('GH₵ 900.00'), findsWidgets);
      Future<void> remove(int applicationId, String reason) async {
        final button = find
            .byKey(ValueKey('admission-group-exemption-$applicationId'))
            .last;
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove adjustment'));
        await tester.pumpAndSettle();
        expect(find.text('Enter a reason.'), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('group-exemption-reason')),
          reason,
        );
        await tester.tap(find.text('Remove adjustment'));
        await tester.pumpAndSettle();
      }

      await remove(22, 'Already contributed');
      expect(exemptions, {22: 'Already contributed'});
      expect(find.text('GH₵ 860.00'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Review & Submit'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Already contributed'), findsWidgets);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Submit for approval'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('admission-approvers-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Kofi Reviewer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send for approval'));
      await tester.pumpAndSettle();
      expect(status, 'PENDING_APPROVAL');
      expect(find.text('GH₵ 860.00'), findsOneWidget);
      await remove(21, 'Discount declined');
      expect(reviewerEdits, 1);
      expect(find.textContaining('Discount declined'), findsOneWidget);
      await tester.tap(find.text('Approve Application'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approve application'));
      await tester.pumpAndSettle();
      expect(approved, isTrue);
      expect(find.text('Total at approval'), findsOneWidget);
      expect(find.text('GH₵ 950.00'), findsNWidgets(2));
      expect(
        find.byKey(const ValueKey('admission-group-exemption-21')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pending guardian inbox row opens their profile with both decisions',
    (tester) async {
      wide(tester);
      var rejected = false;
      final admissions = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/GUARDIAN/GUA-1/decision')) {
            expect(request.method, 'POST');
            expect(jsonDecode(request.body), {'status': 'REJECTED'});
            rejected = true;
            return json({'status': 'REJECTED'});
          }
          expect(path, endsWith('/guardians/GUA-1'));
          return json({
            'customGuardianId': 'GUA-1',
            'firstName': 'Harriet',
            'lastName': 'Owusu',
            'status': rejected ? 'REJECTED' : 'PENDING_REVIEW',
          });
        }),
      );
      final approvals = ApprovalApiClient(
        accessToken: 'test',
        client: MockClient(
          (request) async => json({
            'pendingMyApproval': rejected ? 0 : 1,
            'myApprovals': [
              if (!rejected)
                {
                  'key': 'GUARDIAN_ADMISSION:1',
                  'entityId': 1,
                  'type': 'ADMISSION_REVIEW',
                  'sourcePage': 'admissions',
                  'customGuardianId': 'GUA-1',
                  'title': 'Guardian review · Harriet Owusu',
                  'category': 'Admissions',
                  'status': 'PENDING_REVIEW',
                },
            ],
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ApprovalsScreen(
              schoolId: 'SCHOOL',
              repository: approvals,
              admissionsApi: admissions,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardian review · Harriet Owusu'));
      await tester.pumpAndSettle();
      expect(find.text('Approval details'), findsNothing);
      expect(find.text('Guardian profile'), findsOneWidget);
      expect(find.text('Personal information'), findsOneWidget);
      expect(find.text('Approve guardian'), findsOneWidget);
      await tester.tap(find.text('Reject guardian'));
      await tester.pumpAndSettle();
      expect(rejected, isFalse);
      await tester.tap(find.text('Confirm rejection'));
      await tester.pumpAndSettle();
      expect(rejected, isTrue);
      expect(find.text('Rejected'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Guardian review · Harriet Owusu'), findsNothing);
    },
  );

  testWidgets(
    'household directory combines submitted guardian and student counts',
    (tester) async {
      wide(tester);
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient(
          (_) async => json({
            'guardians': [
              {
                'customGuardianId': 'GUA-1',
                'firstName': 'Harriet',
                'householdId': 10,
                'status': 'PENDING_REVIEW',
                'isPrimary': true,
              },
              {
                'customGuardianId': 'GUA-2',
                'firstName': 'Abena',
                'householdId': 10,
                'status': 'DRAFT',
              },
            ],
            'studentCounts': {'10': 2},
            'pendingStudentCounts': {'10': 1},
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HouseholdsGuardiansScreen(customSchoolId: 'SCHOOL', api: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 pending reviews'), findsOneWidget);
    },
  );

  testWidgets('guardian admission saves a birthday without a year', (
    tester,
  ) async {
    wide(tester);
    final savedBirthdays = <String>[];
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'POST' && path.endsWith('/guardians') ||
            request.method == 'PUT' && path.endsWith('/basic-info')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          savedBirthdays.add(body['dob'] as String);
          return json({
            ...body,
            'customGuardianId': 'GUA-1',
            'householdId': 10,
            'admissionId': 'ADM-1',
          });
        }
        if (path.endsWith('/genders')) {
          return json([
            {'id': 2, 'name': 'Female'},
          ]);
        }
        if (path.endsWith('/nationalities')) {
          return json([
            {'id': 1, 'name': 'Ghanaian', 'countryId': '1'},
          ]);
        }
        if (path.endsWith('/religions')) {
          return json([
            {'id': 1, 'name': 'Christianity'},
          ]);
        }
        if (path.endsWith('/languages')) {
          return json([
            {'id': 1, 'name': 'English'},
          ]);
        }
        if (path.endsWith('/directory')) {
          return json({'guardians': [], 'studentCounts': {}});
        }
        return json({'content': []});
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: AdmissionsScreen(customSchoolId: 'SCHOOL', api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start Admission'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New household'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add guardian').first);
    await tester.pumpAndSettle();

    Future<void> select(Finder field, String option) async {
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    Future<void> enter(String label, String value) async {
      final field = find.widgetWithText(TextField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }

    final day = find.byKey(const Key('guardian-birth-day'));
    final month = find.byKey(const Key('guardian-birth-month'));
    final year = find.byKey(const Key('guardian-birth-year'));
    expect(tester.state<FormFieldState<int>>(day).value, isNull);
    expect(tester.state<FormFieldState<int>>(month).value, isNull);
    expect(tester.widget<TextField>(year).controller!.text, isEmpty);
    await select(
      find.widgetWithText(DropdownButtonFormField<String>, 'Title'),
      'Ms.',
    );
    await tester.tap(find.text('Female'));
    await enter('First name', 'Ama');
    await enter('Last name', 'Mensah');
    await select(day, '11');
    await select(month, 'May');
    await select(
      find.widgetWithText(DropdownButtonFormField<int>, 'Nationality'),
      'Ghanaian',
    );
    await select(
      find.widgetWithText(DropdownButtonFormField<int>, 'Religion'),
      'Christianity',
    );
    await tester.ensureVisible(find.text('English'));
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(year);
    await tester.enterText(year, '19');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(savedBirthdays, isEmpty);
    expect(
      find.text('Enter a four-digit year or leave it blank.'),
      findsWidgets,
    );

    await tester.ensureVisible(year);
    await tester.enterText(year, '');
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a four-digit year or leave it blank.'),
      findsNothing,
    );
    expect(savedBirthdays, isEmpty);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(savedBirthdays, ['--05-11']);

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(tester.state<FormFieldState<int>>(day).value, 11);
    expect(tester.state<FormFieldState<int>>(month).value, 5);
    expect(tester.widget<TextField>(year).controller!.text, isEmpty);
    await tester.ensureVisible(year);
    await tester.enterText(year, '1980');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(savedBirthdays, ['--05-11', '1980-05-11']);
  });

  testWidgets('guardian can leave email and proof of identity blank', (
    tester,
  ) async {
    wide(tester);
    Map<String, dynamic>? savedContact;
    Map<String, dynamic>? savedProof;
    final guardian = {
      'customGuardianId': 'GUA-1',
      'householdId': 10,
      'firstName': 'Ama',
      'lastName': 'Mensah',
      'isPrimary': true,
      'contactInfo': {
        'personalPhoneNumber': ['0244000000'],
        'phoneNetworks': ['MTN'],
        'email': 'ama@example.test',
      },
    };
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/students/STU-1')) {
          return json({'customStudentId': 'STU-1', 'householdId': 10});
        }
        if (path.endsWith('/directory')) {
          return json({
            'guardians': [guardian],
            'studentCounts': {},
          });
        }
        if (path.endsWith('/guardians/GUA-1')) return json(guardian);
        if (request.method == 'PUT' && path.endsWith('/contact-info')) {
          savedContact = jsonDecode(request.body) as Map<String, dynamic>;
          return json(guardian);
        }
        if (request.method == 'PUT' && path.endsWith('/proof-of-id')) {
          savedProof = jsonDecode(request.body) as Map<String, dynamic>;
          return json(guardian);
        }
        return json([]);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openStudentHousehold(
                context: context,
                api: api,
                school: 'SCHOOL',
                studentId: 'STU-1',
              ),
              child: const Text('Open household'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open household'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More guardian actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit guardian'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admission-drawer-step-1')));
    await tester.pumpAndSettle();

    expect(find.text('EMAIL ADDRESSES (OPTIONAL)'), findsOneWidget);
    final email = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Primary email address',
    );
    await tester.ensureVisible(email);
    await tester.enterText(email, 'invalid-email');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsWidgets);
    expect(savedContact, isNull);

    await tester.ensureVisible(email);
    await tester.enterText(email, '');
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsNothing);
    await tester.tap(find.byKey(const Key('admission-drawer-step-3')));
    await tester.pumpAndSettle();

    expect(find.text('PROOF OF IDENTITY (OPTIONAL)'), findsOneWidget);
    final idNumber = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == 'ID number',
    );
    await tester.enterText(idNumber, 'TEST-ONLY');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Select the ID type.'), findsWidgets);
    expect(savedContact, isNull);
    expect(savedProof, isNull);

    await tester.enterText(idNumber, '');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(savedContact?['personalPhoneNumber'], ['0244000000']);
    expect(savedContact?['email'], isNull);
    expect(savedContact?['emails'], isEmpty);
    expect(savedProof, {'skipped': true});
  });

  for (final count in [1, 3]) {
    testWidgets('shows and explicitly selects all $count household addresses', (
      tester,
    ) async {
      Map<String, dynamic>? submitted;
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/context')) {
            return json({
              'baseVersion': 'v1',
              'student': {
                'customStudentId': 'STU-1',
                'householdId': 10,
                'status': 'DRAFT',
              },
            });
          }
          if (request.url.path.endsWith('/addresses')) {
            return json([
              ...List.generate(count, (i) => address(i + 1)),
              {
                ...address(count),
                'id': 20,
                'ownerId': 'STU-2',
                'ownerName': 'Another household member',
                'streetName': '  street   $count ',
              },
            ]);
          }
          if (request.url.path.endsWith('/preview')) {
            return json({'requiresApproval': false, 'before': {}});
          }
          if (request.method == 'POST') {
            submitted = jsonDecode(request.body);
            return json({'status': 'APPLIED'});
          }
          return json([]);
        }),
      );
      await editor(tester, api);
      for (var id = 1; id <= count; id++) {
        expect(find.text('Guardian $id'), findsNothing);
        expect(find.text('$id · Street $id · Town $id'), findsOneWidget);
      }
      expect(find.text('Another household member'), findsNothing);
      expect(find.byType(RadioListTile<int>), findsNWidgets(count));
      expect(find.text('Enter another address'), findsOneWidget);
      final tile = tester.widget<RadioListTile<int>>(
        find.byKey(ValueKey('household-address-$count')),
      );
      expect(tile.groupValue, isNull);
      await tester.tap(find.byKey(ValueKey('household-address-$count')));
      await tester.pumpAndSettle();
      expect(find.text('Reason for this change'), findsNothing);
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(submitted?['sections']['address'], {
        'useHouseholdAddress': true,
        'householdAddressId': count,
      });
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('typed city saves without a suggestion and hydrates on reopen', (
    tester,
  ) async {
    final savedAddress = <String, dynamic>{
      'regionId': 1,
      'districtId': 2,
      'cityId': 3,
      'cityName': 'Accra',
      'houseNumber': '10',
      'streetName': 'Main Street',
      'ghanaPostAddress': 'GA-100',
      'additionalDirection': 'Near school',
      'howLongStayedInCurrentAddress': '1-3 years',
    };
    Map<String, dynamic>? submitted;
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/context')) {
          return json({
            'baseVersion': 'v1',
            'student': {
              'customStudentId': 'STU-1',
              'householdId': 10,
              'status': 'DRAFT',
              'address': savedAddress,
            },
          });
        }
        if (path.endsWith('/addresses')) return json([address(1)]);
        if (path.endsWith('/regions')) {
          return json([
            {'id': 1, 'name': 'Region'},
          ]);
        }
        if (path.endsWith('/districts')) {
          return json([
            {'id': 2, 'name': 'District'},
          ]);
        }
        if (path.endsWith('/preview')) {
          return json({'requiresApproval': false, 'before': {}});
        }
        if (request.method == 'POST') {
          submitted = jsonDecode(request.body);
          return json({'status': 'APPLIED'});
        }
        return json([]);
      }),
    );
    await editor(tester, api);
    final street = find.widgetWithText(TextField, 'Street name (optional)');
    await tester.ensureVisible(street);
    await tester.enterText(street, '   ');
    final city = find.widgetWithText(TextField, 'City / town');
    await tester.ensureVisible(city);
    await tester.enterText(city, 'My New Town');
    await tester.pumpAndSettle();
    expect(find.text('Reason for this change'), findsNothing);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final payload = Map<String, dynamic>.from(
      submitted?['sections']['address'],
    );
    expect(payload['streetName'], '');
    expect(payload.containsKey('gpsLatitude'), isFalse);
    expect(payload.containsKey('gpsLongitude'), isFalse);
    expect(payload['cityName'], 'My New Town');
    expect(payload.containsKey('cityId'), false);
    savedAddress.remove('cityId');
    savedAddress.addAll(payload);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'City / town'))
          .controller!
          .text,
      'My New Town',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('draft grade changes require a section and save both IDs', (
    tester,
  ) async {
    Map<String, dynamic>? submitted;
    final api = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/record-changes/context')) {
          return json({
            'baseVersion': 'v1',
            'student': {
              'customStudentId': 'STU-1',
              'householdId': 10,
              'status': 'DRAFT',
              'firstName': 'Ama',
              'lastName': 'Mensah',
              'dateOfBirth': '2016-02-03',
              'gradeLevelId': 1,
              'schoolGradeLevelId': 11,
              'streamId': 101,
              'genderId': 2,
              'religion': {'id': 3, 'religionName': 'Christian'},
              'languageSpoken': ['English'],
              'admissionSource': 'PARENT_GUARDIAN_REFERRAL',
            },
          });
        }
        if (path.endsWith('/api/grade-levels/school/SCHOOL')) {
          return json([
            {'gradeLevelId': 1, 'gradeName': 'Basic 1', 'id': 11},
            {'gradeLevelId': 2, 'gradeName': 'Basic 2', 'id': 12},
          ]);
        }
        if (path.endsWith('/streams')) {
          return json(
            request.url.queryParameters['gradeLevelId'] == '11'
                ? [
                    {'id': 101, 'name': 'Basic 1 - Section 1'},
                  ]
                : [
                    {'id': 201, 'name': 'Basic 2 - Section 1'},
                  ],
          );
        }
        if (path.endsWith('/genders')) {
          return json([
            {'id': 2, 'name': 'Female'},
          ]);
        }
        if (path.endsWith('/religions')) {
          return json([
            {'id': 3, 'name': 'Christian'},
          ]);
        }
        if (path.endsWith('/languages')) {
          return json([
            {'id': 4, 'name': 'English'},
          ]);
        }
        if (path.endsWith('/record-changes/preview')) {
          return json({'requiresApproval': false, 'before': {}});
        }
        if (path.endsWith('/record-changes') && request.method == 'POST') {
          submitted = jsonDecode(request.body) as Map<String, dynamic>;
          return json({'status': 'APPLIED'});
        }
        return json([]);
      }),
    );

    await editor(tester, api, initialStep: 0);
    expect(find.text('Basic 1 - Section 1'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('admission-grade')),
        matching: find.byType(DropdownButton<int>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Basic 2').last);
    await tester.pumpAndSettle();
    expect(find.text('Basic 1 - Section 1'), findsNothing);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Select a section in the chosen grade.'), findsWidgets);
    expect(find.text('Reason for this change'), findsNothing);
    expect(submitted, isNull);
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('admission-section-2')),
        matching: find.byType(DropdownButton<int>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Basic 2 - Section 1').last);
    await tester.pumpAndSettle();

    final source = find.byKey(const Key('admission-source'));
    expect(source, findsOneWidget);
    expect(
      tester.widget<DropdownButtonFormField<String>>(source).initialValue,
      'PARENT_GUARDIAN_REFERRAL',
    );
    await tester.ensureVisible(source);
    await tester.pumpAndSettle();
    await tester.tap(source);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Please specify *'),
      'Neighbourhood banner',
    );
    expect(find.text('Reason for this change'), findsNothing);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    final basic = Map<String, dynamic>.from(
      submitted?['sections']['basic'] as Map,
    );
    expect(basic['gradeLevelId'], 2);
    expect(basic['streamId'], 201);
    expect(basic['admissionSource'], 'OTHER');
    expect(basic['admissionSourceOther'], 'Neighbourhood banner');
    expect(tester.takeException(), isNull);
  });

  testWidgets('requester can open the household from a pending application', (
    tester,
  ) async {
    wide(tester);
    final admissions = AdmissionsApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/students/STU-REQ')) {
          return json({
            'customStudentId': 'STU-REQ',
            'householdId': 25,
            'admissionId': 'AD-5',
            'firstName': 'Ama',
            'status': 'PENDING_APPROVAL',
          });
        }
        if (path.endsWith('/STUDENT/STU-REQ/finances')) {
          return json({'canDecide': false, 'canWithdraw': true});
        }
        if (path.endsWith('/directory')) {
          expect(request.url.queryParameters['householdId'], '25');
          return json({'guardians': [], 'studentCounts': {}});
        }
        if (path.endsWith('/students/filter')) {
          expect(jsonDecode(request.body)['householdId'], 25);
          return json([]);
        }
        expect(request.method, 'GET');
        return json([]);
      }),
    );
    final approvals = ApprovalApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        return json({
          'pendingMyRequests': 1,
          'myRequests': [
            {
              'key': 'STUDENT_ADMISSION:5',
              'entityId': 5,
              'type': 'STUDENT_ADMISSION',
              'customStudentId': 'STU-REQ',
              'title': 'Student review · Ama',
              'category': 'Admissions',
              'status': 'PENDING_REVIEW',
              'canWithdraw': true,
            },
          ],
        });
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(
            schoolId: 'SCHOOL',
            repository: approvals,
            admissionsApi: admissions,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('My requests'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More request actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View application'));
    await tester.pumpAndSettle();
    expect(find.text('Approve Application'), findsNothing);
    expect(find.text('Edit Application'), findsOneWidget);
    final goToHousehold = find.descendant(
      of: find.ancestor(of: find.text('ACTIONS'), matching: find.byType(Card)),
      matching: find.text('Go to Household'),
    );
    expect(goToHousehold, findsOneWidget);
    await tester.tap(goToHousehold);
    await tester.pumpAndSettle();
    expect(find.text('Household dashboard'), findsOneWidget);
    expect(find.text('Household 25'), findsOneWidget);
  });

  testWidgets(
    'admissions update across clients and every column sorts both ways',
    (tester) async {
      wide(tester);
      var added = false;
      var loads = 0;
      final rows = [
        {
          'customStudentId': 'A',
          'firstName': 'Amy',
          'guardianName': 'Alice',
          'gradeLevelName': 'Basic 1',
          'personType': 'APPLICANT',
          'createdAt': [2026, 8, 28, 14, 18, 5, 250080000],
          'status': 'ACTIVE',
        },
        {
          'customStudentId': 'Z',
          'firstName': 'Zoe',
          'guardianName': 'Zack',
          'gradeLevelName': 'KG1',
          'personType': 'STUDENT',
          'createdAt': '2026-08-28T08:00:00',
          'status': 'DRAFT',
        },
      ];
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          if (request.url.path.contains('current-term')) {
            return json({
              'id': 1,
              'startDate': '2026-08-25',
              'endDate': '2026-12-11',
            });
          }
          loads++;
          expect(request.url.queryParameters['termId'], '1');
          expect(request.url.queryParameters, isNot(contains('startDate')));
          expect(request.url.queryParameters, isNot(contains('endDate')));
          return json({
            'content': [
              ...rows,
              if (added)
                {
                  'customStudentId': 'N',
                  'firstName': 'New Student',
                  'createdAt': '2026-12-12',
                  'status': 'DRAFT',
                },
            ],
          });
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: AdmissionsScreen(customSchoolId: 'SCHOOL', api: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in [
        'Applicant',
        'Guardian',
        'Applying for',
        'Type',
        'Applied',
        'Status',
      ]) {
        for (final ascending in [true, false]) {
          await tester.tap(find.byKey(ValueKey('sort-$label')));
          await tester.pumpAndSettle();
          final ay = tester
              .getTopLeft(find.byKey(const ValueKey('admission-row-A')))
              .dy;
          final zy = tester
              .getTopLeft(find.byKey(const ValueKey('admission-row-Z')))
              .dy;
          expect(
            ay < zy,
            label == 'Applied' ? !ascending : ascending,
            reason: '$label ascending=$ascending',
          );
        }
      }
      final otherClient = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          added = true;
          return json({'customStudentId': 'N'});
        }),
      );
      await otherClient.createStudent(
        customSchoolId: 'SCHOOL',
        householdId: 10,
        body: {},
      );
      await tester.pumpAndSettle();
      expect(find.text('New Student'), findsOneWidget);
      expect(loads, 2);
      await otherClient.createStudent(
        customSchoolId: 'OTHER',
        householdId: 10,
        body: {},
      );
      await tester.pumpAndSettle();
      expect(loads, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'active student document removal is one pending request, with undo',
    (tester) async {
      final posts = <Map<String, dynamic>>[];
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          final path = request.url.path;
          expect(request.method, isNot('DELETE'));
          if (path.endsWith('/context')) {
            return json({
              'student': {
                'customStudentId': 'STU-1',
                'householdId': 10,
                'status': 'ACTIVE',
              },
              'baseVersion': 'v1',
              'approvers': [
                {'id': 9, 'name': 'Head Teacher'},
              ],
            });
          }
          if (request.method == 'POST') {
            posts.add(jsonDecode(request.body));
            if (path.endsWith('/preview')) {
              return json({'requiresApproval': true, 'before': {}});
            }
            expect(path, endsWith('/record-changes'));
            return json({'status': 'PENDING_APPROVAL'});
          }
          return json({
            'documents': [
              {
                'documentId': 'D1',
                'documentType': 'PHOTO',
                'fileName': 'student.jpg',
                'fileUrl': 'existing',
                'status': 'ACTIVE',
              },
            ],
          });
        }),
      );
      await editor(tester, api, initialStep: 5);
      await tester.tap(find.text('Remove photo'));
      await tester.pumpAndSettle();
      expect(find.text('Removal proposed'), findsOneWidget);
      expect(find.text('student.jpg'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Removal proposed'), findsNothing);
      expect(posts, isEmpty);
      await tester.tap(find.text('Remove photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('student-edit-reason')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Updated document').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review changes'));
      await tester.pumpAndSettle();
      expect(posts, hasLength(1));
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.text('Submit for approval'));
      await tester.pumpAndSettle();
      expect(posts, hasLength(2));
      expect(posts.last, posts.first);
      expect(posts.last['sections']['documents']['PHOTO'], {
        'action': 'remove',
      });
      expect(posts.last['approverId'], 9);
    },
  );

  testWidgets(
    'draft admission asks for a reason only when replacing or removing a document',
    (tester) async {
      var uploaded = false;
      final uploads = <String>[];
      String? removalReason;
      const channel = MethodChannel('miguelruivo.flutter.plugins.filepicker');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => [
          {
            'name': 'draft-certificate.pdf',
            'size': 4,
            'bytes': Uint8List.fromList([1, 2, 3, 4]),
            'path': '/test/draft-certificate.pdf',
          },
        ],
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/context')) {
            return json({
              'student': {
                'customStudentId': 'STU-1',
                'householdId': 10,
                'status': 'DRAFT',
              },
            });
          }
          if (request.method == 'POST') {
            uploads.add(request.body);
            uploaded = true;
            return json('uploaded');
          }
          if (request.method == 'DELETE') {
            removalReason = request.url.queryParameters['changeReason'];
            uploaded = false;
            return json({});
          }
          return json({
            'documents': [
              if (uploaded)
                {
                  'documentId': 'D1',
                  'documentType': 'BIRTH_CERTIFICATE',
                  'fileName': 'draft-certificate.pdf',
                  'fileUrl': 'stored-file',
                  'status': 'ACTIVE',
                },
            ],
          });
        }),
      );
      await editor(tester, api, initialStep: 5);
      await tester.tap(find.text('Upload').at(1));
      await tester.pumpAndSettle();
      expect(find.text('Reason for this change'), findsNothing);
      expect(find.text('draft-certificate.pdf'), findsOneWidget);
      expect(uploads.single, isNot(contains('changeReason')));

      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.byKey(const Key('document-edit-reason')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Describe the reason'),
        'Upload a clearer copy',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(uploads, hasLength(2));
      expect(uploads.last, contains('changeReason'));
      expect(uploads.last, contains('Upload a clearer copy'));

      await tester.tap(find.byTooltip('Remove document'));
      await tester.pumpAndSettle();
      expect(uploaded, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.byKey(const Key('document-edit-reason')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Describe the reason'),
        'Remove the wrong certificate',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(uploaded, isFalse);
      expect(removalReason, 'Other — Remove the wrong certificate');
      expect(find.text('draft-certificate.pdf'), findsNothing);
    },
  );

  testWidgets(
    'student documents upload, replace, view and confirmed deletion refresh immediately',
    (tester) async {
      wide(tester);
      var hasDocument = false;
      var uploads = 0, deletes = 0, views = 0, changes = 0;
      const channel = MethodChannel('miguelruivo.flutter.plugins.filepicker');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => [
              {
                'name': 'certificate.pdf',
                'size': 4,
                'bytes': Uint8List.fromList([1, 2, 3, 4]),
                'path': '/test/certificate.pdf',
              },
            ],
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          if (request.method == 'POST') {
            uploads++;
            hasDocument = true;
            return json('uploaded');
          }
          if (request.method == 'DELETE') {
            deletes++;
            hasDocument = false;
            return json({});
          }
          if (request.url.path.contains('download-url')) {
            views++;
            return json({'downloadUrl': 'https://example.test/document.pdf'});
          }
          return json({
            'documents': [
              if (hasDocument)
                {
                  'documentId': 'D1',
                  'documentType': 'BIRTH_CERTIFICATE',
                  'fileName': 'certificate.pdf',
                  'fileUrl': 'stored-file',
                  'status': 'ACTIVE',
                },
            ],
          });
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: StudentDocumentsPanel(
                api: api,
                customSchoolId: 'SCHOOL',
                customStudentId: 'STU-1',
                onChanged: () => changes++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Upload'), findsNWidgets(4));
      await tester.tap(find.text('Upload').at(1));
      await tester.pumpAndSettle();
      expect(find.text('Reason for this change'), findsNothing);
      expect(uploads, 1);
      expect(find.text('certificate.pdf'), findsOneWidget);
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.byKey(const Key('document-edit-reason')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Describe the reason'),
        'Replace clearer copy',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(uploads, 2);
      await tester.tap(find.byTooltip('View document'));
      await tester.pumpAndSettle();
      expect(views, 1);
      await tester.tap(find.byTooltip('Remove document'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(deletes, 0);
      await tester.tap(find.byTooltip('Remove document'));
      await tester.pumpAndSettle();
      expect(find.text('Delete certificate.pdf?'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.byKey(const Key('document-edit-reason')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Describe the reason'),
        'Remove outdated document',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(deletes, 1);
      expect(changes, 3);
      expect(find.text('certificate.pdf'), findsNothing);
      expect(find.text('Upload'), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'student photo has an explicit removal action and keeps other documents',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var photoRemoved = false;
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          if (request.method == 'DELETE') {
            expect(request.url.queryParameters['fileUrl'], 'stored-photo');
            expect(
              request.url.queryParameters['changeReason'],
              'Other — Remove the outdated student photo',
            );
            photoRemoved = true;
            return json({});
          }
          return json({
            'documents': [
              if (!photoRemoved)
                {
                  'documentId': 'PHOTO-1',
                  'documentType': 'PHOTO',
                  'fileName': 'student-photo.jpg',
                  'fileUrl': 'stored-photo',
                  'status': 'ACTIVE',
                },
              {
                'documentId': 'CERT-1',
                'documentType': 'BIRTH_CERTIFICATE',
                'fileName': 'certificate.pdf',
                'fileUrl': 'stored-certificate',
                'status': 'ACTIVE',
              },
            ],
          });
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: StudentDocumentsPanel(
                api: api,
                customSchoolId: 'SCHOOL',
                customStudentId: 'STU-1',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove photo'));
      await tester.pumpAndSettle();
      expect(find.text('Remove student photo?'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.byKey(const Key('document-edit-reason')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Describe the reason'),
        'Remove the outdated student photo',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(photoRemoved, isTrue);
      expect(find.text('student-photo.jpg'), findsNothing);
      expect(find.text('certificate.pdf'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'student profile has household header action and member profile actions',
    (tester) async {
      wide(tester);
      final student = (await tester.runAsync(
        () => const FakeStudentsRepository().getStudent('STU-FA1BC0-9043'),
      ))!;
      final api = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((_) async => json([])),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: StudentProfileView(
              term: 'First Term',
              academicYear: '2026-2027',
              student: student,
              onBack: () {},
              onOpenStudent: (_) {},
              admissionsApi: api,
              customSchoolId: 'SCHOOL',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('open-student-household')), findsOneWidget);
      expect(find.text('Open household'), findsOneWidget);
      expect(
        find.text('View profile'),
        findsNWidgets(student.householdMembers.length),
      );
      await tester.tap(find.byKey(const Key('student-tab-documents')));
      await tester.pumpAndSettle();
      expect(find.byType(StudentDocumentsPanel), findsOneWidget);
    },
  );
}
