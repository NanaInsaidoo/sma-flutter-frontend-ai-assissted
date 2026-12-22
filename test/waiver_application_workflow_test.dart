import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/fees/data/fee_api_client.dart';
import 'package:school_management_app/src/fees/domain/fee_models.dart';
import 'package:school_management_app/src/fees/domain/waiver_application_models.dart';
import 'package:school_management_app/src/fees/presentation/waiver_applications_content.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

void main() {
  for (final surcharge in [false, true]) {
    testWidgets(
      '${surcharge ? 'surcharge' : 'discount'} template saves specific catalogue selections and closes cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        Map<String, dynamic>? saved;
        final api = FeeApiClient(
          accessToken: 'test',
          client: MockClient((request) async {
            if (request.url.path.endsWith('/fee-master'))
              return _json(_catalogue);
            if (request.url.path.endsWith('/waiver-types')) {
              saved = jsonDecode(request.body) as Map<String, dynamic>;
              return _json({...saved!, 'id': 10, 'active': true});
            }
            return http.Response('Unknown endpoint', 404);
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  onPressed: () => showWaiverTemplateDialog(
                    context,
                    api: api,
                    schoolId: 'SCH-QA',
                  ),
                  child: const Text('Open editor'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open editor'));
        await tester.pumpAndSettle();
        if (surcharge) {
          await tester.tap(find.byKey(const Key('template-adjustment-type')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Surcharge').last);
          await tester.pumpAndSettle();
        }
        await tester.enterText(find.byType(TextField).at(0), 'Tuition support');
        await tester.enterText(
          find.byType(TextField).at(2),
          surcharge ? '150' : '20',
        );
        await tester.tap(find.text('All assessed fees'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Specific fee items').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.widgetWithText(FilterChip, 'Tuition'));
        await tester.tap(find.widgetWithText(FilterChip, 'Tuition'));
        await tester.tap(find.text('Save template'));
        await tester.pumpAndSettle();
        expect(saved?['feeMasterItemIds'], [90]);
        expect(saved?['scope'], 'SELECTED_FEE_ITEMS');
        expect(saved?['defaultValue'], surcharge ? 150 : 20);
        expect(saved?['adjustmentType'], surcharge ? 'SURCHARGE' : 'DISCOUNT');
        expect(find.text('Open editor'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '${surcharge ? 'surcharge' : 'discount'} group preview shows student impact and sends the reviewed snapshot',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        Map<String, dynamic>? previewRequest;
        Map<String, dynamic>? submitted;
        final api = FeeApiClient(
          accessToken: 'test',
          client: MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/waiver-applications/options')) {
              return _json(_targetOptions);
            }
            if (path.endsWith('/fee-master')) return _json(_catalogue);
            if (path.endsWith('/fee-adjustments/approvers'))
              return _json([
                {'id': 1, 'name': 'Requester', 'role': 'BURSAR'},
                {'id': 2, 'name': 'Approver QA', 'role': 'ADMINISTRATOR'},
              ]);
            if (path.endsWith('/waiver-applications/preview')) {
              previewRequest = jsonDecode(request.body) as Map<String, dynamic>;
              return _json(
                _preview(
                  previewRequest!,
                  surcharge: surcharge,
                  adjustedDiscount: !surcharge,
                ),
              );
            }
            if (path.endsWith('/waiver-applications') &&
                request.method == 'POST') {
              submitted = jsonDecode(request.body) as Map<String, dynamic>;
              return _json({
                'id': 21,
                'groupKey': 'qa',
                'revisionNumber': 1,
                'version': 0,
                'status': 'PENDING_APPROVAL',
                'changeType': 'NEW',
                'preview': _preview(
                  previewRequest!,
                  surcharge: surcharge,
                  adjustedDiscount: !surcharge,
                ),
              });
            }
            return http.Response('Unknown endpoint', 404);
          }),
        );
        final templates = [
          FeeWaiverType.fromJson({
            'id': 10,
            'name': 'Tuition support',
            'defaultValue': surcharge ? 25 : 50,
            'valueType': surcharge ? 'FIXED_AMOUNT' : 'PERCENTAGE',
            'scope': surcharge ? 'SELECTED_FEE_ITEMS' : 'ALL_FEES',
            'feeMasterItemIds': surcharge ? [90] : <int>[],
            'active': true,
            'adjustmentType': surcharge ? 'SURCHARGE' : 'DISCOUNT',
          }),
        ];
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  onPressed: () => showWaiverApplicationForm(
                    context,
                    api: api,
                    schoolId: 'SCH-QA',
                    termId: 5,
                    templates: templates,
                    userId: 1,
                  ),
                  child: const Text('Apply'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tuition support').last);
        await tester.pumpAndSettle();
        expect(
          find.text(
            surcharge ? 'GH₵ 25.00 surcharge per student' : '50.00% discount',
          ),
          findsOneWidget,
        );
        expect(find.text('Calculation method'), findsNothing);
        expect(
          find.widgetWithText(TextField, 'Percentage (%) *'),
          findsNothing,
        );
        expect(
          find.widgetWithText(TextField, 'Amount per student (GH₵) *'),
          findsNothing,
        );
        expect(find.text('Select whole school'), findsOneWidget);
        expect(find.byKey(const Key('group-grade')), findsNothing);
        await tester.tap(find.byKey(const Key('group-target-scope')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Select grade').last);
        await tester.pumpAndSettle();
        expect(find.text('Select all sections'), findsNothing);
        await tester.tap(find.byKey(const Key('group-grade')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Primary 1').last);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ChoiceChip>(
                find.widgetWithText(ChoiceChip, 'Select all sections'),
              )
              .selected,
          isTrue,
        );
        expect(find.widgetWithText(FilterChip, 'Primary 1 A'), findsNothing);

        await tester.tap(
          find.widgetWithText(ChoiceChip, 'Pick and choose sections'),
        );
        await tester.pumpAndSettle();
        final sectionA = find.widgetWithText(FilterChip, 'Primary 1 A');
        final sectionB = find.widgetWithText(FilterChip, 'Primary 1 B');
        final otherGradeSection = find.widgetWithText(
          FilterChip,
          'Primary 2 A',
        );
        expect(sectionB, findsOneWidget);
        expect(otherGradeSection, findsNothing);
        await tester.tap(sectionA);
        await tester.pumpAndSettle();
        if (surcharge) {
          // Switching grades clears selected sections rather than carrying their IDs across.
          await tester.tap(find.byKey(const Key('group-grade')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Primary 2').last);
          await tester.pumpAndSettle();
          expect(sectionA, findsNothing);
          expect(
            tester.widget<FilterChip>(otherGradeSection).selected,
            isFalse,
          );
          await tester.tap(find.byKey(const Key('group-grade')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Primary 1').last);
          await tester.pumpAndSettle();
          expect(tester.widget<FilterChip>(sectionA).selected, isFalse);
          expect(otherGradeSection, findsNothing);
          await tester.tap(sectionA);
          await tester.tap(sectionB);
        } else {
          await tester.tap(
            find.widgetWithText(ChoiceChip, 'Select all sections'),
          );
          await tester.pumpAndSettle();
          expect(sectionA, findsNothing);
        }
        final reason = find.widgetWithText(TextField, 'Reason *');
        await tester.ensureVisible(reason);
        await tester.enterText(reason, 'Test support');
        await tester.tap(find.text('Preview impact'));
        await tester.pumpAndSettle();
        expect(
          previewRequest?['targetScope'],
          surcharge ? 'SELECTED_SECTIONS' : 'GRADE_WIDE',
        );
        expect(previewRequest?['gradeKey'], 'GRADE:20');
        expect(previewRequest?['sectionIds'], surcharge ? [100, 101] : <int>[]);
        expect(previewRequest?['feeMasterItemIds'], surcharge ? [90] : <int>[]);
        expect(
          previewRequest?['valueType'],
          surcharge ? 'FIXED_AMOUNT' : 'PERCENTAGE',
        );
        expect(previewRequest?['value'], surcharge ? 25 : 50);
        expect(find.text('Eligible students'), findsOneWidget);
        expect(find.text('Skipped students'), findsOneWidget);
        expect(find.text(surcharge ? 'GH₵ 25.00' : 'GH₵ 102.00'), findsWidgets);
        expect(find.text('Eligible Child'), findsOneWidget);
        expect(find.text('Skipped Child'), findsOneWidget);
        expect(
          find.text('Total proposed ${surcharge ? 'surcharge' : 'discount'}'),
          findsOneWidget,
        );
        await tester.tap(find.text('Eligible Child'));
        await tester.pumpAndSettle();
        final summary = find.byType(FeeAdjustmentSummary);
        expect(summary, findsOneWidget);
        expect(
          find.descendant(
            of: summary,
            matching: find.text(
              surcharge
                  ? 'Fees eligible for surcharge'
                  : 'Fees eligible for discount',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: summary,
            matching: find.text(surcharge ? 'GH₵ 100.00' : 'GH₵ 204.00'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: summary,
            matching: find.text(
              surcharge ? 'Surcharge (fixed amount)' : 'Discount (50%)',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: summary,
            matching: find.text(surcharge ? '+GH₵ 25.00' : '−GH₵ 102.00'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: summary, matching: find.text('Total payable')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: summary,
            matching: find.text(surcharge ? 'GH₵ 125.00' : 'GH₵ 102.00'),
          ),
          findsOneWidget,
        );
        expect(find.text('View details'), findsNothing);
        expect(find.textContaining('Payable before'), findsNothing);
        expect(find.textContaining('Paid GH₵'), findsNothing);
        await tester.tap(find.widgetWithText(ChoiceChip, 'Skipped'));
        await tester.pumpAndSettle();
        expect(find.text('Eligible Child'), findsNothing);
        expect(
          find.text('Selected fee has not been assessed', findRichText: true),
          findsNothing,
        );
        expect(
          find.textContaining('Selected fee has not been assessed'),
          findsOneWidget,
        );
        await tester.tap(find.text('Skipped Child'));
        await tester.pumpAndSettle();
        expect(find.byType(FeeAdjustmentSummary), findsOneWidget);
        expect(find.text('View details'), findsNothing);
        await tester.ensureVisible(find.text('Choose approver'));
        await tester.tap(find.text('Choose approver'));
        await tester.pumpAndSettle();
        expect(find.text('Requester'), findsNothing);
        await tester.ensureVisible(find.text('Approver QA'));
        await tester.tap(find.text('Approver QA'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Send for approval'));
        await tester.pumpAndSettle();
        expect(submitted?['previewToken'], 'preview-token');
        expect(submitted?['approverId'], 2);
        expect(submitted?['draft'], previewRequest);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final acrossGrades in [false, true]) {
    testWidgets(
      acrossGrades
          ? 'a legacy cross-grade application requires a grade choice when revised'
          : 'a legacy single-grade application restores its selected sections',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final previous = WaiverApplication.fromJson({
          'id': 20,
          'status': 'ACTIVE',
          'changeType': 'NEW',
          'preview': _preview({
            'academicTermId': 5,
            'templateId': 10,
            'targetScope': 'SELECTED_SECTIONS',
            'sectionIds': acrossGrades ? [100, 102] : [100, 101],
            'feeScope': 'ALL_FEES',
            'valueType': 'PERCENTAGE',
            'value': 25,
            'reason': 'Approved support',
          }),
        });
        Map<String, dynamic>? previewRequest;
        final api = FeeApiClient(
          accessToken: 'test',
          client: MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/waiver-applications/options'))
              return _json(_targetOptions);
            if (path.endsWith('/fee-master')) return _json(_catalogue);
            if (path.endsWith('/fee-adjustments/approvers')) return _json([]);
            if (path.endsWith('/waiver-applications/preview')) {
              previewRequest = jsonDecode(request.body) as Map<String, dynamic>;
              return _json(_preview(previewRequest!));
            }
            return http.Response('Unknown endpoint', 404);
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  onPressed: () => showWaiverApplicationForm(
                    context,
                    api: api,
                    schoolId: 'SCH-QA',
                    termId: 5,
                    templates: const [],
                    userId: 1,
                    previous: previous,
                  ),
                  child: const Text('Revise'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Revise'));
        await tester.pumpAndSettle();
        final reason = find.widgetWithText(TextField, 'Reason *');
        await tester.ensureVisible(reason);
        await tester.enterText(reason, 'Review coverage');
        if (acrossGrades) {
          expect(
            find.textContaining('This application covers multiple grades'),
            findsOneWidget,
          );
          expect(find.text('Pick and choose sections'), findsNothing);
          await tester.tap(find.text('Preview impact'));
          await tester.pumpAndSettle();
          expect(previewRequest, isNull);
          await tester.ensureVisible(find.byKey(const Key('group-grade')));
          await tester.tap(find.byKey(const Key('group-grade')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Primary 2').last);
          await tester.pumpAndSettle();
          final section = find.widgetWithText(FilterChip, 'Primary 2 A');
          expect(tester.widget<FilterChip>(section).selected, isFalse);
          expect(find.widgetWithText(FilterChip, 'Primary 1 A'), findsNothing);
          await tester.tap(section);
        } else {
          expect(
            tester
                .widget<ChoiceChip>(
                  find.widgetWithText(ChoiceChip, 'Pick and choose sections'),
                )
                .selected,
            isTrue,
          );
          expect(
            tester
                .widget<FilterChip>(
                  find.widgetWithText(FilterChip, 'Primary 1 A'),
                )
                .selected,
            isTrue,
          );
          expect(
            tester
                .widget<FilterChip>(
                  find.widgetWithText(FilterChip, 'Primary 1 B'),
                )
                .selected,
            isTrue,
          );
          expect(find.widgetWithText(FilterChip, 'Primary 2 A'), findsNothing);
        }
        await tester.tap(find.text('Preview impact'));
        await tester.pumpAndSettle();
        expect(previewRequest?['targetScope'], 'SELECTED_SECTIONS');
        expect(
          previewRequest?['gradeKey'],
          acrossGrades ? 'GRADE:21' : 'GRADE:20',
        );
        expect(
          previewRequest?['sectionIds'],
          acrossGrades ? [102] : [100, 101],
        );
      },
    );
  }

  testWidgets(
    'revocation previews the existing approved amount without requiring a catalogue reload',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final definition = {
        'academicTermId': 5,
        'templateId': 10,
        'targetScope': 'SELECTED_SECTIONS',
        'sectionIds': [100],
        'feeScope': 'ALL_FEES',
        'feeMasterItemIds': [],
        'valueType': 'PERCENTAGE',
        'value': 25,
        'reason': 'Approved support',
      };
      final previous = WaiverApplication.fromJson({
        'id': 20,
        'groupKey': 'qa',
        'revisionNumber': 1,
        'status': 'ACTIVE',
        'changeType': 'NEW',
        'version': 1,
        'preview': _preview(definition),
      });
      Map<String, dynamic>? submitted;
      final api = FeeApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/fee-adjustments/approvers'))
            return _json([
              {'id': 2, 'name': 'Approver QA', 'role': 'ADMINISTRATOR'},
            ]);
          if (path.endsWith('/waiver-applications/preview')) {
            final draft = jsonDecode(request.body) as Map<String, dynamic>;
            expect(draft['revoke'], isTrue);
            expect(draft['previousApplicationId'], 20);
            return _json({
              ..._preview(draft),
              'previousDiscount': 25,
              'proposedDiscount': 0,
              'discountChange': -25,
            });
          }
          if (path.endsWith('/waiver-applications') &&
              request.method == 'POST') {
            submitted = jsonDecode(request.body) as Map<String, dynamic>;
            return _json({
              'id': 21,
              'groupKey': 'qa',
              'revisionNumber': 2,
              'status': 'PENDING_APPROVAL',
              'changeType': 'REVOCATION',
              'preview': {
                ..._preview(submitted!['draft']),
                'proposedDiscount': 0,
              },
            });
          }
          fail('Revocation unexpectedly requested $path');
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () => showWaiverApplicationForm(
                  context,
                  api: api,
                  schoolId: 'SCH-QA',
                  termId: 5,
                  templates: const [],
                  userId: 1,
                  previous: previous,
                  revoke: true,
                ),
                child: const Text('Revoke'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Revoke'));
      await tester.pumpAndSettle();
      expect(find.text('Revoke discount'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Reason *'),
        'QA revocation',
      );
      await tester.tap(find.text('Preview impact'));
      await tester.pumpAndSettle();
      expect(find.text('Review revocation'), findsOneWidget);
      expect(find.textContaining('Remove approved discount'), findsOneWidget);
      expect(find.text('GH₵ 0.00'), findsWidgets);
      await tester.ensureVisible(find.text('Choose approver'));
      await tester.tap(find.text('Choose approver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approver QA'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send for approval'));
      await tester.pumpAndSettle();
      expect(submitted?['draft']['revoke'], isTrue);
      expect(submitted?['approverId'], 2);
    },
  );

  testWidgets(
    'group applications show configured rates, amounts and dates in a compact table',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      WaiverApplication application({
        required int id,
        required String name,
        required String status,
        required String valueType,
        required double value,
        required List<int> createdAt,
        List<int>? decidedAt,
        bool surcharge = false,
      }) {
        final preview = _preview({
          'academicTermId': 5,
          'templateId': id,
          'targetScope': 'SCHOOL_WIDE',
          'feeScope': 'ALL_FEES',
          'valueType': valueType,
          'value': value,
          'reason': 'School adjustment',
          'revoke': status == 'REVOKED',
        }, surcharge: surcharge);
        (preview['definition'] as Map<String, dynamic>)['templateName'] = name;
        preview['proposedDiscount'] = status == 'REVOKED' ? 0 : 360;
        return WaiverApplication.fromJson({
          'id': id,
          'groupKey': '$id',
          'revisionNumber': 1,
          'status': status,
          'changeType': status == 'REVOKED' ? 'REVOCATION' : 'NEW',
          'createdAt': createdAt,
          'decidedAt': decidedAt,
          'preview': preview,
        });
      }

      final fixed = application(
        id: 1,
        name: 'School contribution',
        status: 'ACTIVE',
        valueType: 'FIXED_AMOUNT',
        value: 40,
        createdAt: [2026, 12, 17],
        decidedAt: [2026, 12, 19, 16, 30],
        surcharge: true,
      );
      final pending = application(
        id: 2,
        name: 'Sibling discount',
        status: 'PENDING_APPROVAL',
        valueType: 'PERCENTAGE',
        value: 12.5,
        createdAt: [2026, 12, 20],
      );
      final revoked = application(
        id: 3,
        name: 'Previous discount',
        status: 'REVOKED',
        valueType: 'PERCENTAGE',
        value: 25,
        createdAt: [2026, 12, 15],
        decidedAt: [2026, 12, 18],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: WaiverApplicationsContent(
              applications: [fixed, revoked, pending],
              error: null,
              api: FeeApiClient(
                accessToken: 'test',
                client: MockClient((_) async => http.Response('', 404)),
              ),
              schoolId: 'SCH-QA',
              termId: 5,
              templates: const [],
              userId: 1,
              onRefresh: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('GH₵ 40.00 / student'), findsOneWidget);
      expect(find.text('12.5%'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('GH₵ 360.00'), findsNothing);
      expect(find.text('Whole school'), findsNWidgets(3));
      expect(find.text('19 Dec 2026'), findsOneWidget);
      expect(find.text('20 Dec 2026'), findsOneWidget);
      expect(find.text('18 Dec 2026'), findsOneWidget);
      expect(find.text('Revision'), findsNothing);
      expect(find.text('Eligible'), findsNothing);
      expect(find.text('Skipped'), findsNothing);

      Iterable<Key?> rowKeys() => tester
          .widget<DataTable>(find.byType(DataTable))
          .rows
          .map((row) => row.key);
      expect(rowKeys(), [
        const ValueKey('group-application-2'),
        const ValueKey('group-application-1'),
        const ValueKey('group-application-3'),
      ]);
      await tester.tap(find.text('Date'));
      await tester.pumpAndSettle();
      expect(rowKeys(), [
        const ValueKey('group-application-3'),
        const ValueKey('group-application-1'),
        const ValueKey('group-application-2'),
      ]);
      await tester.tap(find.text('Amount'));
      await tester.pumpAndSettle();
      expect(rowKeys(), [
        const ValueKey('group-application-1'),
        const ValueKey('group-application-2'),
        const ValueKey('group-application-3'),
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'revision details show compact student rows and decision information on a phone',
    (tester) async {
      tester.view.physicalSize = const Size(390, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final preview = _preview({
        'academicTermId': 5,
        'templateId': 10,
        'valueType': 'FIXED_AMOUNT',
        'value': 40,
        'feeScope': 'ALL_FEES',
        'targetScope': 'SELECTED_SECTIONS',
        'sectionIds': [100],
        'reason': 'Updated the participating section',
      }, surcharge: true);
      const removalReason =
          'Outside the selected group · previous surcharge will be removed';
      preview['previousDiscount'] = 40;
      preview['proposedDiscount'] = 0;
      preview['totalEligibleFees'] = 0;
      preview['students'] = [
        {
          'customStudentId': 'STU-1',
          'studentName': 'Ato Owusuq',
          'sectionName': 'Primary 1 A',
          'eligible': true,
          'reason': removalReason,
          'previousDiscount': 40,
          'proposedDiscount': 0,
          'previousPayable': 129,
          'proposedPayable': 89,
        },
        {
          'customStudentId': 'STU-2',
          'studentName': 'Skipped Child',
          'sectionName': 'Primary 1 B',
          'eligible': false,
          'reason': 'Selected fee has not been assessed',
          'proposedPayable': 20,
        },
      ];
      final application = WaiverApplication.fromJson({
        'id': 31,
        'revisionNumber': 2,
        'status': 'ACTIVE',
        'changeType': 'REVISION',
        'requesterName': 'Requester QA',
        'approverName': 'Approver QA',
        'createdAt': [2026, 12, 19, 16, 30],
        'decidedAt': [2026, 12, 19, 17, 5],
        'admissionExemptedStudents': 1,
        'admissionEvents': [
          {
            'outcome': 'EXEMPTED',
            'removedBy': 'Admissions QA',
            'approvedBy': 'Approver QA',
            'approvedAt': [2026, 12, 19, 18, 0],
            'impact': {
              'customStudentId': 'STU-3',
              'studentName': 'Later admission',
              'sectionName': 'Primary 1 A',
              'eligible': false,
              'reason': 'Exempted at admission · Family opted out',
              'proposedPayable': 90,
            },
          },
        ],
        'preview': preview,
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () => showWaiverApplicationDetails(
                  context,
                  schoolId: 'SCH-QA',
                  loadApplication: () async => application,
                ),
                child: const Text('Open revision'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open revision'));
      await tester.pumpAndSettle();
      expect(find.text('Surcharge revision details'), findsOneWidget);
      expect(find.text('GH₵ 40.00 per student'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Eligible (1)'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Skipped (2)'), findsOneWidget);
      expect(find.text('Previous surcharge'), findsNothing);
      expect(find.text('Change in surcharge'), findsNothing);
      expect(find.textContaining('Requested by Requester QA'), findsOneWidget);
      expect(find.textContaining('Approved by Approver QA'), findsOneWidget);
      final scrollable = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Ato Owusuq'),
        75,
        scrollable: scrollable,
      );
      final row = find.byKey(const ValueKey('application-impact-STU-1'));
      expect(
        find.descendant(of: row, matching: find.text('GH₵ 0.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('GH₵ 89.00')),
        findsOneWidget,
      );
      expect(find.byTooltip(removalReason), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(ExpansionTile),
        ),
        findsNothing,
      );

      final skippedFilter = find.widgetWithText(ChoiceChip, 'Skipped (2)');
      await tester.ensureVisible(skippedFilter);
      await tester.tap(skippedFilter);
      await tester.pumpAndSettle();
      expect(find.text('Ato Owusuq'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Later admission'),
        75,
        scrollable: scrollable,
      );
      expect(find.text('Exempted'), findsOneWidget);
      expect(find.text('GH₵ 90.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'group application history shows original, revised and revoked records',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic> record(
        int id,
        String status,
        String change,
        double before,
        double after,
      ) => {
        'id': id,
        'groupKey': 'same-group',
        'revisionNumber': id,
        'status': status,
        'changeType': change,
        'version': 1,
        'requesterName': 'Requester QA',
        'approverName': 'Approver QA',
        'createdAt': [2026, 12, 19],
        'decidedAt': [2026, 12, 19],
        'canRevise': status == 'ACTIVE',
        'preview': {
          ..._preview({
            'academicTermId': 5,
            'templateId': 10,
            'valueType': 'PERCENTAGE',
            'value': 25,
            'feeScope': 'SELECTED_FEE_ITEMS',
            'targetScope': 'SELECTED_SECTIONS',
            'sectionIds': [100],
            'feeMasterItemIds': [90],
            'reason': 'QA change',
          }),
          'previousDiscount': before,
          'proposedDiscount': after,
        },
      };
      final records = [
        record(3, 'REVOKED', 'REVOCATION', 40, 0),
        record(2, 'SUPERSEDED', 'REVISION', 25, 40),
        record(1, 'SUPERSEDED', 'NEW', 0, 25),
      ];
      final api = FeeApiClient(
        accessToken: 'test',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/history')) return _json(records);
          if (request.url.path.endsWith('/1')) return _json(records.last);
          return http.Response('Unknown endpoint', 404);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: WaiverApplicationsContent(
              applications: records.map(WaiverApplication.fromJson).toList(),
              error: null,
              api: api,
              schoolId: 'SCH-QA',
              termId: 5,
              templates: const [],
              userId: 1,
              onRefresh: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Revoked'), findsOneWidget);
      expect(
        tester.widget<DataTable>(find.byType(DataTable)).rows,
        hasLength(1),
      );
      await tester.tap(find.byKey(const ValueKey('waiver-actions-3')));
      await tester.pumpAndSettle();
      expect(find.text('Revise'), findsNothing);
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Discount change history'), findsOneWidget);
      expect(find.text('Revocation 3 · Revoked'), findsOneWidget);
      expect(find.text('Revision 2 · Superseded'), findsOneWidget);
      expect(find.text('Application 1 · Superseded'), findsOneWidget);
      await tester.tap(find.text('Application 1 · Superseded'));
      await tester.pumpAndSettle();
      expect(find.text('Discount application details'), findsOneWidget);
      expect(find.text('Total approved discount'), findsOneWidget);
      expect(find.text('GH₵ 25.00'), findsWidgets);
      await tester.tap(find.byKey(const Key('waiver-detail-skipped-report')));
      await tester.pumpAndSettle();
      expect(find.text('Skipped students report'), findsOneWidget);
      expect(find.textContaining('Application 1 · Revision 1'), findsOneWidget);
      expect(find.text('1 student skipped at approval'), findsOneWidget);
      expect(find.text('Skipped Child'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);
const _targetOptions = {
  'grades': [
    {'key': 'GRADE:20', 'name': 'Primary 1'},
    {'key': 'GRADE:21', 'name': 'Primary 2'},
  ],
  'sections': [
    {'id': 100, 'gradeKey': 'GRADE:20', 'name': 'Primary 1 A'},
    {'id': 101, 'gradeKey': 'GRADE:20', 'name': 'Primary 1 B'},
    {'id': 102, 'gradeKey': 'GRADE:21', 'name': 'Primary 2 A'},
  ],
};

const _catalogue = [
  {
    'id': 90,
    'code': 'TUITION',
    'itemName': 'Tuition',
    'active': true,
    'status': 'ACTIVE',
    'hasApprovedVersion': true,
  },
  {
    'id': 91,
    'code': 'ACTIVITY',
    'itemName': 'Activities',
    'active': true,
    'status': 'ACTIVE',
    'hasApprovedVersion': true,
  },
];
Map<String, dynamic> _preview(
  Map<String, dynamic> draft, {
  bool surcharge = false,
  bool adjustedDiscount = false,
}) => {
  'definition': {
    ...draft,
    'templateName': 'Tuition support',
    'targetLabel': 'Primary 1 A, Primary 1 B',
    'feeNames': adjustedDiscount ? <String>[] : ['Tuition'],
    'adjustmentType': surcharge ? 'SURCHARGE' : 'DISCOUNT',
  },
  'eligibleStudents': 1,
  'skippedStudents': 1,
  'totalEligibleFees': adjustedDiscount ? 204 : 100,
  'previousDiscount': 0,
  'proposedDiscount': adjustedDiscount ? 102 : 25,
  'discountChange': adjustedDiscount ? 102 : 25,
  'previewToken': 'preview-token',
  'students': [
    {
      'customStudentId': 'STU-1',
      'studentName': 'Eligible Child',
      'sectionName': 'Primary 1 A',
      'eligible': true,
      'reason': 'Eligible',
      'eligibleAmount': adjustedDiscount ? 204 : 100,
      'previousDiscount': 0,
      'proposedDiscount': adjustedDiscount ? 102 : 25,
      'previousPayable': adjustedDiscount ? 204 : 100,
      'proposedPayable': adjustedDiscount
          ? 102
          : surcharge
          ? 125
          : 75,
      'paid': 40,
      'previousBalance': adjustedDiscount ? 164 : 60,
      'proposedBalance': adjustedDiscount
          ? 62
          : surcharge
          ? 85
          : 35,
      'fees': [
        {
          'feeName': adjustedDiscount ? 'Activities Fee' : 'Tuition',
          'assessedAmount': adjustedDiscount ? 2 : 100,
          if (adjustedDiscount) 'adjustedAmount': 502,
          'eligibleAmount': adjustedDiscount ? 204 : 100,
          'previousDiscount': 0,
          'proposedDiscount': adjustedDiscount ? 102 : 25,
        },
        if (adjustedDiscount)
          {
            'feeName': 'Admission Fee',
            'assessedAmount': 2,
            'adjustedAmount': -298,
            'eligibleAmount': 0,
            'previousDiscount': 0,
            'proposedDiscount': 0,
          },
      ],
    },
    {
      'customStudentId': 'STU-2',
      'studentName': 'Skipped Child',
      'sectionName': 'Primary 1 B',
      'eligible': false,
      'reason': 'Selected fee has not been assessed',
      'proposedDiscount': 0,
      'previousDiscount': 0,
      'fees': [],
    },
  ],
};
