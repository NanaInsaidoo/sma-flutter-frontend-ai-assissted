import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:school_management_app/src/term_review/data/headmaster_term_closure_api_client.dart';
import 'package:school_management_app/src/term_review/presentation/next_term_setup_screen.dart';

void main() {
  testWidgets(
    'The checklist requires staff confirmation and fees before final review',
    (tester) async {
      tester.view.physicalSize = const Size(1240, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var confirmed = false;
      var fees = false;
      final paths = <String>[];
      final client = MockClient((request) async {
        final path = request.url.path.split('/').last;
        paths.add(path);
        if (request.method == 'PUT') {
          expect(path, 'staff-assignments');
          confirmed = jsonDecode(request.body)['confirmed'];
        }
        final response = switch (path) {
          'TEST' => {
            'termId': 1,
            'termClosed': true,
            'transition': {'status': 'PENDING_SETUP'},
            'transitionPreview': {
              'available': true,
              'nextTermId': 3,
              'students': 1,
              'academicYear': '2026-2027',
              'currentTermName': 'Second Term',
              'nextTermName': 'Third Term',
              'teachingStartDate': [2026, 12, 31],
              'teachingEndDate': [2027, 1, 16],
              'closingDate': [2027, 1, 16],
              'balancesToCarryForward': 58200,
            },
          },
          'staff-assignments' => {
            'version': confirmed ? 1 : 0,
            'revision': 7,
            'confirmed': confirmed,
            'members': [
              {'id': 'A', 'name': 'Abena', 'role': 'CLASS_TEACHER'},
            ],
            'sections': [
              {'id': 4, 'name': 'Basic 1', 'subjects': []},
            ],
            'duties': [
              {'staffId': 'A', 'sectionId': 4, 'primary': true},
            ],
          },
          'placements' => {
            'draftVersion': 0,
            'graduates': 0,
            'classes': [
              {
                'name': 'Basic 1',
                'sections': [
                  {'id': 4, 'name': 'Section 1', 'feesReady': fees},
                ],
                'students': [
                  {
                    'id': 'STU-1',
                    'name': 'Yaw',
                    'currentClass': 'Basic 1',
                    'sectionId': 4,
                  },
                ],
              },
            ],
          },
          '1' || '3' => <String, dynamic>{},
          _ => throw StateError('Unexpected request $path'),
        };
        return http.Response(jsonEncode(response), 200);
      });
      addTearDown(client.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NextTermSetupScreen(
              schoolId: 'TEST',
              repository: HeadmasterTermClosureApiClient(
                accessToken: 'test',
                client: client,
              ),
              editDates: (_) async => false,
              openFees: (id) async {
                expect(id, 3);
                fees = true;
              },
              onReturn: () {},
              onStarted: () => fail('The term started before confirmation'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final begin = find.widgetWithText(
        FilledButton,
        'Review and begin Third Term',
      );
      expect(tester.widget<FilledButton>(begin).onPressed, isNull);
      await tester.tap(find.text('Review').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm assignments'));
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);
      expect(tester.widget<FilledButton>(begin).onPressed, isNull);
      await tester.tap(find.text('Fee setup'));
      await tester.pumpAndSettle();
      await tester.tap(begin);
      await tester.pumpAndSettle();
      expect(find.text('Begin Third Term?'), findsOneWidget);
      expect(find.text('Confirm and begin'), findsOneWidget);
      expect(find.text('Outstanding balances · GH₵ 58,200.00'), findsOneWidget);
      await tester.tap(find.text('Back to checklist'));
      await tester.pumpAndSettle();
      expect(paths, isNot(contains('begin-next')));
    },
  );
}
