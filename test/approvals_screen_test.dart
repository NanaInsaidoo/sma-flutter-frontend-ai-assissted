import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/admissions/data/admissions_api_client.dart';
import 'package:school_management_app/src/approvals/data/approval_api_client.dart';
import 'package:school_management_app/src/approvals/domain/approval_models.dart';
import 'package:school_management_app/src/approvals/presentation/approvals_screen.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  testWidgets('class evaluation counts once and opens its class', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    const item = ApprovalItem(
      key: 'CLASS_EVALUATION:18',
      type: 'CLASS_EVALUATION',
      entityId: 18,
      category: 'Evaluations & comments',
      title: 'Class evaluation · Basic 4 - Section 1',
      subtitle: 'First Term · 2026–2027',
      status: 'PENDING_APPROVAL',
      requesterName: 'Esi Assessment',
      approverName: 'School leadership',
      reason: '',
      canApprove: false,
      canReject: false,
      canWithdraw: false,
      sourcePage: 'evaluations',
      className: 'Basic 4 - Section 1',
    );
    const inbox = ApprovalInbox(
      pendingMyApproval: 1,
      pendingMyRequests: 1,
      myApprovals: [item],
      myRequests: [item],
    );
    expect(inbox.pendingTotal, 1);
    ApprovalItem? opened;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(
            schoolId: 'SCH-1',
            repository: _SingleApprovalApiClient(item),
            onOpenSource: (item) => opened = item,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(item.title));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Open class evaluation'));
    await tester.tap(find.text('Open class evaluation'));
    await tester.pumpAndSettle();
    expect(opened?.entityId, 18);
  });
  for (final width in [1200.0, 390.0]) {
    testWidgets('pending admission row shortcuts at width $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final item = ApprovalItem.fromJson({
        'key': 'STUDENT_ADMISSION:1',
        'type': 'STUDENT_ADMISSION',
        'title': 'Student review · Serwah Attah',
        'category': 'Admissions',
        'status': 'PENDING_REVIEW',
        'customStudentId': 'STU-1',
        'approverName': 'Julis Attaka, Adjoa Mensah',
        'canWithdraw': true,
      });
      Map<String, dynamic>? saved;
      var profileReads = 0;
      const student = {
        'customStudentId': 'STU-1',
        'firstName': 'Serwah',
        'lastName': 'Attah',
        'status': 'PENDING_APPROVAL',
      };
      final admissions = AdmissionsApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/approvers')) {
            if (request.method == 'PUT') {
              saved = jsonDecode(request.body) as Map<String, dynamic>;
              return http.Response('', 200);
            }
            return http.Response(
              jsonEncode({
                'approvers': [
                  {'id': 1, 'name': 'Julis Attaka', 'role': 'HEAD_TEACHER'},
                  {'id': 2, 'name': 'Adjoa Mensah', 'role': 'ADMINISTRATOR'},
                ],
                'selectedIds': [1],
                'reviewVersion': 'v1',
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/record-changes/context')) {
            return http.Response(
              jsonEncode({
                'student': {...student, 'admissionReviewVersion': 'v1'},
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/students/STU-1')) {
            profileReads++;
            return http.Response(jsonEncode(student), 200);
          }
          return http.Response('[]', 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(
              schoolId: 'SCH-1',
              repository: _SingleApprovalApiClient(item, asRequester: true),
              admissionsApi: admissions,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Change approvers'), findsNothing);
      await tester.tap(find.text('My requests'));
      await tester.pumpAndSettle();
      final pencil = find.byKey(const Key('change-admission-approvers'));
      await tester.ensureVisible(pencil);
      await tester.pumpAndSettle();
      await tester.tap(pencil);
      await tester.pumpAndSettle();
      expect(find.text('Change approvers'), findsOneWidget);
      expect(find.text('View application'), findsNothing);
      final dropdown = find.byKey(const Key('admission-approvers-dropdown'));
      final julis = find.widgetWithText(CheckboxListTile, 'Julis Attaka');
      final adjoa = find.widgetWithText(CheckboxListTile, 'Adjoa Mensah');
      expect(julis, findsNothing);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(julis).value, isTrue);
      await tester.tap(adjoa);
      await tester.pumpAndSettle();
      expect(find.text('2 approvers selected'), findsOneWidget);
      await tester.tap(julis);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save approvers'));
      await tester.pumpAndSettle();
      expect(saved, {
        'approverIds': [2],
        'reviewVersion': 'v1',
      });

      final menu = find.byTooltip('More request actions');
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.text('View application'), findsOneWidget);
      await tester.tap(find.text('Withdraw and edit'));
      await tester.pumpAndSettle();
      expect(
        find.text('Withdraw this application to edit it?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      final row = find.text(item.title);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(profileReads, greaterThan(0));
      expect(find.text('Student Information'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'score correction appears in the approver inbox with correction actions',
    (tester) async {
      await _useDesktopSurface(tester);
      final item = _scoreCorrection();
      final api = _SingleApprovalApiClient(item);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(item.title), findsOneWidget);
      expect(
        tester
            .widget<Material>(find.byKey(ValueKey('approval-row-${item.key}')))
            .color,
        const Color(0xFFFFF4D6),
      );
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();
      expect(find.text('Current score'), findsOneWidget);
      expect(find.text('9.5/10'), findsOneWidget);
      expect(find.text('Proposed score'), findsOneWidget);
      expect(find.text('10/10'), findsOneWidget);
      expect(find.text('Class: Creche - Section 1'), findsOneWidget);
      expect(find.text('Sena Owusu'), findsOneWidget);
      expect(find.text('Adjoa Mensah'), findsOneWidget);
      expect(find.text('Reject correction'), findsOneWidget);
      expect(find.text('Approve correction'), findsOneWidget);

      await tester.tap(find.text('Approve correction'));
      await tester.pumpAndSettle();
      expect(api.lastAction, 'APPROVE');
      expect(api.actions, 1);
      expect(find.text('Report correction'), findsOneWidget);
      expect(find.text('Regenerate report'), findsOneWidget);

      await tester.tap(find.text('Regenerate report'));
      await tester.pumpAndSettle();
      expect(api.regenerations, 1);
      expect(find.text('View report'), findsOneWidget);
      expect(find.text('Republish now'), findsOneWidget);

      await tester.tap(find.text('Republish now'));
      await tester.pumpAndSettle();
      expect(api.publications, 1);
      expect(find.text('Republished'), findsWidgets);
      expect(find.text('Report correction'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'score correction appears in the requester inbox without actions',
    (tester) async {
      await _useDesktopSurface(tester);
      final item = _scoreCorrection(requester: true);
      final api = _SingleApprovalApiClient(item, asRequester: true);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('My requests'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();

      expect(find.text('Adjoa Mensah'), findsOneWidget);
      expect(find.text('Approve correction'), findsNothing);
      expect(find.text('Reject correction'), findsNothing);
      expect(find.text('Cancel request'), findsOneWidget);
      expect(api.actions, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unpublished report correction ends after regeneration without publication',
    (tester) async {
      await _useDesktopSurface(tester);
      final item = _scoreCorrection(reportWasPublished: false);
      final api = _SingleApprovalApiClient(item);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Approve correction'));
      await tester.pumpAndSettle();
      expect(find.text('Regenerate report'), findsOneWidget);
      expect(find.text('Publish now'), findsNothing);
      expect(find.text('Republish now'), findsNothing);

      await tester.tap(find.text('Regenerate report'));
      await tester.pumpAndSettle();

      expect(api.item.status, 'REGENERATED');
      expect(find.text('Regenerated'), findsWidgets);
      expect(find.text('Publish now'), findsNothing);
      expect(find.text('Republish now'), findsNothing);
      expect(api.publications, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('administrator cancels a pending correction with a reason', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = _scoreCorrection();
    final api = _SingleApprovalApiClient(item);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(item.title));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel request'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(
        of: dialog,
        matching: find.text('Cancel correction request'),
      ),
      findsOneWidget,
    );
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextFormField)),
      'Duplicate correction request',
    );
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('Cancel request')),
    );
    await tester.pumpAndSettle();

    expect(api.lastAction, 'CANCEL');
    expect(api.lastReason, 'Duplicate correction request');
    expect(find.text('Cancelled'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pending evaluation correction exposes cancellation', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = _scoreCorrection(evaluation: true);
    final api = _SingleApprovalApiClient(item);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(item.title));
    await tester.pumpAndSettle();

    expect(find.text('Cancel request'), findsOneWidget);
    await tester.tap(find.text('Cancel request'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      ),
      'This evaluation correction is no longer required.',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Cancel request'),
      ),
    );
    await tester.pumpAndSettle();

    expect(api.lastAction, 'CANCEL');
    expect(find.text('Cancelled'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('completed approvals move to searchable term history', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = _scoreCorrection(status: 'REPUBLISHED');
    final api = _SingleApprovalApiClient(item);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(item.title), findsNothing);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(api.historyTerms, ['current']);
    expect(find.text('Current term'), findsOneWidget);
    expect(find.text(item.title), findsOneWidget);
    final search = find.widgetWithText(TextFormField, 'Search history');
    await tester.enterText(search, 'unrelated');
    await tester.pumpAndSettle();
    expect(find.text(item.title), findsNothing);
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Current term'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All terms').last);
    await tester.pumpAndSettle();
    expect(api.historyTerms, ['current', 'all']);
    expect(
      tester
          .widget<Material>(find.byKey(ValueKey('approval-row-${item.key}')))
          .color,
      Colors.white,
    );
  });

  testWidgets(
    'history refreshes when a different administrator finishes a request',
    (tester) async {
      await _useDesktopSurface(tester);
      final item = _scoreCorrection(requester: true);
      final api = _SingleApprovalApiClient(item, asRequester: true);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('My requests'));
      await tester.pumpAndSettle();
      expect(find.text(item.title), findsOneWidget);

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text(item.title), findsNothing);
      api._item = _scoreCorrection(requester: true, status: 'REPUBLISHED');
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text(item.title), findsOneWidget);
      expect(find.text('Republished'), findsOneWidget);
      await tester.tap(find.text('To do'));
      await tester.pumpAndSettle();
      expect(find.text(item.title), findsNothing);
    },
  );

  testWidgets('approvals use readable cards on a phone viewport', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final item = _scoreCorrection();
    final api = _SingleApprovalApiClient(item);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(ValueKey('approval-mobile-row-${item.key}')),
      findsOneWidget,
    );
    expect(find.byKey(ValueKey('approval-row-${item.key}')), findsNothing);
    expect(find.text('Sort: Date'), findsOneWidget);
    expect(tester.widget<Text>(find.text(item.title)).style?.fontSize, 16);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'opening a correction source waits for the approval panel to close',
    (tester) async {
      await _useDesktopSurface(tester);
      final item = _scoreCorrection();
      final api = _SingleApprovalApiClient(item);
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(
              schoolId: 'SCH-1',
              repository: api,
              onOpenSource: (_) => opened++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();

      expect(find.text('View score sheet'), findsOneWidget);
      await tester.ensureVisible(find.text('View score sheet'));
      await tester.tap(find.text('View score sheet'));
      await tester.pumpAndSettle();

      expect(opened, 1);
      expect(find.text('Report correction'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('student record approval submits immediately without a comment', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = _recordChange();
    final api = _SingleApprovalApiClient(item);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(item.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Decision reason *'), findsNothing);
    expect(api.actions, 1);
    expect(api.lastAction, 'APPROVE');
    expect(api.lastReason, '');
    expect(
      find.byKey(const Key('student-record-change-summary')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  for (final action in ['REJECT', 'WITHDRAW']) {
    testWidgets(
      'student record $action collects and validates the audit reason',
      (tester) async {
        await _useDesktopSurface(tester);
        final requester = action == 'WITHDRAW';
        final item = _recordChange(requester: requester);
        final api = _SingleApprovalApiClient(item, asRequester: requester);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (requester) {
          await tester.tap(find.text('My requests'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text(item.title));
        await tester.pumpAndSettle();
        final button = switch (action) {
          'REJECT' => 'Reject',
          _ => 'Withdraw approval request',
        };
        await tester.tap(find.text(button));
        await tester.pumpAndSettle();
        expect(find.text('Decision reason *'), findsOneWidget);
        expect(api.actions, 0);
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(
          find.text('Enter a decision reason (5–1000 characters).'),
          findsOneWidget,
        );
        expect(api.actions, 0);
        final input = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextFormField),
        );
        for (final invalid in ['    ', 'Yes', 'x' * 1001]) {
          await tester.enterText(input, invalid);
          await tester.tap(find.text('Continue'));
          await tester.pumpAndSettle();
          expect(api.actions, 0);
        }
        await tester.enterText(
          input,
          '  Verified against the supplied record.  ',
        );
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(api.actions, 1);
        expect(api.lastAction, action);
        expect(api.lastReason, 'Verified against the supplied record.');
        expect(find.byType(AlertDialog), findsNothing);
        expect(
          find.byKey(const Key('student-record-change-summary')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('cancelling the rejection reason keeps the request untouched', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = _recordChange();
    final api = _SingleApprovalApiClient(item);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(item.title));
    await tester.pumpAndSettle();
    // Reopening also exercises controller disposal after the dialog animation.
    for (var attempt = 0; attempt < 2; attempt++) {
      await tester.tap(find.text('Reject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(api.actions, 0);
      expect(
        find.byKey(const Key('student-record-change-summary')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });

  for (final kind in ['Guardian', 'Staff']) {
    testWidgets('$kind approval shows the reason and both values', (
      tester,
    ) async {
      final item = ApprovalItem.fromJson({
        'key': '${kind.toUpperCase()}_RECORD_CHANGE:19',
        'type': '${kind.toUpperCase()}_RECORD_CHANGE',
        'entityId': 19,
        'title': 'Profile change · Ama Example',
        'category': '$kind records',
        'subtitle': '17',
        'status': 'PENDING_APPROVAL',
        'requesterNote': 'Record correction',
        'canApprove': true,
        'canReject': true,
        'detailSections': [
          {
            'title': 'Contact info',
            'entries': [
              {
                'title': 'Phone number',
                'fields': [
                  {'label': 'Before', 'value': '0244000000'},
                  {'label': 'Proposed', 'value': '0244000111'},
                ],
              },
            ],
          },
        ],
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ApprovalsScreen(
              schoolId: 'SCH-1',
              repository: _SingleApprovalApiClient(item),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();
      expect(find.text('$kind record change'), findsOneWidget);
      expect(find.text('Ama Example'), findsOneWidget);
      for (final text in [
        'Before',
        '0244000000',
        'Proposed',
        '0244000111',
        'Record correction',
        'Approve',
        'Reject',
      ]) {
        expect(find.text(text), findsWidgets);
      }
    });
  }

  for (final width in [1200.0, 360.0]) {
    testWidgets(
      'quantity adjustment shows current and proposed quantities at width $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final item = _itemExemption(requester: false, quantityChange: true);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ApprovalsScreen(
                schoolId: 'SCH-1',
                repository: _SingleApprovalApiClient(item),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(item.title));
        await tester.pumpAndSettle();
        await tester.tap(find.text(item.title));
        await tester.pumpAndSettle();

        expect(find.text('Item quantity adjustment'), findsOneWidget);
        expect(find.text('Current quantity'), findsOneWidget);
        expect(find.text('5 books').hitTestable(), findsOneWidget);
        expect(find.text('Proposed quantity'), findsOneWidget);
        expect(find.text('3 books').hitTestable(), findsOneWidget);
        expect(find.text('1 books received'), findsOneWidget);
        expect(find.text('Medical accommodation'), findsOneWidget);
        expect(find.text('Approve adjustment').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final requester in [false, true]) {
    for (final width in [1200.0, 500.0, 360.0]) {
      testWidgets(
        'compact record change for ${requester ? 'requester' : 'approver'} at $width',
        (tester) async {
          await tester.binding.setSurfaceSize(
            Size(width, width == 1200 ? 1000 : 720),
          );
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final item = _recordChange(requester: requester);
          final api = _SingleApprovalApiClient(item, asRequester: requester);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ApprovalsScreen(
                  schoolId: 'SCH-1',
                  repository: api,
                  onOpenSource: (_) {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (requester) {
            await tester.tap(find.text('My requests'));
            await tester.pumpAndSettle();
          }
          await tester.ensureVisible(find.text(item.title));
          await tester.pumpAndSettle();
          await tester.tap(find.text(item.title));
          await tester.pumpAndSettle();
          expect(find.text('Student record change'), findsOneWidget);
          expect(find.text('Kojo Boateng'), findsOneWidget);
          expect(
            find.text(item.title),
            findsOneWidget,
          ); // Only the list behind the panel.
          expect(find.text('Requester note'), findsNothing);
          expect(find.text('Request summary'), findsNothing);
          for (final text in [
            'Blood group',
            'Before',
            'Proposed',
            'Not recorded',
            'B+',
            'Updated medical information',
            'More details',
          ]) {
            expect(find.text(text).hitTestable(), findsOneWidget);
          }
          final decision = find.text(
            requester ? 'Withdraw approval request' : 'Approve',
          );
          final sourceLink = find.text('View student record');
          await tester.ensureVisible(sourceLink);
          await tester.pumpAndSettle();
          expect(decision.hitTestable(), findsOneWidget);
          expect(sourceLink.hitTestable(), findsOneWidget);
          expect(
            tester.getTopLeft(decision).dy -
                tester.getBottomLeft(sourceLink).dy,
            inInclusiveRange(0, 60),
          );
          expect(
            find.text('Approve'),
            requester ? findsNothing : findsOneWidget,
          );
          expect(
            find.text('Withdraw approval request'),
            requester ? findsOneWidget : findsNothing,
          );
          expect(find.text('Kofi Nketia'), findsNothing);
          await tester.ensureVisible(find.text('More details'));
          await tester.tap(find.text('More details'));
          await tester.pumpAndSettle();
          expect(find.text('Kofi Nketia'), findsOneWidget);
          expect(find.text('Adjoa Mensah'), findsOneWidget);
          expect(find.text('Updated medical information'), findsOneWidget);
          expect(api.actions, 0);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('record change shows every section, including cleared values', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = _recordChange(extraSections: true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ApprovalsScreen(
            schoolId: 'SCH-1',
            repository: _SingleApprovalApiClient(item),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(item.title));
    await tester.pumpAndSettle();
    expect(find.text('Blood group'), findsOneWidget);
    expect(find.text('B+'), findsOneWidget);
    expect(find.text('First name'), findsOneWidget);
    expect(find.text('Kojo'), findsOneWidget);
    expect(find.text('Kwadwo'), findsOneWidget);
    expect(find.text('Food allergies'), findsOneWidget);
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('Not recorded'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  for (final requester in [false, true]) {
    for (final width in [1200.0, 500.0, 360.0]) {
      testWidgets(
        'item exemption details are visible to ${requester ? 'requester' : 'approver'} at width $width',
        (tester) async {
          await tester.binding.setSurfaceSize(Size(width, 720));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final item = _itemExemption(requester: requester);
          final api = _SingleApprovalApiClient(item, asRequester: requester);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (requester) {
            await tester.tap(find.text('My requests'));
            await tester.pumpAndSettle();
          }
          expect(find.text('Exercise books · 5 books'), findsOneWidget);
          await tester.ensureVisible(find.text(item.title));
          await tester.pumpAndSettle();
          await tester.tap(find.text(item.title));
          await tester.pumpAndSettle();
          expect(find.text('Item exemption'), findsOneWidget);
          expect(find.text('Exercise books'), findsOneWidget);
          // The original list row remains behind the drawer; no repeated summary.
          expect(find.text('Exercise books · 5 books'), findsOneWidget);
          expect(find.text('Ama Mensah · Basic 4'), findsOneWidget);
          expect(find.text('STU-44'), findsNothing);
          expect(find.text('First Term · 2026-2027'), findsNothing);
          expect(
            find.text('5 books required · 1 books received'),
            findsOneWidget,
          );
          expect(find.text('Medical accommodation'), findsOneWidget);
          expect(find.text('Requester note'), findsNothing);
          expect(find.text('Item being exempted'), findsNothing);
          expect(
            find.text('Exempt the student from the remaining quantity'),
            findsNothing,
          );
          // All decision-critical content and actions fit without scrolling.
          expect(find.text('Exercise books').hitTestable(), findsOneWidget);
          expect(
            find.text('Medical accommodation').hitTestable(),
            findsOneWidget,
          );
          expect(find.text('More details').hitTestable(), findsOneWidget);
          expect(find.text('Request information'), findsNothing);
          expect(
            find.text('Approve'),
            requester ? findsNothing : findsOneWidget,
          );
          expect(
            find.text('Withdraw approval request'),
            requester ? findsOneWidget : findsNothing,
          );
          expect(
            find
                .text(requester ? 'Withdraw approval request' : 'Approve')
                .hitTestable(),
            findsOneWidget,
          );
          await tester.tap(find.text('More details'));
          await tester.pumpAndSettle();
          expect(find.text('STU-44'), findsOneWidget);
          expect(find.text('First Term · 2026-2027'), findsOneWidget);
          expect(find.text('Adjoa Mensah'), findsOneWidget);
          expect(
            find.text('Exempt the student from the remaining quantity'),
            findsOneWidget,
          );
          expect(find.text('Medical accommodation'), findsOneWidget);
          expect(api.actions, 0);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  test('navigation label shows pending requests and approvals separately', () {
    const inbox = ApprovalInbox(
      pendingMyApproval: 5,
      pendingMyRequests: 3,
      myApprovals: [],
      myRequests: [],
    );

    expect(inbox.navigationLabel, 'Requests (3) & Approvals (5)');
    expect(inbox.pendingTotal, 8);
  });

  testWidgets(
    'counted staff acknowledges a reconciliation without a compulsory note',
    (tester) async {
      await _useDesktopSurface(tester);
      final item = _reconciliation(status: 'AWAITING_SELLER_ACK');
      final api = _SingleApprovalApiClient(item);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();
      expect(find.text('Your confirmation is required'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shop-reconciliation-approval-details')),
        findsOneWidget,
      );
      expect(find.text('Acknowledge as correct'), findsOneWidget);
      expect(find.text('Report a problem'), findsOneWidget);
      await tester.tap(find.text('Acknowledge as correct'));
      await tester.pumpAndSettle();
      expect(find.text('Acknowledge this count?'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Acknowledge as correct'),
      );
      await tester.pumpAndSettle();
      expect(api.lastAction, 'APPROVE');
      expect(api.lastReason, '');
    },
  );

  testWidgets('independent resolver records a resolution before closing', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = _reconciliation(status: 'PENDING_RESOLUTION');
    final api = _SingleApprovalApiClient(item);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(item.title));
    await tester.pumpAndSettle();
    expect(find.text('Your independent decision is required'), findsOneWidget);
    expect(find.text('Resolve differences'), findsOneWidget);
    expect(find.text('Send for recount'), findsOneWidget);
    await tester.tap(find.text('Resolve differences'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm and continue'));
    await tester.pumpAndSettle();
    expect(find.text('Record the resolution'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      ),
      'Verified against the physical count and supporting records.',
    );
    await tester.tap(find.text('Resolve and close'));
    await tester.pumpAndSettle();
    expect(api.lastAction, 'APPROVE');
    expect(
      api.lastReason,
      'Verified against the physical count and supporting records.',
    );
  });

  test('parses structured backend timestamps for approval records', () {
    final item = ApprovalItem.fromJson({
      'key': 'FEE_STRUCTURE:35',
      'type': 'FEE_STRUCTURE',
      'entityId': 35,
      'category': 'Fees',
      'title': 'Fee structure · JHS 2',
      'subtitle': '3 fee items · Version 1',
      'status': 'PENDING_APPROVAL',
      'requesterName': 'Kofi Nketia',
      'approverName': 'Adjoa Mensah',
      'reason': '',
      'requesterNote': 'Updated after the budget review.',
      'createdAt': [2026, 8, 25, 0, 11, 33, 157940000],
      'submittedAt': [2026, 8, 25, 0, 11, 33, 191929000],
      'stateToken': 'PENDING_APPROVAL|2026-08-25T00:11:33.191929',
      'canApprove': true,
      'canReject': true,
      'canWithdraw': false,
      'sourcePage': 'fees',
    });

    expect(item.createdAt, DateTime(2026, 8, 25, 0, 11, 33, 157, 940));
    expect(item.submittedAt, DateTime(2026, 8, 25, 0, 11, 33, 191, 929));
    expect(item.stateToken, 'PENDING_APPROVAL|2026-08-25T00:11:33.191929');
    expect(item.requesterNote, 'Updated after the budget review.');
  });

  test('parses report context needed to resume a score correction', () {
    final item = ApprovalItem.fromJson({
      'key': 'REPORT_SCORE_CORRECTION:91',
      'type': 'REPORT_SCORE_CORRECTION',
      'entityId': 91,
      'category': 'Score corrections',
      'title': 'Score correction · English Language CAT1',
      'subtitle': 'STU-44 · 8/10 → 9/10',
      'status': 'REGENERATED_AWAITING_PUBLICATION',
      'requesterName': 'Sena Owusu',
      'approverName': 'Adjoa Mensah',
      'reason': 'Transcription error',
      'canApprove': false,
      'canReject': false,
      'canWithdraw': false,
      'sourcePage': 'evaluations',
      'customStudentId': 'STU-44',
      'className': 'JHS 1 - Section 3',
      'termId': 17,
      'academicYearId': 26,
      'reportWasPublished': true,
    });

    expect(item.customStudentId, 'STU-44');
    expect(item.className, 'JHS 1 - Section 3');
    expect(item.termId, 17);
    expect(item.academicYearId, 26);
    expect(item.reportWasPublished, isTrue);
  });

  testWidgets('shows assigned approvals and completes an approval', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final api = _FakeApprovalApiClient();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('My approvals'), findsOneWidget);
    expect(find.text('Fee structure · Basic 1 Stream A'), findsOneWidget);

    await tester.tap(find.text('Fee structure · Basic 1 Stream A'));
    await tester.pumpAndSettle();
    expect(find.text('Approval details'), findsOneWidget);
    expect(find.text('Fees in this request'), findsOneWidget);
    expect(find.text('Tuition Fee'), findsOneWidget);
    expect(find.text('GH₵ 1000.00'), findsOneWidget);
    expect(find.text('GH₵ 1200.00'), findsOneWidget);
    expect(find.text('Nana Boateng'), findsOneWidget);
    expect(find.text('Reason for revision'), findsOneWidget);
    expect(find.text('Tuition updated after budget review.'), findsOneWidget);
    expect(find.text('Request information'), findsNothing);
    expect(find.text('Approve'), findsOneWidget);

    await tester.ensureVisible(find.text('View additional details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View additional details'));
    await tester.pumpAndSettle();
    expect(find.text('Request information'), findsOneWidget);
    expect(find.text('REQUESTED BY'), findsOneWidget);
    expect(find.text('ASSIGNED APPROVER'), findsOneWidget);
    expect(find.text('CREATED'), findsOneWidget);
    expect(find.text('SUBMITTED'), findsOneWidget);
    expect(find.text('LAST UPDATED'), findsOneWidget);
    expect(find.text('Fee items'), findsNothing);

    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(api.lastAction, 'APPROVE');
    expect(find.text('Nothing is waiting for you'), findsOneWidget);
  });

  testWidgets('fee structure opens once without reloading the inbox', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = ApprovalItem.fromJson({
      'key': 'FEE_STRUCTURE:17',
      'type': 'FEE_STRUCTURE',
      'entityId': 17,
      'title': 'Fee structure · Creche',
      'category': 'Fees',
      'status': 'DRAFT',
      'stateToken': 'DRAFT|2026-12-18T23:52:00',
      'detailSections': [
        {
          'title': 'Fee items',
          'entries': [
            {
              'title': 'Activities Fee',
              'fields': [
                {'label': 'Amount', 'value': 'GH₵ 2.00'},
              ],
            },
          ],
        },
      ],
    });
    final api = _DelayedApprovalRefreshApiClient(item, asRequester: true);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('My requests'));
    await tester.pumpAndSettle();
    final loadsBeforeOpen = api.inboxLoads;
    api.refreshGate = Completer<void>();
    addTearDown(() => api.refreshGate?.complete());
    final open = tester
        .widget<InkWell>(
          find
              .descendant(
                of: find.byKey(ValueKey('approval-row-${item.key}')),
                matching: find.byType(InkWell),
              )
              .first,
        )
        .onTap!;
    open();
    open();
    await tester.pumpAndSettle();

    expect(api.inboxLoads, loadsBeforeOpen);
    expect(find.text('Approval details'), findsOneWidget);
    expect(find.text('Activities Fee'), findsOneWidget);
  });

  testWidgets('approval table sorts and paginates eight records at a time', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final api = _ManyApprovalsApiClient();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('REQUEST'), findsOneWidget);
    expect(find.text('CATEGORY'), findsOneWidget);
    expect(find.text('REQUESTER'), findsOneWidget);
    expect(find.text('DATE'), findsOneWidget);
    expect(find.text('STATUS'), findsOneWidget);
    expect(find.text('Approval 10'), findsOneWidget);
    expect(find.text('Approval 01'), findsNothing);
    expect(find.text('Showing 1-8 of 10 · Page 1 of 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('approval-sort-request')));
    await tester.pumpAndSettle();
    expect(find.text('Approval 01'), findsOneWidget);
    expect(find.text('Approval 08'), findsOneWidget);
    expect(find.text('Approval 10'), findsNothing);

    await tester.ensureVisible(
      find.byKey(const ValueKey('approval-page-next')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('approval-page-next')));
    await tester.pumpAndSettle();
    expect(find.text('Approval 09'), findsOneWidget);
    expect(find.text('Approval 10'), findsOneWidget);
    expect(find.text('Approval 01'), findsNothing);
    expect(find.text('Showing 9-10 of 10 · Page 2 of 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('my requests shows a withdraw action', (tester) async {
    await _useDesktopSurface(tester);
    final api = _FakeApprovalApiClient();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('My requests'));
    await tester.pumpAndSettle();
    expect(find.text('Required items · KG1'), findsOneWidget);
    await tester.tap(find.text('Required items · KG1'));
    await tester.pumpAndSettle();
    expect(find.text('Withdraw approval request'), findsOneWidget);
  });

  testWidgets('stale action reloads approvals and explains the conflict', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final api = _ConflictApprovalApiClient();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fee structure · Basic 1 Stream A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();

    expect(find.text('Request updated'), findsOneWidget);
    expect(find.textContaining('already been approved'), findsOneWidget);
    expect(find.textContaining('list has been refreshed'), findsOneWidget);
    expect(api.inboxLoads, greaterThanOrEqualTo(2));
  });

  testWidgets('shows compact decision details for every approval type', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final cases =
        <
          ({
            ApprovalItem item,
            String decisionTitle,
            String section,
            String detail,
          })
        >[
          (
            item: _requiredItemsApproval(),
            decisionTitle: 'Items in this request',
            section: 'Required items',
            detail: 'Exercise Books',
          ),
          (
            item: _feeAdjustmentApproval(),
            decisionTitle: 'Requested fee adjustment',
            section: 'Adjustment request',
            detail: 'Kojo Nyarko',
          ),
          (
            item: _paymentReversalApproval(),
            decisionTitle: 'Requested payment reversal',
            section: 'Payment reversal request',
            detail: 'PAY-2026-0041',
          ),
        ];

    for (final testCase in cases) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(
              key: ValueKey(testCase.item.key),
              schoolId: 'SCH-1',
              repository: _SingleApprovalApiClient(testCase.item),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(testCase.item.title));
      await tester.pumpAndSettle();

      expect(find.text(testCase.decisionTitle), findsOneWidget);
      expect(
        find.textContaining(testCase.detail, skipOffstage: false),
        findsAtLeastNWidgets(1),
      );
      expect(find.text('Nana Boateng'), findsOneWidget);
      expect(find.text('24/8/2026 · 9:00 AM'), findsOneWidget);
      expect(find.text('Request information'), findsNothing);

      await tester.ensureVisible(find.text('View additional details'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View additional details'));
      await tester.pumpAndSettle();
      expect(find.text('Request information'), findsOneWidget);
      expect(find.text('REQUESTED BY'), findsOneWidget);
      expect(find.text('ASSIGNED APPROVER'), findsOneWidget);
      expect(find.text('CREATED'), findsOneWidget);
      expect(find.text('SUBMITTED'), findsOneWidget);
      expect(find.text('LAST UPDATED'), findsOneWidget);
      expect(find.text(testCase.section), findsNothing);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'required item approvals make quantity dominant and price secondary',
    (tester) async {
      await _useDesktopSurface(tester);
      final item = _requiredItemsApproval();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(
              schoolId: 'SCH-1',
              repository: _SingleApprovalApiClient(item),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();

      final quantity = tester.widget<Text>(find.text('6 books'));
      expect(quantity.style?.fontSize, 19);
      expect(quantity.style?.fontWeight, FontWeight.w900);
      expect(quantity.style?.color, AppColors.green);

      final supportingDetails = tester.widget<Text>(
        find.text('2026-09-02 · Est. price GH₵ 15.00 · Est. total GH₵ 90.00'),
      );
      expect(supportingDetails.style?.fontSize, 12);
      expect(supportingDetails.style?.color, AppColors.muted);
    },
  );

  testWidgets(
    'inventory adjustment approval shows current, change and proposed stock',
    (tester) async {
      await _useDesktopSurface(tester);
      final item = _inventoryAdjustmentApproval();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(
              schoolId: 'SCH-1',
              repository: _SingleApprovalApiClient(item),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();

      expect(find.text('Remove stock · chalk · Red'), findsOneWidget);
      expect(find.text('Requested inventory change'), findsOneWidget);
      expect(find.text('chalk · Red'), findsOneWidget);
      expect(
        find.text('Remove 1 box from available inventory'),
        findsOneWidget,
      );
      expect(find.text('CURRENT STOCK'), findsOneWidget);
      expect(find.text('23 box'), findsOneWidget);
      expect(find.text('AFTER APPROVAL'), findsOneWidget);
      expect(find.text('22 box'), findsOneWidget);
      expect(
        find.text(
          'The available central-store quantity changes only if this request is approved.',
        ),
        findsOneWidget,
      );
      expect(find.text('Approve'), findsOneWidget);
      expect(find.text('Reject'), findsOneWidget);
    },
  );

  testWidgets('stock handover is an acceptance action, not an approval', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = _stockHandover();
    final api = _DelayedApprovalRefreshApiClient(item);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pending Acceptance'), findsOneWidget);
    api.refreshGate = Completer<void>();
    final open = tester
        .widget<InkWell>(
          find
              .descendant(
                of: find.byKey(ValueKey('approval-row-${item.key}')),
                matching: find.byType(InkWell),
              )
              .first,
        )
        .onTap!;
    await tester.tap(find.text(item.title));
    open();
    open();
    await tester.pumpAndSettle();
    expect(api.inboxLoads, 1);
    api.refreshGate!.complete();
    api.refreshGate = null;

    expect(find.text('Stock handover'), findsOneWidget);
    expect(
      find.text('Pending — waiting on Adjoa Mensah to confirm'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('stock-handover-compact-details')),
      findsOneWidget,
    );
    expect(find.text('Exercise Book, 80 pages'), findsOneWidget);
    expect(find.text('Quantity'), findsOneWidget);
    expect(find.text('6 units'), findsOneWidget);
    expect(find.text('From'), findsOneWidget);
    expect(find.text('Kofi Nketia'), findsOneWidget);
    expect(find.text('To'), findsOneWidget);
    expect(find.text('Adjoa Mensah'), findsOneWidget);
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Main store'), findsOneWidget);
    expect(find.text('Stock awaiting confirmation'), findsNothing);
    expect(find.text('Confirm receipt'), findsOneWidget);
    expect(find.text('Report problem'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);

    final confirmReceipt = tester
        .widget<FilledButton>(
          find.ancestor(
            of: find.text('Confirm receipt'),
            matching: find.byWidgetPredicate(
              (widget) => widget is FilledButton,
            ),
          ),
        )
        .onPressed!;
    confirmReceipt();
    confirmReceipt();
    await tester.pumpAndSettle();
    expect(find.text('Confirm stock received?'), findsOneWidget);
    expect(api.actions, 0);
    final quantity = find.byKey(const ValueKey('stock-receipt-quantity'));
    final submit = find.byKey(
      const ValueKey('approval-confirm-stock-received'),
    );
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.enterText(quantity, '6');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    tester
        .widget<CheckboxListTile>(
          find.byKey(const ValueKey('stock-receipt-possession')),
        )
        .onChanged!(true);
    await tester.pumpAndSettle();
    await tester.enterText(quantity, '7');
    await tester.pumpAndSettle();
    expect(find.text('Received quantity must be exactly 6'), findsOneWidget);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    expect(api.actions, 0);
    await tester.enterText(quantity, '6');
    await tester.pumpAndSettle();
    final confirmCount = tester.widget<FilledButton>(submit).onPressed!;
    confirmCount();
    confirmCount();
    await tester.pumpAndSettle();
    expect(api.actions, 1);
    expect(api.lastAction, 'ACCEPT');
    expect(api.lastReason, '');
    expect(api.lastReceivedQuantity, 6);
    expect(api.lastItemsInRecipientPossession, isTrue);
    expect(find.text('Confirm stock received?'), findsNothing);
    expect(
      find.byKey(const ValueKey('stock-handover-compact-details')),
      findsNothing,
    );
  });

  testWidgets('customer return opens once from the loaded request details', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = ApprovalItem.fromJson({
      'key': 'SHOP_CUSTOMER_RETURN:77',
      'type': 'SHOP_CUSTOMER_RETURN',
      'entityId': 77,
      'category': 'Shop returns',
      'title': 'Customer return · SHOP-20261221-0001',
      'subtitle': 'Frank Owusu',
      'status': 'PENDING_APPROVAL',
      'requesterName': 'Ben Seller',
      'approverName': 'Julis Attaka',
      'sourcePage': 'shop',
      'detailSections': [
        {
          'title': 'Return details',
          'entries': [
            {
              'title': 'Exercise Book',
              'fields': [
                {'label': 'Quantity', 'value': '2'},
                {'label': 'Refund', 'value': 'GHS 16.00'},
              ],
            },
          ],
        },
      ],
    });
    final api = _DelayedApprovalRefreshApiClient(item, asRequester: true);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('My requests'));
    await tester.pumpAndSettle();
    final loadsBeforeOpen = api.inboxLoads;
    api.refreshGate = Completer<void>();
    final open = tester
        .widget<InkWell>(
          find
              .descendant(
                of: find.byKey(ValueKey('approval-row-${item.key}')),
                matching: find.byType(InkWell),
              )
              .first,
        )
        .onTap!;
    open();
    open();
    open();
    await tester.pumpAndSettle();
    expect(api.inboxLoads, loadsBeforeOpen);
    expect(find.text('Return details'), findsOneWidget);
    expect(find.text('Exercise Book'), findsOneWidget);
    expect(find.text('Opening request…'), findsNothing);
    api.refreshGate!.complete();
    api.refreshGate = null;
  });

  testWidgets(
    'repeated taps while refreshing an approval open only one panel',
    (tester) async {
      await _useDesktopSurface(tester);
      final item = _scoreCorrection();
      final api = _DelayedApprovalRefreshApiClient(item);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      api.refreshGate = Completer<void>();
      final open = tester
          .widget<InkWell>(
            find
                .descendant(
                  of: find.byKey(ValueKey('approval-row-${item.key}')),
                  matching: find.byType(InkWell),
                )
                .first,
          )
          .onTap!;
      open();
      open();
      await tester.pump();
      expect(find.text('Opening request…'), findsOneWidget);
      expect(api.inboxLoads, 2);
      api.refreshGate!.complete();
      api.refreshGate = null;
      await tester.pumpAndSettle();
      expect(find.text('Opening request…'), findsNothing);
      expect(find.text('Approve correction'), findsOneWidget);
      expect(api.inboxLoads, 2);
    },
  );

  testWidgets(
    'an immediately opened handover still rejects a stale confirmation',
    (tester) async {
      await _useDesktopSurface(tester);
      final item = _stockHandover();
      final api = _DelayedApprovalRefreshApiClient(item)
        ..rejectStaleHandover = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm receipt'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('stock-receipt-quantity')),
        '6',
      );
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('stock-receipt-possession')),
          )
          .onChanged!(true);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('approval-confirm-stock-received')),
      );
      await tester.pumpAndSettle();
      expect(api.attemptedStateToken, 'stock-handover:0');
      expect(find.text('Request updated'), findsOneWidget);
      expect(
        find.textContaining('This stock handover changed'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('stock-handover-compact-details')),
        findsNothing,
      );
    },
  );

  testWidgets('stock issuer cancels only after affirming continued custody', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = _stockHandover(requester: true);
    final api = _SingleApprovalApiClient(item, asRequester: true);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('My requests'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item.title));
    await tester.pumpAndSettle();

    expect(
      find.text('Pending — waiting on Adjoa Mensah to confirm'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('stock-handover-compact-details')),
      findsOneWidget,
    );
    expect(find.text('Confirm receipt'), findsNothing);
    expect(find.text('Report problem'), findsNothing);
    expect(find.text('Withdraw approval request'), findsNothing);
    expect(find.text('Cancel issuance'), findsOneWidget);
    expect(api.actions, 0);

    await tester.tap(find.text('Cancel issuance'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel stock issuance?'), findsOneWidget);
    expect(
      find.text(
        'I confirm the items are still in my custody and were not handed to Adjoa Mensah.',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('confirm-stock-issuance-cancellation')),
          )
          .onPressed,
      isNull,
    );
    tester
        .widget<CheckboxListTile>(
          find.byKey(const ValueKey('stock-cancellation-custody-affirmation')),
        )
        .onChanged!(true);
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('confirm-stock-issuance-cancellation')),
    );
    await tester.pumpAndSettle();

    expect(api.actions, 1);
    expect(api.lastAction, 'CANCEL');
    expect(api.lastItemsStillInIssuerCustody, isTrue);
  });

  testWidgets('stock recipient reports a handover problem with a reason', (
    tester,
  ) async {
    await _useDesktopSurface(tester);
    final item = _stockHandover();
    final api = _SingleApprovalApiClient(item);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(item.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report problem'));
    await tester.pumpAndSettle();

    expect(find.text('Report a stock problem'), findsOneWidget);
    expect(
      find.text('Explain what is wrong, such as the item or quantity.'),
      findsOneWidget,
    );
    final reason = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(reason, 'Two books are missing');
    await tester.tap(find.widgetWithText(FilledButton, 'Report problem'));
    await tester.pumpAndSettle();

    expect(api.actions, 1);
    expect(api.lastAction, 'REJECT');
    expect(api.lastReason, 'Two books are missing');
  });

  testWidgets(
    'group discount approval uses the application review before deciding',
    (tester) async {
      await _useDesktopSurface(tester);
      final item = ApprovalItem.fromJson({
        'key': 'WAIVER_APPLICATION:1',
        'type': 'WAIVER_APPLICATION',
        'entityId': 1,
        'category': 'Group adjustments',
        'title': 'New discount · Support',
        'status': 'PENDING_APPROVAL',
        'stateToken': '0',
        'canApprove': true,
        'canReject': true,
        'sourcePage': 'fees',
      });
      final api = _SingleApprovalApiClient(
        item,
        client: MockClient((request) async {
          expect(request.url.path, endsWith('/waiver-applications/1'));
          return http.Response(jsonEncode(_groupApplication()), 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();
      expect(find.text('Discount application details'), findsOneWidget);
      expect(find.text('Primary 1 · Tuition'), findsOneWidget);
      expect(find.text('Total proposed discount'), findsOneWidget);
      expect(find.text('GH₵ 30.00'), findsWidgets);
      expect(find.widgetWithText(ChoiceChip, 'Eligible (1)'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Skipped (1)'), findsOneWidget);
      final studentScroll = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Skipped Candidate'),
        100,
        scrollable: studentScroll,
      );
      expect(find.text('Skipped Candidate'), findsOneWidget);
      expect(
        find.byTooltip('Selected fee has not been assessed'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Eligible Candidate'),
        -100,
        scrollable: studentScroll,
      );
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('Discount'), findsOneWidget);
      expect(find.text('−GH₵ 30.00'), findsOneWidget);
      expect(find.text('Final fees'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('application-final-fees-STU-1')),
        findsOneWidget,
      );
      expect(find.textContaining('Requested by Requester'), findsOneWidget);
      expect(
        tester.getTopLeft(find.textContaining('Requested by Requester')).dy,
        greaterThan(tester.getTopLeft(find.text('Eligible Candidate')).dy),
      );
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(ExpansionTile),
        ),
        findsNothing,
      );
      expect(find.text('View details'), findsNothing);
      expect(find.text('Approve').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Approve').hitTestable());
      await tester.pumpAndSettle();
      expect(api.lastAction, 'APPROVE');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('approved surcharge history uses the same compact review', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final item = ApprovalItem.fromJson({
      'key': 'WAIVER_APPLICATION:1',
      'type': 'WAIVER_APPLICATION',
      'entityId': 1,
      'category': 'Group adjustments',
      'title': 'New surcharge · Contribution',
      'status': 'APPROVED',
      'academicPeriod': 'First Term · 2025-2026',
      'sourcePage': 'fees',
    });
    final api = _SingleApprovalApiClient(
      item,
      client: MockClient((request) async {
        expect(request.url.path, endsWith('/waiver-applications/1'));
        return http.Response(
          jsonEncode(_groupApplication(approved: true, surcharge: true)),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item.title));
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);
    expect(find.text('Surcharge application details'), findsOneWidget);
    expect(find.text('Contribution'), findsOneWidget);
    expect(find.text('Total approved surcharge'), findsOneWidget);
    expect(find.textContaining('Approved by Approver'), findsOneWidget);
    expect(find.text('GH₵ 40.00'), findsOneWidget);
    expect(find.text('Financial report'), findsOneWidget);
    expect(find.text('Skipped report'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Skipped (1)'), findsOneWidget);
    expect(find.text('Request summary'), findsNothing);
    expect(find.text('View fee record'), findsNothing);
    expect(find.text('View additional details'), findsNothing);
    expect(find.text('Approve').hitTestable(), findsNothing);
    expect(find.text('Reject').hitTestable(), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Eligible Candidate'),
      100,
      scrollable: find.descendant(
        of: dialog,
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('GH₵ 40.00 per student'), findsOneWidget);
    expect(find.text('+GH₵ 40.00'), findsOneWidget);
    expect(find.text('Final fees').hitTestable(), findsOneWidget);
    expect(find.text('GH₵ 100.00'), findsOneWidget);
    expect(
      tester.getTopLeft(find.textContaining('Approved by Approver')).dy,
      greaterThan(tester.getTopLeft(find.text('Eligible Candidate')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  for (final width in [1200.0, 390.0]) {
    testWidgets(
      'movement shows the route and amount before extra details at $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 850));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final item = ApprovalItem.fromJson({
          'key': 'SCHOOL_MOVEMENT:3',
          'type': 'SCHOOL_MOVEMENT',
          'entityId': 3,
          'title': 'Account transfer · MOV-3',
          'category': 'Transactions',
          'status': 'PENDING_APPROVAL',
          'amount': 6000,
          'requesterName': 'Ben Benasco',
          'approverName': 'Julis Attaka',
          'requesterNote': 'Buy electricity',
          'sourcePage': 'transactions',
          'canApprove': true,
          'canReject': true,
          'detailSections': [
            {
              'title': 'Money movement',
              'entries': [
                {
                  'title': 'MOV-3',
                  'fields': [
                    {
                      'label': 'From',
                      'value': 'MoMo · MTN Ghana Limited · •••• 2926 · ACC-5',
                    },
                    {
                      'label': 'To',
                      'value': 'Bank · EcoBank · •••• 2183 · ACC-3',
                    },
                    {'label': 'Handled by', 'value': 'Ben Benasco'},
                  ],
                },
              ],
            },
          ],
        });
        final api = _SingleApprovalApiClient(item);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ApprovalsScreen(
                schoolId: 'SCH-1',
                repository: api,
                onOpenSource: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(item.title));
        await tester.pumpAndSettle();
        expect(find.text('GH₵ 6000.00'), findsOneWidget);
        expect(
          find.text('MoMo · MTN Ghana Limited · •••• 2926'),
          findsOneWidget,
        );
        expect(find.text('Bank · EcoBank · •••• 2183'), findsOneWidget);
        expect(find.text('Buy electricity'), findsOneWidget);
        expect(find.text('Requested by Ben Benasco'), findsOneWidget);
        expect(find.text('Handled by Ben Benasco'), findsNothing);
        expect(find.textContaining('ACC-5'), findsNothing);
        expect(find.text('Open in Transactions'), findsNothing);
        await tester.ensureVisible(find.text('More details'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('More details'));
        await tester.pumpAndSettle();
        expect(find.textContaining('ACC-5'), findsOneWidget);
        expect(find.text('Open in Transactions'), findsOneWidget);
        expect(find.text('Approve'), findsOneWidget);
        expect(find.text('Reject'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'an approver opens the selected requisition directly at $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 850));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final item = ApprovalItem.fromJson({
          'key': 'FINANCE_REQUISITION:8',
          'type': 'FINANCE_REQUISITION',
          'entityId': 8,
          'title': 'Kitchen supplies',
          'status': 'PENDING_APPROVAL',
          'sourcePage': 'expenses',
        });
        final api = _DelayedApprovalRefreshApiClient(item);
        ApprovalItem? opened;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ApprovalsScreen(
                schoolId: 'SCH-1',
                repository: api,
                onOpenSource: (value) => opened = value,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final loads = api.inboxLoads;
        await tester.tap(find.text(item.title));
        await tester.pumpAndSettle();
        expect(opened?.entityId, 8);
        expect(api.inboxLoads, loads);
        expect(find.text('Requisition details'), findsNothing);
        expect(api.actions, 0);
      },
    );

    testWidgets(
      'requisition puts amount, purpose and approver up front at $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 850));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final item = ApprovalItem.fromJson({
          'key': 'FINANCE_REQUISITION:8',
          'type': 'FINANCE_REQUISITION',
          'entityId': 8,
          'category': 'Expenses & petty cash',
          'title': 'School Bus fuel',
          'subtitle': 'REQ-2026-0E17600C · SCHOOL_FUNDS',
          'status': 'AWAITING_CHANGE_CONFIRMATION',
          'amount': 240,
          'requesterName': 'Julis Attaka',
          'approverName': 'Ben Benasco',
          'requesterNote': 'Fuel for the school bus',
          'submittedAt': '2026-12-23T23:57:00',
          'sourcePage': 'expenses',
          'detailSections': [
            {
              'title': 'Requisition',
              'entries': [
                {
                  'title': 'REQ-2026-0E17600C',
                  'subtitle': 'School Bus fuel',
                  'fields': [
                    {'label': 'Requested', 'value': '240.00'},
                    {'label': 'Funding source', 'value': 'SCHOOL_FUNDS'},
                    {'label': 'Vendor', 'value': 'Not specified'},
                    {'label': 'Category', 'value': 'Transport'},
                  ],
                },
              ],
            },
          ],
        });
        ApprovalItem? opened;
        final api = _DelayedApprovalRefreshApiClient(item, asRequester: true);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ApprovalsScreen(
                schoolId: 'SCH-1',
                repository: api,
                onOpenSource: (value) => opened = value,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('My requests'));
        await tester.pumpAndSettle();
        final loadsBeforeOpen = api.inboxLoads;
        final refreshGate = Completer<void>();
        api.refreshGate = refreshGate;
        addTearDown(refreshGate.complete);
        await tester.ensureVisible(find.text(item.title));
        await tester.pumpAndSettle();
        await tester.tap(find.text(item.title));
        await tester.pumpAndSettle();
        expect(api.inboxLoads, loadsBeforeOpen);

        final drawer = find
            .ancestor(
              of: find.text('Requisition details'),
              matching: find.byType(Material),
            )
            .first;
        for (final text in [
          'School Bus fuel',
          'REQ-2026-0E17600C',
          'Amount requested',
          'GH₵ 240.00',
          'School funds',
          'Fuel for the school bus',
          'Ben Benasco',
          'Transport',
        ]) {
          expect(
            find.descendant(of: drawer, matching: find.text(text)),
            findsOneWidget,
          );
        }
        expect(find.text('Request summary'), findsNothing);
        expect(find.text('View additional details'), findsNothing);
        expect(find.text('Not specified'), findsNothing);
        final action = find.text('Open in Expenses & Petty Cash');
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(opened?.entityId, 8);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final width in [1200.0, 390.0]) {
    testWidgets(
      'expense reversal approval keeps decision-critical facts visible at $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final item = _expenseReversalApproval();
        final api = _SingleApprovalApiClient(item);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ApprovalsScreen(schoolId: 'SCH-1', repository: api),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(item.title));
        await tester.pumpAndSettle();

        expect(find.text('Expense reversal'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('expense-reversal-compact-details')),
          findsOneWidget,
        );
        final body = find.byKey(
          const ValueKey('expense-reversal-compact-details'),
        );
        Finder detail(String text) =>
            find.descendant(of: body, matching: find.text(text));
        for (final text in [
          'EXP-2026-D6CB5C27',
          'Monitor repair',
          'Full amount to reverse',
          'GH₵ 500.00',
          'Recording error',
          'This amount will return to the Cash pocket.',
          'Expense was recorded mistakenly.',
          'Original expense details',
        ]) {
          expect(detail(text), findsOneWidget);
        }
        expect(detail('Mr. Tech'), findsNothing);
        expect(detail('RCT-1002'), findsNothing);
        await tester.tap(detail('Original expense details'));
        await tester.pumpAndSettle();
        for (final text in ['Float - Cash', 'Cash', 'Mr. Tech', 'RCT-1002']) {
          expect(detail(text), findsOneWidget);
        }
        expect(detail('GH₵ 500.00'), findsOneWidget);
        await tester.tap(detail('Original expense details'));
        await tester.pumpAndSettle();
        expect(find.text('Request summary'), findsNothing);
        expect(find.text('View additional details'), findsNothing);
        expect(find.text('Approve').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Approve').hitTestable());
        await tester.pumpAndSettle();
        expect(find.text('Approve expense reversal'), findsOneWidget);
        expect(
          find.text('Explain why reversing this expense is correct.'),
          findsOneWidget,
        );
        expect(api.actions, 0);
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextFormField),
          ),
          'The original expense and evidence were verified.',
        );
        await tester.tap(find.text('Approve reversal'));
        await tester.pumpAndSettle();
        expect(api.actions, 1);
        expect(api.lastAction, 'APPROVE');
        expect(
          api.lastReason,
          'The original expense and evidence were verified.',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Future<void> _useDesktopSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1200, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Map<String, dynamic> _groupApplication({
  bool approved = false,
  bool surcharge = false,
}) {
  final adjustment = surcharge ? 40 : 30;
  return {
    'id': 1,
    'revisionNumber': 1,
    'changeType': 'NEW',
    'status': approved ? 'ACTIVE' : 'PENDING_APPROVAL',
    'version': 0,
    'requesterName': 'Requester',
    'approverName': 'Approver',
    'createdAt': [2026, 12, 19, 19, 51],
    if (approved) 'decidedAt': [2026, 12, 19, 19, 53],
    'canApprove': !approved,
    'preview': {
      'definition': {
        'templateName': surcharge ? 'Contribution' : 'Support',
        'adjustmentType': surcharge ? 'SURCHARGE' : 'DISCOUNT',
        'targetLabel': 'Primary 1',
        'feeScope': 'SELECTED_FEE_ITEMS',
        'feeNames': ['Tuition'],
        'valueType': surcharge ? 'FIXED_AMOUNT' : 'PERCENTAGE',
        'value': surcharge ? 40 : 50,
        'reason': 'Financial support',
      },
      'eligibleStudents': 1,
      'skippedStudents': 1,
      'totalEligibleFees': 60,
      'proposedDiscount': adjustment,
      'discountChange': adjustment,
      'students': [
        {
          'customStudentId': 'STU-1',
          'studentName': 'Eligible Candidate',
          'sectionName': 'Section 1',
          'eligible': true,
          'reason': 'Eligible',
          'eligibleAmount': 60,
          'proposedDiscount': adjustment,
          'previousPayable': 60,
          'proposedPayable': surcharge ? 100 : 30,
        },
        {
          'customStudentId': 'STU-2',
          'studentName': 'Skipped Candidate',
          'sectionName': 'Section 2',
          'eligible': false,
          'reason': 'Selected fee has not been assessed',
        },
      ],
    },
  };
}

ApprovalItem _recordChange({
  bool requester = false,
  bool extraSections = false,
}) => ApprovalItem.fromJson({
  'key': 'STUDENT_RECORD_CHANGE:1',
  'type': 'STUDENT_RECORD_CHANGE',
  'entityId': 1,
  'category': 'Student records',
  'title': 'Record change · Kojo Boateng',
  'subtitle': 'STU-44',
  'status': 'PENDING_APPROVAL',
  'requesterName': 'Kofi Nketia',
  'approverName': 'Adjoa Mensah',
  'requesterNote': 'Updated medical information',
  'reason': 'Updated medical information',
  'createdAt': '2026-08-30T20:56:00',
  'canApprove': !requester,
  'canReject': !requester,
  'canWithdraw': requester,
  'sourcePage': 'students',
  'detailSections': [
    {
      'title': 'Medical details',
      'entries': [
        {
          'title': 'Blood group',
          'fields': [
            {'label': 'Before', 'value': 'Not recorded'},
            {'label': 'Proposed', 'value': 'B+', 'emphasized': true},
          ],
        },
        if (extraSections)
          {
            'title': 'Food allergies',
            'fields': [
              {'label': 'Before', 'value': 'Milk'},
              {
                'label': 'Proposed',
                'value': 'Not recorded',
                'emphasized': true,
              },
            ],
          },
      ],
    },
    if (extraSections)
      {
        'title': 'Personal details',
        'entries': [
          {
            'title': 'First name',
            'fields': [
              {'label': 'Before', 'value': 'Kojo'},
              {'label': 'Proposed', 'value': 'Kwadwo', 'emphasized': true},
            ],
          },
        ],
      },
  ],
});

ApprovalItem _expenseReversalApproval() => ApprovalItem.fromJson({
  'key': 'FINANCE_EXPENSE_REVERSAL:29',
  'type': 'FINANCE_EXPENSE_REVERSAL',
  'entityId': 29,
  'category': 'Expenses',
  'title': 'Expense reversal · REV-2026-22997BF1',
  'subtitle': 'EXP-2026-D6CB5C27',
  'status': 'PENDING_APPROVAL',
  'amount': 500,
  'requesterName': 'Kofi Nketia',
  'approverName': 'Adjoa Mensah',
  'requesterNote': 'Expense was recorded mistakenly.',
  'submittedAt': '2026-09-12T14:17:00',
  'canApprove': true,
  'canReject': true,
  'sourcePage': 'expenses',
  'detailSections': [
    {
      'title': 'Expense reversal request',
      'entries': [
        {
          'title': 'REV-2026-22997BF1',
          'fields': [
            {'label': 'Expense ID', 'value': 'EXP-2026-D6CB5C27'},
            {'label': 'Description', 'value': 'Monitor repair'},
            {'label': 'Recorded amount', 'value': 'GH₵ 500.00'},
            {'label': 'Amount to reverse', 'value': 'GH₵ 500.00'},
            {'label': 'Funding source', 'value': 'Float - Cash'},
            {'label': 'Payment channel', 'value': 'FLOAT_CASH'},
            {'label': 'Payee', 'value': 'Mr. Tech'},
            {'label': 'Receipt', 'value': 'RCT-1002'},
            {'label': 'Reason type', 'value': 'Recording error'},
            {
              'label': 'Financial effect',
              'value': 'GH₵ 500.00 will return to the CASH pocket.',
            },
            {'label': 'Requester', 'value': 'Kofi Nketia'},
            {'label': 'Approver', 'value': 'Adjoa Mensah'},
          ],
        },
      ],
    },
  ],
});

ApprovalItem _inventoryAdjustmentApproval() => ApprovalItem.fromJson({
  'key': 'SHOP_INVENTORY_ADJUSTMENT:7',
  'type': 'SHOP_INVENTORY_ADJUSTMENT',
  'entityId': 7,
  'category': 'Inventory',
  'title': 'Inventory adjustment · chalk · Red',
  'subtitle': '23 → 22 box',
  'status': 'PENDING_APPROVAL',
  'requesterName': 'Adjoa Mensah',
  'approverName': 'Kofi Nketia',
  'requesterNote': 'One damaged box',
  'canApprove': true,
  'canReject': true,
  'detailSections': [
    {
      'title': 'Inventory change',
      'entries': [
        {
          'title': 'chalk · Red',
          'subtitle': 'stock reduction',
          'fields': [
            {'label': 'Current unassigned quantity', 'value': '23 box'},
            {
              'label': 'Proposed unassigned quantity',
              'value': '22 box',
              'emphasized': true,
            },
            {'label': 'Quantity change', 'value': '-1 box'},
            {'label': 'Reason', 'value': 'One damaged box'},
          ],
        },
      ],
    },
  ],
});

ApprovalItem _stockHandover({bool requester = false}) => ApprovalItem.fromJson({
  'key': 'SHOP_STOCK_HANDOVER:501',
  'type': 'SHOP_STOCK_HANDOVER',
  'entityId': 501,
  'category': 'Inventory',
  'title': 'Stock handover · Exercise Book · 80 pages',
  'subtitle': '6 units → Adjoa Mensah',
  'status': 'PENDING_ACCEPTANCE',
  'requesterName': 'Kofi Nketia',
  'approverName': 'Adjoa Mensah',
  'requesterNote': 'Count before confirming',
  'stateToken': 'stock-handover:0',
  'stockHandoverQuantity': 6,
  'canApprove': !requester,
  'canReject': !requester,
  'canWithdraw': requester,
  'sourcePage': 'shop',
  'detailSections': [
    {
      'title': 'Stock handover',
      'description':
          'The recipient must physically receive and count this stock.',
      'entries': [
        {
          'title': 'Exercise Book · 80 pages',
          'subtitle': 'Recipient confirmation',
          'fields': [
            {'label': 'Quantity', 'value': '6 units', 'emphasized': true},
            {'label': 'Issued to', 'value': 'Adjoa Mensah'},
            {'label': 'Issued by', 'value': 'Kofi Nketia'},
            {'label': 'Location', 'value': 'Main store'},
            {'label': 'Issue note', 'value': 'Count before confirming'},
          ],
        },
      ],
    },
  ],
});

ApprovalItem _reconciliation({required String status}) =>
    ApprovalItem.fromJson({
      'key': 'SHOP_RECONCILIATION:12',
      'type': 'SHOP_RECONCILIATION',
      'entityId': 12,
      'category': 'Reconciliation',
      'title': 'Independent count · Adjoa Mensah',
      'subtitle': '1 Sep 2026 · 08:00 → 1 Sep 2026 · 17:00',
      'status': status,
      'requesterName': 'Kofi Nketia',
      'approverName': status == 'AWAITING_SELLER_ACK'
          ? 'Adjoa Mensah'
          : 'Ama Manager',
      'reason': '',
      'requesterNote': 'Routine close-of-day count',
      'stateToken': '4',
      'canApprove': true,
      'canReject': true,
      'canWithdraw': false,
      'sourcePage': 'shop',
      'detailSections': [
        {
          'title': 'Independent stock and money count',
          'description': 'The staff member acknowledges the count first.',
          'entries': [
            {
              'title': 'Blue Ballpoint Pen',
              'subtitle': 'Adjoa Mensah',
              'fields': [
                {'label': 'Expected', 'value': '10'},
                {'label': 'Counted', 'value': '9'},
                {'label': 'Difference', 'value': '-1', 'emphasized': true},
              ],
            },
          ],
        },
      ],
    });

ApprovalItem _itemExemption({
  required bool requester,
  bool quantityChange = false,
}) => ApprovalItem.fromJson({
  'key': quantityChange
      ? 'STUDENT_ITEM_QUANTITY_ADJUSTMENT:91'
      : 'STUDENT_ITEM_EXEMPTION:91',
  'type': quantityChange
      ? 'STUDENT_ITEM_QUANTITY_ADJUSTMENT'
      : 'STUDENT_ITEM_EXEMPTION',
  'entityId': 91,
  'category': 'Items & supplies',
  'title': quantityChange
      ? 'Item quantity adjustment · Ama Mensah'
      : 'Item exemption · Ama Mensah',
  'subtitle': quantityChange
      ? 'Exercise books · 5 books → 3 books'
      : 'Exercise books · 5 books',
  'status': 'PENDING_APPROVAL',
  'requesterName': 'Nana Boateng',
  'approverName': 'Adjoa Mensah',
  'requesterNote': 'Medical accommodation',
  'detailSections': [
    {
      'title': quantityChange
          ? 'Student item quantity adjustment'
          : 'Student item exemption',
      'entries': [
        {
          // The backend provides named fields, not an entry title or subtitle.
          'title': null,
          'subtitle': null,
          'fields': [
            {'label': 'Academic period', 'value': 'First Term · 2026-2027'},
            {'label': 'Student', 'value': 'Ama Mensah'},
            {'label': 'Student ID', 'value': 'STU-44'},
            {'label': 'Class', 'value': 'Basic 4'},
            {'label': 'Item', 'value': 'Exercise books'},
            {
              'label': 'Current requirement',
              'value': '5 books',
              'emphasized': true,
            },
            {'label': 'Already received', 'value': '1 books'},
            {
              'label': quantityChange
                  ? 'Proposed quantity'
                  : 'Requested change',
              'value': quantityChange
                  ? '3 books'
                  : 'Exempt the student from the remaining quantity',
            },
            {'label': 'Reason', 'value': 'Medical accommodation'},
          ],
        },
      ],
    },
  ],
  'canApprove': !requester,
  'canReject': !requester,
  'canWithdraw': requester,
  'sourcePage': 'students',
});

ApprovalItem _requiredItemsApproval() => ApprovalItem(
  key: 'CLASS_REQUIREMENT:2',
  type: 'CLASS_REQUIREMENT',
  entityId: 2,
  category: 'Items & supplies',
  title: 'Required items · KG1',
  subtitle: '1 item · Version 2',
  status: 'PENDING_APPROVAL',
  requesterName: 'Nana Boateng',
  approverName: 'Adjoa Mensah',
  reason: '',
  createdAt: DateTime(2026, 8, 23, 15),
  submittedAt: DateTime(2026, 8, 24, 9),
  academicPeriod: 'First Term · 2026-2027',
  version: 2,
  detailSections: const [
    ApprovalDetailSection(
      title: 'Required items',
      description: 'The exact supplies submitted by the requester.',
      entries: [
        ApprovalDetailEntry(
          title: 'Exercise Books',
          subtitle: 'Stationery',
          fields: [
            ApprovalDetailField(
              label: 'Quantity',
              value: '6 books',
              emphasized: false,
            ),
            ApprovalDetailField(
              label: 'Due date',
              value: '2026-09-02',
              emphasized: false,
            ),
            ApprovalDetailField(
              label: 'Estimated unit price',
              value: 'GH₵ 15.00',
              emphasized: false,
            ),
            ApprovalDetailField(
              label: 'Estimated total',
              value: 'GH₵ 90.00',
              emphasized: true,
            ),
          ],
        ),
      ],
    ),
  ],
  canApprove: true,
  canReject: true,
  canWithdraw: false,
  sourcePage: 'fees',
);

ApprovalItem _feeAdjustmentApproval() => ApprovalItem(
  key: 'FEE_ADJUSTMENT:3',
  type: 'FEE_ADJUSTMENT',
  entityId: 3,
  category: 'Fee adjustments',
  title: 'Discount · Kojo Nyarko',
  subtitle: 'Examination Fee',
  status: 'PENDING_APPROVAL',
  amount: 90,
  requesterName: 'Nana Boateng',
  approverName: 'Adjoa Mensah',
  reason: 'Scholarship support',
  createdAt: DateTime(2026, 8, 23, 15),
  submittedAt: DateTime(2026, 8, 24, 9),
  academicPeriod: 'First Term · 2026-2027',
  detailSections: const [
    ApprovalDetailSection(
      title: 'Adjustment request',
      description: 'The exact student fee change submitted for approval.',
      entries: [
        ApprovalDetailEntry(
          title: '',
          subtitle: '',
          fields: [
            ApprovalDetailField(
              label: 'Student',
              value: 'Kojo Nyarko',
              emphasized: false,
            ),
            ApprovalDetailField(
              label: 'Amount',
              value: '-GH₵ 90.00',
              emphasized: true,
            ),
          ],
        ),
      ],
    ),
  ],
  canApprove: true,
  canReject: true,
  canWithdraw: false,
  sourcePage: 'fees',
);

ApprovalItem _paymentReversalApproval() => ApprovalItem(
  key: 'PAYMENT_REVERSAL:4',
  type: 'PAYMENT_REVERSAL',
  entityId: 4,
  category: 'Payment reversals',
  title: 'Payment reversal · Ama Ofori',
  subtitle: 'Payment PAY-2026-0041',
  status: 'PENDING_APPROVAL',
  amount: 500,
  requesterName: 'Nana Boateng',
  approverName: 'Adjoa Mensah',
  reason: 'Duplicate payment',
  createdAt: DateTime(2026, 8, 23, 15),
  submittedAt: DateTime(2026, 8, 24, 9),
  academicPeriod: 'First Term · 2026-2027',
  detailSections: const [
    ApprovalDetailSection(
      title: 'Payment reversal request',
      description: 'The original payment submitted for reversal.',
      entries: [
        ApprovalDetailEntry(
          title: '',
          subtitle: '',
          fields: [
            ApprovalDetailField(
              label: 'Student',
              value: 'Ama Ofori',
              emphasized: false,
            ),
            ApprovalDetailField(
              label: 'Payment reference',
              value: 'PAY-2026-0041',
              emphasized: false,
            ),
            ApprovalDetailField(
              label: 'Amount to reverse',
              value: 'GH₵ 500.00',
              emphasized: true,
            ),
            ApprovalDetailField(
              label: 'Reason for reversal',
              value: 'Duplicate payment',
              emphasized: false,
            ),
          ],
        ),
      ],
    ),
  ],
  canApprove: true,
  canReject: true,
  canWithdraw: false,
  sourcePage: 'fees',
);

ApprovalItem _scoreCorrection({
  bool requester = false,
  String status = 'PENDING_APPROVAL',
  bool evaluation = false,
  bool reportWasPublished = true,
}) => ApprovalItem(
  key: '${evaluation ? 'REPORT_CORRECTION' : 'REPORT_SCORE_CORRECTION'}:91',
  type: evaluation ? 'REPORT_CORRECTION' : 'REPORT_SCORE_CORRECTION',
  entityId: 91,
  category: evaluation ? 'Report corrections' : 'Score corrections',
  title: evaluation
      ? 'Evaluation ratings correction'
      : 'Score correction · English Language CAT1',
  subtitle: evaluation
      ? 'STU-E41A3E-4032 · Evaluation ratings'
      : 'STU-E41A3E-4032 · 9.5/10 → 10/10',
  status: status,
  requesterName: 'Sena Owusu',
  approverName: 'Adjoa Mensah',
  reason: 'Correcting a transcription error.',
  requesterNote: 'Correcting a transcription error.',
  submittedAt: DateTime(2026, 9, 27, 9),
  createdAt: DateTime(2026, 9, 27, 9),
  academicPeriod: 'First Term · 2026-2027',
  detailSections: const [
    ApprovalDetailSection(
      title: 'Requested score change',
      description:
          'The official score remains unchanged until the assigned approver accepts this correction.',
      entries: [
        ApprovalDetailEntry(
          title: 'STU-E41A3E-4032',
          subtitle: 'English Language CAT1',
          fields: [
            ApprovalDetailField(
              label: 'Current score',
              value: '9.5/10',
              emphasized: false,
            ),
            ApprovalDetailField(
              label: 'Proposed score',
              value: '10/10',
              emphasized: true,
            ),
            ApprovalDetailField(
              label: 'Requested by',
              value: 'Sena Owusu',
              emphasized: false,
            ),
            ApprovalDetailField(
              label: 'Assigned approver',
              value: 'Adjoa Mensah',
              emphasized: false,
            ),
          ],
        ),
      ],
    ),
  ],
  canApprove: !requester && status == 'PENDING_APPROVAL',
  canReject: !requester && status == 'PENDING_APPROVAL',
  canWithdraw: status == 'PENDING_APPROVAL',
  sourcePage: evaluation ? 'evaluations' : 'assessments',
  className: 'Creche - Section 1',
  reportWasPublished: reportWasPublished,
);

class _SingleApprovalApiClient extends ApprovalApiClient {
  _SingleApprovalApiClient(
    ApprovalItem item, {
    this.asRequester = false,
    super.client,
  }) : _item = item,
       super(accessToken: 'test');
  ApprovalItem _item;
  ApprovalItem get item => _item;
  final bool asRequester;
  int actions = 0;
  int regenerations = 0;
  int publications = 0;
  String? lastAction;
  String? lastReason;
  bool? lastItemsStillInIssuerCustody;
  int? lastReceivedQuantity;
  bool? lastItemsInRecipientPossession;

  @override
  Future<ApprovalInbox> getInbox(String schoolId) async => ApprovalInbox(
    pendingMyApproval: asRequester ? 0 : 1,
    pendingMyRequests: asRequester ? 1 : 0,
    myApprovals: asRequester ? const [] : [item],
    myRequests: asRequester ? [item] : const [],
  );

  final historyTerms = <String>[];

  @override
  Future<ApprovalHistory> getHistory(
    String schoolId, {
    required String term,
  }) async {
    historyTerms.add(term);
    return ApprovalHistory(
      items: item.pending ? [] : [item],
      currentTermId: '21',
      terms: const {'21': 'First Term · 2026-2027'},
    );
  }

  @override
  Future<ApprovalInbox> performAction({
    required String schoolId,
    required ApprovalItem item,
    required String action,
    String reason = '',
    int? approverId,
    bool itemsStillInIssuerCustody = false,
    int? receivedQuantity,
    bool? itemsInRecipientPossession,
  }) async {
    actions++;
    lastAction = action;
    lastReason = reason;
    lastItemsStillInIssuerCustody = itemsStillInIssuerCustody;
    lastReceivedQuantity = receivedQuantity;
    lastItemsInRecipientPossession = itemsInRecipientPossession;
    if ((item.type == 'REPORT_SCORE_CORRECTION' ||
            item.type == 'REPORT_CORRECTION') &&
        action == 'APPROVE') {
      _item = _scoreCorrection(
        requester: asRequester,
        status: 'APPROVED_REGENERATION_REQUIRED',
        evaluation: item.type == 'REPORT_CORRECTION',
        reportWasPublished: item.reportWasPublished,
      );
    } else if ((item.type == 'REPORT_SCORE_CORRECTION' ||
            item.type == 'REPORT_CORRECTION') &&
        action == 'CANCEL') {
      _item = _scoreCorrection(
        requester: asRequester,
        status: 'CANCELLED',
        evaluation: item.type == 'REPORT_CORRECTION',
        reportWasPublished: item.reportWasPublished,
      );
    }
    return getInbox(schoolId);
  }

  @override
  Future<ApprovalInbox> regenerateReportCorrection({
    required String schoolId,
    required int requestId,
  }) async {
    regenerations++;
    _item = _scoreCorrection(
      requester: asRequester,
      status: _item.reportWasPublished
          ? 'REGENERATED_AWAITING_PUBLICATION'
          : 'REGENERATED',
      evaluation: _item.type == 'REPORT_CORRECTION',
      reportWasPublished: _item.reportWasPublished,
    );
    return getInbox(schoolId);
  }

  @override
  Future<ApprovalInbox> publishReportCorrection({
    required String schoolId,
    required int requestId,
  }) async {
    publications++;
    _item = _scoreCorrection(
      requester: asRequester,
      status: 'REPUBLISHED',
      evaluation: _item.type == 'REPORT_CORRECTION',
      reportWasPublished: _item.reportWasPublished,
    );
    return getInbox(schoolId);
  }
}

class _FakeApprovalApiClient extends ApprovalApiClient {
  _FakeApprovalApiClient() : super(accessToken: 'test');

  String? lastAction;
  var approved = false;

  ApprovalItem get approval => ApprovalItem(
    key: 'FEE_STRUCTURE:1',
    type: 'FEE_STRUCTURE',
    entityId: 1,
    category: 'Fees',
    title: 'Fee structure · Basic 1 Stream A',
    subtitle: '2 fee items · Version 1',
    status: 'PENDING_APPROVAL',
    amount: 1200,
    requesterName: 'Nana Boateng',
    approverName: 'Adjoa Mensah',
    reason: '',
    submittedAt: DateTime(2026, 8, 24, 9),
    createdAt: DateTime(2026, 8, 23, 15),
    academicPeriod: 'First Term · 2026-2027',
    version: 2,
    requesterNote: 'Tuition updated after budget review.',
    detailSections: const [
      ApprovalDetailSection(
        title: 'Fee items',
        description: 'The exact fee lines submitted by the requester.',
        entries: [
          ApprovalDetailEntry(
            title: 'Tuition Fee',
            subtitle: 'Tuition',
            fields: [
              ApprovalDetailField(
                label: 'Amount',
                value: 'GH₵ 1000.00',
                emphasized: true,
              ),
              ApprovalDetailField(
                label: 'Description',
                value: 'Term tuition',
                emphasized: false,
              ),
            ],
          ),
        ],
      ),
    ],
    canApprove: true,
    canReject: true,
    canWithdraw: false,
    sourcePage: 'fees',
  );

  ApprovalItem get request => ApprovalItem(
    key: 'CLASS_REQUIREMENT:2',
    type: 'CLASS_REQUIREMENT',
    entityId: 2,
    category: 'Items & supplies',
    title: 'Required items · KG1',
    subtitle: '3 items · Version 1',
    status: 'PENDING_APPROVAL',
    requesterName: 'Adjoa Mensah',
    approverName: 'Nana Boateng',
    reason: '',
    submittedAt: DateTime(2026, 8, 24, 10),
    canApprove: false,
    canReject: false,
    canWithdraw: true,
    sourcePage: 'fees',
  );

  @override
  Future<ApprovalInbox> getInbox(String schoolId) async => ApprovalInbox(
    pendingMyApproval: approved ? 0 : 1,
    pendingMyRequests: 1,
    myApprovals: approved ? const [] : [approval],
    myRequests: [request],
  );

  @override
  Future<ApprovalInbox> performAction({
    required String schoolId,
    required ApprovalItem item,
    required String action,
    String reason = '',
    int? approverId,
    bool itemsStillInIssuerCustody = false,
    int? receivedQuantity,
    bool? itemsInRecipientPossession,
  }) async {
    lastAction = action;
    if (action == 'APPROVE') approved = true;
    return getInbox(schoolId);
  }
}

class _ManyApprovalsApiClient extends ApprovalApiClient {
  _ManyApprovalsApiClient() : super(accessToken: 'test');

  @override
  Future<ApprovalInbox> getInbox(String schoolId) async {
    final items = List.generate(10, (index) {
      final number = index + 1;
      return ApprovalItem(
        key: 'TEST:$number',
        type: 'TEST',
        entityId: number,
        category: number.isEven ? 'Fees' : 'Items & supplies',
        title: 'Approval ${number.toString().padLeft(2, '0')}',
        subtitle: 'Reference TEST-$number',
        status: number.isEven ? 'PENDING_APPROVAL' : 'PENDING_REVIEW',
        requesterName: 'Requester ${number.toString().padLeft(2, '0')}',
        approverName: 'Adjoa Mensah',
        reason: '',
        submittedAt: DateTime(2026, 9, number),
        canApprove: true,
        canReject: true,
        canWithdraw: false,
        sourcePage: 'test',
      );
    });
    return ApprovalInbox(
      pendingMyApproval: items.length,
      pendingMyRequests: 0,
      myApprovals: items,
      myRequests: const [],
    );
  }
}

class _DelayedApprovalRefreshApiClient extends _SingleApprovalApiClient {
  _DelayedApprovalRefreshApiClient(super.item, {super.asRequester});
  int inboxLoads = 0;
  Completer<void>? refreshGate;
  bool rejectStaleHandover = false;
  String? attemptedStateToken;

  @override
  Future<ApprovalInbox> getInbox(String schoolId) async {
    inboxLoads++;
    final gate = refreshGate;
    if (gate != null) await gate.future;
    return super.getInbox(schoolId);
  }

  @override
  Future<ApprovalInbox> performAction({
    required String schoolId,
    required ApprovalItem item,
    required String action,
    String reason = '',
    int? approverId,
    bool itemsStillInIssuerCustody = false,
    int? receivedQuantity,
    bool? itemsInRecipientPossession,
  }) async {
    attemptedStateToken = item.stateToken;
    if (rejectStaleHandover) {
      throw const ApprovalApiException(
        'This stock handover changed after you opened it.',
        409,
      );
    }
    return super.performAction(
      schoolId: schoolId,
      item: item,
      action: action,
      reason: reason,
      approverId: approverId,
      itemsStillInIssuerCustody: itemsStillInIssuerCustody,
      receivedQuantity: receivedQuantity,
      itemsInRecipientPossession: itemsInRecipientPossession,
    );
  }
}

class _ConflictApprovalApiClient extends _FakeApprovalApiClient {
  var inboxLoads = 0;

  @override
  Future<ApprovalInbox> getInbox(String schoolId) async {
    inboxLoads += 1;
    return super.getInbox(schoolId);
  }

  @override
  Future<ApprovalInbox> performAction({
    required String schoolId,
    required ApprovalItem item,
    required String action,
    String reason = '',
    int? approverId,
    bool itemsStillInIssuerCustody = false,
    int? receivedQuantity,
    bool? itemsInRecipientPossession,
  }) async {
    throw const ApprovalApiException(
      'This request has already been approved.',
      409,
    );
  }
}
