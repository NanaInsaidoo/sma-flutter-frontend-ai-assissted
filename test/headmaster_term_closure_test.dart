import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/term_review/data/headmaster_term_closure_api_client.dart';
import 'package:school_management_app/src/term_review/presentation/term_sign_off_action.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_management_app/src/term_review/domain/headmaster_term_closure_models.dart';
import 'package:school_management_app/src/term_review/presentation/headmaster_term_closure_screen.dart';
import 'package:school_management_app/src/settings/presentation/academic_term_management_screen.dart';

void main() {
  testWidgets(
    'next-term date help explains the selected dates without saving',
    (tester) async {
      final requests = <String>[];
      final client = MockClient((request) async {
        requests.add(request.method);
        final year = {'id': 2, 'name': '2026-2027'};
        final third = {'id': 3, 'name': 'Third Term', 'termSequence': 3};
        final data = switch (request.url.path.split('/').last) {
          'academic-years' => [year],
          'term-types' => [third],
          'academic-terms' => [
            {
              'id': 1,
              'academicYear': year,
              'termType': {'id': 2, 'name': 'Second Term'},
              'isCurrentTerm': true,
              'lifecycleStatus': 'CLOSED',
              'startDate': '2026-12-01',
              'endDate': '2026-12-30',
            },
            {
              'id': 3,
              'academicYear': year,
              'termType': third,
              'lifecycleStatus': 'PREPARED',
              'startDate': '2026-12-31',
              'teachingStartDate': '2026-12-31',
              'teachingEndDate': '2027-01-16',
              'endDate': '2027-01-20',
            },
          ],
          _ => throw StateError('Unexpected request'),
        };
        return http.Response(jsonEncode(data), 200);
      });
      addTearDown(client.close);
      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showNextTermSetupEditor(
                    context: context,
                    schoolId: 'TEST',
                    closedTermId: 1,
                    accessToken: 'test',
                  ),
                  child: const Text('Resume setup'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Resume setup'));
        await tester.pumpAndSettle();
        expect(find.text('Set up the next term'), findsOneWidget);
        expect(find.text('Academic work starts'), findsOneWidget);
        expect(find.text('Academic work ends'), findsOneWidget);
        await tester.tap(find.text('Date help'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Academic work ends on 16 Jan 2027'),
          findsOneWidget,
        );
        expect(
          find.textContaining('close the term from 20 Jan 2027'),
          findsOneWidget,
        );
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();
        expect(find.text('20 Jan 2027'), findsOneWidget);
        expect(requests, everyElement('GET'));
        expect(tester.takeException(), isNull);
      }, () => client);
    },
  );

  testWidgets('Close term confirms once and shows the recorded sign-off', (
    tester,
  ) async {
    var posts = 0;
    final client = HeadmasterTermClosureApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        expect(request.url.path, endsWith('/school/TEST/sign-offs/SHOP'));
        if (request.method == 'POST') {
          expect(request.url.queryParameters['termId'], '7');
          posts++;
        }
        return http.Response(
          jsonEncode({
            'termId': 7,
            'signed': posts > 0,
            'canSign': posts == 0,
            'applicable': true,
            'detail': posts > 0
                ? 'Signed off by Nana Boateng'
                : 'Ready for sign-off',
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: TermSignOffAction(
              client: client,
              schoolId: 'TEST',
              area: SignOffArea.shop,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close term'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(posts, 0);
    await tester.tap(find.text('Close term'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close term').last);
    await tester.pumpAndSettle();
    expect(posts, 1);
    expect(find.text('Signed off by Nana Boateng'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Close term'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a lost sign-off response is verified without another POST', (
    tester,
  ) async {
    var posts = 0;
    final client = HeadmasterTermClosureApiClient(
      accessToken: 'test',
      client: MockClient((request) async {
        if (request.method == 'POST') {
          posts++;
          throw http.ClientException('Connection lost');
        }
        return http.Response(
          jsonEncode({
            'termId': 7,
            'signed': posts > 0,
            'canSign': posts == 0,
            'applicable': true,
            'detail': posts > 0 ? 'Signed off by Kwame Mensah' : 'Ready',
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TermSignOffAction(
            client: client,
            schoolId: 'TEST',
            area: SignOffArea.pettyCash,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close term'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close term').last);
    await tester.pumpAndSettle();
    expect(posts, 1);
    expect(find.text('Signed off by Kwame Mensah'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('reviews placements by class and submits the chosen sections', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _PlacementRepo()
      ..closed = true
      ..prepared = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HeadmasterTermClosureScreen(
            schoolId: 'SCH-1',
            repository: repo,
            onBeginNextTerm: (_, _) async =>
                throw StateError('Expected reviewed sections'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review class placements'));
    await tester.pumpAndSettle();
    expect(find.text('Kofi Asare'), findsOneWidget);
    await tester.tap(find.byTooltip('Move Kofi Asare'));
    await tester.pumpAndSettle();
    expect(find.text('Section 2 · Full'), findsOneWidget);
    await tester.tap(find.text('Section 3 · 2 available'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.text('Undo last move'));
    await tester.pumpAndSettle();
    await tester.dragFrom(
      tester.getCenter(find.text('Kofi Asare')),
      tester.getCenter(find.text('Section 3')) -
          tester.getCenter(find.text('Kofi Asare')),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    expect(repo.begun, isFalse);
    expect(find.text('Draft saved'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review class placements'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('From Section 1'), findsOneWidget);
    await tester.tap(find.text('JHS 1 · 2 pupils'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('KG1 · 1 pupil').last);
    await tester.pumpAndSettle();
    expect(find.text('This class has one active section.'), findsOneWidget);
    expect(find.text('Move to'), findsNothing);
    await tester.tap(find.text('Review all classes'));
    await tester.pumpAndSettle();
    expect(repo.submitted, isNull);
    await tester.tap(find.text('Begin Second Term'));
    await tester.pumpAndSettle();
    expect(repo.submitted, {'S1': 3, 'S2': 2, 'S3': 4});
  });

  testWidgets(
    'reconciliation boxes reflect records and link to the relevant work',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repo(reconciliations: true);
      var opened = '';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HeadmasterTermClosureScreen(
              schoolId: 'TEST',
              repository: repo,
              workstreamActions: {
                'SHOP': () => opened = 'shop',
                'PETTY_CASH': () => opened = 'petty',
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boxes = tester.widgetList<Checkbox>(find.byType(Checkbox));
      expect(boxes.map((box) => box.value), [true, false]);
      expect(boxes.every((box) => box.onChanged == null), isTrue);
      expect(
        find.textContaining('Signed off by Nana Boateng on 30 Apr 2027, 16:00'),
        findsOneWidget,
      );
      await tester.tap(find.text('Shop signed off'));
      expect(opened, 'shop');
      await tester.tap(find.text('Petty cash signed off'));
      expect(opened, 'petty');
    },
  );

  testWidgets('shows blockers and saves warning acknowledgements', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _Repo();
    var reportsOpened = false;
    var incidentsOpened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HeadmasterTermClosureScreen(
            schoolId: 'TEST',
            actorUserId: 1,
            repository: repo,
            workstreamActions: {
              'REPORTS': () => reportsOpened = true,
              'INCIDENTS': () => incidentsOpened = true,
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Term Closure Dashboard'), findsOneWidget);
    expect(find.text('All closure actions'), findsOneWidget);
    expect(find.text('2 all actions'), findsOneWidget);
    expect(find.text('1 cleared'), findsOneWidget);
    expect(find.text('Needs review'), findsOneWidget);
    expect(find.text('Final closure'), findsOneWidget);
    expect(find.text('ACTION REQUIRED'), findsWidgets);
    expect(find.text('Finance signed off'), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('Student report cards'), findsOneWidget);
    expect(find.text('Complete'), findsOneWidget);
    expect(find.text('View'), findsOneWidget);
    await tester.tap(find.text('Student report cards'));
    expect(reportsOpened, isTrue);
    await tester.tap(find.text('Incidents and loss/damage'));
    expect(incidentsOpened, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Warning acknowledgements'), findsNothing);
    await tester.tap(find.text('Review warning').last);
    await tester.pumpAndSettle();
    expect(find.text('Reason for accepting this warning'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Accepted for final report');
    await tester.pump();
    await tester.tap(find.text('Save acknowledgement'));
    await tester.pumpAndSettle();
    expect(repo.saved, isTrue);
    expect(find.text('Reviewed'), findsOneWidget);
    expect(find.text('2 cleared'), findsOneWidget);
    expect(find.text('1 reviewed'), findsOneWidget);
    expect(find.text('Final closure'), findsOneWidget);
  });

  test(
    'old snapshots omit finance sign-off and retain other warnings',
    () async {
      final client = HeadmasterTermClosureApiClient(
        accessToken: 'test',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'termId': 7,
              'termClosed': true,
              'items': [
                {'key': 'FINANCE', 'label': 'Finance signed off'},
                {'key': 'PETTY_CASH', 'label': 'Petty cash signed off'},
              ],
              'warningAcknowledgements': {
                'FINANCE': 'Old finance note',
                'PETTY_CASH': 'Awaiting a count',
              },
            }),
            200,
          ),
        ),
      );
      final closure = await client.get('TEST');
      expect(closure.items.single.key, 'PETTY_CASH');
      expect(closure.acknowledgements, {'PETTY_CASH': 'Awaiting a count'});
    },
  );

  testWidgets('closes, resumes setup and begins the new term separately', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final closing = Completer<void>();
    final repo = _RolloverRepo()..closeGate = closing.future;
    var transitioned = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HeadmasterTermClosureScreen(
            schoolId: 'TEST',
            actorUserId: 1,
            repository: repo,
            onSetUpNextTerm: (termId) async {
              expect(termId, 1);
              repo.prepared = true;
              return true;
            },
            onBeginNextTerm: (closedId, nextId) async {
              expect(closedId, 1);
              expect(nextId, 2);
              repo.begun = true;
              return {'nextTermName': 'Second Term', 'studentsTransitioned': 5};
            },
            onTermTransitioned: () => transitioned = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Term transition'), findsOneWidget);
    expect(find.text('Earliest closing date'), findsOneWidget);
    expect(find.text('Office opens / vacation begins'), findsNothing);
    expect(find.text('Academic work starts'), findsOneWidget);
    expect(find.text('Academic work ends'), findsOneWidget);
    expect(find.text('Next term closes'), findsOneWidget);
    expect(find.text('14 Jan 2027'), findsOneWidget);
    expect(find.text('31 Mar 2027'), findsOneWidget);
    expect(find.text('30 Apr 2027'), findsOneWidget);
    expect(find.text('Students'), findsNothing);
    expect(find.text('Balances forward'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('Close term'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Close term'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Close term').last;
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byType(TextField).last, 'CLOSE TERM');
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(confirm);
    await tester.pump();
    expect(find.text('Closing term…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('First Term is complete'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Closing term…'), findsOneWidget);
    closing.complete();
    await tester.pumpAndSettle();
    expect(find.text('Closing term…'), findsNothing);
    expect(find.text('First Term is complete'), findsOneWidget);
    expect(repo.begun, isFalse);
    expect(transitioned, isFalse);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Recheck readiness'));
    await tester.pumpAndSettle();
    expect(find.text('Next term setup pending'), findsOneWidget);
    expect(find.text('Resume setup'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Begin Second Term'),
          )
          .onPressed,
      isNull,
    );

    await tester.tap(find.text('Resume setup'));
    await tester.pumpAndSettle();
    expect(find.text('Academic work starts'), findsOneWidget);
    expect(find.text('Office opens / vacation begins'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Begin Second Term'));
    await tester.pumpAndSettle();
    expect(find.text('Term transition completed'), findsOneWidget);
    await tester.tap(find.text('Continue to dashboard'));
    await tester.pumpAndSettle();

    expect(transitioned, isTrue);
    expect(repo.getCalls, 4);
    expect(find.text('New-term setup'), findsOneWidget);
    expect(find.text('Old-term ready item'), findsNothing);
  });

  testWidgets('pending rollover sends the prepared term to fee setup', (
    tester,
  ) async {
    final repo = _RolloverRepo()
      ..closed = true
      ..prepared = true
      ..needsFees = true;
    int? selectedTerm;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HeadmasterTermClosureScreen(
            schoolId: 'SCH-1',
            repository: repo,
            onBeginNextTerm: (_, _) async => {},
            onOpenFees: (termId) => selectedTerm = termId,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Begin Second Term'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Open fee setup'));
    expect(selectedTerm, 2);
  });

  testWidgets('keeps both transition checks with one term date editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _DateRepo();
    var editedCurrentTermId = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HeadmasterTermClosureScreen(
            schoolId: 'TEST',
            repository: repo,
            onEditCurrentTermDates: (termId) async {
              editedCurrentTermId = termId;
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final editDates = find.text('Edit current term dates');
    final closeTerm = find.ancestor(
      of: find.text('Close term'),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton),
    );
    expect(find.text('Term transition'), findsOneWidget);
    expect(find.text('Earliest closing date'), findsOneWidget);
    expect(find.text('Next term readiness'), findsOneWidget);
    expect(
      find.text('Configure the next academic term before closing.'),
      findsOneWidget,
    );
    expect(find.text('Scheduled'), findsOneWidget);
    expect(find.text('Needs attention'), findsOneWidget);
    expect(find.text('Term closing date'), findsNothing);
    expect(find.text('Next operational term'), findsNothing);
    expect(find.text('Term transition summary'), findsNothing);
    expect(find.text('View dates'), findsNothing);
    expect(find.text('Set up term'), findsNothing);
    expect(find.text('Modify dates'), findsNothing);
    expect(editDates, findsOneWidget);
    expect(find.text('Manage next term dates'), findsNothing);
    expect(find.text('Edit closing date'), findsNothing);
    expect(tester.widget<FilledButton>(closeTerm).onPressed, isNull);

    await tester.tap(editDates);
    await tester.pumpAndSettle();
    expect(editedCurrentTermId, repo.value.termId);
    expect(find.text('Scheduled'), findsOneWidget);
    expect(tester.widget<FilledButton>(closeTerm).onPressed, isNull);

    repo.nextTermReady = true;
    await tester.tap(find.byTooltip('Recheck readiness'));
    await tester.pumpAndSettle();
    expect(repo.getCalls, 3);
    expect(find.text('Second Term dates'), findsOneWidget);
    expect(find.text('11 December 2026'), findsOneWidget);
    expect(
      find.text('Student placements and next-term fee setup are ready.'),
      findsOneWidget,
    );
    expect(find.text('Scheduled'), findsOneWidget);
    expect(find.text('Needs attention'), findsNothing);
    expect(find.text('CLOSURE SCHEDULED'), findsOneWidget);
    expect(
      find.text('You can close this term on or after 11 December 2026.'),
      findsOneWidget,
    );
    expect(editDates, findsOneWidget);
    expect(tester.widget<FilledButton>(closeTerm).onPressed, isNotNull);

    await tester.tap(closeTerm);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(find.text('Term closure is scheduled'), findsOneWidget);
    expect(
      find.descendant(
        of: dialog,
        matching: find.text(
          'You can close this term on or after 11 December 2026.',
        ),
      ),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    repo.closingDateReached = true;
    await tester.tap(find.byTooltip('Recheck readiness'));
    await tester.pumpAndSettle();
    expect(repo.getCalls, 4);
    expect(find.text('Scheduled'), findsNothing);
    expect(find.text('READY TO CLOSE'), findsOneWidget);
    expect(tester.widget<FilledButton>(closeTerm).onPressed, isNotNull);

    repo.nextTermReady = false;
    await tester.tap(find.byTooltip('Recheck readiness'));
    await tester.pumpAndSettle();
    expect(find.text('Needs attention'), findsOneWidget);
    expect(tester.widget<FilledButton>(closeTerm).onPressed, isNull);
  });
}

class _DateRepo implements HeadmasterTermClosureRepository {
  bool closingDateReached = false;
  bool nextTermReady = false;
  int getCalls = 0;

  HeadmasterTermClosure get value => HeadmasterTermClosure(
    termId: 1,
    status: 'DRAFT',
    termClosed: false,
    readyToClose: closingDateReached && nextTermReady,
    items: [
      TermClosureItem(
        key: 'CLOSING_DATE',
        label: 'Term closing date',
        status: closingDateReached ? 'READY' : 'ACTION_REQUIRED',
        severity: 'BLOCKER',
        detail: closingDateReached
            ? 'The term closing window is open.'
            : 'This term cannot close before 2026-12-11.',
      ),
      TermClosureItem(
        key: 'NEXT_TERM',
        label: 'Next operational term',
        status: nextTermReady ? 'READY' : 'ACTION_REQUIRED',
        severity: 'BLOCKER',
        detail: nextTermReady
            ? 'Student placements and next-term fee setup are ready.'
            : 'Configure the next academic term before closing.',
      ),
    ],
    acknowledgements: const {},
    facilities: const {},
    summary: const {},
    transitionPreview: nextTermReady
        ? const {
            'available': true,
            'nextTermName': 'Second Term',
            'currentTermClosingDate': '2026-12-11',
            'operationalStartDate': '2026-12-12',
            'teachingStartDate': '2027-01-14',
            'teachingEndDate': '2027-03-31',
            'closingDate': '2027-04-30',
          }
        : const {
            'available': false,
            'currentTermClosingDate': '2026-12-11',
            'detail': 'Configure the next academic term before closing.',
          },
  );

  @override
  Future<HeadmasterTermClosure> get(String schoolId) async {
    getCalls++;
    return value;
  }

  @override
  Future<HeadmasterTermClosure> saveDraft(
    String schoolId,
    HeadmasterTermClosureInput input,
  ) async => value;

  @override
  Future<HeadmasterTermClosure> close(
    String schoolId,
    HeadmasterTermClosureInput input,
  ) async => value;

  @override
  Future<List<int>> downloadReport(String schoolId) async => [];
}

class _Repo implements HeadmasterTermClosureRepository {
  _Repo({this.reconciliations = false});
  final bool reconciliations;
  bool saved = false;
  HeadmasterTermClosure get value => HeadmasterTermClosure(
    termId: 1,
    status: 'DRAFT',
    termClosed: false,
    readyToClose: false,
    items: [
      if (reconciliations) ...[
        const TermClosureItem(
          key: 'SHOP',
          label: 'Shop signed off',
          status: 'READY',
          severity: 'WARNING',
          detail: 'Signed off by Nana Boateng on 30 Apr 2027, 16:00.',
        ),
        const TermClosureItem(
          key: 'PETTY_CASH',
          label: 'Petty cash signed off',
          status: 'WARNING',
          severity: 'WARNING',
          detail: 'Count required.',
        ),
      ],
      TermClosureItem(
        key: 'INCIDENTS',
        label: 'Incidents and loss/damage',
        status: 'WARNING',
        severity: 'WARNING',
        detail: 'One incident remains open.',
      ),
      TermClosureItem(
        key: 'REPORTS',
        label: 'Student report cards',
        status: 'READY',
        severity: 'BLOCKER',
        detail: 'All report cards are published.',
      ),
    ],
    acknowledgements: {},
    facilities: {},
    summary: {'students': 10},
  );
  @override
  Future<HeadmasterTermClosure> get(String s) async => value;
  @override
  Future<HeadmasterTermClosure> saveDraft(
    String s,
    HeadmasterTermClosureInput i,
  ) async {
    saved = true;
    return HeadmasterTermClosure(
      termId: value.termId,
      status: value.status,
      termClosed: value.termClosed,
      readyToClose: value.readyToClose,
      items: value.items,
      acknowledgements: i.acknowledgements,
      facilities: i.facilities,
      summary: value.summary,
    );
  }

  @override
  Future<HeadmasterTermClosure> close(
    String s,
    HeadmasterTermClosureInput i,
  ) async => value;
  @override
  Future<List<int>> downloadReport(String s) async => [37, 80, 68, 70];
}

class _PlacementRepo extends _RolloverRepo
    implements NextTermPlacementRepository {
  Map<String, int>? submitted;
  Map<String, int>? draft;
  int version = 0;

  @override
  Future<int> savePlacementDraft(
    String schoolId,
    int termId,
    int? nextTermId,
    int version,
    Map<String, int> sections,
  ) async {
    expect(version, this.version);
    draft = Map.of(sections);
    return ++this.version;
  }

  @override
  Future<Map<String, dynamic>> placements(
    String schoolId,
    int closedTermId,
    int? nextTermId,
  ) async => {
    'graduates': 0,
    'draftVersion': version,
    'draftSections': draft,
    'classes': [
      {
        'name': 'JHS 1',
        'sections': [
          for (final i in [1, 2, 3])
            {
              'id': i,
              'name': 'Section $i',
              'capacity': i == 2 ? 1 : 2,
              'feesReady': true,
            },
        ],
        'students': [
          {
            'id': 'S1',
            'name': 'Kofi Asare',
            'currentClass': 'KG2',
            'sectionId': 1,
          },
          {
            'id': 'S2',
            'name': 'Ama Mensah',
            'currentClass': 'KG2',
            'sectionId': 2,
          },
        ],
      },
      {
        'name': 'KG1',
        'sections': [
          {'id': 4, 'name': 'KG1 Section 1', 'capacity': 3, 'feesReady': true},
        ],
        'students': [
          {
            'id': 'S3',
            'name': 'Yaw Boateng',
            'currentClass': 'KG1',
            'sectionId': 4,
          },
        ],
      },
    ],
  };

  @override
  Future<Map<String, dynamic>> beginNextTerm(
    String schoolId,
    int closedTermId,
    int nextTermId, {
    Map<String, int>? sections,
    int? draftVersion,
  }) async {
    expect(draftVersion, version);
    submitted = sections;
    begun = true;
    return {'nextTermName': 'Second Term', 'studentsTransitioned': 3};
  }
}

class _RolloverRepo implements HeadmasterTermClosureRepository {
  int getCalls = 0;
  Future<void>? closeGate;
  bool closed = false;
  bool prepared = false;
  bool needsFees = false;
  bool begun = false;

  final oldTerm = const HeadmasterTermClosure(
    termId: 1,
    status: 'READY',
    termClosed: false,
    readyToClose: true,
    items: [
      TermClosureItem(
        key: 'READY',
        label: 'Old-term ready item',
        status: 'READY',
        severity: 'INFO',
        detail: 'Ready.',
      ),
    ],
    acknowledgements: {},
    facilities: {},
    summary: {'students': 5},
    transitionPreview: {
      'available': true,
      'nextTermName': 'Second Term',
      'currentTermName': 'First Term',
      'currentTermClosingDate': '2026-12-11',
      'operationalStartDate': '2026-12-12',
      'teachingStartDate': '2027-01-14',
      'teachingEndDate': '2027-03-31',
      'closingDate': '2027-04-30',
    },
  );

  final nextTerm = const HeadmasterTermClosure(
    termId: 2,
    status: 'DRAFT',
    termClosed: false,
    readyToClose: false,
    items: [
      TermClosureItem(
        key: 'NEXT_SETUP',
        label: 'New-term setup',
        status: 'ACTION_REQUIRED',
        severity: 'BLOCKER',
        detail: 'Configure the following term.',
      ),
    ],
    acknowledgements: {},
    facilities: {},
    summary: {'students': 5},
  );

  @override
  Future<HeadmasterTermClosure> get(String schoolId) async {
    getCalls++;
    return begun
        ? nextTerm
        : closed
        ? pending
        : oldTerm;
  }

  HeadmasterTermClosure get pending => HeadmasterTermClosure(
    termId: oldTerm.termId,
    status: 'CLOSED',
    termClosed: true,
    readyToClose: false,
    items: oldTerm.items,
    acknowledgements: const {},
    facilities: const {},
    summary: oldTerm.summary,
    transitionPreview: {
      ...oldTerm.transitionPreview,
      'available': prepared,
      'ready': prepared && !needsFees,
      'progressionReady': true,
      'missingPublishedFeeStructures': needsFees ? 1 : 0,
      if (prepared) 'nextTermId': 2,
    },
    transition: const {'status': 'PENDING_SETUP'},
  );

  @override
  Future<HeadmasterTermClosure> close(
    String schoolId,
    HeadmasterTermClosureInput input,
  ) async {
    await closeGate;
    closed = true;
    return pending;
  }

  @override
  Future<HeadmasterTermClosure> saveDraft(
    String schoolId,
    HeadmasterTermClosureInput input,
  ) async => oldTerm;

  @override
  Future<List<int>> downloadReport(String schoolId) async => [37, 80, 68, 70];
}
